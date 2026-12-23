// Self-test mazania na pozadí (--delete-selftest). Na skutočný Kôš nesiaha: presun do Koša nahrádza presun do
// priečinka v dočasnom adresári. To isté pre Qt okno je v linux/qt_selftest.py.
#if canImport(AppKit)
import AppKit

enum DeletionsTests {
    /// Náhrada Koša: presunie do `bin`, voliteľne pomaly; položky s „locked“ v mene zlyhajú.
    private final class FakeTrash {
        let bin: String
        var delay: TimeInterval = 0
        private let lock = NSLock()
        private var calls: [String] = []
        var seen: [String] { lock.lock(); defer { lock.unlock() }; return calls }
        init(bin: String) { self.bin = bin }
        func reset() { lock.lock(); calls = []; lock.unlock() }

        func trash(_ path: String) throws {
            lock.lock(); calls.append(path); lock.unlock()
            Thread.sleep(forTimeInterval: delay)
            if (path as NSString).lastPathComponent.contains("locked") {
                throw NSError(domain: "test", code: 1, userInfo: [NSLocalizedDescriptionKey: "no trash here"])
            }
            try FileManager.default.moveItem(atPath: path, toPath: bin + "/" + UUID().uuidString)
        }
    }

    static func run() -> Int32 {
        _ = NSApplication.shared
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("rsc-delete-\(UUID().uuidString)").resolvingSymlinksInPath().path
        let bin = base + "/bin"
        try? fm.createDirectory(atPath: bin, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: base) }
        var failed = 0
        func check(_ ok: Bool, _ what: String) {
            print((ok ? "ok   " : "FAIL ") + what)
            if !ok { failed += 1 }
        }
        @discardableResult
        func spin(_ seconds: TimeInterval, until done: () -> Bool) -> Bool {
            let end = Date().addingTimeInterval(seconds)
            while !done() && Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02)) }
            return done()
        }
        func exists(_ path: String) -> Bool { DeleteIdentity.of(path) != nil }
        /// Nový priečinok s `count` vymyslenými súbormi.
        func folder(_ name: String, _ count: Int, prefix: String = "photo") -> (path: String, files: [String]) {
            let path = base + "/" + name
            try? fm.createDirectory(atPath: path, withIntermediateDirectories: true)
            let files = (0..<count).map { "\(path)/\(prefix) \(String(format: "%03d", $0)).jpg" }
            for file in files { fm.createFile(atPath: file, contents: Data("x".utf8)) }
            return (path, files)
        }

        let fake = FakeTrash(bin: bin)
        DeleteJob.trashItem = fake.trash
        let realQuestion = Deletions.askPermanent   // skutočné okno sa preveruje samostatne
        var asked: [[String]] = []
        var answer = false
        var warnings: [String] = []
        Deletions.askPermanent = { failed, _, reply in asked.append(failed); reply(answer) }
        Deletions.warn = { title, text, _ in warnings.append(title + " " + text) }
        func idle() -> Bool { !Deletions.isActive }
        var result: (removed: [String], failed: [String])?
        func done(_ removed: [String], _ failed: [String]) { result = (removed, failed) }

        // Pomalé mazanie: hlavné vlákno beží ďalej, okno sa ukáže až po pol sekunde, panel sa dá prechádzať
        let slow = folder("invoices", 30)
        let other = folder("notes", 2, prefix: "note")
        let pane = FilePane(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        pane.navigate(to: slow.path)
        fake.delay = 0.1
        var ticks = 0
        let timer = Timer(timeInterval: 0.05, repeats: true) { _ in ticks += 1 }
        RunLoop.main.add(timer, forMode: .common)
        let began = Date()
        check(Deletions.trash(slow.files, host: nil, offerPermanent: true, completion: done), "mazanie sa spustilo")
        check(Date().timeIntervalSince(began) < 0.5 && Deletions.panels.isEmpty, "volanie nečaká a okno ešte nie je")
        check(Deletions.affects(slow.path) && !Deletions.affects(other.path), "dotknutý je len priečinok, v ktorom sa maže")
        check(!Deletions.trash([slow.files[29]], host: nil, offerPermanent: true) && !Deletions.trash([slow.path], host: nil, offerPermanent: true)
              && warnings.count == 2, "tá istá cesta ani priečinok nad ňou sa nezačne mazať druhýkrát")
        check(spin(3) { !Deletions.panels.isEmpty }, "po pol sekunde sa ukáže okno priebehu")
        guard let panel = Deletions.panels.first else { return 1 }
        check(panel.panel.isVisible && !panel.bar.isIndeterminate && !panel.count.stringValue.isEmpty && Deletions.note != nil,
              "okno má počet a stavový riadok priebeh: \(panel.count.stringValue)")
        check(ticks >= 3, "slučka udalostí počas mazania beží (\(ticks) tikov)")
        check(pane.entries.filter { $0.name != ".." }.count == 30, "panel sa počas mazania po každom súbore neobnovuje")
        pane.navigate(to: other.path)
        check(pane.entries.contains { $0.name == "note 001.jpg" }, "počas mazania sa dá otvoriť iný priečinok")
        panel.hideButton.performClick(nil)
        _ = spin(0.3) { false }
        check(!panel.panel.isVisible && Deletions.isActive && Deletions.note != nil, "Skryť: okno zmizne, mazanie aj stavový riadok ostávajú")
        Deletions.showPanels()
        panel.panel.performClose(nil)
        check(!panel.panel.isVisible && !fake.seen.isEmpty && !Deletions.jobs[0].isCancelled, "zatváracie tlačidlo okno len skryje")
        Deletions.showPanels()
        panel.stopButton.performClick(nil)
        check(spin(5, until: idle), "Zastaviť mazanie ukončí")
        _ = spin(0.3) { result != nil }
        let remaining = slow.files.filter(exists).count
        check(remaining > 0 && remaining + (result?.removed.count ?? 0) == 30 && result?.failed.isEmpty == true,
              "po Zastaviť ostali nespracované súbory (\(remaining)) a výsledok hovorí, koľko sa presunulo")
        check(asked.isEmpty, "nespracované sa neponúkajú na zmazanie natrvalo")
        check(pane.path == other.path, "po skončení sa panel nevracia späť")
        timer.invalidate()
        fake.delay = 0

        // Jediná položka: neurčitý priebeh
        let one = folder("single", 3)
        fake.delay = 1.0
        Deletions.trash([one.path], host: nil, offerPermanent: true)
        check(spin(3) { !Deletions.panels.isEmpty } && Deletions.panels[0].bar.isIndeterminate, "jediný priečinok: neurčitý priebeh")
        spin(5, until: idle)
        fake.delay = 0

        // Neúspešné: otázka raz, predvolené nie; natrvalo len po potvrdení
        let mixed = folder("mixed", 3)
        let locked = ["locked a.jpg", "locked b.jpg"].map { mixed.path + "/" + $0 }
        for file in locked { fm.createFile(atPath: file, contents: Data("x".utf8)) }
        asked = []; result = nil; answer = false
        Deletions.trash(mixed.files + locked, host: nil, offerPermanent: true, completion: done)
        spin(5) { result != nil }
        check(asked == [locked] && locked.allSatisfy(exists) && !mixed.files.contains(where: exists),
              "neúspešné sa ponúknu jednou otázkou a bez súhlasu ostanú")
        check(result?.failed == locked, "výsledok vymenuje neúspešné")
        asked = []; result = nil; answer = true
        Deletions.trash(locked, host: nil, offerPermanent: true, completion: done)
        check(spin(5) { result != nil } && !locked.contains(where: exists) && result?.removed.count == 2 && result?.failed.isEmpty == true,
              "po súhlase sa zmažú natrvalo")

        // Zmenená položka sa nezmaže; odkaz sa zmaže sám a jeho cieľ ostane
        let safe = folder("target", 2)
        let linked = folder("linked", 1)
        try? fm.createSymbolicLink(atPath: linked.path + "/shortcut", withDestinationPath: safe.path)
        let replaced = linked.path + "/locked c.jpg"
        fm.createFile(atPath: replaced, contents: Data("old".utf8))
        result = nil; warnings = []
        Deletions.askPermanent = { failed, _, reply in
            asked.append(failed)
            // Kým je otázka otvorená, súbor nahradí iný súbor s rovnakým menom (iný inode, rovnaký druh).
            fm.createFile(atPath: replaced + ".new", contents: Data("another file".utf8))
            _ = rename(replaced + ".new", replaced)
            reply(true)
        }
        Deletions.trash([replaced], host: nil, offerPermanent: true, completion: done)
        check(spin(5) { result != nil } && fm.contents(atPath: replaced) == Data("another file".utf8) && result?.failed == [replaced] && warnings.count == 1,
              "medzitým nahradená položka sa nezmaže")
        result = nil
        check(Deletions.permanent([linked.path], host: nil, completion: done) && spin(5) { result != nil }, "zmazanie natrvalo dobehlo")
        check(!exists(linked.path) && safe.files.allSatisfy(exists), "odkaz sa nesledoval: cieľ ostal")
        let shortcut = base + "/shortcut"
        try? fm.createSymbolicLink(atPath: shortcut, withDestinationPath: safe.path)
        result = nil
        check(Deletions.permanent([shortcut], host: nil, completion: done) && spin(5) { result != nil } && !exists(shortcut)
              && safe.files.allSatisfy(exists), "označený odkaz: zmaže sa len on")
        Deletions.askPermanent = { failed, _, reply in asked.append(failed); reply(answer) }

        // Skutočná otázka na zmazanie natrvalo: bežné klávesy ju nikdy nepotvrdia
        let host = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.makeKeyAndOrderFront(nil)
        Deletions.armDelay = 0.3
        func pump(_ seconds: Double) {
            let end = Date().addingTimeInterval(seconds)
            repeat {
                while let event = NSApp.nextEvent(matching: .any, until: nil, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            } while Date() < end
        }
        /// Otvorí skutočné okno, pošle klávesy a vráti odpoveď (nil = okno ostalo otvorené).
        func question(_ keys: [(UInt16, String, NSEvent.ModifierFlags)], armed: Bool = true, click: Bool = false) -> Bool? {
            var reply: Bool?
            realQuestion(["/made-up/notes.txt"], host) { reply = $0 }
            guard let alert = Deletions.question else { return nil }
            if armed { pump(0.6) }
            for (code, characters, flags) in keys {
                guard Deletions.question != nil,
                      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: alert.window.windowNumber, context: nil, characters: characters,
                                                   charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code) else { break }
                NSApp.postEvent(event, atStart: false)
                pump(0.05)
            }
            if click { alert.buttons[0].performClick(nil) }
            pump(0.3)
            let answered = reply
            if Deletions.question != nil {
                alert.buttons[1].performClick(nil)
                pump(0.3)
            }
            return answered
        }
        let space: (UInt16, String, NSEvent.ModifierFlags) = (49, " ", [])
        let enter: (UInt16, String, NSEvent.ModifierFlags) = (36, "\r", [])
        let shortcutKey: (UInt16, String, NSEvent.ModifierFlags) = (51, "\u{7f}", [.command, .option])
        let moves: [(UInt16, String, NSEvent.ModifierFlags)] = [(123, "\u{F702}", []), (124, "\u{F703}", []), (125, "\u{F701}", []),
                                                               (126, "\u{F700}", []), (48, "\t", []), (48, "\u{19}", [.shift])]
        check(moves.allSatisfy { question([$0, space]) == nil && question([$0, enter]) == false },
              "otázka: šípky a Tab neposunú výber, medzerník ani Enter potom nezmažú")
        check(question([space, (51, "\u{7f}", []), (51, "\u{7f}", [.command]), (117, "\u{F728}", []), (16, "y", [])]) == nil,
              "otázka: medzerník, ⌫, ⌘⌫ (mazanie v paneloch) ani písmená nestlačia nič")
        check(question([enter]) == false && question([(76, "\u{3}", [])]) == false && question([(53, "\u{1b}", [])]) == false,
              "otázka: Enter aj Esc = Zrušiť")
        check(question([shortcutKey]) == true, "otázka: ⌥⌘⌫ zmaže")
        check(question([shortcutKey], armed: false) == nil, "otázka: hneď po otvorení nezmaže ani skratka")
        check(question([], armed: false, click: true) == nil && question([], click: true) == true,
              "otázka: tlačidlo sa dá stlačiť až po chvíľke")
        Deletions.armDelay = 0.8
        host.orderOut(nil)

        // Obyčajné zmazanie: vnorený výber, rozrobený priečinok, výmena pod rukami
        let nest = folder("nested", 3)
        try? fm.createSymbolicLink(atPath: base + "/nest link", withDestinationPath: nest.path)
        let through = base + "/nest link/" + (nest.files[0] as NSString).lastPathComponent
        check(Deletions.withoutNested([nest.files[0], nest.path, nest.files[1]]) == [nest.path]
              && Deletions.withoutNested([base + "/nest link", through]) == [base + "/nest link", through],
              "vnorený výber: ostane len priečinok, odkaz nad položkou sa neráta")
        let holder = folder("holder", 1)
        let approved = IdentitySnapshot(holder.files)
        _ = approved.value()   // zistené pred výmenou, ako keď používateľ potvrdzuje
        _ = rename(holder.path, base + "/holder moved")
        try? fm.createDirectory(atPath: holder.path, withIntermediateDirectories: true)
        _ = rename(base + "/holder moved/" + (holder.files[0] as NSString).lastPathComponent, holder.files[0])
        result = nil
        Deletions.permanent(holder.files, host: nil, snapshot: approved, completion: done)
        check(spin(5) { result != nil } && exists(holder.files[0]) && result?.failed == holder.files,
              "natrvalo: po výmene nadradeného priečinka sa nezmaže")
        spin(5, until: idle)
        // Zastaviť uprostred priečinka: úloha sa zruší, keď zmizne prvý súbor.
        let big = folder("partial", 400)
        let stopping = DeleteJob(kind: .permanent, paths: [big.path])
        stopping.start()
        while stopping.isActive, big.files.first.map(exists) == true { usleep(100) }
        stopping.cancel()
        spin(20) { !stopping.isActive }
        if stopping.state.stopped {
            check(stopping.state.partial == big.path && stopping.resultText.contains("partial") && big.files.contains(where: exists),
                  "Zastaviť v priečinku: výsledok povie, že je zmazaný len čiastočne")
        } else {
            print("      (priečinok sa zmazal skôr, než prišlo Zastaviť – neoverené)")
        }

        // Duplicity: ostávajúci súbor sa zmenil, zmizol alebo ho maže iné mazanie
        let kept = folder("kept", 2)
        func model(_ path: String) -> Duplicates.File {
            let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return Duplicates.File(path: path, size: Int64(values?.fileSize ?? -1), modified: values?.contentModificationDate ?? .distantPast)
        }
        let group = kept.files.map(model)
        let chosen: Set<String> = [kept.files[0]]
        check(!DuplicatesController.stale([group], marked: chosen, busy: { _ in false }), "duplicity: nezmenené sa mazať dajú")
        check(DuplicatesController.stale([group], marked: chosen, busy: { $0 == kept.files[1] }), "duplicity: ostávajúci práve maže iné mazanie")
        fm.createFile(atPath: kept.files[1], contents: Data("edited meanwhile".utf8))
        check(DuplicatesController.stale([group], marked: chosen, busy: { _ in false }), "duplicity: ostávajúci sa zmenil")
        try? fm.removeItem(atPath: kept.files[1])
        check(DuplicatesController.stale([group], marked: chosen, busy: { _ in false }), "duplicity: ostávajúci zmizol")
        result = nil
        Deletions.trash([kept.files[0]], host: nil, offerPermanent: false, guardItem: { _ in false }, completion: done)
        check(spin(5) { result != nil } && exists(kept.files[0]) && result?.failed == [kept.files[0]],
              "duplicity: kontrola tesne pred presunom zabráni presunu")
        spin(5, until: idle)

        // Kontrola celého výberu pred prvou položkou (duplicity): pri zmene sa nepresunie nič
        let whole = folder("preflight", 2)
        result = nil
        Deletions.trash(whole.files, host: nil, offerPermanent: false, preflight: { false }, completion: done)
        check(spin(5) { result != nil } && whole.files.allSatisfy(exists) && result?.removed.isEmpty == true,
              "kontrola celého výberu pred presunom: nič sa nepresunie")
        spin(5, until: idle)

        // Prázdny súbor s iným číslom (FAT/exFAT) je stále ten istý, neprázdny nie
        let identity = { (inode: ino_t, empty: Bool) in
            DeleteIdentity(device: 1, inode: inode, type: S_IFREG, parentDevice: 1, parentInode: 2, empty: empty)
        }
        check(identity(5, true).matches(identity(9, true)) && !identity(5, false).matches(identity(9, false))
              && !identity(5, true).matches(identity(9, false)), "prázdny súbor: iné číslo nevadí, pri neprázdnom áno")
        // Na bežnom disku (APFS) má aj prázdny súbor stále číslo: úľava tam neplatí
        let stableEmpty = base + "/stable empty"
        fm.createFile(atPath: stableEmpty, contents: Data())
        check(!Shred.unstableInodes(base) && DeleteIdentity.of(stableEmpty)?.empty == false,
              "prázdny súbor na bežnom disku: iné číslo znamená iný súbor")

        // Otázka za iným listom: ukáže sa (a začne odpočítavať) až po ňom; naraz je len jedna
        Deletions.armDelay = 0.3
        host.makeKeyAndOrderFront(nil)
        let blocker = NSAlert()
        blocker.messageText = "made-up question"
        blocker.addButton(withTitle: "OK")
        blocker.beginSheetModal(for: host) { _ in }
        pump(0.3)
        var heard: [String] = []
        realQuestion(["/made-up/one.txt"], host) { heard.append("one \($0)") }
        realQuestion(["/made-up/two.txt"], host) { heard.append("two \($0)") }
        pump(0.8)
        check(Deletions.question == nil && heard.isEmpty, "otázka za iným listom sa ešte nevytvorí ani neodpočítava")
        host.endSheet(blocker.window)
        let shown = Date().addingTimeInterval(3)
        while Deletions.question == nil, Date() < shown { pump(0.01) }
        let first = Deletions.question
        check(first?.informativeText.contains("one.txt") == true && first?.buttons[0].isEnabled == false,
              "po zatvorení listu sa ukáže prvá, tlačidlo ešte vypnuté")
        pump(0.5)
        check(first?.buttons[0].isEnabled == true && Deletions.question === first, "druhá čaká za prvou")
        first?.buttons[1].performClick(nil)
        pump(0.5)
        let second = Deletions.question
        check(heard == ["one false"] && second !== first && second?.informativeText.contains("two.txt") == true, "potom príde druhá")
        realQuestion(["/made-up/three.txt"], host) { heard.append("three \($0)") }
        Deletions.cancelAll()
        pump(0.6)
        check(Deletions.question == nil && heard == ["one false", "two false"] && host.attachedSheet == nil,
              "ukončenie appky zavrie zobrazenú a čakajúce zahodí")
        Deletions.quitting = false
        Deletions.armDelay = 0.8
        host.orderOut(nil)

        // Obyčajné zmazanie nepremenúva; prepisovanie áno (protiskúška)
        for overwrite in [false, true] {
            let watched = folder("watched \(overwrite)", 1)
            let descriptor = open(watched.files[0], O_EVTONLY)
            var events: DispatchSource.FileSystemEvent = []
            let lock = NSLock()
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.rename, .delete], queue: .global())
            source.setEventHandler { lock.lock(); events.formUnion(source.data); lock.unlock() }
            source.resume()
            let errors = Shred.run(Shred.plan(watched.files), overwrite: overwrite).errors
            usleep(300_000)
            lock.lock()
            let seen = events
            lock.unlock()
            source.cancel()
            close(descriptor)
            check(errors.isEmpty && seen.contains(.delete) && seen.contains(.rename) == overwrite,
                  overwrite ? "prepísanie súbor premenuje a zmaže" : "obyčajné zmazanie súbor nepremenuje")
        }

        // „._meno“: ak medzitým zmizlo samo, nie je to chyba; iné zmiznutie a skutočné zlyhanie sa hlásia
        let apple = Data([0, 5, 0x16, 7]) + Data(repeating: 1, count: 100)
        let sides = folder("sidecars", 1)
        let side = sides.path + "/._" + (sides.files[0] as NSString).lastPathComponent
        fm.createFile(atPath: side, contents: apple)
        var plan = Shred.plan(sides.files)
        check(plan.sidecars == [side] && plan.items.map(\.path) == [side] + sides.files, "„._meno“ ide pred svojím súborom")
        try? fm.removeItem(atPath: side)
        check(Shred.run(plan, overwrite: false).errors.isEmpty, "zmiznuté „._meno“ nie je chyba")
        check(Shred.run(plan, overwrite: false).errors.count == 1, "zmiznutý súbor sám chyba je")
        fm.createFile(atPath: sides.files[0], contents: Data("x".utf8))
        fm.createFile(atPath: side, contents: apple)
        plan = Shred.plan(sides.files)
        chmod(sides.path, 0o500)
        check(Shred.run(plan, overwrite: false).errors.count == 2 && exists(side), "„._meno“, ktoré sa nedá zmazať, sa hlási")
        chmod(sides.path, 0o700)

        // Disky FAT32 a exFAT (USB kľúče, karty): „._meno“ tam macOS maže spolu so súborom
        for (system, name) in [("ExFAT", "exfat"), ("MS-DOS FAT32", "fat32")] {
            let image = base + "/\(name).dmg", mount = base + "/mount \(name)"
            try? fm.createDirectory(atPath: mount, withIntermediateDirectories: true)
            func run(_ tool: String, _ arguments: [String]) -> Bool {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: tool)
                process.arguments = arguments
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                do { try process.run() } catch { return false }
                process.waitUntilExit()
                return process.terminationStatus == 0
            }
            guard run("/usr/bin/hdiutil", ["create", "-size", "64m", "-fs", system, "-volname", "RSCDEL", image]),
                  run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-mountpoint", mount, image]) else {
                check(false, "\(name): obraz disku sa podarilo vytvoriť a pripojiť")
                continue
            }
            defer {
                _ = run("/usr/bin/hdiutil", ["detach", "-force", mount])
                try? fm.removeItem(atPath: image)
            }
            /// Súbory, priečinok s 50 súbormi a podpriečinkom; polovica s xattr (na týchto diskoch = „._meno“).
            func fill() -> [String] {
                let folderPath = mount + "/photos"
                try? fm.createDirectory(atPath: folderPath + "/inner", withIntermediateDirectories: true)
                var files = (0..<50).map { "\(folderPath)/photo \($0).jpg" } + [folderPath + "/-first.txt", folderPath + "/inner/empty"]
                let loose = [mount + "/notes.txt", mount + "/plain.txt", mount + "/empty"]
                files += loose
                for (index, file) in files.enumerated() {
                    fm.createFile(atPath: file, contents: file.hasSuffix("empty") ? Data() : Data("made-up".utf8))
                    if index % 2 == 0 { _ = setxattr(file, "com.example.note", "note", 4, 0, 0) }
                }
                _ = setxattr(folderPath, "com.example.note", "note", 4, 0, 0)
                return [folderPath] + loose
            }
            /// Cez readdir: FileManager na týchto diskoch „._meno“ vo výpise skrýva.
            func listed(_ path: String) -> [String] {
                guard let directory = opendir(path) else { return ["?"] }
                defer { closedir(directory) }
                var names: [String] = []
                while let entry = readdir(directory) {
                    let found = withUnsafeBytes(of: entry.pointee.d_name) { String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self) }
                    if found != ".", found != ".." { names.append(found) }
                }
                return names
            }
            func left() -> [String] { listed(mount).filter { $0 != ".fseventsd" && !$0.hasPrefix(".Spotlight") && $0 != ".Trashes" } }
            var chosen = fill()
            check(left().contains { $0.hasPrefix("._") }, "\(name): na disku sú súbory „._meno“")
            result = nil; warnings = []
            Deletions.permanent(chosen, host: nil, completion: done)
            check(spin(60) { result != nil } && result?.failed.isEmpty == true && result?.removed.count == chosen.count && warnings.isEmpty && left().isEmpty,
                  "\(name): zmazať natrvalo – všetko ok, nič neostalo \(warnings) \(left())")
            spin(5, until: idle)
            for overwrite in [false, true] {
                chosen = fill()
                let outcome = Shred.plan(chosen)
                let inside = listed(mount + "/photos").filter { $0.hasPrefix("._") }.count
                check(inside > 0 && outcome.items.filter { ($0.path as NSString).deletingLastPathComponent.hasSuffix("/photos")
                    && ($0.path as NSString).lastPathComponent.hasPrefix("._") }.count == inside,
                      "\(name): plán obsahuje aj „._meno“ vnútri priečinka (\(inside))")
                let errors = outcome.problems + Shred.run(outcome, overwrite: overwrite).errors
                check(errors.isEmpty && left().isEmpty,
                      "\(name): \(overwrite ? "prepísať a zmazať" : "len zmazať") – 0 chýb, nič neostalo \(errors.prefix(3)) \(left())")
            }
        }

        // Ukončenie appky počas mazania
        let quitting = folder("quitting", 20)
        fake.delay = 0.1
        fake.reset()
        asked = []; result = nil
        let stuck = quitting.path + "/locked first.jpg"
        fm.createFile(atPath: stuck, contents: Data("x".utf8))
        Deletions.trash([stuck] + quitting.files, host: nil, offerPermanent: true, completion: done)
        spin(0.3) { false }
        let job = Deletions.jobs[0]
        check(QuitFlow.changed(asked: [], now: QuitFlow.signature(wipes: [], shreds: [], media: [], quick: [], jobs: [], scheduled: [],
                                                                 deletions: [job.id])), "ukončenie sa na bežiace mazanie pýta")
        check(AlertKeys.cancelIndex([L("Počkať"), L("Zastaviť a ukončiť")]) == 0, "Esc v otázke o ukončení znamená Počkať")
        Deletions.cancelAll()
        // To, čo robí ukončenie appky pri .terminateLater: odpovie, až keď mazanie naozaj skončí.
        var replies: [Bool] = []
        let waiting = Deletions.replyWhenIdle(limit: 10) { replies.append(job.isActive) }
        check(waiting && replies.isEmpty, "ukončenie počká na rozrobenú položku")
        check(spin(5) { !replies.isEmpty } && replies == [false], "a odpovie raz, po skončení mazania")
        check(!Deletions.replyWhenIdle(limit: 10) { replies.append(true) }, "bez mazania sa nečaká")
        check(spin(5) { !job.isActive }, "po potvrdení sa dokončí rozrobená položka")
        check(job.state.stopped && quitting.files.filter(exists).count >= 15 && fake.seen.count == job.state.processed,
              "ďalšie sa už nezačali (\(job.state.processed))")
        spin(5, until: idle)
        spin(0.3) { false }
        check(asked.isEmpty && result == nil && !Deletions.permanent(quitting.files, host: nil) && !Deletions.isActive,
              "po potvrdení ukončenia sa už nič nepýta ani nespúšťa")
        Deletions.quitting = false
        fake.delay = 0

        // Duplicity: aspoň jeden z každej skupiny ostane
        check(DuplicatesController.wouldLoseGroup([["a", "b"]], marked: ["a", "b"], busy: { _ in false })
              && !DuplicatesController.wouldLoseGroup([["a", "b"]], marked: ["a"], busy: { _ in false })
              && DuplicatesController.wouldLoseGroup([["a", "b"]], marked: ["a"], busy: { $0 == "b" }),
              "duplicity: súbor, ktorý práve maže iné mazanie, sa za ostávajúci nepočíta")
        let doubles = base + "/doubles"
        try? fm.createDirectory(atPath: doubles, withIntermediateDirectories: true)
        for name in ["one.txt", "two.txt", "three.txt"] { fm.createFile(atPath: doubles + "/" + name, contents: Data("same content".utf8)) }
        let duplicates = DuplicatesController(folder: doubles)
        check(spin(10) { !duplicates.groups.isEmpty }, "duplicity: skupina nájdená")
        duplicates.markTapped()
        fake.delay = 0.3
        fake.reset()
        duplicates.trashMarked()
        check(duplicates.deleting && !duplicates.canMark && !duplicates.canTrash, "duplicity: počas mazania sa nedá označovať ani mazať")
        duplicates.markTapped()
        duplicates.trashMarked()
        check(Deletions.jobs.count == 1, "duplicity: druhé mazanie z okna sa nespustí")
        check(spin(5) { !duplicates.deleting }, "duplicity: mazanie skončilo")
        check(((try? fm.contentsOfDirectory(atPath: doubles)) ?? []).count == 1, "duplicity: z trojice ostal jeden")

        // Overenie pred prepisovaním beží na pozadí: kým beží, je výber zamknutý; po zavretí panela sa nič nezačne.
        for name in ["one.txt", "two.txt", "three.txt"] { fm.createFile(atPath: doubles + "/" + name, contents: Data("same content".utf8)) }
        for closeMeanwhile in [false, true] {
            let checked = DuplicatesController(folder: doubles)
            check(spin(10) { !checked.groups.isEmpty }, "duplicity/prepísať: skupina nájdená")
            checked.markTapped()
            var started = 0
            checked.verifyBeforeShred { started += 1 }
            check(checked.deleting && !checked.canMark && !checked.canTrash && started == 0, "duplicity/prepísať: počas overenia je výber zamknutý")
            if closeMeanwhile { checked.closeTapped() }
            check(spin(5) { !checked.deleting }, "duplicity/prepísať: overenie skončilo")
            spin(0.2, until: { false })
            check(started == (closeMeanwhile ? 0 : 1), "duplicity/prepísať: po zavretí panela sa nezačne nič (\(started))")
        }
        spin(5, until: idle)
        return failed == 0 ? 0 : 1
    }
}
#endif
