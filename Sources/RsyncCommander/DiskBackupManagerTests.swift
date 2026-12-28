import Foundation

extension DiskBackupManager {
    /// Bez skutočných diskov, nastavení a prenosov: disk je dočasný priečinok, spustenie, čas, otázky a oznámenia sú náhrady.
    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } }
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("rsc-diskrun-" + UUID().uuidString)
        defer { try? fm.removeItem(at: dir) }
        let root = dir.path.replacingOccurrences(of: "\\", with: "/")
        let mount = root + "/disk", source = root + "/zdroj"
        try? fm.createDirectory(atPath: mount, withIntermediateDirectories: true)
        try? fm.createDirectory(atPath: source, withIntermediateDirectories: true)

        final class World {
            var disks: [DiskBackupVolume] = []
            var started: [(UUID, JobOptions)] = []
            var cancelled: [UUID] = []
            var notes: [String] = []
            var newDisk: [String] = []
            var asked: [String] = []
            var closed: [String] = []
            var ejected: [String] = []
            var pruned: [Int] = []
            var now = Date(timeIntervalSince1970: 1_790_000_000)
            var refuse = false
            var ejectProblem: String?
        }
        func make(_ world: World, _ store: DiskBackupStore) -> DiskBackupManager {
            let m = DiskBackupManager(store: store)
            m.background = { $0() }
            m.main = { $0() }
            m.scan = { world.disks }
            m.volumeAt = { point in world.disks.first { $0.mount == point } }
            m.start = { options in
                if world.refuse { return nil }
                let id = UUID()
                world.started.append((id, options))
                return id
            }
            m.cancel = { world.cancelled.append($0) }
            m.notify = { title, body in world.notes.append(title + " | " + body) }
            m.askNewDisk = { world.newDisk.append($0.identity) }
            m.askRun = { item, _ in world.asked.append(item.volume) }
            m.closeQuestion = { world.closed.append($0) }
            m.eject = { volume, done in world.ejected.append(volume.mount); done(world.ejectProblem) }
            m.prune = { _, keep in world.pruned.append(keep); return DiskBackup.Pruned() }
            m.clock = { world.now }
            return m
        }
        let disk = DiskBackupVolume(identity: "U1", mount: mount, name: "Test", total: 100, free: 50)
        func item(_ trigger: DiskBackup.Trigger = .auto) -> DiskBackup {
            var i = DiskBackup(volume: "U1", name: "Test", folder: "Rsync Commander/pc", sources: [source])
            i.trigger = trigger
            return i
        }

        // Uloženie: poškodený záznam sa preskočí
        let store = DiskBackupStore.memory()
        store.items = [item()]
        if let data = store.read(DiskBackupStore.itemsKey) as? Data, var text = String(data: data, encoding: .utf8) {
            text = "[{\"volume\":5}," + text.dropFirst()
            store.write(DiskBackupStore.itemsKey, Data(text.utf8))
        }
        expect(store.items.count == 1 && store.items.first?.volume == "U1", "poškodený záznam sa preskočí, ostatné ostanú")
        store.write(DiskBackupStore.itemsKey, Data("nezmysel".utf8))
        expect(store.items.isEmpty, "nečitateľné nastavenie = prázdny zoznam")
        expect(store.askNewDisks && store.defaultKeep == nil && store.ignoredDisks.isEmpty, "predvolené nastavenia")

        // Nový disk
        var w = World()
        var m = make(w, .memory())
        w.disks = [disk]
        m.mounted(disk)
        expect(w.newDisk == ["U1"] && w.started.isEmpty, "nový disk: otázka, nič sa nespustí")
        m.mounted(disk)
        expect(w.newDisk.count == 1, "to isté hlásenie druhýkrát sa nepýta")
        m.unmounted(mount)
        expect(w.closed == ["U1"], "disk zmizol: otázka sa zavrie")
        m.mounted(disk)
        expect(w.newDisk.count == 2, "bez „už sa nepýtať“ sa pýta pri ďalšom pripojení")
        m.ignore("U1"); m.unmounted(mount); m.mounted(disk)
        expect(w.newDisk.count == 2, "ignorovaný disk sa nepýta")
        w = World(); m = make(w, .memory()); m.store.askNewDisks = false; m.mounted(disk)
        expect(w.newDisk.isEmpty, "vypnuté otázky na nové disky")
        w = World(); m = make(w, .memory())
        var nameless = disk; nameless.identity = ""
        m.mounted(nameless)
        expect(w.newDisk.isEmpty, "disk bez identifikátora sa neponúka")

        // Spôsob spustenia po pripojení
        w = World(); m = make(w, .memory()); m.save(item(.ask)); w.disks = [disk]; m.mounted(disk)
        expect(w.asked == ["U1"] && w.started.isEmpty, "„najprv sa opýtať“: otázka")
        w = World(); m = make(w, .memory()); m.save(item(.manual)); w.disks = [disk]; m.mounted(disk)
        expect(w.asked.isEmpty && w.started.isEmpty && w.newDisk.isEmpty, "ručná záloha: nič")

        // Automatická záloha a úspešný koniec
        w = World(); m = make(w, .memory())
        var auto = item(); auto.keep = 3; auto.ejectAfter = true
        auto.sources = [source, root + "/chyba"]
        m.save(auto); w.disks = [disk]; m.mounted(disk)
        expect(w.started.count == 1, "automatická záloha sa spustí po pripojení")
        let o: JobOptions = w.started.first?.1 ?? JobOptions()
        let wanted: String = mount + "/Rsync Commander/pc"
        expect(o.mode == .copy, "beh: kopírovanie")
        expect(o.sources == [source], "beh: len existujúce zdroje")
        expect(o.destination == wanted, "beh: cieľ")
        expect(o.backupDir?.hasPrefix("_verzie/") == true, "beh: priečinok verzií")
        expect(o.title == "Záloha: Test", "beh: názov prenosu")
        let during: DiskBackup = m.items[0]
        expect(during.unfinished && during.lastRun == w.now, "počas behu nedokončená")
        expect(m.isBusy(auto.id), "počas behu zaneprázdnená")
        m.run(auto.id)
        expect(w.started.count == 1, "tá istá záloha nebeží dvakrát")
        expect(m.jobFinished(UUID(), .succeeded) == false, "cudziu úlohu nevybavuje")
        var edited = m.items[0]; edited.unfinished = false; edited.lastRun = nil
        m.save(edited)
        expect(m.items.first?.unfinished == true && m.items.first?.lastRun == w.now, "uloženie z okna neprepíše stav behu")
        expect(m.jobFinished(w.started[0].0, .succeeded), "koniec zálohy je vybavený")
        let after: DiskBackup = m.items[0]
        expect(after.lastSuccess == w.now && !after.unfinished, "úspech sa zapíše")
        expect(!m.isBusy(auto.id), "po behu voľná")
        expect(m.items.first?.lastResult?.contains("chyba") == true, "vynechaný zdroj je vo výsledku pomenovaný")
        expect(w.pruned == [3] && w.ejected == [mount], "upratovanie a vysunutie po úspechu")
        expect(w.notes.count == 1 && !w.notes[0].contains("málo miesta"), "jedno oznámenie")

        // Málo miesta, bez verzií, zlyhané vysunutie
        w = World(); m = make(w, .memory())
        var none = item(); none.keep = 0; none.ejectAfter = true
        var full = disk; full.free = 4
        m.save(none); w.disks = [full]; w.ejectProblem = "používa sa"; m.mounted(full)
        expect(w.started.first?.1.backupDir == nil, "0 verzií: žiadny priečinok verzií")
        _ = m.jobFinished(w.started[0].0, .succeeded)
        expect(w.pruned.isEmpty, "0 verzií: nič sa nemaže")
        expect(w.notes.first?.contains("málo miesta") == true && w.notes.last?.contains("používa sa") == true, "upozornenia: miesto a vysunutie")

        // Zlyhanie, zrušenie, plný disk, odpojenie
        let endings: [(RunResult, String)] = [(.failed("rsync 23", outOfSpace: false), "rsync 23"),
                                              (.failed("x", outOfSpace: true), "miesta"), (.cancelled, "zrušená")]
        for (result, word) in endings {
            w = World(); m = make(w, .memory()); var i = item(); i.keep = 2; i.ejectAfter = true
            m.save(i); w.disks = [disk]; m.mounted(disk)
            _ = m.jobFinished(w.started[0].0, result)
            let ended: DiskBackup = m.items[0]
            expect(ended.unfinished && ended.lastSuccess == nil, "nedokončená: \(word)")
            expect(ended.lastResult?.contains(word) == true, "text výsledku: \(word)")
            expect(w.started.count == 1 && w.notes.count == 1, "bez opakovania: \(word)")
            expect(w.pruned.isEmpty && w.ejected.isEmpty, "bez mazania a vysunutia: \(word)")
            expect(!m.isBusy(i.id), "voľná: \(word)")
        }
        w = World(); m = make(w, .memory()); m.save(item()); w.disks = [disk]; m.mounted(disk)
        w.disks = []; m.unmounted(mount)
        expect(w.cancelled == [w.started[0].0], "odpojenie zruší bežiacu zálohu")
        _ = m.jobFinished(w.started[0].0, .cancelled)
        expect(m.items.first?.lastResult?.contains("odpojený") == true, "text o odpojenom disku")
        w.disks = [disk]; m.mounted(disk)
        expect(w.started.count == 2, "pri ďalšom pripojení sa spustí znova")

        // Pred spustením: dva rovnaké disky, chýbajúce zdroje, disk zmizol, prenos sa nespustil
        w = World(); m = make(w, .memory()); let i2 = item(.manual); m.save(i2)
        var twin = disk; twin.mount = root + "/druhy"
        w.disks = [disk, twin]; m.run(i2.id)
        expect(w.started.isEmpty && m.items.first?.lastResult == duplicateText, "dva disky s rovnakým identifikátorom: nespustí sa")
        w = World(); m = make(w, .memory()); m.save(item()); w.disks = [disk, twin]; m.mounted(twin); m.mounted(disk)
        expect(w.started.isEmpty && w.newDisk.isEmpty, "po pripojení druhého rovnakého sa nespustí")
        w = World(); m = make(w, .memory()); var i3 = item(.manual); i3.sources = [root + "/nic"]; m.save(i3); w.disks = [disk]; m.run(i3.id)
        expect(w.started.isEmpty && m.items.first?.unfinished == true && w.notes.count == 1, "žiadny zdroj: beh zlyhá")
        w = World(); m = make(w, .memory()); let i4 = item(.manual); m.save(i4); m.run(i4.id)
        expect(w.started.isEmpty && w.notes.count == 1 && !m.isBusy(i4.id), "nepripojený disk")
        w = World(); m = make(w, .memory()); let i5 = item(.manual); m.save(i5); w.disks = [disk]; w.refuse = true; m.run(i5.id)
        expect(m.items.first?.unfinished == true && !m.isBusy(i5.id), "prenos sa nepodarilo spustiť")
        // Disk zmizol počas prípravy
        w = World(); m = make(w, .memory()); let i6 = item(.manual); m.save(i6); w.disks = [disk]; m.mounted(disk)
        var later: [() -> Void] = []
        m.main = { later.append($0) }
        m.run(i6.id)
        expect(m.isBusy(i6.id) && w.started.isEmpty, "počas prípravy zaneprázdnená")
        m.unmounted(mount)
        later.forEach { $0() }
        expect(w.started.isEmpty && !m.isBusy(i6.id), "disk zmizol počas prípravy: nespustí sa")

        // Štart appky
        func startRuns(_ change: (inout DiskBackup) -> Void) -> Int {
            let w = World(), m = make(w, .memory())
            var i = item()
            i.lastSuccess = w.now.addingTimeInterval(-3600)
            change(&i)
            m.save(i); w.disks = [disk]; m.started(with: [disk])
            expect(w.newDisk.isEmpty && w.asked.isEmpty, "pri štarte sa nepýta")
            return w.started.count
        }
        expect(startRuns { _ in } == 0, "štart: čerstvá záloha sa neopakuje")
        expect(startRuns { $0.unfinished = true } == 1, "štart: nedokončená sa spustí")
        expect(startRuns { $0.lastSuccess = $0.lastSuccess?.addingTimeInterval(-12 * 3600) } == 1, "štart: staršia ako 12 h sa spustí")
        expect(startRuns { $0.lastSuccess = nil } == 1, "štart: ešte nikdy nebežala")
        expect(startRuns { $0.trigger = .ask; $0.unfinished = true } == 0, "štart: len automatické")
        w = World(); m = make(w, .memory()); w.disks = [disk]; m.started(with: [disk])
        expect(w.newDisk.isEmpty, "štart: nový disk sa nepýta")

        // Zmazanie
        w = World(); m = make(w, .memory()); let i7 = item(); m.save(i7); w.disks = [disk]; m.mounted(disk)
        m.remove(i7.id)
        expect(m.items.isEmpty && w.cancelled.count == 1, "zmazanie zálohy zruší jej beh")
        expect(m.jobFinished(w.started[0].0, .cancelled) && w.notes.isEmpty, "zmazaná záloha už nič neoznamuje")
        expect(fm.fileExists(atPath: mount + "/Rsync Commander/pc"), "priečinok na disku ostal")

        #if os(macOS)
        // Skutočný prenos rsyncom do dočasného priečinka (namiesto disku), dva behy: staršia verzia ide do „_verzie“.
        w = World(); m = make(w, .memory())
        var job: RsyncJob?
        m.start = { options in
            let new = RsyncJob(options: options, tool: RsyncTool.current)
            new.onFinish = { done in
                if let result = DiskBackupManager.result(of: done) { m.jobFinished(done.id, result) }
            }
            job = new
            new.start()
            return new.id
        }
        var real = item(.manual)
        real.keep = 1
        let file = source + "/a.txt", copy = mount + "/Rsync Commander/pc/zdroj/a.txt"
        m.save(real); w.disks = [disk]
        for (round, text) in ["prvá", "druhá, dlhšia", "tretia, ešte dlhšia"].enumerated() {
            try? Data(text.utf8).write(to: URL(fileURLWithPath: file))
            w.now = w.now.addingTimeInterval(120)
            m.run(real.id)
            let end = Date().addingTimeInterval(60)
            while m.isBusy(real.id) && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            expect(!m.isBusy(real.id) && m.items.first?.unfinished == false, "skutočný beh \(round + 1) skončil úspešne: \(m.items.first?.lastResult ?? "-")")
            expect((try? String(contentsOfFile: copy, encoding: .utf8)) == text, "skutočný beh \(round + 1): kópia na disku")
            if let log = job?.logURL {
                try? fm.removeItem(at: log)
                try? fm.removeItem(at: log.appendingPathExtension("done"))
            }
        }
        let versions = mount + "/Rsync Commander/pc/_verzie"
        let kept = (fm.enumerator(atPath: versions)?.compactMap { $0 as? String } ?? []).filter { $0.hasSuffix("a.txt") }
        expect(w.pruned == [1, 1, 1] && kept.count == 2, "skutočný beh: dve staršie verzie (upratovanie je v teste náhrada): \(kept)")
        expect(fm.fileExists(atPath: file), "zdroj ostal")

        // Výber diskov
        let volume: [String: Any] = ["WritableVolume": true, "BusProtocol": "USB"]
        let usb: [String: Any] = ["BusProtocol": "USB", "Internal": false, "Removable": true, "VirtualOrPhysical": "Physical"]
        func refusal(_ v: [String: Any], _ d: [String: Any], _ point: String = "/Volumes/Kluc", tm: Bool = false, system: Set<String> = []) -> String? {
            DiskBackupVolumes.refusal(DiskBackupVolumes.Facts(mount: point, volume: v, disk: d, diskID: "disk4", timeMachine: tm), systemDisks: system)
        }
        expect(refusal(volume, usb) == nil, "USB kľúč sa ponúka")
        expect(DiskBackupVolumes.kind(usb) == .stick && DiskBackupVolumes.kind(["BusProtocol": "USB"]) == .disk, "druh disku")
        var d = usb; d["Internal"] = true; d["BusProtocol"] = "Apple Fabric"
        expect(refusal(volume, d) == "internal", "interný disk nie")
        d["BusProtocol"] = "Secure Digital"
        expect(refusal(volume, d) == nil && DiskBackupVolumes.kind(d) == .card, "karta v čítačke áno")
        d = usb; d["BusProtocol"] = "Disk Image"
        expect(refusal(volume, d) == "image", "obraz disku nie")
        expect(refusal(["WritableVolume": false], usb) == "readonly", "len na čítanie nie")
        expect(refusal(["WritableVolume": true, "OpticalDeviceType": "CD"], usb) == "optical", "optický disk nie")
        expect(refusal(volume, usb, tm: true) == "timemachine", "Time Machine nie")
        expect(refusal(volume, usb, system: ["disk4"]) == "system", "systémový disk nie")
        expect(refusal(volume, usb, "/") == "system" && refusal(volume, usb, "/Volumes/.skryty") == "system"
               && refusal(volume, usb, "/System/Volumes/Data") == "system", "systémové a skryté zväzky nie")
        #endif
        return failures
    }
}
