// Len macOS: tento súbor potrebuje AppKit.
#if canImport(AppKit)
import AppKit

/// Rýchla akcia „Prepísať reč na text“: najprv okno s modelom, jazykom, výstupom a (pri viacjazyčných modeloch) prekladom do
/// angličtiny, potom jeden riadok v Prenosoch na súbor a okno s textom naživo (Zastaviť, Pokračovať, Uložiť doterajší prepis).
enum TranscribeUI {
    /// Čo sa stane s novými súbormi (obnoviť panel a vybrať ich); platí pre posledné spustenie, používa ho aj „Pokračovať“ v okne.
    static var onMade: (([String]) -> Void) = { _ in }
    /// „Ukázať v paneli“: otvorí priečinok v aktívnom paneli hlavného okna a označí súbory.
    /// Len pre --transcribe-selftest sa nahrádza (pomalý disk); volá sa mimo hlavného vlákna.
    nonisolated(unsafe) static var fileExists: @Sendable (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    static var showInPane: (([String]) -> Void) = { (NSApp.delegate as? AppDelegate)?.showInPane($0) }

    static func begin(paths: [String], window: NSWindow?, done: @escaping ([String]) -> Void) {
        let files = paths.filter(Whisper.isAudio)
        guard !files.isEmpty else { return }
        let dialog = TranscribeDialog(paths: files)
        guard let options = dialog.run() else { return }
        onMade = done
        TranscribeController.shared.showWindow = { show($0) }
        TranscribeController.shared.enqueue(paths: files, options: options, done: done)
    }

    static func show(_ session: TranscribeSession) {
        let controller = (session.window as? TranscribeWindowController) ?? TranscribeWindowController(session: session)
        session.window = controller
        controller.present()
    }
}

/// Spoločné časti okien s textom naživo (prepis reči, preklad súborov).
enum LiveWindow {
    /// Text len na čítanie v posuvnom okne: vždy obyčajný (nikdy HTML ani odkazy), dá sa označiť a skopírovať.
    static func textArea() -> (scroll: NSScrollView, text: NSTextView) {
        let textView = NSTextView()
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.allowsUndo = false
        textView.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.documentView = textView
        return (scroll, textView)
    }

    /// Meno je cudzie: jeden riadok obyčajného textu, skrátený uprostred, celý v bublinovej nápovede, dá sa označiť.
    static func oneLine(_ field: NSTextField) {
        field.isSelectable = true
        field.lineBreakMode = .byTruncatingMiddle
        field.cell?.usesSingleLineMode = true
        field.setContentCompressionResistancePriority(.init(1), for: .horizontal)
    }
}

/// Čo sa uložilo a kam: riadky s menami, pod nimi priečinok a „Ukázať v paneli“ (skryté, kým sa nič neuložilo).
final class SavedFilesBox: NSStackView {
    private let names = NSStackView()
    private let folder = NSTextField(labelWithString: "")
    private let revealButton = NSButton(title: L("Ukázať v paneli"), target: nil, action: nil)
    private let missingNote = NSTextField(wrappingLabelWithString: "")
    private(set) var files: [String] = []

