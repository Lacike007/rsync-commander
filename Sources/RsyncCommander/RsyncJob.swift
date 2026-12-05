import Foundation

/// Jedna úloha = jedna alebo viac fáz rsyncu (prenos, overenie, zmazanie zdroja).
/// Všetok stav sa mení iba na hlavnom vlákne.
final class RsyncJob {
    enum State: Equatable {
        /// Čaká vo fronte, kým dobehne predošlý prenos.
        case queued
        case running
        case paused
        case succeeded
        case failed(String)
        case cancelled

        var isActive: Bool { self == .queued || self == .running || self == .paused }
    }

    let id = UUID()
    private(set) var options: JobOptions
    let tool: RsyncTool
    let logURL: URL
    var doneURL: URL { logURL.appendingPathExtension("done") }
    private(set) var started = Date()
    private(set) var finished: Date?

    private(set) var state: State = .running
    private(set) var phase: Phase = .transfer(removeSources: false)
    private(set) var percent: Int?
    private(set) var speed = ""
    private(set) var eta = ""
    private(set) var currentFile = ""
    private(set) var differences: [String] = []
    private(set) var errorLines: [String] = []

    var onUpdate: ((RsyncJob) -> Void)?
    var onFinish: ((RsyncJob) -> Void)?
    /// Surový výstup (vrátane \r pri prepisovaní riadka s priebehom) pre výpis v okne.
    var onOutput: ((RsyncJob, String) -> Void)?

    private var phases: [Phase] = []
    private var index = 0
    private var process: Process?
    private var logHandle: FileHandle?
    private var buffer = Data()
    private var cancelled = false
    private var pendingRestart = false
    private var legacyDone = 0
    private var legacyTotal = 0

