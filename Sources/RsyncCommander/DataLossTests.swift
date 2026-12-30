// Testy poistiek proti strate súborov (súčasť --pane-selftest a --image-selftest).
#if canImport(AppKit)
import AppKit
import ImageIO

private func spin(_ seconds: Double, until: () -> Bool = { false }) {
    let end = Date().addingTimeInterval(seconds)
    while !until() && Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
}

private func scratch(_ name: String) -> String {
    let path = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-\(name)-\(UUID().uuidString)").path
    try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
    return realpath(path, nil).map { pointer -> String in defer { free(pointer) }; return String(cString: pointer) } ?? path
}

private func put(_ path: String, _ text: String = "1") {
    try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
    FileManager.default.createFile(atPath: path, contents: Data(text.utf8))
}

private func read(_ path: String) -> String? { try? String(contentsOfFile: path, encoding: .utf8) }

func dataLossSelftest(_ check: (Bool, String) -> Void) {
    snapshotSelftest(check)
    safeTreeSelftest(check)
    editingSelftest(check)
    remoteDeleteSelftest(check)
    outsideDiskSelftest(check)
}

private func snapshotSelftest(_ check: (Bool, String) -> Void) {
    let fm = FileManager.default
    let dir = scratch("snap")
    let saved = ScheduledTransfers.all
    defer { ScheduledTransfers.all = saved; try? fm.removeItem(atPath: dir) }
    let first = "2025-01-01_0000", second = "2025-01-02_0000"

    func item(_ name: String, mode: JobMode, keep: Int) -> ScheduledTransfer {
        let base = dir + "/" + name
        put(base + "/" + first + "/a"); put(base + "/" + second + "/a")
        put(dir + "/" + name + "-zdroj/f.txt", "obsah")
        var made = ScheduledTransfer(name: name, options: JobOptions(sources: [dir + "/" + name + "-zdroj/"], destination: base),
                                     schedule: TransferSchedule(kind: .daily, date: Date().addingTimeInterval(3600)))
        made.options.mode = mode
        made.nextRun = Date().addingTimeInterval(3600)
        made.backup = BackupSettings()
        made.backup?.style = .snapshots
        made.backup?.keep = keep
        made.backup?.snapshots = [first, second]
        made.backup?.lastGood = second
        return made
    }
    /// Jeden beh; `works` = false: prenos sa nespustí (neúspešný beh).
    func run(_ made: ScheduledTransfer, works: Bool) -> ScheduledTransfer? {
        ScheduledTransfers.all = [made]
        let scheduler = TransferScheduler()
        var job: RsyncJob?
        scheduler.start = { options in
            guard works else { return nil }
            let new = RsyncJob(options: options, tool: .current)
            new.start()
            job = new
            return new
        }
        scheduler.run(made.id)
        if works {
            spin(30) { if let job, case .running = job.state { return false }; return job != nil }
            if let job { scheduler.jobFinished(job) }
        }
        spin(10) { ScheduledTransfers.all.first?.lastResult != nil && TransferScheduler.cleaningPaths.isEmpty }
        spin(0.3)
        return ScheduledTransfers.all.first
    }
    func folders(_ made: ScheduledTransfer) -> [String] {
        ((try? fm.contentsOfDirectory(atPath: made.options.destination)) ?? []).sorted()
    }

    let failing = item("neuspech", mode: .copy, keep: 2)
    let afterFailure = run(failing, works: false)
    check(folders(failing).count == 3 && folders(failing).prefix(2) == [first, second],
          "snímky: neúspešný beh nevytlačí dobrú snímku \(folders(failing))")
    check(afterFailure?.backup?.unfinished?.count == 1 && afterFailure?.backup?.lastGood == second, "snímky: nedokončená sa zapíše zvlášť")

    let copying = item("kopia", mode: .copy, keep: 2)
    let afterCopy = run(copying, works: true)
    let kept = folders(copying)
    check(afterCopy?.lastSucceeded == true && kept.count == 2 && kept.first == second, "snímky: po úspechu sa zmaže najstaršia \(kept)")
    check(!fm.fileExists(atPath: copying.options.destination + "/" + (kept.last ?? "") + "/" + BackupSettings.unfinishedMarker),
          "snímky: dokončená je bez značky")

    let moving = item("presun", mode: .move, keep: 1)
    let afterMove = run(moving, works: true)
    check(folders(moving).count == 3, "snímky pri presune: staré sa nikdy nezmažú \(folders(moving))")
    check(afterMove?.lastSucceeded == true && afterMove?.lastResult?.contains(L("Staré snímky sa nemažú: pri presune sú v nich jediné kópie súborov.")) == true,
          "snímky pri presune: plán to povie")

    var options = JobOptions(sources: [dir + "/kopia-zdroj/"], destination: dir + "/kopia")
    options.mode = .move
    let editor = ScheduleEditor()
    let fresh = editor.build(options: options, name: "n")
    editor.select(kind: 2, style: 2)
    check(!editor.selftestSnapshots.offered && editor.selftestSnapshots.selected != .snapshots, "editor: pri presune sa snímky nedajú zapnúť")
    var old = item("ulozeny", mode: .move, keep: 2)
    old.options.mode = .move
    let second_ = ScheduleEditor()
    let existing = second_.build(options: old.options, name: "n", existing: old)
    second_.select(kind: 2, style: 2)
    check(second_.selftestSnapshots.selected == .snapshots && !second_.selftestSnapshots.keepShown
          && !second_.selftestSnapshots.note.isEmpty, "editor: uložený presun so snímkami povie, že staré sa nemažú")
    _ = (fresh, existing)
}

