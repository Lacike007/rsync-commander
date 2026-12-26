// Mazanie miestnych položiek (Kôš, natrvalo) na pozadí: okno priebehu, Zastaviť, Skryť. To isté ako trieda Deletions
// v linux/rsync_commander.py. Len macOS: tento súbor potrebuje AppKit.
#if canImport(AppKit)
import AppKit

/// Zariadenie, číslo položky a druh bez sledovania odkazov: tesne pred zmazaním natrvalo musí sedieť.
struct DeleteIdentity: Equatable {
    let device: dev_t
    let inode: ino_t
    let type: mode_t
    /// Nadradený priečinok: ten istý názov cesty musí viesť do toho istého priečinka.
    let parentDevice: dev_t
    let parentInode: ino_t
    let empty: Bool

    /// `parents`: pamäť priečinkov pri veľa položkách.
    static func of(_ path: String, parents: inout [String: (dev_t, ino_t)]) -> DeleteIdentity? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        let folder = (path as NSString).deletingLastPathComponent
        var parent = parents[folder]
        if parent == nil {
            var found = stat()
            guard stat(folder, &found) == 0 else { return nil }
            parent = (found.st_dev, found.st_ino)
            parents[folder] = parent
        }
        return DeleteIdentity(device: st.st_dev, inode: st.st_ino, type: st.st_mode & S_IFMT,
                              parentDevice: parent!.0, parentInode: parent!.1,
                              // Prázdny súbor tam, kde jeho číslo nie je stále; inde platí číslo aj pri prázdnom.
                              empty: st.st_mode & S_IFMT == S_IFREG && st.st_size == 0 && Shred.unstableInodes(folder))
    }

    static func of(_ path: String) -> DeleteIdentity? {
        var parents: [String: (dev_t, ino_t)] = [:]
        return of(path, parents: &parents)
    }

    static func map(_ paths: [String]) -> [String: DeleteIdentity] {
        var parents: [String: (dev_t, ino_t)] = [:]
        var found: [String: DeleteIdentity] = [:]
        for path in paths { found[path] = of(path, parents: &parents) }
        return found
    }

    /// Je to stále to, čo sa schválilo? Prázdne súbory nemajú na FAT/exFAT (a niektorých diskoch cez FUSE) stále číslo
    /// (inode), preto pri nich iné číslo v tom istom priečinku nevadí.
    func matches(_ now: DeleteIdentity) -> Bool {
        self == now || (empty && now.empty && device == now.device && parentDevice == now.parentDevice && parentInode == now.parentInode)
    }
}

/// Zisťovanie identít na pozadí už pri zobrazení otázky (pomalý disk tak nezdrží okno): zmazanie natrvalo ich porovná,
/// že je to stále to, čo používateľ videl a schválil. Mazanie počká, kým sú zistené.
final class IdentitySnapshot {
    private let group = DispatchGroup()
    private var found: [String: DeleteIdentity] = [:]

    init(_ paths: [String]) {
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            self.found = DeleteIdentity.map(paths)
            self.group.leave()
        }
    }

    /// Len z vlákna mazania (čaká).
    func value() -> [String: DeleteIdentity] {
        group.wait()
        return found
    }
}

/// Jedno mazanie na pozadí. Zoznam ciest sa po potvrdení nemení. Vlákno nesiaha na okná: mení len stav pod zámkom
/// a okno si ho číta časovačom (najviac 10-krát za sekundu, aj pri 50 000 položkách).
final class DeleteJob {
    enum Kind { case trash, permanent }

    struct State {
        var processed = 0
        var current = ""
        var succeeded: [String] = []
        /// Len položky, ktoré sa naozaj skúšali.
        var failed: [(path: String, error: String)] = []
        var stopped = false
        /// Priečinok, v ktorom Zastaviť nechalo mazanie rozrobené.
        var partial: String?
        var finished = false
    }

    /// Jedna položka do Koša (test si sem dosadí náhradu, aby sa na skutočný Kôš nesiahlo).
    static var trashItem: (String) throws -> Void = {
        try FileManager.default.trashItem(at: URL(fileURLWithPath: $0), resultingItemURL: nil)
    }

