import Foundation

/// Prenos na server alebo zo servera, ktorý nemá rsync: `tar` na jednej strane, ssh a `tar` na druhej.
/// Stačí ssh, sh a tar na serveri (aj BusyBox). Neprenáša len zmeny a neoveruje – súbory v cieli prepíše.
enum SSHCopy {
    /// Program ssh; test ho nahradí skriptom, ktorý príkaz spustí lokálne.
    static var sshTool: String {
        ProcessInfo.processInfo.environment["RSC_SSH_TOOL"] ?? Platform.ssh
    }

    struct Command {
        var tool: String
        var arguments: [String]
        var environment: [String: String]
    }

    struct Plan {
        /// Proces, ktorý posiela archív; nil = archív zostaví appka sama (`TarWriter`, pri nahrávaní).
        var producer: Command?
        var tarRoots: [(path: String, name: String)] = []
        var excludes: [String] = []
        var consumer: Command
        /// Celková veľkosť pri nahrávaní (z lokálneho disku); pri sťahovaní nie je známa.
        var total: Int64?
        var display: String
        /// Zmazanie zdroja po presune.
        var removal: (() -> String?)?
        /// Pred spustením (napr. dočasný priečinok pre sťahovanie); vráti chybu alebo nil.
        var prepare: (() -> String?)?
        /// Po skončení tar-u (true = prešiel); vráti chybu alebo nil. Volá sa vždy, aj po chybe a zrušení.
        var complete: ((Bool) -> String?)?
        /// Čo `TarWriter` skutočne zapísal do archívu (pre mazanie zdroja po presune).
        var archiveLog: ArchiveLog?
    }

    static func q(_ text: String) -> String { SSH.quote(text) }

    /// Cesta na serveri pre shell: prázdna = domovský priečinok, „~/x“ = „x“ (ssh začína v domovskom priečinku).
    static func remotePath(_ path: String) -> String {
        if path.isEmpty || path == "~" { return "." }
        if path.hasPrefix("~/") { return String(path.dropFirst(2)).isEmpty ? "." : String(path.dropFirst(2)) }
        return path
    }

    private static func ssh(_ host: String, _ command: String) -> Command {
        Command(tool: sshTool, arguments: SSH.options(for: host) + ["--", host, command],
                environment: SSH.environment(host: host))
    }

    private static func localTar(_ arguments: [String]) -> Command {
        var env = ProcessInfo.processInfo.environment
        // Bez súborov ._* a rozšírených atribútov z macOS, ktoré by tar na serveri nepoznal.
        env["COPYFILE_DISABLE"] = "1"
        #if os(macOS)
        let extra = ["--no-mac-metadata", "--no-xattrs"]
        #else
        let extra: [String] = []
        // Názvy z archívu sú v UTF-8; pribalený bsdtar ich tak vezme len s týmto nastavením.
        if Platform.isWindows { env["LC_ALL"] = "C.UTF-8" }
        #endif
        return Command(tool: Platform.tar, arguments: extra + arguments, environment: env)
    }

