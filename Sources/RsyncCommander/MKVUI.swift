// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Rýchla akcia „Zvukové stopy a titulky…“: okno so stopami MKV, nový súbor bez vybraných stôp a titulky zvlášť.
/// Práca beží na pozadí (mkvmerge / mkvextract), priebeh je v okne aj v Prenosoch a dá sa zrušiť.
final class MKVController: NSObject {
    private static var open: [MKVController] = []

    private let path: String
    private weak var parent: NSWindow?
    private let done: ([String]) -> Void
    private var info = MKV.Info(tracks: [], duration: nil)
    private var selection = MKV.Selection(keep: [], defaultAudio: nil, defaultSubtitles: nil)

    private var sheet: NSWindow?
    private var keepBoxes: [Int: NSButton] = [:]
    private var defaultBoxes: [Int: NSButton] = [:]
    private let saveButton = NSButton(title: L("Uložiť upravený súbor"), target: nil, action: nil)
    private let subtitlesButton = NSButton(title: L("Uložiť titulky zvlášť"), target: nil, action: nil)
    private let closeButton = NSButton(title: L("Zavrieť"), target: nil, action: nil)
    private let cancelButton = NSButton(title: L("Zrušiť"), target: nil, action: nil)
    private let progress = NSProgressIndicator()
    private let status = NSTextField(wrappingLabelWithString: "")
    private var task: ShredTask?
    private var madePaths: [String] = []

