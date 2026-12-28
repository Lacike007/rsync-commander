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
        fm.createFile(atPath: source + "/obsah.txt", contents: Data("x".utf8))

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
            var tidied: [String] = []
            var unmarked: [Bool] = []
            var finishAtStart = false
            var flushed: [String] = []
            var flushProblem: String?
        }
        func make(_ world: World, _ store: DiskBackupStore) -> DiskBackupManager {
            let m = DiskBackupManager(store: store)
            m.background = { $0() }
            m.main = { $0() }
            m.scan = { world.disks }
            m.volumeAt = { point in world.disks.first { $0.mount == point } }
            m.start = { [weak m] options, created in
                if world.refuse { return nil }
                let id = UUID()
                world.started.append((id, options))
                created(id)
                if world.finishAtStart { m?.jobFinished(id, .failed("hneď", outOfSpace: false)) }
                return id
            }
            m.cancel = { world.cancelled.append($0) }
            m.notify = { title, body in world.notes.append(title + " | " + body) }
            m.askNewDisk = { world.newDisk.append($0.identity) }
            m.askRun = { item, _, unmarked in
                world.asked.append(item.volume)
                world.unmarked.append(unmarked)
            }
            m.closeQuestion = { world.closed.append($0) }
            m.eject = { volume, done in world.ejected.append(volume.mount); done(world.ejectProblem) }
            m.tidy = { _, keep, stamp in
                world.pruned.append(keep)
                world.tidied.append(stamp)
                return DiskBackup.Pruned()
            }
            m.clock = { world.now }
            m.flush = { world.flushed.append($0); return world.flushProblem }
            return m
        }
        let disk = DiskBackupVolume(identity: "U1", mount: mount, name: "Test", total: 100, free: 50)
        /// Každá záloha má svoj priečinok, v ktorom už je jej značka (inak by sa automatická najprv opýtala).
        var made = 0
        func item(_ trigger: DiskBackup.Trigger = .auto, marked: Bool = true) -> DiskBackup {
            made += 1
            var i = DiskBackup(volume: "U1", name: "Test", folder: "Rsync Commander/pc\(made)", sources: [source])
            i.trigger = trigger
            if marked { _ = DiskBackup.prepare(mount: mount, folder: i.folder, id: i.id) }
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

        // Uloženie v okne pri pripojenom disku zapíše značku, bežiacej zálohe nesiahne na dočasné súbory.
        w = World(); m = make(w, .memory())
        let chosen = item(.auto, marked: false)
        m.save(chosen); m.mark(chosen.id)
        expect(!DiskBackup.hasMarker(mount: mount, folder: chosen.folder, id: chosen.id), "nepripojený disk značku nedostane")
        w.disks = [disk]; m.mark(chosen.id)
        expect(DiskBackup.hasMarker(mount: mount, folder: chosen.folder, id: chosen.id), "po uložení má disk značku")
        let busyFile = mount + "/" + chosen.folder + "/" + DiskBackup.tempFolder + "/rozrobeny"
        _ = DiskBackup.prepare(mount: mount, folder: chosen.folder, id: chosen.id)
        fm.createFile(atPath: busyFile, contents: Data("x".utf8)); m.mark(chosen.id)
        expect(fm.fileExists(atPath: busyFile), "značka po uložení nemaže rozrobené súbory")
        m.mounted(disk)
        expect(w.started.count == 1 && w.asked.isEmpty, "po uložení sa ďalšie pripojenie nepýta")

        // Automatická záloha a úspešný koniec
        w = World(); m = make(w, .memory())
        var auto = item(); auto.keep = 3; auto.ejectAfter = true
        auto.sources = [source, root + "/chyba"]
        m.save(auto); w.disks = [disk]; m.mounted(disk)
        expect(w.started.count == 1, "automatická záloha sa spustí po pripojení")
        let o: JobOptions = w.started.first?.1 ?? JobOptions()
        let wanted: String = mount + "/" + auto.folder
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
        expect(fm.fileExists(atPath: mount + "/" + i7.folder), "priečinok na disku ostal")

        // Verzie: upratanie po každom úspechu s verziami, aj pri „Všetky“ (počet 0)
        w = World(); m = make(w, .memory()); let all = item(.manual); m.save(all); w.disks = [disk]; m.run(all.id)
        _ = m.jobFinished(w.started[0].0, .succeeded)
        let stampOfRun: String = w.started[0].1.backupDir.map { ($0 as NSString).lastPathComponent } ?? "?"
        expect(w.pruned == [0] && w.tidied == [stampOfRun], "pri „Všetky“ sa upratuje s počtom 0 a priečinkom behu")

        // Značka: automatická záloha na disk bez nej sa najprv opýta
        w = World(); m = make(w, .memory()); let forged = item(.auto, marked: false); m.save(forged); w.disks = [disk]; m.mounted(disk)
        expect(w.started.isEmpty && w.asked == ["U1"] && w.unmarked == [true] && !m.isBusy(forged.id), "bez značky: otázka, nič sa nespustí")
        expect(!fm.fileExists(atPath: mount + "/" + forged.folder), "bez značky sa na disk nič nezapíše")
        w = World(); m = make(w, .memory()); m.save(forged); w.disks = [disk]; m.started(with: [disk])
        expect(w.started.isEmpty && w.unmarked == [true], "bez značky ani pri štarte")
        m.run(forged.id)
        expect(w.started.count == 1 && DiskBackup.hasMarker(mount: mount, folder: forged.folder, id: forged.id), "po potvrdení sa spustí a označí")

        w = World(); m = make(w, .memory()); let asking = item(.ask, marked: false); m.save(asking); w.disks = [disk]; m.mounted(disk)
        expect(w.asked == ["U1"] && w.unmarked == [true], "„najprv sa opýtať“ povie, že na disku záloha nie je")
        w = World(); m = make(w, .memory()); let swapped = item(); m.save(swapped); w.disks = [disk]; m.mounted(disk)
        try? fm.removeItem(atPath: mount + "/" + swapped.folder + "/" + DiskBackup.markerFile)
        var verdict: String?
        if let job = w.started.first?.0 { m.recheck(job) { verdict = $0 } }
        expect(verdict != nil && !DiskBackup.hasMarker(mount: mount, folder: swapped.folder, id: swapped.id),
               "disk vymenený počas čakania vo fronte: beh sa nespustí a značka sa nezapíše")

        // Disk pripojený znova, kým predošlý beh ešte končí
        w = World(); m = make(w, .memory()); let again = item(); m.save(again); w.disks = [disk]; m.mounted(disk)
        m.unmounted(mount); m.mounted(disk)
        expect(w.started.count == 1, "počas končiaceho behu sa nespustí druhý")
        _ = m.jobFinished(w.started[0].0, .cancelled)
        expect(w.started.count == 2 && m.isBusy(again.id), "po jeho skončení sa spustí znova")
        w = World(); m = make(w, .memory()); var ejecting = item(); ejecting.ejectAfter = true; m.save(ejecting); w.disks = [disk]; m.mounted(disk)
        m.unmounted(mount); m.mounted(disk)
        _ = m.jobFinished(w.started[0].0, .succeeded)
        expect(w.ejected.isEmpty && w.started.count == 2, "znova pripojený disk sa nevysunie a zálohuje sa")

        // Úspech prenosu nestačí: disk mohol byť odpojený alebo dáta ešte nie sú zapísané
        w = World(); m = make(w, .memory()); let pulled = item(); m.save(pulled); w.disks = [disk]; m.mounted(disk)
        m.unmounted(mount); w.disks = []
        _ = m.jobFinished(w.started[0].0, .succeeded)
        expect(m.items[0].lastSuccess == nil && m.items[0].unfinished && w.pruned.isEmpty, "odpojený disk: úspech prenosu nie je hotová záloha")
        w = World(); m = make(w, .memory()); let cached = item(); m.save(cached); w.disks = [disk]; w.flushProblem = "zápis zlyhal"; m.mounted(disk)
        _ = m.jobFinished(w.started[0].0, .succeeded)
        expect(w.flushed == [mount] && m.items[0].unfinished && m.items[0].lastSuccess == nil && m.items[0].lastResult?.contains("zápis zlyhal") == true,
               "nezapísané dáta: záloha nie je hotová")

        // Priečinok na disku patrí zálohe iného počítača
        w = World(); m = make(w, .memory()); let theirs = item(.manual); var mine = item(.manual, marked: false); mine.folder = theirs.folder
        m.save(mine); w.disks = [disk]; m.run(mine.id)
        expect(m.items[0].folder == theirs.folder + " (2)" && w.started.first?.1.destination == mount + "/" + theirs.folder + " (2)"
               && DiskBackup.hasMarker(mount: mount, folder: theirs.folder, id: theirs.id), "záloha iného počítača sa neprepíše")
        m.save(mine)   // okno otvorené pred behom má ešte starý priečinok
        expect(m.items[0].folder == theirs.folder + " (2)", "uloženie z okna nevráti starý priečinok")
        var target: String?
        m.tidy = { path, _, _ in target = path; return DiskBackup.Pruned() }
        _ = m.jobFinished(w.started[0].0, .succeeded)
        expect(target == mount + "/" + theirs.folder + " (2)", "upratuje sa len v priečinku behu")
        let fresh = DiskBackup(volume: "U1", name: "Test", folder: theirs.folder)
        expect(resolve(fresh, mount: mount, former: []).draft.folder == theirs.folder + " (3)", "nová záloha dostane voľný priečinok")
        expect(resolve(fresh, mount: mount, former: [theirs.id.uuidString]).draft.id == theirs.id, "po „Prestať zálohovať“ sa v starej pokračuje")
        expect(resolve(fresh, mount: nil, former: []).versions && resolve(fresh, mount: root + "/nie-je", former: []).versions,
               "nepripojený disk: verzie tam môžu byť")
        m.remove(mine.id)
        expect(m.store.former == [mine.id.uuidString], "zrušená záloha sa zapamätá")
        m.save(mine)
        expect(m.store.former.isEmpty, "používaná záloha nie je medzi bývalými")

        // Disk odpojený počas zisťovania pri štarte
        w = World(); m = make(w, .memory()); let early = item(); m.save(early); w.disks = [disk]
        var pending: [() -> Void] = []
        m.main = { pending.append($0) }
        m.begin()
        m.unmounted(mount)
        while !pending.isEmpty { pending.removeFirst()() }
        expect(m.connected.isEmpty && w.started.isEmpty, "odpojený počas štartu neostane medzi pripojenými")

        // Úloha, ktorá skončí ešte počas spustenia
        w = World(); m = make(w, .memory()); let quick = item(.manual); m.save(quick); w.disks = [disk]; w.finishAtStart = true; m.run(quick.id)
        expect(!m.isBusy(quick.id) && m.items.first?.unfinished == true, "hneď skončená úloha: nezostane zaneprázdnená")
        expect(m.items.first?.lastResult?.contains("hneď") == true && w.notes.count == 1, "hneď skončená úloha: vybavená ako záloha")

        // Overenie tesne pred spustením z fronty
        w = World(); m = make(w, .memory()); let queued = item(.manual); m.save(queued); w.disks = [disk]; m.run(queued.id)
        let waiting = w.started[0].0
        var answers: [String?] = []
        expect(m.owns(waiting) && !m.owns(UUID()), "úloha zálohy sa spozná")
        m.recheck(waiting) { answers.append($0) }
        var other = disk; other.identity = "U2"
        w.disks = [other]
        m.recheck(waiting) { answers.append($0) }
        expect(answers.count == 2 && answers[0] == nil && answers[1] != nil, "na tom mieste je iný disk: nespustí sa")
        _ = m.jobFinished(waiting, .failed(answers.last.flatMap { $0 } ?? "", outOfSpace: false))
        expect(m.items.first?.unfinished == true, "odmietnutá z fronty: nedokončená")

        // Prázdne zdroje
        let hollow = root + "/prazdny"
        try? fm.createDirectory(atPath: hollow, withIntermediateDirectories: true)
        w = World(); m = make(w, .memory()); var e1 = item(.manual); e1.sources = [hollow, root + "/nic"]; m.save(e1); w.disks = [disk]; m.run(e1.id)
        expect(w.started.isEmpty && m.items.first?.lastResult?.contains("prázdne") == true, "len prázdne a chýbajúce zdroje: beh zlyhá")
        w = World(); m = make(w, .memory()); var e2 = item(.manual); e2.sources = [hollow, source]; m.save(e2); w.disks = [disk]; m.run(e2.id)
        expect(w.started.first?.1.sources == [source], "prázdny zdroj sa neprenáša")
        _ = m.jobFinished(w.started[0].0, .succeeded)
        expect(m.items.first?.lastResult?.contains("prazdny") == true, "prázdny zdroj je vo výsledku pomenovaný")

        // Zdroj, z ktorého je odkaz
        #if !os(Windows)
        let link = root + "/odkaz-zdroj"
        try? fm.createSymbolicLink(atPath: link, withDestinationPath: source)
        w = World(); m = make(w, .memory()); var linked = item(.manual); linked.sources = [link]; m.save(linked); w.disks = [disk]; m.run(linked.id)
        expect(w.started.isEmpty && m.items.first?.unfinished == true, "odkaz ako zdroj sa vynechá")
        #endif

        // Potvrdenie pred mazaním verzií
        func with(_ keep: Int?) -> DiskBackup { var i = item(.manual, marked: false); i.keep = keep; return i }
        expect(mustConfirm(old: with(nil), new: with(3), versionsOnDisk: false), "zo všetkých na 3")
        expect(mustConfirm(old: with(0), new: with(3), versionsOnDisk: false), "zo žiadnych na 3")
        expect(mustConfirm(old: with(5), new: with(3), versionsOnDisk: false), "z 5 na 3")
        expect(!mustConfirm(old: with(3), new: with(5), versionsOnDisk: true), "z 3 na 5 nie")
        expect(!mustConfirm(old: with(5), new: with(0), versionsOnDisk: true), "na žiadne nie")
        expect(mustConfirm(old: nil, new: with(3), versionsOnDisk: true), "nová s počtom, verzie už sú")
        expect(!mustConfirm(old: nil, new: with(3), versionsOnDisk: false), "nová s počtom, verzie nie sú")
        expect(!mustConfirm(old: nil, new: with(nil), versionsOnDisk: true), "nová so všetkými nie")
        let vfolder = "Rsync Commander/verzie-test"
        expect(!hasVersions(mount: mount, folder: vfolder), "bez priečinka verzií")
        try? fm.createDirectory(atPath: mount + "/" + vfolder + "/_verzie/2026-12-01_1000", withIntermediateDirectories: true)
        expect(hasVersions(mount: mount, folder: vfolder), "priečinok verzií s obsahom")

        // Záznamy od inej verzie prežijú zápis bez zmeny a nikdy sa nespustia
        let mixed = DiskBackupStore.memory()
        let known = item(.manual)
        mixed.items = [known]
        var list: [Any] = (mixed.read(DiskBackupStore.itemsKey) as? Data).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [Any] } ?? []
        var newer = list.first as? [String: Any] ?? [:]
        newer["id"] = UUID().uuidString
        newer["volume"] = "N1"
        newer["name"] = "Novšia"
        newer["trigger"] = "auto"
        newer["encrypted"] = true
        var strange = newer
        strange["encrypted"] = nil
        strange["volume"] = "N2"
        strange["trigger"] = "hourly"
        list.append(newer)
        list.append(strange)
        list.append(["volume": 5])
        mixed.write(DiskBackupStore.itemsKey, (try? JSONSerialization.data(withJSONObject: list)) ?? Data())
        expect(mixed.items.map { $0.id } == [known.id], "neznáme záznamy sa medzi použiteľné nedostanú")
        expect(mixed.unusable.map { $0.volume } == ["N1", "N2"], "neznáme pole a neznámy spôsob spustenia sa ukážu")
        var renamed = known; renamed.name = "Iné meno"
        mixed.items = [renamed, item(.manual)]
        mixed.items = mixed.items.filter { $0.id != known.id }
        let saved: [Any] = (mixed.read(DiskBackupStore.itemsKey) as? Data).flatMap { (try? JSONSerialization.jsonObject(with: $0)) as? [Any] } ?? []
        let objects = saved.compactMap { $0 as? NSDictionary }
        expect(objects.contains(newer as NSDictionary) && objects.contains(strange as NSDictionary), "neznáme záznamy ostali bez zmeny")
        expect(objects.contains(["volume": 5] as NSDictionary) && saved.count == 4, "aj poškodený ostal, zmazaný zmizol")
        w = World(); m = make(w, mixed)
        var foreignDisk = disk; foreignDisk.identity = "N1"
        w.disks = [foreignDisk]; m.mounted(foreignDisk)
        expect(w.started.isEmpty && w.newDisk.isEmpty && w.asked.isEmpty, "disk so záznamom od inej verzie: nič")

        #if os(macOS)
        // Skutočný prenos rsyncom do dočasného priečinka (namiesto disku), dva behy: staršia verzia ide do „_verzie“.
        w = World(); m = make(w, .memory())
        var job: RsyncJob?
        var real = item(.manual)
        real.keep = 1
        let file = source + "/a.txt", copy = mount + "/" + real.folder + "/zdroj/a.txt"
        m.tidy = { _, keep, _ in w.pruned.append(keep); return DiskBackup.Pruned() }
        m.start = { options, created in
            let new = RsyncJob(options: options, tool: RsyncTool.current)
            new.onFinish = { done in
                if let result = DiskBackupManager.result(of: done) { m.jobFinished(done.id, result) }
            }
            job = new
            created(new.id)
            new.start()
            return new.id
        }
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
        let versions = mount + "/" + real.folder + "/_verzie"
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
