// AI → „Čo s označenými? (AI)“ (macOS): AI navrhne kroky (AIPlan.swift), používateľ ich skontroluje
// a odznačí; vykonajú sa až po kliknutí, jeden po druhom, mimo hlavného vlákna. Nič sa nemaže ani neprepisuje.
#if canImport(AppKit)
import AppKit

final class AIPlanController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let panel: NSWindow
    private let folder: String
    private let paths: [String]
    private let items: [AIPlan.Item]
    private let otherPane: String?
    private let total: Int
    private var steps: [AIPlan.Step] = []
    private var checked: [Bool] = []
    private let table = NSTableView()
    private let hint = NSTextField(string: "")
    private let status = NSTextField(wrappingLabelWithString: "")
    private let spinner = StackSpinner()
    private let suggest = NSButton()
    private let run = NSButton()
    private var task: AITask?
    private var running = false
    var onChange: (() -> Void)?
    /// Kopírovanie do druhého panela robí okno s panelmi (bežný prenos s overením).
    var onCopy: (([String]) -> Void)?

    /// `paths` = označené položky v jednom priečinku na tomto počítači (najviac `AIPlan.limit`).
    /// Druh a veľkosť položiek (pýta sa disku).
    static func items(for paths: [String]) -> [AIPlan.Item] {
        paths.prefix(AIPlan.limit).map { path in
            var isDir: ObjCBool = false
            FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
            let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)??.int64Value ?? 0
            return AIPlan.Item(name: (path as NSString).lastPathComponent, isFolder: isDir.boolValue, size: size)
        }
    }

    init(paths: [String], otherPane: String?, items known: [AIPlan.Item]? = nil) {
        self.paths = Array(paths.prefix(AIPlan.limit))
        total = paths.count
        folder = (self.paths.first.map { ($0 as NSString).deletingLastPathComponent }) ?? ""
        self.otherPane = otherPane
        items = known ?? Self.items(for: self.paths)
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 480), styleMask: [.titled, .resizable],
                         backing: .buffered, defer: false)
        super.init()
        build()
    }

    private func build() {
        panel.minSize = NSSize(width: 560, height: 340)
        let title = NSTextField(labelWithString: L("Čo s označenými? (AI)"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let place = NSTextField(labelWithString: L("Označené: \(items.count) v \(folder)")
                                + (total > AIPlan.limit ? " " + L("(berie sa prvých \(AIPlan.limit) z \(total))") : ""))
        place.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        place.textColor = .secondaryLabelColor
        place.lineBreakMode = .byTruncatingMiddle
        place.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        hint.placeholderString = L("Čo chcete dosiahnuť (nepovinné) – napr. poslať e-mailom, archivovať, upratať")
        hint.cell?.wraps = false
        hint.cell?.isScrollable = true
        suggest.title = L("Navrhnúť")
        suggest.bezelStyle = .rounded
        suggest.target = self
        suggest.action = #selector(suggestTapped)
        suggest.isEnabled = !items.isEmpty
        let hintRow = NSStackView(views: [hint, suggest])
        hintRow.orientation = .horizontal
        hintRow.spacing = 8

        for (id, heading, width) in [("check", "", 24.0), ("step", L("Krok"), 380.0), ("why", L("Prečo"), 260.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = heading
            column.width = width
            if id == "check" { column.minWidth = 24; column.maxWidth = 24 }
            column.resizingMask = id == "check" ? [] : .userResizingMask
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 22
        table.usesAlternatingRowBackgroundColors = true
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.preferredMaxLayoutWidth = 640
        status.stringValue = L("Navrhnúť odošle do \(AIAPI.endpointHost(AIAPI.provider)) len mená, druhy a veľkosti označených položiek (\(items.count)), nie ich obsah. Kroky nič nemažú ani neprepisujú a vykonajú sa až po kliknutí.")
        let statusRow = NSStackView(views: [spinner, status])
        statusRow.orientation = .horizontal
        statusRow.spacing = 6
        statusRow.alignment = .top

        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
        close.bezelStyle = .rounded
        close.keyEquivalent = "\u{1b}"
        run.title = L("Vykonať označené")
        run.bezelStyle = .rounded
        run.target = self
        run.action = #selector(runTapped)
        run.isEnabled = false
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [spacer, close, run])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        let views: [NSView] = [title, place, hintRow, scroll, statusRow, bottom]
        let m: CGFloat = 18
        var constraints: [NSLayoutConstraint] = []
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            constraints.append(view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m))
            constraints.append(view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m))
        }
        constraints += [
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            place.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4),
            hintRow.topAnchor.constraint(equalTo: place.bottomAnchor, constant: 10),
            scroll.topAnchor.constraint(equalTo: hintRow.bottomAnchor, constant: 10),
            statusRow.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8),
            bottom.topAnchor.constraint(equalTo: statusRow.bottomAnchor, constant: 12),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ]
        NSLayoutConstraint.activate(constraints)
        panel.contentView = content
        panel.initialFirstResponder = hint
    }

    func begin(on window: NSWindow) {
        window.beginSheet(panel, completionHandler: nil)
    }

    /// Na snímku (--dialog-snapshots): vymyslený návrh bez volania AI.
    func preview(_ steps: [AIPlan.Step]) {
        self.steps = steps
        checked = steps.map { _ in true }
        table.reloadData()
        run.isEnabled = true
    }

    @objc private func suggestTapped() {
        guard task == nil, !running else { return }
        suggest.isEnabled = false
        run.isEnabled = false
        spinner.startAnimation(nil)
        status.textColor = .secondaryLabelColor
        status.stringValue = L("Čakám na odpoveď…")
        let wish = String(hint.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        let items = items, other = otherPane
        task = AIAPI.fill(system: "You suggest safe, useful actions for selected files in a file manager.",
                          prompt: AIPlan.prompt(items: items, hint: wish, otherPane: other), schema: AIPlan.schema, starting: { [weak self] on in
            self?.status.stringValue = on ? L("Spúšťam Ollamu…") : L("Čakám na odpoveď…")
        }) { [weak self] result in
            guard let self else { return }
            self.task = nil
            self.spinner.stopAnimation(nil)
            self.suggest.isEnabled = true
            switch result {
            case .success(let object):
                self.steps = AIPlan.steps(object, items: items, otherPane: other)
                self.checked = self.steps.map { _ in true }
                self.table.reloadData()
                self.run.isEnabled = !self.steps.isEmpty
                let summary = AIAPI.visibleOnly(object["summary"] as? String ?? "").prefix(300)
                self.status.stringValue = (summary.isEmpty ? "" : summary + " ")
                    + (self.steps.isEmpty ? L("AI nenavrhla žiadne kroky.") : L("Skontrolujte návrh – odznačené kroky sa nevykonajú."))
            case .failure(let error):
                self.status.textColor = .systemRed
                self.status.stringValue = error is CancellationError ? L("Zastavené.") : error.localizedDescription
            }
        }
    }

    @objc private func runTapped() {
        guard !running else { return }
        let chosen = steps.indices.filter { checked[$0] }.map { steps[$0] }
        guard !chosen.isEmpty else { return }
        running = true
        run.isEnabled = false
        suggest.isEnabled = false
        spinner.startAnimation(nil)
        status.textColor = .secondaryLabelColor
        status.stringValue = L("Vykonávam…")
        let copies = chosen.filter { $0.action == .copyOther }.flatMap { $0.items.map { self.paths[$0] } }
        let local = chosen.filter { $0.action != .copyOther }
        let paths = paths, items = items, folder = folder
        // Ako rýchla akcia v paneli: úloha v Prenosoch (ukončenie appky a vysunutie ju vidia, dá sa zrušiť). Zrušenie
        // zastaví celý návrh: nástroj bežiaceho kroku sa zabije a ďalšie kroky sa nespustia.
        let outcome = PlanOutcome()
        QuickRunner.start(title: L("Rýchla akcia: \((folder as NSString).lastPathComponent)"), folder: folder, work: {
            for step in local {
                try QuickWork.checkCancelled()
                do {
                    try Self.perform(step, paths: paths, folder: folder)
                    outcome.done.append(AIPlan.describe(step, items: items))
                } catch is QuickCancelled {
                    throw QuickCancelled()
                } catch {
                    // Zabitý nástroj po zrušení nie je chyba kroku; ostatné chyby ďalšie kroky nezastavia.
                    try QuickWork.checkCancelled()
                    outcome.failed.append(AIPlan.describe(step, items: items) + " – " + error.localizedDescription)
                }
            }
            // Kopíruje sa len to, čo po miestnych krokoch ešte existuje (zisťuje sa tu, mimo hlavného vlákna).
            outcome.present = copies.filter { FileManager.default.fileExists(atPath: $0) }
            return []
        }) { [weak self] _, wasCancelled in
            guard let self else { return }
            self.running = false
            self.spinner.stopAnimation(nil)
            // Položky sa mohli presunúť či premenovať – nový návrh až po novom otvorení okna.
            self.suggest.isEnabled = false
            self.onChange?()
            var failed = outcome.failed
            var copiesToDo = copies
            if wasCancelled { copiesToDo = [] }
            let present = wasCancelled ? [] : outcome.present
            if !present.isEmpty { self.onCopy?(present) }
            if present.count < copiesToDo.count {
                failed.append(L("Skopírovať do druhého panela: položky sa medzitým presunuli (\(copiesToDo.count - present.count))."))
            }
            self.status.textColor = failed.isEmpty && !wasCancelled ? .secondaryLabelColor : .systemRed
            if wasCancelled {
                self.status.stringValue = L("Zrušené.") + " " + L("Hotovo: \(outcome.done.count) krokov.") + " " + L("Pre nový návrh otvorte okno znova.")
            } else {
                self.status.stringValue = L("Hotovo: \(outcome.done.count + (copies.isEmpty ? 0 : 1)) krokov.") + " " + L("Pre nový návrh otvorte okno znova.")
                    + (copies.isEmpty ? "" : " " + L("Kopírovanie beží v okne Prenosy."))
            }
            if !failed.isEmpty {
                self.status.stringValue += "\n" + L("Nepodarilo sa:") + "\n" + failed.prefix(4).joined(separator: "\n")
            }
            // Po vykonaní sa návrh nedá spustiť znova (položky sa mohli presunúť) – nový návrh treba vypýtať.
            self.steps = []
            self.checked = []
            self.table.reloadData()
        }
    }

    /// Výsledky krokov návrhu zbierané na pozadí (číta ich až hlavné vlákno po skončení úlohy).
    private final class PlanOutcome {
    var present: [String] = []
        var done: [String] = []
        var failed: [String] = []
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Jeden krok: nové súbory vedľa pôvodných, presun len do nového (alebo existujúceho skutočného) priečinka,
    /// nič sa neprepíše.
    static func perform(_ step: AIPlan.Step, paths: [String], folder: String) throws {
        let chosen = step.items.map { paths[$0] }
        let fm = FileManager.default
        switch step.action {
        case .zip: _ = try QuickActions.pack(chosen)
        case .pdf: _ = try QuickActions.makePDF(chosen)
        case .jpeg: _ = try QuickActions.convert(chosen, to: .jpeg)
        case .png: _ = try QuickActions.convert(chosen, to: .png)
        case .ocr: _ = try QuickActions.recognizeText(chosen)
        case .checksum:
            var lines: [(hash: String, name: String)] = []
            for path in chosen {
                guard let hash = Checksum.file(path, .sha256) else { throw Failure(message: L("Súbor sa nedá prečítať: \((path as NSString).lastPathComponent)")) }
                lines.append((hash, (path as NSString).lastPathComponent))
            }
            let target = QuickActions.freePath(folder: folder, base: "SHA256SUMS", ext: "txt")
            try Data(Checksum.format(lines).utf8).write(to: URL(fileURLWithPath: target), options: .withoutOverwriting)
        case .folder:
            guard let name = AIPlan.safeName(step.name) else { throw Failure(message: L("Neplatné meno priečinka.")) }
            let directory = (folder as NSString).appendingPathComponent(name)
            // Len NOVÝ priečinok (tak to krok aj hovorí); existujúci, odkaz či súbor toho mena sa nepoužije.
            if (try? fm.attributesOfItem(atPath: directory)) != nil {
                throw Failure(message: L("„\(name)“ už existuje – zvoľte iné meno alebo položky presuňte ručne."))
            }
            try fm.createDirectory(atPath: directory, withIntermediateDirectories: false)
            for path in chosen {
                let target = (directory as NSString).appendingPathComponent((path as NSString).lastPathComponent)
                guard (try? fm.attributesOfItem(atPath: target)) == nil else { throw Failure(message: L("V priečinku „\(name)“ už je „\((path as NSString).lastPathComponent)“.")) }
                try fm.moveItem(atPath: path, toPath: target)
            }
        case .rename:
            guard let source = chosen.first, let name = AIPlan.safeName(step.name) else { throw Failure(message: L("Neplatné meno.")) }
            let target = (folder as NSString).appendingPathComponent(name)
            guard (try? fm.attributesOfItem(atPath: target)) == nil else { throw Failure(message: L("„\(name)“ už existuje.")) }
            try fm.moveItem(atPath: source, toPath: target)
        case .copyOther:
            break
        }
    }

    @objc private func closeTapped() {
        task?.cancel()
        panel.sheetParent?.endSheet(panel)
    }

    // MARK: - Tabuľka

    func numberOfRows(in tableView: NSTableView) -> Int { steps.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let id = tableColumn?.identifier.rawValue, steps.indices.contains(row) else { return nil }
        if id == "check" {
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggled(_:)))
            box.state = checked[row] ? .on : .off
            box.tag = row
            box.isEnabled = !running
            return box
        }
        let text = id == "step" ? AIPlan.describe(steps[row], items: items) : steps[row].why
        let field = NSTextField(labelWithString: text)
        field.lineBreakMode = .byTruncatingTail
        field.toolTip = text
        return field
    }

    @objc private func toggled(_ sender: NSButton) {
        guard checked.indices.contains(sender.tag) else { return }
        checked[sender.tag] = sender.state == .on
        run.isEnabled = !running && checked.contains(true)
    }
}
#endif
