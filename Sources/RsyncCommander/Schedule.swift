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
            let step = TimeInterval(max(1, hours) * 3600)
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

    static let versionsFolder = "_verzie"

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
    private var activity: NSObjectProtocol?
    /// Bežiaca úloha → naplánovaný prenos, ktorý ju spustil.
    private var running: [UUID: UUID] = [:]
    /// Už oznámené „o 2 minúty sa spustí“.
    private var announced: Set<String> = []

    var items: [ScheduledTransfer] { ScheduledTransfers.all }
    var pending: [ScheduledTransfer] { items.filter { $0.nextRun != nil }.sorted { $0.nextRun! < $1.nextRun! } }
    var next: ScheduledTransfer? { pending.first }

    func isRunning(_ id: UUID) -> Bool { running.values.contains(id) }

    /// Pri štarte appky: zmeškané prenosy (appka vtedy nebežala) sa opýta, potom pravidelná kontrola.
    func begin() {
        let now = Date()
        for item in items {
            guard let when = item.nextRun, when < now.addingTimeInterval(-60) else { continue }
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = L("Zmeškaný prenos „\(item.name)“")
            alert.informativeText = L("Mal sa spustiť \(TransferSchedule.describe(when)), keď appka nebežala.")
                + "\n\n" + SavedJobs.summary(item.options)
            alert.addButton(withTitle: L("Spustiť teraz"))
            alert.addButton(withTitle: L("Preskočiť"))
            if alert.runModal() == .alertFirstButtonReturn {
                run(item.id)
            } else {
                update(item.id) { $0.nextRun = $0.schedule.next(after: Date()) }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }
        updateActivity()
    }

    private func tick() {
        let now = Date()
        for item in items {
            guard let when = item.nextRun, !isRunning(item.id) else { continue }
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
        var list = items
        list.append(item)
        ScheduledTransfers.all = list
        updateActivity()
        changed?()
    }

    func replace(_ item: ScheduledTransfer) {
        var list = items
        if let index = list.firstIndex(where: { $0.id == item.id }) { list[index] = item } else { list.append(item) }
        ScheduledTransfers.all = list
        updateActivity()
        changed?()
    }

    func remove(_ id: UUID) {
        ScheduledTransfers.all = items.filter { $0.id != id }
        updateActivity()
        changed?()
    }

    private func update(_ id: UUID, _ change: (inout ScheduledTransfer) -> Void) {
        var list = items
        guard let index = list.firstIndex(where: { $0.id == id }) else { return }
        change(&list[index])
        ScheduledTransfers.all = list
        updateActivity()
        changed?()
    }

    /// Spustí naplánovaný prenos hneď (aj ručne z okna prenosov). Bez otázok – používateľ pri počítači byť nemusí.
    func run(_ id: UUID) {
        guard let item = items.first(where: { $0.id == id }), !isRunning(id) else { return }
        if let missing = item.options.sources.first(where: { !RsyncCommand.isRemote($0) && !FileManager.default.fileExists(atPath: $0)
                                                              && ScheduledTransfers.missingVolume(item.options) == nil }) {
            finish(id, succeeded: false, text: L("Zdroj sa nenašiel: \(missing)"), retry: false)
            return
        }
        if let volume = ScheduledTransfers.missingVolume(item.options) {
            finish(id, succeeded: false, text: L("Disk \(volume) nie je pripojený."), retry: true)
            return
        }
        let (options, snapshot) = item.optionsForRun()
        guard let job = start?(options) else {
            finish(id, succeeded: false, text: L("Prenos sa nepodarilo spustiť."), retry: false)
            return
        }
        running[job.id] = id
        update(id) {
            $0.lastRun = Date()
            $0.runningSnapshot = snapshot
        }
    }

    /// Volá AppDelegate po skončení každej úlohy. Vráti true, ak úlohu spustil plánovač a sám ju vybavil
    /// (vtedy appka neukazuje okno s chybou – používateľ pri počítači byť nemusí, dostane oznámenie).
    @discardableResult
    func jobFinished(_ job: RsyncJob) -> Bool {
        guard let id = running.removeValue(forKey: job.id) else { return false }
        switch job.state {
        case .succeeded:
            finish(id, succeeded: true, text: job.statusText, retry: false)
        case .failed(let message):
            finish(id, succeeded: false, text: message, retry: ScheduledTransfers.isConnectionFailure(job.failedStatus))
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
            }
            notify?(L("Prenos „\(item.name)“ zlyhal – skúsim to znova o 5 minút"),
                    L("Pokus \(attempt + 1) zo \(ScheduledTransfers.maxRetries + 1): \(text)"))
            return
        }
        var outdated: [String] = []
        update(id) {
            $0.attempt = 0
            $0.lastResult = text
            $0.lastSucceeded = succeeded
            $0.nextRun = $0.schedule.next(after: Date())
            // Snímky: aj nedokončená sa eviduje (upratovanie ju neskôr zmaže), prepája sa len z úspešnej.
            if let snapshot = $0.runningSnapshot, var backup = $0.backup {
                if !backup.snapshots.contains(snapshot) { backup.snapshots.append(snapshot) }
                if succeeded { backup.lastGood = snapshot }
                while backup.snapshots.count > max(1, backup.keep), let oldest = backup.snapshots.first,
                      oldest != backup.lastGood {
                    outdated.append(oldest)
                    backup.snapshots.removeFirst()
                }
                $0.backup = backup
            }
            $0.runningSnapshot = nil
        }
        removeSnapshots(outdated, in: item.options.destination)
        if succeeded {
            notify?(L("Naplánovaný prenos „\(item.name)“ je hotový"), text)
        } else {
            notify?(L("Naplánovaný prenos „\(item.name)“ zlyhal"), text)
        }
    }

    /// Staré snímky (len tie, ktoré appka sama vytvorila) – na disku aj na serveri.
    private func removeSnapshots(_ names: [String], in base: String) {
        let safe = names.filter { BackupSettings.isSnapshotName($0) }
        guard !safe.isEmpty else { return }
        if let remote = RemoteLocation(base) {
            let paths = safe.map { "'" + BackupSettings.join(remote.path, $0).replacingOccurrences(of: "'", with: "'\\''") + "'" }
            SSH.run(host: remote.host, command: "rm -rf -- " + paths.joined(separator: " ")) { _, _ in }
        } else {
            for name in safe {
                try? FileManager.default.removeItem(atPath: BackupSettings.join(base, name))
            }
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
    private weak var alert: NSAlert?

    /// Poradie položiek v ponuke „Kedy“: prvá je „o chvíľu“ (z nej je jednorazový prenos).
    private static let kinds: [(title: String, kind: TransferSchedule.Kind?)] = [
        (L("O chvíľu"), nil), (L("Jednorazovo v čase"), .once), (L("Každý deň"), .daily),
        (L("Vo vybrané dni"), .weekdays), (L("Opakovane každých N hodín"), .interval),
    ]

    /// Vyplní formulár z odpovede AI (len známe hodnoty; nezmyselné sa preskočia). Vráti popis pre poznámku.
    func applyAI(_ object: [String: Any]) -> String? {
        let int: (String) -> Int? = { key in (object[key] as? Int) ?? (object[key] as? Double).map { Int($0) } }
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
        let iso = (object["weekdays"] as? [Any] ?? []).compactMap { ($0 as? Int) ?? ($0 as? Double).map { Int($0) } }.filter { (1...7).contains($0) }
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
    func present(options: JobOptions, name suggested: String, existing: ScheduledTransfer? = nil,
                 on window: NSWindow?, completion: @escaping (ScheduledTransfer) -> Void) {
        let alert = NSAlert()
        self.alert = alert
        alert.messageText = existing == nil ? L("Naplánovať prenos") : L("Zmeniť čas prenosu")
        alert.informativeText = SavedJobs.summary(options) + "\n\n"
            + L("Appka musí v tom čase bežať (stačí v menu lište). Kým je niečo naplánované, Mac neprejde do spánku sám od seba – obrazovka zhasnúť môže, zatvorenie veka ho však uspí. Keď spojenie so serverom zlyhá alebo disk nie je pripojený, appka to skúsi znova 3-krát po 5 minútach.")
            + (options.mode == .mirror ? "\n\n" + L("Zrkadlenie zmaže v cieli súbory, ktoré v zdroji nie sú – v naplánovanom čase sa už nebude pýtať.") : "")

        name.stringValue = existing?.name ?? suggested
        name.widthAnchor.constraint(equalToConstant: 300).isActive = true
        mode.addItems(withTitles: JobMode.allCases.map { $0.title })
        mode.selectItem(at: JobMode.allCases.firstIndex(of: options.mode) ?? 0)
        mode.isEnabled = existing == nil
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
            options.mode = JobMode.allCases[max(0, self.mode.indexOfSelectedItem)]
            options.dryRun = false
            options.openTerminal = false
            options.verifyAfter = self.verify.state == .on
            options.updateOnly = self.updateOnly.state == .on ? true : nil
            options.ignoreExisting = self.skipExisting.state == .on ? true : nil
            var item = existing ?? ScheduledTransfer(name: "", options: options, schedule: schedule)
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
            let count = max(1, Int(minutes.stringValue.trimmingCharacters(in: .whitespaces)) ?? 10)
            return TransferSchedule(kind: .once, date: Date().addingTimeInterval(TimeInterval(count * 60)))
        case .once:
            return TransferSchedule(kind: .once, date: picker.dateValue)
        case .daily:
            return TransferSchedule(kind: .daily, date: picker.dateValue)
        case .weekdays:
            let days = dayBoxes.filter { $0.value.state == .on }.map { $0.key }
            return days.isEmpty ? nil : TransferSchedule(kind: .weekdays, date: picker.dateValue, weekdays: days)
        case .interval:
            let count = max(1, Int(hours.stringValue.trimmingCharacters(in: .whitespaces)) ?? 6)
            return TransferSchedule(kind: .interval, date: picker.dateValue, hours: count)
        }
    }

    @objc private func changed() {
        let selected = Self.kinds[max(0, kind.indexOfSelectedItem)].kind
        // Riadky: 3 = o X minút, 4 = čas, 5 = dni, 6 = každých N hodín.
        grid.row(at: 3).isHidden = selected != nil
        grid.row(at: 4).isHidden = selected == nil
        grid.row(at: 5).isHidden = selected != .weekdays
        grid.row(at: 6).isHidden = selected != .interval
        // 10 = počet snímok (len pri snímkach)
        let chosen = Self.styles[max(0, style.indexOfSelectedItem)].style
        grid.row(at: 10).isHidden = chosen != .snapshots
        switch chosen {
        case .update:
            styleNote.stringValue = L("Cieľ je vždy jedna aktuálna kópia. Zmenené súbory sa prepíšu, nedokončený súbor sa pri ďalšom behu dokončí.")
        case .versions:
            styleNote.stringValue = L("Pred prepísaním alebo zmazaním sa stará verzia súboru presunie do priečinka _verzie/dátum v cieli – nič sa nestratí. Staré verzie zaberajú miesto; zmazať ich môžete kedykoľvek.")
        case .snapshots:
            styleNote.stringValue = L("Každá záloha je v novom priečinku s dátumom a časom. Nezmenené súbory sa len prepoja s predošlou zálohou (nezaberajú miesto znova). Funguje na diskoch s pevnými odkazmi (APFS, ext4, NTFS) a na serveroch; na FAT/exFAT sa kopíruje všetko.")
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
