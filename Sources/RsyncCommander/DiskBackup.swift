import Foundation

/// Záloha na jeden disk (kľúč, externý disk): čo sa zálohuje, čo sa stane po pripojení a koľko starších verzií ostane.
/// Disk sa spozná podľa identifikátora súborového systému, nie podľa mena ani cesty – tie sa môžu opakovať.
/// Rovnaký zápis (JSON) používa aj okno pre Linux a Windows.
struct DiskBackup: Codable, Equatable {
    enum Trigger: String, Codable, CaseIterable { case auto, ask, manual }

    var id = UUID()
    /// Identifikátor zväzku (macOS VolumeUUID, Linux UUID súborového systému, Windows sériové číslo zväzku).
    var volume: String
    var name: String
    /// Priečinok záloh vzhľadom na koreň disku, oddelený „/“.
    var folder: String
    var sources: [String] = []
    var trigger: Trigger = .auto
    var ejectAfter = false
    /// Koľko starších verzií každého súboru ponechať: nil = všetky, 0 = nové verzie nevytvárať.
    var keep: Int?
    var lastRun: Date?
    var lastSuccess: Date?
    var lastResult: String?
    /// Posledný beh sa nedokončil (odpojený disk, zrušenie, chyba).
    var unfinished = false

    static let maxKeep = 999
    /// Rozrobené súbory počas zálohy (rsync --temp-dir), vždy v priečinku zálohy.
    static let tempFolder = ".rsync-commander-tmp"
    /// Značka v priečinku zálohy s id tejto zálohy. Identifikátor disku sa dá napodobniť; bez značky sa automatická
    /// záloha sama nespustí, appka sa najprv opýta.
    static let markerFile = ".rsync-commander-backup"

    /// Predvolený priečinok na disku: každý počítač má vlastný, aby si dva počítače zálohu neprepisovali.
    static func defaultFolder(computer: String) -> String {
        "Rsync Commander/" + safeName(computer)
    }

    /// Meno počítača ako názov priečinka, ktorý zvládne aj FAT/exFAT.
    static func safeName(_ text: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)
        let cleaned = String(String.UnicodeScalarView(text.unicodeScalars.map { bad.contains($0) ? "-" : $0 }))
        let trimmed = String(cleaned.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return trimmed.isEmpty ? "computer" : trimmed
    }

