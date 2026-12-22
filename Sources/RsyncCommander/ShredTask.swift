// Úloha „Prepísať a zmazať“ zobrazená v okne Prenosy. Stav sa mení len na hlavnom vlákne (okrem zrušenia).
import Foundation

final class ShredTask {
    enum State { case running, succeeded, failed(String), cancelled }

    let id = UUID()
    let title: String
    let started = Date()
    var state: State = .running {
        didSet { if isActive { KeepAwake.acquire(for: self) } else { KeepAwake.release(for: self) } }
    }
    var done: Int64 = 0
    var total: Int64 = 0
    var currentFile = ""
    var errors: [String] = []
    var damaged: String?
    /// Počet úspešne prepísaných a zmazaných položiek (pre text o výsledku).
    var removed = 0
    /// Vlastný text o výsledku a priebehu (vymazanie celého kľúča); nil = text pre „Prepísať a zmazať“.
    var resultText: String?
    /// Stavový text namiesto veľkostí, kým `total` je 0 (neurčitý priebeh, napr. „Prepisujem celé zariadenie…“); prázdny = nič.
    var note = ""
    /// Úloha čaká na uvoľnenie zariadenia po zrušení: druhé stlačenie Zastaviť ukončí čakanie (len z hlavného vlákna).
    var waitingForDevice = false
    /// Vymazanie celého zariadenia (vlastný text pri ukončení appky, rušení a v Prenosoch).
    var isDeviceWipe = false
    /// Úloha „Zvukové stopy a titulky“ (MKV): priebeh v percentách (`done` z `total` = 100), text v `note`, výsledok v `resultText`.
    var isMedia = false
    /// Rýchla akcia nad súbormi (PDF, obrázky, rozpoznanie textu…): ako `isMedia`, ale s vlastným textom pri ukončení appky.
    var isQuick = false
    /// Prenos do cloudu alebo z cloudu (rclone): je aj `isMedia` a `isQuick`, ale pri ukončení appky má vlastnú otázku.
    var isCloud = false
    /// Miestne cesty, na ktorých úloha pracuje (zdroje, priečinok): sieťový disk pod nimi sa nesmie vysunúť ani odpojiť.
    var paths: [String] = []
    /// Tlačidlo v riadku po skončení úlohy (napr. „Uložiť doterajší preklad…“ po zastavenom preklade); len hlavné vlákno.
    var extraAction: (title: String, run: () -> Void)?
    /// Tlačidlo `extraAction` je v riadku aj počas behu úlohy (napr. „Zobraziť prepis“); len hlavné vlákno.
    var extraWhileActive = false
    /// Tlačidlo, ktoré ukáže okno úlohy (preklad); je v riadku stále, popri `extraAction`. Len hlavné vlákno.
    var openAction: (title: String, run: () -> Void)?
    /// Zavolá sa pri zrušení (z ľubovoľného vlákna): zabije nástroj, ktorý úloha spustila.
    var onCancel: (() -> Void)?
    /// Po zrušenom alebo zlyhanom prepisovaní: `writing` = démon macOS ešte dopisuje a disk je zamknutý (riadok to
    /// ukazuje a tlačidlo Prenosy svieti), `released` = zápisy ustali a disk je odomknutý.
    enum Settling { case none, writing, released }
    var settling: Settling = .none
    static var settlingText: String { L("Zariadenie je zamknuté: macOS naň ešte dopisuje zrušené prepisovanie (môže to trvať niekoľko minút). Tento riadok oznámi, keď bude voľné.") }
    static var releasedText: String { L("macOS dopísal, zariadenie je odomknuté. Ostalo nenaformátované – naformátujte ho: Nástroje → Vymazať USB kľúč, kartu alebo externý disk… → Len naformátovať (rýchle).") }

    private let lock = NSLock()
    private var cancelRequested = false
    private var escalation = CancelEscalation()

    init(title: String, total: Int64) {
        self.title = title
        self.total = total
        KeepAwake.acquire(for: self)
    }

    deinit { KeepAwake.release(for: self) }

    var isActive: Bool {
        if case .running = state { return true }
        return false
    }

    /// Dá sa volať z ľubovoľného vlákna.
    /// `escalating: false` (dialóg o ukončení appky) nikdy nepočíta ako druhá žiadosť „prestať čakať“.
    func cancel(escalating: Bool = true) {
        lock.lock()
        cancelRequested = true
        escalation.request(at: Date(), escalating: escalating)
        let hook = onCancel
        lock.unlock()
        hook?()
    }

    /// Výslovné tlačidlo „Prestať čakať“: platí hneď (bez 2 s odstupu, ten chráni len pred dvojklikom na krížik),
    /// ale tiež až po oznámení čakania.
    func stopWaitingNow() {
        lock.lock()
        escalation.force()
        lock.unlock()
    }

