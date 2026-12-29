import Foundation

/// Prenos server → server: rsync beží na serveri A a posiela priamo na server B.
///
/// Appka na A spustí jeden skript (`ssh A sh -c '<skript>'`), ktorý zapíše pripnuté kľúče hostiteľa B do
/// dočasného súboru, spustí rsync s `-e 'ssh … StrictHostKeyChecking=yes …'` a vráti jeho návratový kód.
/// Kľúče hostiteľa B berie appka z known_hosts tohto počítača (nikdy sa neprijímajú naslepo). Čo sa nedá
/// poslať priamo (B len cez proxy, A sa k B nedostane), rieši „prenos cez Mac“ (`RsyncJob.runRelay`).
enum RemotePair {
    enum Result: String {
        case ok, noRsync, auth, hostKey, unreachable, proxy, sameHost
    }

    /// Úspech s hodnotou, alebo dôvod neúspechu pre používateľa.
    enum Outcome<Value> {
        case success(Value)
        case failure(String)
    }

    /// Výsledok kontroly dvojice (A, B); `json` je to, čo vypíše `--pair-check`.
    struct Check {
        var result: Result
        var detail = ""
        var rsyncVersion = ""
        /// rsync na A je 3.1+ (priebeh `--info=progress2`, ochrana názvov `-s`).
        var modern = false
        /// Prenos A → B používa kľúč, ktorý pre túto dvojicu nastavila appka.
        var appKey = false

        var json: [String: Any] {
            ["result": result.rawValue, "detail": detail, "rsyncVersion": rsyncVersion, "appKey": appKey]
        }
    }

    /// Údaje o serveri B zo `ssh -G` (bez pripojenia).
    struct Target {
        var spec: String
        var user: String
        var hostname: String
        var port: Int
        var alias: String?
        var knownHosts: [String]
        var proxy: Bool

        /// Hostiteľ v adrese pre rsync (IPv6 v hranatých zátvorkách).
        var rsyncHost: String { hostname.contains(":") ? "[\(hostname)]" : hostname }
    }

    // MARK: - Plán prenosu

    /// Zástupné značky pre súbory, ktoré skript vyrobí na A (zoznam súborov, zoznam vynechaných, known_hosts).
    static let filesFromToken = "\u{1}RSC-FILES-FROM\u{1}"
    static let skipListToken = "\u{1}RSC-SKIP-LIST\u{1}"
    static let protectListToken = "\u{1}RSC-PROTECT-LIST\u{1}"
    static let knownHostsToken = "\u{1}RSC-KNOWN-HOSTS\u{1}"

    struct Plan {
        var sourceHost: String
        var destination: RemoteLocation
        var target: Target
        /// Riadky „rsc-b typ kľúč“ pre dočasný known_hosts na A.
        var hostKeyLines: [String]
        var keyName: String?
        /// rsync na A (cesta je len názov; verzia a `isModern` podľa A).
        var tool: RsyncTool
        let endMarker = "rsc-end-" + UUID().uuidString

        /// Hodnota `-e` pre rsync na A: ssh ku B s pripnutým kľúčom hostiteľa, bez prihlásenia heslom.
        /// Voľby sú vždy tie isté: žiadne `accept-new`, žiadne `no`; spoločné spojenia a proxy z nastavenia A sa vypnú,
        /// aby sa overenie kľúča nedalo obísť.
        var remoteShell: String {
            var parts = ["ssh", "-p", "\(target.port)", "-o", "BatchMode=yes", "-o", "ConnectTimeout=15",
                         "-o", "HostKeyAlias=rsc-b", "-o", "UserKnownHostsFile=\(RemotePair.knownHostsToken)",
                         "-o", "StrictHostKeyChecking=yes", "-o", "GlobalKnownHostsFile=/dev/null",
                         "-o", "CheckHostIP=no", "-o", "ControlPath=none", "-o", "ProxyCommand=none"]
            if let keyName { parts += ["-i", "~/.ssh/\(keyName)", "-o", "IdentitiesOnly=yes"] }
            return parts.joined(separator: " ")
        }

        /// Zdroje ako lokálne cesty na A (ssh začína v domovskom priečinku, preto „~/x“ = „x“).
        func sourceArguments(_ options: JobOptions) -> [String] {
            options.sources.compactMap { RemoteLocation($0) }.map { source in
                var path = SSHCopy.remotePath(source.path)
                // Relatívna cesta s dvojbodkou by bola pre rsync na A „server:cesta“.
                if !path.hasPrefix("/") && !path.hasPrefix("~") && path.contains(":") { path = "./" + path }
                if options.contentsOnly { path = path.hasSuffix("/") ? path : path + "/" }
                return path
            }
        }

        func destinationArgument(_ options: JobOptions) -> String {
            let path = destination.path.isEmpty ? "./" : (destination.path.hasSuffix("/") ? destination.path : destination.path + "/")
            return "\(target.user)@\(target.rsyncHost):\(path)"
        }

        /// Čo sa pošle skriptu na štandardný vstup: zoznam súborov a zoznam vynechaných (každý ukončený značkou).
        func payload(_ options: JobOptions) -> RemotePair.Outcome<Data> {
            var data = Data()
            for path in [options.filesFromPath, options.skipListPath, options.protectListPath].compactMap({ $0 }) {
                guard let content = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
                    return .failure(L("Zoznam súborov sa nepodarilo prečítať: \(path)"))
                }
                data.append(content)
                if content.last != 10 { data.append(10) }
                data.append(Data((endMarker + "\n").utf8))
            }
            return .success(data)
        }

        /// Skript na serveri B, spustený z A tým istým spojením ako prenos (tento počítač sa k B nemusí dostať).
        func runOnDestination(script: String, input: Data?, timeout: TimeInterval) -> Output {
            let shell = remoteShell.replacingOccurrences(of: RemotePair.knownHostsToken, with: "$kh")
            let lines = [
                "umask 077",
                "kh=$(mktemp \"${TMPDIR:-/tmp}/rsc-kh.XXXXXX\") || exit 97",
                "case $kh in *[!A-Za-z0-9/._-]*) rm -f \"$kh\"; exit 97;; esac",
                "trap 'rm -f \"$kh\"' EXIT",
                RemotePair.knownHostsCommand(hostKeyLines, port: target.port),
                shell + " -o LogLevel=ERROR -- " + SSH.quote("\(target.user)@\(target.rsyncHost)") + " " + SSH.quote(RemotePair.remoteCommand(script)),
            ]
            return RemotePair.runOnServer(sourceHost, script: lines.joined(separator: "\n") + "\n", input: input, timeout: timeout)
        }

