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
    /// Pri prenose server → server sa po kontrole nahradí rsyncom na serveri A (verzia a `isModern` podľa A).
    private(set) var tool: RsyncTool
    let logURL: URL
    var doneURL: URL { logURL.appendingPathExtension("done") }
    private(set) var started = Date()
    /// Koľkokrát sa prenos spustil (z fronty najviac raz).
    private(set) var launches = 0
    /// Čaká vo fronte na odpoveď: cieľ sa od kontroly zmenil.
    private(set) var awaitingAnswer = false
    private(set) var finished: Date?

    private(set) var state: State = .running {
        didSet {
            if state == .running { KeepAwake.acquire(for: self) } else { KeepAwake.release(for: self) }
            // Čas pozastavenia sa nepočíta ani do trvania, ani do rýchlosti a odhadu.
            if state == .paused {
                if pausedSince == nil { pausedSince = Date() }
            } else if let since = pausedSince {
                pausedTotal += Date().timeIntervalSince(since)
                pausedSince = nil
                sshWindow.reset()
            }
        }
    }
    private var pausedSince: Date?
    private var pausedTotal: TimeInterval = 0
    private var phasePausedBase: TimeInterval = 0
    private var sshWindow = RateWindow()
    private(set) var phase: Phase = .transfer(removeSources: false)
    private(set) var percent: Int?
    private(set) var speed = ""
    private(set) var eta = ""
    private(set) var currentFile = ""
    /// Prvých `maxDifferences` riadkov rozdielov; skutočný počet je v `differenceCount` (nepriateľský server by ich inak
    /// vedel posielať bez konca).
    private(set) var differences: [String] = []
    private(set) var differenceCount = 0
    static let maxDifferences = 10_000
    /// Dlhší riadok nie je riadok priebehu ani názov súboru, ktorému veríme; uchová sa len jeho začiatok.
    static let maxLineLength = 500
    private(set) var errorLines: [String] = []
    /// Fáza overenia kontrolnými súčtami prebehla a zdroj s cieľom sa zhodujú.
    private(set) var verified = false
    /// Návratový kód rsyncu (alebo ssh), ktorým prenos zlyhal – rscc podľa neho rozlíši nedostupný server.
    private(set) var failedStatus: Int32?
    /// Zapamätaný sieťový disk pri spustení nebol pripojený – naplánovaný prenos to skúsi znova neskôr.
    private(set) var networkVolumeMissing = false
    /// Súbory nad 4 GB, ktoré cieľ FAT32 neuloží (pozri FAT32Limit): pre nich sa prenos nespustil, alebo ich vynechal.
    private(set) var tooBig: [String] = []
    private var skippedTooBig = false
    /// Prenos server → server: výsledok kontroly dvojice, keď prenos neprešiel (auth, hostKey, noRsync, unreachable, proxy…).
    private(set) var pairResult: String?
    /// Priamy prenos A → B: plán z kontroly dvojice; nil = bežný prenos.
    private var pairPlan: RemotePair.Plan?
    /// Prenos cez tento počítač: dočasný priečinok, bežiaca čiastková úloha a jej názov pre okno.
    private var relayFolder: URL?
    private var relayChild: RsyncJob?
    private var relayStages: [RelayStage] = []
    private var relayStage = 0
    private(set) var relayStageTitle = ""

    private enum RelayStage { case download, upload, checkSource, removeSource, finalUpload }
    /// Od mazania zdroja pri presune cez tento počítač môže byť dočasná kópia jediná – pri chybe ostane.
    private var relayKeep = false
    /// Okno appky nastaví true: upratovanie dočasných kópií potom nebrzdí hlavné vlákno.
    static var cleanupInBackground = false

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

    /// Mazací prechod presunu so serverom už dlho nič nerobí (pozri StallGuard).
    private(set) var stalled = false
    /// Nikto pri tom nesedí (--headless, naplánovaný prenos): zaseknutý prenos sa zastaví a skončí chybou.
    var unattended = false
    private var stallFailure: String?
    #if os(macOS)
    private var stallMonitor: StallMonitor?
    #endif

    var onUpdate: ((RsyncJob) -> Void)?
    var onFinish: ((RsyncJob) -> Void)?
    /// Surový výstup (vrátane \r pri prepisovaní riadka s priebehom) pre výpis v okne.
    var onOutput: ((RsyncJob, String) -> Void)?

    private var phases: [Phase] = []
    private var index = 0
    private var process: Process?
    /// Riadiaci kanál skriptu na serveri A pri prenose server → server (vstup ssh).
    private var pairControl: PairControl?
    /// Pri prenose cez SSH druhý proces (ten, ktorý dáta posiela).
    private var helper: Process?
    /// Prenos cez SSH ešte dobieha (aj presun na miesto a mazanie zdroja) – výsledok ohlási sám.
    private var sshRunning = false
    private var sshLimit: Double = 0
    private var logHandle: FileHandle?
    private var buffer = Data()
    /// Nedokončený riadok zo stderr rsyncu (chyby sa zbierajú len odtiaľ, nie z výpisu názvov súborov).
    private var errorBuffer = Data()
    private var cancelled = false
    private var pendingRestart = false
    /// Windows: prostredie MSYS2 občas zlyhá hneď pri štarte sh („sh.exe: *** fatal error - add_item … failed“, kód 256), skôr
    /// než sa spustí náš príkaz – najmä keď sa práve ukončil iný jeho proces (vyradenie súboru, zmena limitu). Nič sa ešte
    /// nestalo, preto sa fáza spustí znova.
    static var launchRetryDelay = 0.3
    static var launchFailureStatus: Int32 = 256   // skúška mimo Windowsu nastaví iný (kód procesu je tam najviac 255)
    static let launchAttempts = 3
    private var launchFailure: String?
    private var launchRetries = 0
    private var phaseOutput = false
    private var legacyDone = 0
    private var legacyTotal = 0
    /// Odhad zostávajúceho času z bajtov a percent (čas z riadku rsyncu nie je spoľahlivý, pozri TransferEstimate).
    private var estimate = TransferEstimate()
    private var phaseStarted = Date()
    /// Presun: súbory, o ktorých rsync tvrdí, že v zdroji už nie sú (pozri `removeLeftovers`).
    private var alreadyRemoved: [String] = []
    /// Zdroj na FAT/exFAT: atribúty zo súborov „._“ dopĺňa appka (pozri FATAttributes).
    private var fatAttributes = false
    /// Mená, ktoré rsync v tejto úlohe naozaj prenášal (len keď ich treba: preskakovanie s overením alebo FATAttributes).
    private var sentNames: Set<String> = []
    /// Len pre FATAttributes: aj nezmenené položky a po overení všetky.
    private var listedNames: Set<String> = []
    #if os(macOS)
    /// Zrkadlenie na FAT/exFAT (FATMirror): rsync beží bez --delete a položky navyše maže appka. Rozhodne sa raz pri štarte.
    private var fatMirror = false
    private var attributesCopied = false
    private var attributesChecked = false
    private var attributesBusy = false
    /// Riadky overenia o súboroch „._“, o ktorých sa rozhodne až porovnaním atribútov.
    private var companionLines: [String] = []
    private let attributesStop = FATAttributes.Stop()
    private var fatStep: FATMirror.Step?
    /// Tento beh fázy už má krok pred (resp. po) rsyncu za sebou.
    private var fatReady = false
    private var fatDone = false
    private var fatDeleted = 0
    #endif

    /// Riadky, ktoré rsync píše okrem názvov súborov (súhrn --stats, hlásenia, chyby) – nie sú „práve prenášaný súbor“.
    private static let noiseRegex = try! NSRegularExpression(
        pattern: #"^(?:Number of |Total |File list |Literal data|Matched data|sent |total size|Transfer starting|sending incremental|receiving incremental|receiving file list|building file list|[0-9]+ files?(?:\.\.\.| to consider)|created directory|rsync[:(]|rsync error|rsync warning|ssh:|WARNING:|IO error|skipping |cannot |delta-transmission)"#)

    private static let progressRegex = try! NSRegularExpression(
        pattern: #"^\s*([0-9.,]+[A-Za-z]*)\s+([0-9]{1,3})%\s+(\S+/s)\s+([0-9?]+:[0-9?]{2}:[0-9?]{2})"#)   // len ASCII číslice: `\d` pozná aj iné písma
    private static let toCheckRegex = try! NSRegularExpression(pattern: #"to-ch(?:ec)?k=([0-9]+)/([0-9]+)"#)
    private static let itemizeRegex = try! NSRegularExpression(
        pattern: #"^(?:[<>ch][fdLDS][^ ]{7,14}|\*deleting) +(.+)$"#, options: .dotMatchesLineSeparators)   // U+2028/U+0085 v názve

    deinit { KeepAwake.release(for: self) }

    init(options: JobOptions, tool: RsyncTool) {
        // Cez tar a ssh sa vlastné parametre neposielajú (a neznáme sa tam odmietnu).
        var options = options.viaSSH == true ? options : RsyncCommand.adoptSkipping(options)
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
        if options.viaSSH == true || options.viaMac == true { phases = [.transfer(removeSources: false)] }
        phase = phases[0]
    }

    // MARK: - Ovládanie

    /// Zaradí úlohu do fronty; spustí sa neskôr cez `start()`.
    func markQueued() {
        state = .queued
        onUpdate?(self)
    }

    func setAwaitingAnswer(_ on: Bool) {
        awaitingAnswer = on
        onUpdate?(self)
    }

    /// Zoznam preskočených pre prenos, ktorý ešte čaká vo fronte.
    func setSkipList(_ path: String) {
        if state == .queued {
            options.skipListPath = path
            options.skippedByAnswer = true
        }
    }

    /// Čakajúci prenos, ktorý sa nesmie spustiť: skončí chybou.
    func refuse(_ message: String) {
        guard state == .queued else { return }
        FileManager.default.createFile(atPath: logURL.path, contents: nil, attributes: [.posixPermissions: 0o600])
        logHandle = try? FileHandle(forWritingTo: logURL)
        log("Rsync Commander – \(options.shortTitle)\n")
        finish(.failed(message))
    }

    // Verzie pri opakovanom spustení (pozri VersionRuns).
    /// Dočasné priečinky ďalších spustení; pripoja sa naraz na konci úlohy, keď je v cieli konečný obsah.
    private var versionRuns: [VersionRuns.Run] = []
    private var versionsMerging = false
    /// Bežia kontroly pred spustením (mimo hlavného vlákna: pomalý alebo odpojený disk by zamrazil okno).
    private var preparing = false
    /// Server rozšírené atribúty neprijíma: prenos ide bez nich a výsledok to povie.
    private(set) var xattrsDropped = false
    /// Odkazy mimo prenášaného stromu, ktoré `--safe-links` nepreniesol (ostali v zdroji).
    private(set) var skippedLinks: [String] = []
    /// Ďalšie položky, ktoré sa zámerne nepreniesli: ostali v zdroji a to, čo je na ich mieste v cieli, sa nechalo tak.
    private(set) var keptItems: [String] = []
    /// Výpis zdroja pred prenosom; zrušenie úlohy ho zastaví.
    private var listing = FolderCompare.Run()
    /// Prenos cez tento počítač, ktorý v cieli maže: výpis zdroja na porovnanie s dočasnou kópiou.
    private var relayItems: [TransferGuard.SourceItem] = []
    /// To isté aj s tým, čo úloha vynecháva (nil = nevynecháva nič).
    private var relayEverything: [TransferGuard.SourceItem]?
    /// Cesty v cieli, ktoré nahrávanie nesmie zmazať (iný zápis mena položky, ktorá v dočasnej kópii chýba).
    private var relayProtected: [String] = []
    private var keepStop = VersionRuns.KeepStop()
    /// Kópie z `VersionRuns.keepBlockers`, ktoré sa po skončení úlohy zmažú alebo presunú medzi verzie.
    private var blockers = VersionRuns.Blockers()
    private var versionsExisted = false
    /// Koľko spustení s prenosom už skončilo (pri cieli na serveri dostane ďalšie vlastný priečinok).
    private var writingRuns = 0

    private var remoteBackupDir: String? {
        guard writingRuns > 0, let dir = options.backupDir, JobOptions.isSafeBackupDir(dir),
              RsyncCommand.isRemote(options.destination) || RemoteLocation(options.destination) != nil else { return nil }
        var base = dir
        while base.hasSuffix("/") { base.removeLast() }
        // Jednoslovný priečinok: dovnútra, inak by ho zrkadlenie nevylúčilo a pri opakovaní z neho mazalo.
        return base + (base.contains("/") ? "" : "/rsc-beh") + String(format: "-%02d", writingRuns + 1)
    }

    /// Odvodený priečinok verzií, ktorý by rsync nedostal (pridlhé meno): bez neho by prepisoval bez verzií.
    private func refuseUnusableVersions(_ dir: String?) -> Bool {
        guard let dir, let own = options.backupDir, JobOptions.isSafeBackupDir(own), !JobOptions.isSafeBackupDir(dir) else { return false }
        finish(.failed(L("Názov priečinka verzií je pridlhý – prenos sa zastavil, aby neprepísal súbory bez uloženia starších verzií.")))
        return true
    }

    private static func keptVersions(_ run: VersionRuns.Run) -> String {
        L("Časť starších verzií ostala v priečinku \(run.staging).")
    }

    /// Presunie verzie z dočasných priečinkov k ostatným (v poradí spustení), mimo hlavného vlákna.
    private func mergeVersions(_ runs: [VersionRuns.Run], then: @escaping (_ left: [VersionRuns.Run]) -> Void) {
        versionsMerging = true
        let options = options, partial = !versionsExisted
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let left = runs.filter { !VersionRuns.merge($0, options: options, partial: partial && !$0.relative.isEmpty) }
            DispatchQueue.main.async {
                runs.forEach(VersionRuns.done)
                guard let self, self.state.isActive else { return }
                self.versionsMerging = false
                for run in left { self.log(Self.keptVersions(run) + "\n") }
                then(left)
            }
        }
    }

    func start() {
        launches += 1
        state = .running
        listing = FolderCompare.Run()
        started = Date()
        pausedTotal = 0
        pausedSince = nil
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

        if let name = TransferGuard.duplicateName(options) {
            finish(.failed(L("Viac zdrojov sa volá „\(name)“ – v cieli by sa prepísali navzájom. Prenos sa nespustil; preneste ich po jednom alebo do rôznych priečinkov.")))
            return
        }

        if let option = TransferGuard.refusedOption(options) {
            finish(.failed(TransferGuard.refusedOptionMessage(option)))
            return
        }

        startWithTool()
    }

    /// Po `start`: chýbajúci rsync sa skúsi nájsť znova a zistí sa, čo vie rsync na serveri (mimo hlavného vlákna).
    private func startWithTool() {
        // Neplatný prenos medzi servermi skončí hneď, bez pýtania sa serverov (a hesla).
        if case .invalid(let message) = RemotePair.layout(options) {
            finish(.failed(message))
            return
        }
        let launch = launches
        // Až pri štarte: prenos z frontu mohol vzniknúť skôr, než bol disk pripojený.
        let current = tool.forDestination(options.destination, extraArgs: options.extraArgs)
        if current.path != tool.path { log("FAT32: rsync \(current.version) (\(current.path))\n") }
        // Pri prenose server → server sa tu pýtame zdrojového servera (kvôli výpisu), cieľového až v `startPair`.
        var asked = options.destination
        if case .pair(let sources, _) = RemotePair.layout(options) { asked = sources[0].full }
        // Cez tento počítač: len zdroj (kvôli výpisu pred zrkadlením), cieľ rieši až čiastková úloha.
        let paths = options.viaSSH == true ? [] : options.viaMac == true ? [asked] : [asked] + options.sources
        if current.isMissing || ServerRsync.needsProbe(current, paths: paths, extraArgs: options.extraArgs) {
            let extra = options.extraArgs
            let destination = options.destination
            preparing = true
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                var found = current
                if found.isMissing { RsyncTool.refresh(); found = RsyncTool.current.forDestination(destination, extraArgs: extra) }
                found = ServerRsync.tool(found, paths: paths, extraArgs: extra)
                DispatchQueue.main.async {
                    guard let self, self.preparing, self.launches == launch, self.state.isActive, !self.cancelled else { return }
                    self.preparing = false
                    self.tool = found
                    self.startWithServer()
                }
            }
            return
        }
        tool = ServerRsync.tool(current, paths: paths, extraArgs: options.extraArgs)   // len z pamäte
        startWithServer()
    }

    /// Čo sa so serverom, ktorého rsync je starý, nesmie spustiť; inak záznam o tom, čo sa vynechá.
    private func serverProblem(_ tool: RsyncTool) -> String? {
        guard let server = tool.server else { return nil }
        log(L("rsync na serveri: \(server.version) – staršie voľby sa mu neposielajú.") + "\n")
        if options.xattrs, !server.takesXattrs, !options.dryRun, options.mode != .verify {
            if options.mode == .move { return ServerRsync.moveXattrsMessage }
            xattrsDropped = true
            log(L("Rozšírené atribúty sa na tento server neprenášajú (jeho rsync ich neprijíma).") + "\n")
        }
        return nil
    }

    private func startWithServer() {
        // Žiadny použiteľný rsync (poškodená inštalácia): radšej nič než openrsync. Prenos cez tar po ssh a priamy
        // prenos medzi servermi miestny rsync nepotrebujú.
        if tool.isMissing, options.viaSSH != true {
            var direct = false
            if case .pair = RemotePair.layout(options), options.viaMac != true { direct = true }
            if !direct {
                finish(.failed(L("Nenašiel sa rsync, ktorým sa dá bezpečne prenášať (pribalený v appke chýba a novší z Homebrew nie je). Nainštalujte appku znova alebo spustite: brew install rsync")))
                return
            }
        }

        // openrsync: len obyčajné kopírovanie. Skôr, než sa čokoľvek spustí; prenos medzi servermi to rieši sám.
        if options.viaSSH != true, case .none = RemotePair.layout(options), !ServerRsync.isPlainCopy(options) {
            if tool.server?.isOpenrsync == true { finish(.failed(ServerRsync.plainOnlyServerMessage)); return }
            if tool.version.hasPrefix("openrsync") { finish(.failed(ServerRsync.plainOnlyLocalMessage)); return }
        }

        // Zrkadlenie zo servera: najprv sa zdroj vypíše – prázdny či nedostupný by zmazal všetko v cieli.
        if options.mode == .mirror, options.filesFromPath == nil, options.viaSSH != true,
           options.sources.contains(where: { RsyncCommand.isRemote($0) }) {
            let checked = options, current = tool, launch = launches, run = listing
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let problem = TransferGuard.remoteSourceProblem(checked, tool: current, run: run)
                DispatchQueue.main.async {
                    guard let self, self.state.isActive, !self.cancelled, self.launches == launch else { return }
                    if let problem { self.finish(.failed(problem)) } else { self.startChecked() }
                }
            }
            return
        }
        startChecked()
    }

    private func startChecked() {
        // Prenos z jedného servera na druhý: priamo (rsync na A) alebo cez tento počítač.
        switch RemotePair.layout(options) {
        case .invalid(let message):
            finish(.failed(message))
            return
        case .pair(let sources, let destination):
            if options.viaSSH == true {
                finish(.failed(L("Server bez rsyncu (tar cez ssh) sa medzi servermi neprenáša.")))
            } else if options.viaMac == true {
                startRelay(sources: sources)
            } else {
                startPair(source: sources[0], destination: destination)
            }
            return
        case .none:
            if options.viaMac == true {
                finish(.failed(L("Prenos cez tento počítač je len pre prenos z jedného servera na druhý.")))
                return
            }
        }

        // Cloudová adresa sa do rsync nikdy nedostane (ani cez uloženú úlohu, ani cez ssh).
        if (options.sources + [options.destination]).contains(where: { CloudAddress.isCloud($0) }) {
            finish(.failed(CloudRefusal.feature))
            return
        }

        // Posledná poistka pre úlohy, ktoré neprešli oknom (uložené úlohy, príkazový riadok).
        if options.viaSSH != true,
           let problem = RsyncCommand.remoteProblem(in: options.sources + [options.destination], tool: tool) {
            finish(.failed(problem.message))
            return
        }
        if options.viaSSH != true, let problem = serverProblem(tool) {
            finish(.failed(problem))
            return
        }

        preparing = true
        let options = options, launch = launches, current = tool, run = listing
        let stop = VersionRuns.KeepStop()
        keepStop = stop
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let ready = Self.prepare(options, tool: current, stop: stop, run: run)
            DispatchQueue.main.async {
                // Medzitým zrušený (alebo spustený znova): nič sa nespustí.
                guard let self, self.preparing, self.launches == launch, self.state.isActive else {
                    ready.leftovers.forEach(VersionRuns.done)
                    return
                }
                self.preparing = false
                self.blockers = ready.blockers
                // Zrušené počas zapisovania kópií: až teraz je disk v pokoji.
                if self.cancelled {
                    ready.leftovers.forEach(VersionRuns.done)
                    self.finish(.cancelled)
                    return
                }
                self.prepared(ready)
            }
        }
    }

    private struct Preparation {
        var problem: String?
        /// Pozri TransferGuard.aliasedNames.
        var protect: [String] = []
        /// Pozri FATMirror.obstacle; nil = zrkadlí sa cez FATMirror.
        var obstacle: String? = ""
        var attributes = false
        var leftovers: [VersionRuns.Run] = []
        var versionsExisted = false
        var tooBig: [String] = []
        /// Pozri VersionRuns.keepBlockers: čo sa pre istotu skopírovalo vedľa priečinka verzií.
        var blockers = VersionRuns.Blockers()
    }

    /// Kontroly na disku pred spustením; volá sa mimo hlavného vlákna.
    private static func prepare(_ options: JobOptions, tool: RsyncTool, stop: VersionRuns.KeepStop, run: FolderCompare.Run) -> Preparation {
        var ready = Preparation()
        // Cieľ, ktorý je zároveň zdrojom, a zrkadlenie z prázdneho priečinka: nič sa nespustí ani nezmaže.
        ready.problem = TransferGuard.selfProblem(options) ?? TransferGuard.emptySourceProblem(options, tool: tool)
        if ready.problem != nil { return ready }
        (ready.problem, ready.protect) = TransferGuard.aliasedNames(options, tool: tool, run: run)
        if ready.problem != nil { return ready }
        ready.tooBig = FAT32Limit.tooBig(options, tool: tool, run: run)
        if !RsyncCommand.isRemote(options.destination) && !options.dryRun && options.mode != .verify {
            let dest = RsyncCommand.normalizedDestination(options.destination)
            try? FileManager.default.createDirectory(atPath: dest, withIntermediateDirectories: true)
        }
        #if os(macOS)
        ready.obstacle = FATMirror.obstacle(options)
        ready.attributes = FATAttributes.applies(options)
        #endif
        ready.leftovers = VersionRuns.leftovers(options)
        ready.versionsExisted = VersionRuns.exists(options)
        #if os(macOS)
        if options.backupDir != nil, !RsyncCommand.isRemote(options.destination),
           FATMirror.isOnFAT(RsyncCommand.normalizedDestination(options.destination)) {
            do { ready.blockers = try VersionRuns.keepBlockers(options, stop: stop) }
            catch is CancellationError {}   // úlohu uzavrie `cancel` alebo návrat do `startChecked`
            catch {
                ready.problem = L("Staršiu verziu sa nepodarilo uložiť, preto sa nič neprenieslo: \(error.localizedDescription)")
                ready.leftovers.forEach(VersionRuns.done)
            }
        }
        #endif
        return ready
    }

    private func prepared(_ ready: Preparation) {
        if let problem = ready.problem {
            finish(.failed(problem))
            return
        }
        tooBig = ready.tooBig
        if !tooBig.isEmpty {
            log(L("Súbory nad 4 GB, ktoré FAT32 neuloží:") + "\n" + tooBig.joined(separator: "\n") + "\n")
            // Záloha na disk beží sama: prenesie ostatné a na konci to ohlási. Iný prenos sa nespustí; okno ponúkne
            // prenos bez nich, príkazový riadok a plánovač ohlásia dôvod.
            guard options.ownTempDir == true else {
                ready.leftovers.forEach(VersionRuns.done)
                finish(.failed(FAT32Limit.refusedMessage(tooBig)))
                return
            }
            options.extraArgs = [options.extraArgs, FAT32Limit.skipOption].filter { !$0.isEmpty }.joined(separator: " ")
            skippedTooBig = true
        }
        guard protect(ready.protect) else { return }
        #if os(macOS)
        if let obstacle = ready.obstacle {
            if !obstacle.isEmpty { log(L("Disk FAT/exFAT: s touto voľbou (\(obstacle)) sa zrkadlí pôvodným spôsobom rsyncu.\n")) }
        } else {
            fatMirror = true
        }
        if ready.attributes, tool.sendsInfo {
            fatAttributes = true
            // rsync by s -X na súboroch „._“ skončil chybou.
            options.xattrs = false
            // Výpis mien appka potrebuje celý.
            options.extraArgs = RsyncCommand.joinArguments(RsyncCommand.removing(long: ["--quiet", "--info"], short: ["q"],
                                                                                from: RsyncCommand.splitArguments(options.extraArgs)))
            // Presun sa tu overí vždy: mazací prechod bez toho odstráni zo zdroja „._“ skôr, než sú atribúty v cieli.
            if options.mode == .move, !options.dryRun, !phases.contains(.verify) {
                phases = [.transfer(removeSources: false), .verify, .transfer(removeSources: true), .cleanup]
            }
        }
        #endif
        if !ready.blockers.covered {
            log(L("Ochrana starších verzií tento prenos nepokrýva celý (zdroj na serveri, --files-from alebo voľby -R, -L, -k): súbor alebo odkaz na mieste priečinka môže rsync zmazať.") + "\n")
        }
        for item in blockers.items {
            let path = blockers.holding + "/" + item.relative
            log(L("Na mieste priečinka zo zdroja je v cieli súbor alebo odkaz. Počas prenosu je jeho kópia v \(path).") + "\n")
        }
        let leftovers = ready.leftovers
        if leftovers.isEmpty {
            versionsExisted = ready.versionsExisted
            runCurrentPhase()
        } else {
            mergeVersions(leftovers) { [weak self] _ in
                guard let self else { return }
                if self.cancelled { self.finish(.cancelled); return }
                self.versionsExisted = VersionRuns.exists(self.options)
                self.runCurrentPhase()
            }
        }
    }

    /// Pozri TransferGuard.aliasedNames.
    private var protectListPath: String?

    /// Zapíše chránené cesty pre rsync. false = nedalo sa, úloha skončila.
    private func protect(_ paths: [String]) -> Bool {
        let all = paths + (options.protectedPaths ?? [])
        protectListPath = all.isEmpty ? nil : TransferGuard.writeProtectList(all)
        if all.isEmpty || protectListPath != nil { return true }
        finish(.failed(L("Zoznam súborov sa nepodarilo prečítať: \(NSTemporaryDirectory())")))
        return false
    }

    private func noteKept(_ names: [String]) {
        guard !names.isEmpty else { return }
        keptItems += names.filter { !keptItems.contains($0) }
        log(L("\nTieto položky sa nepreniesli: ostali v zdroji a v cieli sa na ich mieste nič nezmenilo:\n") + names.joined(separator: "\n") + "\n")
    }

    func cancel() {
        guard state.isActive else { return }
        cancelled = true
        listing.cancel()
        if let cleanup {
            cleanup.stop()
            return
        }
        if preparing {
            // Kópie sa už zapisujú: prechod sa zastaví, uprace po sebe a úlohu uzavrie až jeho návrat.
            if keepStop.stop() { return }
            preparing = false
            finish(.cancelled)
            return
        }
        // Presúvanie verzií sa dokončí a potom úlohu uzavrie.
        if versionsMerging { return }
        #if os(macOS)
        // Dopĺňanie atribútov sa zastaví a úlohu uzavrie až jeho návrat, aby už nič nezapisovalo.
        if attributesBusy { attributesStop.set(); return }
        #endif
        #if os(macOS)
        if let step = fatStep {
            step.cancel()
            fatStep = nil
            log(L("\nZrušené – v cieli sa už nič ďalšie nezmazalo.\n"))
            finish(.cancelled)
            return
        }
        #endif
        if options.viaMac == true {
            // Čiastková úloha skončí a `relayStageFinished` upratá dočasný priečinok.
            if let child = relayChild { child.cancel() } else { finish(.cancelled) }
            return
        }
        setFrozen(false)
        // Zablokovaný rsync nemusí poslúchnuť SIGTERM.
        if stalled, let p = process { forceStop(p) }
        // Koniec vstupu skript na A chápe ako zrušenie (aj keby sa ssh ukončiť nepodarilo).
        pairControl?.close()
        if let h = helper, h.isRunning { h.terminateTree() }
        if let p = process, p.isRunning { stop(p) } else if helper?.isRunning != true, !sshRunning { finish(.cancelled) }
    }

    /// Proces, ktorý už dostal žiadosť o koniec (okno zrušenie opakuje, kým prenos beží).
    private weak var stopping: Process?

    private func stop(_ p: Process) {
        guard stopping !== p else { return }
        stopping = p
        // Kopírovanie cez ssh+tar nemá čo upratovať signálom: ostáva pri okamžitom ukončení.
        if options.viaSSH == true { p.terminateTree() } else { p.stopTree() }
    }

    func togglePause() {
        guard state == .running || state == .paused, !cancelled else { return }
        if options.viaMac == true {
            // Medzi etapami čiastková úloha nie je: požiadavku si pamätá `state` a ďalšiu etapu podrží `runRelayStage`.
            if let child = relayChild {
                child.togglePause()
                state = child.state == .paused ? .paused : .running
            } else {
                state = state == .paused ? .running : .paused
            }
            onUpdate?(self)
            if state == .running, relayChild == nil, let stage = heldStage {
                heldStage = nil
                runRelayStage(stage)
            }
            return
        }
        #if os(macOS)
        if let step = fatStep, state == .running || state == .paused {
            let pause = state == .running
            step.setPaused(pause)
            state = pause ? .paused : .running
            log(pause ? L("\n[pozastavené]\n") : L("\n[pokračujem]\n"))
            onUpdate?(self)
            return
        }
        #endif
        // Bez bežiaceho procesu (medzi fázami, pri prerušení pred nadviazaním) sa požiadavka len zapamätá v `state`;
        // ďalšia fáza sa spustí až po pokračovaní.
        // Rsync, ktorý sa práve prerušuje a hneď naviaže, sa nezastavuje (zostal by visieť); podrží sa až nový.
        let interrupted = process != nil && stopping === process
        if state == .running {
            if !interrupted { setFrozen(true) }
            state = .paused
            log(L("\n[pozastavené]\n"))
        } else if state == .paused {
            if !interrupted { setFrozen(false) }
            state = .running
            estimate.resetSamples()   // pauza by zriedila rýchlosť
            log(L("\n[pokračujem]\n"))
        }
        onUpdate?(self)
        if state == .running, heldPhase {
            heldPhase = false
            runCurrentPhase()
        }
    }

    var speedLimitMB: Double { options.bwlimitMB }

    /// rsync nevie meniť limit za behu – prenos sa preruší a naviaže s novým limitom.
    func setSpeedLimit(_ mb: Double) {
        guard state.isActive, mb != options.bwlimitMB else { return }
        options.bwlimitMB = mb
        sshLimit = mb
        log(L("\n[zmena limitu rýchlosti: \(mb > 0 ? "\(mb) MB/s" : L("bez limitu"))]\n"))
        if options.viaMac == true {
            relayChild?.setSpeedLimit(mb)
            return
        }
        guard options.viaSSH != true, case .transfer = phase, let p = process, p.isRunning else { return }
        restart(p)
    }

    /// Vyradí jeden zo zdrojov (prenos viacerých súborov naraz). Čakajúci prenos ho len odoberie; bežiaci sa
    /// preruší a hneď naviaže bez neho – už prenesené súbory rsync preskočí, rozrobený dokončí (--partial).
    func skip(source: String) {
        guard canSkipNow, state.isActive, options.viaMac != true, options.viaSSH != true, options.sources.count > 1, options.sources.contains(source) else { return }
        options.sources.removeAll { $0 == source }
        log(L("\n[vynechané z prenosu: \((source as NSString).lastPathComponent)]\n"))
        onUpdate?(self)
        guard case .transfer = phase, let p = process, p.isRunning else { return }
        restart(p)
    }

    /// Preruší rsync a naviaže s novými voľbami. Pozastavený ostane pozastavený: rozbehne sa len preto, aby poslúchol
    /// signál, a nový sa spustí až po pokračovaní (`runCurrentPhase`).
    private func restart(_ p: Process) {
        pendingRestart = true
        if state == .paused { setFrozen(false) }
        stop(p)
    }

    /// Dá sa ešte vyradiť? (prenos viacerých položiek, pred overením)
    var canSkipSources: Bool {
        guard canSkipNow, options.sources.count > 1, options.viaSSH != true, options.viaMac != true else { return false }
        if state == .queued { return true }
        if case .transfer = phase, state.isActive { return true }
        return false
    }

    /// Počas kroku FATMirror sa zdroj vyradiť nedá: zoznam na mazanie vznikol s ním.
    private var canSkipNow: Bool {
        if preparing { return false }
        #if os(macOS)
        return fatStep == nil
        #else
        return true
        #endif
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
            return awaitingAnswer ? L("Čaká na vašu odpoveď") : L("Čaká vo fronte")
        case .running, .paused:
            if stalled && state == .running { return L("Prenos už 10 minút nič nerobí.") }
            if phase == .verify && state == .running {
                return L("Overuje sa obsah kontrolnými súčtami…")
            }
            var parts = [state == .paused ? L("Pozastavené") : (relayStageTitle.isEmpty ? phase.title : "\(relayStageTitle) · \(phase.title)")]
            if let percent { parts.append("\(percent) %") }
            if state == .running {
                if !speed.isEmpty { parts.append(speed) }
                if !eta.isEmpty, case .transfer = phase { parts.append(L("zostáva \(eta)")) }
            }
            return parts.joined(separator: " · ")
        case .succeeded:
            if options.mode == .verify {
                return differenceCount == 0 ? L("✓ Zhoduje sa") : L("⚠︎ Rozdielov: \(differenceCount)")
            }
            return L("✓ Hotovo") + (options.dryRun ? L(" (nanečisto)") : "") + (verified ? L(" · overené") : "")
                + (xattrsDropped ? L(" · bez rozšírených atribútov") : "") + " · \(durationText)" + skippedLinksText + keptItemsText
        case .failed(let message):
            return "✗ \(message)"
        case .cancelled:
            return L("Zrušené")
        }
    }

    private static func sample(_ names: [String]) -> String {
        names.prefix(3).map(printable).joined(separator: ", ") + (names.count > 3 ? " (+\(names.count - 3))" : "")
    }

    /// Meno bez riadiacich znakov (do stavu úlohy, záznamu a terminálu).
    private static func printable(_ name: String) -> String {
        String(String.UnicodeScalarView(name.unicodeScalars.map { $0.properties.generalCategory == .control ? "?" : $0 }))
    }

    private var keptItemsText: String {
        guard !keptItems.isEmpty else { return "" }
        return " · " + L("nepreniesli sa, ostali v zdroji: \(Self.sample(keptItems))")
    }

    private var skippedLinksText: String {
        guard options.viaMac == true, !skippedLinks.isEmpty else { return "" }
        let names = Self.sample(skippedLinks)
        return " · " + L("odkazy mimo prenášaného stromu sa nepreniesli, ostali v zdroji: \(names)")
    }

    var durationText: String {
        let paused = pausedTotal + (pausedSince.map { Date().timeIntervalSince($0) } ?? 0)
        let secs = max(0, Int((finished ?? Date()).timeIntervalSince(started) - paused))
        if secs >= 3600 { return L("\(secs / 3600) h \(secs % 3600 / 60) min") }
        if secs >= 60 { return L("\(secs / 60) min \(secs % 60) s") }
        return "\(secs) s"
    }

    // MARK: - Beh fáz

    /// Pozastavené bez bežiaceho procesu: fáza či etapa, ktorá sa spustí až po pokračovaní.
    private var heldPhase = false
    private var heldStage: Int?

    private func runCurrentPhase() {
        if state == .paused { heldPhase = true; return }
        phase = phases[index]
        percent = nil
        speed = ""
        eta = ""
        estimate.reset()
        phaseStarted = Date()
        if case .transfer(removeSources: true) = phase { alreadyRemoved = [] }
        phasePausedBase = pausedTotal
        sshWindow.reset()
        currentFile = ""
        legacyDone = 0
        legacyTotal = 0
        buffer.removeAll()
        launchFailure = nil
        stallFailure = nil
        phaseOutput = false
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

        #if os(macOS)
        if fatMirror, case .transfer = phase, !options.dryRun, !fatReady {
            runFATStep(.beforeCopy) { [weak self] in
                self?.fatReady = true
                self?.runCurrentPhase()
            }
            return
        }
        fatReady = false
        #endif

        var launchTool = tool.path
        var args: [String]
        var environment: [String: String]
        var input: Data?
        if let plan = pairPlan {
            // Server → server: rsync beží na A; skript ide ako jediný argument ssh, zoznamy súborov cez jeho vstup.
            var launch = phaseOptions
            launch.protectListPath = protectListPath
            if case .transfer = phase, let dir = remoteBackupDir {
                if refuseUnusableVersions(dir) { return }
                launch.backupDir = dir
            }
            let rsyncArguments = RsyncCommand.arguments(phase: phase, options: launch, tool: plan.tool, pair: plan)
            switch plan.payload(launch) {
            case .failure(let message):
                finish(.failed(message))
                return
            case .success(let data):
                input = data.isEmpty ? nil : data
            }
            let script = plan.script(arguments: rsyncArguments, options: launch)
            log("\n=== \(phase.title) ===\n$ ssh \(plan.sourceHost) sh -c '<skript>'\n\(script)")
            launchTool = SSHCopy.sshTool
            args = SSH.options(for: plan.sourceHost) + ["-T", "--", plan.sourceHost, RemotePair.remoteCommand(script)]
            environment = SSH.environment(host: plan.sourceHost)
        } else {
            var launch = phaseOptions
            launch.protectListPath = protectListPath
            if case .transfer = phase {
                let run = VersionRuns.next(launch)
                if let run { versionRuns.append(run) }
                if let dir = run?.relative ?? remoteBackupDir {
                    if refuseUnusableVersions(dir) { return }
                    launch.backupDir = dir
                }
            }
            args = RsyncCommand.arguments(phase: phase, options: launch, tool: tool)
            #if os(macOS)
            // name2: aj nezmenené položky – atribúty môžu chýbať aj tam, kde sa dáta zhodujú.
            if fatAttributes {
                if let i = args.firstIndex(of: "--info=progress2,name1") { args[i] = "--info=progress2,name2" }
                else if phase == .verify { args.insert("--info=name2", at: 0) }
            }
            if fatMirror {
                args = FATMirror.withoutDelete(args)
                // Bez --delete by skúšobný beh skončil chybou na priečinku, ktorý stojí na mieste súboru (pred kopírovaním ho
                // zmaže appka). --force mu ho dovolí „vymeniť“; iba nanečisto, nič sa tým nezmení.
                if options.dryRun, args.contains("--dry-run") { args.insert("--force", at: 0) }
            }
            #endif
            log("\n=== \(phase.title) ===\n$ \(([tool.path] + args).map(RsyncCommand.shellQuote).joined(separator: " "))\n")
            environment = SSH.environment(host: (options.sources + [options.destination]).compactMap { RemoteLocation($0)?.host }.first)
        }

        let p = Process()
        p.setExact(tool: launchTool, arguments: args)
        let pipe = Pipe()
        // Chyby idú osobnou rúrou: riadok vo výpise názvov súborov („Permission denied …“) tak nie je chyba.
        let errorPipe = Pipe()
        p.standardOutput = pipe
        p.standardError = errorPipe
        // Server → server: vstup ostáva otvorený počas celej fázy – je to riadiaci kanál skriptu na A.
        let inputPipe = (input == nil && pairPlan == nil) ? nil : Pipe()
        p.standardInput = inputPipe ?? FileHandle.nullDevice
        p.environment = environment

        let reader = OrderedPipe(pipe.fileHandleForReading) { [weak self] in self?.consume($0) }
        let errorReader = OrderedPipe(errorPipe.fileHandleForReading) { [weak self] in self?.consumeErrors($0) }
        reader.start()
        errorReader.start()
        p.terminationHandler = { [weak self] proc in
            // Až keď je zaradený celý výstup, smie sa vyhodnotiť výsledok.
            reader.finish()
            errorReader.finish()
            DispatchQueue.main.async {
                guard let self else { return }
                self.flushBuffer()
                self.flushErrorBuffer()
                self.phaseEnded(status: proc.terminationStatus)
            }
        }

        do {
            try p.run()
            process = p
            startStallMonitor(p)
            if let inputPipe, pairPlan != nil {
                // Zoznamy súborov pre skript na A, potom riadiace príkazy; zápis mimo hlavného vlákna, v poradí.
                #if !os(Windows)
                signal(SIGPIPE, SIG_IGN)
                #endif
                let control = PairControl(inputPipe.fileHandleForWriting)
                pairControl = control
                if let input { control.send(input) }
            } else if let inputPipe, let input {
                #if !os(Windows)
                signal(SIGPIPE, SIG_IGN)
                #endif
                DispatchQueue.global(qos: .userInitiated).async {
                    try? inputPipe.fileHandleForWriting.write(contentsOf: input)
                    try? inputPipe.fileHandleForWriting.close()
                }
            }
        } catch {
            // Program nebeží: zavrieme naše konce rúr na zápis (inak by čítanie nikdy neskončilo) a uvoľníme čítače.
            try? pipe.fileHandleForWriting.close()
            try? errorPipe.fileHandleForWriting.close()
            reader.finish()
            errorReader.finish()
            finish(.failed(L("rsync sa nepodarilo spustiť: \(error.localizedDescription)")))
        }
    }

    // MARK: - Prenos server → server (priamo)

    private func startPair(source: RemoteLocation, destination: RemoteLocation) {
        log(L("Prenos priamo zo servera \(source.host) na server \(destination.host).\n"))
        let extra = options.extraArgs
        let checked = options, local = tool, run = listing
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var prepared = RemotePair.prepare(a: source, b: destination)
            // Rsync na B (cieľ): pýtame sa ho odtiaľto, voľby posiela rsync na A.
            prepared.plan?.tool.server = ServerRsync.probe(host: destination.host, extraArgs: extra)
            // Zdroj sa vypíše odtiaľto, cieľ zo servera A.
            var aliased: (problem: String?, protect: [String]) = (nil, [])
            if prepared.check.result == .ok {
                let from = ServerRsync.tool(local, paths: [source.full, destination.full], extraArgs: extra)
                aliased = TransferGuard.aliasedNames(checked, tool: from, run: run, pair: prepared.plan)
            }
            DispatchQueue.main.async {
                guard let self, self.state.isActive else { return }
                guard prepared.check.result == .ok, let plan = prepared.plan else {
                    self.pairResult = prepared.check.result.rawValue
                    self.finish(.failed(prepared.check.detail))
                    return
                }
                // Starý rsync na A odovzdá cestu na B shellu: názov so špeciálnymi znakmi by sa mohol vykonať.
                if RsyncCommand.unsafeRemotePath(in: [destination.full], tool: plan.tool) != nil {
                    // Starý je rsync na cieľovom serveri.
                    if plan.tool.server != nil { self.finish(.failed(RsyncCommand.oldServerMessage)); return }
                    self.finish(.failed(L("Rsync na serveri \(source.host) je starý a nevie bezpečne pracovať s názvami so špeciálnymi znakmi na serveri \(destination.host). Nainštalujte tam rsync 3.1 alebo novší, alebo použite prenos cez Mac.")))
                    return
                }
                // openrsync na A (prenáša) alebo na B (prijíma).
                if plan.tool.version.hasPrefix("openrsync") || plan.tool.server?.isOpenrsync == true,
                   !ServerRsync.isPlainCopy(self.options) {
                    self.finish(.failed(ServerRsync.plainOnlyServerMessage))
                    return
                }
                if let problem = self.serverProblem(plan.tool)
                    ?? ServerRsync.pairProblem(self.options, source: plan.tool,
                                               destinationKnown: ServerRsync.isKnown(host: destination.host, extraArgs: extra))
                    ?? aliased.problem {
                    self.finish(.failed(problem))
                    return
                }
                guard self.protect(aliased.protect) else { return }
                self.pairPlan = plan
                self.tool = plan.tool
                if self.options.xattrs, plan.tool.xattrOption == nil, !self.xattrsDropped, self.options.mode != .verify {
                    self.xattrsDropped = true
                    self.log(L("Rozšírené atribúty sa neprenášajú: rsync na zdrojovom serveri je na ne príliš starý.") + "\n")
                }
                self.log("rsync na serveri \(source.host): \(plan.tool.version)\n")
                self.runCurrentPhase()
            }
        }
    }

    // MARK: - Prenos cez tento počítač (A → dočasný priečinok → B)

    private func startRelay(sources: [RemoteLocation]) {
        if options.dryRun {
            finish(.failed(L("Nanečisto sa prenos cez tento počítač nedá vyskúšať – dočasná kópia by bola prázdna.")))
            return
        }
        if let option = TransferGuard.relayRefusedOption(options) {
            finish(.failed(L("Voľba „\(option)“ sa pri prenose cez tento počítač nedá použiť.")))
            return
        }
        log(L("Prenos cez tento počítač: \(sources[0].host) → dočasný priečinok → cieľ.\n"))
        relayStageTitle = L("Príprava")
        onUpdate?(self)
        // Presun s atribútmi: keby ich jeden zo serverov neprijal, so zmazaním zdroja by sa stratili.
        let extra = options.extraArgs
        let checkXattrs = options.xattrs && options.mode == .move
        let hosts = [sources[0].full, options.destination].compactMap { RemoteLocation($0)?.host }
        // Z neúplnej dočasnej kópie sa v cieli maže a pri presune aj v zdroji: najprv treba vedieť, čo v zdroji je.
        let deletes = TransferGuard.deletes(options), list = deletes || options.mode == .move
        let checked = options, client = tool, run = listing
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // openrsync na ktorejkoľvek strane: len obyčajné kopírovanie, ešte pred prvým krokom.
            if !ServerRsync.isPlainCopy(checked) {
                var problem: String?
                if client.version.hasPrefix("openrsync") {
                    problem = ServerRsync.plainOnlyLocalMessage
                } else if hosts.contains(where: { ServerRsync.probe(host: $0, extraArgs: extra)?.isOpenrsync == true }) {
                    problem = ServerRsync.plainOnlyServerMessage
                }
                if let problem {
                    DispatchQueue.main.async {
                        guard let self, self.state.isActive else { return }
                        self.finish(.failed(problem))
                    }
                    return
                }
            }
            // Server, ktorý sa opýtať dalo, ale neodpovedal, sa berie ako ten, čo atribúty neprijme.
            if checkXattrs, hosts.contains(where: { host in
                if let server = ServerRsync.probe(host: host, extraArgs: extra) { return !server.takesXattrs }
                return ServerRsync.canAsk(extraArgs: extra) && !ServerRsync.isKnown(host: host, extraArgs: extra)
            }) {
                DispatchQueue.main.async {
                    guard let self, self.state.isActive else { return }
                    self.finish(.failed(ServerRsync.moveXattrsMessage))
                }
                return
            }
            var items: [TransferGuard.SourceItem] = [], everything: [TransferGuard.SourceItem]?
            // Druhý raz aj s tým, čo sa vynecháva: v cieli to môže byť pod iným zápisom mena.
            for filtered in list ? (deletes && TransferGuard.keepsFiltered(checked) ? [true, false] : [true]) : [] {
                let from = ServerRsync.tool(client, paths: [sources[0].full], extraArgs: extra)
                switch TransferGuard.listSource(checked, tool: from, run: run, filtered: filtered) {
                case .items(let found): if filtered { items = found } else { everything = found }
                case .timedOut:
                    DispatchQueue.main.async {
                        guard let self, self.state.isActive else { return }
                        self.finish(.failed(TransferGuard.listTimeoutMessage))
                    }
                    return
                case .failed(let status, let errors):
                    DispatchQueue.main.async {
                        guard let self, self.state.isActive else { return }
                        self.consumeErrors(Data((errors + "\n").utf8))
                        if status != 0 { self.failedStatus = status }
                        let detail = self.errorDetail.map { " – \($0)" } ?? ""
                        self.finish(.failed(L("Zdroj sa nedá spoľahlivo vypísať, preto sa prenos cez tento počítač nespustil\(detail)")))
                    }
                    return
                }
            }
            let made = RemotePair.makeRelayFolder(sourceHost: sources[0].host, sources: sources)
            var twins: (String, String)?
            if case .success(let folder) = made, !TransferGuard.isCaseSensitive(folder.path) { twins = TransferGuard.caseTwins(items) }
            DispatchQueue.main.async {
                guard let self, self.state.isActive, case .success(let folder) = made else {
                    switch made {
                    case .success(let folder): try? FileManager.default.removeItem(at: folder)
                    case .failure(let message): self?.finish(.failed(message))
                    }
                    return
                }
                self.relayFolder = folder
                if let twins {
                    self.finish(.failed(L("Mená „\(twins.0)“ a „\(twins.1)“ sa líšia len veľkosťou písmen alebo zápisom diakritiky a na tomto počítači by z nich ostalo jedno. Prenos cez tento počítač sa nespustil; použite priamy prenos medzi servermi.")))
                    return
                }
                if deletes { (self.relayItems, self.relayEverything) = (items, everything) }
                self.copyRelayLists(into: folder.appendingPathComponent("lists"))
                // Pri presune: mazanie zdroja stiahne aj to, čo sa na A medzitým zmenilo – posledné nahratie to dorovná na cieľ.
                self.relayStages = [.download, .upload] + (self.options.mode == .move ? [.checkSource, .removeSource, .finalUpload] : [])
                self.runRelayStage(0)
            }
        }
    }

    /// Čiastkové úlohy zmažú zoznamy `rsc-*` po sebe; kópie v dočasnom priečinku ostanú do konca celého prenosu.
    private var relayFilesFrom: String?
    private var relaySkipList: String?

    private func copyRelayLists(into folder: URL) {
        let fm = FileManager.default
        if let list = options.filesFromPath {
            let target = folder.appendingPathComponent("files-from.txt")
            try? fm.copyItem(atPath: list, toPath: target.path)
            relayFilesFrom = target.path
        }
        if let list = options.skipListPath {
            let target = folder.appendingPathComponent("skip-list.txt")
            try? fm.copyItem(atPath: list, toPath: target.path)
            relaySkipList = target.path
        }
    }

    /// Pridá položky k zoznamu vynechaných pre ďalšie etapy. false = nedalo sa, úloha skončila.
    private func leaveOutOfRelay(_ names: [String]) -> Bool {
        guard !names.isEmpty else { return true }
        // Do dočasného priečinka prenosu: zoznamy s menom „rsc-…“ po sebe čiastkové úlohy mažú.
        guard let folder = relayFolder?.appendingPathComponent("lists"), let list = OverwriteCheck.writeExcludes(names, after: relaySkipList),
              case let target = folder.appendingPathComponent("skip-\(UUID().uuidString).txt").path,
              (try? FileManager.default.moveItem(atPath: list, toPath: target)) != nil else {
            finish(.failed(L("Zoznam súborov sa nepodarilo prečítať: \(relaySkipList ?? NSTemporaryDirectory())")))
            return false
        }
        relaySkipList = target
        return true
    }

    /// Po stiahnutí, keď sa v cieli bude mazať: čo v dočasnej kópii chýba (odkazy mimo stromu, zariadenia, --max-size…), sa z
    /// nahrávania vylúči. rsync potom to, čo je na tom mieste v cieli, nezmaže.
    private func protectMissing(then: @escaping () -> Void) {
        guard let folder = relayFolder, !relayItems.isEmpty || relayEverything != nil else { then(); return }
        let items = relayItems, everything = relayEverything, data = folder.appendingPathComponent("data").path
        let checked = options, client = tool, run = listing, links = skippedLinks
        relayItems = []
        relayEverything = nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let missing = TransferGuard.missingInCopy(items, data: data)
            var aliased: (problem: String?, protect: [String]) = (nil, [])
            if let missing, !missing.isEmpty || !links.isEmpty || everything != nil {
                let there = ServerRsync.tool(client, paths: [checked.destination], extraArgs: checked.extraArgs)
                aliased = TransferGuard.aliases(of: everything ?? items, checked, tool: there, run: run)
            }
            DispatchQueue.main.async {
                guard let self, self.state.isActive else { return }
                if let problem = aliased.problem { self.finish(.failed(problem)); return }
                self.relayProtected = aliased.protect
                let names = (missing ?? []) + self.skippedLinks.filter { missing?.contains($0) == false }
                let excluded = RsyncCommand.extraOptions(self.options.extraArgs).contains { $0.long == "--delete-excluded" }
                guard missing != nil, OverwriteCheck.canExclude(names), names.isEmpty || !excluded else {
                    self.finish(.failed(L("Niektoré položky zo zdroja sa na tento počítač nestiahli a v cieli by sa zmazali. V cieli sa nič nezmenilo; použite priamy prenos medzi servermi.")))
                    return
                }
                guard self.leaveOutOfRelay(names) else { return }
                self.noteKept(names.filter { !self.skippedLinks.contains($0) })
                then()
            }
        }
    }

    private func runRelayStage(_ index: Int) {
        guard state.isActive, let folder = relayFolder else { return }
        // Pozastavené medzi etapami: ďalšia sa spustí až po pokračovaní.
        if state == .paused { heldStage = index; return }
        guard index < relayStages.count else {
            if !skippedLinks.isEmpty {
                log(L("\nOdkazy mimo prenášaného stromu sa nepreniesli a ostali v zdroji:\n") + skippedLinks.map(Self.printable).joined(separator: "\n") + "\n")
            }
            finish(.succeeded)
            return
        }
        relayStage = index
        // Čas zmeny priečinka = „ešte sa používa“ (staré zvyšky maže až po týždni nečinnosti).
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
        let data = folder.appendingPathComponent("data").path
        var o = options
        o.viaMac = nil
        o.dryRun = false
        o.networkRoots = nil
        o.networkSources = nil
        o.backupDir = nil
        o.linkDest = nil
        o.filesFromPath = relayFilesFrom
        o.skipListPath = relaySkipList
        let stage = relayStages[index]
        // Mazanie zdroja ide len po overení, že všetko v cieli sa zhoduje: s preskakovaním by nezmazalo nič.
        if stage == .checkSource || stage == .removeSource {
            o.ignoreExisting = nil
            o.updateOnly = nil
            // Odkazy, ktoré sa zámerne nesťahovali, sa neporovnávajú ani nemažú – ostávajú v zdroji.
            o.safeLinks = true
        }
        switch stage {
        case .download:
            relayStageTitle = L("Zo servera na tento počítač")
            o.mode = .copy
            o.verifyAfter = options.mode == .verify ? false : options.verifyAfter
            o.destination = data
            // Sťahovanie zo servera A do súkromného priečinka: odkazy mimo skopírovaného stromu sa nepreberú
            // (inak by odkaz na A mohol ukázať na súbor mimo stromu). Platí len pre sťahovanie, nie pre nahrávanie na B.
            o.safeLinks = true
        case .upload, .finalUpload:
            relayStageTitle = stage == .upload ? L("Z tohto počítača na cieľ") : L("Dorovnanie zmien na cieľ")
            // Presun sa pri nahrávaní správa ako kopírovanie s povinným overením; zdroj sa maže až neskôr.
            o.mode = options.mode == .move ? .copy : options.mode
            o.verifyAfter = options.mode == .move ? true : options.verifyAfter
            o.filesFromPath = nil
            // Vynechané v dočasnej kópii nie sú: pri mazaní položiek navyše sa ich náprotivky v cieli nesmú zmazať.
            o.skipListPath = TransferGuard.deletes(options) ? relaySkipList : nil
            // Dorovnanie je druhé nahratie: vlastný priečinok, aby neprepísalo verzie z prvého.
            // Jednoslovný: dovnútra, inak by ho zrkadlenie nevylúčilo.
            o.backupDir = stage == .upload ? options.backupDir : options.backupDir.map { $0 + ($0.contains("/") ? "-koniec" : "/rsc-koniec") }
            o.linkDest = options.linkDest
            o.protectedPaths = relayProtected
            o.destination = options.destination
            if options.contentsOnly {
                o.sources = [data]
            } else {
                // Každá položka zo servera A ako samostatný zdroj, aby `--delete` pri zrkadlení platil len v nej.
                guard let names = (try? FileManager.default.contentsOfDirectory(atPath: data))?.sorted() else {
                    finish(.failed(L("Priečinok sa nedá prečítať: \(data) – nič sa neprenieslo.")))
                    return
                }
                if names.isEmpty {
                    log(L("\nNič sa neprenieslo – dočasný priečinok je prázdny.\n"))
                    runRelayStage(index + 1)
                    return
                }
                o.sources = names.map { (data as NSString).appendingPathComponent($0) }
                o.contentsOnly = false
            }
        case .checkSource:
            relayStageTitle = L("Kontrola zdroja")
            o.mode = .verify
            o.destination = data
        case .removeSource:
            relayKeep = true
            // Aj po páde appky musí byť jasné, že tento priečinok môže byť jediná kópia.
            FileManager.default.createFile(atPath: folder.appendingPathComponent(RemotePair.relayKeepMarker).path,
                                           contents: Data("Rsync Commander: this folder may hold the only copy of moved files. Check it before deleting.\n".utf8))
            relayStageTitle = L("Mazanie zdroja")
            o.mode = .move
            o.verifyAfter = false
            o.checksumCompare = true
            o.destination = data
        }
        if refuseUnusableVersions(o.backupDir) { return }
        let child = RsyncJob(options: o, tool: .current)
        child.unattended = unattended
        child.onOutput = { [weak self] _, text in self?.log(text) }
        child.onUpdate = { [weak self] job in self?.relayChildUpdated(job) }
        child.onFinish = { [weak self] job in self?.relayStageFinished(job) }
        relayChild = child
        onUpdate?(self)
        child.start()
    }

    private func relayChildUpdated(_ child: RsyncJob) {
        guard state.isActive, child === relayChild else { return }
        phase = child.phase
        speed = child.speed
        eta = child.eta
        currentFile = child.currentFile
        stalled = child.stalled
        if let pct = child.percent {
            switch relayStages[relayStage] {
            case .download: percent = pct / 2
            case .upload: percent = 50 + pct / 2
            default: percent = 99
            }
        } else if case .transfer = child.phase {
            percent = nil
        }
        if child.state == .paused { state = .paused } else if child.state == .running { state = .running }
        onUpdate?(self)
    }

    private func relayStageFinished(_ child: RsyncJob) {
        guard child === relayChild else { return }
        relayChild = nil
        stalled = false
        xattrsDropped = xattrsDropped || child.xattrsDropped
        skippedLinks += child.skippedLinks.filter { !skippedLinks.contains($0) }
        errorLines = child.errorLines
        if cancelled {
            finish(.cancelled)
            return
        }
        switch child.state {
        case .succeeded:
            let stage = relayStages[relayStage]
            // Čiastkové úlohy kopírujú, takže atribúty len vynechajú; pri presune sa preto zdroj nesmie zmazať.
            if options.mode == .move, child.xattrsDropped, stage != .removeSource, stage != .finalUpload {
                finish(.failed(ServerRsync.moveXattrsMessage))
                return
            }
            if stage == .upload {
                verified = child.verified
                differences = child.differences
                differenceCount = child.differenceCount
            }
            if options.mode == .move, stage == .upload || stage == .finalUpload, child.differenceCount > 0 {
                // Preskočené súbory (existovali už pred prenosom) do cieľa neprišli – zdroj sa nezmaže.
                differences = child.differences
                differenceCount = child.differenceCount
                finish(.failed(L("Skopírované, ale zdroj ostal nedotknutý: \(child.differenceCount) súborov v cieli sa líši od zdroja (existovali už pred prenosom)")))
                return
            }
            if stage == .checkSource, child.differenceCount > 0 {
                differences = child.differences
                differenceCount = child.differenceCount
                finish(.failed(L("Zdroj sa medzitým zmenil (rozdielov: \(child.differenceCount)) – nič sa nezmazalo, dáta sú skopírované v cieli.")))
                return
            }
            if stage == .download {
                protectMissing { [weak self] in self?.runRelayStage(1) }
                return
            }
            // Čo príjemca nedostal (v cieli je na tom mieste niečo iné), sa v zdroji nesmie zmazať.
            let kept = child.keptItems.filter { !keptItems.contains($0) }
            if !kept.isEmpty {
                keptItems += kept
                guard leaveOutOfRelay(kept) else { return }
            }
            runRelayStage(relayStage + 1)
        case .failed(let message):
            failedStatus = child.failedStatus
            differences = child.differences
            differenceCount = child.differenceCount
            finish(.failed(message))
        case .cancelled:
            finish(.cancelled)
        default:
            break
        }
    }

    private func relayCleanup(keep: Bool = false) {
        guard let folder = relayFolder else { return }
        relayFolder = nil
        if keep {
            log(L("\nDočasná kópia ostala v \(folder.appendingPathComponent("data").path) – môžu v nej byť súbory, ktoré už na zdroji nie sú a na cieľ sa nedostali. Skontrolujte ju a zmažte ručne.\n"))
            return
        }
        // V okne appky mazanie veľkej kópie mimo hlavného vlákna, aby okno nezamrzlo; jadro bez okna (--headless)
        // počká, inak by skončilo skôr, než sa kópia zmaže.
        let remove: () -> Void = {
            #if !os(Windows)
            // Server A mohol poslať priečinky bez práv (000) – bez toho by ich mazanie zlyhalo a ostali by na disku.
            let chmod = Process()
            chmod.executableURL = URL(fileURLWithPath: "/bin/chmod")
            chmod.arguments = ["-R", "u+rwX", folder.path]
            chmod.standardOutput = FileHandle.nullDevice
            chmod.standardError = FileHandle.nullDevice
            if (try? chmod.run()) != nil { chmod.waitUntilExit() }
            #endif
            try? FileManager.default.removeItem(at: folder)
        }
        if Self.cleanupInBackground { DispatchQueue.global(qos: .utility).async(execute: remove) } else { remove() }
    }

    private func phaseEnded(status: Int32) {
        process = nil
        stopStallMonitor()
        pairControl?.close()
        pairControl = nil
        if cancelled {
            finish(.cancelled)
            return
        }
        // Zastavený pre nečinnosť: chyba, nech rsync skončil akokoľvek.
        if let message = stallFailure {
            finish(.failed(message))
            return
        }
        if pendingRestart {
            writingRuns += 1
            pendingRestart = false
            launchRetries = 0
            runCurrentPhase()
            return
        }
        if status == Self.launchFailureStatus, let failure = launchFailure, !phaseOutput {
            if launchRetries < Self.launchAttempts {
                launchRetries += 1
                let attempt = launchRetries
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.launchRetryDelay * Double(attempt)) { [weak self] in
                    // Medzitým sa mohol prenos zrušiť (cancel() bez procesu ho hneď uzavrie).
                    guard let self, self.state.isActive, !self.cancelled, self.process == nil else { return }
                    self.runCurrentPhase()
                }
                return
            }
            errorLines.append(failure)
        }
        launchRetries = 0
        #if os(macOS)
        if fatAttributes, case .transfer = phase, !options.dryRun, !attributesCopied {
            // Aj po chybe: čo sa stihlo skopírovať, má mať svoje atribúty.
            copyAttributes(status: status)
            return
        }
        attributesCopied = false
        #endif
        // 24 = niektoré zdrojové súbory počas prenosu zmizli; berieme ako varovanie.
        if status != 0 && status != 24 {
            failedStatus = status
            if pairPlan != nil {
                let kind = RemotePair.classify(error: errorLines.joined(separator: "\n"))
                if kind == .hostKey || kind == .auth { pairResult = kind.rawValue }
            }
            #if os(macOS)
            if fatMirror, case .transfer = phase { log(L("\nPrenos neprebehol celý – položky navyše sa v cieli nezmazali.\n")) }
            #endif
            let detail = errorDetail.map { " – \($0)" } ?? ""
            finish(.failed(L("rsync skončil s kódom \(status)\(detail)")))
            return
        }
        #if os(macOS)
        if fatMirror, !fatDone {
            if case .transfer = phase, status != 0 {
                finish(.failed(L("Niektoré zdrojové súbory počas prenosu zmizli – v cieli sa nič nezmazalo.")))
                return
            }
            let purpose: FATMirror.Purpose = phase == .verify || options.dryRun ? .list : .afterCopy
            runFATStep(purpose) { [weak self] in
                self?.fatDone = true
                self?.phaseEnded(status: 0)
            }
            return
        }
        if phase == .verify, fatAttributes, !attributesChecked {
            checkAttributes()
            return
        }
        attributesChecked = false
        fatDone = false
        #endif
        if phase == .verify {
            if differenceCount == 0 {
                verified = true
                log(L("\nOverenie: zdroj a cieľ sa zhodujú.\n"))
            } else if options.mode != .verify, !RsyncCommand.verifyCoversEverything(options),
                      differences.allSatisfy(RsyncCommand.isToleratedSkipDifference), differenceCount == differences.count,
                      // Čo sa v tomto behu kopírovalo a líši sa, neexistovalo „už predtým“ (zdroj sa menil počas prenosu).
                      !differences.contains(where: wasSent) {
                // Preskakovanie existujúcich: odlišné súbory v cieli sa zámerne nechali – nie je to chyba, ale ani „overené“.
                log(L("\nOverenie: \(differenceCount) súborov v cieli sa líši od zdroja – existovali už pred prenosom a preskočili sa.\n"))
                if options.mode == .move {
                    // Mazací prechod by s preskakovaním nezmazal nič a bez neho by odlišné súbory v cieli prepísal.
                    finish(.failed(L("Skopírované, ale zdroj ostal nedotknutý: \(differenceCount) súborov v cieli sa líši od zdroja (existovali už pred prenosom)")))
                    return
                }
            } else {
                log(L("\nOverenie – rozdielov: \(differenceCount).\n"))
                if options.mode != .verify {
                    let tail = options.mode == .move ? L(" – zdroj ostal nedotknutý") : ""
                    finish(.failed(L("Overenie našlo rozdiely (\(differenceCount))\(tail)")))
                    return
                }
            }
        }
        if case .transfer = phase { writingRuns += 1 }
        index += 1
        if index < phases.count {
            runCurrentPhase()
        } else {
            finish(.succeeded)
        }
    }

    private func wasSent(_ itemized: String) -> Bool {
        guard let space = itemized.firstIndex(of: " ") else { return false }
        return sentNames.contains(String(itemized[space...].drop { $0 == " " }))
    }

    #if os(macOS)
    private func copyAttributes(status: Int32) {
        let sent = sentNames, listed = listedNames, options = self.options, stop = attributesStop
        let skipping = !RsyncCommand.verifyCoversEverything(options) || options.skipListPath != nil
        attributesBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let failed = FATAttributes.copy(sent: sent, listed: listed, options: options, skipping: skipping, stop: stop)
            DispatchQueue.main.async {
                guard let self, self.state.isActive else { return }
                self.attributesBusy = false
                if self.cancelled { self.finish(.cancelled); return }
                if !failed.isEmpty {
                    self.log(L("\nRozšírené atribúty sa nepodarilo uložiť:\n") + failed.joined(separator: "\n") + "\n")
                    if status == 0 || status == 24 {
                        self.finish(.failed(L("Súbory sa skopírovali, ale rozšírené atribúty sa nepodarilo uložiť (\(failed.count)).")))
                        return
                    }
                }
                self.attributesCopied = true
                self.phaseEnded(status: status)
            }
        }
    }

    private func checkAttributes() {
        let lines = companionLines, listed = listedNames, sent = sentNames, options = self.options, stop = attributesStop
        companionLines = []
        // Pri kopírovaní s preskakovaním sa atribúty preskočených položiek nesledujú; presun ich zo zdroja maže.
        let skipping = options.mode == .copy && (!RsyncCommand.verifyCoversEverything(options) || options.skipListPath != nil)
        attributesBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let different = FATAttributes.check(listed: listed, companions: lines, options: options,
                                                tolerated: { skipping && !sent.contains($0) && !sent.contains($0 + "/") }, stop: stop)
            DispatchQueue.main.async {
                guard let self, self.state.isActive else { return }
                self.attributesBusy = false
                if self.cancelled { self.finish(.cancelled); return }
                self.differenceCount += different.count
                self.differences += different.prefix(max(0, Self.maxDifferences - self.differences.count))
                self.attributesChecked = true
                self.phaseEnded(status: 0)
            }
        }
    }

    private func runFATStep(_ purpose: FATMirror.Purpose, then: @escaping () -> Void) {
        // Medzi rsyncom a mazaním mohol sieťový disk so zdrojom zmiznúť.
        guard NetworkVolumes.rootProblem(options) == nil else {
            finish(.failed(L("Disk sa počas prenosu zmenil – v cieli sa už nič ďalšie nezmazalo.")))
            return
        }
        let limit = FATMirror.maxDelete(options.extraArgs)
        let versions = purpose == .list ? nil : VersionRuns.next(options)
        var stepOptions = options
        if refuseUnusableVersions(versions?.relative) { return }
        if let versions {
            versionRuns.append(versions)
            stepOptions.backupDir = versions.relative
        }
        let step = FATMirror.Step(options: stepOptions, tool: tool,
                                  arguments: RsyncCommand.arguments(phase: .verify, options: options, tool: tool),
                                  purpose: purpose, budget: limit.map { max(0, $0 - (phase == .verify ? 0 : fatDeleted)) })
        fatStep = step
        if state == .paused { step.setPaused(true) }
        let checking = phase == .verify
        step.run(report: { [weak self] name in
            guard let self, self.state.isActive else { return }
            self.currentFile = name
            self.log("deleting \(name)\n")
            self.onUpdate?(self)
        }, done: { [weak self] outcome in
            guard let self, self.state.isActive, self.fatStep === step else { return }
            self.fatStep = nil
            if purpose == .list {
                for name in outcome.items {
                    self.log(checking ? "*deleting   \(name)\n" : "deleting \(name)\n")
                    guard checking else { continue }
                    self.differenceCount += 1
                    if self.differences.count < Self.maxDifferences { self.differences.append("*deleting   \(name)") }
                }
            } else {
                self.fatDeleted += outcome.items.count
            }
            if purpose == .afterCopy { self.log(L("Zmazané v cieli: \(self.fatDeleted)\n")) }
            if outcome.unlisted {
                self.log(L("Zoznam položiek navyše sa nedá celý získať (niečo sa nedá prečítať) – nič sa nezmaže, kopíruje sa ďalej.") + "\n")
            }
            if let failure = outcome.failure {
                self.finish(.failed(failure))
                return
            }
            // Ako rsync pri --max-delete: kód 25.
            if outcome.limited && !checking && purpose != .beforeCopy {
                self.failedStatus = 25
                self.finish(.failed(L("rsync skončil s kódom \(Int32(25))\(" – --max-delete")")))
                return
            }
            then()
        })
    }
    #endif

    /// Voľby pre práve bežiacu fázu. Mazací prechod presunu po úspešnom overení ide bez preskakovania existujúcich:
    /// s ním by rsync všetky (už skopírované) súbory vynechal a zo zdroja by nezmazal nič. Overenie práve potvrdilo,
    /// že zdroj a cieľ sa zhodujú, takže sa pri tom nič neprepíše.
    private var phaseOptions: JobOptions {
        guard case .transfer(removeSources: true) = phase, verified else { return options }
        var o = options
        o.ignoreExisting = nil
        o.updateOnly = nil
        return o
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
        // Pri nahrávaní server na výstupe hlási, čo nechal tak.
        let out = plan.report.map { _ in Pipe() }
        consumer.standardOutput = out ?? errors[1]
        consumer.standardError = errors[1]
        if producer == nil {
            // Rúry pre proces, ktorý nebeží, sa hneď zavrú – inak by sa na ich koniec čakalo naveky.
            try? errors[0].fileHandleForWriting.close()
            try? data.fileHandleForWriting.close()
        }
        // Celé chybové výstupy oboch strán (s rozumným stropom) rozhodujú, či sa dá časť položiek dať na miesto.
        let collected = [SSHErrorText(), SSHErrorText()]
        let errorReaders = errors.enumerated().map { side, pipe in
            OrderedPipe(pipe.fileHandleForReading) { [weak self] in
                collected[side].append($0)
                self?.sshErrorOutput($0)
            }
        }
        errorReaders.forEach { $0.start() }
        do {
            try consumer.run()
            try producer?.run()
        } catch {
            if consumer.isRunning { consumer.terminateTree() }
            // Zavrieme naše konce rúr na zápis; čítače uvoľníme mimo hlavného vlákna, keby ešte dobiehal ukončený proces.
            for pipe in [data, feed] + errors + (out.map { [$0] } ?? []) { try? pipe.fileHandleForWriting.close() }
            DispatchQueue.global(qos: .utility).async { errorReaders.forEach { $0.finish() } }
            _ = plan.complete?(false, { false })
            finish(.failed(L("Prenos cez SSH sa nepodarilo spustiť: \(error.localizedDescription)")))
            return
        }
        process = consumer
        helper = producer
        let total = plan.total
        let removal = plan.removal
        let complete = plan.complete
        let roots = plan.tarRoots
        let rules = plan.rules
        let marker = plan.marker
        let scan = plan.scan
        let unread = plan.unread
        let partialCheck = plan.partial
        let archiveLog = plan.archiveLog
        let report = plan.report
        sshRunning = true
        sshLimit = options.bwlimitMB
        let reported = DispatchGroup()
        if let out {
            reported.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                report?.data = out.fileHandleForReading.readDataToEndOfFile()
                reported.leave()
            }
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let writer = feed.fileHandleForWriting
            var sent: Int64 = 0
            let begin = Date()
            var lastUpdate = Date.distantPast
            var archiveError: String?
            var paced = (time: Date(), bytes: Int64(0))
            func forward(_ chunk: Data) throws {
                try writer.write(contentsOf: chunk)
                sent += Int64(chunk.count)
                // Limit rýchlosti: tar žiadny nemá, brzdí sa odovzdávanie dát.
                while let limit = self?.sshLimit, limit > 0, self?.cancelled == false {
                    let ahead = Double(sent - paced.bytes) / (limit * 1_048_576) - Date().timeIntervalSince(paced.time)
                    if ahead < -1 { paced = (Date(), sent) }   // po pauze sa nedobieha nárazom
                    if ahead <= 0.01 { break }
                    Thread.sleep(forTimeInterval: min(ahead, 0.2))
                }
                if Date().timeIntervalSince(lastUpdate) > 0.5 {
                    lastUpdate = Date()
                    let elapsed = max(0.1, Date().timeIntervalSince(begin))
                    let done = sent
                    DispatchQueue.main.async { self?.sshProgress(sent: done, total: total, elapsed: elapsed) }
                }
            }
            if producer == nil {
                do {
                    try TarWriter(excludes: [], write: forward, log: archiveLog,
                                  skip: { rules.excludes($0, isDirectory: $1) }, marker: marker,
                                  onUnreadable: { unread?.paths.append($0) }).archive(roots)
                } catch {
                    archiveError = error.localizedDescription
                }
            } else {
                let reader = data.fileHandleForReading
                while true {
                    let chunk = reader.availableData
                    if chunk.isEmpty { break }
                    scan?.feed(chunk)   // pred zápisom: koncové nuly už tar nemusí prevziať
                    do { try forward(chunk) } catch {
                        // Zvyšok sa dočíta, inak by odosielateľ ostal visieť na plnej rúre.
                        while case let rest = reader.availableData, !rest.isEmpty { scan?.feed(rest) }
                        break
                    }
                }
            }
            try? writer.close()
            producer?.waitUntilExit()
            consumer.waitUntilExit()
            reported.wait()
            errorReaders.forEach { $0.finish() }
            let producerStatus = producer?.terminationStatus ?? (archiveError == nil ? 0 : 1)
            var ok = producerStatus == 0 && consumer.terminationStatus == 0
            let stop: () -> Bool = { self?.cancelled != false }
            // Hlásenia sa zbierajú na hlavnom vlákne; všetky už zaradené tam týmto dobehnú.
            let texts = DispatchQueue.main.sync { collected.map { $0.text } }
            var partial: String?
            if !stop(), let first = texts[0], let second = texts[1] {
                partial = partialCheck?(producerStatus, consumer.terminationStatus, first, second)
            }
            let completeError = complete?((ok || partial != nil) && !stop(), stop)
            if completeError != nil || partial != nil { ok = false }
            let removeError = ok && !stop() ? removal?(stop) : nil
            let status = consumer.terminationStatus != 0 ? consumer.terminationStatus : producerStatus
            DispatchQueue.main.async {
                guard let self else { return }
                self.process = nil
                self.helper = nil
                self.sshRunning = false
                if self.cancelled { self.finish(.cancelled); return }
                if let archiveError { self.sshErrorOutput(Data((archiveError + "\n").utf8)) }
                if let completeError { self.sshErrorOutput(Data((completeError + "\n").utf8)) }
                if let partial { self.finish(.failed(partial)); return }
                // Obe strany prešli, zlyhalo až ukladanie: kód 0 by nič nepovedal.
                if status == 0, let completeError { self.finish(.failed(completeError)); return }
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

    private final class SSHErrorText {
        private var data = Data()
        private var overflow = false
        func append(_ chunk: Data) {
            if data.count + chunk.count > 4 << 20 { overflow = true } else { data += chunk }
        }
        /// nil = prišlo toho priveľa, nedá sa posúdiť.
        var text: String? { overflow ? nil : String(decoding: data, as: UTF8.self) }
    }

    private func sshProgress(sent: Int64, total: Int64?, elapsed: Double) {
        guard state.isActive else { return }
        if let total, total > 0 { percent = min(99, max(0, Int(min(99, Double(sent) * 100 / Double(total))))) }
        // Rýchlosť z posledných sekúnd (bez pozastavenia), nie priemer od začiatku.
        let rate = sshWindow.add(bytes: Double(sent), now: TransferEstimate.clock())
        if let rate, rate > 0, rate < 1e18 {
            speed = ByteCountFormatter.string(fromByteCount: Int64(rate), countStyle: .file) + "/s"
        }
        if let total, total > sent, let rate, rate > 0 {
            eta = TransferEstimate.format(TransferEstimate.clampSeconds(Double(total - sent) / rate))
        } else {
            eta = ""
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
        return DiskBackup.rmdir(path)
        #endif
    }

    /// Meno súboru z hlásenia, že sa v zdroji nedal zmazať: „sender file already removed: meno“ (rsync) alebo
    /// „rsync(123): error: /cesta: unlink: No such file or directory“ (rsync od Applu). Mená môžu byť zapísané ako \#ooo
    /// (appka spustená z Findera nemá nastavený jazyk), preto sa číta z bajtov.
    static func undeletedName(_ bytes: Data) -> String? {
        let ours = Data("sender file already removed: ".utf8)
        if bytes.starts(with: ours) { return RsyncCommand.decodeOutput(Data(bytes.dropFirst(ours.count)), oneName: true) }
        guard bytes.starts(with: Data("rsync".utf8)), bytes.count < 5000 else { return nil }
        let line = RsyncCommand.decodeOutput(Data(bytes)), tail = ": unlink: No such file or directory"
        guard line.hasSuffix(tail), let start = line.range(of: ": error: /") else { return nil }
        return "/" + line[start.upperBound...].dropLast(tail.count)
    }

    private func noteUndeleted(_ bytes: Data) {
        guard case .transfer(removeSources: true) = phase, pairPlan == nil, alreadyRemoved.count < 1_000_000,
              let name = Self.undeletedName(bytes) else { return }
        alreadyRemoved.append(name)
    }

    /// Presun z disku FAT alebo exFAT na macOS: súbor s diakritikou v mene systém nedovolí zmazať pod menom, aké sám vypísal,
    /// rsync to považuje za „už zmazané“ a súbor by v zdroji ostal. `names` sú z výpisu rsyncu, a tomu sa pri mazaní
    /// neverí: zmaže sa len jednoznačný obyčajný súbor alebo odkaz vnútri zdroja (nie cez odkaz), ktorého kópia v miestnom
    /// cieli má presne ten istý obsah (odkaz ten istý cieľ) a ktorý sa počas porovnania nezmenil. Čas zmeny sa neporovnáva
    /// s hodinami: súbor s dátumom v budúcnosti by inak v zdroji ostal navždy. Vráti položky, ktoré ostali (pri cieli na
    /// serveri všetky).
    static func removeLeftovers(_ names: [String], sources: [String], destination: String, contentsOnly: Bool,
                                stopped: () -> Bool = { false }) -> [String] {
        #if os(macOS)
        var left: [String] = []
        let local = RemoteLocation(destination) == nil
        func copied(_ path: String, _ relative: String, root: String) -> Bool {
            let copy = (destination as NSString).appendingPathComponent(relative)
            let top = DiskBackup.realFolder(RsyncCommand.isDirectory(root) ? root : (root as NSString).deletingLastPathComponent)
            let folder = DiskBackup.realFolder((path as NSString).deletingLastPathComponent)
            guard local, folder == top || folder.hasPrefix(top + "/"), !DiskBackup.isLink(root),
                  let kind = DiskBackup.type(path), kind == .typeRegular || kind == .typeSymbolicLink, DiskBackup.type(copy) == kind else { return false }
            var a = stat(), b = stat(), after = stat()
            guard lstat(path, &a) == 0, lstat(copy, &b) == 0, a.st_dev != b.st_dev || a.st_ino != b.st_ino else { return false }
            if kind == .typeSymbolicLink {
                guard let one = try? FileManager.default.destinationOfSymbolicLink(atPath: path),
                      let two = try? FileManager.default.destinationOfSymbolicLink(atPath: copy),
                      FATMirror.key(one) == FATMirror.key(two) else { return false }
            } else {
                guard a.st_size == b.st_size, FileManager.default.contentsEqual(atPath: path, andPath: copy) else { return false }
            }
            // Ten istý súbor ako pred porovnaním.
            return lstat(path, &after) == 0 && after.st_ino == a.st_ino && after.st_mode == a.st_mode && after.st_size == a.st_size
                && after.st_mtimespec.tv_sec == a.st_mtimespec.tv_sec && after.st_mtimespec.tv_nsec == a.st_mtimespec.tv_nsec
                && after.st_ctimespec.tv_sec == a.st_ctimespec.tv_sec && after.st_ctimespec.tv_nsec == a.st_ctimespec.tv_nsec
        }
        // Zdroj a priečinky, voči ktorým môže rsync mená uvádzať: rodič, samotný zdroj (len obsah), a pri -R koreň alebo časť pred „/./“.
        let places: [(root: String, bases: [String])] = sources.filter { RemoteLocation($0) == nil }.map { source in
            var root = source.replacingOccurrences(of: "/./", with: "/")
            while root.count > 1, root.hasSuffix("/") { root.removeLast() }
            var bases = [contentsOnly && RsyncCommand.isDirectory(root) ? root : (root as NSString).deletingLastPathComponent, "/"]
            if let dot = source.range(of: "/./") { bases.append(String(source[..<dot.lowerBound])) }
            return (root, bases)
        }
        for name in names where !name.isEmpty {
            if stopped() { break }
            var found: [String: (relative: String, root: String)] = [:], gone = false
            for place in places {
                for base in place.bases {
                    let prefix = base.hasSuffix("/") ? base : base + "/"
                    let path = name.hasPrefix("/") ? name : prefix + name
                    guard path.hasPrefix(prefix), path == place.root || path.hasPrefix(place.root + "/"),
                          !path.split(separator: "/").contains("..") else { continue }
                    if let kind = DiskBackup.type(path) {
                        if kind != .typeDirectory, found[path] == nil { found[path] = (String(path.dropFirst(prefix.count)), place.root) }
                    } else if DiskBackup.type((path as NSString).deletingLastPathComponent) != nil {
                        gone = true
                    }
                }
            }
            guard let (path, item) = found.first else {
                if !gone { left.append(name) }   // nedá sa určiť, o ktorý súbor ide: radšej ohlásiť ako tvrdiť „hotovo“
                continue
            }
            // Disk sa zisťuje z priečinka: statfs by pri odkaze šiel za jeho cieľom, a ten už býva preč.
            if found.count == 1, !stopped(), DiskBackup.isFAT((path as NSString).deletingLastPathComponent), copied(path, item.relative, root: item.root),
               !stopped(), DiskBackup.remove(path, unlink) { continue }
            if DiskBackup.type(path) != nil { left.append(path) }
        }
        return left
        #else
        return []
        #endif
    }

    #if os(macOS)
    /// `disk` leží na FAT alebo exFAT, `other` je prázdny priečinok inde (cieľ).
    static func leftoverSelfTest(disk: String, other: String) -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } }
        let fm = FileManager.default, root = disk + "/zdroj-" + UUID().uuidString, name = (root as NSString).lastPathComponent
        defer { try? fm.removeItem(atPath: root) }
        func put(_ path: String, _ text: String) {
            try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            fm.createFile(atPath: path, contents: Data(text.utf8))
        }
        func run(_ names: [String], to destination: String? = nil, sources: [String]? = nil) -> [String] {
            removeLeftovers(names, sources: sources ?? [root], destination: destination ?? other, contentsOnly: false)
        }
        for file in ["rovnaký.txt", "iný.txt", "neskopírovaný.txt"] { put(root + "/" + file, "obsah") }
        put(other + "/" + name + "/rovnaký.txt", "obsah")
        put(other + "/" + name + "/iný.txt", "OBSAH")
        let same = name + "/rovnaký.txt"
        expect(run([same], to: "server:/cesta") == [root + "/rovnaký.txt"], "cieľ na serveri: nemaže sa")
        put(root + "/zmenený.txt", "nový obsah po kopírovaní")
        put(other + "/" + name + "/zmenený.txt", "obsah")
        expect(run([name + "/zmenený.txt"]) == [root + "/zmenený.txt"], "súbor zmenený po kopírovaní ostane")
        _ = DiskBackup.remove(root + "/zmenený.txt", unlink)
        put(root + "/budúci.txt", "obsah")
        put(other + "/" + name + "/budúci.txt", "obsah")
        try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 4_070_908_800)], ofItemAtPath: root + "/budúci.txt")
        expect(run([name + "/budúci.txt"]).isEmpty && !fm.fileExists(atPath: root + "/budúci.txt"), "súbor s dátumom v budúcnosti sa zmaže")
        symlink("rovnaký.txt", root + "/odkaz č")
        symlink("rovnaký.txt", other + "/" + name + "/odkaz č")
        expect(run([name + "/odkaz č"]).isEmpty && DiskBackup.type(root + "/odkaz č") == nil, "skopírovaný odkaz sa zmaže")
        symlink("nikde", root + "/odkaz do prázdna č")
        symlink("nikde", other + "/" + name + "/odkaz do prázdna č")
        expect(run([name + "/odkaz do prázdna č"]).isEmpty && DiskBackup.type(root + "/odkaz do prázdna č") == nil, "skopírovaný odkaz bez cieľa sa zmaže")
        expect(run([same], to: disk) == [root + "/rovnaký.txt"], "ten istý súbor nie je kópia")
        expect(removeLeftovers([same], sources: [root], destination: other, contentsOnly: false, stopped: { true }).isEmpty
               && fm.fileExists(atPath: root + "/rovnaký.txt"), "po zrušení sa už nemaže")
        expect(run([same]).isEmpty && !fm.fileExists(atPath: root + "/rovnaký.txt"), "skopírovaný súbor sa zmaže")
        for relative in [root, disk + "/./" + name] {   // -R: cesta od koreňa alebo od „/./“
            put(root + "/ďalší.txt", "obsah")
            let listed = relative == root ? String(root.dropFirst()) + "/ďalší.txt" : name + "/ďalší.txt"
            put(other + "/" + listed, "obsah")
            expect(run([listed], sources: [relative]).isEmpty && !fm.fileExists(atPath: root + "/ďalší.txt"), "relatívne cesty: \(relative)")
        }
        put(root + "/ôsmy.txt", "obsah")
        put(other + "/" + name + "/ôsmy.txt", "obsah")
        expect(run([root + "/ôsmy.txt"]).isEmpty && !fm.fileExists(atPath: root + "/ôsmy.txt"), "celá cesta (rsync od Applu)")
        expect(undeletedName(Data("sender file already removed: a/su\\#314\\#201b.txt".utf8)) == "a/su\u{301}b.txt", "meno zapísané ako \\#ooo")
        expect(undeletedName(Data("rsync(12): error: /V/a b.txt: unlink: No such file or directory".utf8)) == "/V/a b.txt", "hlásenie rsyncu od Applu")
        expect(undeletedName(Data("sender file already removed: a\\#012b/c\\#015d".utf8)) == "a\nb/c\rd", "nový riadok v mene")
        expect(undeletedName(Data("a/b.txt".utf8)) == nil, "obyčajný riadok")
        expect(run([name + "/iný.txt"]).count == 1 && fm.fileExists(atPath: root + "/iný.txt"), "súbor s iným obsahom v cieli ostane")
        expect(run([name + "/neskopírovaný.txt"]).count == 1 && fm.fileExists(atPath: root + "/neskopírovaný.txt"), "neskopírovaný súbor ostane")
        put(disk + "/vedľa-" + name + ".txt", "x")
        put(other + "/vedľa-" + name + ".txt", "x")
        expect(run(["vedľa-" + name + ".txt", name + "/../vedľa-" + name + ".txt", "/etc/hosts", ""]).count == 3
               && fm.fileExists(atPath: "/etc/hosts") && fm.fileExists(atPath: disk + "/vedľa-" + name + ".txt"), "mimo zdroja sa nemaže")
        _ = DiskBackup.remove(disk + "/vedľa-" + name + ".txt", unlink)
        _ = DiskBackup.remove(root + "/iný.txt", unlink)
        _ = DiskBackup.remove(root + "/neskopírovaný.txt", unlink)
        return failures
    }
    #endif

    /// Príkaz pre server, ktorý po presune zmaže prázdne priečinky; nil, keď by mohol siahnuť na domovský priečinok,
    /// koreň alebo nad ne. Server to overí ešte raz (cesta môže na ne ukazovať aj cez odkaz).
    static func remotePrune(_ raw: String, contentsOnly: Bool) -> String? {
        guard !SSHCopy.isUnsafeRemoteRoot(raw) else { return nil }
        let path = SSHCopy.remotePath(raw)
        let root = SSH.quote(path.hasPrefix("/") ? path : "./" + path)
        return "r=$(cd -P -- \(root) 2>/dev/null && pwd -P); h=$(cd 2>/dev/null && pwd -P); [ -n \"$r\" ] && [ \"$r\" != / ] && [ \"$r\" != \"$h\" ] "
            + "&& find \(root) -depth\(contentsOnly ? " -mindepth 1" : "") -type d -empty -delete 2>/dev/null"
    }

    /// Po presune zmaže prázdne priečinky, ktoré po --remove-source-files ostali v zdroji (aj na serveri).
    /// Zrušenie počas upratovania po presune: zastaví ďalšie mazanie, úlohu uzavrie až návrat z pozadia.
    private final class CleanupStop {
        private let lock = NSLock()
        private var value = false
        private var remote: [SSH.Task] = []
        /// Aj príkaz na serveri sa ukončí: pri spadnutej sieti by sa naň inak čakalo bez konca.
        func stop() {
            lock.lock(); value = true; let tasks = remote; remote = []; lock.unlock()
            for task in tasks { task.cancel() }
        }
        func add(_ task: SSH.Task) {
            lock.lock()
            let late = value
            if !late { remote.append(task) }
            lock.unlock()
            if late { task.cancel() }
        }
        var stopped: Bool { lock.lock(); defer { lock.unlock() }; return value }
    }
    private var cleanup: CleanupStop?

    private func runCleanup() {
        log("\n=== \(phase.title) ===\n")
        let contentsOnly = options.contentsOnly
        let dropDSStore = options.excludeDSStore
        let dirs = options.sources.filter { RsyncCommand.isDirectory($0) }
        let remotes = options.viaSSH == true ? [] : options.sources.compactMap { RemoteLocation($0) }
        let names = alreadyRemoved, sources = options.sources, target = options.destination
        let stop = CleanupStop()
        cleanup = stop
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let left = RsyncJob.removeLeftovers(names, sources: sources, destination: target, contentsOnly: contentsOnly,
                                                stopped: { stop.stopped })
            for dir in dirs where !stop.stopped { RsyncJob.pruneEmpty(dir, removeSelf: !contentsOnly, dropJunk: dropDSStore) }
            // Na serveri to isté jedným príkazom find; čo nie je priečinok alebo už neexistuje, find len preskočí.
            let group = DispatchGroup()
            for remote in remotes where !stop.stopped {
                guard let command = RsyncJob.remotePrune(remote.path, contentsOnly: contentsOnly) else { continue }
                group.enter()
                stop.add(SSH.run(host: remote.host, command: command) { _, _ in
                    group.leave()
                })
            }
            DispatchQueue.main.async {
                group.notify(queue: .main) {
                    guard let self else { return }
                    self.cleanup = nil
                    if self.cancelled {
                        self.finish(.cancelled)
                        return
                    }
                    for dir in dirs where FileManager.default.fileExists(atPath: dir) && !contentsOnly {
                        self.log(L("Priečinok nie je prázdny, ostáva v zdroji: \(dir)\n"))
                    }
                    if let first = left.first {
                        self.log(left.joined(separator: "\n") + "\n")
                        let which = left.count > 1 ? first + " (+\(left.count - 1))" : first
                        self.finish(.failed(L("Skopírované, ale zdroj sa nepodarilo zmazať: \(which)")))
                        return
                    }
                    self.phaseEnded(status: 0)
                }
            }
        }
    }

    private func finish(_ newState: State) {
        guard state.isActive else { return }
        stopStallMonitor()
        if !versionRuns.isEmpty {
            let runs = versionRuns
            versionRuns = []
            // Zrušenie, ktoré príde počas presúvania, už výsledok nemení.
            mergeVersions(runs) { [weak self] left in
                // Verzie ostali bokom: nič sa nestratilo, ale „hotovo“ by to zamlčalo.
                if let run = left.first, newState == .succeeded {
                    self?.finish(.failed(Self.keptVersions(run)))
                } else {
                    self?.finish(newState)
                }
            }
            return
        }
        if !blockers.items.isEmpty {
            let kept = blockers
            blockers = VersionRuns.Blockers()
            versionsMerging = true
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let lines = VersionRuns.settle(kept)
                DispatchQueue.main.async {
                    guard let self, self.state.isActive else { return }
                    self.versionsMerging = false
                    for line in lines { self.log(line + "\n") }
                    self.finish(newState)
                }
            }
            return
        }
        var newState = newState
        if skippedTooBig, newState == .succeeded {
            newState = .failed(FAT32Limit.skippedMessage(tooBig))
        } else if case .failed = newState, errorLines.contains(where: { $0.contains("File too large") }),
                  FAT32Limit.applies(options) {
            newState = .failed(FAT32Limit.failedMessage)
        }
        relayChild?.cancel()
        var keep = relayKeep
        if case .succeeded = newState { keep = false }
        relayCleanup(keep: keep)
        state = newState
        KeepAwake.release(for: self)
        finished = Date()
        log("\n=== \(statusText) ===\n")
        try? logHandle?.close()
        logHandle = nil
        FileManager.default.createFile(atPath: doneURL.path, contents: nil)
        // Dočasné zoznamy pre --exclude-from a --files-from už nikto nepotrebuje.
        for list in ((tooBig.isEmpty || skippedTooBig ? [options.skipListPath, options.filesFromPath] : []) + [protectListPath]).compactMap({ $0 })
        where (list as NSString).lastPathComponent.hasPrefix("rsc-") {
            try? FileManager.default.removeItem(atPath: list)
        }
        onUpdate?(self)
        onFinish?(self)
    }

    // MARK: - Stráž zaseknutého prenosu

    /// Len mazací prechod presunu, na ktorom sa zúčastňuje server (miestne prenosy sa nezaseknú).
    private func startStallMonitor(_ p: Process) {
        #if os(macOS)
        stopStallMonitor()
        guard case .transfer(removeSources: true) = phase else { return }
        let paths = options.sources + [options.destination]
        let host = pairPlan?.sourceHost ?? paths.compactMap { RemoteLocation($0)?.host }.first
        guard host != nil || paths.contains(where: { RsyncCommand.isRemote($0) }) else { return }
        stallMonitor = StallMonitor(root: p.processIdentifier, host: host,
                                    waiting: { [weak self] in self?.state != .running },
                                    changed: { [weak self] in self?.stallChanged($0) },
                                    expired: { [weak self] in self?.stallExpired() })
        #endif
    }

    private func stopStallMonitor() {
        #if os(macOS)
        stallMonitor?.stop()
        stallMonitor = nil
        #endif
        stalled = false
    }

    private func stallChanged(_ now: Bool) {
        guard state.isActive, !cancelled, stallFailure == nil else { return }
        stalled = now
        if now {
            log("\n" + L("Prenos už 10 minút nič nerobí.") + "\n")
        }
        onUpdate?(self)
    }

    /// Beh bez obsluhy, ktorý je dlho úplne ticho, sa zastaví a skončí chybou.
    private func stallExpired() {
        guard unattended, state.isActive, !cancelled, stallFailure == nil, let p = process, p.isRunning else { return }
        let message = L("Prenos už 2 hodiny nič nerobil, preto sa zastavil. Čo sa nestihlo preniesť, ostalo v zdroji alebo v dočasnom priečinku uvedenom v zázname.")
        stallFailure = message
        log(message + "\n")
        pairControl?.close()
        forceStop(p)
        stop(p)
        onUpdate?(self)
    }

    /// Ak proces neskončí do 10 sekúnd po SIGTERM, ukončí sa natvrdo aj s potomkami.
    private func forceStop(_ p: Process) {
        #if os(macOS)
        let pids = StallSample.tree(p.processIdentifier)
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) {
            guard p.isRunning else { return }
            for pid in pids { kill(pid, SIGKILL) }
        }
        #endif
    }

    // MARK: - Výstup rsyncu

    private func log(_ text: String) {
        logHandle?.write(Data(text.utf8))
        onOutput?(self, text)
    }

    private func consume(_ data: Data) {
        if !data.isEmpty { phaseOutput = true; noteStallOutput() }
        logHandle?.write(data)
        onOutput?(self, String(decoding: data, as: UTF8.self))
        buffer.append(data)
        var changed = false
        while let i = buffer.firstIndex(where: { $0 == 10 || $0 == 13 }) {
            noteUndeleted(buffer[buffer.startIndex..<i])
            // Z bajtov: bez UTF-8 v prostredí píše rsync diakritiku ako \#ooo, aj len časti písmena.
            let line = Self.shown(Data(buffer[buffer.startIndex..<i]))
            buffer.removeSubrange(buffer.startIndex...i)
            if handleLine(line) { changed = true }
        }
        if changed { onUpdate?(self) }
    }

    /// Výstup rsyncu na stderr: riadky chýb pre správu o zlyhaní.
    private func noteStallOutput() {
        #if os(macOS)
        stallMonitor?.noteOutput()
        #endif
    }

    private func consumeErrors(_ data: Data) {
        if !data.isEmpty { noteStallOutput() }
        logHandle?.write(data)
        onOutput?(self, String(decoding: data, as: UTF8.self))
        errorBuffer.append(data)
        while let i = errorBuffer.firstIndex(where: { $0 == 10 || $0 == 13 }) {
            noteUndeleted(errorBuffer[errorBuffer.startIndex..<i])
            let line = String(decoding: errorBuffer[errorBuffer.startIndex..<i], as: UTF8.self)
            errorBuffer.removeSubrange(errorBuffer.startIndex...i)
            handleErrorLine(line)
        }
    }

    private func flushErrorBuffer() {
        guard !errorBuffer.isEmpty else { return }
        noteUndeleted(errorBuffer)
        let line = String(decoding: errorBuffer, as: UTF8.self)
        errorBuffer.removeAll()
        handleErrorLine(line)
    }

    private func handleErrorLine(_ raw: String) {
        let line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return }
        if line.contains("sh.exe: *** fatal error") { launchFailure = line }
        if RemoteLister.isMissingRsync(line) {
            errorLines.append(RemoteLister.missingRsyncMessage)
            return
        }
        if line.hasPrefix("rsync:") || line.hasPrefix("rsync error:") || line.hasPrefix("rsync warning:")
            || line.hasPrefix("ssh:") || line.contains("Permission denied") || (pairPlan != nil && RsyncJob.isPairError(line)) {
            errorLines.append(line)
            if errorLines.count > 50 { errorLines.removeFirst() }
        }
    }

    /// Chyby ssh z A ku B, ktoré rsync len prepošle.
    private static func isPairError(_ line: String) -> Bool {
        ["Host key verification failed", "REMOTE HOST IDENTIFICATION", "Could not resolve", "Connection timed out",
         "Connection refused", "No route to host", "Connection closed", "host key is known"].contains { line.contains($0) }
    }

    private func flushBuffer() {
        guard !buffer.isEmpty else { return }
        noteUndeleted(buffer)
        let line = Self.shown(Data(buffer))
        buffer.removeAll()
        if handleLine(line) { onUpdate?(self) }
    }

    /// Riadok výstupu na zobrazenie a porovnávanie mien: diakritika sa dekóduje, riadiace znaky ostanú zapísané
    /// (meno súboru nesmie ovládať terminál).
    private static func shown(_ data: Data) -> String {
        var line = String.UnicodeScalarView()
        for scalar in RsyncCommand.decodeOutput(data, keepControls: true).unicodeScalars {
            // Aj surové (nezapísané) riadiace znaky okrem tabulátora.
            let control = (scalar.value < 0x20 && scalar.value != 9) || (0x7F...0x9F).contains(scalar.value)
            line.append(control ? "?" : scalar)
        }
        return String(line)
    }

    /// Vracia true, ak sa zmenilo niečo, čo treba prekresliť.
    private func handleLine(_ raw: String) -> Bool {
        var line = raw.trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return false }
        // Veľmi dlhý riadok (nepriateľský server) nie je riadok priebehu: nič sa na ňom nehľadá regulárnym výrazom
        // a ďalej sa nenesie celý.
        let long = line.utf16.count > Self.maxLineLength
        if long { line = String(decoding: Array(line.utf16.prefix(Self.maxLineLength)), as: UTF16.self) }
        let ns = line as NSString
        let range = NSRange(location: 0, length: ns.length)

        if !long, let m = Self.progressRegex.firstMatch(in: line, range: range) {
            var pct = Int(ns.substring(with: m.range(at: 2))) ?? 0
            if !tool.isModern {
                // Starý rsync hlási percentá len za súbor – celkový stav odhadneme z počtu súborov.
                if let t = Self.toCheckRegex.firstMatch(in: line, range: range) {
                    let a = Int(ns.substring(with: t.range(at: 1))) ?? 0
                    let total = Int(ns.substring(with: t.range(at: 2))) ?? 0
                    legacyTotal = total
                    // openrsync počíta spracované položky nahor, GNU rsync 2.x zostávajúce nadol.
                    legacyDone = tool.version.contains("openrsync") ? a : total - a
                    if total > 0 {
                        let (product, overflow) = legacyDone.multipliedReportingOverflow(by: 100)
                        pct = overflow ? 100 : max(0, min(100, product / total))
                    }
                } else if legacyTotal > 0 {
                    let value = (Double(legacyDone) + Double(pct) / 100) * 100 / Double(legacyTotal)
                    pct = value.isFinite ? Int(max(0, min(100, value))) : pct
                }
            }
            percent = min(100, max(percent ?? 0, pct))
            speed = ns.substring(with: m.range(at: 3))
            if !tool.isModern {
                // Čas v riadku je za súbor: z uplynutého času a percent počtu súborov.
                let secs = TransferEstimate.legacy(elapsed: Date().timeIntervalSince(phaseStarted) - (pausedTotal - phasePausedBase), percent: percent ?? 0)
                eta = secs.map(TransferEstimate.format) ?? ""
            } else {
                // Čas v riadku je na konci súboru uplynulý (nie zostávajúci), v strede súboru skáče: rátame sami.
                let endOfFile = line.contains("xfr#") || line.contains("to-chk") || line.contains("ir-chk")
                let bytes = TransferEstimate.parseBytes(ns.substring(with: m.range(at: 1)))
                if let bytes, let secs = estimate.update(bytes: bytes, percent: Int(ns.substring(with: m.range(at: 2))) ?? 0,
                                                         now: TransferEstimate.clock()) {
                    eta = TransferEstimate.format(secs)
                } else if !endOfFile, !ns.substring(with: m.range(at: 4)).contains("?") {
                    eta = ns.substring(with: m.range(at: 4))
                }
            }
            return true
        }

        if !tool.isModern, line.hasPrefix("Transfer starting:"),
           let count = Int(line.split(separator: " ").dropFirst(2).first ?? "") {
            legacyTotal = count
            return false
        }

        if options.safeLinks == true, line.hasPrefix("ignoring unsafe symlink \""),
           let end = line.range(of: "\" -> \"", options: .backwards, range: line.index(line.startIndex, offsetBy: 25)..<line.endIndex) {
            let name = RsyncCommand.decodeOutput(Data(line[line.index(line.startIndex, offsetBy: 25)..<end.lowerBound].utf8))
            if skippedLinks.count < 1000, !skippedLinks.contains(name) { skippedLinks.append(name) }
            return false
        }

        if phase == .verify {
            if Self.itemizeRegex.firstMatch(in: line, range: range) != nil {
                #if os(macOS)
                if fatAttributes, FATAttributes.isCompanion(FATAttributes.name(ofItemized: raw)) {
                    companionLines.append(raw)
                    return false
                }
                #endif
                differenceCount += 1
                if differences.count < Self.maxDifferences { differences.append(long ? line : raw) }
                if fatAttributes { listedNames.insert(String(raw.dropFirst(12))) }
                return differenceCount % 50 == 1
            }
            // Nezmenená položka („.f          meno“): meno začína za 11 znakmi zápisu a medzerou.
            if fatAttributes, raw.hasPrefix("."), raw.utf8.count > 12 {
                listedNames.insert(String(raw.dropFirst(12)))
                return false
            }
        }

        // Pred filtrom hlášok: súbor sa môže volať aj ako začiatok hlášky.
        if case .transfer = phase, fatAttributes || (phases.contains(.verify) && !RsyncCommand.verifyCoversEverything(options)) {
            // S name2 (len FATAttributes) rsync hlási aj nezmenené: tie sa neprenášali.
            if fatAttributes, raw.hasSuffix(" is uptodate") {
                // Aj ako prenášané meno: súbor sa tak môže naozaj volať.
                listedNames.insert(String(raw.dropLast(" is uptodate".count)))
            }
            sentNames.insert(raw)
        }

        if case .transfer = phase, Self.noiseRegex.firstMatch(in: line, range: range) == nil {
            currentFile = line
        }
        return false
    }

    // MARK: - Signály

    /// Pozastaví (true) alebo pustí ďalej (false) rsync aj procesy, ktoré spustil (ssh).
    private func setFrozen(_ frozen: Bool) {
        guard let p = process, p.isRunning else { return }
        if let control = pairControl {
            // rsync beží na serveri A: zastaviť lokálne ssh by ho nezastavilo, príkaz ide cez riadiaci kanál.
            control.send(Data((frozen ? "p\n" : "c\n").utf8))
            return
        }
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

/// Vstup ssh pre skript na serveri A: zoznamy súborov a potom riadiace príkazy, zapisované v poradí mimo hlavného vlákna.
final class PairControl {
    private let handle: FileHandle
    private let queue = DispatchQueue(label: "rsc.pair-control")
    private var closed = false

    init(_ handle: FileHandle) { self.handle = handle }

    func send(_ data: Data) {
        queue.async { [self] in
            guard !closed else { return }
            if (try? handle.write(contentsOf: data)) == nil { closed = true; try? handle.close() }
        }
    }

    func close() {
        queue.async { [self] in
            guard !closed else { return }
            closed = true
            try? handle.close()
        }
    }
}