    let id = UUID()
    let kind: Kind
    let paths: [String]
    private(set) var identities: [String: DeleteIdentity]?
    private let snapshot: IdentitySnapshot?
    /// Presun do Koša: identity treba len vtedy, keď sa po neúspechu môže ponúknuť zmazanie natrvalo.
    private let needsIdentities: Bool
    /// Kontrola celého výberu vo vlákne pred prvou položkou (duplicity); false = nič sa nespraví.
    private let preflight: (() -> Bool)?
    /// Smie sa položka ešte presunúť? Volá sa vo vlákne tesne pred ňou (duplicity).
    private let guardItem: ((String) -> Bool)?
    private let lock = NSLock()
    private var shared = State()
    private var cancelRequested = false

    init(kind: Kind, paths: [String], identities: [String: DeleteIdentity]? = nil, snapshot: IdentitySnapshot? = nil,
         needsIdentities: Bool = true, preflight: (() -> Bool)? = nil, guardItem: ((String) -> Bool)? = nil) {
        self.snapshot = snapshot
        self.needsIdentities = needsIdentities
        self.preflight = preflight
        self.guardItem = guardItem
        self.kind = kind
        self.paths = paths
        self.identities = identities
    }

    var state: State { lock.lock(); defer { lock.unlock() }; return shared }
    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return cancelRequested }
    var isActive: Bool { !state.finished }

    /// Ďalšia položka sa už nezačne.
    func cancel() {
        lock.lock()
        cancelRequested = true
        lock.unlock()
    }

    private func update(_ change: (inout State) -> Void) {
        lock.lock()
        change(&shared)
        lock.unlock()
    }

    func start() {
        KeepAwake.acquire(for: self)
        let trash = Self.trashItem
        DispatchQueue.global(qos: .userInitiated).async {
            if self.identities == nil, self.needsIdentities || self.kind == .permanent {
                self.identities = self.snapshot?.value() ?? DeleteIdentity.map(self.paths)
            }
            if self.preflight?() ?? true {
                switch self.kind {
                case .trash: self.runTrash(trash)
                case .permanent: self.runPermanent()
                }
            }
            KeepAwake.release(for: self)
            self.update { $0.finished = true }
        }
    }

    private func runTrash(_ trash: (String) throws -> Void) {
        for path in paths {
            if isCancelled { update { $0.stopped = true }; return }
            update { $0.current = path }
            autoreleasepool {
                if let guardItem, !guardItem(path) {
                    update { $0.failed.append((path, L("medzitým sa zmenil, nezmazaný"))); $0.processed += 1 }
                    return
                }
                do {
                    try trash(path)
                    update { $0.succeeded.append(path); $0.processed += 1 }
                } catch {
                    update { $0.failed.append((path, error.localizedDescription)); $0.processed += 1 }
                }
            }
        }
    }

    /// Rovnaké pravidlá ako „Prepísať a zmazať“ bez prepisovania (Shred): odkaz sa zmaže sám, do iného disku sa
    /// nevstupuje, každá položka sa tesne pred zmazaním overí.
    private func runPermanent() {
        var companions = Set<String>()
        for path in paths {
            if isCancelled { update { $0.stopped = true }; return }
            update { $0.current = path }
            let now = DeleteIdentity.of(path)
            if now == nil, companions.contains(path) {
                update { $0.succeeded.append(path); $0.processed += 1 }   // „._meno“ zmizlo spolu so svojím súborom
            } else if now == nil || identities?[path]?.matches(now!) != true {
                update { $0.failed.append((path, L("medzitým sa zmenil, nezmazaný"))); $0.processed += 1 }
            } else if let approved = identities?[path], let now {
                let full = (path as NSString).standardizingPath
                let folder = (now.parentDevice, now.parentInode)
                // Odkaz: len on sám, nech ukazuje kamkoľvek (aj na celý disk či domovský priečinok), cez overený priečinok.
                var plan = approved.type == S_IFLNK
                    ? Shred.Plan(items: [Shred.Item(path: full, kind: .link, dev: now.device, ino: now.inode, parent: folder)])
                    : Shred.plan([path])
                var errors = plan.problems
                if let top = plan.items.first(where: { $0.path == full }) {
                    // Vymenené medzi overením a plánom: z plánu sa nezmaže nič.
                    let sameFile = top.ino == approved.inode || (approved.empty && top.kind == .file && top.size == 0)
                    if top.dev != approved.device || !sameFile || top.parent != folder {
                        errors = [L("medzitým sa zmenil, nezmazaný")]
                        plan = Shred.Plan()
                    }
                } else {
                    if errors.isEmpty { errors = [L("medzitým sa zmenil, nezmazaný")] }
                    plan = Shred.Plan()
                }
                companions.formUnion(plan.companions)
                var removed = 0
                for item in plan.items {
                    // Zastaviť platí aj vnútri veľkého priečinka (po súbore): čo sa nezmazalo, ostane.
                    if isCancelled {
                        update { $0.stopped = true; if removed > 0 { $0.partial = path } }
                        return
                    }
                    update { $0.current = item.path }
                    autoreleasepool {
                        let problems = Shred.run(Shred.Plan(items: [item], sidecars: plan.sidecars), overwrite: false).errors
                        if problems.isEmpty { removed += 1 }
                        errors += problems
                    }
                }
                update {
                    if errors.isEmpty { $0.succeeded.append(path) } else { $0.failed.append((path, errors.prefix(3).joined(separator: "; "))) }
                    $0.processed += 1
                }
            }
        }
    }

    var title: String { kind == .trash ? L("Presúvam do Koša…") : L("Mažem natrvalo…") }
    /// Jediný priečinok nemá známy počet: priebeh je neurčitý, percentá sa nevymýšľajú.
    var isCounted: Bool { paths.count > 1 }

    var resultText: String {
        let now = state
        let done = now.succeeded.count
        if let partial = now.partial {
            return L("Zastavené. Priečinok „\((partial as NSString).lastPathComponent)“ je zmazaný len čiastočne. Celé zmazané položky: \(done) z \(paths.count)")
        }
        if now.stopped {
            return kind == .trash ? L("Zastavené. Presunuté do Koša: \(done) z \(paths.count)")
                : L("Zastavené. Zmazané natrvalo: \(done) z \(paths.count)")
        }
        return kind == .trash ? L("Presunuté do Koša: \(done)") : L("Zmazané natrvalo: \(done)")
    }

    // MARK: - Dotknuté cesty

    private lazy var keys = Set(paths.map(Deletions.key))
    private lazy var parents = Set(paths.map { (Deletions.key($0) as NSString).deletingLastPathComponent })

    /// Mení sa obsah tohto priečinka? (len z hlavného vlákna)
    func touches(_ folder: String) -> Bool {
        let key = Deletions.key(folder)
        return parents.contains(key) || Deletions.chain(key).contains { keys.contains($0) }
    }
}

