import Foundation

struct RsyncTool {
    let path: String
    let version: String
    /// rsync 3.1+ (vie --info=progress2). Systémový openrsync / 2.6.9 to nevie.
    let isModern: Bool

    /// Aktuálne používaný rsync. Po doinštalovaní sa dá obnoviť cez `refresh()`.
    static var current: RsyncTool = detect()

    static func refresh() {
        current = detect()
    }

    static func detect() -> RsyncTool {
        var candidates: [String] = []
        if let custom = UserDefaults.standard.string(forKey: "rsyncPath"), !custom.isEmpty {
            candidates.append(custom)
        }
        #if os(Windows)
        // Windows: rsync z MSYS2 pribalený vedľa programu (Platform.bundledToolsDir).
        candidates.append(Platform.tool("rsync", unix: "/usr/bin/rsync"))
        #elseif os(Linux)
        // /app/bin: rsync zostavený v balíku Flatpak (mimo Flatpaku tá cesta neexistuje).
        candidates += ["/app/bin/rsync", "/usr/local/bin/rsync", "/usr/bin/rsync"]
        #else
        candidates += ["/opt/homebrew/bin/rsync", "/usr/local/bin/rsync", "/usr/bin/rsync"]
        #endif
        // Na testovanie správania so vstavaným rsyncom: -forceSystemRsync YES
        if UserDefaults.standard.bool(forKey: "forceSystemRsync") { candidates = ["/usr/bin/rsync"] }

        var fallback: RsyncTool?
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            guard let tool = probe(path) else { continue }
            if tool.isModern { return tool }
            if fallback == nil { fallback = tool }
        }
        return fallback ?? RsyncTool(path: Platform.tool("rsync", unix: "/usr/bin/rsync"), version: "?", isModern: false)
    }

    private static func probe(_ path: String) -> RsyncTool? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["--version"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        // Nie waitUntilExit(): to by na hlavnom vlákne roztočilo slučku udalostí a spustilo
        // iný kód, ktorý môže siahnuť na RsyncTool.current uprostred jeho inicializácie.
        while p.isRunning { Thread.sleep(forTimeInterval: 0.002) }
        let out = String(decoding: data, as: UTF8.self)
        let parsed = parseVersion(out)
        return RsyncTool(path: path, version: parsed.version, isModern: parsed.modern)
    }

    /// Verzia a „moderný“ príznak z výpisu `rsync --version` (aj zo servera, kde rsync nespúšťa tento program).
    static func parseVersion(_ out: String) -> (version: String, modern: Bool) {
        var version = "?"
        var modern = false
        if let re = try? NSRegularExpression(pattern: #"rsync\s+version\s+(\d+)\.(\d+)(\.\d+)?"#),
           let m = re.firstMatch(in: out, range: NSRange(out.startIndex..., in: out)) {
            let ns = out as NSString
            let major = Int(ns.substring(with: m.range(at: 1))) ?? 0
            let minor = Int(ns.substring(with: m.range(at: 2))) ?? 0
            let patch = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : ""
            version = "\(major).\(minor)\(patch)"
            modern = (major > 3 || (major == 3 && minor >= 1)) && !out.contains("openrsync")
        }
        if out.contains("openrsync") { version = "openrsync (\(version))" }
        return (version, modern)
    }
}

