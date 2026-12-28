import Foundation
#if os(Windows)
import WinSDK
#endif

extension Process {
    /// Ukončí proces aj všetko, čo spustil.
    ///
    /// Na Unixe stačí `terminate()`: skript zo `setExact` sa cez `exec` zmení priamo na rsync či ssh a tie
    /// si svoje procesy upracú samy. Na Windowse `exec` v sh z MSYS2 spustí nový proces a pôvodný naň len
    /// čaká – ukončením samotného sh by rsync bežal ďalej bez dozoru.
    func terminateTree() {
        #if os(Windows)
        guard isRunning else { return }
        let root = DWORD(processIdentifier)
        guard let born = ProcessTree.created(root) else {
            terminate()
            return
        }
        // Dvakrát: medzi prvým zoznamom a ukončením mohol rsync stihnúť spustiť ďalší proces.
        for round in 0..<2 {
            let others = ProcessTree.descendants(of: root, created: born)
            if round == 0 { terminate() }
            for pid in others { ProcessTree.terminate(pid) }
            if others.isEmpty { break }
        }
        #else
        terminate()
        #endif
    }

    /// Požiada rsync o koniec, aby po sebe upratal rozrobený súbor, a natvrdo ho ukončí, až keď neposlúchne.
    ///
    /// Na Unixe je to `terminate()` (SIGTERM). Windows signály nemá a tvrdé ukončenie necháva v cieli skrytý dočasný
    /// súbor rsyncu (`.meno.XXXXXX`); programy MSYS2 si však signály medzi sebou posielať vedia, pošle ho pribalený sh.
    func stopTree() {
        #if os(Windows)
        guard isRunning else { return }
        let root = DWORD(processIdentifier)
        guard Platform.bundledToolsDir != nil, FileManager.default.fileExists(atPath: Platform.sh),
              let born = ProcessTree.created(root) else {
            terminateTree()
            return
        }
        // Čas vzniku: číslo procesu, ktorý medzitým skončil, môže dostať cudzí program.
        var tree: [(pid: DWORD, born: UInt64)] = [(root, born)]
        for pid in ProcessTree.descendants(of: root, created: born) {
            if let created = ProcessTree.created(pid) { tree.append((pid, created)) }
        }
        let list = tree.map { String($0.pid) }.joined(separator: " ")
        // /proc pozná len programy MSYS2; ich číslo sa líši od čísla vo Windowse (winpid).
        let script = "for p in /proc/[0-9]*; do read -r w < \"$p/winpid\" || continue; "
            + "case ' \(list) ' in *\" $w \"*) kill -TERM \"${p#/proc/}\";; esac; done 2>/dev/null"
        ProcessTree.stopping.enter()
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            defer { ProcessTree.stopping.leave() }
            let sender = Process()
            sender.setExact(tool: Platform.sh, arguments: ["-c", script])
            sender.standardInput = FileHandle.nullDevice
            sender.standardOutput = FileHandle.nullDevice
            sender.standardError = FileHandle.nullDevice
            let sent = (try? sender.run()) != nil
            let limit = Date().addingTimeInterval(sent ? 3 : 0)
            func left() -> [DWORD] { tree.filter { ProcessTree.isAlive($0.pid, created: $0.born) }.map(\.pid) }
            while !left().isEmpty, Date() < limit { Thread.sleep(forTimeInterval: 0.05) }
            if sender.isRunning { sender.terminateTree() }
            terminateTree()
            for pid in left() { ProcessTree.terminate(pid) }
        }
        #else
        terminate()
        #endif
    }

    #if os(Windows)
    /// Pozastaví (true) alebo pustí ďalej (false) proces aj všetko, čo spustil.
    func setTreeFrozen(_ frozen: Bool) {
        guard isRunning else { return }
        let root = DWORD(processIdentifier)
        var pids: Set<DWORD> = [root]
        if let born = ProcessTree.created(root) { pids.formUnion(ProcessTree.descendants(of: root, created: born)) }
        ProcessTree.setFrozen(frozen, pids: pids)
    }
    #endif
}

#if os(Windows)
/// Strom procesov na Windowse (náhrada za `pgrep -P` a signály).
enum ProcessTree {
    /// Prebiehajúce `stopTree()`: jadro pred koncom počká, inak by po ňom mohol ostať bežať proces, ktorý neposlúchol.
    static let stopping = DispatchGroup()