/// Nemodálne okno priebehu. Skryť, zatváracie tlačidlo aj Esc okno len skryjú; mazanie zastaví iba Zastaviť.
final class DeleteProgressPanel: NSObject, NSWindowDelegate {
    let panel: NSPanel
    let job: DeleteJob
    private let title = NSTextField(labelWithString: "")
    let count = NSTextField(labelWithString: "")
    private let name = NSTextField(labelWithString: "")
    let bar = NSProgressIndicator()
    let stopButton = NSButton(title: "", target: nil, action: nil)
    let hideButton = NSButton(title: "", target: nil, action: nil)
    private var showingResult = false

    init(job: DeleteJob) {
        self.job = job
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 150),
                        styleMask: [.titled, .closable, .utilityWindow], backing: .buffered, defer: false)
        super.init()
        panel.title = L("Mazanie")
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = true
        panel.delegate = self
        title.stringValue = job.title
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        title.lineBreakMode = .byTruncatingTail
        name.lineBreakMode = .byTruncatingMiddle
        name.textColor = .secondaryLabelColor
        bar.style = .bar
        bar.isIndeterminate = !job.isCounted
        bar.minValue = 0
        bar.maxValue = Double(max(1, job.paths.count))
        if bar.isIndeterminate { bar.startAnimation(nil) }
        count.isHidden = !job.isCounted
        for (button, text, action) in [(stopButton, L("Zastaviť"), #selector(stopTapped)), (hideButton, L("Skryť"), #selector(hideTapped))] {
            button.title = text
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [spacer, stopButton, hideButton])
        let stack = NSStackView(views: [title, count, name, bar, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 16),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            content.widthAnchor.constraint(equalToConstant: 440),
        ])
        for view in [title, name, bar, buttons] as [NSView] {
            view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        refresh()
    }

    /// Bez prevzatia klávesnice.
    func show() {
        if !panel.isVisible { panel.center() }
        panel.orderFront(nil)
    }

    func hide() { panel.orderOut(nil) }

    func refresh() {
        guard !showingResult else { return }
        let now = job.state
        if job.isCounted {
            count.stringValue = L("\(now.processed) z \(job.paths.count)")
            bar.doubleValue = Double(now.processed)
        }
        name.stringValue = (now.current as NSString).lastPathComponent
    }

    func showResult(_ text: String) {
        showingResult = true
        title.stringValue = text
        title.toolTip = text
        for view in [count, name, bar, stopButton] as [NSView] { view.isHidden = true }
        hideButton.title = L("Zavrieť")
    }

    @objc private func stopTapped() {
        job.cancel()
        stopButton.isEnabled = false
        title.stringValue = L("Zastavujem po tejto položke…")
    }

    @objc private func hideTapped() { hide() }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hide()
        return false
    }
}

