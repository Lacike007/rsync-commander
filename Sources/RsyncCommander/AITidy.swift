// Len macOS: okno potrebuje AppKit.
#if canImport(AppKit)
import AppKit

/// Roztriedenie priečinka cez AI: AI dostane len názvy súborov (nie obsah) a navrhne podpriečinky.
/// Návrh je vidno v tabuľke, dá sa upraviť a odznačiť; presúva sa až po kliknutí, nič sa neprepíše
/// a kým je okno otvorené, presun sa dá vrátiť späť.
final class TidyController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    static let limit = 300

    private struct Row {
        let name: String
        var folder: String
        var checked: Bool
    }

    let panel: NSWindow   // aj pre --dialog-snapshots
    private let table = NSTableView()
    private let hint = NSTextField(string: "")
    private let status = NSTextField(wrappingLabelWithString: "")
    private let spinner = StackSpinner()
    private let suggest = NSButton()
    private let move = NSButton()
    private let undo = NSButton()
    private weak var parent: NSWindow?
    private let folder: String
    private var rows: [Row] = []
    private var task: AITask?
    /// Vykonané presuny (odkiaľ, kam) a priečinky, ktoré appka vytvorila – pre „Vrátiť späť“.
    private var done: [(from: String, to: String)] = []
    private var created: [String] = []
    var onChange: (() -> Void)?

    /// Súbory priamo v priečinku (bez skrytých, bez podpriečinkov), najviac `limit`.
    static func files(in folder: String, showHidden: Bool) -> (names: [String], more: Bool) {
        let url = URL(fileURLWithPath: folder, isDirectory: true)
        let items = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isRegularFileKey],
                                                                  options: showHidden ? [] : [.skipsHiddenFiles])) ?? []
        let names = items.filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }
            .map(\.lastPathComponent).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        return (Array(names.prefix(limit)), names.count > limit)
    }

    init(folder: String, showHidden: Bool) {
        self.folder = folder
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 720, height: 520),
                         styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.minSize = NSSize(width: 560, height: 360)
        let found = Self.files(in: folder, showHidden: showHidden)
        rows = found.names.map { Row(name: $0, folder: "", checked: false) }

        let title = NSTextField(labelWithString: L("Roztriediť priečinok (AI)"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let place = NSTextField(labelWithString: folder)
        place.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        place.textColor = .secondaryLabelColor
        place.lineBreakMode = .byTruncatingMiddle
        place.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        hint.placeholderString = L("Pokyny (nepovinné) – napr. faktúry podľa roku, fotky zvlášť")
        hint.cell?.wraps = false
        hint.cell?.isScrollable = true
        suggest.title = L("Navrhnúť")
        suggest.bezelStyle = .rounded
        suggest.target = self
        suggest.action = #selector(suggestTapped)
        suggest.isEnabled = !rows.isEmpty
        let hintRow = NSStackView(views: [hint, suggest])
        hintRow.orientation = .horizontal
        hintRow.spacing = 8

        for (id, heading, width) in [("check", "", 24.0), ("name", L("Súbor"), 340.0), ("folder", L("Presunúť do"), 260.0)] {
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
        let host = AIAPI.endpointHost(AIAPI.provider)
        status.stringValue = rows.isEmpty ? L("V priečinku nie sú žiadne súbory.")
            : L("Navrhnúť odošle len názvy týchto súborov (\(rows.count)) do \(host), nie ich obsah.")
            + (found.more ? " " + L("Priečinok má viac súborov – berie sa prvých \(Self.limit).") : "")
        let statusRow = NSStackView(views: [spinner, status])
        statusRow.orientation = .horizontal
        statusRow.spacing = 6
        statusRow.alignment = .top

        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
        close.bezelStyle = .rounded
        close.keyEquivalent = "\u{1b}"
        undo.title = L("Vrátiť späť")
        undo.bezelStyle = .rounded
        undo.target = self
        undo.action = #selector(undoTapped)
        undo.isHidden = true
        move.title = L("Presunúť označené")
        move.bezelStyle = .rounded
        move.target = self
        move.action = #selector(moveTapped)
        move.isEnabled = false
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [spacer, close, undo, move])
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
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    private func refreshButtons() {
        move.isEnabled = done.isEmpty && rows.contains { $0.checked && AIAPI.tidyFolder($0.folder) != nil }
    }

    @objc private func suggestTapped() {
        guard task == nil, !rows.isEmpty else { return }
        let names = rows.map(\.name)
        suggest.isEnabled = false
        spinner.startAnimation(nil)
        status.textColor = .secondaryLabelColor
        status.stringValue = L("Čakám na odpoveď…")
        let wishes = String(hint.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        task = AIAPI.fill(system: "You organize files into folders for a file manager.",
                          prompt: AIAPI.tidyPrompt(names: names, hint: wishes), schema: AIAPI.tidySchema, starting: { [weak self] on in
            self?.status.stringValue = on ? L("Spúšťam Ollamu…") : L("Čakám na odpoveď…")
        }) { [weak self] result in
            guard let self else { return }
            self.task = nil
            self.spinner.stopAnimation(nil)
            self.suggest.isEnabled = self.done.isEmpty
            switch result {
            case .success(let object):
                let moves = AIAPI.tidyResults(object, names: names)
                for index in self.rows.indices {
                    self.rows[index].folder = moves[index] ?? ""
                    self.rows[index].checked = moves[index] != nil
                }
                self.table.reloadData()
                self.refreshButtons()
                self.status.stringValue = moves.isEmpty ? L("AI nenavrhla žiadne presuny.")
                    : L("Návrh: \(moves.count) súborov do \(Set(moves.values).count) priečinkov. Skontrolujte ho – stĺpec „Presunúť do“ sa dá upraviť, odznačené ostanú na mieste.")
            case .failure(let error):
                self.status.textColor = .systemRed
                self.status.stringValue = error is CancellationError ? L("Zastavené.") : error.localizedDescription
            }
        }
    }

    @objc private func moveTapped() {
        let fm = FileManager.default
        var failures: [String] = []
        for row in rows where row.checked {
            guard let target = AIAPI.tidyFolder(row.folder) else { continue }
            let directory = (folder as NSString).appendingPathComponent(target)
            let source = (folder as NSString).appendingPathComponent(row.name)
            let destination = (directory as NSString).appendingPathComponent(row.name)
            do {
                // Každá úroveň musí byť skutočný priečinok (nie odkaz, ktorý by viedol mimo); chýbajúce sa vytvoria
                // a zapamätajú (Fotky aj Fotky/2024).
                var level = folder
                for part in target.split(separator: "/") {
                    level = (level as NSString).appendingPathComponent(String(part))
                    if let type = (try? fm.attributesOfItem(atPath: level))?[.type] as? FileAttributeType {
                        guard type == .typeDirectory else { throw CocoaError(.fileWriteFileExists) }
                    } else {
                        try fm.createDirectory(atPath: level, withIntermediateDirectories: false)
                        created.append(level)
                    }
                }
                let root = URL(fileURLWithPath: folder).resolvingSymlinksInPath().path
                guard URL(fileURLWithPath: directory).resolvingSymlinksInPath().path.hasPrefix(root.hasSuffix("/") ? root : root + "/") else {
                    throw CocoaError(.fileWriteNoPermission)
                }
                // Nič sa neprepíše: rovnaký názov v cieli = súbor ostane na mieste.
                if fm.fileExists(atPath: destination) { throw CocoaError(.fileWriteFileExists) }
                try fm.moveItem(atPath: source, toPath: destination)
                done.append((source, destination))
            } catch {
                failures.append("\(row.name): \(error.localizedDescription)")
            }
        }
        onChange?()
        move.isEnabled = false
        suggest.isEnabled = false
        undo.isHidden = done.isEmpty
        status.textColor = failures.isEmpty ? .systemGreen : .systemOrange
        status.stringValue = L("Presunuté: \(done.count).") + (failures.isEmpty ? " " + L("Kým je okno otvorené, dá sa to vrátiť späť.")
            : " " + L("Nepresunuté: \(failures.count)") + " – " + failures.prefix(3).joined(separator: "; "))
    }

    @objc private func undoTapped() {
        let fm = FileManager.default
        var failed = 0
        for move in done.reversed() {
            if fm.fileExists(atPath: move.from) || (try? fm.moveItem(atPath: move.to, toPath: move.from)) == nil { failed += 1 }
        }
        // Vytvorené priečinky sa zmažú len prázdne (od najhlbšieho).
        for directory in created.reversed() where ((try? fm.contentsOfDirectory(atPath: directory)) ?? ["?"]).isEmpty {
            try? fm.removeItem(atPath: directory)
        }
        done = []
        created = []
        undo.isHidden = true
        suggest.isEnabled = true
        refreshButtons()
        onChange?()
        status.textColor = failed == 0 ? .secondaryLabelColor : .systemOrange
        status.stringValue = failed == 0 ? L("Vrátené späť.") : L("Vrátené späť, okrem \(failed) súborov (na pôvodnom mieste je už iný súbor).")
    }

    @objc private func closeTapped() {
        task?.cancel()
        parent?.endSheet(panel)
    }

    // MARK: Tabuľka

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < rows.count, let id = tableColumn?.identifier.rawValue else { return nil }
        let item = rows[row]
        switch id {
        case "check":
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(checkToggled(_:)))
            box.state = item.checked ? .on : .off
            box.tag = row
            box.isEnabled = done.isEmpty
            return box
        case "name":
            let label = NSTextField(labelWithString: item.name)
            label.lineBreakMode = .byTruncatingMiddle
            label.toolTip = item.name
            return label
        default:
            let field = NSTextField(string: item.folder)
            field.isBordered = false
            field.drawsBackground = false
            field.placeholderString = "—"
            field.tag = row
            field.delegate = self
            field.isEditable = done.isEmpty
            field.cell?.isScrollable = true
            field.textColor = item.folder.isEmpty || AIAPI.tidyFolder(item.folder) != nil ? .labelColor : .systemRed
            return field
        }
    }

    @objc private func checkToggled(_ sender: NSButton) {
        guard sender.tag < rows.count else { return }
        rows[sender.tag].checked = sender.state == .on
        refreshButtons()
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField, field.tag < rows.count else { return }
        rows[field.tag].folder = field.stringValue
        rows[field.tag].checked = AIAPI.tidyFolder(field.stringValue) != nil
        field.textColor = field.stringValue.isEmpty || AIAPI.tidyFolder(field.stringValue) != nil ? .labelColor : .systemRed
        if let box = table.view(atColumn: 0, row: field.tag, makeIfNecessary: false) as? NSButton {
            box.state = rows[field.tag].checked ? .on : .off
        }
        refreshButtons()
    }
}
#endif