    init() {
        super.init(frame: .zero)
        names.orientation = .vertical
        names.alignment = .leading
        names.spacing = 2
        LiveWindow.oneLine(folder)
        folder.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        folder.textColor = .secondaryLabelColor
        revealButton.bezelStyle = .rounded
        revealButton.controlSize = .small
        revealButton.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        revealButton.target = self
        revealButton.action = #selector(reveal)
        missingNote.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        missingNote.textColor = .systemOrange
        missingNote.isHidden = true
        missingNote.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let revealRow = NSStackView(views: [revealButton, missingNote])
        revealRow.spacing = 8
        orientation = .vertical
        alignment = .leading
        spacing = 4
        for view in [names, folder, revealRow] as [NSView] {
            addArrangedSubview(view)
            view.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor).isActive = true
        }
        names.widthAnchor.constraint(equalTo: widthAnchor).isActive = true   // inak by šírku určil najkratší názov
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ saved: [String]) {
        guard saved != files else { return }
        files = saved
        isHidden = files.isEmpty
        missingNote.isHidden = true
        for view in names.arrangedSubviews { view.removeFromSuperview() }
        guard let first = files.first else { return }
        for (index, path) in files.enumerated() {
            let name = AIAPI.visibleOnly((path as NSString).lastPathComponent)
            let field = NSTextField(labelWithString: index == 0 ? L("Uložené: \(name)") : name)
            LiveWindow.oneLine(field)
            field.toolTip = name
            names.addArrangedSubview(field)
            field.widthAnchor.constraint(lessThanOrEqualTo: names.widthAnchor).isActive = true
        }
        let parent = AIAPI.visibleOnly((first as NSString).deletingLastPathComponent)
        folder.stringValue = parent
        folder.toolTip = parent
    }

    @objc private func reveal() {
        revealButton.isEnabled = false   // odpojený sieťový disk by okno zmrazil, preto sa zisťuje na pozadí
        missingNote.isHidden = true
        let files = self.files
        let exists = TranscribeUI.fileExists
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let existing = files.filter(exists)
            DispatchQueue.main.async {
                guard let self else { return }
                self.revealButton.isEnabled = true
                self.missingNote.stringValue = L("Vytvorený súbor sa v priečinku už nenašiel.")
                self.missingNote.isHidden = !existing.isEmpty
                if !existing.isEmpty { TranscribeUI.showInPane(existing) }
            }
        }
    }

    /// Len pre testy: čo okno ukazuje o uložených súboroch.
    var testSaved: (hidden: Bool, lines: [String], folder: String, tooltip: String, missing: String?) {
        (isHidden, names.arrangedSubviews.compactMap { ($0 as? NSTextField)?.stringValue }, folder.stringValue,
         folder.toolTip ?? "", missingNote.isHidden ? nil : missingNote.stringValue)
    }
    func testReveal() { revealButton.performClick(nil) }
    var testRevealEnabled: Bool { revealButton.isEnabled }
}

final class TranscribeDialog: NSObject {
    private let paths: [String]
    private let alert = NSAlert()
    private let model = NSPopUpButton()
    private let modelNote = NSTextField(wrappingLabelWithString: "")
    private let language = NSPopUpButton()
    private let txt = NSButton(checkboxWithTitle: L("Text (.txt)"), target: nil, action: nil)
    private let srt = NSButton(checkboxWithTitle: L("Titulky s časmi (.srt)"), target: nil, action: nil)
    private let vtt = NSButton(checkboxWithTitle: L("Titulky s časmi (.vtt)"), target: nil, action: nil)
    private let translate = NSButton(checkboxWithTitle: L("Preložiť reč do angličtiny (vstavaný preklad whisperu, len viacjazyčné modely)"), target: nil, action: nil)
    private let problem = NSTextField(wrappingLabelWithString: "")
    private let checkLabel = NSTextField(wrappingLabelWithString: "")
    private let resumeYes = NSButton(radioButtonWithTitle: "", target: nil, action: nil)
    private let resumeNo = NSButton(radioButtonWithTitle: L("Začať odznova"), target: nil, action: nil)
    private let resumeBox = NSStackView()
    private let partialButton = NSButton(title: L("Uložiť doterajší prepis…"), target: nil, action: nil)
    private let areaWidth: CGFloat = 470
    private let defaultModel = Whisper.model()
    private var connection: TranscribeConnection?
    private var lookup = SavedLookup()
    private var saved: [String: (segments: Int, doneMs: Int)] { lookup.saved }
    private var pendingPaths: Set<String> { lookup.pending }

    init(paths: [String]) {
        self.paths = paths
        super.init()
    }

