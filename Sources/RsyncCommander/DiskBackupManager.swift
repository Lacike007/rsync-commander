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

/// Uložené zálohy a ich spoločné nastavenia. Čítanie a zápis sa dajú nahradiť (testy nesiahajú na nastavenia appky).
struct DiskBackupStore {
    var read: (String) -> Any?
    var write: (String, Any?) -> Void

    static let itemsKey = "diskBackups", askKey = "askNewDisks", ignoredKey = "ignoredDisks", keepKey = "defaultKeep"

    static var standard: DiskBackupStore {
        DiskBackupStore(read: { UserDefaults.standard.object(forKey: $0) },
                        write: { UserDefaults.standard.set($1, forKey: $0) })
    }

    static func memory() -> DiskBackupStore {
        final class Box { var values: [String: Any] = [:] }
        let box = Box()
        return DiskBackupStore(read: { box.values[$0] }, write: { box.values[$0] = $1 })
    }

    /// Poškodený záznam sa preskočí, ostatné sa načítajú.
    private struct Entry: Decodable {
        let value: DiskBackup?
        init(from decoder: Decoder) throws { value = try? DiskBackup(from: decoder) }
    }

    var items: [DiskBackup] {
        get {
            guard let data = read(Self.itemsKey) as? Data,
                  let list = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
            return list.compactMap { $0.value }.map { item in
                var item = item
                if let keep = item.keep, keep < 0 || keep > DiskBackup.maxKeep { item.keep = nil }
                return item
            }
        }
        nonmutating set {
            if let data = try? JSONEncoder().encode(newValue) { write(Self.itemsKey, data) }
        }
    }

    var askNewDisks: Bool {
        get { read(Self.askKey) as? Bool ?? true }
        nonmutating set { write(Self.askKey, newValue) }
    }

    var ignoredDisks: [String] {
        get { read(Self.ignoredKey) as? [String] ?? [] }
        nonmutating set { write(Self.ignoredKey, newValue) }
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
    var start: ((JobOptions) -> UUID?)?
    var cancel: (UUID) -> Void = { _ in }
    var notify: (String, String) -> Void = { _, _ in }
    var askNewDisk: (DiskBackupVolume) -> Void = { _ in }
    var askRun: (DiskBackup, DiskBackupVolume) -> Void = { _, _ in }
    /// Disk zmizol: otázka na neho sa zavrie.
    var closeQuestion: (String) -> Void = { _ in }
    /// Vysunie disk; chyba ako text (nil = vysunutý).
    var eject: (DiskBackupVolume, @escaping (String?) -> Void) -> Void = { _, done in done(nil) }
    var prune: (String, Int) -> DiskBackup.Pruned = { DiskBackup.prune(backup: $0, keep: $1) }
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
        var skipped: [String]
        var unplugged = false
    }
    private var running: [UUID: Run] = [:]
    /// Zálohy, ktoré sa pripravujú alebo dokončujú (upratovanie, vysunutie).
    private var busy: Set<UUID> = []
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

    /// Uloží zmeny z okna. Čo medzitým zapísal beh (kedy bežal a ako dopadol), ostane.
    func save(_ edited: DiskBackup) {
        var list = store.items
        if let index = list.firstIndex(where: { $0.id == edited.id }) {
            var item = edited
            item.lastRun = list[index].lastRun
            item.lastSuccess = list[index].lastSuccess
            item.lastResult = list[index].lastResult
            item.unfinished = list[index].unfinished
            list[index] = item
        } else {
            list.append(edited)
            store.ignoredDisks = store.ignoredDisks.filter { $0 != edited.volume }
            closeQuestion(edited.volume)
        }
        store.items = list
        changed()
    }

    /// Prestať zálohovať: zmaže sa len záznam, súbory na disku ostanú. Bežiaca záloha sa zruší.
    func remove(_ id: UUID) {
        store.items = store.items.filter { $0.id != id }
        for (job, run) in running where run.item == id { cancel(job) }
        changed()
    }