    /// Len relatívna cesta bez „..“ – hodnota je z uložených nastavení a zapisuje sa pod ňu.
    static func isSafeFolder(_ folder: String) -> Bool {
        let parts = folder.split(separator: "/", omittingEmptySubsequences: false)
        return !folder.isEmpty && folder.utf8.count <= 400 && !folder.contains("\\") && !folder.contains(":")
            && !folder.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
            && parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    /// Prečo sa priečinok nedá pridať (nil = dá sa). Zdroje idú do cieľa pod svojím menom, preto sa mená nesmú opakovať
    /// (ani líšiť len veľkosťou písmen – FAT a exFAT ich nerozlíšia) a záloha nesmie zálohovať sama seba.
    static func sourceProblem(_ path: String, existing: [String], mount: String?) -> String? {
        func norm(_ p: String) -> String {
            var p = p.replacingOccurrences(of: "\\", with: "/")
            while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
            return p
        }
        let new = norm(path), last = (new as NSString).lastPathComponent
        if new.isEmpty || last.isEmpty || last == "/" || last.hasSuffix(":") { return L("Celý disk sa zálohovať nedá, vyberte priečinok.") }
        if last.lowercased() == tempFolder { return L("Tento názov priečinka používa samotná záloha.") }
        if last.lowercased() == BackupSettings.versionsFolder { return L("Názov „_verzie“ je vyhradený pre staršie verzie.") }
        if let mount {
            let root = norm(mount)
            if new == root || new.hasPrefix(root == "/" ? "/" : root + "/") { return L("Priečinok leží na disku, na ktorý sa zálohuje.") }
            if root.hasPrefix(new + "/") { return L("Priečinok obsahuje disk, na ktorý sa zálohuje.") }
        }
        for other in existing.map(norm) {
            if new == other { return L("Tento priečinok sa už zálohuje.") }
            if new.hasPrefix(other + "/") { return L("Priečinok sa už zálohuje ako súčasť „\(other)“.") }
            if (other as NSString).lastPathComponent.lowercased() == last.lowercased() {
                return L("Priečinok s názvom „\(last)“ sa už zálohuje, na disku by sa zmiešali.")
            }
        }
        return nil
    }

    /// Voľby jedného behu. Vždy obyčajné kopírovanie: automatická záloha na disku nič nezmaže ani nepresunie zdroj.
    func options(mount: String, at date: Date = Date()) -> JobOptions? {
        guard Self.isSafeFolder(folder), !sources.isEmpty else { return nil }
        var o = JobOptions()
        o.mode = .copy
        o.sources = sources
        o.destination = Self.target(mount: mount, folder: folder)
        o.verifyAfter = false
        o.ownTempDir = true
        Self.adapt(&o, backup: o.destination)
        if keep != 0 {
            var stamp = BackupSettings.stamp(date), n = 1
            let base = o.destination + "/" + BackupSettings.versionsFolder + "/"
            while n < 100, FileManager.default.fileExists(atPath: base + stamp) {   // druhý beh v tej istej minúte
                stamp = BackupSettings.stamp(date) + "-" + String(format: "%02d", n)
                n += 1
            }
            o.backupDir = BackupSettings.versionsFolder + "/" + stamp
        }
        return o
    }

    static func target(mount: String, folder: String) -> String {
        var root = mount.replacingOccurrences(of: "\\", with: "/")
        while root.hasSuffix("/") { root.removeLast() }
        return root + "/" + folder
    }

    // MARK: - Priečinok zálohy

    /// Druh položky bez nasledovania odkazu; nil = nie je tam.
    static func type(_ path: String) -> FileAttributeType? {
        #if os(Windows)
        // Aj prípojný bod priečinka (junction) vedie inam, hoci vyzerá ako priečinok.
        if FileManager.default.fileExists(atPath: path), WindowsFiles.isReparsePoint(path) { return .typeSymbolicLink }
        #endif
        return (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
    }

    static func isLink(_ path: String) -> Bool { type(path) == .typeSymbolicLink }

    /// Cesta bez odkazov. Zdroj, ktorý je sám odkazom, by rsync zálohoval len ako odkaz, bez súborov.
    static func realFolder(_ path: String) -> String {
        #if os(Windows)
        return path
        #else
        guard let real = realpath(path, nil) else { return path }
        defer { free(real) }
        return String(cString: real)
        #endif
    }

    /// FAT a exFAT nepoznajú odkazy ani práva: s -a by každá záloha s odkazom v zdroji skončila chybou. Odkazy sa
    /// tam vynechajú a kopíruje sa obsah a čas. Vo Windowse sa nezisťuje (odkaz smie vytvoriť len správca).
    static func adapt(_ options: inout JobOptions, backup: String) {
        #if !os(Windows)
        let probe = backup + "/" + tempFolder + "/odkaz-" + UUID().uuidString
        guard type(backup + "/" + tempFolder) == .typeDirectory else { return }
        if symlink("x", probe) == 0 { unlink(probe); return }
        guard errno == EPERM || errno == ENOTSUP || errno == EOPNOTSUPP || errno == ENOSYS else { return }
        options.noLinks = true
        options.archive = false
        #endif
    }

    private static func markerText(_ path: String) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path), attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? NSNumber, size.intValue <= 100,
              let data = FileManager.default.contents(atPath: path) else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    static func hasMarker(mount: String, folder: String, id: UUID) -> Bool {
        guard isSafeFolder(folder) else { return false }
        return markerText(target(mount: mount, folder: folder) + "/" + markerFile) == id.uuidString.uppercased()
    }

    /// Kam smie záloha zapisovať: priečinok so značkou inej zálohy (napr. iný počítač s rovnakým menom) sa vynechá a skúsi
    /// sa „meno (2)“. `former` = zálohy, ktoré tento počítač predtým prestal používať: v takej sa pokračuje s jej id.
    static func place(mount: String, folder: String, id: UUID, former: [String] = []) -> (folder: String, id: UUID) {
        for n in 1...99 {
            let candidate = n == 1 ? folder : folder + " (\(n))"
            guard let text = markerText(target(mount: mount, folder: candidate) + "/" + markerFile), !text.isEmpty,
                  text != id.uuidString.uppercased() else { return (candidate, id) }
            if former.contains(text), let old = UUID(uuidString: text) { return (candidate, old) }
        }
        return (folder + " " + id.uuidString.prefix(8), id)
    }

    /// Počká, kým sú dáta naozaj na disku (rsync skončí skôr, než ich systém zapíše). nil = v poriadku, inak dôvod.
    static func flush(mount: String) -> String? {
        #if os(macOS)
        let status = sync_volume_np(mount, SYNC_VOLUME_FULLSYNC | SYNC_VOLUME_WAIT)
        if status == 0 { return nil }
        return String(cString: strerror(status > 0 ? status : errno))
        #else
        return nil
        #endif
    }

    /// Pripraví priečinok záloh. Odkaz na ceste by zálohu presmeroval inam (aj na tento počítač), preto sa odmietne.
    /// `clean` false: dočasného priečinka sa nedotkne (môže doň práve zapisovať bežiaca záloha).
    static func prepare(mount: String, folder: String, id: UUID, clean: Bool = true) -> String? {
        guard isSafeFolder(folder) else { return L("Neplatný priečinok zálohy.") }
        var path = target(mount: mount, folder: "")
        while path.hasSuffix("/") { path.removeLast() }
        for part in folder.split(separator: "/") {
            path += "/" + part
            if let found = type(path) {
                if found != .typeDirectory { return L("„\(path)“ nie je obyčajný priečinok, záloha sa nespustila.") }
            } else {
                do { try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false) } catch {
                    return error.localizedDescription
                }
            }
        }
        let versions = path + "/" + BackupSettings.versionsFolder
        if let found = type(versions), found != .typeDirectory {
            return L("„\(versions)“ nie je obyčajný priečinok, záloha sa nespustila.")
        }
        let marker = path + "/" + markerFile
        if let found = type(marker), found != .typeRegular {
            return L("„\(marker)“ nie je obyčajný súbor, záloha sa nespustila.")
        }
        let written = markerText(marker) ?? ""
        if written != id.uuidString.uppercased() {
            // Cudzia záloha (iný počítač s rovnakým menom) sa nikdy neprepíše; miesto vyberá place().
            if !written.isEmpty { return L("Priečinok „\(folder)“ na disku patrí inej zálohe.") }
            do { try Data((id.uuidString.uppercased() + "\n").utf8).write(to: URL(fileURLWithPath: marker)) } catch { return error.localizedDescription }
        }
        return clean ? cleanTemp(backup: path) : nil
    }