    private static let progressRegex = try! NSRegularExpression(
        pattern: #"^\s*([\d.,]+\w*)\s+(\d{1,3})%\s+(\S+/s)\s+(\d+:\d{2}:\d{2})"#)
    private static let toCheckRegex = try! NSRegularExpression(pattern: #"to-ch(?:ec)?k=(\d+)/(\d+)"#)
    private static let itemizeRegex = try! NSRegularExpression(
        pattern: #"^(?:[<>ch][fdLDS][^ ]{7,14}|\*deleting) +(.+)$"#)

    init(options: JobOptions, tool: RsyncTool) {
        self.options = options
        self.tool = tool

        let dir = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/RsyncCommander", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        logURL = dir.appendingPathComponent("\(fmt.string(from: Date()))-\(id.uuidString.prefix(6)).log")

        let verify = options.verifyAfter && !options.dryRun
        switch options.mode {
        case .copy, .mirror:
            phases = [.transfer(removeSources: false)] + (verify ? [.verify] : [])
        case .move:
            if options.dryRun {
                phases = [.transfer(removeSources: false)]
            } else if verify {
                phases = [.transfer(removeSources: false), .verify, .transfer(removeSources: true), .cleanup]
            } else {
                phases = [.transfer(removeSources: true), .cleanup]
            }
        case .verify:
            phases = [.verify]
        }
        phase = phases[0]
    }

    // MARK: - Ovládanie

    /// Zaradí úlohu do fronty; spustí sa neskôr cez `start()`.
    func markQueued() {
        state = .queued
        onUpdate?(self)
    }

    func start() {
        state = .running
        started = Date()
        FileManager.default.createFile(atPath: logURL.path, contents: nil)
        logHandle = try? FileHandle(forWritingTo: logURL)
        log("Rsync Commander – \(options.shortTitle)\nrsync \(tool.version) (\(tool.path))\n")

        // Posledná poistka pre úlohy, ktoré neprešli oknom (uložené úlohy, príkazový riadok).
        if let problem = RsyncCommand.remoteProblem(in: options.sources + [options.destination], tool: tool) {
            finish(.failed(problem.message))
            return
        }

        if !RsyncCommand.isRemote(options.destination) && !options.dryRun && options.mode != .verify {
            let dest = RsyncCommand.normalizedDestination(options.destination)
            try? FileManager.default.createDirectory(atPath: dest, withIntermediateDirectories: true)
        }
        runCurrentPhase()
    }

    func cancel() {
        guard state.isActive else { return }
        cancelled = true
        signalTree(SIGCONT)
        if let p = process, p.isRunning { p.terminate() } else { finish(.cancelled) }
    }

    func togglePause() {
        guard process?.isRunning == true else { return }
        if state == .running {
            signalTree(SIGSTOP)
            state = .paused
            log(L("\n[pozastavené]\n"))
        } else if state == .paused {
            signalTree(SIGCONT)
            state = .running
            log(L("\n[pokračujem]\n"))
        }
        onUpdate?(self)
    }

    var speedLimitMB: Double { options.bwlimitMB }

    /// rsync nevie meniť limit za behu – prenos sa preruší a naviaže s novým limitom.
    func setSpeedLimit(_ mb: Double) {
        guard state.isActive, mb != options.bwlimitMB else { return }
        options.bwlimitMB = mb
        log(L("\n[zmena limitu rýchlosti: \(mb > 0 ? "\(mb) MB/s" : L("bez limitu"))]\n"))
        guard case .transfer = phase, let p = process, p.isRunning else { return }
        pendingRestart = true
        if state == .paused {
            signalTree(SIGCONT)
            state = .running
        }
        p.terminate()
    }

    // MARK: - Stav pre UI

    var statusText: String {
        switch state {
        case .queued:
            return L("Čaká vo fronte")
        case .running, .paused:
            var parts = [state == .paused ? L("Pozastavené") : phase.title]
            if let percent { parts.append("\(percent) %") }
            if state == .running {
                if !speed.isEmpty { parts.append(speed) }
                if !eta.isEmpty, case .transfer = phase { parts.append(L("zostáva \(eta)")) }
            }
            return parts.joined(separator: " · ")
        case .succeeded:
            if options.mode == .verify {
                return differences.isEmpty ? L("✓ Zhoduje sa") : L("⚠︎ \(differences.count) rozdielov")
            }
            return L("✓ Hotovo") + (options.dryRun ? L(" (nanečisto)") : "") + " · \(durationText)"
        case .failed(let message):
            return "✗ \(message)"
        case .cancelled:
            return L("Zrušené")
        }
    }

    var durationText: String {
        let secs = Int((finished ?? Date()).timeIntervalSince(started))
        if secs >= 3600 { return L("\(secs / 3600) h \(secs % 3600 / 60) min") }
        if secs >= 60 { return L("\(secs / 60) min \(secs % 60) s") }
        return "\(secs) s"
    }

    // MARK: - Beh fáz

    private func runCurrentPhase() {
        phase = phases[index]
        percent = nil
        speed = ""
        eta = ""
        currentFile = ""
        legacyDone = 0
        legacyTotal = 0
        buffer.removeAll()
        onUpdate?(self)

        if phase == .cleanup {
            runCleanup()
            return
        }

        let args = RsyncCommand.arguments(phase: phase, options: options, tool: tool)
        log("\n=== \(phase.title) ===\n$ \(RsyncCommand.display(phase: phase, options: options, tool: tool))\n")

        let p = Process()
        p.setExact(tool: tool.path, arguments: args)
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice
        p.environment = SSH.environment(host: (options.sources + [options.destination]).compactMap { RemoteLocation($0)?.host }.first)

        let reader = pipe.fileHandleForReading
        reader.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { self?.consume(data) }
        }
        p.terminationHandler = { [weak self] proc in
            reader.readabilityHandler = nil
            let rest = try? reader.readToEnd()
            DispatchQueue.main.async {
                guard let self else { return }
                if let rest, !rest.isEmpty { self.consume(rest) }
                self.flushBuffer()
                self.phaseEnded(status: proc.terminationStatus)
            }
        }

        do {
            try p.run()
            process = p
        } catch {
            finish(.failed(L("rsync sa nepodarilo spustiť: \(error.localizedDescription)")))
        }
    }

    private func phaseEnded(status: Int32) {
        process = nil
        if cancelled {
            finish(.cancelled)
            return
        }
        if pendingRestart {
            pendingRestart = false
            runCurrentPhase()
            return
        }
        // 24 = niektoré zdrojové súbory počas prenosu zmizli; berieme ako varovanie.
        if status != 0 && status != 24 {
            let detail = errorLines.last.map { " – \($0)" } ?? ""
            finish(.failed(L("rsync skončil s kódom \(status)\(detail)")))
            return
        }
        if phase == .verify {
            if differences.isEmpty {
                log(L("\nOverenie: zdroj a cieľ sa zhodujú.\n"))
            } else {
                log(L("\nOverenie: \(differences.count) rozdielov.\n"))
                if options.mode != .verify {
                    let tail = options.mode == .move ? L(" – zdroj ostal nedotknutý") : ""
                    finish(.failed(L("Overenie našlo \(differences.count) rozdielov\(tail)")))
                    return
                }
            }
        }
        index += 1
        if index < phases.count {
            runCurrentPhase()
        } else {
            finish(.succeeded)
        }
    }

    /// Po presune zmaže prázdne priečinky, ktoré po --remove-source-files ostali v zdroji.
    private func runCleanup() {
        log("\n=== \(phase.title) ===\n")
        let contentsOnly = options.contentsOnly
        let dropDSStore = options.excludeDSStore
        let dirs = options.sources.filter { RsyncCommand.isDirectory($0) }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            for dir in dirs {
                if dropDSStore {
                    // .DS_Store sa neprenášal, inak by kvôli nemu ostali v zdroji "prázdne" priečinky.
                    let junk = Process()
                    junk.executableURL = URL(fileURLWithPath: "/usr/bin/find")
                    junk.arguments = [dir, "-name", ".DS_Store", "-type", "f", "-delete"]
                    junk.standardOutput = FileHandle.nullDevice
                    junk.standardError = FileHandle.nullDevice
                    try? junk.run()
                    junk.waitUntilExit()
                }
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/find")
                var args = [dir, "-depth"]
                if contentsOnly { args += ["-mindepth", "1"] }
                args += ["-type", "d", "-empty", "-delete"]
                p.arguments = args
                p.standardOutput = FileHandle.nullDevice
                p.standardError = FileHandle.nullDevice
                try? p.run()
                p.waitUntilExit()
            }
            DispatchQueue.main.async {
                guard let self else { return }
                for dir in dirs where FileManager.default.fileExists(atPath: dir) && !contentsOnly {
                    self.log(L("Priečinok nie je prázdny, ostáva v zdroji: \(dir)\n"))
                }
                self.phaseEnded(status: 0)
            }
        }
    }

    private func finish(_ newState: State) {
        guard state.isActive else { return }
        state = newState
        finished = Date()
        log("\n=== \(statusText) ===\n")
        try? logHandle?.close()
        logHandle = nil
        FileManager.default.createFile(atPath: doneURL.path, contents: nil)
        // Dočasné zoznamy pre --exclude-from a --files-from už nikto nepotrebuje.
        for list in [options.skipListPath, options.filesFromPath].compactMap({ $0 })
        where (list as NSString).lastPathComponent.hasPrefix("rsc-") {
            try? FileManager.default.removeItem(atPath: list)
        }
        onUpdate?(self)
        onFinish?(self)
    }

    // MARK: - Výstup rsyncu

    private func log(_ text: String) {
        logHandle?.write(Data(text.utf8))
        onOutput?(self, text)
    }

    private func consume(_ data: Data) {
        logHandle?.write(data)
        onOutput?(self, String(decoding: data, as: UTF8.self))
        buffer.append(data)
        var changed = false
        while let i = buffer.firstIndex(where: { $0 == 10 || $0 == 13 }) {
            let line = String(decoding: buffer[buffer.startIndex..<i], as: UTF8.self)
            buffer.removeSubrange(buffer.startIndex...i)
            if handleLine(line) { changed = true }
        }
        if changed { onUpdate?(self) }
    }

    private func flushBuffer() {
        guard !buffer.isEmpty else { return }
        let line = String(decoding: buffer, as: UTF8.self)
        buffer.removeAll()
        if handleLine(line) { onUpdate?(self) }
    }

    /// Vracia true, ak sa zmenilo niečo, čo treba prekresliť.
    private func handleLine(_ raw: String) -> Bool {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return false }
        let ns = line as NSString
        let range = NSRange(location: 0, length: ns.length)

        if let m = Self.progressRegex.firstMatch(in: line, range: range) {
            var pct = Int(ns.substring(with: m.range(at: 2))) ?? 0
            if !tool.isModern {
                // Starý rsync hlási percentá len za súbor – celkový stav odhadneme z počtu súborov.
                if let t = Self.toCheckRegex.firstMatch(in: line, range: range) {
                    let a = Int(ns.substring(with: t.range(at: 1))) ?? 0
                    let total = Int(ns.substring(with: t.range(at: 2))) ?? 0
                    legacyTotal = total
                    // openrsync počíta spracované položky nahor, GNU rsync 2.x zostávajúce nadol.
                    legacyDone = tool.version.contains("openrsync") ? a : total - a
                    if total > 0 { pct = legacyDone * 100 / total }
                } else if legacyTotal > 0 {
                    pct = Int((Double(legacyDone) + Double(pct) / 100) * 100 / Double(legacyTotal))
                }
            }
            percent = min(100, max(percent ?? 0, pct))
            speed = ns.substring(with: m.range(at: 3))
            eta = ns.substring(with: m.range(at: 4))
            return true
        }

        if !tool.isModern, line.hasPrefix("Transfer starting:"),
           let count = Int(line.split(separator: " ").dropFirst(2).first ?? "") {
            legacyTotal = count
            return false
        }

        if phase == .verify {
            if Self.itemizeRegex.firstMatch(in: line, range: range) != nil {
                differences.append(line)
                return differences.count % 50 == 1
            }
        }

        if line.hasPrefix("rsync:") || line.hasPrefix("rsync error:") || line.hasPrefix("rsync warning:")
            || line.hasPrefix("ssh:") || line.contains("Permission denied") {
            errorLines.append(line)
            if errorLines.count > 50 { errorLines.removeFirst() }
            return false
        }

        if case .transfer = phase {
            currentFile = line
        }
        return false
    }

    // MARK: - Signály

    private func signalTree(_ sig: Int32) {
        guard let p = process, p.isRunning else { return }
        let root = p.processIdentifier
        for pid in Self.descendants(of: root) + [root] {
            kill(pid, sig)
        }
    }

    private static func descendants(of pid: Int32, depth: Int = 0) -> [Int32] {
        guard depth < 4 else { return [] }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        p.arguments = ["-P", "\(pid)"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        let children = String(decoding: data, as: UTF8.self)
            .split(separator: "\n")
            .compactMap { Int32($0.trimmingCharacters(in: .whitespaces)) }
        return children.flatMap { descendants(of: $0, depth: depth + 1) } + children
    }
}
