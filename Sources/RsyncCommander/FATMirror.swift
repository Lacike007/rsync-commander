// Zrkadlenie na miestny disk FAT32 alebo exFAT (len macOS).
//
// Systém na týchto diskoch ukladá mená zložene (NFC), vypisuje ich rozložene (NFD) a zmazať dovolí položku len pod tým
// zápisom, pod akým ju videl prvýkrát. rsync s --delete preto niektoré položky navyše nezmaže (a tvrdí, že je hotovo),
// iné zmaže a hneď znova skopíruje a overenie hlási rozdiely (aj kvôli súborom „._“). Preto tu rsync kopíruje BEZ --delete
// a položky navyše maže appka: zoznam dá rsync skúšobným behom s --delete (rovnaké filtre), ku každej sa overí, že v zdroji
// naozaj nie je, a až potom sa zmaže (alebo presunie do verzií).
#if os(macOS)
import Foundation

enum FATMirror {
    // MARK: - Kedy sa použije

    /// nil = táto úloha ide týmto spôsobom; inak dôvod, prečo ostáva pri rsync --delete ("" = netýka sa jej).
    static func obstacle(_ o: JobOptions) -> String? {
        guard o.mode == .mirror, o.viaSSH != true, o.viaMac != true, RemoteLocation(o.destination) == nil,
              !RsyncCommand.isRemote(o.destination), isOnFAT(RsyncCommand.normalizedDestination(o.destination)) else { return "" }
        if o.sources.contains(where: { RemoteLocation($0) != nil || RsyncCommand.isRemote($0) }) { return L("zdroj na serveri") }
        if o.filesFromPath != nil { return "--files-from" }
        if o.linkDest != nil { return "--link-dest" }
        for source in o.sources {
            let last = parts(source).last ?? ""
            if last.isEmpty || last == "." || last == ".." { return L("zdroj „\(source)“") }
        }
        let words = RsyncCommand.splitArguments(o.extraArgs)
        if let word = unsupportedExtra(words) { return word }
        return nil
    }

    static func isOnFAT(_ path: String) -> Bool {
        var current = path
        while current.utf8.count > 1, DiskBackup.type(current) == nil { current = (current as NSString).deletingLastPathComponent }
        return DiskBackup.isFAT(current)
    }

    private static let flagWords: Set<String> = [
        "--cvs-exclude", "--progress", "--stats", "--compress", "--checksum", "--xattrs", "--size-only", "--verbose",
        "--human-readable", "--itemize-changes", "--partial", "--no-partial", "--whole-file", "--inplace",
    ]
    private static let valueWords: Set<String> = [
        "--exclude", "--include", "--filter", "-f", "--exclude-from", "--include-from", "--max-size", "--min-size",
        "--max-delete", "--bwlimit", "--timeout", "--modify-window",
    ]

    /// Prvá voľba navyše, pri ktorej sa nedá zaručiť, že zoznam na mazanie a kopírovanie sedia (napr. --delete-excluded,
    /// --relative, --keep-dirlinks, --dry-run). Povolené sú len filtre, limity a voľby bez vplyvu na to, čo sa maže.
    static func unsupportedExtra(_ words: [String]) -> String? {
        var i = 0
        while i < words.count {
            let word = words[i]
            i += 1
            if flagWords.contains(word) { continue }
            if valueWords.contains(word) { i += 1; continue }
            if valueWords.contains(where: { $0.hasPrefix("--") && word.hasPrefix($0 + "=") }) { continue }
            if word.hasPrefix("-f"), word.count > 2 { continue }
            if word.hasPrefix("-"), !word.hasPrefix("--"), word.count > 1, word.dropFirst().allSatisfy({ "vhzcXECW".contains($0) }) { continue }
            return word
        }
        return nil
    }

