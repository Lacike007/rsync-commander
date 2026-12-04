import AppKit

/// Okno na usporiadanie obľúbených: poradie (vlastné alebo abecedné), premenovanie, odobratie.
/// Priečinky a servery sú dve samostatné skupiny a položka sa posúva len v rámci svojej.
final class FavoritesEditor: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private enum Row {
        case header(String)
        case item(String)
    }

    private let panel: NSWindow
    private let table = NSTableView()
    private let sort = NSSegmentedControl(labels: [L("Vlastné poradie"), L("Podľa abecedy")], trackingMode: .selectOne,
                                          target: nil, action: nil)
    private let up = NSButton()
    private let down = NSButton()
    private let rename = NSButton()
    private let remove = NSButton()
    private var rows: [Row] = []
    private weak var parent: NSWindow?

    override init() {
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
                         styleMask: [.titled], backing: .buffered, defer: false)
        super.init()

        let title = NSTextField(labelWithString: L("Usporiadať obľúbené"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)

        sort.target = self
        sort.action = #selector(sortChanged)
        sort.selectedSegment = Preferences.favoritesAlphabetical ? 1 : 0

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 22
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = false
        table.target = self
        table.doubleAction = #selector(renameTapped)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        func configure(_ button: NSButton, title: String? = nil, symbol: String? = nil, _ action: Selector, tip: String) {
            if let symbol { button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip) }
            if let title { button.title = title }
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
            button.toolTip = tip
        }
        configure(up, symbol: "chevron.up", #selector(moveUp), tip: L("Posunúť vyššie"))
        configure(down, symbol: "chevron.down", #selector(moveDown), tip: L("Posunúť nižšie"))
        configure(rename, title: L("Premenovať…"), #selector(renameTapped), tip: L("Zmení názov v zozname, nie priečinok"))
        configure(remove, title: L("Odobrať"), #selector(removeTapped), tip: L("Odoberie položku z obľúbených"))
        let reset = NSButton(title: L("Obnoviť predvolené…"), target: self, action: #selector(resetTapped))
        reset.bezelStyle = .rounded
        let done = NSButton(title: L("Hotovo"), target: self, action: #selector(doneTapped))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"

        let spacer1 = NSView()
        spacer1.setContentHuggingPriority(.init(1), for: .horizontal)
        let actions = NSStackView(views: [up, down, rename, remove, spacer1])
        actions.orientation = .horizontal
        actions.spacing = 8
        let spacer2 = NSView()
        spacer2.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [reset, spacer2, done])
        bottom.orientation = .horizontal

        let content = NSView()
        for view in [title, sort, scroll, actions, bottom] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let m: CGFloat = 18
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            title.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            sort.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 10),
            sort.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            scroll.topAnchor.constraint(equalTo: sort.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
            actions.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8),
            actions.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            actions.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
            bottom.topAnchor.constraint(equalTo: actions.bottomAnchor, constant: 16),
            bottom.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            bottom.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ])
        panel.contentView = content
        reload(select: nil)
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    // MARK: - Dáta

    private func reload(select path: String?) {
        let groups = Preferences.orderedFavorites()
        rows = []
        if !groups.folders.isEmpty {
            rows.append(.header(L("Priečinky")))
            rows += groups.folders.map { Row.item($0) }
        }
        if !groups.servers.isEmpty {
            rows.append(.header(L("Servery")))
            rows += groups.servers.map { Row.item($0) }
        }
        table.reloadData()
        if let path, let index = rows.firstIndex(where: { if case .item(let p) = $0 { return p == path }; return false }) {
            table.selectRowIndexes([index], byExtendingSelection: false)
            table.scrollRowToVisible(index)
        }
        updateButtons()
    }

    private var selectedPath: String? {
        let row = table.selectedRow
        guard row >= 0, row < rows.count, case .item(let path) = rows[row] else { return nil }
        return path
    }

    /// Skupina (priečinky alebo servery), do ktorej položka patrí, v uloženom poradí.
    private func group(of path: String) -> [String] {
        let remote = RsyncCommand.isRemote(path)
        return Preferences.favorites.filter { RsyncCommand.isRemote($0) == remote }
    }

    private func updateButtons() {
        let path = selectedPath
        let manual = !Preferences.favoritesAlphabetical
        var canUp = false
        var canDown = false
        if manual, let path {
            let members = group(of: path)
            if let index = members.firstIndex(of: path) {
                canUp = index > 0
                canDown = index < members.count - 1
            }
        }
        up.isEnabled = canUp
        down.isEnabled = canDown
        rename.isEnabled = path != nil
        remove.isEnabled = path != nil
    }

    // MARK: - Akcie

    @objc private func sortChanged() {
        Preferences.favoritesAlphabetical = sort.selectedSegment == 1
        reload(select: selectedPath)
    }

    private func move(by offset: Int) {
        guard let path = selectedPath else { return }
        let members = group(of: path)
        guard let index = members.firstIndex(of: path), members.indices.contains(index + offset) else { return }
        let neighbour = members[index + offset]
        var favorites = Preferences.favorites
        guard let a = favorites.firstIndex(of: path), let b = favorites.firstIndex(of: neighbour) else { return }
        favorites.swapAt(a, b)
        Preferences.favorites = favorites
        reload(select: path)
    }

    @objc private func moveUp() { move(by: -1) }
    @objc private func moveDown() { move(by: 1) }

    @objc private func renameTapped() {
        guard let path = selectedPath else { return }
        let alert = NSAlert()
        alert.messageText = L("Premenovať obľúbenú položku")
        alert.informativeText = L("\(path)\n\nMení sa len názov v zozname obľúbených, nie priečinok. Prázdny názov vráti pôvodný.")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.stringValue = Preferences.favoriteNames[path] ?? Preferences.shortName(path)
        alert.accessoryView = field
        alert.addButton(withTitle: L("Premenovať"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            var names = Preferences.favoriteNames
            names[path] = name.isEmpty ? nil : name
            Preferences.favoriteNames = names
            self?.reload(select: path)
        }
    }

    @objc private func removeTapped() {
        guard let path = selectedPath else { return }
        Preferences.favorites.removeAll { $0 == path }
        var names = Preferences.favoriteNames
        names[path] = nil
        Preferences.favoriteNames = names
        reload(select: nil)
    }

    @objc private func resetTapped() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Obnoviť predvolené obľúbené?")
        alert.informativeText = L("V zozname ostane len Domov, Plocha, Dokumenty a Stiahnuté. Všetky ostatné priečinky aj servery sa z obľúbených odoberú.")
        alert.addButton(withTitle: L("Obnoviť predvolené"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            Preferences.resetFavorites()
            self?.reload(select: nil)
        }
    }

    @objc private func doneTapped() {
        parent?.endSheet(panel)
    }

    // MARK: - Tabuľka

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .header = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .item = rows[row] { return true }
        return false
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        switch rows[row] {
        case .header(let text):
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            return label
        case .item(let path):
            let cell = NSTableCellView()
            let image = NSImageView()
            if RsyncCommand.isRemote(path) {
                image.image = NSImage(systemSymbolName: "network", accessibilityDescription: nil)
            } else {
                image.image = NSWorkspace.shared.icon(forFile: path)
            }
            let text = NSTextField(labelWithString: Preferences.favoriteTitle(path))
            text.lineBreakMode = .byTruncatingMiddle
            text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            for view in [image, text] as [NSView] {
                view.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(view)
            }
            cell.imageView = image
            cell.textField = text
            cell.toolTip = path
            NSLayoutConstraint.activate([
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 16),
                image.heightAnchor.constraint(equalToConstant: 16),
                text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
                text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }
    }
}
