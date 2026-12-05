import AppKit

// Do verzie 2.2 sa appka volala RsyncFinder (`local.rsyncfinder`). Pri prvom spustení pod novým
// menom prevezme jej nastavenia a logy, aby obľúbené miesta, porty a kľúče nezmizli.
if Bundle.main.bundleIdentifier == "local.rsynccommander" {
    let defaults = UserDefaults.standard
    if !defaults.bool(forKey: "migratedFromRsyncFinder") {
        if let old = defaults.persistentDomain(forName: "local.rsyncfinder") {
            let current = defaults.persistentDomain(forName: "local.rsynccommander") ?? [:]
            defaults.setPersistentDomain(old.merging(current) { _, new in new }, forName: "local.rsynccommander")
        }
        defaults.set(true, forKey: "migratedFromRsyncFinder")
        let fm = FileManager.default
        let library = fm.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let oldLogs = library.appendingPathComponent("Logs/RsyncFinder", isDirectory: true)
        let newLogs = library.appendingPathComponent("Logs/RsyncCommander", isDirectory: true)
        if fm.fileExists(atPath: oldLogs.path), !fm.fileExists(atPath: newLogs.path) {
            try? fm.moveItem(at: oldLogs, to: newLogs)
        }
        try? fm.removeItem(at: library.appendingPathComponent("Application Support/RsyncFinder", isDirectory: true))
        try? fm.removeItem(at: library.appendingPathComponent("Caches/RsyncFinder", isDirectory: true))
    }
}

if let flag = CommandLine.arguments.firstIndex(of: "--status-icon-preview"), flag + 1 < CommandLine.arguments.count {
    Icons.writeStatusPreview(to: CommandLine.arguments[flag + 1])
    exit(0)
}

// ssh sa cez appku pýta na heslo (viď SSH.environment).
if let flag = CommandLine.arguments.firstIndex(of: "--askpass") {
    let prompt = flag + 1 < CommandLine.arguments.count ? CommandLine.arguments[flag + 1] : ""
    Askpass.run(prompt: prompt)
}

// Prenos miest z FileZilly bez okna. Vypíše len počty, nie názvy ani adresy.
if CommandLine.arguments.contains("--import-filezilla") {
    let outcome = FileZillaImport.run(includePasswords: CommandLine.arguments.contains("--with-passwords"))
    print("imported=\(outcome.imported.count) updated=\(outcome.updated.count) skipped=\(outcome.skipped.count) passwords=\(outcome.passwords) warnings=\(outcome.warnings.count)")
    for (_, reason) in outcome.skipped { print("skipped: \(reason)") }
    exit(0)
}

// Test rozpoznania vzdialených ciest a ochrany pre starý rsync: --path-selftest
if CommandLine.arguments.contains("--path-selftest") {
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
        ("host::module/dir", true, true, false),
        ("host::module/a;b", true, true, true),
        ("rsync://host/module/dir", true, true, false),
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
    print(failed == 0 ? "all passed" : "\(failed) failed")
    exit(failed == 0 ? 0 : 1)
}

