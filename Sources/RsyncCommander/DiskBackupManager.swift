import Foundation

/// Pripojený disk, na ktorý sa dá (alebo by sa dalo) zálohovať.
struct DiskBackupVolume: Equatable {
    enum Kind: Equatable { case stick, disk, card }

    /// Identifikátor zväzku; prázdny = disk ho nemá a nedá sa pridať.
    var identity: String
    var mount: String
    var name: String
    var kind: Kind = .disk
    var total: Int64 = 0
    var free: Int64 = 0

    var kindTitle: String {
        switch kind {
        case .stick: return L("USB kľúč")
        case .card: return L("SD karta")
        case .disk: return L("externý disk")
        }
    }
}

/// Záznam zálohy, ktorý táto verzia nepozná (napr. od novšej appky): ukáže sa, ale nikdy sa nespustí ani nezmení.
struct UnusableBackup: Equatable {
    var volume: String
    var name: String
}

/// Uložené zálohy a ich spoločné nastavenia. Čítanie a zápis sa dajú nahradiť (testy nesiahajú na nastavenia appky).
struct DiskBackupStore {
    var read: (String) -> Any?
    var write: (String, Any?) -> Void

    static let itemsKey = "diskBackups", askKey = "askNewDisks", ignoredKey = "ignoredDisks", keepKey = "defaultKeep",
        formerKey = "formerDiskBackups"

    static var standard: DiskBackupStore {
        DiskBackupStore(read: { UserDefaults.standard.object(forKey: $0) },
                        write: { UserDefaults.standard.set($1, forKey: $0) })
    }

    static func memory() -> DiskBackupStore {
        final class Box { var values: [String: Any] = [:] }
        let box = Box()
        return DiskBackupStore(read: { box.values[$0] }, write: { box.values[$0] = $1 })
    }

    /// Polia, ktoré táto verzia pozná. Záznam s iným poľom mohla zapísať novšia appka (napr. so šifrovaním).
    private static let knownKeys: Set<String> = Set(Mirror(reflecting: DiskBackup(volume: "", name: "", folder: ""))
        .children.compactMap { $0.label })

    /// Uložené záznamy tak, ako sú – aj tie, ktorým táto verzia nerozumie.
    private var raw: [Any]? {
        guard let data = read(Self.itemsKey) as? Data else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [Any]
    }

    private static func decode(_ entry: Any) -> DiskBackup? {
        guard let object = entry as? [String: Any], Set(object.keys).isSubset(of: knownKeys),
              let data = try? JSONSerialization.data(withJSONObject: object),
              var item = try? JSONDecoder().decode(DiskBackup.self, from: data) else { return nil }
        if let keep = item.keep, keep < 0 || keep > DiskBackup.maxKeep { item.keep = nil }
        return item
    }

    private static func object(_ item: DiskBackup) -> Any? {
        guard let data = try? JSONEncoder().encode(item) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }

    /// Poškodený záznam sa preskočí, ostatné sa načítajú. Zápis nechá nečitateľné záznamy nezmenené.
    var items: [DiskBackup] {
        get { (raw ?? []).compactMap { Self.decode($0) } }
        nonmutating set {
            var fresh = newValue
            var list: [Any] = []
            for entry in raw ?? [] {
                guard let old = Self.decode(entry) else { list.append(entry); continue }
                if let index = fresh.firstIndex(where: { $0.id == old.id }), let object = Self.object(fresh[index]) {
                    list.append(object)
                    fresh.remove(at: index)
                }
            }
            list += fresh.compactMap { Self.object($0) }
            // Celý zápis v inom tvare (nie zoznam) sa pred prepísaním odloží.
            if raw == nil, let other = read(Self.itemsKey) { write(Self.itemsKey + ".unreadable", other) }
            if let data = try? JSONSerialization.data(withJSONObject: list) { write(Self.itemsKey, data) }
        }
    }

    /// Záznamy od inej verzie: neznáme pole alebo neznámy spôsob spustenia.
    var unusable: [UnusableBackup] {
        var found: [UnusableBackup] = []
        for entry in raw ?? [] {
            guard Self.decode(entry) == nil, let object = entry as? [String: Any],
                  let volume = object["volume"] as? String else { continue }
            var newer = !Set(object.keys).isSubset(of: Self.knownKeys)
            if let trigger = object["trigger"] as? String, DiskBackup.Trigger(rawValue: trigger) == nil { newer = true }
            if newer { found.append(UnusableBackup(volume: volume, name: object["name"] as? String ?? volume)) }
        }
        return found
    }