private func safeTreeSelftest(_ check: (Bool, String) -> Void) {
    let fm = FileManager.default
    let dir = scratch("tree")
    defer { try? fm.removeItem(atPath: dir); SafeTree.beforeOpen = nil }
    func remove(_ folder: String, _ name: String) -> Bool {
        let fd = open(folder, O_RDONLY | O_DIRECTORY)
        defer { close(fd) }
        return fd >= 0 && SafeTree.remove(fd, name)
    }

    put(dir + "/vonku/ostane"); put(dir + "/base/snimka/sub/x")
    SafeTree.beforeOpen = { name in
        guard name == "sub" else { return }
        try? fm.moveItem(atPath: dir + "/base/snimka/sub", toPath: dir + "/bokom")
        try? fm.createSymbolicLink(atPath: dir + "/base/snimka/sub", withDestinationPath: dir + "/vonku")
    }
    let swapped = remove(dir + "/base", "snimka")
    SafeTree.beforeOpen = nil
    check(!swapped && fm.fileExists(atPath: dir + "/vonku/ostane"), "mazanie stromu: priečinok vymenený za odkaz nikam nezavedie")

    let limit = SafeTree.maxOpen
    SafeTree.maxOpen = 3
    put(dir + "/base/hlboko/" + Array(repeating: "d", count: 12).joined(separator: "/") + "/f")
    check(remove(dir + "/base", "hlboko") && !fm.fileExists(atPath: dir + "/base/hlboko"), "mazanie stromu: hlboký strom")
    SafeTree.maxOpen = limit

    // Diakritika na exFAT (malý obraz disku).
    let image = dir + "/exfat.dmg", mount = dir + "/disk"
    func tool(_ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
    try? fm.createDirectory(atPath: mount, withIntermediateDirectories: true)
    guard tool(["create", "-size", "16m", "-fs", "ExFAT", "-volname", "RSCTSAFE", image]),
          tool(["attach", "-nobrowse", "-mountpoint", mount, image]) else {
        return check(false, "mazanie stromu: obraz exFAT sa podarilo vytvoriť a pripojiť")
    }
    defer { _ = tool(["detach", "-force", mount]) }
    for name in ["č ľ š.txt", "príečinok á/žltý ô.txt", "ŕ\u{0301}/ä".decomposedStringWithCanonicalMapping, "zložené é/ú".precomposedStringWithCanonicalMapping] {
        put(mount + "/snímka/" + name)
    }
    let done = remove(mount, "snímka")
    var info = stat()
    check(done && lstat(mount + "/snímka", &info) != 0, "mazanie stromu: diakritika na exFAT")

    // Disk bez práv: otočenie aj prevod obrázka fungujú.
    let photo = mount + "/foto.png"
    let pixels = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    try? pixels?.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: photo))
    var turned = false
    do {
        try QuickActions.rotate([photo], .right)
        turned = NSBitmapImageRep(data: fm.contents(atPath: photo) ?? Data())?.pixelsWide == 20
    } catch {}
    let converted = (try? QuickActions.convert([photo], to: .jpeg)) ?? []
    check(turned && converted.count == 1, "exFAT: otočenie a prevod obrázka fungujú")
}