    static func maxDelete(_ extraArgs: String) -> Int? {
        let words = RsyncCommand.splitArguments(extraArgs)
        var result: Int?
        for (i, word) in words.enumerated() {
            if word.hasPrefix("--max-delete=") { result = Int(word.dropFirst(13)) }
            if word == "--max-delete", i + 1 < words.count { result = Int(words[i + 1]) }
        }
        return result.flatMap { $0 >= 0 ? $0 : nil }
    }

    // MARK: - Argumenty

    /// Argumenty kopírovania a overenia: to isté bez --delete a --max-delete (cesty za „--“ ostávajú nedotknuté).
    static func withoutDelete(_ args: [String]) -> [String] {
        let end = args.firstIndex(of: "--") ?? args.endIndex
        var out: [String] = []
        var i = 0
        while i < end {
            if args[i] == "--max-delete" { i += 2; continue }
            if args[i] != "--delete" && !args[i].hasPrefix("--max-delete=") { out.append(args[i]) }
            i += 1
        }
        return out + args[end...]
    }

    /// Skúšobný výpis s --delete z argumentov overenia: bez kontrolných súčtov, jeden riadok „%i %n“ na položku.
    static func listingArguments(_ verify: [String]) -> [String] {
        let end = verify.firstIndex(of: "--") ?? verify.endIndex
        var out = verify[..<end].filter { !["--checksum", "-c", "--itemize-changes", "--progress", "--stats"].contains($0) }
        out = withoutDelete(out) + ["--delete", "--out-format=%i %n"]
        return out + verify[end...]
    }

    /// Obe formy diakritiky (zložená, rozložená); pri mene bez nej len jedna. Porovnáva sa po bajtoch.
    static func forms(_ text: String) -> [String] {
        var list = [text]
        for other in [text.precomposedStringWithCanonicalMapping, text.decomposedStringWithCanonicalMapping]
        where !list.contains(where: { $0.utf8.elementsEqual(other.utf8) }) {
            list.append(other)
        }
        return list
    }

    /// Filtre zdvojené pre oba zápisy diakritiky: cieľ vypisuje mená rozložene, vzor býva zložený – bez toho by sa
    /// vylúčená položka v cieli zmazala. `list` prepíše súbor so vzormi do dočasného a vráti jeho cestu.
    static func doubledFilters(_ args: [String], list: (String) -> String?) -> [String] {
        let end = args.firstIndex(of: "--") ?? args.endIndex
        var out: [String] = []
        var i = 0
        while i < end {
            let word = args[i]
            i += 1
            if ["--exclude", "--include", "--filter", "-f"].contains(word), i < end {
                for form in forms(args[i]) { out += [word, form] }
                i += 1
            } else if ["--exclude-from", "--include-from"].contains(word), i < end {
                out += [word, list(args[i]) ?? args[i]]
                i += 1
            } else if let prefix = ["--exclude-from=", "--include-from="].first(where: { word.hasPrefix($0) }) {
                let path = String(word.dropFirst(prefix.count))
                out.append(prefix + (list(path) ?? path))
            } else if let prefix = ["--exclude=", "--include=", "--filter=", "-f"].first(where: { word.hasPrefix($0) && word.count > $0.count }) {
                out += forms(String(word.dropFirst(prefix.count))).map { prefix + $0 }
            } else {
                out.append(word)
            }
        }
        return out + args[end...]
    }

    // MARK: - Výpis rsyncu

    struct Entry: Equatable {
        var deleting: Bool
        /// „f“, „d“, „L“ (pri položkách na prenos); „c“ na začiatku = odkaz sa nahradí.
        var flags: String
        var name: String
        /// Meno tak, ako ho rsync vypísal (s \#ooo), do výpisu a denníka.
        var shown: String
    }