    private var modelPath: String? { model.selectedItem?.representedObject as? String }
    private var languageCode: String { (language.selectedItem?.representedObject as? String) ?? "auto" }
    private var selectedFormats: [String] {
        [(txt, "txt"), (srt, "srt"), (vtt, "vtt")].filter { $0.0.state == .on }.map { $0.1 }
    }
    private var isResuming: Bool { !saved.isEmpty && resumeYes.state == .on }

    private func small(_ field: NSTextField) {
        field.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = .secondaryLabelColor
        field.preferredMaxLayoutWidth = areaWidth
    }

    /// Ukáže okno; nil = zrušené.
    func run() -> TranscribeOptions? {
        alert.messageText = paths.count > 1 ? L("Prepísať reč na text (\(paths.count))") : L("Prepísať reč na text")
        alert.informativeText = (paths.count == 1 ? (paths[0] as NSString).lastPathComponent : L("Súbory: \(paths.count)"))
            + "\n" + L("Nový súbor vznikne vedľa originálu, originál ostane. Všetko beží na tomto počítači.")
        var models = Whisper.installedModels()
        if let defaultModel, !models.contains(defaultModel) { models.insert(defaultModel, at: 0) }
        for path in models {
            model.addItem(withTitle: (path as NSString).lastPathComponent + " – " + Transcribe.modelNote(path))
            model.lastItem?.representedObject = path
        }
        if let defaultModel, let index = models.firstIndex(of: defaultModel) { model.selectItem(at: index) }
        language.addItem(withTitle: L("Automaticky"))
        language.lastItem?.representedObject = "auto"
        for (code, name) in Transcribe.languages.map({ ($0.code, $0.name) }) {
            language.addItem(withTitle: "\(name) (\(code))")
            language.lastItem?.representedObject = code
        }
        txt.state = .on
        for control in [model, language] as [NSPopUpButton] {
            control.target = self
            control.action = #selector(choiceChanged)
        }
        for box in [txt, srt, vtt] {
            box.target = self
            box.action = #selector(formatChanged)
        }
        translate.target = self
        translate.action = #selector(choiceChanged)
        small(modelNote)
        small(checkLabel)
        small(problem)
        problem.textColor = .systemRed
        checkLabel.stringValue = L("Kontrolujem uložený prepis…")

        resumeYes.target = self
        resumeYes.action = #selector(resumeChanged)
        resumeNo.target = self
        resumeNo.action = #selector(resumeChanged)
        resumeBox.orientation = .vertical
        resumeBox.alignment = .leading
        resumeBox.spacing = 4
        let resumeNote = NSTextField(wrappingLabelWithString: L("Pokračovanie používa pôvodné voľby (model, jazyk, preklad)."))
        small(resumeNote)
        partialButton.bezelStyle = .rounded
        partialButton.controlSize = .small
        partialButton.target = self
        partialButton.action = #selector(savePartialClicked)
        for view in [resumeYes, resumeNo, resumeNote, partialButton] as [NSView] { resumeBox.addArrangedSubview(view) }
        resumeBox.isHidden = true

        func row(_ title: String, _ view: NSView) -> [NSView] {
            let label = NSTextField(labelWithString: title)
            label.alignment = .right
            return [label, view]
        }
        let formats = NSStackView(views: [txt, srt, vtt])
        formats.orientation = .vertical
        formats.alignment = .leading
        formats.spacing = 3
        let grid = NSGridView(views: [row(L("Model"), model), [NSGridCell.emptyContentView, modelNote], row(L("Jazyk reči"), language),
                                      row(L("Výstup"), formats), [NSGridCell.emptyContentView, translate]])
        grid.rowSpacing = 8
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).width = 340
        // Pre „Kontrolujem…“ a pre voľbu pokračovania je vyhradené pevné miesto, aby sa okno po ukázaní nemuselo meniť.
        let resumeArea = NSView()
        resumeArea.translatesAutoresizingMaskIntoConstraints = false
        for view in [checkLabel, resumeBox] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            resumeArea.addSubview(view)
            view.topAnchor.constraint(equalTo: resumeArea.topAnchor).isActive = true
            view.leadingAnchor.constraint(equalTo: resumeArea.leadingAnchor).isActive = true
            view.trailingAnchor.constraint(lessThanOrEqualTo: resumeArea.trailingAnchor).isActive = true
        }
        resumeArea.heightAnchor.constraint(equalToConstant: 76).isActive = true
        resumeArea.widthAnchor.constraint(equalToConstant: areaWidth).isActive = true
        let area = NSStackView(views: [grid, problem, resumeArea])
        area.orientation = .vertical
        area.alignment = .leading
        area.spacing = 10
        area.layoutSubtreeIfNeeded()
        area.setFrameSize(NSSize(width: areaWidth, height: area.fittingSize.height))
        alert.accessoryView = area
        alert.addButton(withTitle: L("Prepísať"))
        alert.addButton(withTitle: L("Zrušiť"))
        refreshChoice()
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runKeyed()
        connection?.onEvent = nil
        connection?.close()
        connection = nil
        guard response == .alertFirstButtonReturn, let chosen = modelPath else { return nil }
        return TranscribeOptions(model: chosen, language: languageCode, translate: translate.state == .on && translate.isEnabled,
                                 formats: selectedFormats, resume: isResuming, resumable: Set(saved.keys))
    }

    @objc private func choiceChanged() { refreshChoice() }
    @objc private func formatChanged() { updateEnabled() }

    private func refreshChoice() {
        let english = modelPath.map(Whisper.isEnglishOnly) ?? false
        translate.isEnabled = modelPath != nil && !english
        if english { translate.state = .off }
        if let path = modelPath {
            var text = L("Použije sa model: \((path as NSString).lastPathComponent)") + (path == defaultModel ? " (" + L("predvolený model") + ")" : "")
            if english {
                text += "\n" + L("Model \((path as NSString).lastPathComponent) vie len angličtinu – slovenčinu, češtinu ani iné jazyky neprepíše. Stiahnite viacjazyčný model (bez .en v názve), napr. ggml-large-v3-turbo-q5_0.bin.")
            }
            modelNote.stringValue = text
        } else {
            modelNote.stringValue = L("whisper.cpp je nainštalovaný, ale chýba model. Stiahnite napr. ggml-large-v3-turbo-q5_0.bin z https://huggingface.co/ggerganov/whisper.cpp do ~/.cache/whisper.cpp (alebo nastavte RSC_WHISPER_MODEL).")
        }
        findSaved()
    }

    /// Doterajší prepis rozpracovaných súborov ako súbory „… (čiastočný).txt“; stav ostáva.
    @objc private func savePartialClicked() {
        guard let chosen = modelPath else { return }
        let options = TranscribeOptions(model: chosen, language: languageCode, translate: translate.state == .on && translate.isEnabled,
                                        formats: selectedFormats.isEmpty ? ["txt"] : selectedFormats)
        for path in saved.keys.sorted() { TranscribeController.shared.savePartial(path: path, options: options) { _ in } }
    }

    @objc private func resumeChanged(_ sender: NSButton) {
        resumeYes.state = sender === resumeYes ? .on : .off
        resumeNo.state = sender === resumeYes ? .off : .on
        updateEnabled()
    }

    /// Rozpracované prepisy zvoleného modelu a jazyka sa hľadajú v jadre (zmenený zdroj stav zneplatní).
    private func findSaved() {
        lookup.reset()
        resumeBox.isHidden = true
        guard let chosen = modelPath else {
            checkLabel.isHidden = true
            updateEnabled()
            return
        }
        if connection == nil {
            connection = TranscribeConnection()
            connection?.onEvent = { [weak self] event in
                guard let self, self.lookup.handle(event) else { return }
                self.showSaved()
            }
            connection?.onExit = { [weak self] in
                guard let self else { return }
                self.lookup.connectionLost()
                self.connection = nil
                self.showSaved()
            }
            do { try connection?.launch() } catch { connection = nil }
        }
        guard let connection else {
            checkLabel.isHidden = true
            updateEnabled()
            return
        }
        let generation = lookup.begin(paths)
        checkLabel.isHidden = false
        updateEnabled()
        let options = TranscribeOptions(model: chosen, language: languageCode, translate: translate.state == .on && translate.isEnabled)
        for path in paths { connection.send(options.request("saved", path: path, tag: generation)) }
    }

    private func showSaved() {
        checkLabel.isHidden = pendingPaths.isEmpty
        resumeBox.isHidden = saved.isEmpty || !pendingPaths.isEmpty
        if let only = saved.first, paths.count == 1 {
            resumeYes.title = L("Pokračovať v rozpracovanom prepise (\(only.value.segments) segmentov, do \(Transcribe.clock(only.value.doneMs)))")
        } else {
            resumeYes.title = L("Pokračovať v rozpracovaných prepisoch (\(saved.count) súborov)")
        }
        if !saved.isEmpty { resumeYes.state = .on; resumeNo.state = .off }
        updateEnabled()
    }

    private func updateEnabled() {
        let english = modelPath.map(Whisper.isEnglishOnly) ?? false
        let wrong = english && !["auto", "en"].contains(languageCode)
        problem.isHidden = !wrong && lookup.error.isEmpty
        if wrong, let path = modelPath {
            problem.stringValue = L("Model \((path as NSString).lastPathComponent) vie len angličtinu – slovenčinu, češtinu ani iné jazyky neprepíše. Stiahnite viacjazyčný model (bez .en v názve), napr. ggml-large-v3-turbo-q5_0.bin.")
        } else if !lookup.error.isEmpty {
            problem.stringValue = lookup.error   // chyba jadra (napr. model nie je ggml): ukáže sa, tlačidlo ostane použiteľné
        }
        alert.buttons.first?.isEnabled = modelPath != nil && !selectedFormats.isEmpty && !wrong && pendingPaths.isEmpty
    }
}