    var askNewDisks: Bool {
        get { read(Self.askKey) as? Bool ?? true }
        nonmutating set { write(Self.askKey, newValue) }
    }

    var ignoredDisks: [String] {
        get { read(Self.ignoredKey) as? [String] ?? [] }
        nonmutating set { write(Self.ignoredKey, newValue) }
    }

    /// Id záloh, ktoré sa tu prestali používať: ich priečinok na disku je náš a nová záloha v ňom môže pokračovať.
    var former: [String] {
        get {
            let used = Set(items.map { $0.id.uuidString })
            return (read(Self.formerKey) as? [String] ?? []).filter { !used.contains($0) }
        }
        nonmutating set { write(Self.formerKey, Array(newValue.suffix(200))) }
    }

    /// Predvolený počet starších verzií pre nové zálohy (nil = všetky).
    var defaultKeep: Int? {
        get {
            guard let keep = read(Self.keepKey) as? Int, (0...DiskBackup.maxKeep).contains(keep) else { return nil }
            return keep
        }
        nonmutating set { write(Self.keepKey, newValue) }
    }
}

/// Čo sa deje so zálohami: po pripojení disku, pri štarte appky a po skončení behu. Bez okien a bez skutočných diskov –
/// zoznam diskov, spúšťanie, čas, otázky a oznámenia dodá AppDelegate (alebo test).
final class DiskBackupManager {
    enum RunResult: Equatable {
        case succeeded
        /// `outOfSpace`: rsync skončil pre plný disk.
        case failed(String, outOfSpace: Bool)
        case cancelled
    }

    static let shared = DiskBackupManager(store: .standard)
    static let didChange = Notification.Name("RsyncCommanderDiskBackupsChanged")

    var store: DiskBackupStore

    /// Všetky vhodné pripojené disky a jeden podľa prípojného bodu. Volajú sa mimo hlavného vlákna.
    var scan: () -> [DiskBackupVolume] = { [] }
    var volumeAt: (String) -> DiskBackupVolume? = { _ in nil }
    /// `start` odovzdá číslo úlohy ešte pred jej spustením (môže skončiť hneď) a potom ho aj vráti.
    var start: ((JobOptions, @escaping (UUID) -> Void) -> UUID?)?
    var cancel: (UUID) -> Void = { _ in }
    var notify: (String, String) -> Void = { _, _ in }
    var askNewDisk: (DiskBackupVolume) -> Void = { _ in }
    /// `true` = disk ešte nemá značku tejto zálohy (otázka to povie).
    var askRun: (DiskBackup, DiskBackupVolume, Bool) -> Void = { _, _, _ in }
    /// Disk zmizol: otázka na neho sa zavrie.
    var closeQuestion: (String) -> Void = { _ in }
    /// Vysunie disk; chyba ako text (nil = vysunutý).
    var eject: (DiskBackupVolume, @escaping (String?) -> Void) -> Void = { _, done in done(nil) }
    /// Upratanie verzií po úspešnom behu: priečinok zálohy, počet (0 = len zhodné s aktuálnym súborom), priečinok behu.
    var tidy: (String, Int, String) -> DiskBackup.Pruned = { DiskBackup.tidy(backup: $0, keep: $1, stamp: $2) }
    /// Zapíše dáta z pamäte na disk; nil = v poriadku.
    var flush: (String) -> String? = { DiskBackup.flush(mount: $0) }
    var clock: () -> Date = { Date() }
    var background: (@escaping () -> Void) -> Void = { work in DispatchQueue.global(qos: .utility).async(execute: work) }
    var main: (@escaping () -> Void) -> Void = { work in DispatchQueue.main.async(execute: work) }

    /// Ako starý úspešný beh sa pri štarte appky zopakuje.
    static let staleAfter: TimeInterval = 12 * 3600

