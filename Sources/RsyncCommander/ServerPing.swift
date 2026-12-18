#if canImport(AppKit)
import AppKit

/// Odpovedá SSH port servera? Obyčajné TCP spojenie na adresu a port, ktoré by použilo aj ssh (`ssh -G`);
/// neprihlasuje sa a nič sa neposiela. Server za ProxyJump / ProxyCommand sa neskúša.
/// To isté robí okno pre Linux a Windows (ServerPing v linux/rsync_commander.py).
enum ServerPing {
    enum Status: Equatable {
        case checking, answers, silent, viaProxy
    }

    struct Target: Equatable {
        var host: String
        var port: Int
        var viaProxy: Bool
    }

    static let timeout: TimeInterval = 2
    static let concurrency = 8
    /// Najdlhšie, čo čaká celá kontrola (preklad mena + spojenie); potom sa server berie ako neodpovedajúci.
    static let totalLimit: TimeInterval = 8

    /// Meno z konfigurácie ssh (alebo `používateľ@server`): prísny zoznam povolených znakov – písmená, číslice a `._-@`
    /// (ako SSH.isValidHost) plus `:` `[` `]` pre IPv6 a `server:port`; nikdy nie pomlčka na začiatku (ssh by ho vzal ako voľbu).
    /// `ssh -G` vyhodnocuje `Match exec` z konfigurácie používateľa, preto sa cudzie reťazce (`$(…)`, `;`, `*`) nepúšťajú ďalej.
    static func isValidAlias(_ alias: String) -> Bool {
        guard !alias.isEmpty, alias.utf8.count <= 255, !alias.hasPrefix("-"), !alias.hasPrefix("@"), !alias.contains("@-") else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-@:[]"))
        return alias.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    /// Kľúč kontroly (meno + port): vyhodnotenie, či sa má pri ručnom písaní kontrola spustiť znova.
    static func checkKey(alias: String, port: Int?) -> String { "\(alias)|\(port.map(String.init) ?? "")" }

    /// Pri ručnom písaní sa kontrola spustí len vtedy, keď sa hodnota od poslednej kontroly zmenila.
    static func needsCheck(key: String, last: String?) -> Bool { key != last }

    /// Pri ručnom písaní sa čaká, kým úprava neskončí.
    static let typingDebounce: TimeInterval = 1

    /// Zrušenie rozbehnutej kontroly (nová kontrola ju nahradí; výsledok zrušenej sa ignoruje, ssh sa zabije).
    final class Cancel {
        private let lock = NSLock()
        private var flag = false
        var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return flag }
        func cancel() { lock.lock(); flag = true; lock.unlock() }
    }

    /// Najviac toľko kontrol (ssh + spojenie) naraz v celej aplikácii.
    static let gate = DispatchSemaphore(value: concurrency)

    /// Výstup `ssh -G`: skutočný hostname a port, a či je nastavený ProxyJump / ProxyCommand.
    static func parseConfig(_ output: String, fallbackHost: String) -> Target {
        var options: [String: String] = [:]
        for line in output.split(separator: "\n") {
            guard let space = line.firstIndex(of: " ") else { continue }
            let key = line[..<space].lowercased()
            if options[key] == nil { options[key] = String(line[line.index(after: space)...]).trimmingCharacters(in: .whitespaces) }
        }
        let jump = options["proxyjump"].map { $0.lowercased() != "none" && !$0.isEmpty } ?? false
        let command = options["proxycommand"].map { $0.lowercased() != "none" && !$0.isEmpty } ?? false
        let port = options["port"].flatMap { Int($0) }.flatMap { (1...65535).contains($0) ? $0 : nil } ?? 22
        let host = options["hostname"].flatMap { $0.isEmpty ? nil : $0 } ?? fallbackHost
        return Target(host: host, port: port, viaProxy: jump || command)
    }

    /// Kam by sa ssh pripojilo. Keď `ssh -G` zlyhá, ostane meno a port 22. Pri časovom limite sa zabije celá skupina procesov.
    static func resolve(_ alias: String, sshPath: String = "/usr/bin/ssh", limit: TimeInterval = 5, cancel: Cancel? = nil) -> Target {
        let plain = alias.split(separator: "@", omittingEmptySubsequences: false).last.map(String.init) ?? alias
        let fallback = Target(host: plain, port: 22, viaProxy: false)
        guard isValidAlias(alias) else { return fallback }
        guard let result = BoundedProcess.run(path: sshPath, arguments: ["-G", "--", alias], timeout: limit, wantStderr: false,
                                              cap: 1 << 20, cancelled: { cancel?.isCancelled ?? false }),
              result.code == 0, let text = String(data: result.out, encoding: .utf8) else { return fallback }
        return parseConfig(text, fallbackHost: plain)
    }

