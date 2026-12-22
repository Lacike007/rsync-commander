// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Preložený text pre okno: drží najviac koniec (celá kniha by okno spomaľovala). Polohy sú v jednotkách UTF-16 ako v NSTextView.
final class LiveText {
    static let most = 150_000
    static let keep = 100_000

    private(set) var value = NSMutableString()
    /// Koľko znakov je pred `value` (rastie pri skrátení).
    private(set) var start = 0
    /// Začiatok prekladu sa nezobrazuje.
    private(set) var cut = false

    var end: Int { start + value.length }

    func add(_ piece: String, cut skipped: Bool = false) {
        if skipped {
            start = end
            value = NSMutableString()
            cut = true
        }
        value.append(piece)
        guard value.length > Self.most else { return }
        var at = value.length - Self.keep
        let line = value.range(of: "\n", options: [], range: NSRange(location: at, length: Self.keep / 2))
        at = line.location != NSNotFound ? line.location + 1 : value.rangeOfComposedCharacterSequence(at: at).location
        value.deleteCharacters(in: NSRange(location: 0, length: at))
        start += at
        cut = true
    }
}

/// Stav prekladu jedného súboru pre okno (len hlavné vlákno). Po „Pokračovať“ sa použije tá istá relácia s novou úlohou.
final class TranslateSession {
    enum State { case waiting, running, finished, stopped, failed }

    let path: String
    var options: TranslateOptions
    weak var batch: TranslateBatch?
    weak var task: ShredTask?   // drží ju zoznam Prenosov; silný odkaz by s „Zobraziť preklad“ tvoril kruh
    var text = LiveText()
    var done = 0
    var total = 0
    var eta: Int?
    /// Čo sa robí, kým nie sú úseky (čítanie, rozpoznávanie, rozbaľovanie).
    var note = ""
    var starting = false
    var startedByUs = false
    var state: State = .waiting
    var message = ""
    var warned = false
    var savedFiles: [String] = []
    /// Je uložený rozpracovaný preklad: dá sa pokračovať a uložiť doterajší.
    var hasSaved = false

    init(path: String, options: TranslateOptions, batch: TranslateBatch) {
        self.path = path
        self.options = options
        self.batch = batch
    }

    var isRunning: Bool { state == .waiting || state == .running }

    func restart(_ options: TranslateOptions) {
        self.options = options
        text = LiveText()
        (done, total, eta, note, starting, startedByUs, state, message, warned, savedFiles) = (0, 0, nil, "", false, false, .waiting, "", false, [])
    }

    func progress(done: Int, total: Int, eta: Int?, note: String, text piece: String, cut: Bool) {
        (self.done, self.total, self.eta, starting) = (done, total, eta, false)
        if total == 0 { self.note = note }
        if !piece.isEmpty || cut { text.add(piece, cut: cut) }
        batch?.changed()
    }

    func end(_ state: State, _ message: String) {
        self.state = state
        self.message = message
        starting = false
        batch?.changed()
    }
}

/// Súbory spustené naraz z okna „Preložiť…“; majú jedno spoločné okno, ktoré ukazuje bežiaci (alebo zvolený) súbor.
final class TranslateBatch {
    var sessions: [TranslateSession] = []
    /// Vybraný používateľom (riadok, Zastaviť, Pokračovať).
    var picked: TranslateSession?
    /// Naposledy bežiaci.
    var last: TranslateSession?
    let done: ([String]) -> Void
    var onChange: (() -> Void)?
    /// Okno sa vytvorí pri prvom zobrazení.
    var window: AnyObject?

    init(done: @escaping ([String]) -> Void) { self.done = done }

    var shown: TranslateSession? { picked ?? sessions.first { $0.state == .running } ?? last ?? sessions.first }
    func changed() {
        onChange?()
        releaseWindowIfIdle()
    }

    /// Zavreté okno dávky, v ktorej už nič nebeží, sa uvoľní (riadok v Prenosoch si otvorí nové).
    func releaseWindowIfIdle() {
        guard let controller = window as? TranslateWindowController, controller.dismissed, !sessions.contains(where: { $0.isRunning }) else { return }
        window = nil
        onChange = nil
    }
}