extension Process {
    /// Nastaví program a argumenty tak, aby k nemu dorazili presne v tom tvare, v akom sú.
    ///
    /// `Process` prevádza argumenty s diakritikou do rozloženého tvaru Unicode (ě → e + mäkčeň).
    /// Lokálnemu disku je to jedno, ale server s Linuxom má názvy v zloženom tvare a súbor by
    /// nenašiel. Argumenty mimo ASCII preto ideme cez krátky skript, do ktorého sa zapíšu bajt po bajte.
    func setExact(tool: String, arguments: [String]) {
        func plain() {
            executableURL = URL(fileURLWithPath: tool)
            self.arguments = arguments
        }
        func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        #if os(Windows)
        // Programy z MSYS2 (rsync, ssh, sh) čítajú úvodzovky a apostrofy v príkazovom riadku inak, než ich
        // Windows odovzdá: argument `a"b` sa rozpadne, apostrof zmizne. Príkaz preto ide cez skript pre
        // pribalený sh, kde sú argumenty zapísané presne. Skript má meno bez medzier a spúšťa sa
        // z dočasného priečinka, takže jediný argument pre sh je bezpečný.
        guard let tools = Platform.bundledToolsDir, tool.lowercased().hasPrefix(tools.lowercased()),
              FileManager.default.fileExists(atPath: Platform.sh) else {
            plain()
            return
        }
        let name = "rsc-run-\(UUID().uuidString).sh"
        let folder = FileManager.default.temporaryDirectory
        let line = ([Platform.msysPath(tool)] + arguments).map(quote).joined(separator: " ")
        // rm plnou cestou: sh spustený z Windowsu nemá /usr/bin v PATH a skript by po sebe ostal.
        let body = "/usr/bin/rm -f -- \"$0\"\nexec " + line + "\n"
        guard FileManager.default.createFile(atPath: folder.appendingPathComponent(name).path, contents: Data(body.utf8)) else {
            plain()
            return
        }
        executableURL = URL(fileURLWithPath: Platform.sh)
        self.arguments = [name]
        currentDirectoryURL = folder
        return
        #else
        guard arguments.contains(where: { !$0.unicodeScalars.allSatisfy { $0.isASCII } }) else {
            plain()
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-run-\(UUID().uuidString).sh")
        // Skript sa pred spustením programu sám zmaže.
        let script = "#!/bin/sh\nrm -f -- \"$0\"\nexec " + ([tool] + arguments).map(quote).joined(separator: " ") + "\n"
        guard FileManager.default.createFile(atPath: url.path, contents: Data(script.utf8),
                                             attributes: [.posixPermissions: 0o700]) else {
            plain()
            return
        }
        executableURL = URL(fileURLWithPath: "/bin/sh")
        self.arguments = [url.path]
        #endif
    }
}

enum RsyncCommand {
    /// Rovnaké pravidlo ako v rsyncu: vzdialená je cesta, ktorá má dvojbodku skôr než prvú lomku
    /// (alebo začína na rsync://). Všetko ostatné je lokálny súbor, aj keby obsahovalo "::".
    /// rsync:// bez ohľadu na veľkosť písmen – rsync schému porovnáva tak, „RSYNC://“ je tiež démon.
    static func hasDaemonScheme(_ path: String) -> Bool {
        path.prefix(8).lowercased() == "rsync://"
    }

    static func isRemote(_ path: String) -> Bool {
        if hasDaemonScheme(path) { return true }
        if path.hasPrefix("/") || path.hasPrefix("~") || path.hasPrefix(".") { return false }
        if Platform.isLocalDrivePath(path) { return false }
        guard let colon = path.firstIndex(of: ":") else { return false }
        return !path[..<colon].contains("/")
    }

    /// Rsync démon (rsync:// alebo server::modul) – dvojitá dvojbodka musí nasledovať hneď za serverom.
    static func isDaemon(_ path: String) -> Bool {
        if hasDaemonScheme(path) { return true }
        guard isRemote(path), let colon = path.firstIndex(of: ":") else { return false }
        return path[path.index(after: colon)...].hasPrefix(":")
    }

    /// Cesta, ktorá prišla zvonku (schránka, ťahanie myšou), sa smie použiť len vtedy, keď je to
    /// absolútna lokálna cesta alebo `user@server:cesta` s bežným názvom servera. Inak by si ju
    /// rsync či ssh mohli vyložiť ako prepínač.
    static func isSafeExternalPath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.contains("\n"), !path.contains("\0") else { return false }
        if !isRemote(path) { return Platform.isAbsoluteLocal(path) }
        // RemoteLocation prijme len bežný názov servera (SSH.isValidHost).
        return RemoteLocation(path) != nil
    }

    /// Vzdialená adresa, ktorej server nie je bežný názov – napr. začína pomlčkou, takže by si ho
    /// ssh vyložilo ako prepínač. Platí pre každý rsync vrátane adries démona (server::modul).
    static func invalidRemoteHost(in paths: [String]) -> String? {
        paths.first { path in
            guard isRemote(path), !hasDaemonScheme(path), let colon = path.firstIndex(of: ":") else { return false }
            return !SSH.isValidHost(String(path[..<colon]))
        }
    }

    /// Dôvod, pre ktorý sa s týmito cestami nesmie spustiť rsync ani ssh (nadpis a text pre okno), alebo nil.
    static func remoteProblem(in paths: [String], tool: RsyncTool = .current) -> (title: String, message: String)? {
        if let bad = invalidRemoteHost(in: paths) {
            return (L("Neplatná adresa servera"),
                    L("„\(bad)“ nie je platná adresa. Server zadajte ako user@server:/cesta – názov smie obsahovať písmená, číslice, bodky a pomlčky a nesmie pomlčkou začínať."))
        }
        if unsafeRemotePath(in: paths, tool: tool) != nil {
            return (L("Názov so špeciálnymi znakmi"), unsafeRemoteMessage)
        }
        return nil
    }

