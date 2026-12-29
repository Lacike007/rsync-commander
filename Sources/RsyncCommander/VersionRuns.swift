// Verzie pri opakovanom spustení do toho istého priečinka.
//
// rsync s --backup-dir prepíše verziu, ktorá tam už je. Keď sa rsync v jednej úlohe spustí znova (zmena limitu rýchlosti,
// vyradený zdroj, mazací prechod presunu) alebo nový beh použije ten istý priečinok (tá istá minúta), stratil by sa tak
// pôvodný obsah. Preto ďalšie spustenie ukladá verzie do vlastného skrytého priečinka vedľa a po jeho skončení sa presunú
// k ostatným bez prepisovania: najstaršia verzia ostáva pod svojím menom.
import Foundation
#if os(Windows)
import WinSDK
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

enum VersionRuns {
    static let mark = ".rsc-beh-"

    struct Run {
        /// Cieľ, priečinok verzií a dočasný priečinok tohto spustenia (celé cesty).
        let destination: String, versions: String, staging: String
        /// `staging` ako --backup-dir (relatívne k cieľu).
        let relative: String
    }

    /// Dočasné priečinky, do ktorých práve môže niečo písať v tomto procese, a zvyšky, ktoré už niekto pripája (pod zámkom).
    private static var active: Set<String> = []
    private static let lock = NSLock()

    /// Zaberie priečinok; false = už ho má niekto iný.
    private static func claim(_ staging: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return active.insert(staging).inserted
    }

    static func done(_ run: Run) {
        lock.lock()
        active.remove(run.staging)
        lock.unlock()
    }

    private static func local(_ o: JobOptions) -> (destination: String, parts: [String])? {
        guard !o.dryRun, let dir = o.backupDir, JobOptions.isSafeBackupDir(dir), !RsyncCommand.isRemote(o.destination),
              RemoteLocation(o.destination) == nil else { return nil }
        var destination = RsyncCommand.normalizedDestination(o.destination)
        while destination.utf8.count > 1, destination.hasSuffix("/") { destination.removeLast() }
        let parts = dir.split(separator: "/").map(String.init).filter { $0 != "." }
        return parts.isEmpty ? nil : (destination, parts)
    }