    /// Pripojené vhodné disky podľa prípojného bodu.
    private(set) var connected: [String: DiskBackupVolume] = [:]
    private struct Run {
        var item: UUID
        var volume: DiskBackupVolume
        /// Priečinok na disku, do ktorého tento beh zapisuje.
        var folder: String
        var skipped: [String]
        var empty: [String]
        /// Priečinok verzií tohto behu (nil = verzie sa nevytvárajú).
        var stamp: String?
        var unplugged = false
    }
    private var running: [UUID: Run] = [:]
    /// Zálohy, ktoré sa pripravujú alebo dokončujú (upratovanie, vysunutie).
    private var busy: Set<UUID> = []
    /// Zálohy, ktorých disk sa pripojil znova, kým predošlý beh ešte končil.
    private var replugged: Set<UUID> = []
    /// Koľkokrát disk z daného miesta zmizol – príprava začatá predtým sa nespustí.
    private var removals: [String: Int] = [:]

    init(store: DiskBackupStore) {
        self.store = store
    }

    var items: [DiskBackup] { store.items }

    func isBusy(_ id: UUID) -> Bool { busy.contains(id) || running.values.contains { $0.item == id } }

    /// Pripojený disk tejto zálohy (nil = nie je pripojený, alebo sú pripojené dva s rovnakým identifikátorom).
    func volume(for item: DiskBackup) -> DiskBackupVolume? {
        let found = connected.values.filter { $0.identity == item.volume && !item.volume.isEmpty }
        return found.count == 1 ? found[0] : nil
    }

    private func changed() {
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    private func modify(_ id: UUID, _ change: (inout DiskBackup) -> Void) {
        var list = store.items
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[index])
        store.items = list
        changed()
    }

    /// Uloží zmeny z okna. Čo medzitým zapísal beh (priečinok, kedy bežal a ako dopadol), ostane.
    func save(_ edited: DiskBackup) {
        var list = store.items
        if let index = list.firstIndex(where: { $0.id == edited.id }) {
            var item = edited
            item.name = list[index].name
            item.folder = list[index].folder
            item.lastRun = list[index].lastRun
            item.lastSuccess = list[index].lastSuccess
            item.lastResult = list[index].lastResult
            item.unfinished = list[index].unfinished
            list[index] = item
        } else {
            list.append(edited)
            store.former = store.former.filter { $0 != edited.id.uuidString }   // odteraz je zasa používaná
            store.ignoredDisks = store.ignoredDisks.filter { $0 != edited.volume }
            closeQuestion(edited.volume)
        }
        store.items = list
        changed()
    }

    /// Po prvom uložení novej zálohy: disk si používateľ vybral sám, preto dostane značku hneď a ďalšie pripojenie sa nepýta.
    func mark(_ id: UUID) {
        guard let item = store.items.first(where: { $0.id == id }) else { return }
        background { [weak self] in
            guard let self else { return }
            let found = self.scan().filter { $0.identity == item.volume }
            guard found.count == 1, let volume = found.first else { return }
            guard let problem = DiskBackup.prepare(mount: volume.mount, folder: item.folder, id: item.id, clean: false) else { return }
            self.main { self.modify(id) { $0.lastResult = problem } }
        }
    }

    /// Prestať zálohovať: zmaže sa len záznam, súbory na disku ostanú. Bežiaca záloha sa zruší.
    func remove(_ id: UUID) {
        store.items = store.items.filter { $0.id != id }
        store.former = store.former.filter { $0 != id.uuidString } + [id.uuidString]
        for (job, run) in running where run.item == id { cancel(job) }
        changed()
    }

    func ignore(_ identity: String) {
        guard !identity.isEmpty, !store.ignoredDisks.contains(identity) else { return }
        store.ignoredDisks = store.ignoredDisks + [identity]
    }

    /// Uloženie, po ktorom sa môžu mazať staršie verzie, treba potvrdiť: menej verzií ako doteraz (aj po „Žiadne“),
    /// alebo nová záloha s obmedzeným počtom do priečinka, kde už verzie sú.
    static func mustConfirm(old: DiskBackup?, new: DiskBackup, versionsOnDisk: Bool) -> Bool {
        guard let keep = new.keep, keep >= 1 else { return false }
        guard let old else { return versionsOnDisk }
        guard let was = old.keep else { return true }
        return was == 0 || was > keep
    }