    static func normalizedDestination(_ raw: String) -> String {
        var dest = raw.trimmingCharacters(in: .whitespaces)
        if let remote = RemoteLocation(dest) {
            // Prázdna cesta je domovský priečinok – "server:/" by bol koreň disku.
            return remote.contentsArgument
        }
        if !isRemote(dest) {
            dest = (dest as NSString).expandingTildeInPath
        }
        if !dest.hasSuffix("/") { dest += "/" }
        return dest
    }

    /// Cieľ ako argument pre rsync: normalizovaný a na Windowse v tvare MSYS2 (`/c/…`), aby
    /// si rsync nevyložil `C:` ako názov servera.
    static func destinationArgument(_ raw: String) -> String {
        let destination = normalizedDestination(raw)
        return isRemote(destination) ? destination : Platform.toolPath(destination)
    }

    static func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    static func sourceArguments(_ options: JobOptions) -> [String] {
        options.sources.map { src in
            if let remote = RemoteLocation(src) {
                return options.contentsOnly ? remote.contentsArgument : remote.full
            }
            var s = src
            while s.count > 1 && s.hasSuffix("/") { s.removeLast() }
            if options.contentsOnly && isDirectory(s) { s += "/" }
            return Platform.toolPath(s)
        }
    }

    /// `pair`: prenos server → server, rsync beží na serveri A (cesty, `-e` a zoznamy riešia `RemotePair`).
    static func arguments(phase: Phase, options: JobOptions, tool: RsyncTool, pair: RemotePair.Plan? = nil) -> [String] {
        // Bez odkazov: -a bez -l (funguje aj starý openrsync, ktorý --no-links nepozná) a bez -D (FIFO zo servera
        // by neskoršie čítanie zaseklo).
        var args: [String] = options.noLinks == true ? [options.archive ? "-rptgo" : "-rt"] : [options.archive ? "-a" : "-rlt"]

        switch phase {
        case .verify:
            args += ["--checksum", "--dry-run", "--itemize-changes"]
        case .transfer(let removeSources):
            if tool.isModern {
                args += ["-h", "--info=progress2,name1", "--no-inc-recursive", "--stats"]
            } else {
                args += ["-v", "--progress", "--stats"]
            }
            if options.partial { args.append("--partial") }
            if options.compress { args.append("-z") }
            if options.checksumCompare { args.append("--checksum") }
            if options.dryRun { args.append("--dry-run") }
            if options.bwlimitMB > 0 {
                // Obmedzené na 100 GB/s: obrovská alebo nekonečná hodnota by pri prevode na Int zhodila jadro.
                let limit = options.bwlimitMB.isFinite ? min(options.bwlimitMB, 100_000) : 100_000
                args.append("--bwlimit=\(max(1, Int((limit * 1024).rounded())))")
            }
            if removeSources { args.append("--remove-source-files") }
            if let dir = options.backupDir, JobOptions.isSafeBackupDir(dir) {
                args += ["--backup", "--backup-dir=\(dir)"]
            }
            if let link = options.linkDest, JobOptions.isSafeLinkDest(link) {
                args.append("--link-dest=\(link)")
            }
        case .cleanup:
            return []
        }

        if options.xattrs { args.append(tool.isModern ? "-X" : "-E") }
        // Platí aj pre overenie: preskočené súbory sa nesmú hlásiť ako rozdiel.
        if options.ignoreExisting == true { args.append("--ignore-existing") }
        if options.updateOnly == true { args.append("--update") }
        if let list = options.skipListPath {
            args.append("--exclude-from=" + (pair != nil ? RemotePair.skipListToken : Platform.toolPath(list)))
        }
        if options.mode == .mirror { args.append("--delete") }
        // Priečinok verzií leží v cieli: zrkadlenie ho nesmie zmazať a overenie ho nesmie hlásiť ako rozdiel.
        if let dir = options.backupDir, JobOptions.isSafeBackupDir(dir), let top = dir.split(separator: "/").first {
            args.append("--exclude=/\(top)/")
        }
        for pattern in options.excludePatterns { args.append("--exclude=\(pattern)") }
        if let list = options.filesFromPath {
            args.append("--files-from=" + (pair != nil ? RemotePair.filesFromToken : Platform.toolPath(list)))
        }
        if let pair {
            // Server → server: rsync na A posiela priamo na B; ssh ku B a pripnuté kľúče hostiteľa dá `RemotePair`.
            // Voľby navyše pred `-e`: rsync berie posledné `-e`, takže pripnuté ssh ku B nič neprepíše.
            args += splitArguments(options.extraArgs)
            if options.safeLinks == true { args.append("--safe-links") }
            args += ["-e", pair.remoteShell]
            if tool.isModern { args.append("-s") }
            args.append("--")
            args += pair.sourceArguments(options)
            args.append(pair.destinationArgument(options))
            return args
        }
        // SSH so zdieľaným spojením, aby sa heslo pýtalo raz a nie pri každej fáze.
        if let host = (options.sources + [options.destination]).compactMap({ RemoteLocation($0)?.host }).first {
            args += SSH.shellArguments(for: host)
            args += protectionArguments(tool: tool)
        }
        args += splitArguments(options.extraArgs)
        if options.safeLinks == true { args.append("--safe-links") }
        // Za "--" už rsync nič neberie ako prepínač, ani cestu začínajúcu pomlčkou.
        args.append("--")
        args += sourceArguments(options)
        args.append(destinationArgument(options.destination))
        return args
    }