        /// Skript pre `sh` na A. Každý text z názvov súborov či volieb ide len cez `SSH.quote`.
        /// `control: false` – krátky beh bez riadenia cez vstup (kontrola pred prepísaním).
        func script(arguments: [String], options: JobOptions, control: Bool = true) -> String {
            var lines = [
                "umask 077",
                "kh=$(mktemp \"${TMPDIR:-/tmp}/rsc-kh.XXXXXX\") || exit 97",
                "case $kh in *[!A-Za-z0-9/._-]*) rm -f \"$kh\"; exit 97;; esac",
                "l1=; l2=; l3=; pid=",
                "trap 'rm -f \"$kh\"; if [ -n \"$l1\" ]; then rm -f \"$l1\"; fi; if [ -n \"$l2\" ]; then rm -f \"$l2\"; fi; if [ -n \"$l3\" ]; then rm -f \"$l3\"; fi' EXIT",
                "trap 'if [ -n \"$pid\" ]; then kill \"$pid\" 2>/dev/null; fi; exit 143' HUP INT TERM",
                RemotePair.knownHostsCommand(hostKeyLines, port: target.port),
            ]
            let hasLists = options.filesFromPath != nil || options.skipListPath != nil || options.protectListPath != nil
            if hasLists {
                lines.append("END=" + SSH.quote(endMarker))
                lines.append("rd() { while IFS= read -r x; do if [ \"$x\" = \"$END\" ]; then break; fi; printf '%s\\n' \"$x\"; done; }")
                if options.filesFromPath != nil {
                    lines.append("l1=$(mktemp \"${TMPDIR:-/tmp}/rsc-l.XXXXXX\") || exit 97")
                    lines.append("rd > \"$l1\"")
                }
                if options.skipListPath != nil {
                    lines.append("l2=$(mktemp \"${TMPDIR:-/tmp}/rsc-l.XXXXXX\") || exit 97")
                    lines.append("rd > \"$l2\"")
                }
                if options.protectListPath != nil {
                    lines.append("l3=$(mktemp \"${TMPDIR:-/tmp}/rsc-l.XXXXXX\") || exit 97")
                    lines.append("rd > \"$l3\"")
                }
            }
            let command = "rsync " + arguments.map(RemotePair.scriptWord).joined(separator: " ") + " </dev/null"
            if !control { return (lines + [command]).joined(separator: "\n") + "\n" }
            lines.append(command + " &")
            lines.append("pid=$!")
            // Riadenie cez vstup ssh: „p“ pozastaví, „c“ pustí ďalej; koniec vstupu (zrušenie, spadnuté spojenie)
            // rsync ukončí. sshd bez terminálu nepošle signál, takže bez toho by rsync na A bežal ďalej.
            // Úloha na pozadí má podľa POSIX vstup z /dev/null – preto kópia vstupu cez deskriptor 3.
            lines.append("exec 3<&0")
            lines.append("( while IFS= read -r c <&3; do case $c in p) kill -STOP \"$pid\" 2>/dev/null;; c) kill -CONT \"$pid\" 2>/dev/null;; esac; done; kill -CONT \"$pid\" 2>/dev/null; kill \"$pid\" 2>/dev/null ) &")
            lines.append("w=$!")
            lines.append("wait \"$pid\"")
            lines.append("rc=$?")
            lines.append("pid=")
            lines.append("kill \"$w\" 2>/dev/null")
            lines.append("exit \"$rc\"")
            return lines.joined(separator: "\n") + "\n"
        }
    }

    /// Príkaz, ktorý zapíše pripnuté kľúče B do `$kh` (pri inom porte aj pod menom s portom).
    static func knownHostsCommand(_ keyLines: [String], port: Int) -> String {
        var all = keyLines
        if port != 22 {
            all += keyLines.map { line -> String in
                guard line.hasPrefix("rsc-b ") else { return line }
                return "[rsc-b]:\(port) " + line.dropFirst(6)
            }
        }
        return "printf '%s\\n' " + all.map(SSH.quote).joined(separator: " ") + " > \"$kh\""
    }

    /// Text zo skriptu: obyčajné časti v jednoduchých úvodzovkách, zástupné značky ako premenné shellu.
    static func scriptWord(_ arg: String) -> String {
        let tokens: [(String, String)] = [(knownHostsToken, "\"$kh\""), (filesFromToken, "\"$l1\""), (skipListToken, "\"$l2\""),
                                         (protectListToken, "\"$l3\"")]
        func expand(_ text: String, _ index: Int) -> String {
            if index == tokens.count { return text.isEmpty ? "" : SSH.quote(text) }
            return text.components(separatedBy: tokens[index].0).map { expand($0, index + 1) }.joined(separator: tokens[index].1)
        }
        let word = expand(arg, 0)
        return word.isEmpty ? "''" : word
    }

    // MARK: - Rozloženie úlohy

    enum Layout {
        /// Nie je to prenos server → server.
        case none
        case pair(sources: [RemoteLocation], destination: RemoteLocation)
        /// Prenos medzi servermi, ktorý sa nedá spustiť; text je dôvod pre používateľa.
        case invalid(String)
    }

    /// Zistí, či úloha ide z jedného servera na iný. Démony (`rsync://`, `server::modul`) sa nechávajú rsyncu.
    static func layout(_ options: JobOptions) -> Layout {
        let anyRemoteSource = options.sources.contains { RsyncCommand.isRemote($0) }
        guard anyRemoteSource, RsyncCommand.isRemote(options.destination) else { return .none }
        let everything = options.sources + [options.destination]
        if everything.contains(where: { RsyncCommand.isDaemon($0) }) { return .none }
        guard let destination = RemoteLocation(options.destination) else { return .none }
        let sources = options.sources.compactMap { RemoteLocation($0) }
        guard sources.count == options.sources.count else {
            return .invalid(L("Pri prenose medzi servermi musia byť všetky zdroje na jednom serveri."))
        }
        let hosts = Set(sources.map { $0.host })
        guard hosts.count == 1, let host = hosts.first else {
            return .invalid(L("Pri prenose medzi servermi musia byť všetky zdroje na jednom serveri."))
        }
        if host == destination.host {
            return .invalid(L("Zdroj aj cieľ sú na tom istom serveri (\(host)) – prenos medzi servermi sa nepoužije."))
        }
        // Cesty začínajúce pomlčkou by si rsync či shell na serveri vyložili ako prepínač; zvláštne bajty do skriptu nepatria.
        let paths = sources.map { SSHCopy.remotePath($0.path) } + [destination.path]
        if paths.contains(where: { $0.hasPrefix("-") }) {
            return .invalid(L("Cesta na serveri nesmie začínať pomlčkou."))
        }
        // Voľby, ktoré by zmenili ssh ku B, príkaz na B alebo zoznamy súborov, sa pri prenose medzi servermi nepúšťajú.
        for option in RsyncCommand.extraOptions(options.extraArgs) {
            let arg = option.words[0], lower = arg.lowercased()
            // Krátke voľby spolu (-avz…): „e“ = ssh, „M“ = voľba pre druhú stranu; samotné „--“ by z pripnutého -e urobilo cestu.
            let shortCluster = arg.hasPrefix("-") && !arg.hasPrefix("--") && option.flags.contains { $0 == "e" || $0 == "M" }
            if arg == "--" || lower.contains("remote-option") || lower.hasPrefix("--daemon") || lower.hasPrefix("--config")
                || lower.hasPrefix("--write-batch") || lower.hasPrefix("--read-batch") || lower.hasPrefix("--only-write-batch") {
                return .invalid(L("Voľba „\(arg)“ sa pri prenose medzi servermi nedá použiť."))
            }
            if shortCluster || ["--rsh", "--rsync-path", "--files-from", "--exclude-from", "--include-from"]
                .contains(where: { arg == $0 || lower.hasPrefix($0 + "=") }) {
                return .invalid(L("Voľba „\(arg)“ sa pri prenose medzi servermi nedá použiť."))
            }
        }
        if everything.contains(where: { $0.contains("\u{1}") || $0.contains("\0") })
            || [options.excludes, options.extraArgs, options.backupDir ?? "", options.linkDest ?? ""]
                .contains(where: { $0.contains("\u{1}") || $0.contains("\0") }) {
            return .invalid(L("Názov alebo voľba obsahuje nepovolený znak."))
        }
        return .pair(sources: sources, destination: destination)
    }

    // MARK: - Spúšťanie ssh

    struct Output {
        var status: Int32
        var out: String
        var err: String
    }

    private final class Box {
        var data = Data()
    }

    /// Spustí program, počká na koniec (najviac `timeout` sekúnd) a vráti výstup. Volá sa mimo hlavného vlákna.
    static func execute(tool: String, arguments: [String], environment: [String: String], input: Data? = nil,
                        timeout: TimeInterval = 180, stop: () -> Bool = { false }) -> Output {
        #if !os(Windows)
        signal(SIGPIPE, SIG_IGN)
        #endif
        let p = Process()
        p.setExact(tool: tool, arguments: arguments)
        p.environment = environment
        let outPipe = Pipe(), errPipe = Pipe()
        p.standardOutput = outPipe
        p.standardError = errPipe
        let inPipe = input == nil ? nil : Pipe()
        p.standardInput = inPipe ?? FileHandle.nullDevice
        do { try p.run() } catch { return Output(status: -1, out: "", err: error.localizedDescription) }
        let outBox = Box(), errBox = Box()
        let group = DispatchGroup()
        for (pipe, box) in [(outPipe, outBox), (errPipe, errBox)] {
            group.enter()
            DispatchQueue.global().async {
                box.data = pipe.fileHandleForReading.readDataToEndOfFile()
                group.leave()
            }
        }
        if let inPipe, let input {
            DispatchQueue.global().async {
                try? inPipe.fileHandleForWriting.write(contentsOf: input)
                try? inPipe.fileHandleForWriting.close()
            }
        }
        let deadline = Date().addingTimeInterval(timeout)
        while p.isRunning && Date() < deadline && !stop() { Thread.sleep(forTimeInterval: 0.02) }
        var timedOut = false
        if p.isRunning { timedOut = true; p.terminateTree() }
        while p.isRunning { Thread.sleep(forTimeInterval: 0.02) }
        _ = group.wait(timeout: .now() + 5)
        var err = String(decoding: errBox.data, as: UTF8.self)
        if timedOut { err += "\n" + L("Čas vypršal.") }
        return Output(status: timedOut ? -2 : p.terminationStatus, out: String(decoding: outBox.data, as: UTF8.self), err: err)
    }

    /// Príkaz na serveri cez bežné spojenie appky (zdieľané spojenie, kľúč, port, heslo cez okno).
    /// Príkaz pre prihlasovací shell servera: skript ide v base64, takže ho žiadny shell (sh, bash, fish, csh)
    /// nevyloží inak – v príkaze nie sú spätné lomky ani úvodzovky z názvov súborov.
    static func remoteCommand(_ script: String) -> String {
        let encoded = Data(script.utf8).base64EncodedString()
        return "sh -c 'command -v base64 >/dev/null 2>&1 || { echo rsync-commander: base64 is missing on this server >&2; exit 98; }; "
            + "s=$(printf %s \(encoded) | base64 -d 2>/dev/null || printf %s \(encoded) | base64 -D 2>/dev/null); "
            + "[ -n \"$s\" ] || { echo rsync-commander: the command could not be decoded on this server >&2; exit 98; }; eval \"$s\"'"
    }

    static func runOnServer(_ host: String, script: String, input: Data? = nil, timeout: TimeInterval = 180,
                            stop: () -> Bool = { false }) -> Output {
        let command = remoteCommand(script)
        return execute(tool: SSHCopy.sshTool, arguments: SSH.options(for: host) + ["-T", "--", host, command],
                       environment: SSH.environment(host: host), input: input, timeout: timeout, stop: stop)
    }

    // MARK: - Údaje o serveri B

    static func parseConfig(_ text: String) -> [String: [String]] {
        var map: [String: [String]] = [:]
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let parts = raw.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2 else { continue }
            map[String(parts[0]).lowercased(), default: []].append(String(parts[1]))
        }
        return map
    }

    private static func isPlain(_ text: String, extra: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._" + extra))
        return !text.isEmpty && !text.hasPrefix("-") && text.unicodeScalars.allSatisfy { allowed.contains($0) && $0.isASCII }
    }

    /// `ssh -G <server>`: skutočný názov, užívateľ, port, alias kľúča a proxy. Nič sa nepripája.
    static func resolve(_ spec: String) -> RemotePair.Outcome<Target> {
        var arguments = ["-G"]
        if let port = SSH.port(for: spec) { arguments += ["-p", "\(port)"] }
        let output = execute(tool: SSHCopy.sshTool, arguments: arguments + ["--", spec],
                             environment: SSH.environment(host: nil), timeout: 20)
        guard output.status == 0 else {
            let line = output.err.split(separator: "\n").first.map(String.init) ?? "ssh -G \(output.status)"
            return .failure(line)
        }
        let map = parseConfig(output.out)
        guard let hostname = map["hostname"]?.first, let user = map["user"]?.first else {
            return .failure(L("Z nastavenia ssh sa nepodarilo zistiť adresu servera."))
        }
        // Tieto hodnoty idú do adresy pre rsync na A; zvláštne znaky nepustíme ani v úvodzovkách.
        guard isPlain(hostname, extra: "-:%"), isPlain(user, extra: "-@") else {
            return .failure(L("Meno servera alebo užívateľa v nastavení ssh obsahuje nepovolený znak."))
        }
        let port = Int(map["port"]?.first ?? "22") ?? 22
        var alias = map["hostkeyalias"]?.first
        if let a = alias, a.lowercased() == "none" || !isPlain(a, extra: "-") { alias = nil }
        let jump = (map["proxyjump"]?.first ?? "none").lowercased()
        let command = (map["proxycommand"]?.first ?? "none").lowercased()
        let proxy = !(jump == "none" || jump.isEmpty) || !(command == "none" || command.isEmpty)
        var files: [String] = []
        if let custom = ProcessInfo.processInfo.environment["RSC_KNOWN_HOSTS"], !custom.isEmpty {
            files = [custom]
        } else {
            files = (map["userknownhostsfile"]?.joined(separator: " ").split(separator: " ").map(String.init) ?? [])
                .map { ($0 as NSString).expandingTildeInPath }
            if files.isEmpty { files = [(("~/.ssh/known_hosts") as NSString).expandingTildeInPath] }
        }
        return .success(Target(spec: spec, user: user, hostname: hostname, port: (1...65535).contains(port) ? port : 22,
                               alias: alias, knownHosts: files, proxy: proxy))
    }

    /// Kľúče hostiteľa B z known_hosts tohto počítača, v tvare „rsc-b typ kľúč“.
    static func hostKeyLines(for target: Target) -> [String] {
        var names: [String] = []
        if let alias = target.alias {
            names.append(alias)
            if target.port != 22 { names.append("[\(alias)]:\(target.port)") }
        } else {
            names.append(target.port == 22 ? target.hostname : "[\(target.hostname)]:\(target.port)")
        }
        let keygen = Platform.tool("ssh-keygen", unix: "/usr/bin/ssh-keygen")
        var lines: [String] = []
        for file in target.knownHosts where FileManager.default.fileExists(atPath: file) {
            for name in names {
                let output = execute(tool: keygen, arguments: ["-F", name, "-f", Platform.toolPath(file)],
                                     environment: ProcessInfo.processInfo.environment, timeout: 20)
                for raw in output.out.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
                    // Komentáre (# Host … found) a riadky s označením (@cert-authority, @revoked) sa nepripínajú.
                    guard !raw.hasPrefix("#"), !raw.hasPrefix("@") else { continue }
                    let fields = raw.split(separator: " ", omittingEmptySubsequences: true)
                    guard fields.count >= 3, isKeyType(String(fields[1])), isBase64(String(fields[2])) else { continue }
                    let line = "rsc-b \(fields[1]) \(fields[2])"
                    if !lines.contains(line) { lines.append(line) }
                }
            }
        }
        return lines
    }

    static func isKeyType(_ text: String) -> Bool {
        !text.isEmpty && text.count <= 64 && text.unicodeScalars.allSatisfy {
            CharacterSet.alphanumerics.contains($0) || "-@.".unicodeScalars.contains($0)
        } && text.unicodeScalars.allSatisfy { $0.isASCII }
    }

    /// Telo verejného kľúča ed25519: 68 znakov base64 začínajúcich hlavičkou „ssh-ed25519“ + dĺžka 32.
    static func isEd25519Body(_ text: String) -> Bool {
        text.count == 68 && text.hasPrefix("AAAAC3NzaC1lZDI1NTE5AAAAI") && isBase64(text)
    }

    static func isBase64(_ text: String) -> Bool {
        !text.isEmpty && text.unicodeScalars.allSatisfy {
            $0.isASCII && (CharacterSet.alphanumerics.contains($0) || "+/=".unicodeScalars.contains($0))
        }
    }

    // MARK: - Pamäť dvojíc (kľúč appky)


    /// Deterministické číslo dvojice: prvých 16 hexa znakov SHA-256 z kanonických hodnôt `ssh -G` oboch serverov
    /// (užívateľ, adresa, port) – zápis „user@srv“, „srv“ aj alias z ~/.ssh/config tak dajú to isté číslo
    /// (v názve súboru nie sú mená serverov).
    static func pairID(_ a: Target, _ b: Target) -> String {
        func canonical(_ t: Target) -> String { "\(t.user)@\(t.hostname.lowercased()):\(t.port)" }
        return String(sha256Hex(Data((canonical(a) + "|" + canonical(b)).utf8)).prefix(16))
    }

    /// Číslo dvojice zo zápisov serverov, ako ich zadal používateľ (nil, keď sa niektorý nedá vyhodnotiť cez `ssh -G`).
    static func pairID(_ a: String, _ b: String) -> String? {
        guard case .success(let ta) = resolve(a), case .success(let tb) = resolve(b) else { return nil }
        return pairID(ta, tb)
    }

    /// Meno súboru kľúča dvojice pre zobrazenie v oknách („rsync-commander-…“, keď sa servery nedajú vyhodnotiť).
    static func displayKeyName(_ a: String, _ b: String) -> String {
        pairID(a, b).map { keyName(for: $0) } ?? "rsync-commander-…"
    }

    static func keyName(for id: String) -> String { "rsync-commander-" + id }

    static func isKeyName(_ name: String) -> Bool {
        guard name.hasPrefix("rsync-commander-") else { return false }
        let id = name.dropFirst(16)
        return id.count == 16 && id.unicodeScalars.allSatisfy { "0123456789abcdef".unicodeScalars.contains($0) }
    }

    /// Zabudne výsledok kontroly dvojice (po nastavení či zrušení prístupu).
    static func dropCache(_ a: String, _ b: String) {
        lock.lock(); okCache[a + "|" + b] = nil; lock.unlock()
    }

    // MARK: - Kontrola

    private static let lock = NSLock()
    private static var okCache: [String: (date: Date, check: Check)] = [:]

    struct Prepared {
        var check: Check
        var plan: Plan?
    }

    /// Chyba z ssh na A pri skúške spojenia na B → výsledok kontroly.
    static func classify(error text: String) -> Result {
        let lower = text.lowercased()
        if lower.contains("host key verification failed") || lower.contains("remote host identification has changed")
            || lower.contains("host key is known") || lower.contains("offending") {
            return .hostKey
        }
        if lower.contains("permission denied") || lower.contains("authentication failed")
            || lower.contains("no more authentication methods") || lower.contains("too many authentication failures") {
            return .auth
        }
        return .unreachable
    }

    private static func firstLine(_ text: String) -> String {
        text.split(whereSeparator: { $0 == "\n" || $0 == "\r" })
            .map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
    }

    /// Kontrola dvojice pred prenosom: B z `ssh -G`, kľúče hostiteľa, rsync a spojenie A → B. `ok` sa 10 minút pamätá.
    static func prepare(a aLocation: RemoteLocation, b bLocation: RemoteLocation, useCache: Bool = true) -> Prepared {
        let a = aLocation.host, b = bLocation.host
        func fail(_ result: Result, _ detail: String) -> Prepared { Prepared(check: Check(result: result, detail: detail), plan: nil) }
        if a == b { return fail(.sameHost, L("Zdroj aj cieľ sú na tom istom serveri (\(a)).")) }

        let targetB: Target
        switch resolve(b) {
        case .failure(let message): return fail(.unreachable, L("Server \(b): \(message)"))
        case .success(let value): targetB = value
        }
        let targetA: Target
        switch resolve(a) {
        case .failure(let message): return fail(.unreachable, L("Server \(a): \(message)"))
        case .success(let value): targetA = value
        }
        if targetA.hostname.lowercased() == targetB.hostname.lowercased(), targetA.port == targetB.port {
            return fail(.sameHost, L("Servery \(a) a \(b) sú ten istý server (\(targetB.hostname)) – prenos medzi nimi sa nepoužije."))
        }
        if targetB.proxy {
            return fail(.proxy, L("Server \(b) je dostupný len cez skok alebo proxy – priamy prenos nejde, použite prenos cez Mac."))
        }

        var keyLines = hostKeyLines(for: targetB)
        if keyLines.isEmpty {
            // B tento počítač ešte nepozná: pripojí sa k nemu sám bežným spôsobom (s otázkou na kľúč) a skúsi znova.
            _ = runOnServer(b, script: "true", timeout: 120)
            keyLines = hostKeyLines(for: targetB)
        }
        if keyLines.isEmpty {
            return fail(.hostKey, L("Server \(b) ešte nebol z tohto počítača overený, preto sa jeho kľúč nedá preniesť na server \(a). Pripojte sa k nemu najprv bežným spôsobom a potvrďte jeho kľúč."))
        }

        // Kľúč appky pre dvojicu má na A pevné meno (z mien A a B); či existuje, zistí kontrola na A.
        // Nič sa nepamätá v nastaveniach – platí to rovnako pre Mac, Linux, Windows aj rscc.
        let name = keyName(for: pairID(targetA, targetB))
        let cacheKey = a + "|" + b
        var plan = Plan(sourceHost: a, destination: bLocation, target: targetB, hostKeyLines: keyLines, keyName: nil,
                        tool: RsyncTool(path: "rsync", version: "?", isModern: false))
        lock.lock()
        let cached = useCache ? okCache[cacheKey] : nil
        lock.unlock()
        if let cached, Date().timeIntervalSince(cached.date) < 600 {
            plan.tool = RsyncTool(path: "rsync", version: cached.check.rsyncVersion, isModern: cached.check.modern)
            plan.keyName = cached.check.appKey ? name : nil
            return Prepared(check: cached.check, plan: plan)
        }

        // Jeden príkaz na A: rsync, jeho verzia a skúšobné spojenie na B (v tom istom tvare ako pri prenose).
        let plain = Plan(sourceHost: a, destination: bLocation, target: targetB, hostKeyLines: keyLines, keyName: nil, tool: plan.tool)
        let keyed = Plan(sourceHost: a, destination: bLocation, target: targetB, hostKeyLines: keyLines, keyName: name, tool: plan.tool)
        func probe(_ p: Plan) -> String {
            p.remoteShell.replacingOccurrences(of: knownHostsToken, with: "$kh") + " -o LogLevel=ERROR -- "
                + SSH.quote("\(targetB.user)@\(targetB.rsyncHost)") + " true 2>&1 </dev/null"
        }
        let script = [
            "umask 077",
            "kh=$(mktemp \"${TMPDIR:-/tmp}/rsc-kh.XXXXXX\") || exit 97",
            "case $kh in *[!A-Za-z0-9/._-]*) rm -f \"$kh\"; exit 97;; esac",
            "trap 'rm -f \"$kh\"' EXIT",
            knownHostsCommand(keyLines, port: targetB.port),
            "if ! command -v rsync >/dev/null 2>&1; then echo RSC:norsync; exit 0; fi",
            "rsync --version 2>&1 | head -n 3 | while IFS= read -r l; do printf 'RSC:v:%s\\n' \"$l\"; done",
            "if ! command -v ssh >/dev/null 2>&1; then echo RSC:nossh; exit 0; fi",
            "f=\"$HOME/.ssh/\(name)\"",
            "if [ -f \"$f\" ] && [ ! -L \"$f\" ]; then echo RSC:key; err=$(" + probe(keyed) + "); else err=$(" + probe(plain) + "); fi",
            "rc=$?",
            "printf 'RSC:rc:%s\\n' \"$rc\"",
            "printf '%s\\n' \"$err\" | while IFS= read -r l; do printf 'RSC:err:%s\\n' \"$l\"; done",
        ].joined(separator: "\n") + "\n"
        let output = runOnServer(a, script: script)
        var version = "", rc: Int32?, errors: [String] = [], noRsync = false, noSSH = false, sawMarker = false, hasKey = false
        for raw in output.out.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(raw)
            guard line.hasPrefix("RSC:") else { continue }
            sawMarker = true
            if line == "RSC:norsync" { noRsync = true }
            else if line == "RSC:key" { hasKey = true }
            else if line == "RSC:nossh" { noSSH = true }
            else if line.hasPrefix("RSC:v:") { version += String(line.dropFirst(6)) + "\n" }
            else if line.hasPrefix("RSC:rc:") { rc = Int32(line.dropFirst(7)) }
            else if line.hasPrefix("RSC:err:") { errors.append(String(line.dropFirst(8))) }
        }
        guard sawMarker else {
            let why = firstLine(output.err)
            return fail(.unreachable, L("K serveru \(a) sa nepodarilo pripojiť") + (why.isEmpty ? "." : ": " + why))
        }
        if noRsync { return fail(.noRsync, L("Na serveri \(a) nie je nainštalovaný rsync.")) }
        if noSSH { return fail(.unreachable, L("Na serveri \(a) chýba ssh, nevie sa pripojiť k serveru \(b).")) }
        let parsed = RsyncTool.parseVersion(version)
        let text = errors.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.joined(separator: "\n")
        guard rc == 0 else {
            let result = classify(error: text)
            let why = firstLine(text)
            switch result {
            case .hostKey:
                return fail(.hostKey, L("Kľúč servera \(b) nesedí s tým, ktorý pozná tento počítač. Prenos sa nespustí – server mohol byť podvrhnutý alebo sa zmenil jeho kľúč."))
            case .auth:
                return fail(.auth, L("Server \(a) sa na server \(b) neprihlási.") + (why.isEmpty ? "" : " " + why))
            default:
                return fail(.unreachable, L("Server \(a) sa nevie pripojiť k serveru \(b).") + (why.isEmpty ? "" : " " + why))
            }
        }
        let check = Check(result: .ok, detail: "", rsyncVersion: parsed.version, modern: parsed.modern, appKey: hasKey)
        plan.keyName = hasKey ? name : nil
        lock.lock(); okCache[cacheKey] = (Date(), check); lock.unlock()
        plan.tool = RsyncTool(path: "rsync", version: parsed.version, isModern: parsed.modern)
        return Prepared(check: check, plan: plan)
    }

    static func check(_ a: RemoteLocation, _ b: RemoteLocation, useCache: Bool = true) -> Check {
        prepare(a: a, b: b, useCache: useCache).check
    }

    // MARK: - Nastavenie prístupu A → B

    /// Jednorazové nastavenie po potvrdení používateľa: kľúč na A (bez hesla, len pre B), jeho verejná časť do
    /// `~/.ssh/authorized_keys` na B (riadok sa pridá raz), zapamätanie dvojice a nová kontrola.
    static func setup(_ a: RemoteLocation, _ b: RemoteLocation) -> Check {
        func fail(_ detail: String) -> Check { Check(result: .auth, detail: detail) }
        guard a.host != b.host else { return Check(result: .sameHost, detail: L("Zdroj aj cieľ sú na tom istom serveri (\(a.host)).")) }
        let targetA: Target, targetB: Target
        switch resolve(a.host) {
        case .failure(let message): return Check(result: .unreachable, detail: L("Server \(a.host): \(message)"))
        case .success(let value): targetA = value
        }
        switch resolve(b.host) {
        case .failure(let message): return Check(result: .unreachable, detail: L("Server \(b.host): \(message)"))
        case .success(let value): targetB = value
        }
        let id = pairID(targetA, targetB)
        let name = keyName(for: id)
        let onA = [
            "umask 077",
            "d=\"$HOME/.ssh\"; f=\"$d/\(name)\"",
            "mkdir -p \"$d\" || exit 1",
            "if [ -L \"$f\" ] || [ -L \"$f.pub\" ]; then echo RSC:symlink; exit 0; fi",
            "if [ ! -f \"$f\" ]; then ssh-keygen -q -t ed25519 -N '' -C 'rsync-commander \(id)' -f \"$f\" </dev/null >/dev/null 2>&1 || { echo RSC:keygen; exit 0; }; fi",
            "if [ ! -f \"$f.pub\" ]; then ssh-keygen -y -f \"$f\" </dev/null > \"$f.pub\" 2>/dev/null || { echo RSC:keygen; exit 0; }; fi",
            "printf 'RSC:pub:%s\\n' \"$(cat \"$f.pub\")\"",
        ].joined(separator: "\n") + "\n"
        let created = runOnServer(a.host, script: onA)
        guard created.status == 0 else {
            return fail(L("Na serveri \(a.host) sa nepodarilo vytvoriť kľúč.") + " " + firstLine(created.err))
        }
        if created.out.contains("RSC:symlink") || created.out.contains("RSC:keygen") || !created.out.contains("RSC:pub:") {
            return fail(L("Na serveri \(a.host) sa nepodarilo vytvoriť kľúč (chýba ssh-keygen alebo je súbor kľúča odkaz)."))
        }
        // Verejný kľúč musí byť presne „ssh-ed25519 <68 znakov base64 s hlavičkou ed25519>“ (kľúč, ktorý práve vytvoril
        // ssh-keygen); do authorized_keys ide len typ a kľúč s vlastným komentárom, takže nič z riadku od A nemôže
        // pridať voľby ani ďalšie kľúče. Berie sa PRVÝ riadok „RSC:pub:“.
        var base64: String?
        if let line = created.out.split(separator: "\n").first(where: { $0.hasPrefix("RSC:pub:") }) {
            let fields = line.dropFirst(8).split(separator: " ", omittingEmptySubsequences: true)
            if fields.count >= 2, fields[0] == "ssh-ed25519", isEd25519Body(String(fields[1])) {
                base64 = String(fields[1])
            }
        }
        guard let base64 else { return fail(L("Verejný kľúč na serveri \(a.host) má neočakávaný tvar – nepridá sa na server \(b.host).")) }
        let line = "restrict ssh-ed25519 \(base64) rsync-commander \(id)"
        let quoted = SSH.quote(line)
        let onB = [
            "umask 077",
            "mkdir -p \"$HOME/.ssh\" || exit 1",
            "touch \"$HOME/.ssh/authorized_keys\" || exit 1",
            "if ! grep -qxF \(quoted) \"$HOME/.ssh/authorized_keys\"; then",
            "  if [ -s \"$HOME/.ssh/authorized_keys\" ] && [ \"$(tail -c 1 \"$HOME/.ssh/authorized_keys\" | wc -l)\" -eq 0 ]; then echo >> \"$HOME/.ssh/authorized_keys\"; fi",
            "  printf '%s\\n' \(quoted) >> \"$HOME/.ssh/authorized_keys\" || exit 1",
            "fi",
        ].joined(separator: "\n") + "\n"
        let added = runOnServer(b.host, script: onB)
        guard added.status == 0 else {
            return fail(L("Kľúč sa nepodarilo pridať na server \(b.host).") + " " + firstLine(added.err))
        }
        dropCache(a.host, b.host)
        return check(a, b, useCache: false)
    }

    /// Výsledok zrušenia prístupu: chyby (prázdne = bez chýb) a čo sa naozaj odstránilo.
    struct ForgetResult {
        var problems: [String] = []
        var removedOnB = 0
        var removedOnA = false
        /// Nič sa nenašlo ani na B, ani na A (napr. dvojica sa zadala inak, než sa nastavila).
        var nothingFound: Bool { removedOnB == 0 && !removedOnA }
    }

    /// Zruší prístup, ktorý nastavil `setup`: zmaže riadok kľúča dvojice na B (podľa komentára aj podľa tela kľúča
    /// z A) a kľúč na A. Vráti chyby a to, čo sa odstránilo.
    static func forget(_ a: String, _ b: String) -> ForgetResult {
        dropCache(a, b)
        var result = ForgetResult()
        guard let id = pairID(a, b) else {
            result.problems.append(L("Servery \(a) a \(b) sa nepodarilo vyhodnotiť cez ssh, preto sa nedá určiť, ktorý kľúč zrušiť."))
            return result
        }
        let name = keyName(for: id)
        // 1. Telo verejného kľúča z A (ak kľúč ešte existuje) – podľa neho sa riadok na B nájde aj bez komentára.
        let readA = [
            "d=\"$HOME/.ssh\"; f=\"$d/\(name)\"",
            "if [ -L \"$f\" ] || [ -L \"$f.pub\" ]; then exit 0; fi",
            "if [ -f \"$f.pub\" ]; then k=$(cat \"$f.pub\")",
            "elif [ -f \"$f\" ]; then k=$(ssh-keygen -y -f \"$f\" </dev/null 2>/dev/null)",
            "else exit 0; fi",
            "printf 'RSC:pub:%s\\n' \"$k\"",
        ].joined(separator: "\n") + "\n"
        let read = runOnServer(a, script: readA)
        var body: String?
        if read.status == 0, let line = read.out.split(separator: "\n").first(where: { $0.hasPrefix("RSC:pub:") }) {
            let fields = line.dropFirst(8).split(separator: " ", omittingEmptySubsequences: true)
            if fields.count >= 2, fields[0] == "ssh-ed25519", isEd25519Body(String(fields[1])) { body = String(fields[1]) }
        }
        // 2. Na B len riadky v tvare, aký píše `setup` („restrict ssh-ed25519 …“): s presným koncom „rsync-commander <id>“,
        //    alebo s telom kľúča z A. Telo pochádza z A – preto nikdy nie riadky bez „restrict“ (napr. vlastný kľúč
        //    používateľa), ktoré by nepriateľský A inak mohol nechať zmazať.
        let suffix = SSH.quote(" rsync-commander \(id)")
        let bodyQuoted = SSH.quote(body ?? "")
        let onB = [
            "umask 077",
            "f=\"$HOME/.ssh/authorized_keys\"",
            "[ -f \"$f\" ] || { echo RSC:removed:0; exit 0; }",
            "[ -L \"$f\" ] && exit 3",
            "s=\(suffix); b=\(bodyQuoted); n=0",
            "t=$(mktemp \"$f.XXXXXX\") || exit 1",
            "while IFS= read -r l || [ -n \"$l\" ]; do",
            "  if [ -n \"$b\" ]; then case $l in \"restrict ssh-ed25519 $b\"|\"restrict ssh-ed25519 $b \"*) n=$((n+1)); continue;; esac; fi",
            "  case $l in \"restrict ssh-ed25519 \"*\"$s\") n=$((n+1));; *) printf '%s\\n' \"$l\";; esac",
            "done < \"$f\" > \"$t\" && { [ \"$n\" -eq 0 ] || cat \"$t\" > \"$f\"; }",
            "rc=$?; rm -f \"$t\"; [ $rc -eq 0 ] && echo RSC:removed:$n; exit $rc",
        ].joined(separator: "\n") + "\n"
        let removed = runOnServer(b, script: onB)
        if removed.status != 0 {
            // Kľúč na A sa nemaže: pri ďalšom pokuse sa riadok na B znova nájde podľa jeho tela.
            result.problems.append(L("Na serveri \(b) sa nepodarilo odstrániť kľúč zo súboru ~/.ssh/authorized_keys.") + " " + firstLine(removed.err)
                                   + " " + L("Kľúč na serveri \(a) sa nezmazal, skúste to znova."))
            return result
        } else if let line = removed.out.split(separator: "\n").first(where: { $0.hasPrefix("RSC:removed:") }),
                  let count = Int(line.dropFirst(12)) {
            result.removedOnB = max(0, count)
        }
        // 3. Kľúč na A.
        let onA = [
            "d=\"$HOME/.ssh\"; n=0",
            "for x in \"$d/\(name)\" \"$d/\(name).pub\"; do if [ -e \"$x\" ] || [ -L \"$x\" ]; then rm -f -- \"$x\" || exit 1; n=1; fi; done",
            "echo RSC:removed:$n",
        ].joined(separator: "\n") + "\n"
        let deleted = runOnServer(a, script: onA)
        if deleted.status != 0 {
            result.problems.append(L("Na serveri \(a) sa nepodarilo zmazať kľúč ~/.ssh/\(name).") + " " + firstLine(deleted.err))
        } else {
            result.removedOnA = deleted.out.contains("RSC:removed:1")
            if result.removedOnA && result.removedOnB == 0 {
                result.problems.append(L("Na serveri \(b) sa nenašiel žiadny riadok kľúča v ~/.ssh/authorized_keys, nič sa tam neodstránilo. Kľúč na serveri \(a) sa zmazal."))
            }
        }
        return result
    }

    // MARK: - Prenos cez Mac: dočasný priečinok

    /// Koreň dočasných kópií (0700): Mac ~/Library/Caches/RsyncCommander/relay, Linux ~/.cache/rsync-commander/relay,
    /// Windows %LOCALAPPDATA%\Rsync Commander\relay. Premenná RSC_RELAY_ROOT je pre testy.
    static var relayRoot: URL {
        if let custom = ProcessInfo.processInfo.environment["RSC_RELAY_ROOT"], custom.hasPrefix("/") || Platform.isLocalDrivePath(custom) {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let home = FileManager.default.homeDirectoryForCurrentUser
        #if os(macOS)
        return FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RsyncCommander/relay", isDirectory: true)
        #elseif os(Windows)
        let local = ProcessInfo.processInfo.environment["LOCALAPPDATA"] ?? home.appendingPathComponent("AppData\\Local").path
        return URL(fileURLWithPath: local, isDirectory: true).appendingPathComponent("Rsync Commander\\relay", isDirectory: true)
        #else
        let custom = ProcessInfo.processInfo.environment["XDG_CACHE_HOME"] ?? ""
        let cache = custom.hasPrefix("/") ? URL(fileURLWithPath: custom, isDirectory: true)
            : home.appendingPathComponent(".cache", isDirectory: true)
        return cache.appendingPathComponent("rsync-commander/relay", isDirectory: true)
        #endif
    }

    /// Súbor v dočasnom priečinku: „môže byť jediná kópia, nemazať“.
    static let relayKeepMarker = "KEEP-only-copy"

    /// Veľkosť zdrojov na A v bajtoch (`du -sk`), alebo nil, keď sa nedá zistiť.
    static func remoteSize(host: String, paths: [String]) -> Int64? {
        let list = paths.map { SSH.quote(SSHCopy.remotePath($0)) }.joined(separator: " ")
        let output = runOnServer(host, script: "du -sk -- \(list) 2>/dev/null\n", timeout: 600)
        var total: Int64 = 0
        var lines = 0
        for raw in output.out.split(separator: "\n") {
            guard let first = raw.split(whereSeparator: { $0 == "\t" || $0 == " " }).first, let kb = Int64(first), kb >= 0 else { continue }
            // Nezmyselne veľké číslo zo servera nesmie appku zhodiť – veľkosť je potom neznáma.
            let bytes = kb.multipliedReportingOverflow(by: 1024)
            let sum = total.addingReportingOverflow(bytes.partialValue)
            if bytes.overflow || sum.overflow { return nil }
            total = sum.partialValue
            lines += 1
        }
        return lines == 0 ? nil : total
    }

    /// Vytvorí dočasný priečinok (0700) a skontroluje voľné miesto. Vráti priečinok, alebo dôvod odmietnutia.
    static func makeRelayFolder(sourceHost: String, sources: [RemoteLocation]) -> RemotePair.Outcome<URL> {
        let fm = FileManager.default
        let root = relayRoot
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.path)
        } catch {
            return .failure(L("Dočasný priečinok sa nepodarilo vytvoriť: \(error.localizedDescription)"))
        }
        // Zvyšky po páde appky (staršie než týždeň) sa zmažú – len priečinky pomenované UUID, ktoré vytvorila appka.
        // Bežiaci prenos obnovuje čas zmeny priečinka pri každej fáze.
        for name in (try? fm.contentsOfDirectory(atPath: root.path)) ?? [] where UUID(uuidString: name) != nil {
            let url = root.appendingPathComponent(name)
            // Kópia, ktorá môže byť jediná (presun po zmazaní zdroja), sa sama nikdy nemaže.
            if fm.fileExists(atPath: url.appendingPathComponent(relayKeepMarker).path) { continue }
            if let date = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date,
               Date().timeIntervalSince(date) > 7 * 86_400 {
                try? fm.removeItem(at: url)
            }
        }
        guard let size = remoteSize(host: sourceHost, paths: sources.map { $0.path }) else {
            return .failure(L("Veľkosť zdroja na serveri \(sourceHost) sa nepodarilo zistiť, preto sa prenos cez Mac nespustil."))
        }
        let free = ((try? fm.attributesOfFileSystem(forPath: root.path))?[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        // Rezerva: veľkosť od servera je len odhad (odkazy na priečinky, súbory pribúdajú).
        let margin = max(Int64(1024 * 1024 * 1024), size / 10)
        let (needed, tooBig) = size.addingReportingOverflow(margin)
        guard !tooBig, free >= needed else {
            let f = ByteCountFormatter.string(fromByteCount: free, countStyle: .file)
            let n = ByteCountFormatter.string(fromByteCount: tooBig ? Int64.max : needed, countStyle: .file)
            return .failure(L("Na tomto počítači nie je dosť miesta pre dočasnú kópiu: treba \(n), voľných je \(f)."))
        }
        let folder = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            try fm.createDirectory(at: folder.appendingPathComponent("data"), withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
            try fm.createDirectory(at: folder.appendingPathComponent("lists"), withIntermediateDirectories: false,
                                   attributes: [.posixPermissions: 0o700])
        } catch {
            return .failure(L("Dočasný priečinok sa nepodarilo vytvoriť: \(error.localizedDescription)"))
        }
        return .success(folder)
    }

    // MARK: - SHA-256 (CryptoKit nie je na Linuxe ani Windowse)

    static func sha256Hex(_ data: Data) -> String {
        let k: [UInt32] = [
            0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
            0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
            0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
            0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
            0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
            0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
            0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
            0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
        ]
        var h: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        var message = [UInt8](data)
        let bitLength = UInt64(message.count) * 8
        message.append(0x80)
        while message.count % 64 != 56 { message.append(0) }
        for shift in stride(from: 56, through: 0, by: -8) { message.append(UInt8((bitLength >> UInt64(shift)) & 0xff)) }
        func rotr(_ x: UInt32, _ n: UInt32) -> UInt32 { (x >> n) | (x << (32 - n)) }
        for chunk in stride(from: 0, to: message.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 64)
            for i in 0..<16 {
                let j = chunk + i * 4
                w[i] = UInt32(message[j]) << 24 | UInt32(message[j + 1]) << 16 | UInt32(message[j + 2]) << 8 | UInt32(message[j + 3])
            }
            for i in 16..<64 {
                let s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
                let s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
                w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
            }
            var v = h
            for i in 0..<64 {
                let s1 = rotr(v[4], 6) ^ rotr(v[4], 11) ^ rotr(v[4], 25)
                let ch = (v[4] & v[5]) ^ (~v[4] & v[6])
                let t1 = v[7] &+ s1 &+ ch &+ k[i] &+ w[i]
                let s0 = rotr(v[0], 2) ^ rotr(v[0], 13) ^ rotr(v[0], 22)
                let maj = (v[0] & v[1]) ^ (v[0] & v[2]) ^ (v[1] & v[2])
                let t2 = s0 &+ maj
                v = [t1 &+ t2, v[0], v[1], v[2], v[3] &+ t1, v[4], v[5], v[6]]
            }
            for i in 0..<8 { h[i] = h[i] &+ v[i] }
        }
        return h.map { String(format: "%08x", $0) }.joined()
    }
}