    /// Kam pôjde nová záloha: disk nie je pripojený alebo sa nedá prečítať = „verzie tam môžu byť“, preto sa potvrdzuje.
    static func resolve(_ draft: DiskBackup, mount: String?, former: [String]) -> (draft: DiskBackup, versions: Bool) {
        guard let mount else { return (draft, true) }
        var fresh = draft
        (fresh.folder, fresh.id) = DiskBackup.place(mount: mount, folder: draft.folder, id: draft.id, former: former)
        return (fresh, hasVersions(mount: mount, folder: fresh.folder))
    }

    static func hasVersions(mount: String, folder: String) -> Bool {
        let path = DiskBackup.target(mount: mount, folder: folder) + "/" + BackupSettings.versionsFolder
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else {
            return DiskBackup.type(path) != nil || DiskBackup.type(mount) == nil
        }
        return names.contains { !$0.hasPrefix(".") }
    }

    // MARK: - Pripojenie a odpojenie

    /// Štart appky: už pripojené disky sa nepýtajú; automatická záloha sa spustí, keď je nedokončená alebo stará.
    func started(with volumes: [DiskBackupVolume]) {
        for volume in volumes { connected[volume.mount] = volume }
        changed()
        let now = clock()
        for item in store.items where item.trigger == .auto {
            guard volume(for: item) != nil else { continue }
            if item.unfinished || item.lastSuccess.map({ now.timeIntervalSince($0) > Self.staleAfter }) ?? true {
                run(item.id, auto: true)
            }
        }
    }

    func begin() {
        let before = removals
        background { [weak self] in
            guard let self else { return }
            let volumes = self.scan()
            // Disk odpojený počas zisťovania sa medzi pripojené nedostane.
            self.main { self.started(with: volumes.filter { self.removals[$0.mount, default: 0] == before[$0.mount, default: 0] }) }
        }
    }

    /// Systém pripojil disk na toto miesto: zistí sa (mimo hlavného vlákna), či je vhodný.
    func didMount(_ mount: String) {
        let before = removals[mount, default: 0]
        background { [weak self] in
            guard let self else { return }
            let found = self.volumeAt(mount)
            self.main {
                if let found, self.removals[mount, default: 0] == before { self.mounted(found) }
            }
        }
    }

    func mounted(_ volume: DiskBackupVolume) {
        // To isté hlásenie druhýkrát (napr. aj zo zoznamu pri štarte) nič nespúšťa.
        if connected[volume.mount]?.identity == volume.identity, !volume.identity.isEmpty { return }
        connected[volume.mount] = volume
        changed()
        guard !volume.identity.isEmpty else { return }
        let duplicate = connected.values.filter { $0.identity == volume.identity }.count > 1
        if let item = store.items.first(where: { $0.volume == volume.identity }) {
            if duplicate {
                notify(L("Záloha: \(volume.name)"), Self.duplicateText)
                return
            }
            if item.name != volume.name { modify(item.id) { $0.name = volume.name } }
            if isBusy(item.id) {
                replugged.insert(item.id)
                return
            }
            connectAction(item, volume)
        } else if !duplicate, store.askNewDisks, !store.ignoredDisks.contains(volume.identity),
                  !store.unusable.contains(where: { $0.volume == volume.identity }) {
            askNewDisk(volume)
        }
    }

    private func connectAction(_ item: DiskBackup, _ volume: DiskBackupVolume) {
        switch item.trigger {
        case .auto: run(item.id, auto: true)
        case .ask: askMarked(item, volume)
        case .manual: break
        }
    }

    /// Otázka po pripojení; ak na disku nie je značka tejto zálohy, povie to (disk sa číta mimo hlavného vlákna).
    private func askMarked(_ item: DiskBackup, _ volume: DiskBackupVolume) {
        let before = removals[volume.mount, default: 0]
        background { [weak self] in
            let marked = DiskBackup.hasMarker(mount: volume.mount, folder: item.folder, id: item.id)
            guard let self else { return }
            self.main {
                guard self.removals[volume.mount, default: 0] == before,
                      let current = self.store.items.first(where: { $0.id == item.id }) else { return }
                self.askRun(current, volume, !marked)
            }
        }
    }