/// Spoločné pre panely, „Čo zaberá miesto“ a duplicity: spúšťa mazania na pozadí, ukazuje priebeh a ohlási výsledok.
/// Všetko okrem samotného mazania beží na hlavnom vlákne.
enum Deletions {
    /// Priebeh sa zmenil (stavový riadok).
    static let changed = Notification.Name("DeletionsChanged")
    /// Jedno mazanie skončilo; `object` je DeleteJob (panely sa obnovia).
    static let finished = Notification.Name("DeletionFinished")
    /// Okno priebehu sa ukáže, až keď mazanie trvá dlhšie.
    static var windowDelay: TimeInterval = 0.5

    private final class Entry {
        let job: DeleteJob
        let started = Date()
        let completion: (DeleteJob) -> Void
        var panel: DeleteProgressPanel?
        init(_ job: DeleteJob, _ completion: @escaping (DeleteJob) -> Void) {
            self.job = job
            self.completion = completion
        }
    }

    private static var entries: [Entry] = []
    private static var timer: Timer?
    /// Okná s výsledkom po zastavení (ostávajú, kým ich používateľ nezavrie).
    private static var results: [DeleteProgressPanel] = []

    /// Appka končí: žiadne ďalšie otázky ani nové mazania.
    static var quitting = false
    /// Po akom čase sa zapne „Zmazať natrvalo“, aby ho netrafil rozbehnutý klik.
    static var armDelay: TimeInterval = 0.8
    /// Zobrazená otázka na zmazanie natrvalo (naraz len jedna) a čakajúce za ňou.
    private(set) static var question: NSAlert?
    private static var waiting: [(failed: [String], host: NSWindow?, answer: (Bool) -> Void)] = []
    private static var retrying = false

    /// Otázka po neúspešnom presune do Koša (test ju nahradí). Môže vyskočiť, kým používateľ pracuje v paneloch, preto
    /// ju bežné klávesy (šípky, Tab, medzerník, Enter, ⌘⌫) nikdy nepotvrdia: Enter a Esc = Zrušiť; natrvalo len myšou
    /// (VoiceOver: stlačením tlačidla) alebo skratkou ⌥⌘⌫. Preto tu nie je AlertKeys (runKeyed/beginKeyedSheet).
    static var askPermanent: (_ failed: [String], _ host: NSWindow?, _ answer: @escaping (Bool) -> Void) -> Void = { failed, host, answer in
        waiting.append((failed, host, answer))
        showNextQuestion()
    }

