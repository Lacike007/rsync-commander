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
        check(ticks >= 5, "slučka udalostí počas mazania beží (\(ticks) tikov)")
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
            // Kým je otázka otvorená, položku nahradí iná (priečinok s rovnakým menom).
            try? fm.removeItem(atPath: replaced)
            try? fm.createDirectory(atPath: replaced, withIntermediateDirectories: true)
            fm.createFile(atPath: replaced + "/keep.txt", contents: nil)
            reply(true)
        }
        Deletions.trash([replaced], host: nil, offerPermanent: true, completion: done)
        check(spin(5) { result != nil } && exists(replaced + "/keep.txt") && result?.failed == [replaced] && warnings.count == 1,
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

        // Ukončenie appky počas mazania
        let quitting = folder("quitting", 20)
        fake.delay = 0.1
        fake.reset()
        Deletions.trash(quitting.files, host: nil, offerPermanent: true)
        spin(0.3) { false }
        let job = Deletions.jobs[0]
        check(QuitFlow.changed(asked: [], now: QuitFlow.signature(wipes: [], shreds: [], media: [], quick: [], jobs: [], scheduled: [],
                                                                 deletions: [job.id])), "ukončenie sa na bežiace mazanie pýta")
        check(AlertKeys.cancelIndex([L("Počkať"), L("Zastaviť a ukončiť")]) == 0, "Esc v otázke o ukončení znamená Počkať")
        Deletions.cancelAll()
        check(spin(5) { !job.isActive }, "po potvrdení sa dokončí rozrobená položka")
        check(job.state.stopped && quitting.files.filter(exists).count >= 15 && fake.seen.count == job.state.processed,
              "ďalšie sa už nezačali (\(job.state.processed))")
        spin(5, until: idle)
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
        spin(5, until: idle)
        return failed == 0 ? 0 : 1
    }
}
#endif