    /// Beh sa skončil: ak sa disk medzitým pripojil znova, spraví sa to, čo po pripojení.
    private func ended(_ id: UUID) {
        changed()
        guard !isBusy(id), replugged.remove(id) != nil,
              let item = store.items.first(where: { $0.id == id }), let volume = volume(for: item) else { return }
        connectAction(item, volume)
    }

    func unmounted(_ mount: String) {
        removals[mount, default: 0] += 1
        guard let volume = connected.removeValue(forKey: mount) else { return }
        if !connected.values.contains(where: { $0.identity == volume.identity }) { closeQuestion(volume.identity) }
        for (job, run) in running where run.volume.mount == mount {
            running[job]?.unplugged = true
            cancel(job)
        }
        changed()
    }

    static var duplicateText: String { L("Sú pripojené dva disky s rovnakým identifikátorom, záloha sa nespustila. Jeden z nich odpojte.") }

    // MARK: - Beh

    private struct Prepared {
        var volume: DiskBackupVolume
        var options: JobOptions
        var folder: String
        var skipped: [String]
        var empty: [String]
    }

    private enum Preparation {
        case ready(Prepared)
        /// Automatický beh na disk bez značky tejto zálohy: nespustí sa, appka sa opýta.
        case unmarked(DiskBackupVolume)
        case failed(String)
    }

    private static func isEmptyFolder(_ path: String) -> Bool {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
        return names.allSatisfy { $0 == ".DS_Store" }
    }

    /// Všetko tesne pred spustením (mimo hlavného vlákna): disk podľa identifikátora, značka, priečinok, zdroje.
    private func prepared(_ item: DiskBackup, at date: Date, auto: Bool) -> Preparation {
        let found = scan().filter { $0.identity == item.volume && !item.volume.isEmpty }
        guard let volume = found.first else { return .failed(L("Disk nie je pripojený.")) }
        guard found.count == 1 else { return .failed(Self.duplicateText) }
        if auto && !DiskBackup.hasMarker(mount: volume.mount, folder: item.folder, id: item.id) { return .unmarked(volume) }
        var usable = item
        usable.folder = DiskBackup.place(mount: volume.mount, folder: item.folder, id: item.id).folder
        if let problem = DiskBackup.prepare(mount: volume.mount, folder: usable.folder, id: item.id) { return .failed(problem) }
        let root = DiskBackup.realFolder(volume.mount)
        var skipped: [String] = [], empty: [String] = [], sources: [String] = []
        for source in item.sources {
            // Zdroj, z ktorého sa medzitým stal odkaz, by sa zálohoval len ako odkaz – vynechá sa ako chýbajúci.
            if !Platform.isAbsoluteLocal(source) || DiskBackup.isLink(source) || !FileManager.default.fileExists(atPath: source)
                || DiskBackup.sourceProblem(DiskBackup.realFolder(source), existing: [], mount: root) != nil {
                skipped.append(source)
            } else if Self.isEmptyFolder(source) {
                empty.append(source)
            } else {
                sources.append(source)
            }
        }
        usable.sources = sources
        if sources.isEmpty {
            return .failed(empty.isEmpty ? L("Žiadny zo zálohovaných priečinkov sa nenašiel.")
                           : L("Zdrojové priečinky sú prázdne, nič sa nezálohovalo."))
        }
        guard var options = usable.options(mount: volume.mount, at: date) else { return .failed(L("Neplatný priečinok zálohy.")) }
        options.title = L("Záloha: \(volume.name)")
        guard volumeAt(volume.mount)?.identity == item.volume else { return .failed(L("Disk nie je pripojený.")) }
        return .ready(Prepared(volume: volume, options: options, folder: usable.folder, skipped: skipped, empty: empty))
    }

    /// Spustí zálohu (automaticky po pripojení aj tlačidlom). Tá istá záloha nikdy nebeží dvakrát naraz.
    func run(_ id: UUID, auto: Bool = false) {
        guard let item = store.items.first(where: { $0.id == id }), !isBusy(id) else { return }
        busy.insert(id)
        changed()
        let date = clock()
        let before = removals
        background { [weak self] in
            guard let self else { return }
            let result = self.prepared(item, at: date, auto: auto)
            self.main { self.launch(id, result, before: before) }
        }
    }