    /// Jadro oznámilo čakanie po zrušení: až odteraz môže druhé stlačenie Zastaviť znamenať „prestať čakať“.
    func armStopWait() {
        lock.lock()
        escalation.arm()
        lock.unlock()
    }

    /// Druhá, výslovná žiadosť „prestať čakať“ (aspoň 2 s po prvom zrušení; dvojklik sa nepočíta).
    var isStopWaitRequested: Bool {
        lock.lock()
        defer { lock.unlock() }
        return escalation.stopWaiting
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelRequested
    }

    private static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    var statusText: String {
        if !isActive {
            switch settling {
            case .writing: return Self.settlingText
            case .released: return Self.releasedText
            case .none: break
            }
        }
        switch state {
        case .running:
            if isMedia { return note }
            if total == 0, !note.isEmpty { return note }
            let name = (currentFile as NSString).lastPathComponent
            let base = "\(Self.size(done)) / \(Self.size(total))"
            return name.isEmpty ? base : "\(base) · \(name)"
        case .succeeded:
            return resultText ?? L("Prepísané a zmazané: \(removed)")
        case .cancelled:
            if let resultText { return resultText }
            if isQuick { return L("Zrušené – rozpracovaný výsledok sa nezverejnil") }
            if isMedia { return L("Zrušené – nedokončený súbor sa zmazal") }
            return damaged != nil ? L("Zrušené – jeden súbor je prepísaný len čiastočne") : L("Zrušené")
        case .failed(let text):
            return damaged != nil ? text + " · " + L("jeden súbor je prepísaný len čiastočne") : text
        }
    }
}

/// Prvé zrušenie je idempotentné; druhá žiadosť po `minGap` sekundách znamená „prestať čakať“ – ale až keď bolo oznámené
/// čakanie po zrušení (`arm`); skôr by ukončila prepisovanie bez formátovania. Čas sa dá dodať (test).
struct CancelEscalation {
    private(set) var first: Date?
    private(set) var stopWaiting = false
    private(set) var armed = false

    mutating func arm() { armed = true }

    mutating func force() { if armed, first != nil { stopWaiting = true } }

    mutating func request(at now: Date, minGap: TimeInterval = 2, escalating: Bool = true) {
        guard let first else { self.first = now; return }
        if escalating, armed, now.timeIntervalSince(first) >= minGap { stopWaiting = true }
    }
}

/// Zrušenie rýchlej akcie (v slučke medzi položkami).
struct QuickCancelled: Error, LocalizedError {
    var errorDescription: String? { L("Zrušené") }
}

/// Jedna rýchla akcia (PDF, obrázky, rozpoznanie textu…): nástroje, ktoré spustila, a jej zrušenie. Každá akcia má svoj
/// token, takže zastavenie jednej (aj v druhom paneli naraz) nezabije nástroje inej.
final class QuickToken {
    private let lock = NSLock()
    private var processes: [Process] = []
    private var cancelledFlag = false

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelledFlag }

    /// Po `run()`: false = akcia bola medzitým zrušená a proces je už ukončený (volajúci skončí chybou).
    @discardableResult
    func register(_ p: Process) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if cancelledFlag { if p.isRunning { p.terminate() }; return false }
        processes.append(p)
        return true
    }

    func unregister(_ p: Process) {
        lock.lock(); processes.removeAll { $0 === p }; lock.unlock()
    }

    /// Zabije nástroje tejto akcie; čo po SIGTERM do sekundy neskončí, dostane SIGKILL.
    func cancel() {
        lock.lock()
        cancelledFlag = true
        let running = processes
        lock.unlock()
        for p in running where p.isRunning { p.terminate() }
        #if !os(Windows)
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            for p in running where p.isRunning { kill(p.processIdentifier, SIGKILL) }
        }
        #endif
    }
}

/// Token akcie patrí vláknu, na ktorom akcia beží (všetky nástroje akcie sa spúšťajú z neho). Nástroj spustený mimo akcie
/// (napr. zisťovanie verzie z ponuky) sa nesleduje a zrušenie akcie sa ho netýka.
enum QuickWork {
    private static let key = "rscQuickToken"

    static var current: QuickToken? { Thread.current.threadDictionary[key] as? QuickToken }

    /// Spustí `body` ako akciu s týmto tokenom (na aktuálnom vlákne).
    static func with<T>(_ token: QuickToken, _ body: () throws -> T) rethrows -> T {
        let previous = Thread.current.threadDictionary[key]
        Thread.current.threadDictionary[key] = token
        defer { Thread.current.threadDictionary[key] = previous }
        return try body()
    }