// MARK: - Vlastné testy (--pair-selftest)

extension RemotePair {
    /// Čisté časti bez serverov: tvary skriptu, quotovanie, rozloženie úlohy, rozpoznanie chýb. Vráti zlyhania.
    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ condition: Bool, _ name: String) { if !condition { failures.append(name) } }

        expect(sha256Hex(Data("abc".utf8)) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha256 abc")
        expect(sha256Hex(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "sha256 prázdny")
        let ta = Target(spec: "a", user: "u", hostname: "A.example", port: 22, alias: nil, knownHosts: [], proxy: false)
        var tb = ta
        tb.hostname = "b.example"
        var taAlias = ta
        taAlias.spec = "u@a.example"
        expect(pairID(ta, tb).count == 16 && pairID(ta, tb) == pairID(taAlias, tb) && pairID(ta, tb) != pairID(tb, ta), "pairID")
        expect(isKeyName(keyName(for: pairID(ta, tb))) && !isKeyName("rsync-commander-../x") && !isKeyName("rsync-commander-0123abcd"), "meno kľúča")
        let goodKey = "AAAAC3NzaC1lZDI1NTE5AAAAI" + String(repeating: "A", count: 43)
        expect(isEd25519Body(goodKey) && !isEd25519Body(goodKey + "A") && !isEd25519Body("AAAAB3NzaC1yc2E" + String(repeating: "A", count: 53))
               && !isEd25519Body(String(goodKey.dropLast()) + "!"), "telo kľúča ed25519")

        expect(scriptWord("a'b $(x) `y`") == "'a'\\''b $(x) `y`'", "quotovanie apostrofu a $()")
        expect(scriptWord("") == "''", "prázdny argument")
        expect(scriptWord("~foo") == "'~foo'", "tilda sa nerozvíja")
        expect(scriptWord("--files-from=" + filesFromToken) == "'--files-from='\"$l1\"", "zoznam súborov ako premenná")

        // Mená serverov majú dve písmená: „a:“ by vo Windowse bol disk a nie server.
        func options(_ sources: [String], _ destination: String) -> JobOptions {
            var o = JobOptions()
            o.sources = sources
            o.destination = destination
            return o
        }
        if case .pair(let s, let d) = layout(options(["aa:/x", "aa:/y z"], "bb:/d")) {
            expect(s.count == 2 && d.host == "bb", "rozloženie: dvojica")
        } else { failures.append("rozloženie: dvojica") }
        if case .invalid = layout(options(["aa:/x"], "aa:/d")) {} else { failures.append("rozloženie: ten istý server") }
        if case .invalid = layout(options(["aa:/x", "cc:/y"], "bb:/d")) {} else { failures.append("rozloženie: viac zdrojov z rôznych serverov") }
        if case .invalid = layout(options(["aa:/x", "/tmp/y"], "bb:/d")) {} else { failures.append("rozloženie: zmiešané zdroje") }
        if case .invalid = layout(options(["aa:-x"], "bb:/d")) {} else { failures.append("rozloženie: cesta s pomlčkou") }
        if case .invalid = layout(options(["aa:/x"], "bb:-d")) {} else { failures.append("rozloženie: cieľ s pomlčkou") }
        if case .none = layout(options(["/tmp/x"], "bb:/d")) {} else { failures.append("rozloženie: nahrávanie nie je dvojica") }
        if case .none = layout(options(["aa:/x"], "/tmp/d")) {} else { failures.append("rozloženie: sťahovanie nie je dvojica") }
        if case .none = layout(options(["rsync://h/m/x"], "bb:/d")) {} else { failures.append("rozloženie: démon sa nechá rsyncu") }

        expect(classify(error: "Host key verification failed.") == .hostKey, "chyba: kľúč hostiteľa")
        expect(classify(error: "user@b: Permission denied (publickey).") == .auth, "chyba: prihlásenie")
        expect(classify(error: "ssh: connect to host b port 22: Connection timed out") == .unreachable, "chyba: nedostupný")

        let target = Target(spec: "b", user: "u", hostname: "b.example", port: 2222, alias: nil, knownHosts: [], proxy: false)
        var plan = Plan(sourceHost: "aa", destination: RemoteLocation("bb:/d")!, target: target,
                        hostKeyLines: ["rsc-b ssh-ed25519 AAAAC3Nza"], keyName: keyName(for: "0123456789abcdef"),
                        tool: RsyncTool(path: "rsync", version: "3.2.7", isModern: true))
        let shell = plan.remoteShell
        expect(shell.contains("StrictHostKeyChecking=yes") && shell.contains("BatchMode=yes") && shell.contains("HostKeyAlias=rsc-b")
               && shell.contains("-p 2222") && shell.contains("-i ~/.ssh/rsync-commander-0123456789abcdef") && shell.contains("IdentitiesOnly=yes"), "ssh ku B")
        expect(!shell.contains("StrictHostKeyChecking=no") && !shell.contains("accept-new"), "ssh ku B bez obídenia kontroly")
        expect(plan.destinationArgument(JobOptions()) == "u@b.example:/d/", "cieľ pre rsync")
        plan.target.hostname = "fe80::1"
        expect(plan.destinationArgument(JobOptions()) == "u@[fe80::1]:/d/", "cieľ s IPv6")
        expect(knownHostsCommand(["rsc-b ssh-ed25519 K"], port: 2222).contains("'[rsc-b]:2222 ssh-ed25519 K'"), "kľúče hostiteľa aj s portom")

        // Tvar skriptu s nebezpečnými názvami: musí prejsť `sh -n` a nesmie obsahovať názov nepoquotovaný.
        var o = options(["aa:/x $(touch pwn) 'q'", "aa:/-"], "bb:/d `id`")
        o.filesFromPath = "/tmp/f"
        o.skipListPath = "/tmp/s"
        o.excludes = "*.tmp, $(evil)"
        let arguments = RsyncCommand.arguments(phase: .transfer(removeSources: false), options: o, tool: plan.tool, pair: plan)
        let script = plan.script(arguments: arguments, options: o)
        expect(script.contains("'x $(touch pwn)") == false && script.contains("'/x $(touch pwn) '\\''q'\\'''"), "skript: názov súboru poquotovaný")
        expect(script.contains("\"$kh\"") && script.contains("\"$l1\"") && script.contains("\"$l2\""), "skript: premenné pre súbory")
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-pair-\(UUID().uuidString).sh")
        try? Data(script.utf8).write(to: file)
        let syntax = execute(tool: Platform.sh, arguments: ["-n", Platform.path(file.path, for: Platform.sh)],
                             environment: ProcessInfo.processInfo.environment, timeout: 20)
        try? FileManager.default.removeItem(at: file)
        expect(syntax.status == 0, "skript: syntax sh -n \(syntax.err)")
        return failures
    }
}
