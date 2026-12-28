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

    /// Pripraví priečinok záloh. Odkaz na ceste by zálohu presmeroval inam (aj na tento počítač), preto sa odmietne.
    static func prepare(mount: String, folder: String) -> String? {
        guard isSafeFolder(folder) else { return L("Neplatný priečinok zálohy.") }
        var path = target(mount: mount, folder: "")
        while path.hasSuffix("/") { path.removeLast() }
        for part in folder.split(separator: "/") {
            path += "/" + part
            if let type = (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType {
                if type != .typeDirectory { return L("„\(path)“ nie je obyčajný priečinok, záloha sa nespustila.") }
            } else {
                do { try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: false) } catch {
                    return error.localizedDescription
                }
            }
        }
        return nil
    }

    // MARK: - Staršie verzie

    struct Pruned: Codable, Equatable { var removed = 0; var bytes: Int64 = 0; var failed = 0 }

    /// Z priečinka „_verzie“ v zálohe ponechá pri každom súbore najviac `keep` najnovších verzií. Dotkne sa len
    /// priečinkov s menom, aké dáva appka (dátum a čas), a nikdy nejde cez odkazy. keep < 1 = nič nemazať.
    static func prune(backup: String, keep: Int) -> Pruned {
        var result = Pruned()
        guard keep >= 1 else { return result }
        let fm = FileManager.default
        func type(_ path: String) -> FileAttributeType? { (try? fm.attributesOfItem(atPath: path))?[.type] as? FileAttributeType }
        let root = backup + "/" + BackupSettings.versionsFolder
        guard type(backup) == .typeDirectory, type(root) == .typeDirectory else { return result }
        let stamps = ((try? fm.contentsOfDirectory(atPath: root)) ?? [])
            .filter { BackupSettings.isSnapshotName($0) && type(root + "/" + $0) == .typeDirectory }.sorted(by: >)
        var seen: [String: Int] = [:]
        /// Vráti true, ak priečinok ostal prázdny.
        func walk(_ folder: String, _ relative: String, depth: Int) -> Bool {
            guard depth < 200, let names = try? fm.contentsOfDirectory(atPath: folder) else { return false }
            var left = names.count
            for name in names {
                let path = folder + "/" + name, key = relative + "/" + name
                guard let attributes = try? fm.attributesOfItem(atPath: path) else { continue }
                if attributes[.type] as? FileAttributeType == .typeDirectory {
                    if walk(path, key, depth: depth + 1), rmdir(path) { left -= 1 }
                    continue
                }
                let count = seen[key, default: 0] + 1
                seen[key] = count
                guard count > keep else { continue }
                do {
                    try fm.removeItem(atPath: path)
                    left -= 1
                    result.removed += 1
                    result.bytes += (attributes[.size] as? NSNumber)?.int64Value ?? 0
                } catch { result.failed += 1 }
            }
            return left == 0
        }
        /// Len naozaj prázdny priečinok (removeItem by zmazal aj obsah, ktorý medzitým pribudol).
        func rmdir(_ path: String) -> Bool {
            guard (try? fm.contentsOfDirectory(atPath: path))?.isEmpty == true else { return false }
            return (try? fm.removeItem(atPath: path)) != nil
        }
        for stamp in stamps where walk(root + "/" + stamp, "", depth: 0) { _ = rmdir(root + "/" + stamp) }
        return result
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

        expect(prepare(mount: mount, folder: "Rsync Commander/pc") == nil && fm.fileExists(atPath: mount + "/Rsync Commander/pc"), "priečinok sa vytvorí")
        #if !os(Windows)
        try? fm.createSymbolicLink(atPath: mount + "/odkaz", withDestinationPath: "/tmp")
        expect(prepare(mount: mount, folder: "odkaz/pc") != nil, "odkaz na ceste sa odmietne")
        #endif

        let backup = mount + "/Rsync Commander/pc", versions = backup + "/_verzie/"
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
        return failures
    }
}