    /// Po `run()` nástroja. Mimo akcie vždy true.
    @discardableResult
    static func register(_ p: Process) -> Bool { current?.register(p) ?? true }
    static func unregister(_ p: Process) { current?.unregister(p) }

    /// Medzi položkami: zrušená akcia sa zastaví (výsledky hotových položiek ostanú).
    static func checkCancelled() throws { if current?.isCancelled == true { throw QuickCancelled() } }
}

/// Rýchla akcia ako úloha v Prenosoch: vlastný token, riadok v okne Prenosy (ukončenie appky a vysunutie ju vidia),
/// práca na pozadí a výsledok na hlavnom vlákne. Používa ju panel aj vykonanie návrhu AI.
enum QuickRunner {
    /// `completion` príde na hlavnom vlákne po zapísaní stavu úlohy; `cancelled` = úlohu zrušil používateľ.
    @discardableResult
    static func start(title: String, folder: String, work: @escaping () throws -> [String],
                      completion: @escaping (_ result: Result<[String], Error>, _ cancelled: Bool) -> Void) -> ShredTask {
        let task = ShredTask(title: title, total: 0)
        task.isMedia = true
        task.isQuick = true
        task.paths = [folder]
        task.note = L("Pracujem…")
        let token = QuickToken()
        task.onCancel = { token.cancel() }
        ShredTasks.add(task)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try QuickWork.with(token) { try work() } }
            DispatchQueue.main.async {
                let wasCancelled = task.isCancelled || token.isCancelled
                // Zrušenie, ktoré prišlo až po dokončení, už nič nezastavilo: výsledok existuje a riadok to povie.
                if wasCancelled, case .failure = result {
                    task.state = .cancelled
                } else if case .failure(let error) = result {
                    task.state = .failed(error.localizedDescription)
                    task.errors = [error.localizedDescription]
                } else {
                    task.resultText = L("Hotovo")
                    task.state = .succeeded
                }
                NotificationCenter.default.post(name: ShredTasks.changed, object: task)
                completion(result, wasCancelled)
            }
        }
        return task
    }
}

/// Zoznam úloh; každá zmena pošle `changed` (na hlavnom vlákne).
enum ShredTasks {
    static private(set) var all: [ShredTask] = []
    static let changed = Notification.Name("ShredTasksChanged")

    static func add(_ task: ShredTask) {
        all.append(task)
        NotificationCenter.default.post(name: changed, object: task)
    }

    static func remove(_ task: ShredTask) {
        all.removeAll { $0 === task }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static func removeFinished() {
        all.removeAll { !$0.isActive && $0.settling != .writing }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    /// Cesty, ktoré práve používajú úlohy bežiace mimo prenosov (MKV, rýchle akcie, prepisovanie).
    static var activePaths: [String] { all.filter { $0.isActive }.flatMap { $0.paths } }
    static var hasActive: Bool { all.contains { $0.isActive } }
    /// Prepisovanie súborov (nie vymazanie zariadenia ani MKV): len to bráni ďalšiemu „Prepísať a zmazať“.
    static var hasActiveShred: Bool { all.contains { $0.isActive && !$0.isMedia } }
    /// Zariadenie po zrušenom prepisovaní ešte dopisuje macOS (zamknuté) – aj to je „niečo sa deje“.
    static var hasSettling: Bool { all.contains { !$0.isActive && $0.settling == .writing } }
}

/// Kým beží prenos, vymazanie kľúča alebo „Prepísať a zmazať“ (aj naplánovaný prenos), macOS neuspí počítač pri
/// nečinnosti. Obrazovka zhasnúť môže; zatvorené veko ho uspí aj tak. Počíta držiteľov, takže viac úloh naraz je v poriadku.
enum KeepAwake {
    private static var holders = Set<ObjectIdentifier>()
    private static var activity: NSObjectProtocol?
    private static let lock = NSLock()

    static func acquire(for owner: AnyObject) {
        lock.lock()
        defer { lock.unlock() }
        holders.insert(ObjectIdentifier(owner))
        #if os(macOS)
        if activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled],
                                                             reason: "Rsync Commander: transfer/erase in progress")
        }
        #endif   // na Linuxe a Windowse drží počítač hore okno Qt alebo rscc, nie jadro
    }

    static func release(for owner: AnyObject) {
        lock.lock()
        defer { lock.unlock() }
        guard holders.remove(ObjectIdentifier(owner)) != nil, holders.isEmpty, let current = activity else { return }
        #if os(macOS)
        ProcessInfo.processInfo.endActivity(current)
        #endif
        _ = current
        activity = nil
    }
}