    /// rsync zmaže súbor alebo odkaz, ktorý sám uložil do verzií, keď na tom mieste potrebuje priečinok pre ďalšiu zálohu
    /// (na FAT/exFAT to spôsobia súbory „._“, ktoré macOS vytvára v novom priečinku). Preto sa všetko, čo v cieli stojí na
    /// mieste priečinka zo zdroja, ešte pred prenosom skopíruje vedľa priečinka verzií. V cieli sa nič nemení.
    /// Vracia uložené cesty (voči cieľu); vyhodí chybu, keď sa kópia nepodarí.
    static func keepBlockers(_ o: JobOptions) throws -> [String] {
        guard let (destination, parts) = local(o), o.mode != .verify else { return [] }
        // Vedľa priečinka verzií (nie doň – ten rsync pokladá za svoj); pri jednoslovnom dnu, aby ho pokrylo to isté vylúčenie.
        var aside = parts.count > 1 ? parts.dropLast() + [parts[parts.count - 1] + "-povodne"] : parts + ["rsc-povodne"]
        let start = aside.joined(separator: "/")
        var number = 2
        while DiskBackup.type(destination + "/" + aside.joined(separator: "/")) != nil {
            aside = (start + "-\(number)").split(separator: "/").map(String.init)
            number += 1
        }
        let holding = aside.joined(separator: "/")
        let files = FileManager.default
        var kept: [String] = []
        func walk(_ source: String, _ relative: String) throws {
            guard DiskBackup.type(source) == .typeDirectory else { return }
            let there = relative.isEmpty ? destination : destination + "/" + relative
            guard let type = DiskBackup.type(there) else { return }   // nič tam nie je, ani hlbšie
            if type != .typeDirectory {
                if relative.isEmpty { return }
                let copy = destination + "/" + holding + "/" + relative
                try files.createDirectory(atPath: (copy as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                try files.copyItem(atPath: there, toPath: copy)
                kept.append(holding + "/" + relative)
                return
            }
            for name in try files.contentsOfDirectory(atPath: source) {
                try walk(source + "/" + name, relative.isEmpty ? name : relative + "/" + name)
            }
        }
        for original in o.sources where RemoteLocation(original) == nil && !RsyncCommand.isRemote(original) {
            var source = original
            let contents = o.contentsOnly
            while source.utf8.count > 1, source.hasSuffix("/") { source.removeLast() }
            try walk(source, contents ? "" : (source as NSString).lastPathComponent)
        }
        return kept
    }

    static func exists(_ o: JobOptions) -> Bool {
        guard let (destination, parts) = local(o) else { return false }
        return DiskBackup.type(destination + "/" + parts.joined(separator: "/")) != nil
    }

    /// Dočasný priečinok pre ďalšie spustenie; nil = priečinok verzií ešte nie je (rsync píše rovno doň) alebo cieľ nie je miestny.
    static func next(_ o: JobOptions) -> Run? {
        guard let (destination, parts) = local(o), exists(o) else { return nil }
        #if os(Windows)
        let pid = Int(GetCurrentProcessId())
        #else
        let pid = Int(getpid())
        #endif
        // Poradie spustení: zvyšky sa pripájajú od najstaršieho.
        let id = "\(pid)-\(Int(Date().timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(4))"
        // Vedľa priečinka verzií; pri jednoslovnom (priamo v cieli) dnu, aby ho pokrylo to isté vylúčenie.
        let relative = parts.count > 1
            ? (parts.dropLast() + ["." + parts[parts.count - 1] + mark + id]).joined(separator: "/")
            : parts[0] + "/" + mark + id
        _ = claim(destination + "/" + relative)
        return Run(destination: destination, versions: destination + "/" + parts.joined(separator: "/"),
                   staging: destination + "/" + relative, relative: relative)
    }

    /// Zvyšky po páde, zrušení alebo vytiahnutom disku (nikto do nich už nepíše). Volajúci ich má zabraté a uvoľní ich cez `done`.
    static func leftovers(_ o: JobOptions) -> [Run] {
        guard let (destination, parts) = local(o) else { return [] }
        let main = destination + "/" + parts.joined(separator: "/")
        let folder = parts.count > 1 ? (main as NSString).deletingLastPathComponent : main
        guard DiskBackup.type(folder) == .typeDirectory,
              let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return [] }
        func started(_ name: String) -> Int {
            let parts = (name.components(separatedBy: mark).last ?? "").split(separator: "-")
            return parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        }
        return names.sorted { (started($0), $0) < (started($1), $1) }.compactMap { name in
            guard name.hasPrefix("."), let found = name.range(of: mark, options: .backwards),
                  let pid = Int32(name[found.upperBound...].prefix { $0 != "-" }) else { return nil }
            #if os(Windows)
            let own = Int32(bitPattern: GetCurrentProcessId())
            #else
            let own = getpid()
            #endif
            guard pid == own || !alive(pid) else { return nil }
            let versions: String
            if parts.count > 1 {
                guard found.lowerBound > name.index(after: name.startIndex) else { return nil }
                let own = String(name[name.index(after: name.startIndex)..<found.lowerBound])
                guard own != "." && own != ".." else { return nil }
                versions = folder + "/" + own
            } else {
                guard found.lowerBound == name.startIndex else { return nil }
                versions = main
            }
            guard claim(folder + "/" + name) else { return nil }
            return Run(destination: destination, versions: versions, staging: folder + "/" + name, relative: "")
        }
    }

    private static func alive(_ pid: Int32) -> Bool {
        #if os(Windows)
        guard let handle = OpenProcess(DWORD(PROCESS_QUERY_LIMITED_INFORMATION), false, DWORD(pid)) else { return false }
        CloseHandle(handle)
        return true
        #else
        return kill(pid, 0) == 0 || errno == EPERM
        #endif
    }

    /// Presunie verzie z dočasného priečinka k ostatným, nič neprepíše. Zahodí sa len neskoršia verzia, ktorej obsah je
    /// celý v cieli aj v zdroji (naša vlastná medzikópia); `partial` dovolí zahodiť aj jej nedokončený začiatok – smie sa
    /// len vtedy, keď celý priečinok verzií vznikol v tejto úlohe. Vráti false, keď niečo ostalo v dočasnom priečinku.
    static func merge(_ run: Run, options o: JobOptions, partial: Bool) -> Bool {
        guard DiskBackup.type(run.staging) == .typeDirectory else { return true }
        // rsync v ňom nič neuložil.
        if DiskBackup.rmdir(run.staging) { return true }
        // Odkaz alebo súbor na mieste priečinka verzií: cez neho sa nič nepresúva.
        if let kind = DiskBackup.type(run.versions), kind != .typeDirectory { return false }
        var complete = true
        /// Cesty v zdroji, ktoré zodpovedajú ceste v cieli.
        func sources(_ relative: String) -> [String] {
            let first = relative.prefix { $0 != "/" }
            return o.sources.compactMap { source in
                guard RemoteLocation(source) == nil, !RsyncCommand.isRemote(source) else { return nil }
                var root = source
                while root.count > 1, root.hasSuffix("/") { root.removeLast() }
                if o.contentsOnly && DiskBackup.type(root) == .typeDirectory { return root + "/" + relative }
                guard (root as NSString).lastPathComponent == String(first) else { return nil }
                return (root as NSString).deletingLastPathComponent + "/" + relative
            }
        }
        func redundant(_ path: String, _ relative: String) -> Bool {
            let copy = run.destination + "/" + relative, fm = FileManager.default
            guard let kind = DiskBackup.type(path), DiskBackup.type(copy) == kind else { return false }
            return sources(relative).contains { source in
                guard DiskBackup.type(source) == kind else { return false }
                if kind == .typeSymbolicLink {
                    guard let a = try? fm.destinationOfSymbolicLink(atPath: path),
                          let b = try? fm.destinationOfSymbolicLink(atPath: source),
                          let c = try? fm.destinationOfSymbolicLink(atPath: copy) else { return false }
                    return a.utf8.elementsEqual(b.utf8) && b.utf8.elementsEqual(c.utf8)
                }
                guard kind == .typeRegular, fm.contentsEqual(atPath: source, andPath: copy) else { return false }
                return fm.contentsEqual(atPath: path, andPath: source) || (partial && isBeginning(path, of: source))
            }
        }
        /// Zahodí medzikópie vnútri priečinka; true = nič iné v ňom nebolo a je preč.
        func thin(_ path: String, _ relative: String, depth: Int) -> Bool {
            guard depth < 200, let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
            for name in names {
                let child = path + "/" + name, inside = relative + "/" + name
                if DiskBackup.type(child) == .typeDirectory {
                    _ = thin(child, inside, depth: depth + 1)
                } else if redundant(child, inside) {
                    _ = DiskBackup.removeFile(child)
                }
            }
            return DiskBackup.rmdir(path)
        }
        func walk(_ from: String, _ to: String, _ relative: String, depth: Int) {
            guard depth < 200, let names = try? FileManager.default.contentsOfDirectory(atPath: from) else {
                complete = false
                return
            }
            for name in names {
                let path = from + "/" + name, target = to + "/" + name
                let inside = relative.isEmpty ? name : relative + "/" + name
                // „._meno“ na FAT a exFAT odíde spolu so svojím súborom. Ak by tu niečo ostalo, priečinok sa nezmaže.
                guard let kind = DiskBackup.type(path) else { continue }
                let isFolder = kind == .typeDirectory
                if DiskBackup.type(target) == nil {
                    if !move(path, target) { complete = false }
                    continue
                }
                if isFolder && DiskBackup.type(target) == .typeDirectory {
                    walk(path, target, inside, depth: depth + 1)
                    continue
                }
                if isFolder ? thin(path, inside, depth: 0) : redundant(path, inside) && DiskBackup.removeFile(path) { continue }
                // Iný obsah: ostane vedľa pod menom s číslom.
                let ext = isFolder ? "" : (name as NSString).pathExtension
                let stem = ext.isEmpty ? name : (name as NSString).deletingPathExtension
                var moved = false
                for n in 2...99 where !moved {
                    let other = to + "/" + stem + " (\(n))" + (ext.isEmpty ? "" : "." + ext)
                    if DiskBackup.type(other) == nil { moved = move(path, other) }
                }
                if !moved { complete = false }
            }
            _ = DiskBackup.rmdir(from)
        }
        if DiskBackup.type(run.versions) == nil { return move(run.staging, run.versions) }
        walk(run.staging, run.versions, "", depth: 0)
        return complete && DiskBackup.type(run.staging) == nil
    }

    private static func isBeginning(_ part: String, of whole: String) -> Bool {
        guard let a = FileHandle(forReadingAtPath: part), let b = FileHandle(forReadingAtPath: whole) else { return false }
        defer { try? a.close(); try? b.close() }
        while true {
            guard let x = try? a.read(upToCount: 1 << 20), !x.isEmpty else { return true }
            guard let y = try? b.read(upToCount: x.count), x == y else { return false }
        }
    }

    /// Premenovanie, ktoré nič neprepíše (cieľ volajúci overil a tu ešte raz).
    private static func move(_ from: String, _ to: String) -> Bool {
        guard DiskBackup.type(to) == nil else { return false }
        #if os(Windows)
        return (try? FileManager.default.moveItem(atPath: from, toPath: to)) != nil
        #else
        if rename(from, to) == 0 { return true }
        // macOS na FAT a exFAT: meno s diakritikou treba niekedy v druhom zápise.
        let folder = (from as NSString).deletingLastPathComponent, name = (from as NSString).lastPathComponent
        for other in [name.precomposedStringWithCanonicalMapping, name.decomposedStringWithCanonicalMapping]
        where !other.utf8.elementsEqual(name.utf8) {
            if rename(folder + "/" + other, to) == 0 { return true }
        }
        return false
        #endif
    }
}