    /// Veľkosť lokálnych súborov (pre percentá).
    static func localSize(_ paths: [String]) -> Int64 {
        var total: Int64 = 0
        let fm = FileManager.default
        for path in paths {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir) else { continue }
            if !isDir.boolValue {
                total += (try? fm.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
                continue
            }
            let walker = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.fileSizeKey])
            while let url = walker?.nextObject() as? URL {
                total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            }
        }
        return total
    }

    static func plan(_ options: JobOptions) -> Result<Plan, SSHCopyError> {
        let remoteSources = options.sources.compactMap { RemoteLocation($0) }
        let destination = RemoteLocation(options.destination)
        let isDir: (String) -> Bool = { RsyncCommand.isDirectory($0) }

        if let destination, remoteSources.isEmpty {
            // Nahrávanie: archív zostaví appka → ssh → tar na serveri.
            let dest = q(remotePath(destination.path))
            let consumer = ssh(destination.host, "mkdir -p -- \(dest) && cd -- \(dest) && tar -xf -")
            let sources = options.sources
            let contentsOnly = options.contentsOnly
            let roots = TarWriter.roots(sources, contentsOnly: contentsOnly)
            let archiveLog = ArchiveLog()
            let dropJunk = options.excludeDSStore
            return .success(Plan(
                producer: nil, tarRoots: roots, excludes: options.excludeDSStore ? [".DS_Store"] : [],
                consumer: consumer, total: localSize(roots.map { $0.path }),
                display: "(archív tar: " + roots.map { q($0.name) }.joined(separator: " ") + ") | ssh \(destination.host) "
                    + q(consumer.arguments.last ?? ""),
                removal: options.mode == .move
                    ? { removeLocal(sources, contentsOnly: contentsOnly, log: archiveLog, dropJunk: dropJunk) } : nil,
                archiveLog: archiveLog))
        }

        if destination == nil, !remoteSources.isEmpty, remoteSources.count == options.sources.count {
            // Sťahovanie: tar na serveri → ssh → lokálny tar.
            let host = remoteSources[0].host
            guard remoteSources.allSatisfy({ $0.host == host }) else { return .failure(.mixedHosts) }
            // Presun zmaže zdroj na serveri: koreň, domovský priečinok ani prázdna cesta sa tak nikdy nesmú zmazať.
            if options.mode == .move, remoteSources.contains(where: { isUnsafeRemoteRoot($0.path) }) {
                return .failure(.unsafeRemoteRoot)
            }
            var parts: [String] = []
            var names: [String] = []
            for source in remoteSources {
                let path = remotePath(source.path)
                if options.contentsOnly {
                    parts.append("-C \(q(path)) .")
                } else {
                    let parent = (path as NSString).deletingLastPathComponent
                    // „./meno“: názov začínajúci pomlčkou si tar nesmie vyložiť ako prepínač.
                    parts.append("-C \(q(parent.isEmpty ? "." : parent)) \(q("./" + (path as NSString).lastPathComponent))")
                    names.append((path as NSString).lastPathComponent)
                }
            }
            let producer = ssh(host, "tar -cf - " + parts.joined(separator: " "))
            let destination = RsyncCommand.normalizedDestination(options.destination)
            // Pri vybraných položkách rozbalí tar do skrytého priečinka v cieli a do cieľa sa presunú len
            // tie, o ktoré sa žiadalo (pozri `Staging`). Pri obsahu priečinka patrí do cieľa všetko.
            let staging = names.isEmpty ? nil : Staging(destination: destination, names: names)
            // Overené (2026-12): archív so symbolickým odkazom „x“ (absolútny aj „../victim“) a súborom „x/owned.txt“
            // sa ani v GNU tar 1.35 (Linux), ani v bsdtar (macOS) nezapíše mimo cieľa – tar odmietne ísť cez odkaz.
            let consumer = localTar(["-x", "-f", "-", "-C", Platform.path(staging?.folder ?? destination, for: Platform.tar)]
                                    + Platform.tarExtractGuard(for: Platform.tar)
                                    + (Platform.isGNUTar ? ["--no-overwrite-dir"] : []))
            let paths = remoteSources.map { remotePath($0.path) }
            let contentsOnly = options.contentsOnly
            return .success(Plan(
                producer: producer, consumer: consumer, total: nil,
                display: "ssh \(host) " + q(producer.arguments.last ?? "") + " | tar "
                    + consumer.arguments.map(q).joined(separator: " "),
                removal: options.mode == .move ? { removeRemote(host: host, paths, contentsOnly: contentsOnly) } : nil,
                prepare: staging.map { s in { s.create() } },
                complete: staging.map { s in { ok in s.finish(ok) } }))
        }
        return .failure(.unsupported)
    }

    /// Cesta na serveri, ktorú pri presune nikdy nezmažeme: prázdna, `.`, `..`, `/`, `~` alebo s „..“.
    static func isUnsafeRemoteRoot(_ raw: String) -> Bool {
        let parts = raw.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard let last = parts.last else { return true }
        return last == "." || last == ".." || last == "~" || parts.contains("..")
    }

    /// Zmaže po presune len to, čo sa naozaj dostalo do archívu a odvtedy sa nezmenilo (veľkosť, čas zmeny).
    /// Súbor, ktorý sa menil počas čítania, nové súbory, vylúčené položky, rúry a zariadenia ostanú.
    /// Priečinok sa zmaže len vtedy, keď je po tom prázdny. Vráti chybu (aj keď niečo ostalo) alebo nil.
    static func removeLocal(_ paths: [String], contentsOnly: Bool, log: ArchiveLog, dropJunk: Bool) -> String? {
        let fm = FileManager.default
        var kept: [String] = []
        // Každý nadradený priečinok ponechanej položky: „ostal v ňom súbor?“ je potom jedno hľadanie v množine.
        var keptAncestors = Set<String>()
        var errors: [String] = []
        func keep(_ path: String) {
            kept.append(path)
            var parent = (path as NSString).deletingLastPathComponent
            while !parent.isEmpty, parent != "/", keptAncestors.insert(parent).inserted {
                parent = (parent as NSString).deletingLastPathComponent
            }
        }
        func isKept(under dir: String) -> Bool { keptAncestors.contains(dir) }
        func dropDSStore(in dir: String) {
            guard dropJunk else { return }
            let junk = (dir as NSString).appendingPathComponent(".DS_Store")
            if (try? fm.attributesOfItem(atPath: junk))?[.type] as? FileAttributeType == .typeRegular { try? fm.removeItem(atPath: junk) }
        }
        for e in log.entries {
            let attrs = try? fm.attributesOfItem(atPath: e.path)
            guard let attrs else { continue }   // zmizlo samo
            let type = attrs[.type] as? FileAttributeType
            switch e.kind {
            case .file:
                let same = e.stable && type == .typeRegular
                    && (attrs[.size] as? NSNumber)?.int64Value == e.size
                    && (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 == e.mtime
                if same {
                    do { try fm.removeItem(atPath: e.path) } catch { keep(e.path); errors.append(error.localizedDescription) }
                } else {
                    keep(e.path)
                }
            case .link:
                if type == .typeSymbolicLink, (try? fm.destinationOfSymbolicLink(atPath: e.path)) == e.link {
                    do { try fm.removeItem(atPath: e.path) } catch { keep(e.path); errors.append(error.localizedDescription) }
                } else {
                    keep(e.path)
                }
            case .directory:
                guard type == .typeDirectory else { keep(e.path); continue }
                dropDSStore(in: e.path)
                if !isKept(under: e.path) {
                    if ((try? fm.contentsOfDirectory(atPath: e.path)) ?? ["?"]).isEmpty, removeEmptyDirectory(e.path) { continue }
                    keep(e.path)
                }
            }
        }
        if contentsOnly {
            for path in paths where RsyncCommand.isDirectory(path) { dropDSStore(in: path) }
        }
        guard !kept.isEmpty else { return nil }
        let sample = kept.prefix(3).map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
        return L("Zdroj sa nezmazal celý – ostalo \(kept.count) položiek, ktoré sa počas prenosu zmenili alebo sa neprenášali (napr. \(sample)). Skopírujte ich znova.")
            + (errors.first.map { " " + $0 } ?? "")
    }

    /// Zmaže prázdny priečinok; nikdy nie priečinok s obsahom.
    private static func removeEmptyDirectory(_ path: String) -> Bool {
        #if os(Windows)
        return WindowsFiles.removeEmptyDirectory(path)
        #else
        return rmdir(path) == 0
        #endif
    }

    private static func removeRemote(host: String, _ paths: [String], contentsOnly: Bool) -> String? {
        let refused = q(L("Zdroj je domovský priečinok alebo koreň servera – nezmazané."))
        let command = paths.map { path in
            // Poistka aj na serveri: cesta, ktorá sa preloží na domovský priečinok alebo „/“, sa nemaže (ani cez odkaz).
            let guardCheck = "r=$(cd -P -- \(q(path)) 2>/dev/null && pwd -P); h=$(cd 2>/dev/null && pwd -P); "
                + "if [ \"$r\" = / ] || { [ -n \"$r\" ] && [ \"$r\" = \"$h\" ]; }; then echo \(refused) >&2; exit 1; fi; "
            let remove = contentsOnly
                ? "cd -- \(q(path)) && for f in * .[!.]* ..?*; do if [ -e \"$f\" ] || [ -L \"$f\" ]; then rm -rf -- \"$f\"; fi; done"
                : "rm -rf -- \(q(path))"
            return "(" + guardCheck + remove + ")"
        }.joined(separator: " && ")
        let c = ssh(host, command)
        let p = Process()
        p.setExact(tool: c.tool, arguments: c.arguments)
        p.environment = c.environment
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return error.localizedDescription }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        return p.terminationStatus == 0 ? nil : (text.split(separator: "\n").last.map(String.init) ?? "ssh \(p.terminationStatus)")
    }
}