    /// rsync píše nevypísateľné bajty ako \#ooo (aj spätnú lomku pred „#“), takže sa dekóduje všetko.
    static func decode(_ bytes: [UInt8]) -> [UInt8] {
        var out: [UInt8] = []
        var i = 0
        func octal(_ b: UInt8) -> Int? { (48...55).contains(b) ? Int(b - 48) : nil }
        while i < bytes.count {
            if bytes[i] == 92, i + 4 < bytes.count, bytes[i + 1] == 35,
               let a = octal(bytes[i + 2]), a < 4, let b = octal(bytes[i + 3]), let c = octal(bytes[i + 4]) {
                out.append(UInt8(a << 6 | b << 3 | c))
                i += 5
            } else {
                out.append(bytes[i])
                i += 1
            }
        }
        return out
    }

    /// Riadok výpisu „%i %n“. Šírka %i je pevná (moderný rsync 11 znakov, od Applu 9), meno smie začínať medzerou.
    static func parse(_ line: [UInt8], modern: Bool) -> Entry? {
        let deleting = line.starts(with: Array("*deleting".utf8))
        let start: Int
        var flags = ""
        if deleting {
            start = modern ? 12 : 10
        } else {
            guard let space = line.firstIndex(of: 32), space >= 9, space <= 12,
                  "<>ch.".utf8.contains(line[0]), "fdLDS".utf8.contains(line[1]) else { return nil }
            flags = String(decoding: line[..<space], as: UTF8.self)
            start = space + 1
        }
        guard line.count > start else { return nil }
        var raw = Array(line[start...])
        let shown = RsyncCommand.decodeOutput(Data(raw))
        if raw.last == 47 { raw.removeLast() }
        guard let name = String(bytes: decode(raw), encoding: .utf8), !name.isEmpty else { return nil }
        return Entry(deleting: deleting, flags: flags, name: name, shown: shown)
    }

    // MARK: - Mená a cesty

    /// Pozri VersionRuns.nameKey.
    static func key(_ name: String) -> String { VersionRuns.nameKey(name) }

    /// Delí po bajtoch „/“: meno začínajúce spojovacím znakom sa nesmie zliať s lomkou do jedného písmena.
    static func parts(_ path: String) -> [String] {
        var list = path.utf8.split(separator: 47, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
        while list.count > 1, list.last == "" { list.removeLast() }
        return list
    }

    /// Cesta z výpisu smie viesť len dovnútra cieľa.
    static func safeParts(_ relative: String) -> [String]? {
        let list = parts(relative)
        return list.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.utf8.contains(0) } ? list : nil
    }

    private static func info(_ path: String) -> stat? {
        var s = stat()
        return lstat(path, &s) == 0 ? s : nil
    }

    private static func isDir(_ s: stat?) -> Bool { s.map { $0.st_mode & S_IFMT == S_IFDIR } ?? false }

    /// Mená v priečinku presne po bajtoch; chyba čítania vyhodí výnimku (nič sa potom nemaže).
    static func names(_ folder: String) throws -> [String] {
        guard let dir = opendir(folder) else { throw Failure(folder) }
        defer { closedir(dir) }
        var list: [String] = []
        errno = 0
        while let entry = readdir(dir) {
            let name = withUnsafeBytes(of: entry.pointee.d_name) { String(decoding: $0.prefix(Int(entry.pointee.d_namlen)), as: UTF8.self) }
            if name != "." && name != ".." { list.append(name) }
            errno = 0
        }
        if errno != 0 { throw Failure(folder) }
        return list
    }

    struct Failure: Error {
        let path: String
        init(_ path: String) { self.path = path }
    }

    // MARK: - Je to v zdroji?

    /// Poistka nezávislá od rsyncu: položka, ktorá v zdroji pod rovnakým menom (bez ohľadu na zápis a veľkosť písmen) je,
    /// alebo je to ten istý súbor, aký by v cieli otvorilo meno zo zdroja, sa nikdy nemaže. Každý priečinok zdroja sa
    /// číta najviac raz a cez odkazy sa nejde.
    final class SourceIndex {
        private let contents: Bool
        private let destination: String
        /// Priamo v cieli: meno → cesta v zdroji.
        private var top: [String: [String]] = [:]
        private var topNames: [String] = []
        private var folders: [String: [String: [String]]] = [:]
        private var inodes: [String: Set<UInt64>] = [:]

