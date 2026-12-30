import Foundation

/// Kedy sa má prenos spustiť: raz, každý deň, vo vybrané dni v týždni alebo každých N hodín.
/// Appka musí bežať – plánuje sama (žiadny cron, launchd ani Plánovač úloh).
struct TransferSchedule: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable {
        case once, daily, weekdays, interval
    }

    var kind: Kind
    /// Pri `once` presný čas; pri `daily` a `weekdays` sa berie len hodina a minúta; pri `interval` prvé spustenie.
    var date: Date
    /// Dni v týždni podľa Calendar: 1 = nedeľa, 2 = pondelok … 7 = sobota.
    var weekdays: [Int] = []
    var hours: Int = 1

    /// Najbližšie spustenie po čase `now` (nil = jednorazový prenos, ktorého čas už prešiel).
    func next(after now: Date, calendar: Calendar = .current) -> Date? {
        switch kind {
        case .once:
            return date > now ? date : nil
        case .interval:
            let step = TimeInterval(min(max(1, hours), 8760)) * 3600   // obmedzené – veľké číslo by pretieklo
            if date > now { return date }
            let passed = floor(now.timeIntervalSince(date) / step) + 1
            return date.addingTimeInterval(passed * step)
        case .daily, .weekdays:
            let time = calendar.dateComponents([.hour, .minute], from: date)
            var day = calendar.startOfDay(for: now)
            for _ in 0..<8 {
                if let candidate = calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: 0, of: day),
                   candidate > now,
                   kind == .daily || weekdays.contains(calendar.component(.weekday, from: candidate)) {
                    return candidate
                }
                guard let following = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
                day = following
            }
            return nil
        }
    }

    /// Krátky popis: „každý deň o 12:00“, „Po, St, Pi o 7:30“, „každých 6 h“, „jednorazovo“.
    var summary: String {
        let time = Self.timeFormatter.string(from: date)
        switch kind {
        case .once: return L("jednorazovo")
        case .daily: return L("každý deň o \(time)")
        case .weekdays:
            let names = Self.weekdayOrder.filter { weekdays.contains($0) }.map { Self.weekdayName($0) }
            return names.joined(separator: ", ") + " " + L("o \(time)")
        case .interval: return L("každých \(hours) h")
        }
    }

    /// Pondelok ako prvý deň (ako v strednej Európe).
    static let weekdayOrder = [2, 3, 4, 5, 6, 7, 1]

    static func weekdayName(_ day: Int) -> String {
        switch day {
        case 2: return L("Po")
        case 3: return L("Ut")
        case 4: return L("St")
        case 5: return L("Št")
        case 6: return L("Pi")
        case 7: return L("So")
        default: return L("Ne")
        }
    }

    static var timeFormatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Lang.current)
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter
    }

    /// „dnes 12:00“, „zajtra 7:30“, inak dátum a čas.
    static func describe(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let time = timeFormatter.string(from: date)
        if calendar.isDate(date, inSameDayAs: now) { return L("dnes \(time)") }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: tomorrow) {
            return L("zajtra \(time)")
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Lang.current)
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}

/// Ako zálohovať: jedna aktuálna kópia (zmenené súbory sa prepíšu), kópia so starými verziami bokom
/// (_verzie/dátum v cieli), alebo každý beh do nového priečinka s dátumom (snímky s pevnými odkazmi).
struct BackupSettings: Codable, Equatable {
    enum Style: String, Codable, CaseIterable { case update, versions, snapshots }
    var style: Style = .update
    /// Snímky: koľko posledných ponechať (staršie appka zmaže).
    var keep = 10
    /// Snímky, ktoré appka vytvorila (len tie môže pri upratovaní zmazať), od najstaršej.
    var snapshots: [String] = []
    /// Posledná úspešná snímka – z nej sa prepájajú nezmenené súbory.
    var lastGood: String?
    /// Snímky, ktorých beh sa nedokončil (zlyhal, zrušený, práve beží). Do počtu `keep` sa nerátajú.
    var unfinished: [String]?

    static let versionsFolder = "_verzie"
    /// Prázdny súbor v koreni nedokončenej snímky na miestnom disku (rovnako v okne Qt). Snímka bez neho je celá.
    static let unfinishedMarker = ".rsync-commander-nedokoncene"

    enum SnapshotState { case good, unfinished, gone, unknown }

    /// Zapíše snímku do histórie a či sa jej beh podaril.
    mutating func record(_ name: String, succeeded: Bool) {
        if !snapshots.contains(name) { snapshots.append(name) }
        var open = (unfinished ?? []).filter { $0 != name }
        if succeeded { lastGood = name } else { open.append(name) }
        unfinished = open.isEmpty ? nil : open
    }

    mutating func forget(_ names: [String]) {
        snapshots.removeAll { names.contains($0) }
        let open = (unfinished ?? []).filter { !names.contains($0) }
        unfinished = open.isEmpty ? nil : open
    }

    /// Čo upratať: keď je dokončených snímok aspoň `keep`, zmaže sa všetko staršie ako najstaršia z ponechaných
    /// (aj nedokončené). Posledná úspešná sa nezmaže nikdy, nedokončená nevytlačí dokončenú.
    func outdated(state: (String) -> SnapshotState) -> [String] {
        let states = snapshots.map { (name: $0, state: state($0)) }
        let good = states.indices.filter { states[$0].state == .good }
        let keep = max(1, self.keep)
        guard good.count >= keep else { return [] }
        return states[..<good[good.count - keep]]
            .filter { ($0.state == .good || $0.state == .unfinished) && $0.name != lastGood }.map(\.name)
    }

    /// Názov priečinka zálohy podľa času spustenia (2026-12-12_1500).
    static func stamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd_HHmm"
        return formatter.string(from: date)
    }

    /// Cieľ snímky: priečinok zálohy + názov snímky (aj na serveri „server:/cesta“; „server:“ a prázdna cesta
    /// znamenajú domovský priečinok, nie koreň disku).
    static func join(_ base: String, _ name: String) -> String {
        if base.isEmpty || base.hasSuffix(":") { return base + name }
        return base.hasSuffix("/") ? base + name : base + "/" + name
    }

    /// Len názvy, aké appka sama vytvára (2026-12-12_1500, prípadne -NN) – nič iné sa pri upratovaní nezmaže,
    /// ani keby niekto upravil uložený zoznam snímok.
    /// Kontrola po znakoch (regulárny výraz s „$“ by vo Foundation pre Linux pustil aj nový riadok na konci).
    static func isSnapshotName(_ name: String) -> Bool {
        let c = Array(name.utf8)
        guard [15, 17, 18].contains(c.count) else { return false }
        func digits(_ range: Range<Int>) -> Bool { range.allSatisfy { (48...57).contains(c[$0]) } }
        guard digits(0..<4), c[4] == 45, digits(5..<7), c[7] == 45, digits(8..<10), c[10] == 95, digits(11..<15) else {
            return false
        }
        return c.count == 15 || (c[15] == 45 && digits(16..<c.count))
    }
}

