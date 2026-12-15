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

    private let lock = NSLock()
    private var cancelRequested = false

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
    func cancel() {
        lock.lock()
        cancelRequested = true
        lock.unlock()
    }

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelRequested
    }

    private static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    var statusText: String {
        switch state {
        case .running:
            let name = (currentFile as NSString).lastPathComponent
            let base = "\(Self.size(done)) / \(Self.size(total))"
            return name.isEmpty ? base : "\(base) · \(name)"
        case .succeeded:
            return resultText ?? L("Prepísané a zmazané: \(removed)")
        case .cancelled:
            if let resultText { return resultText }
            return damaged != nil ? L("Zrušené – jeden súbor je prepísaný len čiastočne") : L("Zrušené")
        case .failed(let text):
            return damaged != nil ? text + " · " + L("jeden súbor je prepísaný len čiastočne") : text
        }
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
        all.removeAll { !$0.isActive }
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static var hasActive: Bool { all.contains { $0.isActive } }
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
