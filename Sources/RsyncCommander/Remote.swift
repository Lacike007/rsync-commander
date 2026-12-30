import Foundation

/// Vzdialené umiestnenie v tvare `user@server:/cesta` (rsync cez SSH).
struct RemoteLocation {
    /// "user@server" alebo "server".
    let host: String
    /// Cesta na serveri; prázdna znamená domovský priečinok.
    let path: String

    init?(_ full: String) {
        // Démonové adresy (rsync://, server::modul) nejdú cez ssh; "::" neskôr v ceste je bežný názov.
        guard RsyncCommand.isRemote(full), !RsyncCommand.isDaemon(full),
              let colon = full.firstIndex(of: ":") else { return nil }
        // Server začínajúci pomlčkou by si ssh vyložilo ako prepínač (napr. -oProxyCommand=…).
        guard SSH.isValidHost(String(full[..<colon])) else { return nil }
        host = String(full[..<colon])
        var rest = String(full[full.index(after: colon)...])
        while rest.count > 1 && rest.hasSuffix("/") { rest.removeLast() }
        path = rest
    }

    var full: String { "\(host):\(path)" }

    var lastComponent: String { (path as NSString).lastPathComponent }

    func child(_ name: String) -> String {
        if path.isEmpty { return "\(host):\(name)" }
        if path == "/" { return "\(host):/\(name)" }
        return "\(host):\(path)/\(name)"
    }

    /// Nadradený priečinok, alebo nil na koreni či v domovskom priečinku.
    var parent: String? {
        if path.isEmpty || path == "/" { return nil }
        guard let slash = path.lastIndex(of: "/") else { return "\(host):" }
        let head = String(path[..<slash])
        return "\(host):\(head.isEmpty ? "/" : head)"
    }

    /// Argument pre rsync, ktorý znamená „obsah tohto priečinka“.
    var contentsArgument: String {
        if path.isEmpty { return "\(host):./" }
        if path == "/" { return "\(host):/" }
        return "\(host):\(path)/"
    }
}

/// Spoločné nastavenie SSH pre prenosy aj prehliadanie: zdieľané spojenie (heslo sa pýta raz)
/// a grafické okno na heslo namiesto terminálu.
enum SSH {
    /// Skript pre server cez „sh -c“: prihlasovací shell tam môže byť csh, tcsh či fish. Fish berie spätnú lomku aj
    /// v apostrofoch, preto ide lomka (rovnako ako apostrof a „!“) vždy mimo nich – potom to všetky shelly čítajú rovnako.
    static func sh(_ script: String) -> String {
        var quoted = "'"
        for scalar in script.unicodeScalars {
            switch scalar {
            case "'": quoted += "'\\''"
            case "\\": quoted += "'\\\\'"
            case "!": quoted += "'\\!'"   // tcsh berie „!“ aj v apostrofoch
            default: quoted.unicodeScalars.append(scalar)
            }
        }
        return "sh -c " + quoted + "'"
    }