enum SSHCopyError: Error {
    case mixedHosts, unsupported, unsafeRemoteRoot

    var message: String {
        switch self {
        case .mixedHosts: return L("Cez SSH sa dá naraz kopírovať len z jedného servera.")
        case .unsupported: return L("Cez SSH sa dá kopírovať len medzi týmto počítačom a serverom.")
        case .unsafeRemoteRoot: return L("Presun zo servera: cesta zdroja je prázdna, domovský priečinok alebo koreň – nič sa neprenieslo ani nezmazalo.")
        }
    }
}

/// Vlastný zápis archívu tar (ustar, dlhé mená cez pax). Systémový tar v macOS ukladá názvy
/// s diakritikou rozložené (NFD) a na Linuxe by vznikli súbory s inými menami; tu idú vždy v NFC.
/// Záznam o tom, čo `TarWriter` zapísal do archívu: po presune sa zmaže len toto a len ak je to stále nezmenené.
final class ArchiveLog {
    enum Kind { case file, link, directory }
    struct Entry {
        var path: String
        var kind: Kind
        var size: Int64 = 0
        var mtime: Double = 0
        var link = ""
        /// Súbor sa počas čítania nezmenil (veľkosť ani čas) a do archívu prišiel celý.
        var stable = true
    }
    var entries: [Entry] = []
}