        init(sources: [String], contentsOnly: Bool, destination: String) throws {
            contents = contentsOnly
            self.destination = destination
            for source in sources {
                var path = source
                while path.utf8.count > 1, path.hasSuffix("/") { path.removeLast() }
                if contentsOnly, RsyncCommand.isDirectory(path) {
                    let real = DiskBackup.realFolder(path)
                    for name in try FATMirror.names(real) { add(name, real + "/" + name) }
                } else {
                    guard FATMirror.info(path) != nil else { throw Failure(path) }
                    add(FATMirror.parts(path).last ?? "", path)
                }
            }
        }

        private func add(_ name: String, _ path: String) {
            top[FATMirror.key(name), default: []].append(path)
            topNames.append(name)
        }

        private func children(_ folder: String) throws -> [String: [String]] {
            if let known = folders[folder] { return known }
            var map: [String: [String]] = [:]
            for name in try FATMirror.names(folder) { map[FATMirror.key(name), default: []].append(name) }
            folders[folder] = map
            return map
        }

        func contains(_ list: [String]) throws -> Bool {
            var found = top[FATMirror.key(list[0])] ?? []
            // Bez „obsahu“ rsync maže len vnútri prenášaných priečinkov; iná položka hore sa preto nikdy nemaže.
            if !contents && (found.isEmpty || list.count == 1) { return true }
            var siblings = topNames
            for (depth, part) in list.enumerated().dropFirst() {
                var next: [String] = []
                var names: [String] = []
                for folder in found where FATMirror.isDir(FATMirror.info(folder)) {
                    let map = try children(folder)
                    next += (map[FATMirror.key(part)] ?? []).map { folder + "/" + $0 }
                    if depth == list.count - 1 { names += map.values.flatMap { $0 } }
                }
                siblings = names
                found = next
                if found.isEmpty && depth < list.count - 1 { return false }
            }
            if !found.isEmpty { return true }
            let parent = ([destination] + list.dropLast()).joined(separator: "/")
            if inodes[parent] == nil {
                inodes[parent] = Set(siblings.compactMap { FATMirror.info(parent + "/" + $0).map { UInt64($0.st_ino) } })
            }
            guard let own = FATMirror.info(parent + "/" + list[list.count - 1]) else { return false }
            return inodes[parent]?.contains(UInt64(own.st_ino)) == true
        }
    }

    // MARK: - Mazanie

    /// Cesta v cieli, ktorej všetky priečinky po ňu sú skutočné priečinky (nie odkazy); inak nil.
    static func target(_ destination: String, _ list: [String]) -> String? {
        var path = destination
        for part in list.dropLast() {
            path += "/" + part
            guard isDir(info(path)) else { return nil }
        }
        return path + "/" + list[list.count - 1]
    }

    enum Removal { case done, gone, notEmpty, failed }

    /// Zmaže jeden súbor, odkaz alebo prázdny priečinok; s verziami ho tam presunie.
    static func remove(destination: String, _ list: [String], versions: String?) -> Removal {
        guard let path = target(destination, list) else { return info(destination) == nil ? .failed : .gone }
        guard let item = info(path) else { return .gone }
        var backup: String?
        if let versions {
            var folder = destination
            let above = parts(versions) + list.dropLast()
            for part in above {
                folder += "/" + part
                if info(folder) == nil, mkdir(folder, 0o755) != 0 { return .failed }
                guard isDir(info(folder)) else { return .failed }
            }
            backup = folder + "/" + list[list.count - 1]
        }
        if isDir(item) {
            guard let inside = try? names(path) else { return .failed }
            if !inside.isEmpty { return .notEmpty }
            if let backup, info(backup) == nil, mkdir(backup, 0o755) != 0 { return .failed }
            return DiskBackup.remove(path) { Foundation.rmdir($0) } ? .done : .failed
        }
        if let backup {
            let folder = (path as NSString).deletingLastPathComponent
            for form in forms(list[list.count - 1]) where rename(folder + "/" + form, backup) == 0 { return .done }
            return .failed
        }
        return DiskBackup.remove(path, unlink) ? .done : .failed
    }