    private func launch(_ id: UUID, _ preparation: Preparation, before: [String: Int]) {
        // Medzitým zmazaná: nespúšťa sa nič.
        guard let item = store.items.first(where: { $0.id == id }) else {
            busy.remove(id)
            changed()
            return
        }
        switch preparation {
        case .failed(let text):
            busy.remove(id)
            fail(item, name: item.name, text: text)
        case .unmarked(let volume):
            busy.remove(id)
            if removals[volume.mount, default: 0] == before[volume.mount, default: 0] { askRun(item, volume, true) }
        case .ready(let ready):
            let mount = ready.volume.mount
            guard removals[mount, default: 0] == before[mount, default: 0] else {
                busy.remove(id)
                fail(item, name: ready.volume.name, text: L("Disk nie je pripojený."))
                break
            }
            connected[mount] = ready.volume
            var registered = false
            // Zapíše sa pred spustením: úloha môže skončiť ešte počas neho.
            let register: (UUID) -> Void = { [weak self] job in
                guard let self, !registered else { return }
                registered = true
                let stamp = ready.options.backupDir.map { ($0 as NSString).lastPathComponent }
                self.running[job] = Run(item: id, volume: ready.volume, folder: ready.folder, skipped: ready.skipped, empty: ready.empty, stamp: stamp)
                self.busy.remove(id)
                let now = self.clock()
                // „Nedokončená“ platí od spustenia: keď appku medzitým ukončí, dobehne nabudúce.
                self.modify(id) {
                    $0.name = ready.volume.name
                    $0.folder = ready.folder
                    $0.lastRun = now
                    $0.unfinished = true
                    $0.lastResult = nil
                }
            }
            if let job = start?(ready.options, register) {
                register(job)
                return
            }
            if registered { return }
            busy.remove(id)
            fail(item, name: ready.volume.name, text: L("Prenos sa nepodarilo spustiť."))
        }
        ended(id)
    }

    /// Patrí úloha zálohe?
    func owns(_ job: UUID) -> Bool { running[job] != nil }

    /// Tesne pred spustením zálohy z fronty: ten istý disk na tom istom mieste a pripravený priečinok (nil = v poriadku).
    func recheck(_ job: UUID, _ done: @escaping (String?) -> Void) {
        guard let run = running[job], let item = store.items.first(where: { $0.id == run.item }) else {
            done(L("Prenos sa nepodarilo spustiť."))
            return
        }
        background { [weak self] in
            guard let self else { return }
            let found = self.scan().filter { $0.identity == item.volume }
            let problem: String?
            if found.count > 1 {
                problem = Self.duplicateText
            } else if found.first?.mount != run.volume.mount {
                problem = L("Disk nie je pripojený.")
            } else if !DiskBackup.hasMarker(mount: run.volume.mount, folder: run.folder, id: item.id) {
                // Značku zapísala príprava behu; ak chýba, na mieste je medzitým iný disk.
                problem = L("Na tomto disku zatiaľ nie je záloha z tejto appky.")
            } else {
                problem = DiskBackup.prepare(mount: run.volume.mount, folder: run.folder, id: item.id)
            }
            self.main { done(problem) }
        }
    }

    private func fail(_ item: DiskBackup, name: String, text: String) {
        modify(item.id) {
            $0.unfinished = true
            $0.lastResult = text
        }
        notify(L("Záloha: \(name)"), text)
    }

    private static func skippedText(_ skipped: [String], empty: [String]) -> String {
        var text = skipped.isEmpty ? "" : " " + L("Vynechané (nenašli sa): \(skipped.joined(separator: ", "))")
        if !empty.isEmpty { text += " " + L("Prázdne priečinky (nič sa z nich nezálohovalo): \(empty.joined(separator: ", "))") }
        return text
    }

    static func result(of job: RsyncJob) -> RunResult? {
        switch job.state {
        case .succeeded: return .succeeded
        case .failed(let message):
            let full = job.failedStatus == 11 && job.errorLines.contains { $0.contains("No space left") }
            return .failed(message, outOfSpace: full || message.contains("No space left"))
        case .cancelled: return .cancelled
        default: return nil
        }
    }

