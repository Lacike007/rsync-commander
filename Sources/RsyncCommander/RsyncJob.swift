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
    /// Fáza overenia kontrolnými súčtami prebehla a zdroj s cieľom sa zhodujú.
    private(set) var verified = false
    /// Návratový kód rsyncu (alebo ssh), ktorým prenos zlyhal – rscc podľa neho rozlíši nedostupný server.
    private(set) var failedStatus: Int32?
    /// Zapamätaný sieťový disk pri spustení nebol pripojený – naplánovaný prenos to skúsi znova neskôr.
    private(set) var networkVolumeMissing = false

    /// Práve beží (alebo je pozastavené) overovanie kontrolnými súčtami – okná ho zvýraznia,
    /// lebo rsync pri ňom nehlási priebeh a riadok by inak vyzeral ako zaseknutý prenos.
    var isVerifying: Bool { phase == .verify && (state == .running || state == .paused) }

    /// Názov fázy pre okno Qt (JSON): transfer, verify, delete, cleanup.
    var phaseKey: String {
        switch phase {
        case .transfer(let remove): return remove ? "delete" : "transfer"
        case .verify: return "verify"
        case .cleanup: return "cleanup"
        }
    }

    var onUpdate: ((RsyncJob) -> Void)?
    var onFinish: ((RsyncJob) -> Void)?
    /// Surový výstup (vrátane \r pri prepisovaní riadka s priebehom) pre výpis v okne.
    var onOutput: ((RsyncJob, String) -> Void)?

    private var phases: [Phase] = []
    private var index = 0
    private var process: Process?
    /// Pri prenose cez SSH druhý proces (ten, ktorý dáta posiela).
    private var helper: Process?
    private var logHandle: FileHandle?
    private var buffer = Data()
    /// Nedokončený riadok zo stderr rsyncu (chyby sa zbierajú len odtiaľ, nie z výpisu názvov súborov).
    private var errorBuffer = Data()
    private var cancelled = false
    private var pendingRestart = false
    private var legacyDone = 0
    private var legacyTotal = 0

    private static let progressRegex = try! NSRegularExpression(
        pattern: #"^\s*([\d.,]+\w*)\s+(\d{1,3})%\s+(\S+/s)\s+(\d+:\d{2}:\d{2})"#)
    private static let toCheckRegex = try! NSRegularExpression(pattern: #"to-ch(?:ec)?k=(\d+)/(\d+)"#)
    private static let itemizeRegex = try! NSRegularExpression(
        pattern: #"^(?:[<>ch][fdLDS][^ ]{7,14}|\*deleting) +(.+)$"#, options: .dotMatchesLineSeparators)   // U+2028/U+0085 v názve

    init(options: JobOptions, tool: RsyncTool) {
        var options = options
        // Sieťové disky, na ktorých prenos leží: pred spustením sa overí, že sú stále pripojené.
        NetworkVolumes.remember(in: &options)
        self.options = options
        self.tool = tool

        let dir = AppPaths.logs
        // Záznamy obsahujú názvy súborov a serverov: len pre používateľa.
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Priečinok, ktorý už existoval (starší beh), dostane tie isté práva.
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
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
        if options.viaSSH == true { phases = [.transfer(removeSources: false)] }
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
        FileManager.default.createFile(atPath: logURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        logHandle = try? FileHandle(forWritingTo: logURL)
        log("Rsync Commander – \(options.shortTitle)\nrsync \(tool.version) (\(tool.path))\n")

        // Sieťový disk medzitým zmizol: rsync by zapisoval na tento počítač (do prázdneho priečinka namiesto disku).
        if let problem = NetworkVolumes.rootProblem(options) {
            networkVolumeMissing = true
            switch problem {
            case .missing(let root):
                finish(.failed(L("Sieťový disk \(root) nie je pripojený – prenos sa nespustil, aby nič nezapísal na tento počítač.")))
            case .otherServer(let root):
                finish(.failed(L("Na mieste sieťového disku \(root) je teraz pripojený iný server – prenos sa nespustil.")))
            }
            return
        }

        // Posledná poistka pre úlohy, ktoré neprešli oknom (uložené úlohy, príkazový riadok).
        if options.viaSSH != true,
           let problem = RsyncCommand.remoteProblem(in: options.sources + [options.destination], tool: tool) {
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
        setFrozen(false)
        if let h = helper, h.isRunning { h.terminateTree() }
        if let p = process, p.isRunning { p.terminateTree() } else if helper?.isRunning != true { finish(.cancelled) }
    }

    func togglePause() {
        guard process?.isRunning == true else { return }
        if state == .running {
            setFrozen(true)
            state = .paused
            log(L("\n[pozastavené]\n"))
        } else if state == .paused {
            setFrozen(false)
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
            setFrozen(false)
            state = .running
        }
        p.terminateTree()
    }

    /// Vyradí jeden zo zdrojov (prenos viacerých súborov naraz). Čakajúci prenos ho len odoberie; bežiaci sa
    /// preruší a hneď naviaže bez neho – už prenesené súbory rsync preskočí, rozrobený dokončí (--partial).
    func skip(source: String) {
        guard state.isActive, options.sources.count > 1, options.sources.contains(source) else { return }
        options.sources.removeAll { $0 == source }
        log(L("\n[vynechané z prenosu: \((source as NSString).lastPathComponent)]\n"))
        onUpdate?(self)
        guard case .transfer = phase, let p = process, p.isRunning else { return }
        pendingRestart = true
        if state == .paused {
            setFrozen(false)
            state = .running
        }
        p.terminateTree()
    }

    /// Dá sa ešte vyradiť? (prenos viacerých položiek, pred overením)
    var canSkipSources: Bool {
        guard options.sources.count > 1, options.viaSSH != true else { return false }
        if state == .queued { return true }
        if case .transfer = phase, state.isActive { return true }
        return false
    }

    /// Zdroj sa už preniesol? rsync berie položky podľa mena – všetky pred práve prenášanou sú hotové.
    func isDone(source: String) -> Bool {
        guard state.isActive, state != .queued, case .transfer = phase, !currentFile.isEmpty else { return false }
        let current = currentFile.split(separator: "/").first.map(String.init) ?? currentFile
        let name = (source as NSString).lastPathComponent
        return name != current && name.compare(current, options: .literal) == .orderedAscending
    }

    // MARK: - Stav pre UI

    var statusText: String {
        switch state {
        case .queued:
            return L("Čaká vo fronte")
        case .running, .paused:
            if phase == .verify && state == .running {
                return L("Overuje sa obsah kontrolnými súčtami…")
            }
            var parts = [state == .paused ? L("Pozastavené") : phase.title]
            if let percent { parts.append("\(percent) %") }
            if state == .running {
                if !speed.isEmpty { parts.append(speed) }
                if !eta.isEmpty, case .transfer = phase { parts.append(L("zostáva \(eta)")) }
            }
            return parts.joined(separator: " · ")
        case .succeeded:
            if options.mode == .verify {
                return differences.isEmpty ? L("✓ Zhoduje sa") : L("⚠︎ Rozdielov: \(differences.count)")
            }
            return L("✓ Hotovo") + (options.dryRun ? L(" (nanečisto)") : "") + (verified ? L(" · overené") : "")
                + " · \(durationText)"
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

        // Medzi fázami (overenie, mazanie zdroja) mohol sieťový disk zmiznúť, napr. pri uspaní.
        if index > 0, let problem = NetworkVolumes.rootProblem(options) {
            networkVolumeMissing = true
            switch problem {
            case .missing(let root):
                finish(.failed(L("Sieťový disk \(root) medzičasom zmizol – prenos sa zastavil, aby nič nezapísal na tento počítač.")))
            case .otherServer(let root):
                finish(.failed(L("Na mieste sieťového disku \(root) je teraz pripojený iný server – prenos sa zastavil.")))
            }
            return
        }

        if phase == .cleanup {
            runCleanup()
            return
        }
        if options.viaSSH == true {
            runSSHCopy()
            return
        }

        let args = RsyncCommand.arguments(phase: phase, options: options, tool: tool)
        log("\n=== \(phase.title) ===\n$ \(RsyncCommand.display(phase: phase, options: options, tool: tool))\n")

        let p = Process()
        p.setExact(tool: tool.path, arguments: args)
        let pipe = Pipe()
        // Chyby idú osobnou rúrou: riadok vo výpise názvov súborov („Permission denied …“) tak nie je chyba.
        let errorPipe = Pipe()
        p.standardOutput = pipe
        p.standardError = errorPipe
        p.standardInput = FileHandle.nullDevice
        p.environment = SSH.environment(host: (options.sources + [options.destination]).compactMap { RemoteLocation($0)?.host }.first)

        let reader = pipe.fileHandleForReading
        reader.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { self?.consume(data) }
        }
        let errorReader = errorPipe.fileHandleForReading
        errorReader.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            DispatchQueue.main.async { self?.consumeErrors(data) }
        }
        p.terminationHandler = { [weak self] proc in
            reader.readabilityHandler = nil
            errorReader.readabilityHandler = nil
            let rest = try? reader.readToEnd()
            let errorRest = try? errorReader.readToEnd()
            DispatchQueue.main.async {
                guard let self else { return }
                if let rest, !rest.isEmpty { self.consume(rest) }
                self.flushBuffer()
                if let errorRest, !errorRest.isEmpty { self.consumeErrors(errorRest) }
                self.flushErrorBuffer()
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
            failedStatus = status
            let detail = errorDetail.map { " – \($0)" } ?? ""
            finish(.failed(L("rsync skončil s kódom \(status)\(detail)")))
            return
        }
        if phase == .verify {
            if differences.isEmpty {
                verified = true
                log(L("\nOverenie: zdroj a cieľ sa zhodujú.\n"))
            } else {
                log(L("\nOverenie – rozdielov: \(differences.count).\n"))
                if options.mode != .verify {
                    let tail = options.mode == .move ? L(" – zdroj ostal nedotknutý") : ""
                    finish(.failed(L("Overenie našlo rozdiely (\(differences.count))\(tail)")))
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

    // MARK: - Prenos cez SSH (server bez rsyncu)

    private func runSSHCopy() {
        let plan: SSHCopy.Plan
        switch SSHCopy.plan(options) {
        case .success(let p): plan = p
        case .failure(let e):
            finish(.failed(e.message))
            return
        }
        log(L("\n=== Prenos cez SSH (bez rsyncu) ===\n") + "$ \(plan.display)\n")
        if options.dryRun {
            log(L("Nanečisto: nič sa neprenieslo.\n"))
            finish(.succeeded)
            return
        }
        if let error = plan.prepare?() {
            finish(.failed(error))
            return
        }
        // Zápis do rúry, ktorú druhá strana zavrela, nesmie zhodiť appku.
        #if !os(Windows)
        signal(SIGPIPE, SIG_IGN)
        #endif
        func make(_ c: SSHCopy.Command) -> Process {
            let p = Process()
            p.setExact(tool: c.tool, arguments: c.arguments)
            p.environment = c.environment
            return p
        }
        let producer = plan.producer.map(make)
        let consumer = make(plan.consumer)
        let data = Pipe()
        let feed = Pipe()
        // Každý proces má vlastnú rúru na chyby – jednu rúru by si Process po prvom spustení zavrel.
        let errors = [Pipe(), Pipe()]
        producer?.standardInput = FileHandle.nullDevice
        producer?.standardOutput = data
        producer?.standardError = errors[0]
        consumer.standardInput = feed
        consumer.standardOutput = errors[1]
        consumer.standardError = errors[1]
        if producer == nil {
            // Rúry pre proces, ktorý nebeží, sa hneď zavrú – inak by sa na ich koniec čakalo naveky.
            try? errors[0].fileHandleForWriting.close()
            try? data.fileHandleForWriting.close()
        }
        for pipe in errors {
            pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
                let chunk = handle.availableData
                guard !chunk.isEmpty else { return }
                DispatchQueue.main.async { self?.sshErrorOutput(chunk) }
            }
        }
        do {
            try consumer.run()
            try producer?.run()
        } catch {
            if consumer.isRunning { consumer.terminateTree() }
            _ = plan.complete?(false)
            finish(.failed(L("Prenos cez SSH sa nepodarilo spustiť: \(error.localizedDescription)")))
            return
        }
        process = consumer
        helper = producer
        let total = plan.total
        let removal = plan.removal
        let complete = plan.complete
        let roots = plan.tarRoots
        let excludes = plan.excludes
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let writer = feed.fileHandleForWriting
            var sent: Int64 = 0
            let begin = Date()
            var lastUpdate = Date.distantPast
            var archiveError: String?
            func forward(_ chunk: Data) throws {
                try writer.write(contentsOf: chunk)
                sent += Int64(chunk.count)
                if Date().timeIntervalSince(lastUpdate) > 0.5 {
                    lastUpdate = Date()
                    let elapsed = max(0.1, Date().timeIntervalSince(begin))
                    let done = sent
                    DispatchQueue.main.async { self?.sshProgress(sent: done, total: total, elapsed: elapsed) }
                }
            }
            if producer == nil {
                do {
                    try TarWriter(excludes: excludes, write: forward).archive(roots)
                } catch {
                    if consumer.isRunning { archiveError = error.localizedDescription }
                }
            } else {
                let reader = data.fileHandleForReading
                while true {
                    let chunk = reader.availableData
                    if chunk.isEmpty { break }
                    do { try forward(chunk) } catch { break }
                }
            }
            try? writer.close()
            producer?.waitUntilExit()
            consumer.waitUntilExit()
            for pipe in errors {
                pipe.fileHandleForReading.readabilityHandler = nil
                if let rest = try? pipe.fileHandleForReading.readToEnd(), !rest.isEmpty {
                    DispatchQueue.main.async { self?.sshErrorOutput(rest) }
                }
            }
            let producerStatus = producer?.terminationStatus ?? (archiveError == nil ? 0 : 1)
            var ok = producerStatus == 0 && consumer.terminationStatus == 0
            let completeError = complete?(ok && self?.cancelled == false)
            if completeError != nil { ok = false }
            let removeError = ok && self?.cancelled == false ? removal?() : nil
            let status = consumer.terminationStatus != 0 ? consumer.terminationStatus : producerStatus
            DispatchQueue.main.async {
                guard let self else { return }
                self.process = nil
                self.helper = nil
                if self.cancelled { self.finish(.cancelled); return }
                if let archiveError { self.sshErrorOutput(Data((archiveError + "\n").utf8)) }
                if let completeError { self.sshErrorOutput(Data((completeError + "\n").utf8)) }
                guard ok else {
                    let detail = self.errorDetail.map { " – \($0)" } ?? ""
                    self.finish(.failed(L("Prenos cez SSH skončil s kódom \(status)\(detail)")))
                    return
                }
                let size = ByteCountFormatter.string(fromByteCount: sent, countStyle: .file)
                self.log(L("\nPrenesené: \(size)\n"))
                if let removeError {
                    self.finish(.failed(L("Skopírované, ale zdroj sa nepodarilo zmazať: \(removeError)")))
                    return
                }
                if removal != nil { self.log(L("Zdroj zmazaný.\n")) }
                self.finish(.succeeded)
            }
        }
    }

    private func sshProgress(sent: Int64, total: Int64?, elapsed: Double) {
        guard state.isActive else { return }
        if let total, total > 0 { percent = min(99, Int(sent * 100 / total)) }
        let rate = Int64(Double(sent) / elapsed)
        speed = ByteCountFormatter.string(fromByteCount: rate, countStyle: .file) + "/s"
        if let total, total > sent, rate > 0 {
            let left = Int((total - sent) / rate)
            eta = String(format: "%d:%02d:%02d", left / 3600, left / 60 % 60, left % 60)
        }
        currentFile = ByteCountFormatter.string(fromByteCount: sent, countStyle: .file)
        onUpdate?(self)
    }

    /// Riadok chyby do správy: konkrétna príčina („rsync: … No such file …“) pred súhrnom „rsync error: … (code 23)“.
    private var errorDetail: String? {
        errorLines.last { !$0.hasPrefix("rsync error:") && !$0.hasPrefix("rsync warning:") } ?? errorLines.last
    }

    private func sshErrorOutput(_ chunk: Data) {
        let text = String(decoding: chunk, as: UTF8.self)
        log(text)
        for line in text.split(separator: "\n") where !line.trimmingCharacters(in: .whitespaces).isEmpty {
            errorLines.append(String(line))
            if errorLines.count > 50 { errorLines.removeFirst() }
        }
    }

    /// Zmaže prázdne priečinky pod `path` (odkazy sa nenasledujú); s `dropJunk` aj súbory .DS_Store, ktoré sa neprenášali
    /// a kvôli ktorým by v zdroji ostali „prázdne“ priečinky. Vráti true, keď zmizol aj samotný priečinok.
    /// Bez nástroja find, aby to isté fungovalo aj na Windowse.
    @discardableResult
    static func pruneEmpty(_ path: String, removeSelf: Bool, dropJunk: Bool) -> Bool {
        let fm = FileManager.default
        guard let type = (try? fm.attributesOfItem(atPath: path))?[.type] as? FileAttributeType, type == .typeDirectory,
              let names = try? fm.contentsOfDirectory(atPath: path) else { return false }
        #if os(Windows)
        if WindowsFiles.isReparsePoint(path) { return false }
        #endif
        var left = 0
        for name in names {
            let child = (path as NSString).appendingPathComponent(name)
            #if os(Windows)
            // Spojenia a odkazy sa nenasledujú ani nemažú: nechajú priečinok „neprázdny“.
            if WindowsFiles.isReparsePoint(child) { left += 1; continue }
            #endif
            let childType = (try? fm.attributesOfItem(atPath: child))?[.type] as? FileAttributeType
            if childType == .typeDirectory {
                if !pruneEmpty(child, removeSelf: true, dropJunk: dropJunk) { left += 1 }
            } else if dropJunk, name == ".DS_Store", childType == .typeRegular, (try? fm.removeItem(atPath: child)) != nil {
                continue
            } else {
                left += 1
            }
        }
        guard left == 0, removeSelf else { return false }
        #if os(Windows)
        return WindowsFiles.removeEmptyDirectory(path)
        #else
        return rmdir(path) == 0
        #endif
    }

    /// Po presune zmaže prázdne priečinky, ktoré po --remove-source-files ostali v zdroji (aj na serveri).
    private func runCleanup() {
        log("\n=== \(phase.title) ===\n")
        let contentsOnly = options.contentsOnly
        let dropDSStore = options.excludeDSStore
        let dirs = options.sources.filter { RsyncCommand.isDirectory($0) }
        let remotes = options.viaSSH == true ? [] : options.sources.compactMap { RemoteLocation($0) }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            for dir in dirs { RsyncJob.pruneEmpty(dir, removeSelf: !contentsOnly, dropJunk: dropDSStore) }
            // Na serveri to isté jedným príkazom find; čo nie je priečinok alebo už neexistuje, find len preskočí.
            let group = DispatchGroup()
            for remote in remotes where !remote.path.isEmpty && remote.path != "/" {
                let root = remote.path.hasPrefix("/") ? remote.path : "./" + remote.path
                group.enter()
                SSH.run(host: remote.host, command: "find \(SSH.quote(root)) -depth\(contentsOnly ? " -mindepth 1" : "") -type d -empty -delete 2>/dev/null") { _, _ in
                    group.leave()
                }
            }
            DispatchQueue.main.async {
                group.notify(queue: .main) {
                    guard let self else { return }
                    for dir in dirs where FileManager.default.fileExists(atPath: dir) && !contentsOnly {
                        self.log(L("Priečinok nie je prázdny, ostáva v zdroji: \(dir)\n"))
                    }
                    self.phaseEnded(status: 0)
                }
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

    /// Výstup rsyncu na stderr: riadky chýb pre správu o zlyhaní.
    private func consumeErrors(_ data: Data) {
        logHandle?.write(data)
        onOutput?(self, String(decoding: data, as: UTF8.self))
        errorBuffer.append(data)
        while let i = errorBuffer.firstIndex(where: { $0 == 10 || $0 == 13 }) {
            let line = String(decoding: errorBuffer[errorBuffer.startIndex..<i], as: UTF8.self)
            errorBuffer.removeSubrange(errorBuffer.startIndex...i)
            handleErrorLine(line)
        }
    }

    private func flushErrorBuffer() {
        guard !errorBuffer.isEmpty else { return }
        let line = String(decoding: errorBuffer, as: UTF8.self)
        errorBuffer.removeAll()
        handleErrorLine(line)
    }

    private func handleErrorLine(_ raw: String) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return }
        if RemoteLister.isMissingRsync(line) {
            errorLines.append(RemoteLister.missingRsyncMessage)
            return
        }
        if line.hasPrefix("rsync:") || line.hasPrefix("rsync error:") || line.hasPrefix("rsync warning:")
            || line.hasPrefix("ssh:") || line.contains("Permission denied") {
            errorLines.append(line)
            if errorLines.count > 50 { errorLines.removeFirst() }
        }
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

        if case .transfer = phase {
            currentFile = line
        }
        return false
    }

    // MARK: - Signály

    /// Pozastaví (true) alebo pustí ďalej (false) rsync aj procesy, ktoré spustil (ssh).
    private func setFrozen(_ frozen: Bool) {
        guard let p = process, p.isRunning else { return }
        #if os(Windows)
        // Windows nemá SIGSTOP: zastavia sa vlákna rsyncu aj procesov, ktoré spustil (sh, ssh).
        // Púšťa sa len to, čo sme sami zastavili – vlákna, ktoré si pozastavilo MSYS2, sa nechávajú tak.
        guard frozen || state == .paused else { return }
        p.setTreeFrozen(frozen)
        #else
        let root = p.processIdentifier
        for pid in Self.descendants(of: root) + [root] {
            kill(pid, frozen ? SIGSTOP : SIGCONT)
        }
        #endif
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