/// Stavové okno prepisu: priebeh, text prepísaný DOTERAZ (naživo, dá sa označiť a skopírovať), Zastaviť, Pokračovať a Uložiť doterajší
/// prepis. Okno sa dá zavrieť; prepis beží ďalej a tlačidlo v riadku Prenosov ho ukáže znova.
final class TranscribeWindowController: NSObject, NSWindowDelegate {
    let session: TranscribeSession
    let window: NSWindow
    private let status = NSTextField(wrappingLabelWithString: "")
    private let savedBox = SavedFilesBox()
    private let progress = NSProgressIndicator()
    private let area = LiveWindow.textArea()
    private var textView: NSTextView { area.text }
    private let copyButton = NSButton(title: L("Kopírovať text"), target: nil, action: nil)
    private let stopButton = NSButton(title: L("Zastaviť"), target: nil, action: nil)
    private let continueButton = NSButton(title: L("Pokračovať"), target: nil, action: nil)
    private let partialButton = NSButton(title: L("Uložiť doterajší prepis…"), target: nil, action: nil)
    private let closeButton = NSButton(title: L("Zavrieť"), target: nil, action: nil)
    private var shown = 0

    init(session: TranscribeSession) {
        self.session = session
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 460), styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = L("Prepis: \((session.path as NSString).lastPathComponent)")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 480, height: 300)
        let title = NSTextField(labelWithString: (session.path as NSString).lastPathComponent)
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        title.lineBreakMode = .byTruncatingMiddle
        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        progress.style = .bar
        progress.minValue = 0
        progress.maxValue = 100
        let scroll = area.scroll
        for (button, action) in [(copyButton, #selector(copyText)), (stopButton, #selector(stop)), (continueButton, #selector(resume)),
                                 (partialButton, #selector(savePartial)), (closeButton, #selector(closeWindow))] {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let buttons = NSStackView(views: [copyButton, stopButton, continueButton, partialButton, spacer, closeButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8
        let column = NSStackView(views: [title, status, savedBox, progress, scroll, buttons])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 8
        column.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        for view in [status, savedBox, progress, scroll, buttons] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalTo: column.widthAnchor, constant: -32).isActive = true
        }
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 140).isActive = true
        window.contentView = column
        session.onChange = { [weak self] in self?.refresh() }
        refresh()
    }

    func present() {
        refresh()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func copyText() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(session.text, forType: .string)
    }

    @objc private func stop() { TranscribeController.shared.stop(session) }

    @objc private func resume() {
        window.orderOut(nil)
        TranscribeController.shared.resume(session, done: TranscribeUI.onMade)
    }

    @objc private func savePartial() {
        TranscribeController.shared.savePartial(path: session.path, options: session.options) { [weak self] made in
            guard let self else { return }
            self.session.savedFiles = made
            self.refresh()
            TranscribeUI.onMade(made)
        }
    }

    @objc private func closeWindow() { window.orderOut(nil) }

    /// Len pre --transcribe-selftest: čo okno ukazuje o uložených súboroch.
    var testSaved: (hidden: Bool, lines: [String], folder: String, tooltip: String, missing: String?) { savedBox.testSaved }
    var testCopyTitle: String { copyButton.title }
    func testReveal() { savedBox.testReveal() }
    var testRevealEnabled: Bool { savedBox.testRevealEnabled }

    func refresh() {
        // Nové segmenty sa pripájajú na koniec; ak je okno dole, ostane dole. Text je vždy obyčajný (nikdy HTML ani odkazy).
        let segments = session.segments
        if segments.count < shown {
            textView.string = ""
            shown = 0
        }
        if segments.count > shown, let storage = textView.textStorage {
            let scroller = textView.enclosingScrollView?.verticalScroller
            let atEnd = (scroller?.floatValue ?? 1) > 0.98 || shown == 0
            let attributes: [NSAttributedString.Key: Any] = [.font: textView.font as Any, .foregroundColor: NSColor.labelColor]
            let fresh = segments[shown...].map { "[\(Transcribe.clock($0.start))] \($0.text)" }.joined(separator: "\n")
            storage.append(NSAttributedString(string: (shown > 0 ? "\n" : "") + fresh, attributes: attributes))
            shown = segments.count
            if atEnd { textView.scrollToEndOfDocument(nil) }
        }
        let running = session.isRunning && (session.task?.isActive ?? true)
        var line: String
        if running, session.task?.isCancelled == true { line = L("Ruším…") }
        else if session.state == .waiting { line = L("Čaká na rad…") }
        else if running { line = L("Prepisujem…") + " " + (session.percent.map { "\($0) %" } ?? Transcribe.clock(session.doneMs)) }
        else { line = session.state == .finished ? "" : session.message }   // po dokončení to hovorí riadok „Uložené: …“
        if let duration = session.durationMs { line += " · \(Transcribe.clock(session.doneMs)) / \(Transcribe.clock(duration))" }
        if line.hasPrefix(" · ") { line.removeFirst(3) }
        savedBox.show(session.savedFiles)
        status.stringValue = (line.isEmpty ? "" : line + " · ") + L("Segmentov: \(segments.count)")
        if running, session.percent == nil {
            progress.isIndeterminate = true
            progress.startAnimation(nil)
        } else {
            progress.isIndeterminate = false
            progress.stopAnimation(nil)
            progress.doubleValue = session.state == .finished ? 100 : Double(session.percent ?? 0)
        }
        progress.isHidden = !(running || session.state == .finished)
        stopButton.isHidden = !running
        let stopped = !running && (session.state == .stopped || session.state == .failed) && !segments.isEmpty
        continueButton.isHidden = !stopped
        partialButton.isHidden = !stopped
        copyButton.isEnabled = !segments.isEmpty
    }
}
#endif