    /// Volá AppDelegate po skončení každej úlohy; true = bola to záloha a je vybavená (žiadne ďalšie okná).
    @discardableResult
    func jobFinished(_ job: UUID, _ result: RunResult, partly: Bool = false) -> Bool {
        guard let run = running.removeValue(forKey: job) else { return false }
        guard let item = store.items.first(where: { $0.id == run.item }) else { changed(); return true }
        let name = run.volume.name, mount = run.volume.mount, before = removals[mount, default: 0]
        busy.insert(item.id)
        background { [weak self] in
            guard let self else { return }
            var result = result
            // Hotová je záloha, až keď sú dáta naozaj na disku: inak by ju používateľ mohol po oznámení vytiahnuť priskoro.
            // `partly`: záloha bez súborov nad 4 GB sa hlási ako nedokončená, ale ostatné sa preniesli a musia byť na disku.
            if result == .succeeded || partly, !run.unplugged, let problem = self.flush(mount) { result = .failed(problem, outOfSpace: false) }
            let gone = self.volumeAt(mount)?.identity != run.volume.identity
            self.main {
                let lost = run.unplugged || gone || self.removals[mount, default: 0] != before
                if result == .succeeded, !lost {
                    self.succeeded(item, run)
                    return
                }
                self.busy.remove(item.id)
                let text: String
                if lost {
                    text = L("Nedokončená: disk bol odpojený. Dokončí sa pri ďalšom pripojení.")
                } else if case .failed(let message, let outOfSpace) = result {
                    text = outOfSpace ? L("Nedokončená: na disku nie je dosť miesta. Uvoľnite miesto a spustite zálohu znova.")
                        : L("Nedokončená: \(message)")
                } else {
                    text = L("Nedokončená: záloha bola zrušená.")
                }
                self.fail(item, name: name, text: text)
                self.ended(item.id)
            }
        }
        return true
    }

    private func succeeded(_ item: DiskBackup, _ run: Run) {
        let now = clock()
        let done = L("Záloha je hotová.") + Self.skippedText(run.skipped, empty: run.empty)
        busy.insert(item.id)
        modify(item.id) {
            $0.lastSuccess = now
            $0.unfinished = false
            $0.lastResult = done
        }
        let volume = run.volume
        background { [weak self] in
            guard let self else { return }
            var text = done
            // Pred mazaním starších verzií sa ešte raz overí, že na tom mieste je stále ten istý disk.
            if let stamp = run.stamp, self.volumeAt(volume.mount)?.identity == volume.identity,
               DiskBackup.hasMarker(mount: volume.mount, folder: run.folder, id: item.id) {
                let pruned = self.tidy(DiskBackup.target(mount: volume.mount, folder: run.folder), item.keep ?? 0, stamp)
                if pruned.failed > 0 { text += " " + L("Niektoré staršie verzie sa nepodarilo zmazať (\(pruned.failed)).") }
            }
            let current = self.volumeAt(volume.mount)
            if let current, current.total > 0, Double(current.free) / Double(current.total) < 0.05 {
                text += " " + L("Na disku ostáva málo miesta (menej ako 5 %).")
            }
            self.main {
                self.notify(L("Záloha: \(volume.name)"), text)
                // Vypnutie alebo zapnutie vysúvania počas behu platí.
                let eject = self.store.items.first { $0.id == item.id }?.ejectAfter == true
                // Disk, ktorý sa medzitým pripojil znova, sa nevysúva.
                guard eject, current?.identity == volume.identity, !self.replugged.contains(item.id) else {
                    self.busy.remove(item.id)
                    self.ended(item.id)
                    return
                }
                self.eject(volume) { problem in
                    self.busy.remove(item.id)
                    if let problem { self.notify(L("Disk „\(volume.name)“ sa nepodarilo vysunúť"), problem) }
                    self.ended(item.id)
                }
            }
        }
    }
}

// MARK: - Zistenie diskov (len macOS)

#if os(macOS)
enum DiskBackupVolumes {
    /// Čo o zväzku povedal systém; `disk` = celý fyzický disk, na ktorom leží.
    struct Facts {
        var mount: String
        var volume: [String: Any]
        var disk: [String: Any]
        var diskID: String
        var timeMachine = false
    }