/// Stavové okno prekladu: súbor, jazyk a model, priebeh, preložený text naživo, Zastaviť, Pokračovať, Uložiť doterajší preklad.
/// Jedno na dávku; zavretie okna preklad nezastaví a riadok v Prenosoch ho ukáže znova.
final class TranslateWindowController: NSObject, NSWindowDelegate {
    let batch: TranslateBatch
    let window: NSWindow
    private var session: TranslateSession?
    private let name = NSTextField(labelWithString: "")
    private let target = NSTextField(wrappingLabelWithString: "")
    private let status = NSTextField(wrappingLabelWithString: "")
    private let ollamaNote = NSTextField(wrappingLabelWithString: L("Ollamu spustila appka; zastaví sa asi minútu po poslednom preklade."))
    private let cutNote = NSTextField(wrappingLabelWithString: L("Zobrazuje sa len koniec prekladu."))
    private let savedBox = SavedFilesBox()
    private let progress = NSProgressIndicator()
    private let area = LiveWindow.textArea()
    private let copyButton = NSButton(title: L("Kopírovať text"), target: nil, action: nil)
    private let stopButton = NSButton(title: L("Zastaviť"), target: nil, action: nil)
    private let continueButton = NSButton(title: L("Pokračovať"), target: nil, action: nil)
    private let partialButton = NSButton(title: L("Uložiť doterajší preklad…"), target: nil, action: nil)
    private let closeButton = NSButton(title: L("Zavrieť"), target: nil, action: nil)
    /// Text, ktorý je v okne, a od ktorej polohy začína.
    private var shownText: LiveText?
    private var shownStart = 0
    private var observer: NSObjectProtocol?
    /// Používateľ okno zavrel (nie len ešte neukázal).
    private(set) var dismissed = false

    /// `picked` = súbor z riadka v Prenosoch (bežiaci znamená: okno ďalej sleduje beh).
    static func show(_ batch: TranslateBatch, _ picked: TranslateSession? = nil) {
        if let picked { batch.picked = picked.state == .running ? nil : picked }
        let controller = (batch.window as? TranslateWindowController) ?? TranslateWindowController(batch: batch)
        batch.window = controller
        controller.present()
    }