struct TarWriter {
    let excludes: [String]
    let write: (Data) throws -> Void
    var log: ArchiveLog?

    /// Koreň archívu: lokálna cesta a meno, pod ktorým sa uloží.
    static func roots(_ sources: [String], contentsOnly: Bool) -> [(path: String, name: String)] {
        var result: [(String, String)] = []
        for source in sources {
            let clean = source.count > 1 && source.hasSuffix("/") ? String(source.dropLast()) : source
            if contentsOnly && RsyncCommand.isDirectory(clean) {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: clean)) ?? []
                for name in names.sorted() { result.append(((clean as NSString).appendingPathComponent(name), name)) }
            } else {
                result.append((clean, (clean as NSString).lastPathComponent))
            }
        }
        return result
    }

    func archive(_ roots: [(path: String, name: String)]) throws {
        for root in roots { try add(root.path, as: root.name.precomposedStringWithCanonicalMapping) }
        try write(Data(count: 1024))
    }

    private func excluded(_ name: String) -> Bool {
        excludes.contains { Platform.glob($0, name) }
    }

    private func add(_ path: String, as name: String) throws {
        guard !excluded((name as NSString).lastPathComponent) else { return }
        let fm = FileManager.default
        let attrs = try fm.attributesOfItem(atPath: path)
        let type = attrs[.type] as? FileAttributeType
        let mode = (attrs[.posixPermissions] as? Int) ?? 0o644
        let mtimeExact = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let mtime = Int(mtimeExact)
        switch type {
        case .typeDirectory?:
            try header(name + "/", type: "5", mode: mode, size: 0, mtime: mtime)
            for child in try fm.contentsOfDirectory(atPath: path).sorted() {
                try add((path as NSString).appendingPathComponent(child),
                        as: name + "/" + child.precomposedStringWithCanonicalMapping)
            }
            log?.entries.append(.init(path: path, kind: .directory))
        case .typeSymbolicLink?:
            let target = try fm.destinationOfSymbolicLink(atPath: path)
            try header(name, type: "2", mode: mode, size: 0, mtime: mtime, link: target.precomposedStringWithCanonicalMapping)
            log?.entries.append(.init(path: path, kind: .link, link: target))
        case .typeRegular?:
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            try header(name, type: "0", mode: mode, size: size, mtime: mtime)
            let handle = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
            defer { try? handle.close() }
            var written: Int64 = 0
            while written < size, let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
                let part = chunk.prefix(Int(min(Int64(chunk.count), size - written)))
                try write(part)
                written += Int64(part.count)
            }
            // Súbor sa počas čítania skrátil: doplniť nulami, aby archív sedel s hlavičkou.
            if written < size { try write(Data(count: Int(size - written))) }
            let pad = Int((512 - size % 512) % 512)
            if pad > 0 { try write(Data(count: pad)) }
            // Zmenil sa počas čítania (narástol, skrátil sa, prepísal)? Potom ho po presune nemažeme.
            let after = try? fm.attributesOfItem(atPath: path)
            let stable = written == size && (after?[.size] as? NSNumber)?.int64Value == size
                && (after?[.modificationDate] as? Date)?.timeIntervalSince1970 == mtimeExact
            log?.entries.append(.init(path: path, kind: .file, size: size, mtime: mtimeExact, stable: stable))
        default:
            return // zariadenia, rúry a sokety sa neprenášajú
        }
    }

    private static func octal(_ value: Int64, _ width: Int) -> [UInt8] {
        let text = String(value, radix: 8)
        let padded = String(repeating: "0", count: max(0, width - 1 - text.count)) + text
        return Array(padded.utf8.suffix(width - 1)) + [0]
    }

    private func header(_ name: String, type: Character, mode: Int, size: Int64, mtime: Int, link: String = "") throws {
        var nameField = Array(name.utf8)
        var prefixField: [UInt8] = []
        var pax: [String: String] = [:]
        if nameField.count > 100 {
            // ustar: prefix (155) + "/" + meno (100); inak pax.
            let bytes = nameField
            if let split = bytes.indices.reversed().first(where: { bytes[$0] == 0x2F && $0 <= 155 && bytes.count - $0 - 1 <= 100 && $0 > 0 }) {
                prefixField = Array(bytes[..<split])
                nameField = Array(bytes[(split + 1)...])
            } else {
                pax["path"] = name
                nameField = Array(nameField.prefix(100))
            }
        }
        var linkField = Array(link.utf8)
        if linkField.count > 100 { pax["linkpath"] = link; linkField = Array(linkField.prefix(100)) }
        if size > 0o77777777777 { pax["size"] = String(size) }
        if !pax.isEmpty {
            var body = ""
            for (key, value) in pax.sorted(by: { $0.key < $1.key }) {
                let rest = " \(key)=\(value)\n"
                var length = rest.utf8.count + 1
                while String(length).count + rest.utf8.count != length { length += 1 }
                body += "\(length)\(rest)"
            }
            let data = Data(body.utf8)
            try block(name: Array("PaxHeader".utf8), prefix: [], type: "x", mode: 0o644,
                      size: Int64(data.count), mtime: mtime, link: [])
            try write(data + Data(count: (512 - data.count % 512) % 512))
        }
        try block(name: nameField, prefix: prefixField, type: type, mode: mode,
                  size: size > 0o77777777777 ? 0 : size, mtime: mtime, link: linkField)
    }

    private func block(name: [UInt8], prefix: [UInt8], type: Character, mode: Int, size: Int64, mtime: Int,
                       link: [UInt8]) throws {
        var h = [UInt8](repeating: 0, count: 512)
        func put(_ bytes: [UInt8], _ at: Int, _ max: Int) {
            for (i, b) in bytes.prefix(max).enumerated() { h[at + i] = b }
        }
        put(name, 0, 100)
        put(Self.octal(Int64(mode & 0o7777), 8), 100, 8)
        put(Self.octal(0, 8), 108, 8)
        put(Self.octal(0, 8), 116, 8)
        put(Self.octal(size, 12), 124, 12)
        put(Self.octal(Int64(mtime), 12), 136, 12)
        put(Array(repeating: 0x20, count: 8), 148, 8)
        h[156] = type.asciiValue ?? 0x30
        put(link, 157, 100)
        put(Array("ustar\u{0}00".utf8), 257, 8)
        put(prefix, 345, 155)
        let sum = h.reduce(0) { $0 + Int($1) }
        put(Array(String(format: "%06o", sum).utf8) + [0, 0x20], 148, 8)
        try write(Data(h))
    }
}