    func ignore(_ identity: String) {
        guard !identity.isEmpty, !store.ignoredDisks.contains(identity) else { return }
        store.ignoredDisks = store.ignoredDisks + [identity]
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
                run(item.id)
            }
        }
    }

    func begin() {
        background { [weak self] in
            guard let self else { return }
            let volumes = self.scan()
            self.main { self.started(with: volumes) }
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
            switch item.trigger {
            case .auto: run(item.id)
            case .ask: if !isBusy(item.id) { askRun(item, volume) }
            case .manual: break
            }
        } else if !duplicate, store.askNewDisks, !store.ignoredDisks.contains(volume.identity) {
            askNewDisk(volume)
        }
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
        var skipped: [String]
    }

    private enum Preparation {
        case ready(Prepared)
        case failed(String)
    }

    /// Všetko tesne pred spustením (mimo hlavného vlákna): disk podľa identifikátora, priečinok, zdroje.
    private func prepared(_ item: DiskBackup, at date: Date) -> Preparation {
        let found = scan().filter { $0.identity == item.volume && !item.volume.isEmpty }
        guard let volume = found.first else { return .failed(L("Disk nie je pripojený.")) }
        guard found.count == 1 else { return .failed(Self.duplicateText) }
        if let problem = DiskBackup.prepare(mount: volume.mount, folder: item.folder) { return .failed(problem) }
        var usable = item
        var skipped: [String] = []
        usable.sources = item.sources.filter { source in
            let ok = Platform.isAbsoluteLocal(source) && FileManager.default.fileExists(atPath: source)
                && DiskBackup.sourceProblem(source, existing: [], mount: volume.mount) == nil
            if !ok { skipped.append(source) }
            return ok
        }
        if usable.sources.isEmpty { return .failed(L("Žiadny zo zálohovaných priečinkov sa nenašiel.")) }
        guard var options = usable.options(mount: volume.mount, at: date) else { return .failed(L("Neplatný priečinok zálohy.")) }
        options.title = L("Záloha: \(volume.name)")
        guard volumeAt(volume.mount)?.identity == item.volume else { return .failed(L("Disk nie je pripojený.")) }
        return .ready(Prepared(volume: volume, options: options, skipped: skipped))
    }

    /// Spustí zálohu (automaticky po pripojení aj tlačidlom). Tá istá záloha nikdy nebeží dvakrát naraz.
    func run(_ id: UUID) {
        guard let item = store.items.first(where: { $0.id == id }), !isBusy(id) else { return }
        busy.insert(id)
        changed()
        let date = clock()
        let before = removals
        background { [weak self] in
            guard let self else { return }
            let result = self.prepared(item, at: date)
            self.main { self.launch(id, result, before: before) }
        }
    }

    private func launch(_ id: UUID, _ preparation: Preparation, before: [String: Int]) {
        busy.remove(id)
        // Medzitým zmazaná alebo upravená na iné nastavenie: nespúšťa sa nič.
        guard let item = store.items.first(where: { $0.id == id }) else { changed(); return }
        switch preparation {
        case .failed(let text):
            fail(item, name: item.name, text: text)
        case .ready(let ready):
            let mount = ready.volume.mount
            guard removals[mount, default: 0] == before[mount, default: 0] else {
                fail(item, name: ready.volume.name, text: L("Disk nie je pripojený."))
                return
            }
            connected[mount] = ready.volume
            guard let job = start?(ready.options) else {
                fail(item, name: ready.volume.name, text: L("Prenos sa nepodarilo spustiť."))
                return
            }
            running[job] = Run(item: id, volume: ready.volume, skipped: ready.skipped)
            let now = clock()
            // „Nedokončená“ platí od spustenia: keď appku medzitým ukončí, dobehne nabudúce.
            modify(id) {
                $0.name = ready.volume.name
                $0.lastRun = now
                $0.unfinished = true
                $0.lastResult = nil
            }
        }
    }

    private func fail(_ item: DiskBackup, name: String, text: String) {
        modify(item.id) {
            $0.unfinished = true
            $0.lastResult = text
        }
        notify(L("Záloha: \(name)"), text)
    }

    private static func skippedText(_ skipped: [String]) -> String {
        skipped.isEmpty ? "" : " " + L("Vynechané (nenašli sa): \(skipped.joined(separator: ", "))")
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
    func jobFinished(_ job: UUID, _ result: RunResult) -> Bool {
        guard let run = running.removeValue(forKey: job) else { return false }
        guard let item = store.items.first(where: { $0.id == run.item }) else { changed(); return true }
        let name = run.volume.name
        if result == .succeeded {
            succeeded(item, run)
            return true
        }
        busy.insert(item.id)
        background { [weak self] in
            guard let self else { return }
            let gone = self.volumeAt(run.volume.mount)?.identity != run.volume.identity
            self.main {
                self.busy.remove(item.id)
                let text: String
                if run.unplugged || gone {
                    text = L("Nedokončená: disk bol odpojený. Dokončí sa pri ďalšom pripojení.")
                } else if case .failed(let message, let outOfSpace) = result {
                    text = outOfSpace ? L("Nedokončená: na disku nie je dosť miesta. Uvoľnite miesto a spustite zálohu znova.")
                        : L("Nedokončená: \(message)")
                } else {
                    text = L("Nedokončená: záloha bola zrušená.")
                }
                self.fail(item, name: name, text: text)
            }
        }
        return true
    }

    private func succeeded(_ item: DiskBackup, _ run: Run) {
        let now = clock()
        let done = L("Záloha je hotová.") + Self.skippedText(run.skipped)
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
            if let keep = item.keep, keep >= 1, self.volumeAt(volume.mount)?.identity == volume.identity {
                let pruned = self.prune(DiskBackup.target(mount: volume.mount, folder: item.folder), keep)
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
                guard eject, current?.identity == volume.identity else {
                    self.busy.remove(item.id)
                    self.changed()
                    return
                }
                self.eject(volume) { problem in
                    self.busy.remove(item.id)
                    if let problem { self.notify(L("Disk „\(volume.name)“ sa nepodarilo vysunúť"), problem) }
                    self.changed()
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