    // Práva pre OpenProcess / OpenThread a druhy snímok (hodnoty z hlavičiek Windowsu).
    private static let processTerminate: DWORD = 0x0001
    private static let processQueryLimited: DWORD = 0x1000
    private static let threadSuspendResume: DWORD = 0x0002
    private static let snapProcess: DWORD = 0x0002
    private static let snapThread: DWORD = 0x0004

    /// Čas vzniku procesu (jednotky FILETIME), nil ak proces nie je alebo ho nesmieme otvoriť.
    static func created(_ pid: DWORD) -> UInt64? {
        guard let handle = OpenProcess(processQueryLimited, false, pid) else { return nil }
        defer { CloseHandle(handle) }
        var creation = FILETIME(), exit = FILETIME(), kernel = FILETIME(), user = FILETIME()
        guard GetProcessTimes(handle, &creation, &exit, &kernel, &user) else { return nil }
        return UInt64(creation.dwHighDateTime) << 32 | UInt64(creation.dwLowDateTime)
    }

    /// Beží ešte ten istý proces? (Skončený proces sa dá otvoriť, kým naň niekto drží odkaz.)
    static func isAlive(_ pid: DWORD, created born: UInt64) -> Bool {
        guard created(pid) == born, let handle = OpenProcess(processQueryLimited, false, pid) else { return false }
        defer { CloseHandle(handle) }
        var code: DWORD = 0
        return GetExitCodeProcess(handle, &code) && code == 259   // STILL_ACTIVE
    }

    /// Procesy, ktoré vznikli z `root` (deti, vnuci…), bez neho samého.
    ///
    /// Windows si pri procese pamätá len číslo rodiča a čísla sa po skončení procesu používajú znova.
    /// Dieťa sa preto uzná len vtedy, keď vzniklo neskôr než jeho rodič – cudzí proces, ktorý náhodou
    /// nesie staré číslo, sa tak do stromu nedostane.
    static func descendants(of root: DWORD, created born: UInt64) -> [DWORD] {
        guard let snapshot = CreateToolhelp32Snapshot(snapProcess, 0), snapshot != INVALID_HANDLE_VALUE else { return [] }
        defer { CloseHandle(snapshot) }
        var entry = PROCESSENTRY32W()
        entry.dwSize = DWORD(MemoryLayout<PROCESSENTRY32W>.size)
        var children: [DWORD: [DWORD]] = [:]
        guard Process32FirstW(snapshot, &entry) else { return [] }
        repeat {
            children[entry.th32ParentProcessID, default: []].append(entry.th32ProcessID)
        } while Process32NextW(snapshot, &entry)

        var result: [DWORD] = []
        var seen: Set<DWORD> = [root]
        var queue: [(pid: DWORD, born: UInt64)] = [(root, born)]
        while let parent = queue.popLast() {
            for child in children[parent.pid] ?? [] where child != 0 && !seen.contains(child) {
                guard let childBorn = created(child), childBorn >= parent.born else { continue }
                seen.insert(child)
                result.append(child)
                queue.append((child, childBorn))
            }
        }
        return result
    }

    static func terminate(_ pid: DWORD) {
        guard let handle = OpenProcess(processTerminate, false, pid) else { return }
        defer { CloseHandle(handle) }
        _ = TerminateProcess(handle, 1)
    }

    /// Zastaví alebo pustí všetky vlákna daných procesov.
    static func setFrozen(_ frozen: Bool, pids: Set<DWORD>) {
        guard let snapshot = CreateToolhelp32Snapshot(snapThread, 0), snapshot != INVALID_HANDLE_VALUE else { return }
        defer { CloseHandle(snapshot) }
        var entry = THREADENTRY32()
        entry.dwSize = DWORD(MemoryLayout<THREADENTRY32>.size)
        guard Thread32First(snapshot, &entry) else { return }
        repeat {
            guard pids.contains(entry.th32OwnerProcessID),
                  let thread = OpenThread(threadSuspendResume, false, entry.th32ThreadID) else { continue }
            _ = frozen ? SuspendThread(thread) : ResumeThread(thread)
            CloseHandle(thread)
        } while Thread32Next(snapshot, &entry)
    }
}
#endif