private func editingSelftest(_ check: (Bool, String) -> Void) {
    let fm = FileManager.default
    let dir = scratch("edit")
    var editors: [RemoteEditor] = []   // sledovanie drží len nezadržaný odkaz
    defer { editors.removeAll(); try? fm.removeItem(atPath: dir) }
    let root = URL(fileURLWithPath: dir + "/edit", isDirectory: true)
    let remote = RemoteLocation("user@example.invalid:/srv/pozn.txt")!
    var server = RemoteEditor.FileState(time: 1_000_000, size: 5)
    var sendStatus: Int32 = 1, sent = 0, changedAsked = 0, failures = 0
    var unsentChoice = RemoteEditor.UnsentChoice.later, changedChoice = RemoteEditor.ChangedChoice.keep
    func make() -> RemoteEditor {
        let editor = RemoteEditor(root: root)
        editor.probe = { _, done in done(.file(server)) }
        editor.send = { local, _, done in
            sent += 1
            if sendStatus == 0, let state = RemoteEditor.state(of: local) { server = state }
            done(sendStatus, "spojenie spadlo")
        }
        editor.askUnsent = { _, done in done(unsentChoice) }
        editor.askChanged = { _, _, done in changedAsked += 1; done(changedChoice) }
        editor.chooseDestination = { URL(fileURLWithPath: dir + "/inam-" + $0) }
        editor.onFailure = { _, _ in failures += 1 }
        editors.append(editor)
        return editor
    }
    func download(_ editor: RemoteEditor) -> URL {
        let local = root.appendingPathComponent(UUID().uuidString + "/pozn.txt")
        put(local.path, "stary")
        try? fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: server.time)], ofItemAtPath: local.path)
        editor.adopt(remote, local, RemoteEditor.state(of: local)!)
        return local
    }

    let editor = make()
    let clean = download(editor)
    editor.cleanUpOnQuit()
    check(!fm.fileExists(atPath: clean.path), "úprava na serveri: nezmenená kópia sa pri ukončení zmaže")
    let local = download(editor)
    put(local.path, "nove zmeny")
    editor.check()
    editor.cleanUpOnQuit()
    check(sent == 1 && failures == 1 && read(local.path) == "nove zmeny", "úprava na serveri: neodoslaná kópia ostane")

    var next = make()
    check(next.unsent().count == 1 && read(local.path) == "nove zmeny", "úprava na serveri: po štarte sa ponúkne")
    server = .init(time: 2_000_000, size: 9)
    sendStatus = 0
    unsentChoice = .send
    next.offerUnsent()
    check(changedAsked == 1 && sent == 1 && fm.fileExists(atPath: local.path), "úprava na serveri: zmenený súbor sa bez otázky neprepíše")
    next = make()
    changedChoice = .overwrite
    next.offerUnsent()
    next.cleanUpOnQuit()
    check(sent == 2 && !fm.fileExists(atPath: local.path), "úprava na serveri: po odoslaní sa kópia zmaže")

    for choice in [RemoteEditor.UnsentChoice.save, .discard] {
        sendStatus = 1
        let editor = make()
        let copy = download(editor)
        put(copy.path, "iné zmeny")
        editor.check()
        unsentChoice = choice
        make().offerUnsent()
        check(!fm.fileExists(atPath: copy.path), "úprava na serveri: \(choice)")
    }
    check(read(dir + "/inam-pozn.txt") == "iné zmeny", "úprava na serveri: uloženie inam")

    // Zápis o práve stiahnutej kópii zlyhá (na jeho mieste je priečinok).
    let blocked = make()   // pred prípravou: nový editor po štarte upratuje
    let folder = root.appendingPathComponent(UUID().uuidString)
    put(folder.path + "/pozn.txt", "stary")
    put(folder.path + ".json/x")
    let refused = blocked.adopt(remote, folder.appendingPathComponent("pozn.txt"), server)
    check(refused != nil && !fm.fileExists(atPath: folder.path), "úprava na serveri: bez zápisu sa kópia neotvorí a zmaže")
}

