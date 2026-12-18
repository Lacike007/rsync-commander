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

    /// Meno z konfigurácie ssh (alebo `používateľ@server`): nesmie začínať pomlčkou (ssh by ho vzal ako voľbu),
    /// nesmie obsahovať medzery ani riadiace znaky.
    static func isValidAlias(_ alias: String) -> Bool {
        guard !alias.isEmpty, alias.utf8.count <= 255, !alias.hasPrefix("-") else { return false }
        return alias.unicodeScalars.allSatisfy { !CharacterSet.whitespacesAndNewlines.contains($0) && !CharacterSet.controlCharacters.contains($0) }
    }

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

    /// Kam by sa ssh pripojilo. Keď `ssh -G` zlyhá, ostane meno a port 22.
    static func resolve(_ alias: String) -> Target {
        let plain = alias.split(separator: "@", omittingEmptySubsequences: false).last.map(String.init) ?? alias
        let fallback = Target(host: plain, port: 22, viaProxy: false)
        guard isValidAlias(alias) else { return fallback }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
        process.arguments = ["-G", "--", alias]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return fallback }
        let done = DispatchSemaphore(value: 0)
        var data = Data()
        DispatchQueue.global().async {
            data = out.fileHandleForReading.readDataToEndOfFile()
            done.signal()
        }
        if done.wait(timeout: .now() + 5) == .timedOut {
            process.terminate()
            return fallback
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else { return fallback }
        return parseConfig(text, fallbackHost: plain)
    }

    /// Obyčajné TCP spojenie s časovým limitom; hneď sa zatvorí.
    static func probe(host: String, port: Int, timeout: TimeInterval = ServerPing.timeout) -> Bool {
        var hints = addrinfo(ai_flags: 0, ai_family: AF_UNSPEC, ai_socktype: SOCK_STREAM, ai_protocol: 0,
                             ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
        var list: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &list) == 0, let first = list else { return false }
        defer { freeaddrinfo(list) }
        let deadline = Date().addingTimeInterval(timeout)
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
    static func check(_ alias: String, port: Int? = nil) -> Status {
        guard isValidAlias(alias) else { return .silent }
        var target = resolve(alias)
        if target.viaProxy { return .viaProxy }
        if let port, (1...65535).contains(port) { target.port = port }
        return probe(host: target.host, port: target.port) ? .answers : .silent
    }

    /// Skontroluje viac serverov naraz (najviac `concurrency` súčasne, celé najviac `totalLimit` sekúnd).
    /// `each` sa zavolá z pracovného vlákna pre každý hotový server; čo nestihne, je „neodpovedá“.
    static func checkAll(_ items: [(alias: String, port: Int?)], each: @escaping (Int, Status) -> Void) {
        let gate = DispatchSemaphore(value: concurrency)
        let group = DispatchGroup()
        let lock = NSLock()
        var finished = Set<Int>()
        for (index, item) in items.enumerated() {
            gate.wait()
            group.enter()
            DispatchQueue.global().async {
                let status = check(item.alias, port: item.port)
                lock.lock(); let first = finished.insert(index).inserted; lock.unlock()
                if first { each(index, status) }
                gate.signal()
                group.leave()
            }
        }
        if group.wait(timeout: .now() + totalLimit) == .timedOut {
            lock.lock(); let late = (0..<items.count).filter { !finished.contains($0) }; finished.formUnion(late); lock.unlock()
            late.forEach { each($0, .silent) }
        }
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