    /// Pripraví prázdny dočasný priečinok. Maže len obyčajné súbory priamo v ňom (iné tam rsync nevytvorí); cez odkaz nejde.
    static func cleanTemp(backup: String) -> String? {
        let fm = FileManager.default, path = backup + "/" + tempFolder
        guard let existing = type(path) else {
            do { try fm.createDirectory(atPath: path, withIntermediateDirectories: false) } catch { return error.localizedDescription }
            return nil
        }
        guard existing == .typeDirectory else { return L("„\(path)“ nie je obyčajný priečinok, záloha sa nespustila.") }
        // Na Macu Foundation súbory „._meno“ (na FAT a exFAT) vôbec nevypíše: osirený po prerušenej zálohe by tu ostal navždy.
        #if os(macOS)
        let names = (try? FATMirror.names(path)) ?? []
        #else
        let names = (try? fm.contentsOfDirectory(atPath: path)) ?? []
        #endif
        for name in names where [.typeRegular, .typeSymbolicLink].contains(type(path + "/" + name)) {
            _ = removeFile(path + "/" + name)
        }
        return nil
    }

    // MARK: - Staršie verzie

    struct Pruned: Codable, Equatable { var removed = 0; var bytes: Int64 = 0; var failed = 0 }

    /// Z priečinka „_verzie“ v zálohe ponechá pri každom súbore najviac `keep` najnovších verzií. Dotkne sa len
    /// priečinkov s menom, aké dáva appka (dátum a čas), a nikdy nejde cez odkazy. keep < 1 = nič nemazať.
    /// `newest` je verzia práve skončeného behu: je najnovšia, aj keby sa hodiny počítača vrátili dozadu.
    static func prune(backup: String, keep: Int, newest: String? = nil) -> Pruned {
        #if os(macOS)
        typealias Key = String
        func rawKey(_ text: String) -> Key { text }
        #else
        // Linux a Windows rozlíšia mená, ktoré sa líšia len zápisom diakritiky; String by ich spojil do jedného.
        typealias Key = [UInt8]
        func rawKey(_ text: String) -> Key { Array(text.utf8) }
        #endif
        var result = Pruned()
        guard keep >= 1 else { return result }
        let fm = FileManager.default
        let root = backup + "/" + BackupSettings.versionsFolder
        guard type(backup) == .typeDirectory, type(root) == .typeDirectory else { return result }
        let stamps = Array(order(versions: root, newest: newest).reversed())
        var seen: [Key: Int] = [:]
        /// Vráti true, ak priečinok ostal prázdny.
        func walk(_ folder: String, _ relative: String, depth: Int) -> Bool {
            guard depth < 200, let names = try? fm.contentsOfDirectory(atPath: folder) else { return false }
            var left = names.count
            for name in names {
                let path = folder + "/" + name, key = rawKey(relative + "/" + name)
                guard let attributes = try? fm.attributesOfItem(atPath: path) else { continue }
                #if os(Windows)
                if WindowsFiles.isReparsePoint(path) { continue }   // vedie inam: nepočíta sa a nemaže
                #endif
                if attributes[.type] as? FileAttributeType == .typeDirectory {
                    if walk(path, relative + "/" + name, depth: depth + 1), rmdir(path) { left -= 1 }
                    continue
                }
                let count = seen[key, default: 0] + 1
                seen[key] = count
                guard count > keep else { continue }
                if removeFile(path) {
                    left -= 1
                    result.removed += 1
                    result.bytes = RemoteFree.addSizes(result.bytes, (attributes[.size] as? NSNumber)?.int64Value ?? 0)
                } else { result.failed += 1 }
            }
            return left == 0
        }
        for stamp in stamps where walk(root + "/" + stamp, "", depth: 0) { _ = rmdir(root + "/" + stamp) }
        return result
    }