    /// Ukáže ďalšiu otázku, až keď ju naozaj bude vidno: za iným listom by len čakala v poradí, čas do zapnutia tlačidla
    /// by uplynul bez toho, aby ju niekto videl, a vyskočila by už zapnutá.
    private static func showNextQuestion() {
        guard !quitting, question == nil, let next = waiting.first else { return }
        let window = [next.host, NSApp.mainWindow].compactMap({ $0 }).first { $0.isVisible && !$0.isMiniaturized }
        if NSApp.isHidden || NSApp.modalWindow != nil || window?.attachedSheet != nil {
            guard !retrying else { return }
            retrying = true
            let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
                retrying = false
                showNextQuestion()
            }
            RunLoop.main.add(timer, forMode: .common)
            return
        }
        waiting.removeFirst()
        present(permanent: next.failed, window, next.answer)
    }

    private static func present(permanent failed: [String], _ window: NSWindow?, _ answer: @escaping (Bool) -> Void) {
        var list = failed.prefix(8).map { "• " + ($0 as NSString).lastPathComponent }.joined(separator: "\n")
        if failed.count > 8 { list += "\n…" }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Kôš nie je k dispozícii")
        alert.informativeText = L("Tieto položky sa nedajú presunúť do koša. Zmazať ich natrvalo?") + "\n\n" + list
        alert.informativeText += "\n\n" + L("Z klávesnice zmažete natrvalo len skratkou \("⌥⌘⌫").")
        let remove = alert.addButton(withTitle: L("Zmazať natrvalo"))
        remove.hasDestructiveAction = true
        let cancel = alert.addButton(withTitle: L("Zrušiť"))
        alert.layout()
        remove.keyEquivalent = ""
        cancel.keyEquivalent = "\r"
        remove.refusesFirstResponder = true
        remove.isEnabled = false
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak alert, weak remove, weak cancel] event in
            guard let alert, event.window === alert.window else { return event }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            switch event.keyCode {
            case 53, 36, 76: cancel?.performClick(nil)                       // Esc, Enter
            case 51 where flags == [.command, .option] && !event.isARepeat: remove?.performClick(nil)
            case 51, 117: break
            default: if flags.contains(.command) { return event }            // napr. ⌘Q
            }
            return nil   // ani šípky, Tab či medzerník nepresunú výber a nič nestlačia
        }
        question = alert
        let done: (NSApplication.ModalResponse) -> Void = { response in
            if let monitor { NSEvent.removeMonitor(monitor) }
            question = nil
            answer(response == .alertFirstButtonReturn && !quitting)
            DispatchQueue.main.async { showNextQuestion() }
        }
        // Čas do zapnutia beží od zobrazenia: list (pred ním už žiadny nie je) sa ukáže volaním beginSheetModal, ktoré
        // môže trvať aj s animáciou, preto časovač až po ňom; okno bez rodiča sa ukáže až v runModal.
        func arm() {
            let timer = Timer(timeInterval: armDelay, repeats: false) { _ in remove.isEnabled = true }
            RunLoop.main.add(timer, forMode: .common)
        }
        if let window {
            alert.beginSheetModal(for: window, completionHandler: done)
            arm()
        } else {
            ModalLater.run {
                guard !quitting else { return done(.alertSecondButtonReturn) }
                NSApp.activate(ignoringOtherApps: true)
                arm()
                done(alert.runModal())
            }
        }
    }

    static var warn: (_ title: String, _ text: String, _ host: NSWindow?) -> Void = { title, text, host in
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        present(alert, host) { _ in }
    }

    private static func present(_ alert: NSAlert, _ host: NSWindow?, _ done: @escaping (NSApplication.ModalResponse) -> Void) {
        if let host, host.isVisible {
            alert.beginKeyedSheet(for: host, completionHandler: done)
        } else if let main = NSApp.mainWindow, main.isVisible {
            alert.beginKeyedSheet(for: main, completionHandler: done)
        } else {
            ModalQueue.run { done(alert.runKeyed()) }
        }
    }

    // MARK: - Stav

    static var jobs: [DeleteJob] { entries.map(\.job) }
    static var isActive: Bool { !entries.isEmpty }
    static var panels: [DeleteProgressPanel] { entries.compactMap(\.panel) }
    /// Priečinky, v ktorých sa práve maže: disk pod nimi sa nesmie vysunúť.
    static var activePaths: [String] { Array(Set(jobs.flatMap { $0.paths.map { ($0 as NSString).deletingLastPathComponent } })) }

    static func key(_ path: String) -> String { (path as NSString).standardizingPath }

    /// Cesta a všetky jej nadradené priečinky.
    static func chain(_ key: String) -> [String] {
        var result = [key]
        var path = key
        while true {
            let parent = (path as NSString).deletingLastPathComponent
            if parent.isEmpty || parent == path { return result }
            result.append(parent)
            path = parent
        }
    }

    private static func busySets() -> (keys: Set<String>, parents: Set<String>) {
        var keys = Set<String>(), parents = Set<String>()
        for path in jobs.flatMap(\.paths) {
            let k = key(path)
            keys.insert(k)
            parents.formUnion(chain(k).dropFirst())
        }
        return (keys, parents)
    }

    /// Spracúva sa táto cesta, priečinok nad ňou alebo niečo v nej?
    static func busyFilter() -> (String) -> Bool {
        let busy = busySets()
        return { path in
            let k = key(path)
            return busy.parents.contains(k) || chain(k).contains { busy.keys.contains($0) }
        }
    }

    static func isBusy(_ path: String) -> Bool { isActive && busyFilter()(path) }

    static func affects(_ folder: String) -> Bool { jobs.contains { $0.touches(folder) } }

    // MARK: - Spustenie

    /// Bez opakovaných a bez položiek, ktorých priečinok je vybraný tiež (zmaže sa s ním). Odkaz nad položkou sa
    /// neráta: jeho zmazanie cieľ nezmaže.
    static func withoutNested(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        let unique = paths.filter { seen.insert($0).inserted }
        // lstat len na priečinky nad položkou, ktoré sú samy vybrané (nie na celý výber).
        var chosen: [String: String] = [:]
        for path in unique { chosen[key(path)] = path }
        var folders: [String: Bool] = [:]
        func realFolder(_ key: String) -> Bool {
            guard let path = chosen[key] else { return false }
            if let known = folders[key] { return known }
            var st = stat()
            let folder = lstat(path, &st) == 0 && st.st_mode & S_IFMT == S_IFDIR
            folders[key] = folder
            return folder
        }
        return unique.filter { path in !chain(key(path)).dropFirst().contains(where: realFolder) }
    }

    /// Bez ciest, ktoré práve spracúva iné mazanie.
    private static func free(_ paths: [String], _ host: NSWindow?) -> [String] {
        guard !quitting else { return [] }
        let unique = withoutNested(paths)
        let busy = busyFilter()
        let result = unique.filter { !busy($0) }
        if result.isEmpty { warn(L("Tieto položky sa už mažú."), "", host) }
        return result
    }

    /// Presun do Koša. Po skončení sa pri `offerPermanent` raz spýta na zmazanie neúspešných natrvalo.
    /// `completion(zmazané, neúspešné)` príde úplne na konci. false = nič sa nespustilo.
    @discardableResult
    static func trash(_ paths: [String], host: NSWindow?, offerPermanent: Bool,
                      snapshot: IdentitySnapshot? = nil, preflight: (() -> Bool)? = nil, guardItem: ((String) -> Bool)? = nil,
                      completion: (([String], [String]) -> Void)? = nil) -> Bool {
        let list = free(paths, host)
        guard !list.isEmpty else { return false }
        start(DeleteJob(kind: .trash, paths: list, snapshot: snapshot, needsIdentities: offerPermanent,
                        preflight: preflight, guardItem: guardItem)) { [weak host] job in
            let now = job.state
            let failed = now.failed.map(\.path)
            guard offerPermanent, !failed.isEmpty else {
                completion?(now.succeeded, failed)
                return
            }
            // Napr. na disku bez Koša (USB kľúč, sieťový disk): natrvalo len po ďalšom potvrdení.
            askPermanent(failed, host) { yes in
                let second = yes ? free(failed, host) : []
                guard !second.isEmpty else {
                    completion?(now.succeeded, failed)
                    return
                }
                startPermanent(DeleteJob(kind: .permanent, paths: second, identities: job.identities), host) { removed, _ in
                    completion?(now.succeeded + removed, failed.filter { !removed.contains($0) })
                }
            }
        }
        return true
    }

    /// Zmazanie natrvalo (používateľ ho už potvrdil).
    @discardableResult
    static func permanent(_ paths: [String], host: NSWindow?, snapshot: IdentitySnapshot? = nil,
                          completion: (([String], [String]) -> Void)? = nil) -> Bool {
        let list = free(paths, host)
        guard !list.isEmpty else { return false }
        startPermanent(DeleteJob(kind: .permanent, paths: list, snapshot: snapshot), host, completion: completion)
        return true
    }

    private static func startPermanent(_ job: DeleteJob, _ host: NSWindow?, completion: (([String], [String]) -> Void)?) {
        start(job) { [weak host] job in
            let now = job.state
            if !now.failed.isEmpty {
                warn(L("Niektoré položky sa nepodarilo zmazať"),
                     now.failed.prefix(8).map { "\(($0.path as NSString).lastPathComponent): \($0.error)" }.joined(separator: "\n"), host)
            }
            completion?(now.succeeded, now.failed.map(\.path))
        }
    }

    private static func start(_ job: DeleteJob, completion: @escaping (DeleteJob) -> Void) {
        entries.append(Entry(job, completion))
        job.start()
        if timer == nil {
            let new = Timer(timeInterval: 0.1, repeats: true) { _ in tick() }
            RunLoop.main.add(new, forMode: .common)   // aj počas sťahovania okrajov, ponúk a otázok
            timer = new
        }
    }

    private static func tick() {
        for entry in entries {
            if entry.job.state.finished {
                entries.removeAll { $0 === entry }
                finish(entry)
            } else if entry.panel == nil, Date().timeIntervalSince(entry.started) >= windowDelay {
                let panel = DeleteProgressPanel(job: entry.job)
                entry.panel = panel
                panel.show()
            } else {
                entry.panel?.refresh()
            }
        }
        results.removeAll { !$0.panel.isVisible && NSApp.isActive }
        NotificationCenter.default.post(name: changed, object: nil)
        if entries.isEmpty {
            timer?.invalidate()
            timer = nil
        }
    }

    private static func finish(_ entry: Entry) {
        NotificationCenter.default.post(name: finished, object: entry.job)
        if let panel = entry.panel {
            if entry.job.state.stopped, panel.panel.isVisible {
                panel.showResult(entry.job.resultText)
                results.append(panel)
            } else {
                panel.hide()
            }
        }
        // Otázky až mimo časovača.
        DispatchQueue.main.async { if !quitting { entry.completion(entry.job) } }
    }

    /// Text do stavového riadka, kým mazanie trvá dlhšie (aj po „Skryť“); nil = nič neukazovať.
    static var note: String? {
        guard let entry = entries.first(where: { Date().timeIntervalSince($0.started) >= windowDelay }) else { return nil }
        let job = entry.job
        return job.isCounted ? job.title + " " + L("\(job.state.processed) z \(job.paths.count)") : job.title
    }

    static func showPanels() { entries.forEach { $0.panel?.show() } }

    /// Ukončenie appky: kým sa dokončí rozrobená položka, ozve sa `reply` (najneskôr po `limit` sekundách, aby mŕtvy
    /// disk appku nedržal). false = nič nebeží, netreba čakať a `reply` sa nezavolá.
    static func replyWhenIdle(limit: TimeInterval, _ reply: @escaping () -> Void) -> Bool {
        guard jobs.contains(where: { $0.isActive }) else { return false }
        let deadline = Date().addingTimeInterval(limit)
        let wait = Timer(timeInterval: 0.1, repeats: true) { timer in
            if !jobs.contains(where: { $0.isActive }) || Date() > deadline {
                timer.invalidate()
                reply()
            }
        }
        RunLoop.main.add(wait, forMode: .common)
        return true
    }

    /// Ukončenie appky: ďalšie položky sa nezačnú.
    static func cancelAll() {
        quitting = true
        waiting = []
        if let window = question?.window {
            if let parent = window.sheetParent { parent.endSheet(window, returnCode: .cancel) } else { ModalStop.stop(window, code: .cancel) }
        }
        jobs.forEach { $0.cancel() }
        entries.forEach { $0.panel?.hide() }
    }
}
#endif