    // MARK: - Krok úlohy

    enum Purpose {
        /// Pred kopírovaním: len to, čo stojí v ceste položke iného druhu (priečinok × súbor × odkaz).
        case beforeCopy
        /// Po úspešnom kopírovaní: všetko navyše.
        case afterCopy
        /// Nanečisto a overenie: len vypísať.
        case list
    }

    struct Outcome {
        var items: [String] = []
        var failure: String?
        /// --max-delete zastavil mazanie.
        var limited = false
        /// Zoznam položiek navyše sa nedal celý získať: nič sa nezmazalo.
        var unlisted = false
    }

    /// Jeden výpis a mazanie mimo hlavného vlákna. `report` a `done` prídu na hlavnom vlákne; `done` raz a po zrušení nie.
    final class Step: @unchecked Sendable {
        private let lock = NSLock()
        private var cancelledFlag = false
        private var pausedFlag = false
        private var finished = false
        private var process: Process?
        private var timer: DispatchSourceTimer?
        private var probeStarted: Date?

        private let options: JobOptions
        private let tool: RsyncTool
        private let arguments: [String]
        private let purpose: Purpose
        private let budget: Int?

        /// `arguments` sú argumenty overenia tej istej úlohy, `budget` = koľko ešte dovoľuje --max-delete.
        init(options: JobOptions, tool: RsyncTool, arguments: [String], purpose: Purpose, budget: Int?) {
            self.options = options
            self.tool = tool
            self.arguments = arguments
            self.purpose = purpose
            self.budget = budget
        }

        private var cancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelledFlag
        }

        func cancel() {
            lock.lock()
            cancelledFlag = true
            let running = process
            lock.unlock()
            if let running, running.isRunning {
                kill(running.processIdentifier, SIGCONT)
                running.terminate()
            }
            timer?.cancel()
        }

        func setPaused(_ on: Bool) {
            lock.lock()
            pausedFlag = on
            let running = process
            lock.unlock()
            if let running, running.isRunning { kill(running.processIdentifier, on ? SIGSTOP : SIGCONT) }
        }

        private func waitWhilePaused() {
            while true {
                lock.lock()
                let wait = pausedFlag && !cancelledFlag
                lock.unlock()
                if !wait { return }
                Thread.sleep(forTimeInterval: 0.05)
            }
        }

