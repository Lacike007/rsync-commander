// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit
import UniformTypeIdentifiers

/// Okno na úpravu obľúbených: poradie (vlastné alebo abecedné), úprava položky, odobratie.
/// Priečinky a servery sú dve samostatné skupiny a položka sa posúva len v rámci svojej.
final class FavoritesEditor: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private enum Row {
        case header(String)
        case item(String)
    }

    let panel: NSWindow   // aj pre --dialog-snapshots
    private let table = NSTableView()
    private let sort = NSSegmentedControl(labels: [L("Vlastné poradie"), L("Podľa abecedy")], trackingMode: .selectOne,
                                          target: nil, action: nil)
    private let up = NSButton()
    private let down = NSButton()
    private let rename = NSButton()
    private let remove = NSButton()
    private var rows: [Row] = []
    private weak var parent: NSWindow?
    private weak var chooserField: NSTextField?

    /// Rozpísané údaje položky tak, ako sú vo formulári.
    private struct Draft {
        var name = ""
        var server = ""
        var user = ""
        var port = ""
        var key = ""
        var folder = ""
        var color = 0
        var icon = ""
    }

    override init() {
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 420),
                         styleMask: [.titled], backing: .buffered, defer: false)
        super.init()

        let title = NSTextField(labelWithString: L("Upraviť obľúbené"))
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
        table.doubleAction = #selector(editTapped)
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
        configure(rename, title: L("Upraviť…"), #selector(editTapped),
                  tip: L("Zmení názov, priečinok, a pri serveri aj adresu, používateľa, port a kľúč"))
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
        let export = NSButton(title: L("Exportovať…"), target: self, action: #selector(exportTapped))
        export.bezelStyle = .rounded
        export.toolTip = L("Uloží obľúbené priečinky a servery do súboru zašifrovaného heslom")
        let importing = NSButton(title: L("Importovať…"), target: self, action: #selector(importTapped))
        importing.bezelStyle = .rounded
        importing.toolTip = L("Pridá obľúbené zo súboru, ktorý vznikol cez Exportovať… (vypýta si heslo)")
        let bottom = NSStackView(views: [reset, export, importing, spacer2, done])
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

    @objc private func editTapped() {
        guard let path = selectedPath else { return }
        edit(path, draft: nil)
    }

    private func draft(for path: String) -> Draft {
        var draft = Draft()
        draft.name = Preferences.favoriteNames[path] ?? ""
        draft.color = Preferences.favoriteColors[path] ?? 0
        draft.icon = Preferences.favoriteIcons[path] ?? ""
        if let remote = RemoteLocation(path) {
            let parts = remote.host.split(separator: "@", maxSplits: 1).map(String.init)
            draft.server = parts.last ?? remote.host
            if parts.count == 2 { draft.user = parts[0] }
            if let port = SSH.port(for: remote.host) { draft.port = "\(port)" }
            draft.key = SSH.keyFile(for: remote.host) ?? ""
            draft.folder = remote.path
        } else if RsyncCommand.isRemote(path) {
            draft.folder = path
        } else {
            draft.folder = (path as NSString).abbreviatingWithTildeInPath
        }
        return draft
    }

    /// Formulár na úpravu jednej položky. `draft` nesie rozpísané hodnoty, keď sa formulár
    /// otvára znova po chybe.
    private func edit(_ path: String, draft: Draft?) {
        let values = draft ?? self.draft(for: path)
        let ssh = RemoteLocation(path) != nil
        let local = !RsyncCommand.isRemote(path)

        let alert = NSAlert()
        alert.messageText = L("Upraviť obľúbenú položku")
        alert.informativeText = ssh
            ? L("Port a kľúčový súbor patria k serveru a používateľovi – platia pre všetky obľúbené položky na ňom. Na serveri sa nič nemení.")
            : L("Mení sa len položka v obľúbených, nie priečinok na disku.")

        let name = NSTextField(string: values.name)
        name.placeholderString = ssh ? L("Názov v obľúbených (nepovinné)") : Preferences.shortName(path)
        let server = NSTextField(string: values.server)
        server.placeholderString = "server.example.com"
        let user = NSTextField(string: values.user)
        user.placeholderString = NSUserName()
        let port = NSTextField(string: values.port)
        port.placeholderString = "22"
        let key = NSTextField(string: values.key)
        key.placeholderString = L("nepovinné – napr. ~/.ssh/id_ed25519")
        let folder = NSTextField(string: values.folder)
        if ssh { folder.placeholderString = L("/var/www  (prázdne = domovský priečinok)") }

        func label(_ text: String) -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.alignment = .right
            return field
        }
        func withChooser(_ field: NSTextField, _ action: Selector) -> NSStackView {
            let button = NSButton(title: L("Vybrať…"), target: self, action: action)
            button.bezelStyle = .rounded
            let row = NSStackView(views: [field, button])
            row.orientation = .horizontal
            row.spacing = 6
            return row
        }

        var gridRows: [[NSView]] = [[label(L("Názov:")), name]]
        if ssh {
            chooserField = key
            gridRows += [
                [label("Server:"), server],
                [label(L("Používateľ:")), user],
                [label("Port:"), port],
                [label(L("Kľúčový súbor:")), withChooser(key, #selector(chooseKeyFile))],
                [label(L("Priečinok:")), folder],
            ]
        } else if local {
            chooserField = folder
            gridRows.append([label(L("Priečinok:")), withChooser(folder, #selector(chooseFolder))])
        } else {
            gridRows.append([label(L("Adresa:")), folder])
        }
        // Značka ako vo Finderi: farba a voliteľne vlastná ikona (emoji).
        let color = NSPopUpButton()
        color.addItem(withTitle: L("Bez farby"))
        for mark in FavoriteMark.colors {
            color.addItem(withTitle: mark.title)
            color.lastItem?.image = FavoriteMark.dot(mark.color)
        }
        color.selectItem(at: FavoriteMark.colors.indices.contains(values.color - 1) ? values.color : 0)
        let icon = NSTextField(string: values.icon)
        icon.placeholderString = L("pôvodná")
        icon.alignment = .center
        icon.toolTip = L("Kliknite na ikonu v palete alebo napíšte vlastný znak (⌃⌘medzerník otvorí všetky emoji). Prázdne pole = pôvodná ikona.")
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        let palette = IconPalette(field: icon)
        let iconRow = NSStackView(views: [icon, palette.clear])
        iconRow.orientation = .horizontal
        iconRow.spacing = 6
        let iconColumn = NSStackView(views: [palette, iconRow])
        iconColumn.orientation = .vertical
        iconColumn.alignment = .leading
        iconColumn.spacing = 6
        let iconLabel = label(L("Ikona:"))
        gridRows += [[label(L("Farba:")), color], [iconLabel, iconColumn]]

        let grid = NSGridView(views: gridRows)
        grid.cell(for: color)?.xPlacement = .leading
        grid.cell(for: iconColumn)?.xPlacement = .leading
        grid.cell(for: iconLabel)?.yPlacement = .top
        grid.cell(for: iconLabel)?.rowAlignment = .none
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        name.widthAnchor.constraint(equalToConstant: 320).isActive = true
        if ssh {
            port.widthAnchor.constraint(equalToConstant: 70).isActive = true
            grid.cell(for: port)?.xPlacement = .leading
        }
        grid.setFrameSize(grid.fittingSize)
        alert.accessoryView = grid
        alert.addButton(withTitle: L("Uložiť"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = name

        alert.beginKeyedSheet(for: panel) { [weak self] response in
            guard let self else { return }
            self.chooserField = nil
            guard response == .alertFirstButtonReturn else { return }
            func trimmed(_ field: NSTextField) -> String { field.stringValue.trimmingCharacters(in: .whitespaces) }
            let entered = Draft(name: trimmed(name), server: trimmed(server), user: trimmed(user),
                                port: trimmed(port), key: trimmed(key), folder: trimmed(folder),
                                color: color.indexOfSelectedItem, icon: FavoriteMark.icon(from: icon.stringValue))
            // Okno s chybou sa môže ukázať až po zatvorení formulára.
            DispatchQueue.main.async { self.apply(entered, to: path) }
        }
    }

    private func apply(_ entered: Draft, to path: String) {
        func fail(_ title: String, _ text: String) {
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            alert.addButton(withTitle: "OK")
            alert.beginKeyedSheet(for: panel) { [weak self] _ in
                DispatchQueue.main.async { self?.edit(path, draft: entered) }
            }
        }

        var location: String
        if let old = RemoteLocation(path) {
            var host = entered.server
            var login = entered.user
            // Server sa dá napísať aj ako user@server.
            if login.isEmpty, let at = host.firstIndex(of: "@") {
                login = String(host[..<at])
                host = String(host[host.index(after: at)...])
            }
            guard !host.isEmpty, !host.contains(":"), !host.contains("/"), !host.contains(" "),
                  !host.hasPrefix("-"), !login.hasPrefix("-"),
                  !login.contains(where: { ":/@ ".contains($0) }) else {
                fail(L("Neplatný server alebo používateľ"),
                     L("Zadajte názov alebo adresu servera, napr. server.example.com, a meno používateľa bez medzier."))
                return
            }
            var portNumber: Int?
            if !entered.port.isEmpty {
                guard let number = Int(entered.port), (1...65535).contains(number) else {
                    fail(L("Neplatný port"), L("Port je číslo od 1 do 65535. Prázdne pole znamená 22."))
                    return
                }
                portNumber = number
            }
            if !entered.key.isEmpty {
                if SSH.isPuTTYKey(entered.key) {
                    fail(L("Kľúč je vo formáte PuTTY (.ppk)"),
                         L("ssh v macOS tento formát nevie čítať. Preveďte ho na formát OpenSSH:\n\nbrew install putty\nputtygen kluc.ppk -O private-openssh -o ~/.ssh/kluc\n\na potom vyberte prevedený súbor."))
                    return
                }
                if !FileManager.default.fileExists(atPath: (entered.key as NSString).expandingTildeInPath) {
                    fail(L("Kľúčový súbor sa nenašiel"), entered.key)
                    return
                }
            }
            let target = login.isEmpty ? host : "\(login)@\(host)"
            let raw = "\(target):\(entered.folder)"
            guard let remote = RemoteLocation(raw) else {
                fail(L("Neplatný server alebo používateľ"), raw)
                return
            }
            location = remote.full
            if location != path, Preferences.favorites.contains(location) {
                fail(L("Taká položka už v obľúbených je"), location)
                return
            }
            SSH.setPort(portNumber, for: target)
            SSH.setKeyFile(entered.key.isEmpty ? nil : entered.key, for: target)
            // Nastavenia starého servera upraceme, ak naň už nič neukazuje.
            if old.host != target,
               !Preferences.favorites.contains(where: { $0 != path && RemoteLocation($0)?.host == old.host }) {
                SSH.setPort(nil, for: old.host)
                SSH.setKeyFile(nil, for: old.host)
            }
        } else {
            guard !entered.folder.isEmpty else {
                fail(L("Chýba priečinok"), L("Zadajte cestu k priečinku alebo ho vyberte tlačidlom Vybrať…"))
                return
            }
            guard !CloudAddress.isCloud(entered.folder.trimmingCharacters(in: .whitespaces)) else {
                fail(L("Cloud sa do obľúbených nepridáva"), L("Otvorte ho cez položku Cloudové úložisko… v menu."))
                return
            }
            if RsyncCommand.isRemote(path) {
                location = entered.folder
                guard RsyncCommand.isRemote(location) else {
                    fail(L("Neplatná adresa"), location)
                    return
                }
            } else {
                location = ((entered.folder as NSString).expandingTildeInPath as NSString).standardizingPath
                // Priečinok môže ležať na disku, ktorý neodpovedá: pýta sa mimo hlavného vlákna.
                let chosen = location
                let failed = { fail(L("Priečinok sa nenašiel"), chosen) }
                FileWork.run("favorite:" + chosen, abandon: true, { () -> Bool in
                    var isDirectory: ObjCBool = false
                    return chosen.hasPrefix("/") && FileManager.default.fileExists(atPath: chosen, isDirectory: &isDirectory)
                        && isDirectory.boolValue
                }, silent: {
                    fail(L("Disk neodpovedá"), chosen)
                }, done: { [weak self] exists in
                    guard let self else { return }
                    guard exists else { return failed() }
                    if chosen != path, Preferences.favorites.contains(chosen) {
                        fail(L("Taká položka už v obľúbených je"), chosen)
                        return
                    }
                    self.store(entered, location: chosen, for: path)
                })
                return
            }
            if location != path, Preferences.favorites.contains(location) {
                fail(L("Taká položka už v obľúbených je"), location)
                return
            }
        }

        store(entered, location: location, for: path)
    }

    private func store(_ entered: Draft, location: String, for path: String) {
        var favorites = Preferences.favorites
        if let index = favorites.firstIndex(of: path) { favorites[index] = location }
        Preferences.favorites = favorites
        var names = Preferences.favoriteNames
        names[path] = nil
        names[location] = entered.name.isEmpty ? nil : entered.name
        Preferences.favoriteNames = names
        Preferences.setFavoriteMark(location, from: path, color: entered.color, icon: entered.icon)
        reload(select: location)
    }

    @objc private func chooseKeyFile() {
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = false
        open.showsHiddenFiles = true
        open.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        open.message = L("Vyberte súbor so súkromným kľúčom (nie .pub)")
        open.prompt = L("Vybrať")
        if open.runModal() == .OK, let url = open.url {
            chooserField?.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }

    @objc private func chooseFolder() {
        let open = NSOpenPanel()
        open.canChooseFiles = false
        open.canChooseDirectories = true
        open.canCreateDirectories = true
        let current = (chooserField?.stringValue ?? "") as NSString
        if current.length > 0 { open.directoryURL = URL(fileURLWithPath: current.expandingTildeInPath) }
        open.prompt = L("Vybrať")
        if open.runModal() == .OK, let url = open.url {
            chooserField?.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }

    @objc private func removeTapped() {
        guard let path = selectedPath else { return }
        Preferences.favorites.removeAll { $0 == path }
        var names = Preferences.favoriteNames
        names[path] = nil
        Preferences.favoriteNames = names
        Preferences.setFavoriteMark(nil, from: path)
        reload(select: nil)
    }

    @objc private func exportTapped() {
        FavoritesTransfer.runExport()
    }

    @objc private func importTapped() {
        if FavoritesTransfer.runImport() { reload(select: nil) }
    }

    @objc private func resetTapped() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Obnoviť predvolené obľúbené?")
        alert.informativeText = L("V zozname ostane len Domov, Plocha, Dokumenty a Stiahnuté. Všetky ostatné priečinky aj servery sa z obľúbených odoberú.")
        alert.addButton(withTitle: L("Obnoviť predvolené"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.beginKeyedSheet(for: panel) { [weak self] response in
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
            let base = RsyncCommand.isRemote(path)
                ? NSImage(systemSymbolName: "network", accessibilityDescription: nil)
                : (PathProbe.isOutside(path) ? VolumeList.shared.icon(path) ?? NSWorkspace.shared.icon(for: .folder)
                   : NSWorkspace.shared.icon(forFile: path))
            image.image = FavoriteMark.image(for: path, base: base)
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

/// Paleta hotových ikon obľúbenej položky. Kliknutie zapíše znak do poľa vedľa; pole ostáva
/// zdrojom pravdy, takže doň možno napísať aj znak, ktorý v palete nie je.
final class IconPalette: NSView, NSTextFieldDelegate {
    private static let columns = 10
    private static let side: CGFloat = 28

    private weak var field: NSTextField?
    private var buttons: [NSButton] = []
    let clear = NSButton(title: "", target: nil, action: nil)

    init(field: NSTextField) {
        self.field = field
        let rows = (FavoriteMark.icons.count + Self.columns - 1) / Self.columns
        super.init(frame: NSRect(x: 0, y: 0, width: CGFloat(Self.columns) * Self.side, height: CGFloat(rows) * Self.side))
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: frame.width).isActive = true
        heightAnchor.constraint(equalToConstant: frame.height).isActive = true

        for (index, icon) in FavoriteMark.icons.enumerated() {
            let button = NSButton(image: FavoriteMark.glyph(icon, side: 22), target: self, action: #selector(pick(_:)))
            button.tag = index
            button.isBordered = false
            button.imagePosition = .imageOnly
            button.wantsLayer = true
            button.layer?.cornerRadius = 6
            button.setAccessibilityLabel(icon)
            button.frame = NSRect(x: CGFloat(index % Self.columns) * Self.side,
                                  y: frame.height - CGFloat(index / Self.columns + 1) * Self.side,
                                  width: Self.side, height: Self.side)
            addSubview(button)
            buttons.append(button)
        }
        clear.title = L("Pôvodná ikona")
        clear.bezelStyle = .rounded
        clear.controlSize = .small
        clear.target = self
        clear.action = #selector(reset)
        field.delegate = self
        refresh()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func pick(_ sender: NSButton) {
        field?.stringValue = FavoriteMark.icons[sender.tag]
        refresh()
    }

    @objc private func reset() {
        field?.stringValue = ""
        refresh()
    }

    func controlTextDidChange(_ notification: Notification) { refresh() }

    /// Zvýrazní ikonu, ktorá je práve v poli.
    private func refresh() {
        let current = FavoriteMark.key(FavoriteMark.icon(from: field?.stringValue ?? ""))
        for button in buttons {
            let selected = !current.isEmpty && FavoriteMark.key(FavoriteMark.icons[button.tag]) == current
            button.layer?.backgroundColor = selected ? NSColor.controlAccentColor.withAlphaComponent(0.35).cgColor : nil
        }
        clear.isEnabled = !current.isEmpty
    }
}
#endif