    /// Poradie behov od najstaršieho. Podľa mien (dátumov) sa nedá, ak hodiny počítača niekedy išli zle, preto si ho
    /// appka po každej zálohe zapíše. Behy, ktoré v zápise nie sú, prišli až po ňom (napr. zrušené).
    static let orderFile = ".poradie"

    static func order(versions root: String, newest: String?) -> [String] {
        let there = ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [])
            .filter { BackupSettings.isSnapshotName($0) && type(root + "/" + $0) == .typeDirectory }
        var left = Set(there), list: [String] = []
        if let newest { left.remove(newest) }
        let file = root + "/" + orderFile
        let size = ((try? FileManager.default.attributesOfItem(atPath: file))?[.size] as? NSNumber)?.intValue ?? 0
        if type(file) == .typeRegular, size <= 1 << 20, let data = FileManager.default.contents(atPath: file) {
            for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init) where left.remove(line) != nil {
                list.append(line)
            }
        }
        list += left.sorted()
        if let newest, there.contains(newest) { list.append(newest) }
        return list
    }

    private static func writeOrder(versions root: String, newest: String) {
        let list = order(versions: root, newest: newest), file = root + "/" + orderFile
        guard !list.isEmpty, [nil, .typeRegular].contains(type(file)) else { return }
        try? Data((list.joined(separator: "\n") + "\n").utf8).write(to: URL(fileURLWithPath: file), options: .atomic)
    }

    /// Jeden súbor alebo odkaz, nikdy priečinok s obsahom.
    static func removeFile(_ path: String) -> Bool {
        #if os(Windows)
        return (try? FileManager.default.removeItem(atPath: path)) != nil
        #else
        return remove(path, unlink)
        #endif
    }

    #if !os(Windows)
    /// macOS na exFAT vypíše meno s diakritikou v inom zápise (rozloženom), než pod akým ho dovolí zmazať: súbor existuje,
    /// ale unlink aj rmdir hlásia ENOENT (zlyhá na tom aj `rm -rf`). Premenovanie funguje, preto sa najprv premenuje.
    static func remove(_ path: String, _ call: (UnsafePointer<CChar>) -> Int32) -> Bool {
        if call(path) == 0 { return true }
        guard errno == ENOENT else { return false }
        if type(path) == nil { return true }   // už tam nie je
        // Zmazať dovolí len zápis, pod akým systém položku videl prvýkrát: skúsi sa zložený aj rozložený.
        let folder = (path as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent
        for other in [name.precomposedStringWithCanonicalMapping, name.decomposedStringWithCanonicalMapping]
        where !other.utf8.elementsEqual(name.utf8) {
            if call(folder + "/" + other) == 0 { return true }
        }
        let plain = (path as NSString).deletingLastPathComponent + "/.rsc-zmazat-" + UUID().uuidString
        guard rename(path, plain) == 0 else { return false }
        if call(plain) == 0 { return true }
        _ = rename(plain, path)
        return false
    }
    #endif

    /// Je cieľ na disku FAT/FAT32 (súbor najviac 4 GB)? Cesta ešte nemusí existovať – rozhoduje najbližší priečinok nad ňou.
    static func isFAT32(_ path: String) -> Bool {
        var current = path
        while current.utf8.count > 1, type(current) == nil {
            let above = (current as NSString).deletingLastPathComponent
            if above.isEmpty || above == current { break }
            current = above
        }
        current = realFolder(current)
        #if os(macOS)
        var info = statfs()
        guard statfs(current, &info) == 0 else { return false }
        return withUnsafeBytes(of: info.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }.lowercased() == "msdos"
        #elseif os(Windows)
        return WindowsFiles.isFAT32(current)
        #else
        return (try? String(contentsOfFile: "/proc/self/mountinfo", encoding: .utf8)).map { isVFAT(current, mountinfo: $0) } ?? false
        #endif
    }

    /// Linux: rozhoduje najdlhší (pri rovnakom posledný) prípojný bod nad cestou.
    static func isVFAT(_ path: String, mountinfo: String) -> Bool {
        var best = 0, found = false
        for line in mountinfo.split(separator: "\n") {
            let fields = line.split(separator: " ")
            guard fields.count > 6, let dash = fields.firstIndex(of: "-"), dash + 1 < fields.count else { continue }
            var mount = String(fields[4])
            for (code, character) in [("\\040", " "), ("\\011", "\t"), ("\\012", "\n"), ("\\134", "\\")] {
                mount = mount.replacingOccurrences(of: code, with: character)
            }
            guard mount.utf8.count >= best, path == mount || path.hasPrefix(mount == "/" ? "/" : mount + "/") else { continue }
            best = mount.utf8.count
            found = ["vfat", "msdos"].contains(fields[dash + 1])
        }
        return found
    }

    /// Je cesta na disku FAT alebo exFAT (macOS)?
    static func isFAT(_ path: String) -> Bool {
        #if os(macOS)
        var info = statfs()
        guard statfs(path, &info) == 0 else { return false }
        let name = withUnsafeBytes(of: info.f_fstypename) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return ["exfat", "msdos"].contains(name.lowercased())
        #else
        return false
        #endif
    }

    /// Len naozaj prázdny priečinok (removeItem by zmazal aj obsah, ktorý medzitým pribudol).
    static func rmdir(_ path: String) -> Bool {
        guard (try? FileManager.default.contentsOfDirectory(atPath: path))?.isEmpty == true else { return false }
        #if os(Windows)
        return (try? FileManager.default.removeItem(atPath: path)) != nil
        #else
        return remove(path) { Foundation.rmdir($0) }
        #endif
    }

    /// Po úspešnej zálohe: verzie z tohto behu, ktoré sú zhodné s aktuálnou kópiou, sa zahodia (súbor zmenil len čas –
    /// napr. FAT po zmene letného času), aby nevytláčali skutočné staršie verzie; potom ostane `keep` verzií (0 = všetky).
    static func tidy(backup: String, keep: Int, stamp: String) -> Pruned {
        guard BackupSettings.isSnapshotName(stamp) else { return Pruned() }
        let fm = FileManager.default, versions = backup + "/" + BackupSettings.versionsFolder, root = versions + "/" + stamp
        var result = Pruned()
        func size(_ path: String) -> Int64? {
            guard let a = try? fm.attributesOfItem(atPath: path), a[.type] as? FileAttributeType == .typeRegular else { return nil }
            return (a[.size] as? NSNumber)?.int64Value
        }
        func walk(_ folder: String, _ current: String, depth: Int) -> Bool {
            guard depth < 200, let names = try? fm.contentsOfDirectory(atPath: folder) else { return false }
            var left = names.count
            for name in names {
                let old = folder + "/" + name, new = current + "/" + name
                if type(old) == .typeDirectory {
                    if type(new) == .typeDirectory, walk(old, new, depth: depth + 1), rmdir(old) { left -= 1 }
                } else if let bytes = size(old), bytes == size(new), fm.contentsEqual(atPath: old, andPath: new), removeFile(old) {
                    left -= 1
                    result.removed += 1
                    result.bytes = RemoteFree.addSizes(result.bytes, bytes)
                }
            }
            return left == 0
        }
        if type(backup) == .typeDirectory, type(versions) == .typeDirectory, type(root) == .typeDirectory, walk(root, backup, depth: 0) { _ = rmdir(root) }
        if type(backup) == .typeDirectory, type(versions) == .typeDirectory { writeOrder(versions: versions, newest: stamp) }
        let pruned = prune(backup: backup, keep: keep, newest: stamp)
        return Pruned(removed: result.removed + pruned.removed, bytes: result.bytes + pruned.bytes, failed: pruned.failed)
    }

    // MARK: - Test

    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("rsc-diskbackup-" + UUID().uuidString)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let mount = dir.path.replacingOccurrences(of: "\\", with: "/")

        expect(defaultFolder(computer: "Pracovňa: 2/3") == "Rsync Commander/Pracovňa- 2-3", "meno počítača bez zakázaných znakov")
        expect(safeName("..") == "computer" && safeName("") == "computer", "prázdne alebo bodkové meno má náhradu")
        for bad in ["", "/x", "a/../b", "a//b", "a\\b", "c:x", "a/", ".", "a\nb"] { expect(!isSafeFolder(bad), "nebezpečný priečinok: \(bad)") }
        expect(isSafeFolder("Rsync Commander/pc"), "bežný priečinok je v poriadku")

        expect(sourceProblem("/home/a/Documents", existing: ["/home/a/Pictures"], mount: "/media/x") == nil, "iný priečinok sa dá pridať")
        expect(sourceProblem("/srv/pictures/", existing: ["/home/a/Pictures"], mount: nil) != nil, "rovnaké meno sa odmietne")
        expect(sourceProblem("/home/a/Pictures/2026", existing: ["/home/a/Pictures"], mount: nil) != nil, "podpriečinok sa odmietne")
        expect(sourceProblem("/media/x/y", existing: [], mount: "/media/x/") != nil, "zdroj na disku zálohy sa odmietne")
        expect(sourceProblem("/media", existing: [], mount: "/media/x") != nil, "priečinok, v ktorom leží disk zálohy, sa odmietne")
        expect(sourceProblem("/", existing: [], mount: nil) != nil && sourceProblem("C:\\", existing: [], mount: nil) != nil, "celý disk sa odmietne")

        var item = DiskBackup(volume: "U1", name: "Test", folder: "Rsync Commander/pc", sources: ["/a/b"])
        let date = Date(timeIntervalSince1970: 1_790_000_000), stamp = BackupSettings.stamp(date)
        let o = item.options(mount: mount + "/", at: date)
        expect(o?.mode == .copy && o?.destination == mount + "/Rsync Commander/pc" && o?.backupDir == "_verzie/" + stamp, "voľby behu")
        item.keep = 0
        expect(item.options(mount: mount, at: date)?.backupDir == nil, "bez verzií")
        item.folder = "../x"
        expect(item.options(mount: mount) == nil, "neplatný priečinok sa nespustí")
        if let data = try? JSONEncoder().encode(item) {
            expect((try? JSONDecoder().decode(DiskBackup.self, from: data)) == item, "uloženie a načítanie")
        }

        expect(prepare(mount: mount, folder: "Rsync Commander/pc", id: item.id) == nil && fm.fileExists(atPath: mount + "/Rsync Commander/pc"), "priečinok sa vytvorí")
        #if !os(Windows)
        try? fm.createSymbolicLink(atPath: mount + "/odkaz", withDestinationPath: "/tmp")
        expect(prepare(mount: mount, folder: "odkaz/pc", id: item.id) != nil, "odkaz na ceste sa odmietne")
        #endif

        let backup = mount + "/Rsync Commander/pc", versions = backup + "/_verzie/"
        let temp = backup + "/" + tempFolder
        fm.createFile(atPath: temp + "/.a.txt.X1y2Z3", contents: Data("zvyšok".utf8))
        expect(prepare(mount: mount, folder: "Rsync Commander/pc", id: item.id) == nil && (try? fm.contentsOfDirectory(atPath: temp)) == [], "zvyšky prerušenej zálohy sa zmažú")
        expect(o?.ownTempDir == true, "rozrobené súbory majú vlastný priečinok")
        func put(_ path: String) {
            try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            fm.createFile(atPath: path, contents: Data("1234".utf8))
        }
        put(backup + "/b/a.txt")
        for day in 1...4 { put(versions + "2026-12-0\(day)_1000/b/a.txt") }
        put(versions + "2026-12-01_1000/b/len-raz.txt")
        put(versions + "moje/a.txt")
        #if !os(Windows)
        put(mount + "/vonku/b/a.txt")
        try? fm.createSymbolicLink(atPath: versions + "2025-01-01_1000", withDestinationPath: mount + "/vonku")
        #endif
        expect(prune(backup: backup, keep: 0) == Pruned(), "keep 0 nič nemaže")
        let first = prune(backup: backup, keep: 2)
        expect(first == Pruned(removed: 2, bytes: 8, failed: 0), "ostanú 2 najnovšie verzie: \(first)")
        func has(_ p: String) -> Bool { fm.fileExists(atPath: versions + p) }
        expect(has("2026-12-04_1000/b/a.txt") && has("2026-12-03_1000/b/a.txt") && !has("2026-12-02_1000") && !has("2026-12-01_1000/b/a.txt"), "zmazali sa najstaršie, prázdny priečinok zmizol")
        expect(has("2026-12-01_1000/b/len-raz.txt"), "jediná verzia iného súboru ostala")
        expect(has("moje/a.txt") && fm.fileExists(atPath: backup + "/b/a.txt"), "cudzí priečinok a aktuálna kópia ostali")
        #if !os(Windows)
        expect(fm.fileExists(atPath: mount + "/vonku/b/a.txt"), "cez odkaz sa nemaže")
        #endif
        expect(prune(backup: backup, keep: 2) == Pruned(), "druhé upratovanie nemá čo mazať")
        expect(hasMarker(mount: mount, folder: "Rsync Commander/pc", id: item.id) && !hasMarker(mount: mount, folder: "Rsync Commander/pc", id: UUID()),
               "značka patrí len tejto zálohe")
        // Hodiny sa vrátili: verzia tohto behu má starší dátum, ale je najnovšia. Zhodná verzia sa nepočíta.
        fm.createFile(atPath: backup + "/b/a.txt", contents: Data("teraz".utf8))
        put(versions + "2020-01-01_1000/b/a.txt")
        put(backup + "/b/zhodny.txt")
        put(versions + "2020-01-01_1000/b/zhodny.txt")
        let tidied = tidy(backup: backup, keep: 1, stamp: "2020-01-01_1000")
        expect(has("2020-01-01_1000/b/a.txt") && !has("2026-12-04_1000/b/a.txt") && !has("2020-01-01_1000/b/zhodny.txt"),
               "verzia tohto behu ostane, zhodná sa zahodí: \(tidied)")
        expect(fm.fileExists(atPath: backup + "/b/zhodny.txt") && has("2026-12-01_1000/b/len-raz.txt"), "aktuálna kópia a jediné verzie ostali")
        // Beh s dátumom v budúcnosti (zlé hodiny) nie je najnovší, ak po ňom prišli ďalšie.
        let clock = mount + "/hodiny"
        for (stamp, keep) in [("2030-01-01_1000", 0), ("2026-12-27_1000", 0), ("2026-12-28_1000", 2)] {
            put(clock + "/_verzie/" + stamp + "/a.txt")
            _ = tidy(backup: clock, keep: keep, stamp: stamp)
        }
        expect(!fm.fileExists(atPath: clock + "/_verzie/2030-01-01_1000") && fm.fileExists(atPath: clock + "/_verzie/2026-12-27_1000/a.txt")
               && fm.fileExists(atPath: clock + "/_verzie/2026-12-28_1000/a.txt"), "verzie sa mažú podľa poradia behov, nie podľa hodín")

        // Priečinok inej zálohy sa neprepíše; vlastná predošlá záloha pokračuje.
        let pc = "Rsync Commander/pc", stranger = UUID()
        expect(prepare(mount: mount, folder: pc, id: stranger) != nil && hasMarker(mount: mount, folder: pc, id: item.id), "značka inej zálohy sa neprepíše")
        expect(place(mount: mount, folder: pc, id: stranger) == (pc + " (2)", stranger), "iná záloha dostane vlastný priečinok")
        expect(place(mount: mount, folder: pc, id: stranger, former: [item.id.uuidString]) == (pc, item.id), "v predošlej zálohe sa pokračuje")
        expect(place(mount: mount, folder: pc, id: item.id) == (pc, item.id), "vlastný priečinok ostáva")

        #if !os(Windows)
        try? fm.removeItem(atPath: backup + "/_verzie")
        try? fm.createSymbolicLink(atPath: backup + "/_verzie", withDestinationPath: mount + "/vonku")
        expect(prepare(mount: mount, folder: "Rsync Commander/pc", id: item.id) != nil, "odkaz namiesto priečinka verzií sa odmietne")
        expect(realFolder(mount + "/odkaz") != mount + "/odkaz" && isLink(mount + "/odkaz"), "odkaz sa preloží na skutočný priečinok")
        #endif
        return failures
    }
}
