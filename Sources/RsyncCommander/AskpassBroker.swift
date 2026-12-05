import Foundation
import LocalAuthentication

/// Sprostredkovateľ uložených hesiel medzi appkou a jej režimom `--askpass`.
///
/// Režim `--askpass` spúšťa ssh ako samostatný proces. Keby si heslo z Kľúčenky bral sám, vydal by
/// ho každému, kto appku s `--askpass` spustí. Heslo preto vydáva iba proces, ktorý ssh spustil:
/// pre každé spustenie vyrobí jednorazový kľúč, pošle ho ssh v prostredí a počúva na sokete
/// v dočasnom priečinku používateľa. Kľúč platí krátko a uložené heslo naň dostane len prvý,
/// kto sa opýta – druhá otázka s tým istým kľúčom znamená, že server heslo neprijal.
/// Pýtať sa navyše smie len potomok tohto procesu a dá sa zapnúť potvrdenie cez Touch ID.
enum AskpassBroker {
    enum Reply: Equatable {
        /// Uložené heslo.
        case password(String)
        /// Uložené heslo už bolo na tento kľúč vydané a ssh sa pýta znova – server ho neprijal.
        case rejected
        /// Nič uložené, neplatný kľúč alebo appka nebeží.
        case none
    }

    private struct Grant {
        let host: String
        let expires: Date
        var asked = false
        var gave = false
    }

    /// Ako dlho po spustení ssh sa dá uložené heslo vyzdvihnúť.
    private static let lifetime: TimeInterval = 120
    private static let lock = NSLock()
    private static var grants: [String: Grant] = [:]
    private static var socketPath: String?
    private static var failed = false

    // MARK: - Strana appky

    /// Jednorazový kľúč pre jedno spustenie ssh na `host`. Nil, ak sa soket nepodarilo otvoriť –
    /// vtedy sa appka na heslo opýta v okne.
    static func grant(host: String) -> (socket: String, token: String)? {
        lock.lock()
        defer { lock.unlock() }
        guard let path = socketPath ?? start() else { return nil }
        let now = Date()
        grants = grants.filter { $0.value.expires > now }
        var bytes = [UInt8](repeating: 0, count: 32)
        var generator = SystemRandomNumberGenerator()
        for i in bytes.indices { bytes[i] = UInt8.random(in: .min ... .max, using: &generator) }
        let token = bytes.map { String(format: "%02x", $0) }.joined()
        grants[token] = Grant(host: host, expires: now.addingTimeInterval(lifetime))
        return (path, token)
    }

    /// Volá sa so zamknutým `lock`.
    private static func start() -> String? {
        guard !failed else { return nil }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-ask-\(getpid()).sock").path
        var address = sockaddr_un()
        let capacity = MemoryLayout.size(ofValue: address.sun_path)
        guard path.utf8.count < capacity else {
            failed = true
            return nil
        }
        unlink(path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            failed = true
            return nil
        }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: Array(path.utf8))
        }
        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        // Dočasný priečinok je prístupný len používateľovi; práva soketu sú poistka navyše.
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else {
            close(fd)
            unlink(path)
            failed = true
            return nil
        }
        socketPath = path
        atexit { if let path = AskpassBroker.socketPath { unlink(path) } }
        Thread.detachNewThread {
            while true {
                let client = accept(fd, nil, nil)
                if client < 0 {
                    if errno == EINTR { continue }
                    usleep(100_000)
                    continue
                }
                serve(client)
                close(client)
            }
        }
        return path
    }

    private static func setTimeout(_ fd: Int32, seconds: Int) {
        var time = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func readLine(_ fd: Int32, limit: Int) -> String? {
        var bytes: [UInt8] = []
        var byte: UInt8 = 0
        while bytes.count < limit {
            let n = read(fd, &byte, 1)
            if n <= 0 { return nil }
            if byte == 10 { return String(decoding: bytes, as: UTF8.self) }
            bytes.append(byte)
        }
        return nil
    }

    private static func send(_ fd: Int32, _ text: String) {
        var data = Array((text + "\n").utf8)
        var sent = 0
        while sent < data.count {
            let n = data.withUnsafeMutableBytes { write(fd, $0.baseAddress! + sent, $0.count - sent) }
            if n <= 0 { return }
            sent += n
        }
    }

    /// Proces na druhom konci soketu.
    private static func peer(of fd: Int32) -> pid_t? {
        var pid: pid_t = 0
        var size = socklen_t(MemoryLayout<pid_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0, pid > 0 else { return nil }
        return pid
    }

    private static func parent(of pid: pid_t) -> pid_t? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.size
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, UInt32(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }

    /// Heslo dostane len proces, ktorý spustila táto appka (ssh → askpass) – nie ten, kto by
    /// jednorazový kľúč odpozoroval z prostredia iného procesu.
    private static func isOwnDescendant(_ pid: pid_t) -> Bool {
        var current = pid
        for _ in 0..<12 {
            if current == getpid() { return true }
            guard current > 1, let next = parent(of: current) else { return false }
            current = next
        }
        return false
    }

    /// Voliteľné potvrdenie Touch ID alebo heslom k Macu pred vydaním uloženého hesla.
    private static func userConfirms(host: String) -> Bool {
        guard Preferences.confirmPasswordUse else { return true }
        let context = LAContext()
        var error: NSError?
        // Mac bez hesla aj bez Touch ID nemá čím potvrdiť – vtedy sa na heslo servera opýta okno.
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        let done = DispatchSemaphore(value: 0)
        var allowed = false
        context.evaluatePolicy(.deviceOwnerAuthentication,
                               localizedReason: L("použiť uložené heslo pre \(host)")) { ok, _ in
            allowed = ok
            done.signal()
        }
        done.wait()
        return allowed
    }

    private static func serve(_ client: Int32) {
        setTimeout(client, seconds: 2)
        guard let token = readLine(client, limit: 128) else { return }
        guard let pid = peer(of: client), isOwnDescendant(pid) else {
            send(client, "none")
            return
        }
        lock.lock()
        var host: String?
        var rejected = false
        if var grant = grants[token], grant.expires > Date() {
            if grant.asked {
                rejected = grant.gave
            } else {
                grant.asked = true
                host = grant.host
            }
            grants[token] = grant
        }
        lock.unlock()

        if rejected {
            send(client, "rejected")
            return
        }
        guard let host, Keychain.exists(host), userConfirms(host: host), let password = Keychain.get(host) else {
            send(client, "none")
            return
        }
        lock.lock()
        grants[token]?.gave = true
        lock.unlock()
        send(client, "password:" + Data(password.utf8).base64EncodedString())
    }

    // MARK: - Strana --askpass

    /// Opýta sa procesu, ktorý ssh spustil, na uložené heslo pre jeho server.
    static func ask() -> Reply {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["RSC_SOCK"], let token = env["RSC_TOKEN"], !path.isEmpty, !token.isEmpty else { return .none }
        var address = sockaddr_un()
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { return .none }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return .none }
        defer { close(fd) }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: Array(path.utf8))
        }
        let connected = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connected == 0 else { return .none }
        // Appka môže chvíľu čakať na Kľúčenku (po novom zostavení sa systém pýta na prístup).
        setTimeout(fd, seconds: 120)
        send(fd, token)
        guard let line = readLine(fd, limit: 64 * 1024) else { return .none }
        if line == "rejected" { return .rejected }
        if line.hasPrefix("password:"), let data = Data(base64Encoded: String(line.dropFirst("password:".count))) {
            return .password(String(decoding: data, as: UTF8.self))
        }
        return .none
    }
}