        func run(report: @escaping (String) -> Void, done: @escaping (Outcome) -> Void) {
            let finish: (Outcome) -> Void = { outcome in
                DispatchQueue.main.async { [self] in
                    guard !finished, !cancelled else { return }
                    finished = true
                    timer?.cancel()
                    done(outcome)
                }
            }
            watch(done: done)
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                finish(work { line in DispatchQueue.main.async { [self] in if !cancelled { report(line) } } })
            }
        }

        /// Disk, ktorý prestal odpovedať, zastaví volanie v jadre systému: úloha sa vzdá a nič ďalšie sa nezmaže.
        private func watch(done: @escaping (Outcome) -> Void) {
            let destination = RsyncCommand.normalizedDestination(options.destination), sources = options.sources
            let timer = DispatchSource.makeTimerSource(queue: .main)
            timer.schedule(deadline: .now() + 5, repeating: 5)
            timer.setEventHandler { [weak self] in
                guard let self else { return }
                self.lock.lock()
                let started = self.probeStarted
                if started == nil { self.probeStarted = Date() }
                self.lock.unlock()
                if let started {
                    guard Date().timeIntervalSince(started) > 60, !self.finished else { return }
                    self.finished = true
                    self.cancel()
                    done(Outcome(failure: L("Disk neodpovedá – v cieli sa už nič ďalšie nezmazalo.")))
                    return
                }
                DispatchQueue.global(qos: .utility).async {
                    for path in sources + [destination] { _ = FATMirror.info(path + "/.") }
                    self.lock.lock()
                    self.probeStarted = nil
                    self.lock.unlock()
                }
            }
            timer.resume()
            self.timer = timer
        }

        private func listing() -> (status: Int32, lines: [[UInt8]])? {
            var temporary: [URL] = []
            defer { temporary.forEach { try? FileManager.default.removeItem(at: $0) } }
            let args = FATMirror.doubledFilters(FATMirror.listingArguments(arguments)) { path in
                guard let data = FileManager.default.contents(atPath: path) else { return nil }
                let lines = String(decoding: data, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-fat-\(UUID().uuidString).txt")
                guard (try? Data(lines.flatMap(FATMirror.forms).joined(separator: "\n").utf8).write(to: url)) != nil else { return nil }
                temporary.append(url)
                return url.path
            }
            let p = Process()
            p.setExact(tool: tool.path, arguments: args)
            let out = Pipe()
            p.standardOutput = out
            p.standardError = FileHandle.nullDevice
            p.standardInput = FileHandle.nullDevice
            lock.lock()
            if cancelledFlag || (try? p.run()) == nil {
                lock.unlock()
                return nil
            }
            process = p
            if pausedFlag { kill(p.processIdentifier, SIGSTOP) }
            lock.unlock()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            lock.lock()
            process = nil
            lock.unlock()
            return (p.terminationStatus, data.split(separator: 10).map { Array($0) })
        }

        /// Cieľ a zdroje ostali tie isté (disk sa nevymenil ani nezmizol).
        private static func identity(_ paths: [String]) -> [String] {
            paths.map { path in
                var s = stat()
                return stat(path, &s) == 0 ? "\(s.st_dev):\(s.st_ino)" : "-"
            }
        }

        private func work(report: (String) -> Void) -> Outcome {
            var destination = RsyncCommand.normalizedDestination(options.destination)
            while destination.utf8.count > 1, destination.hasSuffix("/") { destination.removeLast() }
            // Nanečisto do priečinka, ktorý ešte nie je: nie je čo mazať.
            guard FATMirror.info(destination) != nil else {
                return purpose == .list ? Outcome() : Outcome(failure: L("Cieľ zmizol – nič sa nezmazalo."))
            }
            let watched = [destination] + options.sources
            let before = Self.identity(watched)
            let unchanged = { Self.identity(watched) == before && DiskBackup.isFAT(destination) }
            guard let listed = listing() else { return Outcome(failure: L("rsync sa nepodarilo spustiť: \("--delete --dry-run")")) }
            // Niečo sa nedalo prečítať (23): pred kopírovaním sa nič nemaže, ale kopíruje sa; rsync potom ohlási neúplný prenos.
            if listed.status == 23, purpose == .beforeCopy { return Outcome(unlisted: true) }
            guard listed.status == 0 else {
                return Outcome(failure: L("Zoznam položiek navyše sa nepodarilo celý získať (rsync \(Int(listed.status))) – nič sa nezmazalo."))
            }
            let entries = listed.lines.compactMap { FATMirror.parse($0, modern: tool.isModern) }
            var chosen: [(parts: [String], shown: String)] = []
            var versions: String?
            if let dir = options.backupDir, JobOptions.isSafeBackupDir(dir) { versions = dir }
            let reserved = Set([versions.map { FATMirror.parts($0)[0] }, DiskBackup.tempFolder].compactMap { $0 }.map(FATMirror.key))
            do {
                let source = try SourceIndex(sources: options.sources, contentsOnly: options.contentsOnly, destination: destination)
                var extras: [(parts: [String], shown: String)] = []
                for entry in entries where entry.deleting {
                    waitWhilePaused()
                    if cancelled { return Outcome() }
                    guard let list = FATMirror.safeParts(entry.name), !reserved.contains(FATMirror.key(list[0])),
                          try !source.contains(list) else { continue }
                    extras.append((list, entry.shown))
                }
                var clashes: [String: [String]] = [:]
                let keep = options.ignoreExisting == true
                if purpose == .beforeCopy || keep {
                    for entry in entries where !entry.deleting {
                        let flags = Array(entry.flags.utf8)
                        guard flags.count > 2, let list = FATMirror.safeParts(entry.name), !reserved.contains(FATMirror.key(list[0])),
                              let path = FATMirror.target(destination, list), let item = FATMirror.info(path) else { continue }
                        let have = item.st_mode & S_IFMT
                        let want = flags[1]
                        let replaced = (want == UInt8(ascii: "f") && have != S_IFREG) || (want == UInt8(ascii: "d") && have != S_IFDIR)
                            || (want == UInt8(ascii: "L") && (have != S_IFLNK || flags[0] == UInt8(ascii: "c")))
                        if replaced { clashes[list.joined(separator: "/")] = list }
                    }
                }
                // „Preskočiť existujúce“: položka iného druhu na mieste položky zdroja ostáva aj s obsahom (ako pri rsyncu).
                if keep {
                    let kept = Set(clashes.values.map { $0.map(FATMirror.key).joined(separator: "/") })
                    extras.removeAll { extra in
                        let names = extra.parts.map(FATMirror.key)
                        return (1...names.count).contains { kept.contains(names.prefix($0).joined(separator: "/")) }
                    }
                    clashes = [:]
                }
                // „._meno“ sú údaje systému o súbore vedľa: samy osebe sa nehlásia ani nemažú, len spolu s priečinkom.
                let folders = Set(extras.map { $0.parts.joined(separator: "/") }).union(clashes.keys)
                extras.removeAll { $0.parts.last!.hasPrefix("._") && !folders.contains($0.parts.dropLast().joined(separator: "/")) }
                if purpose == .beforeCopy {
                    chosen = extras.filter { extra in (1..<max(1, extra.parts.count)).contains { clashes[extra.parts.prefix($0).joined(separator: "/")] != nil } }
                    chosen += clashes.map { ($0.value, $0.key) }.filter { item in !chosen.contains { $0.parts == item.0 } }
                } else {
                    chosen = extras
                }
            } catch let failure as Failure {
                return Outcome(failure: L("Zdroj sa nepodarilo celý prečítať (\(failure.path)) – nič sa nezmazalo."))
            } catch {
                return Outcome(failure: L("Zdroj sa nepodarilo celý prečítať (\("?")) – nič sa nezmazalo."))
            }
            // Najprv najhlbšie, aby sa priečinok vyprázdnil skôr, než príde na rad.
            chosen.sort { ($0.parts.count, $1.shown) > ($1.parts.count, $0.shown) }
            var outcome = Outcome()
            var failed: [String] = []
            for item in chosen {
                if let budget, outcome.items.count >= budget {
                    outcome.limited = true
                    break
                }
                waitWhilePaused()
                if cancelled { return outcome }
                if purpose == .list {
                    outcome.items.append(item.shown)
                    continue
                }
                guard unchanged() else {
                    outcome.failure = L("Disk sa počas prenosu zmenil – v cieli sa už nič ďalšie nezmazalo.")
                    return outcome
                }
                switch FATMirror.remove(destination: destination, item.parts, versions: versions) {
                case .done:
                    outcome.items.append(item.shown)
                    report(item.shown)
                case .gone: break
                case .notEmpty: report("cannot delete non-empty directory: " + item.shown)
                case .failed: failed.append(item.parts.joined(separator: "/"))
                }
            }
            if let first = failed.first {
                let which = failed.count > 1 ? first + " (+\(failed.count - 1))" : first
                outcome.failure = L("V cieli sa nepodarilo zmazať: \(which)")
            }
            return outcome
        }
    }
}