    /// Obyčajné TCP spojenie s časovým limitom; hneď sa zatvorí.
    static func probe(host: String, port: Int, timeout: TimeInterval = ServerPing.timeout) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        // getaddrinfo nemá časový limit: beží na oddelenom vlákne a čaká sa najviac do termínu; zaseknuté vlákno si výsledok uvoľní samo.
        final class Box { var list: UnsafeMutablePointer<addrinfo>?; var ok = false; var abandoned = false; let lock = NSLock() }
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            var hints = addrinfo(ai_flags: 0, ai_family: AF_UNSPEC, ai_socktype: SOCK_STREAM, ai_protocol: 0,
                                 ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
            var list: UnsafeMutablePointer<addrinfo>?
            let ok = getaddrinfo(host, String(port), &hints, &list) == 0
            box.lock.lock()
            if box.abandoned { if ok { freeaddrinfo(list) } } else { box.list = list; box.ok = ok }
            box.lock.unlock()
            done.signal()
        }
        if done.wait(timeout: .now() + max(0.05, deadline.timeIntervalSinceNow)) == .timedOut {
            box.lock.lock(); box.abandoned = true; box.lock.unlock()
            return false
        }
        guard box.ok, let first = box.list else { return false }
        defer { freeaddrinfo(first) }
        var entry: UnsafeMutablePointer<addrinfo>? = first
        while let info = entry {
            entry = info.pointee.ai_next
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 { return false }
            let fd = socket(info.pointee.ai_family, info.pointee.ai_socktype, info.pointee.ai_protocol)
            if fd < 0 { continue }
            defer { close(fd) }
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
            var result = connect(fd, info.pointee.ai_addr, info.pointee.ai_addrlen)
            if result != 0 && errno == EINPROGRESS {
                var poller = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
                if poll(&poller, 1, Int32(max(1, remaining * 1000))) > 0 {
                    var error: Int32 = 0
                    var length = socklen_t(MemoryLayout<Int32>.size)
                    getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length)
                    result = error == 0 ? 0 : -1
                } else {
                    result = -1
                }
            }
            if result == 0 { return true }
        }
        return false
    }

    /// Zistí stav jedného servera (blokuje; volať mimo hlavného vlákna). Port z okna má prednosť pred konfiguráciou.
    static func check(_ alias: String, port: Int? = nil, cancel: Cancel? = nil) -> Status {
        guard isValidAlias(alias) else { return .silent }
        var target = resolve(alias, cancel: cancel)
        if cancel?.isCancelled == true { return .silent }
        if target.viaProxy { return .viaProxy }
        if let port, (1...65535).contains(port) { target.port = port }
        return probe(host: target.host, port: target.port) ? .answers : .silent
    }

    /// Skontroluje viac serverov naraz (v celej aplikácii najviac `concurrency` súčasne, celé najviac `totalLimit` sekúnd).
    /// Blokuje – volať mimo hlavného vlákna. `each` sa zavolá z pracovného vlákna pre každý server; čo nestihne, je „neodpovedá“.
    static func checkAll(_ items: [(alias: String, port: Int?)], cancel: Cancel? = nil, each: @escaping (Int, Status) -> Void) {
        let group = DispatchGroup()
        let lock = NSLock()
        var finished = Set<Int>()
        let deadline = Date().addingTimeInterval(totalLimit)
        for (index, item) in items.enumerated() {
            var got = false
            while Date() < deadline && cancel?.isCancelled != true {
                if gate.wait(timeout: .now() + 0.05) == .success { got = true; break }
            }
            if !got { break }
            group.enter()
            DispatchQueue.global().async {
                let status = check(item.alias, port: item.port, cancel: cancel)
                lock.lock(); let first = finished.insert(index).inserted; lock.unlock()
                if first { each(index, status) }
                gate.signal()
                group.leave()
            }
        }
        if group.wait(timeout: .now() + max(0.1, deadline.timeIntervalSinceNow)) == .timedOut { cancel?.cancel() }
        lock.lock(); let late = (0..<items.count).filter { !finished.contains($0) }; finished.formUnion(late); lock.unlock()
        late.forEach { each($0, .silent) }
    }

    /// Text a farba bodky pre okno.
    static func description(_ status: Status) -> (text: String, color: NSColor) {
        switch status {
        case .checking: return (L("overuje sa…"), .secondaryLabelColor)
        case .answers: return (L("odpovedá"), .systemGreen)
        case .silent: return (L("neodpovedá"), .systemRed)
        case .viaProxy: return (L("cez ProxyJump/ProxyCommand – neoverené"), .systemOrange)
        }
    }
}
#endif
