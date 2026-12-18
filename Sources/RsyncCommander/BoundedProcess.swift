// Len macOS: spustenie cudzieho programu (ssh, git) s limitom času a výstupu; pri prekročení sa zabije celá skupina procesov.
#if canImport(AppKit)
import Foundation

enum BoundedProcess {
    /// Najviac toľko bajtov sa zachytí z jedného prúdu (stdout aj stderr zvlášť); prekročenie = ako časový limit.
    static let outputCap = 8 * 1024 * 1024

    /// (kód, stdout, stderr) alebo nil pri časovom limite, prekročení výstupu, zrušení či chybe spustenia.
    /// Program beží vo vlastnej skupine procesov (POSIX_SPAWN_SETPGROUP), takže `killpg` zabije aj jeho vnukov
    /// (ProxyCommand, fsmonitor), ktorí by inak držali rúru otvorenú. `wantStderr` false = stderr ide do /dev/null.
    static func run(path: String, arguments: [String], environment: [String: String]? = nil, timeout: TimeInterval,
                    wantStderr: Bool = true, cap: Int = outputCap, cancelled: (() -> Bool)? = nil)
        -> (code: Int32, out: Data, err: Data)? {
        var outPipe: [Int32] = [0, 0], errPipe: [Int32] = [0, 0]
        guard pipe(&outPipe) == 0 else { return nil }
        guard pipe(&errPipe) == 0 else { close(outPipe[0]); close(outPipe[1]); return nil }
        for fd in [outPipe[0], errPipe[0]] { _ = fcntl(fd, F_SETFD, FD_CLOEXEC); _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) }
        var actions: posix_spawn_file_actions_t?
        posix_spawn_file_actions_init(&actions)
        defer { posix_spawn_file_actions_destroy(&actions) }
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, outPipe[1], 1)
        if wantStderr { posix_spawn_file_actions_adddup2(&actions, errPipe[1], 2) } else { posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0) }
        var attr: posix_spawnattr_t?
        posix_spawnattr_init(&attr)
        defer { posix_spawnattr_destroy(&attr) }
        // CLOEXEC_DEFAULT: dieťa dostane len fd 0-2 (cez file actions); rúry a deskriptory appky neprenikajú do súbežných detí.
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        var emptyMask = sigset_t(), allSignals = sigset_t()
        sigemptyset(&emptyMask); sigfillset(&allSignals)
        posix_spawnattr_setsigmask(&attr, &emptyMask)
        posix_spawnattr_setsigdefault(&attr, &allSignals)
        posix_spawnattr_setpgroup(&attr, 0)
        let argv: [UnsafeMutablePointer<CChar>?] = ([path] + arguments).map { strdup($0) } + [nil]
        let envp: [UnsafeMutablePointer<CChar>?] = (environment ?? ProcessInfo.processInfo.environment).map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { argv.forEach { free($0) }; envp.forEach { free($0) } }
        var pid: pid_t = 0
        let spawned = posix_spawn(&pid, path, &actions, &attr, argv, envp)
        close(outPipe[1]); close(errPipe[1])
        guard spawned == 0 else { close(outPipe[0]); close(errPipe[0]); return nil }

        var out = Data(), err = Data()
        var open = [outPipe[0], errPipe[0]]
        let deadline = Date().addingTimeInterval(timeout)
        var exitedAt: Date?
        var status: Int32 = 0
        var reaped = false
        var failed = false
        var buffer = [UInt8](repeating: 0, count: 65536)
        while !(open.isEmpty && reaped) {
            if cancelled?() == true || Date() > deadline { failed = true; break }
            // Skončenie sa zistí bez zberu (WNOWAIT): zombie drží pid, takže killpg nikdy nezasiahne cudzí proces.
            if !reaped { var info = siginfo_t(); if waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT | WNOHANG) == 0, info.si_pid == pid { reaped = true; exitedAt = Date() } }
            // Proces skončil, ale vnuk drží rúru: po 2 s sa vzdá.
            if let exitedAt, Date().timeIntervalSince(exitedAt) > 2 { failed = true; break }
            var fds = open.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }
            if fds.isEmpty { Thread.sleep(forTimeInterval: 0.01); continue }
            if poll(&fds, nfds_t(fds.count), 20) <= 0 { continue }
            for entry in fds where entry.revents != 0 {
                let n = read(entry.fd, &buffer, buffer.count)
                if n > 0 {
                    if entry.fd == outPipe[0] { out.append(contentsOf: buffer[0..<n]); if out.count > cap { failed = true } }
                    else { err.append(contentsOf: buffer[0..<n]); if err.count > cap { failed = true } }
                } else if n == 0 || (errno != EAGAIN && errno != EINTR) {
                    open.removeAll { $0 == entry.fd }
                }
            }
            if failed { break }
        }
        // Skupina sa zabije PRED zberom (pid je ešte zombie/živý, teda nepoužitý inde); potom sa zbiera.
        if failed { killpg(pid, SIGKILL); kill(pid, SIGKILL) }
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        close(outPipe[0]); close(errPipe[0])
        if failed { return nil }
        let code: Int32 = (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
        return (code, out, err)
    }
}
#endif