private func remoteDeleteSelftest(_ check: (Bool, String) -> Void) {
    let fm = FileManager.default
    let home = scratch("home")
    defer { try? fm.removeItem(atPath: home) }
    func run(_ command: String) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", command]
        process.currentDirectoryURL = URL(fileURLWithPath: home)   // ssh začína v domovskom priečinku
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return -1 }
        process.waitUntilExit()
        return process.terminationStatus
    }
    put(home + "/a b/č.txt")
    guard let command = CommanderWindowController.remoteDeleteCommand(["~/a b"]) else { return check(false, "server: príkaz na zmazanie") }
    check(run(command) == 0 && !fm.fileExists(atPath: home + "/a b"), "server: ~/ sa naozaj zmaže")
    check(run(command) != 0, "server: čo tam nie je, sa neohlási ako zmazané")
    check(["~", "~/", "~/.", "/", "..", "", "~//etc/x", "~/a/../..", "x/..", "//", "./"].allSatisfy { CommanderWindowController.remoteDeleteCommand([$0]) == nil },
          "server: domovský priečinok ani absolútna cesta za ~/ sa nemaže")
    // Domovský priečinok a nadradený zapísaný celou cestou: zastaví ho až server.
    put(home + "/sub/x")
    let script = { (path: String) in "HOME=\(SSH.quote(home + "/sub")); " + (CommanderWindowController.remoteDeleteCommand([path]) ?? "exit 9") }
    check(run(script(home + "/sub")) == 1 && run(script(home)) == 1 && fm.fileExists(atPath: home + "/sub/x"),
          "server: domovský priečinok celou cestou ani priečinok nad ním sa nemaže")
    try? fm.createSymbolicLink(atPath: home + "/odkaz domov", withDestinationPath: home + "/sub")
    check(run(script(home + "/odkaz domov")) == 0 && (try? fm.destinationOfSymbolicLink(atPath: home + "/odkaz domov")) == nil
          && fm.fileExists(atPath: home + "/sub/x"), "server: odkaz na domovský priečinok sa zmaže len sám")
    // Prihlasovací shell na serveri môže byť tcsh: skript ide cez „sh -c“.
    if fm.isExecutableFile(atPath: "/bin/tcsh") {
        put(home + "/tcsh čo's \\ !\\' x/x")
        let tcsh = Process()
        tcsh.executableURL = URL(fileURLWithPath: "/bin/tcsh")
        tcsh.arguments = ["-f", "-c", SSH.sh(CommanderWindowController.remoteDeleteCommand(["~/tcsh čo's \\ !\\' x"]) ?? "exit 9")]
        tcsh.currentDirectoryURL = URL(fileURLWithPath: home)
        let started = (try? tcsh.run()) != nil
        if started { tcsh.waitUntilExit() }
        check(started && tcsh.terminationStatus == 0 && !fm.fileExists(atPath: home + "/tcsh čo's \\ !\\' x"), "server s tcsh: zmazanie prejde")
    }
    check(!SpaceUsage.command("~/x").contains("~/"), "server: ~/ aj pri veľkosti priečinkov")
}

private func outsideDiskSelftest(_ check: (Bool, String) -> Void) {
    let mounts = PathProbe.mounts, before = PathProbe.beforeAnswer
    let gate = DispatchSemaphore(value: 0)
    defer { PathProbe.mounts = mounts; PathProbe.beforeAnswer = before; for _ in 0..<5 { gate.signal() } }
    PathProbe.mounts = { mounts() + [NetworkVolumes.Mount(point: "/rsc-mlci", type: "smbfs", network: true, source: "t")] }
    PathProbe.beforeAnswer = { if $0.hasPrefix("/rsc-mlci") { gate.wait() } }
    let began = Date()
    let found = (1...20).compactMap { FavoritesTransfer.sanitized(.init(path: "/rsc-mlci/p\($0)")) }
    check(found.count == 20 && Date().timeIntervalSince(began) < 3, "import obľúbených: mlčiaci disk zdrží len raz")
    check(!FilePane.applications(for: URL(fileURLWithPath: "/rsc-mlci/a.txt")).isEmpty, "Otvoriť pomocou: na inom disku podľa prípony")
}

