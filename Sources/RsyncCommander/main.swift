#if canImport(AppKit)
import AppKit
import PDFKit
#else
import Foundation
#endif

// Appka spustená z relácie Claude Code (napr. cez build.sh) by jej premenné odovzdala AI agentovi
// v Termináli a ten by sa správal ako vnorená relácia (vypnuté ukladanie prepisu). Zahodia sa hneď na začiatku,
// len keď appku naozaj spustila relácia (CLAUDECODE); vlastné nastavenia z profilu si shell agenta načíta znova.
// Na Windowse jadro agenta nespúšťa (rieši to okno Qt) a unsetenv tam nie je.
#if !os(Windows)
if ProcessInfo.processInfo.environment["CLAUDECODE"] != nil {
    for key in ProcessInfo.processInfo.environment.keys
    where key == "CLAUDECODE" || key == "CLAUDE_PID" || key == "CLAUDE_EFFORT" || key.hasPrefix("CLAUDE_CODE_") {
        unsetenv(key)
    }
}
#endif

// Appka sa do verzie 2.2 volala RsyncFinder (`local.rsyncfinder`), do verzie 2.4 Rsync Commander
// (`local.rsynccommander`) a vo verziách 2.5 a 2.6 RS Commander (`local.rscommander`). Od verzie 2.7 je to
// opäť Rsync Commander. Pri prvom spustení prevezme nastavenia, logy a vlastné príklady premenovania
// spod posledného mena, aby obľúbené miesta, porty a kľúče nezmizli.
if Bundle.main.bundleIdentifier == "local.rsynccommander" {
    let defaults = UserDefaults.standard
    if !defaults.bool(forKey: "migratedFromRSCommander") {
        // Neskoršie meno má prednosť: v `local.rsynccommander` môžu ležať staré údaje z verzie 2.4.
        var merged: [String: Any] = [:]
        for domain in ["local.rsyncfinder", "local.rsynccommander", "local.rscommander"] {
            merged.merge(defaults.persistentDomain(forName: domain) ?? [:]) { _, newer in newer }
        }
        // Poloha okna sa ukladá pod menom appky.
        if let frame = merged["NSWindow Frame RSCommander"] { merged["NSWindow Frame RsyncCommander"] = frame }
        defaults.setPersistentDomain(merged, forName: "local.rsynccommander")
        defaults.set(true, forKey: "migratedFromRSCommander")
        let fm = FileManager.default
        let library = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        func move(_ old: String, to new: String) {
            let from = library.appendingPathComponent(old, isDirectory: true)
            let to = library.appendingPathComponent(new, isDirectory: true)
            guard fm.fileExists(atPath: from.path) else { return }
            // Starý priečinok ako symbolický odkaz (napr. do dotfiles) nechávame tak.
            if (try? fm.attributesOfItem(atPath: from.path))?[.type] as? FileAttributeType == .typeSymbolicLink { return }
            if !fm.fileExists(atPath: to.path) { try? fm.moveItem(at: from, to: to); return }
            // Cieľ už existuje (zvyšok z verzie 2.4): položky spod neskoršieho mena ho prepíšu.
            for name in (try? fm.contentsOfDirectory(atPath: from.path)) ?? [] {
                let target = to.appendingPathComponent(name)
                try? fm.removeItem(at: target)
                try? fm.moveItem(at: from.appendingPathComponent(name), to: target)
            }
            try? fm.removeItem(at: from)
        }
        move("Logs/RSCommander", to: "Logs/RsyncCommander")
        move("Logs/RsyncFinder", to: "Logs/RsyncCommander")
        move("Application Support/RSCommander", to: "Application Support/RsyncCommander")
        for leftover in ["Application Support/RsyncFinder", "Caches/RsyncFinder", "Caches/RSCommander"] {
            try? fm.removeItem(at: library.appendingPathComponent(leftover, isDirectory: true))
        }
    }
}

/// Režim jadra (--headless, --compare, --askpass …) je len prvý argument s „--“ za úvodnými dvojicami ako
/// „-language sk“. Neskorší argument (napr. maska vylúčenia „--import-filezilla“) tak jadro neprepne do iného režimu.
let engineModeIndex: Int? = {
    let args = CommandLine.arguments
    var index = 1
    // Úvodné dvojice „-language sk“ a globálne prepínače bez hodnoty (--force-7zip pre testy) sa preskočia.
    while index < args.count, args[index].hasPrefix("-") {
        if args[index] == "--force-7zip" { index += 1; continue }
        if args[index].hasPrefix("--") { break }
        index += 2
    }
    return index < args.count && args[index].hasPrefix("--") ? index : nil
}()

// Foundation číta dvojice „-kľúč hodnota“ z celého príkazového riadka ako nastavenia (napr. -rsyncPath /iný/rsync).
// V režime jadra platia len dvojice pred režimom (-language, -forceSystemRsync); neskoršie (cesty, hodnoty) nie.
if let modeIndex = engineModeIndex {
    let args = CommandLine.arguments
    var leading: [String: Any] = [:]
    var index = 1
    while index + 1 < modeIndex {
        if args[index].hasPrefix("-"), !args[index].hasPrefix("--") {
            leading[String(args[index].dropFirst())] = args[index + 1]
            index += 2
        } else {
            index += 1
        }
    }
    UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
    UserDefaults.standard.setVolatileDomain(leading, forName: UserDefaults.argumentDomain)
}

/// Self-testy, ktoré porovnávajú slovenské texty hlásení, bežia vždy po slovensky (nezávisle od jazyka systému).
func pinSlovakForSelfTest() {
    var args = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    args["language"] = "sk"
    UserDefaults.standard.setVolatileDomain(args, forName: UserDefaults.argumentDomain)
}

func modeFlag(_ flag: String) -> Int? {
    guard let index = engineModeIndex, CommandLine.arguments[index] == flag else { return nil }
    return index
}

#if canImport(AppKit)
if let flag = modeFlag("--status-icon-preview"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --status-icon-preview chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--status-icon-preview"), flag + 1 < CommandLine.arguments.count {
    Icons.writeStatusPreview(to: CommandLine.arguments[flag + 1])
    exit(0)
}

// Okná záloh na disk do PNG, svetlé aj tmavé: --disk-backup-preview <priečinok>
if let flag = modeFlag("--disk-backup-preview"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --disk-backup-preview chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--disk-backup-preview"), flag + 1 < CommandLine.arguments.count {
    DiskBackupWindowController.writePreviews(to: CommandLine.arguments[flag + 1])
    exit(0)
}
// Disky, ktoré by appka ponúkla na zálohu (len číta): --disk-backup-volumes
if modeFlag("--disk-backup-volumes") != nil {
    for v in DiskBackupVolumes.all() { print("\(v.mount)\t\(v.identity)\t\(v.kindTitle)\t\(v.free)/\(v.total)") }
    exit(0)
}

// Všetky dialógy do PNG (kontrola rozloženia bez obrazovky): --dialog-snapshots <priečinok>
if let flag = modeFlag("--dialog-snapshots"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --dialog-snapshots chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--dialog-snapshots"), flag + 1 < CommandLine.arguments.count {
    _ = NSApplication.shared
    let out = URL(fileURLWithPath: CommandLine.arguments[flag + 1])
    try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
    // AI riadky sa ukážu len so zapnutou AI cez API – na chvíľu vlastný server bez kľúča, potom sa nastavenia vrátia.
    let keys = ["aiApiBaseURL", "aiApiProvider", "aiApiModel.custom", "aiApiEnabled"]
    let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
    AIAPI.customBase = "http://127.0.0.1:9/v1"
    AIAPI.provider = .custom
    AIAPI.setModel("model", for: .custom)
    AIAPI.enabled = true
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-dialogs-\(Platform.pid)")
    let other = work.appendingPathComponent("Záloha")
    try? FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
    for name in ["faktura_2024_03.pdf", "IMG_4411.jpg", "Leto pri mori.heic", "setup.exe", "poznámky.txt"] {
        try? Data(name.utf8).write(to: work.appendingPathComponent(name))
    }
    func snap(_ view: NSView?, _ name: String) {
        guard let view else { return }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent(name + ".png"))
    }
    func window(_ window: NSWindow, _ name: String) {
        window.appearance = NSAppearance(named: .aqua)
        snap(window.contentView, name)
    }
    let folder = work.path
    let names = ["faktura_2024_03.pdf", "IMG_4411.jpg", "poznámky.txt"]
    window(SearchController(folder: folder, showHidden: false).panel, "search")
    for own in [false, true] {
        let add = CloudAddDialog(existing: [], services: Cloud.knownServices.map { CloudService(id: $0, label: $0, kind: $0 == "s3" ? "keys" : "oauth", experimental: false) })
        add.testGoogle(own: own)
        window(add.testPanel, own ? "cloud-add-gdrive-own" : "cloud-add-gdrive")
    }
    for (suffix, look) in [("", NSAppearance.Name.aqua), ("-dark", .darkAqua)] {
        for state in ["server", "cloud", "cloud-empty", "cloud-missing"] {
            let connect = ConnectWindow(panePath: folder, tab: .server)
            if state != "server" {
                var shown = CloudStatus()
                if state != "cloud-missing" { shown.found = true; shown.version = "1.76.1" }
                if state == "cloud" { shown.remotes = [CloudRemote(name: "onedrive", type: "onedrive", service: "onedrive"), CloudRemote(name: "gdrive", type: "drive", service: "drive")] }
                connect.cloud.testApply(shown)
                connect.tabs.selectTabViewItem(at: 1)
            }
            connect.panel.appearance = NSAppearance(named: look)
            if let view = connect.panel.contentView {
                view.wantsLayer = true
                connect.panel.appearance?.performAsCurrentDrawingAppearance { view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
                snap(view, "connect-\(state)\(suffix)")
            }
        }
    }
    window(TidyController(folder: folder, showHidden: false).panel, "tidy")
    window(CompareController(left: folder, right: other.path, options: JobOptions()).panel, "compare")
    window(DuplicatesController(folder: folder).panel, "duplicates")
    window(MultiRenameController(folder: folder, names: names, existing: names).panel, "rename")
    window(ChecksumController(folder: folder, names: names, directories: []).panel, "checksums")
    window(AttributesController(paths: names.map { work.appendingPathComponent($0).path }).panel, "attributes")
    window(TFTPController(folder: folder, file: work.appendingPathComponent(names[2]).path).panel, "tftp")
    window(SerialConsoleController(folder: folder).panel, "serial")
    window(SpaceUsageController(folder: folder).panel, "space")
    window(FileDiffController(left: work.appendingPathComponent(names[2]).path, right: work.appendingPathComponent(names[0]).path).panel, "filediff")
    window(AskAIController(paths: [work.appendingPathComponent(names[2]).path]).panel, "ask-ai")
    window(FavoritesEditor().panel, "favorites")
    do {
        // Okno prepisu po dokončení (dlhé meno a cesta, na najmenšej šírke).
        let session = TranscribeSession(path: folder + "/prednaska.m4a", options: TranscribeOptions(model: "/m/ggml-tiny.bin"))
        for index in 0..<8 { session.addSegment(index: index, start: index * 4000, end: index * 4000 + 4000, text: "Toto je veta číslo \(index + 1) z prepisu.") }
        session.state = .finished
        session.doneMs = 32_000
        session.durationMs = 32_000
        let deep = folder + "/Archív prednášok/Jarný semester/Nahrávky zo seminárov a z prednášok s veľmi dlhým názvom priečinka"
        session.savedFiles = [deep + "/prednaska.txt", deep + "/prednaska 2.srt", deep + "/prednaska s veľmi dlhým názvom, ktorý sa do okna na šírku určite nezmestí celý (2).vtt"]
        let controller = TranscribeWindowController(session: session)
        for (suffix, width) in [("", CGFloat(640)), ("-small", CGFloat(480))] {
            controller.window.setContentSize(NSSize(width: width, height: 460))
            controller.window.appearance = NSAppearance(named: .aqua)
            if let view = controller.window.contentView {
                view.wantsLayer = true
                view.layoutSubtreeIfNeeded()
                controller.window.appearance?.performAsCurrentDrawingAppearance { view.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor }
                snap(view, "transcribe-finished" + suffix)
            }
        }
    }
    window(SavedJobsEditor().panel, "saved-jobs")
    do {
        // Okno Prenosy s bežiacou a dokončenou úlohou „Prepísať a zmazať“.
        let running = ShredTask(title: "zmluva.pdf", total: 4_000_000_000)
        running.done = 1_600_000_000
        running.currentFile = work.appendingPathComponent("zmluva.pdf").path
        let finished = ShredTask(title: "IMG_4411.jpg", total: 3_000_000)
        finished.done = 3_000_000
        finished.removed = 1
        finished.state = .succeeded
        ShredTasks.add(running)
        ShredTasks.add(finished)
        let transfersWindow = TransfersWindowController()
        transfersWindow.reload()
        window(transfersWindow.window, "transfers-shred")
        ShredTasks.remove(running)
        ShredTasks.remove(finished)
    }
    window(AIAnswerController(question: "Zhrnutie porovnania", attachments: [], folder: folder, sent: "only left: a.txt",
                              note: "Odošlú sa len cesty rozdielov (1).", heading: L("Odošle sa:")).window, "ai-review")
    // „Prepísať a zmazať“: karta (dobrý prípad s Košom) a SSD (varovanie + šifrovanie).
    let cardPath = work.appendingPathComponent(names[1]).path
    let card = ShredFlow.previewAlert(paths: [cardPath], info: Shred.DiskInfo(kind: .flash, fs: "exfat"), trashCount: 12)
    card.layout()
    window(card.window, "shred-card")
    let ssd = ShredFlow.previewAlert(paths: [cardPath], info: Shred.DiskInfo(kind: .ssd, fs: "apfs", encrypted: true, cow: true), trashCount: 0)
    ssd.layout()
    window(ssd.window, "shred-ssd")
    // Čo s označenými? (AI): vymyslený návrh bez volania AI.
    let planPaths = names.prefix(4).map { work.appendingPathComponent($0).path }
    let planner = AIPlanController(paths: Array(planPaths), otherPane: other.path)
    planner.preview([
        AIPlan.Step(action: .pdf, items: [0, 1], name: "", why: "Faktúru a fotku pošlete jedným súborom."),
        AIPlan.Step(action: .folder, items: [1, 2], name: "Dovolenka 2026", why: "Fotky z dovolenky budú pokope."),
        AIPlan.Step(action: .checksum, items: [2], name: "", why: "Overíte, že sa poznámky nepoškodili."),
        AIPlan.Step(action: .copyOther, items: [0], name: "", why: "Faktúra patrí aj do zálohy.")])
    window(planner.panel, "ai-plan")
    // Vymazanie celého kľúča: dva vymyslené kľúče.
    let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
    let wipe = DeviceWipeFlow.previewAlert([
        DeviceWipe.Device(id: "disk4", media: "SanDisk Ultra", bus: "USB", size: 32_008_437_760,
                          partitions: [DeviceWipe.Partition(id: "disk4s1", name: "FOTKY", mountPoint: "/Volumes/FOTKY", size: 32_000_000_000, uuid: "1")]),
        DeviceWipe.Device(id: "disk5", media: "SD Card Reader", bus: "Secure Digital", size: 63_864_569_856, partitions: [])], window: host)
    wipe.layout()
    window(wipe.window, "wipe-device")
    for (index, name) in ["split", "pages", "rotate", "lock", "unlock"].enumerated() {
        PDFTools.previewAlert = { window($0.window, "pdf-" + name) }
        switch index {
        case 0: PDFTools.askSplit(lines: ["faktura_2024_03.pdf: 120"], window: nil) {}
        case 1: PDFTools.askPages(count: 1, window: nil) { _ in }
        case 2: PDFTools.askRotate(count: 1, window: nil) { _, _ in }
        case 3: PDFTools.askPassword(count: 1, confirm: true, window: nil) { _ in }
        default: PDFTools.askPassword(count: 1, confirm: false, window: nil) { _ in }
        }
    }
    PDFTools.previewAlert = nil
    let schedule = ScheduleEditor()
    var options = JobOptions()
    options.sources = [work.appendingPathComponent(names[0]).path]
    options.destination = other.path
    let alert = schedule.build(options: options, name: "faktura → Záloha")
    for (index, title) in ["soon", "once", "daily", "weekdays", "interval"].enumerated() {
        schedule.select(kind: index, style: index == 4 ? 2 : 0)
        alert.layout()
        alert.window.appearance = NSAppearance(named: .aqua)
        snap(alert.window.contentView, "schedule-" + title)
    }
    for (key, value) in zip(keys, saved) {
        if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    }
    try? FileManager.default.removeItem(at: work)
    exit(0)
}

// Karty Nastavení do PNG (kontrola rozloženia bez obrazovky): --settings-snapshot <priečinok>
if let flag = modeFlag("--settings-snapshot"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --settings-snapshot chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--settings-snapshot"), flag + 1 < CommandLine.arguments.count {
    _ = NSApplication.shared
    SettingsWindowController.writeSnapshots(to: CommandLine.arguments[flag + 1])
    exit(0)
}

// Okno Pomocné nástroje: --toolswindow-selftest a obrázky kariet --toolswindow-snapshot <priečinok> [--real]
if modeFlag("--toolswindow-selftest") != nil {
    pinSlovakForSelfTest()
    exit(ToolsWindowTests.run())
}
if let flag = modeFlag("--toolswindow-snapshot"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --toolswindow-snapshot chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--toolswindow-snapshot"), flag + 1 < CommandLine.arguments.count {
    ToolsWindowTests.snapshots(to: CommandLine.arguments[flag + 1], real: CommandLine.arguments.contains("--real"))
    exit(0)
}

// ssh sa cez appku pýta na heslo (viď SSH.environment).
if let flag = modeFlag("--askpass") {
    let prompt = flag + 1 < CommandLine.arguments.count ? CommandLine.arguments[flag + 1] : ""
    Askpass.run(prompt: prompt)
}

// Prenos miest z FileZilly bez okna. Vypíše len počty, nie názvy ani adresy.
if (modeFlag("--import-filezilla") != nil) {
    let outcome = FileZillaImport.run(includePasswords: CommandLine.arguments.contains("--with-passwords"))
    print("imported=\(outcome.imported.count) updated=\(outcome.updated.count) skipped=\(outcome.skipped.count) passwords=\(outcome.passwords) warnings=\(outcome.warnings.count)")
    for (_, reason) in outcome.skipped { print("skipped: \(reason)") }
    exit(0)
}
#endif

// Test rozpoznania vzdialených ciest a ochrany pre starý rsync: --path-selftest
if (modeFlag("--path-selftest") != nil) {
    let legacy = RsyncTool(path: "/usr/bin/rsync", version: "openrsync", isModern: false)
    let modern = RsyncTool(path: "/opt/homebrew/bin/rsync", version: "3.5.2", isModern: true)
    // (cesta, je vzdialená, je démon, starý rsync ju má odmietnuť)
    let cases: [(String, Bool, Bool, Bool)] = [
        ("/Users/a/b", false, false, false),
        ("/Users/a/x::y; touch z", false, false, false),
        ("./a:b", false, false, false),
        ("dir/a:b", false, false, false),
        ("host:/var/www", true, false, false),
        ("user@host:", true, false, false),
        ("host:/var/my file", true, false, true),
        ("host:/var/a;touch x", true, false, true),
        ("host:/var/$(id)", true, false, true),
        ("host:/var/a::b;touch x", true, false, true),
        ("host:/var/a::b", true, false, true),
        ("host:--log-file=/srv/http/x.php", true, false, true),
        ("host:-e", true, false, true),
        ("host:dir/-x", true, false, false),
        ("host::module/dir", true, true, false),
        ("host::module/a;b", true, true, true),
        ("rsync://host/module/dir", true, true, false),
        ("host::-x", true, true, true),
        ("host::module/-x", true, true, true),
        ("host::module/dir/--log-file=x", true, true, true),
        ("rsync://host/-x", true, true, true),
        ("rsync://host/module/a/-x", true, true, true),
        ("RSYNC://host/-x", true, true, true),
        ("Rsync://host/module/--log-file=x", true, true, true),
        ("host::mo-dule/di-r", true, true, false),
    ]
    var failed = 0
    for (path, remote, daemon, refuse) in cases {
        let gotRemote = RsyncCommand.isRemote(path)
        let gotDaemon = RsyncCommand.isDaemon(path)
        let gotRefuse = RsyncCommand.unsafeRemotePath(in: [path], tool: legacy) != nil
        let parsed = RemoteLocation(path) != nil
        let ok = gotRemote == remote && gotDaemon == daemon && gotRefuse == refuse && parsed == (remote && !daemon)
            && RsyncCommand.unsafeRemotePath(in: [path], tool: modern) == nil
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", path, "remote=\(gotRemote) daemon=\(gotDaemon) refuse=\(gotRefuse) parsed=\(parsed)")
    }
    // Server, ktorý by si ssh vyložilo ako prepínač, sa nesmie dať rozobrať ani použiť.
    let hosts: [(String, Bool)] = [
        ("-oProxyCommand=x:/tmp/", true), ("-x::module/dir", true), ("user@-host:/a", true),
        ("ho st:/a", true), ("host;id:/a", true), ("@host:/a", true),
        ("user@host.example.com:/a", false), ("host-1_x:", false), ("/local/-file:x", false),
        ("rsync://host/module", false),
    ]
    for (path, bad) in hosts {
        let gotBad = RsyncCommand.invalidRemoteHost(in: [path]) != nil
        let ok = gotBad == bad && (!bad || RemoteLocation(path) == nil)
            && (RsyncCommand.remoteProblem(in: [path], tool: modern) != nil) == bad
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", path, "badHost=\(gotBad)")
    }
    // Cesta ku kľúču, ktorá by v hodnote `rsync -e` otvorila ďalší prepínač ssh, sa neuloží ani nepoužije.
    let keys: [(String, Bool)] = [
        ("~/.ssh/id_ed25519", true), ("/Users/a/moje kľúče/id", true), ("/k\" -oProxyCommand=\"x", false),
        ("/k' -oX='y", false), ("/k\\ x", false), ("-oProxyCommand=x", false), ("/k\nx", false), ("", false),
    ]
    for (path, safe) in keys {
        let ok = SSH.isSafeKeyPath(path) == safe
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", "key", path.debugDescription, "safe=\(SSH.isSafeKeyPath(path))")
    }
    let probeHost = "selftest@key-probe.invalid"
    SSH.setKeyFile("/k\" -oProxyCommand=\"x", for: probeHost)
    let refused = SSH.keyFile(for: probeHost) == nil && !SSH.remoteShell(for: probeHost).contains("ProxyCommand")
    SSH.setKeyFile("/tmp/kľúč s medzerou", for: probeHost)
    let spaced = SSH.remoteShell(for: probeHost).contains("-i \"/tmp/kľúč s medzerou\"")
    SSH.setKeyFile(nil, for: probeHost)
    if !refused || !spaced { failed += 1 }
    print(refused && spaced ? "ok  " : "FAIL", "key v rsync -e: odmietnutý=\(refused) s medzerou=\(spaced)")
    // Cesty Windowsu pre rsync z MSYS2 a masky (čisté funkcie – overia sa na každom systéme).
    let msys = [Platform.msysPath("C:\\Users\\a b\\x.txt"), Platform.msysPath("d:/Data"), Platform.msysPath("E:"),
                Platform.msysPath("\\\\nas\\share\\f"), Platform.msysPath("/home/a"), Platform.msysPath("host:/x")]
    let msysWant = ["/c/Users/a b/x.txt", "/d/Data", "/e/", "//nas/share/f", "/home/a", "host:/x"]
    if msys != msysWant { failed += 1 }
    print(msys == msysWant ? "ok  " : "FAIL", "cesty Windowsu pre MSYS2", msys)
    let local = ["C:\\x", "c:/x", "\\\\nas\\s", "host:/x", "ab:/x", "C:"].map(Platform.looksLikeWindowsLocal)
    if local != [true, true, true, false, false, true] { failed += 1 }
    print(local == [true, true, true, false, false, true] ? "ok  " : "FAIL", "rozpoznanie ciest Windowsu", local)
    let globs = [("*.jpg", "a.jpg", true), ("*.jpg", "a.jpgx", false), ("IMG_??.*", "IMG_01.png", true),
                 ("[abc]*", "b1", true), ("[!abc]*", "b1", false), ("[a-c]x", "cx", true), (".DS_Store", ".DS_Store", true),
                 ("*poz*", "poznámky", true), ("a[", "a[", true), ("", "", true), ("*", "", true), ("?", "", false)]
    let globBad = globs.filter { Platform.glob($0.0, $0.1) != $0.2 }
    if !globBad.isEmpty { failed += 1 }
    print(globBad.isEmpty ? "ok  " : "FAIL", "masky", globBad.map { "\($0.0) ~ \($0.1)" })
    #if os(macOS)
    // Pribalený rsync: v balíku .app len Contents/Helpers (premenná prostredia sa neberie), mimo neho premenná alebo build/.
    let inApp = "/A p/Rsync Commander.app/Contents/Helpers/rsync"
    func located(_ executable: String, _ env: String?, _ present: [String]) -> String? {
        RsyncTool.locateBundled(executable: executable, environment: env.map { ["RSC_BUNDLED_RSYNC": $0] } ?? [:], exists: present.contains)
    }
    let bundledCases: [(String?, String?, String)] = [
        (located("/A p/Rsync Commander.app/Contents/MacOS/RsyncCommander", "/zly/rsync", [inApp, "/zly/rsync"]), inApp, "v balíku .app"),
        (located("/A p/Rsync Commander.app/Contents/MacOS/RsyncCommander", "/zly/rsync", ["/zly/rsync"]), nil, "poškodený balík nevezme premennú"),
        (located("/s/.build/release/RsyncCommander", nil, ["/s/build/mac-rsync/rsync"]), "/s/build/mac-rsync/rsync", "z .build"),
        (located("/tmp/x/RsyncCommander", nil, ["/tmp/build/mac-rsync/rsync"]), nil, "cudzí build/ pri skopírovanom jadre sa nehľadá"),
        (located("/tmp/x/RsyncCommander", "/s/rsync", ["/s/rsync"]), "/s/rsync", "premenná pri teste"),
    ]
    for (got, want, what) in bundledCases {
        if got != want { failed += 1 }
        print(got == want ? "ok  " : "FAIL", "pribalený rsync:", what, got ?? "-")
    }
    // openrsync od Applu sa bez testovacieho prepínača nevyberie, ani keď je nastavený ako vlastný rsync.
    let chosen = RsyncTool.detect()
    let notApple = !chosen.version.contains("openrsync") && chosen.path != "/usr/bin/rsync" && (chosen.isModern || chosen.isMissing)
    if !notApple { failed += 1 }
    print(notApple ? "ok  " : "FAIL", "openrsync sa nevyberie:", chosen.version, chosen.path)
    #endif
    print(failed == 0 ? "all passed" : "\(failed) failed")
    exit(failed == 0 ? 0 : 1)
}

#if canImport(AppKit)
// Kontrola vydávania uloženého hesla cez AskpassBroker: --askpass-selftest
// Heslo dostane len ten, kto má jednorazový kľúč, a len raz.
if (modeFlag("--askpass-selftest") != nil) {
    let account = "selftest-\(UUID().uuidString.prefix(8))@example.invalid"
    let secret = "s3cret \(UUID().uuidString.prefix(6)) ž"
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    check(Keychain.set(secret, for: account), "keychain set")
    check(Keychain.exists(account), "keychain exists")
    check(AskpassBroker.ask() == .none, "bez kľúča nič")
    guard let grant = AskpassBroker.grant(host: account) else { print("FAIL soket"); exit(1) }
    setenv("RSC_SOCK", grant.socket, 1)
    setenv("RSC_TOKEN", String(repeating: "0", count: 64), 1)
    check(AskpassBroker.ask() == .none, "cudzí kľúč nič")
    // Cudzí proces s odpozorovaným platným kľúčom (nie je potomkom tohto procesu) nedostane nič
    // a kľúč tým nespotrebuje. Osirelý shell patrí launchd, nie nám.
    let stolen = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid).txt").path
    let outsider = Process()
    outsider.executableURL = URL(fileURLWithPath: "/bin/sh")
    outsider.arguments = ["-c", "(sleep 0.3; printf '%s\\n' \"$1\" | /usr/bin/nc -U \"$2\" > \"$3\") >/dev/null 2>&1 &",
                          "sh", grant.token, grant.socket, stolen]
    try? outsider.run()
    outsider.waitUntilExit()
    var answer = ""
    for _ in 0..<40 where answer.isEmpty {
        usleep(100_000)
        answer = (try? String(contentsOfFile: stolen, encoding: .utf8)) ?? ""
    }
    try? FileManager.default.removeItem(atPath: stolen)
    check(answer == "none\n", "cudzí proces s platným kľúčom nič (\(answer.trimmingCharacters(in: .newlines)))")
    // Celá cesta: samostatný proces --askpass s platným kľúčom vypíše uložené heslo.
    let child = Process()
    child.executableURL = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0])
    child.arguments = ["--askpass", "\(account)'s password: "]
    var env = ProcessInfo.processInfo.environment
    env["RSC_HOST"] = account
    env["RSC_SOCK"] = grant.socket
    env["RSC_TOKEN"] = grant.token
    child.environment = env
    let pipe = Pipe()
    child.standardOutput = pipe
    try? child.run()
    let printed = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    child.waitUntilExit()
    check(printed == secret + "\n", "--askpass s kľúčom vydá heslo")
    setenv("RSC_TOKEN", grant.token, 1)
    check(AskpassBroker.ask() == .rejected, "druhá otázka = heslo neprijaté")
    check(AskpassBroker.ask() == .rejected, "ani tretia heslo nevydá")
    // Kľúč pre server bez uloženého hesla.
    if let empty = AskpassBroker.grant(host: "nobody-\(UUID().uuidString.prefix(6))@example.invalid") {
        setenv("RSC_TOKEN", empty.token, 1)
        check(AskpassBroker.ask() == .none, "bez uloženého hesla nič")
        check(AskpassBroker.ask() == .none, "a ani potom")
    }
    check(Keychain.delete(account), "keychain delete")
    print(failed == 0 ? "all passed" : "\(failed) failed")
    exit(failed == 0 ? 0 : 1)
}

// Kontrola, že Kľúčenka funguje: uloží, prečíta a zmaže skúšobnú položku.
if (modeFlag("--keychain-selftest") != nil) {
    let account = "selftest-\(UUID().uuidString)"
    let saved = Keychain.set("abc123", for: account)
    let read = Keychain.get(account)
    let deleted = Keychain.delete(account)
    print("set=\(saved) get=\(read == "abc123") delete=\(deleted)")
    exit(saved && read == "abc123" && deleted ? 0 : 1)
}
#endif

// Výpis priečinka pre okno na Linuxe, v JSON: --list-json <cesta | server:/cesta | /archív.zip/vnútri> [--hidden]
// Odpoveď je jeden objekt: {"entries":[{"name","path","dir","size","mtime"}]} alebo {"error":"…"}.
if let flag = modeFlag("--list-json"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --list-json chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--list-json"), flag + 1 < CommandLine.arguments.count {
    let target = CommandLine.arguments[flag + 1]
    let hidden = CommandLine.arguments.contains("--hidden")
    func emit(_ entries: [FileEntry]?, _ failure: String?) -> Never {
        var object: [String: Any] = [:]
        if let entries {
            object["entries"] = entries.map { entry -> [String: Any] in
                var item: [String: Any] = ["name": entry.name, "path": entry.path, "dir": entry.isDirectory]
                if let size = entry.size { item["size"] = size }
                // Aj miestny súbor či archív môže mať nezmyselný dátum: Int by zhodil appku.
                if let modified = entry.modified, RemoteLister.plausibleTime(modified.timeIntervalSince1970) {
                    item["mtime"] = Int(modified.timeIntervalSince1970)
                }
                return item
            }
        } else {
            object["error"] = failure ?? "?"
        }
        // Server bez rsyncu: okno potom pri kopírovaní rovno ponúkne prenos cez SSH.
        if let host = RemoteLocation(target)?.host, RemoteLister.hostsWithoutRsync.contains(host) { object["noRsync"] = true }
        let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{\"error\":\"json\"}".utf8)
        FileHandle.standardOutput.write(data + Data("\n".utf8))
        exit(entries == nil ? 1 : 0)
    }
    if let remote = RemoteLocation(target) {
        RemoteLister.list(remote, showHidden: hidden) { entries, failure in emit(failure == nil ? entries : nil, failure) }
        RunLoop.main.run()
    } else if let location = Archives.split(target) {
        let (tree, failure) = ArchiveReader.read(location.archive)
        guard let tree else { emit(nil, failure) }
        guard let items = tree.folders[location.inner] else { emit(nil, "no such folder in the archive") }
        let base = target.hasSuffix("/") ? String(target.dropLast()) : target
        emit(items.filter { hidden || !$0.name.hasPrefix(".") }.map {
            FileEntry(url: URL(fileURLWithPath: base + "/" + $0.name), path: base + "/" + $0.name, name: $0.name,
                      isDirectory: $0.isDirectory, size: $0.size, modified: $0.modified)
        }, nil)
    } else {
        #if os(Windows)
        do { emit(try WindowsFiles.list(target, hidden: hidden), nil) } catch { emit(nil, error.localizedDescription) }
        #endif
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        do {
            let urls = try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: target, isDirectory: true),
                                                                  includingPropertiesForKeys: keys,
                                                                  options: hidden ? [] : [.skipsHiddenFiles])
            emit(urls.map { url in
                let values = try? url.resourceValues(forKeys: Set(keys))
                var isDirectory = values?.isDirectory ?? false
                if values?.isSymbolicLink == true { isDirectory = RsyncCommand.isDirectory(url.path) }
                return FileEntry(url: url, path: url.path, name: url.lastPathComponent, isDirectory: isDirectory,
                                 size: values?.isDirectory == true ? nil : values?.fileSize.map(Int64.init),
                                 modified: values?.contentModificationDate)
            }, nil)
        } catch {
            emit(nil, error.localizedDescription)
        }
    }
}

// Test výpisu priečinka: --list <cesta alebo server:/cesta>
if let flag = modeFlag("--list"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --list chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--list"), flag + 1 < CommandLine.arguments.count {
    let target = CommandLine.arguments[flag + 1]
    let done: ([FileEntry]?, String?) -> Void = { entries, failure in
        if let failure { print("chyba: \(failure)"); exit(1) }
        for e in entries ?? [] { print(e.isDirectory ? "d" : "-", e.size ?? -1, e.modified.map { "\($0)" } ?? "?", e.path) }
        exit(0)
    }
    if let remote = RemoteLocation(target) {
        RemoteLister.list(remote, showHidden: true, completion: done)
    } else if RsyncCommand.remoteProblem(in: [target]) != nil {
        // Rovnaká kontrola adresy servera ako pri --list-json (neplatný server nesmie ísť do rsyncu).
        print("chyba: neplatná adresa servera"); exit(1)
    } else {
        RemoteLister.list(argument: target.hasSuffix("/") ? target : target + "/", host: nil, showHidden: true,
                          fullPath: { target + "/" + $0 }, completion: done)
    }
    RunLoop.main.run()
}

// Zálohy na disk (DiskBackup.swift): --disk-backup-selftest; --tidy-versions <priečinok zálohy> <počet> <verzia> volá aj okno
// pre Linux a Windows a vypíše JSON {removed, bytes, failed}.
if modeFlag("--disk-backup-selftest") != nil {
    let failures = DiskBackup.selfTest()
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}
// Rozhodovanie záloh (pripojenie, štart, koniec behu) s vymyslenými diskami: --disk-backup-run-selftest
if modeFlag("--disk-backup-run-selftest") != nil {
    pinSlovakForSelfTest()
    let failures = DiskBackupManager.selfTest()
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}
if let flag = modeFlag("--tidy-versions") {
    let rest = Array(CommandLine.arguments[(flag + 1)...])
    guard rest.count == 3, let keep = Int(rest[1]), (0...DiskBackup.maxKeep).contains(keep), BackupSettings.isSnapshotName(rest[2]) else {
        FileHandle.standardError.write(Data("použitie: --tidy-versions <priečinok zálohy> <0–\(DiskBackup.maxKeep)> <verzia tohto behu>\n".utf8)); exit(2)
    }
    let result = DiskBackup.tidy(backup: rest[0].replacingOccurrences(of: "\\", with: "/"), keep: keep, stamp: rest[2])
    if let data = try? JSONEncoder().encode(result) { FileHandle.standardOutput.write(data + Data("\n".utf8)) }
    exit(result.failed == 0 ? 0 : 1)
}
#if os(macOS)
// Čisté časti zrkadlenia na FAT/exFAT (bez diskov a rsyncu): --fatmirror-selftest
if modeFlag("--fatmirror-selftest") != nil {
    let failures = FATMirror.selfTest()
    print(failures.isEmpty ? "ok" : failures.map { "FAIL  " + $0 }.joined(separator: "\n"))
    exit(failures.isEmpty ? 0 : 1)
}
// Mazanie zvyškov po presune: --leftover-selftest <priečinok na disku FAT/exFAT> <prázdny priečinok inde>
if let flag = modeFlag("--leftover-selftest"), flag + 2 < CommandLine.arguments.count {
    let failures = RsyncJob.leftoverSelfTest(disk: CommandLine.arguments[flag + 1], other: CommandLine.arguments[flag + 2])
    print(failures.isEmpty ? "ok" : failures.map { "FAIL  " + $0 }.joined(separator: "\n"))
    exit(failures.isEmpty ? 0 : 1)
}
#endif
// Súbory nad 4 GB a disk FAT32 (bez diskov a rsyncu): --fat32-selftest
if modeFlag("--fat32-selftest") != nil {
    let failures = FAT32Limit.selfTest()
    print(failures.isEmpty ? "ok" : failures.map { "FAIL  " + $0 }.joined(separator: "\n"))
    exit(failures.isEmpty ? 0 : 1)
}
// Test výpočtu času naplánovaných prenosov: --schedule-selftest
if (modeFlag("--schedule-selftest") != nil) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Bratislava")!
    func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
    }
    var failed = 0
    func check(_ got: Date?, _ want: Date?, _ what: String) {
        let ok = got == want
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what, got.map { "\($0)" } ?? "nil")
    }
    let now = at(2026, 12, 12, 15, 0)   // sobota
    check(TransferSchedule(kind: .once, date: at(2026, 12, 12, 16, 0)).next(after: now, calendar: calendar),
          at(2026, 12, 12, 16, 0), "jednorazovo v budúcnosti")
    check(TransferSchedule(kind: .once, date: at(2026, 12, 12, 14, 0)).next(after: now, calendar: calendar),
          nil, "jednorazovo, čas prešiel")
    check(TransferSchedule(kind: .daily, date: at(2020, 1, 1, 12, 0)).next(after: now, calendar: calendar),
          at(2026, 12, 13, 12, 0), "každý deň o 12:00 – dnes už prešlo, zajtra")
    check(TransferSchedule(kind: .daily, date: at(2020, 1, 1, 23, 30)).next(after: now, calendar: calendar),
          at(2026, 12, 12, 23, 30), "každý deň o 23:30 – ešte dnes")
    check(TransferSchedule(kind: .weekdays, date: at(2020, 1, 1, 7, 30), weekdays: [2, 4]).next(after: now, calendar: calendar),
          at(2026, 12, 14, 7, 30), "Po a St o 7:30 – zo soboty na pondelok")
    check(TransferSchedule(kind: .weekdays, date: at(2020, 1, 1, 16, 0), weekdays: [7]).next(after: now, calendar: calendar),
          at(2026, 12, 12, 16, 0), "sobota o 16:00 – ešte dnes")
    check(TransferSchedule(kind: .weekdays, date: at(2020, 1, 1, 14, 0), weekdays: [7]).next(after: now, calendar: calendar),
          at(2026, 12, 19, 14, 0), "sobota o 14:00 – o týždeň")
    check(TransferSchedule(kind: .weekdays, date: at(2020, 1, 1, 14, 0), weekdays: []).next(after: now, calendar: calendar),
          nil, "žiadny deň")
    check(TransferSchedule(kind: .interval, date: at(2026, 12, 12, 10, 0), hours: 6).next(after: now, calendar: calendar),
          at(2026, 12, 12, 16, 0), "každých 6 h od 10:00")
    check(TransferSchedule(kind: .interval, date: at(2026, 12, 12, 18, 0), hours: 6).next(after: now, calendar: calendar),
          at(2026, 12, 12, 18, 0), "každých 6 h, prvé spustenie v budúcnosti")
    check(TransferSchedule(kind: .daily, date: at(2020, 1, 1, 2, 30)).next(after: at(2027, 3, 27, 12, 0), calendar: calendar),
          at(2027, 3, 28, 3, 0), "o 2:30 v noc zmeny času (2:30 neexistuje → 3:00, raz za deň)")
    func flag(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    flag(ScheduledTransfers.isConnectionFailure(255) && !ScheduledTransfers.isConnectionFailure(23), "kódy spojenia")
    // Voľby pre jeden beh podľa spôsobu zálohy
    var item = ScheduledTransfer(name: "t", options: JobOptions(mode: .mirror, sources: ["/a"], destination: "/zaloha"),
                                 schedule: TransferSchedule(kind: .daily, date: now))
    let runAt = at(2026, 12, 12, 15, 0)
    item.backup = BackupSettings(style: .versions)
    let versions = item.optionsForRun(at: runAt).options
    flag(versions.backupDir?.hasPrefix("_verzie/2026-12-12_") == true && versions.destination == "/zaloha", "verzie: priečinok _verzie/dátum")
    item.backup = BackupSettings(style: .snapshots, keep: 3, snapshots: ["2026-12-11_1500"], lastGood: "2026-12-11_1500")
    let (snap, name) = item.optionsForRun(at: runAt)
    flag(snap.destination == "/zaloha/" + (name ?? "?") && snap.linkDest == "../2026-12-11_1500" && snap.mode == .copy,
         "snímky: nový priečinok, prepojenie s predošlou, kopírovanie")
    flag(JobOptions.isSafeBackupDir("_verzie/2026-12-12_1500") && !JobOptions.isSafeBackupDir("../x") && !JobOptions.isSafeBackupDir("a/../b")
         && !JobOptions.isSafeBackupDir("/abs") && JobOptions.isSafeLinkDest("../2026-12-11_1500") && !JobOptions.isSafeLinkDest("../a/b"),
         "kontrola názvov záloh")
    flag(BackupSettings.join("server:", "2026-12-12_1500") == "server:2026-12-12_1500"
         && BackupSettings.join("/zaloha/", "x") == "/zaloha/x" && BackupSettings.join("", "x") == "x",
         "snímka v domovskom priečinku servera (nie v koreni)")
    flag(BackupSettings.isSnapshotName("2026-12-12_1500") && BackupSettings.isSnapshotName("2026-12-12_1500-7")
         && !BackupSettings.isSnapshotName("Documents") && !BackupSettings.isSnapshotName("2026-12-12_1500\n"),
         "upratovanie maže len názvy snímok")
    flag(PasswordPolicy.value("saved-passwords", in: "# správca\nSaved-Passwords = Off # nič\n") == "off"
         && PasswordPolicy.value("saved-passwords", in: "iné = x\n") == nil, "zákaz uložených hesiel v policy.conf")
    exit(failed == 0 ? 0 : 1)
}

// Overenie, či server odpovedá na porte SSH: --ping-selftest
#if canImport(AppKit)
if modeFlag("--ping-selftest") != nil {
    var failed = 0
    func expect(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    // Lokálny socket, ktorý počúva, a zatvorený port (po zatvorení počúvajúceho).
    func listener() -> (fd: Int32, port: Int) {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = UInt32(0x7f000001).bigEndian
        address.sin_port = 0
        withUnsafePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        listen(fd, 64)
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &address) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { _ = getsockname(fd, $0, &length) } }
        return (fd, Int(UInt16(bigEndian: address.sin_port)))
    }
    let open = listener()
    let closed = listener()
    close(closed.fd)
    expect(ServerPing.probe(host: "127.0.0.1", port: open.port), "port, na ktorom niečo počúva, odpovedá")
    expect(!ServerPing.probe(host: "127.0.0.1", port: closed.port), "zatvorený port neodpovedá")
    expect(ServerPing.check("127.0.0.1", port: open.port) == .answers, "check: odpovedá")
    expect(ServerPing.check("127.0.0.1", port: closed.port) == .silent, "check: neodpovedá")
    // Časový limit: adresa, ktorá neodpovedá, sa nečaká dlhšie než zadaný čas.
    let started = Date()
    _ = ServerPing.probe(host: "10.255.255.1", port: 22, timeout: 0.5)
    expect(Date().timeIntervalSince(started) < 2.5, "časový limit sa dodrží (\(String(format: "%.1f", Date().timeIntervalSince(started))) s)")
    // Neplatné mená sa odmietnu bez spustenia ssh.
    for bad in ["-oProxyCommand=touch /tmp/x", "-G", "a b", "a\tb", "a\nb", "", "x\u{7}y"] {
        expect(!ServerPing.isValidAlias(bad), "neplatné meno sa odmietne: \(bad.debugDescription)")
        expect(ServerPing.check(bad) == .silent, "neplatné meno sa neskúša: \(bad.debugDescription)")
    }
    expect(ServerPing.isValidAlias("mini") && ServerPing.isValidAlias("ja@server.example.com"), "bežné mená sa prijmú")
    // Výstup `ssh -G`: skutočné hodnoty, ProxyJump a ProxyCommand sa neskúšajú.
    let plain = ServerPing.parseConfig("user ja\nhostname 192.0.2.7\nport 2222\nproxyjump none\n", fallbackHost: "mini")
    expect(plain == ServerPing.Target(host: "192.0.2.7", port: 2222, viaProxy: false), "hostname a port z ssh -G")
    expect(ServerPing.parseConfig("hostname h\nport 22\nproxyjump bastion\n", fallbackHost: "x").viaProxy, "ProxyJump sa nesníma")
    expect(ServerPing.parseConfig("hostname h\nport 22\nproxycommand nc %h %p\n", fallbackHost: "x").viaProxy, "ProxyCommand sa nesníma")
    expect(ServerPing.parseConfig("", fallbackHost: "mini") == ServerPing.Target(host: "mini", port: 22, viaProxy: false), "bez výstupu: meno a port 22")
    // Viac serverov naraz, výsledky prídu všetky a nezablokujú sa.
    let lock = NSLock()
    var results: [Int: ServerPing.Status] = [:]
    ServerPing.checkAll((0..<12).map { ("127.0.0.1", $0 % 2 == 0 ? open.port : closed.port) }) { index, status in
        lock.lock(); results[index] = status; lock.unlock()
    }
    expect(results.count == 12 && (0..<12).allSatisfy { results[$0] == ($0 % 2 == 0 ? .answers : .silent) }, "viac serverov naraz")
    // Prísny zoznam znakov: nič, čo by `ssh -G` (Match exec) alebo shell mohol vyhodnotiť
    for bad in ["u$(x)@h", "a;b", "*", "a|b", "a`b`", "a&b", "a'b", "a\"b", "a\\b", "a/b", "@h", "u@-h", "a b", "h%h", "~", "host\n"] {
        expect(!ServerPing.isValidAlias(bad), "alias: odmietnuté \(bad.debugDescription)")
    }
    for good in ["mini", "ja@server.example.com", "[::1]", "host:22", "fe80::1", "my-host_1.lan"] {
        expect(ServerPing.isValidAlias(good), "alias: prijaté \(good)")
    }
    // Ručné písanie: kontrola len pri zmene hodnoty
    let k1 = ServerPing.checkKey(alias: "mini", port: nil)
    expect(!ServerPing.needsCheck(key: k1, last: k1) && ServerPing.needsCheck(key: k1, last: nil)
           && ServerPing.needsCheck(key: ServerPing.checkKey(alias: "mini", port: 2222), last: k1)
           && ServerPing.needsCheck(key: ServerPing.checkKey(alias: "mini2", port: nil), last: k1), "debounce: kontrola len keď sa hodnota zmenila")
    expect(ServerPing.typingDebounce == 1, "debounce: 1 s")
    // Kontrola na pozadí neblokuje volajúceho: výsledok príde neskôr
    let bgStarted = Date()
    let arrived = DispatchSemaphore(value: 0)
    var bgStatus: ServerPing.Status?
    DispatchQueue.global().async {
        ServerPing.checkAll([("127.0.0.1", open.port)]) { _, status in bgStatus = status; arrived.signal() }
    }
    expect(Date().timeIntervalSince(bgStarted) < 0.2, "pozadie: spustenie kontroly sa vráti hneď (výsledok príde z pracovného vlákna)")
    expect(arrived.wait(timeout: .now() + 10) == .success && bgStatus == .answers, "pozadie: výsledok príde neskôr")
    // Falošné ssh: vnuk drží stdout; po limite sa zabije celá skupina (aj vnuk)
    let tmp = NSTemporaryDirectory() + "rsc-ping-\(Platform.pid)"
    try? FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: tmp) }
    let pidFile = tmp + "/gc.pid"
    try? "#!/bin/sh\n[ \"$1\" = warm ] && exit 0\nsleep 30 &\necho $! > '\(pidFile)'\nsleep 30\n".write(toFile: tmp + "/ssh", atomically: false, encoding: .utf8)
    chmod(tmp + "/ssh", 0o755)
    // Prvé spustenie nového súboru macOS zdrží svojou kontrolou (na zaťaženom počítači aj sekundy): najprv raz naprázdno.
    expect(BoundedProcess.run(path: tmp + "/ssh", arguments: ["warm"], timeout: 60)?.code == 0, "falošné ssh: skript sa dá spustiť")
    let t0 = Date()
    let slow = ServerPing.resolve("mini", sshPath: tmp + "/ssh", limit: 2)   // dosť času, aby skript aj na zaťaženom počítači stihol zapísať číslo vnuka
    expect(slow == ServerPing.Target(host: "mini", port: 22, viaProxy: false) && Date().timeIntervalSince(t0) < 8, "falošné ssh s vnukom: po limite sa vráti náhrada (\(String(format: "%.1f", Date().timeIntervalSince(t0))) s)")
    let gcPid = (try? String(contentsOfFile: pidFile, encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
    // Zabitý vnuk zmizne, až keď ho odpratá launchd; pri zaťaženom počítači to trvá dlhšie (sám by skončil až po 30 s).
    let gcDeadline = Date().addingTimeInterval(10)
    while let pid = gcPid, kill(pid, 0) == 0, Date() < gcDeadline { Thread.sleep(forTimeInterval: 0.05) }
    expect(gcPid != nil && kill(gcPid!, 0) != 0, "falošné ssh: zabil sa aj vnuk (\(gcPid.map(String.init) ?? "číslo vnuka sa nezapísalo"))")
    // Zrušenie: nová kontrola zruší rozbehnutú (ssh sa zabije skôr než limit)
    let cancel = ServerPing.Cancel()
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { cancel.cancel() }
    let t1 = Date()
    _ = ServerPing.resolve("mini", sshPath: tmp + "/ssh", limit: 20, cancel: cancel)
    expect(Date().timeIntervalSince(t1) < 3, "zrušená kontrola sa skončí hneď")
    // Výstup sa obmedzí
    try? "#!/bin/sh\nhead -c 20000000 /dev/zero\n".write(toFile: tmp + "/flood", atomically: false, encoding: .utf8)
    chmod(tmp + "/flood", 0o755)
    let t2 = Date()
    expect(BoundedProcess.run(path: tmp + "/flood", arguments: [], timeout: 10, cap: 1 << 20) == nil && Date().timeIntervalSince(t2) < 5, "výstup nad limit = ako časový limit")
    expect(BoundedProcess.run(path: "/bin/echo", arguments: ["ahoj"], timeout: 5)?.out == Data("ahoj\n".utf8), "bežný príkaz vráti výstup")
    // Dieťa vidí len deskriptory 0-2: otvorený deskriptor appky (bez FD_CLOEXEC) sa doň nedostane
    let leakFd = Darwin.open("/dev/null", O_RDONLY)
    var cleared = fcntl(leakFd, F_GETFD); cleared &= ~FD_CLOEXEC; _ = fcntl(leakFd, F_SETFD, cleared)
    if let seen = BoundedProcess.run(path: "/bin/sh", arguments: ["-c", "for f in /dev/fd/*; do echo ${f##*/}; done"], timeout: 5) {
        let numbers = String(decoding: seen.out, as: UTF8.self).split(separator: "\n").compactMap { Int32($0) }
        expect(!numbers.contains(leakFd) && numbers.allSatisfy { $0 <= 3 }, "dieťa BoundedProcess nevidí cudzie deskriptory (\(numbers), cudzí \(leakFd))")
    } else { expect(false, "fd test: spustenie") }
    close(leakFd)
    // Globálny strop: viac súbežných kontrol než `concurrency` sa nepredbehne
    var gateTaken = 0
    for _ in 0..<ServerPing.concurrency where ServerPing.gate.wait(timeout: .now()) == .success { gateTaken += 1 }
    expect(gateTaken == ServerPing.concurrency && ServerPing.gate.wait(timeout: .now()) == .timedOut, "globálny strop: najviac \(ServerPing.concurrency) kontrol naraz")
    for _ in 0..<gateTaken { ServerPing.gate.signal() }
    close(open.fd)
    exit(failed == 0 ? 0 : 1)
}
#endif

// Sieťové disky: rozpoznanie, poistka pred spustením, „používa ho panel/prenos“, ponuka Pripojiť znova: --netvolume-selftest
if (modeFlag("--netvolume-selftest") != nil) {
    var failed = 0
    func expect(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent("rsc-net-\(Platform.pid)").path
    try? fm.createDirectory(atPath: base + "/zdroj", withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: base) }
    let real = NetworkVolumes.mounts()
    // Jadro vo Windowse tabuľku diskov nemá (mounts() je prázdne, rootProblem nič nehlási) – sieťové disky tam
    // overuje okno. Kontroly, ktoré potrebujú tabuľku alebo odmietnutie prenosu, sa preto vo Windowse vynechávajú.
    #if !os(Windows)
    expect(!real.isEmpty, "tabuľka pripojených diskov")
    #endif
    expect(NetworkVolumes.networkRoot(of: base) == nil && NetworkVolumes.networkRoot(of: NSHomeDirectory()) == nil,
           "lokálna cesta nie je na sieťovom disku")
    expect(NetworkVolumes.networkRoot(of: "server:/x") == nil, "cesta na serveri (ssh) nie je sieťový disk")
    // Priečinok zapamätaný ako koreň sieťového disku, ktorý ním nie je (odpojený disk, na jeho mieste priečinok).
    var job = JobOptions(sources: [base + "/zdroj"], destination: base + "/ciel")
    job.networkRoots = [base]
    #if !os(Windows)
    expect(NetworkVolumes.missingRoot(job) == base, "prenos s odpojeným sieťovým diskom sa nespustí")
    #endif
    let fake = real + [NetworkVolumes.Mount(point: base, type: "smbfs", network: true)]
    expect(NetworkVolumes.missingRoot(job, mounts: fake) == nil, "pripojený sieťový disk prenos pustí")
    expect(NetworkVolumes.networkRoot(of: base + "/ciel/novy", mounts: fake) == base, "koreň sieťového disku aj pre neexistujúci cieľ")
    expect(NetworkVolumes.roots(for: JobOptions(sources: [base + "/zdroj"], destination: "/tmp/x"), mounts: fake) == [base],
           "koreň sa zapamätá pri vytvorení prenosu")
    expect(NetworkVolumes.roots(for: job, mounts: real) == [base], "zapamätaný koreň ostane, aj keď disk nie je pripojený")
    var moved = job
    moved.sources = ["/tmp/a"]
    moved.destination = "/tmp/b"
    expect(NetworkVolumes.roots(for: moved, mounts: real) == nil, "zmenený prenos mimo disku koreň zabudne")
    let local = JobOptions(sources: [base + "/zdroj"], destination: base + "/ciel")
    expect(NetworkVolumes.roots(for: local) == nil && NetworkVolumes.missingRoot(local) == nil, "lokálny prenos sa spustí")
    #if !os(Windows)
    let rsyncJob = RsyncJob(options: job, tool: RsyncTool.current)
    rsyncJob.start()
    expect(rsyncJob.networkVolumeMissing && !fm.fileExists(atPath: base + "/ciel"),
           "úloha zlyhá a nevytvorí cieľ na tomto počítači")
    try? fm.removeItem(at: rsyncJob.logURL)
    try? fm.removeItem(at: rsyncJob.doneURL)
    #endif
    // Používa disk panel alebo prenos?
    expect(NetworkVolumes.isUsed("/Volumes/share", by: ["/Users/x", "/Volumes/share/a/b"]), "panel na disku ho používa")
    expect(!NetworkVolumes.isUsed("/Volumes/share", by: ["/Volumes/share-1/a", "/Volumes/sharex", "share:/x", ""]),
           "podobný názov ani server ho nepoužíva")
    expect(NetworkVolumes.isUsed("/Volumes/share", by: ["/Volumes/share"]), "koreň disku sám")
    // Ponuka Pripojiť znova
    var book = NetworkMountBook()
    let t0 = Date()
    book.connecting(URL(string: "smb://jan:tajne@nas.local/Data/sub")!, mounted: ["/Volumes/Iny"], at: t0)
    expect(book.pending.first?.url == "smb://jan@nas.local/Data/sub", "heslo sa nepamätá")
    expect(!book.didMount(point: "/Volumes/Cudzi", remount: URL(string: "smb://ine.local/Cudzi"), network: true, signature: "a", at: t0),
           "disk z iného servera nepatrí appke")
    expect(book.didMount(point: "/Volumes/Data", remount: URL(string: "smb://jan@NAS.local/data"), network: true, signature: "a", at: t0),
           "disk pripojený z appky patrí appke")
    expect(book.owned(mounted: ["/Volumes/Data"]).map(\.point) == ["/Volumes/Data"] && book.reconnectList(mounted: ["/Volumes/Data"]).isEmpty,
           "pripojený disk nie je v ponuke Pripojiť znova")
    book.didUnmount(point: "/Volumes/Data")
    expect(book.reconnectList(mounted: []).map(\.title) == ["nas.local/Data/sub"] && book.owned(mounted: []).isEmpty,
           "odpojený disk je v ponuke Pripojiť znova")
    book.connecting(URL(string: "smb://jan@nas.local/Data/sub")!, mounted: [], at: t0)
    expect(book.didMount(point: "/Volumes/Data", remount: nil, network: true, signature: "b", source: "//jan@NAS.local/Data",
                         current: ["/Volumes/Data"], at: t0.addingTimeInterval(30))
           && book.records.count == 1, "pripojený znova (bez adresy od systému: nový disk po kliknutí)")
    book.connecting(URL(string: "afp://mac.local/Foto")!, mounted: ["/Volumes/Data"], at: t0)
    expect(!book.didMount(point: "/Volumes/Data", remount: nil, network: true, signature: "b", source: "//mac.local/Foto",
                          current: ["/Volumes/Data"], at: t0.addingTimeInterval(30)),
           "disk pripojený už predtým nepatrí novému pripojeniu")
    expect(!book.didMount(point: "/Volumes/Foto", remount: nil, network: true, signature: "b", source: "//mac.local/Foto",
                          current: ["/Volumes/Data", "/Volumes/Foto"], at: t0.addingTimeInterval(400)),
           "neskoré pripojenie bez adresy nepatrí appke")
    expect(!book.didMount(point: "/Volumes/Foto", remount: nil, network: true, signature: "b", source: "//mac.local/Foto",
                          current: ["/Volumes/Data", "/Volumes/Foto"], at: t0.addingTimeInterval(90)),
           "pripojenie bez adresy po minúte nepatrí appke")
    expect(!book.didMount(point: "/Volumes/Cudzi", remount: nil, network: true, signature: "b", source: "//ine.local/Cudzi",
                          current: ["/Volumes/Data", "/Volumes/Cudzi"], at: t0.addingTimeInterval(20)),
           "pripojenie bez adresy z iného servera nepatrí appke")
    expect(!book.didMount(point: "/Volumes/Foto", remount: nil, network: true, signature: "b", source: "//mac.local/Foto",
                          current: ["/Volumes/Data", "/Volumes/Foto", "/Volumes/Dalsi"], at: t0.addingTimeInterval(20)),
           "dva nové disky naraz: bez adresy sa nezabere ani jeden")
    var open = NetworkMountBook()
    open.connecting(URL(string: "smb://nas.local")!, mounted: [], at: t0)
    expect(!open.didMount(point: "/Volumes/Iny", remount: URL(string: "smb://nas.local/Iny"), network: true, signature: nil,
                          at: t0.addingTimeInterval(300)), "pripojenie bez zdieľania po zrušení nezaberie iný disk")
    open = NetworkMountBook()   // po zániku čakajúceho pripojenia sa začína znova
    open.connecting(URL(string: "smb://nas.local")!, mounted: [], at: t0)
    expect(open.didMount(point: "/Volumes/Iny", remount: URL(string: "smb://nas.local/Iny"), network: true, signature: nil,
                         at: t0.addingTimeInterval(30)), "pripojenie bez zdieľania krátko po kliknutí platí")
    // Opätovné pripojenie: len sieťová schéma a bez hesla
    expect(NetworkMountBook.safeURL("file:///etc/passwd") == nil && NetworkMountBook.safeURL("javascript:alert(1)") == nil
           && NetworkMountBook.safeURL("smb://jan:tajne@nas/Data") == nil && NetworkMountBook.safeURL("smb:///Data") == nil,
           "opätovné pripojenie odmietne file://, cudziu schému a heslo")
    expect(NetworkMountBook.safeURL("smb://jan@nas/Data")?.absoluteString == "smb://jan@nas/Data", "bežná adresa prejde")
    var tampered = NetworkMountBook()
    tampered.records = [.init(url: "file:///Applications", point: nil, network: nil), .init(url: "smb://jan:x@nas/D", point: nil, network: nil),
                        .init(url: "smb://nas/D", point: nil, network: nil)]
    tampered.sanitize()
    expect(tampered.records.map(\.url) == ["smb://nas/D"], "záznamy z UserDefaults sa po načítaní overia")
    // Server na mieste disku, viac pripojení na tom istom mieste, zlúčené korene
    expect(NetworkVolumes.identity("//jan@NAS.local/Backup") == NetworkVolumes.identity("//NAS.local/backup") ||
           !NetworkVolumes.caseInsensitive, "server bez používateľa a veľkosti písmen")
    expect(NetworkVolumes.identity("//nas/Data") != NetworkVolumes.identity("//ine/Data")
           && NetworkVolumes.identity("//nas/Data") != NetworkVolumes.identity("//nas/Foto")
           && NetworkVolumes.identity("nas:/export") == NetworkVolumes.identity("NAS:/export/")
           && NetworkVolumes.identity("gvfsd-fuse") == "", "identita servera a zdieľania")
    expect(NetworkVolumes.unescapeMount("/mnt/a\\040b\\012c\\134d") == "/mnt/a b\nc\\d", "tabuľka diskov: \\040 \\012 \\134")
    let nas = NetworkVolumes.Mount(point: base, type: "smbfs", network: true, source: "//jan@nas/Data")
    var served = JobOptions(sources: [base + "/zdroj"], destination: "/tmp/x")
    NetworkVolumes.remember(in: &served, mounts: [nas])
    expect(served.networkRoots == [base] && served.networkSources?[base] == NetworkVolumes.identity("//nas/Data"),
           "pri vzniku prenosu sa zapamätá aj server")
    expect(NetworkVolumes.rootProblem(served, mounts: [nas]) == nil, "ten istý server prenos pustí")
    #if !os(Windows)
    expect(NetworkVolumes.rootProblem(served, mounts: [NetworkVolumes.Mount(point: base, type: "smbfs", network: true, source: "//ine/Data")])
           == .otherServer(base), "iný server na tom istom mieste: prenos sa nespustí")
    expect(NetworkVolumes.rootProblem(served, mounts: [NetworkVolumes.Mount(point: base, type: "smbfs", network: true, source: "//nas/Ine")])
           == .otherServer(base), "iné zdieľanie na tom istom mieste: prenos sa nespustí")
    #endif
    expect(NetworkVolumes.rootProblem(job, mounts: [nas]) == nil, "koreň bez zapamätaného servera sa overuje ako predtým")
    let local2 = NetworkVolumes.Mount(point: base, type: "apfs", network: false)
    #if !os(Windows)
    expect(NetworkVolumes.rootProblem(served, mounts: [nas, local2]) == .missing(base), "viditeľný je posledný záznam: lokálny disk navrchu")
    #endif
    expect(NetworkVolumes.rootProblem(served, mounts: [local2, nas]) == nil, "viditeľný je posledný záznam: sieťový disk navrchu")
    expect(NetworkVolumes.mount(containing: base + "/zdroj", in: [local2, nas]) == nas
           && NetworkVolumes.mount(containing: base + "/zdroj", in: [nas, local2]) == local2, "viac pripojení na tom istom mieste: posledné")
    // Zapamätaný koreň ostane aj pri odkaze na zmiznutý disk
    #if !os(Windows)
    try? fm.createSymbolicLink(atPath: base + "/odkaz", withDestinationPath: base + "/zmiznuty/disk")
    var dangling = JobOptions(sources: [base + "/odkaz/dir"], destination: "/tmp/x")
    dangling.networkRoots = [base + "/zmiznuty"]
    expect(NetworkVolumes.roots(for: dangling, mounts: real) == [base + "/zmiznuty"], "zapamätaný koreň ostane pri odkaze na zmiznutý disk")
    #endif
    if NetworkVolumes.caseInsensitive {
        var cased = JobOptions(sources: ["/Volumes/NAS/a"], destination: "/tmp/x")
        cased.networkRoots = ["/Volumes/nas"]
        expect(NetworkVolumes.roots(for: cased, mounts: real) == ["/Volumes/nas"], "veľkosť písmen v koreni sa na Macu nerozlišuje")
    }
    // Sieťové typy zhodné s oknom na Linuxe a Windowse; obyčajný fuse s http(s) zdrojom je sieť
    expect(["fuse.smbnetfs", "fuse.curlftpfs", "fuse.davfs2", "fuse.afpfs", "ncpfs"].allSatisfy { NetworkVolumes.networkTypes.contains($0) },
           "sieťové typy: smbnetfs, curlftpfs, davfs2, afpfs, ncpfs")
    expect(NetworkVolumes.isNetworkType("fuse", source: "https://nas/dav") && NetworkVolumes.isNetworkType("fuse", source: "HTTP://nas/dav")
           && !NetworkVolumes.isNetworkType("fuse", source: "/dev/sda1") && !NetworkVolumes.isNetworkType("ext4", source: "https://x"),
           "fuse s http(s) zdrojom je sieťový disk")
    // Server v inom tvare (nas, nas.local, NAS._smb._tcp.local) je ten istý; IP adresy presne
    expect(NetworkVolumes.identity("//nas/Data") == NetworkVolumes.identity("//NAS.local/Data")
           && NetworkVolumes.identity("//nas/Data") == NetworkVolumes.identity("//jan@NAS._smb._tcp.local/Data")
           && NetworkVolumes.identity("//192.168.1.5/D") != NetworkVolumes.identity("//192.168.1.50/D")
           && NetworkVolumes.identity("//nas.local/D") != NetworkVolumes.identity("//nas.example.com/D"), "názov servera bez .local a veľkosti písmen, IP presne")
    // Korene z okna (--network-roots)
    let parsedRoots = NetworkVolumes.parseRoots("{\"/mnt/nas\": \"nas|data\", \"/mnt/b\": \"\"}")
    expect(parsedRoots?.roots == ["/mnt/b", "/mnt/nas"] && parsedRoots?.sources == ["/mnt/nas": "nas|data"]
           && NetworkVolumes.parseRoots("[1]") == nil && NetworkVolumes.parseRoots("{\"/x\": 3}") == nil && NetworkVolumes.parseRoots("nie json") == nil,
           "--network-roots: JSON s koreňmi a identitami")
    #if !os(Windows)
    // Jadro s --network-roots samo odmietne prenos na odpojený disk (pred rsyncom nič nevznikne)
    do {
        let target = base + "/ciel-jadro"
        let child = Process()
        child.executableURL = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0])
        child.arguments = ["--headless", "copy", target, base + "/zdroj", "--json", "--no-verify",
                           "--network-roots", "{\"\(base)\": \"nas|data\"}"]
        let pipe = Pipe()
        child.standardOutput = pipe
        child.standardError = FileHandle.nullDevice
        try? child.run()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        child.waitUntilExit()
        expect(child.terminationStatus == 1 && output.contains("\"state\":\"failed\"") && !fm.fileExists(atPath: target),
               "jadro s --network-roots odmietne prenos na odpojený disk pred rsyncom")
    }
    // Automount: viditeľný je autofs → jeden stat koreňa a nové prečítanie tabuľky
    let auto = NetworkVolumes.Mount(point: base, type: "autofs", network: false, source: "map")
    var touched: [String] = []
    expect(NetworkVolumes.rootProblem(served, mounts: [auto], reread: { [nas] }, trigger: { touched.append($0) }) == nil && touched == [base],
           "automount: po stat koreňa je disk pripojený")
    touched = []
    expect(NetworkVolumes.rootProblem(served, mounts: [auto], reread: { [auto] }, trigger: { touched.append($0) }) == .missing(base) && touched == [base],
           "automount: ani po stat koreňa nie je pripojený = chýba")
    expect(NetworkVolumes.rootProblem(served, mounts: [auto], reread: { [NetworkVolumes.Mount(point: base, type: "smbfs", network: true, source: "//ine/Data")] },
                                      trigger: { _ in }) == .otherServer(base), "automount: po stat koreňa je tam iný server")
    touched = []
    _ = NetworkVolumes.rootProblem(served, mounts: [nas], reread: { [nas] }, trigger: { touched.append($0) })
    expect(touched.isEmpty, "bežný disk sa na automount nevolá")
    // gvfs: rozhoduje výpis priečinka gvfs (názov musí byť v ňom), nie prístup na zdieľanie
    let gvfsDir = base + "/gvfs"
    let gvfsName = "smb-share:server=nas,share=data"
    try? fm.createDirectory(atPath: gvfsDir + "/" + gvfsName, withIntermediateDirectories: true)
    let gvfsMount = NetworkVolumes.Mount(point: gvfsDir, type: "fuse.gvfsd-fuse", network: true, source: "gvfsd-fuse")
    var viaGvfs = JobOptions(sources: [gvfsDir + "/" + gvfsName + "/x"], destination: "/tmp/x")
    viaGvfs.networkRoots = [gvfsDir + "/" + gvfsName]
    viaGvfs.networkSources = [gvfsDir + "/" + gvfsName: "nas|data"]
    expect(NetworkVolumes.rootProblem(viaGvfs, mounts: [gvfsMount]) == nil, "gvfs: zdieľanie v pripojenom gvfs prenos pustí")
    viaGvfs.networkSources = [gvfsDir + "/" + gvfsName: "ine|data"]
    expect(NetworkVolumes.rootProblem(viaGvfs, mounts: [gvfsMount]) == .otherServer(gvfsDir + "/" + gvfsName), "gvfs: iný server podľa názvu priečinka")
    viaGvfs.networkRoots = [gvfsDir + "/smb-share:server=nas,share=zmizlo"]
    viaGvfs.networkSources = nil
    expect(NetworkVolumes.rootProblem(viaGvfs, mounts: [gvfsMount]) == .missing(gvfsDir + "/smb-share:server=nas,share=zmizlo"),
           "gvfs: zdieľanie, ktoré nie je vo výpise, chýba (bez pokusu o jeho pripojenie)")
    // Kontrola „leží pod koreňom“ nesmie siahať na sieť: reťazec rozhodne bez rozbaľovania odkazov
    do {
        var resolvedCalls: [String] = []
        NetworkVolumes.resolveHook = { resolvedCalls.append($0) }
        defer { NetworkVolumes.resolveHook = nil }
        let hit = NetworkVolumes.Mount(point: "/Volumes/siet-a", type: "smbfs", network: true, source: "//nas/A")
        let other = NetworkVolumes.Mount(point: "/Volumes/siet-b", type: "smbfs", network: true, source: "//nas/B")
        expect(NetworkVolumes.isUsed("/Volumes/siet-a", by: ["/Volumes/siet-a/x/y"], mounts: [hit, other]) && resolvedCalls.isEmpty,
               "isUsed: cesta pod koreňom sa rozhodne bez rozbaľovania odkazov")
        expect(!NetworkVolumes.isUsed("/Volumes/siet-a", by: ["/Volumes/siet-b/x"], mounts: [hit, other]) && resolvedCalls.isEmpty,
               "isUsed: cesta na inom sieťovom disku sa nerozbaľuje")
        let auto2 = NetworkVolumes.Mount(point: "/Volumes/auto-c", type: "autofs", network: false, source: "map")
        expect(!NetworkVolumes.isUsed("/Volumes/siet-a", by: ["/Volumes/auto-c/x"], mounts: [hit, auto2]) && resolvedCalls.isEmpty,
               "isUsed: cesta na autofs sa nerozbaľuje (stat by disk pripojil)")
        expect(!NetworkVolumes.isUsed("/Volumes/siet-a", by: [base + "/zdroj"], mounts: [hit]) && resolvedCalls.count == 1 && resolvedCalls[0].hasSuffix("/zdroj"),
               "isUsed: lokálna cesta sa rozbalí len raz a koreň, ktorý je prípojný bod, sa nerozbaľuje")
        resolvedCalls = []
        var gone = JobOptions(sources: ["/Volumes/siet-a/x"], destination: base + "/ciel")
        gone.networkRoots = ["/Volumes/siet-a"]
        expect(NetworkVolumes.roots(for: gone, mounts: [hit]) == ["/Volumes/siet-a"] && !resolvedCalls.contains("/Volumes/siet-a"),
               "roots: koreň na sieťovom disku sa nerozbaľuje")
    }
    // Automount: pokus najviac raz za 60 s, nový stat nezačne, kým predchádzajúci visí
    do {
        NetworkVolumes.resetAutomountCache()
        var clock = Date(timeIntervalSince1970: 1_000_000)
        var statCalls = 0
        var stuck = false
        let release = DispatchSemaphore(value: 0)
        NetworkVolumes.automountClock = { clock }
        NetworkVolumes.automountTouch = { _ in
            statCalls += 1
            if stuck { release.wait() }
        }
        defer {
            NetworkVolumes.automountClock = { Date() }
            NetworkVolumes.automountTouch = { root in var info = stat(); _ = stat(root, &info) }
            NetworkVolumes.resetAutomountCache()
        }
        expect(NetworkVolumes.triggerAutomount("/mnt/a") && statCalls == 1, "automount: prvý pokus spustí stat")
        clock = clock.addingTimeInterval(30)
        expect(!NetworkVolumes.triggerAutomount("/mnt/a") && statCalls == 1, "automount: druhý pokus do 60 s sa neopakuje")
        clock = clock.addingTimeInterval(40)
        expect(NetworkVolumes.triggerAutomount("/mnt/a") && statCalls == 2, "automount: po 60 s sa skúsi znova")
        expect(NetworkVolumes.triggerAutomount("/mnt/b") && statCalls == 3, "automount: iný koreň má vlastný pokus")
        stuck = true
        clock = clock.addingTimeInterval(100)
        let began = Date()
        expect(NetworkVolumes.triggerAutomount("/mnt/c") && Date().timeIntervalSince(began) < 5, "automount: zaseknutý stat zdrží najviac pár sekúnd")
        clock = clock.addingTimeInterval(500)
        expect(!NetworkVolumes.triggerAutomount("/mnt/c") && statCalls == 4, "automount: kým stat visí, nový sa nezačne")
        release.signal()
        // Po spustení automountu sa zapamätá server (tabuľka sa prečíta znova)
        let autoRoot = base + "/auto-ulozenie"
        let autoBefore = NetworkVolumes.Mount(point: autoRoot, type: "autofs", network: false, source: "map")
        let autoAfter = NetworkVolumes.Mount(point: autoRoot, type: "cifs", network: true, source: "//nas/data")
        var rememberJob = JobOptions(sources: [autoRoot + "/x"], destination: base + "/ciel")
        rememberJob.networkRoots = [autoRoot]
        var triggered: [String] = []
        NetworkVolumes.remember(in: &rememberJob, mounts: [autoBefore], reread: { [autoAfter] }, trigger: { triggered.append($0) })
        expect(triggered == [autoRoot] && rememberJob.networkSources?[autoRoot] == "nas|data",
               "automount: po stat koreňa sa zapamätá server (tabuľka sa prečíta znova)")
    }
    // /proc/self/mounts: riadok s neplatným UTF-8 nezahodí celú tabuľku
    do {
        var table = Data("//nas/Data /mnt/nas cifs rw 0 0\n".utf8)
        table.append(Data("/dev/sdb /mnt/zl".utf8)); table.append(0xFF); table.append(Data("a ext4 rw 0 0\n".utf8))
        table.append(Data("//nas/Moje\\040foto /mnt/moje\\040foto cifs rw 0 0\n".utf8))
        let parsed = NetworkVolumes.parseMounts(table)
        expect(parsed.count == 3 && parsed[0].point == "/mnt/nas" && parsed[0].network && parsed[2].point == "/mnt/moje foto" && parsed[2].network
               && !parsed[1].network, "tabuľka diskov: neplatný bajt v jednom riadku nezahodí ostatné")
    }
    // „Používa disk panel?“: odkazy a (na Macu) veľkosť písmen
    try? fm.createDirectory(atPath: base + "/disk/pod", withIntermediateDirectories: true)
    try? fm.createSymbolicLink(atPath: base + "/preskok", withDestinationPath: base + "/disk")
    expect(NetworkVolumes.isUsed(base + "/disk", by: [base + "/preskok/pod"]),
           "panel cez odkaz na disk ho používa")
    #endif
    if NetworkVolumes.caseInsensitive {
        expect(NetworkVolumes.isUsed("/Volumes/share", by: ["/volumes/SHARE/a"]), "veľkosť písmen: panel na disku ho používa")
    }
    // Pripojenie bez zdieľania po 120 s nezaberie nič (ani bez adresy od systému)
    var fresh = NetworkMountBook()
    fresh.connecting(URL(string: "smb://nas.local")!, mounted: [], at: t0)
    expect(!fresh.didMount(point: "/Volumes/Iny", remount: nil, network: true, signature: nil, source: "//nas.local/Iny",
                           current: ["/Volumes/Iny"], at: t0.addingTimeInterval(130)) && fresh.pending.isEmpty,
           "pripojenie bez zdieľania po 120 s zanikne")
    book.adopt(remountURLs: ["/Volumes/Data": URL(string: "smb://iny-server/Data")!])
    expect(book.reconnectList(mounted: ["/Volumes/Data"]).count == 1 && book.owned(mounted: ["/Volumes/Data"]).isEmpty,
           "pri štarte: rovnaký názov z iného servera appke nepatrí")
    book.forget(url: "smb://jan@nas.local/Data/sub")
    expect(book.records.isEmpty, "vysunutý používateľom sa neponúka")
    let saved = try? JSONDecoder().decode(NetworkMountBook.self, from: JSONEncoder().encode(book))
    expect(saved?.pending.isEmpty == true, "čakajúce pripojenia sa neukladajú")
    exit(failed == 0 ? 0 : 1)
}

#if canImport(AppKit)
// Fronta: opakovaná kontrola cieľa, keď je čakajúci prenos na rade: --queue-selftest
if (modeFlag("--queue-selftest") != nil) {
    _ = NSApplication.shared
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent("rsc-queue-\(Platform.pid)").path
    func spin(_ seconds: Double = 30, _ condition: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !condition() && Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
    }
    func real(_ options: JobOptions, _ done: @escaping (OverwriteRecheck.Snapshot?) -> Void) {
        OverwriteCheck.run(options) { result in
            guard let result else { return done(nil) }
            OverwriteCheck.details(result, options: options) {
                done(OverwriteRecheck.Snapshot(result: result, target: $0, source: $1).stamped(options.destination))
            }
        }
    }
    /// Jeden pokus: vlastné priečinky a appka; `R` = bežiaci prenos, za ktorý sa iné zaradia do fronty.
    final class Round {
        let dir: String
        let app = AppDelegate()
        var checks = 0
        var asked: [[String]] = []
        var answers: [[String]] = []
        var failures: [String] = []
        var holdCheck = false, holdAnswer = false
        var heldCheck: (() -> Void)?
        var heldAnswer: (([String]?) -> Void)?
        init(_ dir: String) { self.dir = dir }
        func text(_ path: String) -> String { (try? String(contentsOfFile: dir + path, encoding: .utf8)) ?? "-" }
        func options(_ source: String, _ destination: String) -> JobOptions {
            JobOptions(sources: [dir + source], destination: dir + destination, contentsOnly: true)
        }
    }
    var rounds = 0
    func round() -> Round {
        rounds += 1
        let r = Round(base + "/\(rounds)")
        for folder in ["/src", "/src2", "/other", "/dst", "/dst2", "/dst3"] {
            try? fm.createDirectory(atPath: r.dir + folder, withIntermediateDirectories: true)
        }
        func put(_ path: String, _ text: String) { fm.createFile(atPath: r.dir + path, contents: Data(text.utf8)) }
        put("/src/a.txt", "zdroj a"); put("/src/b.txt", "zdroj b"); put("/dst/a.txt", "staré a, iné")
        put("/src2/a.txt", "druhý zdroj a, dlhší"); put("/other/b.txt", "z bežiaceho prenosu")
        r.app.queueRecheck = { [unowned r] options, done in
            r.checks += 1
            if r.holdCheck { r.heldCheck = { real(options, done) } } else { real(options, done) }
        }
        r.app.queueAsk = { [unowned r] fresh, answer in
            r.asked.append(fresh.result.conflicts.map { $0.path }.sorted())
            if r.holdAnswer { r.heldAnswer = answer } else { answer(r.answers.isEmpty ? [] : r.answers.removeFirst()) }
        }
        r.app.queueFailure = { [unowned r] _, message in r.failures.append(message) }
        return r
    }
    /// Kontrola pred zaradením, tak ako po potvrdení v okne.
    func context(_ options: JobOptions, skipped: [String] = []) -> AppDelegate.QueuedCheck {
        let since = Date()
        var snapshot: OverwriteRecheck.Snapshot?
        real(options) { snapshot = $0 }
        spin { snapshot != nil }
        return .init(since: since, shown: snapshot?.shown ?? [:], skipped: skipped)
    }
    func done(_ job: RsyncJob?) -> Bool { job.map { !$0.state.isActive } ?? false }

    // Nič sa nestretá: žiadna kontrola navyše.
    var r = round()
    var c = context(r.options("/src", "/dst"))
    var running = r.app.start(r.options("/other", "/dst2"), choice: .now)
    var q = r.app.start(r.options("/src", "/dst"), choice: .queue, check: c)!
    check(q.state == .queued && q.launches == 0, "fronta: prenos čaká za bežiacim")
    spin { done(q) }
    check(r.checks == 0 && r.asked.isEmpty && q.state == .succeeded && q.launches == 1 && r.text("/dst/a.txt") == "zdroj a",
          "fronta: bez zápisu do cieľa sa nekontroluje znova \(r.checks) \(q.statusText)")

    // Do cieľa medzitým zapísal bežiaci prenos: opýta sa len na nový konflikt, preskočený súbor ostane.
    r = round()
    c = context(r.options("/src", "/dst"))
    running = r.app.start(r.options("/other", "/dst"), choice: .now)
    r.answers = [["b.txt"]]
    q = r.app.start(r.options("/src", "/dst"), choice: .queue, check: c)!
    spin { done(q) }
    check(r.asked == [["b.txt"]] && q.state == .succeeded && q.launches == 1 && r.text("/dst/b.txt") == "z bežiaceho prenosu"
            && r.text("/dst/a.txt") == "zdroj a", "fronta: opýta sa na nový konflikt a preskočí ho \(r.asked) \(q.statusText)")

    // Preskočené pred zaradením sa uplatní aj pri spustení z fronty.
    r = round()
    c = context(r.options("/src", "/dst"), skipped: ["a.txt"])
    running = r.app.start(r.options("/other", "/dst2"), choice: .now)
    q = r.app.start(r.options("/src", "/dst"), choice: .queue, check: c)!
    check(q.options.skipListPath == nil, "fronta: zoznam preskočených vzniká až pri spustení")
    spin { done(q) }
    check(q.state == .succeeded && r.text("/dst/a.txt") == "staré a, iné" && r.text("/dst/b.txt") == "zdroj b",
          "fronta: preskočený súbor z prvej otázky ostane")

    // Zrušenie počas čakania na kontrolu; ďalší z fronty ide až potom.
    r = round()
    c = context(r.options("/src", "/dst"))
    var c2 = context(r.options("/src", "/dst3"))
    running = r.app.start(r.options("/other", "/dst"), choice: .now)
    r.holdCheck = true
    q = r.app.start(r.options("/src", "/dst"), choice: .queue, check: c)!
    var second = r.app.start(r.options("/src", "/dst3"), choice: .queue, check: c2)!
    spin { r.heldCheck != nil }
    spin(0.3) { false }
    check(q.state == .queued && q.awaitingAnswer && q.statusText == L("Čaká na vašu odpoveď") && second.state == .queued,
          "fronta: počas čakania na odpoveď stojí \(q.statusText) \(second.statusText)")
    q.cancel()
    spin { done(second) }
    r.heldCheck?()
    spin(1) { false }
    check(q.state == .cancelled && q.launches == 0 && r.asked.isEmpty && second.state == .succeeded && second.launches == 1
            && r.text("/dst/b.txt") == "z bežiaceho prenosu",
          "fronta: zrušený počas čakania sa nespustí a fronta ide ďalej \(q.statusText) \(second.statusText)")

    // Kontrola zlyhá: nič sa neprepíše, fronta ide ďalej.
    r = round()
    c = context(r.options("/src", "/dst"))
    c2 = context(r.options("/src", "/dst3"))
    running = r.app.start(r.options("/other", "/dst"), choice: .now)
    r.app.queueRecheck = { _, finished in r.checks += 1; finished(nil) }
    q = r.app.start(r.options("/src", "/dst"), choice: .queue, check: c)!
    second = r.app.start(r.options("/src", "/dst3"), choice: .queue, check: c2)!
    spin { done(q) && done(second) }
    var message = ""
    if case .failed(let text) = q.state { message = text }
    check(!message.isEmpty && r.failures == [message] && q.launches == 0 && r.text("/dst/b.txt") == "z bežiaceho prenosu"
            && r.text("/dst/a.txt") == "staré a, iné" && second.state == .succeeded,
          "fronta: zlyhaná kontrola prenos nespustí \(q.statusText) \(second.statusText)")

    // Ukončenie appky počas otázky: čakajúci sa ráta ako vo fronte a po zrušení sa už nespustí.
    r = round()
    c = context(r.options("/src", "/dst"))
    running = r.app.start(r.options("/other", "/dst"), choice: .now)
    r.holdAnswer = true
    q = r.app.start(r.options("/src", "/dst"), choice: .queue, check: c)!
    second = r.app.start(r.options("/src", "/dst3"), choice: .queue)!
    spin { r.heldAnswer != nil }
    check(q.state == .queued && q.state.isActive && r.app.jobs.filter { $0.state.isActive }.count == 2,
          "fronta: čakajúci na odpoveď sa pri ukončení ráta ako vo fronte")
    r.app.jobs.filter { $0.state.isActive }.forEach { $0.cancel() }
    r.heldAnswer?([])
    spin(1) { false }
    check(q.launches == 0 && second.launches == 0 && q.state == .cancelled && r.text("/dst/a.txt") == "staré a, iné",
          "fronta: po ukončení sa nič nespustí")

    // Zrušenie v otázke zruší len tento prenos.
    r = round()
    c = context(r.options("/src", "/dst"))
    running = r.app.start(r.options("/other", "/dst"), choice: .now)
    r.holdAnswer = true
    q = r.app.start(r.options("/src", "/dst"), choice: .queue, check: c)!
    spin { r.heldAnswer != nil }
    r.heldAnswer?(nil)
    check(q.state == .cancelled && q.launches == 0, "fronta: Zrušiť v otázke prenos nespustí")

    // Naplánovaný prenos (bez kontroly a bez človeka) sa z fronty spustí ako doteraz.
    r = round()
    running = r.app.start(r.options("/other", "/dst"), choice: .now)
    q = r.app.start(r.options("/src", "/dst"), choice: .queue)!
    spin { done(q) }
    check(r.checks == 0 && r.asked.isEmpty && q.state == .succeeded && q.launches == 1, "fronta: naplánovaný prenos bez otázok")

    // Dva čakajúce za sebou do toho istého cieľa: druhý sa pýta aj na to, čo zmenil prvý.
    r = round()
    c = context(r.options("/src", "/dst"))
    c2 = context(r.options("/src2", "/dst"))
    running = r.app.start(r.options("/other", "/dst"), choice: .now)
    r.answers = [[], ["a.txt"]]
    q = r.app.start(r.options("/src", "/dst"), choice: .queue, check: c)!
    second = r.app.start(r.options("/src2", "/dst"), choice: .queue, check: c2)!
    spin { done(second) }
    check(r.asked == [["b.txt"], ["a.txt"]] && q.launches == 1 && second.launches == 1 && second.state == .succeeded
            && r.text("/dst/a.txt") == "zdroj a", "fronta: dva za sebou \(r.asked) \(second.statusText)")

    /// Prenos, ktorý beží, kým ho test nezruší alebo nepustí naplno (3 MB rýchlosťou 0,1 MB/s).
    func slow(_ r: Round, _ name: String, to destination: String) -> JobOptions {
        try? fm.createDirectory(atPath: r.dir + "/pomaly", withIntermediateDirectories: true)
        fm.createFile(atPath: r.dir + "/pomaly/" + name, contents: Data(repeating: 65, count: 3 << 20))
        return JobOptions(sources: [r.dir + "/pomaly/" + name], destination: r.dir + destination, verifyAfter: false, bwlimitMB: 0.1)
    }

    // „Spustiť hneď“: popri prenose na to isté miesto nejde; keď ten skončí, kontrolu neobíde (hoci iný prenos ešte beží).
    r = round()
    c = context(r.options("/src", "/dst"))
    let other = r.app.start(slow(r, "x.bin", to: "/dst2"), choice: .now)!
    running = r.app.start(r.options("/other", "/dst"), choice: .now)
    r.holdAnswer = true
    q = r.app.start(r.options("/src", "/dst"), choice: .queue, check: c)!
    r.app.startQueuedNow(q)
    check(q.state == .queued && q.launches == 0 && !q.awaitingAnswer, "fronta: Spustiť hneď nejde popri prenose na to isté miesto")
    spin { done(running) }
    r.app.startQueuedNow(q)
    spin { r.heldAnswer != nil }
    check(other.state == .running && q.launches == 0 && r.asked == [["b.txt"]], "fronta: Spustiť hneď sa najprv opýta \(r.asked)")
    r.heldAnswer?([])
    spin { done(q) }
    check(q.launches == 1 && q.state == .succeeded && other.state == .running, "fronta: po odpovedi sa spustí raz \(r.asked) \(q.statusText)")
    other.cancel()
    spin { done(other) }

    // Dva prenosy „hneď“ s tým istým súborom, ktorý v cieli pri kontrole ešte nebol: druhý počká a opýta sa naň.
    r = round()
    fm.createFile(atPath: r.dir + "/src2/b.bin", contents: Data("druhý".utf8))
    var twice = JobOptions(sources: [r.dir + "/src2/b.bin"], destination: r.dir + "/dst3")
    c = context(twice)
    var first = r.app.start(slow(r, "b.bin", to: "/dst3"), choice: .now)!
    r.answers = [["b.bin"]]
    q = r.app.start(twice, choice: .now, check: c)!
    check(first.state == .running && q.state == .queued && q.launches == 0, "to isté miesto: druhý prenos nejde naraz ani pri Spustiť hneď")
    first.setSpeedLimit(0)
    spin { done(q) }
    let size = (try? fm.attributesOfItem(atPath: r.dir + "/dst3/b.bin"))?[.size] as? Int
    check(first.state == .succeeded && r.asked == [["b.bin"]] && size == 3 << 20,
          "to isté miesto: na súbor z prvého prenosu sa opýta a preskočený ostane \(r.asked) \(size ?? -1) \(first.statusText)")

    // Iný súbor do toho istého priečinka ide naraz.
    r = round()
    first = r.app.start(slow(r, "b.bin", to: "/dst3"), choice: .now)!
    twice = JobOptions(sources: [r.dir + "/src/a.txt"], destination: r.dir + "/dst3")
    q = r.app.start(twice, choice: .now, check: context(twice))!
    spin { done(q) }
    check(q.state == .succeeded && first.state == .running, "to isté miesto: iný súbor do toho istého priečinka ide naraz")
    first.cancel()
    spin { done(first) }

    // Kým sa čakajúci prenos pýtal, rozbehol sa na to isté miesto iný: ostane vo fronte a odpovede si pamätá.
    r = round()
    c = context(r.options("/src", "/dst"))
    running = r.app.start(r.options("/other", "/dst"), choice: .now)
    r.holdAnswer = true
    q = r.app.start(r.options("/src", "/dst"), choice: .queue, check: c)!
    spin { r.heldAnswer != nil }
    first = r.app.start(slow(r, "b.bin", to: "/dst"), choice: .now)!
    r.holdAnswer = false
    r.heldAnswer?(["b.txt"])
    spin(3) { q.launches > 0 }
    check(q.state == .queued && q.launches == 0 && !q.awaitingAnswer && first.state == .running,
          "to isté miesto: po odpovedi počká na prenos, ktorý sa medzitým rozbehol \(q.statusText)")
    first.cancel()
    spin { done(q) }
    check(q.launches == 1 && r.asked == [["b.txt"]] && r.text("/dst/b.txt") == "z bežiaceho prenosu" && r.text("/dst/a.txt") == "zdroj a",
          "to isté miesto: potom sa spustí s pôvodnými odpoveďami \(r.asked) \(q.statusText)")

    // Pravidlo samo.
    func o(_ sources: [String], _ destination: String, _ change: (inout JobOptions) -> Void = { _ in }) -> JobOptions {
        var options = JobOptions(sources: sources, destination: destination)
        change(&options)
        return options
    }
    let one = o(["/x/a", "/x/b"], "/t/c")
    let rules: [(JobOptions, JobOptions, Bool, String)] = [
        (one, o(["/y/B/"], "/t/c/"), true, "rovnaký názov, iná veľkosť písmen, lomka na konci"),
        (one, o(["/y/d"], "/t/c"), false, "iný názov"),
        (one, o(["/y/d"], "/t/c/a"), true, "cieľ vnútri prenášaného priečinka"),
        (one, o(["/y/d"], "/t/c/e"), false, "cieľ v inom podpriečinku"),
        (one, o(["/y/c"], "/t"), true, "prenášaný priečinok obsahuje cieľ"),
        (one, o(["/y/d"], "/t/c") { $0.contentsOnly = true }, true, "obsah priečinka = celý cieľ"),
        (one, o(["/y/d"], "/t/c") { $0.filesFromPath = "/z" }, true, "zoznam súborov = celý cieľ"),
        (one, o(["/y/d"], "/t/c") { $0.extraArgs = "-vR" }, true, "-R = celý cieľ"),
        (one, o(["/y/b"], "/t/c") { $0.mode = .verify }, false, "overenie nezapisuje"),
        (one, o(["/y/b"], "/t/c") { $0.dryRun = true }, false, "nanečisto nezapisuje"),
        (o(["/x/\u{e1}"], "/t"), o(["/y/a\u{301}"], "/t"), true, "diakritika v inom tvare"),
        (o(["/x/a"], "me@srv:/d"), o(["/y/a"], "SRV:/d/"), true, "ten istý server"),
        (o(["/x/a"], "srv:/d"), o(["/y/a"], "/d"), false, "server a tento počítač"),
        (o(["/x/a"], "srv:/d"), o(["/y/b"], "srv:d"), true, "relatívna cesta na serveri: radšej počká"),
        (o(["srv::mod"], "/t"), o(["/y/b"], "/t"), true, "celý modul démona"),
    ]
    for (a, b, expected, what) in rules {
        check(DestinationWrites.collide(a, b) == expected && DestinationWrites.collide(b, a) == expected, "to isté miesto: \(what)")
    }
    // Cieľ, ktorý ešte neexistuje, za odkazom; a disk, ktorý neodpovedá, okno nezastaví.
    r = round()
    try? fm.createSymbolicLink(atPath: r.dir + "/odkaz", withDestinationPath: r.dir + "/dst")
    check(DestinationWrites.collide(o(["/y/novy"], r.dir + "/dst"), o(["/y/d"], r.dir + "/odkaz/novy/hlbsie")),
          "to isté miesto: nový priečinok za odkazom")
    // /private/tmp by URL podľa disku skrátila na /tmp: záložná cesta sa teda disku nepýta.
    check(RealPlace.text("/private/tmp/./a/../") == "/private/tmp" && RealPlace.text("~/x") == NSHomeDirectory() + "/x",
          "to isté miesto: záložná cesta je len z textu (\(RealPlace.text("/private/tmp/./a/../")))")
    let resolve = RealPlace.resolve
    let answer = DispatchSemaphore(value: 0)
    RealPlace.resolve = { if $0.hasPrefix("/nemy") { answer.wait() }; return resolve($0) }
    let asked = Date()
    for _ in 0..<20 { _ = DestinationWrites.collide(one, o(["/y/a"], "/nemy/disk")) }
    let took = Date().timeIntervalSince(asked)
    check(took < 1.5 && DestinationWrites.collide(o(["/y/a"], "/nemy/disk"), o(["/y/a"], "/nemy/disk")),
          "to isté miesto: disk, ktorý neodpovedá, zdrží okno najviac raz (\(took) s)")
    answer.signal()
    RealPlace.resolve = resolve
    let many = o((0..<20_000).map { "/x/f\($0)" }, "/t"), more = o((0..<20_000).map { "/y/g\($0)" }, "/t")
    let began = Date()
    check(!DestinationWrites.collide(many, more) && Date().timeIntervalSince(began) < 3, "to isté miesto: 20 000 položiek rýchlo")

    try? fm.removeItem(atPath: base)
    exit(failed == 0 ? 0 : 1)
}

// Virtuálny panel (výsledky hľadania ako zoznam v paneli): --pane-selftest
if (modeFlag("--pane-selftest") != nil) {
    _ = NSApplication.shared
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-pane-\(Platform.pid)").path
    try? FileManager.default.createDirectory(atPath: base + "/a/b", withIntermediateDirectories: true)
    for file in ["/x.txt", "/a/y.txt", "/a/b/z.txt"] { FileManager.default.createFile(atPath: base + file, contents: Data("1".utf8)) }
    let pane = FilePane(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    pane.navigate(to: base)
    pane.showVirtual(title: "test", folder: base, paths: [base + "/a/y.txt", base + "/a/b/z.txt", base + "/chyba.txt"])
    check(pane.isVirtual && pane.path == base, "virtuálny panel: priečinok hľadania")
    check(pane.allNames.sorted() == ["a/b/z.txt", "a/y.txt"], "virtuálny panel: položky s cestou, chýbajúca vynechaná \(pane.allNames)")
    try? FileManager.default.removeItem(atPath: base + "/a/y.txt")
    pane.reloadIfLocal()
    check(pane.allNames == ["a/b/z.txt"], "virtuálny panel: zmazaná položka po obnovení zmizne")
    try? FileManager.default.moveItem(atPath: base + "/a/b/z.txt", toPath: base + "/a/b/w.txt")
    pane.virtualRenamed(from: base + "/a/b/z.txt", to: base + "/a/b/w.txt")
    check(pane.allNames == ["a/b/w.txt"], "virtuálny panel: premenovaná položka pod novým menom")
    check(CommanderWindowController.sameNames(["/p/x.txt", "/q/X.txt"]) == "X.txt" && CommanderWindowController.sameNames(["/p/x", "/q/y"]) == nil,
          "virtuálny panel: rovnaké názvy z rôznych priečinkov")
    pane.goUp()
    check(!pane.isVirtual && pane.path == base && pane.allNames.sorted() == ["a", "x.txt"], "virtuálny panel: ⌫ späť do priečinka")
    // Správa v pätičke prežije obnovenie panela; po odpojení sú vymenované všetky zväzky.
    pane.flashFooter("správa", seconds: 0.4)
    pane.reload()
    check(pane.footerText == "správa", "pätička: obnovenie správu neprepíše (\(pane.footerText))")
    RunLoop.main.run(until: Date().addingTimeInterval(0.8))
    check(pane.footerText != "správa" && !pane.footerText.isEmpty, "pätička: po čase sa vráti súhrn (\(pane.footerText))")
    let stage = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless], backing: .buffered, defer: false)
    stage.isReleasedWhenClosed = false
    stage.contentView?.addSubview(pane)
    pane.layoutSubtreeIfNeeded()
    pane.showEjected(["USB", "DATA"])
    pane.reload()
    check(pane.footerText == "✓ " + L("Úspešne odpojené: \("USB, DATA")") && pane.bannerText == pane.footerText,
          "odpojený disk: pás aj pätička menujú všetky zväzky (\(pane.footerText))")
    pane.layoutSubtreeIfNeeded()
    if let strip = pane.subviews.first(where: { $0 is PaneBanner }) {
        let label = strip.subviews.first?.frame ?? .zero
        check(label.width > 150 && label.height > 12 && strip.frame.width < 350 && strip.frame.height < 60 && pane.bounds.contains(strip.frame), "odpojený disk: pás má rozumný rozmer (\(strip.frame))")
        if let file = ProcessInfo.processInfo.environment["RSC_TEST_PANE_PICTURE"], let image = pane.bitmapImageRepForCachingDisplay(in: pane.bounds) {
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            pane.cacheDisplay(in: pane.bounds, to: image)
            try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
        }
    } else {
        check(false, "odpojený disk: pás je v paneli")
    }
    pane.showEjected((1...6).map { "Zálohovací disk číslo \($0)" })
    pane.layoutSubtreeIfNeeded()
    if let strip = pane.subviews.first(where: { $0 is PaneBanner }) {
        check(strip.frame.height > 60 && pane.bounds.contains(strip.frame), "odpojený disk: veľa zväzkov sa zalomí a zmestí (\(strip.frame))")
    }
    pane.removeFromSuperview()
    slowDiskSelftest(base: base, check)
    try? FileManager.default.removeItem(atPath: base)
    // Fronta štartov počas kontroly voľného miesta: poradie, žiadny sa nestratí, rovnaký štart sa ignoruje
    do {
        var o1 = JobOptions(); o1.sources = ["/a"]; o1.destination = "srv:/x"
        var o2 = o1; o2.sources = ["/b"]
        var o3 = o1; o3.verifyAfter = !o1.verifyAfter
        var q = StartQueue<JobOptions>()
        check(q.submit(o1) == .runNow && q.isBusy, "fronta štartov: prvý štart sa kontroluje hneď")
        check(q.submit(o1) == .duplicate, "fronta štartov: rovnaký štart počas kontroly (dvojitý F5) sa ignoruje")
        check(q.submit(o2) == .queued && q.submit(o3) == .queued, "fronta štartov: iné štarty čakajú")
        check(q.submit(o2) == .duplicate && q.pending == [o2, o3], "fronta štartov: rovnaký štart vo fronte sa ignoruje, poradie ostáva")
        check(q.finish() == o2 && q.current == o2, "fronta štartov: po prvej kontrole je na rade druhý v poradí")
        check(q.finish() == o3, "fronta štartov: potom tretí")
        check(q.finish() == nil && !q.isBusy && q.pending.isEmpty, "fronta štartov: po poslednom je fronta prázdna")
        check(q.submit(o1) == .runNow, "fronta štartov: po skončení sa rovnaký štart dá spustiť znova")
    }
    volumeMenuSelftest(check)
    fileWorkSelftest(check)
    dataLossSelftest(check)
    // Zoradenie a filter: označenie ostáva na tých istých súboroch (aj s riadkom „..“ navrchu).
    do {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-sort-\(Platform.pid)").path
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for (i, name) in ["a.txt", "b.txt", "c.txt", "d.txt"].enumerated() {
            FileManager.default.createFile(atPath: dir + "/" + name, contents: Data(repeating: 1, count: [3, 1, 4, 2][i]))
        }
        let sorted = FilePane(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        sorted.navigate(to: dir)
        func row(_ name: String) -> Int {
            (0..<sorted.table.numberOfRows).first { sorted.tableView(sorted.table, typeSelectStringFor: nil, row: $0) == name } ?? -1
        }
        let saved = sorted.table.sortDescriptors
        for chosen in [["b.txt"], ["a.txt", "c.txt"]] {
            sorted.table.selectRowIndexes(IndexSet(chosen.map(row)), byExtendingSelection: false)
            var kept = true
            for key in ["size", "date", "name"] {
                for ascending in [false, true] {
                    sorted.table.sortDescriptors = [NSSortDescriptor(key: key, ascending: ascending)]
                    sorted.tableView(sorted.table, sortDescriptorsDidChange: [])
                    kept = kept && sorted.selectedEntries.map { $0.name }.sorted() == chosen
                }
            }
            check(kept, "zoradenie podľa každého stĺpca oboma smermi: označené ostáva \(chosen)")
        }
        sorted.table.sortDescriptors = saved
        try? FileManager.default.removeItem(atPath: dir)
    }
    // Hlásenia a otázky prenosov: po jednom, v poradí, žiadne sa nestratí a hlavná fronta pri nich beží ďalej.
    do {
        var log: [String] = []
        var mainRan = false, ranInside = false
        DispatchQueue.main.async {
            ModalQueue.run {
                log.append("1 začiatok")
                DispatchQueue.main.async {
                    ModalQueue.run { log.append("2") }
                    ModalQueue.run { log.append("3") }
                    mainRan = true
                }
                // Ako otvorené okno: vnorená slučka udalostí.
                let end = Date().addingTimeInterval(5)
                while !mainRan && Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1))
                ranInside = mainRan
                log.append("1 koniec")
            }
        }
        let end = Date().addingTimeInterval(15)
        while log.count < 4 && Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        check(ranInside, "hlásenia: hlavná fronta počas otvoreného okna beží ďalej")
        check(log == ["1 začiatok", "1 koniec", "2", "3"], "hlásenia: po jednom, v poradí, žiadne sa nestratí \(log)")
    }
    // Zmeškané naplánované prenosy: otázky po jednom, hlavná fronta pri nich beží, kontrola po 15 s nespustí nič bez odpovede.
    do {
        let saved = ScheduledTransfers.all
        defer { ScheduledTransfers.all = saved }
        let source = FileManager.default.temporaryDirectory.path
        let past = Date().addingTimeInterval(-3600)
        func item(_ name: String) -> ScheduledTransfer {
            var made = ScheduledTransfer(name: name, options: JobOptions(sources: [source], destination: source + "/rsc-missed"), schedule: TransferSchedule(kind: .daily, date: past))
            made.nextRun = past
            return made
        }
        let list = [item("prvý"), item("druhý"), item("tretí"), item("štvrtý")]
        ScheduledTransfers.all = list
        let scheduler = TransferScheduler()
        var asked: [String] = [], started = 0, drained = true, startedEarly = false
        scheduler.start = { _ in started += 1; return nil }
        scheduler.askMissed = { item, when in
            asked.append(item.name)
            let before = started
            scheduler.tick()
            startedEarly = startedEarly || started != before || when != past
            var ran = false
            DispatchQueue.main.async { ran = true }
            let end = Date().addingTimeInterval(3)
            while !ran && Date() < end { RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
            drained = drained && ran
            // Kým je otvorená prvá otázka, používateľ štvrtý prenos v okne Prenosy zmaže.
            if item.name == "prvý" { ScheduledTransfers.all.removeAll { $0.name == "štvrtý" } }
            return item.name == "prvý"
        }
        DispatchQueue.main.async { scheduler.begin(); scheduler.tick() }
        let end = Date().addingTimeInterval(10)
        while asked.count < 3 && Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.2))
        let skipped = ScheduledTransfers.all.filter { $0.name == "druhý" || $0.name == "tretí" }.compactMap(\.nextRun)
        check(asked == ["prvý", "druhý", "tretí"], "zmeškané prenosy: otázky po jednom, na zmazaný sa už nepýta \(asked)")
        check(drained, "zmeškané prenosy: hlavná fronta počas otázky beží ďalej")
        check(!startedEarly && started == 1, "zmeškané prenosy: spustí sa len ten, na ktorý používateľ povedal áno (\(started))")
        check(skipped.count == 2 && skipped.allSatisfy { $0 > Date() }, "zmeškané prenosy: preskočené dostanú ďalší termín")
    }
    // Cudzie modálne okno (napr. „Preložiť“) a otázka prenosu nad ním: nič ju nesmie „zodpovedať“ za používateľa.
    do {
        let saved = (ModalState.modalWindow, ModalState.sheetOpen, ModalState.visible, ModalState.stopModal)
        defer { (ModalState.modalWindow, ModalState.sheetOpen, ModalState.visible, ModalState.stopModal) = saved }
        func window() -> NSWindow { NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: [.titled], backing: .buffered, defer: true) }
        let translate = window(), question = window(), gone = window()
        var stack = [translate, question]
        var sheet = false
        var answered: [(NSWindow, NSApplication.ModalResponse)] = []
        ModalState.modalWindow = { stack.last }
        ModalState.sheetOpen = { sheet }
        ModalState.visible = { $0 !== gone }
        ModalState.stopModal = { code in answered.append((stack.removeLast(), code)) }
        func spin(_ seconds: Double = 0.3) {
            let end = Date().addingTimeInterval(seconds)
            while Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        }
        ModalStop.stop(translate, code: .alertFirstButtonReturn)
        ModalStop.stop(gone, code: .alertFirstButtonReturn)
        spin()
        check(answered.isEmpty && stack.count == 2, "cudzia odpoveď na pozadí nezodpovie otázku navrchu")
        stack.removeLast()   // používateľ zodpovedal otázku
        spin()
        check(answered.count == 1 && answered.first?.0 === translate && answered.first?.1 == .alertFirstButtonReturn && stack.isEmpty,
              "po zatvorení otázky sa zavrie presne okno, ktorému odpoveď patrí (\(answered.count))")
        var shown: [Int] = [], notes: [Int] = []
        stack = [translate]
        for n in 1...3 { ModalQueue.run(onWait: { notes.append(n) }) { shown.append(n) } }
        spin()
        check(shown.isEmpty && notes == [1, 2, 3], "nad cudzím modálnym oknom sa otázka neotvorí a každý prenos ohlási, že čaká \(shown) \(notes)")
        stack = []
        sheet = true
        spin()
        check(shown.isEmpty, "ani nad listom, ktorý čaká na odpoveď")
        sheet = false
        spin()
        check(shown == [1, 2, 3] && notes == [1, 2, 3], "po zatvorení sa ukážu v poradí, žiadna sa nestratí \(shown) \(notes)")
    }
    // Kontrola prepísania a druhý prenos, ktorý do toho istého cieľa zapíše, kým je otvorená otázka.
    do {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("rsc-stale-\(Platform.pid)").path
        for sub in ["/src", "/other", "/dst"] { try? fm.createDirectory(atPath: dir + sub, withIntermediateDirectories: true) }
        defer { try? fm.removeItem(atPath: dir) }
        func put(_ path: String, _ text: String) { fm.createFile(atPath: dir + path, contents: Data(text.utf8)) }
        put("/src/a.txt", "zdroj a"); put("/src/b.txt", "zdroj b"); put("/dst/a.txt", "staré a, iné"); put("/other/b.txt", "z druhého prenosu")
        let first = JobOptions(sources: [dir + "/src"], destination: dir + "/dst", contentsOnly: true)
        let second = JobOptions(sources: [dir + "/other"], destination: dir + "/dst", contentsOnly: true)
        func wait(_ condition: () -> Bool) {
            let end = Date().addingTimeInterval(30)
            while !condition() && Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
        }
        func look(_ done: @escaping (OverwriteRecheck.Snapshot?) -> Void) {
            OverwriteCheck.run(first) { result in
                guard let result else { return done(nil) }
                OverwriteCheck.details(result, options: first) {
                    done(OverwriteRecheck.Snapshot(result: result, target: $0, source: $1).stamped(first.destination))
                }
            }
        }
        var writes = DestinationWrites()
        let since = Date()
        var seen: OverwriteRecheck.Snapshot?
        look { seen = $0 }
        wait { seen != nil }
        check(seen?.result.conflicts.map { $0.path } == ["a.txt"], "zostarnutá kontrola: pred druhým prenosom jeden konflikt")
        var asked: [[String]] = [], checks = 0
        var outcome: [[String]?] = []
        func settle(since: Date, answer: [String]?) {
            outcome = []
            OverwriteRecheck.settle(destination: first.destination, since: since, shown: seen?.shown ?? [:], skipped: [],
                                    touched: { writes.touched(first.destination, since: $0, running: []) },
                                    ended: { writes.ended(first.destination, since: $0) },
                                    check: { done in checks += 1; look(done) },
                                    ask: { fresh, reply in asked.append(fresh.result.conflicts.map { $0.path }); reply(answer) },
                                    done: { skipped, _, _ in outcome.append(skipped) })
            wait { !outcome.isEmpty }
        }
        settle(since: since, answer: [])
        check(checks == 0 && asked.isEmpty && outcome == [[]], "zostarnutá kontrola: bez cudzieho zápisu sa nekontroluje znova")
        writes.finished(JobOptions(sources: ["/x"], destination: dir + "/inde"))
        settle(since: since, answer: [])
        check(checks == 0 && outcome == [[]], "zostarnutá kontrola: zápis inde nevadí")
        // Súbor datovaný do budúcnosti, a ten istý s rovnakou veľkosťou zapísaný nanovo.
        try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(1e7)], ofItemAtPath: dir + "/dst/a.txt")
        seen = nil
        look { seen = $0 }
        wait { seen != nil }
        var again: OverwriteRecheck.Snapshot?
        look { again = $0 }
        wait { again != nil }
        check(again!.unshown(seen!.shown, skipped: [], destination: first.destination).result.conflicts.isEmpty,
              "zostarnutá kontrola: nezmenený súbor (aj datovaný do budúcnosti) sa nepýta znova")
        put("/dst/a.txt", "staré a, INÉ")
        again = nil
        look { again = $0 }
        wait { again != nil }
        check(again!.unshown(seen!.shown, skipped: [], destination: first.destination).result.conflicts.map { $0.path } == ["a.txt"],
              "zostarnutá kontrola: prepísaný ukázaný súbor sa pýta znova")
        put("/dst/a.txt", "staré a, iné")
        seen = nil
        look { seen = $0 }
        wait { seen != nil }
        // Druhý prenos naozaj zapíše do cieľa.
        let job = RsyncJob(options: second, tool: .current)
        var finished = false
        job.onFinish = { writes.finished($0.options); finished = true }
        job.start()
        wait { finished }
        settle(since: since, answer: ["b.txt"])
        check(checks >= 1 && asked == [["b.txt"]] && outcome == [["b.txt"]],
              "zostarnutá kontrola: opýta sa len na to, čo pribudlo \(asked) \(outcome)")
        asked = []
        settle(since: since, answer: nil)
        check(outcome == [nil], "zostarnutá kontrola: bez odpovede sa prenos nespustí")
        check(DestinationWrites.overlap(dir + "/dst", dir + "/dst/pod") && DestinationWrites.overlap(dir + "/dst/", dir)
                && !DestinationWrites.overlap(dir + "/dst", dir + "/dst2") && DestinationWrites.overlap("srv:/a/b", "srv:/a")
                && !DestinationWrites.overlap("srv:/a", "iny:/a") && !DestinationWrites.overlap("srv:/a", "/a"),
              "zostarnutá kontrola: rovnaké a vnorené ciele")
        check(DestinationWrites.overlap("srv:/data", "me@srv:/data/x") && !DestinationWrites.overlap("me@srv:/data", "me@iny:/data"),
              "zostarnutá kontrola: server s menom a bez neho je ten istý")
        // Zápis, ktorý začne aj skončí počas opakovanej kontroly, ktorá nič nové nenašla: skontroluje sa ešte raz.
        func snapshot(_ files: [(String, String)]) -> OverwriteRecheck.Snapshot {
            var result = OverwriteCheck.Result()
            result.conflicts = files.map { OverwriteCheck.Conflict(path: $0.0, reason: "r") }
            let infos = files.map { $0.1.isEmpty ? nil : OverwriteCheck.Info(size: Int64($0.1.count), date: nil) }
            return .init(result: result, target: infos, source: infos.map { _ in nil })
        }
        func run(_ destination: String, shown: [String: String], rounds: [OverwriteRecheck.Snapshot], ends: [Bool], running: Bool)
            -> (checks: Int, asked: [[String]], done: Int) {
            var checks = 0, asked: [[String]] = [], finished = 0, clock = 0
            OverwriteRecheck.settle(destination: destination, since: Date(), shown: shown, skipped: [],
                                    touched: { _ in running || (clock < ends.count && ends[clock]) },
                                    ended: { _ in clock < ends.count && ends[clock] },
                                    check: { done in checks += 1; clock += 1; done(rounds[min(checks, rounds.count) - 1]) },
                                    ask: { fresh, reply in asked.append(fresh.result.conflicts.map { $0.path }); reply([]) },
                                    done: { _, _, _ in finished += 1 })
            return (checks, asked, finished)
        }
        let seenA = snapshot([("a", "1")]), withB = snapshot([("a", "1"), ("b", "22")])
        var outcome2 = run("/nikde", shown: seenA.stamped("/nikde").shown, rounds: [seenA, withB], ends: [true, true, false], running: false)
        check(outcome2.checks == 2 && outcome2.asked == [["b"]] && outcome2.done == 1,
              "zostarnutá kontrola: zápis skončený počas kontroly ju zopakuje \(outcome2)")
        outcome2 = run("/nikde", shown: seenA.stamped("/nikde").shown, rounds: [seenA], ends: [], running: true)
        check(outcome2.checks == 1 && outcome2.asked.isEmpty && outcome2.done == 1,
              "zostarnutá kontrola: stále bežiaci prenos nezacyklí \(outcome2)")
        // Server, súbor bez údajov (nad limit alebo zlyhaný stat): po cudzom zápise sa pýta znova, a to raz.
        let unknown = snapshot([("c", "")])
        outcome2 = run("srv:/x", shown: unknown.shown, rounds: [unknown], ends: [true], running: true)
        check(outcome2.asked == [["c"]] && outcome2.done == 1, "zostarnutá kontrola: súbor na serveri bez údajov platí za neukázaný \(outcome2)")
    }
    exit(failed == 0 ? 0 : 1)
}

// Ponuka diskov: mŕtvy disk ju nezastaví a zmiznutý disk sa neotvorí (súčasť --pane-selftest nižšie).
func volumeMenuSelftest(_ check: (Bool, String) -> Void) {
    let list = VolumeList.shared
    let real = (list.list, list.query, list.mounted)
    let gate = DispatchSemaphore(value: 0)
    var queries = 0
    let lock = NSLock()
    list.list = { [URL(fileURLWithPath: "/Volumes/rsc-zdravy"), URL(fileURLWithPath: "/Volumes/rsc-mrtvy")] }
    list.query = { url in
        if url.lastPathComponent == "rsc-mrtvy" {
            lock.withLock { queries += 1 }
            gate.wait()
        }
        return VolumeList.Volume(path: url.path, name: "Meno " + url.lastPathComponent, external: true, icon: nil)
    }
    list.forget()
    var started = Date()
    var names = (list.forMenu() ?? []).map(\.name)
    check(list.forMenu()?.last?.external == false, "ponuka diskov: neodpovedajúci disk nemá ⏏")
    check(Date().timeIntervalSince(started) < 1.5 && names == ["Meno rsc-zdravy", "rsc-mrtvy"], "ponuka diskov: mŕtvy disk ju nezastaví \(names)")
    started = Date()
    _ = list.forMenu()
    check(Date().timeIntervalSince(started) < 1.5 && lock.withLock { queries } == 1, "ponuka diskov: na mŕtvy disk čaká najviac jedna otázka")
    gate.signal()
    let end = Date().addingTimeInterval(5)
    repeat {
        names = (list.forMenu() ?? []).map(\.name)
    } while names.last != "Meno rsc-mrtvy" && Date() < end
    check(names.last == "Meno rsc-mrtvy", "ponuka diskov: neskorá odpoveď sa ukáže pri ďalšom otvorení")
    list.mounted = { ["/"] }
    let pane = FilePane(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    pane.navigate(to: NSTemporaryDirectory())
    let before = pane.path
    pane.openVolume("/Volumes/rsc-zdravy")
    check(pane.path == before && !list.isPresent("/Volumes/rsc-zdravy"), "ponuka diskov: odpojený disk sa neotvorí")
    for _ in 0..<50 { gate.signal() }
    (list.list, list.query, list.mounted) = real
    list.forget()
}

// Operácie so súbormi mimo hlavného vlákna: falošná operácia visí na semafore, hlavná slučka beží (súčasť --pane-selftest).
func fileWorkSelftest(_ check: (Bool, String) -> Void) {
    func spin(_ seconds: Double, until: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while !until() && Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
    }
    let fm = FileManager.default
    let saved = (FileWork.grace, FileWork.limit)
    defer { (FileWork.grace, FileWork.limit) = saved; FileWork.beforeWork = nil }
    FileWork.grace = 0.1
    FileWork.limit = 0.3
    let gate = DispatchSemaphore(value: 0)

    var got: [Int] = [], slow = 0, silent = 0
    check(FileWork.run("t", { 1 }, done: { got.append($0) }) && got == [1], "disk odpovie hneď: výsledok príde ešte počas volania")
    let started = Date()
    check(FileWork.run("t", { gate.wait(); return 2 }, slow: { slow += 1 }, silent: { silent += 1 }, done: { got.append($0) }),
          "operácia sa spustí")
    check(Date().timeIntervalSince(started) < 1 && got == [1] && slow == 1, "mlčiaci disk okno nezastaví")
    var again = false
    check(!FileWork.run("t", { 3 }, done: { _ in again = true }) && !again, "rovnaká operácia sa druhýkrát nespustí")
    spin(2) { silent == 1 }
    check(silent == 1 && got == [1] && FileWork.isRunning("t"), "po limite sa ohlási mlčanie a čaká sa ďalej")
    gate.signal()
    spin(5) { got.count == 2 }
    check(got == [1, 2] && !FileWork.isRunning("t"), "zmena sa po odpovedi dokončí")
    silent = 0
    FileWork.run("t", abandon: true, { gate.wait(); return 4 }, silent: { silent += 1 }, done: { got.append($0) })
    spin(2) { silent == 1 }
    gate.signal()
    spin(5) { !FileWork.isRunning("t") }
    check(silent == 1 && got == [1, 2] && !FileWork.isRunning("t"), "otázka po limite: neskorá odpoveď sa zahodí")

    let dir = fm.temporaryDirectory.appendingPathComponent("rsc-filework-\(Platform.pid)").path
    defer { try? fm.removeItem(atPath: dir) }
    try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
    fm.createFile(atPath: dir + "/a", contents: Data("a".utf8))
    fm.createFile(atPath: dir + "/b", contents: Data("b".utf8))
    let url = { (name: String) in URL(fileURLWithPath: dir + "/" + name) }
    check(CommanderWindowController.renameItem(url("a"), to: url("b"), caseOnly: false) == .taken, "premenovanie: obsadený názov")
    check(CommanderWindowController.renameItem(url("a"), to: url("c"), caseOnly: false) == .done && fm.fileExists(atPath: dir + "/c"), "premenovanie")
    check(CommanderWindowController.makeFolder(url("n/m")) == nil && fm.fileExists(atPath: dir + "/n/m")
          && CommanderWindowController.makeFolder(url("b/x")) != nil, "nový priečinok")

    // Ikona riadka na disku, ktorý neodpovedá.
    let mounts = PathProbe.mounts
    let load = RowIcons.shared.load
    defer { PathProbe.mounts = mounts; RowIcons.shared.load = load }
    // Skutočná cesta (aj s /private), ako ju vidí PathProbe.
    let resolved = realpath(dir, nil).map { pointer -> String in defer { free(pointer) }; return String(cString: pointer) } ?? dir
    PathProbe.mounts = { mounts() + [NetworkVolumes.Mount(point: resolved, type: "smbfs", network: true, source: "t")] }
    let real = NSImage(size: NSSize(width: 7, height: 7))
    RowIcons.shared.load = { _ in gate.wait(); return real }
    let pane = FilePane(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    pane.navigate(to: resolved)
    spin(3) { pane.allNames.contains("c") }
    if let entry = pane.selftestEntries.first(where: { $0.name == "c" }) {
        let began = Date()
        let placeholder = pane.selftestIcon(entry)
        check(Date().timeIntervalSince(began) < 1 && placeholder !== real, "ikona: na disk sa nečaká")
        for _ in 0..<20 { gate.signal() }
        spin(5) { pane.selftestIcon(entry) === real }
        check(pane.selftestIcon(entry) === real, "ikona: po odpovedi je skutočná a pamätá sa")
    } else {
        check(false, "ikona: položka v paneli \(pane.allNames)")
    }
    for _ in 0..<20 { gate.signal() }
    spin(0.3)
    while gate.wait(timeout: .now()) == .success {}
    PathProbe.mounts = mounts

    // Mazanie starých snímok: na pozadí, pod menom, ktoré nevyzerá ako záloha; cez odkazy sa nejde.
    let scheduler = TransferScheduler()
    let base = dir + "/zaloha", old = "2026-01-02_0304", left = TransferScheduler.discardPrefix + "2025-01-01_0000"
    let stuck = "2026-02-02_0304"
    for folder in [base + "/" + old + "/d", base + "/" + left, base + "/" + stuck + "/zamknute", base + "/moje", dir + "/vonku"] {
        try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
    }
    for file in [base + "/" + old + "/d/č.txt", base + "/" + stuck + "/zamknute/x", dir + "/vonku/ostane"] {
        fm.createFile(atPath: file, contents: Data("1".utf8))
    }
    try? fm.createSymbolicLink(atPath: base + "/" + old + "/odkaz", withDestinationPath: dir + "/vonku")
    try? fm.setAttributes([.posixPermissions: 0o500], ofItemAtPath: base + "/" + stuck + "/zamknute")
    TransferScheduler.beforeCleaning = { _ in gate.wait() }
    let began = Date()
    scheduler.removeSnapshots([old, stuck, "moje"], in: base)
    check(Date().timeIntervalSince(began) < 1 && TransferScheduler.cleaningPaths == [base] && fm.fileExists(atPath: base + "/" + old),
          "snímky: mazanie nezastaví okno a disk je počas neho obsadený")
    gate.signal()
    spin(5) { TransferScheduler.cleaningPaths.isEmpty }
    TransferScheduler.beforeCleaning = nil
    let names = ((try? fm.contentsOfDirectory(atPath: base)) ?? []).sorted()
    check(names == [TransferScheduler.discardPrefix + stuck, "moje"], "snímky: zmazané aj zvyšok z minula, nedomazaná nevyzerá ako záloha \(names)")
    check(!BackupSettings.isSnapshotName(TransferScheduler.discardPrefix + stuck), "snímky: meno mazanej nie je meno snímky")
    check(fm.fileExists(atPath: dir + "/vonku/ostane"), "snímky: cez odkaz sa nemaže")
    try? fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: base + "/" + TransferScheduler.discardPrefix + stuck + "/zamknute")

    // Naplánovaný prenos: kým disk neodpovie, nespustí sa dvakrát.
    let transfers = ScheduledTransfers.all
    defer { ScheduledTransfers.all = transfers }
    var item = ScheduledTransfer(name: "t", options: JobOptions(sources: [dir], destination: dir + "/ciel"),
                                 schedule: TransferSchedule(kind: .daily, date: Date().addingTimeInterval(3600)))
    item.nextRun = Date().addingTimeInterval(3600)
    ScheduledTransfers.all = [item]
    var launched = 0
    scheduler.start = { _ in launched += 1; return nil }
    FileWork.limit = 30
    FileWork.beforeWork = { key in if key.hasPrefix("schedule:") { gate.wait() } }
    scheduler.run(item.id)
    scheduler.run(item.id)
    spin(0.3)
    check(launched == 0 && ScheduledTransfers.all.first?.lastResult == nil, "naplánovaný prenos: čaká na disk bez zlyhania")
    gate.signal()
    spin(5) { launched > 0 }
    spin(0.3)
    check(launched == 1, "naplánovaný prenos: po odpovedi sa spustí raz (\(launched))")

    // Značka snímky na disku, ktorý neodpovedá: ohlási sa to a neskorá odpoveď prenos nespustí.
    var snap = ScheduledTransfer(name: "s", options: JobOptions(sources: [dir + "/b"], destination: dir + "/snimky"),
                                 schedule: TransferSchedule(kind: .daily, date: Date().addingTimeInterval(3600)))
    snap.nextRun = Date().addingTimeInterval(3600)
    snap.backup = BackupSettings()
    snap.backup?.style = .snapshots
    ScheduledTransfers.all = [snap]
    launched = 0
    FileWork.limit = 0.3
    FileWork.beforeWork = { key in if key.hasPrefix("marker:") { gate.wait() } }
    scheduler.run(snap.id)
    spin(3) { ScheduledTransfers.all.first?.lastResult != nil }
    check(ScheduledTransfers.all.first?.lastResult == L("Disk neodpovedá") && ScheduledTransfers.all.first?.attempt == 1,
          "značka snímky: mlčiaci disk sa ohlási")
    scheduler.run(snap.id)
    check(ScheduledTransfers.all.first?.attempt == 2 && launched == 0, "značka snímky: kým zápis beží, druhé spustenie nezačne")
    gate.signal()
    spin(5) { !FileWork.isRunning("marker:\(snap.id)") }
    spin(0.5)
    let leftover = (try? fm.contentsOfDirectory(atPath: dir + "/snimky")) ?? []
    check(launched == 0 && leftover.isEmpty, "značka snímky: neskorá odpoveď prenos nespustí \(launched) \(leftover)")
    FileWork.beforeWork = nil
}

// Otvorenie priečinka na disku, ktorý neodpovedá (súčasť --pane-selftest).
func slowDiskSelftest(base: String, _ check: (Bool, String) -> Void) {
    func spin(_ seconds: Double, until: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !until() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
    let table = [NetworkVolumes.Mount(point: "/", type: "apfs", network: false, source: "a"),
                 NetworkVolumes.Mount(point: "/System/Volumes/Data", type: "apfs", network: false, source: "b"),
                 NetworkVolumes.Mount(point: "/Volumes/usb", type: "msdos", network: false, source: "c")]
    check(!PathProbe.isOutside("/Users/x/a", mounts: table) && !PathProbe.isOutside("/System/Volumes/Data/x", mounts: table)
            && PathProbe.isOutside("/Volumes/usb/a", mounts: table) && PathProbe.isOutside("/Volumes/USB", mounts: table)
            && PathProbe.clean("/a//b/./c/../d") == "/a/b/d", "pomalý disk: čo je mimo systémového disku")
    let slow = base + "/pomaly"
    for folder in [slow + "/d", base + "/ine"] { try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true) }
    try? FileManager.default.createSymbolicLink(atPath: base + "/odkaz", withDestinationPath: slow)
    let real = PathProbe.mounts
    // Priečinok „pomaly“ sa tvári ako pripojený disk (aj v tvare bez /private).
    let resolved = realpath(slow, nil).map { pointer -> String in
        defer { free(pointer) }
        return String(cString: pointer)
    } ?? slow
    PathProbe.mounts = { real() + [NetworkVolumes.Mount(point: resolved, type: "msdos", network: false, source: "t")] }
    check(PathProbe.isOutside(base + "/odkaz/d") && !PathProbe.isOutside(base + "/ine"), "pomalý disk: rozpozná sa aj cez odkaz")
    let gate = DispatchSemaphore(value: 0)
    PathProbe.beforeAnswer = { _ in gate.wait() }
    let pane = FilePane(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
    pane.navigate(to: base + "/ine")
    var started = Date()
    pane.navigate(to: slow + "/d")
    check(Date().timeIntervalSince(started) < 2 && pane.path.hasSuffix("/pomaly/d") && pane.selftestWatchedPath.isEmpty,
          "pomalý disk: otvorenie nezastaví okno")
    pane.navigate(to: base + "/ine")
    let here = pane.path
    for _ in 0..<10 { gate.signal() }
    spin(0.5) { false }
    check(pane.path == here && pane.selftestWatchedPath == here, "pomalý disk: neskorá odpoveď nepohne neskoršou navigáciou \(pane.selftestWatchedPath)")
    while gate.wait(timeout: .now()) == .success {}
    started = Date()
    pane.enterPath(slow + "/nie-je")
    check(Date().timeIntervalSince(started) < 3 && pane.path.hasSuffix("/nie-je"), "pomalý disk: napísaná cesta nezastaví okno")
    for _ in 0..<10 { gate.signal() }
    spin(2) { pane.path == here }
    check(pane.path == here, "pomalý disk: neexistujúci priečinok po odpovedi vráti späť \(pane.path)")
    check(!pane.selftestBack.contains { $0.hasSuffix("/nie-je") }, "pomalý disk: neexistujúca cesta neostane v histórii")
    // výsledky hľadania sa po neskorom „neexistuje“ vrátia
    pane.showVirtual(title: "test", folder: here, paths: [base + "/x.txt"])
    let back = pane.selftestBack
    while gate.wait(timeout: .now()) == .success {}
    pane.enterPath(slow + "/nie-je")
    for _ in 0..<10 { gate.signal() }
    spin(2) { pane.isVirtual }
    check(pane.isVirtual && pane.path == here && pane.selftestBack == back, "pomalý disk: vrátia sa aj výsledky hľadania a história")
    // výsledky hľadania so súbormi na pomalom disku: ostatné sa ukážu hneď, tieto po odpovedi; ďalšie vlákna nepribúdajú
    for file in ["/pomaly/s.txt", "/ine/rychly.txt"] { FileManager.default.createFile(atPath: base + file, contents: Data("x".utf8)) }
    spin(0.3) { false }
    while gate.wait(timeout: .now()) == .success {}
    started = Date()
    let mixed = [slow + "/s.txt", base + "/ine/rychly.txt", base + "/odkaz"]
    pane.showVirtual(title: "test", folder: here, paths: mixed)
    pane.reload()
    pane.reload()
    func shownPaths() -> [String] { pane.selftestEntries.filter { !$0.isParent }.map { ($0.path as NSString).lastPathComponent }.sorted() }
    check(Date().timeIntervalSince(started) < 3 && shownPaths() == ["rychly.txt"] && pane.selftestFooter.contains(L("Disk neodpovedá")),
          "pomalý disk: výsledky hľadania nezastavia okno \(shownPaths()) \(pane.selftestFooter)")
    for _ in 0..<10 { gate.signal() }
    spin(3) { shownPaths().count == 3 }
    check(shownPaths() == ["odkaz", "rychly.txt", "s.txt"] && !pane.selftestFooter.contains(L("Disk neodpovedá"))
          && pane.selftestEntries.contains { $0.path.hasSuffix("/odkaz") && $0.isDirectory },
          "pomalý disk: po odpovedi sa výsledky hľadania doplnia \(shownPaths()) \(pane.selftestFooter)")
    // obnovenie, kým disk zase mlčí: známe položky ostanú aj s označením
    spin(0.3) { false }
    while gate.wait(timeout: .now()) == .success {}
    pane.selftestSelectAll()
    pane.reload()
    check(shownPaths().count == 3 && pane.selectedEntries.count == 3 && pane.selftestFooter.contains(L("Disk neodpovedá")),
          "pomalý disk: obnovenie nestratí položky ani označenie \(shownPaths()) \(pane.selectedEntries.count)")
    try? FileManager.default.removeItem(atPath: slow + "/s.txt")
    for _ in 0..<10 { gate.signal() }
    spin(3) { shownPaths().count == 2 }
    check(shownPaths() == ["odkaz", "rychly.txt"] && pane.selectedEntries.count == 2 && !pane.selftestFooter.contains(L("Disk neodpovedá")),
          "pomalý disk: zmazaná položka po odpovedi zmizne, označenie ostane \(shownPaths()) \(pane.selectedEntries.count)")
    pane.navigate(to: here)
    // priečinok s medzerou na konci: po neskorej odpovedi sa otvorí správny
    try? FileManager.default.createDirectory(atPath: slow + "/medzera ", withIntermediateDirectories: true)
    while gate.wait(timeout: .now()) == .success {}
    pane.navigate(to: slow + "/medzera ")
    for _ in 0..<10 { gate.signal() }
    spin(2) { pane.path.hasSuffix("/medzera ") }
    check(pane.path.hasSuffix("/medzera "), "pomalý disk: názov s medzerou na konci [\(pane.path)]")
    // sledovanie: odchod a návrat, kým sa priečinok otváral
    pane.navigate(to: here)
    while gate.wait(timeout: .now()) == .success {}
    pane.navigate(to: slow + "/d")
    pane.navigate(to: here)
    for _ in 0..<20 { gate.signal() }
    spin(0.5) { false }
    PathProbe.beforeAnswer = nil
    pane.navigate(to: slow + "/d")
    spin(1) { pane.selftestWatchedPath == pane.path }
    check(pane.selftestWatchedPath == pane.path, "pomalý disk: po návrate sa priečinok sleduje")
    PathProbe.beforeAnswer = { _ in gate.wait() }
    pane.navigate(to: here)
    PathProbe.beforeAnswer = nil
    pane.enterPath(slow + "/nie-je")
    check(pane.path == here, "pomalý disk: keď disk odpovie, neexistujúci priečinok sa neotvorí")
    pane.enterPath(slow + "/d")
    spin(1) { pane.selftestWatchedPath == pane.path }
    check(pane.path.hasSuffix("/pomaly/d") && pane.selftestWatchedPath == pane.path, "pomalý disk: bežný pripojený disk sa otvorí a sleduje")
    PathProbe.mounts = real
}

// Okno Informácie: práva, text z ffprobe (aj nepriateľský), odhad Quick Look, počítanie priečinka: --info-selftest
if (modeFlag("--info-selftest") != nil) {
    pinSlovakForSelfTest()
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    do {   // pravý klik: Informácie sú v menu pri súbore aj priečinku, hneď za Náhľadom, a dajú sa spustiť
        _ = NSApplication.shared
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-menu-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder.appendingPathComponent("priečinok"), withIntermediateDirectories: true)
        try? Data("x".utf8).write(to: folder.appendingPathComponent("a.txt"))
        defer { try? FileManager.default.removeItem(at: folder) }
        let pane = FilePane()
        pane.navigate(to: folder.path)
        let limit = Date().addingTimeInterval(10)
        while pane.entries.filter({ !$0.isParent }).count < 2, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        for name in ["a.txt", "priečinok"] {
            let menu = NSMenu()
            let row = pane.entries.firstIndex { $0.name == name } ?? -1
            pane.fillMenu(menu, clicked: row)
            let titles = menu.items.map(\.title)
            let at = titles.firstIndex(of: L("Informácie")) ?? 0
            check(row >= 0 && at > 0 && titles[at - 1] == L("Náhľad") && menu.items[at].isEnabled
                  && menu.items[at].action.map { pane.responds(to: $0) } == true, "pravý klik na „\(name)“: Informácie za Náhľadom \(titles.prefix(6))")
        }
    }
    check(FileInfo.permissionString(0o755) == "rwxr-xr-x (755)" && FileInfo.permissionString(0o600) == "rw------- (600)"
          && FileInfo.permissionString(0o4755) == "rwsr-xr-x (4755)" && FileInfo.permissionString(0o1777) == "rwxrwxrwt (1777)"
          && FileInfo.permissionString(0o100644) == "rw-r--r-- (644)", "práva ako text")
    let notShown = ["pdf", "JPG", "mp4", "txt", "swift", "mp3", "docx", "app", "mov", "md", "json", "heic"].filter { !FileInfo.quickLookCanShow(ext: $0, isDirectory: false) }
    check(notShown.isEmpty, "Quick Look: obrázok, pdf, text, mp4, zvuk, office, balík sa ukážu \(notShown)")
    check(!FileInfo.quickLookCanShow(ext: "mkv", isDirectory: false) && !FileInfo.quickLookCanShow(ext: "avi", isDirectory: false)
          && !FileInfo.quickLookCanShow(ext: "webm", isDirectory: false) && !FileInfo.quickLookCanShow(ext: "", isDirectory: false)
          && !FileInfo.quickLookCanShow(ext: "xyz123", isDirectory: false) && !FileInfo.quickLookCanShow(ext: "pdf", isDirectory: true),
          "Quick Look: mkv, avi, webm, bez prípony, neznáme a priečinok dostanú informácie")
    let us = Locale(identifier: "en_US")
    let good = Data("""
    {"format": {"duration": "6127.04"}, "streams": [
      {"codec_type": "video", "codec_name": "h264", "width": 1920, "height": 1080, "avg_frame_rate": "24000/1001", "bit_rate": "8100000"},
      {"codec_type": "audio", "codec_name": "ac3", "channels": 6, "tags": {"language": "cze"}},
      {"codec_type": "subtitle", "tags": {"language": "eng"}}, {"codec_type": "subtitle"}]}
    """.utf8)
    let rows = FileInfo.mediaRows(json: good, locale: us)
    check(rows.map { $0.value } == ["1:42:07", "H.264 · 1920 × 1080 · 23.98 fps · 8.1 Mb/s", "AC-3 · 5.1 · cze", "eng, ?"],
          "ffprobe: dĺžka, video, zvuk, titulky \(rows.map { $0.value })")
    let long = String(repeating: "A", count: 5000)
    let hostile = Data("""
    {"format": {"duration": {"x": 1}}, "streams": [1, "x", null, {"codec_type": 7, "codec_name": ["a"]},
      {"codec_type": "video", "codec_name": "\(long)", "width": "abc", "height": 1e99, "avg_frame_rate": "1/0", "bit_rate": [1]},
      {"codec_type": "audio", "codec_name": "ev\\u202Eil\\u0007\\u001B[31m", "channels": "x", "tags": {"language": "\(long)"}},
      {"codec_type": "subtitle", "tags": {"language": 5}}]}
    """.utf8)
    let bad = FileInfo.mediaRows(json: hostile, locale: us)
    let hostileOK = bad.allSatisfy { $0.value.count < 200 && !$0.value.unicodeScalars.contains { $0.value < 32 || $0.value == 0x202E } }
    check(hostileOK && !bad.isEmpty, "ffprobe: zlé typy, obrovské reťazce a riadiace znaky sa neprepustia \(bad.map { $0.value.count })")
    check(FileInfo.mediaRows(json: Data("not json".utf8)).isEmpty && FileInfo.mediaRows(json: Data("[1,2]".utf8)).isEmpty
          && FileInfo.mediaRows(json: Data()).isEmpty, "ffprobe: nie JSON dá prázdny zoznam")
    check(FileInfo.clean("a\u{0}b\u{202E}c\n") == "abc" && FileInfo.clean(String(repeating: "x", count: 100)).count == 81, "čistenie textu a limit 80 znakov")
    // Počítanie priečinka: odkazy sa nenasledujú, neprečítateľná časť sa spočíta.
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-info-\(Platform.pid)").path
    let fm = FileManager.default
    try? fm.createDirectory(atPath: base + "/a/b", withIntermediateDirectories: true)
    try? fm.createDirectory(atPath: base + "/locked", withIntermediateDirectories: true)
    fm.createFile(atPath: base + "/x.txt", contents: Data(repeating: 1, count: 10))
    fm.createFile(atPath: base + "/a/b/y.txt", contents: Data(repeating: 1, count: 5))
    try? fm.createSymbolicLink(atPath: base + "/a/loop", withDestinationPath: base)
    try? fm.setAttributes([.posixPermissions: 0], ofItemAtPath: base + "/locked")
    let tally = FileInfo.countFolder(base, run: SizeRun(), progress: { _ in })
    check(tally?.bytes == 15 && tally?.files == 3 && tally?.folders == 3 && (tally?.unreadable ?? 0) >= (getuid() == 0 ? 0 : 1),
          "počítanie priečinka bez nasledovania odkazov \(String(describing: tally))")
    let cancelled = SizeRun()
    cancelled.cancel()
    check(FileInfo.countFolder(base, run: cancelled, progress: { _ in }) == nil, "počítanie sa dá zrušiť")
    let linkRoot = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-info-link-\(Platform.pid)").path
    try? fm.createSymbolicLink(atPath: linkRoot, withDestinationPath: base)
    let linked = FileInfo.countFolder(linkRoot, run: SizeRun(), progress: { _ in })
    check(linked != nil && linked?.files == 0 && linked?.folders == 0 && linked?.bytes == 0, "odkaz na priečinok sa pri počítaní nenasleduje \(String(describing: linked))")
    try? fm.removeItem(atPath: linkRoot)
    try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: base + "/locked")
    try? fm.removeItem(atPath: base)
    if let ffprobe = Whisper.tool("ffprobe") {
        let fake = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-info-fake-\(Platform.pid).mkv").path
        fm.createFile(atPath: fake, contents: Data("tento súbor nie je video".utf8))
        check(FileInfo.runProbe(ffprobe: ffprobe, path: fake, run: SizeRun()).map { FileInfo.mediaRows(json: $0).isEmpty } ?? true,
              "ffprobe na pokazenom súbore nič nevymyslí")
        try? fm.removeItem(atPath: fake)
    }
    // Oddiel Git: čisté funkcie
    let u = { (t: String, scoped: Bool) in GitInfo.configUnsafe(t, scoped: scoped) }
    check(u("filter.lfs.clean\ncat\0", false) && u("filter.lfs.process\ncat\0", false) && !u("filter.lfs.smudge\nx\0core.fsmonitor\nfalse\0core.fsmonitor\ntrue\0", false)
          && u("core.fsmonitor\n/tmp/hook\0", false) && !u("", false), "git: rozbor konfigurácie (filter clean/process, fsmonitor s príkazom)")
    let parsed = GitInfo.parseStatus(" M a.txt\0M  b.txt\0?? c.txt\0?? d.txt\0!! e\0MM f.txt\0")
    check(parsed.changed == 2 && parsed.staged == 2 && parsed.untracked == 2, "git: počty zo status --porcelain -z \(parsed)")
    check(GitInfo.rows(nil).isEmpty, "git: bez údajov bez oddielu")
    check(GitInfo.clean("a\u{200D}b\u{200C}c\u{E000}d\u{202E}e\u{7}f") == "abcdef"
          && GitInfo.clean(String(repeating: "x", count: 100_000)).count <= 81
          && GitInfo.clean(String(repeating: "x", count: 100_000), limit: 1000).count <= 200, "git: clean odstráni C* (ZWJ, súkromné) a obmedzí počet znakov")
    if let git = GitInfo.findGit() {
        let root = fm.temporaryDirectory.appendingPathComponent("rsc-git-\(Platform.pid)").path
        try? fm.removeItem(atPath: root)
        try? fm.createDirectory(atPath: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: root) }
        var genv = ProcessInfo.processInfo.environment
        genv["GIT_AUTHOR_NAME"] = "t"; genv["GIT_AUTHOR_EMAIL"] = "t@e.x"; genv["GIT_COMMITTER_NAME"] = "t"; genv["GIT_COMMITTER_EMAIL"] = "t@e.x"
        genv["GIT_CONFIG_GLOBAL"] = "/dev/null"; genv["GIT_CONFIG_NOSYSTEM"] = "1"
        @discardableResult func g(_ dir: String, _ args: String...) -> Int32 {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: git)
            p.arguments = args
            p.currentDirectoryURL = URL(fileURLWithPath: dir)
            p.environment = genv
            p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; p.standardInput = FileHandle.nullDevice
            do { try p.run() } catch { return -1 }
            p.waitUntilExit()
            return p.terminationStatus
        }
        func write(_ path: String, _ text: String) { try? text.write(toFile: path, atomically: false, encoding: .utf8) }
        func gather(_ path: String) -> GitInfo.Result? { GitInfo.gather(path: path, git: git, cancel: SizeRun()) }
        func rowMap(_ r: GitInfo.Result?) -> [String: String] { Dictionary(GitInfo.rows(r).map { ($0.label, $0.value) }, uniquingKeysWith: { a, _ in a }) }
        let bare = root + "/remote.git", repo = root + "/repo", plain = root + "/plain"
        g(root, "init", "-q", "--bare", "-b", "main", bare)
        g(root, "init", "-q", "-b", "main", repo)
        write(repo + "/a.txt", "one\n"); write(repo + "/b.txt", "two\n")
        g(repo, "add", "."); g(repo, "commit", "-q", "-m", "first\u{202E}\u{1B}[31m commit")
        g(repo, "remote", "add", "origin", bare); g(repo, "push", "-q", "-u", "origin", "main")
        try? fm.createDirectory(atPath: plain, withIntermediateDirectories: true)
        check(gather(root) == nil && gather(plain) == nil, "git: priečinok bez .git nemá oddiel")
        try? fm.createDirectory(atPath: plain + "/.git", withIntermediateDirectories: true)
        check(gather(plain) == nil, "git: falošný prázdny .git nemá oddiel")
        var info = gather(repo)
        var rows = rowMap(info)
        check(rows["Git"] == "main" && info?.status == .counts(changed: 0, staged: 0, untracked: 0) && rows["Zmeny"] == "čisté"
              && rows["Upstream"]?.hasPrefix("origin/main") == true, "git: čistý repozitár \(rows)")
        let last = rows["Posledný commit"] ?? ""
        check(last.contains("first") && !last.unicodeScalars.contains { $0.value < 32 || $0.value == 0x202E }, "git: posledný commit, predmet očistený \(last)")
        write(repo + "/a.txt", "one changed\n"); write(repo + "/b.txt", "two changed\n"); g(repo, "add", "b.txt")
        write(repo + "/c.txt", "new\n"); write(repo + "/d.txt", "new\n")
        check(gather(repo)?.status == .counts(changed: 1, staged: 1, untracked: 2), "git: zmenené 1, pripravené 1, nesledované 2")
        g(repo, "add", "-A"); g(repo, "commit", "-q", "-m", "second")
        info = gather(repo)
        check(info?.ahead == 1 && info?.behind == 0 && rowMap(info)["Upstream"]?.contains("↑1 ↓0") == true, "git: o 1 pred")
        let other = root + "/other"
        g(root, "clone", "-q", bare, other)
        write(other + "/x.txt", "x"); g(other, "add", "."); g(other, "commit", "-q", "-m", "x"); g(other, "push", "-q")
        check(gather(repo)?.behind == 0, "git: bez fetch sa o vzdialenom commite nevie (žiadna sieť)")
        g(repo, "fetch", "-q")
        info = gather(repo)
        check(info?.ahead == 1 && info?.behind == 1, "git: po fetch 1 pred a 1 za")
        g(repo, "checkout", "-q", "--detach")
        info = gather(repo)
        rows = rowMap(info)
        check(info?.detached != nil && info?.upstream == nil && rows["Upstream"] == nil && rows["Git"]?.contains(info?.detached ?? "?") == true, "git: odpojený HEAD \(rows["Git"] ?? "")")
        g(repo, "checkout", "-q", "main")
        let empty = root + "/empty"
        g(root, "init", "-q", "-b", "main", empty)
        check(gather(empty)?.unborn == true && gather(empty)?.status == .counts(changed: 0, staged: 0, untracked: 0), "git: repozitár bez commitov")
        // Nepriateľský repozitár: filter.<x>.clean a core.fsmonitor sa nesmú spustiť.
        let evil = root + "/evil", marker = root + "/MARKER-FILTER", fsm = root + "/MARKER-FSMONITOR"
        g(root, "init", "-q", "-b", "main", evil)
        write(evil + "/f.txt", "data\n"); write(evil + "/.gitattributes", "*.txt filter=evil\n")
        g(evil, "add", ".gitattributes", "f.txt"); g(evil, "commit", "-q", "-m", "init")
        write(evil + "/f.txt", "DATA\n")
        let script = root + "/mark.sh", hook = root + "/fsm.sh"
        write(script, "#!/bin/sh\ntouch '\(marker)'\ncat\n"); write(hook, "#!/bin/sh\ntouch '\(fsm)'\n")
        chmod(script, 0o755); chmod(hook, 0o755)
        g(evil, "config", "filter.evil.clean", script)
        let control = root + "/control"
        try? fm.copyItem(atPath: evil, toPath: control)
        g(control, "status", "--porcelain")
        check(fm.fileExists(atPath: marker), "git: kontrola – obyčajný `git status` ten filter naozaj spustí (test je zmysluplný)")
        try? fm.removeItem(atPath: marker)
        info = gather(evil)
        check(info?.status == .skipped && !fm.fileExists(atPath: marker) && info?.branch == "main" && info?.commit != nil
              && rowMap(info)["Zmeny"] == "nekontrolované (repozitár má vlastné filtre)", "git: filter.clean → status sa nespustí, marker nevznikol")
        g(evil, "config", "--unset", "filter.evil.clean"); g(evil, "config", "filter.evil.process", script)
        check(gather(evil)?.status == .skipped && !fm.fileExists(atPath: marker), "git: filter.process sa tiež nespustí")
        g(evil, "config", "--unset", "filter.evil.process")
        g(control, "-c", "filter.evil.clean=cat", "-c", "core.fsmonitor=" + hook, "status", "--porcelain")
        check(fm.fileExists(atPath: fsm), "git: kontrola – obyčajný `git status` ten fsmonitor naozaj spustí")
        try? fm.removeItem(atPath: fsm)
        g(evil, "config", "core.fsmonitor", hook)
        check(gather(evil)?.status == .skipped && !fm.fileExists(atPath: fsm) && !fm.fileExists(atPath: marker), "git: core.fsmonitor so skriptom → status sa nespustí, marker nevznikol")
        g(evil, "config", "--unset", "core.fsmonitor")
        // include z .git/config sa hlási ako local → status sa nespustí
        write(evil + "/.git/evil.inc", "[filter \"evil\"]\n\tclean = \(script)\n")
        g(evil, "config", "include.path", "evil.inc")
        try? fm.removeItem(atPath: marker)
        check(gather(evil)?.status == .skipped && !fm.fileExists(atPath: marker), "git: filter z include v .git/config → status sa nespustí")
        g(evil, "config", "--unset", "include.path")
        // filter v globálnej konfigurácii používateľa (git-lfs) je jeho vlastný: status beží
        let home = root + "/home"
        try? fm.createDirectory(atPath: home, withIntermediateDirectories: true)
        write(home + "/.gitconfig", "[filter \"lfs\"]\n\tclean = cat\n\tprocess = cat\n")
        let savedHome = getenv("HOME").map { String(cString: $0) }
        setenv("HOME", home, 1); setenv("XDG_CONFIG_HOME", home + "/xdg", 1)
        if case .counts? = gather(evil)?.status { check(true, "git: filter z globálnej konfigurácie → status beží") } else { check(false, "git: filter z globálnej konfigurácie → status beží") }
        g(evil, "config", "filter.evil.clean", script)
        check(gather(evil)?.status == .skipped, "git: lokálny filter popri globálnom → status sa nespustí")
        g(evil, "config", "--unset", "filter.evil.clean")
        unsetenv("XDG_CONFIG_HOME")
        if let savedHome { setenv("HOME", savedHome, 1) }
        try? fm.removeItem(atPath: marker)
        check(!u("global\0filter.lfs.clean\nx\0system\0filter.a.process\ny\0", true) && u("global\0filter.lfs.clean\nx\0local\0filter.e.clean\ny\0", true)
              && u("worktree\0core.fsmonitor\n/x\0", true) && u("local\0core.fsmonitor\ntrue\nglobal\tfoo\0", true)
              && !u("local\0core.fsmonitor\0", true) && u("local\0filter.x.clean\0extra", true), "git: rozbor konfigurácie s rozsahmi a falošnými záznamami")
        // Viacriadková hodnota, ktorá sa tvári ako logická hodnota + falošný „global“ riadok: git ju spustí ako príkaz.
        for (section, name, text) in [("core", "fsmonitor", "true\\nglobal\\tfoo\\n" + hook), ("filter \"evil\"", "clean", script + "\\nglobal\\tfoo")] {
            let multi = root + "/multi"
            try? fm.removeItem(atPath: multi)
            try? fm.copyItem(atPath: evil, toPath: multi)
            if let old = try? String(contentsOfFile: multi + "/.git/config", encoding: .utf8) {
                write(multi + "/.git/config", old + "[\(section)]\n\t\(name) = \"\(text)\"\n")
            }
            try? fm.removeItem(atPath: marker); try? fm.removeItem(atPath: fsm)
            check(gather(multi)?.status == .skipped && !fm.fileExists(atPath: marker) && !fm.fileExists(atPath: fsm),
                  "git: viacriadková hodnota \(section).\(name) s falošným riadkom → status sa nespustí")
        }
        if case .counts? = gather(evil)?.status { check(!fm.fileExists(atPath: fsm) && !fm.fileExists(atPath: marker), "git: bez filtrov status beží") } else { check(false, "git: bez filtrov status beží") }
        let hooks = repo + "/.git/hooks", hmark = root + "/MARKER-HOOK"
        try? fm.createDirectory(atPath: hooks, withIntermediateDirectories: true)
        for name in ["post-index-change", "reference-transaction", "post-checkout"] {
            write(hooks + "/" + name, "#!/bin/sh\ntouch '\(hmark)'\n"); chmod(hooks + "/" + name, 0o755)
        }
        _ = gather(repo)
        check(!fm.fileExists(atPath: hmark), "git: hooky sa nespúšťajú")
        setenv("GIT_DIR", evil + "/.git", 1)
        check(gather(repo)?.branch == "main" && GitInfo.environment()["GIT_DIR"] == nil, "git: GIT_* z okolia sa neprenáša")
        unsetenv("GIT_DIR")
        write(root + "/slow.sh", "#!/bin/sh\nsleep 30\n"); chmod(root + "/slow.sh", 0o755)
        let started = Date()
        check(GitInfo.run(git: root + "/slow.sh", folder: repo, args: ["status"], cancel: SizeRun(), limit: 0.5) == nil && Date().timeIntervalSince(started) < 3,
              "git: príkaz, ktorý visí, sa po limite zabije")
        let cancelledRun = SizeRun(); cancelledRun.cancel()
        check(GitInfo.gather(path: repo, git: git, cancel: cancelledRun) == nil, "git: zrušené zbieranie nevráti nič")
        // core.worktree na iný strom: status sa nespustí, vetva a commit ostanú
        let wt = root + "/wt"
        g(root, "init", "-q", "-b", "main", wt)
        write(wt + "/f.txt", "x\n"); g(wt, "add", "."); g(wt, "commit", "-q", "-m", "c")
        g(wt, "config", "core.worktree", "/")
        let evilTree = gather(wt)
        check(evilTree?.branch == "main" && evilTree?.commit != nil && evilTree?.status == .elsewhere,
              "git: core.worktree=/ → status sa nespustí, vetva a commit sú")
        g(wt, "config", "--unset", "core.worktree")
        // toplevel inde (obálka okrem --show-toplevel prepošle všetko gitu): status sa nespustí
        let smark = root + "/MARKER-STATUS"
        write(root + "/wrap.sh", "#!/bin/sh\nfor a in \"$@\"; do\n  [ \"$a\" = --show-toplevel ] && { echo /tmp; exit 0; }\n  [ \"$a\" = status ] && touch \"\(smark)\"\ndone\nexec \"\(git)\" \"$@\"\n")
        chmod(root + "/wrap.sh", 0o755)
        let wrapped = GitInfo.gather(path: wt, git: root + "/wrap.sh", cancel: SizeRun())
        check(wrapped?.status == .elsewhere && !fm.fileExists(atPath: smark) && wrapped?.branch == "main"
              && rowMap(wrapped)["Zmeny"] == "nekontrolované (pracovný strom je inde)", "git: toplevel inde → status sa nespustí (elsewhere)")
        check(gather(wt)?.status != .elsewhere && gather(wt)?.status != .skipped, "git: zhodný toplevel → status beží")
        symlink(wt, root + "/wtlink")
        check(GitInfo.sameFolder(wt, wt + "/") && !GitInfo.sameFolder(wt, "/") && GitInfo.sameFolder(wt, wt.uppercased())
              && GitInfo.sameFolder(root + "/wtlink", wt), "git: porovnanie priečinkov (veľkosť písmen, odkaz)")
        let subSrc = root + "/subsrc"
        g(root, "init", "-q", "-b", "main", subSrc)
        write(subSrc + "/s.txt", "s\n"); g(subSrc, "add", "."); g(subSrc, "commit", "-q", "-m", "s")
        g(repo, "-c", "protocol.file.allow=always", "submodule", "add", "-q", subSrc, "sm")
        write(repo + "/sm/new.txt", "n\n")
        if case let .counts(_, _, untracked)? = gather(repo + "/sm")?.status { check(untracked == 1, "git: submodul → status beží a ukáže počty") }
        else { check(false, "git: submodul → status beží a ukáže počty") }
        check(u("local\0hook.x.command\nrm\0", true) && !u("local\0core.worktree\n/\0", true)
              && !u("global\0hook.x.command\nrm\0global\0core.worktree\n/x\0", true) && u("hook.pre.command\nx\0", false),
              "git: hook.* z repozitára je nebezpečné, core.worktree samo nie")
        g(wt, "config", "hook.x.command", "touch " + smark); g(wt, "config", "hook.x.event", "post-index-change")
        check(gather(wt)?.status == .skipped && !fm.fileExists(atPath: smark), "git: hook.* v repozitári → status sa nespustí")
        // limit výstupu a visiaci vnuk
        write(root + "/flood.sh", "#!/bin/sh\nhead -c 20000000 /dev/zero\n"); chmod(root + "/flood.sh", 0o755)
        let t1 = Date()
        check(GitInfo.run(git: root + "/flood.sh", folder: repo, args: ["status"], cancel: SizeRun(), limit: 10) == nil && Date().timeIntervalSince(t1) < 5,
              "git: výstup nad 8 MB = ako časový limit")
        let pidFile = root + "/gc.pid"
        func alive(_ file: String) -> Bool { (try? String(contentsOfFile: file, encoding: .utf8)).flatMap { Int32($0.trimmingCharacters(in: .whitespacesAndNewlines)) }.map { kill($0, 0) == 0 } ?? true }
        write(root + "/gc.sh", "#!/bin/sh\nsleep 30 &\necho $! > '\(pidFile)'\nsleep 30\n"); chmod(root + "/gc.sh", 0o755)
        let t2 = Date()
        check(GitInfo.run(git: root + "/gc.sh", folder: repo, args: [], cancel: SizeRun(), limit: 0.5) == nil && Date().timeIntervalSince(t2) < 4,
              "git: visiaci proces s vnukom sa po limite zabije")
        Thread.sleep(forTimeInterval: 0.4)
        check(!alive(pidFile), "git: zabil sa aj vnuk")
        write(root + "/gc.sh", "#!/bin/sh\nsleep 30 &\necho $! > '\(pidFile)'\nexit 0\n")
        let t3 = Date()
        check(GitInfo.run(git: root + "/gc.sh", folder: repo, args: [], cancel: SizeRun(), limit: 20) == nil && Date().timeIntervalSince(t3) < 6,
              "git: vnuk drží rúru po skončení rodiča → po krátkej lehote sa vzdá")
        Thread.sleep(forTimeInterval: 0.4)
        check(!alive(pidFile), "git: zabil sa aj vnuk po skončení rodiča")
    } else {
        print("preskočené: git sa neskúša (nie je k dispozícii)")
    }
    exit(failed == 0 ? 0 : 1)
}

// Tipy na začiatok a „Čo je nové“: tips.json (všetky jazyky), rozhodovanie čo ukázať: --tips-selftest
if (modeFlag("--tips-selftest") != nil) {
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    let content = Tips.load()
    check((6...9).contains(content.tour.count), "6 až 9 kariet (\(content.tour.count))")
    check(content.tour.last?.action == "features" && content.tour.last?.id == "features", "posledná karta vedie do okna Funkcie")
    check(Tips.validate(content).isEmpty, "všetky jazyky vyplnené \(Tips.validate(content).prefix(3))")
    check(Set(content.tour.map { $0.id }).count == content.tour.count, "id kariet sú jedinečné")
    check(content.tour.allSatisfy { !$0.symbol.isEmpty }, "každá karta má symbol")
    check(Tips.whatsNew(content, version: "3.5.0").count >= 3 && Tips.whatsNew(content, version: "3.5.9").count == Tips.whatsNew(content, version: "3.5.0").count, "Čo je nové pre 3.5.x")
    check(Tips.whatsNew(content, version: "3.7.0").isEmpty, "pre 3.7 zatiaľ nič")
    var broken = Tips.Content()
    broken.tour = [Tips.Card(id: "x", symbol: "", emoji: "", action: "", title: ["sk": "a"], text: [:])]
    check(Tips.validate(broken).count > 6, "chýbajúci jazyk sa zachytí")
    check(Tips.load(from: URL(fileURLWithPath: "/nonexistent/tips.json")).tour.isEmpty, "chýbajúci súbor nepadne")
    check(Tips.text(["sk": "x", "en": ""], "fr") == "x", "záloha na slovenčinu")
    check(Tips.decide(lastSeen: nil, current: "3.5.0", existingSettings: false, content: content) == .tour, "prvý štart → tour")
    check(Tips.decide(lastSeen: nil, current: "3.5.0", existingSettings: true, content: content) == .whatsNew, "starší používateľ bez uloženej verzie → čo je nové")
    check(Tips.decide(lastSeen: "3.4.0", current: "3.5.0", existingSettings: true, content: content) == .whatsNew, "aktualizácia 3.4 → 3.5")
    check(Tips.decide(lastSeen: "3.5.0", current: "3.5.0", existingSettings: true, content: content) == .none, "rovnaká verzia")
    check(Tips.decide(lastSeen: "3.5.0", current: "3.5.2", existingSettings: true, content: content) == .none, "záplata")
    check(Tips.decide(lastSeen: "3.4.0", current: "3.7.0", existingSettings: true, content: content) == .none, "nová verzia bez záznamov")
    check(Tips.decide(lastSeen: nil, current: "3.5.0", existingSettings: false, content: Tips.Content()) == .none, "bez kariet nič")
    check(Tips.decide(lastSeen: nil, current: "3.5.0", existingSettings: true, content: content, pendingTour: true) == .tour, "prvý štart bol preskočený (súbory) → ďalší štart ukáže tour")
    check(Tips.decide(lastSeen: "3.6.0", current: "3.5.0", existingSettings: true, content: content) == .none
          && Tips.decide(lastSeen: "3.5.0", current: "3.4.0", existingSettings: true, content: content) == .none, "návrat na staršiu verziu neukáže Čo je nové")
    check(Dependencies.firstLaunchAction(featuresOpen: true, coreProblem: true) == .waitForFeatures
          && Dependencies.firstLaunchAction(featuresOpen: false, coreProblem: true) == .show
          && Dependencies.firstLaunchAction(featuresOpen: true, coreProblem: false) == .nothing,
          "prvé spustenie: chýbajúce jadro sa neprehliadne ani pri otvorenom okne Funkcie (počká na zavretie)")
    check(Tips.shouldMarkPending(lastSeen: nil, existingSettings: false, pendingTour: false) && !Tips.shouldMarkPending(lastSeen: nil, existingSettings: true, pendingTour: false)
          && !Tips.shouldMarkPending(lastSeen: "3.5.0", existingSettings: false, pendingTour: false) && !Tips.shouldMarkPending(lastSeen: nil, existingSettings: false, pendingTour: true),
          "poznačenie „tour čaká“ len na úplne prvom štarte")
    _ = NSApplication.shared
    if let rep = TipsWindow.snapshot(cards: content.tour, index: 0), let png = rep.representation(using: .png, properties: [:]) {
        check(rep.pixelsWide >= 400 && rep.pixelsHigh >= 200, "okno s kartou sa vykreslí (\(rep.pixelsWide)×\(rep.pixelsHigh))")
        if let out = ProcessInfo.processInfo.environment["RSC_TIPS_PNG"] { try? png.write(to: URL(fileURLWithPath: out)) }
    } else {
        check(false, "okno s kartou sa vykreslí")
    }
    exit(failed == 0 ? 0 : 1)
}

// Funkcie a doplnky: features.json (všetky jazyky), zhoda skupín s tabuľkou Pomocných nástrojov, stav z falošných stavov,
// príkazy (nič sa nespúšťa), skrývanie položiek ponúk: --features-selftest
if (modeFlag("--features-selftest") != nil) {
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    typealias S = Features.ToolState
    let content = Features.load()
    check(content.groups.count >= 10, "skupiny sa načítali (\(content.groups.count))")
    check(Features.validate(content).isEmpty, "obsah je v poriadku \(Features.validate(content).prefix(3))")
    check(Features.load(from: URL(fileURLWithPath: "/nonexistent/features.json")).groups.isEmpty, "chýbajúci súbor nepadne")
    // Skupiny ↔ tabuľka Pomocných nástrojov na macOS (rovnaké id riadkov ako v okne).
    let rows = Dependencies.rowIDs()
    let tableErrors = Features.checkTables(content, rowIDs: rows)
    check(tableErrors.isEmpty, "skupiny zodpovedajú tabuľke nástrojov \(tableErrors.prefix(2))")
    check(!Features.checkTables(content, rowIDs: rows + ["novy-nastroj"]).isEmpty, "nový riadok tabuľky bez skupiny sa zachytí")
    check(!Features.checkTables(content, rowIDs: rows.filter { $0 != "MKVToolNix" }).isEmpty, "nástroj skupiny chýbajúci v tabuľke sa zachytí")
    let ids = Set(Features.groups(content).map { $0.id })
    check(ids.isSuperset(of: ["transcribe", "translate", "pdf", "video", "office", "tv", "ocr", "ai", "archives"]) && !ids.contains("devices") && !ids.contains("photos"), "skupiny na macOS")
    var extra = content
    extra.groups.append(Features.Group(id: "extra", title: Dictionary(uniqueKeysWithValues: Features.languages.map { ($0, "x") }),
                                       summary: Dictionary(uniqueKeysWithValues: Features.languages.map { ($0, "y") }), download: [:],
                                       tools: [Features.Entry(id: "qpdf", optional: false)], model: nil, menu: [], settings: nil))
    check(Features.validate(extra).isEmpty, "pridanie skupiny je jeden záznam")
    // Stav z falošných stavov.
    func group(_ id: String) -> Features.Group { content.groups.first { $0.id == id }! }
    var s = Features.groupState(group("transcribe"), content, states: ["whisper.cpp": S(found: false), "ffmpeg": S(found: false)])
    check(s.kind == .missing && s.missing == ["whisper.cpp", "ffmpeg", "model:transcribe"], "prepis: nič nie je")
    s = Features.groupState(group("transcribe"), content, states: ["whisper.cpp": S(found: true, warning: true), "ffmpeg": S(found: true)])
    check(s.kind == .missing && s.missing == ["model:transcribe"] && s.warnings.isEmpty, "prepis: whisper je, model chýba")
    s = Features.groupState(group("transcribe"), content, states: ["whisper.cpp": S(found: true), "ffmpeg": S(found: true)])
    check(s.kind == .ready && s.missing.isEmpty, "prepis hotový")
    s = Features.groupState(group("translate"), content, states: ["Ollama": S(found: true, warning: true), "model:translate": S(found: true)])
    check(s.kind == .attention && s.warnings == ["Ollama"], "Ollama nebeží = upozornenie")
    s = Features.groupState(group("translate"), content, states: ["Ollama": S(found: true), "model:translate": S(found: false)])
    check(s.kind == .missing && s.missing == ["model:translate"], "preklad: chýba model")
    s = Features.groupState(group("pdf"), content, states: ["Ghostscript": S(found: true), "qpdf": S(found: false)])
    check(s.kind == .ready && s.optionalMissing == ["qpdf"], "PDF: nepovinné nie je dôvod na „chýba“")
    s = Features.groupState(group("pdf"), content, states: ["Ghostscript": S(found: true, warning: true), "qpdf": S(found: true)])
    check(s.kind == .attention && s.warnings == ["Ghostscript"], "príliš stará Ghostscript = upozornenie")
    s = Features.groupState(group("archives"), content, states: ["tar": S(found: false), "7-Zip": S(found: false)])
    check(s.kind == .ready && s.optionalMissing == ["7-Zip"] && s.missing.isEmpty, "tar je súčasť systému: nikdy nechýba")
    check(Features.groupState(group("ocr"), content, states: [:]).kind == .builtin && Features.groupState(group("ai"), content, states: [:]).kind == .builtin, "skupina bez nástrojov = súčasť systému")
    check(Features.installableMissing(Features.State(kind: .missing, missing: ["whisper.cpp", "model:transcribe"], optionalMissing: ["ffmpeg"], warnings: [])) == ["whisper.cpp", "ffmpeg"],
          "modely sa nikdy nesťahujú tlačidlom Nainštalovať")
    // Príkazy: presne tie, ktoré sa ukážu a po potvrdení spustia.
    let brew = "/opt/homebrew/bin/brew"
    s = Features.groupState(group("transcribe"), content, states: ["whisper.cpp": S(found: false), "ffmpeg": S(found: false)])
    var plan = Features.installPlan(group("transcribe"), content, state: s, brew: brew)
    check(plan.run == [[brew, "install", "whisper-cpp", "ffmpeg"]] && plan.settings && plan.manual.isEmpty, "plán: brew install whisper-cpp ffmpeg + model vedie do Nastavení")
    plan = Features.installPlan(group("transcribe"), content, state: s, brew: nil)
    check(plan.run.isEmpty && plan.manual == ["whisper.cpp", "ffmpeg"], "bez brew sa nič nespustí")
    check(Features.installPlan(group("transcribe"), content, state: s, brew: "brew").run.isEmpty, "brew bez plnej cesty sa nepoužije")
    s = Features.groupState(group("office"), content, states: ["LibreOffice": S(found: false)])
    check(Features.installPlan(group("office"), content, state: s, brew: brew).run == [[brew, "install", "--cask", "libreoffice"]], "cask")
    s = Features.groupState(group("translate"), content, states: ["Ollama": S(found: false)])
    check(Features.installPlan(group("translate"), content, state: s, brew: brew).run == [[brew, "install", "ollama"]], "Ollama cez brew, model nikdy automaticky")
    let evil = Features.Tool(license: nil, url: "https://x", brew: ["-evil", "ok name", "fine"], brewCask: [], winget: nil, apt: [], platforms: ["mac"], system: false, installVia: [:])
    check(Features.brewCommands([evil], brew: brew) == [[brew, "install", "fine"]], "zlé názvy balíkov sa do príkazu nedostanú")
    s = Features.groupState(group("video"), content, states: [:])
    check(Features.guide(content, state: s) == [Features.GuideStep(tool: "MKVToolNix", command: "brew install mkvtoolnix", url: "https://mkvtoolnix.download/downloads.html", license: "GPL", optional: false)], "návod")
    check(content.tools.values.allSatisfy { $0.url.isEmpty || $0.url.hasPrefix("https://") }, "adresy len https")
    // Skrývanie.
    check(Features.parseHidden("tv, ai,,x y,../z") == ["tv", "ai"] && Features.parseHidden(nil).isEmpty, "čítanie uložených skrytých skupín")
    check(Features.parseHidden(Features.serializeHidden(["tv", "ai"])) == ["tv", "ai"], "uloženie je okružné")
    check(Features.menuHidden(content, hidden: ["tv"], key: "tv") && !Features.menuHidden(content, hidden: [], key: "tv") && !Features.menuHidden(content, hidden: ["tv"], key: "pdf"), "položky TV sa skryjú len so skupinou TV")
    check(!Features.menuHidden(content, hidden: ["zzz"], key: "tv") && !Features.menuHidden(content, hidden: ["tv"], key: "neznamy"), "neznáma skupina ani kľúč nič neskryje")
    check(content.groups.allSatisfy { g in g.menu.allSatisfy { Features.menuHidden(content, hidden: [g.id], key: $0) } }, "každý kľúč ponuky sa dá skryť svojou skupinou")
    check(Features.setGroupHidden([], id: "tv", isHidden: true) == ["tv"] && Features.setGroupHidden(["tv"], id: "tv", isHidden: false).isEmpty, "prepínač skupiny")
    check(Features.tidySeparators(["sep", "item", "sep", "sep", "item", "sep"]) == [false, true, true, false, true, false], "oddeľovače: úvodný, dvojitý a záverečný zmiznú")
    check(Features.tidySeparators(["item", "sep", "hidden", "sep", "item"]) == [true, true, false, false, true], "oddeľovače medzi skrytými položkami")
    check(Features.tidySeparators(["hidden", "sep", "hidden"]) == [false, false, false], "samé skryté = ani oddeľovač")
    // Uložené nastavenie: do skutočného UserDefaults sa nezapisuje (len čistá logika vyššie); prepínač na reálnom kľúči sa vráti späť.
    let before = UserDefaults.standard.string(forKey: Features.hiddenKey)
    Features.hidden = ["tv"]
    check(Features.isMenuHidden("tv") && !Features.isMenuHidden("pdf"), "uložený prepínač platí pre ponuky")
    if let before { UserDefaults.standard.set(before, forKey: Features.hiddenKey) } else { UserDefaults.standard.removeObject(forKey: Features.hiddenKey) }
    // Okno sa dá postaviť (bez zobrazenia).
    _ = NSApplication.shared
    let controller = FeaturesWindowController()
    check(controller.window.title == L("Funkcie a doplnky"), "okno Funkcie a doplnky sa postaví")
    let fake: [String: Features.ToolState] = ["whisper.cpp": S(found: true, warning: true), "ffmpeg": S(found: false), "Ollama": S(found: true), "model:translate": S(found: true),
                                              "Ghostscript": S(found: true, warning: true), "qpdf": S(found: false), "MKVToolNix": S(found: false), "tar": S(found: true)]
    if let rep = controller.snapshot(states: fake, expanded: ["video", "transcribe"]), let png = rep.representation(using: .png, properties: [:]) {
        check(rep.pixelsWide >= 600 && rep.pixelsHigh >= 300, "okno s kartami sa vykreslí (\(rep.pixelsWide)×\(rep.pixelsHigh))")
        if let out = ProcessInfo.processInfo.environment["RSC_FEATURES_PNG"] { try? png.write(to: URL(fileURLWithPath: out)) }
    } else {
        check(false, "okno s kartami sa vykreslí")
    }
    exit(failed == 0 ? 0 : 1)
}

/// Editor slovníka a karta Nastavenia → AI → Preklad vo všetkých jazykoch: nič orezané, okno nízke a posuvník vidno.
/// S RSC_SHOT sa uložia obrázky na prezretie.
private func glossaryLayoutChecks(_ check: (Bool, String) -> Void) {
    let folder = ProcessInfo.processInfo.environment["RSC_SHOT"]
    let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
    func speak(_ values: [String: Any]) {
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(values, forName: UserDefaults.argumentDomain)
    }
    func shoot(_ view: NSView, _ name: String) {
        guard let folder, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/\(name).png"))
    }
    var cut: [String] = []
    func walk(_ view: NSView, _ place: String) {
        if view.isHidden || view is NSTableView { return }
        if let field = view as? NSTextField, let cell = field.cell, !field.stringValue.isEmpty {
            let need = cell.wraps ? cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: field.frame.width, height: 10_000))
                : NSSize(width: field.lineBreakMode == .byTruncatingMiddle ? 0 : field.intrinsicContentSize.width, height: 0)
            if field.frame.height + 1 < need.height || field.frame.width + 1 < need.width && !cell.wraps { cut.append("\(place): \(field.stringValue.prefix(40))") }
        }
        if let button = view as? NSButton, button.frame.width + 1 < button.intrinsicContentSize.width { cut.append("\(place): \(button.title)") }
        view.subviews.forEach { walk($0, place) }
    }
    var fine = true
    for code in Lang.codes {
        speak(arguments.merging(["language": code]) { _, new in new })
        let editor = GlossaryEditor(code: "fr", path: "/x.csv", lines: [], rows: [.init(line: 0, source: "Green Valley", target: "Green Valley"),
                                    .init(line: 1, source: "Mr. Smith", target: "M. Smith")], table: true)
        editor.window.appearance = NSAppearance(named: .aqua)
        editor.set(2, 0, "printer")
        if let root = editor.window.contentView {
            root.layoutSubtreeIfNeeded()
            walk(root, "editor \(code)")
            if root.fittingSize.height > 620 || root.frame.height + 1 < root.fittingSize.height { fine = false; cut.append("editor \(code): výška \(root.fittingSize.height)") }
            shoot(root, "glossary-editor-\(code)")
        }
        let help = GlossaryHelpView(width: 380)
        help.appearance = NSAppearance(named: .aqua)
        help.layoutSubtreeIfNeeded()
        walk(help, "pomoc \(code)")
        shoot(help, "glossary-help-\(code)")

        let settings = SettingsWindowController()
        settings.window.appearance = NSAppearance(named: .aqua)
        guard let root = settings.window.contentView else { continue }
        settings.showTranslateForTest()
        root.layoutSubtreeIfNeeded()
        guard let page = settings.translatePageForTest else { fine = false; continue }
        let top = settings.window.frame.maxY, height = settings.window.frame.height
        let scroller = page.verticalScroller
        if height > 660 || page.scrollerStyle != .legacy || page.autohidesScrollers || scroller == nil || scroller?.isHidden == true
            || (scroller?.frame.width ?? 0) < 8 || page.contentView.bounds.origin.y != 0 { fine = false; cut.append("nastavenia \(code): \(height)") }
        walk(page.documentView!, "nastavenia \(code)")
        shoot(root, "settings-translate-\(code)")
        settings.showOtherTabForTest()
        settings.showTranslateForTest()
        if abs(settings.window.frame.maxY - top) > 1 || abs(settings.window.frame.height - height) > 1 { fine = false; cut.append("nastavenia \(code): okno skáče") }
        settings.toggleGlossaryHelpForTest()
        root.layoutSubtreeIfNeeded()
        walk(page.documentView!, "nastavenia s pomocou \(code)")
        if abs(settings.window.frame.height - height) > 1 { fine = false; cut.append("nastavenia \(code): pomoc zmenila výšku okna") }
        page.documentView?.scroll(NSPoint(x: 0, y: max(0, (settings.glossaryHelpTopForTest ?? 0) - 120)))
        shoot(root, "settings-translate-help-\(code)")
        settings.window.close()
    }
    speak(arguments)
    check(ScrollPage.limit(screen: 1000) == ScrollPage.tallest && ScrollPage.limit(screen: 600) == 470 && ScrollPage.tallest + ScrollPage.chrome <= 640,
          "nastavenia: výška karty Preklad sa drží obrazovky a najviac 640 bodov okna")
    check(fine && cut.isEmpty, "editor slovníka, pomoc a karta Preklad: nič orezané vo všetkých jazykoch \(cut)")
}

// Preklad súborov: protokol JSON riadkov (overenie a čistenie udalostí), mená výsledkov, zhoda s jadrom v Pythone, fronta úloh
// a Stop proti falošnému motoru, a skutočný `rscc translate-serve` (bez Ollamy): --translate-selftest
if (modeFlag("--translate-selftest") != nil) {
    _ = NSApplication.shared
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    func spin(_ seconds: Double, until: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !until() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent("rsc-translate-ui-test-\(Platform.pid)").path
    try? fm.createDirectory(atPath: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(atPath: base) }

    // Mená výsledkov (rovnako ako output_name v jadre).
    check(Translate.outputName(path: "/a/zmluva.docx", code: "sk") == "zmluva (sk).docx", "meno: zmluva.docx + sk → zmluva (sk).docx")
    check(Translate.outputName(path: "/a/titulky.cs.srt", code: "pt-br") == "titulky.cs (pt-br).srt", "meno: viac bodiek, kód s pomlčkou")
    check(Translate.outputName(path: "/a/README", code: "en") == "README (en)", "meno: bez prípony")
    check(Translate.outputName(path: "/a/x.txt", code: "sk/../'x; rm") == "x (skxrm).txt", "meno: z kódu ostanú len a-z, 0-9 a pomlčka")
    check(Translate.outputName(path: "/a/" + String(repeating: "á", count: 400) + ".txt", code: "en").count < 170, "meno: dlhé meno sa skráti")
    check(Translate.isTranslatable("/x/A.DOCX") && Translate.isTranslatable("b.markdown") && !Translate.isTranslatable("d")
          && !Translate.isTranslatable("a.mka") && !Translate.isTranslatable("a.mp4") && !Translate.isTranslatable("a.xlsx"), "prípony na preklad")
    check(Translate.source("/x/F.MKV") == .film && Translate.source("a.webm") == .film && Translate.source("a.PDF") == .pdf && Translate.source("a.HEIC") == .image
          && Translate.source("a.tiff") == .image && Translate.source("a.srt") == .text && Translate.source("a.gif") == nil, "druh zdroja: film, PDF, obrázok, text")
    // Mená výsledkov pre film (Film.sk.srt), PDF a obrázok (.txt).
    check(Translate.outputName(path: "/m/Film (2020).mkv", code: "sk") == "Film (2020).sk.srt" && Translate.outputName(path: "/m/Film.mkv", code: "pt-br") == "Film.pt-BR.srt"
          && Translate.outputName(path: "/m/Film.webm", code: "sk", webVTT: true) == "Film.sk.vtt" && Translate.outputName(path: "/m/zmluva.pdf", code: "sk") == "zmluva (sk).txt"
          && Translate.outputName(path: "/m/foto.HEIC", code: "en") == "foto (en).txt" && Translate.outputName(path: "/m/a.srt", code: "sk") == "a (sk).srt",
          "meno: film Film.sk.srt, PDF a obrázok .txt, text ako predtým")
    // Titulkové stopy: predvolená stopa (rovnaké pravidlá ako default_track v jadre) a text položky.
    func track(_ id: Int, _ lang: String, text: Bool = true, forced: Bool = false, codecID: String = "S_TEXT/UTF8", reason: String = "") -> Translate.SubtitleTrack {
        Translate.SubtitleTrack(id: id, lang: lang, name: "", codec: "SubRip/SRT", codecID: codecID, forced: forced, isDefault: false, text: text, reason: reason)
    }
    let tracks = [track(1, "en"), track(2, "cs", codecID: "S_TEXT/ASS"), track(3, "sk", text: false, codecID: "S_HDMV/PGS", reason: "obrazové titulky sa nedajú preložiť"),
                  track(4, "en", forced: true), track(5, "de", codecID: "S_TEXT/WEBVTT")]
    check(Translate.defaultTrack(tracks, source: nil, target: nil) == 1 && Translate.defaultTrack(tracks, source: "cs", target: nil) == 2
          && Translate.defaultTrack(tracks, source: "de", target: "sk") == 5 && Translate.defaultTrack(tracks, source: "sk", target: nil) == 1
          && Translate.defaultTrack(tracks, source: "en", target: "en") == 2 && Translate.defaultTrack(tracks.filter { !$0.text }, source: nil, target: nil) == nil
          && Translate.defaultTrack([tracks[3], tracks[2]], source: nil, target: nil) == 4 && Translate.defaultTrack(tracks, source: "PT-BR", target: nil) == 1,
          "predvolená stopa: jazyk zdroja, prvá textová, cieľový jazyk a forced až keď nie je iná")
    check(tracks[1].isStyled && !tracks[0].isStyled && tracks[4].isWebVTT && tracks[2].title.contains(tracks[2].reason) && tracks[0].title.hasPrefix("1 · en · SubRip/SRT"),
          "text položky stopy: číslo, jazyk, kodek a dôvod pri obrazových")
    if case .tracks(let tp, let tag, let list, let missing, let message)? = TranslateEvent.from("tracks", ["path": "/a.mkv", "tag": 4, "missing": false, "message": "",
        "tracks": [["id": 0, "lang": "en\u{1B}", "name": "N", "codec": "SubRip/SRT", "codec_id": "S_TEXT/UTF8", "forced": true, "default": true, "text": true, "reason": ""],
                   ["id": -1, "text": true], ["id": 7, "lang": "sk", "text": "yes", "reason": "x"], "zle"]]) {
        check(tp == "/a.mkv" && tag == 4 && !missing && message.isEmpty && list.count == 2 && list[0].lang == "en"
              && list[0].forced && list[0].isDefault && list[0].text && list[1].id == 7 && !list[1].text, "udalosť tracks: overenie typov, záporné čísla a cudzie položky sa zahodia")
    } else { check(false, "udalosť tracks sa nerozpoznala") }
    check(TranslateEvent.from("failed", ["path": "/a.mkv", "missing_tool": true, "message": "Treba MKVToolNix"]) == .missingTool(path: "/a.mkv", message: "Treba MKVToolNix")
          && TranslateEvent.from("tracks", ["path": "/a.mkv", "missing": true, "message": "m"]) == .tracks(path: "/a.mkv", tag: 0, tracks: [], missing: true, message: "m"),
          "udalosti: chýbajúci MKVToolNix")
    var filmOptions = TranslateOptions(target: "sk", source: nil, tone: nil, model: "m")
    filmOptions.tracks = ["/a.mkv": 3]
    check((filmOptions.request(path: "/a.mkv")["track"] as? Int) == 3 && filmOptions.request(path: "/b.txt")["track"] == nil, "požiadavka start nesie stopu filmu")
    // Súbor s textami strán pre jadro: 0600, presný tvar mena, strany oddelené \u{0C}, odkaz namiesto priečinka sa odmietne.
    let pagesBase = base + "/pages-state"
    try? fm.createDirectory(atPath: pagesBase, withIntermediateDirectories: true)
    if let file = try? Translate.writePagesFile(["Prvá\u{0C}strana\u{7}", "Druhá"], stateBase: pagesBase) {
        let name = (file as NSString).lastPathComponent
        var st = stat()
        let mode = lstat(file, &st) == 0 ? Int(st.st_mode & 0o777) : -1
        let text = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
        check(file.hasPrefix(pagesBase + "/translate/extract-") && name.range(of: "^extract-[0-9a-f]{32}\\.txt$", options: .regularExpression) != nil && mode == 0o600
              && text == "Prvástrana\u{0C}Druhá\u{0C}", "súbor so stranami: meno, práva 0600, strany oddelené \\f, riadiace znaky preč")
    } else { check(false, "súbor so stranami sa nevytvoril") }
    let linkBase = base + "/pages-link", linkTarget = base + "/pages-elsewhere"
    try? fm.createDirectory(atPath: linkBase, withIntermediateDirectories: true)
    try? fm.createDirectory(atPath: linkTarget, withIntermediateDirectories: true)
    try? fm.createSymbolicLink(atPath: linkBase + "/translate", withDestinationPath: linkTarget)
    check((try? Translate.writePagesFile(["x"], stateBase: linkBase)) == nil && ((try? fm.contentsOfDirectory(atPath: linkTarget)) ?? ["x"]).isEmpty, "súbor so stranami: odkaz namiesto priečinka so stavmi sa odmietne")
    // Priečinok so stavmi zapisovateľný pre skupinu/ostatných sa sprísni na 0700 (je náš), až potom sa doň píše.
    let openBase = base + "/pages-open"
    try? fm.createDirectory(atPath: openBase + "/translate", withIntermediateDirectories: true, attributes: [.posixPermissions: 0o777])
    chmod(openBase + "/translate", 0o777)
    var openInfo = stat()
    let openFile = try? Translate.writePagesFile(["x"], stateBase: openBase)
    check(openFile != nil && lstat(openBase + "/translate", &openInfo) == 0 && (openInfo.st_mode & 0o077) == 0, "súbor so stranami: priečinok zapisovateľný pre ostatných sa sprísni na 0700")
    // Jedna strana, ktorú nemožno prerušiť, nezdrží prácu: čas aj zrušenie skončia čakanie hneď.
    let boundedStart = Date()
    var boundedSlow: String? = "nezlyhalo"
    do { boundedSlow = try QuickActions.bounded(seconds: 0.5, cancelled: { false }) { Thread.sleep(forTimeInterval: 5); return "x" } } catch { boundedSlow = nil }
    check(boundedSlow == nil && Date().timeIntervalSince(boundedStart) < 3, "strana PDF/obrázka: časový limit ukončí čakanie")
    let cancelStart = Date()
    var cancelledSlow: String? = "nezlyhalo"
    do { cancelledSlow = try QuickActions.bounded(seconds: 30, cancelled: { Date().timeIntervalSince(cancelStart) > 0.4 }) { Thread.sleep(forTimeInterval: 5); return "x" } } catch { cancelledSlow = nil }
    check(cancelledSlow == nil && Date().timeIntervalSince(cancelStart) < 3, "strana PDF/obrázka: zrušenie ukončí čakanie")
    check((try? QuickActions.bounded(seconds: 5, cancelled: { false }) { "hotovo" }) == "hotovo", "strana PDF/obrázka: rýchla práca vráti výsledok")
    // Obrázok nad stropom bodov (z hlavičky, bez dekódovania): PNG 20000 × 20000 s IHDR a bez dát sa odmietne ešte pred čítaním.
    var bigPNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, 0, 0, 0x4E, 0x20, 0, 0, 0x4E, 0x20, 8, 0, 0, 0, 0])
    bigPNG.append(contentsOf: [0, 0, 0, 0])
    try? bigPNG.write(to: URL(fileURLWithPath: base + "/big.png"))
    var bigError = ""
    do { _ = try QuickActions.documentPages(base + "/big.png", limits: true) } catch { bigError = error.localizedDescription }
    check(bigError.contains("100") || bigError.lowercased().contains("pixel") || bigError.contains("bodov"), "obrázok nad 100 Mpx sa odmietne z hlavičky (\(bigError))")
    check(Translate.cleanPage("a\u{0C}b\u{0}c\u{202E}d\ne\tf") == "abcd\ne\tf", "text strany: bez konca strany, nuly a smerových znakov")

    // Jazyky: úplný zoznam, názvy v jazykoch rozhrania, ľubovoľná dvojica jazykov, podpora jazykov modelom, slovník v požiadavke.
    check(Translate.languages.count >= 51 && Translate.languageName("zu") == "Zulu" && Translate.languageName("fil") == "Filipino"
          && Translate.languageName("de") == "German" && Translate.languageName("fr") == "French", "jazyky: \(Translate.languages.count) jazykov vrátane nových (bn, fa, fil, gu, kn, ml, mr, pa, sw, ta, te, ur, zu)")
    var emptyNames: [String] = []
    for ui in Lang.codes {
        for entry in Translate.languages where Translate.languageLabel(entry.code, ui: ui).trimmingCharacters(in: .whitespaces).isEmpty { emptyNames.append(ui + ":" + entry.code) }
    }
    check(emptyNames.isEmpty, "jazyky: každý jazyk má názov vo všetkých jazykoch rozhrania \(emptyNames.prefix(3))")
    check(Translate.languageLabel("fr", ui: "sk") == "Francúzština" && Translate.languageLabel("de", ui: "fr") == "Allemand"
          && Translate.languageLabel("es", ui: "es") == "Español" && Translate.languageLabel("pl", ui: "cs") == "Polština" && Translate.languageLabel("cs", ui: "pl") == "Czeski",
          "jazyky: názvy v jazyku rozhrania (sk, fr, es, cs, pl) s veľkým prvým písmenom")
    let sorted = Translate.sortedLanguages(ui: "sk").map(\.label)
    check(sorted == sorted.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending } && sorted.count == Translate.languages.count, "jazyky: zoznam je zoradený podľa názvu v jazyku rozhrania")
    let langCatalog: [[String: Any]] = [
        ["id": "translategemma:12b", "label": "TG 12B", "tier": "recommended", "name": "translategemma:12b", "languages": "all", "installed_as": "translategemma:12b"],
        ["id": "hy-mt3-1.8b", "label": "Hy-MT3", "tier": "minimum", "match": "hy-mt", "languages": "unknown", "installed_as": "hy-mt3:1.8b"],
        ["id": "x", "label": "X", "tier": "", "name": "xm", "languages": ["en", "de"], "installed_as": "xm"]]
    let langStatus = TranslateStatus.from(["state": "ready", "installed": ["translategemma:12b", "hy-mt3:1.8b", "xm"], "catalog": langCatalog])
    check(langStatus.catalog.map(\.languages) == ["all", "unknown", "list"] && langStatus.catalog[2].languageList == ["en", "de"]
          && langStatus.catalog[0].pullName == "translategemma:12b" && langStatus.catalog[1].pullName == nil, "katalóg: pole languages a názov pre ollama pull sa načítajú")
    check(langStatus.supports(model: "translategemma:12b", language: "de") == true && langStatus.supports(model: "translategemma:12b", language: "pt-br") == true
          && langStatus.supports(model: "translategemma:12b", language: "xx") == false && langStatus.supports(model: "hy-mt3:1.8b", language: "de") == nil
          && langStatus.supports(model: "xm", language: "fr") == false && langStatus.supports(model: "xm", language: "de") == true
          && langStatus.supports(model: "cudzí:1b", language: "de") == nil, "podpora jazykov modelom: všetky / neznáme / vlastný zoznam / model mimo katalógu")
    check(langStatus.languageWarning(model: "translategemma:12b", languages: [nil, "de"]).isEmpty
          && !langStatus.languageWarning(model: "xm", languages: ["en", "fr"]).isEmpty && langStatus.languageWarning(model: "xm", languages: ["en", "fr"]).contains("xm")
          && !langStatus.languageWarning(model: "hy-mt3:1.8b", languages: ["en"]).isEmpty && langStatus.languageWarning(model: "hy-mt3:1.8b", languages: [nil]).isEmpty
          && langStatus.languageWarning(model: "cudzí:1b", languages: ["xx"]).isEmpty, "upozornenie na jazyk modelu: len pre nepodporovaný/neznámy jazyk, model mimo katalógu a „Automaticky“ bez upozornenia")
    for (src, tgt) in [("en", "de"), ("en", "fr"), (nil, "de"), (nil, "fr")] as [(String?, String)] {
        let req = TranslateOptions(target: tgt, source: src, tone: nil, model: "translategemma:12b", glossary: "/g.txt").request(path: "/a/x.txt")
        check((req["target"] as? String) == tgt && (req["source"] as? String) == src && (req["glossary"] as? String) == "/g.txt",
              "požiadavka pre jadro: \(src ?? "automaticky") → \(tgt) so slovníkom")
    }
    check(TranslateOptions(target: "de", model: "m").request(path: "/a")["glossary"] == nil, "požiadavka bez slovníka nemá pole glossary")
    if case .glossary(let gp, let entries, let gm, _)? = TranslateEvent.from("glossary", ["path": "/g", "entries": 3, "message": "x\u{7}y"]) {
        check(gp == "/g" && entries == 3 && gm == "xy", "udalosť glossary: počet položiek a vyčistená správa")
    } else { check(false, "udalosť glossary sa nerozpoznala") }
    let savedDefaults = (Translate.defaultModel, Translate.defaultTarget, Translate.defaultTone)
    Translate.defaultModel = "m:1"; Translate.defaultTarget = "zz"; Translate.defaultTone = "evil"
    check(Translate.defaultModel == "m:1" && Translate.defaultTarget == "" && Translate.defaultTone == "", "predvolené voľby: neplatný jazyk a tón sa ignorujú")
    Translate.defaultTarget = "fr"; Translate.defaultTone = "informal"
    check(Translate.defaultTarget == "fr" && Translate.defaultTone == "informal", "predvolené voľby: jazyk a tón sa uložia")
    (Translate.defaultModel, Translate.defaultTarget, Translate.defaultTone) = savedDefaults
    // Slovníky po jazykoch: ukladanie, neplatný obsah, položka v menu AI.
    let savedGlossaries = UserDefaults.standard.object(forKey: "translateGlossaries")
    defer { UserDefaults.standard.set(savedGlossaries, forKey: "translateGlossaries") }
    UserDefaults.standard.set("nie je slovník", forKey: "translateGlossaries")
    check(TranslateGlossary.all.isEmpty, "slovníky: pokazený zápis sa ignoruje")
    UserDefaults.standard.set(["zz": "/a", "fr": "relativna.txt", "de": 5, "cs": "/ok.txt"] as [String: Any], forKey: "translateGlossaries")
    check(TranslateGlossary.all == ["cs": "/ok.txt"], "slovníky: len známe jazyky a absolútne cesty")
    UserDefaults.standard.removeObject(forKey: "translateGlossaries")
    TranslateGlossary.set("fr", "/g/fr.txt"); TranslateGlossary.set("de", "/g/de.txt"); TranslateGlossary.set("fr", nil)
    check(TranslateGlossary.all == ["de": "/g/de.txt"] && TranslateGlossary.path(for: "de") == "/g/de.txt", "slovníky: cesta pre každý jazyk sa uloží, odobratie zabudne len ten")
    let menuBefore = NSApp.mainMenu
    let menuOwner = AppDelegate()
    menuOwner.buildMainMenu()
    let aiItems = NSApp.mainMenu?.items.compactMap(\.submenu).first { $0.title == L("AI") }?.items ?? []
    check(aiItems.contains { $0.title == L("Slovníky prekladu…") && $0.action != nil && $0.target === menuOwner }, "slovníky: položka v menu AI")
    NSApp.mainMenu = menuBefore
    let pane = TranslateSettingsPane()
    pane.fill(langStatus, program: true)
    check(pane.view.arrangedSubviews.count >= 10, "karta Preklad: zostaví sa a ukáže katalóg")

    // Stav Ollamy: časovač starého dopytu nezruší novší a po invalidate()/vynútení nikto nedostane starý stav.
    if let python = TerminalCommand.python() {
        let core = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-status-\(Platform.pid).py")
        let count = core.path + ".n"
        try? """
        import os, sys, json, time
        for line in sys.stdin:
            if json.loads(line).get("cmd") == "status":
                open(sys.argv[1], "a").write("x")
                n = os.path.getsize(sys.argv[1])
                if n > 1:
                    time.sleep(1.5)
                print(json.dumps({"event": "status", "state": "missing", "ram": n}), flush=True)
        """.write(to: core, atomically: true, encoding: .utf8)
        let previous = TranslateConnection.testCommand
        TranslateConnection.testCommand = (python, ["-I", core.path, count])
        let controller = TranslateController()
        controller.statusTimeout = 3
        var got: [Int64] = []
        func until(_ n: Int) {
            let end = Date().addingTimeInterval(12)
            while got.count < n, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        }
        controller.refresh(force: false) { got.append($0.ram ?? -1) }
        until(1)
        RunLoop.main.run(until: Date().addingTimeInterval(2))   // časovač prvého dopytu (3 s) padne do druhého
        controller.refresh(force: true) { got.append($0.ram ?? -1) }
        until(2)
        check(got == [1, 2], "stav: časovač starého dopytu nezruší novší \(got)")
        got = []
        controller.refresh(force: true) { got.append($0.ram ?? -1) }
        controller.invalidate()
        controller.refresh(force: true) { got.append($0.ram ?? -1) }
        until(2)
        check(got == [4, 4], "stav: vynútené obnovenie počas dopytu spustí ešte jeden \(got)")
        TranslateConnection.testCommand = previous
        try? FileManager.default.removeItem(at: core)
        try? FileManager.default.removeItem(atPath: count)
    }

    // Čistenie a overenie udalostí.
    let st = TranslateStatus.from(["state": "hack", "model": 5, "installed": ["a\u{7}b", 3, "translategemma:4b"], "ram": -4, "recommended": "x",
                                   "message": "Ollama\u{202E} nebeží\u{1B}[31m", "catalog": [["id": "i", "label": "L", "tier": "evil", "note": "n", "disk": 1e99, "ram": "x"], ["label": "bez id"], 7]])
    check(st.state == "not_running" && st.model == nil && st.installed == ["translategemma:4b"] && st.ram == nil && st.recommended == "x"
          && !st.message.unicodeScalars.contains { $0.value < 32 || $0.value == 0x202E } && st.catalog.count == 1 && st.catalog[0].tier == "" && st.catalog[0].disk <= 10_000_000_000_000 && st.catalog[0].ram == 0,
          "stav: zlé typy, riadiace znaky a rozsahy sa nahradia bezpečnými hodnotami")
    let ok = TranslateStatus.from(["state": "ready", "model": "translategemma:12b", "installed": ["translategemma:12b"], "ram": 17_179_869_184.0,
                                   "recommended": "translategemma:12b", "catalog": [["id": "translategemma:12b", "label": "TranslateGemma 12B", "tier": "recommended", "note": "x", "installed_as": "translategemma:12b", "disk": 8_100_000_000, "ram": 17_179_869_184]]])
    check(ok.isReady && ok.pullName == "translategemma:12b" && ok.catalogModels.count == 1 && ok.hardwareLine.contains("TranslateGemma 12B")
          && TranslateStatus().pullName == "translategemma:12b" && TranslateStatus.from(["recommended": "translategemma:4b"]).pullName == "translategemma:4b", "stav: pripravené, odporúčaný model, názov na stiahnutie")
    check(TranslateEvent.from("progress", ["path": "/a", "done": 99, "total": 10, "percent": 500, "eta": -3, "last": "a\u{0}b"]) == .progress(path: "/a", done: 10, total: 10, percent: 99, eta: nil, last: "ab"),
          "udalosť progress: hotové najviac celkom, percentá do 99, záporný odhad sa zahodí")
    check(TranslateEvent.from("progress", ["done": true, "total": "x"]) == .progress(path: "", done: 0, total: 0, percent: 0, eta: nil, last: ""), "udalosť progress: zlé typy")
    check(TranslateEvent.from("failed", ["path": "/a", "cancelled": 1, "message": "x", "saved": ["done": 5, "total": 5]]) == .failed(path: "/a", cancelled: false, message: "x", saved: nil, isPartial: false),
          "udalosť failed: uložený stav musí byť čiastočný, cancelled len ako bool")
    check(TranslateEvent.from("failed", ["cancelled": true, "saved": ["done": 2, "total": 9]]) == .failed(path: "", cancelled: true, message: "", saved: (2, 9), isPartial: false), "udalosť failed: zrušené s uloženým stavom")
    check(TranslateEvent.from("partial", ["path": "/a", "output": "/a (sk, čiastočný).txt", "done": 2, "total": 5]) == .partial(path: "/a", output: "/a (sk, čiastočný).txt", done: 2, total: 5)
          && TranslateEvent.from("failed", ["path": "/a", "message": "m", "partial": true]) == .failed(path: "/a", cancelled: false, message: "m", saved: nil, isPartial: true),
          "udalosti partial a failed pri ukladaní doterajšieho prekladu")
    check(TranslateEvent.from("finished", ["path": "/a", "output": "/a (sk).txt", "warning": "w\u{7}"]) == .finished(path: "/a", output: "/a (sk).txt", warning: "w"), "udalosť finished")
    check(TranslateEvent.from("saved", ["path": "/a", "target": "sk", "done": 3, "total": 8]) == .saved(path: "/a", target: "sk", done: 3, total: 8, tag: 0)
          && TranslateEvent.from("mystery", [:]) == nil && TranslateEvent.from("error", ["message": "m"]) == .error("m"), "udalosti saved, error a neznáma")
    check(Translate.progressNote(percent: 42, eta: 200, last: "  veta   s\nmedzerami ") == "42 % · " + L("zostáva ~\(Translate.etaText(200))") + " · veta s medzerami"
          && Translate.progressNote(percent: 1, eta: nil, last: "") == "1 %" && Translate.etaText(0) == "1 s" && Translate.etaText(90) == "2 min" && Translate.etaText(7500) == "2 h 5 min", "text priebehu a odhadu")
    let opts = TranslateOptions(target: "sk", source: "en", tone: "formal", model: "m:1", resume: true, resumable: ["/a"])
    let ra = opts.request(path: "/a"), rb = opts.request(path: "/b")
    check((ra["cmd"] as? String) == "start" && (ra["resume"] as? Bool) == true && (rb["resume"] as? Bool) == false && (ra["source"] as? String) == "en"
          && (ra["tone"] as? String) == "formal" && (ra["state_dir"] as? String) == Translate.stateBase && TranslateOptions(target: "en", model: "m").request(path: "/a")["tone"] == nil,
          "požiadavka start: pokračovanie len pre súbory s uloženým stavom, voliteľné polia")
    check(CastClient.encode(ra) != nil, "požiadavka sa dá zakódovať do JSON riadku")

    // Hľadanie uložených prepisov v dialógu sa nikdy nezasekne: každá odpoveď, chyba aj zánik jadra ukončí čakanie.
    var lookup = SavedLookup()
    var tagA = lookup.begin(["/a", "/b"])
    check(lookup.pending == ["/a", "/b"], "dialóg: po začatí hľadania sa čaká na obe cesty")
    check(!lookup.handle(.saved(path: "/a", segments: 0, doneMs: 0, durationMs: nil, tag: tagA + 5, message: "")) && lookup.pending.count == 2, "dialóg: odpoveď z iného hľadania sa zahodí")
    check(lookup.handle(.saved(path: "/a", segments: 3, doneMs: 5000, durationMs: nil, tag: tagA, message: "")) && lookup.saved["/a"]?.segments == 3 && lookup.pending == ["/b"], "dialóg: odpoveď s uloženým stavom")
    check(lookup.handle(.saved(path: "/b", segments: 0, doneMs: 0, durationMs: nil, tag: tagA, message: "Model nie je model whisper.cpp (ggml): x")) && lookup.pending.isEmpty
          && lookup.error.hasPrefix("Model nie je"), "dialóg: odpoveď s chybou ukončí čakanie a chybu ukáže")
    tagA = lookup.begin(["/a"])
    check(lookup.error.isEmpty && lookup.handle(.error("jadro: zlá voľba")) && lookup.pending.isEmpty && lookup.error == "jadro: zlá voľba", "dialóg: udalosť error ukončí čakanie (tlačidlo sa nezasekne)")
    _ = lookup.begin(["/a", "/b"])
    lookup.connectionLost()
    check(lookup.pending.isEmpty && !lookup.error.isEmpty, "dialóg: zánik jadra ukončí čakanie")
    lookup.reset()
    check(!lookup.handle(.progress(path: "/a", percent: 5, doneMs: 0, durationMs: nil)) && lookup.error.isEmpty, "dialóg: cudzie udalosti stav nemenia")

    guard let python = TerminalCommand.python() else {
        print("preskočené: bez Pythonu 3 sa nedá skúsiť jadro ani falošný motor")
        exit(failed == 0 ? 0 : 1)
    }
    // Zhoda zoznamov s jadrom v Pythone (linux/rsc_translate.py) a skutočný rscc translate-serve.
    var root = ProcessInfo.processInfo.environment["RSC_ROOT"] ?? ""
    if root.isEmpty || !fm.fileExists(atPath: root + "/linux/rscc.py") {
        root = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
    }
    if !fm.fileExists(atPath: root + "/linux/rscc.py") { root = fm.currentDirectoryPath }
    let linux = root + "/linux"
    if fm.fileExists(atPath: linux + "/rscc.py") {
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: python)
        probe.arguments = ["-I", "-c", "import sys, json; sys.path.insert(0, sys.argv[1]); import rsc_translate as r; print(json.dumps({'l': r.LANGUAGES, 'e': sorted(r.EXTENSIONS), 'm': [sorted(r.media.MKV_EXTENSIONS), sorted(r.media.PDF_EXTENSIONS), sorted(r.media.IMAGE_EXTENSIONS)], 'p': [r.media.MAX_PAGES, r.media.MAX_PDF_BYTES, r.media.MAX_IMAGE_BYTES, r.media.MAX_TEXT_BYTES]}))", linux]
        let pipe = Pipe()
        probe.standardOutput = pipe
        probe.standardError = FileHandle.nullDevice
        try? probe.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        probe.waitUntilExit()
        let info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let pyLanguages = info?["l"] as? [String: String] ?? [:]
        let pyExtensions = Set(((info?["e"] as? [String]) ?? []).map { String($0.dropFirst()) })
        check(!pyLanguages.isEmpty && Dictionary(uniqueKeysWithValues: Translate.languages.map { ($0.code, $0.name) }) == pyLanguages,
              "zoznam jazykov v appke sa zhoduje s jadrom (linux/rsc_translate.py)")
        check(!pyExtensions.isEmpty && Translate.extensions == pyExtensions, "zoznam prípon v appke sa zhoduje s jadrom")
        let pyMedia = ((info?["m"] as? [[String]]) ?? []).map { Set($0.map { String($0.dropFirst()) }) }
        check(pyMedia.count == 3 && pyMedia[0] == Translate.filmExtensions && pyMedia[1] == Translate.pdfExtensions && pyMedia[2] == Translate.imageExtensions, "prípony filmov, PDF a obrázkov sa zhodujú s jadrom")
        let pyLimits = (info?["p"] as? [NSNumber])?.map { $0.int64Value } ?? []
        check(pyLimits == [Int64(Translate.maxPages), Translate.maxPDFBytes, Translate.maxImageBytes, Int64(Translate.maxTextBytes)], "stropy dokumentov sa zhodujú s jadrom")

        // Stav Ollamy v Pomocných nástrojoch a v okne: spustí ju appka sama, beží cudzia, beží naša, nastavenie vypnuté.
        let savedAuto = Translate.autoOllama
        defer { Translate.autoOllama = savedAuto }
        Translate.autoOllama = true
        var down = TranslateStatus.from(["state": "not_running", "can_start": true])
        var runningStatus = TranslateStatus.from(["state": "ready"])
        let toolPurpose = "p", toolHint = "h"
        var tool = Dependencies.ollamaTool(status: down, program: "/opt/homebrew/bin/ollama", hint: toolHint, purpose: toolPurpose, auto: true, byApp: false)
        check(down.canStart && down.autoStartable && tool.warning == nil && tool.found == "/opt/homebrew/bin/ollama · " + L("nebeží – appka ju spustí sama na čas prekladu") && tool.isFine,
              "Pomocné nástroje: Ollama nebeží, appka ju spustí sama – bez varovania")
        tool = Dependencies.ollamaTool(status: down, program: "/opt/homebrew/bin/ollama", hint: toolHint, purpose: toolPurpose, auto: false, byApp: false)
        check(tool.warning == L("nebeží – spustite ju: ollama serve") && tool.found == "/opt/homebrew/bin/ollama · " + L("nebeží"), "Pomocné nástroje: s vypnutým nastavením ostáva pôvodné varovanie")
        down = TranslateStatus.from(["state": "not_running", "can_start": false, "app_only": true])
        tool = Dependencies.ollamaTool(status: down, program: "/Applications/Ollama.app", hint: toolHint, purpose: toolPurpose, auto: true, byApp: false)
        check(down.appOnly && !down.autoStartable && tool.warning != nil, "Pomocné nástroje: nainštalovaná len aplikácia – appka ju nespúšťa, varovanie ostáva")
        tool = Dependencies.ollamaTool(status: runningStatus, program: "/opt/homebrew/bin/ollama", hint: toolHint, purpose: toolPurpose, auto: true, byApp: true)
        check(tool.found == "/opt/homebrew/bin/ollama · " + L("beží (spustila ju appka, po preklade sa zastaví)") && tool.warning == nil, "Pomocné nástroje: beží, spustila ju appka")
        tool = Dependencies.ollamaTool(status: runningStatus, program: "/opt/homebrew/bin/ollama", hint: toolHint, purpose: toolPurpose, auto: true, byApp: false)
        check(tool.found == "/opt/homebrew/bin/ollama · " + L("beží") && tool.warning == nil, "Pomocné nástroje: beží cudzia Ollama")
        Translate.autoOllama = false
        check(!TranslateStatus.from(["state": "not_running", "can_start": true]).autoStartable, "nastavenie vypnuté: Ollama sa nespúšťa sama")
        Translate.autoOllama = true
        runningStatus = TranslateStatus.from(["state": "ready", "can_start": true])
        check(!runningStatus.autoStartable, "bežiaca Ollama sa nespúšťa znova")
        // Ponuka Preložiť…: nebežiaca Ollama, ktorú appka spustí sama, ju nesmie vypnúť.
        let idle = TranslateStatus.from(["state": "not_running", "can_start": true, "installed": ["translategemma:4b"]])
        check(TranslateUI.menuState(idle).ready && TranslateUI.menuState(idle).suffix.isEmpty && TranslateUI.menuState(nil).ready
              && TranslateUI.menuState(runningStatus).ready, "ponuka Preložiť…: zapnutá, keď Ollamu spustí appka sama")
        check(!TranslateUI.menuState(TranslateStatus.from(["state": "missing"])).ready
              && !TranslateUI.menuState(TranslateStatus.from(["state": "not_running"])).ready, "ponuka Preložiť…: vypnutá bez modelu a bez Ollamy")
        Translate.autoOllama = false
        check(!TranslateUI.menuState(idle).ready && !TranslateUI.menuState(idle).suffix.isEmpty, "ponuka Preložiť…: vypnutá, keď sa Ollama sama spúšťať nemá")
        Translate.autoOllama = true
        check(TranslateEvent.from("ollama", ["state": "started_by_us"]) == .ollama(state: "started_by_us", cancelled: false, message: "")
              && TranslateEvent.from("ollama", ["state": "failed", "message": "x\u{1B}[31m", "cancelled": true]) == .ollama(state: "failed", cancelled: true, message: "x [31m".replacingOccurrences(of: " ", with: ""))
              && TranslateEvent.from("ollama", ["state": "bogus"]) == nil, "udalosť ollama: stavy sa overia, text sa vyčistí")
        check(TranslateOptions(target: "sk", source: nil, tone: nil, model: "m").request(path: "/x")["auto"] as? Bool == true, "požiadavka start nesie nastavenie auto")
        // Skutočný rscc translate-serve: stav (podľa toho, či Ollama beží), zlé požiadavky, uložený stav bez súboru.
        let file = base + "/real.txt"
        try? "Ahoj\n".write(toFile: file, atomically: true, encoding: .utf8)
        if let c = TranslateConnection(arguments: [linux + "/rscc.py", "translate-serve"], executable: python) {
            var events: [TranslateEvent] = []
            c.onEvent = { events.append($0) }
            do { try c.launch() } catch { check(false, "rscc translate-serve sa nespustil \(error)") }
            c.send(["cmd": "status"])
            spin(25) { events.contains { if case .status = $0 { return true } else { return false } } }
            var gotStatus: TranslateStatus?
            for case .status(let s) in events { gotStatus = s }
            check(gotStatus.map { ["not_running", "missing", "ready"].contains($0.state) && !$0.catalog.isEmpty } == true && gotStatus?.catalog.count == 4,
                  "rscc translate-serve: udalosť status s katalógom modelov (\(gotStatus?.state ?? "žiadna"))")
            events.removeAll()
            c.send(["cmd": "bogus"])
            c.send(["cmd": "start", "path": "relative.txt", "target": "sk"])
            c.send(["cmd": "start", "path": file, "target": "klingon"])
            c.send(["cmd": "start", "path": base, "target": "sk"])
            spin(10) { events.count >= 4 }
            check(events.count == 4 && events.allSatisfy { if case .error = $0 { return true } else { return false } }, "rscc translate-serve: zlé požiadavky dajú udalosť error")
            events.removeAll()
            let glossaryFile = base + "/gloss.txt"
            try? "printer = Drucker\n".write(toFile: glossaryFile, atomically: true, encoding: .utf8)
            try? "zlý riadok\n".write(toFile: base + "/gloss-bad.txt", atomically: true, encoding: .utf8)
            // Jadro overuje vždy len najnovší slovník (staršia čakajúca požiadavka sa zahodí) – preto jeden po druhom.
            c.send(["cmd": "check_glossary", "path": glossaryFile])
            spin(10) { events.count >= 1 }
            c.send(["cmd": "check_glossary", "path": base + "/gloss-bad.txt"])
            spin(10) { events.count >= 2 }
            var glossaryResults: [String: (Int, String)] = [:]
            for case .glossary(let gp, let n, let m, _) in events { glossaryResults[gp] = (n, m) }
            check(glossaryResults[glossaryFile]?.0 == 1 && glossaryResults[glossaryFile]?.1 == "" && !(glossaryResults[base + "/gloss-bad.txt"]?.1 ?? "").isEmpty,
                  "rscc translate-serve: check_glossary spočíta položky a ohlási zlý slovník")
            events.removeAll()
            c.send(["cmd": "start", "path": file, "target": "sk", "glossary": base + "/gloss-bad.txt"])
            spin(10) { !events.isEmpty }
            check({ if case .error(let m)? = events.first { return !m.isEmpty } else { return false } }(), "slovník pokazený po výbere: štart ho ohlási a nepreloží")
            // Okno Preložiť… a Nastavenia: bez skutočného okna uloženia a editora, jadro je skutočné.
            TranslateConnection.testCommand = (python, [linux + "/rscc.py", "translate-serve"])
            let realFolder = TranslateGlossary.folder, realEditor = TranslateGlossary.openEditor
            let realDiscard = GlossaryEditor.askDiscard, realBroken = GlossaryEditor.askBroken
            var edited: [String] = [], broken: [String] = []
            var asText = false, discard = true
            TranslateGlossary.folder = base + "/glossaries"
            TranslateGlossary.openEditor = { edited.append($0.path) }
            GlossaryEditor.askDiscard = { discard }
            GlossaryEditor.askBroken = { broken.append($0); return asText }
            let realAssigned = TranslateGlossary.askAssigned, realChanged = GlossaryEditor.askChanged
            let realOriginal = GlossaryEditor.askOpenOriginal, realOverwrite = GlossaryEditor.askOverwrite, realQuit = GlossaryEditor.askQuit
            var assignedAsked: [String] = []
            TranslateGlossary.askAssigned = { assignedAsked.append($0); return .new }
            var opened: [GlossaryEditor] = []
            func drive(_ step: @escaping (GlossaryEditor) -> Void) { GlossaryEditor.testRun = { opened.append($0); step($0) } }
            func read(_ path: String) -> String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }
            func write(_ path: String, _ text: String) { try? text.write(toFile: path, atomically: true, encoding: .utf8) }
            func mode(_ path: String) -> Int { ((try? fm.attributesOfItem(atPath: path))?[.posixPermissions] as? Int) ?? 0 }
            let frFile = base + "/g-fr.txt", deFile = base + "/g-de.txt"
            let newFile = TranslateGlossary.folder + "/" + TranslateGlossary.fileName("de")
            let header = L("# Jedna dvojica na riadok: zdroj = cieľ") + "\n"
            write(frFile, "printer = imprimante\n"); write(deFile, "printer = Drucker\n")
            UserDefaults.standard.removeObject(forKey: "translateGlossaries")
            TranslateGlossary.set("fr", frFile); TranslateGlossary.set("de", deFile)
            let window = TranslateDialog(paths: [file], status: TranslateStatus())
            _ = window.makeGlossaryArea()
            func target(_ code: String) { window.useTargetForTest(code); spin(20) { !window.glossaryShown.checking } }
            target("fr")
            check(window.chosenGlossary == frFile && window.glossaryShown.name == "g-fr.txt" && window.glossaryRemember.state == .on, "slovníky: predvýber podľa cieľového jazyka")
            target("de")
            check(window.chosenGlossary == deFile, "slovníky: predvýber nasleduje cieľový jazyk")
            // Nový… → zrušené: nič nevznikne a výber ostane.
            drive { $0.cancelClicked() }
            window.newGlossary()
            check(assignedAsked == [deFile], "slovníky: Nový… najprv ponúkne slovník, ktorý jazyk už má")
            check(!fm.fileExists(atPath: TranslateGlossary.folder) && window.chosenGlossary == deFile, "editor slovníka: Zrušiť nič nevytvorí a výber ostane")
            drive { editor in
                editor.set(0, 0, " Green Valley ")
                check(editor.rows.count == 2 && !editor.saveButton.isEnabled && editor.problemShown == L("Riadok \(1): doplňte obe strany."),
                      "editor slovníka: nový prázdny riadok pribudne sám a polovičná dvojica sa nedá uložiť")
                editor.set(0, 1, "Green Valley")
                check(editor.saveButton.isEnabled && editor.problemShown.isEmpty, "editor slovníka: úplná dvojica sa dá uložiť")
                check(editor.paste("printer\tDrucker\r\nMr. Smith = Herr Smith\n\n", at: 1, column: 0)
                      && editor.rows.map(\.source) == [" Green Valley ", "printer", "Mr. Smith", ""] && editor.rows[1].target == "Drucker" && editor.rows[2].target == "Herr Smith",
                      "editor slovníka: vložené dva stĺpce a riadky „a = b“ naplnia riadky")
                check(!editor.paste("jedno slovo\n", at: 3, column: 0), "editor slovníka: obyčajný text sa vloží do bunky ako zvyčajne")
                editor.saveClicked()
            }
            window.newGlossary()
            spin(20) { !window.glossaryShown.checking }
            check(read(newFile) == header + "Green Valley = Green Valley\nprinter = Drucker\nMr. Smith = Herr Smith\n" && window.chosenGlossary == newFile
                  && window.glossaryShown.error.isEmpty && window.glossaryRemember.state == .off && mode(newFile) == 0o600 && mode(TranslateGlossary.folder) == 0o700,
                  "editor slovníka: Nový… uloží súbor v priečinku appky (len pre používateľa), vyberie ho a nastavenie nemení")
            target("fr")
            check(window.chosenGlossary == newFile && TranslateGlossary.all == ["fr": frFile, "de": deFile] && window.glossaryRemember.state == .off,
                  "slovníky: ručná voľba ostáva po zmene jazyka a nastavenie nemení")
            window.glossaryRemember.performClick(nil)
            check(TranslateGlossary.path(for: "fr") == newFile, "slovníky: „Používať vždy“ uloží slovník pre jazyk")
            window.glossaryRemember.performClick(nil)
            check(TranslateGlossary.path(for: "fr") == frFile, "slovníky: odškrtnutie vráti doterajší")
            // „Preložiť“ slovník overí znova: zlý nechá okno otvorené s chybou, po oprave súboru sa pokračuje.
            let realFinish = TranslateDialog.finish
            var pressed = 0
            TranslateDialog.finish = { _ in pressed += 1 }
            write(newFile, "bez oddelovaca\n")
            window.translateClicked()
            spin(20) { !window.glossaryShown.checking }
            check(pressed == 0 && !window.glossaryShown.error.isEmpty && window.chosenGlossary == newFile, "slovníky: slovník pokazený po výbere nechá okno otvorené s chybou")
            write(newFile, "x = y\n")
            window.translateClicked()
            spin(20) { pressed > 0 }
            check(pressed == 1 && window.glossaryShown.error.isEmpty, "slovníky: po oprave súboru sa preklad spustí")
            window.clearGlossary()
            window.translateClicked()
            check(pressed == 2, "slovníky: bez slovníka sa preklad spustí hneď")
            TranslateDialog.finish = realFinish
            target("de")
            check(window.chosenGlossary == nil, "slovníky: ručne zrušený sa po zmene jazyka nevráti")
            window.closeForTest()
            // Úprava existujúceho súboru: poznámky a nezmenené riadky ostanú, ako boli; odkaz ostane odkazom.
            let kept = base + "/s-komentarmi.txt", linked = base + "/odkaz.txt"
            write(kept, "# moje poznámky\n\n  a=b\nc = d\n# koniec\ne = f\n")
            try? fm.createSymbolicLink(atPath: linked, withDestinationPath: kept)
            opened = []
            drive { $0.saveClicked() }
            check(TranslateGlossary.edit(linked, code: "fr")?.path == linked && read(kept) == "# moje poznámky\n\n  a=b\nc = d\n# koniec\ne = f\n",
                  "editor slovníka: Uložiť bez zmien súbor neprepíše")
            drive { editor in
                editor.set(1, 1, "dé"); editor.remove([2]); editor.set(2, 0, "g"); editor.set(2, 1, "h = i")
                editor.saveClicked()
            }
            _ = TranslateGlossary.edit(linked, code: "fr")
            check((try? fm.destinationOfSymbolicLink(atPath: linked)) != nil && read(kept) == "# moje poznámky\n\n  a=b\nc = dé\n# koniec\ng = h = i\n",
                  "editor slovníka: zmeny zachovajú poznámky aj nezmenené riadky, odkaz ostane odkazom [\(read(kept))]")
            // Neuložené zmeny: Zrušiť sa pýta.
            var asked = 0
            GlossaryEditor.askDiscard = { asked += 1; return discard }
            discard = false
            drive { editor in
                editor.set(0, 1, "zmena"); editor.cancelClicked()
                check(asked == 1 && editor.changed, "editor slovníka: Zrušiť sa pri neuložených zmenách pýta")
                discard = true; editor.cancelClicked()
            }
            let before = read(kept)
            check(TranslateGlossary.edit(kept, code: "fr") == nil && asked == 2 && read(kept) == before, "editor slovníka: po zahodení sa nič nezapíše")
            drive { $0.cancelClicked() }
            _ = TranslateGlossary.edit(kept, code: "fr")
            check(asked == 2, "editor slovníka: bez zmien sa Zrušiť nepýta")
            drive { editor in
                for (source, target, message) in [("a=b", "c", L("Riadok \(1): výraz v origináli nesmie obsahovať „=“ ani začínať znakom „#“.")),
                                                  ("#a", "c", L("Riadok \(1): výraz v origináli nesmie obsahovať „=“ ani začínať znakom „#“.")),
                                                  (String(repeating: "x", count: 101), "c", L("Riadok \(1): najviac \(100) znakov na každej strane.")),
                                                  ("a", "c\u{7}", L("Riadok \(1): obsahuje riadiaci znak."))] {
                    editor.set(0, 0, source); editor.set(0, 1, target)
                    check(editor.problemShown == message && !editor.saveButton.isEnabled, "editor slovníka: neplatná dvojica sa nedá uložiť (\(message))")
                }
                editor.set(0, 0, String(repeating: "x", count: 100)); editor.set(0, 1, "c")
                check(editor.saveButton.isEnabled, "editor slovníka: 100 znakov je v poriadku")
                editor.paste((0..<201).map { "s\($0)\tt" }.joined(separator: "\n"), at: 0, column: 0)
                check(editor.problemShown == L("Najviac \(200) položiek (teraz \(editor.rows.count - 1)).") && !editor.saveButton.isEnabled, "editor slovníka: najviac 200 položiek")
                editor.cancelClicked()
            }
            _ = TranslateGlossary.edit(kept, code: "fr")
            // Súbor, ktorý sa nedá prečítať, sa neprepíše; ponúkne sa textový editor s číslom riadku.
            let badFile = base + "/zly.txt"
            write(badFile, "a = b\nzlý riadok\n")
            opened = []; edited = []; asText = true
            check(TranslateGlossary.edit(badFile, code: "fr") == nil && opened.isEmpty && broken.last?.contains("2") == true && edited == [badFile]
                  && read(badFile) == "a = b\nzlý riadok\n", "editor slovníka: nečitateľný súbor sa neotvorí v tabuľke ani neprepíše, ponúkne sa text")
            asText = false
            // Súbor len na čítanie sa neprepíše.
            let locked = base + "/len-citanie.txt"
            write(locked, "a = b\n")
            chmod(locked, 0o444)
            drive { editor in
                editor.set(0, 1, "z"); editor.saveClicked()
                check(editor.problemShown.hasPrefix(L("Slovník sa nepodarilo uložiť.")), "editor slovníka: chyba zápisu sa ukáže v okne")
                editor.cancelClicked()
            }
            check(TranslateGlossary.edit(locked, code: "fr") == nil && read(locked) == "a = b\n", "editor slovníka: súbor len na čítanie ostane")
            // Tabuľka .csv: pôvodný súbor ostane, úprava sa uloží ako kópia v appke.
            let csv = base + "/z-tabulky.csv"
            write(csv, "\u{feff}printer;imprimante\r\n\"a; b\";\"c \"\"d\"\"\";;\r\n")
            drive { editor in
                check(editor.rows.map(\.source) == ["printer", "a; b", ""] && editor.rows[1].target == "c \"d\"", "editor slovníka: CSV s bodkočiarkami a úvodzovkami")
                editor.set(0, 1, "l’imprimante"); editor.saveClicked()
            }
            let copy = TranslateGlossary.edit(csv, code: "cs")
            check(copy?.path == TranslateGlossary.folder + "/" + TranslateGlossary.fileName("cs") && read(csv).contains("printer;imprimante")
                  && read(copy?.path ?? "") == header + "printer = l’imprimante\na; b = c \"d\"\n", "editor slovníka: úprava CSV uloží kópiu, pôvodný súbor nemení")
            // Nový slovník, keď už taký v appke je: upraví sa ten, nič sa nestratí.
            drive { editor in check(editor.rows.count == 2 && editor.rows[0].source == "x", "editor slovníka: Nový… nad existujúcim súborom ho otvorí"); editor.cancelClicked() }
            UserDefaults.standard.removeObject(forKey: "translateGlossaries")
            _ = TranslateGlossary.new("de")
            check(read(newFile) == "x = y\n", "editor slovníka: existujúci slovník ostal")
            // Súbor zmenený na disku, kým bol otvorený: Zrušiť (nič), Uložiť ako nový súbor, Načítať znova.
            let shared = base + "/zdielany.txt"
            for choice in [GlossaryEditor.ChangedChoice.cancel, .saveNew, .reload] {
                write(shared, "a = b\n")
                var asked = 0, shown: [String] = []
                GlossaryEditor.askChanged = { _, _ in asked += 1; return choice }
                drive { editor in
                    editor.set(0, 1, "moje"); write(shared, "a = cudzie\nc = d\n"); editor.saveClicked()
                    shown = editor.rows.map(\.target)
                    if choice != .saveNew { editor.cancelClicked() }
                }
                discard = true
                let result = TranslateGlossary.edit(shared, code: "hu")
                check(asked == 1 && read(shared) == "a = cudzie\nc = d\n", "editor slovníka: cudzie zmeny sa neprepíšu (\(choice))")
                if choice == .saveNew { check(result != nil && result?.path != shared && read(result?.path ?? "") == "a = moje\n", "editor slovníka: uloženie ako nový súbor") }
                if choice == .reload { check(shown == ["cudzie", "d", ""], "editor slovníka: Načítať znova ukáže obsah z disku (\(shown))") }
                if choice == .cancel { check(shown == ["moje", ""] && result == nil, "editor slovníka: po Zrušiť ostanú moje zmeny v okne") }
            }
            // Zmazaný alebo premenovaný súbor: ponúkne sa uloženie inam (bez „Načítať znova“), zmeny sa nestratia.
            for (kind, name) in [("zmazaný", "prec.txt"), ("premenovaný", "premenovany.txt"), ("tabuľka", "prec.csv")] {
                let lost = base + "/" + name
                write(lost, kind == "tabuľka" ? "a;b\n" : "a = b\n")
                var seen: [Bool] = []
                GlossaryEditor.askChanged = { gone, assigns in seen = [gone, assigns]; return .saveNew }
                drive { editor in
                    editor.set(0, 1, "moje")
                    if kind == "premenovaný" { try? fm.moveItem(atPath: lost, toPath: lost + ".bak") } else { try? fm.removeItem(atPath: lost) }
                    editor.saveClicked()
                }
                let made = TranslateGlossary.edit(lost, code: "hu", assigns: true)
                check(seen == [true, true] && made != nil && read(made?.path ?? "").contains("a = moje"),
                      "editor slovníka: \(kind) súbor – zmeny sa dajú uložiť ako nový (\(seen))")
            }
            // Dva zápisy toho istého výrazu (zložený a rozložený znak) ostanú v obsahu pre dávku dva.
            let spellings = base + "/nfc-nfd.txt"
            write(spellings, "caf\u{e9} = a\ncafe\u{301} = b\n")
            if let answer = GlossaryCore.ask(["cmd": "glossary_read", "path": spellings]), let connection = TranslateConnection() {
                _ = answer
                var map: NSDictionary?
                connection.onEvent = { if case .glossary(_, _, _, let found) = $0 { map = found } }
                try? connection.launch()
                connection.send(["cmd": "check_glossary", "path": spellings])
                spin(20) { map != nil }
                var options = TranslateOptions(target: "de", model: "m")
                options.glossaryEntries = map
                let sent = (try? JSONSerialization.data(withJSONObject: options.request(path: "/x")))
                    .flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }?["glossary_entries"] as? NSDictionary
                check(map?.count == 2 && sent?.count == 2, "slovníky: zložený a rozložený zápis výrazu sa nezlejú (\(map?.count ?? -1), \(sent?.count ?? -1))")
                connection.onEvent = nil
                connection.close()
            } else {
                check(false, "slovníky: jadro pre obsah dávky sa nespustilo")
            }
            // Otvoriť ako text s chybou v tabuľke.
            write(shared, "a = b\n")
            edited = []
            drive { editor in
                editor.set(0, 0, "x"); editor.asTextClicked()
                check(edited.isEmpty && editor.problemShown.contains(L("Riadok \(1): doplňte obe strany.")), "editor slovníka: nový s chybou sa neotvorí a povie prečo")
                editor.cancelClicked()
            }
            _ = TranslateGlossary.new("it")
            var originalAsked = 0, openOriginal = false
            GlossaryEditor.askOpenOriginal = { _ in originalAsked += 1; return openOriginal }
            drive { editor in
                editor.set(0, 1, ""); editor.asTextClicked()
                check(originalAsked == 1 && edited.isEmpty, "editor slovníka: so zmenami a chybou sa najprv opýta")
                openOriginal = true; editor.asTextClicked()
                check(edited == [shared] && read(shared) == "a = b\n", "editor slovníka: otvorí pôvodný súbor a nič nezapíše")
            }
            _ = TranslateGlossary.edit(shared, code: "hu")
            // Nad limit: Nastavenia nepriradia, „Otvoriť ako text“ otvorí pôvodný bez zápisu.
            let over = base + "/privela.txt"
            write(over, (0..<201).map { "s\($0) = t\n" }.joined())
            edited = []
            drive { $0.asTextClicked() }
            _ = TranslateGlossary.edit(over, code: "hu")
            check(edited == [over], "editor slovníka: nad limit bez zmien otvorí pôvodný súbor")
            // Vloženie jedného stĺpca cez vyplnené riadky sa pýta.
            write(shared, "a = b\nc = d\n")
            var overwrite = false, cells = 0
            GlossaryEditor.askOverwrite = { cells = $0; return overwrite }
            drive { editor in
                editor.paste("x\ny", at: 0, column: 1, always: true)
                check(cells == 2 && editor.rows.map(\.target) == ["b", "d", ""], "editor slovníka: vloženie cez vyplnené bunky sa bez súhlasu neurobí")
                overwrite = true; editor.paste("x\ny", at: 0, column: 1, always: true)
                check(editor.rows.map(\.target) == ["x", "y", ""], "editor slovníka: po súhlase sa prepíšu")
                editor.paste((0..<1001).map { "s\($0)" }.joined(separator: "\n"), at: 0, column: 0)
                check(editor.rows.count == 3 && editor.problemShown.contains("1000"), "editor slovníka: priveľa vložených riadkov sa odmietne")
                // Ukončenie appky s neuloženými zmenami.
                var quitAsked = 0
                GlossaryEditor.askQuit = { quitAsked += 1; return false }
                check(!GlossaryEditor.confirmQuit() && quitAsked == 1, "editor slovníka: ukončenie s neuloženými zmenami sa pýta")
                editor.cancelClicked()
            }
            _ = TranslateGlossary.edit(shared, code: "hu")
            check(GlossaryEditor.confirmQuit(), "editor slovníka: zatvorený editor ukončeniu nebráni")
            UserDefaults.standard.removeObject(forKey: "translateGlossaries")
            // Otvoriť ako text: nový slovník sa najprv uloží.
            edited = []
            drive { $0.set(0, 0, "a"); $0.set(0, 1, "b"); $0.asTextClicked() }
            let textual = TranslateGlossary.new("pl")
            check(textual != nil && edited == [textual?.path ?? ""] && read(textual?.path ?? "") == header + "a = b\n", "editor slovníka: „Otvoriť ako text“ uloží a otvorí")
            TranslateGlossary.set("de", base + "/niet.txt")
            let missing = TranslateDialog(paths: [file], status: TranslateStatus())
            _ = missing.makeGlossaryArea()
            missing.useTargetForTest("de")
            spin(20) { !missing.glossaryShown.checking }
            check(missing.chosenGlossary == nil && missing.glossaryShown.name == L("Bez slovníka") && missing.glossaryShown.error.contains("niet.txt"),
                  "slovníky: chýbajúci súbor z Nastavení ukáže chybu a nepoužije sa")
            missing.closeForTest()
            UserDefaults.standard.removeObject(forKey: "translateGlossaries")
            let settings = TranslateSettingsPane()
            func labels(_ view: NSView) -> [String] { ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap(labels) }
            check(labels(settings.glossaryList) == [L("Žiadny jazyk zatiaľ nemá vlastný slovník.")], "slovníky: prázdny zoznam v Nastaveniach")
            settings.glossaryLanguage.selectItem(at: settings.glossaryLanguage.itemArray.firstIndex { ($0.representedObject as? String) == "fr" } ?? 0)
            drive { $0.set(0, 0, "a"); $0.set(0, 1, "b"); $0.saveClicked() }
            settings.newGlossary()
            let settingsFile = TranslateGlossary.folder + "/" + TranslateGlossary.fileName("fr")
            check(TranslateGlossary.all == ["fr": settingsFile] && labels(settings.glossaryList).contains { $0.contains(TranslateGlossary.fileName("fr")) },
                  "slovníky: Nový… v Nastaveniach priradí súbor jazyku")
            settings.addGlossary(URL(fileURLWithPath: frFile), code: "fr")
            check(TranslateGlossary.all == ["fr": frFile], "slovníky: pridanie nahradí priradenie jazyka")
            broken = []
            settings.usePicked(URL(fileURLWithPath: badFile), code: "fr")
            check(TranslateGlossary.all == ["fr": frFile] && broken.count == 1, "slovníky: zlý vybraný súbor sa nepriradí a povie sa prečo")
            settings.usePicked(URL(fileURLWithPath: base + "/privela.txt"), code: "fr")
            check(TranslateGlossary.all == ["fr": frFile] && broken.count == 2 && broken.last?.contains("200") == true, "slovníky: nad limit sa nepriradí a povie sa prečo")
            broken.removeLast()
            settings.usePicked(URL(fileURLWithPath: csv), code: "es")
            check(TranslateGlossary.path(for: "es") == csv && broken.count == 1, "slovníky: CSV z tabuľky sa dá vybrať rovno")
            drive { $0.set(0, 1, "upravené"); $0.saveClicked() }
            settings.editGlossary(csv, code: "es")
            check(TranslateGlossary.path(for: "es") == TranslateGlossary.folder + "/" + TranslateGlossary.fileName("es"), "slovníky: po úprave CSV sa priradí kópia")
            // Pomoc sa rozbalí pod odkazom; odkazy sa otvoria len po kliknutí.
            let realOpen = GlossaryHelpView.open
            var links: [String] = []
            GlossaryHelpView.open = { links.append($0.absoluteString) }
            check(settings.glossaryHelp.isHidden && links.isEmpty, "slovníky: pomoc je zbalená a nič sa samo neotvára")
            for case let button as NSButton in settings.glossaryHelp.arrangedSubviews { button.performClick(nil) }
            check(links == GlossaryHelpView.terminology.map(\.0) && links.allSatisfy { $0.hasPrefix("https://") }, "slovníky: odkazy na terminológiu")
            GlossaryHelpView.open = realOpen
            UserDefaults.standard.removeObject(forKey: "translateGlossaries")
            glossaryLayoutChecks { check($0, $1) }
            GlossaryEditor.testRun = nil
            GlossaryEditor.askDiscard = realDiscard
            GlossaryEditor.askBroken = realBroken
            TranslateGlossary.folder = realFolder
            TranslateGlossary.openEditor = realEditor
            TranslateGlossary.askAssigned = realAssigned
            GlossaryEditor.askChanged = realChanged
            GlossaryEditor.askOpenOriginal = realOriginal
            GlossaryEditor.askOverwrite = realOverwrite
            GlossaryEditor.askQuit = realQuit
            TranslateConnection.testCommand = nil
            let snapshot = TranslateOptions(target: "de", source: nil, tone: nil, model: "m", glossary: "/g.txt", glossaryEntries: ["a": "b"]).request(path: "/x")
            check(snapshot["glossary"] == nil && snapshot["glossary_entries"] as? [String: String] == ["a": "b"], "slovníky: dávka posiela obsah zo spustenia, nie súbor")
            events.removeAll()
            c.send(["cmd": "saved", "path": file, "target": "sk", "state_dir": base + "/state", "tag": 7])
            spin(10) { !events.isEmpty }
            check(events.first == .saved(path: file, target: "sk", done: 0, total: 0, tag: 7), "rscc translate-serve: bez uloženého stavu saved = 0")
            check(!fm.fileExists(atPath: base + "/real (sk).txt"), "nič sa nepreložilo bez požiadavky")
            // Priečinok so stavmi, ktorý je odkaz, sa odmietne (nikdy sa doň nezapisuje).
            let evil = base + "/evil", target = base + "/elsewhere"
            try? fm.createDirectory(atPath: evil, withIntermediateDirectories: true)
            try? fm.createDirectory(atPath: target, withIntermediateDirectories: true)
            try? fm.createSymbolicLink(atPath: evil + "/translate", withDestinationPath: target)
            events.removeAll()
            c.send(["cmd": "saved", "path": file, "target": "sk", "state_dir": evil, "tag": 1])
            spin(10) { events.count >= 2 }
            check(events.contains { if case .error = $0 { return true } else { return false } } && events.contains(.saved(path: file, target: "sk", done: 0, total: 0, tag: 1))
                  && ((try? fm.contentsOfDirectory(atPath: target)) ?? ["x"]).isEmpty, "rscc translate-serve: odkaz namiesto priečinka so stavmi sa odmietne")
            // Titulkové stopy: súbor, čo nie je film, dá správu (nie pád); neplatná stopa a pages_file sú zlé požiadavky.
            events.removeAll()
            c.send(["cmd": "tracks", "path": file, "tag": 5])
            c.send(["cmd": "start", "path": file, "target": "sk", "track": 9999])
            c.send(["cmd": "start", "path": file, "target": "sk", "pages_file": base + "/state/translate/notes.txt"])
            spin(15) { events.count >= 3 }
            check(events.contains { if case .tracks(_, 5, let list, _, let message) = $0 { return list.isEmpty && !message.isEmpty } else { return false } }
                  && events.filter { if case .error = $0 { return true } else { return false } }.count == 2, "rscc translate-serve: tracks pri súbore, čo nie je film, a zlé požiadavky track a pages_file")
            c.close()
            spin(3) { !c.isRunning }
            check(!c.isRunning, "rscc translate-serve skončí po quit")
        } else { check(false, "TranslateConnection sa nevytvorila") }

        // close() nezabije jadro, ktoré ešte zastavuje Ollamu (pôvodne SIGKILL ~1,2 s po quit), a neblokuje.
        let lateScript = base + "/late-quit.py", lateMark = base + "/late-quit.done"
        try? "import sys, time\nsys.stdin.buffer.read()\ntime.sleep(3)\nopen(sys.argv[1], 'w').write('ok')\n".write(toFile: lateScript, atomically: true, encoding: .utf8)
        if let slow = TranslateConnection(arguments: [lateScript, lateMark], executable: python), (try? slow.launch()) != nil {
            let began = Date()
            slow.close()
            let blocked = Date().timeIntervalSince(began)
            spin(10) { fm.fileExists(atPath: lateMark) }
            check(blocked < 0.5 && fm.fileExists(atPath: lateMark), "TranslateConnection.close: jadro dostane čas dokončiť upratovanie, UI nečaká")
        } else { check(false, "TranslateConnection (pomalý koniec) sa nespustila") }

        // Ollama spustená appkou: falošný program `ollama` a krátka výdrž; skutočný rscc translate-serve drží Ollamu cez OllamaKeeper.
        let fakeBin = base + "/fake-ollama"
        let fakePid = base + "/fake-ollama.pid"
        let fakePort = 20000 + Int(getpid()) % 20000
        let fakeScript = """
        #!\(python)
        import http.server, os, sys
        if sys.argv[1:] != ["serve"]: sys.exit(2)
        open("\(fakePid)", "w").write(str(os.getpid()))
        host, _, port = os.environ["OLLAMA_HOST"].rpartition(":")
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def do_GET(self):
                data = b'{"version":"0.0.fake"}'
                self.send_response(200); self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
        http.server.ThreadingHTTPServer((host, int(port)), H).serve_forever()
        """
        try? fakeScript.write(toFile: fakeBin, atomically: true, encoding: .utf8)
        chmod(fakeBin, 0o755)
        setenv("RSCC_TRANSLATE_PORT", String(fakePort), 1)
        setenv("RSC_TEST_OLLAMA", fakeBin, 1)
        setenv("RSC_TEST_OLLAMA_GRACE", "1", 1)
        setenv("RSC_TEST_OLLAMA_LOGS", base + "/fake-ollama-logs", 1)
        func fakeAlive() -> Bool {
            guard let text = try? String(contentsOfFile: fakePid, encoding: .utf8), let pid = Int32(text) else { return false }
            return kill(pid, 0) == 0
        }
        TranslateConnection.testCommand = (python, [linux + "/rscc.py", "translate-serve"])
        defer { TranslateConnection.testCommand = nil }
        let keeper = OllamaKeeper.shared
        var acquired: (Bool, String)?
        keeper.acquire { acquired = ($0, $1) }
        spin(40) { acquired != nil }
        check(acquired?.0 == true && keeper.state == .ours && keeper.runsByUs && fakeAlive(), "OllamaKeeper: Ollama nebeží, appka ju spustí (\(String(describing: acquired)))")
        keeper.release()
        check(keeper.stopsSoon, "OllamaKeeper: po poslednom preklade sa o chvíľu zastaví")
        spin(20) { keeper.state == .idle }
        check(keeper.state == .idle && !fakeAlive(), "OllamaKeeper: po výdrži sa naša Ollama zastaví")
        acquired = nil
        keeper.acquire { acquired = ($0, $1) }
        spin(40) { acquired != nil }
        keeper.release()
        keeper.keepRunning()
        spin(3) { false }
        check(keeper.state == .ours && keeper.kept && !keeper.stopsSoon && fakeAlive(), "OllamaKeeper: „Nechať bežať“ ju nezastaví po výdrži")
        keeper.stopNow()
        spin(20) { keeper.state == .idle }
        check(keeper.state == .idle && !keeper.kept && !fakeAlive(), "OllamaKeeper: „Zastaviť teraz“ ju zastaví")
        // „Zastaviť teraz“ nezabije Ollamu pod rukami preklade: kým ju niekto drží, čaká; riadok ho vtedy ani neponúka.
        acquired = nil
        keeper.acquire { acquired = ($0, $1) }
        spin(40) { acquired != nil }
        keeper.release()
        keeper.keepRunning()
        check(keeper.canStopNow, "OllamaKeeper: nechaná bežať a nepoužitá – „Zastaviť teraz“ sa ponúka")
        var again: (Bool, String)?
        keeper.acquire { again = ($0, $1) }
        spin(40) { again != nil }
        check(!keeper.canStopNow && keeper.isHeld, "OllamaKeeper: kým ju používa preklad, „Zastaviť teraz“ sa neponúka")
        keeper.stopNow()
        spin(2) { false }
        check(fakeAlive() && keeper.state == .ours, "OllamaKeeper: „Zastaviť teraz“ počas prekladu Ollamu nezabije")
        keeper.release()
        spin(20) { keeper.state == .idle }
        check(keeper.state == .idle && !fakeAlive(), "OllamaKeeper: odložené zastavenie sa vykoná po poslednom preklade")
        // Dve súbežné držby (dialóg + fronta) a dve uvoľnenia: jadro nesmie nechať Ollamu bežať.
        var firstDone: (Bool, String)?, secondDone: (Bool, String)?
        keeper.acquire { firstDone = ($0, $1) }
        keeper.acquire { secondDone = ($0, $1) }
        spin(40) { firstDone != nil && secondDone != nil }
        check(firstDone?.0 == true && secondDone?.0 == true && keeper.isHeld, "OllamaKeeper: dve súbežné držby sa obe vybavia")
        keeper.release()
        check(keeper.isHeld && !keeper.stopsSoon, "OllamaKeeper: po prvom uvoľnení ju ešte niekto drží")
        keeper.release()
        spin(20) { keeper.state == .idle }
        check(keeper.state == .idle && !fakeAlive(), "OllamaKeeper: po dvoch držbách a dvoch uvoľneniach sa Ollama zastaví")
        acquired = nil
        keeper.acquire { acquired = ($0, $1) }
        spin(40) { acquired != nil }
        keeper.shutdownForQuit()
        spin(20) { !fakeAlive() }
        check(!fakeAlive(), "OllamaKeeper: pri ukončení appky sa naša Ollama zastaví")
        // Program nie je k dispozícii: chyba s textom, nič sa nedrží.
        setenv("RSC_TEST_OLLAMA", "", 1)
        let failing = OllamaKeeper()
        var failed2: (Bool, String)?
        failing.acquire { failed2 = ($0, $1) }
        spin(40) { failed2 != nil }
        check(failed2?.0 == false && !(failed2?.1 ?? "").isEmpty && !failing.isHeld && failing.state == .idle, "OllamaKeeper: bez programu ollama chyba s textom a nič sa nedrží")
        unsetenv("RSCC_TRANSLATE_PORT"); unsetenv("RSC_TEST_OLLAMA"); unsetenv("RSC_TEST_OLLAMA_GRACE"); unsetenv("RSC_TEST_OLLAMA_LOGS")
    } else {
        print("preskočené: linux/rscc.py sa nenašiel (RSC_ROOT)")
    }

    // Falošný motor: fronta, priebeh, výsledok, Stop bežiaceho aj čakajúceho súboru.
    let log = base + "/requests.log"
    let script = base + "/fake_translate.py"
    let fake = """
    import sys, json, time
    def out(o):
        sys.stdout.write(json.dumps(o) + "\\n"); sys.stdout.flush()
    log = open(sys.argv[1], "a")
    req_path = ""
    for line in sys.stdin:
        log.write(line); log.flush()
        req = json.loads(line)
        cmd = req.get("cmd")
        if cmd == "start":
            p = req["path"]
            req_path = p
            if p.endswith("quick.txt"):
                out({"event": "progress", "path": p, "done": 1, "total": 2, "percent": 50, "eta": 5, "last": "pol"})
                out({"event": "finished", "path": p, "output": p + ".out", "warning": "pozor"})
            else:
                out({"event": "progress", "path": p, "done": 1, "total": 4, "percent": 25, "eta": None, "last": "prvá veta"})
        elif cmd == "stop":
            out({"event": "failed", "path": req_path, "cancelled": True, "message": "Zrušené.", "saved": {"done": 1, "total": 4}})
        elif cmd == "quit":
            break
    """
    try? fake.write(toFile: script, atomically: true, encoding: .utf8)
    TranslateConnection.testCommand = (python, ["-I", script, log])
    defer { TranslateConnection.testCommand = nil }
    var made: [[String]] = []
    let controller = TranslateController.shared
    let before = ShredTasks.all.count
    controller.enqueue(paths: [base + "/quick.txt", base + "/slow.txt", base + "/third.txt"],
                       options: TranslateOptions(target: "sk", source: nil, tone: nil, model: "translategemma:4b")) { made.append($0) }
    let tasks = Array(ShredTasks.all.dropFirst(before))
    check(tasks.count == 3 && tasks.allSatisfy { $0.isMedia && $0.isQuick } && tasks[0].title == L("Prekladám: „\("quick.txt")“"), "fronta: jeden riadok v Prenosoch na súbor")
    spin(15) { if case .succeeded = tasks[0].state { return tasks[1].note.hasPrefix("25 %") } else { return false } }
    if case .succeeded = tasks[0].state {
        check(tasks[0].done == 100 && (tasks[0].resultText ?? "").hasPrefix(L("Preložené: \("quick.txt.out")")) && (tasks[0].resultText ?? "").contains("pozor") && made == [[base + "/quick.txt.out"]],
              "prvý súbor: výsledok, varovanie a zoznam vzniknutých súborov")
    } else { check(false, "prvý súbor sa nedokončil: \(tasks[0].statusText)") }
    check(tasks[1].isActive && tasks[1].note.hasPrefix("25 %") && tasks[1].done == 25 && tasks[2].isActive && tasks[2].note == L("Čaká na rad…"),
          "druhý súbor beží s priebehom, tretí čaká na rad (jeden naraz)")
    tasks[2].cancel()
    spin(5) { !tasks[2].isActive }
    check({ if case .cancelled = tasks[2].state { return true } else { return false } }() && tasks[1].isActive, "Stop čakajúceho súboru: zruší sa bez spustenia, bežiaci ide ďalej")
    tasks[1].cancel()
    spin(10) { !tasks[1].isActive }
    check({ if case .cancelled = tasks[1].state { return true } else { return false } }()
          && tasks[1].statusText == L("Zrušené – rozpracovaný preklad sa uložil (\(1) z \(4)). Môžete v ňom pokračovať."), "Stop bežiaceho súboru: motor uloží stav a riadok to povie")
    spin(3) { false }
    let requests = ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    let starts = requests.filter { ($0["cmd"] as? String) == "start" }
    check(starts.count == 2 && (starts[0]["path"] as? String) == base + "/quick.txt" && (starts[1]["path"] as? String) == base + "/slow.txt"
          && starts.allSatisfy { ($0["model"] as? String) == "translategemma:4b" && ($0["target"] as? String) == "sk" && ($0["resume"] as? Bool) == false }, "motor dostal požiadavky start len pre 2 súbory (tretí sa nikdy nespustil)")
    // Okno s prekladom naživo: celý text po poradí, ohraničený, Zastaviť, Pokračovať, doterajší preklad, zavretie, držby Ollamy.
    liveWindow: do {
        let liveScript = base + "/fake-live.py", liveLog = base + "/live.log", gate = base + "/live.gate"
        try? """
        import sys, json, os, threading, time
        def out(o):
            sys.stdout.write(json.dumps(o) + "\\n"); sys.stdout.flush()
        log = open(sys.argv[1], "a")
        path = ""
        def progress(p, done, text="", **more):
            out(dict({"event": "progress", "path": p, "done": done, "total": 4, "percent": done * 25, "eta": 130, "last": text.strip(), "text": text}, **more))
        def rest(p):
            while not os.path.exists(sys.argv[2]):
                time.sleep(0.02)
            progress(p, 3, "tretia\\n")
            progress(p, 4, "<b>štvrtá</b>\\u202e\\u0007\\n")
            out({"event": "finished", "path": p, "output": p + ".out", "warning": ""})
        for line in sys.stdin:
            log.write(line); log.flush()
            r = json.loads(line)
            cmd = r.get("cmd")
            if cmd == "start":
                path = r["path"]
                if r.get("resume"):
                    progress(path, 2, "prvá\\ndruhá\\n")
                else:
                    progress(path, 0)
                    progress(path, 1, "prvá\\n")
                    progress(path, 2, "druhá\\n")
                if r.get("resume") or path.endswith("live2.txt"):
                    threading.Thread(target=rest, args=(path,), daemon=True).start()
            elif cmd == "stop":
                out({"event": "failed", "path": path, "cancelled": True, "message": "Zrušené.", "saved": {"done": 2, "total": 4}})
            elif cmd == "partial":
                open(r["path"] + ".partial", "w").write("x")
                out({"event": "partial", "path": r["path"], "output": r["path"] + ".partial", "done": 2, "total": 4})
            elif cmd == "ollama_acquire":
                out({"event": "ollama", "state": "external"})
            elif cmd == "quit":
                break
        """.write(toFile: liveScript, atomically: true, encoding: .utf8)
        let previous = TranslateConnection.testCommand
        TranslateConnection.testCommand = (python, ["-I", liveScript, liveLog, gate])
        // Hlásenia (uložený doterajší preklad) sa zavrú samy.
        let closer = Timer(timeInterval: 0.3, repeats: true) { _ in if NSApp.modalWindow != nil { NSApp.abortModal() } }
        RunLoop.main.add(closer, forMode: .common)
        defer { closer.invalidate(); TranslateConnection.testCommand = previous }
        var windows: [TranslateWindowController] = []
        controller.showWindow = { group, picked in
            TranslateWindowController.show(group, picked)
            if let window = group.window as? TranslateWindowController, !windows.contains(where: { $0 === window }) { windows.append(window) }
        }
        defer { controller.showWindow = nil }
        for name in ["live1.txt", "live2.txt"] { fm.createFile(atPath: base + "/" + name, contents: Data("x".utf8)) }
        var made: [String] = []
        let rows = ShredTasks.all.count
        let sessions = controller.enqueue(paths: [base + "/live1.txt", base + "/live2.txt"],
                                          options: TranslateOptions(target: "sk", source: nil, tone: nil, model: "translategemma:4b")) { made += $0 }
        let first = Array(ShredTasks.all.dropFirst(rows))
        check(windows.count == 1 && windows[0].window.isVisible && first.count == 2 && first.allSatisfy { $0.openAction?.title == L("Zobraziť preklad") },
              "okno prekladu: otvorí sa pri spustení, jedno na dávku, riadky majú „Zobraziť preklad“")
        guard let view = windows.first else { check(false, "okno prekladu sa neotvorilo"); break liveWindow }
        spin(15) { view.testText == "prvá\ndruhá\n" }
        check(view.testText == "prvá\ndruhá\n", "okno prekladu: preložený text pribúda naživo (\(view.testText.debugDescription))")
        check(view.testStatus.contains(L("Súbor \(1) z \(2)")) && view.testStatus.contains(L("\(2) z \(4)")) && view.testStatus.contains("50 %")
              && view.testStatus.contains(L("zostáva ~\("2 min")")) && view.testHeading.name == "live1.txt" && view.testHeading.target.contains("translategemma:4b")
              && view.testButtons.stop && !view.testButtons.resume && !view.testButtons.partial && view.testProgress == 50,
              "okno prekladu: súbor, poradie, počet úsekov, percentá, odhad a model (\(view.testStatus))")
        check(view.testHeading.target.hasPrefix(L("Preložiť do") + ": " + Translate.languageLabel("sk") + " · "),
              "okno prekladu: cieľový jazyk je v jazyku rozhrania, nie po anglicky (\(view.testHeading.target))")
        view.testClose()
        check(!view.window.isVisible && first[0].isActive, "okno prekladu: Zavrieť zavrie len okno, preklad ide ďalej")
        first[0].openAction?.run()
        check(view.window.isVisible && sessions[0].batch?.window === view && view.testText == "prvá\ndruhá\n" && windows.count == 1,
              "okno prekladu: riadok ho otvorí znova s textom")
        view.testStop()
        spin(10) { sessions[0].state == .stopped && sessions[1].state == .running && sessions[1].done == 2 }
        check(sessions[0].state == .stopped && sessions[1].state == .running && view.testSession === sessions[0] && view.testButtons.resume && view.testButtons.partial
              && !view.testButtons.stop && view.testStatus.contains("2") && view.testText == "prvá\ndruhá\n",
              "okno prekladu: po Zastaviť ostane na súbore s Pokračovať, ďalší súbor beží (\(view.testStatus))")
        view.testPartial()
        spin(10) { !sessions[0].savedFiles.isEmpty && NSApp.modalWindow == nil }
        check(sessions[0].savedFiles == [base + "/live1.txt.partial"] && !view.testSaved.hidden && view.testSaved.lines == [L("Uložené: \("live1.txt.partial")")]
              && made == [base + "/live1.txt.partial"], "okno prekladu: Uložiť doterajší preklad… vytvorí súbor a okno ho ukáže")
        view.testContinue()
        check(sessions[0].state == .waiting && view.testSession === sessions[0] && view.testStatus.contains(L("Čaká na rad…")) && !view.testButtons.resume
              && view.testSaved.hidden && OllamaKeeper.shared.isHeld && ShredTasks.all.count == rows + 3,
              "okno prekladu: Pokračovať zaradí ten istý súbor bez okna Preložiť… a drží Ollamu")
        fm.createFile(atPath: gate, contents: Data())
        spin(20) { sessions[0].state == .finished && sessions[1].state == .finished }
        let whole = "prvá\ndruhá\ntretia\n<b>štvrtá</b>\n"
        check(sessions[0].state == .finished && sessions[1].state == .finished && view.testText == whole,
              "okno prekladu: pokračovanie, celý text po poradí bez opakovania, obyčajný a bez riadiacich znakov (\(view.testText.debugDescription))")
        check(!view.testSaved.hidden && view.testSaved.lines == [L("Uložené: \("live1.txt.out")")] && !view.testButtons.resume && view.testButtons.copy
              && view.testProgress == 100 && view.testStatus.contains(L("\(4) z \(4)")), "okno prekladu: po dokončení „Uložené: …“ a Ukázať v paneli (\(view.testStatus))")
        view.testCopy()
        check(NSPasteboard.general.string(forType: .string) == "prvá\ndruhá\ntretia\n<b>štvrtá</b>", "okno prekladu: Kopírovať text")
        first[1].openAction?.run()
        check(view.testSession === sessions[1] && view.testHeading.name == "live2.txt" && view.testText == whole && view.testStatus.contains(L("Súbor \(2) z \(2)")),
              "okno prekladu: riadok druhého súboru ukáže jeho preklad v tom istom okne")
        spin(3) { !OllamaKeeper.shared.isHeld }
        check(!OllamaKeeper.shared.isHeld, "okno prekladu: po poslednom preklade sa držba Ollamy uvoľní")
        let starts = ((try? String(contentsOfFile: liveLog, encoding: .utf8)) ?? "").split(separator: "\n")
            .compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }.filter { ($0["cmd"] as? String) == "start" }
        check(starts.map { $0["resume"] as? Bool } == [false, false, true] && starts.last?["model"] as? String == "translategemma:4b"
              && starts.last?["target"] as? String == "sk", "okno prekladu: pokračovanie ide s pôvodnými voľbami a s resume")
        // Zastaviť čakajúce pokračovanie a držba Ollamy.
        try? fm.removeItem(atPath: gate)
        sessions[0].hasSaved = true
        controller.resume(sessions[0])
        controller.resume(sessions[0])   // druhé stlačenie nič nepridá
        check(ShredTasks.all.count == rows + 4, "okno prekladu: Pokračovať sa nezdvojí")
        controller.stop(sessions[0])
        spin(10) { !sessions[0].isRunning && !OllamaKeeper.shared.isHeld }
        check(sessions[0].state == .stopped && !OllamaKeeper.shared.isHeld, "okno prekladu: po zastavení sa držba Ollamy uvoľní")
        // Dlhá kniha: v pamäti aj v okne ostáva len koniec; kto si odroloval hore, ostane tam.
        let long = sessions[1]
        long.restart(long.options)
        long.batch?.picked = long
        let lines = (0..<5000).map { "riadok \($0) " + String(repeating: "x", count: 90) + "\n" }
        var appends = 0
        let began = Date()
        for index in stride(from: 0, to: lines.count, by: 25) {
            long.progress(done: index + 25, total: lines.count, eta: nil, note: "", text: lines[index..<index + 25].joined(), cut: false)
            appends += 1
        }
        check(long.text.cut && view.testNotes.cut && view.testText == long.text.value as String && view.testText.utf16.count <= LiveText.most
              && view.testText.utf16.count >= LiveText.keep / 2 && view.testText.hasSuffix(lines[4999]) && view.testText.hasPrefix("riadok "),
              "okno prekladu: pri dlhom texte sa drží len koniec (\(view.testText.utf16.count) znakov, \(appends) prírastkov za \(String(format: "%.1f", Date().timeIntervalSince(began))) s)")
        view.window.layoutIfNeeded()
        view.testScroll.contentView.scroll(to: .zero)
        long.progress(done: 4999, total: 5000, eta: nil, note: "", text: "nový riadok\n", cut: false)
        check(view.testScroll.contentView.bounds.minY < 1 && view.testText.hasSuffix("nový riadok\n"), "okno prekladu: kto si odroloval hore, ostane tam")
        view.testClose()
        // Obrázky okna v šiestich jazykoch (zastavený s uloženým súborom = najviac tlačidiel, a bežiaci); nič sa nesmie orezať.
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        var cut: [String] = []
        for code in Lang.codes {
            UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            UserDefaults.standard.setVolatileDomain(arguments.merging(["language": code]) { _, new in new }, forName: UserDefaults.argumentDomain)
            for state in ["stopped", "running"] {
                let group = TranslateBatch { _ in }
                let options = TranslateOptions(target: "sk", source: nil, tone: nil, model: "translategemma:12b")
                group.sessions = ["Zmluva o dielo – príloha č. 2 (konečné znenie po pripomienkach).docx", "b.txt"].map { TranslateSession(path: base + "/" + $0, options: options, batch: group) }
                let shown = group.sessions[0]
                shown.text.add((1...30).map { "\($0). Zmluvné strany sa dohodli na týchto podmienkach dodania a platby." }.joined(separator: "\n") + "\n", cut: true)
                (shown.done, shown.total, shown.eta) = (120, 340, 4000)
                shown.state = state == "stopped" ? .stopped : .running
                shown.startedByUs = true
                if state == "stopped" {
                    shown.hasSaved = true
                    shown.message = L("Zrušené – rozpracovaný preklad sa uložil (\(120) z \(340)). Môžete v ňom pokračovať.")
                    shown.savedFiles = [base + "/Zmluva (sk, čiastočný).docx"]
                }
                let picture = TranslateWindowController(batch: group)
                picture.window.layoutIfNeeded()
                // Cieľový jazyk je v jazyku rozhrania (nie po anglicky v každom jazyku).
                let language = ["sk": "Slovenčina", "en": "Slovak", "fr": "Slovaque", "es": "Eslovaco", "cs": "Slovenština", "pl": "Słowacki"][code] ?? "?"
                if !picture.testHeading.target.contains(": \(language) · ") { cut.append("\(code) \(state): jazyk v nadpise \(picture.testHeading.target)") }
                guard let content = picture.window.contentView else { continue }
                if content.frame.width > 641 || content.frame.height > 461 { cut.append("\(code) \(state): okno \(content.frame.size)") }
                func walk(_ view: NSView) {
                    if view.isHidden { return }
                    if let button = view as? NSButton, !button.title.isEmpty {
                        let frame = button.convert(button.bounds, to: content)
                        if button.frame.width + 1 < button.intrinsicContentSize.width || frame.minX < 0 || frame.maxX > content.bounds.width { cut.append("\(code): \(button.title)") }
                    }
                    if !(view is NSScrollView) { view.subviews.forEach(walk) }
                }
                walk(content)
                if let folder = ProcessInfo.processInfo.environment["RSC_SHOT"], let rep = content.bitmapImageRepForCachingDisplay(in: content.bounds) {
                    picture.window.effectiveAppearance.performAsCurrentDrawingAppearance {
                        content.wantsLayer = true
                        content.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
                    }
                    content.cacheDisplay(in: content.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/live-\(code)-\(state).png"))
                }
            }
        }
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        check(cut.isEmpty, "okno prekladu: v šiestich jazykoch sa nič neoreže \(cut)")
        for task in ShredTasks.all.dropFirst(rows) { ShredTasks.remove(task) }
        // Zavreté okno dávky, v ktorej nič nebeží, sa uvoľní; po odobratí riadka nezostane ani dávka. „Pokračovať“ čaká na Ollamu.
        controller.showWindow = { group, picked in TranslateWindowController.show(group, picked) }
        try? fm.removeItem(atPath: gate)
        weak var freedBatch: TranslateBatch?
        weak var freedWindow: TranslateWindowController?
        let before = ShredTasks.all.count
        autoreleasepool {
            let session = controller.enqueue(paths: [base + "/live1.txt"], options: TranslateOptions(target: "sk", source: nil, tone: nil, model: "m")) { _ in }[0]
            freedBatch = session.batch
            freedWindow = session.batch?.window as? TranslateWindowController
            spin(10) { session.done > 0 }
            controller.stop(session)
            spin(10) { !session.isRunning && !OllamaKeeper.shared.isHeld }
            session.hasSaved = true
            controller.resume(session)
            check(session.state == .waiting && OllamaKeeper.shared.isHeld, "okno prekladu: Pokračovať počká, kým Ollama odpovie")
            spin(10) { session.state == .running }
            check(session.state == .running, "okno prekladu: po odpovedi Ollamy sa pokračuje")
            controller.stop(session)
            spin(10) { !session.isRunning && !OllamaKeeper.shared.isHeld }
            freedWindow?.testClose()
            spin(5) { freedBatch?.window == nil }
            check(freedBatch != nil && freedBatch?.window == nil, "okno prekladu: zavreté okno bez bežiacej úlohy sa uvoľní, riadok ostáva")
            ShredTasks.all.dropFirst(before).last?.openAction?.run()
            check(freedBatch?.window != nil, "okno prekladu: riadok ho po uvoľnení otvorí znova")
            freedWindow = freedBatch?.window as? TranslateWindowController
            freedWindow?.testClose()
            for task in ShredTasks.all.dropFirst(before) { ShredTasks.remove(task) }
        }
        spin(5) { freedBatch == nil && freedWindow == nil }
        check(freedBatch == nil && freedWindow == nil, "okno prekladu: po zavretí a odobratí riadkov sa uvoľní dávka aj okno")
        controller.showWindow = nil
    }
    // Okno otvorené z odpovede jadra (appka práve spustila Ollamu): odpoveď o uloženom preklade musí doraziť, kým je okno otvorené.
    do {
        let savedScript = base + "/fake-saved.py"
        try? """
        import sys, json
        for line in sys.stdin:
            r = json.loads(line)
            if r.get("cmd") == "saved":
                print(json.dumps({"event": "saved", "path": r["path"], "target": r["target"], "done": 0, "total": 0, "tag": r["tag"]}), flush=True)
            elif r.get("cmd") == "quit":
                break
        """.write(toFile: savedScript, atomically: true, encoding: .utf8)
        let previous = TranslateConnection.testCommand
        TranslateConnection.testCommand = (python, ["-I", savedScript])
        let small = TranslateStatus.from(["state": "ready", "installed": ["translategemma:4b"], "model": "translategemma:4b", "recommended": "tg-4b",
                                          "catalog": [["id": "tg-4b", "label": "TranslateGemma 4B", "name": "translategemma:4b", "installed_as": "translategemma:4b",
                                                       "disk": 3_300_000_000, "ram": 8_589_934_592, "note": "Rýchly, no kvalita je zreteľne slabšia (české slová, chybné rody)."]]])
        var opened = false, enabled = false, finished = false, cut: [String] = []
        TranslateDialog.testRun = { alert in
            opened = true
            spin(15) { alert.buttons.first?.isEnabled == true }
            enabled = alert.buttons.first?.isEnabled == true
            // Žiadna viditeľná poznámka nesmie byť nižšia, než potrebuje jej text pri svojej šírke.
            func walk(_ view: NSView) {
                if view.isHidden { return }
                if let field = view as? NSTextField, let cell = field.cell, cell.wraps, !field.stringValue.isEmpty {
                    let need = cell.cellSize(forBounds: NSRect(x: 0, y: 0, width: field.frame.width, height: 10_000)).height
                    if field.frame.height + 1 < need { cut.append(field.stringValue) }
                }
                view.subviews.forEach(walk)
            }
            alert.accessoryView?.layoutSubtreeIfNeeded()
            if let view = alert.accessoryView {
                walk(view)
                if view.frame.height + 1 < view.fittingSize.height { cut.append("okno \(Lang.current)") }
            }
            if let folder = ProcessInfo.processInfo.environment["RSC_SHOT"] {   // obrázky okna na prezretie
                alert.layout()
                if let view = alert.window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/\(Lang.current).png"))
                }
            }
            guard Lang.current == "sk" else { return .alertSecondButtonReturn }
            // Raz naozaj: otvorené okno sa stlačením „Preložiť“ zatvorí s výsledkom (poistka ho po 15 s zavrie).
            let limit = Date().addingTimeInterval(15)
            let clicker = Timer(timeInterval: 0.2, repeats: true) { timer in
                if Date() > limit { timer.invalidate(); NSApp.abortModal() }
                else if alert.window.isVisible, alert.buttons.first?.isEnabled == true { timer.invalidate(); alert.buttons.first?.performClick(nil) }
            }
            RunLoop.main.add(clicker, forMode: .common)
            defer { clicker.invalidate() }
            return alert.runModal()
        }
        var chosen: [String] = []
        let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        func speak(_ code: String) {
            UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            UserDefaults.standard.setVolatileDomain(arguments.merging(["language": code]) { _, new in new }, forName: UserDefaults.argumentDomain)
        }
        var seen: Set<String> = []
        for code in Lang.codes {
            speak(code)
            opened = false; enabled = false; finished = false
            DispatchQueue.main.async {
                TranslateUI.present(paths: [base + "/quick.txt"], status: small, listings: [:]) { options in
                    if let options { chosen.append(options.model) }
                    finished = true
                }
            }
            spin(25) { finished }
            seen.insert(L("Preložiť do"))
            check(opened && enabled && finished, "okno Preložiť otvorené z odpovede jadra (\(code)): kontrola uloženého prekladu dobehne a „Preložiť“ sa zapne")
        }
        UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        check(chosen == ["translategemma:4b"], "okno Preložiť: skutočné okno sa stlačením „Preložiť“ zatvorí s voľbami, Zrušiť nevráti nič")
        check(small.catalog.count == 1 && seen.count >= 5 && cut.isEmpty, "okno Preložiť: poznámky sa zalomia celé vo všetkých jazykoch \(cut)")
        TranslateDialog.testRun = nil
        TranslateConnection.testCommand = previous
    }
    // Sťahovanie a mazanie modelov z katalógu (falošné jadro: nič sa nesťahuje) a inštalácia Ollamy.
    let modelScript = base + "/fake-models.py", modelLog = base + "/models.log"
    try? """
    import sys, json
    log = open(sys.argv[1], "a")
    def out(event): print(json.dumps(event), flush=True)
    for line in sys.stdin:
        r = json.loads(line); log.write(line); log.flush()
        cmd, model = r.get("cmd"), r.get("model")
        if cmd == "pull":
            last = model
            if model == "gemma4:e2b":
                out({"event": "pull", "model": model, "state": "progress", "done": 1220000000, "total": 6980000000, "percent": 17})
                continue
            out({"event": "pull", "model": model, "state": "progress", "done": 1000000, "total": 4000000, "percent": 25})
            if model.endswith(":4b"):
                out({"event": "pull", "model": model, "state": "finished"})
            elif model.endswith(":27b"):
                out({"event": "pull", "model": model, "state": "failed", "cancelled": False, "message": "plný disk"})
        elif cmd == "pull_stop":
            out({"event": "pull", "model": last, "state": "failed", "cancelled": True, "message": "Zrušené."})
        elif cmd == "remove":
            out({"event": "removed", "model": model, "ok": True, "message": ""})
        elif cmd == "unfinished_delete":
            out({"event": "unfinished", "ok": True, "freed": 2000000, "kept": 0, "message": ""})
        elif cmd == "quit":
            break
    """.write(toFile: modelScript, atomically: true, encoding: .utf8)
    let queueCommand = TranslateConnection.testCommand
    TranslateConnection.testCommand = (python, ["-I", modelScript, modelLog])
    let downloads = ModelDownloads.shared
    let rows = ShredTasks.all.count
    downloads.start(model: "translategemma:12b")
    let row = ShredTasks.all.dropFirst(rows).first
    spin(15) { downloads.current?.percent == 25 }
    check(downloads.current?.model == "translategemma:12b" && row?.done == 25 && row?.title == L("Sťahujem model \("translategemma:12b")") && row?.isMedia == true,
          "model: sťahovanie má priebeh a riadok v Prenosoch")
    downloads.start(model: "translategemma:4b")
    check(ShredTasks.all.count == rows + 1 && downloads.current?.model == "translategemma:12b", "model: naraz beží jedno sťahovanie")
    row?.cancel()
    spin(10) { downloads.current == nil }
    check(downloads.current == nil && { if case .cancelled? = row?.state { return true } else { return false } }() && downloads.message?.isError == false,
          "model: Zrušiť v Prenosoch preruší sťahovanie bez chyby")
    downloads.start(model: "translategemma:4b")
    let done = ShredTasks.all.last
    spin(10) { downloads.current == nil }
    check({ if case .succeeded? = done?.state { return true } else { return false } }() && downloads.message?.isError == false, "model: dokončené sťahovanie")
    downloads.start(model: "translategemma:27b")
    let failedRow = ShredTasks.all.last
    spin(10) { downloads.current == nil }
    check(downloads.message?.text == "plný disk" && downloads.message?.isError == true && failedRow?.errors == ["plný disk"], "model: chyba sa ukáže")
    downloads.startRemoval(model: "translategemma:4b")
    spin(10) { downloads.removing == nil }
    check(downloads.removing == nil && downloads.message?.text == L("Model \("translategemma:4b") je zmazaný."), "model: zmazanie")
    let sent = ((try? String(contentsOfFile: modelLog, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    check(sent.filter { ($0["cmd"] as? String) == "remove" }.map { $0["model"] as? String } == ["translategemma:4b"], "model: jadro dostane na zmazanie len zvolenú značku")
    spin(2) { false }
    for task in ShredTasks.all.dropFirst(rows) { ShredTasks.remove(task) }
    downloads.startUnfinishedRemoval()
    spin(10) { downloads.removing == nil }
    check(downloads.removing == nil && downloads.message?.text == L("Nedokončené sťahovanie je zmazané (uvoľnené \(Translate.size(2_000_000))).")
          && downloads.message?.isError == false, "model: zmazanie nedokončeného sťahovania")
    let asksUnfinished = ModelDownloads.confirmUnfinished(size: 2_000_000)
    check(asksUnfinished.buttons[0].keyEquivalent == "" && asksUnfinished.buttons[1].keyEquivalent == "\r"
          && asksUnfinished.informativeText.contains(Translate.size(2_000_000)), "nedokončené: predvolené tlačidlo je Zrušiť")
    downloads.start(model: "qwen3:4b", custom: true)
    spin(10) { downloads.current == nil }
    downloads.startRemoval(model: "qwen3:4b", custom: true)
    spin(10) { downloads.removing == nil }
    let customSent = ((try? String(contentsOfFile: modelLog, encoding: .utf8)) ?? "").split(separator: "\n")
        .compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    check(customSent.filter { ($0["custom"] as? Bool) == true }.map { "\($0["cmd"] ?? "") \($0["model"] ?? "")" } == ["pull qwen3:4b", "remove qwen3:4b"],
          "vlastný model: jadro dostane sťahovanie aj zmazanie s príznakom custom, katalógové bez neho")
    for task in ShredTasks.all.dropFirst(rows) { ShredTasks.remove(task) }
    TranslateConnection.testCommand = queueCommand
    for name in ["qwen3:8b", "llama3", "someone/model-x:latest", "hf.co/bartowski/Qwen2.5-7B-GGUF:Q4_K_M", "nomic-embed-text:v1.5"] {
        check(ModelDownloads.validCustomName(name), "vlastný model: „\(name)“ je platné meno")
    }
    for name in ["", "-x", "a b", "a\n", "qwen3:8b ", "http://x/y", "evil.com/ns/model", "evil.example/x", "host:5000/x", "hf.co/x", "hf.co/a/b/c", "a/b/c",
                 "../x", "a..b", "gpt-oss:120b-cloud", "x:cloud", "a:b:c", "x@sha256", String(repeating: "a", count: 129), "huggingface.co/a/b"] {
        check(!ModelDownloads.validCustomName(name), "vlastný model: „\(name.prefix(40))“ sa odmietne")
    }
    check(ModelDownloads.modelPage("qwen3:8b") == "https://ollama.com/library/qwen3" && ModelDownloads.modelPage("a/b") == "https://ollama.com/a/b"
          && ModelDownloads.modelPage("hf.co/a/b:Q4") == "https://huggingface.co/a/b", "stránka modelu")
    let aiStatus = TranslateStatus.from(["state": "missing", "installed": ["qwen3:8b", "gemma4:12b"], "ram": 17_179_869_184, "ai_recommended": "gemma4:12b",
        "ai_catalog": [["id": "gemma4:e2b", "label": "Gemma 4 E2B", "tier": "lowest", "name": "gemma4:e2b", "disk": 4_600_000_000, "ram": 8_589_934_592],
                       ["id": "gemma4:12b", "label": "Gemma 4 12B", "tier": "recommended", "name": "gemma4:12b", "disk": 8_000_000_000, "ram": 17_179_869_184, "installed_as": "gemma4:12b"]],
        "ai_other": [["name": "qwen3:8b", "size": 5_000_000_000], ["name": "a\u{202E}b"]]])
    check(aiStatus.aiCatalog.count == 2 && aiStatus.aiCatalog.allSatisfy(\.ai) && aiStatus.catalog.isEmpty && aiStatus.aiRecommended == "gemma4:12b"
          && aiStatus.aiOther == [.init(name: "qwen3:8b", size: 5_000_000_000)], "lokálne AI: katalóg a ďalšie modely zo stavu")
    let aiConfirm = ModelDownloads.confirmText(aiStatus.aiCatalog[0], free: 1_000_000)
    check(aiConfirm.contains("Apache 2.0") && !aiConfirm.contains("Gemma Terms") && ModelDownloads.confirmCustomText("qwen3:8b", free: nil).contains("qwen3:8b"),
          "lokálne AI: potvrdenie má licenciu Apache 2.0, vlastný model presné meno")
    let asksCustom = ModelDownloads.confirmCustom("qwen3:8b", free: nil)
    check(asksCustom.buttons[0].keyEquivalent == "" && asksCustom.buttons[1].keyEquivalent == "\r", "vlastný model: predvolené tlačidlo je Zrušiť")
    do {
        let keys = ["aiApiBaseURL", "aiApiProvider", "aiApiModel.custom", "aiApiOwnServer", "aiApiOwnBaseURL", "aiApiOwnModel", "aiApiLocalModel"]
        let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
        for key in keys { UserDefaults.standard.removeObject(forKey: key) }
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        func titles(_ view: NSView) -> [String] { view.isHidden ? [] : ((view as? NSButton).map { [$0.title] } ?? []) + view.subviews.flatMap(titles) }
        let pane = AIAPISettingsPane()
        pane.chooseLocal()
        pane.fill(aiStatus, program: true)
        let shownTitles = titles(pane.view)
        check(AIAPI.entry == .local && shownTitles.filter { $0 == L("Zmazať…") }.count == 2 && shownTitles.contains(L("Stiahnuť (\(Translate.size(4_600_000_000)))"))
              && !shownTitles.contains(L("Uložiť")) && pane.install.isHidden, "karta AI v appke: katalóg, ďalší model, bez kľúča a adresy \(shownTitles)")
        check(all(pane.view).compactMap({ $0 as? NSComboBox }).first?.objectValues as? [String] == ["qwen3:8b", "gemma4:12b"],
              "karta AI v appke: vo výbere sú všetky nainštalované modely")
        if let folder = ProcessInfo.processInfo.environment["RSC_SHOT"] {   // obrázky na prezretie
            for (view, name) in [(pane.view as NSView, "ai-app-local"), (AISettingsPane().view as NSView, "ai-basics")] {
                let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
                host.appearance = NSAppearance(named: .aqua)
                view.translatesAutoresizingMaskIntoConstraints = false
                let holder = NSView()
                holder.addSubview(view)
                NSLayoutConstraint.activate([view.topAnchor.constraint(equalTo: holder.topAnchor, constant: 20), view.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 24),
                                             view.widthAnchor.constraint(equalToConstant: 412)])
                host.contentView = holder
                holder.layoutSubtreeIfNeeded()
                host.setContentSize(NSSize(width: 460, height: view.fittingSize.height + 40))
                holder.layoutSubtreeIfNeeded()
                if let rep = holder.bitmapImageRepForCachingDisplay(in: holder.bounds) {
                    holder.cacheDisplay(in: holder.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/\(name).png"))
                }
                view.removeFromSuperview()
            }
        }
        var leftover = aiStatus
        leftover.unfinished = 1_234_000_000
        let clearTitle = L("Zmazať nedokončené sťahovanie (\(Translate.size(1_234_000_000)))…")
        pane.fill(leftover, program: true)
        check(titles(pane.view).filter { $0 == clearTitle }.count == 1, "karta AI v appke: Zmazať nedokončené sťahovanie s veľkosťou")
        var kept = aiStatus
        kept.unfinishedKept = 5_000_000_000
        pane.fill(kept, program: true)
        check(all(pane.view).contains { ($0 as? NSTextField)?.stringValue == ModelDownloads.unfinishedKeptText(5_000_000_000) }
              && ModelDownloads.confirmUnfinished(size: 1, kept: 5_000_000_000).informativeText.contains(ModelDownloads.unfinishedKeptText(5_000_000_000)),
              "karta AI v appke: povie, prečo celé súbory ostávajú")
        // Priebeh v riadku modelu sa nesmie orezať (ani dlhý údaj z gigabajtov).
        TranslateConnection.testCommand = (python, ["-I", modelScript, modelLog])
        downloads.start(model: "gemma4:e2b")
        spin(10) { (downloads.current?.total ?? 0) > 0 }
        pane.fill(leftover, program: true)
        NotificationCenter.default.post(name: ModelDownloads.changed, object: nil)
        pane.view.layoutSubtreeIfNeeded()
        let progressLabels = all(pane.view).compactMap { $0 as? NSTextField }.filter { $0.stringValue.hasPrefix("17 %") }
        check(progressLabels.count == 1 && progressLabels.allSatisfy { $0.frame.width + 0.5 >= $0.intrinsicContentSize.width },
              "karta AI v appke: priebeh sa neoreže \(progressLabels.map { [$0.frame.width, $0.intrinsicContentSize.width] })")
        check(!titles(pane.view).contains(clearTitle), "karta AI v appke: počas sťahovania sa zmazanie neponúka")
        if let folder = ProcessInfo.processInfo.environment["RSC_SHOT"] {
            let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
            host.appearance = NSAppearance(named: .aqua)
            func shoot(_ name: String) {
                let view = pane.view
                view.translatesAutoresizingMaskIntoConstraints = false
                let holder = NSView()
                holder.addSubview(view)
                NSLayoutConstraint.activate([view.topAnchor.constraint(equalTo: holder.topAnchor, constant: 20), view.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 24),
                                             view.widthAnchor.constraint(equalToConstant: 412)])
                host.contentView = holder
                holder.layoutSubtreeIfNeeded()
                host.setContentSize(NSSize(width: 460, height: view.fittingSize.height + 40))
                holder.layoutSubtreeIfNeeded()
                if let rep = holder.bitmapImageRepForCachingDisplay(in: holder.bounds) {
                    holder.cacheDisplay(in: holder.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/\(name).png"))
                }
                view.removeFromSuperview()
            }
            shoot("ai-app-progress")
            downloads.cancel()
            spin(10) { downloads.current == nil }
            pane.fill(leftover, program: true)
            shoot("ai-app-unfinished")
        } else {
            downloads.cancel()
            spin(10) { downloads.current == nil }
        }
        for task in ShredTasks.all.dropFirst(rows) { ShredTasks.remove(task) }
        TranslateConnection.testCommand = queueCommand
        var down = aiStatus
        down.state = "not_running"
        pane.fill(down, program: false)
        check(!pane.install.isHidden, "karta AI v appke: bez Ollamy Nainštalovať Ollamu…")
        for (key, value) in zip(keys, saved) {
            if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
    }
    let catalogStatus = TranslateStatus.from(["state": "ready", "free": 500_000_000_000, "catalog": [
        ["id": "translategemma:4b", "label": "TranslateGemma 4B", "tier": "low", "name": "translategemma:4b", "disk": 3_300_000_000, "installed_as": "translategemma:4b", "size": 3_338_801_804],
        ["id": "translategemma:27b", "label": "TranslateGemma 27B", "tier": "high", "name": "translategemma:27b", "disk": 17_000_000_000, "short_of": "ram"]]])
    let missing = catalogStatus.catalog[1]
    check(catalogStatus.free == 500_000_000_000 && catalogStatus.catalog[0].size == 3_338_801_804 && missing.shortOf == "ram", "model: veľkosť, voľné miesto a upozornenie zo stavu")
    let confirm = ModelDownloads.confirmText(missing, free: 1_000_000)
    check(confirm.contains(Translate.size(17_000_000_000)) && confirm.contains(Translate.size(1_000_000)) && confirm.contains("RAM") && confirm.contains("Gemma"),
          "model: potvrdenie povie veľkosť, voľné miesto, pamäť a podmienky")
    let removal = ModelDownloads.confirmRemoval(catalogStatus.catalog[0])
    check(removal.buttons.map(\.title) == [L("Zmazať"), L("Zrušiť")] && removal.buttons[0].keyEquivalent == "" && removal.buttons[1].keyEquivalent == "\r"
          && removal.messageText.contains("translategemma:4b"), "model: zmazanie sa potvrdzuje, predvolené je Zrušiť")
    let asked = [ModelDownloads.confirmDownload(missing, free: nil), OllamaInstall.confirm(["/opt/homebrew/bin/brew", "install", "ollama"])]
    check(asked.allSatisfy { $0.buttons[0].keyEquivalent == "" && $0.buttons[1].keyEquivalent == "\r" }, "model a Ollama: predvolené tlačidlo je Zrušiť")
    check(OllamaInstall.command(brew: "/opt/homebrew/bin/brew") == ["/opt/homebrew/bin/brew", "install", "ollama"] && OllamaInstall.command(brew: nil) == nil,
          "Ollama: s Homebrew formula ollama, bez neho stránka")
    func buttons(_ view: NSView) -> [NSButton] { ((view as? NSButton).map { [$0] } ?? []) + view.subviews.flatMap(buttons) }
    let catalogPane = TranslateSettingsPane()
    catalogPane.fill(catalogStatus, program: true)
    let shown = buttons(catalogPane.view).map(\.title)
    check(shown.contains(L("Zmazať…")) && shown.contains(L("Stiahnuť (\(Translate.size(17_000_000_000)))")) && catalogPane.install.isHidden, "karta Preklad: Zmazať… a Stiahnuť (veľkosť)")
    catalogPane.fill(TranslateStatus.from(["state": "not_running", "catalog": [["id": "translategemma:27b", "label": "TG", "name": "translategemma:27b", "disk": 17_000_000_000]]]), program: false)
    check(!catalogPane.install.isHidden && buttons(catalogPane.view).contains(where: { $0.title == L("Stiahnuť (\(Translate.size(17_000_000_000)))") && !$0.isEnabled }),
          "karta Preklad: bez Ollamy Nainštalovať Ollamu… a Stiahnuť vypnuté")
    // PDF: appka text prečíta sama (PDFKit) a jadro dostane len súbor so stranami; film: požiadavka nesie stopu.
    let pdfPath = base + "/doc.pdf"
    var mediaBox = CGRect(x: 0, y: 0, width: 400, height: 300)
    if let pdfContext = CGContext(URL(fileURLWithPath: pdfPath) as CFURL, mediaBox: &mediaBox, nil) {
        pdfContext.beginPDFPage(nil)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: pdfContext, flipped: false)
        NSString(string: "Hello there, this is the first page of the contract.").draw(at: NSPoint(x: 20, y: 150), withAttributes: [.font: NSFont.systemFont(ofSize: 12)])
        NSGraphicsContext.restoreGraphicsState()
        pdfContext.endPDFPage()
        pdfContext.closePDF()
    }
    if let pages = try? QuickActions.documentPages(pdfPath, limits: true), pages.count == 1 {
        check(pages[0].contains("Hello there"), "PDF: text strany sa prečíta z textovej vrstvy")
    } else { check(false, "PDF sa nepodarilo prečítať") }
    try? Data(count: 10).write(to: URL(fileURLWithPath: base + "/bad.pdf"))
    check((try? QuickActions.documentPages(base + "/bad.pdf", limits: true)) == nil, "PDF: poškodený súbor sa odmietne")
    check((try? QuickActions.documentPages(pdfPath, limits: true, cancelled: { true })) == nil, "PDF: zrušenie sa overí pred každou stranou")
    try? FileManager.default.removeItem(atPath: log)
    let docTasksBefore = ShredTasks.all.count
    controller.enqueue(paths: [pdfPath], options: TranslateOptions(target: "sk", source: nil, tone: nil, model: "translategemma:4b")) { _ in }
    let docTask = ShredTasks.all.dropFirst(docTasksBefore).first
    spin(15) { (try? String(contentsOfFile: log, encoding: .utf8))?.contains("pages_file") == true }
    let docRequests = ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    let docStart = docRequests.first { ($0["cmd"] as? String) == "start" }   // pred ním môže byť obnovenie stavu („status“)
    let pagesPath = docStart?["pages_file"] as? String ?? ""
    let pagesText = (try? String(contentsOfFile: pagesPath, encoding: .utf8)) ?? ""
    check((docStart?["path"] as? String) == pdfPath && pagesPath.contains("/translate/extract-") && pagesText.contains("Hello there") && pagesText.hasSuffix("\u{0C}"),
          "PDF: motor dostane pages_file s textom strán (appka ho prečítala sama)")
    docTask?.cancel()
    spin(10) { !(docTask?.isActive ?? false) }
    try? fm.removeItem(atPath: pagesPath)
    try? FileManager.default.removeItem(atPath: log)
    var filmOpts = TranslateOptions(target: "sk", source: nil, tone: nil, model: "translategemma:4b")
    filmOpts.tracks = [base + "/Film.mkv": 4]
    let filmTasksBefore = ShredTasks.all.count
    controller.enqueue(paths: [base + "/Film.mkv"], options: filmOpts) { _ in }
    let filmTask = ShredTasks.all.dropFirst(filmTasksBefore).first
    spin(15) { (try? String(contentsOfFile: log, encoding: .utf8))?.contains("Film.mkv") == true }
    let filmRequests = ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    check((filmRequests.first?["track"] as? Int) == 4 && filmRequests.first?["pages_file"] == nil, "film: motor dostane stopu a žiadny pages_file")
    filmTask?.cancel()
    spin(10) { !(filmTask?.isActive ?? false) }
    ShredTasks.removeFinished()
    exit(failed == 0 ? 0 : 1)
}
// Cloudové úložisko (rclone): adresy cloud://, overenie udalostí, odmietnutia, fronta a Stop proti falošnému jadru, skutočný
// `rscc cloud-serve` a (ak existuje skutočný rclone) celý okruh proti vlastnému S3 serveru rclone na 127.0.0.1: --cloud-selftest
if (modeFlag("--cloud-selftest") != nil) {
    _ = NSApplication.shared
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    func spin(_ seconds: Double, until: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !until() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent("rsc-cloud-ui-test-\(Platform.pid)").path
    try? fm.createDirectory(atPath: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(atPath: base) }

    // Adresy cloud://MENO/cesta.
    check(CloudAddress.parse("cloud://mys3/a/b.txt")?.name == "mys3" && CloudAddress.parse("cloud://mys3/a/b.txt")?.path == "a/b.txt", "adresa: meno a cesta")
    check(CloudAddress.parse("cloud://mys3")?.path == "" && CloudAddress.parse("cloud://mys3/")?.path == "" && CloudAddress.parse("CLOUD://mys3/x")?.path == "x", "adresa: koreň, veľké písmená schémy")
    for bad in ["cloud://", "cloud:///x", "cloud://../x", "cloud://NAME/../..", "cloud://mys3/../x", "cloud://mys3/a/../../b", "cloud://a/x", "cloud://-evil/x",
                "cloud://my s3/x", "cloud://mys3/a\u{0}b", "cloud://mys3/a\u{202E}b", "cloud://my:s3/x", "cloud://" + String(repeating: "a", count: 40) + "/x",
                "cloud://mys3/" + String(repeating: "a", count: 5000), "/tmp/cloud://mys3", "cloud:/mys3/x", ""] {
        if CloudAddress.parse(bad) != nil { check(false, "adresa sa musí odmietnuť: \(bad.prefix(40).debugDescription)") }
    }
    check(["cloud://", "cloud://../x", "cloud://NAME/../..", "cloud://a/x", "cloud://-evil/x", "cloud://mys3/a\u{0}b"].allSatisfy { CloudAddress.parse($0) == nil },
          "adresa: prázdne meno, „..“, krátke meno, meno s pomlčkou na začiatku a riadiace znaky sa odmietnu")
    check(CloudAddress.format("mys3", "a/./b//c") == "cloud://mys3/a/b/c" && CloudAddress.format("mys3", "") == "cloud://mys3/" && CloudAddress.format("mys3", "../x") == nil && CloudAddress.format("x", "") == nil,
          "adresa: zloženie a normalizácia")
    check(CloudAddress.parent("cloud://mys3/a/b") == "cloud://mys3/a" && CloudAddress.parent("cloud://mys3/a") == "cloud://mys3/" && CloudAddress.parent("cloud://mys3/") == nil
          && CloudAddress.leaf("cloud://mys3/a/b.txt") == "b.txt" && CloudAddress.child("cloud://mys3/a", "b") == "cloud://mys3/a/b" && CloudAddress.child("cloud://mys3/a", "x/y") == nil
          && CloudAddress.child("cloud://mys3/a", "..") == nil && CloudAddress.child("cloud://mys3/", "x") == "cloud://mys3/x", "adresa: rodič, názov, potomok (názov s lomkou alebo „..“ sa odmietne)")
    let shown = CloudAddress.display("a\u{202E}b\u{0}c\u{1B}[31m\u{200B}" + String(repeating: "x", count: 300), limit: 40)
    check(shown.count <= 40 && shown.hasPrefix("abc") && !shown.unicodeScalars.contains { $0.value < 32 || $0.value == 0x202E || $0.value == 0x200B || $0.value == 0x1B }, "zobrazený text: bez riadiacich a obojsmerných znakov, skrátený")
    check(Cloud.nameProblem("ab", existing: []) == nil && Cloud.nameProblem("a", existing: []) != nil && Cloud.nameProblem("My-S3", existing: ["my-s3"]) != nil && Cloud.nameProblem("x:y", existing: []) != nil
          && Cloud.suggestName(service: "onedrive", existing: ["onedrive"]) == "onedrive-2" && Cloud.suggestName(service: "drive", existing: []) == "gdrive", "názov úložiska: overenie a predvolený názov")
    check(Cloud.isLocalAuthURL("http://127.0.0.1:53682/auth?state=abc") && Cloud.isLocalAuthURL("http://localhost:53682/auth") && !Cloud.isLocalAuthURL("https://evil.example/auth")
          && !Cloud.isLocalAuthURL("http://127.0.0.1.evil.com/auth") && !Cloud.isLocalAuthURL("http://127.0.0.1:53682/x") && !Cloud.isLocalAuthURL("file:///etc/passwd")
          && !Cloud.isLocalAuthURL("http://127.0.0.1:53682/auth\nx") && !Cloud.isLocalAuthURL("javascript:alert(1)"), "odkaz na prihlásenie: len lokálny rclone")

    // cloud:// nikdy nie je server ani miestna cesta.
    check(!RsyncCommand.isRemote("cloud://mys3/a") && RemoteLocation("cloud://mys3/a") == nil && RsyncCommand.isSafeExternalPath("cloud://mys3/a") && !RsyncCommand.isSafeExternalPath("cloud://../x"),
          "cloud://: nie je vzdialená cesta (ssh), bezpečná je len platná adresa")
    check(RsyncCommand.remoteProblem(in: ["/tmp/a", "cloud://mys3/x"]) != nil && RsyncCommand.remoteProblem(in: ["cloud://mys3/x", "/tmp"]) != nil && RsyncCommand.remoteProblem(in: ["/tmp/a", "/tmp/b"]) == nil,
          "cloud:// v rsync úlohe sa odmietne")
    var jobOptions = JobOptions()
    jobOptions.sources = ["/tmp/a"]
    jobOptions.destination = "cloud://mys3/x"
    let job = RsyncJob(options: jobOptions, tool: RsyncTool.current)
    job.start()
    check({ if case .failed = job.state { return true } else { return false } }(), "RsyncJob s cloud:// cieľom skončí chybou bez spustenia")
    check(PaneHome.availability("cloud://mys3/x", networkRoot: { _ in nil }, isMountPoint: { _ in true }, isDirectory: { _ in true }) == .absent, "cloud:// sa po štarte neobnovuje")
    check(Keychain.isServerAccount("user@host") && !Keychain.isServerAccount(Keychain.cloudConfigAccount) && !Keychain.isServerAccount("ai-api:x") && Keychain.cloudConfigAccount == "cloud-rclone-config",
          "Kľúčenka: „zmazať všetky heslá serverov“ nezmaže heslo ku konfigurácii cloudu")
    check(CloudRefusal.move != CloudRefusal.mirror && !CloudRefusal.between.isEmpty && !CloudRefusal.feature.isEmpty && !CloudRefusal.scheduled.isEmpty && !CloudRefusal.openFile.isEmpty,
          "odmietnutia: každé má vlastnú vetu")

    // Overenie udalostí z jadra (nepriateľské vstupy).
    let hostileList = CloudEvent.from("listing", ["id": 4, "entries": [["name": "ok.txt", "dir": false, "size": 5, "mtime": "2026-01-02T03:04:05Z"], ["name": "..", "dir": true], ["name": "a/b"], ["name": ""],
                                                                    ["name": "ev\u{202E}il"], ["name": "ctl\u{1B}x"], ["name": 5], ["name": "neg", "size": -3], ["name": "big", "size": 1e30], ["name": "dir", "dir": true, "size": 9], "x", ["name": "bool", "dir": "yes"]],
                                          "skipped": -1, "truncated": "x"])
    if case .listing(let id, let entries, let skipped, let truncated)? = hostileList {
        check(id == 4 && entries.map(\.name) == ["ok.txt", "neg", "big", "dir", "bool"] && entries[0].size == 5 && entries[1].size == nil && entries[2].size == nil && entries[3].isDir && entries[3].size == nil && !entries[4].isDir
              && skipped == 6 && !truncated, "udalosť listing: zlé názvy (.., lomka, riadiace, bidi), zlé typy a rozsahy sa zahodia")
    } else { check(false, "udalosť listing sa nerozpoznala") }
    check(CloudEvent.from("progress", ["id": 1, "bytes": 99, "total": 10, "speed": 1e99, "eta": -3, "current": "a\u{0}b\u{202E}"]) == .progress(id: 1, bytes: 10, total: 10, speed: 1e13, eta: nil, current: "ab"), "udalosť progress: hotové najviac celkom, rýchlosť obmedzená")
    check(CloudEvent.from("progress", ["id": "x", "bytes": "y", "total": [1]]) == .progress(id: 0, bytes: 0, total: 0, speed: 0, eta: nil, current: ""), "udalosť progress: zlé typy")
    check(CloudEvent.from("auth_url", ["id": 1, "url": "https://evil.example/auth"]) == nil && CloudEvent.from("auth_url", ["id": 1, "url": "http://127.0.0.1:55/auth?x=1", "rclone_opens": true]) == .authURL(id: 1, url: "http://127.0.0.1:55/auth?x=1", rcloneOpens: true),
          "udalosť auth_url: cudzí odkaz sa zahodí")
    check(CloudEvent.from("finished", ["id": 2, "bytes": 5, "files": 1, "verify": ["state": "evil", "detail": "x"]]) == .finished(id: 2, bytes: 5, files: 1, verify: nil)
          && CloudEvent.from("finished", ["id": 2, "bytes": 5, "files": 1, "verify": ["state": "verified", "detail": "d\u{7}"]]) == .finished(id: 2, bytes: 5, files: 1, verify: CloudVerify(state: "verified", detail: "d")), "udalosť finished: neznámy stav overenia sa zahodí")
    check(CloudEvent.from("failed", ["id": 3, "cancelled": 1, "message": "m\u{1B}[31m"]) == .failed(id: 3, cancelled: false, message: "m[31m") && CloudEvent.from("mystery", [:]) == nil && CloudEvent.from("error", ["message": "x\u{0}"]) == .error("x"),
          "udalosti failed, neznáma a error")
    if case .question(_, let q)? = CloudEvent.from("question", ["id": 1, "qid": 7, "name": "drive_id", "text": "Vyber", "type": "string", "default": "d\u{1B}", "exclusive": true,
                                                              "options": [["value": "ok", "help": "h"], ["value": "bad\nvalue"], ["value": String(repeating: "v", count: 400)], 5]]) {
        check(q.qid == 7 && q.defaultValue == "" && q.exclusive && q.options == [.init(value: "ok", help: "h")], "udalosť question: hodnoty s riadiacimi znakmi alebo príliš dlhé sa vynechajú")
    } else { check(false, "udalosť question sa nerozpoznala") }
    check(CloudEvent.from("question", ["id": 1, "qid": "x"]) == nil, "udalosť question: bez čísla otázky sa zahodí")
    // „\\“ v názve položky nesmie pomenovať iný objekt (a\\b ≠ a/b): odmietne sa v názve aj v ceste, položka sa započíta ako vynechaná.
    check(CloudAddress.badEntryName("a\\b") && !CloudAddress.badEntryName("a b") && CloudAddress.cleanPath("a\\b") == nil && CloudAddress.cleanPath("a/b\\c") == nil
          && CloudAddress.parse("cloud://mys3/a\\b") == nil && CloudAddress.format("mys3", "a\\b") == nil && CloudAddress.child("cloud://mys3/a", "x\\y") == nil
          && CloudAddress.child("cloud://mys3/a", "x y") == "cloud://mys3/a/x y", "adresa: „\\“ v názve položky ani v ceste sa neprekladá na „/“")
    // „/“ alebo „\\“ s pripojeným diakritickým znakom je jeden Character, no pre rclone je to stále oddeľovač: kontroly idú po bodoch Unicode.
    check(CloudAddress.badEntryName("a/\u{301}b") && CloudAddress.badEntryName("a\\\u{301}b") && CloudAddress.cleanPath("a\\\u{301}b") == nil
          && !CloudAddress.badEntryName("e\u{301}") && CloudAddress.parse("cloud://mys3/x/\u{301}y")?.path == "x/\u{301}y"
          && CloudAddress.parse("cloud://mys3\u{301}/x") == nil, "adresa: „/“ a „\\“ so spojeným znakom sa berú ako oddeľovač (kontrola po bodoch Unicode)")
    if case .listing(_, let entries, let skipped, _)? = CloudEvent.from("listing", ["id": 1, "entries": [["name": "a\\b"], ["name": "ok"]], "skipped": 2]) {
        check(entries.map(\.name) == ["ok"] && skipped == 3, "udalosť listing: položka s „\\“ sa započíta ako vynechaná")
    } else { check(false, "udalosť listing s „\\“ sa nerozpoznala") }
    if case .question(_, let secretQ)? = CloudEvent.from("question", ["id": 1, "qid": 8, "name": "2fa_code", "text": "Kód", "default": "zzz", "secret": true, "options": [["value": "x"]]]) {
        check(secretQ.secret && secretQ.defaultValue == "", "udalosť question: tajná otázka je označená a bez predvolenej hodnoty")
    } else { check(false, "tajná udalosť question sa nerozpoznala") }
    let manyNames = (0..<(Cloud.displayLimit + 500)).map { ["name": "n\($0)", "dir": false, "size": $0] as [String: Any] }
    if case .listing(_, let shownEntries, _, let cappedFlag)? = CloudEvent.from("listing", ["id": 1, "entries": manyNames]) {
        check(shownEntries.count == Cloud.displayLimit && cappedFlag && Cloud.listingNote(skipped: 0, truncated: true, shown: shownEntries.count).contains("\(Cloud.displayLimit)"),
              "udalosť listing: nad strop sa ukáže len prvých \(Cloud.displayLimit) a povie sa to")
    } else { check(false, "obrovská udalosť listing sa nerozpoznala") }
    check(CommanderWindowController.aiPlanTarget(path: "/tmp/x", isArchive: false, isVirtual: false, isRemote: false, isCloud: false) == "/tmp/x"
          && CommanderWindowController.aiPlanTarget(path: "cloud://mys3/", isArchive: false, isVirtual: false, isRemote: false, isCloud: true) == nil
          && CommanderWindowController.aiPlanTarget(path: "cloud://mys3/", isArchive: false, isVirtual: false, isRemote: false, isCloud: false) == nil
          && CommanderWindowController.aiPlanTarget(path: "u@h:/x", isArchive: false, isVirtual: false, isRemote: true, isCloud: false) == nil,
          "návrh AI: druhý panel v cloude (alebo na serveri) nie je cieľ „skopírovať do druhého panela“")
    check(FavoritesTransfer.sanitized(.init(path: "cloud://mys3/x")) == nil && FavoritesTransfer.sanitized(.init(path: "CLOUD://mys3/")) == nil, "import obľúbených: cloud:// sa odmietne")
    let st = CloudStatus.self
    _ = st
    if case .status(let s)? = CloudEvent.from("status", ["rclone": ["found": true, "path": "/x/rclone", "version": "1.76.1", "too_old": "yes", "minimum": "1.65", "untrusted": true, "message": "m\u{0}"],
                                                         "remotes": [["name": "mys3", "type": "s3", "service": "s3"], ["name": "bad name", "type": "s3"], 5], "services": [["id": "s3", "label": "S3", "kind": "keys", "experimental": false], ["id": "x"]]]) {
        check(s.found && s.untrusted && !s.tooOld && !s.isReady && s.remotes.map(\.name) == ["mys3"], "udalosť status: nedôveryhodný rclone nie je pripravený, zlé názvy úložísk sa zahodia")
    } else { check(false, "udalosť status sa nerozpoznala") }
    check(Cloud.verifySummary(["verified", "verified"]).state == "verified" && Cloud.verifySummary(["verified", "size_only"]).state == "size_only" && Cloud.verifySummary(["verified", "mismatch"]).state == "mismatch"
          && Cloud.verifySummary(["error"]).state == "error" && Cloud.verifySummary([]).state == "none", "súhrn overenia")

    guard let python = TerminalCommand.python() else {
        print("preskočené: bez Pythonu 3 sa nedá skúsiť jadro ani falošný motor")
        exit(failed == 0 ? 0 : 1)
    }
    var root = ProcessInfo.processInfo.environment["RSC_ROOT"] ?? ""
    if root.isEmpty || !fm.fileExists(atPath: root + "/linux/rscc.py") {
        root = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
    }
    if !fm.fileExists(atPath: root + "/linux/rscc.py") { root = fm.currentDirectoryPath }
    let linux = root + "/linux"
    guard fm.fileExists(atPath: linux + "/rscc.py") else {
        print("preskočené: linux/rscc.py sa nenašiel (RSC_ROOT)")
        exit(failed == 0 ? 0 : 1)
    }
    // Zhoda zoznamu služieb s jadrom.
    func pythonOutput(_ code: String) -> String {
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: python)
        probe.arguments = ["-I", "-c", code, linux]
        let pipe = Pipe()
        probe.standardOutput = pipe
        probe.standardError = FileHandle.nullDevice
        try? probe.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        probe.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
    let pyServices = (try? JSONSerialization.jsonObject(with: Data(pythonOutput("import sys, json; sys.path.insert(0, sys.argv[1]); import rsc_cloud as r; print(json.dumps([list(r.SERVICES), list(r.S3_PROVIDERS)]))").utf8))) as? [[String]]
    check(pyServices?.count == 2 && pyServices?[0] == Cloud.knownServices && pyServices?[1] == Cloud.s3Providers, "zoznam služieb a poskytovateľov S3 v appke sa zhoduje s jadrom (linux/rsc_cloud.py)")

    // Falošné jadro: stav, výpis, zrušenie výpisu, prenos s priebehom, Stop prenosu.
    let log = base + "/requests.log"
    let script = base + "/fake_cloud.py"
    let fake = """
    import sys, json, time
    def out(o):
        sys.stdout.write(json.dumps(o) + "\\n"); sys.stdout.flush()
    log = open(sys.argv[1], "a")
    hung = {}
    for line in sys.stdin:
        log.write(line); log.flush()
        req = json.loads(line)
        cmd, i = req.get("cmd"), req.get("id")
        if cmd == "status":
            out({"event": "status", "rclone": {"found": True, "path": "/fake/rclone", "version": "1.76.1", "too_old": False, "minimum": "1.65", "untrusted": False},
                 "remotes": [{"name": "fake1", "type": "s3", "service": "s3"}], "services": [{"id": "s3", "label": "S3", "kind": "keys", "experimental": False}]})
        elif cmd == "ls":
            if req.get("path") == "slow":
                hung[i] = True
            elif req.get("path") == "big":
                out({"event": "listing", "id": i, "remote": req["remote"], "path": "big", "entries": [{"name": "n%d" % k, "dir": False, "size": k, "mtime": None} for k in range(40000)], "skipped": 0, "truncated": False})
            else:
                out({"event": "listing", "id": i, "remote": req["remote"], "path": req.get("path", ""), "entries": [{"name": "a.txt", "dir": False, "size": 3, "mtime": None}, {"name": "d", "dir": True, "size": None, "mtime": None}], "skipped": 0, "truncated": False})
        elif cmd == "copy":
            out({"event": "progress", "id": i, "bytes": 5, "total": 10, "speed": 1.0, "eta": 5, "files": 0, "total_files": 1, "current": "x"})
            if "hang" in (req.get("local", "") + req.get("path", "")):
                hung[i] = True
            else:
                if "slowfin" in (req.get("local", "") + req.get("path", "")):
                    time.sleep(1.0)   # stop príde, kým jadro ešte pracuje; koniec (finished) dorazí až po zrušení
                out({"event": "finished", "id": i, "bytes": 10, "files": 1, "verify": {"state": "verified", "detail": ""}})
        elif cmd == "mkdir":
            out({"event": "done", "id": i, "op": "mkdir"})
        elif cmd == "add":
            if req.get("name") == "stuck":
                pass   # jadro, ktoré neodpovedá ani na stop
            elif req.get("name") == "asks":
                out({"event": "question", "id": i, "qid": 1, "name": "2fa", "text": "Kód", "type": "string", "default": "", "secret": True, "exclusive": False, "options": []})
                hung[i] = True
            else:
                out({"event": "done", "id": i, "op": "add"})
        elif cmd == "stop":
            if req.get("id") in hung:
                out({"event": "failed", "id": req["id"], "cancelled": True, "message": "Zrušené."})
                del hung[req["id"]]
        elif cmd == "quit":
            break
    """
    try? fake.write(toFile: script, atomically: true, encoding: .utf8)
    CloudConnection.testCommand = (python, ["-I", script, log])
    let controller = CloudController.shared
    var status: CloudStatus?
    controller.refresh(force: true) { status = $0 }
    spin(15) { status != nil }
    check(status?.isReady == true && status?.remotes.map(\.name) == ["fake1"] && status?.version == "1.76.1", "falošné jadro: stav rclone a zoznam úložísk")
    var listed: [String] = []
    controller.list(address: "cloud://fake1/x") { if case .success(let r) = $0 { listed = r.entries.map(\.name) } }
    spin(10) { !listed.isEmpty }
    check(listed == ["a.txt", "d"], "falošné jadro: výpis priečinka")
    var badResult: CloudFailure?
    controller.list(address: "cloud://../x") { if case .failure(let f) = $0 { badResult = f } }
    spin(5) { badResult != nil }
    check(badResult != nil, "výpis zlej adresy sa jadru nikdy nepošle")
    var slowSuccess = false, slowCancelled = false
    let slow = controller.list(address: "cloud://fake1/slow") { if case .success = $0 { slowSuccess = true } else if case .failure(let f) = $0 { slowCancelled = f.cancelled } }
    spin(1) { false }
    slow.cancel()
    spin(5) { slowCancelled }
    check(!slowSuccess && slowCancelled, "zrušený výpis: jadro dostane stop a výpis skončí ako zrušený (nie ako chyba)")
    var bigCount = -1
    controller.list(address: "cloud://fake1/big") { if case .success(let r) = $0 { bigCount = r.entries.count } }
    spin(15) { bigCount >= 0 }
    check(bigCount == Cloud.displayLimit, "veľký výpis (jeden dlhý riadok) dorazí a ukáže sa len prvých \(Cloud.displayLimit) (\(bigCount))")
    check(Cloud.lastPrepareOnMainThread == false, "veľký výpis sa overuje a čistí mimo hlavného vlákna")
    var made: String?? = .none
    controller.perform(["cmd": "mkdir", "remote": "fake1", "path": "q"]) { made = .some($0) }
    spin(5) { made != nil }
    check(made == .some(nil), "falošné jadro: mkdir")

    // Okno Pridať: tajná otázka je v poli so skrytými znakmi, tajomstvá sa zmažú aj pri Zrušiť, Zastaviť bez odpovede jadro zavrie.
    let addServices = [CloudService(id: "s3", label: "S3", kind: "keys", experimental: false)]
    let askDialog = CloudAddDialog(existing: [], services: addServices)
    askDialog.testFields.s3Secret.stringValue = "TAJNE-1"
    askDialog.testAsk(CloudQuestion(qid: 1, name: "2fa", text: "Kód", type: "string", defaultValue: "", exclusive: false, options: [], secret: true))
    check(askDialog.testState.questionSecretShown && askDialog.testFields.questionText.isHidden, "otázka na kód: pole so skrytými znakmi, obyčajné pole schované")
    askDialog.testFields.questionSecret.stringValue = "123456"
    askDialog.testAsk(CloudQuestion(qid: 2, name: "drive_id", text: "Disk", type: "string", defaultValue: "d1", exclusive: false, options: [], secret: false))
    check(!askDialog.testState.questionSecretShown && !askDialog.testFields.questionText.isHidden && askDialog.testFields.questionText.stringValue == "d1"
          && askDialog.testFields.questionSecret.stringValue.isEmpty, "bežná otázka: obyčajné pole s predvolenou hodnotou, tajné pole sa vyprázdnilo")
    let wipeDialog = CloudAddDialog(existing: [], services: addServices)
    wipeDialog.testFields.s3Secret.stringValue = "TAJNE-2"
    wipeDialog.testClose()
    check(wipeDialog.testState.secretsEmpty && !wipeDialog.testState.running, "Zrušiť vyprázdni polia s tajomstvom")
    // Google Drive: predvolená jednoduchá cesta (bez polí, bez kľúča); s vlastnou aplikáciou sa vyžadujú obe hodnoty.
    let driveServices = [CloudService(id: "drive", label: "Google Drive", kind: "oauth", experimental: false)]
    let simple = CloudAddDialog(existing: [], services: driveServices)
    check(simple.testChoice.own && !simple.testChoice.shared, "Google Drive: predvolený je vlastný kľúč")
    check(simple.googleDownload.toolTip == "https://www.google.com/drive/download/" && simple.googleDownload.action != nil, "Google Drive: tlačidlo na stiahnutie appky od Googlu")
    check(simple.googleStepButtons.map { $0.toolTip ?? "" } == Cloud.googleSteps && Cloud.googleSteps.count == 4
          && Cloud.googleSteps.allSatisfy { $0.hasPrefix("https://console.cloud.google.com/") }, "Google Drive: štyri kroky, každý s tlačidlom na svoju stránku")
    simple.testGoogle(own: false)
    let simpleBody = simple.testRead()
    check(simple.testGoogleFields.box.isHidden && simpleBody?["service"] as? String == "drive" && simpleBody?["client_id"] == nil && simpleBody?["client_secret"] == nil,
          "Google Drive: spoločný kľúč nič neposiela")
    // Zrušenie čakania so spoločným kľúčom: späť do formulára, meno ostane, vybraný je vlastný kľúč.
    let keptActivate = CloudAddDialog.activateApp, keptStopTimeout = CloudAddDialog.stopTimeout
    CloudAddDialog.activateApp = {}
    CloudAddDialog.stopTimeout = 0.6
    for name in ["asks", "stuck"] {   // jadro na zrušenie odpovie; jadro neodpovie vôbec
        let waiting = CloudAddDialog(existing: [], services: driveServices)
        waiting.testGoogle(own: false)
        waiting.testName(name)
        waiting.testAdd()
        check(waiting.testChoice.progress.contains(L("Ak Google napíše, že aplikácia dosiahla limit prihlásení, zrušte to a použite vlastný kľúč.")) && !waiting.testChoice.form,
              "Google Drive, spoločný kľúč (\(name)): pri čakaní je rada o limite prihlásení")
        spin(1) { false }
        waiting.testStop()
        spin(10) { waiting.testChoice.form }
        check(waiting.testChoice.form && waiting.testChoice.own && waiting.testChoice.name == name && !waiting.testState.running,
              "Zrušiť vráti formulár s menom a vlastným kľúčom (\(name))")
    }
    CloudAddDialog.activateApp = keptActivate
    CloudAddDialog.stopTimeout = keptStopTimeout
    let ownKey = CloudAddDialog(existing: [], services: driveServices)
    ownKey.testGoogle(own: true)
    check(!ownKey.testGoogleFields.box.isHidden && ownKey.testRead() == nil && ownKey.testHint.contains("client_secret"), "Google Drive: s vlastnou aplikáciou sa prázdne polia odmietnu")
    ownKey.testGoogleFields.id.stringValue = "  123-abc.apps.googleusercontent.com \n"
    check(ownKey.testRead() == nil, "Google Drive: samotný client_id nestačí")
    ownKey.testGoogleFields.secret.stringValue = " GOCSPX-test\n"
    let ownBody = ownKey.testRead()
    check(ownBody?["client_id"] as? String == "123-abc.apps.googleusercontent.com" && ownBody?["client_secret"] as? String == "GOCSPX-test"
          && ownKey.testGoogleFields.secret.stringValue.isEmpty, "Google Drive: vlastný kľúč ide do jadra a pole s tajomstvom sa vyprázdni")
    // Okno „Pripojiť sa k serveru“ s kartami Server a Cloud (nič sa nezobrazuje na obrazovke).
    func statusRequests() -> Int { ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").components(separatedBy: "\n").filter { $0.contains("\"status\"") }.count }
    var connectResult: ConnectWindow.Result?
    let requestsBefore = statusRequests()
    let onServer = ConnectWindow(panePath: "/tmp", tab: .server)
    onServer.testBegin { connectResult = $0 }
    spin(1) { false }
    check(statusRequests() == requestsBefore && !onServer.cloud.loaded && onServer.selectedTab == .server,
          "okno pripojenia: karta Server je predvolená a stav cloudu sa nezisťuje")
    check(onServer.connectButton.keyEquivalent == "\r" && onServer.cloud.openButton.keyEquivalent == "", "okno pripojenia: na karte Server je predvolené „Pripojiť“")
    check(onServer.testEnter() && connectResult == .connect, "okno pripojenia: Enter na karte Server pripája")
    connectResult = nil
    let tabbed = ConnectWindow(panePath: "/tmp", tab: .server)
    tabbed.testBegin { connectResult = $0 }
    tabbed.tabs.selectTabViewItem(at: 1)
    spin(10) { tabbed.cloud.table.numberOfRows > 0 }
    check(statusRequests() == requestsBefore + 1 && tabbed.cloud.table.numberOfRows == 1 && !tabbed.cloud.isMissing, "karta Cloud: pri prvom zobrazení sa stav zistí raz a ukáže úložiská")
    check(tabbed.connectButton.keyEquivalent == "" && tabbed.cloud.openButton.keyEquivalent == "\r", "karta Cloud: predvolené tlačidlo je „Otvoriť v paneli“")
    _ = tabbed.testEnter()
    check(connectResult == nil, "karta Cloud: Enter bez výberu nič nespustí, ani pripojenie k serveru")
    tabbed.tabs.selectTabViewItem(at: 0)
    tabbed.tabs.selectTabViewItem(at: 1)
    spin(1) { false }
    check(statusRequests() == requestsBefore + 1, "karta Cloud: prepínanie kariet stav nezisťuje znova")
    tabbed.cloud.table.selectRowIndexes([0], byExtendingSelection: false)
    check(tabbed.testEnter() && connectResult == .cloud("fake1"), "karta Cloud: Enter otvorí vybrané úložisko")
    let added = ConnectWindow(panePath: "/tmp", tab: .cloud)
    spin(10) { added.cloud.table.numberOfRows > 0 }
    added.cloud.added("fake1")
    spin(10) { added.cloud.table.selectedRow == 0 }
    check(added.cloud.table.selectedRow == 0 && added.cloud.note.stringValue.contains("fake1") && added.cloud.openButton.isEnabled
          && added.cloud.openButton.keyEquivalent == "\r", "po pridaní: nové úložisko je vybrané, povie sa to a „Otvoriť v paneli“ je predvolené")
    added.cloud.testApply(CloudStatus())
    check(added.cloud.isMissing && added.cloud.missingText.isSelectable && added.cloud.missingText.stringValue.contains("rclone")
          && added.cloud.primaryButton === added.cloud.toolsButton && added.cloud.toolsButton.keyEquivalent == "\r", "karta Cloud: bez rclone vysvetlenie s príkazom a „Pomocné nástroje…“")
    var empty = CloudStatus()
    empty.found = true
    added.cloud.testApply(empty)
    check(!added.cloud.isMissing && added.cloud.table.numberOfRows == 0 && !added.cloud.openButton.isEnabled && !added.cloud.note.stringValue.isEmpty, "karta Cloud: prázdny zoznam")
    let late = ConnectWindow(panePath: "/tmp", tab: .server)
    late.testBegin { _ in }
    late.tabs.selectTabViewItem(at: 1)
    late.cancelButton.performClick(nil)
    late.cloud.onClose?()
    spin(2) { false }
    check(late.cloud.table.numberOfRows == 0, "karta Cloud: neskorý stav po zavretí okna sa zahodí")
    // Po prihlásení v prehliadači sa okno dá dopredu raz za každý výsledok alebo otázku.
    var activations = 0
    let realActivate = CloudAddDialog.activateApp
    CloudAddDialog.activateApp = { activations += 1 }
    let forward = CloudAddDialog(existing: [], services: driveServices)
    forward.testFinish(name: "s3", error: "x", cancelled: false)
    forward.testFinish(name: "s3", error: nil, cancelled: false)
    check(activations == 0 && forward.cameForward == 0, "do popredia: bez otvoreného prehliadača (S3, Proton, chyba pred prihlásením) sa popredie neberie")
    forward.testAuthURL()
    forward.testAsk(CloudQuestion(qid: 1, name: "drive_id", text: "Disk", type: "string", defaultValue: "", exclusive: false, options: [], secret: false))
    check(activations == 1 && forward.cameForward == 1, "do popredia: otázka rclone")
    forward.testFinish(name: "gdrive", error: "x", cancelled: false)
    check(activations == 2, "do popredia: neúspešné prihlásenie")
    forward.testFinish(name: "gdrive", error: nil, cancelled: true)
    check(activations == 2, "do popredia: zrušenie popredie neberie")
    forward.testFinish(name: "gdrive", error: nil, cancelled: false)
    check(activations == 3 && forward.addedName == "gdrive", "do popredia: hotovo, meno nového úložiska je známe")
    CloudAddDialog.activateApp = realActivate
    // Zoznam do ponuky priečinkov: len zo súboru, poškodené položky sa zahodia.
    Cloud.testStoragesFile = base + "/storages.json"
    try? #"[{"name":"onedrive","type":"onedrive"},{"name":"../x","type":"s3"},{"name":"gd","type":"drive"},5]"#.write(toFile: base + "/storages.json", atomically: true, encoding: .utf8)
    check(Cloud.cachedStorages().map(\.label) == ["onedrive (OneDrive, rclone)", "gd (Google Drive, rclone)"], "ponuka priečinkov: úložiská z uloženého zoznamu")
    try? "{zle".write(toFile: base + "/storages.json", atomically: true, encoding: .utf8)
    check(Cloud.cachedStorages().isEmpty, "ponuka priečinkov: poškodený zoznam je prázdny")
    Cloud.testStoragesFile = nil
    // Zoznam úložísk zo staršej verzie: doplní sa raz na pozadí; bez konfigurácie sa nespustí nič.
    let oldFolder = base + "/old-cloud"
    try? FileManager.default.createDirectory(atPath: oldFolder, withIntermediateDirectories: true)
    var refreshed = false
    Cloud.testRefreshCommand = ("/usr/bin/touch", [oldFolder + "/ran"])
    Cloud.testResetRefresh()
    check(!Cloud.refreshStoragesIfOutdated(folder: oldFolder), "obnova zoznamu: bez konfigurácie sa nič nespustí")
    try? "x".write(toFile: oldFolder + "/rclone.conf", atomically: true, encoding: .utf8)
    check(Cloud.refreshStoragesIfOutdated(folder: oldFolder, done: { DispatchQueue.main.async { refreshed = true } }), "obnova zoznamu: stará konfigurácia bez zoznamu ho spustí")
    spin(10) { refreshed }
    check(refreshed && FileManager.default.fileExists(atPath: oldFolder + "/ran") && !Cloud.refreshStoragesIfOutdated(folder: oldFolder), "obnova zoznamu: len raz za spustenie")
    Cloud.testResetRefresh()
    try? "[]".write(toFile: oldFolder + "/storages.json", atomically: true, encoding: .utf8)
    check(!Cloud.storagesOutdated(folder: oldFolder), "obnova zoznamu: čerstvý zoznam sa neobnovuje")
    try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: oldFolder + "/storages.json")
    check(Cloud.storagesOutdated(folder: oldFolder), "obnova zoznamu: zoznam starší než konfigurácia sa obnoví")
    Cloud.testRefreshCommand = ("/usr/bin/false", [])
    refreshed = false
    check(Cloud.refreshStoragesIfOutdated(folder: oldFolder, done: { DispatchQueue.main.async { refreshed = true } }), "obnova zoznamu: zlyhávajúce jadro nič nepokazí")
    spin(10) { refreshed }
    check(refreshed && Cloud.cachedStorages().count >= 0, "obnova zoznamu: chyba je tichá")
    Cloud.testRefreshCommand = nil
    check(Cloud.refreshArguments == ["cloud", "refresh-storages"], "obnova zoznamu: ide cez jadrovú tichú obnovu, nie cez výpis, ktorý by zakladal kľúč")
    CloudAddDialog.stopTimeout = 0.6
    let stuckDialog = CloudAddDialog(existing: [], services: addServices)
    stuckDialog.testFields.s3Secret.stringValue = "TAJNE-3"
    stuckDialog.testStart(body: ["service": "s3", "name": "stuck", "provider": "Minio", "access_key": "AK", "secret_key": "SK"])
    spin(1) { false }
    check(controller.isConnected, "pred zastavením: jadro beží")
    stuckDialog.testStop()
    spin(5) { stuckDialog.testState.timedOut }
    spin(1) { false }
    let sentStuck = ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    check(stuckDialog.testState.timedOut && !stuckDialog.testState.running && stuckDialog.testState.secretsEmpty && controller.isConnected,
          "Zastaviť bez odpovede úlohy: okno sa po čase zavrie samo, jadro, ktoré odpovedá, sa nezabíja")
    check(sentStuck.contains { ($0["cmd"] as? String) == "stop" && ($0["hard"] as? Bool) == true && ($0["id"] as? Int) != nil },
          "po čase sa pošle tvrdé zrušenie len tej úlohy (stop s hard)")
    status = nil
    controller.refresh(force: true) { status = $0 }
    spin(15) { status != nil }
    check(status?.isReady == true && controller.isConnected, "jadro po zrušenej úlohe ďalej odpovedá")

    // Ukončenie appky nečaká na zaseknuté jadro dlhšie než krátku dobu (a potom ho zabije).
    controller.shutdownForQuit()
    spin(5) { !controller.isConnected }
    let stubbornScript = base + "/stubborn_cloud.py"
    let stubborn = """
    import sys, json, signal, time
    signal.signal(signal.SIGTERM, signal.SIG_IGN)
    sys.stdin.readline()
    sys.stdout.write(json.dumps({"event": "status", "rclone": {"found": True, "path": "/fake/rclone", "version": "1.76.1", "too_old": False, "minimum": "1.65", "untrusted": False}, "remotes": [], "services": []}) + "\\n")
    sys.stdout.flush()
    while True:
        time.sleep(0.2)
    """
    try? stubborn.write(toFile: stubbornScript, atomically: true, encoding: .utf8)
    CloudConnection.testCommand = (python, ["-I", stubbornScript])
    status = nil
    controller.refresh(force: true) { status = $0 }
    spin(15) { status != nil }
    let stubbornPID = controller.connectionProcessID
    CloudController.quitWait = 1.0
    let quitStart = Date()
    controller.shutdownForQuit()
    let quitTook = Date().timeIntervalSince(quitStart)
    spin(3) { kill(stubbornPID, 0) != 0 }
    check(stubbornPID > 0 && quitTook < 3.5 && !controller.isConnected && kill(stubbornPID, 0) != 0,
          "ukončenie: jadro, ktoré ignoruje SIGTERM, sa po krátkej dobe zabije (\(String(format: "%.1f", quitTook)) s)")
    CloudController.quitWait = 3
    CloudConnection.testCommand = (python, ["-I", script, log])

    // Jadro, ktoré samo neodpovedá: bez prenosu sa po zrušení pridávania reštartuje, s bežiacim prenosom sa nechá (reštart by ho zabil).
    let deafScript = base + "/deaf_cloud.py"
    try? "import sys\nfor line in sys.stdin:\n    pass\n".write(toFile: deafScript, atomically: true, encoding: .utf8)
    CloudConnection.testCommand = (python, ["-I", deafScript])
    CloudController.helperAnswerWait = 0.6
    let deafDialog = CloudAddDialog(existing: [], services: addServices)
    deafDialog.testStart(body: ["service": "s3", "name": "deaf", "provider": "Minio", "access_key": "AK", "secret_key": "SK"])
    spin(1) { false }
    check(controller.isConnected, "nereagujúce jadro: beží")
    deafDialog.testStop()
    spin(5) { deafDialog.testState.timedOut }
    spin(5) { !controller.isConnected }
    check(deafDialog.testState.timedOut && !controller.isConnected, "jadro, ktoré neodpovedá a nebeží prenos, sa po zrušenom pridávaní reštartuje")
    var deafOutcome: CloudTransferOutcome?
    let deafSource = base + "/deaf.txt"
    try? "data".write(toFile: deafSource, atomically: true, encoding: .utf8)
    controller.startTransfer(direction: "up", items: [deafSource], destination: "cloud://fake1/dest", overwrite: false) { deafOutcome = $0 }
    spin(1) { false }
    check(controller.hasTransfer && controller.isConnected, "nereagujúce jadro: prenos je zaradený")
    let deafDialog2 = CloudAddDialog(existing: [], services: addServices)
    deafDialog2.testStart(body: ["service": "s3", "name": "deaf2", "provider": "Minio", "access_key": "AK", "secret_key": "SK"])
    spin(1) { false }
    deafDialog2.testStop()
    spin(5) { deafDialog2.testState.timedOut }
    spin(2) { false }
    check(deafDialog2.testState.timedOut && controller.isConnected && controller.hasTransfer && deafOutcome == nil,
          "pri bežiacom prenose sa jadro po zrušenom pridávaní nezabije (prenos by zanikol)")
    controller.shutdownForQuit()
    spin(8) { !controller.isConnected && !controller.hasTransfer }
    check(!controller.isConnected && !controller.hasTransfer, "upratanie: jadro skončilo a prenos sa uzavrel")
    ShredTasks.removeFinished()
    CloudController.helperAnswerWait = 10
    CloudConnection.testCommand = (python, ["-I", script, log])

    // Prenos: dva súbory, jeden riadok v Prenosoch, priebeh, výsledok; druhý prenos naraz sa odmietne.
    let src1 = base + "/one.txt", src2 = base + "/two.txt", hang = base + "/hang.txt"
    for f in [src1, src2, hang] { try? "data".write(toFile: f, atomically: true, encoding: .utf8) }
    let before = ShredTasks.all.count
    var outcome: CloudTransferOutcome?
    let task = controller.startTransfer(direction: "up", items: [src1, src2], destination: "cloud://fake1/dest", overwrite: false) { outcome = $0 }
    check(task != nil && task!.isCloud && task!.isQuick && ShredTasks.all.count == before + 1 && controller.hasTransfer, "prenos: jeden riadok v Prenosoch")
    check(controller.startTransfer(direction: "up", items: [src1], destination: "cloud://fake1/dest", overwrite: false, done: { _ in }) == nil && ShredTasks.all.count == before + 1, "druhý prenos naraz sa odmietne")
    check(controller.startTransfer(direction: "up", items: [src1], destination: "cloud://../x", overwrite: false, done: { _ in }) == nil, "prenos so zlou adresou sa nespustí")
    spin(15) { outcome != nil }
    check(outcome?.ok == true && outcome?.verify == "verified" && (outcome?.text ?? "").hasPrefix(L("Skopírované: \(2) (\(Cloud.size(20)))")) && (outcome?.text ?? "").contains(L("overené kontrolným súčtom")) && !controller.hasTransfer,
          "prenos: výsledok s textom o overení (\(outcome?.text ?? "-"))")
    // Stop bežiaceho prenosu: rozpracovaná položka sa zruší, ďalšie sa nespustia.
    outcome = nil
    let task2 = controller.startTransfer(direction: "up", items: [hang, src1], destination: "cloud://fake1/dest", overwrite: false) { outcome = $0 }
    spin(10) { (task2?.note ?? "").contains("5 B") || (task2?.note ?? "").contains("5 bajt") || (task2?.note ?? "").contains("%") }
    check((task2?.note ?? "").contains("%") && task2?.isActive == true, "prenos: riadok ukazuje bajty a percentá (\(task2?.note ?? "-"))")
    task2?.cancel()
    spin(10) { outcome != nil }
    check(outcome?.cancelled == true && outcome?.ok == false && !controller.hasTransfer, "Stop prenosu: skončí ako zrušený")
    // Zrušenie tesne pred koncom položky: `finished` po zrušení sa nesmie zahodiť, inak prenos ostane visieť na „Ruším…“.
    let slowfin = base + "/slowfin.txt"
    try? "data".write(toFile: slowfin, atomically: true, encoding: .utf8)
    outcome = nil
    let task3 = controller.startTransfer(direction: "up", items: [slowfin], destination: "cloud://fake1/dest", overwrite: false) { outcome = $0 }
    spin(0.4) { false }
    task3?.cancel()
    spin(10) { outcome != nil }
    check(outcome != nil && !controller.hasTransfer && task3?.isActive == false, "zrušenie tesne pred koncom položky: prenos sa uzavrie (nezavesí sa na „Ruším…“)")
    check(outcome?.ok == true || outcome?.cancelled == true, "zrušenie tesne pred koncom položky: výsledok je buď skopírované, alebo zrušené")
    let sent = ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    let copies = sent.filter { ($0["cmd"] as? String) == "copy" }
    check(copies.count == 4 && copies.allSatisfy { ($0["verify"] as? Bool) == true } && (copies.dropLast().last?["local"] as? String) == hang,
          "falošné jadro dostalo len požiadavky copy po jednej (po Stop sa druhá položka nespustila)")
    check(!sent.contains { ($0["path"] as? String)?.hasPrefix("cloud://") == true }, "jadru nikdy nejde adresa cloud://… ako cesta")
    ShredTasks.removeFinished()
    controller.shutdownForQuit()
    spin(5) { !controller.isConnected }
    check(!controller.isConnected, "ukončenie: jadro skončí")

    // Skutočný `rscc cloud-serve` s dočasným HOME (bez rclone): stav a zlé požiadavky.
    let home = base + "/home"
    try? fm.createDirectory(atPath: home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    CloudConnection.testCommand = (python, ["-I", linux + "/rscc.py", "cloud-serve"])
    CloudConnection.testEnvironment = ["HOME": home, "PATH": "/usr/bin:/bin", "RSCC_CLOUD_PASS": "selftest-password-not-secret", "RSYNCCOMMANDER_LANG": "en"]
    var realStatus: CloudStatus?
    controller.refresh(force: true) { realStatus = $0 }
    spin(30) { realStatus != nil }
    let rcloneHere = realStatus?.found == true
    check(realStatus != nil && realStatus?.engineProblem == nil && realStatus?.services.map(\.id) == Cloud.knownServices, "rscc cloud-serve: stav (rclone \(rcloneHere ? "je" : "nie je") v PATH) a zoznam služieb")
    var rejected: String?
    controller.perform(["cmd": "delete", "remote": "nothere", "path": "a", "dir": false]) { rejected = $0 ?? "" }
    spin(15) { rejected != nil }
    check(rejected != nil && rejected != "", "rscc cloud-serve: zmazanie bez potvrdenia alebo bez úložiska zlyhá")
    var rejected2: String?
    controller.perform(["cmd": "mkdir", "remote": "bad:name", "path": "x"]) { rejected2 = $0 ?? "" }
    spin(15) { rejected2 != nil }
    check(rejected2 != nil && rejected2 != "", "rscc cloud-serve: zlé meno úložiska zlyhá, jadro žije")
    check(controller.isConnected, "rscc cloud-serve po zlých požiadavkách stále beží")
    controller.shutdownForQuit()
    spin(10) { !controller.isConnected }

    // Skutočný rclone: celý okruh proti `rclone serve s3` na 127.0.0.1 (kľúče sú len pre tento test, konfigurácia v dočasnom HOME).
    var rcloneBinary = ProcessInfo.processInfo.environment["RSC_TEST_RCLONE"] ?? ""
    if rcloneBinary.isEmpty || !fm.isExecutableFile(atPath: rcloneBinary) {
        rcloneBinary = ["/opt/homebrew/bin/rclone", "/usr/local/bin/rclone"].first { fm.isExecutableFile(atPath: $0) } ?? ""
    }
    if rcloneBinary.isEmpty {
        print("preskočené: bez skutočného rclone (RSC_TEST_RCLONE) sa okruh proti S3 serveru neskúša")
    } else {
        let srvRoot = base + "/srv"
        try? fm.createDirectory(atPath: srvRoot + "/bucket", withIntermediateDirectories: true)
        let sock = socket(AF_INET, SOCK_STREAM, 0)
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        addr.sin_port = 0
        _ = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(sock, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(sock, $0, &len) } }
        let port = UInt16(bigEndian: addr.sin_port)
        close(sock)
        let server = Process()
        server.executableURL = URL(fileURLWithPath: rcloneBinary)
        server.arguments = ["serve", "s3", srvRoot, "--addr", "127.0.0.1:\(port)", "--auth-key", "AKIATESTKEY,SecretTestKey123"]
        server.standardOutput = FileHandle.nullDevice
        server.standardError = FileHandle.nullDevice
        server.standardInput = FileHandle.nullDevice
        server.environment = ["HOME": home, "PATH": "/usr/bin:/bin"]
        do { try server.run() } catch { check(false, "rclone serve s3 sa nespustil: \(error)") }
        defer { if server.isRunning { kill(server.processIdentifier, SIGTERM) } }
        spin(10) { false }
        let rcloneDir = (rcloneBinary as NSString).deletingLastPathComponent
        CloudConnection.testEnvironment = ["HOME": home, "PATH": rcloneDir + ":/usr/bin:/bin", "RSCC_CLOUD_PASS": "selftest-password-not-secret", "RSYNCCOMMANDER_LANG": "en"]
        var live: CloudStatus?
        controller.refresh(force: true) { live = $0 }
        spin(30) { live != nil }
        check(live?.found == true && live?.isReady == true, "skutočný rclone: nájdený a dôveryhodný (\(live?.version ?? "-"))")
        if live?.isReady == true {
            var addDone: (String?, Bool)?
            var secretSeenInUI = false
            _ = controller.add(["service": "s3", "name": "tests3", "provider": "Other", "access_key": "AKIATESTKEY", "secret_key": "SecretTestKey123", "endpoint": "http://127.0.0.1:\(port)", "region": ""],
                               onAuthURL: { _, _ in }, onQuestion: { _ in }, completion: { addDone = ($0, $1) })
            spin(60) { addDone != nil }
            check(addDone?.0 == nil && addDone?.1 == false, "skutočný rclone: pridanie S3 úložiska (\(addDone?.0 ?? "ok"))")
            var after: CloudStatus?
            controller.refresh(force: true) { after = $0 }
            spin(30) { after != nil }
            check(after?.remotes.map(\.name) == ["tests3"], "skutočný rclone: úložisko je v zozname")
            let configRaw = (try? Data(contentsOf: URL(fileURLWithPath: home + "/Library/Application Support/RsyncCommander/cloud/rclone.conf"))) ?? Data()
            check(!String(decoding: configRaw, as: UTF8.self).contains("SecretTestKey123") && !String(decoding: configRaw, as: UTF8.self).contains("AKIATESTKEY"), "skutočný rclone: kľúče v konfigurácii nie sú čitateľné")
            var root: [String] = []
            controller.list(address: "cloud://tests3/") { if case .success(let r) = $0 { root = r.entries.map(\.name) } }
            spin(30) { !root.isEmpty }
            check(root == ["bucket"], "skutočný rclone: výpis koreňa (vedrá)")
            var mk: String?? = .none
            controller.perform(["cmd": "mkdir", "remote": "tests3", "path": "bucket/docs"]) { mk = .some($0) }
            spin(30) { mk != nil }
            check(mk == .some(nil), "skutočný rclone: nový priečinok")
            let up = base + "/up"
            try? fm.createDirectory(atPath: up + "/sub", withIntermediateDirectories: true)
            let payload = String(repeating: "hello cloud ", count: 5000)
            try? payload.write(toFile: up + "/a.txt", atomically: true, encoding: .utf8)
            try? "b".write(toFile: up + "/sub/b.txt", atomically: true, encoding: .utf8)
            try? "h".write(toFile: up + "/-dash:colon  x.txt", atomically: true, encoding: .utf8)
            var upOutcome: CloudTransferOutcome?
            controller.startTransfer(direction: "up", items: [up + "/a.txt", up + "/sub", up + "/-dash:colon  x.txt"], destination: "cloud://tests3/bucket/docs", overwrite: false) { upOutcome = $0 }
            spin(120) { upOutcome != nil }
            check(upOutcome?.ok == true && upOutcome?.verify == "verified", "skutočný rclone: nahratie súboru, priečinka a súboru s divným názvom, overené súčtom (\(upOutcome?.text ?? "-"))")
            check(((try? String(contentsOfFile: srvRoot + "/bucket/docs/a.txt", encoding: .utf8)) ?? "") == payload && fm.fileExists(atPath: srvRoot + "/bucket/docs/sub/b.txt"), "skutočný rclone: súbory sú na serveri s rovnakým obsahom")
            var exists: [String] = []
            controller.existingTargets(direction: "up", items: [up + "/a.txt", up + "/new.txt"], remote: "tests3", destination: "cloud://tests3/bucket/docs") { if case .success(let r) = $0 { exists = r } }
            spin(30) { !exists.isEmpty }
            check(exists == ["a.txt"], "skutočný rclone: existujúce ciele sa nájdu pred kopírovaním")
            let down = base + "/down"
            try? fm.createDirectory(atPath: down, withIntermediateDirectories: true)
            var downOutcome: CloudTransferOutcome?
            controller.startTransfer(direction: "down", items: ["cloud://tests3/bucket/docs/a.txt", "cloud://tests3/bucket/docs/sub"], destination: down, overwrite: false) { downOutcome = $0 }
            spin(120) { downOutcome != nil }
            check(downOutcome?.ok == true && ((try? String(contentsOfFile: down + "/a.txt", encoding: .utf8)) ?? "") == payload && fm.fileExists(atPath: down + "/sub/b.txt"), "skutočný rclone: stiahnutie súboru a priečinka (\(downOutcome?.text ?? "-"))")
            var rn: String?? = .none
            controller.perform(["cmd": "rename", "remote": "tests3", "path": "bucket/docs/a.txt", "new_name": "renamed.txt"]) { rn = .some($0) }
            spin(30) { rn != nil }
            check(rn == .some(nil) && fm.fileExists(atPath: srvRoot + "/bucket/docs/renamed.txt"), "skutočný rclone: premenovanie")
            var noConfirm: String?
            controller.perform(["cmd": "delete", "remote": "tests3", "path": "bucket/docs/renamed.txt", "dir": false]) { noConfirm = $0 ?? "" }
            spin(30) { noConfirm != nil }
            check(noConfirm != nil && noConfirm != "" && fm.fileExists(atPath: srvRoot + "/bucket/docs/renamed.txt"), "skutočný rclone: zmazanie bez potvrdenia sa nevykoná")
            var del: String?? = .none
            controller.perform(["cmd": "delete", "remote": "tests3", "path": "bucket/docs/renamed.txt", "dir": false, "confirm": true]) { del = .some($0) }
            spin(30) { del != nil }
            var delDir: String?? = .none
            controller.perform(["cmd": "delete", "remote": "tests3", "path": "bucket/docs/sub", "dir": true, "confirm": true]) { delDir = .some($0) }
            spin(30) { delDir != nil }
            check(del == .some(nil) && delDir == .some(nil) && !fm.fileExists(atPath: srvRoot + "/bucket/docs/renamed.txt") && !fm.fileExists(atPath: srvRoot + "/bucket/docs/sub/b.txt"), "skutočný rclone: zmazanie súboru a priečinka s potvrdením")
            var rm: String?? = .none
            controller.perform(["cmd": "remove", "remote": "tests3", "confirm": true]) { rm = .some($0) }
            spin(30) { rm != nil }
            var gone: CloudStatus?
            controller.refresh(force: true) { gone = $0 }
            spin(30) { gone != nil }
            check(rm == .some(nil) && gone?.remotes.isEmpty == true, "skutočný rclone: odstránenie úložiska z appky")
            _ = secretSeenInUI
        }
        // Po ukončení nesmie ostať žiadny osirelý rclone okrem servera, ktorý sme spustili my.
        controller.shutdownForQuit()
        spin(15) { !controller.isConnected }
        let listing = Process()
        listing.executableURL = URL(fileURLWithPath: "/bin/ps")
        listing.arguments = ["-ax", "-o", "pid=,command="]
        let pipe = Pipe()
        listing.standardOutput = pipe
        try? listing.run()
        let psData = pipe.fileHandleForReading.readDataToEndOfFile()
        listing.waitUntilExit()
        let strays = String(decoding: psData, as: UTF8.self).split(separator: "\n").filter { $0.contains(home) && $0.contains("rclone") && !$0.contains("serve s3") }
        check(strays.isEmpty, "po ukončení nezostal osirelý rclone (\(strays.count))")
        kill(server.processIdentifier, SIGTERM)
        server.waitUntilExit()
    }
    CloudConnection.testCommand = nil
    CloudConnection.testEnvironment = [:]
    exit(failed == 0 ? 0 : 1)
}

// Prepis reči: protokol JSON riadkov (overenie a čistenie udalostí), voľby a požiadavky, zhoda s jadrom v Pythone, skutočný
// `rscc transcribe-serve` s falošným whisper-cli (segmenty naživo, Stop, pokračovanie) a fronta úloh proti falošnému motoru: --transcribe-selftest
if (modeFlag("--transcribe-selftest") != nil) {
    _ = NSApplication.shared
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    func spin(_ seconds: Double, until: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !until() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent("rsc-transcribe-ui-test-\(Platform.pid)").path
    try? fm.createDirectory(atPath: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(atPath: base) }

    // Čistenie a overenie udalostí.
    check(TranscribeEvent.from("segment", ["path": "/a", "index": 3, "start": 1500, "end": 900, "text": "a\u{1B}[31mb\u{202E}c\u{7}d"]) == .segment(path: "/a", index: 3, start: 1500, end: 1500, text: "a[31mbcd"),
          "udalosť segment: koniec nie je pred začiatkom, riadiace a smerové znaky preč")
    check(TranscribeEvent.from("segment", ["path": "/a", "index": -1, "start": "x", "end": true, "text": 5]) == .segment(path: "/a", index: 0, start: 0, end: 0, text: ""),
          "udalosť segment: zlé typy a záporné čísla sa nahradia bezpečnými hodnotami")
    if case .segment(_, _, _, _, let text)? = TranscribeEvent.from("segment", ["text": String(repeating: "x", count: 50_000)]) {
        check(text.count <= 2001, "udalosť segment: dlhý text sa skráti (\(text.count))")
    } else { check(false, "udalosť segment: dlhý text") }
    check(TranscribeEvent.from("progress", ["path": "/a", "percent": 500, "done_ms": 3000, "duration_ms": 9000]) == .progress(path: "/a", percent: 100, doneMs: 3000, durationMs: 9000)
          || TranscribeEvent.from("progress", ["path": "/a", "percent": 500, "done_ms": 3000, "duration_ms": 9000]) == .progress(path: "/a", percent: nil, doneMs: 3000, durationMs: 9000),
          "udalosť progress: percentá mimo rozsahu sa nezobrazia ako viac než 100")
    check(TranscribeEvent.from("progress", ["path": "/a", "percent": NSNull(), "done_ms": 1000]) == .progress(path: "/a", percent: nil, doneMs: 1000, durationMs: nil),
          "udalosť progress: bez dĺžky média sa percentá neudávajú")
    check(TranscribeEvent.from("progress", ["path": "/a", "percent": 50, "done_ms": -5, "duration_ms": -1]) == .progress(path: "/a", percent: 50, doneMs: 0, durationMs: nil),
          "udalosť progress: záporné čísla sa zahodia")
    check(TranscribeEvent.from("failed", ["path": "/a", "cancelled": 1, "message": "x", "saved": ["segments": 2, "done_ms": 4000]]) == .failed(path: "/a", cancelled: false, message: "x", saved: (2, 4000), isPartial: false),
          "udalosť failed: cancelled len ako bool, uložený stav s počtom segmentov")
    check(TranscribeEvent.from("failed", ["cancelled": true, "saved": ["segments": 0, "done_ms": 0]]) == .failed(path: "", cancelled: true, message: "", saved: nil, isPartial: false),
          "udalosť failed: prázdny uložený stav sa neráta")
    check(TranscribeEvent.from("finished", ["path": "/a", "outputs": ["/a.txt", "relative.txt", 5, "/b\u{0}c"]]) == .finished(path: "/a", outputs: ["/a.txt"]),
          "udalosť finished: len absolútne cesty bez nulového znaku")
    check(TranscribeEvent.from("saved", ["path": "/a", "segments": 4, "done_ms": 8000, "duration_ms": 20000, "tag": 7]) == .saved(path: "/a", segments: 4, doneMs: 8000, durationMs: 20000, tag: 7, message: "")
          && TranscribeEvent.from("saved", ["path": "/a", "tag": 2, "message": "bad\u{7} model"]) == .saved(path: "/a", segments: 0, doneMs: 0, durationMs: nil, tag: 2, message: "bad model")
          && TranscribeEvent.from("partial", ["path": "/a", "outputs": ["/a (čiastočný).txt"], "segments": 2]) == .partial(path: "/a", outputs: ["/a (čiastočný).txt"], segments: 2)
          && TranscribeEvent.from("mystery", [:]) == nil && TranscribeEvent.from("error", ["message": "m\u{7}"]) == .error("m"), "udalosti saved, partial, error a neznáma")
    check(TranscribeEvent.from("models", ["models": [["path": "/m/ggml-tiny.bin", "name": "ggml-tiny.bin", "english_only": false], ["path": "relative"], 7], "whisper_cli": true])
          == .models([.init(path: "/m/ggml-tiny.bin", name: "ggml-tiny.bin", englishOnly: false)], whisper: true, ffmpeg: false), "udalosť models: neplatné položky sa zahodia")
    check(Transcribe.clock(0) == "0:00" && Transcribe.clock(187_000) == "3:07" && Transcribe.clock(3_723_000) == "1:02:03" && Transcribe.clock(-5) == "0:00", "čas v okne")
    check(Transcribe.progressNote(percent: 42, doneMs: 0, last: "  veta   s\nmedzerami ") == "42 % · veta s medzerami"
          && Transcribe.progressNote(percent: nil, doneMs: 65_000, last: "") == "1:05", "text priebehu v Prenosoch")
    let opts = TranscribeOptions(model: "/m/ggml-tiny.bin", language: "sk", translate: true, formats: ["txt", "srt"], resume: true, resumable: ["/a"])
    let ra = opts.request(path: "/a"), rb = opts.request(path: "/b")
    check((ra["cmd"] as? String) == "start" && (ra["resume"] as? Bool) == true && (rb["resume"] as? Bool) == false && (ra["language"] as? String) == "sk"
          && (ra["translate"] as? Bool) == true && (ra["formats"] as? [String]) == ["txt", "srt"] && (ra["state_dir"] as? String) == Transcribe.stateBase,
          "požiadavka start: pokračovanie len pre súbory s uloženým stavom, jazyk, preklad a formáty")
    let rs = opts.request("saved", path: "/a", tag: 4)
    check((rs["cmd"] as? String) == "saved" && (rs["tag"] as? Int) == 4 && rs["resume"] == nil && CastClient.encode(ra) != nil, "požiadavka saved a kódovanie do JSON riadku")

    guard let python = TerminalCommand.python() else {
        print("preskočené: bez Pythonu 3 sa nedá skúsiť jadro ani falošný motor")
        exit(failed == 0 ? 0 : 1)
    }
    var root = ProcessInfo.processInfo.environment["RSC_ROOT"] ?? ""
    if root.isEmpty || !fm.fileExists(atPath: root + "/linux/rscc.py") {
        root = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().path
    }
    if !fm.fileExists(atPath: root + "/linux/rscc.py") { root = fm.currentDirectoryPath }
    let linux = root + "/linux"
    if fm.fileExists(atPath: linux + "/rscc.py") {
        // Zhoda zoznamov s jadrom (linux/rsc_transcribe.py).
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: python)
        probe.arguments = ["-I", "-c", "import sys, json; sys.path.insert(0, sys.argv[1]); import rsc_transcribe as r; print(json.dumps({'l': r.LANGUAGES, 'f': list(r.FORMATS)}))", linux]
        let pipe = Pipe()
        probe.standardOutput = pipe
        probe.standardError = FileHandle.nullDevice
        try? probe.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        probe.waitUntilExit()
        let info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let pyLanguages = info?["l"] as? [String: String] ?? [:]
        check(!pyLanguages.isEmpty && Dictionary(uniqueKeysWithValues: Transcribe.languages.map { ($0.code, $0.name) }) == pyLanguages, "zoznam jazykov v appke sa zhoduje s jadrom (linux/rsc_transcribe.py)")
        check((info?["f"] as? [String]) == Transcribe.formats, "zoznam formátov výstupu sa zhoduje s jadrom")

        // Skutočný `rscc transcribe-serve` s falošným whisper-cli (skript v Pythone): segmenty naživo, Stop, pokračovanie.
        let bin = base + "/bin"
        try? fm.createDirectory(atPath: bin, withIntermediateDirectories: true)
        let fakeCli = """
        #!\(python)
        import sys, time
        args = sys.argv[1:]
        off = int(args[args.index("-ot") + 1]) if "-ot" in args else 0
        for s, e, t in ((0, 2000, "Prva veta."), (2000, 4000, "Druha veta."), (4000, 6000, "Tretia veta."), (6000, 8000, "Stvrta veta.")):
            if s >= off:
                print("[00:00:%02d.%03d --> 00:00:%02d.%03d]   %s" % (s // 1000, s % 1000, e // 1000, e % 1000, t), flush=True)
                time.sleep(0.35)
        """
        try? fakeCli.write(toFile: bin + "/whisper-cli", atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bin + "/whisper-cli")
        let model = base + "/ggml-tiny.bin"
        try? Data([0x6c, 0x6d, 0x67, 0x67] + [UInt8](repeating: 0, count: 64)).write(to: URL(fileURLWithPath: model))
        let audio = base + "/hlas.wav"
        try? Data("RIFF".utf8 + [UInt8](repeating: 0, count: 500)).write(to: URL(fileURLWithPath: audio))
        let oldPath = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        setenv("PATH", bin + ":" + oldPath, 1)
        defer { setenv("PATH", oldPath, 1) }
        let state = base + "/state"
        if let c = TranscribeConnection(arguments: [linux + "/rscc.py", "transcribe-serve"], executable: python) {
            var events: [TranscribeEvent] = []
            c.onEvent = { events.append($0) }
            do { try c.launch() } catch { check(false, "rscc transcribe-serve sa nespustil \(error)") }
            c.send(["cmd": "models"])
            spin(25) { events.contains { if case .models = $0 { return true } else { return false } } }
            var gotModels = false
            for case .models(_, let whisper, _) in events { gotModels = whisper }
            check(gotModels, "rscc transcribe-serve: udalosť models vidí falošný whisper-cli")
            events.removeAll()
            c.send(["cmd": "bogus"])
            c.send(["cmd": "start", "path": "relative.wav", "model": model])
            c.send(["cmd": "start", "path": audio, "model": base + "/missing.bin"])
            c.send(["cmd": "start", "path": audio, "model": model, "language": "klingon"])
            c.send(["cmd": "start", "path": base, "model": model])
            spin(15) { events.count >= 5 }
            check(events.count == 5 && events.allSatisfy { if case .error = $0 { return true } else { return false } }, "rscc transcribe-serve: zlé požiadavky dajú udalosť error")
            events.removeAll()
            c.send(["cmd": "saved", "path": audio, "model": model, "state_dir": state, "tag": 7])
            spin(10) { !events.isEmpty }
            check(events.first == .saved(path: audio, segments: 0, doneMs: 0, durationMs: nil, tag: 7, message: ""), "rscc transcribe-serve: bez uloženého stavu saved = 0")
            events.removeAll()
            c.send(TranscribeOptions(model: model, language: "sk", formats: ["txt", "srt"]).request(path: audio).merging(["state_dir": state]) { $1 })
            spin(15) { events.filter { if case .segment = $0 { return true } else { return false } }.count >= 2 }
            c.cancel()
            spin(15) { events.contains { if case .failed = $0 { return true } else { return false } } }
            var segs: [String] = []
            var stopped: (Bool, Int)?
            for event in events {
                if case .segment(_, _, _, _, let text) = event { segs.append(text) }
                if case .failed(_, let cancelled, _, let saved, _) = event { stopped = (cancelled, saved?.segments ?? 0) }
            }
            check(segs.count >= 2 && segs[0] == "Prva veta." && stopped?.0 == true && (stopped?.1 ?? 0) >= 2, "rscc transcribe-serve: segmenty naživo, Stop uloží hotové (\(segs.count) segmentov)")
            events.removeAll()
            c.send(TranscribeOptions(model: model, language: "sk", formats: ["txt", "srt"]).request("partial", path: audio).merging(["state_dir": state]) { $1 })
            spin(15) { events.contains { if case .partial = $0 { return true } else { return false } } }
            var partialOutputs: [String] = []
            for case .partial(_, let outputs, _) in events { partialOutputs = outputs }
            check(partialOutputs.map { ($0 as NSString).lastPathComponent } == ["hlas (čiastočný).txt", "hlas (čiastočný).srt"], "rscc transcribe-serve: partial zapíše čiastočný .txt a .srt vedľa originálu")
            events.removeAll()
            var resumeOptions = TranscribeOptions(model: model, language: "sk", formats: ["txt", "srt"], resume: true, resumable: [audio])
            resumeOptions.translate = false
            c.send(resumeOptions.request(path: audio).merging(["state_dir": state]) { $1 })
            spin(30) { events.contains { if case .finished = $0 { return true } else { return false } } }
            var indexes: [Int] = []
            var outputs: [String] = []
            for event in events {
                if case .segment(_, let index, _, _, _) = event { indexes.append(index) }
                if case .finished(_, let o) = event { outputs = o }
            }
            check(indexes == [0, 1, 2, 3] && outputs.map { ($0 as NSString).lastPathComponent } == ["hlas.txt", "hlas.srt"], "rscc transcribe-serve: pokračovanie dokončí všetky štyri segmenty bez zdvojenia")
            check((try? String(contentsOfFile: base + "/hlas.txt", encoding: .utf8)) == "Prva veta.\nDruha veta.\nTretia veta.\nStvrta veta.\n", "rscc transcribe-serve: výsledný .txt")
            check(((try? fm.contentsOfDirectory(atPath: state + "/transcribe")) ?? ["x"]).isEmpty, "po dokončení v priečinku stavov nič nezostalo")
            // Odkaz namiesto priečinka so stavmi sa odmietne (nikdy sa doň nezapisuje).
            let evil = base + "/evil", target = base + "/elsewhere"
            try? fm.createDirectory(atPath: evil, withIntermediateDirectories: true)
            try? fm.createDirectory(atPath: target, withIntermediateDirectories: true)
            try? fm.createSymbolicLink(atPath: evil + "/transcribe", withDestinationPath: target)
            events.removeAll()
            c.send(opts.request("saved", path: audio, tag: 1).merging(["state_dir": evil, "model": model]) { $1 })
            spin(10) { !events.isEmpty }
            check(events.contains { if case .saved(_, 0, _, _, 1, let message) = $0 { return !message.isEmpty } else { return false } }
                  && ((try? fm.contentsOfDirectory(atPath: target)) ?? ["x"]).isEmpty, "rscc transcribe-serve: odkaz namiesto priečinka so stavmi sa odmietne")
            // Chybná voľba v `saved` vždy dostane odpoveď s textom chyby (inak by sa dialóg zasekol na „Kontrolujem…“).
            let broken = base + "/ggml-broken.bin"
            try? Data("<html>404</html>".utf8).write(to: URL(fileURLWithPath: broken))
            events.removeAll()
            c.send(["cmd": "saved", "path": audio, "model": broken, "state_dir": state, "tag": 11])
            c.send(["cmd": "saved", "path": base + "/missing.wav", "model": model, "state_dir": state, "tag": 12])
            c.send(["cmd": "saved", "path": audio, "model": model, "language": "klingon", "state_dir": state, "tag": 13])
            spin(15) { events.count >= 3 }
            var replies: [Int: String] = [:]
            for case .saved(_, 0, _, _, let tag, let message) in events { replies[tag] = message }
            check(Set(replies.keys) == [11, 12, 13] && replies.values.allSatisfy { !$0.isEmpty }, "rscc transcribe-serve: saved s chybnou voľbou (poškodený model, chýbajúci súbor, zlý jazyk) odpovie s chybou")
            // Ten istý súbor naraz neprepisujú dve úlohy: zámok jadra (flock) drží aj Mac (starý jednoduchý prepis) a naopak.
            let lockBase = base + "/lockbase"
            let holder = Process()
            holder.executableURL = URL(fileURLWithPath: python)
            holder.arguments = ["-I", "-c", "import sys, time; sys.path.insert(0, sys.argv[1]); import rsc_transcribe as r; l = r.SourceLock(sys.argv[2], sys.argv[3]).acquire(); print('held', flush=True); time.sleep(60)", linux, lockBase, audio]
            let heldPipe = Pipe()
            holder.standardOutput = heldPipe
            try? holder.run()
            _ = heldPipe.fileHandleForReading.availableData
            Transcribe.lockBaseOverride = lockBase
            check(Transcribe.lockSource(audio) == nil, "zámok: súbor, ktorý prepisuje jadro v Pythone, Mac neprepíše naraz")
            holder.terminate()
            holder.waitUntilExit()
            let mine = Transcribe.lockSource(audio)
            check(mine != nil && Transcribe.lockSource(audio) == nil, "zámok: po zániku držiteľa ho Mac získa a druhý pokus je odmietnutý")
            if let mine { Transcribe.unlockSource(audio, mine) }
            check(((try? fm.contentsOfDirectory(atPath: lockBase + "/transcribe")) ?? ["x"]).isEmpty, "zámok: po uvoľnení nezostane súbor zámku")
            Transcribe.lockBaseOverride = nil
            c.close()
            spin(3) { !c.isRunning }
            check(!c.isRunning, "rscc transcribe-serve skončí po quit")
        } else { check(false, "TranscribeConnection sa nevytvorila") }
    } else {
        print("preskočené: linux/rscc.py sa nenašiel (RSC_ROOT)")
    }

    // Falošný motor: fronta, segmenty, priebeh, výsledok, Stop bežiaceho aj čakajúceho súboru, pokračovanie.
    let log = base + "/requests.log"
    let script = base + "/fake_transcribe.py"
    let fake = """
    import sys, json
    def out(o):
        sys.stdout.write(json.dumps(o) + "\\n"); sys.stdout.flush()
    log = open(sys.argv[1], "a")
    req_path = ""
    for line in sys.stdin:
        log.write(line); log.flush()
        req = json.loads(line)
        cmd = req.get("cmd")
        if cmd == "start":
            p = req["path"]
            req_path = p
            out({"event": "segment", "path": p, "index": 0, "start": 0, "end": 2000, "text": "prva"})
            if p.endswith("quick.wav"):
                out({"event": "progress", "path": p, "percent": 50, "done_ms": 2000, "duration_ms": 4000})
                out({"event": "segment", "path": p, "index": 1, "start": 2000, "end": 4000, "text": "druha"})
                out({"event": "finished", "path": p, "outputs": [p + ".txt", p + ".srt"]})
            else:
                out({"event": "progress", "path": p, "percent": 25, "done_ms": 2000, "duration_ms": 8000})
        elif cmd == "stop":
            out({"event": "failed", "path": req_path, "cancelled": True, "message": "Prepis zrušený.", "saved": {"segments": 1, "done_ms": 2000}})
        elif cmd == "quit":
            break
    """
    try? fake.write(toFile: script, atomically: true, encoding: .utf8)
    TranscribeConnection.testCommand = (python, ["-I", script, log])
    defer { TranscribeConnection.testCommand = nil }
    var made: [[String]] = []
    var shown: [TranscribeSession] = []
    let controller = TranscribeController.shared
    controller.showWindow = { shown.append($0) }
    let before = ShredTasks.all.count
    let sessions = controller.enqueue(paths: [base + "/quick.wav", base + "/slow.wav", base + "/third.wav"],
                                     options: TranscribeOptions(model: "/m/ggml-tiny.bin", language: "sk", formats: ["txt", "srt"])) { made.append($0) }
    let tasks = Array(ShredTasks.all.dropFirst(before))
    check(tasks.count == 3 && sessions.count == 3 && tasks.allSatisfy { $0.isMedia && $0.isQuick && $0.extraWhileActive && $0.extraAction != nil } && tasks[0].title == L("Prepisujem: „\("quick.wav")“"),
          "fronta: jeden riadok v Prenosoch na súbor s tlačidlom Zobraziť prepis")
    check(shown.count == 1 && shown[0] === sessions[0], "okno stavu sa ukáže pri prvom súbore dávky")
    spin(15) { if case .succeeded = tasks[0].state { return tasks[1].note.hasPrefix("25 %") } else { return false } }
    if case .succeeded = tasks[0].state {
        check(tasks[0].done == 100 && (tasks[0].resultText ?? "").hasPrefix(L("Prepísané: \("quick.wav.txt")")) && made == [[base + "/quick.wav.txt", base + "/quick.wav.srt"]], "prvý súbor: výsledok a zoznam vzniknutých súborov")
        check(sessions[0].state == .finished && sessions[0].segments.map(\.text) == ["prva", "druha"] && sessions[0].text == "prva\ndruha\n", "prvý súbor: relácia má všetky segmenty a čistý text")
    } else { check(false, "prvý súbor sa nedokončil: \(tasks[0].statusText)") }
    check(tasks[1].isActive && tasks[1].note.hasPrefix("25 %") && tasks[1].done == 25 && tasks[2].isActive && tasks[2].note == L("Čaká na rad…") && sessions[2].state == .waiting,
          "druhý súbor beží s priebehom a segmentmi, tretí čaká na rad (jeden naraz)")
    check(sessions[1].segments.map(\.text) == ["prva"] && sessions[1].percent == 25 && sessions[1].durationMs == 8000, "druhý súbor: relácia má doterajšie segmenty a priebeh")
    tasks[2].cancel()
    spin(5) { !tasks[2].isActive }
    check({ if case .cancelled = tasks[2].state { return true } else { return false } }() && tasks[1].isActive && sessions[2].state == .stopped, "Stop čakajúceho súboru: zruší sa bez spustenia, bežiaci ide ďalej")
    tasks[1].cancel()
    spin(10) { !tasks[1].isActive }
    check({ if case .cancelled = tasks[1].state { return true } else { return false } }() && sessions[1].state == .stopped
          && tasks[1].statusText == L("Zastavené – prepis sa uložil (\(1) segmentov). Môžete v ňom pokračovať."), "Stop bežiaceho súboru: motor uloží stav a riadok to povie")
    spin(3) { false }
    let requests = ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    let starts = requests.filter { ($0["cmd"] as? String) == "start" }
    check(starts.count == 2 && (starts[0]["path"] as? String) == base + "/quick.wav" && (starts[1]["path"] as? String) == base + "/slow.wav"
          && starts.allSatisfy { ($0["model"] as? String) == "/m/ggml-tiny.bin" && ($0["language"] as? String) == "sk" && ($0["resume"] as? Bool) == false && ($0["formats"] as? [String]) == ["txt", "srt"] },
          "motor dostal požiadavky start len pre 2 súbory (tretí sa nikdy nespustil)")
    // Pokračovanie zastaveného súboru: nová úloha so stavom „resume“ len pre ten súbor.
    controller.resume(sessions[1]) { _ in }
    func startRequests() -> [[String: Any]] {
        ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }.filter { ($0["cmd"] as? String) == "start" }
    }
    spin(10) { startRequests().count >= 3 }
    let again = startRequests()
    check(again.count == 3 && (again[2]["resume"] as? Bool) == true && (again[2]["path"] as? String) == base + "/slow.wav", "Pokračovať: nová požiadavka start s resume")
    ShredTasks.all.last?.cancel()
    spin(5) { !(ShredTasks.all.last?.isActive ?? false) }
    check(sessions[0].isRunning == false, "relácie dokončených súborov nie sú v behu")
    // Okno: čo sa uložilo a kam, „Ukázať v paneli“.
    check(sessions[0].savedFiles == [base + "/quick.wav.txt", base + "/quick.wav.srt"] && sessions[1].savedFiles.isEmpty, "uložené súbory: po dokončení áno, po zastavení nie")
    var revealed: [[String]] = []
    TranscribeUI.showInPane = { revealed.append($0) }
    check(TranscribeWindowController(session: sessions[1]).testSaved.hidden, "okno: kým sa nič neuložilo, riadok Uložené a tlačidlo sú skryté")
    let view = TranscribeWindowController(session: sessions[0])
    var info = view.testSaved
    check(!info.hidden && info.lines == [L("Uložené: \("quick.wav.txt")"), "quick.wav.srt"] && info.folder == base && info.tooltip == base && info.missing == nil
          && view.testCopyTitle == L("Kopírovať text"), "okno: Uložené s menami všetkých súborov, priečinok aj v nápovede, Kopírovať text")
    let realExists = TranscribeUI.fileExists
    TranscribeUI.fileExists = { path in Thread.sleep(forTimeInterval: 0.3); return realExists(path) }
    view.testReveal()
    check(!view.testRevealEnabled && revealed.isEmpty, "Ukázať v paneli: súbory sa hľadajú na pozadí, tlačidlo je zatiaľ neaktívne")
    spin(5) { view.testRevealEnabled }
    TranscribeUI.fileExists = realExists
    check(revealed.isEmpty && view.testSaved.missing == L("Vytvorený súbor sa v priečinku už nenašiel."), "Ukázať v paneli: zmazaný súbor to povie jednou vetou")
    try? Data("x".utf8).write(to: URL(fileURLWithPath: base + "/quick.wav.srt"))
    view.testReveal()
    spin(5) { view.testRevealEnabled }
    check(revealed == [[base + "/quick.wav.srt"]] && view.testSaved.missing == nil, "Ukázať v paneli: otvorí priečinok a označí existujúce súbory")
    sessions[0].savedFiles = [base + "/zla\u{202E}\n\u{1B}mena (čiastočný).txt"]
    view.refresh()
    info = view.testSaved
    check(info.lines == [L("Uložené: \("zlamena (čiastočný).txt")")], "okno: riadiace a smerové znaky v mene sa neukážu (\(info.lines))")
    ShredTasks.removeFinished()
    exit(failed == 0 ? 0 : 1)
}
// Posielanie do TV: klient protokolu JSON riadkov proti falošnému podprocesu, výber a príprava položiek: --cast-selftest
if (modeFlag("--cast-selftest") != nil) {
    _ = NSApplication.shared
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    func spin(_ seconds: Double, until: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while !until() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    }
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent("rsc-cast-test-\(Platform.pid)").path
    try? fm.createDirectory(atPath: base, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(atPath: base) }

    // Rozdeľovač riadkov: obrovský riadok sa zahodí aj s pokračovaním, ďalšie riadky prejdú.
    var splitter = CastLineSplitter()
    var got = splitter.feed(Data("{\"a\":1}\n{\"b\"".utf8))
    got += splitter.feed(Data(":2}\n".utf8))
    let huge = Data(repeating: 0x41, count: CastLineSplitter.maxLine + 10)
    got += splitter.feed(huge)
    got += splitter.feed(Data(repeating: 0x42, count: 100) + Data("\nok\n\n".utf8))
    check(got.map { String(decoding: $0, as: UTF8.self) } == ["{\"a\":1}", "{\"b\":2}", "ok"] && splitter.dropped == 1,
          "riadky: spojenie častí, obrovský riadok sa zahodí, prázdne sa preskočia")
    check(CastClient.parse(Data("not json".utf8)) == nil && CastClient.parse(Data("[1]".utf8)) == nil
          && CastClient.parse(Data("{\"x\":1}".utf8)) == nil && CastClient.parse(Data("{\"event\":5}".utf8)) == nil
          && CastClient.parse(Data("{\"event\":\"status\"}".utf8))?.name == "status", "zlý JSON, pole a udalosť bez mena sa ignorujú")
    let hostileDevice = CastDevice.from(["id": "x", "kind": "evil", "name": "TV\u{202E}\u{07}\u{1B}[31m" + String(repeating: "Z", count: 500), "model": ["a"]])
    check(hostileDevice.map { $0.name.count < 100 && !$0.name.unicodeScalars.contains { $0.value < 32 || $0.value == 0x202E } && $0.kind == "dlna" && $0.model.isEmpty } == true
          && CastDevice.from(["name": "bez id"]) == nil && CastDevice.from(["id": ""]) == nil, "zariadenie: riadiace znaky a dlhý názov sa vyčistia, bez id sa zahodí")
    let st = CastStatus.from(["state": "hack", "index": "x", "position": 1e99, "duration": -3, "volume": 500, "muted": 1, "title": "a\u{0}b", "error": ["x"]])
    check(st.state == "idle" && st.index == 0 && st.position == 0 && st.duration == 0 && st.volume == -1 && !st.muted && st.title == "ab" && st.error.isEmpty,
          "stav: zlé typy a rozsahy sa nahradia bezpečnými hodnotami")
    check(CastStatus.from(["state": "playing", "index": 2, "count": 5, "position": 12.5, "duration": 100, "volume": 40, "muted": true]).volume == 40
          && CastMedia.timeText(3725) == "1:02:05" && CastMedia.timeText(65) == "1:05" && CastMedia.timeText(-1) == "0:00", "stav a čas v poriadku")

    // Falošný motor: rozpráva protokolom, vypisuje aj nepriateľské riadky, príkazy zapisuje do súboru.
    let log = base + "/commands.log"
    let script = base + "/fake_engine.py"
    let fake = """
    import sys, json, signal, time
    stubborn = len(sys.argv) > 2 and sys.argv[2] == "stubborn"
    if stubborn:
        signal.signal(signal.SIGTERM, signal.SIG_IGN)
    def out(o):
        sys.stdout.write(json.dumps(o) + "\\n"); sys.stdout.flush()
    log = open(sys.argv[1], "a")
    if stubborn:
        log.write("#ready\\n"); log.flush()   # SIGTERM sa už ignoruje: skúška smie začať
    for line in sys.stdin:
        log.write(line); log.flush()
        try:
            req = json.loads(line)
        except Exception:
            out({"event": "error", "message": "bad json"}); continue
        cmd = req.get("cmd")
        if cmd == "discover":
            out({"event": "device", "id": "dlna-1", "kind": "dlna", "name": "Obývačka \\u202e\\u0007TV", "model": "Model X"})
            sys.stdout.write("this is not json\\n")
            sys.stdout.write("A" * (2 * 1024 * 1024) + "\\n"); sys.stdout.flush()
            out({"event": "mystery", "x": 1})
            out({"event": "device", "id": "cc-1", "kind": "chromecast", "name": "Projektor", "model": "Chromecast"})
            out({"event": "device", "name": "bez id"})
            out({"event": "discover_done"})
        elif cmd == "start":
            out({"event": "status", "state": "playing", "index": 0, "count": len(req.get("items", [])), "title": "Prednáška",
                 "position": 5.5, "duration": 60, "volume": 30, "muted": False})
        elif cmd == "quit":
            if not stubborn:
                break
        elif cmd == "stop":
            out({"event": "status", "state": "stopped"})
    if stubborn:
        time.sleep(60)
    """
    try? fake.write(toFile: script, atomically: true, encoding: .utf8)
    if let python = TerminalCommand.python() {
        let c = CastClient(executable: python, arguments: ["-I", script, log])
        var devices: [CastDevice] = [], done = false, statuses: [CastStatus] = [], errors: [String] = [], exited = false
        c.onDevice = { devices.append($0) }
        c.onDiscoverDone = { done = true }
        c.onStatus = { statuses.append($0) }
        c.onError = { errors.append($0) }
        c.onExit = { exited = true }
        do { try c.launch() } catch { check(false, "falošný motor sa nespustil \(error)") }
        c.discover()
        spin(10) { done }
        check(done && devices.map { $0.id } == ["dlna-1", "cc-1"] && devices.map { $0.kind } == ["dlna", "chromecast"]
              && devices[0].name == "Obývačka TV" && errors.isEmpty, "objavovanie: dve zariadenia, nepriateľské riadky a neznáma udalosť sa preskočili \(devices.map { $0.name })")
        c.send(["cmd": "start", "device": "dlna-1", "items": ["/tmp/a b.mp4", "/tmp/č.jpg"], "transcode": true,
                "ffmpeg": NSNull(), "ffprobe": "/opt/homebrew/bin/ffprobe"])
        c.send(["cmd": "seek_by", "seconds": -60])
        c.send(["cmd": "mute", "on": true])
        c.send(["cmd": "set_volume", "value": 40])
        c.send(["cmd": "jump", "index": 1])
        spin(10) { !statuses.isEmpty }
        check(statuses.first.map { $0.state == "playing" && $0.count == 2 && $0.title == "Prednáška" && $0.position == 5.5 && $0.duration == 60 && $0.volume == 30 } == true,
              "stav z motora sa prečíta")
        let pid = c.processID
        c.stop()
        spin(5) { !c.isRunning }
        check(!c.isRunning, "motor skončil po stop + quit")
        check(CastClient.encode(["cmd": "x", "bad": Double.nan]) == nil && CastClient.encode(["cmd": "a/b"]).map { String(decoding: $0, as: UTF8.self) == "{\"cmd\":\"a/b\"}\n" } == true,
              "kódovanie príkazu: jeden riadok, neplatná hodnota sa nepošle")
        let lines = ((try? String(contentsOfFile: log, encoding: .utf8)) ?? "").split(separator: "\n").compactMap {
            try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any]
        }
        let cmds = lines.compactMap { $0["cmd"] as? String }
        check(cmds == ["discover", "start", "seek_by", "mute", "set_volume", "jump", "stop", "quit"], "príkazy prišli v poradí \(cmds)")
        if let start = lines.first(where: { ($0["cmd"] as? String) == "start" }) {
            check((start["items"] as? [String]) == ["/tmp/a b.mp4", "/tmp/č.jpg"] && start["transcode"] as? Bool == true && start["ffmpeg"] is NSNull
                  && start["ffprobe"] as? String == "/opt/homebrew/bin/ffprobe" && start["device"] as? String == "dlna-1", "príkaz start má všetky polia")
        } else { check(false, "príkaz start sa nenašiel") }
        check(lines.contains { ($0["seconds"] as? Int) == -60 } && lines.contains { ($0["on"] as? Bool) == true }, "čísla a logické hodnoty ostali správne")
        _ = pid

        // Zaseknutý motor ignoruje quit aj SIGTERM: killNow ho aj tak zastaví.
        let s = CastClient(executable: python, arguments: ["-I", script, base + "/stubborn.log", "stubborn"])
        try? s.launch()
        spin(10) { ((try? String(contentsOfFile: base + "/stubborn.log", encoding: .utf8)) ?? "").contains("#ready") }   // pomalý stroj: Python sa len rozbieha
        s.send(["cmd": "quit"])
        spin(0.5) { false }
        check(s.isRunning, "zaseknutý motor po quit ešte beží (príprava skúšky)")
        s.killNow()
        spin(3) { !s.isRunning }
        check(!s.isRunning, "killNow zabije aj motor, ktorý ignoruje SIGTERM")
        let s2 = CastClient(executable: python, arguments: ["-I", script, base + "/stubborn2.log", "stubborn"])
        try? s2.launch()
        spin(10) { ((try? String(contentsOfFile: base + "/stubborn2.log", encoding: .utf8)) ?? "").contains("#ready") }
        s2.stop()
        spin(5) { !s2.isRunning }
        check(!s2.isRunning, "stop zabije motor, ktorý nereaguje na quit")
        // Koniec vstupu (aplikácia zomrela) zastaví motor sám.
        let eof = CastClient(executable: python, arguments: ["-I", script, base + "/eof.log"])
        var eofExit = false
        eof.onExit = { eofExit = true }
        try? eof.launch()
        eof.killNow()
        spin(3) { eofExit || !eof.isRunning }
        check(!eof.isRunning, "uzavretý vstup ukončí motor")
    } else {
        print("skip  Python 3 nie je, skúška klienta proti falošnému motoru sa preskočila")
    }

    // Výber položiek: priečinok o jednu úroveň, nepodporované a odkazy preskočené.
    let media = base + "/media"
    try? fm.createDirectory(atPath: media + "/sub", withIntermediateDirectories: true)
    for name in ["b.mp4", "a.MKV", "x.txt", ".skryty.mp4", "sub/deep.mp4", "c.jpg", "d.pdf", "e.key", "f.pptx"] {
        fm.createFile(atPath: media + "/" + name, contents: Data("x".utf8))
    }
    try? fm.createSymbolicLink(atPath: media + "/link.mp4", withDestinationPath: media + "/b.mp4")
    let gathered = CastMedia.gather([media, base + "/nic.mp4"])
    check(gathered.paths.map { ($0 as NSString).lastPathComponent } == ["a.MKV", "b.mp4", "c.jpg", "d.pdf", "e.key", "f.pptx"] && gathered.skipped >= 2,
          "výber: priečinok o jednu úroveň, skryté, odkazy a neznáme preskočené \(gathered.paths.map { ($0 as NSString).lastPathComponent }) \(gathered.skipped)")
    check(CastMedia.kind("a.MP3") == .audio && CastMedia.kind("a.docx") == nil && CastMedia.kind("a.key") == .keynote, "druhy súborov podľa prípony")

    // Snímky: PDF → JPEG 1920 px do súkromného priečinka.
    let pdf = PDFDocument()
    for i in 0..<3 {
        let image = NSImage(size: NSSize(width: 400, height: 300), flipped: false) { rect in
            NSColor(calibratedHue: CGFloat(i) / 3, saturation: 1, brightness: 1, alpha: 1).setFill()
            rect.fill()
            return true
        }
        if let page = PDFPage(image: image) { pdf.insert(page, at: i) }
    }
    let pdfPath = base + "/slides.pdf"
    pdf.write(toFile: pdfPath)
    let work = base + "/work"
    try? fm.createDirectory(atPath: work, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    let rendered = (try? CastPrepare.items(from: [pdfPath, media + "/c.jpg"], folder: work, cancelled: { false })) ?? []
    let widths = rendered.prefix(3).compactMap { item in NSImage(contentsOfFile: item.path)?.representations.first.map { $0.pixelsWide } }
    check(rendered.count == 4 && rendered.prefix(3).allSatisfy { $0.slide && $0.path.hasPrefix(work + "/") } && widths == [1920, 1920, 1920]
          && rendered[0].label == L("Snímka \(1)/\(3)") && rendered[3].label == "c.jpg" && !rendered[3].slide, "PDF sa vykreslí na 3 JPEG po 1920 px \(widths) \(rendered.map { $0.label })")
    check(((try? fm.attributesOfItem(atPath: work))?[.posixPermissions] as? Int) == 0o700, "priečinok so snímkami je súkromný (0700)")
    check((try? CastPrepare.items(from: [media + "/e.key"], folder: work, cancelled: { false })) == nil, "Keynote sa neprevádza, ponúkne sa PDF")
    check((try? CastPrepare.items(from: [pdfPath], folder: work, cancelled: { true })) == nil, "príprava snímok sa dá zrušiť")
    check((try? CastPrepare.renderSlides(pdf: media + "/x.txt", into: work, prefix: "z", cancelled: { false })) == nil, "pokazené PDF dá chybu")

    // Ovládač: dvojklik na Poslať, stĺpce jedináčika, uvoľnenie uspávania po konečnom stave.
    if let python = TerminalCommand.python() {
        let controller = CastController.shared
        let defaults = UserDefaults.standard
        let savedID = defaults.object(forKey: "castLastDeviceID"), savedName = defaults.object(forKey: "castLastDeviceName")
        // Dočasné priečinky tohto behu (nie všetky „rsc-cast-*“ v systémovom priečinku: druhý beh naraz, napr. na CI, by test zlomil).
        var myTempDirs = Set<String>()
        func noteTemp() { if let t = controller.selftestState.temp { myTempDirs.insert(t) } }
        let device = CastDevice.from(["id": "dlna-1", "kind": "dlna", "name": "Obývačka", "model": "X"])!
        func openOnce() -> CastClient {
            let c = CastClient(executable: python, arguments: ["-I", script, base + "/ctl.log"])
            try? c.launch()
            controller.selftestOpen(client: c, sources: [media + "/c.jpg"])
            controller.selftestAdd(device)
            return c
        }
        _ = openOnce()
        let gen0 = controller.selftestState.generation
        controller.selftestSend()
        let afterFirst = controller.selftestState
        noteTemp()
        controller.selftestSend()   // dvojklik počas prípravy
        let afterSecond = controller.selftestState
        check(afterFirst.generation == gen0 + 1 && afterSecond.generation == afterFirst.generation && afterSecond.temp == afterFirst.temp && !afterSecond.sendEnabled,
              "Poslať: druhý klik počas prípravy sa ignoruje")
        spin(10) { controller.selftestState.hasControl }
        let st1 = controller.selftestState
        noteTemp()
        check(st1.hasControl && st1.awake && st1.deviceColumns == 3 && st1.playlistColumns == 1, "po poslaní: ovládacie okno, uspávanie zakázané, stĺpce \(st1.deviceColumns)/\(st1.playlistColumns)")
        var done = CastStatus(); done.state = "stopped"; done.isFinal = true
        controller.apply(done)
        let st2 = controller.selftestState
        check(!st2.awake && st2.hasControl, "konečný stav uvoľní uspávanie a okno ostane otvorené")
        check(CastStatus.from(["state": "stopped", "final": true]).isFinal && !CastStatus.from(["state": "stopped", "final": "yes"]).isFinal, "stav: final sa číta len ako bool")
        controller.shutdown()
        // Druhé použitie jedináčika: stĺpce sa nezdvojnásobia.
        _ = openOnce()
        controller.selftestSend()
        spin(10) { controller.selftestState.hasControl }
        let st3 = controller.selftestState
        noteTemp()
        check(st3.deviceColumns == 3 && st3.playlistColumns == 1 && st3.awake, "druhé zobrazenie: stĺpce sa nezdvojili \(st3.deviceColumns)/\(st3.playlistColumns)")
        controller.shutdown()
        // Zrkadlenie obrazovky: tlačidlo je v okne zariadení, návod sa ukáže, nič sa naozaj neotvára.
        _ = openOnce()
        var sheetShown = false, settingsOpened = false, openedFiles: [String] = []
        controller.runInstructionSheet = { _ in sheetShown = true; return .alertFirstButtonReturn }
        controller.openSettings = { settingsOpened = true }
        controller.openFile = { openedFiles.append($0) }
        let mb = controller.selftestMirrorState
        check(mb.hasButton && mb.buttonTip == L("Projektor alebo TV s Miracastom (Windows) alebo AirPlay (Mac) – zrkadlí sa celá obrazovka"), "zrkadlenie: tlačidlo je v okne zariadení s popisom")
        controller.selftestMirror()
        let ma = controller.selftestMirrorState
        check(sheetShown && settingsOpened && ma.windowOpen && ma.text == L("Kliknite v lište na Ovládacie centrum → Zrkadlenie obrazovky a vyberte televízor alebo projektor (AirPlay)."), "zrkadlenie: návod na AirPlay, otvoria sa nastavenia displejov a malé okno")
        controller.selftestMirrorOpen()
        check(openedFiles == [media + "/c.jpg"], "zrkadlenie: Otvoriť otvorí prvý súbor \(openedFiles)")
        check(CastMedia.openable(media + "/c.jpg") && !CastMedia.openable(media + "/run.sh") && !CastMedia.openable(media + "/run.command")
              && !CastMedia.openable(media + "/Tool.app") && !CastMedia.openable(media + "/missing.mp4"), "zrkadlenie: Otvoriť pozná len obyčajné médiá, nie skripty, .command ani .app")
        controller.shutdown()
        check(!controller.selftestMirrorState.windowOpen, "zrkadlenie: zatvorenie zavrie aj malé okno")
        check(!controller.selftestState.awake && controller.selftestState.temp == nil && !myTempDirs.contains { fm.fileExists(atPath: $0) }, "zatvorenie uvoľní uspávanie a zmaže dočasné priečinky")
        if let v = savedID { defaults.set(v, forKey: "castLastDeviceID") } else { defaults.removeObject(forKey: "castLastDeviceID") }
        if let v = savedName { defaults.set(v, forKey: "castLastDeviceName") } else { defaults.removeObject(forKey: "castLastDeviceName") }
    }
    exit(failed == 0 ? 0 : 1)
}
#endif

// Test pravidiel hromadného premenovania a masky hľadania: --tools-selftest
if (modeFlag("--tools-selftest") != nil) {
    let names = ["IMG_001.JPG", "IMG_002.JPG", "poznámky.txt", ".zshrc", "priečinok"]
    var failed = 0
    func check(_ got: [String], _ want: [String], _ what: String) {
        let ok = got == want
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what, got)
    }
    check(RenameRule.apply(names, mask: "[N]", find: "", replace: "", regex: false, counterStart: 1, digits: 2, letterCase: 0),
          names, "bez zmeny")
    check(RenameRule.apply(names, mask: "Foto [C]", find: "", replace: "", regex: false, counterStart: 9, digits: 3, letterCase: 0),
          ["Foto 009.JPG", "Foto 010.JPG", "Foto 011.txt", "Foto 012", "Foto 013"], "maska s počítadlom")
    check(RenameRule.apply(names, mask: "[N]", find: "IMG_", replace: "", regex: false, counterStart: 1, digits: 1, letterCase: 1),
          ["001.jpg", "002.jpg", "poznámky.txt", ".zshrc", "priečinok"], "nahradenie a malé písmená")
    check(RenameRule.apply(names, mask: "[N]", find: "(\\d+)", replace: "n$1", regex: true, counterStart: 1, digits: 1, letterCase: 0),
          ["IMG_n001.JPG", "IMG_n002.JPG", "poznámky.txt", ".zshrc", "priečinok"], "regulárny výraz")
    let numbered = ["scan_0042_final.pdf", "Report.v3.2024.txt", "kapitola 3.txt"]
    check(RenameRule.apply(numbered, mask: "[N]", find: "^.*?(\\d+).*$", replace: "$1", regex: true, counterStart: 1, digits: 2, letterCase: 0),
          ["0042.pdf", "3.txt", "3.txt"], "len číslo z názvu")
    check(RenameRule.apply(numbered, mask: "[N]", find: "(?<!\\d)(\\d)(?!\\d)", replace: "0$1", regex: true, counterStart: 1, digits: 2, letterCase: 0),
          ["scan_0042_final.pdf", "Report.v03.2024.txt", "kapitola 03.txt"], "doplniť nulu")
    #if canImport(AppKit)
    let star = SearchController.matcher("*.jpg")
    let part = SearchController.matcher("poznam")
    check([star("IMG_001.JPG"), star("a.txt"), part("Poznámky.txt"), part("x")].map { "\($0)" },
          ["true", "false", "true", "false"], "hľadanie")
    let probe = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-obsah.txt")
    try? Data("Prvý riadok\nFaktúra č. 42\n".utf8).write(to: probe)
    let binary = probe.appendingPathExtension("bin")
    try? Data([0x66, 0x61, 0x6b, 0x74, 0x00, 0x75, 0x72, 0x61]).write(to: binary)
    check([SearchController.fileContains(probe, text: "faktura"), SearchController.fileContains(probe, text: "zmluva"),
           SearchController.fileContains(binary, text: "fakt"),
           SearchController.fileContains(probe.deletingLastPathComponent(), text: "a")].map { "\($0)" },
          ["true", "false", "false", "false"], "hľadanie v obsahu")
    try? FileManager.default.removeItem(at: probe)
    try? FileManager.default.removeItem(at: binary)
    let abc = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-abc.txt")
    try? Data("abc".utf8).write(to: abc)
    check(Checksum.Algorithm.allCases.map { Checksum.file(abc.path, $0) ?? "-" }.map { String($0.prefix(16)) },
          ["ba7816bf8f01cfea", "a9993e364706816a", "900150983cd24fb0", "ddaf35a193617aba", "352441c2"], "kontrolné súčty")
    try? FileManager.default.removeItem(at: abc)
    let fifo = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-fifo").path
    mkfifo(fifo, 0o600)
    let fifoDiff: Bool
    if case .failed = FileDiff.compare(fifo, fifo) { fifoDiff = true } else { fifoDiff = false }
    check([Checksum.file(fifo, .sha256) ?? "nil", fifoDiff ? "zlyhá" : "-"], ["nil", "zlyhá"], "FIFO sa neotvára")
    unlink(fifo)
    check([Checksum.normalize(" SHA256:BA7816BF8F01CFEA414140DE5DAE2223B00361A396177A9CB410FF61F20015AD\n"), Checksum.normalize("abc"),
           Checksum.normalize("352441C2")].map { $0 ?? "nil" },
          ["ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "nil", "352441c2"], "súčet zo schránky")
    let listed = Checksum.parseList("""
        # komentár
        900150983cd24fb0d6963f7d28e17f72  a.txt
        900150983CD24FB0D6963F7D28E17F72 *bin/b.iso
        SHA256 (c d.txt) = ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad
        e.zip 352441C2
        nie je súčet
        """, defaultName: nil)
    check(listed.map { "\($0.name)=\($0.hash.prefix(6))" }, ["a.txt=900150", "bin/b.iso=900150", "c d.txt=ba7816", "e.zip=352441"],
          "súbor so súčtami")
    check(Checksum.parseList("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad\n", defaultName: Checksum.defaultName(forList: "x.iso.sha256"))
            .map(\.name) + [Checksum.isListFile("SHA256SUMS") ? "ano" : "nie", Checksum.isListFile("a.txt") ? "ano" : "nie"],
          ["x.iso", "ano", "nie"], "holý súčet v súbor.iso.sha256")
    // Názov s medzerou na začiatku, zapísaný názov s \n (zvyk sha256sum) a konflikt na serveri.
    let sumA = "900150983cd24fb0d6963f7d28e17f72"
    check(Checksum.parseList("\(sumA)   lead.txt\n\\\(sumA)  a\\nb\\\\c.txt\n", defaultName: nil).map(\.name), [" lead.txt", "a\nb\\c.txt"],
          "súčty: medzera na začiatku názvu a zapísaný názov")
    let remoteOut = Checksum.parseRemote("\(sumA)  a\n\(sumA) b\n\(sumA)  dup\n\(sumA)  dup\n")
    check([remoteOut.hashes["a"] != nil, remoteOut.hashes["b"] != nil, remoteOut.hashes["dup"] == nil, remoteOut.conflicts.contains("dup")]
            .map { $0 ? "ano" : "nie" }, ["ano", "ano", "ano", "ano"], "súčty zo servera: dvakrát ten istý názov je konflikt")
    // Zoznam pre --files-from: názvy začínajúce # alebo ; sa musia preniesť (bez „./“ by ich rsync vzal za komentár).
    do {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-ff")
        let src = root.appendingPathComponent("src"), dst = root.appendingPathComponent("dst")
        try? FileManager.default.createDirectory(at: src.appendingPathComponent("d"), withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: dst, withIntermediateDirectories: true)
        for name in ["#x", ";y", "d/z"] { try? Data("1".utf8).write(to: src.appendingPathComponent(name)) }
        if let list = FolderCompare.writeList(["#x", ";y", "d/z"]) {
            let p = Process()
            p.setExact(tool: RsyncTool.current.path, arguments: ["-r", "--files-from=" + Platform.toolPath(list), "--", Platform.toolPath(src.path + "/"), Platform.toolPath(dst.path + "/")])
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            try? p.run()
            p.waitUntilExit()
            try? FileManager.default.removeItem(atPath: list)
        }
        check(["#x", ";y", "d/z"].map { FileManager.default.fileExists(atPath: dst.appendingPathComponent($0).path) ? "ano" : "nie" }, ["ano", "ano", "ano"],
              "porovnanie: --files-from prenesie aj názvy začínajúce # a ;")
        try? FileManager.default.removeItem(at: root)
    }
    let ambiguous = FolderCompare.merge(leftToRight: FolderCompare.parse(">f+++++++++ n\\#012l\n>f+++++++++ ok\n"),
                                        rightToLeft: [])
    check(ambiguous.map { "\($0.path) \($0.ambiguous) \($0.checked)" }, ["n\\#012l true false", "ok false true"],
          "porovnanie: názov s \\#012 ostane ako rozdiel, ale neoznačený a nesynchronizuje sa")
    check([AI.url(.claude, prompt: "Zhrň & prelož?", desktopApp: false)?.absoluteString ?? "-",
           AI.url(.claude, prompt: "a", desktopApp: true)?.absoluteString ?? "-",
           AI.url(.chatgpt, prompt: "x y", desktopApp: false)?.absoluteString ?? "-",
           AI.url(.gemini, prompt: "x", desktopApp: false)?.absoluteString ?? "-",
           AI.url(.claude, prompt: String(repeating: "č", count: AI.promptLimit + 1), desktopApp: false)?.absoluteString ?? "pridlhé"],
          ["https://claude.ai/new?q=Zhr%C5%88%20%26%20prelo%C5%BE%3F", "claude://claude.ai/new?q=a",
           "https://chatgpt.com/?prompt=x%20y", "https://gemini.google.com/app?q=x", "pridlhé"], "AI: odkazy s otázkou")
    #if canImport(AppKit)
    check([TerminalApp.ghostty.arguments(folder: "/a b", script: "/t/s.command"), TerminalApp.wezterm.arguments(folder: "/a", script: nil),
           TerminalApp.kitty.arguments(folder: "/a", script: "/s"), TerminalApp.alacritty.arguments(folder: "/a", script: "/s")]
            .map { $0.joined(separator: "|") },
          ["--working-directory=/a b|-e|/bin/zsh|/t/s.command", "start|--cwd|/a",
           "--directory|/a|/bin/zsh|/s", "--working-directory|/a|-e|/bin/zsh|/s"], "terminál: argumenty")
    #endif
    let textFile = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-ai.txt")
    try? Data("obsah súboru".utf8).write(to: textFile)
    let binFile = textFile.appendingPathExtension("bin")
    try? Data([1, 0, 2]).write(to: binFile)
    check([AI.inlineText([textFile.path]) ?? "nil", AI.inlineText([textFile.path, binFile.path]) ?? "nil",
           AI.compose("Zhrň", inline: "X"), AI.compose("", inline: nil)],
          ["--- \(textFile.lastPathComponent) ---\nobsah súboru", "nil", "Zhrň\n\nX", ""], "AI: obsah textových súborov")
    // Čo zaberá miesto: du nad skúšobným priečinkom (veľký podpriečinok, menší súbor, názov s medzerou a apostrofom).
    let spaceDir = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-space")
    try? FileManager.default.createDirectory(at: spaceDir.appendingPathComponent("veľký priečinok"), withIntermediateDirectories: true)
    try? Data(count: 300_000).write(to: spaceDir.appendingPathComponent("veľký priečinok/a.bin"))
    try? Data(count: 50_000).write(to: spaceDir.appendingPathComponent("Rock'n roll.txt"))
    // Názov s novým riadkom nesmie podvrhnúť riadok (napr. „..“ – Do koša by mierilo na nadradený priečinok).
    try? Data(count: 10).write(to: spaceDir.appendingPathComponent("zly\n999999\tD\t..\nx"))
    // Pevný odkaz v priečinku na súbor vedľa: započíta sa len raz.
    try? FileManager.default.linkItem(at: spaceDir.appendingPathComponent("Rock'n roll.txt"),
                                      to: spaceDir.appendingPathComponent("veľký priečinok/odkaz.txt"))
    let du = Process()
    du.executableURL = URL(fileURLWithPath: "/bin/sh")
    du.arguments = ["-c", SpaceUsage.command(spaceDir.path)]
    let duPipe = Pipe()
    du.standardOutput = duPipe
    try? du.run()
    let duOutput = String(decoding: duPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    du.waitUntilExit()
    let space = SpaceUsage.parse(duOutput)
    check(space.items.map { "\($0.name)|\($0.isDirectory)" } + [(350_000..<395_000).contains(space.total) ? "spolu ok" : "spolu \(space.total)"],
          ["veľký priečinok|true", "Rock'n roll.txt|false", "spolu ok"], "čo zaberá miesto")
    try? FileManager.default.removeItem(at: spaceDir)
    // AI cez API: telo požiadavky pre každú službu, chyby, návrhy názvov, povolené adresy vlastného servera.
    let apiFiles = AIAPI.attachments([textFile.path, binFile.path], provider: .anthropic)
    check(apiFiles.map { $0.sent ? "ano" : "nie" }, ["ano", "nie"], "AI API: čo sa odošle")
    func body(_ request: URLRequest?) -> [String: Any] {
        (request?.httpBody).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
    }
    let claudeRequest = try? AIAPI.request(provider: .anthropic, model: "claude-opus-5-5", key: "k", system: "S", prompt: "Q",
                                           attachments: apiFiles, schema: AIAPI.renameSchema)
    let claudeBody = body(claudeRequest)
    let claudeContent = ((claudeBody["messages"] as? [[String: Any]])?.first?["content"] as? [[String: Any]]) ?? []
    check([claudeRequest?.url?.absoluteString ?? "-", claudeRequest?.value(forHTTPHeaderField: "x-api-key") ?? "-",
           claudeRequest?.value(forHTTPHeaderField: "anthropic-beta") ?? "-", claudeBody["fallbacks"] as? String ?? "-",
           "\(claudeContent.count)", claudeContent.last?["text"] as? String ?? "-",
           ((claudeBody["output_config"] as? [String: Any])?["format"] as? [String: Any])?["type"] as? String ?? "-"],
          ["https://api.anthropic.com/v1/messages", "k", "server-side-fallback-2026-07-01", "default", "2", "Q", "json_schema"],
          "AI API: požiadavka pre Claude")
    let haikuBody = body(try? AIAPI.request(provider: .anthropic, model: "claude-haiku-4-5", key: "k", system: "S", prompt: "Q", attachments: []))
    check([haikuBody["fallbacks"] == nil ? "bez" : "s", haikuBody["output_config"] == nil ? "bez" : "s"], ["bez", "bez"],
          "AI API: starší model bez fallbacks")
    let openAIRequest = try? AIAPI.request(provider: .openai, model: "m", key: "k", system: "S", prompt: "Q", attachments: apiFiles)
    let geminiRequest = try? AIAPI.request(provider: .gemini, model: "gemini-x", key: "g", system: "S", prompt: "Q", attachments: apiFiles)
    check([openAIRequest?.url?.absoluteString ?? "-", openAIRequest?.value(forHTTPHeaderField: "Authorization") ?? "-",
           geminiRequest?.url?.absoluteString ?? "-", geminiRequest?.value(forHTTPHeaderField: "x-goog-api-key") ?? "-"],
          ["https://api.openai.com/v1/chat/completions", "Bearer k",
           "https://generativelanguage.googleapis.com/v1beta/models/gemini-x:generateContent", "g"], "AI API: OpenAI a Gemini")
    check(["https://x.example/v1", "http://localhost:11434/v1", "http://192.168.1.5:11434", "http://10.0.0.2", "http://example.com/v1",
           "http://172.40.0.1", "ftp://localhost", "http://127.0.0.1:8080", "http://mac-mini.local:11434", "http://127.evil.com",
           "http://127.0.0.1.nip.io", "http://10.0.0.1.evil.com", "http://10.evil.0.0.1.com", "http://a.b.local",
           "http://127.0.0.1@evil.com", "http://[::1]:11434"].map { AIAPI.baseAllowed($0) ? "ano" : "nie" },
          ["ano", "ano", "ano", "ano", "nie", "nie", "nie", "ano", "ano", "nie", "nie", "nie", "nie", "nie", "nie", "ano"],
          "AI API: adresa vlastného servera")
    let linkFile = textFile.deletingLastPathComponent().appendingPathComponent("rsc-selftest-\(Platform.pid)-odkaz.txt")
    try? FileManager.default.createSymbolicLink(at: linkFile, withDestinationURL: textFile)
    check(AIAPI.attachments([linkFile.path], provider: .anthropic).map { $0.sent ? "ano" : "nie" }, ["nie"], "AI API: odkaz sa nenasleduje")
    try? FileManager.default.removeItem(at: linkFile)
    func parsed(_ provider: AIAPI.Provider, _ status: Int, _ json: String) -> String {
        do { return try AIAPI.parse(provider: provider, status: status, data: Data(json.utf8)) } catch { return "chyba" }
    }
    check([parsed(.anthropic, 200, #"{"content":[{"type":"thinking","thinking":""},{"type":"text","text":"Ahoj"}],"stop_reason":"end_turn"}"#),
           parsed(.anthropic, 200, #"{"content":[],"stop_reason":"refusal"}"#),
           parsed(.openai, 200, #"{"choices":[{"message":{"content":"OK"},"finish_reason":"stop"}]}"#),
           parsed(.gemini, 200, #"{"candidates":[{"content":{"parts":[{"text":"x","thought":true},{"text":"G"}]}}]}"#),
           parsed(.openai, 401, #"{"error":{"message":"bad key"}}"#)],
          ["Ahoj", "chyba", "OK", "G", "chyba"], "AI API: čítanie odpovede")
    let aiRenamed = AIAPI.renameResults("```json\n{\"names\":[{\"index\":0,\"name\":\"Faktúra 2026-03.pdf\"},{\"index\":1,\"name\":\"a/b: c\"},{\"index\":2,\"name\":\"rovnaký\"},{\"index\":9,\"name\":\"x\"}]}\n```",
                                        names: ["scan1.pdf", "IMG_1.JPG", "rovnaký"])
    check([aiRenamed[0] ?? "-", aiRenamed[1] ?? "-", aiRenamed[2] ?? "-", "\(aiRenamed.count)"],
          ["Faktúra 2026-03.pdf", "a b c.JPG", "-", "2"], "AI API: návrhy názvov")
    try? FileManager.default.removeItem(at: textFile)
    try? FileManager.default.removeItem(at: binFile)
    let diffDir = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-diff")
    try? FileManager.default.createDirectory(at: diffDir, withIntermediateDirectories: true)
    let (da, db, dc) = (diffDir.appendingPathComponent("a.txt"), diffDir.appendingPathComponent("b.txt"), diffDir.appendingPathComponent("c.bin"))
    try? Data("jeden\ndva\ntri\n".utf8).write(to: da)
    try? Data("jeden\nDVA\ntri\n".utf8).write(to: db)
    try? Data([0, 1, 2, 3]).write(to: dc)
    let textDiff: String
    if case .text(let output) = FileDiff.compare(da.path, db.path) { textDiff = output } else { textDiff = "" }
    let binaryDiff: Bool
    if case .binary = FileDiff.compare(da.path, dc.path) { binaryDiff = true } else { binaryDiff = false }
    check([FileDiff.compare(da.path, da.path) == .same ? "rovnaké" : "-", textDiff.contains("-dva\n+DVA") ? "text" : textDiff,
           binaryDiff ? "binárne" : "-"], ["rovnaké", "text", "binárne"], "porovnanie súborov")
    let paneA = FileEntry(url: da, path: da.path, name: "a.txt", isDirectory: false, size: nil, modified: nil)
    let paneB = FileEntry(url: db, path: db.path, name: "b.txt", isDirectory: false, size: nil, modified: nil)
    check([FileDiff.pair(active: [paneA, paneB], passive: [], passiveFolder: "").map { $0.1 } ?? "-",
           FileDiff.pair(active: [paneA], passive: [paneB], passiveFolder: "/neexistuje").map { $0.1 } ?? "-",
           FileDiff.pair(active: [paneA], passive: [], passiveFolder: diffDir.path).map { $0.1 } ?? "nič"],
          [db.path, db.path, "nič"], "porovnanie súborov: ktoré dva")
    try? FileManager.default.removeItem(at: diffDir)
    let dupDir = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-dup")
    try? FileManager.default.createDirectory(at: dupDir.appendingPathComponent("pod"), withIntermediateDirectories: true)
    let big = Data((0..<200_000).map { UInt8($0 % 251) })
    var bigOther = big
    bigOther[150_000] = 7
    for (name, data) in [("a.txt", Data("rovnaké".utf8)), ("pod/b.txt", Data("rovnaké".utf8)), ("c.txt", Data("iné!!!!".utf8)),
                         ("x.bin", big), ("pod/y.bin", big), ("z.bin", bigOther), ("prazdny", Data()), ("pod/prazdny2", Data())] {
        try? data.write(to: dupDir.appendingPathComponent(name))
    }
    let groups = Duplicates.find(in: dupDir.path)
    check(groups.map { $0.map { String($0.path.dropFirst(dupDir.path.count + 1)) }.sorted().joined(separator: "=") },
          ["pod/y.bin=x.bin", "a.txt=pod/b.txt"], "duplicity")
    try? FileManager.default.removeItem(at: dupDir)
    let attrDir = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-attr")
    try? FileManager.default.createDirectory(at: attrDir.appendingPathComponent("pod"), withIntermediateDirectories: true)
    let attrFile = attrDir.appendingPathComponent("pod/a.sh")
    try? Data("echo".utf8).write(to: attrFile)
    try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: attrFile.path)
    let fixed = Date(timeIntervalSince1970: 1_600_000_000)
    var attrOptions = Attributes.Options()
    attrOptions.date = .fixed(fixed)
    attrOptions.executable = .on
    attrOptions.recursive = true
    let outsideFile = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-mimo.txt")
    try? Data("x".utf8).write(to: outsideFile)
    try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: outsideFile.path)
    try? FileManager.default.createSymbolicLink(atPath: attrDir.appendingPathComponent("odkaz").path, withDestinationPath: outsideFile.path)
    let attrOutcome = Attributes.apply([attrDir.path], attrOptions)
    let outsideMode = (try? FileManager.default.attributesOfItem(atPath: outsideFile.path))?[.posixPermissions] as? Int ?? 0
    check([String(format: "%o", outsideMode)], ["644"], "atribúty: odkaz von z priečinka sa nemení")
    try? FileManager.default.removeItem(at: outsideFile)
    let attrInfo = try? FileManager.default.attributesOfItem(atPath: attrFile.path)
    attrOptions = Attributes.Options()
    attrOptions.readOnly = .on
    _ = Attributes.apply([attrFile.path], attrOptions)
    let readOnlyMode = (try? FileManager.default.attributesOfItem(atPath: attrFile.path))?[.posixPermissions] as? Int ?? 0
    check(["\(attrOutcome.changed)", "\((attrInfo?[.modificationDate] as? Date) == fixed)",
           String(format: "%o", attrInfo?[.posixPermissions] as? Int ?? 0), String(format: "%o", readOnlyMode),
           "\(Attributes.exifDate(attrFile.path) == nil)"],
          ["3", "true", "755", "555", "true"], "dátum a atribúty")
    try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: attrFile.path)
    try? FileManager.default.removeItem(at: attrDir)
    // Zmena dátumu na pomalom disku: beží mimo hlavného vlákna, dá sa zastaviť a okno zavrieť.
    do {
        _ = NSApplication.shared
        let slowDir = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-attrslow").path
        try? FileManager.default.createDirectory(atPath: slowDir, withIntermediateDirectories: true)
        let slowFiles = (0..<4).map { "\(slowDir)/\($0).txt" }
        for file in slowFiles {
            FileManager.default.createFile(atPath: file, contents: Data())
            try? FileManager.default.setAttributes([.modificationDate: fixed], ofItemAtPath: file)
        }
        func untouched() -> Int {
            slowFiles.filter { (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date == fixed }.count
        }
        func spin(_ seconds: Double, until: () -> Bool) {
            let end = Date().addingTimeInterval(seconds)
            while !until() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        }
        let gate = DispatchSemaphore(value: 0)
        Attributes.beforeItem = { _ in gate.wait() }
        let slow = AttributesController(paths: slowFiles)
        var started = Date()
        slow.selftestApplyNow()
        slow.selftestApplyNow()   // druhé spustenie počas behu sa ignoruje
        check([slow.selftestState.running ? "beží" : "nie", Date().timeIntervalSince(started) < 1 ? "hneď" : "čaká"],
              ["beží", "hneď"], "atribúty: zmena neblokuje okno")
        spin(0.3) { false }
        slow.selftestClose()   // prvé zavretie = zastaviť
        gate.signal()
        spin(5) { !slow.selftestState.running }
        check(["\(slow.selftestState.running)", "\(untouched())"], ["false", "3"], "atribúty: zastavenie po rozrobenej položke")
        slow.selftestApplyNow()
        spin(0.3) { false }
        started = Date()
        slow.selftestClose()
        slow.selftestClose()   // dvojklik na „Zastaviť“
        check(["\(slow.selftestState.running)"], ["true"], "atribúty: dvojklik na Zastaviť okno nezavrie")
        spin(0.6) { false }
        slow.selftestClose()   // disk neodpovedá: okno sa zavrie
        check([Date().timeIntervalSince(started) < 1 ? "hneď" : "čaká"], ["hneď"], "atribúty: okno sa dá zavrieť, keď disk neodpovedá")
        for _ in 0..<4 { gate.signal() }
        spin(0.5) { false }
        Attributes.beforeItem = nil
        try? FileManager.default.removeItem(atPath: slowDir)
    }
    // Kontrolné súčty priečinka: prechádza sa mimo hlavného vlákna, zatvorenie to zruší.
    do {
        _ = NSApplication.shared
        let sumDir = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-sucty").path
        try? FileManager.default.createDirectory(atPath: sumDir + "/d", withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: sumDir + "/d/a.txt", contents: Data("abc".utf8))
        func spin(_ seconds: Double, until: () -> Bool) {
            let end = Date().addingTimeInterval(seconds)
            while !until() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        }
        let gate = DispatchSemaphore(value: 0)
        ChecksumController.walkHook = { gate.wait() }
        let started = Date()
        let slow = ChecksumController(folder: sumDir, names: ["d"], directories: ["d"])
        check([Date().timeIntervalSince(started) < 2 ? "hneď" : "čaká", "\(slow.selftestRows.count)"], ["hneď", "0"], "súčty: okno sa otvorí hneď")
        gate.signal()
        spin(10) { slow.selftestRows.first?.actual != nil }
        check(slow.selftestRows.map(\.name), ["d/a.txt"], "súčty: po prejdení sa spočítajú")
        let closed = ChecksumController(folder: sumDir, names: ["d"], directories: ["d"])
        closed.selftestClose()
        gate.signal()
        spin(0.5) { false }
        check(["\(closed.selftestRows.count)"], ["0"], "súčty: po zatvorení sa neskorá odpoveď ignoruje")
        ChecksumController.walkHook = nil
        try? FileManager.default.removeItem(atPath: sumDir)
    }
    // Sériová konzola: výber portov, rýchlosť podľa čitateľnosti odpovede, skript pre terminál, skutočný port cez pty.
    check([SerialConsole.describe(path: "/dev/cu.usbserial-1420", product: nil, vendorID: 0x0403)?.title ?? "nil",
           SerialConsole.describe(path: "/dev/cu.usbmodem14101", product: "Cisco USB Console", vendorID: 0x05A6)?.title ?? "nil",
           SerialConsole.describe(path: "/dev/cu.JBLCharge4", product: nil, vendorID: nil)?.title ?? "nil",
           SerialConsole.describe(path: "/dev/cu.Bluetooth-Incoming-Port", product: nil, vendorID: nil)?.title ?? "nil",
           SerialConsole.describe(path: "/dev/cu.debug-console", product: nil, vendorID: nil)?.title ?? "nil"],
          ["FTDI – cu.usbserial-1420", "Cisco USB Console – cu.usbmodem14101", "nil", "nil", "nil"], "sériová konzola: káble")
    let garbage = Data([0x80, 0xF8, 0x00, 0xE0, 0x78, 0x86, 0x00, 0xFE])
    let detected = try? SerialConsole.detect("x") { _, speed in speed == 115200 ? Data("\r\nMikroTik Login: ".utf8) : garbage }
    let silent = try? SerialConsole.detect("x") { _, _ in Data() }
    check(["\(detected?.speed ?? 0)", detected?.reply ?? "", "\(silent?.speed ?? -1)",
           "\(SerialConsole.score(Data("Switch>".utf8)))", "\(SerialConsole.score(garbage) < 0.5)"],
          ["115200", "MikroTik Login:", "-1", "1.0", "true"], "sériová konzola: rýchlosť")
    let serialScript = SerialConsole.script(port: "/dev/cu.usbserial-1", speed: 9600, log: "/tmp/a b/k.log")
    check([serialScript.contains("exec /usr/bin/script -q '/tmp/a b/k.log' /usr/bin/screen /dev/cu.usbserial-1 9600") ? "ok" : serialScript,
           SerialConsole.logName(port: "/dev/cu.usbserial-14 20", date: Date(timeIntervalSince1970: 0)).contains("-usbserial-14-20-1970-01-01-") ? "ok" : "zlé meno"],
          ["ok", "ok"], "sériová konzola: skript pre terminál")
    let logDir = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-serial")
    try? FileManager.default.createDirectory(at: logDir, withIntermediateDirectories: true)
    let firstLog = SerialConsole.freeLogPath(folder: logDir.path, port: "/dev/cu.usbserial-1")
    FileManager.default.createFile(atPath: firstLog, contents: nil)
    check([SerialConsole.freeLogPath(folder: logDir.path, port: "/dev/cu.usbserial-1") == String(firstLog.dropLast(4)) + "-2.log" ? "ok" : "prepíše"],
          ["ok"], "sériová konzola: záznam neprepíše starý")
    try? FileManager.default.removeItem(at: logDir)
    var ptyMaster: Int32 = 0, ptySlave: Int32 = 0
    if openpty(&ptyMaster, &ptySlave, nil, nil, nil) == 0, let slaveName = ttyname(ptySlave).map({ String(cString: $0) }) {
        let device = Thread {
            var byte: UInt8 = 0
            while read(ptyMaster, &byte, 1) == 1 {
                if byte == 0x0D { _ = write(ptyMaster, "\r\nSwitch>", 9) }
            }
        }
        device.start()
        let reply = (try? SerialConsole.probe(slaveName, speed: 9600)).map(SerialConsole.preview) ?? "chyba"
        close(ptySlave)
        close(ptyMaster)
        check([reply], ["Switch>"], "sériová konzola: odpoveď zariadenia")
    }
    // TFTP proti malému skúšobnému serveru na 127.0.0.1 (scripts/testing/tftp_server.py), ak je python3.
    let tftpScript = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("scripts/testing/tftp_server.py")
    if FileManager.default.fileExists(atPath: tftpScript.path), FileManager.default.isExecutableFile(atPath: "/usr/bin/python3") {
        let tftpDir = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(Platform.pid)-tftp")
        let serverDir = tftpDir.appendingPathComponent("server")
        try? FileManager.default.createDirectory(at: serverDir, withIntermediateDirectories: true)
        let payload = Data((0..<5000).map { UInt8($0 % 253) })
        let source = tftpDir.appendingPathComponent("firmware.bin")
        try? payload.write(to: source)
        let server = Process()
        server.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        server.arguments = [tftpScript.path, serverDir.path]
        let portPipe = Pipe()
        server.standardOutput = portPipe
        try? server.run()
        let portLine = String(decoding: portPipe.fileHandleForReading.availableData, as: UTF8.self)
        var results: [String] = []
        if let port = UInt16(portLine.trimmingCharacters(in: .whitespacesAndNewlines)) {
            do {
                try TFTP.put(source.path, host: "127.0.0.1", port: port, remoteName: "firmware.bin")
                results.append((try? Data(contentsOf: serverDir.appendingPathComponent("firmware.bin"))) == payload ? "odoslané" : "zlé")
                let back = tftpDir.appendingPathComponent("spat.bin")
                try TFTP.get("firmware.bin", host: "127.0.0.1", port: port, to: back.path)
                results.append((try? Data(contentsOf: back)) == payload ? "stiahnuté" : "zlé")
            } catch {
                results.append(error.localizedDescription)
            }
            do {
                try TFTP.get("nie-je.bin", host: "127.0.0.1", port: port, to: tftpDir.appendingPathComponent("x").path)
                results.append("bez chyby")
            } catch {
                results.append(error.localizedDescription.contains(L("súbor sa nenašiel")) ? "chyba" : error.localizedDescription)
            }
        } else {
            results.append("server: \(portLine)")
        }
        server.terminate()
        check(results + [TFTP.localName("../../etc/passwd") ?? "-", TFTP.localName("..") ?? "nič"],
              ["odoslané", "stiahnuté", "chyba", "passwd", "nič"], "TFTP")
        try? FileManager.default.removeItem(at: tftpDir)
    }
    // Skript pre Terminál: priečinok s apostrofom prejde dvojitým obalením v úvodzovkách celý (overí sh).
    let script = AI.agentScript(.claude, folder: "/tmp/a'b")
    let quotedInner = script.components(separatedBy: "-l -c ").last?.trimmingCharacters(in: .newlines) ?? ""
    let unwrap = Process()
    unwrap.executableURL = URL(fileURLWithPath: "/bin/sh")
    unwrap.arguments = ["-c", "printf %s " + quotedInner]
    let unwrapped = Pipe()
    unwrap.standardOutput = unwrapped
    try? unwrap.run()
    unwrap.waitUntilExit()
    let inner = String(decoding: unwrapped.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    check([inner.hasPrefix("cd -- '/tmp/a'\\''b' || exit 1;") ? "ok" : inner, inner.contains("then claude; else printf") ? "ok" : inner],
          ["ok", "ok"], "AI: agent v Termináli")
    // Spustené z relácie Claude Code (test.sh): premenné relácie appka hneď na začiatku zahodila.
    check([getenv("CLAUDECODE") == nil ? "preč" : "ostalo", getenv("CLAUDE_CODE_CHILD_SESSION") == nil ? "preč" : "ostalo"], ["preč", "preč"],
          "AI: agent nezdedí premenné relácie Claude Code")
    check([ArchiveReader.unescapeTar("a\\\\b.txt"), ArchiveReader.unescapeTar("tab\\tx"), ArchiveReader.unescapeTar("o\\303\\241"),
           ArchiveReader.unescapeTar("bez zmeny"), ArchiveReader.unescapeTar("koniec\\")],
          ["a\\b.txt", "tab\tx", "oá", "bez zmeny", "koniec\\"], "názvy z výpisu tar")
    check([FavoriteMark.key("⭐️"), FavoriteMark.key("🛠"), FavoriteMark.icon(from: " ☁️x ")], ["2b50", "1f6e0", "☁️"], "kľúč ikony")
    #endif
    print(failed == 0 ? "all passed" : "\(failed) failed")
    exit(failed == 0 ? 0 : 1)
}

// Výpis priečinka na serveri bez rsyncu (skript pre sh), spustený lokálne: --shell-list-selftest
if (modeFlag("--shell-list-selftest") != nil) {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("rsc-shell-\(Platform.pid)").path
    try? fm.createDirectory(atPath: root + "/data/podpriečinok s medzerou", withIntermediateDirectories: true)
    fm.createFile(atPath: root + "/data/súbor č. 1.txt", contents: Data("12345".utf8))
    fm.createFile(atPath: root + "/data/.skrytý", contents: Data())
    fm.createFile(atPath: root + "/data/..dve bodky", contents: Data("x".utf8))
    try? fm.createSymbolicLink(atPath: root + "/data/odkaz", withDestinationPath: "podpriečinok s medzerou")
    // Falošný stat, ktorý vždy zlyhá – overí pomalšiu cestu bez stat -c.
    try? fm.createDirectory(atPath: root + "/nostat", withIntermediateDirectories: true)
    fm.createFile(atPath: root + "/nostat/stat", contents: Data("#!/bin/sh\nexit 1\n".utf8), attributes: [.posixPermissions: 0o755])
    defer { try? fm.removeItem(atPath: root) }
    var failed = 0
    // Skript beží na serveri; tu sa skúša miestnym /bin/sh, ktorý vo Windowse nie je (čítanie z rúry by tam viselo).
    #if !os(Windows)
    for (label, path) in [("stat", ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"),
                          ("bez stat", root + "/nostat:" + (ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"))] {
        let p = Process()
        p.setExact(tool: "/bin/sh", arguments: ["-c", RemoteLister.shellListScript, "sh", root + "/data"])
        p.environment = ["PATH": path]
        let pipe = Pipe()
        p.standardOutput = pipe
        try? p.run()
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        let all = RemoteLister.parseShell(out, showHidden: true, fullPath: { "h:/d/" + $0 })
        let shown = RemoteLister.parseShell(out, showHidden: false, fullPath: { $0 })
        let summary = all.sorted { $0.name < $1.name }
            .map { "\($0.name)|\($0.isDirectory ? "d" : String($0.size ?? -1))" }
        let want = ["..dve bodky|1", ".skrytý|0", "odkaz|d", "podpriečinok s medzerou|d", "súbor č. 1.txt|5"]
        let ok = summary == want && shown.count == 3 && all.allSatisfy { $0.modified != nil }
            && all.first { $0.name == "odkaz" }?.path == "h:/d/odkaz"
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", label, summary)
    }
    #endif
    // Názov s novým riadkom nesmie vyrobiť ďalšiu položku (napr. „../../x“ mimo priečinka).
    let forged = RemoteLister.parseShell("file/3/0/a\nfile/1/0/../../x\nfile/1/0/..\n", showHidden: true, fullPath: { $0 })
    if forged.map(\.name) != ["a"] { failed += 1; print("FAIL podstrčený riadok vo výpise bez rsyncu", forged.map(\.name)) }
    let line = "-rw-r--r--          5 2024/01/01 00:00:00 a\\#012b\n"
    let listed = RemoteLister.parse(RsyncCommand.decodeOutput(Data(line.utf8)), showHidden: true, fullPath: { $0 })
    if listed.map(\.name) != ["a\\#012b"] {
        failed += 1; print("FAIL podstrčený riadok vo výpise rsyncu", listed.map(\.name))
    }
    if RsyncCommand.decodeOutput(Data("\\#303\\#241".utf8)) != "á" { failed += 1; print("FAIL dekódovanie \\#ooo") }
    let missing = ["bash: line 1: rsync: command not found", "sh: rsync: not found", "rsync: connection unexpectedly closed"]
        .map { RemoteLister.isMissingRsync($0) }
    if missing != [true, true, false] { failed += 1; print("FAIL rozpoznanie chýbajúceho rsyncu", missing) }
    #if canImport(AppKit)
    // Okno pri chybe servera: dôvod po ľudsky len pri chybách spojenia a prihlásenia.
    let hints = ["ssh: connect to host 192.168.0.100 port 822: Operation timed out", "ssh: connect to host x port 22: Connection refused",
                 "user@x: Permission denied (publickey,password).", "Host key verification failed.",
                 "opendir failed: Permission denied (13)", "rsync: change_dir \"/x\" failed: No such file or directory (2)"]
        .map { FilePane.connectionHint($0) != nil }
    if hints != [true, true, true, true, false, false] { failed += 1; print("FAIL rozpoznanie chyby spojenia", hints) }
    #endif
    print(failed == 0 ? "all passed" : "\(failed) failed")
    exit(failed == 0 ? 0 : 1)
}

// AI cez API proti skúšobnému serveru (scripts/testing/fake_ai_server.py): --ai-api-selftest <adresa>
#if canImport(AppKit)
if let flag = modeFlag("--ai-api-selftest"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --ai-api-selftest chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--ai-api-selftest"), flag + 1 < CommandLine.arguments.count {
    let base = CommandLine.arguments[flag + 1]
    // Skutočné nastavenia AI sa po teste vrátia (test beží aj na počítači, kde ich niekto používa).
    let keys = ["aiApiBaseURL", "aiApiProvider", "aiApiModel.custom", "aiApiEnabled",
                "aiApiOwnServer", "aiApiOwnBaseURL", "aiApiOwnModel", "aiApiLocalModel"]
    let saved = keys.map { UserDefaults.standard.object(forKey: $0) }
    for key in keys { UserDefaults.standard.removeObject(forKey: key) }
    AIAPI.customBase = base + "/v1"
    AIAPI.provider = .custom
    AIAPI.setModel("a-model", for: .custom)
    var failed = 0
    func expect(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    let file = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-ai-\(Platform.pid).txt")
    try? Data("obsah súboru".utf8).write(to: file)
    // Služba: lokálne AI a vlastný server sú obe `custom`; prepínanie nestratí adresu ani model vlastného servera.
    expect(AIAPI.entry == .own, "AI služba: vlastná adresa = vlastný server (doterajší používatelia bez zmeny)")
    AIAPI.select(.local)
    expect(AIAPI.entry == .local && AIAPI.provider == .custom && AIAPI.customBase == "http://localhost:11434/v1" && AIAPI.model(.custom) == "",
           "AI služba: lokálne AI má predvolenú adresu")
    AIAPI.adoptLocalModel("qwen3")
    AIAPI.adoptLocalModel("gemma4:12b")
    expect(AIAPI.model(.custom) == "qwen3:latest", "AI služba: stiahnutý model sa vyberie len keď žiadny nie je")
    AIAPI.select(.anthropic)
    AIAPI.select(.own)
    expect(AIAPI.entry == .own && AIAPI.customBase == base + "/v1" && AIAPI.model(.custom) == "a-model", "AI služba: vlastná adresa a model sa vrátia")
    AIAPI.select(.local)
    expect(AIAPI.model(.custom) == "qwen3:latest", "AI služba: lokálny model sa vrátil")
    UserDefaults.standard.removeObject(forKey: "aiApiOwnBaseURL")
    AIAPI.select(.own)
    AIAPI.customBase = ""
    expect(AIAPI.entry == .own, "AI služba: vlastný server s predvolenou adresou sa neprepne späť")
    AIAPI.select(.local)
    UserDefaults.standard.removeObject(forKey: "aiApiOwnModel")
    AIAPI.select(.own)
    expect(AIAPI.model(.custom) == "", "AI služba: prázdny model vlastného servera nezdedí lokálny")
    UserDefaults.standard.removeObject(forKey: "aiApiOwnServer")
    AIAPI.customBase = base + "/v1"
    AIAPI.rememberOwnServer()   // otvorenie karty a úprava adresy
    AIAPI.customBase = ""
    expect(AIAPI.entry == .own, "AI služba: doterajší vlastný server ostane vlastným aj po vymazaní adresy")
    UserDefaults.standard.removeObject(forKey: "aiApiOwnServer")
    AIAPI.enabled = false
    AIAPI.setModel("", for: .custom)
    ModelDownloads.select("qwen3")
    expect(AIAPI.model(.custom) == "qwen3:latest" && AIAPI.enabled, "lokálne AI: stiahnutý model sa vyberie a AI sa zapne")
    AIAPI.enabled = false
    ModelDownloads.select("gemma4:12b", installed: ["qwen3:latest", "gemma4:12b"])
    expect(AIAPI.model(.custom) == "qwen3:latest" && !AIAPI.enabled, "lokálne AI: nainštalovaný vybraný model sa neprepíše")
    ModelDownloads.select("gemma4:12b", installed: ["gemma4:12b"])
    expect(AIAPI.model(.custom) == "gemma4:12b" && AIAPI.enabled, "lokálne AI: vybraný, ale nenainštalovaný model nahradí stiahnutý")
    UserDefaults.standard.set("gemma4:12b", forKey: "aiApiLocalModel")
    AIAPI.forgetLocalModel("gemma4:12b")
    expect(AIAPI.model(.custom) == "" && UserDefaults.standard.string(forKey: "aiApiLocalModel") == nil, "lokálne AI: zmazaný model sa prestane vyberať")
    AIAPI.setModel("qwen3", for: .custom)
    AIAPI.forgetLocalModel("qwen3:latest")
    expect(AIAPI.model(.custom) == "", "lokálne AI: zmazanie porovnáva aj značku :latest")
    AIAPI.setModel("", for: .custom)
    ModelDownloads.select(ModelDownloads.stripLibrary("Library/Qwen3:8B"))
    ModelDownloads.select("Qwen3:8B", installed: ["qwen3:8b"])
    expect(AIAPI.model(.custom) == "qwen3:8b" && AIAPI.fullModelName("library/qwen3") == "qwen3:latest",
           "lokálne AI: bez library/, bez ohľadu na veľkosť písmen, so zápisom zo zoznamu")
    AIAPI.forgetLocalModel("library/QWEN3:8b")
    expect(AIAPI.model(.custom) == "", "lokálne AI: zmazanie nerozlišuje veľkosť písmen")
    AIAPI.customBase = "http://localhost:11434"
    expect(AIAPI.requestBase == "http://127.0.0.1:11434/v1" && AIAPI.destination == "local|http://127.0.0.1:11434/v1",
           "lokálne AI: požiadavky idú na pevnú adresu aj pri uloženej adrese bez /v1")
    AIAPI.customBase = base + "/v1"
    expect(AIAPI.destination == "own|" + base + "/v1", "potvrdenie odoslania je viazané na voľbu a adresu")
    AIAPI.setModel("a-model", for: .custom)
    let longName = "hf.co/" + String(repeating: "a", count: 130) + "/m:latest"
    let parsedStatus = TranslateStatus.from(["installed": [longName, "zlé\u{202E}:1", String(repeating: "x", count: 201)]])
    expect(parsedStatus.installed == [longName], "lokálne AI: dlhé meno sa neskráti, upravené čistením sa vynechá")
    AIAPI.customBase = base + "/v1"
    AIAPI.setModel("a-model", for: .custom)
    func wait(_ body: (@escaping () -> Void) -> Void) {
        var done = false
        body { done = true }
        while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }
    wait { finish in
        AIAPI.listModels(provider: .custom) { result in
            expect((try? result.get()) == ["a-model", "b-model"], "zoznam modelov \(result)")
            finish()
        }
    }
    wait { finish in
        AIAPI.send(system: "S", prompt: "Zhrň", attachments: AIAPI.attachments([file.path], provider: .custom)) { result in
            expect((try? result.get()) == "Odpoveď zo servera", "odpoveď \(result)")
            finish()
        }
    }
    // Vyplnenie formulára z vety: odpoveď, ktorá nie je JSON, je zrozumiteľná chyba.
    wait { finish in
        AIAPI.fill(system: "S", prompt: "x", schema: AIAPI.excludeSchema) { result in
            if case .failure(let error) = result { expect(error.localizedDescription.contains("JSON") || !error.localizedDescription.isEmpty, "AI vyplnenie: odpoveď bez JSON = chyba") }
            else { expect(false, "AI vyplnenie: odpoveď bez JSON = chyba") }
            finish()
        }
    }
    // Hľadanie slovami: masky, veľkosť, dátumy; nezmysly sa zahodia.
    do {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        for (changes, expected) in [(false, "a-model"), (true, "")] {
            AIAPI.customBase = base + "/v1"
            AIAPI.setModel("", for: .custom)
            let pane = AIAPISettingsPane()
            all(pane.view).compactMap { $0 as? NSButton }.first { $0.title == L("Načítať zoznam") }?.performClick(nil)
            if changes { AIAPI.customBase = base + "/other" }
            RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            expect(AIAPI.model(.custom) == expected, "Načítať zoznam: výsledok sa použije len pre voľbu, pre ktorú sa pýtalo (\(changes))")
        }
        AIAPI.customBase = base + "/v1"
        AIAPI.setModel("a-model", for: .custom)
    }
    let criteria = AIAPI.SearchCriteria(["masks": ["*.jpg", "a/b", ""], "text": "", "min_mb": 5, "max_mb": 0,
                                          "after": "2024-06-01", "before": "2024-08-31"])
    let june = AIAPI.SearchCriteria.day("2024-06-15", endOfDay: false)
    expect(criteria.masks == ["*.jpg"] && criteria.minBytes == 5 * 1024 * 1024 && criteria.maxBytes == 0
           && criteria.accepts(size: 6_000_000, modified: june) && !criteria.accepts(size: 1000, modified: june)
           && !criteria.accepts(size: 6_000_000, modified: AIAPI.SearchCriteria.day("2024-09-01", endOfDay: false))
           && criteria.accepts(size: 6_000_000, modified: AIAPI.SearchCriteria.day("2024-08-31", endOfDay: false)?.addingTimeInterval(80000)),
           "AI hľadanie: masky, veľkosť a dátumy")
    expect(AIAPI.SearchCriteria(["masks": [], "min_mb": -1, "after": "včera"]).masks == ["*"]
           && !AIAPI.SearchCriteria(["masks": [], "min_mb": -1, "after": "včera"]).isFiltered, "AI hľadanie: neplatné hodnoty sa zahodia")
    let matcher = SearchController.matcher("*.jpg *.png")
    expect(matcher("Leto.JPG") && matcher("a.png") && !matcher("a.pdf"), "hľadanie: viac masiek oddelených medzerou")
    // Výnimky slovami: len bezpečné masky (žiadne pravidlá rsyncu, čiarky ani absolútne cesty).
    expect(AIAPI.excludePatterns(["patterns": ["node_modules/", "*.tmp", "+ keep", "- x", "/etc", "a,b", "*.tmp", "x\ny"]])
           == ["node_modules/", "*.tmp"], "AI výnimky: len bezpečné masky")
    // Roztriedenie: bezpečné podpriečinky, najviac 2 úrovne, nie meno existujúceho súboru.
    expect(AIAPI.tidyFolder("Faktúry/2024") == "Faktúry/2024" && AIAPI.tidyFolder("../x") == nil && AIAPI.tidyFolder("/etc") == "etc"
           && AIAPI.tidyFolder("a/b/c") == nil && AIAPI.tidyFolder(".skryté") == nil && AIAPI.tidyFolder("a\\b") == "a/b"
           && AIAPI.tidyFolder("") == nil, "AI roztriedenie: bezpečné názvy priečinkov")
    let tidy = AIAPI.tidyResults(["moves": [["index": 0, "folder": "Fotky"], ["index": 1, "folder": "../preč"],
                                            ["index": 2, "folder": "faktura.pdf"], ["index": 9, "folder": "X"]]],
                                 names: ["a.jpg", "b.txt", "faktura.pdf"])
    expect(tidy == [0: "Fotky"], "AI roztriedenie: neplatné návrhy sa zahodia \(tidy)")
    expect(AIAPI.tidyFolder("Faktúry\u{202E}fdp") == "Faktúryfdp" && AIAPI.renameResults(#"{"names":[{"index":0,"name":"invoice\u202Ecod"}]}"#, names: ["a.exe"]) == [0: "invoicecod.exe"],
           "AI názvy: bez znakov, ktoré otočia smer textu")
    expect(AIAPI.visibleOnly("a\u{00AD}b\u{2800}c\u{061C}d\u{3164}e\u{E0041}f\u{200C}g\u{200D}h") == "abcdef\u{200C}g\u{200D}h",
           "AI názvy: mäkký spojovník, Braille, tagy a výplne preč, spojovače ostanú")
    expect(AIAPI.renameResults(#"{"names":[{"index":0,"name":"a   b\t\u3000 c"}]}"#, names: ["x.txt"]) == [0: "a b c.txt"],
           "AI názvy: série medzier sa zlúčia")
    let scripts = ["می\u{200C}خواهم", "👨\u{200D}👩\u{200D}👧", "日本語/写真", "한국어", "中文文件", "مرحبا", "שלום"]
    expect(scripts.allSatisfy { AIAPI.tidyFolder($0) == $0 },
           "AI názvy: perzština so spojovačom, emoji, japončina, kórejčina, čínština, arabčina, hebrejčina ostanú")
    AIAPI.customBase = base + "/redir"
    wait { finish in
        AIAPI.listModels(provider: .custom) { result in
            if case .failure(let error) = result { expect(error.localizedDescription.hasPrefix("HTTP 302"), "presmerovanie sa nenasleduje: \(error.localizedDescription)") }
            else { expect(false, "presmerovanie sa nenasleduje") }
            finish()
        }
    }
    // Proxy zo systému: http a tento počítač idú priamo. Falošné proxy je ten istý skúšobný server – na žiadosť
    // o cudzí (neexistujúci) počítač odpovie zoznamom modelov, takže je vidno, či ňou žiadosť išla.
    if let server = URL(string: base), let host = server.host, let port = server.port {
        let proxy: [AnyHashable: Any] = ["HTTPEnable": 1, "HTTPProxy": host, "HTTPPort": port]
        let remote = URLRequest(url: URL(string: "http://rsc-proxy.invalid/v1/models")!, timeoutInterval: 10)
        func status(_ what: String, _ expected: Int?, _ work: (@escaping (URLResponse?) -> Void) -> Void) {
            wait { finish in
                work { response in
                    let code = (response as? HTTPURLResponse)?.statusCode
                    expect(code == expected, "\(what): \(code.map(String.init) ?? "bez odpovede")")
                    finish()
                }
            }
        }
        status("skúšobné proxy naozaj preberá žiadosti", 200) { done in
            let configuration = URLSessionConfiguration.ephemeral
            configuration.connectionProxyDictionary = proxy
            URLSession(configuration: configuration).dataTask(with: remote) { _, response, _ in
                DispatchQueue.main.async { done(response) }
            }.resume()
        }
        AIAPI.testProxy = proxy
        status("http nejde cez proxy", nil) { done in
            _ = AIAPI.fetch(remote) { _, response, _ in DispatchQueue.main.async { done(response) } }
        }
        AIAPI.testProxy = nil
        expect(["http://192.168.1.2/v1", "https://localhost/v1", "https://127.0.0.1:8/v1", "https://[::1]/v1"].allSatisfy { AIAPI.direct(URL(string: $0)) }
               && !AIAPI.direct(URL(string: "https://api.anthropic.com/v1/messages")), "priamo len http a tento počítač")
    }
    AIAPI.customBase = "http://example.com/v1"
    wait { finish in
        AIAPI.send(system: "S", prompt: "x", attachments: []) { result in
            if case .failure = result { expect(true, "http mimo miestnej siete odmietnuté") } else { expect(false, "http mimo miestnej siete odmietnuté") }
            finish()
        }
    }
    // Predvolená Ollama, ktorá nebeží: falošné jadro (namiesto `rscc translate-serve`) ju „spustí“ na skúšobnom porte, nie na 11434.
    if let python = TerminalCommand.python() {
        let port = 20000 + Int(Platform.pid) % 20000
        let core = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-ai-core-\(Platform.pid).py")
        let log = core.path + ".log"
        try? """
        import os, sys, json, threading, http.server
        class H(http.server.BaseHTTPRequestHandler):
            def log_message(self, *a): pass
            def reply(self, value, status=200):
                data = json.dumps(value).encode()
                self.send_response(status); self.send_header("Content-Length", str(len(data))); self.end_headers(); self.wfile.write(data)
            def full(self):
                return os.path.exists(sys.argv[1] + ".models")
            def do_GET(self):
                if not self.full():
                    return self.reply({"object": "list", "data": None})
                self.reply({"models": [{"name": "good:latest", "size": 5000000000}, {"name": "big:120b-cloud", "size": 5000000000},
                    {"name": "far:latest", "size": 5000000000, "remote_host": "https://example.invalid"},
                    {"name": "stub:latest", "size": 300}, {"name": "sneaky:latest", "size": 5000000000}]})
            def do_POST(self):
                body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
                if self.path == "/api/show":
                    if body["model"] == "nope":
                        return self.reply({"error": "not found"}, 404)
                    return self.reply({"remote_model": "x"} if body["model"] == "sneaky" else {"details": {}})
                open(sys.argv[1], "a").write("CHAT %s %s %s\\n" % (body["model"], self.headers.get("Authorization"), self.path))
                self.reply({"choices": [{"message": {"content": "lokalna odpoved"}, "finish_reason": "stop"}]})
        def out(o):
            sys.stdout.write(json.dumps(o) + "\\n"); sys.stdout.flush()
        server = None
        for line in sys.stdin:
            open(sys.argv[1], "a").write(line)
            cmd = json.loads(line).get("cmd")
            if cmd == "ollama_acquire":
                if server is None:
                    out({"event": "ollama", "state": "starting"})
                    server = http.server.ThreadingHTTPServer(("127.0.0.1", int(sys.argv[2])), H)
                    threading.Thread(target=server.serve_forever, daemon=True).start()
                out({"event": "ollama", "state": "started_by_us"})
            elif cmd == "quit":
                break
        """.write(to: core, atomically: true, encoding: .utf8)
        let previous = TranslateConnection.testCommand, installed = AIAPI.ollamaInstalled, auto = Translate.autoOllama
        TranslateConnection.testCommand = (python, ["-I", core.path, log, String(port)])
        AIAPI.ollamaPort = port
        func commands() -> String { (try? String(contentsOfFile: log, encoding: .utf8)) ?? "" }
        var states: [Bool] = []
        func models(_ base: String, _ what: String, _ ok: @escaping (Result<[String], Error>) -> Bool) {
            AIAPI.customBase = base
            wait { finish in
                AIAPI.listModels(provider: .custom, starting: { states.append($0) }) { result in
                    expect(ok(result), "\(what): \(result)")
                    finish()
                }
            }
        }
        func failed(_ result: Result<[String], Error>, _ part: String) -> Bool {
            if case .failure(let error) = result { return error.localizedDescription.contains(part) }
            return false
        }
        let local = "http://localhost:\(port)/v1"
        Translate.autoOllama = true
        UserDefaults.standard.removeObject(forKey: "aiApiOwnServer")   // lokálne AI
        AIAPI.ollamaInstalled = { false }
        models(local, "Ollama nie je nainštalovaná: správa s odkazom", { failed($0, OllamaInstall.page) })
        AIAPI.ollamaInstalled = { true }
        Translate.autoOllama = false
        models(local, "automatické spúšťanie vypnuté: nič sa nespustí", { failed($0, "Ollama") })
        Translate.autoOllama = true
        models("http://127.0.0.1:1/v1", "iný miestny server: správa, čo urobiť", { failed($0, "127.0.0.1:1") })
        expect(commands().isEmpty && states.isEmpty, "v týchto prípadoch sa nič nespúšťa")
        models(local, "Ollama nebeží: spustí sa a zoznam (prázdny) sa načíta", { (try? $0.get()) == [] })
        expect(states == [true, false] && commands().contains("ollama_acquire"), "stav „Spúšťam Ollamu“ a jadro dostalo ollama_acquire \(states)")
        let until = Date().addingTimeInterval(5)
        while !commands().contains("ollama_release"), Date() < until { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        expect(commands().contains("ollama_release") && !OllamaKeeper.shared.isHeld, "po odpovedi sa Ollama uvoľní")
        expect(AIAPI.emptyModelsText(.custom).contains("ollama pull"), "prázdny zoznam: ako stiahnuť model")
        // Lokálne AI nikdy nepošle nič modelu, ktorý beží mimo počítača, ani takému, ktorý sa nedá overiť.
        FileManager.default.createFile(atPath: log + ".models", contents: Data())
        models(local, "lokálne AI: v zozname len modely na tomto počítači", { (try? $0.get()) == ["good:latest", "sneaky:latest"] })
        func ask(_ model: String, _ ok: @escaping (Result<String, Error>) -> Bool) {
            wait { finish in
                AIAPI.send(system: "S", prompt: "x", attachments: [], provider: .custom, model: model) { result in
                    expect(ok(result), "lokálne AI, odoslanie modelu \(model): \(result)")
                    finish()
                }
            }
        }
        for model in ["big:120b-cloud", "far", "stub:latest", "sneaky", "nope"] {
            ask(model) { if case .failure(let error) = $0 { return error.localizedDescription.contains(model) }; return false }
        }
        expect(!commands().contains("CHAT "), "lokálne AI: odmietnutému modelu sa nič neodoslalo")
        AIAPI.customBase = "http://localhost:\(port)"   // uložená adresa bez /v1
        ask("good") { (try? $0.get()) == "lokalna odpoved" }
        expect(commands().contains("CHAT good None /v1/chat/completions") && AIAPI.key(.custom) == nil, "lokálne AI: odoslanie bez kľúča na /v1")
        try? FileManager.default.removeItem(atPath: log + ".models")
        OllamaKeeper.shared.shutdownForQuit()
        TranslateConnection.testCommand = previous
        AIAPI.ollamaInstalled = installed
        AIAPI.ollamaPort = 11434
        Translate.autoOllama = auto
        try? FileManager.default.removeItem(at: core)
        try? FileManager.default.removeItem(atPath: log)
    }
    try? FileManager.default.removeItem(at: file)
    for (key, value) in zip(keys, saved) {
        if let value { UserDefaults.standard.set(value, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
    }
    print(failed == 0 ? "all passed" : "\(failed) failed")
    exit(failed == 0 ? 0 : 1)
}
#endif

// Porovnanie čísel verzií pre kontrolu aktualizácií: --update-selftest
if (modeFlag("--update-selftest") != nil) {
    // (kandidát, aktuálna, je novší)
    let cases: [(String, String, Bool)] = [
        ("2.5", "2.4", true), ("v2.5", "2.4", true), ("2.4", "2.4", false), ("2.4.0", "2.4", false),
        ("2.4.1", "2.4", true), ("2.10", "2.9", true), ("2.9", "2.10", false), ("3.0", "2.99.9", true),
        ("2.5-beta", "2.5", false), ("", "2.4", false), ("abc", "2.4", false),
    ]
    var failed = 0
    for (candidate, current, newer) in cases {
        let got = UpdateCheck.isNewer(candidate, than: current)
        if got != newer { failed += 1 }
        print(got == newer ? "ok  " : "FAIL", "\(candidate) > \(current) = \(got)")
    }
    print(failed == 0 ? "all passed" : "\(failed) failed")
    exit(failed == 0 ? 0 : 1)
}

// Verzie pomocných nástrojov, minimá, správca balíkov z cesty, príkaz aktualizácie (nič sa nespúšťa): --toolupdates-selftest
#if canImport(AppKit)
if (modeFlag("--toolupdates-selftest") != nil) {
    exit(ToolUpdates.selfTest() ? 0 : 1)
}
if (modeFlag("--toolpaths-selftest") != nil) {
    exit(ToolPaths.selfTest() ? 0 : 1)
}
#endif

// Skutočná otázka na GitHub, vypíše posledné vydanie: --update-check
if (modeFlag("--update-check") != nil) {
    UpdateCheck.fetchLatest { version in
        guard let version else { print("chyba"); exit(1) }
        print("latest=\(version) current=\(UpdateCheck.currentVersion) newer=\(UpdateCheck.isNewer(version, than: UpdateCheck.currentVersion))")
        exit(0)
    }
    RunLoop.main.run()
}

// Výpis priečinka vnútri archívu: --archive-list </cesta/archív.zip[/vnútri]>
if let flag = modeFlag("--archive-list"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --archive-list chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--archive-list"), flag + 1 < CommandLine.arguments.count {
    guard let location = Archives.split(CommandLine.arguments[flag + 1]) else { print("chyba: nie je archív"); exit(1) }
    let (tree, failure) = ArchiveReader.read(location.archive)
    guard let tree, let items = tree.folders[location.inner] else { print("chyba: \(failure ?? "priečinok v archíve nie je")"); exit(1) }
    for item in items.sorted(by: { $0.name < $1.name }) {
        print(item.isDirectory ? "d" : "-", item.size ?? -1, item.modified == nil ? "?" : "date", item.name)
    }
    exit(0)
}

// Rozbalenie položiek z archívu do dočasného priečinka, vypíše cesty: --archive-extract </cesta/archív.zip/položka>...
if let flag = modeFlag("--archive-extract"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --archive-extract chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--archive-extract"), flag + 1 < CommandLine.arguments.count {
    ArchiveReader.extract(Array(CommandLine.arguments[(flag + 1)...])) { paths, failure in
        guard let paths else { print("chyba: \(failure ?? "")"); exit(1) }
        paths.forEach { print($0) }
        exit(0)
    }
    RunLoop.main.run()
}

#if canImport(AppKit)
#if canImport(AppKit)
func imageSelfTest() -> Bool {
    var rotationOK = true
    rotationDataSelftest { ok, what in if !ok { rotationOK = false }; print(ok ? "ok  " : "FAIL", what) }
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-image-\(UUID().uuidString)").path
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: folder) }
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    // Obrázok 40 × 20 px, aby bolo vidno otočenie.
    let source = (folder as NSString).appendingPathComponent("fotka č. 1.png")
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: source))
    check(QuickActions.isImage(source) && !QuickActions.isImage(folder + "/a.txt"), "rozpoznanie obrázka")
    do {
        // ZIP: jedna položka → „meno.zip“, viac → „Archív.zip“, mená s diakritikou, priečinok aj s obsahom.
        let sub = (folder as NSString).appendingPathComponent("Fotky á")
        try FileManager.default.createDirectory(atPath: sub, withIntermediateDirectories: true)
        try "ahoj".write(toFile: sub + "/žltý.txt", atomically: true, encoding: .utf8)
        let at = (folder as NSString).appendingPathComponent("@zoznam.txt")
        try "x".write(toFile: at, atomically: true, encoding: .utf8)
        let atZip = try QuickActions.pack([at])
        let atNames = String(decoding: ArchiveReader.run("/usr/bin/tar", ["-tf", atZip]).output, as: UTF8.self)
        check(atNames.trimmingCharacters(in: .whitespacesAndNewlines) == "@zoznam.txt", "ZIP: meno so zavináčom je obyčajný súbor")
        try FileManager.default.removeItem(atPath: atZip)
        try FileManager.default.removeItem(atPath: at)
        // Podstrčený mŕtvy odkaz s menom archívu: archív dostane iné meno a cieľ odkazu nevznikne.
        let victim = (folder as NSString).appendingPathComponent("obeť.txt")
        try FileManager.default.createSymbolicLink(atPath: (folder as NSString).appendingPathComponent("Fotky á.zip"),
                                                   withDestinationPath: victim)
        let dodged = try QuickActions.pack([sub])
        check((dodged as NSString).lastPathComponent == "Fotky á 2.zip" && !FileManager.default.fileExists(atPath: victim),
              "ZIP: podstrčený odkaz sa neprepíše")
        try FileManager.default.removeItem(atPath: dodged)
        try FileManager.default.removeItem(atPath: (folder as NSString).appendingPathComponent("Fotky á.zip"))
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: folder))?.filter { $0.hasPrefix(".rsc-pack-") } ?? []
        check(leftovers.isEmpty, "ZIP: nezostal pracovný priečinok")
        let one = try QuickActions.pack([sub])
        check((one as NSString).lastPathComponent == "Fotky á.zip", "ZIP z priečinka: meno")
        let listing = ArchiveReader.run("/usr/bin/tar", ["-tf", one]).output
        let names = String(decoding: listing, as: UTF8.self).split(separator: "\n").map(String.init)
        check(names.contains("Fotky á/žltý.txt") && !names.contains { $0.contains("._") }, "ZIP z priečinka: obsah bez ._ súborov")
        let two = try QuickActions.pack([sub, source])
        check((two as NSString).lastPathComponent == L("Archív") + ".zip", "ZIP z viacerých položiek")
        for format in [QuickActions.PackFormat.sevenZip, .tarGz] {
            let made = try QuickActions.pack([sub, source], as: format)
            let verbose = String(decoding: ArchiveReader.run("/usr/bin/tar", ["-tvf", made]).output, as: UTF8.self)
            check(!verbose.contains(NSUserName()), "\(format.title): bez mena účtu")
            let inside = String(decoding: ArchiveReader.run("/usr/bin/tar", ["-tf", made]).output, as: UTF8.self)
            check((made as NSString).lastPathComponent == L("Archív") + "." + format.ext
                  && inside.contains("Fotky á/žltý.txt") && inside.contains("fotka č. 1.png"), "\(format.title) z viacerých položiek")
            try FileManager.default.removeItem(atPath: made)
        }
        try FileManager.default.removeItem(atPath: one)
        try FileManager.default.removeItem(atPath: two)
        try FileManager.default.removeItem(atPath: sub)
    } catch {
        check(false, "ZIP: \(error.localizedDescription)")
    }
    do {
        let made = try QuickActions.convert([source], to: .jpeg)
        check(made.map { ($0 as NSString).lastPathComponent } == ["fotka č. 1.jpg"], "PNG → JPEG")
        let again = try QuickActions.convert([source], to: .jpeg)
        check(again.map { ($0 as NSString).lastPathComponent } == ["fotka č. 1 2.jpg"], "voľné meno")
        let heic = try QuickActions.convert(made, to: .heic)
        check(FileManager.default.fileExists(atPath: heic[0]), "JPEG → HEIC")
        let back = try QuickActions.convert(heic, to: .png)
        check(NSImage(contentsOfFile: back[0]) != nil, "HEIC → PNG")
        try QuickActions.rotate([source], .right)
        let size = NSImageRep(contentsOfFile: source).map { ($0.pixelsWide, $0.pixelsHigh) }
        check(size.map { $0 == (20, 40) } ?? false, "otočenie")
        let small = try QuickActions.convert([source], QuickActions.ConvertOptions(format: .jpeg, quality: 50, maxSide: 10))
        check(QuickActions.pixelSize(small[0]).map { $0 == (5, 10) } ?? false, "zmenšenie")
        let big = try QuickActions.convert([source], QuickActions.ConvertOptions(format: .jpeg, quality: 80, maxSide: 3000))
        check(QuickActions.pixelSize(big[0]).map { $0 == (20, 40) } ?? false, "malý obrázok sa nezväčší")
        let single = try QuickActions.convert([source], to: .pdf)
        let pdf = try QuickActions.makePDF([source, made[0], single[0]])
        check(PDFDocument(url: URL(fileURLWithPath: pdf))?.pageCount == 3, "spojenie do PDF")
        // Dokumenty cez LibreOffice: náhradný soffice s tými istými prepínačmi (skutočný tu nemusí byť).
        let fake = folder + "/soffice"
        let script = """
        #!/bin/sh
        printf '%s\\n' "$@" > '\(folder)/args.txt'
        while [ $# -gt 1 ]; do [ "$1" = --outdir ] && out="$2"; shift; done
        case "$1" in *.ppt) echo "Warning: failed to launch javaldx"; echo "Error: source file could not be loaded"; exit 0;; esac
        cp '\(single[0])' "$out/document.pdf"

        """
        try script.write(toFile: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake)
        setenv("RSYNCCOMMANDER_SOFFICE", fake, 1)
        defer { unsetenv("RSYNCCOMMANDER_SOFFICE") }
        let docx = folder + "/zmluva č. 1.docx", ppt = folder + "/pokazená.ppt"
        try Data("PK fake".utf8).write(to: URL(fileURLWithPath: docx))
        try Data("broken".utf8).write(to: URL(fileURLWithPath: ppt))
        check(QuickActions.isOffice(docx) && !QuickActions.isOffice(source), "rozpoznanie dokumentu")
        let fromDoc = try QuickActions.makePDF([docx, pdf])
        let args = (try? String(contentsOfFile: folder + "/args.txt", encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
        check((fromDoc as NSString).lastPathComponent == "zmluva č. 1.pdf" && args.contains("--headless")
              && args.contains { $0.hasPrefix("-env:UserInstallation=file://") } && (args.last ?? "").hasSuffix("/document.docx")
              && PDFDocument(url: URL(fileURLWithPath: fromDoc))?.pageCount == 4, "dokument → PDF cez LibreOffice")
        do {
            _ = try QuickActions.makePDF([ppt])
            check(false, "pokazený dokument má zlyhať")
        } catch {
            let text = error.localizedDescription
            check(text.contains("pokazená.ppt") && text.contains("source file could not be loaded") && !text.contains("javaldx"),
                  "pokazený dokument: zrozumiteľná chyba")
        }
        // Rozpoznať text: obrázok s nakresleným textom a PDF s textom aj bez neho.
        let canvas = NSImage(size: NSSize(width: 900, height: 200))
        canvas.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 900, height: 200).fill()
        ("Faktura 2026 Bratislava" as NSString).draw(at: NSPoint(x: 30, y: 70),
                                                    withAttributes: [.font: NSFont.systemFont(ofSize: 56), .foregroundColor: NSColor.black])
        canvas.unlockFocus()
        let scan = folder + "/sken.png"
        if let tiff = canvas.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            try png.write(to: URL(fileURLWithPath: scan))
        }
        let scanPDF = try QuickActions.convert([scan], to: .pdf)
        let texts = try QuickActions.recognizeText([scan, scanPDF[0]])
        let read = texts.map { (try? String(contentsOfFile: $0, encoding: .utf8)) ?? "" }
        check(texts.map { ($0 as NSString).lastPathComponent } == ["sken.txt", "sken 2.txt"]
              && read.allSatisfy { $0.contains("Faktura 2026") && $0.contains("Bratislava") }, "rozpoznať text v obrázku a PDF \(read)")
        do {
            let blank = folder + "/prazdny.png"
            try QuickActions.convert([source], to: .png).first.map { try FileManager.default.moveItem(atPath: $0, toPath: blank) }
            _ = try QuickActions.recognizeText([blank])
            check(false, "obrázok bez textu má hlásiť chybu")
        } catch {
            check(error.localizedDescription.contains("prazdny.png"), "obrázok bez textu: \(error.localizedDescription)")
        }
    } catch {
        check(false, "chyba: \(error.localizedDescription)")
    }
    return failed == 0 && rotationOK
}

// Rýchle akcie nad PDF (PDFKit, Ghostscript): --pdf-selftest
/// Zabitý či zrušený nástroj rýchlej akcie nikdy nedá zverejnený výsledok: falošné nástroje zapíšu rozpísaný súbor
/// a skončia signálom, vypršia alebo ich zruší používateľ.
func quickKilledSelfTest() -> Bool {
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent("rsc-killed-\(UUID().uuidString)").path
    try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: folder) }
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    func tool(_ name: String, _ body: String) -> String {
        let path = folder + "/" + name
        try? ("#!/bin/sh\n" + body + "\n").write(toFile: path, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        return path
    }
    /// Obsah priečinka bez falošných nástrojov.
    func listing() -> [String] { ((try? fm.contentsOfDirectory(atPath: folder)) ?? []).filter { !$0.hasPrefix("so-") && !$0.hasPrefix("sips-") }.sorted() }
    /// Spustí prácu ako rýchlu akciu; po `cancelAfter` sekundách ju zruší. Vráti chybu (nil = prešla).
    func run(cancelAfter: Double? = nil, _ work: @escaping () throws -> Void) -> Error? {
        let token = QuickToken()
        var failure: Error?
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.global().async {
            do { try QuickWork.with(token) { try work() } } catch { failure = error }
            done.signal()
        }
        if let cancelAfter {
            Thread.sleep(forTimeInterval: cancelAfter)
            token.cancel()
        }
        done.wait()
        return failure
    }
    guard let png = try? { () -> Data in
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 4, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return rep.representation(using: .png, properties: [:])!
    }() else { return false }
    let image = folder + "/foto.png"
    try? png.write(to: URL(fileURLWithPath: image))
    let doc = folder + "/text.docx"
    try? Data("PK fake".utf8).write(to: URL(fileURLWithPath: doc))
    let baseline = listing()   // obrázok a dokument

    // LibreOffice: zrušenie, vypršanie a smrť signálom po zapísaní rozpísaného PDF
    let partialHead = "while [ $# -gt 1 ]; do [ \"$1\" = --outdir ] && out=\"$2\"; shift; done; printf '%%PDF-partial' > \"$out/document.pdf\"; "
    defer { unsetenv("RSYNCCOMMANDER_SOFFICE"); QuickActions.officeTimeout = 300; QuickActions.sipsTool = "/usr/bin/sips" }
    setenv("RSYNCCOMMANDER_SOFFICE", tool("so-hang", partialHead + "exec sleep 30"), 1)
    var error = run(cancelAfter: 0.8) { _ = try QuickActions.makePDF([doc]) }
    check(error is QuickCancelled, "LibreOffice zrušený: akcia sa zruší (\(String(describing: error)))")
    check(listing() == baseline, "LibreOffice zrušený: nevznikol žiadny výsledok ani zvyšok (\(listing()))")
    QuickActions.officeTimeout = 1
    error = run { _ = try QuickActions.makePDF([doc]) }
    check(error != nil && !(error is QuickCancelled) && error!.localizedDescription.contains("5 minút"), "LibreOffice po časovom limite: chyba (\(String(describing: error)))")
    check(listing() == baseline, "LibreOffice po časovom limite: žiadny rozpísaný výsledok (\(listing()))")
    QuickActions.officeTimeout = 300
    setenv("RSYNCCOMMANDER_SOFFICE", tool("so-kill", partialHead + "kill -9 $$"), 1)
    error = run { _ = try QuickActions.makePDF([doc]) }
    check(error != nil, "LibreOffice zabitý signálom: chyba")
    check(listing() == baseline, "LibreOffice zabitý signálom: rozpísané PDF sa nezverejnilo (\(listing()))")
    // návratový kód a úplnosť PDF: kód 81 (reštart pri novom profile) s celým PDF platí, iná chyba ani skrátené PDF nie
    let sample = (NSTemporaryDirectory() as NSString).appendingPathComponent("rsc-sample-" + UUID().uuidString + ".pdf")
    defer { unlink(sample) }
    if let made = try? QuickActions.makePDF([image]) { try? fm.moveItem(atPath: made, toPath: sample) }
    check(QuickActions.isCompletePDF(sample) && !QuickActions.isCompletePDF(image), "úplnosť PDF: celé PDF áno, iný súbor nie")
    let whole = "while [ $# -gt 1 ]; do [ \"$1\" = --outdir ] && out=\"$2\"; shift; done; cp '\(sample)' \"$out/document.pdf\"; "
    for (code, body, accepted) in [(0, whole, true), (81, whole, true), (1, whole, false), (0, partialHead, false), (81, partialHead, false)] {
        setenv("RSYNCCOMMANDER_SOFFICE", tool("so-code", body + "exit \(code)"), 1)
        var output = ""
        error = run { output = try QuickActions.makePDF([doc]) }
        check((error == nil) == accepted, "LibreOffice skončil kódom \(code), \(body == whole ? "celé" : "skrátené") PDF: \(accepted ? "prijaté" : "odmietnuté") (\(String(describing: error)))")
        if !output.isEmpty { unlink(output) }
        check(listing() == baseline, "LibreOffice kód \(code): nezostal zvyšok (\(listing()))")
    }

    // sips: konverzia do súkromného priečinka; zabitý či zrušený sips nenechá cieľ
    let sipsPartial = "for a; do last=$a; prev=$cur; cur=$a; [ \"$prev\" = --out ] && out=$a; done; printf 'cast' > \"$out\"; "
    QuickActions.sipsTool = tool("sips-hang", sipsPartial + "exec sleep 30")
    error = run(cancelAfter: 0.8) { _ = try QuickActions.convert([image], to: .jpeg) }
    check(error is QuickCancelled, "konverzia zrušená: akcia sa zruší (\(String(describing: error)))")
    check(listing() == baseline, "konverzia zrušená: žiadny rozpísaný cieľ (\(listing()))")
    QuickActions.sipsTool = tool("sips-kill", sipsPartial + "kill -9 $$")
    error = run { _ = try QuickActions.convert([image], to: .jpeg) }
    check(error != nil && !(error is QuickCancelled), "konverzia: sips zabitý signálom je chyba")
    check(listing() == baseline, "konverzia: po zabitom sipse nezostal rozpísaný cieľ (\(listing()))")
    QuickActions.sipsTool = tool("sips-copy", sipsPartial + "cp \"$last\" \"$out\"; exit 0")
    var made: [String] = []
    error = run { made = try QuickActions.convert([image], to: .jpeg) }
    check(error == nil && made.map { ($0 as NSString).lastPathComponent } == ["foto.jpg"] && fm.fileExists(atPath: folder + "/foto.jpg"), "konverzia: hotový výsledok sa uloží pod voľné meno (\(String(describing: error)))")
    try? fm.removeItem(atPath: folder + "/foto.jpg")

    // otočenie: zabitý sips poškodí len kópiu, originál ostane celý
    let before = fm.contents(atPath: image)
    try? fm.setAttributes([.posixPermissions: 0o640], ofItemAtPath: image)
    QuickActions.sipsTool = tool("sips-trunc", "for a; do last=$a; done; : > \"$last\"; kill -9 $$")
    error = run { try QuickActions.rotate([image], .right) }
    check(error != nil && fm.contents(atPath: image) == before, "otočenie: zabitý sips nepoškodil originál (\(String(describing: error)))")
    QuickActions.sipsTool = tool("sips-hang2", "for a; do last=$a; done; : > \"$last\"; exec sleep 30")
    error = run(cancelAfter: 0.8) { try QuickActions.rotate([image], .left) }
    check(error is QuickCancelled && fm.contents(atPath: image) == before, "otočenie zrušené: originál ostal celý")
    QuickActions.sipsTool = tool("sips-rot", "for a; do last=$a; done; printf 'rotated' >> \"$last\"; exit 0")
    error = run { try QuickActions.rotate([image], .right) }
    var mode = stat(); _ = stat(image, &mode)
    check(error == nil && fm.contents(atPath: image) == (before ?? Data()) + Data("rotated".utf8) && mode.st_mode & 0o777 == 0o640,
          "otočenie: hotová kópia nahradí originál a drží práva (\(String(describing: error)))")
    // súbor len na čítanie a súbor zamknutý vo Finderi sa nesmie vymeniť
    let rotated = fm.contents(atPath: image)
    chmod(image, 0o440)
    error = run { try QuickActions.rotate([image], .right) }
    check(error != nil && fm.contents(atPath: image) == rotated, "otočenie: súbor len na čítanie ostal nezmenený")
    chmod(image, 0o640)
    chflags(image, UInt32(UF_IMMUTABLE))
    error = run { try QuickActions.rotate([image], .right) }
    chflags(image, 0)
    check(error != nil && fm.contents(atPath: image) == rotated, "otočenie: zamknutý súbor ostal nezmenený")
    // súbor s pevným odkazom: otočí sa kópia; druhé meno ostane s pôvodným obsahom (skutočný sips by ho tiež neprepísal)
    let twin = (NSTemporaryDirectory() as NSString).appendingPathComponent("rsc-twin-" + UUID().uuidString)
    if link(image, twin) == 0 {
        error = run { try QuickActions.rotate([image], .right) }
        check(error == nil && fm.contents(atPath: twin) == rotated && fm.contents(atPath: image) == (rotated ?? Data()) + Data("rotated".utf8),
              "otočenie: súbor s pevným odkazom sa otočí, druhé meno ostane, ako bolo")
        unlink(twin)
    }
    let left = listing().filter { $0.hasPrefix(".rsc-") }
    check(left.isEmpty, "po všetkých behoch nezostal pracovný priečinok (\(left))")

    // Úloha v Prenosoch (aj z návrhu AI): zrušenie zabije nástroj, úloha je zrušená a text je pre rýchlu akciu
    QuickActions.sipsTool = tool("sips-hang3", sipsPartial + "exec sleep 30")
    var finished: (cancelled: Bool, failed: Bool)?
    let task = QuickRunner.start(title: "test", folder: folder, work: { try QuickActions.convert([image], to: .png) }) { result, cancelled in
        if case .failure = result { finished = (cancelled, true) } else { finished = (cancelled, false) }
    }
    let t0 = Date()
    while Date().timeIntervalSince(t0) < 0.8 { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    task.cancel()
    while finished == nil && Date().timeIntervalSince(t0) < 10 { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    check(finished?.cancelled == true && task.statusText == L("Zrušené – rozpracovaný výsledok sa nezverejnil")
          && task.statusText != L("Zrušené – nedokončený súbor sa zmazal"), "úloha rýchlej akcie: zrušenie a vlastný text (\(String(describing: finished)), \(task.statusText))")
    check(listing().filter { $0.hasSuffix(".png") && $0 != "foto.png" }.isEmpty, "úloha rýchlej akcie: po zrušení nič nevzniklo")
    ShredTasks.remove(task)
    return failed == 0
}

func pdfToolsSelfTest() -> Bool {
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent("rsc-pdftools-\(UUID().uuidString)").path
    try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: folder) }
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    func fails(_ what: String, containing part: String = "", _ work: () throws -> Any) {
        do { _ = try work(); check(false, what + " má zlyhať") } catch { check(part.isEmpty || error.localizedDescription.contains(part), what + ": \(error.localizedDescription)") }
    }
    func names() -> [String] { ((try? fm.contentsOfDirectory(atPath: folder)) ?? []).sorted() }
    func widths(_ path: String) -> [Int] {
        guard let d = PDFDocument(url: URL(fileURLWithPath: path)) else { return [] }
        return (0..<d.pageCount).compactMap { d.page(at: $0).map { Int($0.bounds(for: .mediaBox).width.rounded()) } }
    }
    // Päť strán; šírka strany 101…105 ju prezradí.
    let source = folder + "/zmluva.pdf"
    let original = PDFDocument()
    for i in 0..<5 {
        let image = NSImage(size: NSSize(width: 101 + i, height: 50))
        image.lockFocus(); NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 101 + i, height: 50).fill(); image.unlockFocus()
        if let page = PDFPage(image: image) { original.insert(page, at: i) }
    }
    original.write(toFile: source)
    let before = try? Data(contentsOf: URL(fileURLWithPath: source))
    func lastName(_ p: String) -> String { (p as NSString).lastPathComponent }
    let sk = L("strany")

    // Rozsahy strán: prísne.
    check((try? PDFTools.parsePages("1-3,7", count: 9)) == [0, 1, 2, 6], "rozsah 1-3,7")
    check((try? PDFTools.parsePages(" 2 , 4-5,2", count: 5)) == [1, 3, 4], "rozsah s medzerami a opakovaním")
    for bad in ["", "  ", "0", "6", "3-2", "a", "1-", "-3", "1--3", "1,,2", "1-2-3", "1.5", "+1", "99999999999999999999"] {
        fails("zlý rozsah „\(bad)“") { try PDFTools.parsePages(bad, count: 5) }
    }

    // Rozdeliť na strany: priečinok „zmluva – strany“ so súbormi „zmluva 01.pdf“.
    do {
        let made = try PDFTools.split([source])
        let inside = ((try? fm.contentsOfDirectory(atPath: made[0])) ?? []).sorted()
        check(lastName(made[0]) == "zmluva – \(sk)" && inside == (1...5).map { "zmluva 0\($0).pdf" }, "rozdelenie: priečinok a súbory \(inside)")
        check(widths(made[0] + "/zmluva 03.pdf") == [103], "rozdelenie: tretí súbor je tretia strana")
        let again = try PDFTools.split([source])
        check(lastName(again[0]) == "zmluva – \(sk) 2" && fm.fileExists(atPath: made[0] + "/zmluva 01.pdf"), "rozdelenie: existujúci priečinok sa nepoužije")
    } catch { check(false, "rozdelenie: \(error.localizedDescription)") }
    for n in names() where n.hasPrefix("zmluva – ") { try? fm.removeItem(atPath: folder + "/" + n) }

    // Vybrať strany.
    do {
        let made = try PDFTools.extract([source], pages: "1-2, 5")
        check(lastName(made[0]) == "zmluva (\(sk) 1-2,5).pdf" && widths(made[0]) == [101, 102, 105], "vybrať strany: \(widths(made[0]))")
        let again = try PDFTools.extract([source], pages: "1-2,5")
        check(lastName(again[0]) == "zmluva (\(sk) 1-2,5) 2.pdf", "vybrať strany: meno sa neprepíše")
        fails("vybrať strany: strana mimo", containing: "6") { try PDFTools.extract([source], pages: "2,6") }
        fails("vybrať strany: opačný rozsah") { try PDFTools.extract([source], pages: "4-2") }
        check(!names().contains { $0.contains("2,6") && $0.hasSuffix(".pdf") } && names().filter { $0.hasPrefix(".rsc-pack-") }.isEmpty, "vybrať strany: po chybe nič nezostalo")
    } catch { check(false, "vybrať strany: \(error.localizedDescription)") }

    // Otočiť.
    do {
        let all = try PDFTools.rotate([source], degrees: 90, pages: "")
        let doc = PDFDocument(url: URL(fileURLWithPath: all[0]))
        check(lastName(all[0]) == "zmluva (\(L("otočené"))).pdf" && doc?.pageCount == 5
              && (0..<5).allSatisfy { doc?.page(at: $0)?.rotation == 90 }, "otočenie všetkých strán o 90 °")
        let some = try PDFTools.rotate([source], degrees: 270, pages: "2,4")
        let part = PDFDocument(url: URL(fileURLWithPath: some[0]))
        check((0..<5).map { part?.page(at: $0)?.rotation ?? -1 } == [0, 270, 0, 270, 0] && lastName(some[0]).hasSuffix(" 2.pdf"), "otočenie len strán 2 a 4 o 270 °")
        let twice = try PDFTools.rotate(all, degrees: 180, pages: "1")
        check(PDFDocument(url: URL(fileURLWithPath: twice[0]))?.page(at: 0)?.rotation == 270, "otočenie sa pripočíta k pôvodnému")
        fails("otočenie: zlý uhol") { try PDFTools.rotate([source], degrees: 45, pages: "") }
        fails("otočenie: zlé strany") { try PDFTools.rotate([source], degrees: 90, pages: "9") }
    } catch { check(false, "otočenie: \(error.localizedDescription)") }

    // Zamknúť a odomknúť.
    do {
        fails("zamknutie: prázdne heslo") { try PDFTools.lock([source], password: "") }
        for bad in ["a\nb", "a\rb", "a\0b"] {
            fails("zamknutie: heslo s riadkom alebo NUL", containing: "nový riadok") { try PDFTools.lock([source], password: bad) }
            fails("odomknutie: heslo s riadkom alebo NUL", containing: "nový riadok") { try PDFTools.unlock([source], password: bad) }
        }
        let odd = folder + "/zl\nvec --password=x.pdf"
        try fm.copyItem(atPath: source, toPath: odd)
        let oddLocked = try PDFTools.lock([odd], password: "tajne")
        check(PDFDocument(url: URL(fileURLWithPath: oddLocked[0]))?.isLocked == true, "zamknutie: cesta s novým riadkom je obyčajný súbor")
        let locked = try PDFTools.lock([source], password: "tajne heslo")
        let doc = PDFDocument(url: URL(fileURLWithPath: locked[0]))
        check(lastName(locked[0]) == "zmluva (\(L("zamknuté"))).pdf" && doc?.isLocked == true, "zamknutie: súbor chce heslo")
        check(doc?.unlock(withPassword: "zle") == false && doc?.unlock(withPassword: "tajne heslo") == true, "zamknutie: správne heslo otvorí, zlé nie")
        fails("zamknutie: už zamknuté", containing: "zamknut") { try PDFTools.lock(locked, password: "x") }
        fails("rozdelenie zamknutého", containing: "odomknite") { try PDFTools.split(locked) }
        fails("odomknutie: zlé heslo", containing: "heslo") { try PDFTools.unlock(locked, password: "zle") }
        fails("odomknutie: nezamknuté PDF", containing: "nie je zamknuté") { try PDFTools.unlock([source], password: "x") }
        let open = try PDFTools.unlock(locked, password: "tajne heslo")
        let free = PDFDocument(url: URL(fileURLWithPath: open[0]))
        check(lastName(open[0]) == "zmluva (\(L("zamknuté"))) (\(L("odomknuté"))).pdf" && free?.isEncrypted == false && free?.pageCount == 5 && widths(open[0]) == [101, 102, 103, 104, 105],
              "odomknutie: PDF bez hesla s rovnakými stranami")
        // qpdf (AES-256), ak je; heslo s medzerami a „-“ na začiatku; bez qpdf slabší PDFKit.
        if let qpdfTool = PDFTools.qpdf() {
            let odd = " -tajne heslo "
            let strong = try PDFTools.lock([source], password: odd)
            let shown = (try? PDFTools.run(qpdfTool, ["--show-encryption", "--password=" + odd, strong[0]]))?.output ?? ""
            let docStrong = PDFDocument(url: URL(fileURLWithPath: strong[0]))
            check(docStrong?.isLocked == true && docStrong?.unlock(withPassword: odd) == true && (shown.contains("AESv3") || shown.contains("R = 6")),
                  "zamknutie cez qpdf: AES-256, heslo začínajúce pomlčkou a s medzerami")
            check(names().filter { $0.hasPrefix(".rsc-pack-") }.isEmpty, "zamknutie cez qpdf: nezostal pracovný priečinok ani súbor s heslom")
            // Starší qpdf (pred 11.7): heslo začínajúce „-“ sa odmietne.
            let oldQ = folder + "/qpdf-old"
            try "#!/bin/sh\necho 'qpdf version 11.6.0'\n".write(toFile: oldQ, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: oldQ)
            setenv("RSYNCCOMMANDER_QPDF", oldQ, 1)
            fails("zamknutie: heslo s pomlčkou so starým qpdf", containing: "pomlčkou") { try PDFTools.lock([source], password: "-x") }
            check(PDFTools.weakEncryptionNote == nil, "zamknutie: s qpdf dialóg o slabšom šifrovaní mlčí")
            setenv("RSYNCCOMMANDER_QPDF", folder + "/neexistuje", 1)
            check(PDFTools.weakEncryptionNote?.contains("RC4") == true, "zamknutie: bez qpdf dialóg píše o slabšom šifrovaní RC4")
            let weak = try PDFTools.lock([source], password: "-slabe")
            check(PDFDocument(url: URL(fileURLWithPath: weak[0]))?.isLocked == true, "zamknutie bez qpdf: PDFKit stále zamkne")
            unsetenv("RSYNCCOMMANDER_QPDF")
        } else {
            print("      (qpdf tu nie je: zamknutie AES-256 sa preskočilo)")
        }
    } catch { check(false, "zámok: \(error.localizedDescription)") }

    // Práva: výsledok z privátneho originálu nie je otvorenejší.
    do {
        func mode(_ p: String) -> Int { ((try? fm.attributesOfItem(atPath: p)[.posixPermissions]) as? Int) ?? -1 }
        try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: source)
        let ex = try PDFTools.extract([source], pages: "3")
        let ro = try PDFTools.rotate([source], degrees: 90, pages: "1")
        let lk = try PDFTools.lock([source], password: "x")
        let sp = try PDFTools.split([source])
        let inside = ((try? fm.contentsOfDirectory(atPath: sp[0])) ?? []).map { sp[0] + "/" + $0 }
        check((ex + ro + lk + inside).allSatisfy { mode($0) == 0o600 } && !inside.isEmpty && mode(sp[0]) == 0o700, "práva: výsledky z originálu 0600 sú 0600 (priečinok 0700)")
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: source)
        let pub = try PDFTools.extract([source], pages: "4")
        let pubDir = try PDFTools.split([source])
        check(mode(pub[0]) == 0o644 && mode(pubDir[0]) == 0o755, "práva: z originálu 0644 vzniká 0644 (priečinok 0755)")
        check(names().filter { $0.hasPrefix(".rsc-pack-") }.isEmpty, "práva: nezostal pracovný priečinok")
    } catch { check(false, "práva: \(error.localizedDescription)") }

    // Rozdelenie: potvrdenie nad 200 strán, kontrola voľného miesta.
    do {
        check(!PDFTools.needsSplitConfirm(count: 200) && PDFTools.needsSplitConfirm(count: 201) && !PDFTools.needsSplitConfirm(count: 1), "rozdelenie: potvrdenie až nad 200 strán")
        check([PDFTools.splitSpaceState(size: 100, count: 300, free: 199), .refuse].count == 2 && PDFTools.splitSpaceState(size: 100, count: 300, free: 199) == .refuse
              && PDFTools.splitSpaceState(size: 100, count: 300, free: 200) == .warn && PDFTools.splitSpaceState(size: 100, count: 300, free: 30000) == .ok
              && PDFTools.splitSpaceState(size: 100, count: 2, free: 200) == .ok, "rozdelenie: stav miesta (odmietnuť / upozorniť / v poriadku)")
        let fileSize = ((try? fm.attributesOfItem(atPath: source)[.size]) as? NSNumber)?.int64Value ?? 0
        PDFTools.freeSpace = { _ in fileSize * 2 + 1 }
        let tight = PDFTools.splitWarnings([source])
        check(tight.count == 1 && tight[0].contains("~"), "rozdelenie: tesné miesto: upozornenie aj pod 200 stranami \(tight)")
        PDFTools.freeSpace = { _ in 1 << 40 }
        check(PDFTools.splitWarnings([source]).isEmpty, "rozdelenie: dosť miesta a málo strán: bez potvrdenia")
        PDFTools.freeSpace = { _ in 10 }
        defer { PDFTools.freeSpace = { folder in RemoteFree.usableFree(at: folder) } }
        let beforeNames = names()
        fails("rozdelenie: málo miesta na disku", containing: "voľného miesta") { try PDFTools.split([source]) }
        check(names() == beforeNames, "rozdelenie: po odmietnutí nič nezostalo")
    }

    // Zmenšiť: skutočný Ghostscript, ak je; inak náhradný. Výsledok väčší ako originál sa nezapíše.
    let big = folder + "/foto.pdf"
    let photo = NSImage(size: NSSize(width: 1600, height: 1600))
    photo.lockFocus()
    for i in 0..<400 {
        NSColor(calibratedHue: CGFloat(i % 100) / 100, saturation: 0.8, brightness: CGFloat(i % 7) / 7 + 0.2, alpha: 1).setFill()
        NSRect(x: CGFloat((i * 37) % 1500), y: CGFloat((i * 91) % 1500), width: 160, height: 160).fill()
    }
    photo.unlockFocus()
    let doc = PDFDocument()
    if let page = PDFPage(image: photo) { doc.insert(page, at: 0) }
    doc.write(toFile: big)
    if let gs = PDFTools.ghostscript() {
        do {
            let small = try PDFTools.compress([big], quality: .small)
            let a = (try? fm.attributesOfItem(atPath: big)[.size] as? Int) ?? 0, b = (try? fm.attributesOfItem(atPath: small[0])[.size] as? Int) ?? 0
            check(lastName(small[0]) == "foto (\(L("zmenšené"))).pdf" && b > 0 && b < a && PDFDocument(url: URL(fileURLWithPath: small[0]))?.pageCount == 1,
                  "zmenšenie cez \(gs): \(a) → \(b) bajtov")
            let second = try PDFTools.compress([big], quality: .small)
            check(lastName(second[0]).hasSuffix(" 2.pdf"), "zmenšenie: meno sa neprepíše")
            // „%d“ v mene priečinka sa nesmie vziať za formát výstupu gs; práva výsledku ako originál.
            let pct = folder + "/faktúry %d a %s"
            try fm.createDirectory(atPath: pct, withIntermediateDirectories: true)
            try fm.copyItem(atPath: big, toPath: pct + "/foto %d.pdf")
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: pct + "/foto %d.pdf")
            let madePct = try PDFTools.compress([pct + "/foto %d.pdf"], quality: .small)
            let pctMode = ((try? fm.attributesOfItem(atPath: madePct[0])[.posixPermissions]) as? Int) ?? 0
            check((madePct[0] as NSString).deletingLastPathComponent == pct && lastName(madePct[0]) == "foto %d (\(L("zmenšené"))).pdf" && pctMode == 0o600
                  && PDFDocument(url: URL(fileURLWithPath: madePct[0]))?.pageCount == 1, "zmenšenie: „%d“ v mene priečinka funguje so skutočným gs, výsledok 0600")
        } catch { check(false, "zmenšenie: \(error.localizedDescription)") }
    } else {
        print("      (Ghostscript tu nie je: skutočné zmenšenie sa preskočilo)")
    }
    // Náhradný gs: kontrola prepínačov, výsledok väčší než originál, chyba gs, chýbajúci gs.
    let fake = folder + "/gs"
    do {
        try "#!/bin/sh\ncase \"$1\" in --version) echo 10.04.0; exit 0;; esac\nprintf '%s\\n' \"$@\" > '\(folder)/gsargs.txt'\npwd > '\(folder)/gspwd.txt'\nenv > '\(folder)/gsenv.txt'\nfor a; do case \"$a\" in -sOutputFile=*) out=\"${a#-sOutputFile=}\";; esac; done\ncase \"$RSC_FAKE_FAIL\" in 1) echo 'Error: boom' >&2; exit 1;; esac\ndd if=/dev/zero of=\"$out\" bs=1k count=900 2>/dev/null\n"
            .write(toFile: fake, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake)
        setenv("RSYNCCOMMANDER_GS", fake, 1)
        fails("zmenšenie: väčší výsledok sa nezapíše", containing: "nezmenšilo") { try PDFTools.compress([source], quality: .medium) }
        let args = (try? String(contentsOfFile: folder + "/gsargs.txt", encoding: .utf8)) ?? ""
        check(args.contains("-dPDFSETTINGS=/ebook") && args.contains("-dSAFER") && args.contains("-sDEVICE=pdfwrite"), "zmenšenie: prepínače gs (stredná kvalita)")
        try? fm.copyItem(atPath: source, toPath: folder + "/fail.pdf")
        setenv("RSC_FAKE_FAIL", "1", 1)
        fails("zmenšenie: chyba gs", containing: "boom") { try PDFTools.compress([folder + "/fail.pdf"], quality: .print) }
        unsetenv("RSC_FAKE_FAIL")
        check(!names().contains { $0.contains("zmenšené") && $0.hasPrefix("zmluva") } && names().filter { $0.hasPrefix(".rsc-pack-") }.isEmpty, "zmenšenie: po chybe nič nezostalo")
        // gs beží v pracovnom priečinku s krátkymi menami a bez GS_* z prostredia.
        setenv("GS_OPTIONS", "-dNOSAFER", 1); setenv("GS_LIB", "/tmp/evil", 1)
        _ = try? PDFTools.compress([source], quality: .small)
        unsetenv("GS_OPTIONS"); unsetenv("GS_LIB")
        let gsEnv = (try? String(contentsOfFile: folder + "/gsenv.txt", encoding: .utf8)) ?? ""
        let gsArgs = ((try? String(contentsOfFile: folder + "/gsargs.txt", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        let gsPwd = (try? String(contentsOfFile: folder + "/gspwd.txt", encoding: .utf8)) ?? ""
        check(!gsEnv.uppercased().contains("GS_") && gsEnv.contains("PATH="), "zmenšenie: gs nedostane žiadne GS_* z prostredia")
        check(gsArgs.contains("-sOutputFile=result.pdf") && Array(gsArgs.suffix(2)) == ["-f", "source.pdf"]
              && (gsArgs.firstIndex(of: "-dSAFER") ?? 99) < (gsArgs.firstIndex(of: "-f") ?? 0) && (gsPwd as NSString).lastPathComponent.hasPrefix(".rsc-pack-"),
              "zmenšenie: gs beží v pracovnom priečinku s relatívnymi menami")
        // PostScript a polyglot %!PS…%PDF- sa odmietnu skôr, než sa gs spustí.
        try? fm.removeItem(atPath: folder + "/gsargs.txt")
        let pdfBytes = (try? Data(contentsOf: URL(fileURLWithPath: source))) ?? Data()
        try (Data("%!PS-Adobe-3.0\n(x) pop\n".utf8) + pdfBytes).write(to: URL(fileURLWithPath: folder + "/poly.pdf"))
        try (Data("\n".utf8) + pdfBytes).write(to: URL(fileURLWithPath: folder + "/late.pdf"))
        fails("zmenšenie: polyglot PostScript + PDF", containing: "nie je PDF") { try PDFTools.compress([folder + "/poly.pdf"], quality: .small) }
        fails("zmenšenie: %PDF- nie na začiatku", containing: "nie je PDF") { try PDFTools.compress([folder + "/late.pdf"], quality: .small) }
        check(!fm.fileExists(atPath: folder + "/gsargs.txt"), "zmenšenie: pre PostScript a polyglot sa gs nespustil")
        // Verzia pod 10.03.1 sa odmietne.
        let oldGS = folder + "/gs-old"
        try "#!/bin/sh\necho 9.56.1\ntouch '\(folder)/oldcalled.txt'\n".write(toFile: oldGS, atomically: true, encoding: .utf8)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: oldGS)
        setenv("RSYNCCOMMANDER_GS", oldGS, 1)
        fails("zmenšenie: starý Ghostscript 9.56", containing: "9.56") { try PDFTools.compress([source], quality: .small) }
        check(!PDFTools.versionLess([10, 3, 1], [10, 3, 1]) && PDFTools.versionLess([9, 56, 1], [10, 3, 1]) && !PDFTools.versionLess([10, 4], [10, 3, 1])
              && PDFTools.versionLess([], [1]) && PDFTools.versionNumbers("11.9.0") == [11, 9, 0] && PDFTools.versionNumbers("6.0.0rc1") == [6, 0, 0], "porovnanie verzií")
        setenv("RSYNCCOMMANDER_GS", folder + "/neexistuje", 1)
        fails("zmenšenie bez Ghostscriptu", containing: "Ghostscript") { try PDFTools.compress([source], quality: .small) }
    } catch { check(false, "náhradný gs: \(error.localizedDescription)") }
    unsetenv("RSYNCCOMMANDER_GS")

    // Kolo 2 bezpečnostnej kontroly: odkazy, súbor s heslom mimo priečinka PDF, upratovanie, práva priečinka, miesto, neúspešná verzia.
    do {
        func mode(_ p: String) -> Int { ((try? fm.attributesOfItem(atPath: p)[.posixPermissions]) as? Int) ?? -1 }
        func script(_ path: String, _ body: String) throws {
            try body.write(toFile: path, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        }
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: source)
        // M1: odkaz na PDF (relatívny aj absolútny): gs dostane skutočnú kópiu obsahu, hlavička sa overuje na nej.
        let links = folder + "/odkazy"
        try fm.createDirectory(atPath: links, withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: links + "/rel.pdf", withDestinationPath: "../foto.pdf")
        try fm.createSymbolicLink(atPath: links + "/abs.pdf", withDestinationPath: big)
        let shrink = folder + "/gs-small"
        try script(shrink, "#!/bin/sh\ncase \"$1\" in --version) echo 10.04.0; exit 0;; esac\nfor a; do case \"$a\" in -sOutputFile=*) out=\"${a#-sOutputFile=}\";; esac; done\n{ [ -L source.pdf ] && echo link || echo regular; head -c 5 source.pdf; echo; } > '\(folder)/gsprobe.txt'\nprintf x > \"$out\"\n")
        setenv("RSYNCCOMMANDER_GS", shrink, 1)
        defer { unsetenv("RSYNCCOMMANDER_GS") }
        for name in ["rel.pdf", "abs.pdf"] {
            do {
                let made = try PDFTools.compress([links + "/" + name], quality: .small)
                let probe = (try? String(contentsOfFile: folder + "/gsprobe.txt", encoding: .utf8)) ?? ""
                check(made.count == 1 && probe.hasPrefix("regular\n%PDF-"), "zmenšenie: odkaz \(name): gs dostal obyčajný súbor s obsahom PDF (\(probe.split(separator: "\n").first ?? ""))")
            } catch { check(false, "zmenšenie: odkaz \(name): \(error.localizedDescription)") }
        }
        check(PDFTools.fileSize(links + "/abs.pdf") == PDFTools.fileSize(big) && PDFTools.fileSize(big) > 0, "veľkosť súboru: odkaz sa nasleduje")
        // Odkaz na PostScript sa odmietne podľa obsahu cieľa (nie odkazu).
        try fm.createSymbolicLink(atPath: links + "/poly.pdf", withDestinationPath: folder + "/poly.pdf")
        fails("zmenšenie: odkaz na polyglot", containing: "nie je PDF") { try PDFTools.compress([links + "/poly.pdf"], quality: .small) }
        // L3: málo voľného miesta → zmenšenie sa odmietne a nič nezostane.
        let namesBefore = names()
        PDFTools.freeSpace = { _ in 10 }
        fails("zmenšenie: málo miesta na disku", containing: "voľného miesta") { try PDFTools.compress([big], quality: .small) }
        PDFTools.freeSpace = { folder in RemoteFree.usableFree(at: folder) }
        check(names() == namesBefore, "zmenšenie: po odmietnutí pre miesto nič nezostalo")
        unsetenv("RSYNCCOMMANDER_GS")

        // M2: súbor s heslom pre qpdf nie je vedľa PDF, ale v súkromnom priečinku v systémovom dočasnom priečinku a po behu zmizne.
        let spy = folder + "/qpdf-spy"
        try script(spy, "#!/bin/sh\ncase \"$1\" in --version) echo 'qpdf version 11.9.0'; exit 0;; esac\necho \"$1\" > '\(folder)/argpath.txt'\ncat \"${1#@}\" > '\(folder)/argcontent.txt'\ncp \"$2\" \"$3\"\n")
        setenv("RSYNCCOMMANDER_QPDF", spy, 1)
        defer { unsetenv("RSYNCCOMMANDER_QPDF") }
        let lockedHere = try PDFTools.lock([source], password: "tajne")
        let argPath = String(((try? String(contentsOfFile: folder + "/argpath.txt", encoding: .utf8)) ?? "").dropFirst().dropLast())
        let argDir = (argPath as NSString).deletingLastPathComponent
        let tmpReal = (NSTemporaryDirectory() as NSString).resolvingSymlinksInPath
        check(!lockedHere.isEmpty && !argPath.isEmpty && !argPath.hasPrefix(folder) && (argDir as NSString).resolvingSymlinksInPath.hasPrefix(tmpReal)
              && (argDir as NSString).lastPathComponent.hasPrefix("rsc-pw-"), "zamknutie: súbor s heslom je v systémovom dočasnom priečinku, nie vedľa PDF (\(argPath))")
        check(((try? String(contentsOfFile: folder + "/argcontent.txt", encoding: .utf8)) ?? "").contains("tajne") && !fm.fileExists(atPath: argDir),
              "zamknutie: súbor s heslom mal heslo a po behu sa zmazal aj s priečinkom")
        check(names().filter { $0.hasPrefix(".rsc-pack-") || $0.hasPrefix("args") }.isEmpty, "zamknutie: vedľa PDF nič nezostalo")
        unsetenv("RSYNCCOMMANDER_QPDF")

        // M2: upratovanie starých .rsc-pack-* (len skutočné priečinky vlastnené používateľom, bez nasledovania odkazov).
        let sweep = folder + "/upratovanie"
        let outside = folder + "/mimo"
        try fm.createDirectory(atPath: outside, withIntermediateDirectories: true)
        try "dôležité".write(toFile: outside + "/dolezite.txt", atomically: true, encoding: .utf8)
        try fm.createDirectory(atPath: sweep + "/.rsc-pack-STARY/vnutri", withIntermediateDirectories: true)
        try "x".write(toFile: sweep + "/.rsc-pack-STARY/vnutri/a.txt", atomically: true, encoding: .utf8)
        try fm.createSymbolicLink(atPath: sweep + "/.rsc-pack-STARY/odkaz", withDestinationPath: outside)
        try fm.createDirectory(atPath: sweep + "/.rsc-pack-NOVY", withIntermediateDirectories: true)
        try fm.createSymbolicLink(atPath: sweep + "/.rsc-pack-ODKAZ", withDestinationPath: outside)
        try fm.createDirectory(atPath: sweep + "/obycajny", withIntermediateDirectories: true)
        let old = Date(timeIntervalSinceNow: -3 * 86_400)
        for dir in [".rsc-pack-STARY", ".rsc-pack-NOVY", "obycajny"] { try fm.setAttributes([.modificationDate: old], ofItemAtPath: sweep + "/" + dir) }
        try fm.setAttributes([.modificationDate: Date()], ofItemAtPath: sweep + "/.rsc-pack-NOVY")
        _ = try PDFTools.makeWork(in: sweep).isEmpty
        let left = ((try? fm.contentsOfDirectory(atPath: sweep)) ?? []).sorted()
        check(!left.contains(".rsc-pack-STARY") && left.contains(".rsc-pack-NOVY") && left.contains(".rsc-pack-ODKAZ") && left.contains("obycajny"),
              "upratovanie: starý pracovný priečinok sa zmazal, čerstvý, odkaz a cudzí priečinok ostali \(left)")
        check(fm.fileExists(atPath: outside + "/dolezite.txt"), "upratovanie: odkaz vnútri sa nenasledoval (súbor mimo ostal)")

        // L1: priečinok so stranami z originálu 0444 má vždy rwx pre majiteľa.
        try fm.setAttributes([.posixPermissions: 0o444], ofItemAtPath: source)
        let ro = try PDFTools.split([source])
        check(mode(ro[0]) & 0o700 == 0o700, "rozdelenie: priečinok z originálu 0444 má 0700 bit (\(String(mode(ro[0]), radix: 8)))")
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: source)

        // L5: neúspešné zisťovanie verzie sa nezapamätá.
        let flaky = folder + "/qpdf-flaky"
        try script(flaky, "#!/bin/sh\n[ -f '\(folder)/flaky-ok' ] && echo 'qpdf version 11.9.0' || exit 1\n")
        check(PDFTools.toolVersion(flaky).isEmpty, "verzia: prvé zisťovanie zlyhá")
        fm.createFile(atPath: folder + "/flaky-ok", contents: Data())
        check(PDFTools.toolVersion(flaky) == [11, 9, 0], "verzia: neúspech sa nezapamätal, ďalší pokus uspel")
    } catch { check(false, "kolo 2: \(error.localizedDescription)") }

    check((try? Data(contentsOf: URL(fileURLWithPath: source))) == before, "originál ostal nezmenený")
    fails("nie je PDF", containing: "nedá otvoriť") {
        try "x".write(toFile: folder + "/zly.pdf", atomically: true, encoding: .utf8)
        return try PDFTools.split([folder + "/zly.pdf"])
    }
    return failed == 0
}

// Rýchle akcie nad obrázkami (sips, PDFKit): --image-selftest
// Do Koša (pre rscc rm na macOS): --trash <cesta>… ; chyby po riadkoch, kód 1 pri chybe.
#if os(macOS)
if let flag = modeFlag("--trash"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --trash chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--trash"), flag + 1 < CommandLine.arguments.count {
    var failedAny = false
    var handled = 0
    for path in CommandLine.arguments[(flag + 1)...] {
        if path.isEmpty { continue }   // prázdny argument sa preskočí
        handled += 1
        if !path.hasPrefix("/") {
            failedAny = true
            print("\(path): nie je absolútna cesta")
            continue
        }
        if Shred.forbidden((path as NSString).standardizingPath) {
            failedAny = true
            print(L("\(path): celý disk, domovský priečinok ani systémový priečinok sa takto nemaže"))
            continue
        }
        do {
            try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
        } catch {
            failedAny = true
            print("\(path): \(error.localizedDescription)")
        }
    }
    exit(failedAny || handled == 0 ? 1 : 0)   // nič na presun = chyba
}
#endif

// „Prepísať a zmazať“ (Shred.swift) – to isté ako linux/shred_selftest.py.
#if os(macOS)
if (modeFlag("--shred-selftest") != nil) {
    let fm = FileManager.default
    let base = fm.temporaryDirectory.appendingPathComponent("rsc-shred-\(UUID().uuidString)").path
    try? fm.createDirectory(atPath: base, withIntermediateDirectories: true)
    defer { try? fm.removeItem(atPath: base) }
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    let secret = Data(String(repeating: "TAJNE-HESLO-1234567890 ", count: 5000).utf8)
    func path(_ name: String) -> String { (base as NSString).appendingPathComponent(name) }
    func read(_ name: String) -> Data? { fm.contents(atPath: path(name)) }

    // Prepísanie na mieste: cez otvorený popisovač je obsah preč (skrátenie na 0 až po prepísaní a F_FULLFSYNC).
    fm.createFile(atPath: path("zmluva.pdf"), contents: secret)
    let reader = open(path("zmluva.pdf"), O_RDONLY)
    var plan = Shred.plan([path("zmluva.pdf")])
    check(plan.files.count == 1 && plan.total == Int64(secret.count), "plán: jeden súbor, správna veľkosť")
    var last: Int64 = 0
    var result = Shred.run(plan, progress: { done, _ in last = done })
    check(result.errors.isEmpty && result.damaged == nil && !fm.fileExists(atPath: path("zmluva.pdf")) && last == Int64(secret.count),
          "súbor prepísaný a zmazaný, priebeh do konca")
    check(!((try? fm.contentsOfDirectory(atPath: base)) ?? []).contains { $0.hasPrefix("zmluva") }, "meno sa nezachovalo")
    close(reader)

    // Zrušenie po prvom bloku: súbor ostane, začiatok je už prepísaný.
    var big = Data()
    for _ in 0..<30 { big.append(secret) }
    fm.createFile(atPath: path("velky.bin"), contents: big)
    plan = Shred.plan([path("velky.bin")])
    var calls = 0
    result = Shred.run(plan, cancelled: { calls += 1; return calls > 2 })
    let head = read("velky.bin")?.prefix(secret.count) ?? Data()
    check(result.damaged == path("velky.bin") && !head.isEmpty && head != secret.prefix(head.count), "zrušenie: súbor poškodený, hlásený")

    // Zrušenie pred prvým blokom (hneď pri prvom volaní, aj až vnútri prepisovania): súbor nedotknutý.
    for firstCall in 1...2 {
        fm.createFile(atPath: path("nedotknuty.bin"), contents: big)
        plan = Shred.plan([path("nedotknuty.bin")])
        var counter = 0
        result = Shred.run(plan, cancelled: { counter += 1; return counter >= firstCall })
        check(result.damaged == nil && read("nedotknuty.bin") == big,
              "zrušenie pred prvým blokom: súbor nedotknutý, nehlási sa ako poškodený (volanie \(firstCall))")
        unlink(path("nedotknuty.bin"))
    }

    // Zakázané: koreň, domov, priečinok v koreni, koreň disku; bežné súbory a priečinky nie.
    fm.createFile(atPath: path("bezny.txt"), contents: Data([120]))
    var forbiddenList = ["/", NSHomeDirectory(), "/usr"]
    if fm.fileExists(atPath: "/System/Volumes/Data") && Shred.mountRoot("/System/Volumes/Data") == "/System/Volumes/Data" {
        forbiddenList.append("/System/Volumes/Data")
    }
    check(forbiddenList.allSatisfy { Shred.forbidden($0) } && !Shred.forbidden(path("bezny.txt")) && !Shred.forbidden(base),
          "zakázané: koreň, domov, priečinok v koreni; dočasný súbor a priečinok nie")
    let homePlan = Shred.plan([NSHomeDirectory()])   // iba plán, nič sa nespúšťa
    check(homePlan.items.isEmpty && homePlan.problems.count == 1, "plán domovského priečinka: nič v položkách, jeden problém")
    unlink(path("bezny.txt"))

    // Odkaz: cieľ nedotknutý; odkaz na priečinok vnútri priečinka tiež.
    fm.createFile(atPath: path("ciel.txt"), contents: secret)
    try? fm.createSymbolicLink(atPath: path("odkaz.txt"), withDestinationPath: path("ciel.txt"))
    plan = Shred.plan([path("odkaz.txt")])
    result = Shred.run(plan)
    check(plan.items.count == 1 && plan.items[0].kind == .link && read("ciel.txt") == secret
          && (try? fm.destinationOfSymbolicLink(atPath: path("odkaz.txt"))) == nil, "odkaz: zmazaný len odkaz")
    try? fm.createDirectory(atPath: path("mimo"), withIntermediateDirectories: true)
    fm.createFile(atPath: path("mimo/dolezite.txt"), contents: secret)
    try? fm.createDirectory(atPath: path("priecinok/pod"), withIntermediateDirectories: true)
    fm.createFile(atPath: path("priecinok/pod/a.txt"), contents: secret)
    try? fm.createSymbolicLink(atPath: path("priecinok/skratka"), withDestinationPath: path("mimo"))
    plan = Shred.plan([path("priecinok")])
    result = Shred.run(plan)
    check(result.errors.isEmpty && !fm.fileExists(atPath: path("priecinok")) && read("mimo/dolezite.txt") == secret
          && plan.items.last?.path == path("priecinok"), "priečinok zmazaný, cieľ odkazu nedotknutý")

    // Pevný odkaz: druhé meno ostane.
    fm.createFile(atPath: path("prve.txt"), contents: secret)
    link(path("prve.txt"), path("druhe.txt"))
    plan = Shred.plan([path("prve.txt")])
    result = Shred.run(plan)
    check(plan.hardlinks.count == 1 && !fm.fileExists(atPath: path("prve.txt")) && read("druhe.txt") == secret, "pevný odkaz: druhé meno nedotknuté")

    // Podvrhnutie po pláne: odkaz na vzácny súbor sa neprepíše.
    fm.createFile(atPath: path("planovany.txt"), contents: Data(repeating: 97, count: 100))
    fm.createFile(atPath: path("vzacny.txt"), contents: secret)
    plan = Shred.plan([path("planovany.txt")])
    unlink(path("planovany.txt"))
    try? fm.createSymbolicLink(atPath: path("planovany.txt"), withDestinationPath: path("vzacny.txt"))
    result = Shred.run(plan)
    check(!result.errors.isEmpty && read("vzacny.txt") == secret, "výmena za odkaz po pláne: neprepísaný")
    unlink(path("planovany.txt"))

    // Podvrhnutý nadradený priečinok po pláne: nič mimo výberu sa nedotkne.
    try? fm.createDirectory(atPath: path("A/sub"), withIntermediateDirectories: true)
    fm.createFile(atPath: path("A/sub/x.txt"), contents: secret)
    try? fm.createDirectory(atPath: path("obet"), withIntermediateDirectories: true)
    fm.createFile(atPath: path("obet/x.txt"), contents: secret)
    plan = Shred.plan([path("A/sub/x.txt")])
    try? fm.moveItem(atPath: path("A/sub"), toPath: path("A/sub-old"))
    try? fm.createSymbolicLink(atPath: path("A/sub"), withDestinationPath: path("obet"))
    result = Shred.run(plan)
    check(!result.errors.isEmpty && read("obet/x.txt") == secret && read("A/sub-old/x.txt") == secret,
          "podvrhnutý nadradený priečinok: nič mimo výberu")
    try? fm.createDirectory(atPath: path("A2/sub"), withIntermediateDirectories: true)
    try? fm.createSymbolicLink(atPath: path("A2/sub/odkaz"), withDestinationPath: path("nikde"))
    try? fm.createDirectory(atPath: path("obet2"), withIntermediateDirectories: true)
    fm.createFile(atPath: path("obet2/odkaz"), contents: secret)
    plan = Shred.plan([path("A2/sub/odkaz")])
    check(plan.items.count == 1 && plan.items[0].kind == .link, "odkaz v pláne ako odkaz")
    try? fm.moveItem(atPath: path("A2/sub"), toPath: path("A2/sub-old"))
    try? fm.createSymbolicLink(atPath: path("A2/sub"), withDestinationPath: path("obet2"))
    result = Shred.run(plan)
    check(!result.errors.isEmpty && read("obet2/odkaz") == secret, "podvrhnutý nadradený priečinok pri odkaze: nič mimo výberu")

    // Priečinok s novým súborom po pláne ostane pod pôvodným menom.
    try? fm.createDirectory(atPath: path("P"), withIntermediateDirectories: true)
    fm.createFile(atPath: path("P/a.txt"), contents: secret)
    plan = Shred.plan([path("P")])
    fm.createFile(atPath: path("P/novy.txt"), contents: secret)
    result = Shred.run(plan)
    let hexNamed = ((try? fm.contentsOfDirectory(atPath: base)) ?? []).filter { $0.count >= 16 && $0.allSatisfy { $0.isHexDigit } }
    check(!result.errors.isEmpty && fm.fileExists(atPath: path("P/novy.txt")) && hexNamed.isEmpty,
          "priečinok s novým súborom ostane pod pôvodným menom")

    // Zmazať natrvalo (bez prepisovania): odkaz na priečinok vnútri sa nesleduje.
    try? fm.createDirectory(atPath: path("von"), withIntermediateDirectories: true)
    fm.createFile(atPath: path("von/ostane.txt"), contents: secret)
    try? fm.createDirectory(atPath: path("F"), withIntermediateDirectories: true)
    fm.createFile(atPath: path("F/b.txt"), contents: Data([120]))
    try? fm.createSymbolicLink(atPath: path("F/skratka"), withDestinationPath: path("von"))
    result = Shred.run(Shred.plan([path("F")]), overwrite: false)
    check(result.errors.isEmpty && !fm.fileExists(atPath: path("F")) && read("von/ostane.txt") == secret,
          "zmazať natrvalo: odkaz sa nesleduje, cieľ ostane")

    // ._meno sa prepíše spolu so súborom.
    fm.createFile(atPath: path("foto.jpg"), contents: secret)
    fm.createFile(atPath: path("._foto.jpg"), contents: Data([0, 5, 0x16, 7]) + Data(repeating: 1, count: 300))   // AppleDouble
    plan = Shred.plan([path("foto.jpg")])
    result = Shred.run(plan)
    check(plan.companions == [path("._foto.jpg")] && !fm.fileExists(atPath: path("._foto.jpg")), "._meno zmazané spolu so súborom")

    // Druh disku, rady, súčet.
    let info = Shred.diskInfo(base)
    let advice = Shred.advice(info)
    check(!(advice.warnings + advice.good).isEmpty, "druh disku: \(info.kind) \(info.fs)")
    let sum = Shred.captcha()
    let parts = sum.question.dropLast(2).split(separator: "+").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    check(parts.count == 2 && parts[0] + parts[1] == sum.answer, "súčet na potvrdenie")
    check(Shred.trashFolders(base).isEmpty, "Kôš sa na systémovom disku nehľadá")
    print(failed == 0 ? "all passed" : "failed: \(failed)")
    exit(failed == 0 ? 0 : 1)
}
#endif

#if canImport(AppKit)   // MKV a PDF nástroje sú len v macOS appke (Linux/Windows: rsc_mkv.py, rsync_commander.py)
// Zvukové stopy a titulky v MKV (parsovanie, príkazy, mená, zrušenie, skutočný beh ak je mkvmerge): --mkv-selftest
if modeFlag("--mkv-selftest") != nil {
    let failures = MKV.selfTest()
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}

/// Okná s voľbami pre PDF: každé pole na písanie a každý výber musí byť v okne naozaj vidieť (nenulová veľkosť, vnútri okna).
func pdfDialogSelfTest() -> Bool {
    _ = NSApplication.shared
    var ok = true
    func visible(_ alert: NSAlert) -> [String] {
        guard let content = alert.window.contentView else { return ["okno bez obsahu"] }
        content.layoutSubtreeIfNeeded()
        var bad: [String] = [], inputs = 0
        func walk(_ view: NSView) {
            let editable = (view as? NSTextField)?.isEditable == true
            if editable || view is NSPopUpButton {
                inputs += 1
                let frame = view.convert(view.bounds, to: content)
                if view.isHiddenOrHasHiddenAncestor || frame.width < 100 || frame.height < 18 || !content.bounds.contains(frame) || view.visibleRect.height < 18 {
                    bad.append("\(type(of: view)) \(frame)")
                }
            }
            view.subviews.forEach(walk)
        }
        walk(content)
        return bad + ["počet polí: \(inputs)"]
    }
    let dialogs: [(String, Int, () -> Void)] = [
        ("vybrať strany", 1, { PDFTools.askPages(count: 1, window: nil) { _ in } }),
        ("vybrať strany z viacerých", 1, { PDFTools.askPages(count: 3, window: nil) { _ in } }),
        ("otočiť", 2, { PDFTools.askRotate(count: 1, window: nil) { _, _ in } }),
        ("zamknúť", 2, { PDFTools.askPassword(count: 1, confirm: true, window: nil) { _ in } }),
        ("odomknúť", 1, { PDFTools.askPassword(count: 1, confirm: false, window: nil) { _ in } })]
    for (name, count, open) in dialogs {
        var found: [String] = ["okno sa neukázalo"]
        PDFTools.previewAlert = { found = visible($0) }
        open()
        let good = found == ["počet polí: \(count)"]
        print("\(good ? "ok  " : "FAIL") okno PDF – \(name): polia je vidieť (\(found.joined(separator: ", ")))")
        ok = ok && good
    }
    PDFTools.previewAlert = nil
    return ok
}

if (modeFlag("--pdf-selftest") != nil) {
    pinSlovakForSelfTest()
    let dialogsVisible = pdfDialogSelfTest()
    let pdfOK = pdfToolsSelfTest()
    let killedOK = quickKilledSelfTest()
    let ok = dialogsVisible && pdfOK && killedOK
    print(ok ? "all passed" : "failed")
    exit(ok ? 0 : 1)
}
#endif

if (modeFlag("--image-selftest") != nil) {
    let ok = imageSelfTest()
    print(ok ? "all passed" : "failed")
    exit(ok ? 0 : 1)
}

// Panel sa obnoví sám, keď do zobrazeného priečinka niečo uloží iná appka: --watch-selftest
if (modeFlag("--watch-selftest") != nil) {
    let folder = NSTemporaryDirectory() + "rsc-watch-" + UUID().uuidString.prefix(8)
    try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(atPath: folder) }
    for i in 0..<30 { FileManager.default.createFile(atPath: folder + "/subor \(i).txt", contents: Data("x".utf8)) }
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        print((ok ? "ok   " : "FAIL ") + what)
        if !ok { failed += 1 }
    }
    func spin(_ seconds: TimeInterval, until done: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while !done() && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        return done()
    }
    _ = NSApplication.shared
    let pane = FilePane(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
    pane.navigate(to: folder, select: ["subor 7.txt"])
    check(pane.entries.contains { $0.name == "subor 7.txt" }, "výpis priečinka")
    FileManager.default.createFile(atPath: folder + "/stiahnuté.pdf", contents: Data("%PDF".utf8))
    check(spin(5) { pane.entries.contains { $0.name == "stiahnuté.pdf" } }, "nový súbor sa objavil sám")
    check(pane.selectedEntries.map { $0.name } == ["subor 7.txt"], "označenie ostalo")
    try? FileManager.default.removeItem(atPath: folder + "/stiahnuté.pdf")
    check(spin(5) { !pane.entries.contains { $0.name == "stiahnuté.pdf" } }, "zmazaný súbor zmizol sám")
    // Sledovaný priečinok niekto zmaže a vytvorí znova: po obnovení panela sa sleduje ďalej
    let gone = folder + "/dočasný"
    try? FileManager.default.createDirectory(atPath: gone, withIntermediateDirectories: true)
    pane.navigate(to: gone)
    try? FileManager.default.removeItem(atPath: gone)
    _ = spin(1.5) { false }
    try? FileManager.default.createDirectory(atPath: gone, withIntermediateDirectories: true)
    pane.reload()
    FileManager.default.createFile(atPath: gone + "/po návrate.txt", contents: nil)
    check(spin(5) { pane.entries.contains { $0.name == "po návrate.txt" } }, "zmazaný a znova vytvorený priečinok sa sleduje ďalej")
    pane.navigate(to: folder)
    let other = folder + "/iný"
    try? FileManager.default.createDirectory(atPath: other, withIntermediateDirectories: true)
    _ = spin(2) { pane.entries.contains { $0.name == "iný" } }
    pane.navigate(to: other)
    FileManager.default.createFile(atPath: folder + "/neskôr.txt", contents: nil)
    FileManager.default.createFile(atPath: other + "/tu.txt", contents: nil)
    check(spin(5) { pane.entries.contains { $0.name == "tu.txt" } } && !pane.entries.contains { $0.name == "neskôr.txt" },
          "po odchode sa sleduje nový priečinok")
    print(failed == 0 ? "all passed" : "failed")
    exit(failed == 0 ? 0 : 1)
}
// Mazanie na pozadí: okno priebehu, Zastaviť, otázka po neúspechu, ukončenie, duplicity: --delete-selftest
if modeFlag("--delete-selftest") != nil {
    pinSlovakForSelfTest()
    exit(DeletionsTests.run())
}
#endif

// Šifrovaný export obľúbených: tam a späť, zlé heslo, zmenený súbor, kontrola cudzích položiek. --favorites-selftest
if (modeFlag("--favorites-selftest") != nil) {
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    // Export z iného systému: domovský priečinok tam → domovský priečinok tu, iné cesty bez zmeny.
    let translated = ["/Users/ja/Documents", "/home/ty/Projekty/a b", "C:\\Users\\on\\Desktop", "C:/Users/on", "/srv/data", "/Userss/x"]
        .map { FavoritesTransfer.localHomePath($0, home: "/H") }
    check(translated == ["/H/Documents", "/H/Projekty/a b", "/H/Desktop", "/H", "/srv/data", "/Userss/x"],
          "import z macOS, Linuxu aj Windowsu: \(translated)")
    let fromLinux = FavoritesTransfer.sanitized(.init(path: "/home/niekto"))
    check(fromLinux?.path == NSHomeDirectory(), "domovský priečinok z Linuxu sa prevezme ako tunajší: \(fromLinux?.path ?? "nil")")
    check(FavoritesTransfer.sanitized(.init(path: "/home/niekto/priečinok-ktorý-tu-nie-je-\(UUID().uuidString)")) == nil,
          "priečinok, ktorý tu nie je, sa nepridá")
    let payload = FavoritesTransfer.Payload(items: [
        .init(path: "/Users/a/Dokumenty", name: "Dokumenty č. 1", color: 3, icon: "⭐️"),
        .init(path: "user@server.example.com:/var/www", name: "Web", port: 2222, key: "~/.ssh/id_ed25519", password: "tajné heslo"),
    ])
    // scrypt podľa RFC 7914 (testovacie vektory 1 a 2) – tie isté hodnoty dáva hashlib.scrypt v okne Qt.
    func hex(_ b: [UInt8]?) -> String { (b ?? []).map { String(format: "%02x", $0) }.joined() }
    check(hex(Scrypt.derive(password: [], salt: [], n: 16, r: 1, p: 1, length: 64)).hasPrefix("77d6576238657b203b19ca42c18a0497"),
          "scrypt: RFC 7914 vektor 1")
    check(hex(Scrypt.derive(password: Array("password".utf8), salt: Array("NaCl".utf8), n: 1024, r: 8, p: 16, length: 64))
          .hasPrefix("fdbabe1c9d3472007856e7190d01e9fe"), "scrypt: RFC 7914 vektor 2")
    let started = Date()
    let data = (try? FavoritesTransfer.encrypt(payload, password: "123456")) ?? Data()
    check(String(decoding: data, as: UTF8.self).contains("\"scrypt\""), "export: scrypt (\(Int(Date().timeIntervalSince(started) * 1000)) ms)")
    // Vzorka pre kontrolu, že súbor z Macu prečíta okno Qt (hashlib.scrypt): RSC_FAVORITES_SAMPLE=<cesta>.
    if let sample = ProcessInfo.processInfo.environment["RSC_FAVORITES_SAMPLE"] { try? data.write(to: URL(fileURLWithPath: sample)) }
    let older = (try? FavoritesTransfer.encrypt(payload, password: "123456", version: 1)) ?? Data()
    check((try? FavoritesTransfer.decrypt(older, password: "123456")) == payload, "starší súbor (verzia 1, PBKDF2) sa prečíta")
    check(FavoritesTransfer.strengthBits("12345678") < FavoritesTransfer.weakBits
          && FavoritesTransfer.strengthBits("Kôň-skáče 7 krát!") >= FavoritesTransfer.weakBits
          && FavoritesTransfer.strengthBits("aaaaaaaaaaaaaaaaaaaa") < FavoritesTransfer.weakBits, "sila hesla: odhad")
    let text = String(decoding: data, as: UTF8.self)
    check(!data.isEmpty && !text.contains("server.example.com") && !text.contains("tajné"), "v súbore nie je nič čitateľné")
    check((try? FavoritesTransfer.decrypt(data, password: "123456")) == payload, "správne heslo vráti to isté")
    do { _ = try FavoritesTransfer.decrypt(data, password: "123457"); check(false, "zlé heslo") }
    catch FavoritesTransfer.Failure.wrongPassword { check(true, "zlé heslo sa odmietne") } catch { check(false, "zlé heslo: iná chyba") }
    var tampered = text
    if let range = tampered.range(of: "\"data\" : \"") {
        let index = tampered.index(range.upperBound, offsetBy: 30)
        tampered.replaceSubrange(index...index, with: tampered[index] == "A" ? "B" : "A")
    }
    check((try? FavoritesTransfer.decrypt(Data(tampered.utf8), password: "123456")) == nil && tampered != text, "zmenený súbor sa odmietne")
    do { _ = try FavoritesTransfer.decrypt(Data("{\"a\":1}".utf8), password: "x"); check(false, "cudzí súbor") }
    catch FavoritesTransfer.Failure.notOurFile { check(true, "cudzí súbor sa spozná") } catch { check(false, "cudzí súbor: iná chyba") }
    let other = (try? FavoritesTransfer.encrypt(payload, password: "123456")) ?? Data()
    check(other != data, "každý export má inú soľ")
    // Položky zo súboru sú cudzí vstup.
    let bad: [FavoritesTransfer.Item] = [
        .init(path: "-oProxyCommand=x:/tmp"), .init(path: "relatívna/cesta"), .init(path: "host;id:/a"),
        .init(path: "/a\nb"), .init(path: ""),
    ]
    check(bad.allSatisfy { FavoritesTransfer.sanitized($0) == nil }, "neplatné adresy a cesty sa preskočia")
    let odd = FavoritesTransfer.sanitized(.init(path: "user@host:/a", name: "x\ny", color: 99, icon: "🚀🚀", port: 70000,
                                                key: "-oProxyCommand=x", password: "a\nb"))
    check(odd == FavoritesTransfer.Item(path: "user@host:/a", icon: "🚀"), "nezmyselné údaje sa zahodia, adresa ostane")
    let quoted = FavoritesTransfer.sanitized(.init(path: "user@host:/a", key: "/k\" -oProxyCommand=\"touch /tmp/x"))
    check(quoted == FavoritesTransfer.Item(path: "user@host:/a"), "cesta ku kľúču s úvodzovkou sa zahodí")
    // Priečinok, ktorý naozaj existuje (import pridá len taký).
    let real = (NSTemporaryDirectory() as NSString).appendingPathComponent("rsc-fav-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(atPath: real + "/y", withIntermediateDirectories: true)
    let local = FavoritesTransfer.sanitized(.init(path: real + "/x/../y", port: 22, key: "/k", password: "p"))
    check(local?.path.hasSuffix("/y") == true && local?.port == nil && local?.key == nil && local?.password == nil,
          "lokálny priečinok nenesie port, kľúč ani heslo")
    try? FileManager.default.removeItem(atPath: real)
    print(failed == 0 ? "all passed" : "\(failed) failed")
    exit(failed == 0 ? 0 : 1)
}

// Názvy súborov ikon obľúbených, ktoré majú byť v Resources/Emoji: --icon-keys
if (modeFlag("--icon-keys") != nil) {
    for icon in FavoriteMark.icons { print(FavoriteMark.key(icon)) }
    exit(0)
}
#endif

// Prenos server → server (jadro pre okná, rscc a naplánované prenosy):
//   --pair-check <A:cesta> <B:cesta>   kontrola dvojice, jeden riadok JSON {result, detail, rsyncVersion, appKey}
//   --pair-setup <A:cesta> <B:cesta>   po potvrdení používateľa: kľúč na A, jeho verejná časť na B; vypíše novú kontrolu
//   --pair-forget <A:cesta> <B:cesta>  zruší prístup: riadok kľúča dvojice na B a kľúč na A
//   --pair-selftest                    vlastné testy bez serverov
for pairMode in ["--pair-check", "--pair-setup", "--pair-forget"] {
    guard let flag = modeFlag(pairMode) else { continue }
    let args = CommandLine.arguments
    guard flag + 2 < args.count, let a = RemoteLocation(args[flag + 1]), let b = RemoteLocation(args[flag + 2]) else {
        FileHandle.standardError.write(Data("použitie: \(pairMode) <server:cesta> <server:cesta>\n".utf8))
        exit(2)
    }
    func emit(_ object: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: object) {
            FileHandle.standardOutput.write(data + Data("\n".utf8))
        }
    }
    if pairMode == "--pair-forget" {
        let result = RemotePair.forget(a.host, b.host)
        emit(["ok": result.problems.isEmpty && !result.nothingFound, "problems": result.problems,
              "nothing": result.nothingFound && result.problems.isEmpty, "removedOnB": result.removedOnB, "removedOnA": result.removedOnA])
    } else {
        // Vždy nová kontrola: pamäť výsledkov platí len pre prenosy v jednom behu.
        emit((pairMode == "--pair-setup" ? RemotePair.setup(a, b) : RemotePair.check(a, b, useCache: false)).json)
    }
    exit(0)
}

// Odhad zostávajúceho času prenosu: --eta-selftest
if modeFlag("--eta-selftest") != nil {
    let failures = TransferEstimate.selfTest()
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}

// Kam sa panel presunie, keď jeho priečinok alebo disk zmizne, a východzie priečinky panelov: --panehome-selftest
if modeFlag("--panehome-selftest") != nil {
    let failures = PaneHome.selfTest()
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}

// Poistky proti strate dát: cieľ je zdroj, zrkadlenie z prázdneho zdroja, presun cez ssh+tar, zoznam z porovnania: --guard-selftest
if modeFlag("--guard-selftest") != nil {
    var failures: [String] = []
    func check(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } }
    let fm = FileManager.default
    let base = (NSTemporaryDirectory() as NSString).appendingPathComponent("rsc-guard-" + UUID().uuidString)
    try? fm.createDirectory(atPath: base, withIntermediateDirectories: true)
    // realpath(3), nie Foundation (tá z „/private/var“ spraví „/var“)
    #if os(Windows)
    let root = URL(fileURLWithPath: base).resolvingSymlinksInPath().path   // Windows nemá realpath; „/private/var“ je len vec macOS
    #else
    let root: String = {
        guard let p = realpath(base, nil) else { return URL(fileURLWithPath: base).resolvingSymlinksInPath().path }
        defer { free(p) }
        return String(cString: p)
    }()
    #endif
    func put(_ path: String, _ text: String = "x") {
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        fm.createFile(atPath: path, contents: Data(text.utf8))
    }
    func job(_ mode: JobMode, _ sources: [String], _ destination: String, contents: Bool = false) -> JobOptions {
        var o = JobOptions(sources: sources, destination: destination)
        o.mode = mode
        o.contentsOnly = contents
        return o
    }
    put(root + "/a/f")
    try? fm.createDirectory(atPath: root + "/b", withIntermediateDirectories: true)
    try? fm.createDirectory(atPath: root + "/prazdny", withIntermediateDirectories: true)
    #if !os(Windows)
    try? fm.createSymbolicLink(atPath: root + "/link", withDestinationPath: root + "/a")
    check(TransferGuard.selfProblem(job(.move, [root + "/a/f"], root + "/link")) != nil, "presun súboru do toho istého priečinka cez odkaz")
    check(TransferGuard.selfProblem(job(.move, [root + "/a/f"], root + "/link/")) != nil, "presun súboru do toho istého priečinka (lomka)")
    check(TransferGuard.selfProblem(job(.move, [root + "/link"], root + "/a", contents: true)) != nil, "presun obsahu cez odkaz do seba")
    check(TransferGuard.selfProblem(job(.copy, [root + "/a/f"], root + "/link")) != nil, "kopírovanie súboru na seba cez odkaz")
    check(TransferGuard.selfProblem(job(.mirror, [root + "/link"], root + "/a", contents: true)) != nil, "zrkadlenie priečinka do seba cez odkaz")
    #endif
    check(TransferGuard.selfProblem(job(.move, [root + "/a/f"], root + "/a")) != nil, "presun súboru do jeho priečinka")
    check(TransferGuard.selfProblem(job(.move, [root + "/a"], root + "/a/x/y")) != nil, "presun priečinka do seba")
    check(TransferGuard.selfProblem(job(.mirror, [root + "/a"], root + "/a/x", contents: true)) != nil, "zrkadlenie obsahu do podpriečinka")
    check(TransferGuard.selfProblem(job(.mirror, [root + "/a"], root)) != nil, "zrkadlenie priečinka do jeho rodiča (cieľ = zdroj)")
    // Case-insensitive disk (macOS): ten istý priečinok pod iným zápisom.
    if fm.fileExists(atPath: root + "/A") {
        check(TransferGuard.selfProblem(job(.move, [root + "/a/f"], root + "/A")) != nil, "iná veľkosť písmen je ten istý priečinok")
    }
    // Bežné prípady ostanú povolené.
    check(TransferGuard.selfProblem(job(.copy, [root + "/a/f"], root + "/b")) == nil, "kopírovanie súboru do súrodenca")
    check(TransferGuard.selfProblem(job(.move, [root + "/a/f"], root + "/b")) == nil, "presun súboru do súrodenca")
    check(TransferGuard.selfProblem(job(.mirror, [root + "/a"], root + "/b", contents: true)) == nil, "zrkadlenie A → B na tom istom disku")
    check(TransferGuard.selfProblem(job(.mirror, [root + "/a"], root + "/b")) == nil, "zrkadlenie priečinka do B")
    check(TransferGuard.selfProblem(job(.move, [root + "/a"], root + "/novy/priecinok")) == nil, "presun do ešte neexistujúceho cieľa")
    check(TransferGuard.selfProblem(job(.copy, [root + "/a"], root + "/a/x", contents: true)) == nil, "kopírovanie obsahu do podpriečinka sa nemaže")
    check(TransferGuard.selfProblem(job(.move, [root + "/a/f"], "srv:/x")) == nil, "server sa nekontroluje")
    // Zrkadlenie z prázdneho zdroja.
    check(TransferGuard.emptySourceProblem(job(.mirror, [root + "/prazdny"], root + "/b", contents: true)) != nil, "zrkadlenie z prázdneho priečinka")
    check(TransferGuard.emptySourceProblem(job(.mirror, [root + "/prazdny"], root + "/b")) != nil, "zrkadlenie prázdneho priečinka")
    check(TransferGuard.emptySourceProblem(job(.mirror, [root + "/a"], root + "/b", contents: true)) == nil, "neprázdny zdroj")
    check(TransferGuard.emptySourceProblem(job(.copy, [root + "/prazdny"], root + "/b")) == nil, "kopírovanie prázdneho priečinka je v poriadku")
    put(root + "/skryty/.x")
    check(TransferGuard.emptySourceProblem(job(.mirror, [root + "/skryty"], root + "/b", contents: true)) == nil, "priečinok len so skrytým súborom nie je prázdny")
    // „..“ za odkazom sa rozkladá fyzicky (nie lexikálne): w/lnk -> w/deep/x, súbor w/deep/a/f.
    #if !os(Windows)
    put(root + "/w/deep/a/f")
    try? fm.createDirectory(atPath: root + "/w/deep/x", withIntermediateDirectories: true)
    try? fm.createDirectory(atPath: root + "/w/a", withIntermediateDirectories: true)
    try? fm.createSymbolicLink(atPath: root + "/w/lnk", withDestinationPath: root + "/w/deep/x")
    check(TransferGuard.physical(root + "/w/lnk/../a").path == root + "/w/deep/a", "physical: .. za odkazom ide do rodiča cieľa \(TransferGuard.physical(root + "/w/lnk/../a"))")
    check(TransferGuard.selfProblem(job(.move, [root + "/w/deep/a/f"], root + "/w/lnk/../a")) != nil, "presun do priečinka zdroja cez ../ za odkazom")
    check(TransferGuard.selfProblem(job(.move, [root + "/w/lnk/../a/f"], root + "/w/deep/a")) != nil, "zdroj cez ../ za odkazom, cieľ je jeho skutočný priečinok")
    check(TransferGuard.selfProblem(job(.move, [root + "/w/lnk/../a/f"], root + "/w/a")) == nil, "zdroj cez ../ za odkazom, cieľ je lexikálny sused: iný priečinok")
    check(TransferGuard.selfProblem(job(.move, [root + "/w/deep/a/f"], root + "/w/a")) == nil, "lexikálne rovnaké meno, ale iný priečinok: povolené")
    check(TransferGuard.selfProblem(job(.mirror, [root + "/w/lnk/../a"], root + "/w/deep/a", contents: true)) != nil, "zrkadlenie cez ../ za odkazom do seba")
    // Visiaci odkaz ako cieľ sa rozloží cez svoj cieľ (priečinok zdroja, ešte neexistuje podpriečinok).
    try? fm.createSymbolicLink(atPath: root + "/w/dang", withDestinationPath: root + "/w/deep/a/novy")
    check(TransferGuard.selfProblem(job(.move, [root + "/w/deep/a"], root + "/w/dang")) != nil, "visiaci odkaz ako cieľ vnútri zdroja")
    check(TransferGuard.selfProblem(job(.move, [root + "/b"], root + "/w/dang")) == nil, "visiaci odkaz ako cieľ mimo zdroja")
    #endif
    // Zrkadlenie zo zdroja, ktorý rsync vidí ako prázdny (.DS_Store, vzory vylúčenia, zoznam preskočených).
    put(root + "/dsonly/.DS_Store")
    check(TransferGuard.emptySourceProblem(job(.mirror, [root + "/dsonly"], root + "/b", contents: true)) != nil, "len .DS_Store je prázdny zdroj")
    do {
        var keep = job(.mirror, [root + "/dsonly"], root + "/b", contents: true); keep.excludeDSStore = false
        check(TransferGuard.emptySourceProblem(keep) == nil, "s .DS_Store ponechaným nie je prázdny")
        put(root + "/pat/a.tmp"); put(root + "/pat/b.tmp"); put(root + "/pat/cache/x")
        var pat = job(.mirror, [root + "/pat"], root + "/b", contents: true)
        pat.excludes = "*.tmp, cache/"
        check(TransferGuard.emptySourceProblem(pat) != nil, "všetko padne pod vzory vylúčenia")
        pat.excludes = "*.tmp"
        check(TransferGuard.emptySourceProblem(pat) == nil, "priečinok cache prežije")
        pat.excludes = "[ab].tmp, cache/"
        check(TransferGuard.emptySourceProblem(pat) != nil, "vzor s [..] pokryje všetko (rsync ho vyhodnotí sám)")
        pat.excludes = "[ab].tmp"
        check(TransferGuard.emptySourceProblem(pat) == nil, "vzor s [..]: priečinok cache prežije")
        pat.excludes = "?.tmp, /cache"
        check(TransferGuard.emptySourceProblem(pat) != nil, "? a ukotvený vzor")
        let list = root + "/skiplist.txt"
        put(list, "a.tmp\nb.tmp\ncache\n")
        var sk = job(.mirror, [root + "/pat"], root + "/b", contents: true); sk.skipListPath = list
        check(TransferGuard.emptySourceProblem(sk) != nil, "zoznam preskočených pokrýva všetko")
        put(list, "a.tmp\n")
        check(TransferGuard.emptySourceProblem(sk) == nil, "zoznam preskočených pokrýva len časť")
        put(root + "/hid/.hidden")
        check(TransferGuard.emptySourceProblem(job(.mirror, [root + "/hid"], root + "/b", contents: true)) == nil, "iný skrytý súbor ako .DS_Store nie je prázdny")
        check(TransferGuard.emptySourceProblem(job(.mirror, [root + "/w/lnk/../a"], root + "/b", contents: true)) == nil, "zdroj cez ../ za odkazom sa číta fyzicky")
    }
    check(RsyncCommand.isToleratedSkipDifference(">f.st...... a b") && !RsyncCommand.isToleratedSkipDifference(">f+++++++++ a")
          && !RsyncCommand.isToleratedSkipDifference("*deleting   a") && !RsyncCommand.isToleratedSkipDifference("cd..t...... d/")
          && RsyncCommand.isToleratedSkipDifference("cLc........ a/lnk -> f1") && !RsyncCommand.isToleratedSkipDifference("cL+++++++++ l"),
          "preskočené rozdiely: zmenený existujúci súbor alebo odkaz, nie chýbajúca položka")
    // Zacyklené odkazy: jeden rozpočet na celé rozloženie (exponenciálny rozbeh visel).
    #if !os(Windows)
    do {
        try? fm.createDirectory(atPath: root + "/lp/d1", withIntermediateDirectories: true)
        put(root + "/lp/s/f")
        try? fm.createSymbolicLink(atPath: root + "/lp/x", withDestinationPath: "d1/../x/../x")
        let t0 = Date()
        check(TransferGuard.physicalLimited(root + "/lp/x/y") == nil, "zacyklený odkaz sa nedá rozložiť")
        check(TransferGuard.selfProblem(job(.move, [root + "/lp/s"], root + "/lp/x/y")) == TransferGuard.unresolvableMessage, "presun na zacyklený cieľ sa odmietne")
        check(TransferGuard.selfProblem(job(.copy, [root + "/lp/s"], root + "/lp/x/y")) == nil, "kopírovanie na zacyklený cieľ nechá rsync zlyhať")
        check(TransferGuard.emptySourceProblem(job(.mirror, [root + "/lp/x"], root + "/b", contents: true)) == TransferGuard.unresolvableMessage, "zrkadlenie zo zacykleného zdroja sa odmietne")
        check(Date().timeIntervalSince(t0) < 1.0, "zacyklené odkazy: rýchlo")
    }
    // Vzory, ktoré vlastné porovnanie nevie vyhodnotiť, rozhoduje rsync sám.
    do {
        put(root + "/ex/ab/f")
        var ex = job(.mirror, [root + "/ex"], root + "/b", contents: true)
        ex.excludes = "a[a-z]"
        check(TransferGuard.emptySourceProblem(ex) != nil, "a[a-z] pokryje jedinú položku")
        ex.excludes = "x[a-z]"
        check(TransferGuard.emptySourceProblem(ex) == nil, "x[a-z] nepokryje nič")
        ex.excludes = ""
        ex.extraArgs = "--exclude=a?"
        check(TransferGuard.emptySourceProblem(ex) != nil, "voľba navyše s filtrom sa uplatní")
        ex.extraArgs = "--exclude a[a-z] --remove-source-files"
        check(RsyncCommand.filterArguments(fromExtra: ex.extraArgs) == ["--exclude", "a[a-z]"], "z voľby navyše len filtre")
        let list = root + "/exskip.txt"
        put(list, "- ab\n")
        var sk = job(.mirror, [root + "/ex"], root + "/b", contents: true); sk.skipListPath = list
        check(TransferGuard.emptySourceProblem(sk) != nil, "zoznam s pravidlom „- “ pokryje položku")
        put(list, "- cache\n")
        check(TransferGuard.emptySourceProblem(sk) == nil, "zoznam s pravidlom „- “ nepokryje položku")
        // Výpis zlyhá (neexistujúci rsync): nevyhodnotiteľný vzor sa berie ako pokrývajúci.
        var ex2 = job(.mirror, [root + "/ex"], root + "/b", contents: true); ex2.excludes = "a[a-z]"
        check(TransferGuard.survivingTopLevelCount(ex2, directory: root + "/ex", tool: RsyncTool(path: "/nonexistent/rsync", version: "?", isModern: false)) == nil, "výpis bez rsyncu vráti nil")
    }
    #endif
    // Dlhý riadok sa reže podľa jednotiek UTF-16, nie podľa grafémov.
    do {
        let long = "e" + String(repeating: "\u{301}", count: 1_000_000)
        let cut = String(decoding: Array(long.utf16.prefix(RsyncJob.maxLineLength)), as: UTF16.self)
        check(cut.utf16.count <= RsyncJob.maxLineLength, "rezanie dlhého riadku podľa UTF-16")
    }
    check(TransferGuard.matchesSimpleExclude("*.tmp", name: "x.tmp", isDir: false, anchoredOK: false)
          && !TransferGuard.matchesSimpleExclude("cache/", name: "cache", isDir: false, anchoredOK: false)
          && !TransferGuard.matchesSimpleExclude("a/b", name: "a", isDir: true, anchoredOK: true), "vzory vylúčenia")
    // Úloha sa nespustí a nič sa nezmení (celá cesta cez RsyncJob.start).
    #if !os(Windows)
    for (mode, src, dst, contents) in [(JobMode.move, root + "/a/f", root + "/link", false), (JobMode.mirror, root + "/prazdny", root + "/b", true)] {
        put(root + "/b/zostane")
        let j = RsyncJob(options: job(mode, [src], dst, contents: contents), tool: RsyncTool.current)
        j.start()
        // Kontroly bežia mimo hlavného vlákna, výsledok príde o chvíľu.
        let limit = Date(timeIntervalSinceNow: 20)
        while j.state.isActive, Date() < limit { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        var refused = false
        if case .failed = j.state { refused = true }
        check(refused && fm.fileExists(atPath: root + "/a/f") && fm.fileExists(atPath: root + "/b/zostane"), "RsyncJob odmietne \(mode)")
        try? fm.removeItem(at: j.logURL)
        try? fm.removeItem(at: j.doneURL)
    }
    // Zrušenie, kým bežia kontroly pred spustením: prenos sa už nespustí.
    do {
        put(root + "/zrusene/f")
        let j = RsyncJob(options: job(.copy, [root + "/zrusene/f"], root + "/zrusene-ciel"), tool: RsyncTool.current)
        var ends = 0
        j.onFinish = { _ in ends += 1 }
        j.start()
        j.cancel()
        let atOnce = j.state == .cancelled
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
        check(atOnce && ends == 1 && j.state == .cancelled && !fm.fileExists(atPath: root + "/zrusene-ciel/f"), "zrušenie počas kontrol pred spustením")
    do {
        // Vlastné parametre: hodnota voľby nie je prepínač.
        func flags(_ text: String) -> String { String(RsyncCommand.extraOptions(text).flatMap(\.flags)) }
        check(flags("-f '- build' -aI --exclude -u -e 'ssh -b' -B 10 -Tdir -vf-Rx") == "faIeBTvf", "prepínače bez hodnôt volieb")
        check(!RsyncCommand.usesBackup("-f '- build'") && !RsyncCommand.usesBackup("--exclude --backup") && RsyncCommand.usesBackup("-ab")
              && RsyncCommand.usesBackup("--backup-dir _v"), "-b len ako prepínač")
        check(!RsyncCommand.usesRelative("-f '- R'") && !RsyncCommand.usesRelative("-f-R") && RsyncCommand.usesRelative("-avR"), "-R len ako prepínač")
        let words = ["-uvf", "- u", "--update", "a \"b\" 'c'", "", "-uB9", "x\\y"]
        check(RsyncCommand.splitArguments(RsyncCommand.joinArguments(words)) == words, "zloženie a rozdelenie parametrov")
        check(RsyncCommand.removing(long: ["--update"], short: ["u"], from: words) == ["-vf", "- u", "a \"b\" 'c'", "", "-B9", "x\\y"], "odobratie -u")
        check(RsyncCommand.filterArguments(fromExtra: "-Cf '- a' -vf-b --filter='+ c' --bwlimit 5") == ["-C", "-f", "- a", "-f", "-b", "--filter=+ c"], "filtre zo zhluku")
        check(TransferGuard.connectionArguments("-ae 'ssh -p 5' --rsync-path=x --exclude --rsh=y") == ["-e", "ssh -p 5", "--rsync-path=x"], "pripojenie zo zhluku")
        var o = JobOptions()
        o.extraArgs = "-vu --ignore-existing --exclude='a b'"
        let taken = RsyncCommand.adoptSkipping(o)
        check(taken.updateOnly == true && taken.ignoreExisting == true && RsyncCommand.splitArguments(taken.extraArgs) == ["-v", "--exclude=a b"], "-u a --ignore-existing ako voľby úlohy")
        o.extraArgs = "--exclude -u  -v"
        check(RsyncCommand.adoptSkipping(o) == o, "hodnota -u sa neberie")

        // Výpis zdroja.
        let list = "drwxr-xr-x          4,096 2026/12/29 20:36:07 .\nlrwxr-xr-x 1 2026/12/29 20:36:07 a -> b\nprw-r--r--              2026/12/29 20:36:07 p\n"
        let items = TransferGuard.parseList(list + "lrwxr-xr-x 1 2026/12/29 20:36:07 x -> y -> z\n") ?? []
        check(items.map(\.path) == ["", "a", "p", "x"] && items[3].unclear && items[3].candidates == ["x", "x -> y"], "výpis zdroja")
        check(TransferGuard.parseList(list + "???\n") == nil, "neznámy riadok výpisu")
        check(TransferGuard.caseTwins(TransferGuard.parseList("-rw-r--r-- 1 2026/12/29 20:36:07 A/f\n-rw-r--r-- 1 2026/12/29 20:36:07 a/f\n") ?? []) != nil
              && TransferGuard.caseTwins(items) == nil, "mená líšiace sa veľkosťou písmen")
        check(TransferGuard.onlyReadErrors("rsync: [sender] opendir \"/a\" failed: Permission denied (13)\nrsync error: some files/attrs were not transferred (code 23)\n")
              && !TransferGuard.onlyReadErrors("rsync: something else\nrsync error: some files/attrs were not transferred (code 23)\n")
              && !TransferGuard.onlyReadErrors(""), "chyby čítania zdroja")

        // openrsync: len obyčajné kopírovanie a overenie.
        var simple = JobOptions()
        simple.extraArgs = "-v --exclude '-u' -f '- b'"
        var refused: [JobOptions] = ["-u", "-ab", "--update", "--ignore-existing", "--existing", "--remove-source-files", "--delete",
                                     "--delete-after", "--del", "--link-dest=../x", "--backup-dir=_v"].map {
            var o = JobOptions()
            o.extraArgs = $0
            return o
        }
        for change: (inout JobOptions) -> Void in [{ $0.mode = .move }, { $0.mode = .mirror }, { $0.ignoreExisting = true },
                                                   { $0.updateOnly = true }, { $0.skippedByAnswer = true }, { $0.backupDir = "_v/x" },
                                                   { $0.linkDest = "../x" }] {
            var o = JobOptions()
            change(&o)
            refused.append(o)
        }
        var checking = JobOptions()
        checking.mode = .verify
        check(ServerRsync.isPlainCopy(simple) && ServerRsync.isPlainCopy(checking) && !refused.contains(where: ServerRsync.isPlainCopy),
              "openrsync: len obyčajné kopírovanie")

        // Atribúty: -E je len pre openrsync, v GNU rsync znamená niečo iné.
        func option(_ version: String, _ modern: Bool) -> String? { RsyncTool(path: "rsync", version: version, isModern: modern).xattrOption }
        check(option("3.5.2", true) == "-X" && option("3.0.9", false) == "-X" && option("2.6.9", false) == nil
              && option("openrsync (2.6.9)", false) == "-E", "voľba pre rozšírené atribúty")
    }
    do {
        // openrsync: miestny prenos s druhou polovicou z tej istej cesty; na server sa žiadna voľba nepridáva.
        let apple = RsyncTool(path: "/usr/bin/rsync", version: "openrsync (2.6.9)", isModern: false)
        let brew = RsyncTool(path: "/opt/homebrew/bin/rsync", version: "3.5.2", isModern: true)
        var o = JobOptions()
        o.sources = ["/a"]
        o.destination = "/b"
        let local = RsyncCommand.openrsyncArguments(options: o, tool: apple)
        let modern = RsyncCommand.openrsyncArguments(options: o, tool: brew)
        o.destination = "user@server:/b"
        check(local == ["--rsync-path=/usr/bin/rsync"] && modern.isEmpty
              && RsyncCommand.openrsyncArguments(options: o, tool: apple).isEmpty,
              "openrsync: rovnaký rsync na oboch stranách miestneho prenosu")
    }
        try? fm.removeItem(at: j.logURL)
        try? fm.removeItem(at: j.doneURL)
    }
    #if !os(Windows)   // symbolický odkaz tam bez práv nevznikne
    do {
        // Čo v cieli stojí na mieste priečinka zo zdroja, sa pred verziami skopíruje bokom (cieľ sa nemení).
        let s = root + "/verzie-zdroj/Z", d = root + "/verzie-ciel"
        for folder in [s + "/subor", s + "/odkaz", s + "/dalej/vnutri", s + "/zamknuty/x", d + "/Z/dalej", d + "/Z/zamknuty"] {
            try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        }
        put(d + "/Z/subor", "stare")
        try? fm.createSymbolicLink(atPath: d + "/Z/odkaz", withDestinationPath: "/etc/hosts")
        put(d + "/Z/dalej/vnutri", "stare2")
        put(d + "/Z/zamknuty/x", "stare3")
        try? fm.setAttributes([.posixPermissions: 0], ofItemAtPath: s + "/zamknuty")
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: s + "/zamknuty") }
        var o = JobOptions()
        o.sources = [s, s]   // to isté miesto dvakrát sa uloží raz
        o.destination = d
        o.backupDir = "_verzie/2026-01-01_1000"
        let holding = d + "/_verzie/2026-01-01_1000-povodne", versions = d + "/_verzie/2026-01-01_1000/Z/"
        func text(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }
        // Root vypíše aj zamknutý priečinok.
        let listable = (try? fm.contentsOfDirectory(atPath: s + "/zamknuty")) != nil
        let kept = try? VersionRuns.keepBlockers(o)
        check(kept?.items.count == (listable ? 4 : 3) && text(holding + "/Z/subor") == "stare"
              && (try? fm.destinationOfSymbolicLink(atPath: holding + "/Z/odkaz")) == "/etc/hosts"
              && text(holding + "/Z/dalej/vnutri") == "stare2" && text(d + "/Z/subor") == "stare"
              && !fm.fileExists(atPath: d + "/_verzie/2026-01-01_1000"), "kópia toho, čo stojí na mieste priečinka (verzie na FAT)")
        // Nezmenené originály: kópie aj priečinky na ne zmiznú.
        if let kept { _ = VersionRuns.settle(kept) }
        check(!fm.fileExists(atPath: d + "/_verzie") && text(d + "/Z/subor") == "stare", "po prenose sa nepotrebné kópie zmažú")
        // Zmenené originály: kópie idú medzi verzie a nič tam neprepíšu.
        let second = try? VersionRuns.keepBlockers(o)
        try? fm.removeItem(atPath: d + "/Z/subor")
        try? fm.removeItem(atPath: d + "/Z/dalej/vnutri")
        put(versions + "dalej/vnutri", "od rsyncu")
        if let second { _ = VersionRuns.settle(second) }
        check(text(versions + "subor") == "stare" && text(versions + "dalej/vnutri") == "od rsyncu"
              && text(versions + "dalej/vnutri (pôvodný)") == "stare2" && !fm.fileExists(atPath: holding),
              "po prenose sa kópie zmenených položiek presunú medzi verzie")
        // Zrušenie pred prvým zápisom nič nevytvorí.
        let stop = VersionRuns.KeepStop()
        let writing = stop.stop()
        check(!writing && (try? VersionRuns.keepBlockers(o, stop: stop)) == nil && !fm.fileExists(atPath: holding), "zrušenie prechodu pred verziami")
    }
    #endif
    // Rozdiel, ktorý rsync vypíše tesne pred koncom, sa nesmie stratiť: kúsok je prečítaný, ale ešte nezaradený, keď proces skončí.
    do {
        let fake = root + "/rsync-falosny"
        put(fake, "#!/bin/sh\nprintf '>fcst...... f\\n'\nsleep 0.2\nexit 0\n")
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake)
        OrderedPipe.testDelay = 0.6
        defer { OrderedPipe.testDelay = 0 }
        for mode in [JobMode.verify, .move] {
            let target = root + "/overenie"
            try? fm.createDirectory(atPath: target, withIntermediateDirectories: true)
            let j = RsyncJob(options: job(mode, [root + "/a/f"], target, contents: false), tool: RsyncTool(path: fake, version: "3.2.0", isModern: true))
            j.start()
            let limit = Date().addingTimeInterval(20)
            func ended() -> Bool { if case .succeeded = j.state { return true }; if case .failed = j.state { return true }; return false }
            while !ended(), Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            var failedJob = false
            if case .failed = j.state { failedJob = true }
            check(ended() && j.differenceCount == 1 && failedJob == (mode == .move) && fm.fileExists(atPath: root + "/a/f"),
                  "rozdiel vypísaný tesne pred koncom rsyncu sa nestratí (\(mode)): \(j.statusText)")
            try? fm.removeItem(at: j.logURL)
            try? fm.removeItem(at: j.doneURL)
        }
    }
    // Stráž zaseknutého prenosu: rozhodovanie bez procesov.
    do {
        var g = StallGuard(limit: 600)
        func add(_ elapsed: Double = 30, output: Bool = false, cpu: Double = 0, written: UInt64 = 0, waiting: Bool = false) -> Bool {
            g.add(elapsed: elapsed, output: output, cpu: cpu, written: written, waiting: waiting)
        }
        func almost() { g = StallGuard(limit: 600); for _ in 0..<19 { _ = add() } }
        almost()
        check(g.interval == 30 && g.quiet == 570 && add() && add(), "stráž: 10 minút ticha je zaseknutie")
        almost(); check(!add(output: true) && g.quiet == 0, "stráž: výstup počíta odznova")
        almost(); check(!add(cpu: 0.05), "stráž: čas CPU počíta odznova")
        almost(); check(add(cpu: 0.01), "stráž: keepalive nie je činnosť")
        almost(); check(!add(written: 1), "stráž: zápis počíta odznova")
        almost(); check(!add(waiting: true), "stráž: pozastavenie a heslo sa nepočítajú")
        almost(); check(!add(3600) && g.quiet == 0, "stráž: spánok Macu sa nepočíta")
    }
    #if os(macOS)
    // Falošný rsync, ktorý nič nerobí (alebo áno), s krátkym limitom.
    do {
        UserDefaults.standard.register(defaults: ["stallLimit": 2.0])
        defer { UserDefaults.standard.register(defaults: ["stallLimit": 0.0]) }
        let fake = root + "/rsync-zaseknuty", target = root + "/straz"
        try? fm.createDirectory(atPath: target, withIntermediateDirectories: true)
        func run(_ body: String, source: String = "selftest@stall.invalid:/x", unattended: Bool = false,
                 _ steps: (RsyncJob) -> Void) {
            put(fake, "#!/bin/sh\n\(body)\n")
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake)
            var options = job(.move, [source], target, contents: false)
            options.verifyAfter = false
            let j = RsyncJob(options: options, tool: RsyncTool(path: fake, version: "3.2.0", isModern: true))
            j.unattended = unattended
            j.start()
            steps(j)
            j.cancel()
            let limit = Date().addingTimeInterval(20)
            while j.state.isActive, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            check(!j.state.isActive && !j.stalled, "stráž: úloha sa dá ukončiť \(j.statusText)")
            try? fm.removeItem(at: j.logURL)
            try? fm.removeItem(at: j.doneURL)
        }
        func wait(_ seconds: Double, until done: () -> Bool = { false }) {
            let limit = Date().addingTimeInterval(seconds)
            while !done(), Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        }
        run("exec sleep 600", unattended: true) { j in
            wait(20) { !j.state.isActive }
            var reason = ""
            if case .failed(let message) = j.state { reason = message }
            check(reason.contains(L("Prenos už 2 hodiny nič nerobil, preto sa zastavil. Čo sa nestihlo preniesť, ostalo v zdroji alebo v dočasnom priečinku uvedenom v zázname.")),
                  "stráž: bez dozoru skončí chybou \(j.statusText)")
        }
        // SIGTERM ignorovaný: po 10 sekundách natvrdo.
        run("trap '' TERM\nexec sleep 600", unattended: true) { j in
            wait(30) { !j.state.isActive }
            if case .failed = j.state {} else { check(false, "stráž: rsync bez reakcie na SIGTERM \(j.statusText)") }
        }
        run("sleep 6\necho f\nexec sleep 600") { j in
            wait(5.5) { j.stalled }
            check(j.stalled && j.state == .running && j.statusText == L("Prenos už 10 minút nič nerobí."), "stráž: v okne upozorní a nezastaví \(j.statusText)")
            wait(5) { !j.stalled }
            check(!j.stalled && j.state == .running, "stráž: po výstupe upozornenie zmizne")
        }
        run("exec sleep 600") { j in
            wait(0.5)   // rsync sa spúšťa až po kontrolách mimo hlavného vlákna
            j.togglePause()
            wait(5) { j.stalled }
            check(!j.stalled && j.state == .paused, "stráž: pozastavený prenos sa nepočíta \(j.statusText)")
        }
        run("while :; do :; done") { j in
            wait(5) { j.stalled }
            check(!j.stalled, "stráž: rsync, ktorý počíta, nie je zaseknutý")
        }
        put(root + "/straz-zdroj/f", "x")
        run("exec sleep 600", source: root + "/straz-zdroj/f", unattended: true) { j in
            wait(5) { !j.state.isActive }
            check(j.state == .running && !j.stalled, "stráž: miestny prenos sa nestráži \(j.statusText)")
        }
    }
    #endif

    // Windows: prostredie MSYS2 zlyhá pri štarte sh (kód 256) – fáza sa zopakuje; po výstupe rsyncu, pri inej chybe a po zrušení nie.
    do {
        RsyncJob.launchFailureStatus = 99
        defer { RsyncJob.launchFailureStatus = 256 }
        let fatal = "echo '  0 [main] sh (1) C:/x/sh.exe: *** fatal error - add_item (\"x\", \"/\", ...) failed, errno 1' >&2"
        // (zlyhaní, výpis pred zlyhaním, chyba, zrušiť po prvom, očakávaných spustení, úspech)
        for (label, failures, before, error, cancel, runs, succeeds) in [
            ("dvakrát zlyhá a potom prejde", 2, ":", fatal, false, 3, true), ("zlyhá stále", 99, ":", fatal, false, 4, false),
            ("zlyhá až po výstupe", 99, "echo f", fatal, false, 1, false), ("iná chyba", 99, ":", "echo 'rsync: x' >&2", false, 1, false),
            ("zrušenie počas čakania", 99, ":", fatal, true, 1, false)] {
            let fake = root + "/rsync-start", count = root + "/rsync-start.pocet", target = root + "/start"
            put(count, "")
            put(fake, "#!/bin/sh\necho x >> '\(count)'\nif [ $(wc -l < '\(count)') -le \(failures) ]; then \(before); \(error); exit 99; fi\nexit 0\n")
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake)
            try? fm.createDirectory(atPath: target, withIntermediateDirectories: true)
            var options = job(.copy, [root + "/a/f"], target, contents: false)
            options.verifyAfter = false
            let j = RsyncJob(options: options, tool: RsyncTool(path: fake, version: "3.2.0", isModern: true))
            RsyncJob.launchRetryDelay = cancel ? 2 : 0.3   // zrušenie musí stihnúť prísť skôr aj na pomalom počítači
            defer { RsyncJob.launchRetryDelay = 0.3 }
            func started() -> Int { ((try? String(contentsOfFile: count, encoding: .utf8)) ?? "").filter { $0 == "x" }.count }
            j.start()
            let limit = Date().addingTimeInterval(20)
            while j.state.isActive, Date() < limit {
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
                if cancel, started() == 1 { RunLoop.main.run(until: Date().addingTimeInterval(0.15)); j.cancel() }
            }
            RunLoop.main.run(until: Date().addingTimeInterval(cancel ? 2.5 : 0))
            var ok = false, reason = ""
            if case .succeeded = j.state { ok = true }
            if case .failed(let message) = j.state { reason = message }
            check(ok == succeeds && started() == runs && (runs < 4 || reason.contains("add_item")),
                  "štart rsyncu na Windowse: \(label) – spustení \(started()), \(j.statusText)")
            try? fm.removeItem(at: j.logURL)
            try? fm.removeItem(at: j.doneURL)
        }
    }
    #endif

    // „Preskočiť“ pri priamo označenom súbore: platí aj pre rsync v macOS, ktorý vzor „/názov“ na súbor z príkazu nepoužije;
    // rovnomenný súbor v označenom priečinku sa prenesie. Potom všetko preskočené: nič sa neprepíše ani nezmaže.
    do {
        var tools = [RsyncTool.current]
        #if os(macOS)
        if tools[0].path != "/usr/bin/rsync" { tools.append(RsyncTool(path: "/usr/bin/rsync", version: "openrsync", isModern: false)) }
        if let bundled = RsyncTool.bundledPath, bundled != tools[0].path { tools.append(RsyncTool(path: bundled, version: "3", isModern: true)) }
        #endif
        let names: [String] = Platform.isWindows ? ["b.bin"] : ["b.bin", "b*[1] x.bin", "č\\d.bin"]
        for (index, tool) in tools.enumerated() {
            for (number, name) in names.enumerated() {
                let from = root + "/preskoc\(index)\(number)", to = from + "-ciel"
                put(from + "/" + name, "nový"); put(from + "/p/" + name, "nový"); put(from + "/iny", "nový")
                put(to + "/" + name, "pôvodný obsah"); put(to + "/p/" + name, "pôvodný obsah")
                func text(_ path: String) -> String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "-" }
                for (sources, move) in [([name, "p", "iny"], false), ([name], false), ([name], true)] {
                    var o = job(move ? .move : .copy, sources.map { from + "/" + $0 }, to, contents: false)
                    o.skipListPath = OverwriteCheck.writeExcludes([name])
                    let j = RsyncJob(options: o, tool: tool)
                    j.start()
                    let limit = Date().addingTimeInterval(30)
                    while j.state.isActive, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
                    check(text(to + "/" + name) == "pôvodný obsah" && text(from + "/" + name) == "nový"
                            && (sources.count == 1 || (text(to + "/p/" + name) == "nový" && text(to + "/iny") == "nový")),
                          "preskočený označený súbor \(name) ostane (\(tool.isModern ? "rsync 3" : tool.version), \(sources.count) zdrojov\(move ? ", presun" : "")): \(j.statusText)")
                    try? fm.removeItem(at: j.logURL)
                    try? fm.removeItem(at: j.doneURL)
                }
            }
        }
    }

    do {
        // Zoznam menuje súbor v inom označenom priečinku; zdroj s rovnakou celou cestou sa preto vynechať nesmie.
        var o = job(.copy, ["srv:backup/report.txt", "srv:backup/backup"], "/ciel", contents: false)
        o.skipListPath = OverwriteCheck.writeExcludes(["backup/report.txt"])
        check(RsyncCommand.withoutSkippedSources(o).options.sources == o.sources, "preskočenie: súbor s cestou ako položka v priečinku sa nevynechá")
        o.extraArgs = "-R"
        check(RsyncCommand.withoutSkippedSources(o).options.sources == ["srv:backup/backup"], "preskočenie: s -R sa súbor volá celou cestou")
        o.extraArgs = ""
        o.skipListPath = OverwriteCheck.writeExcludes(["report.txt"])
        check(RsyncCommand.withoutSkippedSources(o).options.sources == ["srv:backup/backup"], "preskočenie: označený súbor zo servera")
        o.sources.removeLast()
        check(RsyncCommand.withoutSkippedSources(o).nothingLeft, "preskočenie: všetko označené je preskočené")
    }

    // Skutočný prenos prerušený uprostred súboru: v cieli neostane dočasný súbor rsyncu (Windows ho nechával) a s „preskočiť
    // existujúce“ ani odseknutý súbor, ktorý by pokračovanie preskočilo.
    do {
        let tool = RsyncTool.detect()
        let source = root + "/prerusenie"
        put(source + "/a.bin", String(repeating: "0123456789abcdef", count: 1 << 18))   // 4 MB
        put(source + "/b.bin", String(repeating: "fedcba9876543210", count: 1 << 18))
        for (label, skipExisting, cancel) in [("vynechanie zdroja", false, false), ("preskočiť existujúce", true, false), ("zrušenie", false, true)] {
            let target = root + "/prerusenie-ciel"
            try? fm.removeItem(atPath: target)
            try? fm.createDirectory(atPath: target, withIntermediateDirectories: true)
            var options = job(.copy, [source + "/a.bin", source + "/b.bin"], target)
            options.verifyAfter = false
            options.bwlimitMB = 1
            if skipExisting { options.ignoreExisting = true }
            let j = RsyncJob(options: options, tool: tool)
            func names() -> [String] { ((try? fm.contentsOfDirectory(atPath: target)) ?? []).sorted() }
            func hidden() -> [String] { names().filter { $0.hasPrefix(".") } }
            j.start()
            var limit = Date().addingTimeInterval(20)
            while j.state.isActive, Date() < limit {   // kým rsync nepíše do dočasného súboru
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
                let size = hidden().first.flatMap { (try? fm.attributesOfItem(atPath: target + "/" + $0))?[.size] as? NSNumber }?.intValue ?? 0
                if size > 0 { break }
            }
            check(j.state.isActive && !hidden().isEmpty, "prerušenie (\(label)): prenos beží a píše dočasný súbor – \(names()) \(j.statusText)")
            if cancel { j.cancel(); j.cancel() } else { j.setSpeedLimit(0); j.skip(source: source + "/b.bin") }
            limit = Date().addingTimeInterval(20)
            while j.state.isActive, Date() < limit { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            check(hidden().isEmpty, "prerušenie (\(label)): v cieli neostal dočasný súbor – \(names())")
            if cancel {
                if case .cancelled = j.state {} else { check(false, "prerušenie (\(label)): \(j.statusText)") }
            } else {
                var ok = false
                if case .succeeded = j.state { ok = true }
                check(ok && names() == ["a.bin"] && fm.contentsEqual(atPath: source + "/a.bin", andPath: target + "/a.bin"),
                      "prerušenie (\(label)): súbor je celý – \(names()) \(j.statusText)")
            }
            try? fm.removeItem(at: j.logURL)
            try? fm.removeItem(at: j.doneURL)
        }
    }

    // Presun cez ssh+tar maže len to, čo sa archivovalo a nezmenilo.
    do {
        let top = root + "/top"
        put(top + "/a", "aaaaa"); put(top + "/b", "bbbbb"); put(top + "/s", String(repeating: "s", count: 2000))
        put(top + "/n/x", "xx")
        try? fm.createDirectory(atPath: top + "/sub", withIntermediateDirectories: true)
        #if !os(Windows)
        mkfifo(top + "/fifo", 0o600)
        #endif
        let log = ArchiveLog()
        var grown = false
        let writer = TarWriter(excludes: [], write: { data in
            // Hlavička súboru „s“: predĺžiť ho skôr, než sa začne čítať (veľkosť v hlavičke už platí).
            if data.count == 512, !grown, String(decoding: data.prefix(5), as: UTF8.self) == "top/s" {
                grown = true
                if let h = FileHandle(forWritingAtPath: top + "/s") { h.seekToEndOfFile(); h.write(Data("viac".utf8)); try? h.close() }
            }
        }, log: log)
        try? writer.archive(TarWriter.roots([top], contentsOnly: false))
        check(grown && log.entries.contains { $0.path == top + "/s" && !$0.stable }, "súbor meniaci sa počas čítania je nestabilný")
        // Súbor, ktorý sa počas čítania skráti: chyba s jeho menom, nie doplnenie nulami.
        let short = root + "/skratit/s"
        put(short, String(repeating: "s", count: 3 << 20))
        var message = ""
        do {
            try TarWriter(excludes: [], write: { data in
                if data.count == 512, let h = FileHandle(forWritingAtPath: short) { try? h.truncate(atOffset: 10); try? h.close() }
            }).archive([(short, "s")])
        } catch { message = error.localizedDescription }
        check(message.contains(short), "súbor skrátený počas čítania zastaví prenos a menuje sa (\(message))")
        // Po archivovaní: b narástol, vznikol nový súbor.
        if let h = FileHandle(forWritingAtPath: top + "/b") { h.seekToEndOfFile(); h.write(Data("viac".utf8)); try? h.close() }
        put(top + "/novy.txt")
        let removal = SSHCopy.removeLocal([top], contentsOnly: false, log: log, dropJunk: false)
        check(removal != nil, "presun s kýmsi zmeneným skončí chybou")
        check(!fm.fileExists(atPath: top + "/a"), "nezmenený súbor sa zmazal")
        check(!fm.fileExists(atPath: top + "/n") && !fm.fileExists(atPath: top + "/sub"), "prázdne priečinky po zmazaní zmizli")
        check(fm.fileExists(atPath: top + "/b"), "zmenený súbor ostal")
        check(fm.fileExists(atPath: top + "/s"), "súbor, ktorý sa menil počas čítania, ostal")
        check(fm.fileExists(atPath: top + "/novy.txt"), "nový súbor ostal")
        #if !os(Windows)
        check(fm.fileExists(atPath: top + "/fifo"), "rúra sa neprenášala, ostala")
        #endif
        check(fm.fileExists(atPath: top), "priečinok s ponechanými súbormi ostal")
        // Nič sa nemenilo: zmizne všetko, aj koreň.
        let clean = root + "/clean"
        put(clean + "/p/q.txt", "q"); put(clean + "/r.txt", "r")
        let log2 = ArchiveLog()
        try? TarWriter(excludes: [], write: { _ in }, log: log2).archive(TarWriter.roots([clean], contentsOnly: false))
        check(SSHCopy.removeLocal([clean], contentsOnly: false, log: log2, dropJunk: false) == nil && !fm.fileExists(atPath: clean), "nezmenený strom sa zmazal celý")
        // Len obsah priečinka: koreň ostane.
        put(root + "/obsah/m.txt", "m")
        let log3 = ArchiveLog()
        try? TarWriter(excludes: [], write: { _ in }, log: log3).archive(TarWriter.roots([root + "/obsah"], contentsOnly: true))
        check(SSHCopy.removeLocal([root + "/obsah"], contentsOnly: true, log: log3, dropJunk: false) == nil
              && fm.fileExists(atPath: root + "/obsah") && !fm.fileExists(atPath: root + "/obsah/m.txt"), "obsah priečinka sa zmazal, priečinok ostal")
    }
    // Zrušenie uprostred presunu na miesto: skončí medzi dvoma celými súbormi, dočasný priečinok zmizne.
    do {
        let dst = root + "/stop-dst"
        for i in 0..<10 { put(dst + "/d/f\(i)", "staré") }
        let staging = Staging(destination: dst, names: ["d"])
        _ = staging.create()
        for i in 0..<10 { put(staging.folder + "/d/f\(i)", "nové") }
        var asked = 0
        let error = staging.finish(true, stop: { asked += 1; return asked > 4 })
        let texts = (0..<10).compactMap { try? String(contentsOfFile: dst + "/d/f\($0)", encoding: .utf8) }
        check(error == nil && texts.count == 10 && texts.filter { $0 == "nové" }.count == 3 && texts.filter { $0 == "staré" }.count == 7
              && !fm.fileExists(atPath: staging.folder), "zrušenie počas presunu na miesto skončí na celom súbore")
    }
    check(SSHCopy.unchanged("4 100", size: 4, stored: 100, sent: 100) && SSHCopy.unchanged("4 101", size: 4, stored: 102, sent: 101)
          && SSHCopy.unchanged("4 102", size: 4, stored: 102, sent: nil) && !SSHCopy.unchanged("4 103", size: 4, stored: 102, sent: 101)
          && !SSHCopy.unchanged("5 101", size: 4, stored: 102, sent: 101) && !SSHCopy.unchanged("4 90", size: 4, stored: 102, sent: 90),
          "čas zaokrúhlený diskom nie je zmena, iný čas na serveri áno")
    check(!SSHCopy.unchanged("4 1", size: 4, stored: .max, sent: .min) && !SSHCopy.unchanged("4 1", size: 4, stored: .min, sent: .max)
          && !SSHCopy.unchanged("4 1", size: 4, stored: 0, sent: .min), "nezmyselné časy zo servera nezhodia appku")
    // Veľa ponechaných položiek: vyhodnotenie nesmie rásť so štvorcom ich počtu.
    do {
        let dir = root + "/vela"
        put(dir + "/x/y", "y")
        let log4 = ArchiveLog()
        for i in 0..<20000 { log4.entries.append(.init(path: dir + "/subor\(i % 2)", name: "rovnaké", kind: .file)) }
        for _ in 0..<20000 { log4.entries.append(.init(path: dir + "/x", name: "x", kind: .directory)) }
        let start = Date()
        let message = SSHCopy.removeLocal([dir], contentsOnly: false, log: log4, dropJunk: false)
        check(message != nil && fm.fileExists(atPath: dir + "/x/y") && Date().timeIntervalSince(start) < 20, "veľa ponechaných položiek sa vyhodnotí rýchlo")
    }
    // Ani ukladanie zo sťahovania: veľký zoznam už prenesených sa pri ďalšom súbore nesmie kopírovať.
    do {
        let dst = root + "/vela-dst"
        try? fm.createDirectory(atPath: dst + "/d", withIntermediateDirectories: true)
        let staging = Staging(destination: dst, names: ["d"])
        _ = staging.create()
        for i in 0..<1000 { put(staging.folder + "/d/f\(i)", "x") }
        for i in 0..<1_000_000 { staging.log.items["ine/\(i)"] = .init(kind: .file, size: 0, mtime: 0, link: "") }
        let start = Date()
        let error = staging.finish(true)
        check(error == nil && staging.log.items.count == 1_001_001 && Date().timeIntervalSince(start) < 3, "ukladanie veľa súborov je lineárne")
    }
    check(SSHCopy.foldedName("Σ") == SSHCopy.foldedName("ς") && SSHCopy.foldedName("σ") == SSHCopy.foldedName("ς")
          && SSHCopy.foldedName("A\u{301}") == SSHCopy.foldedName("á"), "mená sa porovnávajú ako na disku")
    check(Staging.unquote("a\\303\\241\\nb\\\\") == "aá\nb\\", "meno z hlásenia tar")
    for (path, expected) in [("~//etc/x", "etc/x"), ("~///", "."), ("~/", "."), ("~", "."), ("~/../x", "../x"), ("~/a//b", "a//b"),
                             ("~user/x", "~user/x"), ("/etc/x", "/etc/x")] {
        check(SSHCopy.remotePath(path) == expected, "cesta na serveri \(path) → \(SSHCopy.remotePath(path))")
    }
    for path in ["~///", "~/", "~", "~/../x", "~/./", "~/.", "~//..", ".", "/"] {
        check(RsyncJob.remotePrune(path, contentsOnly: false) == nil && RsyncJob.remotePrune(path, contentsOnly: true) == nil,
              "po presune sa na serveri neupratuje \(path)")
    }
    check(RsyncJob.remotePrune("~//etc/x", contentsOnly: false)?.contains("find './etc/x' -depth") == true, "~//etc/x ostáva v domovskom priečinku")
    check(SSHCopy.isUnsafeRemoteRoot("") && SSHCopy.isUnsafeRemoteRoot("/") && SSHCopy.isUnsafeRemoteRoot(".")
          && SSHCopy.isUnsafeRemoteRoot("~") && SSHCopy.isUnsafeRemoteRoot("..") && SSHCopy.isUnsafeRemoteRoot("a/../..")
          && SSHCopy.isUnsafeRemoteRoot("//") && SSHCopy.isUnsafeRemoteRoot("x/."), "nebezpečné koreňové cesty na serveri")
    check(!SSHCopy.isUnsafeRemoteRoot("/srv/data") && !SSHCopy.isUnsafeRemoteRoot("data/") && !SSHCopy.isUnsafeRemoteRoot("~/x") && !SSHCopy.isUnsafeRemoteRoot("a..b"),
          "bežné cesty na serveri")
    var ssh = job(.move, ["srv:"], root + "/dl"); ssh.viaSSH = true
    if case .failure = SSHCopy.plan(ssh) {} else { check(false, "presun z koreňa domovského priečinka servera sa odmietne") }
    ssh.sources = ["srv:/"]
    if case .failure = SSHCopy.plan(ssh) {} else { check(false, "presun z koreňa servera sa odmietne") }
    ssh.sources = ["srv:/srv/data"]
    if case .success = SSHCopy.plan(ssh) {} else { check(false, "bežný presun zo servera sa pripraví") }

    // Zoznam z porovnania neprepustí nepriateľské cesty.
    check(FolderCompare.writeList(["/etc/passwd", "../x", "a/../../b", ""]) == nil, "zoznam: len nebezpečné cesty")
    if let list = FolderCompare.writeList(["/etc/passwd", "ok/f.txt", "..", "d/z"]) {
        let text = (try? String(contentsOfFile: list, encoding: .utf8)) ?? ""
        check(text == "./ok/f.txt\n./d/z\n", "zoznam: bezpečné cesty ostanú, ostatné vypadnú")
        try? fm.removeItem(atPath: list)
    } else { check(false, "zoznam sa nezapísal") }

    // Označenie „overené“ len pri úplnom overení.
    var plain = job(.copy, ["/a"], "/b")
    check(RsyncCommand.verifyCoversEverything(plain), "overenie bez preskakovania je úplné")
    plain.ignoreExisting = true
    check(!RsyncCommand.verifyCoversEverything(plain), "--ignore-existing: overenie nie je úplné")
    plain.ignoreExisting = nil; plain.updateOnly = true
    check(!RsyncCommand.verifyCoversEverything(plain), "--update: overenie nie je úplné")
    plain.updateOnly = nil; plain.skipListPath = "/x"
    check(RsyncCommand.verifyCoversEverything(plain), "zoznam preskočených: overenie je úplné (tie súbory sa neprenášali)")
    check(RsyncCommand.isMissingInDestination(">f+++++++++ a b") && !RsyncCommand.isMissingInDestination(">fc........ a+++b"),
          "overenie: chýbajúci súbor sa odlíši od zmeneného")
    plain.skipListPath = nil; plain.ignoreExisting = true
    check(!RsyncCommand.arguments(phase: .verify, options: plain, tool: RsyncTool.current).contains("--ignore-existing"),
          "overenie nedostane --ignore-existing")

    try? fm.removeItem(atPath: base)
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}

if modeFlag("--pair-selftest") != nil {
    let failures = RemotePair.selfTest()
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}

#if os(macOS)
var wipeSignalSources: [DispatchSourceSignal] = []
#endif
// Vymazanie celého USB kľúča / karty / externého disku (macOS; Linux a Windows to robí linux/rsc_wipe.py):
//   --timemachine-selftest                       Time Machine: čítanie tmutil, zhoda cieľa, stav, správy
//   --wipe-selftest                              pravidlá výberu zariadení bez skutočných zariadení
//   --wipe-list                                  JSON: zariadenia, ktoré sa dajú vymazať (+ odmietnuté s dôvodom)
//   --wipe-device <diskN> <exfat|fat32> <meno> <odtlačok> [--method format|overwrite]
//                                                prepíše (overwrite, predvolené) a naformátuje, alebo len naformátuje (format);
//                                                odtlačok z --wipe-list musí sedieť
#if os(macOS)
// Prepis reči (whisper, ak je nainštalovaný): --transcribe <súbor>…  → JSON {"made": […]} alebo {"error": "…"}
if let flag = modeFlag("--transcribe") {
    let files = Array(CommandLine.arguments.dropFirst(flag + 1)).filter { !$0.hasPrefix("-") }
    var object: [String: Any] = [:]
    do { object["made"] = try Whisper.transcribe(files) } catch { object["error"] = error.localizedDescription }
    if let data = try? JSONSerialization.data(withJSONObject: object) { FileHandle.standardOutput.write(data + Data("\n".utf8)) }
    exit(object["error"] == nil ? 0 : 1)
}
if modeFlag("--aiplan-selftest") != nil {
    var failures = AIPlan.selfTest() + FileList.selfTest() + WhisperSettingsPane.selfTest()
    // Mená mimo prekladaných viet majú úvodzovky jazyka okna (rovnaké ako v linux/rscc.py a v okne Qt).
    let quotes = ["sk": "\u{201E}a\u{201C}", "cs": "\u{201E}a\u{201C}", "pl": "\u{201E}a\u{201D}", "en": "\u{201C}a\u{201D}", "es": "«a»", "fr": "«\u{A0}a\u{A0}»"]
    for code in Lang.codes where quoted("a", language: code) != quotes[code] { failures.append("úvodzovky v jazyku \(code)") }
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}
if modeFlag("--timemachine-selftest") != nil {
    let failures = TimeMachine.selfTest()
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}
if modeFlag("--wipe-selftest") != nil {
    let failures = DeviceWipe.selfTest()
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}
if modeFlag("--wipe-list") != nil {
    let found = DeviceWipe.devices()
    let list: [[String: Any]] = found.ok.map { d in
        ["id": d.id, "title": d.title, "media": d.media, "bus": d.bus, "size": d.size, "large": d.large, "serial": d.serial,
         "identity": RemotePair.sha256Hex(Data(d.identity.utf8)),
         "partitions": d.partitions.map { ["id": $0.id, "name": $0.name, "mountPoint": $0.mountPoint, "size": $0.size] }]
    }
    let object: [String: Any] = ["devices": list, "refused": found.refused.map { ["name": $0.0, "reason": $0.1] }]
    if let data = try? JSONSerialization.data(withJSONObject: object) { FileHandle.standardOutput.write(data + Data("\n".utf8)) }
    exit(0)
}
// Skúška cesty „s heslom správcu“ BEZ hesla a bez zápisu: --wipe-admin-dryrun <diskN> <exfat|fat32> <meno> <odtlačok> [--method …]
// Len s RSC_WIPE_TEST_IMAGES=1 a len pre obraz disku. `wipe` sa odpojí naozaj (obraz), prepisovanie/formát predstiera chybu
// oprávnení, potom `wipeAsAdmin` prejde všetkými kontrolami a príkaz s heslom sa len vypíše (nespustí).
if let flag = modeFlag("--wipe-admin-dryrun") {
    let args = CommandLine.arguments
    func emit(_ object: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: object) { FileHandle.standardOutput.write(data + Data("\n".utf8)) }
    }
    guard DeviceWipe.allowImages, flag + 4 < args.count, let fs = DeviceWipe.FileSystem(rawValue: args[flag + 2]),
          let device = DeviceWipe.devices().ok.first(where: { $0.id == args[flag + 1] }), device.bus == "Disk Image",
          RemotePair.sha256Hex(Data(device.identity.utf8)) == args[flag + 4] else {
        emit(["ok": false, "error": "len pre obraz disku s RSC_WIPE_TEST_IMAGES=1 a správnym odtlačkom"]); exit(2)
    }
    let method: DeviceWipe.Method = args.contains("format") ? .format : .overwrite
    let label = args[flag + 3]
    let denied = DeviceWipe.Output(status: 1, out: "", err: "Error: ownership of the device is required")
    var h = DeviceWipe.Hooks()
    h.runStreaming = { _, _, _, _ in denied }
    let realRun = h.run
    h.run = { tool, a, c in a.first == "eraseDisk" ? denied : realRun(tool, a, c) }
    let first = DeviceWipe.wipe(device, fs: fs, label: label, method: method, progress: { _ in }, cancelled: { false }, hooks: h)
    emit(["step": "wipe", "needsAdmin": first.needsAdmin, "identityChangedByUnmount": first.reference.map { $0.identity != device.identity } ?? false,
          "text": first.message])
    var commands: [String] = []
    var admin = DeviceWipe.Hooks()
    admin.admin = { commands.append($0); return nil }
    let good = DeviceWipe.wipeAsAdmin(device, fs: fs, label: label, method: method, reference: first.reference, hooks: admin)
    emit(["step": "admin-check", "ok": good.ok, "text": good.message, "commands": commands])
    var changed = first.reference
    if var r = changed { r.partitions = r.partitions.map { var p = $0; p.uuid = "ZAMENENE"; return p }; changed = r }
    let other = changed
    commands = []
    admin.listDevice = { _ in other }
    let swapped = DeviceWipe.wipeAsAdmin(device, fs: fs, label: label, method: method, reference: first.reference, hooks: admin)
    emit(["step": "swapped", "ok": swapped.ok, "text": swapped.message, "commands": commands])
    exit(first.needsAdmin && good.ok && !swapped.ok && commands.count == 1 ? 0 : 1)
}
if let flag = modeFlag("--wipe-device") {
    let args = CommandLine.arguments
    func emit(_ object: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: object) { FileHandle.standardOutput.write(data + Data("\n".utf8)) }
    }
    guard flag + 4 < args.count, let fs = DeviceWipe.FileSystem(rawValue: args[flag + 2]) else {
        FileHandle.standardError.write(Data("použitie: --wipe-device <diskN> <exfat|fat32> <meno> <odtlačok> [--method format|overwrite]\n".utf8))
        exit(2)
    }
    var method = DeviceWipe.Method.overwrite
    if let m = args.firstIndex(of: "--method") {
        guard m + 1 < args.count, let parsed = DeviceWipe.Method(rawValue: args[m + 1]) else {
            FileHandle.standardError.write(Data("použitie: --method format|overwrite\n".utf8))
            exit(2)
        }
        method = parsed
    }
    let id = args[flag + 1], label = args[flag + 3], identity = args[flag + 4]
    guard let device = DeviceWipe.devices().ok.first(where: { $0.id == id }),
          RemotePair.sha256Hex(Data(device.identity.utf8)) == identity else {
        emit(["done": true, "ok": false, "error": L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nevymazalo. Vyberte ho znova.")])
        exit(1)
    }
    // Zrušenie: SIGINT/SIGTERM alebo riadok „cancel“ na vstupe. Druhé zrušenie aspoň 2 s po prvom (druhý signál alebo druhý
    // riadok „cancel“) ukončí čakanie na zariadenie po zrušení prepisovania – zariadenie sa potom nenaformátuje.
    let cancelFlag = ShredTask(title: id, total: device.size)
    signal(SIGINT, SIG_IGN); signal(SIGTERM, SIG_IGN)
    for sig in [SIGINT, SIGTERM] {
        let source = DispatchSource.makeSignalSource(signal: sig, queue: .global())
        source.setEventHandler { cancelFlag.cancel() }
        source.resume()
        wipeSignalSources.append(source)
    }
    DispatchQueue.global().async {
        while let line = readLine() { if line == "cancel" { cancelFlag.cancel() } }
    }
    var last = Date.distantPast
    let result = DeviceWipe.wipe(device, fs: fs, label: label, method: method, progress: { fraction in
        guard Date().timeIntervalSince(last) > 1 || fraction >= 1 else { return }
        last = Date()
        emit(["progress": fraction])
    }, cancelled: { cancelFlag.isCancelled }, waiting: { text in
        // Čaká sa na uvoľnenie zariadenia (po zrušení prepisovania macOS ešte dopisuje); prázdny text = čakanie skončilo.
        if text.isEmpty { emit(["waiting": false]) } else {
            if cancelFlag.isCancelled { cancelFlag.armStopWait() }   // druhý „cancel“ ≥ 2 s po prvom až po oznámení čakania
            emit(["waiting": true, "text": text])
        }
    }, stopWaiting: { cancelFlag.isStopWaitRequested })
    emit(["done": true, "ok": result.ok, "cancelled": result.cancelled, "overwritten": result.overwritten,
          "needsAdmin": result.needsAdmin, "text": result.message])
    exit(result.ok ? 0 : (result.cancelled ? 130 : 1))
}
// Premenovanie zväzku USB kľúča / karty / externého disku (len meno; macOS; Linux a Windows to robí linux/rsc_label.py):
//   --label-selftest                       pravidlá mena a overenia bez skutočných zariadení
//   --label-list                           JSON: zväzky, ktoré sa dajú premenovať (+ odmietnuté s dôvodom)
//   --label-device <diskNsM> <meno> <odtlačok>
//                                          JSON {"ok":true,"name":…} alebo {"ok":false,"error":…}; odtlačok z --label-list musí sedieť
// Vysunutie disku so všetkými zväzkami toho istého disku: --eject-selftest (čisté zoskupenie, falošný diskutil)
#if os(macOS)
if modeFlag("--eject-selftest") != nil {
    let failures = EjectGroup.selfTest()
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}
// --eject-pane <prípojný bod> <očakávané zväzky, oddelené čiarkou>: vysunutie cez skutočný panel aj s otázkou „Vysunúť všetky“; overí,
// že sa disk naozaj odpojil a že pás aj pätička menujú všetky zväzky. Skutočne vysúva disk, preto len s RSC_DEV_EJECT_ALL=1.
if let flag = modeFlag("--eject-pane") {
    guard ProcessInfo.processInfo.environment["RSC_DEV_EJECT_ALL"] == "1", flag + 2 < CommandLine.arguments.count else {
        FileHandle.standardError.write(Data("--eject-pane <prípojný bod> <zväzky> je len na skúšky (RSC_DEV_EJECT_ALL=1)\n".utf8))
        exit(2)
    }
    let mount = CommandLine.arguments[flag + 1]
    let wanted = CommandLine.arguments[flag + 2].split(separator: ",").map(String.init)
    _ = NSApplication.shared
    let pane = FilePane()
    let stage = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
    stage.isReleasedWhenClosed = false
    pane.frame = NSRect(x: 0, y: 0, width: 500, height: 300)
    stage.contentView?.addSubview(pane)
    pane.navigate(to: mount)
    let name = (mount as NSString).lastPathComponent
    pane.eject(volumePath: mount, name: name)
    var asked = false, steps: [String] = []
    let end = Date().addingTimeInterval(60)
    while pane.bannerText == nil, Date() < end {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        if steps.last != pane.footerText { steps.append(pane.footerText) }
        guard let sheet = stage.attachedSheet else { continue }
        func buttons(_ view: NSView) -> [NSButton] { (view as? NSButton).map { [$0] } ?? view.subviews.flatMap(buttons) }
        let all = sheet.contentView.map(buttons) ?? []
        guard !asked, let button = all.first(where: { $0.title == L("Vysunúť všetky") }) else {
            if asked || !all.contains(where: { $0.title == "OK" }) { continue }
            break   // hlásenie o chybe
        }
        asked = true
        button.performClick(nil)
    }
    let text = pane.bannerText ?? ""
    RunLoop.main.run(until: Date().addingTimeInterval(1.5))   // obnovenie panela správu nesmie prepísať
    let left = (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil) ?? []).map(\.path)
    let gone = !left.contains { path in wanted.contains((path as NSString).lastPathComponent) }
    let ok = !text.isEmpty && pane.footerText == text && wanted.allSatisfy { text.contains($0) } && gone && asked == (wanted.count > 1)
        && !pane.path.hasPrefix(mount)
    print(ok ? "ok" : "FAIL", "pás: \(text) | pätička: \(pane.footerText) | otázka: \(asked) | odpojené: \(gone) | priebeh: \(steps)")
    exit(ok ? 0 : 1)
}
// --eject-all <prípojný bod>: skúška na skutočnom disku (ako „Vysunúť všetky“ v okne, bez otázky); vypíše výsledok a text pre používateľa.
// Skutočne vysúva disk bez potvrdenia, preto je dovolené len s RSC_DEV_EJECT_ALL=1.
if let flag = modeFlag("--eject-all") {
    guard ProcessInfo.processInfo.environment["RSC_DEV_EJECT_ALL"] == "1" else {
        FileHandle.standardError.write(Data("--eject-all je len na skúšky (RSC_DEV_EJECT_ALL=1)\n".utf8))
        exit(2)
    }
    guard flag + 1 < CommandLine.arguments.count else { print("chýba prípojný bod"); exit(2) }
    let mount = CommandLine.arguments[flag + 1]
    let volumes = EjectGroup.discover()
    guard let known = volumes.first(where: { $0.mount == mount }), !known.bsd.isEmpty else { print("zväzok nie je pripojený: \(mount)"); exit(2) }
    let group = [known] + EjectGroup.siblings(of: mount, in: volumes)
    print("skupina: " + group.map { "\($0.name) (\($0.bsd))" }.joined(separator: ", "))
    let outcome = EjectGroup.heldBefore(group) ?? EjectGroup.ejectAll(group, run: EjectGroup.realRun)
    var users = outcome.users
    if !outcome.ok {
        for app in EjectGroup.users(of: group.map { $0.mount }) where !users.contains(app) { users.append(app) }
    }
    print("ok: \(outcome.ok) používané: \(outcome.busy) nepripojené späť: \(outcome.notRemounted) chyba: \(outcome.ejectError ?? "-") aplikácie: \(users)")
    if !outcome.ok { print(EjectGroup.busyText(users: users)) }
    exit(outcome.ok ? 0 : 1)
}
#endif
if modeFlag("--label-selftest") != nil {
    let failures = DeviceLabel.selfTest()
    for failure in failures { print("FAIL \(failure)") }
    print(failures.isEmpty ? "ok" : "zlyhalo: \(failures.count)")
    exit(failures.isEmpty ? 0 : 1)
}
if modeFlag("--label-list") != nil {
    let found = DeviceLabel.volumes()
    let list: [[String: Any]] = found.ok.map { v in
        ["id": v.id, "device": v.deviceID, "media": v.media, "name": v.name, "fs": v.fsType, "fsTitle": v.fsTitle, "size": v.size,
         "mountPoint": v.mountPoint, "title": v.title, "identity": v.identity]
    }
    let object: [String: Any] = ["volumes": list, "refused": found.refused.map { ["id": $0.id, "name": $0.name, "reason": $0.reason, "unformatted": $0.unformatted] }]
    if let data = try? JSONSerialization.data(withJSONObject: object) { FileHandle.standardOutput.write(data + Data("\n".utf8)) }
    exit(0)
}
if let flag = modeFlag("--label-device") {
    let args = CommandLine.arguments
    guard flag + 3 < args.count, args[flag + 1].range(of: "^disk[0-9]+(s[0-9]+)?$", options: .regularExpression) != nil else {
        FileHandle.standardError.write(Data("použitie: --label-device <diskNsM> <meno> <odtlačok>\n".utf8))
        exit(2)
    }
    let result = DeviceLabel.rename(args[flag + 1], to: args[flag + 2], identity: args[flag + 3])
    let object: [String: Any] = result.ok ? ["ok": true, "name": result.name, "mountPoint": result.newMount]
                                          : ["ok": false, "error": result.message, "needsAdmin": result.needsAdmin]
    if let data = try? JSONSerialization.data(withJSONObject: object) { FileHandle.standardOutput.write(data + Data("\n".utf8)) }
    exit(result.ok ? 0 : 1)
}
#endif

// Test veľkosti priečinka na serveri rovnakým príkazom ako v paneli: --remote-size <server:/cesta>
if let flag = modeFlag("--remote-size"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --remote-size chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--remote-size"), flag + 1 < CommandLine.arguments.count,
   let remote = RemoteLocation(CommandLine.arguments[flag + 1]) {
    SSH.run(host: remote.host, command: "du -sk -- " + SSH.quote(remote.path)) { status, output in
        print("status=\(status)", output)
        exit(status == 0 ? 0 : 1)
    }
    RunLoop.main.run()
}

// Voľné miesto na serveri rovnakým kódom ako v paneli: --remote-free <server:/cesta> (vypíše bajty)
if let flag = modeFlag("--remote-free"), flag + 1 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --remote-free chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--remote-free"), flag + 1 < CommandLine.arguments.count {
    guard let remote = RemoteLocation(CommandLine.arguments[flag + 1]) else { exit(2) }
    RemoteFree.fetch(remote, force: true) { bytes in
        if let bytes { print(bytes) }
        exit(bytes == nil ? 1 : 0)
    }
    RunLoop.main.run()
}

// Voľné miesto na serveri: výstup df, príkaz s nebezpečnou cestou, rozhodnutie o upozornení: --remotefree-selftest
if modeFlag("--remotefree-selftest") != nil {
    var failed = 0
    func check(_ ok: Bool, _ what: String) {
        if !ok { failed += 1 }
        print(ok ? "ok  " : "FAIL", what)
    }
    // Nezmyselné čísla zvonku nesmú zhodiť appku.
    check(RemoteFree.addSizes(Int64.max, Int64.max) == Int64.max && RemoteFree.addSizes(Int64.min, -1) == Int64.min
          && RemoteFree.addSizes(2, 3) == 5, "súčet veľkostí nepretečie")
    check(RemoteFree.bytes(kilobytes: Int64.max) == nil && RemoteFree.bytes(kilobytes: -1) == nil
          && RemoteFree.bytes(kilobytes: 2) == 2048, "du zo servera: obrovské a záporné kB = neznáme")
    let odd = RemoteLister.parseShell("file/1/nan/a\nfile/1/inf/b\nfile/1/1e300/c\nfile/1/-1e300/d\nfile/1/100/e\n",
                                      showHidden: true, fullPath: { $0 })
    // Rovnaký prevod ako v --list-json.
    check(odd.compactMap { $0.modified.map { Int($0.timeIntervalSince1970) } } == [100] && odd.count == 5,
          "výpis servera: nezmyselný čas = neznámy")
    #if canImport(AppKit)
    check(FileZillaImport.decodeRemoteDir("1 0 9223372036854775807 x") == nil && FileZillaImport.decodeRemoteDir("1 0 4 home") == "/home",
          "FileZilla: obrovská dĺžka v ceste nespadne")
    #endif
    let savedLimit = UserDefaults.standard.object(forKey: "recentLimit")
    UserDefaults.standard.set(-1, forKey: "recentLimit")
    check(Preferences.recentLimit == 0 && Preferences.recentDestinations.isEmpty, "ručne upravené nastavenie: záporný počet cieľov nespadne")
    if let savedLimit { UserDefaults.standard.set(savedLimit, forKey: "recentLimit") }
    else { UserDefaults.standard.removeObject(forKey: "recentLimit") }
    #if !os(Windows)
    // Riedke súbory s obrovskou udanou veľkosťou (nezaberajú miesto). Kde ich súborový systém nedovolí, test sa preskočí.
    let sparse = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-sparse-\(Platform.pid)").path
    try? FileManager.default.createDirectory(atPath: sparse, withIntermediateDirectories: true)
    // 1100 × 2^53 bajtov je viac, než sa zmestí do Int64.
    let made = (0..<1100).allSatisfy {
        let file = sparse + "/\($0)"
        return FileManager.default.createFile(atPath: file, contents: nil) && truncate(file, 1 << 53) == 0
    }
    if made {
        check(RemoteFree.localSize([sparse]) == Int64.max, "veľkosť obrovských súborov nepretečie")
    } else {
        print("skip veľkosť obrovských súborov (súborový systém ich nedovolí)")
    }
    try? FileManager.default.removeItem(atPath: sparse)
    #endif
    let gnu = "Filesystem     1024-blocks      Used Available Capacity Mounted on\n/dev/sda1        102400000  50000000  41234567      55% /\n"
    check(RemoteFree.parse(gnu) == 41234567 * 1024, "df GNU")
    let busy = "Filesystem           1024-blocks    Used Available Capacity Mounted on\n/dev/root               1000000  400000    600000  40% /\n"
    check(RemoteFree.parse(busy) == 600000 * 1024, "df BusyBox")
    let mac = "Filesystem   1024-blocks      Used Available Capacity  Mounted on\n/dev/disk3s5   488245288 300000000 150000000    67%    /System/Volumes/Data\n"
    check(RemoteFree.parse(mac) == 150000000 * 1024, "df macOS/BSD")
    let spaces = "Filesystem 1024-blocks Used Available Capacity Mounted on\n//srv/my share 1000 400 600 40% /mnt/my disk 2\n"
    check(RemoteFree.parse(spaces) == 600 * 1024, "df: názov zariadenia aj pripojný bod s medzerami")
    check(RemoteFree.parse("Welcome to server\n" + gnu) == 41234567 * 1024, "df: úvodný text servera")
    check(RemoteFree.parse("/dev/sda1 100 50 50 50% /\r\n") == 50 * 1024, "df: CRLF")
    for garbage in ["", "\n", "df: command not found", "Filesystem 1024-blocks Used Available Capacity Mounted on\n",
                    "Filesystem 1-blocks Used Available Capacity Mounted on\n/dev/x a b c d /\n", "1 2 3\n", "\u{0}\u{1}"] {
        check(RemoteFree.parse(garbage) == nil, "df: nezmysel → nil (\(garbage.debugDescription.prefix(30)))")
    }
    check(RemoteFree.parse("x 1 2 99999999999999999999 5% /") == nil, "df: preteknuté číslo → nil")
    check(RemoteFree.parse("x 1 2 9223372036854775807 5% /") == nil, "df: násobenie 1024 pretečie → nil")
    // Príkaz: cesta je vždy jeden argument v úvodzovkách.
    check(RemoteFree.command(for: "/srv/data") == "df -Pk -- '/srv/data' 2>/dev/null", "príkaz: obyčajná cesta")
    check(RemoteFree.command(for: "") == "df -Pk -- '.' 2>/dev/null", "príkaz: domovský priečinok")
    check(RemoteFree.command(for: "~/x y") == "df -Pk -- 'x y' 2>/dev/null", "príkaz: ~/ a medzera")
    let nasty = "/a b/it's $(touch pwn) `id`;\n\"x\" -oProxyCommand=y"
    let quoted = RemoteFree.command(for: nasty)
    check(quoted == "df -Pk -- " + "'/a b/it'\\''s $(touch pwn) `id`;\n\"x\" -oProxyCommand=y'" + " 2>/dev/null", "príkaz: nebezpečná cesta ostane jeden argument")
    // Vo Windowse /bin/sh nie je (príkaz beží na serveri) – čakanie na nespustený proces by test zavesilo.
    #if !os(Windows)
    // Skutočné spustenie shellu: argument dorazí doslova a nič sa nevykoná.
    let marker = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-free-\(Platform.pid)-pwn").path
    try? FileManager.default.removeItem(atPath: marker)
    let echo = "printf '%s' " + SSH.quote(nasty.replacingOccurrences(of: "touch pwn", with: "touch \(marker)"))
    let ran = Process()
    ran.executableURL = URL(fileURLWithPath: "/bin/sh"); ran.arguments = ["-c", echo]
    let pipe = Pipe(); ran.standardOutput = pipe
    try? ran.run(); ran.waitUntilExit()
    let got = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    check(got == nasty.replacingOccurrences(of: "touch pwn", with: "touch \(marker)") && !FileManager.default.fileExists(atPath: marker),
          "príkaz: shell dostane cestu doslova, nič sa nespustí")
    #endif
    // Rozhodnutie o upozornení.
    check(RemoteFree.isShort(needed: 101, free: 100) && !RemoteFree.isShort(needed: 100, free: 100)
          && !RemoteFree.isShort(needed: 100, free: nil) && !RemoteFree.isShort(needed: 0, free: 0)
          && !RemoteFree.isShort(needed: 5, free: 1 << 40), "upozornenie: len keď je voľné známe a menšie")
    var options = JobOptions()
    options.mode = .copy; options.sources = ["/tmp/a"]; options.destination = "srv:/data"
    check(RemoteFree.uploadTarget(options)?.host == "srv", "upozornenie: nahrávanie na server sa kontroluje")
    options.dryRun = true
    check(RemoteFree.uploadTarget(options) == nil, "upozornenie: skúška nanečisto nie")
    options.dryRun = false; options.mode = .mirror
    check(RemoteFree.uploadTarget(options) == nil, "upozornenie: zrkadlenie nie")
    options.mode = .copy; options.sources = ["srv:/data/a"]; options.destination = "/tmp/x"
    check(RemoteFree.uploadTarget(options) == nil, "upozornenie: sťahovanie nie")
    options.sources = ["/tmp/a"]; options.destination = "/tmp/x"
    check(RemoteFree.uploadTarget(options) == nil, "upozornenie: lokálny cieľ nie")
    check(RemoteFree.localSize(["/nonexistent-rsc"]) == 0, "veľkosť: neexistujúca položka = 0")
    let pick = RemoteFree.pickLocal
    check(pick(5, 9, 7) == 5 && pick(nil, 9, 7) == 9 && pick(0, 0, 7) == 7 && pick(0, nil, 7) == 7, "lokálne voľné: poradie important → available → statfs")
    check(pick(0, 0, 0) == 0 && pick(nil, nil, 0) == 0 && pick(0, 0, nil) == nil && pick(nil, nil, nil) == nil && pick(0, nil, nil) == nil,
          "lokálne voľné: 0 len keď ho potvrdí statfs")
    // Pseudo-zväzok bez veľkosti (autofs): voľné miesto je neznáme, nie 0 – nikdy falošné „nie je miesto“
    check(RemoteFree.parse("Filesystem 1024-blocks Used Available Capacity Mounted on\nmap auto_home 0 0 0 100% /System/Volumes/Data/home\n") == nil, "df: autofs (celkom 0) → neznáme")
    check(RemoteFree.parse("Filesystem 1024-blocks Used Available Capacity Mounted on\n/dev/sda1 1000 1000 0 100% /\n") == 0, "df: skutočne plný disk (celkom > 0) → 0")
    check(RemoteFree.statfsBytes(blocks: 0, available: 0, blockSize: 4096) == nil, "statfs: zväzok bez blokov → neznáme")
    check(RemoteFree.statfsBytes(blocks: 1000, available: 0, blockSize: 4096) == 0, "statfs: plný zväzok → 0")
    check(RemoteFree.statfsBytes(blocks: 1000, available: 250, blockSize: 4096) == 250 * 4096, "statfs: bežná hodnota")
    check(RemoteFree.statfsBytes(blocks: UInt64.max, available: UInt64.max, blockSize: 4096) == nil, "statfs: pretečenie → neznáme, nespadne")
    check(RemoteFree.statfsBytes(blocks: 10, available: UInt64.max, blockSize: 512) == nil, "statfs: voľných viac než všetkých → neznáme")
    check(RemoteFree.statfsBytes(blocks: UInt64.max, available: UInt64(Int64.max) / 2 + 1, blockSize: 2) == nil, "statfs: výsledok nad Int64 → neznáme")
    check(RemoteFree.largestFree(important: 50, statfs: 10) == 50 && RemoteFree.largestFree(important: 5, statfs: 10) == 10
          && RemoteFree.largestFree(important: nil, statfs: 7) == 7 && RemoteFree.largestFree(important: 0, statfs: 0) == 0
          && RemoteFree.largestFree(important: nil, statfs: 0) == 0 && RemoteFree.largestFree(important: 9, statfs: nil) == 9
          && RemoteFree.largestFree(important: nil, statfs: nil) == nil && RemoteFree.largestFree(important: 0, statfs: nil) == nil,
          "voľné pre odmietnutie: väčšie z statfs a „dôležitého“, neznáme ostáva nil, plný disk 0")
    #if canImport(Darwin)
    check(RemoteFree.usableFree(at: "/") != nil && RemoteFree.usableFree(at: "/nonexistent-rsc") == nil, "voľné pre odmietnutie: koreň známy, neexistujúca cesta nie")
    check(RemoteFree.localFree(at: "/") != nil && RemoteFree.localFree(at: "/nonexistent-rsc") == nil, "voľné miesto: koreň je známy, neexistujúca cesta nie")
    #endif
    options.mode = .copy; options.sources = ["/tmp/a"]; options.destination = "srv:/data"
    options.filesFromPath = "/tmp/list"
    check(RemoteFree.uploadTarget(options) == nil, "upozornenie: zoznam súborov → odhad nedáva zmysel")
    options.filesFromPath = nil; options.ignoreExisting = true
    check(RemoteFree.uploadTarget(options) == nil, "upozornenie: preskakovanie existujúcich → odhad nedáva zmysel")
    options.ignoreExisting = nil
    check(RemoteFree.uploadTarget(options)?.host == "srv", "upozornenie: bežné nahrávanie sa kontroluje")
    // `df` sa nikdy nepýta: ssh s BatchMode a prostredie bez askpass
    let env = SSH.noPromptEnvironment()
    check(SSH.noPromptOptions == ["-o", "BatchMode=yes"] && env["SSH_ASKPASS"] == nil && env["SSH_ASKPASS_REQUIRE"] == nil
          && env["RSC_SOCK"] == nil && env["RSC_TOKEN"] == nil && env["DISPLAY"] == nil, "df: bez hesiel a okien (BatchMode, bez askpass)")
    #if canImport(AppKit)
    // Výstup `du` zo servera: pretečenie nespadne
    let duParsed = SpaceUsage.parse("T\tF\ta\nT\tF\tb\n9223372036854775807\t./a\n9223372036854775807\t./b\n-5\t./c\n")
    check(duParsed.items.count == 2 && duParsed.total > 0, "du: obrovské a záporné veľkosti nespadnú (\(duParsed.total))")
    #endif
    // Mená, ktoré sa do zoznamu vynechaných zapísať nedajú, sa nesmú skryť za spojené znaky.
    check(["a\\#012\u{301}", "a\n\u{301}", "a\u{600}\n", "a\r\nb", "a\u{FFFD}\u{301}"].allSatisfy { !OverwriteCheck.canExclude([$0]) }
          && OverwriteCheck.canExclude(["dobré\u{301}"]), "vynechanie: nezapísateľné meno sa pozná aj so spojenými znakmi")
    print(failed == 0 ? "OK" : "FAILED: \(failed)")
    exit(failed == 0 ? 0 : 1)
}

// Vypíše vzory pre --exclude-from k zadaným cestám: --exclude-patterns <cesta>...
if let flag = modeFlag("--exclude-patterns") {
    for path in CommandLine.arguments[(flag + 1)...] { print(OverwriteCheck.excludePattern(path)) }
    exit(0)
}

// Kontrola pred prepísaním (okno na Linuxe a Windowse): --overwrite-check [voľby prenosu] <cieľ> <zdroj>...
// Voľby musia byť tie isté ako pri prenose (--contents, --excludes …) – inak by kontrola porovnávala iné
// cesty než prenos a ten by prepisoval bez opýtania.
if let flag = modeFlag("--overwrite-check"), flag + 2 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --overwrite-check chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--overwrite-check"), flag + 2 < CommandLine.arguments.count {
    var options = JobOptions()
    var rest = Array(CommandLine.arguments[(flag + 1)...])
    // Prepínače s voľným textom idú prvé: ich hodnota môže vyzerať ako iný prepínač.
    if let i = rest.firstIndex(of: "--excludes"), i + 1 < rest.count { options.excludes = rest[i + 1]; rest.removeSubrange(i...(i + 1)) }
    if let i = rest.firstIndex(of: "--extra-args"), i + 1 < rest.count { options.extraArgs = rest[i + 1]; rest.removeSubrange(i...(i + 1)) }
    if let i = rest.firstIndex(of: "--files-from"), i + 1 < rest.count { options.filesFromPath = rest[i + 1]; rest.removeSubrange(i...(i + 1)) }
    // Dlhý zoznam zdrojov zo súboru (príkazový riadok Windowsu); neúplný či nečitateľný = koniec, nič sa neporovná.
    var listed: [String] = []
    if let i = rest.firstIndex(of: "--sources-file"), i + 1 < rest.count {
        guard let sources = SourcesFile.read(rest[i + 1]) else { print("chyba"); exit(1) }
        listed = sources
        rest.removeSubrange(i...(i + 1))
    }
    if let i = rest.firstIndex(of: "--contents") { options.contentsOnly = true; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--no-archive") { options.archive = false; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--checksum-compare") { options.checksumCompare = true; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--keep-ds-store") { options.excludeDSStore = false; rest.remove(at: i) }
    guard rest.count >= (listed.isEmpty ? 2 : 1) else { print("chyba"); exit(1) }
    options.destination = rest[0]
    options.sources = Array(rest[1...]) + listed
    OverwriteCheck.run(options) { result in
        guard let result else { print("chyba"); exit(1) }
        // Prvý riadok navyše len pri neúplnej kontrole; „chyba“ (kód 1) = nedá sa zistiť nič.
        if result.incomplete { print("incomplete") }
        print("new=\(result.newFiles) conflicts=\(result.conflicts.count) other=\(result.otherChanges)")
        OverwriteCheck.details(result, options: options) { target, source in
            for (index, conflict) in result.conflicts.enumerated() {
                // Podrobnosti sú len k prvým `OverwriteCheck.listed` súborom.
                print(" ", conflict.path, "|", conflict.reason, "|", (index < target.count ? target[index]?.text : nil) ?? "?",
                      "->", (index < source.count ? source[index]?.text : nil) ?? "?")
            }
            exit(0)
        }
    }
    RunLoop.main.run()
}

// Porovnanie priečinkov: --compare <vľavo> <vpravo> [--checksum] [--json] [--no-archive] [--keep-ds-store] [--excludes vzory]
// S --json jeden riadok pre okno na Linuxe: {"items":[{"path","kind","toRight","checked"}]} alebo {"error":"…"}.
if let flag = modeFlag("--compare"), flag + 2 >= CommandLine.arguments.count {
    FileHandle.standardError.write(Data("použitie: --compare chýba argument\n".utf8)); exit(2)   // nikdy nespustiť okno
}
if let flag = modeFlag("--compare"), flag + 2 < CommandLine.arguments.count {
    var rest = Array(CommandLine.arguments[(flag + 3)...])
    var options = JobOptions()
    if let i = rest.firstIndex(of: "--excludes"), i + 1 < rest.count {
        options.excludes = rest[i + 1]
        rest.removeSubrange(i...(i + 1))
    }
    if rest.contains("--no-archive") { options.archive = false }
    if rest.contains("--keep-ds-store") { options.excludeDSStore = false }
    let json = rest.contains("--json")
    func answer(_ object: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: object) {
            FileHandle.standardOutput.write(data + Data("\n".utf8))
        }
    }
    FolderCompare.compare(left: CommandLine.arguments[flag + 1], right: CommandLine.arguments[flag + 2],
                          options: options, checksum: rest.contains("--checksum")) { items, failure in
        if let failure {
            if json { answer(["error": failure]) } else { print("chyba: \(failure)") }
            exit(1)
        }
        if json {
            answer(["items": (items ?? []).map {
                ["path": $0.path, "kind": "\($0.kind)", "toRight": $0.toRight, "checked": $0.checked,
                 "ambiguous": $0.ambiguous] as [String: Any]
            }])
        } else {
            for item in items ?? [] { print(item.toRight ? "->" : "<-", item.checked ? "x" : " ", "\(item.kind)", item.path) }
        }
        exit(0)
    }
    RunLoop.main.run()
}

// Skrytý režim bez UI na testovanie jadra:
//   RsyncCommander --headless <copy|move|mirror|verify> <cieľ> <zdroj>... [--bw MB] [--no-verify] [--dry-run] [--contents]
//       [--no-archive] [--no-partial] [--compress] [--checksum-compare] [--keep-ds-store] [--excludes vzory] [--extra-args parametre]
if let flag = modeFlag("--headless") {
    // Hneď na začiatku: signál od okna (pozastavenie, zrušenie), ktorý príde skôr, než sa nižšie nastaví
    // jeho spracovanie, nesmie jadro ukončiť.
    #if !os(Windows)
    signal(SIGTERM, SIG_IGN)
    signal(SIGINT, SIG_IGN)
    signal(SIGUSR1, SIG_IGN)
    #endif
    var rest = Array(CommandLine.arguments[(flag + 1)...])
    var options = JobOptions()
    // Prepínače s voľným textom idú prvé: ich hodnota môže vyzerať ako iný prepínač.
    if let i = rest.firstIndex(of: "--excludes"), i + 1 < rest.count {
        options.excludes = rest[i + 1]
        rest.removeSubrange(i...(i + 1))
    }
    if let i = rest.firstIndex(of: "--extra-args"), i + 1 < rest.count {
        options.extraArgs = rest[i + 1]
        rest.removeSubrange(i...(i + 1))
    }
    // Zoznam súborov (cesty vzhľadom na zdroj) z porovnania priečinkov; jadro ho po prenose zmaže.
    if let i = rest.firstIndex(of: "--files-from"), i + 1 < rest.count {
        options.filesFromPath = rest[i + 1]
        rest.removeSubrange(i...(i + 1))
    }
    // Súbory, pri ktorých okno odpovedalo „Preskočiť“ (vzory pre --exclude-from); jadro zoznam po prenose zmaže.
    if let i = rest.firstIndex(of: "--skip-list"), i + 1 < rest.count {
        options.skipListPath = rest[i + 1]
        rest.removeSubrange(i...(i + 1))
    }
    // To isté po odpovedi na otázku o prepísaní (--skip-list nesie aj obyčajné vynechania, napr. chránené vzory).
    if let i = rest.firstIndex(of: "--skip-answered"), i + 1 < rest.count {
        options.skipListPath = rest[i + 1]
        options.skippedByAnswer = true
        rest.removeSubrange(i...(i + 1))
    }
    // Zdroje zo súboru namiesto argumentov: okno vo Windowse ich tak posiela, keď by sa nezmestili do príkazového
    // riadka (32 767 znakov). Súbor, ktorý sa nedá celý prečítať, prenos zastaví ešte pred prvým krokom.
    var listed: [String] = []
    if let i = rest.firstIndex(of: "--sources-file"), i + 1 < rest.count {
        guard let sources = SourcesFile.read(rest[i + 1]) else {
            FileHandle.standardError.write(Data("--sources-file: zoznam sa nedá prečítať\n".utf8))
            exit(2)
        }
        listed = sources
        rest.removeSubrange(i...(i + 1))
    }
    // Korene sieťových diskov z okna (Linux, Windows): {"koreň": "server|zdieľanie", …}; jadro ich overí samo pred
    // štartom aj medzi fázami (zlúčia sa s tým, čo nájde samo).
    if let i = rest.firstIndex(of: "--network-roots"), i + 1 < rest.count {
        guard let parsed = NetworkVolumes.parseRoots(rest[i + 1]) else {
            FileHandle.standardError.write(Data("--network-roots: JSON {\"koreň\": \"server|zdieľanie\"}\n".utf8))
            exit(2)
        }
        options.networkRoots = parsed.roots
        options.networkSources = parsed.sources
        rest.removeSubrange(i...(i + 1))
    }
    if let i = rest.firstIndex(of: "--bw"), i + 1 < rest.count {
        options.bwlimitMB = Double(rest[i + 1]) ?? 0
        rest.removeSubrange(i...(i + 1))
    }
    // Zálohy na disk: vlastný dočasný priečinok v cieli, vyčistený od zvyškov prerušenej zálohy.
    if let i = rest.firstIndex(of: "--own-temp-dir") {
        rest.remove(at: i)
        if rest.count >= 2, let problem = DiskBackup.cleanTemp(backup: rest[1].replacingOccurrences(of: "\\", with: "/")) {
            FileHandle.standardError.write(Data((problem + "\n").utf8))
            exit(2)
        }
        options.ownTempDir = true
        if rest.count >= 2 { DiskBackup.adapt(&options, backup: rest[1].replacingOccurrences(of: "\\", with: "/")) }
    }
    // Zálohy: staré verzie do priečinka v cieli, alebo nový priečinok s prepojením na predošlú zálohu.
    if let i = rest.firstIndex(of: "--backup-dir"), i + 1 < rest.count {
        guard JobOptions.isSafeBackupDir(rest[i + 1]) else {
            FileHandle.standardError.write(Data("--backup-dir: \(L("len relatívna cesta bez „..“"))\n".utf8))
            exit(2)
        }
        options.backupDir = rest[i + 1]
        rest.removeSubrange(i...(i + 1))
    }
    if let i = rest.firstIndex(of: "--link-dest"), i + 1 < rest.count {
        guard JobOptions.isSafeLinkDest(rest[i + 1]) else {
            FileHandle.standardError.write(Data("--link-dest: \(L("len ../meno"))\n".utf8))
            exit(2)
        }
        options.linkDest = rest[i + 1]
        rest.removeSubrange(i...(i + 1))
    }
    if let i = rest.firstIndex(of: "--no-verify") { options.verifyAfter = false; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--dry-run") { options.dryRun = true; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--contents") { options.contentsOnly = true; rest.remove(at: i) }
    // --json: priebeh po riadkoch v JSON pre okno na Linuxe.
    var json = false
    if let i = rest.firstIndex(of: "--json") { json = true; rest.remove(at: i) }
    // --control: okno posiela príkazy na štandardný vstup: „limit <MB/s>“, „pause“, „cancel“, „skip <zdroj>“.
    var control = false
    if let i = rest.firstIndex(of: "--control") { control = true; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--xattrs") { options.xattrs = true; rest.remove(at: i) }
    // --via-ssh: server nemá rsync, prenos ide cez tar a ssh.
    if let i = rest.firstIndex(of: "--via-ssh") { options.viaSSH = true; rest.remove(at: i) }
    // --via-mac: server → server cez tento počítač (A → dočasný priečinok → B) namiesto priameho prenosu.
    if let i = rest.firstIndex(of: "--via-mac") { options.viaMac = true; rest.remove(at: i) }
    // Ďalšie voľby z okna: tie isté ako vo formulári pod panelmi na macOS.
    if let i = rest.firstIndex(of: "--no-archive") { options.archive = false; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--no-partial") { options.partial = false; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--compress") { options.compress = true; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--checksum-compare") { options.checksumCompare = true; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--keep-ds-store") { options.excludeDSStore = false; rest.remove(at: i) }
    // Pri súboroch, ktoré v cieli už sú: --skip-existing ich nechá tak, --update-only prepíše len staršie.
    if let i = rest.firstIndex(of: "--skip-existing") { options.ignoreExisting = true; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--no-links") { options.noLinks = true; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--update-only") { options.updateOnly = true; rest.remove(at: i) }
    guard rest.count >= (listed.isEmpty ? 3 : 2), let mode = JobMode(rawValue: rest[0]) else {
        FileHandle.standardError.write(Data("použitie: --headless <mode> <cieľ> <zdroj>...\n".utf8))
        exit(2)
    }
    // --print-command: len vypíše príkaz rsyncu, ktorý by sa spustil (náhľad pod voľbami v okne).
    var printCommand = false
    if let i = rest.firstIndex(of: "--print-command") { printCommand = true; rest.remove(at: i) }
    options.mode = mode
    options.destination = rest[1]
    options.sources = Array(rest[2...]) + listed
    if printCommand {
        print(RsyncCommand.display(phase: .transfer(removeSources: false), options: options, tool: .current))
        exit(0)
    }

    let job = RsyncJob(options: options, tool: .current)
    job.unattended = true
    func line(_ object: [String: Any]) {
        if let data = try? JSONSerialization.data(withJSONObject: object) {
            FileHandle.standardOutput.write(data + Data("\n".utf8))
        }
    }
    func stateName(_ state: RsyncJob.State) -> String {
        switch state {
        case .queued: return "queued"
        case .running: return "running"
        case .paused: return "paused"
        case .succeeded: return "succeeded"
        case .failed: return "failed"
        case .cancelled: return "cancelled"
        }
    }
    var last = ""
    // Okno na Linuxe a Windowse dostane aj surový výstup rsyncu a vypíše ho ako Mac: riadok s priebehom
    // sa prepisuje na mieste (\r), nič sa neopakuje.
    if json { job.onOutput = { _, text in line(["output": text]) } }
    job.onUpdate = { j in
        let text = j.statusText
        if json {
            var object: [String: Any] = ["text": text, "state": stateName(j.state), "file": j.currentFile,
                                         "phase": j.phaseKey]
            // Bez percent explicitne null: okno tak zahodí starú hodnotu pri zmene fázy (overenie, etapy prenosu).
            object["percent"] = j.percent.map { $0 as Any } ?? NSNull()
            if text != last || !j.currentFile.isEmpty { line(object) }
        } else if text != last {
            print(text)
        }
        last = text
    }
    job.onFinish = { j in
        if json {
            var object: [String: Any] = ["done": true, "ok": j.state == .succeeded, "text": j.statusText,
                                         "state": stateName(j.state), "log": j.logURL.path, "verified": j.verified,
                                         "differences": Array(j.differences.prefix(200))]
            if case .failed(let message) = j.state {
                object["error"] = message
                // Chybové riadky len zo stderr rsyncu: okno ich dá AI, názvy súborov z výpisu medzi ne nepatria.
                object["errorLines"] = Array(j.errorLines.suffix(30))
                if j.errorLines.contains(RemoteLister.missingRsyncMessage) { object["missingRsync"] = true }
                if let status = j.failedStatus { object["rsyncStatus"] = Int(status) }
                // Prenos server → server: kontrola dvojice zlyhala (auth, hostKey, noRsync, unreachable, proxy, sameHost).
                if let pair = j.pairResult { object["pairResult"] = pair }
                if !j.tooBig.isEmpty { object["tooBig"] = Array(j.tooBig.prefix(200)) }
            }
            line(object)
        } else {
            for d in j.differences.prefix(20) { print("  rozdiel: \(d)") }
            print("log: \(j.logURL.path)")
        }
        #if os(Windows)
        _ = ProcessTree.stopping.wait(timeout: .now() + 4)
        #endif
        exit(j.state == .succeeded ? 0 : 1)
    }
    var signalSources: [Any] = []   // mimo #if: používa ho aj RunLoop nižšie
    #if !os(Windows)
    // Okno ovláda prenos signálmi: SIGTERM/SIGINT zruší, SIGUSR1 pozastaví alebo znova spustí.
    signal(SIGTERM, SIG_IGN)
    signal(SIGINT, SIG_IGN)
    signal(SIGUSR1, SIG_IGN)
    for (number, action) in [(SIGTERM, { job.cancel() }), (SIGINT, { job.cancel() }), (SIGUSR1, { job.togglePause() })] {
        let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
        source.setEventHandler(handler: action)
        source.resume()
        signalSources.append(source)
    }
    #endif
    if control {
        Thread.detachNewThread {
            // Číta sa priamo zo vstupu (nie cez readLine): čakajúce čítanie cez stdio by zdržalo exit() programu.
            var pending = Data()
            while true {
                let chunk = FileHandle.standardInput.availableData
                if chunk.isEmpty { break }
                pending.append(chunk)
                while let end = pending.firstIndex(of: 10) {
                    let command = String(decoding: pending[pending.startIndex..<end], as: UTF8.self)
                    pending = Data(pending[pending.index(after: end)...])
                    let parts = command.split(separator: " ")
                    if parts.count == 2, parts[0] == "limit", let mb = Double(parts[1]), mb >= 0, mb <= 100_000 {
                        DispatchQueue.main.async { job.setSpeedLimit(mb) }
                    } else if command == "pause" {
                        // Na Windowse nie sú signály: pozastavenie a zrušenie prídu ako príkazy.
                        DispatchQueue.main.async { job.togglePause() }
                    } else if command == "cancel" {
                        DispatchQueue.main.async { job.cancel() }
                    } else if command.hasPrefix("skip ") {
                        // Vyradenie jedného zo zdrojov (celá cesta za medzerou, ako ju jadro dostalo).
                        let source = String(command.dropFirst(5))
                        DispatchQueue.main.async { job.skip(source: source) }
                    }
                }
                if pending.count > 4096 { pending.removeAll() }
            }
        }
    }
    job.start()
    // Zdroje signálov musia žiť po celý beh: bez toho ich optimalizátor smie uvoľniť a signál (SIG_IGN) sa ticho
    // zahodí – zrušenie ani pozastavenie nefungovalo (Swift 6.0 na Linuxe, 6.1 na macOS 15).
    withExtendedLifetime(signalSources) { RunLoop.main.run() }
}

#if canImport(AppKit)
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
#else
// Na Linuxe je tento program jadro bez okien: spúšťa sa s prepínačom (--headless, --list, --compare,
// --overwrite-check, --archive-list, --archive-extract, --path-selftest, --tools-selftest, --update-check).
FileHandle.standardError.write(Data("rsynccommander: jadro bez okien; pozri --headless a ďalšie prepínače v main.swift\n".utf8))
exit(2)
#endif