/// Sťahovanie cez ssh+tar: server (napadnutý alebo cudzí) môže do archívu pridať aj položky, o ktoré sa
/// nežiadalo, napr. `./.zshrc` pri sťahovaní do domovského priečinka, alebo `./` s inými právami.
/// Rsync také nepýtané názvy sám odmietne, tar nie – a vzory pre tar nespoľahlivo porovnávajú diakritiku
/// (tar na macOS ukladá názvy rozložené, NFD). Preto tar rozbalí všetko do skrytého priečinka v cieli
/// a do cieľa sa presunú len položky s požadovaným názvom (porovnanie v Swifte nehľadí na tvar Unicode).
/// Ostatné sa zahodia spolu s dočasným priečinkom.
struct Staging {
    let destination: String
    let names: [String]
    let folder: String

    init(destination: String, names: [String]) {
        self.destination = destination
        self.names = names
        folder = (destination as NSString).appendingPathComponent(".rsc-download-" + UUID().uuidString)
    }

    func create() -> String? {
        do {
            try FileManager.default.createDirectory(atPath: destination, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func finish(_ ok: Bool) -> String? {
        let fm = FileManager.default
        defer { try? fm.removeItem(atPath: folder) }
        guard ok else { return nil }
        do {
            // Porovnáva sa bez ohľadu na zloženie znakov s dĺžňami (tar aj disk ich môžu zapísať rozložené).
            func key(_ name: String) -> String { name.precomposedStringWithCanonicalMapping }
            let wanted = Set(names.map(key))
            var arrived = Set<String>()
            for name in try fm.contentsOfDirectory(atPath: folder) where wanted.contains(key(name)) && name != "." && name != ".." {
                try Staging.merge((folder as NSString).appendingPathComponent(name),
                                  into: (destination as NSString).appendingPathComponent(name))
                arrived.insert(key(name))
            }
            // Čo neprišlo pod pýtaným názvom (napr. názov, ktorý tento systém nevie zapísať), sa nepovažuje
            // za prenesené – inak by presun zmazal na serveri položku, ktorá v cieli nie je.
            let missing = names.filter { !arrived.contains(key($0)) }.sorted()
            return missing.isEmpty ? nil : L("Tieto položky sa nepodarilo uložiť pod ich názvom: \(missing.prefix(5).joined(separator: ", "))")
        } catch {
            return error.localizedDescription
        }
    }

    /// Presun ako pri rozbalení tar-om: priečinok sa zlúči s existujúcim, súbor prepíše existujúci súbor.
    /// Existujúci priečinok sa súborom nenahradí (ani naopak) a cez odkaz v cieli sa nezapisuje.
    static func merge(_ source: String, into target: String) throws {
        let fm = FileManager.default
        let sourceType = try fm.attributesOfItem(atPath: source)[.type] as? FileAttributeType
        guard let targetType = (try? fm.attributesOfItem(atPath: target))?[.type] as? FileAttributeType else {
            try fm.moveItem(atPath: source, toPath: target)
            return
        }
        if sourceType == .typeDirectory, targetType == .typeDirectory {
            for name in try fm.contentsOfDirectory(atPath: source) {
                try merge((source as NSString).appendingPathComponent(name), into: (target as NSString).appendingPathComponent(name))
            }
            return
        }
        guard sourceType != .typeDirectory, targetType != .typeDirectory else {
            let name = (target as NSString).lastPathComponent
            throw NSError(domain: "RsyncCommander", code: 1, userInfo: [NSLocalizedDescriptionKey:
                L("Priečinok a súbor s rovnakým názvom: \(name)")])
        }
        try fm.removeItem(atPath: target)
        try fm.moveItem(atPath: source, toPath: target)
    }
}