    /// Bežný názov servera, prípadne s menom: písmená, číslice a `._-@`, nikdy nie pomlčka na začiatku.
    static func isValidHost(_ host: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-@"))
        return !host.isEmpty && !host.hasPrefix("-") && !host.hasPrefix("@") && !host.contains("@-")
            && host.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static let portsKey = "sshPorts"

    static func port(for host: String) -> Int? {
        #if !canImport(AppKit)
        // Na Linuxe si porty a kľúče pamätá okno (Qt) a jadru ich podáva v prostredí ako JSON.
        if let port = fromWindow("RSC_SSH_PORTS")[host] as? Int, (1...65535).contains(port) { return port }
        #endif
        let ports = UserDefaults.standard.dictionary(forKey: portsKey) as? [String: Int] ?? [:]
        return ports[host]
    }

    #if !canImport(AppKit)
    private static func fromWindow(_ variable: String) -> [String: Any] {
        guard let raw = ProcessInfo.processInfo.environment[variable], let data = raw.data(using: .utf8),
              let map = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
        return map
    }
    #endif

    static func setPort(_ port: Int?, for host: String) {
        var ports = UserDefaults.standard.dictionary(forKey: portsKey) as? [String: Int] ?? [:]
        ports[host] = (port == 22) ? nil : port
        UserDefaults.standard.set(ports, forKey: portsKey)
    }

    private static let keysKey = "sshKeys"

    /// Cesta ku kľúču ide do príkazu pre ssh aj do hodnoty `rsync -e`, ktorú rsync delí na medzerách
    /// a úvodzovkách. Úvodzovka, apostrof alebo spätná lomka v ceste by z nej vedeli spraviť ďalší
    /// prepínač ssh (napr. ProxyCommand), preto sa taká cesta nikdy nepoužije – nech prišla odkiaľkoľvek
    /// (formulár, import obľúbených, FileZilla, upravené nastavenia).
    static func isSafeKeyPath(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("-") && path.count <= 1024
            && !path.unicodeScalars.contains { $0 == "\"" || $0 == "'" || $0 == "\\" || $0.value < 0x20 || $0.value == 0x7f }
    }

    /// Súbor so súkromným kľúčom pre daný server (ssh -i).
    static func keyFile(for host: String) -> String? {
        #if !canImport(AppKit)
        if let key = fromWindow("RSC_SSH_KEYS")[host] as? String { return isSafeKeyPath(key) ? key : nil }
        #endif
        let keys = UserDefaults.standard.dictionary(forKey: keysKey) as? [String: String] ?? [:]
        return keys[host].flatMap { isSafeKeyPath($0) ? $0 : nil }
    }

    static func setKeyFile(_ path: String?, for host: String) {
        var keys = UserDefaults.standard.dictionary(forKey: keysKey) as? [String: String] ?? [:]
        keys[host] = (path.map { !isSafeKeyPath($0) } ?? true) ? nil : path
        UserDefaults.standard.set(keys, forKey: keysKey)
    }

    /// Kľúče z PuTTY (.ppk) OpenSSH nevie čítať – treba ich najprv previesť.
    static func isPuTTYKey(_ path: String) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: (path as NSString).expandingTildeInPath) else { return false }
        defer { try? handle.close() }
        let head = String(decoding: handle.readData(ofLength: 32), as: UTF8.self)
        return head.hasPrefix("PuTTY-User-Key-File")
    }

    /// Jedno spojenie pre všetky príkazy na ten istý server (výpis, prenos, úpravy) – prihlási sa len raz.
    /// ssh z MSYS2 na Windowse to nevie (klient nevie hlavnému procesu odovzdať svoje vstupy a výstupy):
    /// spojenie by viselo a ostal by po ňom neplatný súbor. Tam si každý príkaz otvára vlastné spojenie.
    static var sharedConnection: [String] {
        Platform.isWindows ? [] : ["-o", "ControlMaster=auto", "-o", "ControlPath=~/.ssh/rsc-%C", "-o", "ControlPersist=600"]
    }

    static func options(for host: String) -> [String] {
        let sshDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        if !FileManager.default.fileExists(atPath: sshDir.path) {
            try? FileManager.default.createDirectory(at: sshDir, withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
        }
        var options = sharedConnection + [
            "-o", "ConnectTimeout=15",
            // Heslá ku kľúčom si ukladá ssh od Apple do Kľúčenky samo; iné ssh túto voľbu ignoruje.
            "-o", "IgnoreUnknown=UseKeychain",
            "-o", "UseKeychain=yes",
        ]
        if let port = port(for: host) { options += ["-p", "\(port)"] }
        if let key = keyFile(for: host) {
            options += ["-i", Platform.toolPath((key as NSString).expandingTildeInPath)]
        }
        usedLock.lock()
        usedHosts.insert(host)
        usedLock.unlock()
        return options
    }

    private static let usedLock = NSLock()
    private static var usedHosts: Set<String> = []

    /// Zavrie zdieľané spojenia, ktoré appka otvorila – inak by ostali otvorené ešte 10 minút po jej ukončení.
    static func closeConnections() {
        usedLock.lock()
        let hosts = usedHosts
        usedHosts = []
        usedLock.unlock()
        guard !sharedConnection.isEmpty else { return }
        for host in hosts where isValidHost(host) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: Platform.ssh)
            var args = ["-o", "ControlPath=~/.ssh/rsc-%C", "-O", "exit"]
            if let port = port(for: host) { args += ["-p", "\(port)"] }
            p.arguments = args + ["--", host]
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { continue }
            let deadline = Date().addingTimeInterval(2)
            while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.020) }
            if p.isRunning { p.terminateTree() }
        }
    }

    /// Hodnota pre `rsync -e`. rsync ju delí na medzerách, cesty s medzerou preto dávame do úvodzoviek.
    static func remoteShell(for host: String) -> String {
        // Úvodzovky v hodnotách byť nemôžu: cesta ku kľúču prejde len cez `isSafeKeyPath`, ostatné sú pevné texty.
        ([Platform.toolPath(SSHCopy.sshTool)] + options(for: host))
            .filter { !$0.contains("\"") }
            .map { $0.contains(" ") ? "\"\($0)\"" : $0 }
            .joined(separator: " ")
    }

    /// Argumenty, ktorými rsync dostane príkaz pre ssh (na Windowse dorazia presne vďaka `setExact`).
    static func shellArguments(for host: String) -> [String] {
        ["-e", remoteShell(for: host)]
    }

    /// Prostredie pre procesy, ktoré môžu spustiť ssh: heslo a potvrdenia idú cez dialóg appky.
    static func environment(host: String?) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        #if os(Windows)
        // ssh z MSYS2 hľadá ~/.ssh v HOME; bez neho by si zvolil vlastný domovský priečinok MSYS2.
        if env["HOME"] == nil, let profile = env["USERPROFILE"] { env["HOME"] = profile }
        // Programy z MSYS2 spustené z bežného programu Windowsu samy rozvíjajú * ? [ ] v argumentoch;
        // názov ako „foto[1].jpg“ by sa tak zmenil na iný súbor. rsync aj ssh majú dostať argumenty doslova.
        env["MSYS"] = "noglob"
        #endif
        if let host {
            env["RSC_HOST"] = host
            // Uložené heslo vydá len táto bežiaca appka, a to na jednorazový kľúč pre toto spustenie.
            #if canImport(AppKit)
            if let grant = AskpassBroker.grant(host: host) {
                env["RSC_SOCK"] = grant.socket
                env["RSC_TOKEN"] = grant.token
            } else {
                env["RSC_SOCK"] = nil
                env["RSC_TOKEN"] = nil
            }
            #endif
        }
        if let askpass = askpassPath() {
            env["SSH_ASKPASS"] = askpass
            env["SSH_ASKPASS_REQUIRE"] = "force"
            if env["DISPLAY"] == nil { env["DISPLAY"] = ":0" }
        }
        return env
    }

    /// Malý skript, cez ktorý ssh zavolá túto appku v režime `--askpass`. Tá heslo vezme
    /// z Kľúčenky alebo sa naň opýta v okne.
    private static func askpassPath() -> String? {
        // Na Linuxe sa na heslo pýta ssh-askpass systému (napr. ksshaskpass), nie tento program.
        #if !canImport(AppKit)
        return nil
        #else
        // rscc cez ssh alebo so zákazom uložených hesiel: heslo sa pýta rscc v termináli (okno jadra by cez ssh
        // nebolo vidieť a Kľúčenka sa nemá použiť). Len spustiteľný súbor vlastníka.
        if let own = ProcessInfo.processInfo.environment["RSCC_ASKPASS"], own.hasPrefix("/"),
           FileManager.default.isExecutableFile(atPath: own),
           let owner = (try? FileManager.default.attributesOfItem(atPath: own))?[.ownerAccountID] as? NSNumber,
           owner.uint32Value == getuid() {
            return own
        }
        guard let binary = Bundle.main.executablePath else { return nil }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RsyncCommander", isDirectory: true)
        let url = dir.appendingPathComponent("askpass.sh")
        let script = "#!/bin/sh\nexec \(quote(binary)) --askpass \"$1\"\n"
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if (try? String(contentsOf: url, encoding: .utf8)) != script {
                try script.write(to: url, atomically: true, encoding: .utf8)
            }
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            return url.path
        } catch {
            return nil
        }
        #endif
    }

    /// Bezpečné úvodzovky pre shell na serveri.
    static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Pomocný príkaz (napr. `df`), ktorý sa nikdy nesmie pýtať: ssh bez hesiel a potvrdení (bez nového okna, aj keď ide
    /// o server len s heslom – spojenie otvorené výpisom sa použije, inak príkaz tíško zlyhá).
    static let noPromptOptions = ["-o", "BatchMode=yes"]

    static func noPromptEnvironment() -> [String: String] {
        var env = environment(host: nil)
        for key in ["SSH_ASKPASS", "SSH_ASKPASS_REQUIRE", "RSC_SOCK", "RSC_TOKEN", "RSC_HOST", "RSCC_ASKPASS", "DISPLAY"] { env[key] = nil }
        return env
    }

    /// Bežiaci príkaz na serveri; `cancel()` ukončí ssh (napr. keď sa zatvorí okno, ktoré naň čaká).
    final class Task {
        private let lock = NSLock()
        private var process: Process?
        private var cancelled = false

        /// false = medzitým zrušené, proces sa nemá spúšťať ďalej.
        fileprivate func attach(_ process: Process) -> Bool {
            lock.lock(); defer { lock.unlock() }
            guard !cancelled else { return false }
            self.process = process
            return true
        }

        func cancel() {
            lock.lock(); defer { lock.unlock() }
            cancelled = true
            if let process, process.isRunning { process.terminate() }
        }
    }

    /// Spustí príkaz na serveri. `completion` sa volá na hlavnom vlákne (aj po zrušení, s chybovým kódom).
    @discardableResult
    static func run(host: String, command: String, noPrompt: Bool = false, completion: @escaping (Int32, String) -> Void) -> Task {
        let task = Task()
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.setExact(tool: SSHCopy.sshTool, arguments: options(for: host) + (noPrompt ? noPromptOptions : []) + ["--", host, sh(command)])
            p.environment = noPrompt ? noPromptEnvironment() : environment(host: host)
            p.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            var status: Int32 = -1
            var output = ""
            do {
                try p.run()
                if !task.attach(p) { p.terminate() }
                output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                p.waitUntilExit()
                status = p.terminationStatus
            } catch {
                output = error.localizedDescription
            }
            DispatchQueue.main.async { completion(status, output.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        return task
    }
}

/// Výpis priečinka na serveri cez `rsync --list-only` – formát je rovnaký bez ohľadu na systém servera.
enum RemoteLister {
    private static let lineRegex = try! NSRegularExpression(
        pattern: #"^([dlbcps\-][rwxsStT\-]{9})\s+([\d,.]*)\s+(\d{4}/\d\d/\d\d)\s+(\d\d:\d\d:\d\d) (.+)$"#)

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy/MM/dd HH:mm:ss"
        return f
    }()

    /// Vypíše `argument` (napr. `server:/cesta/` alebo pri teste lokálny priečinok).
    /// `completion(položky, chyba)` sa volá na hlavnom vlákne.
    static func list(argument: String, host: String?, showHidden: Bool, fullPath: @escaping (String) -> String,
                     completion: @escaping ([FileEntry]?, String?) -> Void) {
        let client = RsyncTool.current
        DispatchQueue.global(qos: .userInitiated).async {
            var tool = client
            if let host { tool.server = ServerRsync.probe(host: host, extraArgs: "") }
            // Starý server by cestu odovzdal shellu: rsync sa s ňou nespustí (vypíše sa cez `shellList`).
            if host != nil, RsyncCommand.unsafeRemotePath(in: [argument], tool: tool) != nil {
                DispatchQueue.main.async { completion(nil, RsyncCommand.oldServerMessage) }
                return
            }
            let p = Process()
            // --copy-dirlinks: odkaz na priečinok sa ukáže ako priečinok (dá sa doň vojsť); odkazy na súbory a rozbité
            // odkazy ostanú odkazmi. Na mazanie či prenos to vplyv nemá – tie pracujú s odkazom samotným.
            var args = ["--list-only", "--copy-dirlinks"]
            if let host { args += SSH.shellArguments(for: host) + RsyncCommand.protectionArguments(tool: tool) }
            p.setExact(tool: tool.path, arguments: args + ["--", argument])
            var env = SSH.environment(host: host)
            env["LC_ALL"] = "C"
            p.environment = env
            p.standardInput = FileHandle.nullDevice
            let out = Pipe()
            let err = Pipe()
            p.standardOutput = out
            p.standardError = err
            var entries: [FileEntry]?
            var failure: String?
            do {
                try p.run()
                // Chybový výstup čítame bokom, aby sa pri dlhom výpise nezablokovala rúra.
                var errData = Data()
                let group = DispatchGroup()
                group.enter()
                DispatchQueue.global().async {
                    errData = err.fileHandleForReading.readDataToEndOfFile()
                    group.leave()
                }
                let data = out.fileHandleForReading.readDataToEndOfFile()
                group.wait()
                p.waitUntilExit()
                if p.terminationStatus == 0 {
                    entries = parse(RsyncCommand.decodeOutput(data), showHidden: showHidden, fullPath: fullPath)
                } else {
                    let lines = String(decoding: errData, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
                        .split(separator: "\n").map(String.init)
                        .filter { !$0.hasPrefix("rsync error:") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    failure = lines.first ?? "rsync \(p.terminationStatus)"
                }
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async { completion(entries, failure) }
        }
    }

    static func list(_ location: RemoteLocation, showHidden: Bool,
                     completion: @escaping ([FileEntry]?, String?) -> Void) {
        if let problem = RsyncCommand.remoteProblem(in: [location.full]) {
            completion(nil, problem.message)
            return
        }
        list(argument: location.contentsArgument, host: location.host, showHidden: showHidden,
             fullPath: { location.child($0) }) { entries, failure in
            // Server bez rsyncu: priečinok sa vypíše obyčajným príkazom cez ssh.
            guard let failure, isMissingRsync(failure) || failure == RsyncCommand.oldServerMessage else {
                completion(entries, failure)
                return
            }
            if isMissingRsync(failure) { hostsWithoutRsync.insert(location.host) }
            shellList(location, showHidden: showHidden) { entries, shellFailure in
                completion(entries, entries == nil ? (shellFailure ?? missingRsyncMessage) : nil)
            }
        }
    }

    /// Servery, na ktorých sa pri prehliadaní ukázalo, že nemajú rsync (len počas behu appky).
    static var hostsWithoutRsync: Set<String> = []

    /// „bash: rsync: command not found“, „sh: rsync: not found“ a podobne – na serveri chýba rsync.
    static func isMissingRsync(_ text: String) -> Bool {
        text.contains("rsync: command not found") || text.contains("rsync: not found")
            || text.contains("rsync: No such file or directory")
    }

    static var missingRsyncMessage: String {
        L("Na serveri nie je nainštalovaný rsync. Priečinky sa dajú prehliadať aj bez neho, ale na kopírovanie ho treba nainštalovať aj na server (napr. sudo apt install rsync).")
    }

    /// Skript pre `sh` na serveri: riadok „druh/veľkosť/čas/meno“ na položku. Názov nemôže obsahovať
    /// lomku, takže je oddeľovačom. Najprv `stat -c` (GNU, BusyBox), inak pomalší cyklus po súboroch.
    static let shellListScript = """
        cd -- "$1" || exit 1
        set --
        for f in * .[!.]* ..?*; do
          if [ -e "$f" ] || [ -L "$f" ]; then set -- "$@" "$f"; fi
        done
        [ $# -eq 0 ] && exit 0
        if out=$(LC_ALL=C stat -L -c '%F/%s/%Y/%n' -- "$@" 2>/dev/null); then printf '%s\n' "$out"; exit 0; fi
        for f; do
          if [ -d "$f" ]; then t=directory; s=0; else t=file; s=$(wc -c < "$f" 2>/dev/null | tr -d ' '); fi
          m=$(date -r "$f" +%s 2>/dev/null)
          printf '%s/%s/%s/%s\n' "$t" "${s:-0}" "${m:-0}" "$f"
        done
        """

    static func shellList(_ location: RemoteLocation, showHidden: Bool,
                          completion: @escaping ([FileEntry]?, String?) -> Void) {
        let folder = SSHCopy.remotePath(location.path)
        let command = "sh -c " + SSH.quote(shellListScript) + " sh " + SSH.quote(folder)
        SSH.run(host: location.host, command: command) { status, output in
            guard status == 0 else {
                let line = output.split(separator: "\n").last.map(String.init)
                completion(nil, line ?? "ssh \(status)")
                return
            }
            completion(parseShell(output, showHidden: showHidden, fullPath: { location.child($0) }), nil)
        }
    }

    /// Sekundy od roku 1970, ktoré sa dajú bezpečne previesť na Int (do roku 5000 v oboch smeroch).
    static func plausibleTime(_ seconds: Double) -> Bool { seconds.isFinite && seconds > -1e11 && seconds < 1e11 }

    static func parseShell(_ output: String, showHidden: Bool, fullPath: (String) -> String) -> [FileEntry] {
        output.split(separator: "\n").compactMap { raw in
            let parts = raw.split(separator: "/", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            // Názov s lomkou alebo „..“ nie je položka tohto priečinka (podstrčený riadok z názvu s novým riadkom).
            guard parts.count == 4, !parts[3].isEmpty, !parts[3].contains("/"), parts[3] != ".", parts[3] != "..",
                  showHidden || !parts[3].hasPrefix(".") else { return nil }
            let isDir = parts[0] == "directory"
            return FileEntry(url: URL(fileURLWithPath: "/" + parts[3]), path: fullPath(parts[3]), name: parts[3],
                             isDirectory: isDir, size: isDir ? nil : Int64(parts[1]) ?? 0,
                             // Nezmyselný čas zo servera (nan, inf, 1e300) = neznámy.
                             modified: Double(parts[2]).flatMap { plausibleTime($0) ? Date(timeIntervalSince1970: $0) : nil })
        }
    }

    static func parse(_ output: String, showHidden: Bool, fullPath: (String) -> String) -> [FileEntry] {
        var result: [FileEntry] = []
        for raw in output.split(separator: "\n") {
            let line = String(raw)
            let ns = line as NSString
            guard let m = lineRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let mode = ns.substring(with: m.range(at: 1))
            var name = ns.substring(with: m.range(at: 5))
            if mode.hasPrefix("l"), let arrow = name.range(of: " -> ") { name = String(name[..<arrow.lowerBound]) }
            if name == "." || name == ".." || name.isEmpty || name.contains("/") { continue }
            if !showHidden && name.hasPrefix(".") { continue }
            let digits = ns.substring(with: m.range(at: 2)).filter { $0.isNumber }
            let isDir = mode.hasPrefix("d")
            let stamp = ns.substring(with: m.range(at: 3)) + " " + ns.substring(with: m.range(at: 4))
            result.append(FileEntry(url: URL(fileURLWithPath: "/" + name),
                                    path: fullPath(name),
                                    name: name,
                                    isDirectory: isDir,
                                    size: isDir ? nil : Int64(digits) ?? 0,
                                    modified: dateFormatter.date(from: stamp)))
        }
        return result
    }
}