/// Naplánovaný prenos: čo (voľby ako pri uloženej úlohe), kedy, a výsledok posledného behu.
struct ScheduledTransfer: Codable, Equatable {
    var id = UUID()
    var name: String
    var options: JobOptions
    var schedule: TransferSchedule
    /// Najbližšie spustenie; nil = jednorazový prenos už prebehol alebo zlyhal (ostáva v zozname s výsledkom).
    var nextRun: Date?
    var lastRun: Date?
    var lastResult: String?
    var lastSucceeded: Bool?
    /// Koľký opakovaný pokus po zlyhaní spojenia (0 = riadny beh).
    var attempt = 0
    /// Ako zálohovať (nil = jedna aktuálna kópia, ako pri bežnom prenose).
    var backup: BackupSettings?
    /// Snímka, do ktorej práve beží prenos (po úspechu sa zapíše medzi snímky).
    var runningSnapshot: String?

    /// Voľby pre jeden beh: verzie do _verzie/dátum, alebo nový priečinok s prepojením na predošlú snímku.
    func optionsForRun(at date: Date = Date()) -> (options: JobOptions, snapshot: String?) {
        var run = options
        guard let backup else { return (run, nil) }
        let stamp = BackupSettings.stamp(date)
        switch backup.style {
        case .update:
            return (run, nil)
        case .versions:
            run.backupDir = BackupSettings.versionsFolder + "/" + stamp
            return (run, nil)
        case .snapshots:
            var name = stamp
            if backup.snapshots.contains(name) { name += "-" + String(Int(date.timeIntervalSince1970) % 100) }
            run.destination = BackupSettings.join(options.destination, name)
            if run.mode == .mirror { run.mode = .copy }   // nový priečinok je vždy presná kópia zdroja
            if let previous = backup.lastGood { run.linkDest = "../" + previous }
            return (run, name)
        }
    }
}

enum ScheduledTransfers {
    private static let key = "scheduledTransfers"
    /// Po zlyhaní spojenia: ďalší pokus o 5 minút, najviac 3-krát.
    static let retryDelay: TimeInterval = 5 * 60
    static let maxRetries = 3

    static var all: [ScheduledTransfer] {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
            return (try? JSONDecoder().decode([ScheduledTransfer].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: key) }
        }
    }

    /// Zlyhanie, pri ktorom má zmysel skúsiť to znova: ssh (255), prerušené spojenie (12), chyba protokolu (5),
    /// soket (10), časový limit (35) – rovnaké kódy ako v rscc.
    static func isConnectionFailure(_ status: Int32?) -> Bool {
        guard let status else { return false }
        return [255, 12, 5, 10, 35].contains(status)
    }

    /// Cieľ na externom disku (/Volumes/Meno), ktorý práve nie je pripojený – tiež sa oplatí skúsiť neskôr.
    static func missingVolume(_ options: JobOptions) -> String? {
        for path in [options.destination] + options.sources where path.hasPrefix("/Volumes/") {
            let parts = path.split(separator: "/", maxSplits: 3)
            guard parts.count >= 2 else { continue }
            let volume = "/" + parts[0] + "/" + parts[1]
            if !FileManager.default.fileExists(atPath: volume) { return volume }
        }
        return nil
    }
}

// Len macOS: zvyšok potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Spúšťa naplánované prenosy, kým appka beží. Drží Mac hore (bez uspania pri nečinnosti), kým je niečo naplánované.
final class TransferScheduler {
    static let shared = TransferScheduler()

    /// Spustí prenos (AppDelegate); vráti úlohu, aby sa dalo zistiť, ako dopadla.
    var start: ((JobOptions) -> RsyncJob?)?
    /// Oznámenie systému (AppDelegate.notify).
    var notify: ((String, String) -> Void)?
    /// Zmena zoznamu alebo času (obnoví okno prenosov a ikonu v lište).
    var changed: (() -> Void)?

    private var timer: Timer?
    /// Pravidelná kontrola beží až po begin() a len vtedy, keď je niečo naplánované (inak appku zbytočne budí).
    private var begun = false
    private var activity: NSObjectProtocol?
    /// Bežiaca úloha → naplánovaný prenos, ktorý ju spustil.
    private var running: [UUID: UUID] = [:]
    /// Zmeškané prenosy, na ktoré sa appka ešte pýta: pravidelná kontrola ich medzitým nespustí.
    private var asking: Set<UUID> = []
    /// Prenosy, pri ktorých sa pred spustením čaká na odpoveď disku.
    private var checking: Set<UUID> = []
    /// Už oznámené „o 2 minúty sa spustí“.
    private var announced: Set<String> = []

    /// Zmena zoznamu naplánovaných (budík v okne s panelmi sa podľa nej ukáže či skryje).
    static let didChange = Notification.Name("RsyncCommanderSchedulesChanged")

    var items: [ScheduledTransfer] { ScheduledTransfers.all }
    var pending: [ScheduledTransfer] { items.filter { $0.nextRun != nil }.sorted { $0.nextRun! < $1.nextRun! } }
    var next: ScheduledTransfer? { pending.first }

    func isRunning(_ id: UUID) -> Bool { running.values.contains(id) }

    /// Pri štarte appky: zmeškané prenosy (appka vtedy nebežala) sa opýta, potom pravidelná kontrola.
    func begin() {
        // Jednorazové prenosy, ktoré prebehli úspešne ešte pred touto verziou, už nie sú naplánované.
        let finished = items.filter { $0.nextRun == nil && $0.lastSucceeded == true }.map(\.id)
        if !finished.isEmpty {
            ScheduledTransfers.all = items.filter { !finished.contains($0.id) }
            changed?()
            NotificationCenter.default.post(name: Self.didChange, object: nil)
        }
        let now = Date()
        for item in items {
            guard let when = item.nextRun, when < now.addingTimeInterval(-60) else { continue }
            asking.insert(item.id)
            // Po jednom cez ModalQueue: prenos spustený z prvej otázky ukazuje priebeh, aj keď je otvorená ďalšia.
            ModalQueue.run { [self] in
                defer { asking.remove(item.id) }
                // Kým otázka čakala, mohol ho používateľ spustiť, zmeniť alebo zmazať v okne Prenosy.
                guard let current = items.first(where: { $0.id == item.id }), current.nextRun == when, !isRunning(item.id) else { return }
                if askMissed(current, when) {
                    run(item.id)
                } else {
                    update(item.id) { $0.nextRun = $0.schedule.next(after: Date()) }
                }
            }
        }
        begun = true
        updateActivity()
    }

