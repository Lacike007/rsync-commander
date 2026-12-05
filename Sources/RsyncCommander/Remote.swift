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
    /// Bežný názov servera, prípadne s menom: písmená, číslice a `._-@`, nikdy nie pomlčka na začiatku.
    static func isValidHost(_ host: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-@"))
        return !host.isEmpty && !host.hasPrefix("-") && !host.hasPrefix("@") && !host.contains("@-")
            && host.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static let portsKey = "sshPorts"

    static func port(for host: String) -> Int? {
        let ports = UserDefaults.standard.dictionary(forKey: portsKey) as? [String: Int] ?? [:]
        return ports[host]
    }

    static func setPort(_ port: Int?, for host: String) {
        var ports = UserDefaults.standard.dictionary(forKey: portsKey) as? [String: Int] ?? [:]
        ports[host] = (port == 22) ? nil : port
        UserDefaults.standard.set(ports, forKey: portsKey)
    }

    private static let keysKey = "sshKeys"

    /// Súbor so súkromným kľúčom pre daný server (ssh -i).
    static func keyFile(for host: String) -> String? {
        let keys = UserDefaults.standard.dictionary(forKey: keysKey) as? [String: String] ?? [:]
        return keys[host]
    }

    static func setKeyFile(_ path: String?, for host: String) {
        var keys = UserDefaults.standard.dictionary(forKey: keysKey) as? [String: String] ?? [:]
        keys[host] = (path?.isEmpty ?? true) ? nil : path
        UserDefaults.standard.set(keys, forKey: keysKey)
    }

    /// Kľúče z PuTTY (.ppk) OpenSSH nevie čítať – treba ich najprv previesť.
    static func isPuTTYKey(_ path: String) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: (path as NSString).expandingTildeInPath) else { return false }
        defer { try? handle.close() }
        let head = String(decoding: handle.readData(ofLength: 32), as: UTF8.self)
        return head.hasPrefix("PuTTY-User-Key-File")
    }

    static func options(for host: String) -> [String] {
        let sshDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        if !FileManager.default.fileExists(atPath: sshDir.path) {
            try? FileManager.default.createDirectory(at: sshDir, withIntermediateDirectories: true,
                                                     attributes: [.posixPermissions: 0o700])
        }
        var options = [
            "-o", "ControlMaster=auto",
            "-o", "ControlPath=~/.ssh/rsc-%C",
            "-o", "ControlPersist=600",
            "-o", "ConnectTimeout=15",
            // Heslá ku kľúčom si ukladá ssh od Apple do Kľúčenky samo; iné ssh túto voľbu ignoruje.
            "-o", "IgnoreUnknown=UseKeychain",
            "-o", "UseKeychain=yes",
        ]
        if let port = port(for: host) { options += ["-p", "\(port)"] }
        if let key = keyFile(for: host) {
            options += ["-i", (key as NSString).expandingTildeInPath]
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
        for host in hosts where isValidHost(host) {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
            var args = ["-o", "ControlPath=~/.ssh/rsc-%C", "-O", "exit"]
            if let port = port(for: host) { args += ["-p", "\(port)"] }
            p.arguments = args + ["--", host]
            p.standardInput = FileHandle.nullDevice
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { continue }
            let deadline = Date().addingTimeInterval(2)
            while p.isRunning && Date() < deadline { usleep(20_000) }
            if p.isRunning { p.terminate() }
        }
    }

    /// Hodnota pre `rsync -e`. rsync ju delí na medzerách, cesty s medzerou preto dávame do úvodzoviek.
    static func remoteShell(for host: String) -> String {
        (["/usr/bin/ssh"] + options(for: host))
            .map { $0.contains(" ") ? "\"\($0)\"" : $0 }
            .joined(separator: " ")
    }

    /// Prostredie pre procesy, ktoré môžu spustiť ssh: heslo a potvrdenia idú cez dialóg appky.
    static func environment(host: String?) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        if let host {
            env["RSC_HOST"] = host
            // Uložené heslo vydá len táto bežiaca appka, a to na jednorazový kľúč pre toto spustenie.
            if let grant = AskpassBroker.grant(host: host) {
                env["RSC_SOCK"] = grant.socket
                env["RSC_TOKEN"] = grant.token
            } else {
                env["RSC_SOCK"] = nil
                env["RSC_TOKEN"] = nil
            }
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
    }

    /// Bezpečné úvodzovky pre shell na serveri.
    static func quote(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Spustí príkaz na serveri. `completion` sa volá na hlavnom vlákne.
    static func run(host: String, command: String, completion: @escaping (Int32, String) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.setExact(tool: "/usr/bin/ssh", arguments: options(for: host) + ["--", host, command])
            p.environment = environment(host: host)
            p.standardInput = FileHandle.nullDevice
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            var status: Int32 = -1
            var output = ""
            do {
                try p.run()
                output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                p.waitUntilExit()
                status = p.terminationStatus
            } catch {
                output = error.localizedDescription
            }
            DispatchQueue.main.async { completion(status, output.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
    }
}

/// Výpis priečinka na serveri cez `rsync --list-only` – formát je rovnaký bez ohľadu na systém servera.
enum RemoteLister {
    private static let lineRegex = try! NSRegularExpression(
        pattern: #"^([dlbcps\-][rwxsStT\-]{9})\s+([\d,.]*)\s+(\d{4}/\d\d/\d\d)\s+(\d\d:\d\d:\d\d)\s+(.+)$"#)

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
        let tool = RsyncTool.current
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            var args = ["--list-only"]
            if let host { args += ["-e", SSH.remoteShell(for: host)] + RsyncCommand.protectionArguments(tool: tool) }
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
                    let lines = String(decoding: errData, as: UTF8.self)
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
             fullPath: { location.child($0) }, completion: completion)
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
            if name == "." || name == ".." || name.isEmpty { continue }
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