    init(batch: TranslateBatch) {
        self.batch = batch
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 460), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 520, height: 340)
        name.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        LiveWindow.oneLine(name)
        for field in [target, status, ollamaNote, cutNote] {
            field.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            field.textColor = .secondaryLabelColor
            field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        status.textColor = .labelColor
        progress.style = .bar
        progress.minValue = 0
        progress.maxValue = 100
        area.text.layoutManager?.allowsNonContiguousLayout = true
        for (button, action) in [(copyButton, #selector(copyText)), (stopButton, #selector(stop)), (continueButton, #selector(resume)),
                                 (partialButton, #selector(savePartial)), (closeButton, #selector(closeWindow))] {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [copyButton, stopButton, continueButton, partialButton, spacer, closeButton])
        buttons.spacing = 8
        let column = NSStackView(views: [name, target, status, ollamaNote, savedBox, progress, cutNote, area.scroll, buttons])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 8
        column.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        for view in column.arrangedSubviews {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -32).isActive = true
        }
        area.scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true
        window.contentView = column
        window.setContentSize(NSSize(width: 640, height: 460))
        window.center()
        batch.onChange = { [weak self] in self?.refresh() }
        observer = NotificationCenter.default.addObserver(forName: OllamaKeeper.changed, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        refresh()
    }

    deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

    func present() {
        dismissed = false
        refresh()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func copyText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(area.text.string.trimmingCharacters(in: .newlines), forType: .string)
    }

    @objc private func stop() { if let session { TranslateController.shared.stop(session) } }
    @objc private func resume() { if let session { TranslateController.shared.resume(session) } }

    @objc private func savePartial() {
        guard let session else { return }
        let code = session.options.target
        TranslateController.shared.savePartial(path: session.path, target: code, track: session.options.tracks[session.path]) { [weak batch] made in
            session.savedFiles = made
            batch?.changed()
            batch?.done(made)
        }
    }

    @objc private func closeWindow() {
        window.orderOut(nil)
        closed()
    }

    func windowWillClose(_ notification: Notification) { closed() }

    private func closed() {
        dismissed = true
        // Až po dobehnutí udalosti okna: uvoľnenie radiča uprostred nej by bolo neskoro na jeho vlastné metódy.
        DispatchQueue.main.async { [weak batch] in batch?.releaseWindowIfIdle() }
    }

    /// Pridá len nový koniec textu a odoberie, čo z pamäte vypadlo (nikdy sa neprekresľuje celý); ak je okno dole, ostane dole.
    private func refreshText(_ text: LiveText) {
        let view = area.text
        guard let storage = view.textStorage else { return }
        let clip = area.scroll.contentView
        var atEnd = clip.bounds.maxY >= view.frame.height - 8
        if text !== shownText {
            (shownText, shownStart, atEnd) = (text, text.start, true)
            view.string = ""
        }
        guard text.start != shownStart || text.end != shownStart + storage.length else { return }
        let drop = min(max(0, text.start - shownStart), storage.length)
        if drop > 0 { storage.deleteCharacters(in: NSRange(location: 0, length: drop)) }
        shownStart = text.start
        if text.value.length > storage.length {
            // Obyčajný text (nikdy HTML ani odkazy): odpoveď modelu je nedôveryhodná.
            storage.append(NSAttributedString(string: text.value.substring(from: storage.length),
                                              attributes: [.font: view.font as Any, .foregroundColor: NSColor.labelColor]))
        }
        if atEnd { view.scrollToEndOfDocument(nil) }
    }

    func refresh() {
        guard let session = batch.shown else { return }
        let fileName = AIAPI.visibleOnly((session.path as NSString).lastPathComponent)
        if session !== self.session {
            self.session = session
            window.title = L("Preklad: \(fileName)")
            name.stringValue = fileName
            name.toolTip = fileName
        }
        let language = Translate.languageLabel(session.options.target, ui: Lang.current)
        target.stringValue = L("Preložiť do") + ": " + language + " · " + L("Model") + ": " + AIAPI.visibleOnly(session.options.model)
        refreshText(session.text)
        let running = session.isRunning && (session.task?.isActive ?? true)
        let percent = session.total > 0 ? min(99, session.done * 100 / session.total) : 0
        let count = session.total > 0 ? L("\(session.done) z \(session.total)") : ""
        var parts: [String] = []
        if batch.sessions.count > 1, let index = batch.sessions.firstIndex(where: { $0 === session }) {
            parts.append(L("Súbor \(index + 1) z \(batch.sessions.count)"))
        }
        if running, session.task?.isCancelled == true { parts.append(L("Ruším…")) }
        else if session.state == .waiting { parts.append(L("Čaká na rad…")) }
        else if running, session.starting || OllamaKeeper.shared.state == .starting { parts.append(L("Spúšťam Ollamu na čas prekladu…")) }
        else if running, session.total == 0 { parts.append(session.note.isEmpty ? L("Pripravujem…") : session.note) }
        else if running {
            parts += [count, "\(percent) %"]
            if let eta = session.eta { parts.append(L("zostáva ~\(Translate.etaText(eta))")) }
        } else if session.state == .finished {
            parts += session.warned ? [session.message] : [count, "100 %"]
        } else {
            parts.append(session.message)
        }
        status.stringValue = parts.filter { !$0.isEmpty }.joined(separator: " · ")
        savedBox.show(session.savedFiles)
        let keeper = OllamaKeeper.shared
        ollamaNote.isHidden = !((keeper.runsByUs && !keeper.kept || session.startedByUs) && (running || session.state == .finished))
        cutNote.isHidden = !session.text.cut
        if running, session.total == 0 {
            progress.isIndeterminate = true
            progress.startAnimation(nil)
        } else {
            progress.isIndeterminate = false
            progress.stopAnimation(nil)
            progress.doubleValue = session.state == .finished ? 100 : Double(percent)
        }
        progress.isHidden = !(running || session.state == .finished)
        stopButton.isHidden = !running
        let stopped = !running && (session.state == .stopped || session.state == .failed) && session.hasSaved
        continueButton.isHidden = !stopped
        partialButton.isHidden = !stopped
        copyButton.isEnabled = session.text.value.length > 0
    }

    // MARK: Len pre --translate-selftest

    var testText: String { area.text.string }
    var testStatus: String { status.stringValue }
    var testHeading: (name: String, target: String) { (name.stringValue, target.stringValue) }
    var testButtons: (stop: Bool, resume: Bool, partial: Bool, copy: Bool) { (!stopButton.isHidden, !continueButton.isHidden, !partialButton.isHidden, copyButton.isEnabled) }
    var testSaved: (hidden: Bool, lines: [String], folder: String, tooltip: String, missing: String?) { savedBox.testSaved }
    var testNotes: (ollama: Bool, cut: Bool) { (!ollamaNote.isHidden, !cutNote.isHidden) }
    var testProgress: Double { progress.doubleValue }
    var testSession: TranslateSession? { session }
    var testScroll: NSScrollView { area.scroll }
    func testStop() { stopButton.performClick(nil) }
    func testContinue() { continueButton.performClick(nil) }
    func testPartial() { partialButton.performClick(nil) }
    func testCopy() { copyButton.performClick(nil) }
    func testClose() { closeButton.performClick(nil) }
}
#endif