    /// Ochrana názvov na serveri pred shellom: moderný rsync ich pošle mimo príkazového riadka (-s).
    static func protectionArguments(tool: RsyncTool) -> [String] {
        tool.isModern ? ["-s"] : []
    }

    /// Starý rsync cestu na serveri odovzdá shellu, takže názov so špeciálnymi znakmi by sa mohol
    /// vykonať ako príkaz. Vráti prvú takú cestu; s moderným rsyncom vždy nil.
    static func unsafeRemotePath(in paths: [String], tool: RsyncTool) -> String? {
        guard !tool.isModern else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-/@+,%=~"))
        return paths.first { path in
            guard isRemote(path) else { return false }
            // Démon (host::modul/cesta, rsync://host/modul/cesta): modul ani žiadna časť cesty nesmie začínať pomlčkou.
            if isDaemon(path) {
                let rest: Substring
                if hasDaemonScheme(path) {
                    rest = path.dropFirst(8).drop { $0 != "/" }
                } else if let range = path.range(of: "::") {
                    rest = path[range.upperBound...]
                } else {
                    rest = Substring(path)
                }
                if rest.split(separator: "/", omittingEmptySubsequences: true).contains(where: { $0.hasPrefix("-") }) { return true }
            }
            // Pri pochybnosti odmietame: čo sa nedá rozobrať ako server:cesta, kontrolujeme celé.
            let checked = RemoteLocation(path)?.path ?? path.replacingOccurrences(of: ":", with: "")
            // Cesta začínajúca pomlčkou by bola pre rsync na serveri prepínač (napr. --log-file=…).
            return checked.hasPrefix("-") || !checked.unicodeScalars.allSatisfy { allowed.contains($0) }
        }
    }

    static var unsafeRemoteMessage: String {
        L("Vstavaný rsync v macOS nevie bezpečne pracovať s názvami na serveri, ktoré obsahujú medzery alebo špeciálne znaky. Nainštalujte novší rsync: ikona v menu lište → Nainštalovať novší rsync…")
    }

    /// rsync vo výpisoch nahrádza „netlačiteľné“ bajty zápisom \#ooo (osmičkovo) – v prostredí
    /// LC_ALL=C aj časti písmen s diakritikou. Vráti pôvodný text.
    /// Nový riadok a návrat vozíka (\#012, \#015) ostanú zapísané: výpisy sa potom delia na riadky
    /// a názov s novým riadkom (napr. podstrčený na serveri) by inak vyrobil ďalšiu, falošnú položku.
    static func decodeOutput(_ data: Data) -> String {
        let bytes = [UInt8](data)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        func octal(_ b: UInt8) -> UInt8? { (48...55).contains(b) ? b - 48 : nil }
        while i < bytes.count {
            if bytes[i] == 92, i + 4 <= bytes.count - 1, bytes[i + 1] == 35,
               let a = octal(bytes[i + 2]), a < 4, let b = octal(bytes[i + 3]), let c = octal(bytes[i + 4]),
               a << 6 | b << 3 | c != 10, a << 6 | b << 3 | c != 13 {
                out.append(a << 6 | b << 3 | c)
                i += 5
            } else {
                out.append(bytes[i])
                i += 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func display(phase: Phase, options: JobOptions, tool: RsyncTool) -> String {
        ([tool.path] + arguments(phase: phase, options: options, tool: tool))
            .map(shellQuote)
            .joined(separator: " ")
    }

    static func shellQuote(_ s: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_=./:,@+~%")
        if !s.isEmpty && s.unicodeScalars.allSatisfy({ safe.contains($0) }) { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Jednoduché delenie na argumenty s podporou úvodzoviek.
    static func splitArguments(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var quote: Character?
        var hasToken = false
        for ch in text {
            if let q = quote {
                if ch == q { quote = nil } else { current.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
                hasToken = true
            } else if ch == " " || ch == "\t" || ch == "\n" {
                if hasToken || !current.isEmpty { result.append(current) }
                current = ""
                hasToken = false
            } else {
                current.append(ch)
            }
        }
        if hasToken || !current.isEmpty { result.append(current) }
        return result
    }
}