// Kontrola vydávania uloženého hesla cez AskpassBroker: --askpass-selftest
// Heslo dostane len ten, kto má jednorazový kľúč, a len raz.
if CommandLine.arguments.contains("--askpass-selftest") {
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
    let stolen = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-selftest-\(getpid()).txt").path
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
if CommandLine.arguments.contains("--keychain-selftest") {
    let account = "selftest-\(UUID().uuidString)"
    let saved = Keychain.set("abc123", for: account)
    let read = Keychain.get(account)
    let deleted = Keychain.delete(account)
    print("set=\(saved) get=\(read == "abc123") delete=\(deleted)")
    exit(saved && read == "abc123" && deleted ? 0 : 1)
}

// Test výpisu priečinka: --list <cesta alebo server:/cesta>
if let flag = CommandLine.arguments.firstIndex(of: "--list"), flag + 1 < CommandLine.arguments.count {
    let target = CommandLine.arguments[flag + 1]
    let done: ([FileEntry]?, String?) -> Void = { entries, failure in
        if let failure { print("chyba: \(failure)"); exit(1) }
        for e in entries ?? [] { print(e.isDirectory ? "d" : "-", e.size ?? -1, e.modified.map { "\($0)" } ?? "?", e.path) }
        exit(0)
    }
    if let remote = RemoteLocation(target) {
        RemoteLister.list(remote, showHidden: true, completion: done)
    } else {
        RemoteLister.list(argument: target.hasSuffix("/") ? target : target + "/", host: nil, showHidden: true,
                          fullPath: { target + "/" + $0 }, completion: done)
    }
    RunLoop.main.run()
}

// Test pravidiel hromadného premenovania a masky hľadania: --tools-selftest
if CommandLine.arguments.contains("--tools-selftest") {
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
    let series = ["Serial.Nazov.S01E01.1080p.WEB.x264.mkv", "serial.s01e10.720p.mkv", "S01E3.mkv"]
    check(RenameRule.apply(series, mask: "[N]", find: "^.*([Ss]\\d+[Ee]\\d+).*$", replace: "Moj $1", regex: true, counterStart: 1, digits: 2, letterCase: 0),
          ["Moj S01E01.mkv", "Moj s01e10.mkv", "Moj S01E3.mkv"], "seriál: názov a epizóda")
    check(RenameRule.apply(series, mask: "[N]", find: "([Ee])(\\d)(?!\\d)", replace: "$10$2", regex: true, counterStart: 1, digits: 2, letterCase: 0),
          ["Serial.Nazov.S01E01.1080p.WEB.x264.mkv", "serial.s01e10.720p.mkv", "S01E03.mkv"], "seriál: doplniť nulu")
    let star = SearchController.matcher("*.jpg")
    let part = SearchController.matcher("poznam")
    check([star("IMG_001.JPG"), star("a.txt"), part("Poznámky.txt"), part("x")].map { "\($0)" },
          ["true", "false", "true", "false"], "hľadanie")
    print(failed == 0 ? "all passed" : "\(failed) failed")
    exit(failed == 0 ? 0 : 1)
}

// Test veľkosti priečinka na serveri rovnakým príkazom ako v paneli: --remote-size <server:/cesta>
if let flag = CommandLine.arguments.firstIndex(of: "--remote-size"), flag + 1 < CommandLine.arguments.count,
   let remote = RemoteLocation(CommandLine.arguments[flag + 1]) {
    SSH.run(host: remote.host, command: "du -sk -- " + SSH.quote(remote.path)) { status, output in
        print("status=\(status)", output)
        exit(status == 0 ? 0 : 1)
    }
    RunLoop.main.run()
}

// Vypíše vzory pre --exclude-from k zadaným cestám: --exclude-patterns <cesta>...
if let flag = CommandLine.arguments.firstIndex(of: "--exclude-patterns") {
    for path in CommandLine.arguments[(flag + 1)...] { print(OverwriteCheck.excludePattern(path)) }
    exit(0)
}

// Test kontroly pred prepísaním: --overwrite-check <cieľ> <zdroj>...
if let flag = CommandLine.arguments.firstIndex(of: "--overwrite-check"), flag + 2 < CommandLine.arguments.count {
    var options = JobOptions()
    options.destination = CommandLine.arguments[flag + 1]
    options.sources = Array(CommandLine.arguments[(flag + 2)...])
    OverwriteCheck.run(options) { result in
        guard let result else { print("chyba"); exit(1) }
        print("new=\(result.newFiles) conflicts=\(result.conflicts.count)")
        OverwriteCheck.details(result, options: options) { target, source in
            for (index, conflict) in result.conflicts.enumerated() {
                print(" ", conflict.path, "|", conflict.reason, "|", target[index]?.text ?? "?", "->", source[index]?.text ?? "?")
            }
            exit(0)
        }
    }
    RunLoop.main.run()
}

// Test porovnania priečinkov: --compare <vľavo> <vpravo> [--checksum]
if let flag = CommandLine.arguments.firstIndex(of: "--compare"), flag + 2 < CommandLine.arguments.count {
    FolderCompare.compare(left: CommandLine.arguments[flag + 1], right: CommandLine.arguments[flag + 2],
                          options: JobOptions(), checksum: CommandLine.arguments.contains("--checksum")) { items, failure in
        if let failure { print("chyba: \(failure)"); exit(1) }
        for item in items ?? [] { print(item.toRight ? "->" : "<-", item.checked ? "x" : " ", "\(item.kind)", item.path) }
        exit(0)
    }
    RunLoop.main.run()
}

// Skrytý režim bez UI na testovanie jadra:
//   RsyncCommander --headless <copy|move|mirror|verify> <cieľ> <zdroj>... [--bw MB] [--no-verify] [--dry-run] [--contents]
if let flag = CommandLine.arguments.firstIndex(of: "--headless") {
    var rest = Array(CommandLine.arguments[(flag + 1)...])
    var options = JobOptions()
    if let i = rest.firstIndex(of: "--bw"), i + 1 < rest.count {
        options.bwlimitMB = Double(rest[i + 1]) ?? 0
        rest.removeSubrange(i...(i + 1))
    }
    if let i = rest.firstIndex(of: "--no-verify") { options.verifyAfter = false; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--dry-run") { options.dryRun = true; rest.remove(at: i) }
    if let i = rest.firstIndex(of: "--contents") { options.contentsOnly = true; rest.remove(at: i) }
    guard rest.count >= 3, let mode = JobMode(rawValue: rest[0]) else {
        FileHandle.standardError.write(Data("použitie: --headless <mode> <cieľ> <zdroj>...\n".utf8))
        exit(2)
    }
    options.mode = mode
    options.destination = rest[1]
    options.sources = Array(rest[2...])

    let job = RsyncJob(options: options, tool: .current)
    var last = ""
    job.onUpdate = { j in
        let text = j.statusText
        if text != last { print(text); last = text }
    }
    job.onFinish = { j in
        for d in j.differences.prefix(20) { print("  rozdiel: \(d)") }
        print("log: \(j.logURL.path)")
        exit(j.state == .succeeded ? 0 : 1)
    }
    job.start()
    RunLoop.main.run()
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