func rotationDataSelftest(_ check: (Bool, String) -> Void) {
    let fm = FileManager.default
    let dir = scratch("rotate")
    defer { try? fm.removeItem(atPath: dir) }
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 20, bitsPerSample: 8, samplesPerPixel: 4,
                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let tiff = dir + "/strany.tiff"
    if let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: tiff) as CFURL, "public.tiff" as CFString, 3, nil),
       let page = image.cgImage {
        for _ in 0..<3 { CGImageDestinationAddImage(destination, page, nil) }
        _ = CGImageDestinationFinalize(destination)
    }
    let bytes = fm.contents(atPath: tiff)
    var refused = false
    do { try QuickActions.rotate([tiff], .right) } catch { refused = true }
    check(refused && bytes != nil && fm.contents(atPath: tiff) == bytes, "otočenie: viacstranový TIFF ostane celý")

    for (name, linked) in [("a.png", false), ("b.png", true)] {
        let path = dir + "/" + name
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        _ = setxattr(path, "com.example.note", "note", 4, 0, 0)
        chmod(path, 0o640)
        if linked { link(path, dir + "/odkaz-" + name) }
        do { try QuickActions.rotate([path], .right) } catch { check(false, "otočenie: \(error)") }
        var info = stat()
        let ok = stat(path, &info) == 0 && info.st_mode & 0o777 == 0o640 && getxattr(path, "com.example.note", nil, 0, 0, 0) == 4
        let turned = NSBitmapImageRep(data: fm.contents(atPath: path) ?? Data())?.pixelsWide == 20
        check(ok && turned, "otočenie: práva a atribúty ostanú\(linked ? " (súbor s pevným odkazom)" : "")")
    }

    // Súbor vymenený počas otáčania za odkaz: cez odkaz sa nič nemení.
    let outside = dir + "/cudzi"
    put(outside, "nedotknuteľné")
    chmod(outside, 0o600)
    let saved = QuickActions.sipsTool
    defer { QuickActions.sipsTool = saved }
    let fake = dir + "/sips-swap"
    put(fake, "#!/bin/sh\nfor a; do last=$a; done\nrm -f \"$last\"; ln -s '\(outside)' \"$last\"\n")
    chmod(fake, 0o755)
    QuickActions.sipsTool = fake
    let swapOriginal = dir + "/sips-swap-original"
    for (name, script) in [("c.png", fake), ("d.png", swapOriginal)] {
        let path = dir + "/" + name
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        _ = setxattr(path, "com.example.swap", "x", 1, 0, 0)
        chmod(path, 0o4755)
        put(swapOriginal, "#!/bin/sh\nfor a; do last=$a; done\nrm -f '\(path)'; ln -s '\(outside)' '\(path)'\nprintf x >> \"$last\"\n")
        chmod(swapOriginal, 0o755)
        QuickActions.sipsTool = script
        var failed = false
        do { try QuickActions.rotate([path], .right) } catch { failed = true }
        var info = stat()
        let untouched = stat(outside, &info) == 0 && info.st_mode & 0o7777 == 0o600 && getxattr(outside, "com.example.swap", nil, 0, 0, 0) < 0
        check(failed && untouched && read(outside) == "nedotknuteľné", "otočenie: podstrčený odkaz nikam nezavedie (\(name))")
    }
    QuickActions.sipsTool = saved
    let suid = dir + "/e.png"
    try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: suid))
    chmod(suid, 0o4755)
    var bits = stat()
    try? QuickActions.rotate([suid], .right)
    check(stat(suid, &bits) == 0 && bits.st_mode & 0o7777 == 0o755, "otočenie: setuid sa neobnoví")

    // Skupina a ACL ostávajú aj na novom súbore.
    var groups = [gid_t](repeating: 0, count: 64)
    let count = getgroups(64, &groups)
    let grouped = dir + "/f.png"
    try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: grouped))
    var made = stat()
    _ = stat(grouped, &made)
    if let other = groups.prefix(Int(max(0, count))).first(where: { $0 != made.st_gid }), chown(grouped, uid_t.max, other) == 0 {
        chmod(grouped, 0o660)
        let acl = Process()
        acl.executableURL = URL(fileURLWithPath: "/bin/chmod")
        acl.arguments = ["+a", "everyone deny execute", grouped]
        try? acl.run()
        acl.waitUntilExit()
        var turned = false
        do { try QuickActions.rotate([grouped], .right); turned = true } catch {}
        var after = stat()
        let list = acl_get_file(grouped, ACL_TYPE_EXTENDED)
        defer { if let list { acl_free(UnsafeMutableRawPointer(list)) } }
        check(turned && stat(grouped, &after) == 0 && after.st_gid == other && after.st_mode & 0o777 == 0o660 && list != nil, "otočenie: skupina a ACL ostanú")
    }

    // Prevod nespraví zo súkromnej fotky verejnú.
    let secret = dir + "/g.png"
    try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: secret))
    chmod(secret, 0o600)
    var converted = stat()
    let new = (try? QuickActions.convert([secret], to: .jpeg))?.first
    check(new.map { stat($0, &converted) == 0 && converted.st_mode & 0o777 == 0o600 } == true, "prevod: súkromný súbor ostane súkromný")

    // Originál zmenený počas otáčania: novší obsah ostane.
    let newer = dir + "/h.png"
    try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: newer))
    let edit = dir + "/sips-edit"
    put(edit, "#!/bin/sh\nfor a; do last=$a; done\nprintf 'novsie' > '\(newer)'\nprintf x >> \"$last\"\n")
    chmod(edit, 0o755)
    QuickActions.sipsTool = edit
    var kept = false
    do { try QuickActions.rotate([newer], .right) } catch { kept = true }
    QuickActions.sipsTool = saved
    check(kept && read(newer) == "novsie", "otočenie: medzitým zmenený súbor sa neprepíše")

    // Práva sa nikdy nerozšíria.
    check(QuickActions.keptMode(0o660, made: 0o644, sameOwner: false, sameGroup: true) == 0o640
          && QuickActions.keptMode(0o600, made: 0o644, sameOwner: false, sameGroup: true) == 0o600
          && QuickActions.keptMode(0o4755, made: 0o600, sameOwner: true, sameGroup: true) == 0o755,
          "práva: po cudzom vlastníkovi len prienik, setuid nikdy")
    check(QuickActions.keptMode(0o660, made: 0o644, sameOwner: true, sameGroup: false) == 0o600
          && QuickActions.keptMode(0o654, made: 0o644, sameOwner: true, sameGroup: false) == 0o644
          && QuickActions.keptMode(0o670, made: 0o666, sameOwner: false, sameGroup: false) == 0o600,
          "práva: iná skupina nedostane viac než ostatní")

    // Práva sa nedajú nastaviť: nič prístupnejšie sa nezverejní; keď sa práva aj tak zhodujú (disk bez práv), prevod ide.
    let setMode = QuickActions.setMode
    defer { QuickActions.setMode = setMode }
    QuickActions.setMode = { _, _ in -1 }
    for (mode, works) in [(mode_t(0o600), false), (0o644, true)] {
        let folder = dir + "/bez-prav-\(mode)"
        let path = folder + "/i.png"
        try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        chmod(path, mode)
        let before = fm.contents(atPath: path)
        let new = (try? QuickActions.convert([path], to: .jpeg)) ?? []
        let listed = (try? fm.contentsOfDirectory(atPath: folder).count) ?? 0
        check(works ? new.count == 1 && listed == 2 : new.isEmpty && listed == 1,
              "prevod: práva sa nedajú nastaviť (\(works ? "rovnaké – prejde" : "voľnejšie – nič nevznikne"))")
        var failed = false
        do { try QuickActions.rotate([path], .right) } catch { failed = true }
        check(failed != works && (fm.contents(atPath: path) == before) != works,
              "otočenie: práva sa nedajú nastaviť (\(works ? "rovnaké – prejde" : "voľnejšie – originál ostane"))")
    }
    QuickActions.setMode = setMode

    // ACL: zákaz aj povolenie ostanú, zdedené z priečinka nepribudne, „deny delete“ súbor ochráni.
    func command(_ tool: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try? process.run()
        process.waitUntilExit()
    }
    func aclText(_ path: String) -> String {
        guard let list = acl_get_file(path, ACL_TYPE_EXTENDED) else { return "" }
        defer { acl_free(UnsafeMutableRawPointer(list)) }
        guard let text = acl_to_text(list, nil) else { return "?" }
        defer { acl_free(UnsafeMutableRawPointer(text)) }
        return String(cString: text)
    }
    let acls = dir + "/acl"
    defer { command("/bin/chmod", ["-R", "-N", acls]) }
    for (name, entry, inherited, works) in [("deny", "everyone deny execute", false, true), ("allow", "everyone allow read", false, true),
                                            ("zdedene", "everyone allow read,file_inherit", true, true),
                                            ("nezmazat", "everyone deny delete", false, false)] {
        let folder = acls + "/" + name, path = folder + "/k.png"
        try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        command("/bin/chmod", ["+a", entry, inherited ? folder : path])
        let before = aclText(path), bytes = fm.contents(atPath: path)
        var failed = false
        do { try QuickActions.rotate([path], .right) } catch { failed = true }
        let same = fm.contents(atPath: path) == bytes
        check((works ? !failed && !same : failed && same) && aclText(path) == before && before.isEmpty == inherited
              && (try? fm.contentsOfDirectory(atPath: folder)) == ["k.png"], "otočenie: ACL (\(name))")
    }

    // Prevod a ACL: zdedené z priečinka nepribudne (ani na pracovnom priečinku), zákaz originálu sa prenesie.
    for (name, entry, inherited, works) in [("zdedene", "everyone allow read,file_inherit,directory_inherit", true, true),
                                            ("deny", "everyone deny execute", false, true),
                                            ("nezmazat", "everyone deny delete", false, false)] {
        let folder = acls + "/prevod-" + name, path = folder + "/n.png"
        try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        command("/bin/chmod", ["+a", entry, inherited ? folder : path])
        let new = (try? QuickActions.convert([path], to: .jpeg))?.first
        let listed = (try? fm.contentsOfDirectory(atPath: folder).sorted()) ?? []
        check(works ? new.map { aclText($0) == aclText(path) } == true && listed == ["n.jpg", "n.png"] : new == nil && listed == ["n.png"],
              "prevod: ACL (\(name))")
        if inherited {
            let work = try? PDFTools.makeWork(in: folder)
            check(work.map { aclText($0).isEmpty } == true, "pracovný priečinok nededí ACL")
            if let work { try? fm.removeItem(atPath: work) }
        }
    }

    // Prevod: originál vymenený počas behu sips – obsah aj práva sú z pôvodného; odkaz na obrázok sa prevedie.
    let swapped = dir + "/l.png"
    put(swapped, "povodny obsah")
    chmod(swapped, 0o600)
    let swapping = dir + "/sips-swap-convert"
    put(swapping, "#!/bin/sh\nfor a; do [ \"$a\" = --out ] && in=$prev; prev=$a; done\nrm -f '\(swapped)'; ln -s '\(outside)' '\(swapped)'\ncp \"$in\" \"$a\"\n")
    chmod(swapping, 0o755)
    QuickActions.sipsTool = swapping
    let result = (try? QuickActions.convert([swapped], to: .jpeg))?.first
    QuickActions.sipsTool = saved
    var made2 = stat()
    check(result.map { read($0) == "povodny obsah" && stat($0, &made2) == 0 && made2.st_mode & 0o777 == 0o600 } == true,
          "prevod: vymenený originál nepodstrčí cudzí obsah")
    let elsewhere = dir + "/inde", linked = dir + "/m.png"
    try? fm.createDirectory(atPath: elsewhere, withIntermediateDirectories: true)
    try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: elsewhere + "/foto.png"))
    try? fm.createSymbolicLink(atPath: linked, withDestinationPath: elsewhere + "/foto.png")
    let through = (try? QuickActions.convert([linked], to: .jpeg))?.first
    check(through == dir + "/m.jpg" && through.flatMap { QuickActions.pixelSize($0) }?.0 == 40, "prevod: cez odkaz ako doteraz")

    // Priečinok bez práva zápisu: súbor ostane a povie sa to.
    let locked = dir + "/zamknuty-priecinok"
    try? fm.createDirectory(atPath: locked, withIntermediateDirectories: true)
    try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: locked + "/j.png"))
    let whole = fm.contents(atPath: locked + "/j.png")
    chmod(locked, 0o555)
    var said = false
    do { try QuickActions.rotate([locked + "/j.png"], .right) } catch { said = true }
    chmod(locked, 0o755)
    check(said && fm.contents(atPath: locked + "/j.png") == whole, "otočenie: v priečinku bez zápisu ostane súbor celý")
}
#endif