    /// Prečo sa na zväzok nezálohuje (nil = dá sa). Čistá funkcia.
    static func refusal(_ facts: Facts, systemDisks: Set<String>) -> String? {
        let parts = facts.mount.split(separator: "/")
        if parts.count != 2 || parts.first != "Volumes" || parts.last?.hasPrefix(".") == true { return "system" }
        for info in [facts.volume, facts.disk] {
            if info["BusProtocol"] as? String == "Disk Image" { return "image" }
            if info["OpticalDeviceType"] != nil || info["OpticalMediaType"] != nil { return "optical" }
        }
        if facts.disk["VirtualOrPhysical"] as? String == "Virtual" { return "image" }
        if ["cd9660", "udf", "cddafs"].contains(facts.volume["FilesystemType"] as? String ?? "") { return "optical" }
        let card = facts.disk["BusProtocol"] as? String == "Secure Digital"
        if (facts.disk["Internal"] as? Bool ?? true) && !card { return "internal" }
        if systemDisks.contains(facts.diskID) || facts.disk["OSInternalMedia"] as? Bool == true { return "system" }
        if (facts.volume["WritableVolume"] as? Bool ?? facts.volume["Writable"] as? Bool) != true { return "readonly" }
        if facts.timeMachine { return "timemachine" }
        return nil
    }

    static func kind(_ disk: [String: Any]) -> DiskBackupVolume.Kind {
        let bus = disk["BusProtocol"] as? String ?? ""
        if bus == "Secure Digital" { return .card }
        if bus == "USB", disk["RemovableMedia"] as? Bool == true || disk["Removable"] as? Bool == true { return .stick }
        return .disk
    }

    /// Prípojné body, ktoré pripadajú do úvahy, z tabuľky systému (nečaká na disk).
    private static func candidates() -> [String] {
        NetworkVolumes.mounts().filter { !$0.network && $0.point.hasPrefix("/Volumes/") && !$0.point.hasPrefix("/Volumes/.") }.map(\.point)
    }

    private static func read(_ mount: String, system: Set<String>, backups: (names: Set<String>, mounts: Set<String>)) -> DiskBackupVolume? {
        guard let info = DeviceWipe.plist(["info", "-plist", mount]), info["MountPoint"] as? String == mount else { return nil }
        let store = (info["APFSPhysicalStores"] as? [[String: Any]])?.first?["APFSPhysicalStore"] as? String
        guard let id = EjectGroup.wholeDisk(of: store ?? info["ParentWholeDisk"] as? String ?? ""),
              let disk = DeviceWipe.plist(["info", "-plist", id]) else { return nil }
        let url = URL(fileURLWithPath: mount, isDirectory: true)
        let values = try? url.resourceValues(forKeys: [.volumeUUIDStringKey, .volumeNameKey, .volumeTotalCapacityKey,
                                                       .volumeAvailableCapacityKey, .volumeIsBrowsableKey])
        guard values?.volumeIsBrowsable != false else { return nil }
        let name = values?.volumeName ?? (mount as NSString).lastPathComponent
        let timeMachine = backups.mounts.contains(mount) || backups.names.contains(name)
            || FileManager.default.fileExists(atPath: mount + "/Backups.backupdb")
        let facts = Facts(mount: mount, volume: info, disk: disk, diskID: id, timeMachine: timeMachine)
        guard refusal(facts, systemDisks: system) == nil else { return nil }
        return DiskBackupVolume(identity: values?.volumeUUIDString ?? "", mount: mount, name: name, kind: kind(disk),
                                total: Int64(values?.volumeTotalCapacity ?? 0), free: Int64(values?.volumeAvailableCapacity ?? 0))
    }

    /// Volá sa mimo hlavného vlákna (diskutil). Keď sa nedá zistiť systémový disk, neponúkne sa nič.
    static func all() -> [DiskBackupVolume] {
        let points = candidates()
        guard !points.isEmpty, let system = DeviceWipe.systemDisks() else { return [] }
        let backups = DeviceWipe.timeMachine()
        return points.compactMap { read($0, system: system, backups: backups) }
    }

    static func at(_ mount: String) -> DiskBackupVolume? {
        guard candidates().contains(mount), let system = DeviceWipe.systemDisks() else { return nil }
        return read(mount, system: system, backups: DeviceWipe.timeMachine())
    }
}
#endif