    /// Spustí akciu: skontroluje nástroje, načíta stopy a ukáže okno (alebo vysvetlí, čo chýba).
    static func start(path: String, window: NSWindow?, done: @escaping ([String]) -> Void) {
        guard let mkvmerge = MKV.tool("mkvmerge"), MKV.tool("mkvextract") != nil else {
            offerInstall()
            return
        }
        let controller = MKVController(path: path, window: window, done: done)
        open.append(controller)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try MKV.identify(path, mkvmerge: mkvmerge) }
            DispatchQueue.main.async { controller.loaded(result) }
        }
    }

    private init(path: String, window: NSWindow?, done: @escaping ([String]) -> Void) {
        self.path = path
        self.parent = window
        self.done = done
    }

    private func loaded(_ result: Result<MKV.Info, Error>) {
        switch result {
        case .failure(let error):
            let alert = NSAlert()
            alert.messageText = L("Zvukové stopy a titulky")
            alert.informativeText = error.localizedDescription
            if let parent { alert.beginKeyedSheet(for: parent) } else { _ = alert.runKeyed() }
            finish()
        case .success(let info):
            self.info = info
            selection = MKV.initialSelection(info.tracks)
            buildSheet()
        }
    }

    private func finish() {
        MKVController.open.removeAll { $0 === self }
    }

    // MARK: - Chýbajúci nástroj

    static var installHint: String { "brew install mkvtoolnix" }

    /// MKVToolNix chýba: vysvetlí, načo je, a ponúkne inštaláciu v Termináli (ako pri rsyncu).
    static func offerInstall() {
        let alert = NSAlert()
        alert.messageText = L("Treba MKVToolNix")
        let brew = RsyncInstaller.brewPath != nil
        alert.informativeText = L("Zvukové stopy a titulky v MKV upravuje voľný program MKVToolNix (licencia GPL). Appka ho nepribaľuje – iba ho zavolá, keď je nainštalovaný.")
            + "\n\n" + (brew ? L("Tlačidlo Nainštalovať otvorí Terminál a spustí „brew install mkvtoolnix“.")
                        : L("Nainštalujte ho z https://mkvtoolnix.download alebo cez Homebrew (https://brew.sh): brew install mkvtoolnix"))
        if brew { alert.addButton(withTitle: L("Nainštalovať")) }
        alert.addButton(withTitle: L("Zobraziť stránku programu"))
        alert.addButton(withTitle: L("Zrušiť"))
        NSApp.activate(ignoringOtherApps: true)
        let answer = alert.runKeyed()
        if brew, answer == .alertFirstButtonReturn {
            runInstall()
        } else if answer == (brew ? .alertSecondButtonReturn : .alertFirstButtonReturn) {
            NSWorkspace.shared.open(URL(string: "https://mkvtoolnix.download")!)
        }
    }

    private static func runInstall() {
        guard let brew = RsyncInstaller.brewPath else { return }
        func q(_ text: String) -> String { RsyncCommand.shellQuote(text) }
        let script = """
        #!/bin/zsh
        rm -f -- "$0"
        clear
        echo \(q(L("Rsync Commander – inštalácia MKVToolNix")))
        echo
        echo \(q(brew + " install mkvtoolnix"))
        echo
        if \(q(brew)) install mkvtoolnix; then
          echo
          echo \(q(L("Hotovo. Vráťte sa do Rsync Commandera a skúste to znova.")))
        else
          echo
          echo \(q(L("Inštalácia zlyhala. Návod: https://mkvtoolnix.download")))
        fi
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsync-commander-install-mkvtoolnix.command")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        } catch {
            NSWorkspace.shared.open(URL(string: "https://mkvtoolnix.download")!)
            return
        }
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([url], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: - Okno

    private func typeTitle(_ kind: MKV.Kind) -> String {
        switch kind {
        case .video: return L("video")
        case .audio: return L("zvuk")
        case .subtitles: return L("titulky")
        case .other: return L("iné")
        }
    }

    private func label(_ text: String, bold: Bool = false, secondary: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = bold ? NSFont.boldSystemFont(ofSize: NSFont.systemFontSize) : NSFont.systemFont(ofSize: NSFont.systemFontSize)
        if secondary { field.textColor = .secondaryLabelColor }
        field.lineBreakMode = .byTruncatingTail
        field.toolTip = text
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    private func buildSheet() {
        let shown = info.tracks.filter { $0.kind != .other }
        var rows: [[NSView]] = [[label(L("Ponechať"), bold: true), label(L("Typ"), bold: true), label(L("Jazyk"), bold: true),
                                 label(L("Kodek"), bold: true), label(L("Názov"), bold: true), label(L("Príznaky"), bold: true),
                                 label(L("Predvolená"), bold: true)]]
        for track in shown {
            let keep = NSButton(checkboxWithTitle: "", target: self, action: #selector(keepChanged(_:)))
            keep.tag = track.id
            keep.state = .on
            // Video ostáva vždy: upravuje sa zvuk a titulky.
            keep.isEnabled = track.kind == .audio || track.kind == .subtitles
            keepBoxes[track.id] = keep
            var flags: [String] = []
            if track.isDefault { flags.append(L("predvolená")) }
            if track.isForced { flags.append(L("vynútená")) }
            let language = track.language == "und" ? L("neurčený") : track.language
            let codec = track.detail.isEmpty ? track.codec : track.codec + " · " + track.detail
            let defaultBox: NSView
            if track.kind == .audio || track.kind == .subtitles {
                let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(defaultChanged(_:)))
                box.tag = track.id
                defaultBoxes[track.id] = box
                defaultBox = box
            } else {
                defaultBox = NSView()
            }
            let name = label(track.name)
            rows.append([keep, label(typeTitle(track.kind)), label(language), label(codec), name, label(flags.joined(separator: ", "), secondary: true), defaultBox])
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 6
        grid.columnSpacing = 14
        grid.column(at: 4).width = 220
        grid.column(at: 3).width = 130
        for index in 0..<rows[0].count { grid.column(at: index).xPlacement = index == 0 || index == 6 ? .center : .leading }
        grid.layoutSubtreeIfNeeded()
        grid.setFrameSize(grid.fittingSize)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = grid
        scroll.translatesAutoresizingMaskIntoConstraints = false
        let height = min(max(grid.fittingSize.height + 4, 90), 320)
        scroll.heightAnchor.constraint(equalToConstant: height).isActive = true
        scroll.widthAnchor.constraint(equalToConstant: max(640, min(grid.fittingSize.width + 20, 820))).isActive = true

        let name = (path as NSString).lastPathComponent
        let title = label(L("Zvukové stopy a titulky"), bold: true)
        let file = label(name, secondary: true)
        let hint = NSTextField(wrappingLabelWithString: L("Zaškrtnuté stopy ostanú v novom súbore „(upravené)“ vedľa originálu; originál sa nemení. „Uložiť titulky zvlášť“ vytiahne zaškrtnuté titulky do súborov vedľa filmu (film.cs.srt)."))
        hint.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor
        hint.preferredMaxLayoutWidth = 640

        saveButton.target = self
        saveButton.action = #selector(saveFile)
        saveButton.keyEquivalent = "\r"
        subtitlesButton.target = self
        subtitlesButton.action = #selector(saveSubtitles)
        closeButton.target = self
        closeButton.action = #selector(close)
        closeButton.keyEquivalent = "\u{1b}"
        cancelButton.target = self
        cancelButton.action = #selector(cancelWork)
        cancelButton.isHidden = true
        progress.style = .bar
        progress.minValue = 0
        progress.maxValue = 100
        progress.isHidden = true
        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.isSelectable = true
        status.preferredMaxLayoutWidth = 640
        status.isHidden = true
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [subtitlesButton, spacer, cancelButton, closeButton, saveButton])
        buttons.orientation = .horizontal
        buttons.spacing = 8

        let stack = NSStackView(views: [title, file, scroll, hint, progress, status, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 16, right: 20)
        for view in [scroll, progress, status, buttons] { view.widthAnchor.constraint(equalTo: scroll.widthAnchor).isActive = true }
        stack.translatesAutoresizingMaskIntoConstraints = false

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSView()
        window.contentView?.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor),
            stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: window.contentView!.bottomAnchor),
        ])
        window.contentView?.layoutSubtreeIfNeeded()
        window.setContentSize(window.contentView!.fittingSize)
        sheet = window
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        if let parent { parent.beginSheet(window, completionHandler: nil) } else { window.center(); window.makeKeyAndOrderFront(nil) }
    }

    /// Stav zaškrtávacích políčok z `selection`.
    private func refresh() {
        let kept = info.tracks.filter { selection.keep.contains($0.id) }
        for (id, box) in keepBoxes { box.state = selection.keep.contains(id) ? .on : .off }
        let audio = kept.filter { $0.kind == .audio }
        let effectiveAudio = audio.contains { $0.id == selection.defaultAudio } ? selection.defaultAudio : audio.first?.id
        for track in info.tracks where track.kind == .audio || track.kind == .subtitles {
            guard let box = defaultBoxes[track.id] else { continue }
            let isKept = selection.keep.contains(track.id)
            box.isEnabled = isKept
            box.state = isKept && track.id == (track.kind == .audio ? effectiveAudio : selection.defaultSubtitles) ? .on : .off
        }
        saveButton.isEnabled = !kept.isEmpty && task == nil
        subtitlesButton.isEnabled = kept.contains { $0.kind == .subtitles } && task == nil
    }

    @objc private func keepChanged(_ sender: NSButton) {
        if sender.state == .on { selection.keep.insert(sender.tag) } else { selection.keep.remove(sender.tag) }
        if selection.defaultSubtitles.map({ !selection.keep.contains($0) }) == true { selection.defaultSubtitles = nil }
        refresh()
    }

    @objc private func defaultChanged(_ sender: NSButton) {
        guard let track = info.tracks.first(where: { $0.id == sender.tag }) else { return }
        if track.kind == .audio {
            selection.defaultAudio = track.id
        } else {
            // Titulky: druhé kliknutie predvolenú zruší (žiadne titulky sa samy nezapnú).
            selection.defaultSubtitles = selection.defaultSubtitles == track.id ? nil : track.id
        }
        refresh()
    }

    // MARK: - Práca

    private func setBusy(_ busy: Bool) {
        for track in info.tracks where track.kind == .audio || track.kind == .subtitles {
            keepBoxes[track.id]?.isEnabled = !busy
            defaultBoxes[track.id]?.isEnabled = !busy
        }
        cancelButton.isHidden = !busy
        cancelButton.isEnabled = true
        closeButton.isHidden = busy
        if busy { saveButton.isEnabled = false; subtitlesButton.isEnabled = false } else { refresh() }
    }

    @objc private func saveFile() {
        let tracks = info.tracks
        let selection = self.selection
        guard let mkvmerge = MKV.tool("mkvmerge") else { return MKVController.offerInstall() }
        run(title: L("Ukladám upravený súbor: „\((path as NSString).lastPathComponent)“")) { cancelled, report in
            try MKV.remux(source: self.path, tracks: tracks, selection: selection, mkvmerge: mkvmerge, isCancelled: cancelled, progress: report)
        } success: { made in
            L("Hotovo: \(made.paths.map { ($0 as NSString).lastPathComponent }.joined(separator: ", "))")
        }
    }

    @objc private func saveSubtitles() {
        let tracks = info.tracks.filter { $0.kind == .subtitles && selection.keep.contains($0.id) }
        guard let mkvextract = MKV.tool("mkvextract") else { return MKVController.offerInstall() }
        run(title: L("Ukladám titulky zvlášť: „\((path as NSString).lastPathComponent)“")) { cancelled, report in
            try MKV.extractSubtitles(source: self.path, tracks: tracks, mkvextract: mkvextract, isCancelled: cancelled, progress: report)
        } success: { made in
            L("Hotovo: \(made.paths.map { ($0 as NSString).lastPathComponent }.joined(separator: ", "))")
        }
    }

    private func run(title: String, work: @escaping (@escaping () -> Bool, @escaping (Int) -> Void) throws -> MKV.Made,
                     success: @escaping (MKV.Made) -> String) {
        guard task == nil else { return }
        let task = ShredTask(title: title, total: 100)
        task.isMedia = true
        task.note = L("Pripravujem…")
        self.task = task
        ShredTasks.add(task)
        setBusy(true)
        progress.isHidden = false
        progress.isIndeterminate = false
        progress.doubleValue = 0
        status.isHidden = false
        status.textColor = .secondaryLabelColor
        status.stringValue = task.note
        DispatchQueue.global(qos: .userInitiated).async {
            var last = -1
            let result = Result<MKV.Made, Error> {
                try work({ task.isCancelled }, { percent in
                    guard percent != last else { return }
                    last = percent
                    DispatchQueue.main.async {
                        guard task.isActive else { return }
                        task.done = Int64(percent)
                        task.note = L("Ukladám… \(percent) %")
                        self.progress.doubleValue = Double(percent)
                        self.status.stringValue = task.note
                        NotificationCenter.default.post(name: ShredTasks.changed, object: task)
                    }
                })
            }
            DispatchQueue.main.async {
                switch result {
                case .success(let made):
                    task.done = 100
                    task.resultText = success(made) + (made.warnings.isEmpty ? "" : " · " + L("varovania: \(made.warnings.count)"))
                    task.state = .succeeded
                    self.madePaths += made.paths
                    self.status.stringValue = task.resultText ?? ""
                    self.status.toolTip = made.warnings.joined(separator: "\n")
                case .failure(let error):
                    if error is MKV.Cancelled {
                        task.state = .cancelled
                        self.status.stringValue = task.statusText
                    } else {
                        task.state = .failed(error.localizedDescription)
                        task.errors = [error.localizedDescription]
                        self.status.stringValue = error.localizedDescription
                        self.status.textColor = .systemRed
                    }
                }
                NotificationCenter.default.post(name: ShredTasks.changed, object: task)
                self.task = nil
                self.progress.isHidden = true
                self.setBusy(false)
                if case .success = result { self.done(self.madePaths) }
            }
        }
    }

    @objc private func cancelWork() {
        guard let task, task.isActive else { return }
        task.cancel()
        task.note = L("Ruším…")
        status.stringValue = task.note
        cancelButton.isEnabled = false
        NotificationCenter.default.post(name: ShredTasks.changed, object: task)
    }

    @objc private func close() {
        if let sheet {
            if let parent, sheet.sheetParent != nil { parent.endSheet(sheet) } else { sheet.orderOut(nil) }
        }
        sheet = nil
        finish()
    }
}
#endif