    /// Otázka na zmeškaný prenos (true = spustiť teraz); test ju nahradí.
    var askMissed: (ScheduledTransfer, Date) -> Bool = { item, when in
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Zmeškaný prenos „\(item.name)“")
        alert.informativeText = L("Mal sa spustiť \(TransferSchedule.describe(when)), keď appka nebežala.")
            + "\n\n" + SavedJobs.summary(item.options)
        alert.addButton(withTitle: L("Spustiť teraz"))
        alert.addButton(withTitle: L("Preskočiť"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    func tick() {
        let now = Date()
        for item in items {
            guard let when = item.nextRun, !isRunning(item.id), !asking.contains(item.id) else { continue }
            let key = "\(item.id)-\(when.timeIntervalSince1970)"
            if when <= now {
                run(item.id)
            } else if when.timeIntervalSince(now) <= 120, item.attempt == 0, !announced.contains(key) {
                announced.insert(key)
                notify?(L("Prenos sa spustí o 2 minúty"), item.name)
            }
        }
    }

    func add(_ item: ScheduledTransfer) {
        var item = item
        // Sieťové disky prenosu sa zapamätajú s naplánovaným prenosom (overia sa pri každom behu).
        NetworkVolumes.remember(in: &item.options, adopt: true)
        var list = items
        list.append(item)
        ScheduledTransfers.all = list
        updateActivity()
        changed?()
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    func replace(_ item: ScheduledTransfer) {
        var item = item
        NetworkVolumes.remember(in: &item.options, adopt: true)
        var list = items
        if let index = list.firstIndex(where: { $0.id == item.id }) { list[index] = item } else { list.append(item) }
        ScheduledTransfers.all = list
        updateActivity()
        changed?()
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    func remove(_ id: UUID) {
        ScheduledTransfers.all = items.filter { $0.id != id }
        updateActivity()
        changed?()
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    private func update(_ id: UUID, _ change: (inout ScheduledTransfer) -> Void) {
        var list = items
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[index])
        ScheduledTransfers.all = list
        updateActivity()
        changed?()
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    /// Spustí naplánovaný prenos hneď (aj ručne z okna prenosov). Bez otázok – používateľ pri počítači byť nemusí.
    func run(_ id: UUID) {
        guard let item = items.first(where: { $0.id == id }), !isRunning(id) else { return }
        let options = item.options
        let silent = { [weak self] () -> Void in
            self?.finish(id, succeeded: false, text: L("Disk neodpovedá"), retry: true)
        }
        // Zápis značky z predošlého spustenia ešte beží: druhé spustenie nezačne.
        if FileWork.isRunning("marker:\(id)") {
            if !checking.contains(id) { silent() }
            return
        }
        // Disky sa pýtajú mimo hlavného vlákna; kým predošlá otázka na ten istý prenos visí, ide to ako mlčiaci disk.
        let key = "schedule:\(id)"
        if FileWork.isRunning(key) {
            // Otázka, ktorá ešte len beží (klik dvakrát po sebe), sa nepočíta ako zlyhanie.
            if !checking.contains(id) { silent() }
            return
        }
        checking.insert(id)
        FileWork.run(key, abandon: true, { () -> (source: String?, volume: String?) in
            let volume = ScheduledTransfers.missingVolume(options)
            let source = volume != nil ? nil : options.sources.first {
                !RsyncCommand.isRemote($0) && !FileManager.default.fileExists(atPath: $0)
            }
            return (source, volume)
        }, silent: { [weak self] in
            self?.checking.remove(id)
            silent()
        }, done: { [weak self] found in
            guard let self else { return }
            self.checking.remove(id)
            // Kým disk odpovedal, mohol sa prenos zmazať, upraviť alebo spustiť.
            guard let current = self.items.first(where: { $0.id == id }), current.options == options, !self.isRunning(id) else { return }
            self.start(current, missingSource: found.source, missingVolume: found.volume)
        })
    }

    private func start(_ item: ScheduledTransfer, missingSource: String?, missingVolume: String?) {
        let id = item.id
        if let missingSource {
            finish(id, succeeded: false, text: L("Zdroj sa nenašiel: \(missingSource)"), retry: false)
            return
        }
        if let missingVolume {
            finish(id, succeeded: false, text: L("Disk \(missingVolume) nie je pripojený."), retry: true)
            return
        }
        let (options, snapshot) = item.optionsForRun()
        let base = item.options.destination
        guard let snapshot, !RsyncCommand.isRemote(base) else { return launch(item, options, snapshot) }
        // Značka nedokončenej snímky vznikne pred prenosom (mimo hlavného vlákna).
        checking.insert(id)
        // Zápis sa neopúšťa, len sa ohlási mlčiaci disk; neskorá odpoveď potom prenos už nespustí.
        var reported = false
        FileWork.run("marker:\(id)", { Self.markUnfinished(snapshot, in: base, options: options) }, silent: { [weak self] in
            reported = true
            self?.checking.remove(id)
            self?.finish(id, succeeded: false, text: L("Disk neodpovedá"), retry: true)
        }, done: { [weak self] problem in
            guard let self else { return }
            self.checking.remove(id)
            guard !reported, let current = self.items.first(where: { $0.id == id }), current.options == item.options, !self.isRunning(id) else {
                Self.cleaner(for: base) {
                    let folder = BackupSettings.join(base, snapshot)
                    unlink(folder + "/" + BackupSettings.unfinishedMarker)
                    rmdir(folder)   // len prázdny
                }
                return
            }
            if let problem {
                self.finish(id, succeeded: false, text: L("Do cieľa sa nedá zapisovať: \(problem)"), retry: true)
            } else {
                self.launch(current, options, snapshot)
            }
        })
    }

    /// nil = značka je na mieste (alebo cieľ nie je pripojený a prenos to ohlási sám), inak text chyby.
    private static func markUnfinished(_ snapshot: String, in base: String, options: JobOptions) -> String? {
        // Na nepripojený sieťový disk sa nič nevytvára.
        if NetworkVolumes.missingRoot(options) != nil { return nil }
        let folder = BackupSettings.join(base, snapshot)
        for path in [base, folder] where mkdir(path, 0o777) != 0 && errno != EEXIST {
            return String(cString: strerror(errno))
        }
        let fd = open(folder + "/" + BackupSettings.unfinishedMarker, O_WRONLY | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o666)
        if fd < 0 { return String(cString: strerror(errno)) }
        close(fd)
        return nil
    }

    private func launch(_ item: ScheduledTransfer, _ options: JobOptions, _ snapshot: String?) {
        let id = item.id
        guard let job = start?(options) else {
            // Priečinok snímky so značkou už môže existovať: zapíše sa ako nedokončený.
            if let snapshot { update(id) { $0.backup?.record(snapshot, succeeded: false) } }
            finish(id, succeeded: false, text: L("Prenos sa nepodarilo spustiť."), retry: false)
            return
        }
        job.unattended = true
        running[job.id] = id
        update(id) {
            $0.lastRun = Date()
            $0.runningSnapshot = snapshot
            // Kým beh neskončí úspechom, snímka je nedokončená (platí aj po ukončení appky uprostred behu).
            if let snapshot { $0.backup?.record(snapshot, succeeded: false) }
        }
    }

    /// Volá AppDelegate po skončení každej úlohy. Vráti true, ak úlohu spustil plánovač a sám ju vybavil
    /// (vtedy appka neukazuje okno s chybou – používateľ pri počítači byť nemusí, dostane oznámenie).
    @discardableResult
    func jobFinished(_ job: RsyncJob) -> Bool {
        guard let id = running.removeValue(forKey: job.id) else { return false }
        switch job.state {
        case .succeeded:
            // Korene, ktoré sa prenos naučil pri behu (plán vznikol pred touto poistkou alebo pri odpojenom disku).
            if let roots = job.options.networkRoots {
                update(id) {
                    $0.options.networkRoots = roots
                    $0.options.networkSources = job.options.networkSources
                }
            }
            finish(id, succeeded: true, text: job.statusText, retry: false)
        case .failed(let message):
            finish(id, succeeded: false, text: message,
                   retry: ScheduledTransfers.isConnectionFailure(job.failedStatus) || job.networkVolumeMissing)
        case .cancelled:
            finish(id, succeeded: false, text: L("Zrušené."), retry: false)
        default:
            break
        }
        return true
    }

    private func finish(_ id: UUID, succeeded: Bool, text: String, retry: Bool) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        if !succeeded && retry && item.attempt < ScheduledTransfers.maxRetries {
            let attempt = item.attempt + 1
            update(id) {
                $0.attempt = attempt
                $0.nextRun = Date().addingTimeInterval(ScheduledTransfers.retryDelay)
                $0.lastResult = text
                $0.lastSucceeded = false
                $0.runningSnapshot = nil
            }
            notify?(L("Prenos „\(item.name)“ zlyhal – skúsim to znova o 5 minút"),
                    L("Pokus \(attempt + 1) zo \(ScheduledTransfers.maxRetries + 1): \(text)"))
            return
        }
        // Pri presune sú v starších snímkach jediné kópie súborov: nikdy sa nemažú.
        let keepsAll = item.options.mode == .move && item.backup?.style == .snapshots
        let text = keepsAll ? text + " · " + L("Staré snímky sa nemažú: pri presune sú v nich jediné kópie súborov.") : text
        let snapshot = item.runningSnapshot
        update(id) {
            $0.attempt = 0
            $0.lastResult = text
            $0.lastSucceeded = succeeded
            $0.nextRun = $0.schedule.next(after: Date())
            if let snapshot = $0.runningSnapshot { $0.backup?.record(snapshot, succeeded: succeeded) }
            $0.runningSnapshot = nil
        }
        if let backup = items.first(where: { $0.id == id })?.backup, item.backup?.style == .snapshots {
            prune(id, backup, base: item.options.destination, completed: succeeded ? snapshot : nil, delete: !keepsAll)
        }
        // Jednorazový prenos, ktorý prebehol úspešne, už nie je naplánovaný: zo zoznamu zmizne (výsledok ostáva
        // v riadku prenosu a v oznámení). Zlyhaný ostane s ✗, aby sa dal spustiť znova.
        if succeeded, items.first(where: { $0.id == id })?.nextRun == nil { remove(id) }
        if succeeded {
            notify?(L("Naplánovaný prenos „\(item.name)“ je hotový"), text)
        } else {
            notify?(L("Naplánovaný prenos „\(item.name)“ zlyhal"), text)
        }
    }

    /// Po skončení behu: odstráni značku dokončenej snímky a zmaže nadbytočné. O miestnych rozhoduje značka
    /// v snímke, o snímkach na serveri história behov v pláne.
    private func prune(_ id: UUID, _ backup: BackupSettings, base: String, completed: String?, delete: Bool) {
        let forget = { [weak self] (names: [String]) in
            guard !names.isEmpty else { return }
            self?.update(id) { $0.backup?.forget(names) }
        }
        if RsyncCommand.isRemote(base) {
            guard delete else { return }
            let outdated = backup.outdated { (backup.unfinished ?? []).contains($0) ? .unfinished : .good }
            // Z histórie vypadnú len tie, ktoré server naozaj zmazal; ostatné sa skúsia nabudúce.
            removeSnapshots(outdated, in: base, deleted: forget)
            return
        }
        Self.cleaner(for: base) {
            if let completed, BackupSettings.isSnapshotName(completed) {
                _ = unlink(BackupSettings.join(base, completed) + "/" + BackupSettings.unfinishedMarker)
            }
            var info = stat()
            // Nepripojený disk: o snímkach sa nič nevie.
            guard delete, stat(base, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR else { return }
            let state = { Self.state(of: $0, in: base) }
            let outdated = backup.outdated(state: state)
            Self.discard(outdated.filter(BackupSettings.isSnapshotName), in: base)
            let gone = backup.snapshots.filter { state($0) == .gone }
            DispatchQueue.main.async { forget(gone) }
        }
    }

    private static func state(of name: String, in base: String) -> BackupSettings.SnapshotState {
        guard BackupSettings.isSnapshotName(name) else { return .unknown }
        var info = stat()
        let path = BackupSettings.join(base, name)
        if lstat(path, &info) != 0 { return errno == ENOENT ? .gone : .unknown }
        guard (info.st_mode & S_IFMT) == S_IFDIR else { return .unknown }
        if lstat(path + "/" + BackupSettings.unfinishedMarker, &info) == 0 { return .unfinished }
        return errno == ENOENT ? .good : .unknown
    }

    /// Priečinok snímky, ktorý sa práve maže (alebo sa mazanie nedokončilo): pod týmto menom nevyzerá ako záloha.
    static let discardPrefix = "_mazanie_"
    /// Práca so snímkami beží na pozadí, pre každý cieľ po jednom (mŕtvy disk zdrží len svoj).
    private static var cleaners: [String: DispatchQueue] = [:]
    private static var cleaning: [String: Int] = [:]
    /// Ciele, v ktorých sa práve maže: disk pod nimi sa nesmie vysunúť.
    static var cleaningPaths: [String] { Array(cleaning.keys) }
    /// Pre testy: beží vo vlákne mazania pred ním.
    static var beforeCleaning: ((String) -> Void)?

    private static func cleaner(for base: String, _ work: @escaping () -> Void) {
        let queue = cleaners[base] ?? DispatchQueue(label: "rsc.snapshots", qos: .utility)
        cleaners[base] = queue
        cleaning[base, default: 0] += 1
        let before = beforeCleaning
        queue.async {
            before?(base)
            work()
            DispatchQueue.main.async {
                cleaning[base, default: 1] -= 1
                if cleaning[base] == 0 { cleaning[base] = nil }
            }
        }
    }

    /// Staré snímky (len tie, ktoré appka sama vytvorila) – na disku aj na serveri. Najprv sa premenujú, takže
    /// prerušené mazanie (ukončenie appky) nenechá neúplnú snímku, ktorá vyzerá ako celá.
    func removeSnapshots(_ names: [String], in base: String, deleted: (([String]) -> Void)? = nil) {
        let safe = names.filter { BackupSettings.isSnapshotName($0) }
        if RsyncCommand.isRemote(base) {
            guard !safe.isEmpty, let remote = RemoteLocation(base) else { return }
            func quoted(_ name: String) -> String { SSH.quote(SSHCopy.remotePath(BackupSettings.join(remote.path, name))) }
            let commands = safe.map { name -> String in
                let old = quoted(name), gone = quoted(Self.discardPrefix + name)
                return "rm -rf -- \(gone) && { [ ! -e \(old) ] && [ ! -L \(old) ] || mv -- \(old) \(gone); } && rm -rf -- \(gone) && echo rsc-gone:\(name)"
            }
            SSH.run(host: remote.host, command: SSH.sh(commands.joined(separator: "; "))) { _, output in
                let lines = Set(output.split(separator: "\n").map(String.init))
                deleted?(safe.filter { lines.contains("rsc-gone:" + $0) })
            }
            return
        }
        guard !base.isEmpty else { return }
        Self.cleaner(for: base) { Self.discard(safe, in: base) }
    }

    /// Len z vlákna mazania. Zmaže aj zvyšky po prerušenom mazaní z minula. Priečinok zálohy sa otvorí raz a všetko
    /// ide cez jeho popisovač.
    private static func discard(_ names: [String], in base: String) {
        let folder = open(base, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard folder >= 0 else { return }
        defer { close(folder) }
        for name in names {
            let gone = discardPrefix + name
            var info = stat()
            guard fstatat(folder, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { continue }
            // Zvyšok s rovnakým menom ide prv preč; keď sa premenovať nedá, snímka ostane celá.
            _ = SafeTree.remove(folder, gone)
            if renameatx_np(folder, name, folder, gone, UInt32(RENAME_EXCL)) != 0,
               errno != ENOTSUP || fstatat(folder, gone, &info, AT_SYMLINK_NOFOLLOW) == 0 || renameat(folder, name, folder, gone) != 0 {
                continue
            }
            _ = SafeTree.remove(folder, gone)
        }
        for name in SafeTree.names(in: folder) ?? []
        where name.hasPrefix(discardPrefix) && BackupSettings.isSnapshotName(String(name.dropFirst(discardPrefix.count))) {
            _ = SafeTree.remove(folder, name)
        }
    }

    /// Kým je niečo naplánované, macOS neuspí počítač pri nečinnosti (obrazovka zhasnúť môže; zatvorené veko ho uspí).
    private func updateActivity() {
        let needed = !pending.isEmpty || !running.isEmpty
        if needed && activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled],
                                                             reason: "Rsync Commander: naplánovaný prenos")
        } else if !needed, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
        // Časovač každých 15 s len vtedy, keď je čo spustiť; prázdny zoznam appku nebudí.
        if begun && !pending.isEmpty && timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }
        } else if pending.isEmpty, let current = timer {
            current.invalidate()
            timer = nil
        }
    }
}

/// Okno „Naplánovať prenos“: kedy (o chvíľu, jednorazovo, každý deň, vybrané dni, každých N hodín) s ukážkou
/// najbližšieho spustenia a upozornením, že appka musí bežať a počítač nezaspí.
final class ScheduleEditor: NSObject, NSTextFieldDelegate {
    private let name = NSTextField(string: "")
    private let mode = NSPopUpButton()
    private let kind = NSPopUpButton()
    private let minutes = NSTextField(string: "10")
    private let picker = NSDatePicker()
    private let hours = NSTextField(string: "6")
    private var dayBoxes: [Int: NSButton] = [:]
    private let preview = NSTextField(labelWithString: "")
    private let style = NSPopUpButton()
    private let styleNote = NSTextField(wrappingLabelWithString: "")
    /// Upravuje sa plán, ktorý už snímky má (pri presune ich nemožno zapnúť nanovo).
    private var savedSnapshots = false
    private let keep = NSTextField(string: "10")
    private let updateOnly = NSButton(checkboxWithTitle: L("Prepísať len staršie súbory (novšie v cieli nechať)"), target: nil, action: nil)
    private let skipExisting = NSButton(checkboxWithTitle: L("Neprepisovať súbory, ktoré v cieli už sú"), target: nil, action: nil)
    private let verify = NSButton(checkboxWithTitle: L("Po prenose overiť obsah kontrolnými súčtami"), target: nil, action: nil)

    private static let styles: [(title: String, style: BackupSettings.Style)] = [
        (L("Jedna aktuálna kópia – zmenené súbory sa prepíšu"), .update),
        (L("Kópia + staré verzie bokom (_verzie/dátum)"), .versions),
        (L("Každý beh do nového priečinka s dátumom (snímky)"), .snapshots),
    ]
    private var grid: NSGridView!
    /// Riadky, ktoré sa skrývajú podľa voľby (hľadajú sa podľa obsahu – poradie riadkov sa môže meniť).
    private var minuteRowView: NSView?
    private var pickerRowView: NSView?
    private var dayRowView: NSView?
    private var hourRowView: NSView?
    private var keepRowView: NSView?
    private weak var alert: NSAlert?
    /// Cieľ: priečinok z druhého panela alebo obľúbený priečinok či server; tlačidlo overí spojenie vopred.
    private let target = NSPopUpButton()
    private let testButton = NSButton()
    private let testStatus = NSTextField(labelWithString: "")
    private var targets: [String] = []
    private var suggestedName = ""
    private var sources: [String] = []

    /// Poradie položiek v ponuke „Kedy“: prvá je „o chvíľu“ (z nej je jednorazový prenos).
    private static let kinds: [(title: String, kind: TransferSchedule.Kind?)] = [
        (L("O chvíľu"), nil), (L("Jednorazovo v čase"), .once), (L("Každý deň"), .daily),
        (L("Vo vybrané dni"), .weekdays), (L("Opakovane každých N hodín"), .interval),
    ]

    var selftestSnapshots: (offered: Bool, selected: BackupSettings.Style, keepShown: Bool, note: String) {
        let index = Self.styles.firstIndex { $0.style == .snapshots } ?? 0
        return (style.item(at: index)?.isEnabled == true, Self.styles[max(0, style.indexOfSelectedItem)].style,
                keepRowView.flatMap { grid.cell(for: $0)?.row }.map { !$0.isHidden } ?? false, styleNote.stringValue)
    }

    /// Pre test rozloženia: zvolí položku „Kedy“ (0 = o chvíľu … 4 = každých N hodín) a štýl zálohy.
    func select(kind index: Int, style styleIndex: Int = 0) {
        kind.selectItem(at: index)
        style.selectItem(at: styleIndex)
        changed()
    }

    private var chosenTarget: String { targets[max(0, min(target.indexOfSelectedItem, targets.count - 1))] }

    private func showTest(_ text: String, _ color: NSColor) {
        testStatus.stringValue = text
        testStatus.textColor = color
        if let row = grid.cell(for: testStatus)?.row { row.isHidden = text.isEmpty }
        grid.setFrameSize(grid.fittingSize)
        alert?.layout()
    }

    @objc private func targetChosen() {
        showTest("", .secondaryLabelColor)
        // Názov sa prispôsobí cieľu, kým ho používateľ sám neprepísal.
        if name.stringValue == suggestedName, let source = sources.first {
            let base = sources.count == 1 ? Preferences.shortName(source) : Preferences.shortName((source as NSString).deletingLastPathComponent)
            suggestedName = base + " → " + Preferences.shortName(chosenTarget)
            name.stringValue = suggestedName
        }
    }

    /// Overí cieľ ešte pred naplánovaním: server odpovedá a priečinok existuje a dá sa doň zapisovať; disk je pripojený.
    @objc private func testTapped() {
        let path = chosenTarget
        if let remote = RemoteLocation(path) {
            testButton.isEnabled = false
            showTest(L("Pripájam sa k \(remote.host)…"), .secondaryLabelColor)
            let folder = SSHCopy.remotePath(remote.path)
            SSH.run(host: remote.host, command: "test -d \(SSH.quote(folder)) && test -w \(SSH.quote(folder)) && echo rsc-ok") { [weak self] status, output in
                guard let self else { return }
                self.testButton.isEnabled = true
                if status == 0 && output.contains("rsc-ok") {
                    self.showTest(L("✓ Spojenie funguje, do priečinka sa dá zapisovať."), .systemGreen)
                } else {
                    let detail = output.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n").last.map(String.init) ?? ""
                    self.showTest(status == 1 && detail.isEmpty
                        ? L("✗ Server odpovedá, ale priečinok neexistuje alebo sa doň nedá zapisovať.")
                        : "✗ " + (detail.isEmpty ? L("Pripojenie zlyhalo (kód \(status)).") : detail), .systemRed)
                    self.testStatus.toolTip = output
                }
            }
            return
        }
        testButton.isEnabled = false
        testStatus.stringValue = ""
        let answered = { [weak self] (text: String, color: NSColor) in
            guard let self else { return }
            self.testButton.isEnabled = true
            // Medzitým zvolený iný cieľ: odpoveď mu nepatrí.
            if self.chosenTarget == path { self.showTest(text, color) }
        }
        let started = FileWork.run("schedule-test:" + path, abandon: true, { () -> (String, NSColor) in
            var isDirectory: ObjCBool = false
            if let volume = ScheduledTransfers.missingVolume(JobOptions(sources: [], destination: path)) {
                return (L("✗ Disk \(volume) nie je pripojený."), .systemRed)
            } else if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue,
                      FileManager.default.isWritableFile(atPath: path) {
                return (L("✓ Priečinok existuje a dá sa doň zapisovať."), .systemGreen)
            }
            return (L("✗ Priečinok neexistuje alebo sa doň nedá zapisovať."), .systemRed)
        }, slow: { [weak self] in
            self?.showTest(L("Načítavam…"), .secondaryLabelColor)
        }, silent: {
            answered(L("Disk neodpovedá"), .systemRed)
        }, done: { answered($0.0, $0.1) })
        if !started { answered(L("Disk neodpovedá"), .systemRed) }
    }

    /// Vyplní formulár z odpovede AI (len známe hodnoty; nezmyselné sa preskočia). Vráti popis pre poznámku.
    func applyAI(_ object: [String: Any]) -> String? {
        // Čísla z odpovede AI: len rozumné celé čísla (obrovské 1e300 by pri prevode na Int zhodilo appku).
        func whole(_ value: Any?) -> Int? {
            if let number = value as? Int { return number.magnitude < 1_000_000 ? number : nil }   // abs(Int.min) by spadol
            guard let double = value as? Double, double.isFinite, abs(double) < 1_000_000 else { return nil }
            return Int(double)
        }
        let int: (String) -> Int? = { key in whole(object[key]) }
        let when = object["when"] as? String ?? ""
        let wanted: TransferSchedule.Kind? = ["once": .once, "daily": .daily, "weekdays": .weekdays, "interval": .interval][when]
        if when == "soon" || wanted != nil, let index = Self.kinds.firstIndex(where: { $0.kind == wanted }) {
            kind.selectItem(at: index)
        }
        if let value = int("minutes"), (1...1440).contains(value) { minutes.stringValue = String(value) }
        if let value = int("hours"), (1...168).contains(value) { hours.stringValue = String(value) }
        let calendar = Calendar.current
        let parts = (object["time"] as? String ?? "").split(separator: ":").compactMap { Int($0) }
        var date = picker.dateValue
        let day = (object["date"] as? String).flatMap { AIAPI.SearchCriteria.day($0, endOfDay: false) }
        if let day { date = day }
        if parts.count == 2, (0...23).contains(parts[0]), (0...59).contains(parts[1]),
           let set = calendar.date(bySettingHour: parts[0], minute: parts[1], second: 0, of: day ?? date) {
            date = set
        }
        picker.dateValue = date
        let iso = (object["weekdays"] as? [Any] ?? []).compactMap { whole($0) }.filter { (1...7).contains($0) }
        if wanted == .weekdays, !iso.isEmpty {
            // ISO 1 = pondelok … 7 = nedeľa → Calendar 2 … 7, 1
            let days = Set(iso.map { $0 == 7 ? 1 : $0 + 1 })
            for (day, box) in dayBoxes { box.state = days.contains(day) ? .on : .off }
        }
        if let raw = object["style"] as? String, let wantedStyle = BackupSettings.Style(rawValue: raw),
           let index = Self.styles.firstIndex(where: { $0.style == wantedStyle }) {
            style.selectItem(at: index)
        }
        if let value = int("keep"), (1...1000).contains(value) { keep.stringValue = String(value) }
        changed()
        return L("Vyplnené – skontrolujte čas a dni.")
    }

    /// `existing`: úprava času už naplánovaného prenosu (tlačidlo „Zmeniť čas“).
    /// Okno so všetkými ovládacími prvkami (bez zobrazenia) – present ho ukáže, test rozloženia ho vykreslí.
    func build(options: JobOptions, name suggested: String, existing: ScheduledTransfer? = nil) -> NSAlert {
        let alert = NSAlert()
        self.alert = alert
        alert.messageText = existing == nil ? L("Naplánovať prenos") : L("Zmeniť čas prenosu")
        alert.informativeText = SavedJobs.summary(options) + "\n\n"
            + L("Appka musí v tom čase bežať (stačí v menu lište). Kým je niečo naplánované, Mac neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.")
            + (options.mode == .mirror ? "\n\n" + L("Zrkadlenie zmaže v cieli súbory, ktoré v zdroji nie sú – v naplánovanom čase sa už nebude pýtať.") : "")

        name.stringValue = existing?.name ?? suggested
        suggestedName = suggested
        sources = options.sources
        name.widthAnchor.constraint(equalToConstant: 300).isActive = true
        targets = [options.destination] + Preferences.favorites.filter { $0 != options.destination }
        for (index, path) in targets.enumerated() {
            // Druhý panel celou cestou (skrátenou ~), obľúbené svojím názvom; celá cesta je v bubline.
            let home = NSHomeDirectory()
            let shown = path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
            target.addItem(withTitle: index == 0 ? L("Druhý panel: ") + shown : "★ " + Preferences.shortName(path))
            target.lastItem?.toolTip = path
        }
        target.target = self
        target.action = #selector(targetChosen)
        target.isEnabled = existing == nil
        target.widthAnchor.constraint(lessThanOrEqualToConstant: 340).isActive = true
        testButton.title = L("Vyskúšať spojenie")
        testButton.bezelStyle = .rounded
        testButton.target = self
        testButton.action = #selector(testTapped)
        testStatus.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        testStatus.textColor = .secondaryLabelColor
        testStatus.lineBreakMode = .byTruncatingTail
        testStatus.widthAnchor.constraint(lessThanOrEqualToConstant: 420).isActive = true
        mode.addItems(withTitles: JobMode.allCases.map { $0.title })
        mode.selectItem(at: JobMode.allCases.firstIndex(of: options.mode) ?? 0)
        mode.isEnabled = existing == nil
        mode.target = self
        mode.action = #selector(changed)
        savedSnapshots = existing?.backup?.style == .snapshots
        style.autoenablesItems = false
        kind.addItems(withTitles: Self.kinds.map { $0.title })
        kind.target = self
        kind.action = #selector(changed)
        minutes.delegate = self
        minutes.widthAnchor.constraint(equalToConstant: 60).isActive = true
        hours.delegate = self
        hours.widthAnchor.constraint(equalToConstant: 60).isActive = true
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.locale = Locale(identifier: Lang.current)
        picker.target = self
        picker.action = #selector(changed)
        let start = Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date()
        picker.dateValue = Calendar.current.date(bySetting: .minute, value: 0, of: start) ?? start

        var days: [NSView] = []
        for day in TransferSchedule.weekdayOrder {
            let box = NSButton(checkboxWithTitle: TransferSchedule.weekdayName(day), target: self, action: #selector(changed))
            box.state = (2...6).contains(day) ? .on : .off
            dayBoxes[day] = box
            days.append(box)
        }
        let dayRow = NSStackView(views: days)
        dayRow.spacing = 6
        let minuteRow = NSStackView(views: [minutes, NSTextField(labelWithString: L("minút"))])
        let hourRow = NSStackView(views: [hours, NSTextField(labelWithString: L("hodín"))])
        preview.textColor = .secondaryLabelColor
        preview.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)

        func label(_ text: String) -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.alignment = .right
            return field
        }
        style.addItems(withTitles: Self.styles.map { $0.title })
        style.target = self
        style.action = #selector(changed)
        styleNote.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        styleNote.textColor = .secondaryLabelColor
        styleNote.preferredMaxLayoutWidth = 420
        keep.delegate = self
        keep.widthAnchor.constraint(equalToConstant: 60).isActive = true
        let keepRow = NSStackView(views: [keep, NSTextField(labelWithString: L("posledných snímok (staršie sa zmažú)"))])
        verify.state = options.verifyAfter ? .on : .off
        updateOnly.state = options.updateOnly == true ? .on : .off
        skipExisting.state = options.ignoreExisting == true ? .on : .off
        for box in [updateOnly, skipExisting] {
            box.target = self
            box.action = #selector(exclusiveTapped(_:))
        }
        let checks = NSStackView(views: [updateOnly, skipExisting, verify])
        checks.orientation = .vertical
        checks.alignment = .leading
        checks.spacing = 4
        // Plán slovami: AI vyplní Kedy, čas, dni a spôsob zálohy (zdroj a cieľ ostávajú z prenosu).
        let aiRow = AIFillRow(placeholder: L("napr. každý pracovný deň o 22:00, nechať 5 verzií"),
                              system: "You turn descriptions of when to run a backup into a schedule for a file manager.",
                              schema: AIAPI.scheduleSchema, width: 300, prompt: AIAPI.schedulePrompt)
        aiRow.apply = { [weak self] object in self?.applyAI(object) }
        grid = NSGridView(views: [
            [label(L("Slovami:")), aiRow],
            [label(L("Názov:")), name],
            [label(L("Cieľ:")), NSStackView(views: [target, testButton])],
            [NSView(), testStatus],
            [label(L("Režim:")), mode],
            [label(L("Kedy:")), kind],
            [label(L("O:")), minuteRow],
            [label(L("Čas:")), picker],
            [label(L("Dni:")), dayRow],
            [label(L("Každých:")), hourRow],
            [NSView(), preview],
            [label(L("Ako ukladať:")), style],
            [NSView(), styleNote],
            [label(L("Ponechať:")), keepRow],
            [label(L("Súbory v cieli:")), checks],
        ])
        grid.row(at: 0).isHidden = aiRow.isHidden
        grid.cell(for: testStatus)?.row?.isHidden = true
        minuteRowView = minuteRow
        pickerRowView = picker
        dayRowView = dayRow
        hourRowView = hourRow
        keepRowView = keepRow
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        for row in 1..<grid.numberOfRows { grid.cell(atColumnIndex: 1, rowIndex: row).xPlacement = .leading }

        if let existing {
            let index = Self.kinds.firstIndex(where: { $0.kind == existing.schedule.kind }) ?? 1
            kind.selectItem(at: index)
            picker.dateValue = existing.schedule.date
            hours.stringValue = String(existing.schedule.hours)
            for (day, box) in dayBoxes { box.state = existing.schedule.weekdays.contains(day) ? .on : .off }
            if let backup = existing.backup {
                style.selectItem(at: Self.styles.firstIndex(where: { $0.style == backup.style }) ?? 0)
                keep.stringValue = String(backup.keep)
            }
        }
        changed()
        alert.accessoryView = grid
        alert.addButton(withTitle: existing == nil ? L("Naplánovať") : L("Uložiť"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = name
        return alert
    }

    func present(options: JobOptions, name suggested: String, existing: ScheduledTransfer? = nil,
                 on window: NSWindow?, completion: @escaping (ScheduledTransfer) -> Void) {
        let alert = build(options: options, name: suggested, existing: existing)
        let finish: (NSApplication.ModalResponse) -> Void = { [self] response in
            guard response == .alertFirstButtonReturn, let schedule = self.schedule() else { return }
            guard let first = schedule.next(after: Date()) else {
                let warning = NSAlert()
                warning.messageText = L("Tento čas už prešiel")
                warning.informativeText = L("Zvoľte čas v budúcnosti.")
                warning.runModal()
                return
            }
            var options = options
            if existing == nil { options.destination = self.chosenTarget }
            // Zo servera na iný server: neplatné rozloženie (zdroje z viacerých serverov…) sa odmietne hneď,
            // dvojica sa kontroluje pri každom spustení (zlyhanie ukáže okno Prenosy a upozornenie).
            if let message = PairFlow.refusal(options) {
                let warning = NSAlert()
                warning.messageText = L("Prenos medzi servermi sa nedá spustiť")
                warning.informativeText = message
                warning.runModal()
                return
            }
            options.mode = JobMode.allCases[max(0, self.mode.indexOfSelectedItem)]
            options.dryRun = false
            options.openTerminal = false
            options.verifyAfter = self.verify.state == .on
            options.updateOnly = self.updateOnly.state == .on ? true : nil
            options.ignoreExisting = self.skipExisting.state == .on ? true : nil
            var item = existing ?? ScheduledTransfer(name: "", options: options, schedule: schedule)
            if existing == nil { item.options.destination = options.destination }
            item.options.verifyAfter = options.verifyAfter
            item.options.updateOnly = options.updateOnly
            item.options.ignoreExisting = options.ignoreExisting
            var backup = item.backup ?? BackupSettings()
            backup.style = Self.styles[max(0, self.style.indexOfSelectedItem)].style
            backup.keep = max(1, Int(self.keep.stringValue.trimmingCharacters(in: .whitespaces)) ?? 10)
            item.backup = backup.style == .update && backup.snapshots.isEmpty ? nil : backup
            let title = self.name.stringValue.trimmingCharacters(in: .whitespaces)
            item.name = title.isEmpty ? options.shortTitle : title
            item.schedule = schedule
            item.nextRun = first
            item.attempt = 0
            completion(item)
        }
        if let window {
            alert.beginSheetModal(for: window, completionHandler: finish)
        } else {
            NSApp.activate(ignoringOtherApps: true)
            finish(alert.runModal())
        }
    }

    /// Plán podľa ovládacích prvkov (nil = neplatný vstup, napr. žiadny deň).
    private func schedule() -> TransferSchedule? {
        let selected = Self.kinds[max(0, kind.indexOfSelectedItem)].kind
        switch selected {
        case nil:
            // Obmedzené na týždeň / rok: obrovské číslo napísané do poľa by pri násobení pretieklo a zhodilo appku.
            let count = min(max(1, Int(minutes.stringValue.trimmingCharacters(in: .whitespaces)) ?? 10), 10080)
            return TransferSchedule(kind: .once, date: Date().addingTimeInterval(TimeInterval(count) * 60))
        case .once:
            return TransferSchedule(kind: .once, date: picker.dateValue)
        case .daily:
            return TransferSchedule(kind: .daily, date: picker.dateValue)
        case .weekdays:
            let days = dayBoxes.filter { $0.value.state == .on }.map { $0.key }
            return days.isEmpty ? nil : TransferSchedule(kind: .weekdays, date: picker.dateValue, weekdays: days)
        case .interval:
            let count = min(max(1, Int(hours.stringValue.trimmingCharacters(in: .whitespaces)) ?? 6), 8760)
            return TransferSchedule(kind: .interval, date: picker.dateValue, hours: count)
        }
    }

    @objc private func changed() {
        let selected = Self.kinds[max(0, kind.indexOfSelectedItem)].kind
        func show(_ view: NSView?, _ visible: Bool) {
            if let view, let row = grid.cell(for: view)?.row { row.isHidden = !visible }
        }
        show(minuteRowView, selected == nil)
        show(pickerRowView, selected != nil)
        show(dayRowView, selected == .weekdays)
        show(hourRowView, selected == .interval)
        // Pri presune sú v starších snímkach jediné kópie: nové sa zapnúť nedajú, uložené sa nemažú.
        let moving = JobMode.allCases[max(0, mode.indexOfSelectedItem)] == .move
        if let index = Self.styles.firstIndex(where: { $0.style == .snapshots }) {
            style.item(at: index)?.isEnabled = !moving || savedSnapshots
            if moving && !savedSnapshots && style.indexOfSelectedItem == index { style.selectItem(at: 0) }
        }
        let chosen = Self.styles[max(0, style.indexOfSelectedItem)].style
        show(keepRowView, chosen == .snapshots && !moving)
        switch chosen {
        case .update:
            styleNote.stringValue = L("Cieľ je vždy jedna aktuálna kópia. Zmenené súbory sa prepíšu, nedokončený súbor sa pri ďalšom behu dokončí.")
        case .versions:
            styleNote.stringValue = L("Pred prepísaním alebo zmazaním sa stará verzia súboru presunie do priečinka _verzie/dátum v cieli – nič sa nestratí. Staré verzie zaberajú miesto; zmazať ich môžete kedykoľvek.")
        case .snapshots:
            styleNote.stringValue = L("Každá záloha je v novom priečinku s dátumom a časom. Nezmenené súbory sa len prepoja s predošlou zálohou (nezaberajú miesto znova). Funguje na diskoch s pevnými odkazmi (APFS, ext4, NTFS) a na serveroch; na FAT/exFAT sa kopíruje všetko.")
        }
        if moving {
            styleNote.stringValue += "\n" + (chosen == .snapshots
                ? L("Staré snímky sa nemažú: pri presune sú v nich jediné kópie súborov.")
                : L("Snímky sa pri presune použiť nedajú: v starších by boli jediné kópie presunutých súborov."))
        }
        picker.datePickerElements = (selected == .daily || selected == .weekdays) ? [.hourMinute] : [.yearMonthDay, .hourMinute]
        if let schedule = schedule(), let first = schedule.next(after: Date()) {
            preview.stringValue = L("Prvé spustenie: \(TransferSchedule.describe(first))")
                + (schedule.kind == .once ? "" : " · " + schedule.summary)
        } else {
            preview.stringValue = selected == .weekdays ? L("Vyberte aspoň jeden deň.") : L("Tento čas už prešiel.")
        }
        grid.setFrameSize(grid.fittingSize)
        alert?.layout()
    }

    func controlTextDidChange(_ obj: Notification) { changed() }

    /// „Len staršie“ a „neprepisovať existujúce“ sa vylučujú.
    @objc private func exclusiveTapped(_ sender: NSButton) {
        if sender.state == .on { (sender === updateOnly ? skipExisting : updateOnly).state = .off }
    }
}
#endif