// MARK: - Skúška čistých častí

extension FATMirror {
    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } }
        func bytes(_ a: [String]) -> [[UInt8]] { a.map { Array($0.utf8) } }
        let nfc = "\u{10D}aj", nfd = "c\u{30C}aj"
        expect(bytes(forms(nfc)) == bytes([nfc, nfd]) && bytes(forms(nfd)) == bytes([nfd, nfc]) && forms("plain").count == 1, "zápisy mena")
        expect(key(nfc) == key(nfd) && key("Veľké") == key("veľké") && key("\u{3C2}") == key("\u{3C3}") && key("a") != key("á"), "kľúč mena")
        expect(withoutDelete(["-a", "--delete", "--max-delete=3", "--max-delete", "4", "--", "--delete", "d/"]) == ["-a", "--", "--delete", "d/"],
               "argumenty bez --delete")
        expect(listingArguments(["-a", "--checksum", "--dry-run", "--itemize-changes", "--delete", "--", "s", "d/"])
               == ["-a", "--dry-run", "--delete", "--out-format=%i %n", "--", "s", "d/"], "argumenty zoznamu")
        let doubled = doubledFilters(["--exclude=\(nfc)", "--exclude", "x", "-f", "- \(nfc)", "--exclude-from=/l", "--", "--exclude=\(nfc)"]) { $0 + "2" }
        expect(bytes(doubled) == bytes(["--exclude=\(nfc)", "--exclude=\(nfd)", "--exclude", "x", "-f", "- \(nfc)", "-f", "- \(nfd)",
                                        "--exclude-from=/l2", "--", "--exclude=\(nfc)"]), "zdvojené filtre")
        expect(unsupportedExtra(["-v", "--exclude", "a b", "--max-delete=2", "-zc", "--max-size=1m", "-f- x"]) == nil, "povolené voľby navyše")
        for word in ["--delete-excluded", "--relative", "-R", "-K", "--dry-run", "-n", "-avR", "--iconv=a,b", "--existing", "--backup-dir=x"] {
            expect(unsupportedExtra([word]) == word, "nepovolená voľba \(word)")
        }
        expect(maxDelete("--max-delete=5") == 5 && maxDelete("--max-delete 0 -v") == 0 && maxDelete("-v") == nil, "--max-delete")
        expect(String(decoding: decode(Array(##"a\#012b\#134#012\#304\#215"##.utf8)), as: UTF8.self) == "a\nb\\#012č", "dekódovanie")
        expect(parse(Array("*deleting    medzera/".utf8), modern: true) == Entry(deleting: true, flags: "", name: " medzera", shown: " medzera/"), "mazanie (moderný)")
        expect(parse(Array("*deleting x".utf8), modern: false)?.name == "x", "mazanie (od Applu)")
        expect(parse(Array(">f+++++++++  a b".utf8), modern: true) == Entry(deleting: false, flags: ">f+++++++++", name: " a b", shown: " a b"), "prenos")
        expect(parse(Array("cLc...... s/l".utf8), modern: false)?.flags == "cLc......", "odkaz")
        expect(parse(Array("cannot delete non-empty directory: x".utf8), modern: true) == nil && parse(Array("Number of files: 2".utf8), modern: false) == nil,
               "iné riadky")
        expect(safeParts("a/b") != nil && safeParts("/a") == nil && safeParts("a/../b") == nil && safeParts("a//b") == nil && safeParts(".") == nil,
               "cesta len dovnútra")
        expect(parts("a/\u{301}b").count == 2, "spojovací znak za lomkou")
        return failures
    }
}
#endif
