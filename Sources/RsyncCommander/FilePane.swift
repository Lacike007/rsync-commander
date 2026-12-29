import Foundation

struct FileEntry {
    /// Pri lokálnych položkách skutočná adresa; pri vzdialených len zástupná.
    let url: URL
    /// Celá cesta: lokálna, alebo `server:/cesta/názov`.
    let path: String
    let name: String
    /// Dá sa do neho vojsť (priečinok alebo odkaz na priečinok, nie balík ako .app).
    let isDirectory: Bool
    let size: Int64?
    let modified: Date?
    /// Riadok „..“ navrchu zoznamu – nie je to položka priečinka a nedá sa označiť na prenos.
    var isParent = false
    /// Symbolický odkaz (jeho ikonu vie dať len disk, na ktorý ukazuje).
    var isLink = false
}

// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit
import Quartz
import UniformTypeIdentifiers

enum PaneCommand {
    case switchPane, copy, move, newFolder, delete, rename, connect, edit, checksums, askAI, aiAgent, diffFiles, attributes, spaceUsage, refreshBoth, cloudStorages
}

final class PaneTableView: NSTableView {
    var onKey: ((NSEvent) -> Bool)?
    var onFocus: (() -> Void)?

    override func keyDown(with event: NSEvent) {
        if onKey?(event) == true { return }
        super.keyDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { onFocus?() }
        return ok
    }

    // Schránka ako vo Finderi: ⌘C, ⌘V a ⌥⌘V (presunúť sem) z menu Úpravy.
    var onCopy: (() -> Void)?
    var onPaste: ((_ move: Bool) -> Void)?

    @objc func copy(_ sender: Any?) { onCopy?() }
    @objc func paste(_ sender: Any?) { onPaste?(false) }
    @objc func pasteAndMove(_ sender: Any?) { onPaste?(true) }
}

/// Jeden panel so zoznamom súborov – polovica dvojpanelového okna.
final class FilePane: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSMenuDelegate,
                      QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    static let volumeEjecting = Notification.Name("RsyncCommanderVolumeEjecting")


    private(set) var path = ""
    /// „left“ / „right“ – podľa toho sa berie východzí priečinok z nastavení (PaneHome).
    var side = ""
    /// Zobrazené položky (po filtri).
    private(set) var entries: [FileEntry] = []
    /// Všetky načítané položky priečinka.
    private var allEntries: [FileEntry] = []
    private var filterText = ""
    private let filterField = NSSearchField()
    private var filterHeight: NSLayoutConstraint!
    private var filterGap: NSLayoutConstraint!
    /// Spočítané veľkosti priečinkov (cesta → bajty); platia pre práve otvorený priečinok.
    private var folderSizes: [String: Int64] = [:]
    private var sizing: Set<String> = []
    private var sizeRun = SizeRun()
    private var theme: PaneTheme? = Themes.current

    /// Karta panela: otvorený priečinok a jeho história späť/vpred.
    private struct Tab {
        var path: String
        var back: [String] = []
        var forward: [String] = []
    }
    private var tabs = [Tab(path: "")]
    private var tabIndex = 0
    private let tabBar = TabBarView()
    private var tabHeight: NSLayoutConstraint!
    private var tabGap: NSLayoutConstraint!
    /// Pohyb v histórii alebo prepnutie karty – do histórie sa nezapisuje.
    private var historyMove = false
    var showHidden = false { didSet { if showHidden != oldValue { reload() } } }

    /// Cesty bežiacich prenosov a úloh (nastavuje okno); disk, na ktorom nejaká beží, sa nevysúva spolu s ostatnými.
    var taskPaths: (() -> [String])?
    var onFocus: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    var onPathChange: (() -> Void)?
    var onCommand: ((PaneCommand) -> Void)?
    /// Položky pustené myšou alebo vložené zo schránky: (zdroje, cieľový priečinok, presunúť).
    var onTransfer: (([String], String, Bool) -> Void)?
    /// Cesty na serveri v schránke a pri ťahaní (lokálne súbory idú ako bežné adresy súborov).
    static let pathsType = NSPasteboard.PasteboardType("local.rsynccommander.paths")
    /// Načítanie priečinka trvalo podozrivo dlho (typicky čakalo na systémový dialóg s povolením).
    var onSlowLoad: (() -> Void)?

    let table = PaneTableView()
    private let pathField = NSTextField(string: "")
    private let footer = NSTextField(labelWithString: "")
    private let scroll = NSScrollView()
    private let places = NSButton()
    private var loadError: String?
    private var flashToken = 0
    /// Správa, ktorá je práve v pätičke; kým platí, bežný súhrn ju neprepíše (`flashFooter`).
    private var flashText: String?
    private var banner: PaneBanner?
    private var favoritesEditor: FavoritesEditor?
    private var loadToken = 0
    private var loading = false
    /// Sledovanie zobrazeného lokálneho priečinka (súbor uložený inou appkou sa objaví sám).
    private var watchSource: DispatchSourceFileSystemObject?
    private var watchedPath = ""
    private var watchPending = false
    private var watchCost: TimeInterval = 0
    /// Priečinok, ktorého sledovanie zaniklo (zmazali ho) – tiché obnovenie pre neho ešte raz prebehne.
    private var watchLost = ""
    private var pendingSelection: Set<String> = []
    private let connect = NSButton()
    /// Cloud (rclone): výpis na pozadí cez `rscc cloud-serve`; jeho číslo je `loadToken`.
    private var cloudRequest: CloudRequest?
    private var cloudFreeRequest: CloudRequest?
    /// Prvý výpis po vstupe do úložiska: keď zlyhá, panel sa vráti na predošlé miestne umiestnenie.
    private var cloudEntering = false
    private var cloudNote = ""

    private static let sizeFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    var isRemote: Bool { RsyncCommand.isRemote(path) }
    /// Panel ukazuje cloudové úložisko (`cloud://MENO/cesta`): nie je to ani miestna cesta, ani server, ani archív.
    var isCloud: Bool { CloudAddress.isCloud(path) && virtualList == nil }
    /// Presunie uložené cesty kariet v pozadí (aj ich históriu) z `old` do `new` (po premenovaní zväzku); aktívna karta sa nemení.
    func retargetInactiveTabs(from old: String, to new: String) {
        guard !old.isEmpty, !new.isEmpty, old != new else { return }
        func move(_ p: String) -> String { p == old ? new : (p.hasPrefix(old + "/") ? new + p.dropFirst(old.count) : p) }
        for i in tabs.indices where i != tabIndex {
            tabs[i].path = move(tabs[i].path)
            tabs[i].back = tabs[i].back.map(move)
            tabs[i].forward = tabs[i].forward.map(move)
        }
    }

    /// Cesty všetkých kariet panela (aj tých v pozadí).
    var tabPaths: [String] { tabs.enumerated().map { $0.offset == tabIndex ? path : $0.element.path } }

    /// Panel ukazuje vnútro archívu (len na čítanie). Mení sa v `navigate`.
    private(set) var archiveLocation: (archive: String, inner: String)?
    var isArchive: Bool { archiveLocation != nil }
    /// Virtuálny panel: položky z rôznych priečinkov (výsledky hľadania, duplicity). Pracuje sa s nimi ako v priečinku
    /// – F3, F4, F5, F6, F8, premenovanie, súčty; ⌫ alebo „..“ sa vráti do priečinka `path`, z ktorého sa hľadalo.
    private(set) var virtualList: (title: String, paths: [String])?
    var isVirtual: Bool { virtualList != nil }
    /// Obyčajný priečinok na disku – nie server, archív ani virtuálny panel.
    private var isPlainFolder: Bool { !isRemote && !isArchive && !isVirtual && !isCloud }

    var selectedEntries: [FileEntry] {
        table.selectedRowIndexes.compactMap { $0 < entries.count && !entries[$0].isParent ? entries[$0] : nil }
    }

    /// Názvy všetkých položiek priečinka bez ohľadu na filter.
    var allNames: [String] { allEntries.map { $0.name } }

    /// Nadradený priečinok, alebo nil na koreni disku či v domovskom priečinku na serveri.
    private var parentPath: String? {
        if isVirtual { return path }
        if isCloud { return CloudAddress.parent(path) }
        if isRemote { return RemoteLocation(path)?.parent }
        return path == "/" || path.isEmpty ? nil : (path as NSString).deletingLastPathComponent
    }

    var selectedPaths: [String] {
        selectedEntries.map { $0.path }
    }

    // MARK: - Zostavenie

    override init(frame: NSRect) {
        super.init(frame: frame)
        build()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func build() {
        let up = NSButton(image: NSImage(systemSymbolName: "chevron.up", accessibilityDescription: L("O úroveň vyššie"))!,
                          target: self, action: #selector(goUp))
        up.bezelStyle = .rounded
        up.toolTip = L("O úroveň vyššie (⌫)")

        places.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
        places.bezelStyle = .rounded
        places.target = self
        places.action = #selector(showPlaces)
        places.toolTip = L("Obľúbené priečinky a disky")


        connect.image = NSImage(systemSymbolName: "network", accessibilityDescription: nil)
        connect.bezelStyle = .rounded
        connect.target = self
        connect.action = #selector(connectTapped)
        connect.toolTip = L("Pripojiť sa k serveru, sieťovému priečinku alebo cloudu")

        pathField.delegate = self
        pathField.placeholderString = L("/cesta alebo user@server:/cesta")
        pathField.lineBreakMode = .byTruncatingHead
        pathField.usesSingleLineMode = true
        pathField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        pathField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let choose = NSButton(title: "…", target: self, action: #selector(chooseFolder))
        choose.bezelStyle = .rounded
        choose.toolTip = L("Vybrať priečinok…")

        let filterButton = NSButton(image: NSImage(systemSymbolName: "line.3.horizontal.decrease", accessibilityDescription: L("Filtrovať"))!,
                                    target: self, action: #selector(toggleFilter))
        filterButton.bezelStyle = .rounded
        filterButton.toolTip = L("Filtrovať názvy v tomto priečinku (⌘F)")

        filterField.placeholderString = L("Filtrovať názvy v tomto priečinku")
        filterField.controlSize = .small
        filterField.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        filterField.delegate = self
        filterField.target = self
        filterField.action = #selector(filterEdited)
        filterField.sendsSearchStringImmediately = true
        filterField.isHidden = true

        let top = NSStackView(views: [up, places, connect, pathField, filterButton, choose])
        top.orientation = .horizontal
        top.spacing = 6

        let nameCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameCol.title = L("Názov")
        nameCol.minWidth = 140
        nameCol.sortDescriptorPrototype = NSSortDescriptor(key: "name", ascending: true)
        let sizeCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("size"))
        sizeCol.title = L("Veľkosť")
        sizeCol.width = 78
        sizeCol.minWidth = 60
        sizeCol.sortDescriptorPrototype = NSSortDescriptor(key: "size", ascending: false)
        let dateCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("date"))
        dateCol.title = L("Zmenené")
        dateCol.width = 118
        dateCol.minWidth = 80
        dateCol.sortDescriptorPrototype = NSSortDescriptor(key: "date", ascending: false)
        [nameCol, sizeCol, dateCol].forEach(table.addTableColumn)

        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.rowHeight = 20
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.target = self
        table.doubleAction = #selector(doubleClicked)
        table.sortDescriptors = [nameCol.sortDescriptorPrototype!]
        table.onFocus = { [weak self] in
            self?.onFocus?()
            self?.refreshInfoIfVisible()
        }
        table.onKey = { [weak self] event in self?.handleKey(event) ?? false }
        table.onCopy = { [weak self] in self?.copySelection() }
        table.onPaste = { [weak self] move in self?.pasteHere(move: move) }
        table.registerForDraggedTypes([.fileURL, Self.pathsType])
        table.setDraggingSourceOperationMask([.copy, .move], forLocal: true)
        table.setDraggingSourceOperationMask(.copy, forLocal: false)

        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: Themes.changed, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(volumeEjecting(_:)),
                                               name: FilePane.volumeEjecting, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(volumesChanged),
                                                          name: NSWorkspace.didUnmountNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(volumeRenamed(_:)),
                                                          name: NSWorkspace.didRenameVolumeNotification, object: nil)

        let context = NSMenu()
        context.delegate = self
        context.autoenablesItems = false
        table.menu = context

        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 5
        scroll.layer?.borderWidth = 1

        footer.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        footer.textColor = .secondaryLabelColor
        footer.lineBreakMode = .byTruncatingTail
        footer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        tabBar.onSelect = { [weak self] index in
            guard let self else { return }
            if index != self.tabIndex { self.selectTab(index) } else { self.focus() }
        }
        tabBar.onClose = { [weak self] index in self?.closeTab(at: index) }
        tabBar.isHidden = true

        for view in [top, tabBar, filterField, scroll, footer] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            top.topAnchor.constraint(equalTo: topAnchor),
            top.leadingAnchor.constraint(equalTo: leadingAnchor),
            top.trailingAnchor.constraint(equalTo: trailingAnchor),
            tabBar.leadingAnchor.constraint(equalTo: leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: trailingAnchor),
            filterField.leadingAnchor.constraint(equalTo: leadingAnchor),
            filterField.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.topAnchor.constraint(equalTo: filterField.bottomAnchor, constant: 6),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            footer.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 4),
            footer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            footer.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            footer.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        // Skrytý riadok s filtrom nezaberá miesto: výška 0 a žiadna medzera nad ním.
        tabGap = tabBar.topAnchor.constraint(equalTo: top.bottomAnchor, constant: 0)
        tabHeight = tabBar.heightAnchor.constraint(equalToConstant: 0)
        filterGap = filterField.topAnchor.constraint(equalTo: tabBar.bottomAnchor, constant: 0)
        filterHeight = filterField.heightAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([tabGap, tabHeight, filterGap, filterHeight])
        applyTheme()
        setActive(false)
    }

    /// Aktívny panel (zdroj) spoznať podľa tučnej cesty; rámik ostáva pri oboch rovnaký a nenápadný.
    func setActive(_ active: Bool) {
        isActivePane = active
        scroll.layer?.borderWidth = 1
        scroll.layer?.borderColor = borderColor.cgColor
        if let theme, theme.isClassic {
            // Ako v Norton Commanderi: cesta aktívneho panela je vo farbe kurzora.
            pathField.font = theme.font(bold: active)
            pathField.textColor = active ? theme.selectionTextColor : theme.textColor
            pathField.backgroundColor = active ? theme.selectionColor : theme.backgroundColor
            return
        }
        let size = NSFont.systemFontSize
        pathField.font = active ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
        pathField.textColor = active ? .labelColor : .secondaryLabelColor
        pathField.backgroundColor = .textBackgroundColor
    }

    private var isActivePane = false
    /// Vnútorná čiara dvojitého rámika v klasickej téme.
    private let innerFrame = CALayer()

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        innerFrame.frame = scroll.bounds.insetBy(dx: 2, dy: 2)
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        scroll.layer?.borderColor = borderColor.cgColor
        innerFrame.borderColor = borderColor.cgColor
    }

    // MARK: - Téma

    private var borderColor: NSColor { theme?.textColor ?? .separatorColor }
    private var footerColor: NSColor { theme?.secondaryColor ?? .secondaryLabelColor }

    /// Farby a písmo panela podľa zvolenej témy; bez témy bežný vzhľad macOS.
    @objc private func applyTheme() {
        theme = Themes.current
        if let theme {
            appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
            table.backgroundColor = theme.backgroundColor
            table.usesAlternatingRowBackgroundColors = false
            scroll.drawsBackground = true
            scroll.backgroundColor = theme.backgroundColor
            table.gridStyleMask = theme.isClassic ? .solidVerticalGridLineMask : []
            table.gridColor = theme.textColor
        } else {
            appearance = nil
            table.backgroundColor = .controlBackgroundColor
            table.usesAlternatingRowBackgroundColors = true
            scroll.backgroundColor = .controlBackgroundColor
            table.gridStyleMask = []
        }
        // Hlavičky stĺpcov vo farbách témy; bez témy bežné systémové.
        for column in table.tableColumns {
            let title = column.title
            if let theme {
                let cell = ThemedHeaderCell(textCell: title)
                cell.theme = theme
                cell.sortKey = column.sortDescriptorPrototype?.key
                column.headerCell = cell
            } else if column.headerCell is ThemedHeaderCell {
                column.headerCell = NSTableHeaderCell(textCell: title)
            }
        }
        table.headerView?.needsDisplay = true
        // Dvojitý rámik s ostrými rohmi patrí len ku klasickej téme.
        let classic = theme?.isClassic == true
        if innerFrame.superlayer == nil, let layer = scroll.layer {
            innerFrame.borderWidth = 1
            innerFrame.zPosition = 100
            layer.addSublayer(innerFrame)
        }
        innerFrame.isHidden = !classic
        innerFrame.borderColor = borderColor.cgColor
        scroll.layer?.cornerRadius = classic ? 0 : 5
        needsLayout = true
        if flashText == nil { footer.textColor = footerColor }
        footer.font = classic ? theme?.font() : NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        setActive(isActivePane)
        table.reloadData()
    }

    private func style(_ cell: NSTableCellView, column: String, entry: FileEntry, selected: Bool) {
        let isName = column == "name"
        guard let theme else {
            cell.textField?.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
            cell.textField?.textColor = isName ? .labelColor : .secondaryLabelColor
            cell.imageView?.contentTintColor = nil
            return
        }
        cell.textField?.font = theme.font(bold: isName && entry.isDirectory)
        if selected {
            cell.textField?.textColor = theme.selectionTextColor
        } else if isName {
            cell.textField?.textColor = entry.isDirectory ? theme.folderColor : theme.textColor
        } else {
            cell.textField?.textColor = theme.secondaryColor
        }
        if entry.isParent { cell.imageView?.contentTintColor = selected ? theme.selectionTextColor : theme.folderColor }
    }

    /// S témou má označený riadok vlastnú farbu textu – po zmene označenia ju treba prepočítať.
    private func restyleVisibleRows() {
        guard theme != nil else { return }
        let visible = table.rows(in: table.visibleRect)
        guard visible.length > 0 else { return }
        for row in visible.location..<(visible.location + visible.length) where row < entries.count {
            for column in 0..<table.numberOfColumns {
                guard let cell = table.view(atColumn: column, row: row, makeIfNecessary: false) as? NSTableCellView else { continue }
                style(cell, column: table.tableColumns[column].identifier.rawValue, entry: entries[row],
                      selected: table.isRowSelected(row))
            }
        }
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = ThemedRowView()
        view.theme = theme
        return view
    }

    func focus() {
        window?.makeFirstResponder(table)
    }

    // MARK: - Navigácia

    func navigate(to raw: String, select names: Set<String> = []) {
        // Adresa cloudu sa overí skôr, než sa čokoľvek zmení: zlá („cloud://../x“, prázdne meno) sa nikdy nepoužije ako cesta.
        var cloudAddress: String?
        let cloudRaw = raw.trimmingCharacters(in: .whitespaces)
        if CloudAddress.isCloud(cloudRaw) {
            guard let parsed = CloudAddress.parse(cloudRaw), let address = CloudAddress.format(parsed.name, parsed.path) else {
                NSSound.beep()
                pathField.stringValue = path
                return
            }
            cloudAddress = address
        }
        virtualList = nil
        let previous = path
        navigationCount += 1
        // Lokálna cesta: čo sa pýta disku. Mimo systémového disku sa pýta vo vlastnom vlákne – keď disk neodpovie,
        // ide sa ďalej podľa reťazca a výpis (aj s chybou) príde, keď príde.
        var local: LocalTarget?
        var late = false
        if cloudAddress == nil && !RsyncCommand.isRemote(raw.trimmingCharacters(in: .whitespaces)) {
            let expanded = (raw as NSString).expandingTildeInPath
            if expanded.hasPrefix("/") && PathProbe.isOutside(expanded) {
                let number = navigationCount
                local = PathProbe.ask(expanded, { Self.localTarget(raw) }, late: { [weak self] answer in
                    // Neskorá odpoveď platí len pre poslednú navigáciu. Cesta cez archív, alebo iná než odhad podľa reťazca
                    // (priečinok s medzerou na konci), sa otvorí znova, správne – bez nového záznamu v histórii.
                    guard let self, self.navigationCount == number, answer.archive != nil || answer.path != self.path else { return }
                    let moving = self.historyMove
                    self.historyMove = true
                    self.navigate(to: answer.path, select: names)
                    self.historyMove = moving
                })
                if local == nil {
                    late = true
                    local = LocalTarget(path: PathProbe.clean((raw.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath), archive: nil)
                }
            } else {
                local = Self.localTarget(raw)
            }
        }
        // Priečinok, ktorého názov sa končí medzerou, sa musí dať otvoriť (pri lokálnej ceste to rieši localTarget).
        let trimmed = RsyncCommand.isRemote(raw) ? String(raw.drop(while: { $0 == " " || $0 == "\t" }))
            : raw.trimmingCharacters(in: .whitespaces)
        if let cloudAddress {
            path = cloudAddress
            cloudEntering = CloudAddress.parse(previous)?.name != CloudAddress.parse(cloudAddress)?.name
        } else if let local {
            path = local.path
        } else {
            path = RemoteLocation(trimmed)?.full ?? trimmed
        }
        archiveLocation = local?.archive
        pathField.stringValue = path
        pendingSelection = names
        if path != previous, !previous.isEmpty, !historyMove {
            tabs[tabIndex].back.append(previous)
            if tabs[tabIndex].back.count > 50 { tabs[tabIndex].back.removeFirst() }
            tabs[tabIndex].forward = []
        }
        tabs[tabIndex].path = path
        refreshTabBar()
        if path != previous {
            folderSizes = [:]
            sizing = []
            sizeRun.cancel()
            sizeRun = SizeRun()
        }
        if !filterText.isEmpty || !filterField.isHidden { hideFilter() }
        let began = Date()
        loadEntries()
        if Date().timeIntervalSince(began) > 0.7 { onSlowLoad?() }
        table.reloadData()
        table.deselectAll(nil)
        select(names: names)
        if names.isEmpty {
            // Kurzor hneď na prvom riadku („..“), aby sa dalo pokračovať klávesnicou.
            if !entries.isEmpty { table.selectRowIndexes([0], byExtendingSelection: false) }
            table.scrollRowToVisible(0)
        }
        updateFooter()
        // Disk neodpovedal: sledovanie si priečinok otvorí samo na pozadí.
        updateWatch(slow: late)
        onPathChange?()
    }

    struct LocalTarget {
        var path: String
        var archive: (archive: String, inner: String)?
    }

    /// Čo o lokálnej ceste povie disk (môže visieť): orezanie medzier, ustálený tvar a archív na ceste.
    nonisolated static func localTarget(_ raw: String) -> LocalTarget {
        // Priečinok, ktorého názov sa končí medzerou, sa musí dať otvoriť: orezáva sa len to, čo ako priečinok neexistuje.
        let trimmed = RsyncCommand.isDirectory((raw as NSString).expandingTildeInPath) ? raw : raw.trimmingCharacters(in: .whitespaces)
        let path = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath).standardizedFileURL.path
        return LocalTarget(path: path, archive: Archives.split(path))
    }

    /// Koľkokrát sa navigovalo: neskorá odpoveď disku smie zasiahnuť len do poslednej navigácie.
    private(set) var navigationCount = 0

    // MARK: - Sledovanie priečinka

    /// Sleduje práve zobrazený lokálny priečinok; servery a archívy nie. O_EVTONLY nebráni vysunutiu disku.
    private func updateWatch(slow: Bool = false) {
        let target = isPlainFolder ? path : ""
        // Ten istý priečinok sa ešte otvára (disk neodpovedá): ďalšie vlákno netreba.
        guard target != watchedPath, target.isEmpty || target != openingWatch else { return }
        watchSource?.cancel()
        watchSource = nil
        watchedPath = ""
        openingWatch = ""
        guard !target.isEmpty else { return }
        guard slow || PathProbe.isOutside(target) else {
            attachWatch(target, open(target, O_EVTONLY))
            return
        }
        // Mimo systémového disku sa priečinok otvára vo vlastnom vlákne.
        openingWatch = target
        final class Descriptor { var value: Int32 = -1 }
        let opened = Descriptor()
        let attach: (Bool) -> Void = { [weak self] _ in
            guard let self, self.openingWatch == target, self.isPlainFolder, self.path == target, self.watchedPath != target else {
                // Aj po odchode inam sa musí dať ten istý priečinok neskôr otvoriť znova.
                if self?.openingWatch == target { self?.openingWatch = "" }
                if opened.value >= 0 { close(opened.value) }
                return
            }
            self.openingWatch = ""
            self.attachWatch(target, opened.value)
        }
        if PathProbe.ask(target, { () -> Bool in opened.value = open(target, O_EVTONLY); return true }, late: attach) != nil {
            attach(true)
        }
    }

    private var openingWatch = ""
    var selftestWatchedPath: String { watchedPath }
    var selftestEntries: [FileEntry] { entries }
    var selftestFooter: String { footer.stringValue }
    func selftestSelectAll() { table.selectRowIndexes(IndexSet(entries.indices.filter { !entries[$0].isParent }), byExtendingSelection: false) }
    var selftestBack: [String] { tabs[tabIndex].back }

    private func attachWatch(_ target: String, _ descriptor: Int32) {
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor,
                                                               eventMask: [.write, .rename, .delete], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            guard let self else { return }
            // Priečinok zmazali alebo premenovali: starý popisovač už nič neohlási. Sledovanie sa pustí a pri
            // najbližšom obnovení (reload) sa otvorí nanovo, ak priečinok znova existuje.
            if let source, !source.data.intersection([.delete, .rename]).isEmpty, self.watchSource === source {
                source.cancel()
                self.watchSource = nil
                self.watchedPath = ""
                self.watchLost = self.path
            }
            self.folderChanged()
        }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watchSource = source
        watchedPath = target
    }

    /// Zmeny prichádzajú v dávkach (kopírovanie, rozbaľovanie): obnoví sa raz po krátkej pauze, a veľký
    /// priečinok, ktorého výpis trvá dlho, primerane redšie.
    private func folderChanged() {
        // Pri mazaní by sa panel obnovoval po každom súbore; obnoví sa raz na konci (reloadAfterDeletion).
        guard !watchPending, !(isPlainFolder && Deletions.affects(path)) else { return }
        watchPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + min(5, max(0.4, watchCost * 4))) { [weak self] in
            guard let self else { return }
            self.watchPending = false
            guard self.isPlainFolder, self.path == self.watchedPath || self.path == self.watchLost, !Deletions.affects(self.path) else { return }
            self.watchLost = ""
            if self.leaveIfGone() { return }
            // Počas ťahania alebo označovania myšou sa zoznam pod rukou nemení – skúsi sa o chvíľu.
            if NSEvent.pressedMouseButtons != 0 {
                self.folderChanged()
                return
            }
            let row = self.table.selectedRow
            let began = Date()
            self.reload()
            self.watchCost = Date().timeIntervalSince(began)
            // Označený súbor zmizol: kurzor ostane na tom istom riadku, aby sa dalo pokračovať klávesnicou.
            if row >= 0, self.table.selectedRow < 0, !self.entries.isEmpty {
                self.table.selectRowIndexes([min(row, self.entries.count - 1)], byExtendingSelection: false)
            }
        }
    }

    /// Po skončení mazania: obnoví miestny priečinok či výsledky hľadania; kurzor ostane na tom istom riadku.
    func reloadAfterDeletion() {
        if isVirtual { reload(); return }
        guard isPlainFolder else { return }
        watchLost = ""
        if leaveIfGone() { return }
        let row = table.selectedRow
        reload()
        if row >= 0, table.selectedRow < 0, !entries.isEmpty {
            table.selectRowIndexes([min(row, entries.count - 1)], byExtendingSelection: false)
        }
    }

    // MARK: - História a karty

    private func move(to target: String) {
        let leaving = isRemote ? RemoteLocation(path)?.lastComponent : (path as NSString).lastPathComponent
        historyMove = true
        navigate(to: target, select: leaving.map { [$0] } ?? [])
        historyMove = false
    }

    /// ⌘[ – predošlý priečinok v tejto karte.
    func goBack() {
        guard let target = tabs[tabIndex].back.popLast() else {
            NSSound.beep()
            return
        }
        tabs[tabIndex].forward.append(path)
        move(to: target)
    }

    /// ⌘] – späť dopredu po ⌘[.
    func goForward() {
        guard let target = tabs[tabIndex].forward.popLast() else {
            NSSound.beep()
            return
        }
        tabs[tabIndex].back.append(path)
        move(to: target)
    }

    /// Cesty všetkých kariet a poradie aktívnej – na uloženie medzi spusteniami.
    var tabState: (paths: [String], index: Int) { (tabs.map { $0.path }, tabIndex) }

    /// Obnoví karty po spustení. Aktívna karta sa hneď načíta.
    func restoreTabs(_ paths: [String], index: Int) {
        guard !paths.isEmpty else { return }
        tabs = paths.map { Tab(path: $0) }
        tabIndex = min(max(0, index), paths.count - 1)
        historyMove = true
        navigate(to: paths[tabIndex])
        historyMove = false
    }

    /// ⌘T – nová karta s tým istým priečinkom.
    func newTab() {
        tabs.insert(Tab(path: path), at: tabIndex + 1)
        tabIndex += 1
        refreshTabBar()
        onPathChange?()
    }

    /// ⌘W – zavrie kartu. Vráti false, ak je v paneli jediná.
    func closeTab() -> Bool {
        guard tabs.count > 1 else { return false }
        tabs.remove(at: tabIndex)
        selectTab(min(tabIndex, tabs.count - 1))
        return true
    }

    func cycleTab(by offset: Int) {
        guard tabs.count > 1 else { return }
        selectTab((tabIndex + offset + tabs.count) % tabs.count)
    }

    private func selectTab(_ index: Int) {
        guard tabs.indices.contains(index) else { return }
        tabIndex = index
        historyMove = true
        navigate(to: tabs[index].path)
        historyMove = false
        // Cesta karty v pozadí mohla medzitým zmiznúť: rovnaké pravidlo ako pri aktívnej karte (najbližší existujúci, oznámenie).
        _ = leaveIfGone(force: true)
        focus()
    }

    /// Zavrie kartu kliknutím na jej „x“. Poslednú kartu zavrieť nejde.
    private func closeTab(at index: Int) {
        guard tabs.count > 1, tabs.indices.contains(index) else { return }
        if index == tabIndex {
            _ = closeTab()
            return
        }
        tabs.remove(at: index)
        if index < tabIndex { tabIndex -= 1 }
        refreshTabBar()
        onPathChange?()
    }

    private static func tabTitle(_ path: String) -> String {
        var title: String
        if let remote = RemoteLocation(path) {
            title = remote.path.isEmpty || remote.path == "/" ? remote.host : remote.lastComponent
        } else {
            title = path == "/" ? "/" : (path as NSString).lastPathComponent
        }
        if title.count > 24 { title = String(title.prefix(23)) + "…" }
        return title
    }

    /// Lišta s kartami je vidno, len keď je kariet viac.
    private func refreshTabBar() {
        let show = tabs.count > 1
        tabBar.isHidden = !show
        tabHeight.constant = show ? TabBarView.height : 0
        tabGap.constant = show ? 6 : 0
        guard show else { return }
        tabBar.show(tabs.map { (title: Self.tabTitle($0.path), tip: $0.path) }, selected: tabIndex)
    }

    /// Znovu načíta obsah a zachová označenie.
    func reload() {
        forceFree = true
        let keep = Set(table.selectedRowIndexes.compactMap { $0 < entries.count ? entries[$0].name : nil })
        pendingSelection = keep
        loadEntries()
        table.reloadData()
        select(names: keep, scroll: false)
        updateFooter()
        updateWatch()
        onSelectionChange?()
    }

    /// Obnoví len lokálny priečinok – vzdialený by znamenal zbytočné spojenie pri každej aktivácii okna.
    func reloadIfLocal() {
        if leaveIfGone() { return }
        if isPlainFolder || isVirtual { reload() }
    }

    /// Pripojenie / odpojenie zväzku: ak zmizol disk panela, presunie sa hneď (cieľ nie je predok cesty); ak zmizol
    /// len priečinok (aj pri cudzom odpojení), platí čakací čas – priečinok sa môže hneď vrátiť.
    @objc private func volumesChanged() { _ = leaveIfGone() }

    /// Zväzok premenovaný vo Finderi: stará cesta zmizla, ale nejde o stratu disku. Panel (aj karty v pozadí a história)
    /// ukazujúci dovnútra sa presunie na rovnakú podcestu pod novým menom, bez oznámenia a bez čakacieho času.
    @objc private func volumeRenamed(_ note: Notification) {
        func clean(_ url: URL?) -> String? {
            guard let p = url?.path, p.count > 1 else { return nil }
            return p.hasSuffix("/") ? String(p.dropLast()) : p
        }
        guard let old = clean(note.userInfo?[NSWorkspace.oldVolumeURLUserInfoKey] as? URL),
              let new = clean(note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL), old != new else {
            _ = leaveIfGone(); return
        }
        func moved(_ p: String) -> String { p == old ? new : (p.hasPrefix(old + "/") ? new + p.dropFirst(old.count) : p) }
        retargetInactiveTabs(from: old, to: new)
        tabs[tabIndex].back = tabs[tabIndex].back.map(moved)
        tabs[tabIndex].forward = tabs[tabIndex].forward.map(moved)
        if !isRemote, !isCloud, !isVirtual, !path.isEmpty {
            let current = archiveLocation?.archive ?? path
            if current == old || current.hasPrefix(old + "/") {
                cancelGone()
                let target = moved(path)
                if target != path {
                    let keep = selectedEntries.map { $0.name }
                    historyMove = true
                    navigate(to: target, select: Set(keep))
                    historyMove = false
                    onSelectionChange?()
                }
            }
        }
        _ = leaveIfGone()
    }

    /// Po štarte: otvorí `target` (priečinok na sieťovom disku), ak je dosiahnuteľný (kontrola na pozadí, pár sekúnd),
    /// a len ak sa panel medzitým nepresunul inam. Hlavné vlákno sa na sieť nikdy nečaká.
    func navigateWhenReachable(_ target: String, within seconds: TimeInterval = 5) {
        let expected = path
        let began = Date()
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let reachable = RsyncCommand.isDirectory(target)
            DispatchQueue.main.async {
                guard reachable, Date().timeIntervalSince(began) <= seconds, let self,
                      self.path == expected, !self.isVirtual, !self.isRemote else { return }
                self.navigate(to: target)
            }
        }
    }

    /// Čakací čas, kým sa panel presunie, keď zmizol len priečinok (disk je pripojený): priečinok sa často maže
    /// a hneď vytvára znova (build, synchronizácia) a panel v ňom má ostať a sledovať ho ďalej.
    private static let goneGrace: TimeInterval = 1.5
    private var goneItem: DispatchWorkItem?
    private var gonePath = ""

    /// Priečinok panela (alebo archív, v ktorom je) zmizol – zmizol disk (USB kľúč vytiahnutý, obraz odpojený) alebo
    /// len priečinok. Panel sa presunie (PaneHome.destination) a krátko to oznámi. Servery, virtuálne panely a
    /// sieťové disky (spiaci SMB zdieľaný disk ostáva pripojený) sa nemenia. Vráti true, ak sa panel presunul.
    @discardableResult
    func leaveIfGone(force: Bool = false) -> Bool {
        guard !isRemote, !isCloud, !isVirtual, !path.isEmpty else { cancelGone(); return false }
        // /Volumes/Macintosh HD je odkaz na /, nie disk: cesta sa posudzuje podľa skutočného umiestnenia.
        let local = PaneHome.realLocation(archiveLocation?.archive ?? path)
        let mounts = NetworkVolumes.mounts()
        // Rozhodnutie o sieti sa robí nad cestou s rozbalenými odkazmi (~/share -> spiaci SMB disk), čítajú sa len odkazy:
        // inak by sa textová cesta mimo /Volumes dostala cez isDirectory na hlavnom vlákne k sieti. Cieľ panela sa nemení.
        let networkRoot: (String) -> String? = { NetworkVolumes.networkRoot(of: $0, mounts: mounts, followLinks: false) }
        let unlinked = PaneHome.resolveWithoutTouchingNetwork(local, hops: 8, networkRoot: networkRoot,
                           readLink: { try? FileManager.default.destinationOfSymbolicLink(atPath: $0) })
        if networkRoot(local) != nil || networkRoot(unlinked) != nil { return false }
        let points = Set(mounts.map { $0.point })
        let start = PaneHome.existingStart(side)
        let inArchive = archiveLocation != nil
        guard let target = PaneHome.destination(path: local,
                                                isDirectory: { RsyncCommand.isDirectory($0) || (inArchive && $0 == local && FileManager.default.fileExists(atPath: $0)) },
                                                isMountPoint: { points.contains($0) }, start: start,
                                                home: FileManager.default.homeDirectoryForCurrentUser.path) else { cancelGone(); return false }
        // Zmizol len priečinok (cieľ je jeho nadradený priečinok), alebo disk pod /Volumes (mohol sa len premenovať:
        // oznámenie o premenovaní môže prísť o chvíľu): chvíľu sa počká, či sa nevráti / nepresmeruje.
        var volumeGone = false
        if local.hasPrefix("/Volumes/") {
            let name = local.dropFirst("/Volumes/".count).prefix(while: { $0 != "/" })
            volumeGone = !name.isEmpty && !points.contains("/Volumes/" + name)
        }
        if !force, volumeGone || target == local || local.hasPrefix(target + "/") {
            if goneItem == nil || gonePath != path {
                goneItem?.cancel()
                gonePath = path
                let item = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.goneItem = nil
                    guard self.path == self.gonePath else { return }
                    if !self.leaveIfGone(force: true), self.isPlainFolder, self.watchedPath != self.path,
                       RsyncCommand.isDirectory(self.path) {
                        self.reload()   // priečinok je späť, ale starý popisovač už nič neohlási: sleduje sa nanovo
                    }
                }
                goneItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + FilePane.goneGrace, execute: item)
            }
            return false
        }
        cancelGone()
        let name = (path as NSString).lastPathComponent
        historyMove = true
        navigate(to: target)
        historyMove = false
        onSelectionChange?()
        flashFooter(L("Priečinok „\(name)“ už nie je dostupný – panel sa presunul."))
        return true
    }

    private func cancelGone() {
        goneItem?.cancel()
        goneItem = nil
    }

    // MARK: - Virtuálny panel

    /// Ukáže zoznam položiek ako panel. `folder` = priečinok, z ktorého sa hľadalo (⌫ sa doň vráti); položky v ňom
    /// sa zobrazia s cestou od neho (pod/súbor.txt), ostatné s celou cestou.
    func showVirtual(title: String, folder: String, paths: [String]) {
        navigate(to: folder)
        virtualList = (title, paths)
        virtualKnown = [:]
        pathField.stringValue = "🔍 " + title
        loadEntries()
        table.reloadData()
        table.deselectAll(nil)
        if entries.count > 1 { table.selectRowIndexes([1], byExtendingSelection: false) }
        table.scrollRowToVisible(0)
        updateFooter()
        updateWatch()
        onPathChange?()
    }

    /// Položka vo virtuálnom paneli dostala nové meno (premenovanie): zoznam ju ukáže pod novým.
    func virtualRenamed(from old: String, to new: String) {
        guard let list = virtualList else { return }
        virtualList = (list.title, list.paths.map { $0 == old ? new : $0 })
        reload()
    }

    /// Otázka na položky jedného pripojeného disku; `finished` sa volá v hlavnom vlákne až po odpovedi.
    private final class VirtualQuestion {
        let done = DispatchSemaphore(value: 0)
        private let lock = NSLock()
        private var answer: [FileEntry]?
        var entries: [FileEntry]? {
            get { lock.lock(); defer { lock.unlock() }; return answer }
            set { lock.lock(); answer = newValue; lock.unlock() }
        }
        var finished: [([FileEntry]) -> Void] = []   // len hlavné vlákno
        private var count = 0
        /// Počet položiek, na ktoré už disk odpovedal: 0 = mlčí, inak len nestíha.
        var answered: Int { lock.lock(); defer { lock.unlock() }; return count }
        func step() { lock.lock(); count += 1; lock.unlock() }
    }
    /// Disky, ktoré ešte neodpovedali: kým mlčia, ďalšie vlákna sa na ne nepúšťajú.
    private static var virtualQuestions: [String: VirtualQuestion] = [:]
    /// Disky, na ktorých odpoveď výsledky hľadania ešte čakajú.
    private var virtualWaiting: Set<String> = []
    /// Disk neodpovedal ani na jednu položku (inak len nestíha a stačí „Načítavam…“).
    private var virtualSilent = false
    /// Naposledy známe položky podľa cesty: pri obnovení ostanú na mieste aj s označením, kým sa pomalý disk ozve.
    private var virtualKnown: [String: FileEntry] = [:]

    /// Výsledky hľadania môžu ležať na viacerých diskoch. Systémový disk sa číta hneď, každý iný vo vlastnom vlákne
    /// a okno čaká spolu najviac `PathProbe.wait`; položky disku, ktorý sa ozve neskôr, sa doplnia.
    private func loadVirtual(_ paths: [String]) {
        let base = path, token = loadToken
        let mounts = PathProbe.mounts()
        var inside: [String] = []
        var groups: [String: [String]] = [:]
        var folders: [String: String] = [:]
        for item in paths {
            // Priečinok sa zisťuje raz pre všetky súbory v ňom; samotná položka môže byť odkaz na iný disk.
            let parent = (item as NSString).deletingLastPathComponent
            let root = folders[parent] ?? PathProbe.outsideRoot(parent, mounts: mounts) ?? ""
            folders[parent] = root
            if let found = root.isEmpty ? PathProbe.outsideRoot(item, mounts: mounts, parentInside: true) : root {
                groups[found, default: []].append(item)
            } else {
                inside.append(item)
            }
        }
        allEntries = Self.virtualEntries(inside, base: base)
        virtualWaiting = []
        virtualSilent = false
        let limit = DispatchTime.now() + PathProbe.wait
        let asked = groups.map { root, items in (root, items, Self.askVirtual(root, items, base: base)) }
        for (root, items, (question, own)) in asked {
            if own, question.done.wait(timeout: limit) == .success, let entries = question.entries {
                allEntries += entries
                continue
            }
            allEntries += items.compactMap { virtualKnown[$0] }
            if question.answered == 0 { virtualSilent = true }
            awaitVirtual(root, items, base: base, token: token, question: question, own: own)
        }
        rememberVirtual()
        sortEntries()
    }

    /// Spýta sa disku vo vlastnom vlákne; kým na ňom visí staršia otázka, vráti ju (`own` = false) a ďalšie vlákno nepustí.
    private static func askVirtual(_ root: String, _ items: [String], base: String) -> (question: VirtualQuestion, own: Bool) {
        if let waiting = virtualQuestions[root], waiting.entries == nil { return (waiting, false) }
        let question = VirtualQuestion()
        virtualQuestions[root] = question
        Thread.detachNewThread {
            PathProbe.beforeAnswer?(items[0])
            let entries = virtualEntries(items, base: base) { question.step() }
            question.entries = entries
            question.done.signal()
            DispatchQueue.main.async {
                if virtualQuestions[root] === question { virtualQuestions[root] = nil }
                question.finished.forEach { $0(entries) }
                question.finished = []
            }
        }
        return (question, true)
    }

    /// Doplní položky disku, keď sa ozve. Odpoveď na staršiu otázku patrila inému zoznamu: spýta sa znova, ale len tohto disku.
    private func awaitVirtual(_ root: String, _ items: [String], base: String, token: Int, question: VirtualQuestion, own: Bool) {
        virtualWaiting.insert(root)
        question.finished.append { [weak self] entries in
            guard let self, self.loadToken == token, self.isVirtual else { return }
            guard own else {
                let (next, mine) = Self.askVirtual(root, items, base: base)
                self.awaitVirtual(root, items, base: base, token: token, question: next, own: mine)
                return
            }
            let names = Set(self.selectedEntries.map(\.name)), asked = Set(items)
            self.virtualWaiting.remove(root)
            self.allEntries = self.allEntries.filter { !asked.contains($0.path) } + entries
            self.rememberVirtual()
            self.sortEntries()
            self.table.reloadData()
            self.select(names: names, scroll: false)
            self.updateFooter()
            self.onSelectionChange?()
        }
    }

    private func rememberVirtual() {
        virtualKnown = Dictionary(allEntries.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Položky virtuálneho panela, ktoré ešte existujú (po zmazaní či presune zmiznú).
    nonisolated private static func virtualEntries(_ paths: [String], base: String, step: () -> Void = {}) -> [FileEntry] {
        let prefix = base.hasSuffix("/") ? base : base + "/"
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey]
        var seen = Set<String>()
        return paths.compactMap { path in
            defer { step() }
            guard seen.insert(path).inserted, (try? FileManager.default.attributesOfItem(atPath: path)) != nil else { return nil }
            let url = URL(fileURLWithPath: path)
            let values = try? url.resourceValues(forKeys: keys)
            var isDir = values?.isDirectory ?? false
            if values?.isSymbolicLink == true { isDir = RsyncCommand.isDirectory(path) }
            if values?.isPackage == true { isDir = false }
            let name = path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
            return FileEntry(url: url, path: path, name: name, isDirectory: isDir,
                             size: values?.isDirectory != true ? values?.fileSize.map(Int64.init) : nil,
                             modified: values?.contentModificationDate)
        }
    }

    private func select(names: Set<String>, scroll: Bool = true) {
        guard !names.isEmpty else { return }
        var rows = IndexSet()
        for (i, entry) in entries.enumerated() where names.contains(entry.name) { rows.insert(i) }
        table.selectRowIndexes(rows, byExtendingSelection: false)
        if scroll, let first = rows.first { table.scrollRowToVisible(first) }
    }

    @objc func goUp() {
        if isVirtual {
            navigate(to: path)
            return
        }
        if isCloud {
            if let parent = CloudAddress.parent(path) { navigate(to: parent, select: [CloudAddress.leaf(path)]) }
            return
        }
        if isRemote {
            if let location = RemoteLocation(path), let parent = location.parent {
                navigate(to: parent, select: [location.lastComponent])
            }
            return
        }
        guard path != "/" else { return }
        let current = (path as NSString).lastPathComponent
        navigate(to: (path as NSString).deletingLastPathComponent, select: [current])
    }

    /// Priečinok otvorí v paneli, súbory v ich predvolených aplikáciách.
    @objc private func openSelected() {
        let rows = table.selectedRowIndexes.filter { $0 < entries.count }
        guard let first = rows.first else { return }
        if rows.count == 1, entries[first].isParent {
            goUp()
            return
        }
        if rows.count == 1, entries[first].isDirectory || opensAsArchive(entries[first]) {
            navigate(to: entries[first].path)
            return
        }
        if isCloud {
            flashFooter(CloudRefusal.openFile)
            return
        }
        if isArchive {
            openFromArchive(rows.filter { !entries[$0].isDirectory }.prefix(5).map { entries[$0].path })
            return
        }
        guard !isRemote else {
            NSSound.beep()
            return
        }
        // Pri väčšom výbere otvárame len súbory a s rozumným stropom, aby sa nespustilo sto okien.
        let files = rows.filter { !entries[$0].isDirectory }.prefix(20)
        for row in files { NSWorkspace.shared.open(entries[row].url) }
    }

    @objc private func doubleClicked() {
        let row = table.clickedRow
        guard row >= 0, row < entries.count else { return }
        if entries[row].isParent {
            goUp()
        } else if entries[row].isDirectory || opensAsArchive(entries[row]) {
            navigate(to: entries[row].path)
        } else if isCloud {
            flashFooter(CloudRefusal.openFile)
        } else if isArchive {
            openFromArchive([entries[row].path])
        } else if isRemote {
            NSSound.beep()
        } else {
            NSWorkspace.shared.open(entries[row].url)
        }
    }

    /// „Otvoriť pomocou“ ako vo Finderi: predvolená aplikácia navrchu, potom ostatné, ktoré typ súboru poznajú,
    /// a „Iná aplikácia…“. Pri viacerých súboroch len aplikácie, ktoré vedia otvoriť všetky.
    private func openWithMenu(_ files: [URL]) -> NSMenu? {
        guard let first = files.first else { return nil }
        let workspace = NSWorkspace.shared
        var apps = Self.applications(for: first)
        for url in files.dropFirst() {
            let other = Set(Self.applications(for: url))
            apps = apps.filter { other.contains($0) }
        }
        let preferred = Self.preferredApplication(for: first)
        if let preferred, let index = apps.firstIndex(of: preferred) { apps.insert(apps.remove(at: index), at: 0) }
        let menu = NSMenu()
        var seen = Set<String>()
        for app in apps.prefix(25) {
            let name = FileManager.default.displayName(atPath: app.path).replacingOccurrences(of: ".app", with: "")
            guard seen.insert(name).inserted else { continue }
            let item = NSMenuItem(title: app == preferred ? L("\(name) (predvolená)") : name,
                                  action: #selector(openWithChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = (app, files)
            let icon = workspace.icon(forFile: app.path)
            icon.size = NSSize(width: 16, height: 16)
            item.image = icon
            menu.addItem(item)
            if app == preferred && apps.count > 1 { menu.addItem(.separator()) }
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        let other = NSMenuItem(title: L("Iná aplikácia…"), action: #selector(openWithOther(_:)), keyEquivalent: "")
        other.target = self
        other.representedObject = files
        menu.addItem(other)
        return menu
    }

    /// Na disku mimo systémového sa aplikácie hľadajú len podľa prípony: čítanie súboru by pri mlčiacom disku
    /// zastavilo okno ešte pred otvorením ponuky.
    static func applications(for url: URL) -> [URL] {
        guard PathProbe.isOutside(url.path) else { return NSWorkspace.shared.urlsForApplications(toOpen: url) }
        return NSWorkspace.shared.urlsForApplications(toOpen: typeByName(url))
    }

    private static func preferredApplication(for url: URL) -> URL? {
        guard PathProbe.isOutside(url.path) else { return NSWorkspace.shared.urlForApplication(toOpen: url) }
        return NSWorkspace.shared.urlForApplication(toOpen: typeByName(url))
    }

    private static func typeByName(_ url: URL) -> UTType { UTType(filenameExtension: url.pathExtension) ?? .data }

    @objc private func openWithChosen(_ sender: NSMenuItem) {
        guard let (app, files) = sender.representedObject as? (URL, [URL]) else { return }
        NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { [weak self] _, error in
            if let error {
                DispatchQueue.main.async { [weak self] in self?.flashFooter(L("Nedá sa otvoriť: \(error.localizedDescription)")) }
            }
        }
    }

    @objc private func openWithOther(_ sender: NSMenuItem) {
        guard let files = sender.representedObject as? [URL] else { return }
        let panel = NSOpenPanel()
        panel.title = L("Vyberte aplikáciu, v ktorej sa majú súbory otvoriť")
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.canChooseDirectories = false
        let done: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK, let app = panel.url else { return }
            NSWorkspace.shared.open(files, withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        }
        if let window { panel.beginSheetModal(for: window, completionHandler: done) } else { done(panel.runModal()) }
    }

    /// Súbor archívu na disku sa otvára ako priečinok. Archív vnútri archívu nie.
    private func opensAsArchive(_ entry: FileEntry) -> Bool {
        isPlainFolder && !entry.isDirectory && Archives.isArchiveFile(entry.path)
    }

    /// Súbory z archívu sa rozbalia do dočasného priečinka a otvoria v predvolenej aplikácii.
    private func openFromArchive(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        flashFooter(L("Rozbaľujem z archívu…"))
        ArchiveReader.extract(paths) { [weak self] extracted, failure in
            guard let extracted else {
                self?.flashFooter(L("Z archívu sa nedá rozbaliť: \(failure ?? "")"))
                return
            }
            for path in extracted {
                // Symbolický odkaz z archívu môže ukazovať kamkoľvek na disku – ten sa neotvára.
                let type = (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
                if type == .typeSymbolicLink {
                    self?.flashFooter(L("Symbolický odkaz z archívu sa neotvára – skopírujte ho von"))
                } else {
                    NSWorkspace.shared.open(URL(fileURLWithPath: path))
                }
            }
        }
    }

    @objc private func storageChosen(_ sender: NSMenuItem) {
        guard let address = sender.representedObject as? String else { return }
        focus()
        navigate(to: address)
    }

    @objc private func cloudStoragesChosen() {
        focus()
        onCommand?(.cloudStorages)
    }

    @objc private func connectTapped() {
        focus()
        onCommand?(.connect)
    }

    /// Cloudové úložiská ako v bočnom paneli Findera: iCloud Drive a priečinky, ktoré macOS pripája
    /// do ~/Library/CloudStorage (Proton Drive, Google Drive, OneDrive, Dropbox…). Názov podľa poskytovateľa,
    /// pri viacerých účtoch toho istého poskytovateľa aj s účtom.
    static func cloudPlaces() -> [(title: String, path: String)] {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        var result: [(title: String, path: String)] = []
        let icloud = home + "/Library/Mobile Documents/com~apple~CloudDocs"
        if fm.fileExists(atPath: icloud) { result.append(("iCloud Drive", icloud)) }
        let base = home + "/Library/CloudStorage"
        let names = ((try? fm.contentsOfDirectory(atPath: base)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
        let known = ["ProtonDrive": "Proton Drive", "GoogleDrive": "Google Drive", "OneDrive": "OneDrive", "Dropbox": "Dropbox",
                     "Box": "Box", "pCloudDrive": "pCloud Drive", "SynologyDrive": "Synology Drive", "Nextcloud": "Nextcloud"]
        let parsed = names.compactMap { name -> (provider: String, account: String, path: String)? in
            let path = base + "/" + name
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { return nil }
            let parts = name.split(separator: "-", maxSplits: 1).map(String.init)
            var account = parts.count > 1 ? parts[1] : ""
            if account.hasSuffix("-folder") { account = String(account.dropLast(7)) }
            return (known[parts[0]] ?? parts[0], account, path)
        }
        for item in parsed {
            let shared = parsed.filter { $0.provider == item.provider }.count > 1
            result.append((shared && !item.account.isEmpty ? "\(item.provider) – \(item.account)" : item.provider, item.path))
        }
        return result
    }

    /// Servery z obľúbených; položka skopíruje označené súbory do priečinka uloženého v obľúbenej
    /// (bez cesty do domovského priečinka na serveri), bez otvárania servera v paneli.
    private func sendMenu() -> NSMenu? {
        let servers = Preferences.orderedFavorites().servers.filter { RemoteLocation($0) != nil }
        guard !servers.isEmpty else { return nil }
        let menu = NSMenu()
        for server in servers {
            let item = NSMenuItem(title: Preferences.favoriteTitle(server), action: #selector(sendToServer(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = server
            item.toolTip = server
            menu.addItem(item)
        }
        return menu
    }

    @objc private func sendToServer(_ sender: NSMenuItem) {
        guard let server = sender.representedObject as? String else { return }
        let sources = selectedEntries.map { $0.path }
        guard !sources.isEmpty else { return }
        send(sources, to: server)
    }

    /// Najprv overí, že sa dá k serveru pripojiť a cieľ existuje (prihlási sa ako pri otvorení v paneli);
    /// pri chybe okno s dôvodom a „Skúsiť znova“, inak spustí kopírovanie.
    private func send(_ sources: [String], to server: String) {
        guard let location = RemoteLocation(server) else { return }
        flashFooter(L("Pripájam sa k \(location.host)…"), seconds: nil)
        RemoteLister.list(location, showHidden: false) { [weak self] _, failure in
            guard let self else { return }
            self.endFlash()
            guard let failure else {
                self.onTransfer?(sources, server, false)
                return
            }
            guard let window = self.window else { return }
            let hint = Self.connectionHint(failure)
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = hint != nil ? L("Nepodarilo sa pripojiť k serveru \(location.host)")
                : L("Priečinok na serveri \(location.host) sa nedá načítať")
            alert.informativeText = (hint.map { $0 + "\n\n" } ?? "") + failure
            alert.addButton(withTitle: L("Skúsiť znova"))
            alert.addButton(withTitle: L("Zavrieť"))
            alert.beginKeyedSheet(for: window) { [weak self] response in
                if response == .alertFirstButtonReturn { self?.send(sources, to: server) }
            }
        }
    }

    @objc private func revealInFinder() {
        guard isPlainFolder else { return }
        let urls = selectedEntries.map { $0.url }
        if !urls.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(urls) }
    }

    // MARK: - Náhľad (Quick Look)

    private var previewURLs: [URL] {
        selectedEntries.map { $0.url }
    }

    /// Medzerník ako vo Finderi: ukáže alebo skryje náhľad označených položiek. Čo Quick Look neukáže (priečinok, mkv,
    /// neznámy binárny súbor, server, archív), dostane namiesto náhľadu okno Informácie.
    @objc func togglePreview() {
        if isCloud {
            flashFooter(CloudRefusal.feature)
            return
        }
        let info = FileInfoWindow.shared
        if info.isVisible {
            info.close()
            return
        }
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible {
            panel.orderOut(nil)
            return
        }
        let items = selectedEntries
        guard !items.isEmpty else { return }
        // S viacerými položkami ostane Quick Look, kým aspoň jedna sa dá ukázať.
        let showable = isPlainFolder && items.contains {
            FileInfo.quickLookCanShow(ext: ($0.name as NSString).pathExtension, isDirectory: $0.isDirectory)
        }
        if showable, let panel = QLPreviewPanel.shared() {
            focus()
            panel.makeKeyAndOrderFront(nil)
        } else {
            showInfo()
        }
    }

    /// ⌘I a položka Informácie: ukáže alebo skryje okno Informácie.
    @objc func toggleInfo() {
        if FileInfoWindow.shared.isVisible { FileInfoWindow.shared.close() } else { showInfo() }
    }

    /// Okno Informácie pre označené položky; bez označenia pre otvorený priečinok (len obyčajný priečinok na disku).
    private func showInfo() {
        if isCloud {
            flashFooter(CloudRefusal.feature)
            return
        }
        var items = selectedEntries
        if items.isEmpty, isPlainFolder, !path.isEmpty {
            items = [FileEntry(url: URL(fileURLWithPath: path), path: path, name: (path as NSString).lastPathComponent,
                               isDirectory: true, size: nil, modified: nil)]
        }
        FileInfoWindow.shared.show(entries: items, plainLocal: isPlainFolder)
    }

    /// Poslať označené súbory do televízora alebo projektora (len súbory na disku tohto počítača).
    @objc func sendToTV() {
        if isCloud {
            flashFooter(CloudRefusal.feature)
            return
        }
        guard isPlainFolder else {
            let a = NSAlert()
            a.messageText = L("Poslať do TV alebo projektora")
            a.informativeText = L("Do televízora sa dajú poslať len súbory z disku tohto počítača. Server, archív alebo výsledky hľadania najprv skopírujte do priečinka.")
            a.runModal()
            return
        }
        CastController.shared.begin(paths: selectedEntries.map { $0.path }) { [weak self] text in self?.flashFooter(text) }
    }

    /// Otvorené okno Informácie ide za výberom v aktívnom paneli.
    private var infoRefreshWork: DispatchWorkItem?

    private func refreshInfoIfVisible() {
        infoRefreshWork?.cancel()
        infoRefreshWork = nil
        guard FileInfoWindow.shared.isVisible, !isCloud, table.window?.firstResponder === table else { return }
        showInfo()
    }

    override func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        true
    }

    override func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = self
        panel.delegate = self
    }

    override func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        panel.dataSource = nil
        panel.delegate = nil
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        previewURLs.count
    }

    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> QLPreviewItem! {
        let urls = previewURLs
        return index < urls.count ? urls[index] as NSURL : nil
    }

    /// Šípky a medzerník fungujú aj pri otvorenom náhľade – posúvajú výber v paneli.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown else { return false }
        table.keyDown(with: event)
        return true
    }

    @objc private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = L("Otvoriť")
        if isPlainFolder { panel.directoryURL = URL(fileURLWithPath: path) }
        if panel.runModal() == .OK, let url = panel.url {
            navigate(to: url.path)
            focus()
        }
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let cmd = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 49: // Medzerník
            togglePreview()
            return true
        case 16 where cmd: // ⌘Y
            togglePreview()
            return true
        case 31 where cmd: // ⌘O
            openSelected()
            return true
        case 36, 76: // Enter
            openSelected()
            return true
        case 51 where cmd: // ⌘⌫
            onCommand?(.delete)
            return true
        case 98: // F7
            onCommand?(.newFolder)
            return true
        case 100: // F8
            onCommand?(.delete)
            return true
        case 45 where cmd && event.modifierFlags.contains(.shift): // ⇧⌘N
            onCommand?(.newFolder)
            return true
        case 51: // Backspace
            goUp()
            return true
        case 48: // Tab
            onCommand?(.switchPane)
            return true
        case 120: // F2
            onCommand?(.rename)
            return true
        case 118: // F4
            onCommand?(.edit)
            return true
        case 97 where event.modifierFlags.contains(.shift): // ⇧F6 ako v Total Commanderi
            onCommand?(.rename)
            return true
        case 96: // F5
            onCommand?(.copy)
            return true
        case 97: // F6
            onCommand?(.move)
            return true
        case 126 where cmd: // ⌘↑
            goUp()
            return true
        case 125 where cmd: // ⌘↓
            openSelected()
            return true
        case 15 where cmd: // ⌘R obnoví oba panely (ako tlačidlo v hornej lište)
            onCommand?(.refreshBoth)
            return true
        case 53 where !filterField.isHidden: // Esc zruší filter
            closeFilter()
            return true
        case 53 where FileInfoWindow.shared.isVisible: // Esc zavrie okno Informácie
            FileInfoWindow.shared.close()
            return true
        default:
            return false
        }
    }

    // MARK: - Načítanie

    private func loadEntries(attempt: Int = 0) {
        iconPlace = nil
        loadError = nil
        allEntries = []
        applyFilter()
        loading = false
        loadToken += 1
        // Výpis cloudu, ktorý ešte beží, sa zruší (rclone sa zastaví); jeho neskorý výsledok sa zahodí podľa čísla.
        cloudRequest?.cancel()
        cloudRequest = nil
        cloudFreeRequest?.cancel()
        cloudFreeRequest = nil
        cloudNote = ""
        virtualWaiting = []
        if let list = virtualList {
            loadVirtual(list.paths)
            return
        }
        if isCloud {
            startCloudListing()
            return
        }
        if isRemote {
            // Výpis zo servera beží na pozadí; výsledok príde neskôr a panel sa prekreslí.
            guard let location = RemoteLocation(path) else { return }
            loading = true
            let token = loadToken
            if freeSpace.path != path { freeSpace = (path, nil) }
            let loadedPath = path
            let forceRemote = forceFree
            forceFree = false
            RemoteLister.list(location, showHidden: showHidden) { [weak self] list, failure in
                guard let self, self.loadToken == token else { return }
                self.loading = false
                // `df` až po úspešnom výpise: spojenie je už otvorené a prihlásené, takže `df` nikdy nevyvolá nové okno s heslom.
                if list != nil { self.refreshFreeSpace(loadedPath, forceRemote: forceRemote) }
                self.allEntries = list ?? []
                self.loadError = failure
                if list == nil, let failure { self.showServerProblem(location, failure) }
                self.sortEntries()
                self.table.reloadData()
                self.select(names: self.pendingSelection)
                self.pendingSelection = []
                self.updateFooter()
                self.onSelectionChange?()
            }
            return
        }
        if let location = archiveLocation {
            // Výpis archívu beží na pozadí ako pri serveri; druhýkrát príde hneď z pamäte.
            refreshFreeSpace(path, measure: (location.archive as NSString).deletingLastPathComponent)
            loading = true
            let token = loadToken
            let base = path
            ArchiveReader.list(location.archive) { [weak self] tree, failure in
                guard let self, self.loadToken == token else { return }
                self.loading = false
                let items = tree?.folders[location.inner]
                self.allEntries = (items ?? []).filter { self.showHidden || !$0.name.hasPrefix(".") }.map { item in
                    let full = base + "/" + item.name
                    return FileEntry(url: URL(fileURLWithPath: full), path: full, name: item.name,
                                     isDirectory: item.isDirectory, size: item.size, modified: item.modified)
                }
                self.loadError = failure ?? (tree != nil && items == nil ? L("taký priečinok v archíve nie je") : nil)
                self.sortEntries()
                self.table.reloadData()
                self.select(names: self.pendingSelection)
                self.pendingSelection = []
                if self.table.selectedRow < 0, !self.entries.isEmpty {
                    self.table.selectRowIndexes([0], byExtendingSelection: false)
                }
                self.updateFooter()
                self.onSelectionChange?()
            }
            return
        }
        // Výpis beží na pozadí a hlavné vlákno naň chvíľu počká: bežný disk sa tak správa ako doteraz (výpis je hneď),
        // zaseknutý sieťový disk (SMB, NFS) však okno nezamrazí – ukáže sa „Načítavam…“ a výpis príde, keď príde.
        let folder = path
        let hidden = showHidden
        let token = loadToken
        let lock = NSLock()
        var finished: Result<[FileEntry], Error>?
        let done = DispatchSemaphore(value: 0)
        refreshFreeSpace(folder)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try Self.listLocal(folder, showHidden: hidden) }
            lock.lock(); finished = result; lock.unlock()
            done.signal()
            DispatchQueue.main.async { [weak self] in
                // Len keď hlavné vlákno nečakalo dosť dlho (výpis je oneskorený) a panel ešte ukazuje ten istý priečinok.
                guard let self, self.loadToken == token, self.loading else { return }
                self.loading = false
                self.applyLocal(result, attempt: attempt)
                self.table.reloadData()
                self.select(names: self.pendingSelection)
                self.pendingSelection = []
                if self.table.selectedRow < 0, !self.entries.isEmpty {
                    self.table.selectRowIndexes([0], byExtendingSelection: false)
                }
                self.updateFooter()
                self.onSelectionChange?()
            }
        }
        if done.wait(timeout: .now() + 0.4) == .success {
            lock.lock(); let result = finished; lock.unlock()
            if let result { applyLocal(result, attempt: attempt) }
        } else {
            loading = true
        }
    }

    private func applyLocal(_ result: Result<[FileEntry], Error>, attempt: Int) {
        switch result {
        case .success(let list):
            allEntries = list
            loadError = nil
            sortEntries()
        case .failure(let error):
            allEntries = []
            loadError = error.localizedDescription
            applyFilter()
        }
        retryIfEmpty(attempt: attempt)
    }

    /// Položky lokálneho priečinka (volá sa mimo hlavného vlákna).
    nonisolated static func listLocal(_ folder: String, showHidden: Bool) throws -> [FileEntry] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isSymbolicLinkKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey]
        let urls = try FileManager.default.contentsOfDirectory(
            at: URL(fileURLWithPath: folder, isDirectory: true),
            includingPropertiesForKeys: keys,
            options: showHidden ? [] : [.skipsHiddenFiles])
        return urls.map { url in
            let values = try? url.resourceValues(forKeys: Set(keys))
            var isDir = values?.isDirectory ?? false
            if values?.isSymbolicLink == true { isDir = RsyncCommand.isDirectory(url.path) }
            if values?.isPackage == true { isDir = false }
            let plainFile = values?.isDirectory != true
            return FileEntry(url: url,
                             path: url.path,
                             name: url.lastPathComponent,
                             isDirectory: isDir,
                             size: plainFile ? values?.fileSize.map(Int64.init) : nil,
                             modified: values?.contentModificationDate,
                             isLink: values?.isSymbolicLink == true)
        }
    }

    /// Voľné miesto na disku priečinka, zistené na pozadí (na zaseknutom sieťovom disku by otázka zamrazila okno).
    private var freeSpace: (path: String, bytes: Int64?) = ("", nil)
    /// Najbližšie načítanie priečinka na serveri zistí voľné miesto znova (obnovenie, po prenose), nie z pamäte.
    private var forceFree = false

    private func refreshFreeSpace(_ folder: String, measure: String? = nil, forceRemote: Bool = false) {
        if freeSpace.path != folder { freeSpace = (folder, nil) }
        if isVirtual { return }
        if let location = RemoteLocation(folder), isRemote {
            // Server: `df` cez ssh na pozadí, hodnota sa 30 s pamätá; po obnovení (aj po prenose) sa zistí znova.
            RemoteFree.fetch(location, force: forceRemote) { [weak self] bytes in
                guard let self, self.path == folder else { return }
                let changed = self.freeSpace.bytes != bytes
                self.freeSpace = (folder, bytes)
                if changed { self.updateFooter() }
            }
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let place = measure ?? folder
            let values = try? URL(fileURLWithPath: place).resourceValues(forKeys: [
                .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
            let raw = RemoteFree.localFree(at: place)
            let bytes = RemoteFree.pickLocal(important: values?.volumeAvailableCapacityForImportantUsage,
                                             available: values?.volumeAvailableCapacity.map(Int64.init), statfs: raw)
            DispatchQueue.main.async {
                guard let self, self.path == folder else { return }
                let changed = self.freeSpace.bytes != bytes
                self.freeSpace = (folder, bytes)
                if changed { self.updateFooter() }
            }
        }
    }

    /// Sieťový disk (SMB, AFP, NFS) pri prvom otvorení často vráti prázdny výpis, kým sa
    /// spojenie nedokončí, alebo kým používateľ nepotvrdí prístup. Prázdny alebo chybný výpis
    /// sa preto ešte niekoľkokrát v krátkych intervaloch zopakuje – kým sa používateľ nepohne inam.
    private func retryIfEmpty(attempt: Int) {
        let delays: [Double] = [0.4, 1, 2, 4]
        guard attempt < delays.count, allEntries.isEmpty || loadError != nil else { return }
        let token = loadToken
        let folder = path
        DispatchQueue.main.asyncAfter(deadline: .now() + delays[attempt]) { [weak self] in
            guard let self, self.loadToken == token, self.path == folder else { return }
            let keep = Set(self.table.selectedRowIndexes.compactMap {
                $0 < self.entries.count ? self.entries[$0].name : nil
            })
            let hadError = self.loadError != nil
            self.loadEntries(attempt: attempt + 1)
            // Bez zmeny netreba nič prekresľovať.
            guard !self.allEntries.isEmpty || hadError != (self.loadError != nil) else { return }
            self.table.reloadData()
            self.select(names: keep, scroll: false)
            if self.table.selectedRow < 0, !self.entries.isEmpty {
                self.table.selectRowIndexes([0], byExtendingSelection: false)
            }
            self.updateFooter()
            self.onSelectionChange?()
        }
    }

    private func sortEntries() {
        let descriptor = table.sortDescriptors.first
        let key = descriptor?.key ?? "name"
        let ascending = descriptor?.ascending ?? true
        allEntries.sort { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            let byName = a.name.localizedStandardCompare(b.name) == .orderedAscending
            switch key {
            case "size":
                let (x, y) = (shownSize(a) ?? -1, shownSize(b) ?? -1)
                if x == y { return byName }
                return ascending ? x < y : x > y
            case "date":
                let (x, y) = (a.modified ?? .distantPast, b.modified ?? .distantPast)
                if x == y { return byName }
                return ascending ? x < y : x > y
            default:
                return ascending ? byName : !byName && a.name != b.name
            }
        }
        applyFilter()
    }

    // MARK: - Filter

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private func applyFilter() {
        let needle = Self.folded(filterText.trimmingCharacters(in: .whitespaces))
        let shown = needle.isEmpty ? allEntries : allEntries.filter { Self.folded($0.name).contains(needle) }
        // Riadok „..“ je vždy prvý, bez ohľadu na radenie a filter.
        if let parentPath {
            entries = [FileEntry(url: URL(fileURLWithPath: isRemote ? "/" : parentPath, isDirectory: true), path: parentPath, name: "..",
                                 isDirectory: true, size: nil, modified: nil, isParent: true)] + shown
        } else {
            entries = shown
        }
    }

    private func setFilter(_ text: String) {
        guard text != filterText else { return }
        let keep = Set(selectedEntries.map { $0.name })
        filterText = text
        applyFilter()
        table.reloadData()
        table.deselectAll(nil)
        select(names: keep, scroll: false)
        updateFooter()
        onSelectionChange?()
    }

    private func showFilterField(_ show: Bool) {
        filterField.isHidden = !show
        filterHeight.isActive = !show
        filterGap.constant = show ? 6 : 0
    }

    /// Skryje filter bez prekreslenia – volá sa pri zmene priečinka, kde sa obsah načíta nanovo.
    private func hideFilter() {
        filterText = ""
        filterField.stringValue = ""
        showFilterField(false)
    }

    /// ⌘F: ukáže pole s filtrom a začne doň písať.
    @objc func toggleFilter() {
        if filterField.isHidden {
            showFilterField(true)
            window?.makeFirstResponder(filterField)
        } else if window?.firstResponder === filterField.currentEditor() {
            closeFilter()
        } else {
            window?.makeFirstResponder(filterField)
        }
    }

    private func closeFilter() {
        filterField.stringValue = ""
        setFilter("")
        showFilterField(false)
        focus()
    }

    @objc private func filterEdited() {
        setFilter(filterField.stringValue)
    }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSSearchField) === filterField { setFilter(filterField.stringValue) }
    }

    // MARK: - Veľkosť priečinkov

    private func shownSize(_ entry: FileEntry) -> Int64? {
        entry.size ?? folderSizes[entry.path]
    }

    /// Spočíta veľkosť označených priečinkov; bez označenia všetkých v paneli.
    @objc func computeFolderSizes() {
        guard !isCloud else {
            flashFooter(CloudRefusal.feature)
            return
        }
        guard !isArchive else {
            flashFooter(L("Veľkosť priečinkov v archíve appka nepočíta"))
            return
        }
        let selected = selectedEntries.filter { $0.isDirectory }
        let targets = (selected.isEmpty ? entries.filter { $0.isDirectory && !$0.isParent } : selected)
            .filter { !sizing.contains($0.path) }
        guard !targets.isEmpty else {
            flashFooter(L("Nie je tu žiadny priečinok na spočítanie"))
            return
        }
        targets.forEach { sizing.insert($0.path) }
        refreshSizes()
        let run = sizeRun

        if let location = RemoteLocation(path) {
            let paths = targets.compactMap { RemoteLocation($0.path)?.path }
            let byRemotePath = Dictionary(targets.compactMap { entry in
                RemoteLocation(entry.path).map { (SSHCopy.remotePath($0.path), entry.path) }
            }, uniquingKeysWith: { first, _ in first })
            let command = "du -sk -- " + paths.map { SSH.quote(SSHCopy.remotePath($0)) }.joined(separator: " ")
            SSH.run(host: location.host, command: command) { [weak self] status, output in
                guard let self, !run.isCancelled else { return }
                var found = 0
                var other: [String] = []
                for line in output.split(separator: "\n") {
                    let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
                    guard parts.count == 2, let kb = Int64(parts[0].trimmingCharacters(in: .whitespaces)),
                          let full = byRemotePath[parts[1]] else {
                        other.append(String(line))
                        continue
                    }
                    self.folderSizes[full] = RemoteFree.bytes(kilobytes: kb)
                    found += 1
                }
                targets.forEach { self.sizing.remove($0.path) }
                self.refreshSizes()
                // Keď server nevrátil ani jednu veľkosť, ukážeme, čo odpovedal.
                if found == 0 {
                    self.flashFooter(L("Veľkosť sa nepodarilo zistiť: \(other.first ?? "ssh \(status)")"))
                }
            }
            return
        }

        DispatchQueue.global(qos: .utility).async { [weak self] in
            for entry in targets {
                var total: Int64 = 0
                let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
                if let walker = FileManager.default.enumerator(at: URL(fileURLWithPath: entry.path, isDirectory: true),
                                                               includingPropertiesForKeys: keys) {
                    for case let url as URL in walker {
                        if run.isCancelled { return }
                        guard let values = try? url.resourceValues(forKeys: Set(keys)),
                              values.isRegularFile == true else { continue }
                        total = RemoteFree.addSizes(total, Int64(values.fileSize ?? 0))
                    }
                }
                DispatchQueue.main.async {
                    guard let self, !run.isCancelled else { return }
                    self.folderSizes[entry.path] = total
                    self.sizing.remove(entry.path)
                    self.refreshSizes()
                }
            }
        }
    }

    /// Bežné chyby ssh po ľudsky; nil, keď správa nie je o spojení ani prihlásení (napr. chýbajúci priečinok).
    static func connectionHint(_ message: String) -> String? {
        let m = message.lowercased()
        if m.contains("host key verification failed") || m.contains("remote host identification has changed") {
            return L("Kľúč servera sa nezhoduje s tým, ktorý si ssh zapamätalo. Ak ste server nepreinštalovali ani nemenili, môže ísť o podvrhnutý server – nepripájajte sa, kým to neoveríte.")
        }
        if m.contains("timed out") {
            return L("Server neodpovedá – vypršal čas na spojenie. Skontrolujte, či je zapnutý a dostupný v tejto sieti (alebo cez VPN) a či sedí adresa a port.")
        }
        if m.contains("connection refused") {
            return L("Server odmietol spojenie – na tomto porte nebeží SSH alebo ho blokuje firewall.")
        }
        if m.contains("no route to host") || m.contains("network is unreachable") {
            return L("Server nie je v sieti dosiahnuteľný – skontrolujte pripojenie k sieti alebo VPN.")
        }
        if m.contains("could not resolve hostname") || m.contains("name or service not known") || m.contains("nodename nor servname") {
            return L("Názov servera sa nedá nájsť – skontrolujte, či je napísaný správne.")
        }
        // ssh pri zlom prihlásení vypíše spôsoby v zátvorke; „Permission denied (13)“ je zákaz na priečinok, nie prihlásenie.
        let logins = ["publickey", "password", "keyboard-interactive", "gssapi", "hostbased"]
        if logins.contains(where: { m.contains("permission denied (" + $0) })
            || m.contains("permission denied, please") || m.contains("too many authentication failures") {
            return L("Server odmietol prihlásenie – skontrolujte meno, heslo alebo kľúč.")
        }
        if m.contains("connection closed") || m.contains("connection reset") || m.contains("broken pipe") {
            return L("Server spojenie nečakane ukončil.")
        }
        return nil
    }

    /// Server sa neozval alebo výpis zlyhal: okno s dôvodom a „Skúsiť znova“, nie len riadok pod panelom.
    /// Keď už nad oknom visí iné hlásenie, ďalšie sa nepridáva (riadok pod panelom chybu ukazuje aj tak).
    private func showServerProblem(_ location: RemoteLocation, _ failure: String) {
        guard let window, window.attachedSheet == nil else { return }
        let hint = Self.connectionHint(failure)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = hint != nil ? L("Nepodarilo sa pripojiť k serveru \(location.host)")
            : L("Priečinok na serveri \(location.host) sa nedá načítať")
        alert.informativeText = (hint.map { $0 + "\n\n" } ?? "") + failure
        alert.addButton(withTitle: L("Skúsiť znova"))
        alert.addButton(withTitle: L("Zavrieť"))
        if AIAPI.ready { alert.addButton(withTitle: L("Vysvetliť cez AI")) }
        let shown = path
        let title = alert.messageText
        alert.beginKeyedSheet(for: window) { [weak self] response in
            if response == .alertThirdButtonReturn {
                AIAnswerController.explain(title: title, details: failure)
                return
            }
            guard let self, response == .alertFirstButtonReturn, self.path == shown else { return }
            self.reload()
        }
    }

    private func refreshSizes() {
        let keep = Set(selectedEntries.map { $0.name })
        if table.sortDescriptors.first?.key == "size" { sortEntries() }
        table.reloadData()
        select(names: keep, scroll: false)
        updateFooter()
    }

    private func updateFooter() {
        // Obnovenie priečinka či zmena označenia nesmie zmazať správu skôr, než si ju stihne niekto prečítať.
        guard flashText == nil else { return }
        if isRemote && RemoteLocation(path) == nil {
            footer.stringValue = L("Vzdialené umiestnenie – obsah sa nezobrazuje, dá sa použiť iba ako cieľ.")
            return
        }
        if loading {
            footer.stringValue = isArchive ? L("Čítam archív…") : L("Pripájam sa a načítavam…")
            return
        }
        if let loadError {
            footer.stringValue = L("Priečinok sa nedá načítať: \(loadError)")
            return
        }
        var parts: [String] = []
        let selected = selectedEntries
        let shownCount = entries.filter { !$0.isParent }.count
        if selected.isEmpty {
            parts.append(filterText.isEmpty ? L("položiek: \(shownCount)")
                         : L("filter: \(shownCount) z \(allEntries.count)"))
        } else {
            let bytes = selected.reduce(Int64(0)) { RemoteFree.addSizes($0, shownSize($1) ?? 0) }
            var text = L("označené \(selected.count) z \(shownCount)")
            if bytes > 0 { text += " (\(Self.sizeFormatter.string(fromByteCount: bytes)))" }
            parts.append(text)
        }
        if freeSpace.path == path, let free = freeSpace.bytes, !isVirtual, (isPlainFolder || isRemote || isArchive || isCloud), free > 0 || !(isRemote || isCloud) {
            parts.append(L("voľné \(Self.sizeFormatter.string(fromByteCount: free))"))
        }
        if isCloud, !cloudNote.isEmpty { parts.append(cloudNote) }
        if isArchive { parts.append(L("archív – len na čítanie")) }
        if isVirtual, !virtualWaiting.isEmpty { parts.append(virtualSilent ? L("Disk neodpovedá") : L("Načítavam…")) }
        if isVirtual { parts.append(L("výsledky – ⌫ späť do priečinka")) }
        footer.stringValue = parts.joined(separator: " · ")
    }

    // MARK: - Tabuľka

    func numberOfRows(in tableView: NSTableView) -> Int { entries.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn, row < entries.count else { return nil }
        let entry = entries[row]
        let id = column.identifier
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? NSTableCellView)
            ?? makeCell(id: id, withImage: id.rawValue == "name")
        switch id.rawValue {
        case "name":
            cell.textField?.stringValue = entry.name
            if entry.isParent {
                cell.imageView?.image = NSImage(systemSymbolName: "arrow.turn.left.up", accessibilityDescription: L("O úroveň vyššie"))
            } else if !isPlainFolder {
                let type = entry.isDirectory ? UTType.folder
                    : (UTType(filenameExtension: (entry.name as NSString).pathExtension) ?? .data)
                cell.imageView?.image = NSWorkspace.shared.icon(for: type)
            } else {
                cell.imageView?.image = fileIcon(entry)
            }
        case "size":
            let classic = theme?.isClassic == true
            if entry.isParent {
                cell.textField?.stringValue = classic ? "▶UP--DIR◀" : ""
            } else if sizing.contains(entry.path) {
                cell.textField?.stringValue = "…"
            } else if let size = shownSize(entry) {
                cell.textField?.stringValue = Self.sizeFormatter.string(fromByteCount: size)
            } else {
                cell.textField?.stringValue = classic && entry.isDirectory ? "▶SUB-DIR◀" : "—"
            }
        default:
            cell.textField?.stringValue = entry.modified.map { Self.dateFormatter.string(from: $0) } ?? ""
        }
        style(cell, column: id.rawValue, entry: entry, selected: tableView.isRowSelected(row))
        return cell
    }

    /// Priečinok panela pre ikony: na akom disku leží a kde sú pripojené disky (zistí sa raz na výpis).
    private var iconPlace: (path: String, disk: String?, mounts: [NetworkVolumes.Mount])?

    /// Ikona súboru zo systému. Na systémovom disku hneď; inde (aj za odkazom) sa na disk nečaká.
    private func fileIcon(_ entry: FileEntry) -> NSImage {
        if iconPlace?.path != path {
            let mounts = PathProbe.mounts()
            iconPlace = (path, PathProbe.outsideRoot(path, mounts: mounts), mounts)
        }
        let mounts = iconPlace?.mounts ?? []
        var disk = iconPlace?.disk
        if disk == nil, entry.isLink {
            disk = PathProbe.outsideRoot(entry.path, mounts: mounts, parentInside: true)
        } else if disk == nil, entry.isDirectory, mounts.contains(where: { $0.point == entry.path && $0.point != "/" }) {
            disk = entry.path
        }
        guard let disk else { return NSWorkspace.shared.icon(forFile: entry.path) }
        let known = RowIcons.shared.icon(entry.path, modified: entry.modified, disk: disk) { [weak self] image in
            guard let self, let row = self.entries.firstIndex(where: { $0.path == entry.path && !$0.isParent }),
                  let column = self.table.tableColumns.firstIndex(where: { $0.identifier.rawValue == "name" }) else { return }
            (self.table.view(atColumn: column, row: row, makeIfNecessary: false) as? NSTableCellView)?.imageView?.image = image
        }
        return known ?? NSWorkspace.shared.icon(for: entry.isDirectory ? UTType.folder
            : (UTType(filenameExtension: (entry.name as NSString).pathExtension) ?? .data))
    }

    func selftestIcon(_ entry: FileEntry) -> NSImage { fileIcon(entry) }

    private func makeCell(id: NSUserInterfaceItemIdentifier, withImage: Bool) -> NSTableCellView {
        let cell = NSTableCellView()
        cell.identifier = id
        let text = NSTextField(labelWithString: "")
        text.translatesAutoresizingMaskIntoConstraints = false
        text.lineBreakMode = withImage ? .byTruncatingMiddle : .byTruncatingTail
        text.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cell.addSubview(text)
        cell.textField = text
        var constraints = [
            text.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            text.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ]
        if withImage {
            let image = NSImageView()
            image.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(image)
            cell.imageView = image
            constraints += [
                image.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                image.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                image.widthAnchor.constraint(equalToConstant: 16),
                image.heightAnchor.constraint(equalToConstant: 16),
                text.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 5),
            ]
        } else {
            constraints.append(text.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2))
        }
        NSLayoutConstraint.activate(constraints)
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        restyleVisibleRows()
        if FileInfoWindow.shared.isVisible {
            // Oneskorenie 0,15 s: pri držaní šípky sa nezačne počítanie pre každý riadok.
            infoRefreshWork?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.refreshInfoIfVisible() }
            infoRefreshWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared(), panel.isVisible {
            panel.reloadData()
        }
        updateFooter()
        onSelectionChange?()
    }

    func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
        tableView.headerView?.needsDisplay = true
        let keep = Set(table.selectedRowIndexes.compactMap { $0 < entries.count ? entries[$0].name : nil })
        sortEntries()
        table.reloadData()
        select(names: keep, scroll: false)
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? {
        row < entries.count ? entries[row].name : nil
    }

    // MARK: - Schránka a ťahanie myšou

    private static func paths(from pasteboard: NSPasteboard) -> [String] {
        let remote = (pasteboard.pasteboardItems ?? [])
            .compactMap { $0.string(forType: pathsType) }
            .flatMap { $0.split(separator: "\n").map(String.init) }
        // Vlastný typ môže do schránky zapísať aj iná aplikácia – berieme len riadne adresy serverov.
        if !remote.isEmpty { return remote.allSatisfy { RsyncCommand.isSafeExternalPath($0) } ? remote : [] }
        let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                                          options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.map { $0.path }
    }

    private static func parent(of path: String) -> String? {
        if CloudAddress.isCloud(path) { return CloudAddress.parent(path) ?? path }
        if RsyncCommand.isRemote(path) { return RemoteLocation(path)?.parent }
        return (path as NSString).deletingLastPathComponent
    }

    private func copySelection() {
        let items = selectedEntries
        guard !items.isEmpty else {
            NSSound.beep()
            return
        }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if !isPlainFolder {
            pasteboard.setString(items.map { $0.path }.joined(separator: "\n"), forType: Self.pathsType)
        } else {
            pasteboard.writeObjects(items.map { $0.url as NSURL })
        }
        flashFooter(L("V schránke: \(items.count) – ⌘V vloží kópiu, ⌥⌘V presunie"))
    }

    private func pasteHere(move: Bool) {
        guard !isRemote || RemoteLocation(path) != nil else { return }
        guard !isVirtual else {
            flashFooter(L("Do zoznamu výsledkov sa vložiť nedá – otvorte priečinok"))
            return
        }
        guard !isArchive else {
            flashFooter(L("Archív je len na čítanie – vložiť sa doň nedá"))
            return
        }
        let sources = Self.paths(from: .general)
        guard !sources.isEmpty else {
            flashFooter(L("V schránke nie sú žiadne súbory"))
            return
        }
        onTransfer?(sources, path, move)
    }

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard row < entries.count, !entries[row].isParent else { return nil }
        if !isPlainFolder {
            let item = NSPasteboardItem()
            item.setString(entries[row].path, forType: Self.pathsType)
            return item
        }
        return entries[row].url as NSURL
    }

    /// Cieľ pustenia: priečinok pod kurzorom, inak priečinok otvorený v paneli.
    private func dropDestination(_ sources: [String], row: Int, operation: NSTableView.DropOperation) -> String {
        if operation == .on, row >= 0, row < entries.count, entries[row].isDirectory,
           !sources.contains(entries[row].path) {
            return entries[row].path
        }
        return path
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int,
                   proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard !path.isEmpty, !isArchive, !isVirtual, !isRemote || RemoteLocation(path) != nil else { return [] }
        let sources = Self.paths(from: info.draggingPasteboard)
        guard !sources.isEmpty else { return [] }
        let destination = dropDestination(sources, row: row, operation: dropOperation)
        if destination == path { tableView.setDropRow(-1, dropOperation: .on) }
        // Pustenie tam, kde položky už sú, nič neznamená.
        if sources.allSatisfy({ Self.parent(of: $0) == destination }) { return [] }
        // Bežne kópia; s ⌘ systém ponúkne len presun.
        let mask = info.draggingSourceOperationMask
        return mask.contains(.copy) ? .copy : (mask.contains(.move) ? .move : [])
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int,
                   dropOperation: NSTableView.DropOperation) -> Bool {
        let sources = Self.paths(from: info.draggingPasteboard)
        guard !sources.isEmpty else { return false }
        let destination = dropDestination(sources, row: row, operation: dropOperation)
        let mask = info.draggingSourceOperationMask
        let move = !mask.contains(.copy) && mask.contains(.move)
        // Až po skončení ťahania – prenos môže ukázať potvrdzovacie okno.
        DispatchQueue.main.async { [weak self] in
            self?.focus()
            self?.onTransfer?(sources, destination, move)
        }
        return true
    }

    // MARK: - Pole s cestou

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if control === filterField {
            switch selector {
            case #selector(NSResponder.cancelOperation(_:)):
                closeFilter()
                return true
            case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.moveDown(_:)):
                // Filter ostáva, kurzor sa vráti do zoznamu.
                focus()
                if table.selectedRow < 0, !entries.isEmpty {
                    table.selectRowIndexes([0], byExtendingSelection: false)
                }
                return true
            default:
                return false
            }
        }
        guard selector == #selector(NSResponder.insertNewline(_:)) else { return false }
        enterPath(pathField.stringValue.trimmingCharacters(in: .whitespaces))
        return true
    }

    /// Cesta napísaná do poľa: neexistujúca sa neotvorí (pípnutie a pôvodná cesta v poli).
    func enterPath(_ value: String) {
        let expanded = (value as NSString).expandingTildeInPath
        let refuse = { [weak self] in
            guard let self else { return }
            NSSound.beep()
            self.pathField.stringValue = self.path
        }
        let exists = { RsyncCommand.isDirectory(expanded) || Archives.isInside(expanded) }
        let open = { [weak self] in
            guard let self else { return }
            self.navigate(to: value)
            self.focus()
        }
        if CloudAddress.isCloud(value) || RsyncCommand.isRemote(value) { return open() }
        guard expanded.hasPrefix("/") && PathProbe.isOutside(expanded) else { return exists() ? open() : refuse() }
        let before = path
        let list = virtualList
        let history = (back: tabs[tabIndex].back, forward: tabs[tabIndex].forward)
        var number = 0
        let answer = PathProbe.ask(expanded, exists, late: { [weak self] found in
            // Neskoré „nič tam nie je“: späť, odkiaľ sa išlo – len ak sa medzitým nenavigovalo inam.
            guard let self, !found, self.navigationCount == number else { return }
            // Aj zoznam výsledkov hľadania a história sa vrátia tak, ako boli: neexistujúca cesta v nich neostane.
            self.historyMove = true
            if let list { self.showVirtual(title: list.title, folder: before, paths: list.paths) } else { self.navigate(to: before) }
            self.historyMove = false
            self.tabs[self.tabIndex].back = history.back
            self.tabs[self.tabIndex].forward = history.forward
            refuse()
        })
        if answer == false { return refuse() }
        open()
        number = navigationCount
    }

    // MARK: - Miesta

    @objc private func showPlaces() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        fillPlaces(menu)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: places.bounds.height + 4), in: places)
    }

    func fillPlaces(_ menu: NSMenu) {
        func place(_ title: String, _ target: String, _ action: Selector) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = target
            if RsyncCommand.isRemote(target) {
                item.image = NSImage(systemSymbolName: "network", accessibilityDescription: nil)
            } else if let found = VolumeList.shared.icon(target), let icon = found.copy() as? NSImage {
                icon.size = NSSize(width: 16, height: 16)
                item.image = icon
            }
            // Obľúbené môžu mať vlastnú ikonu a farebnú značku; disky v tom zozname nie sú.
            item.image = FavoriteMark.image(for: target, base: item.image)
            item.toolTip = target
            return item
        }
        func header(_ title: String) {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }

        let favorites = Preferences.favorites
        // Priečinky a servery sú dve skupiny oddelené tenkou čiarou.
        let groups = Preferences.orderedFavorites()
        header(L("Obľúbené"))
        for favorite in groups.folders {
            menu.addItem(place(Preferences.favoriteTitle(favorite), favorite, #selector(placeChosen(_:))))
        }
        if !groups.folders.isEmpty && !groups.servers.isEmpty { menu.addItem(.separator()) }
        for favorite in groups.servers {
            menu.addItem(place(Preferences.favoriteTitle(favorite), favorite, #selector(placeChosen(_:))))
        }

        let listed = VolumeList.shared.forMenu()
        let volumes = listed ?? []
        if listed == nil {
            menu.addItem(.separator())
            header(L("Disky"))
            header(L("Hľadám disky…"))
        }
        if !volumes.isEmpty {
            menu.addItem(.separator())
            header(L("Disky"))
            // Ciele Time Machine (tmutil, rýchle); stav zálohy sa pýta len keď je nejaký pripojený.
            let backup = TimeMachine.cache.snapshotForMenu()
            let backupTargets = backup.destinations
            let backupStatus = backup.status
            if !backup.complete {   // prvé načítanie ešte beží: doplní sa pri ďalšom otvorení menu
                let waiting = NSMenuItem(title: L("Time Machine: zisťujem…"), action: nil, keyEquivalent: "")
                waiting.isEnabled = false
                menu.addItem(waiting)
            }
            for volume in volumes {
                let name = volume.name
                // Vysunúť sa dá všetko okrem systémového a vstavaných diskov: externé, sieťové, obrazy diskov.
                guard volume.path != "/" && volume.external else {
                    menu.addItem(place(name, volume.path, #selector(volumeChosen(_:))))
                    continue
                }
                // Riadok s ikonkou ⏏ vpravo, ako v bočnom paneli Findera.
                let volumePath = volume.path
                let backupTarget = TimeMachine.destination(forMount: volumePath, in: backupTargets)
                var icon = volume.icon?.copy() as? NSImage
                    ?? NSImage(systemSymbolName: "externaldrive", accessibilityDescription: nil) ?? NSImage()
                // Cieľ Time Machine má hodiny, ako vo Finderi.
                if backupTarget != nil, let clock = NSImage(systemSymbolName: "clock.arrow.circlepath", accessibilityDescription: L("Time Machine")) { icon = clock }
                icon.size = NSSize(width: 16, height: 16)
                let row = VolumeMenuRow(title: name, icon: icon)
                row.toolTip = volumePath
                row.onOpen = { [weak self] in self?.openVolume(volumePath) }
                row.onEject = { [weak self] in self?.ejectListed(volumePath: volumePath, name: name) }
                let item = NSMenuItem()
                item.view = row
                menu.addItem(item)
                if let backupTarget { menu.addItem(timeMachineItem(backupTarget, status: backupStatus, latest: backup.latest[backupTarget.mount])) }
            }
            // Sieťové disky, ktoré appka pripojila a sú odpojené: znova ich pripojí až klik.
            for record in NetworkMountTracker.shared.reconnectList {
                let item = NSMenuItem(title: L("Pripojiť znova: \(record.title)"), action: #selector(reconnectChosen(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = record.url
                item.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: nil)
                item.toolTip = record.url
                menu.addItem(item)
            }
        }

        let clouds = Self.cloudPlaces()
        menu.addItem(.separator())
        header(L("Cloudové úložiská"))
        for cloud in clouds {
            menu.addItem(place(cloud.title, cloud.path, #selector(placeChosen(_:))))
        }
        // Nastavené úložiská rclone z posledného známeho zoznamu (súbor): bez rclone a bez Kľúčenky.
        for storage in Cloud.cachedStorages() {
            guard let address = CloudAddress.format(storage.name) else { continue }
            let item = NSMenuItem(title: storage.label, action: #selector(storageChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = address
            item.image = NSImage(systemSymbolName: "cloud", accessibilityDescription: nil)
            menu.addItem(item)
        }
        let storages = NSMenuItem(title: L("Cloudové úložisko…"), action: #selector(cloudStoragesChosen), keyEquivalent: "")
        storages.target = self
        storages.image = NSImage(systemSymbolName: "cloud", accessibilityDescription: nil)
        menu.addItem(storages)

        let recents = Preferences.recentDestinations
        if !recents.isEmpty {
            menu.addItem(.separator())
            header(L("Naposledy použité ciele"))
            for recent in recents {
                menu.addItem(place(recent, recent, #selector(placeChosen(_:))))
            }
        }

        // Spodná časť sa týka priečinkov označených v paneli; ak nie je označený žiadny,
        // tak priečinka, ktorý je v paneli otvorený. Vždy ho menujeme.
        menu.addItem(.separator())
        let selectedFolders = table.selectedRowIndexes
            .filter { $0 < entries.count && entries[$0].isDirectory && !entries[$0].isParent }
            .map { entries[$0].path }
        let targets = selectedFolders.isEmpty ? (path.isEmpty ? [] : [path]) : selectedFolders
        let new = targets.filter { !favorites.contains($0) }
        let existing = targets.filter { favorites.contains($0) }

        func action(_ title: String, _ selector: Selector, _ paths: [String]) {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
            item.target = self
            item.representedObject = paths
            menu.addItem(item)
        }
        if !targets.isEmpty && new.isEmpty {
            header(targets.count == 1
                ? L("✓ „\(Preferences.shortName(targets[0]))“ už je medzi obľúbenými")
                : L("✓ Už je medzi obľúbenými"))
        }
        if !new.isEmpty {
            action(new.count == 1
                    ? L("Pridať „\(Preferences.shortName(new[0]))“ do obľúbených")
                    : L("Pridať do obľúbených (\(new.count))"),
                   #selector(contextAddFavorites(_:)), new)
        }
        if !existing.isEmpty {
            action(existing.count == 1
                    ? L("Odobrať „\(Preferences.shortName(existing[0]))“ z obľúbených")
                    : L("Odobrať z obľúbených (\(existing.count))"),
                   #selector(contextRemoveFavorites(_:)), existing)
        }

        let edit = NSMenuItem(title: L("Upraviť obľúbené…"), action: #selector(editFavorites), keyEquivalent: "")
        edit.target = self
        menu.addItem(edit)
    }

    /// Okno na poradie, úpravu a odoberanie obľúbených.
    @objc private func editFavorites() {
        guard let window else { return }
        let editor = FavoritesEditor()
        favoritesEditor = editor
        editor.begin(on: window)
    }

    // MARK: - Time Machine

    /// Položka „Time Machine“ s podponukou pod diskom, ktorý je cieľom zálohovania.
    private func timeMachineItem(_ target: TimeMachine.Destination, status: TimeMachine.Status?, latest: String?) -> NSMenuItem {
        let state = TimeMachine.menuState(status: status, targetID: target.id)
        let thisRuns = state == .thisTarget
        let sub = NSMenu()
        sub.autoenablesItems = false
        let info = NSMenuItem(title: TimeMachine.statusLine(status, latest: latest.flatMap { TimeMachine.backupDate(fromPath: $0) },
                                                            destinationMatches: thisRuns, destinationKnown: status?.destinationID != nil),
                              action: nil, keyEquivalent: "")
        info.isEnabled = false
        sub.addItem(info)
        sub.addItem(.separator())
        let toggle = NSMenuItem(title: thisRuns ? L("Zastaviť zálohovanie") : L("Zálohovať teraz"),
                                action: thisRuns ? #selector(timeMachineStop(_:)) : #selector(timeMachineStart(_:)), keyEquivalent: "")
        toggle.target = self
        toggle.representedObject = target.id
        toggle.isEnabled = state == .idle || thisRuns   // beží záloha na iný / neznámy disk: nič sa nezastavuje ani nespúšťa
        sub.addItem(toggle)
        let open = NSMenuItem(title: L("Otvoriť zálohy"), action: #selector(timeMachineOpen(_:)), keyEquivalent: "")
        open.target = self
        open.representedObject = [target.mount, latest ?? ""]
        sub.addItem(open)
        let item = NSMenuItem(title: L("Time Machine: \(TimeMachine.safeTitle(target.name))"), action: nil, keyEquivalent: "")
        item.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        item.submenu = sub
        return item
    }

    @objc private func timeMachineStart(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        flashFooter(L("Spúšťa sa záloha Time Machine…"))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // Cieľ sa znova zistí podľa ID, aby sa nespustilo nič na zastaranom údaji.
            let target = TimeMachine.fetchSnapshot(timeout: 8).destinations.first { $0.id == id }
            let error = target.flatMap { TimeMachine.startBackup($0) } ?? (target == nil ? L("Disk Time Machine už nie je pripojený.") : nil)
            TimeMachine.cache.refresh()
            DispatchQueue.main.async { self?.timeMachineDone(error, started: L("Záloha Time Machine sa spustila")) }
        }
    }

    @objc private func timeMachineStop(_ sender: NSMenuItem) {
        flashFooter(L("Zastavuje sa záloha Time Machine…"))
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let error = TimeMachine.stopBackup()
            TimeMachine.cache.refresh()
            DispatchQueue.main.async { self?.timeMachineDone(error, started: L("Záloha Time Machine sa zastavuje")) }
        }
    }

    private func timeMachineDone(_ error: String?, started: String) {
        guard let error else { flashFooter(started); return }
        flashFooter(L("Time Machine zlyhal"))
        guard let window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Time Machine zlyhal")
        alert.informativeText = error
        alert.addButton(withTitle: "OK")
        alert.beginKeyedSheet(for: window)
    }

    /// Zálohy sa len prezerajú; kopírovať z nich von sa dá, zapisovať do nich nie (systém ich chráni).
    @objc private func timeMachineOpen(_ sender: NSMenuItem) {
        guard let parts = sender.representedObject as? [String], parts.count == 2 else { return }
        let latest = parts[1].isEmpty ? nil : parts[1], mount = parts[0]
        // Disk záloh môže byť sieťový a neodpovedať.
        FileWork.run("timemachine:" + mount, abandon: true, {
            TimeMachine.browsePath(latest: latest, mount: mount) { FileManager.default.fileExists(atPath: $0) }
        }, silent: { [weak self] in
            self?.flashFooter(L("Disk neodpovedá"))
        }, done: { [weak self] target in
            self?.navigate(to: target)
            self?.focus()
        })
    }

    /// Vysunie disk ako vo Finderi. Panely, ktoré sú na ňom, sa najprv vrátia domov, inak by bol „používaný“.
    func eject(volumePath: String, name: String) {
        // Najprv sa zistí, či na tom istom fyzickom disku nie sú ďalšie zväzky (diskutil, mimo hlavného vlákna).
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let first = EjectGroup.discover()
            let siblings = EjectGroup.siblings(of: volumePath, in: first)
            let clicked = first.first(where: { $0.mount == volumePath })  // zväzok, ktorý používateľ videl pri prvom zistení
            DispatchQueue.main.async {
                guard let self else { return }
                if siblings.isEmpty { self.ejectOne(volumePath: volumePath, name: name); return }
                // Úloha na ktoromkoľvek zväzku disku: nevysúva sa nič (tak ako úloha na kliknutom zväzku)
                let known = EjectGroup.Volume(mount: volumePath, name: name, bsd: "", whole: "")
                let busy = EjectGroup.busyNames(siblings + [known], taskPaths: self.taskPaths?() ?? []) { NetworkVolumes.isUsed($0, by: $1) }
                if !busy.isEmpty { self.showEjectBusy(busy); return }
                self.askEjectAll(volumePath: volumePath, name: name, clicked: clicked, siblings: siblings)
            }
        }
    }

    private func showEjectBusy(_ names: [String]) {
        flashFooter(L("Disk sa nepodarilo vysunúť"))
        guard let window else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Disk sa nepodarilo vysunúť")
        alert.informativeText = L("Na zväzku „\(names.joined(separator: ", "))“ práve beží úloha, preto sa disk nevysunie so všetkými zväzkami.")
        alert.addButton(withTitle: "OK")
        alert.beginKeyedSheet(for: window)
    }

    /// Zoznam ostatných zväzkov toho istého disku a otázka: vysunúť všetky, len tento, alebo nič.
    private func askEjectAll(volumePath: String, name: String, clicked: EjectGroup.Volume?, siblings: [EjectGroup.Volume]) {
        guard let window else { ejectOne(volumePath: volumePath, name: name); return }
        let alert = NSAlert()
        alert.messageText = L("Na tom istom disku sú ďalšie zväzky")
        alert.informativeText = L("Vysunúť aj tieto zväzky?\n\n") + siblings.map { "• " + $0.name }.joined(separator: "\n")
        alert.addButton(withTitle: L("Vysunúť všetky"))
        alert.addButton(withTitle: L("Len „\(name)“"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self else { return }
            switch response {
            case .alertFirstButtonReturn: self.ejectAll(volumePath: volumePath, name: name, clicked: clicked, siblings: siblings)
            case .alertSecondButtonReturn: self.ejectOne(volumePath: volumePath, name: name)
            default: break
            }
        }
    }

    /// Odpojí všetky zväzky disku (bez sily) a vysunie ho; zväzok, ktorý sa nedá odpojiť, sa pomenuje.
    private func ejectAll(volumePath: String, name: String, clicked: EjectGroup.Volume?, siblings: [EjectGroup.Volume]) {
        // Sieťové zväzky sa sem nedostanú (EjectGroup.eligible), takže tracker sa netýka súrodencov.
        let paths = [volumePath] + siblings.map { $0.mount }
        for p in paths { NotificationCenter.default.post(name: FilePane.volumeEjecting, object: p) }
        flashFooter(L("Vysúvam…"), seconds: nil)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            // Po potvrdení sa všetko zistí znova: zoznam musí byť presne ten, ktorý používateľ potvrdil (inak sa nevysunie nič).
            let now = EjectGroup.discover()
            // Kliknutý zväzok sa porovná s tým z prvého zistenia (iný bsd/disk = zmena); vysúva sa podľa čerstvého zoznamu.
            guard let known = now.first(where: { $0.mount == volumePath }), !known.bsd.isEmpty,
                  let clicked, EjectGroup.sameGroup(confirmed: [clicked] + siblings, now: now) else {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.flashFooter(L("Disk sa nepodarilo vysunúť"))
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = L("Disk sa nepodarilo vysunúť")
                    alert.informativeText = L("Disky sa medzitým zmenili, preto sa nič nevysunulo. Skúste to znova.")
                    alert.addButton(withTitle: "OK")
                    if let window = self.window { alert.beginKeyedSheet(for: window) }
                }
                return
            }
            let fresh = [known] + EjectGroup.siblings(of: volumePath, in: now)
            let outcome = EjectGroup.heldBefore(fresh) ?? EjectGroup.ejectAll(fresh, run: EjectGroup.realRun)
            // Kto disk drží: diskutil povie jeden program, lsof doplní ďalšie (len procesy tohto používateľa).
            var users = outcome.users
            if !outcome.ok {
                let held = outcome.busy.isEmpty ? fresh : fresh.filter { outcome.busy.contains($0.name) }
                for app in EjectGroup.users(of: held.map { $0.mount }) where !users.contains(app) { users.append(app) }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if outcome.ok { self.showEjected([name] + siblings.map { $0.name }); return }
                let text: String
                if !outcome.busy.isEmpty {
                    var t = EjectGroup.busyText(users: users, lead: L("Tieto zväzky sa nepodarilo odpojiť, lebo ich niečo používa: \(outcome.busy.joined(separator: ", ")). Disk zostal pripojený."))
                    if !outcome.notRemounted.isEmpty {
                        t += "\n\n" + L("Zväzky sa nepodarilo pripojiť späť: \(outcome.notRemounted.joined(separator: ", ")). Sú odpojené, ale disk je stále pripojený.")
                    }
                    text = t
                } else if !users.isEmpty {
                    text = EjectGroup.busyText(users: users)
                } else {
                    text = L("\(outcome.ejectError ?? "")\n\nNajčastejšie ho ešte používa iná aplikácia alebo prebiehajúci prenos.")
                }
                self.flashFooter(L("Disk sa nepodarilo vysunúť"))
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = L("Disk sa nepodarilo vysunúť")
                alert.informativeText = text
                alert.addButton(withTitle: "OK")
                if let window = self.window { alert.beginKeyedSheet(for: window) }
            }
        }
    }

    private func ejectOne(volumePath: String, name: String) {
        // Vysunul ho používateľ sám: ak ho pripojila appka, „Pripojiť znova“ sa neponúkne.
        NetworkMountTracker.shared.userEjects(volumePath)
        NotificationCenter.default.post(name: FilePane.volumeEjecting, object: volumePath)
        flashFooter(L("Vysúvam…"), seconds: nil)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var failure: String?
            var users: [String] = []
            do {
                try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: volumePath))
            } catch {
                failure = error.localizedDescription
                // Kto disk drží (lsof, len lokálne zväzky pod /Volumes; sieťové sa preskočia)
                if !NetworkVolumes.mounts().contains(where: { $0.point == volumePath && $0.network }) {
                    users = EjectGroup.users(of: [volumePath])
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                if let failure {
                    self.flashFooter(L("Disk sa nepodarilo vysunúť: \(failure)"))
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = L("Disk sa nepodarilo vysunúť")
                    alert.informativeText = users.isEmpty
                        ? L("\(failure)\n\nNajčastejšie ho ešte používa iná aplikácia alebo prebiehajúci prenos.")
                        : EjectGroup.busyText(users: users)
                    alert.addButton(withTitle: "OK")
                    if let window = self.window { alert.beginKeyedSheet(for: window) }
                } else {
                    self.showEjected([name])
                }
            }
        }
    }

    @objc private func reconnectChosen(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? String else { return }
        NetworkMountTracker.shared.reconnect(url)
    }

    @objc private func volumeEjecting(_ notification: Notification) {
        guard let volumePath = notification.object as? String, !isRemote, !isCloud else { return }
        if path == volumePath || path.hasPrefix(volumePath + "/") {
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let start = PaneHome.existingStart(side).flatMap { $0 == volumePath || $0.hasPrefix(volumePath + "/") ? nil : $0 }
            navigate(to: start ?? home)
        }
    }

    private var isFavorite: Bool { Preferences.favorites.contains(path) }

    /// Pridá alebo odoberie aktuálny priečinok z obľúbených.
    @objc private func toggleFavorite() {
        guard !path.isEmpty, !isCloud else { return }
        if isFavorite {
            removeFromFavorites([path])
        } else {
            addToFavorites([path])
        }
    }

    private func addToFavorites(_ paths: [String]) {
        var favorites = Preferences.favorites
        // Cloudové úložisko sa medzi obľúbené neukladá (po štarte by sa nepripájalo samo).
        let new = paths.filter { !favorites.contains($0) && !CloudAddress.isCloud($0) }
        guard !new.isEmpty else {
            flashFooter(L("✓ Už je medzi obľúbenými"))
            return
        }
        favorites += new
        Preferences.favorites = favorites
        flashFooter(L("Pridané do obľúbených: \(new.map { Preferences.favoriteTitle($0) }.joined(separator: ", "))"))
    }

    private func removeFromFavorites(_ paths: [String]) {
        let removedTitles = paths.map { Preferences.favoriteTitle($0) }
        Preferences.favorites.removeAll { paths.contains($0) }
        var names = Preferences.favoriteNames
        for path in paths { names[path] = nil }
        Preferences.favoriteNames = names
        paths.forEach { Preferences.setFavoriteMark(nil, from: $0) }
        flashFooter(L("Odobrané z obľúbených: \(removedTitles.joined(separator: ", "))"))
    }

    /// Správa v riadku pod panelom, potom sa vráti bežný súhrn. `seconds` nil = kým ju nenahradí iná alebo `endFlash`
    /// (práca, ktorá trvá: vysúvanie, rýchla akcia).
    func flashFooter(_ text: String, seconds: Double? = 3.5) {
        flashText = text
        footer.stringValue = text
        footer.textColor = theme?.folderColor ?? .labelColor
        flashToken += 1
        guard let seconds else { return }
        let token = flashToken
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.flashToken == token else { return }
            self.endFlash()
        }
    }

    private func endFlash() {
        flashToken += 1
        flashText = nil
        footer.textColor = footerColor
        updateFooter()
    }

    /// Disk je odpojený: zelený pás cez panel a tá istá správa v pätičke, s menami všetkých odpojených zväzkov.
    func showEjected(_ names: [String]) {
        let text = "✓ " + L("Úspešne odpojené: \(names.joined(separator: ", "))")
        flashFooter(text, seconds: 10)
        banner?.removeFromSuperview()
        let shown = PaneBanner(text: text, maxWidth: max(120, scroll.bounds.width - 32))
        banner = shown
        addSubview(shown)
        NSLayoutConstraint.activate([
            shown.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            shown.bottomAnchor.constraint(equalTo: scroll.bottomAnchor, constant: -24),
        ])
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { [weak self, weak shown] in
            shown?.removeFromSuperview()
            if let self, self.banner === shown { self.banner = nil }
        }
    }

    /// Len pre test: text pätičky a pásu.
    var footerText: String { footer.stringValue }
    var bannerText: String? { banner?.text }

    // MARK: - Kontextové menu (pravý klik)

    func menuNeedsUpdate(_ menu: NSMenu) { fillMenu(menu, clicked: table.clickedRow) }

    /// `clicked` je riadok pod kurzorom (−1 = prázdne miesto); samotest ho zadá sám.
    func fillMenu(_ menu: NSMenu, clicked: Int) {
        menu.removeAllItems()
        guard !isRemote || RemoteLocation(path) != nil else { return }

        // Ako vo Finderi: pravý klik mimo označenia označí položku pod kurzorom.
        var clicked = clicked
        // Riadok „..“ sa správa ako prázdne miesto: menu sa týka otvoreného priečinka.
        if clicked >= 0, clicked < entries.count, entries[clicked].isParent { clicked = -1 }
        if clicked >= 0, !table.selectedRowIndexes.contains(clicked) {
            table.selectRowIndexes([clicked], byExtendingSelection: false)
        } else if clicked < 0 {
            table.deselectAll(nil)
        }
        focus()

        func entry(_ title: String, _ action: Selector?, enabled: Bool = true, object: Any? = nil) {
            let item = NSMenuItem(title: title, action: enabled ? action : nil, keyEquivalent: "")
            item.target = self
            item.isEnabled = enabled && action != nil
            item.representedObject = object
            menu.addItem(item)
        }

        if isCloud {
            // V cloude len to, čo vie: otvoriť priečinok, kopírovať do druhého panela, nový priečinok, premenovať, zmazať, obnoviť.
            let chosen = table.selectedRowIndexes.filter { $0 < entries.count && !entries[$0].isParent }
            entry(L("Otvoriť"), #selector(openSelected), enabled: chosen.count == 1 && entries[chosen[0]].isDirectory)
            entry(L("Kopírovať do druhého panela (F5)"), #selector(contextCopy), enabled: !chosen.isEmpty)
            menu.addItem(.separator())
            entry(L("Nový priečinok"), #selector(contextNewFolder))
            entry(L("Premenovať"), #selector(contextRename), enabled: chosen.count == 1)
            entry(L("Zmazať"), #selector(contextDelete), enabled: !chosen.isEmpty)
            menu.addItem(.separator())
            entry(L("Obnoviť"), #selector(cloudRefresh))
            return
        }

        if clicked < 0 {
            // Klik do prázdneho miesta sa týka priečinka, ktorý je v paneli otvorený.
            let current = Preferences.shortName(path)
            if isFavorite { entry(L("✓ „\(current)“ už je medzi obľúbenými"), nil) }
            entry(isFavorite ? L("Odobrať „\(current)“ z obľúbených") : L("Pridať „\(current)“ do obľúbených"),
                  #selector(toggleFavorite))
            menu.addItem(.separator())
            entry(L("Nový priečinok"), #selector(contextNewFolder))
            return
        }

        let rows = table.selectedRowIndexes.filter { $0 < entries.count && !entries[$0].isParent }
        let singleFolder = rows.count == 1 && (rows.first.map { entries[$0].isDirectory } ?? false)
        entry(L("Otvoriť"), #selector(openSelected), enabled: !isRemote || singleFolder)
        let openable = rows.filter { !entries[$0].isDirectory }.map { entries[$0].url }
        if isPlainFolder, !openable.isEmpty, let with = openWithMenu(Array(openable.prefix(20))) {
            let item = NSMenuItem(title: L("Otvoriť pomocou"), action: nil, keyEquivalent: "")
            item.submenu = with
            menu.addItem(item)
        }
        if isArchive {
            entry(L("Archív je len na čítanie – položky skopírujete von cez F5"), nil)
            return
        }
        entry(L("Náhľad"), #selector(togglePreview), enabled: !isRemote)
        entry(L("Informácie"), #selector(contextInfo))
        entry(L("Ukázať vo Finderi"), #selector(revealInFinder), enabled: !isRemote)
        entry(L("Spočítať veľkosť priečinka"), #selector(computeFolderSizes),
              enabled: rows.contains { entries[$0].isDirectory })
        entry(L("Čo zaberá miesto…"), #selector(contextSpaceUsage))
        if !Features.isMenuHidden("tv") { entry(L("Poslať do TV alebo projektora…"), #selector(sendToTV), enabled: !rows.isEmpty) }
        if isPlainFolder, let quick = quickActionsMenu(rows.map { entries[$0] }) {
            let item = NSMenuItem(title: L("Rýchle akcie"), action: nil, keyEquivalent: "")
            item.submenu = quick
            menu.addItem(item)
        }
        let fileRows = rows.filter { !entries[$0].isDirectory }
        if isPlainFolder, (1...2).contains(fileRows.count), fileRows.count == rows.count {
            entry(fileRows.count == 2 ? L("Porovnať tieto dva súbory") : L("Porovnať s druhým panelom"), #selector(contextDiff))
        }
        let listFile = rows.count == 1 && !entries[rows.first!].isDirectory && Checksum.isListFile(entries[rows.first!].name)
        entry(listFile ? L("Overiť kontrolné súčty…") : L("Kontrolné súčty…"), #selector(contextChecksums),
              enabled: !rows.isEmpty && (!isRemote || rows.contains { !entries[$0].isDirectory }))
        if AI.showInMenu, !Features.isMenuHidden("ai") {
            let item = NSMenuItem(title: L("AI"), action: nil, keyEquivalent: "")
            let sub = NSMenu()
            func add(_ title: String, _ action: Selector, _ enabled: Bool) {
                let entry = NSMenuItem(title: title, action: enabled ? action : nil, keyEquivalent: "")
                entry.target = self
                entry.isEnabled = enabled
                sub.addItem(entry)
            }
            let files = rows.filter { !entries[$0].isDirectory }.count
            add(files > 1 ? L("Spýtať sa AI na označené súbory (\(files))…") : L("Spýtať sa AI…"), #selector(contextAskAI), isPlainFolder && files > 0)
            add(L("Otvoriť AI agenta v tomto priečinku"), #selector(contextAIAgent), isPlainFolder)
            sub.addItem(.separator())
            add(L("Nastavenia AI…"), #selector(contextAISettings), true)
            item.submenu = sub
            menu.addItem(item)
        }
        if isPlainFolder, !rows.isEmpty, let send = sendMenu() {
            let item = NSMenuItem(title: L("Odoslať na server"), action: nil, keyEquivalent: "")
            item.submenu = send
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let folders = rows.filter { entries[$0].isDirectory }.map { entries[$0].path }
        let favorites = Preferences.favorites
        let new = folders.filter { !favorites.contains($0) }
        let existing = folders.filter { favorites.contains($0) }

        if folders.isEmpty {
            entry(L("Do obľúbených sa dajú pridať len priečinky"), nil)
        } else {
            if new.isEmpty { entry(L("✓ Už je medzi obľúbenými"), nil) }
            if !new.isEmpty {
                entry(new.count > 1 ? L("Pridať do obľúbených (\(new.count))") : L("Pridať do obľúbených"),
                      #selector(contextAddFavorites(_:)), object: new)
            }
            if !existing.isEmpty {
                entry(existing.count > 1 ? L("Odobrať z obľúbených (\(existing.count))") : L("Odobrať z obľúbených"),
                      #selector(contextRemoveFavorites(_:)), object: existing)
            }
        }
        menu.addItem(.separator())
        entry(L("Upraviť v editore"), #selector(contextEdit), enabled: rows.contains { !entries[$0].isDirectory })
        entry(L("Premenovať"), #selector(contextRename), enabled: rows.count == 1)
        entry(L("Zmeniť dátum a atribúty…"), #selector(contextAttributes), enabled: isPlainFolder && !rows.isEmpty)
        entry(L("Zmazať"), #selector(contextDelete))
        menu.addItem(.separator())
        entry(L("Nový priečinok"), #selector(contextNewFolder))
    }

    /// Z menu sa okno vždy ukáže (⌘I ho prepína).
    @objc private func contextInfo() { showInfo() }
    @objc private func contextChecksums() { onCommand?(.checksums) }
    @objc private func contextAskAI() { onCommand?(.askAI) }
    @objc private func contextSpaceUsage() { onCommand?(.spaceUsage) }
    @objc private func contextDiff() { onCommand?(.diffFiles) }
    @objc private func contextAttributes() { onCommand?(.attributes) }
    @objc private func contextAIAgent() { onCommand?(.aiAgent) }
    @objc private func contextAISettings() { NotificationCenter.default.post(name: AI.showSettings, object: nil) }

    // MARK: - Rýchle akcie (obrázky)

    /// Podmenu ako „Rýchle akcie“ vo Finderi; nil, keď nie je nič označené.
    private func quickActionsMenu(_ selected: [FileEntry]) -> NSMenu? {
        guard !selected.isEmpty else { return nil }
        let files = selected.filter { !$0.isDirectory }.map { $0.path }
        let images = files.filter { QuickActions.isImage($0) && !QuickActions.isPDF($0) }
        let pdfSources = files.filter { QuickActions.isImage($0) || QuickActions.isPDF($0) || QuickActions.isOffice($0) }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, _ object: Any?, enabled: Bool = true, to target: NSMenu) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = object
            item.isEnabled = enabled
            target.addItem(item)
        }
        for format in QuickActions.PackFormat.allCases {
            add(selected.count > 1 ? L("Zbaliť do \(format.title) (\(selected.count))") : L("Zbaliť do \(format.title)"),
                #selector(quickPack(_:)), (format, selected.map { $0.path }), to: menu)
        }
        if !pdfSources.isEmpty { menu.addItem(.separator()) }
        if !images.isEmpty {
            add(images.count > 1 ? L("Konvertovať obrázky (\(images.count))…") : L("Konvertovať obrázok…"),
                #selector(quickConvert(_:)), images, to: menu)
        }
        if !pdfSources.isEmpty {
            // Dokumenty bez LibreOffice: položka je zošednutá a v zátvorke hovorí, čo treba doinštalovať.
            let needsOffice = pdfSources.contains(where: QuickActions.isOffice) && QuickActions.officeTool() == nil
            add((pdfSources.count > 1 ? L("Vytvoriť PDF z označených súborov (\(pdfSources.count))") : L("Vytvoriť PDF"))
                + (needsOffice ? " " + L("(treba LibreOffice)") : ""),
                #selector(quickMakePDF(_:)), pdfSources,
                enabled: !needsOffice && !(pdfSources.count == 1 && QuickActions.isPDF(pdfSources[0])), to: menu)
        }
        let pdfs = files.filter(QuickActions.isPDF)
        if !pdfs.isEmpty, !Features.isMenuHidden("pdf") {
            let sub = NSMenu()
            sub.autoenablesItems = false
            let n = pdfs.count > 1 ? " (\(pdfs.count))" : ""
            add(L("Rozdeliť na strany") + n, #selector(quickPDFSplit(_:)), pdfs, to: sub)
            add(L("Vybrať strany…") + n, #selector(quickPDFExtract(_:)), pdfs, to: sub)
            add(L("Otočiť strany…") + n, #selector(quickPDFRotate(_:)), pdfs, to: sub)
            let gsMissing = PDFTools.ghostscript() == nil
            for quality in PDFTools.Quality.allCases {
                add(L("Zmenšiť: \(quality.title)") + n + (gsMissing ? " " + L("(treba Ghostscript: brew install ghostscript)") : ""),
                    #selector(quickPDFCompress(_:)), (quality, pdfs), enabled: !gsMissing, to: sub)
            }
            sub.addItem(.separator())
            add(L("Zamknúť heslom…") + n, #selector(quickPDFLock(_:)), pdfs, to: sub)
            add(L("Odomknúť…") + n, #selector(quickPDFUnlock(_:)), pdfs, to: sub)
            let item = NSMenuItem(title: "PDF", action: nil, keyEquivalent: "")
            item.submenu = sub
            menu.addItem(item)
        }
        let ocrSources = files.filter { QuickActions.isImage($0) || QuickActions.isPDF($0) }
        if !ocrSources.isEmpty, !Features.isMenuHidden("ocr") {
            add(ocrSources.count > 1 ? L("Rozpoznať text (\(ocrSources.count))") : L("Rozpoznať text"),
                #selector(quickRecognize(_:)), ocrSources, to: menu)
        }
        let audio = files.filter(Whisper.isAudio)
        if !audio.isEmpty, !Features.isMenuHidden("transcribe") {
            add(audio.count > 1 ? L("Prepísať reč na text (\(audio.count))") : L("Prepísať reč na text"),
                #selector(quickTranscribe(_:)), audio, to: menu)
        }
        // Preložiť…: len keď sú všetky označené položky súbory na preklad; bez Ollamy a modelu je vypnutá a pod ňou je návod.
        let translatable = files.filter(Translate.isTranslatable)
        if !translatable.isEmpty, translatable.count == selected.count, !Features.isMenuHidden("translate") {
            if menu.items.last.map({ !$0.isSeparatorItem }) == true { menu.addItem(.separator()) }
            let state = TranslateUI.menuState()
            add((translatable.count > 1 ? L("Preložiť (\(translatable.count))…") : L("Preložiť…")) + state.suffix,
                #selector(quickTranslate(_:)), translatable, enabled: state.ready, to: menu)
            if !state.ready { add(L("Ako nainštalovať prekladač…"), #selector(quickTranslateHelp(_:)), nil, to: menu) }
            menu.addItem(.separator())
        }
        if Features.isMenuHidden("mkv") {
            // Skupina Filmy a titulky je vypnutá v okne Funkcie a doplnky.
        } else if selected.count == 1, files.count == 1, MKV.isSupported(files[0]) {
            add(L("Zvukové stopy a titulky…"), #selector(quickMKV(_:)), files[0], to: menu)
        } else if files.count > 1, files.count == selected.count, files.allSatisfy(MKV.isSupported) {
            add(L("Zvukové stopy a titulky (\(files.count))…"), #selector(quickMKVBatch(_:)), files, to: menu)
        }
        if !images.isEmpty {
            menu.addItem(.separator())
            add(L("Otočiť doľava"), #selector(quickRotate(_:)), (QuickActions.Rotation.left, images), to: menu)
            add(L("Otočiť doprava"), #selector(quickRotate(_:)), (QuickActions.Rotation.right, images), to: menu)
        }
        return menu
    }

    @objc private func quickConvert(_ sender: NSMenuItem) {
        guard let paths = sender.representedObject as? [String] else { return }
        QuickActions.askOptions(count: paths.count, window: window) { [weak self] options in
            self?.runQuickAction { try QuickActions.convert(paths, options) }
        }
    }

    @objc private func quickPack(_ sender: NSMenuItem) {
        guard let (format, paths) = sender.representedObject as? (QuickActions.PackFormat, [String]) else { return }
        runQuickAction { [try QuickActions.pack(paths, as: format)] }
    }

    @objc private func quickMakePDF(_ sender: NSMenuItem) {
        guard let paths = sender.representedObject as? [String] else { return }
        runQuickAction { [try QuickActions.makePDF(paths)] }
    }

    @objc private func quickPDFSplit(_ sender: NSMenuItem) {
        guard let paths = sender.representedObject as? [String] else { return }
        let lines = PDFTools.splitWarnings(paths)
        if lines.isEmpty {
            runQuickAction { try PDFTools.split(paths) }
        } else {
            PDFTools.askSplit(lines: lines, window: window) { [weak self] in
                self?.runQuickAction { try PDFTools.split(paths) }
            }
        }
    }

    @objc private func quickPDFExtract(_ sender: NSMenuItem) {
        guard let paths = sender.representedObject as? [String] else { return }
        PDFTools.askPages(count: paths.count, window: window) { [weak self] pages in
            self?.runQuickAction { try PDFTools.extract(paths, pages: pages) }
        }
    }

    @objc private func quickPDFRotate(_ sender: NSMenuItem) {
        guard let paths = sender.representedObject as? [String] else { return }
        PDFTools.askRotate(count: paths.count, window: window) { [weak self] degrees, pages in
            self?.runQuickAction { try PDFTools.rotate(paths, degrees: degrees, pages: pages) }
        }
    }

    @objc private func quickPDFCompress(_ sender: NSMenuItem) {
        guard let (quality, paths) = sender.representedObject as? (PDFTools.Quality, [String]) else { return }
        runQuickAction { try PDFTools.compress(paths, quality: quality) }
    }

    @objc private func quickPDFLock(_ sender: NSMenuItem) {
        guard let paths = sender.representedObject as? [String] else { return }
        PDFTools.askPassword(count: paths.count, confirm: true, window: window) { [weak self] password in
            self?.runQuickAction { try PDFTools.lock(paths, password: password) }
        }
    }

    @objc private func quickPDFUnlock(_ sender: NSMenuItem) {
        guard let paths = sender.representedObject as? [String] else { return }
        PDFTools.askPassword(count: paths.count, confirm: false, window: window) { [weak self] password in
            self?.runQuickAction { try PDFTools.unlock(paths, password: password) }
        }
    }

    @objc private func quickTranscribe(_ sender: NSMenuItem) {
        guard let paths = sender.representedObject as? [String] else { return }
        // whisper.cpp s modelom: okno s voľbami (model, jazyk, výstup, preklad) a prepis s textom naživo, Stop a Pokračovať.
        // Inak (len OpenAI whisper, alebo nič z toho) ostáva jednoduchý prepis do .txt a vysvetlenie, čo chýba.
        guard case .some(.cpp) = Whisper.engine().engine else {
            runQuickAction { try Whisper.transcribe(paths) }
            return
        }
        let folder = path
        TranscribeUI.begin(paths: paths, window: window) { [weak self] made in
            guard let self, self.path == folder else { return }
            self.reload()
            self.table.deselectAll(nil)
            self.select(names: Set(made.map { ($0 as NSString).lastPathComponent }))
            self.updateFooter()
            self.onSelectionChange?()
        }
    }

    @objc private func quickTranslate(_ sender: NSMenuItem) {
        guard let files = sender.representedObject as? [String] else { return }
        startTranslate(files)
    }

    /// Okno Preložiť… pre tieto súbory (z rýchlej akcie aj z menu AI); po skončení sa panel obnoví a vyberie nové súbory.
    func startTranslate(_ files: [String]) {
        let folder = path
        TranslateUI.begin(paths: files, window: window) { [weak self] made in
            guard let self, self.path == folder else { return }
            self.reload()
            self.table.deselectAll(nil)
            self.select(names: Set(made.map { ($0 as NSString).lastPathComponent }))
            self.updateFooter()
            self.onSelectionChange?()
        }
    }

    @objc private func quickTranslateHelp(_ sender: NSMenuItem) { TranslateUI.showInstallHelp() }

    @objc private func quickMKV(_ sender: NSMenuItem) {
        guard let file = sender.representedObject as? String else { return }
        let folder = path
        MKVController.start(path: file, window: window) { [weak self] made in
            guard let self, self.path == folder else { return }
            self.reload()
            self.table.deselectAll(nil)
            self.select(names: Set(made.map { ($0 as NSString).lastPathComponent }))
            self.updateFooter()
            self.onSelectionChange?()
        }
    }

    @objc private func quickMKVBatch(_ sender: NSMenuItem) {
        guard let files = sender.representedObject as? [String] else { return }
        let folder = path
        MKVBatchController.start(paths: files, window: window) { [weak self] made in
            guard let self, self.path == folder else { return }
            self.reload()
            self.table.deselectAll(nil)
            self.select(names: Set(made.map { ($0 as NSString).lastPathComponent }))
            self.updateFooter()
            self.onSelectionChange?()
        }
    }

    @objc private func quickRecognize(_ sender: NSMenuItem) {
        guard let paths = sender.representedObject as? [String] else { return }
        runQuickAction { try QuickActions.recognizeText(paths) }
    }

    @objc private func quickRotate(_ sender: NSMenuItem) {
        guard let (rotation, paths) = sender.representedObject as? (QuickActions.Rotation, [String]) else { return }
        runQuickAction {
            try QuickActions.rotate(paths, rotation)
            return paths
        }
    }

    private var quickRunning = false

    /// Akcia beží na pozadí; potom sa panel obnoví a označí nové (alebo zmenené) súbory.
    private func runQuickAction(_ work: @escaping () throws -> [String]) {
        // Jedna naraz: dve akcie nad tými istými súbormi (napr. dvakrát Otočiť) by si prekážali.
        guard !quickRunning else {
            flashFooter(L("Pracujem…"))
            return
        }
        quickRunning = true
        let folder = path
        flashFooter(L("Pracujem…"), seconds: nil)
        // Úloha v Prenosoch: ukončenie appky sa na ňu opýta a zruší ju (zabije nástroj), zámok zariadenia ju vidí.
        QuickRunner.start(title: L("Rýchla akcia: \((folder as NSString).lastPathComponent)"), folder: folder, work: work) { [weak self] result, wasCancelled in
            guard let self else { return }
            self.quickRunning = false
            self.endFlash()
            if self.path == folder {
                self.reload()
                if case .success(let made) = result {
                    self.table.deselectAll(nil)
                    self.select(names: Set(made.map { ($0 as NSString).lastPathComponent }))
                    self.updateFooter()
                    self.onSelectionChange?()
                }
            } else {
                self.updateFooter()
            }
            if !wasCancelled, case .failure(let error) = result {
                let alert = NSAlert()
                alert.messageText = L("Rýchla akcia sa nepodarila")
                alert.informativeText = error.localizedDescription
                if let window = self.window { alert.beginKeyedSheet(for: window) } else { ModalQueue.run { _ = alert.runKeyed() } }
            }
        }
    }

    @objc private func contextAddFavorites(_ sender: NSMenuItem) {
        if let paths = sender.representedObject as? [String] { addToFavorites(paths) }
    }

    @objc private func contextRemoveFavorites(_ sender: NSMenuItem) {
        if let paths = sender.representedObject as? [String] { removeFromFavorites(paths) }
    }

    @objc private func contextEdit() { onCommand?(.edit) }
    @objc private func contextRename() { onCommand?(.rename) }
    @objc private func contextDelete() { onCommand?(.delete) }
    @objc private func contextNewFolder() { onCommand?(.newFolder) }
    @objc private func contextCopy() { onCommand?(.copy) }
    @objc private func cloudRefresh() { reload() }

    @objc private func volumeChosen(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? String else { return }
        openVolume(target)
    }

    /// Zoznam v ponuke môže byť starší: pred otvorením či vysunutím sa disk overí znova.
    private func volumeStillThere(_ volumePath: String) -> Bool {
        if VolumeList.shared.isPresent(volumePath) { return true }
        NSSound.beep()
        flashFooter(L("Disk už nie je pripojený"))
        return false
    }

    func openVolume(_ volumePath: String) {
        guard volumeStillThere(volumePath) else { return }
        navigate(to: volumePath)
        focus()
    }

    func ejectListed(volumePath: String, name: String) {
        guard volumeStillThere(volumePath) else { return }
        eject(volumePath: volumePath, name: name)
    }

    @objc private func placeChosen(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? String else { return }
        navigate(to: target)
        focus()
    }
}

// MARK: - Cloudové úložisko (rclone)

extension FilePane {
    /// Zástupná adresa položky cloudu: nikdy skutočný súbor (nič, čo by omylom siahlo na `entry.url`, nič nenájde).
    private static let cloudPlaceholder = URL(fileURLWithPath: "/var/empty/rsc-cloud-entry")

    /// Výpis cloudu na pozadí cez jadro; výsledok sa použije, len keď panel ešte ukazuje ten istý priečinok a výpis nebol zrušený.
    fileprivate func startCloudListing() {
        loading = true
        let token = loadToken
        let address = path
        let entering = cloudEntering
        cloudEntering = false
        if freeSpace.path != address { freeSpace = (address, nil) }
        cloudRequest = CloudController.shared.list(address: address) { [weak self] result in
            guard let self, self.loadToken == token, self.path == address else { return }
            self.loading = false
            self.cloudRequest = nil
            switch result {
            case .success(let listing):
                let hidden = self.showHidden
                self.allEntries = listing.entries.compactMap { item in
                    guard hidden || !item.name.hasPrefix("."), let full = CloudAddress.child(address, item.name) else { return nil }
                    return FileEntry(url: Self.cloudPlaceholder, path: full, name: item.name, isDirectory: item.isDir,
                                     size: item.size, modified: item.modified)
                }
                self.loadError = nil
                self.cloudNote = Cloud.listingNote(skipped: listing.skipped, truncated: listing.truncated, shown: listing.entries.count)
                self.sortEntries()
                self.table.reloadData()
                self.select(names: self.pendingSelection)
                self.pendingSelection = []
                if self.table.selectedRow < 0, !self.entries.isEmpty {
                    self.table.selectRowIndexes([0], byExtendingSelection: false)
                }
                self.updateFooter()
                self.onSelectionChange?()
                self.refreshCloudFree(address)
            case .failure(let failure):
                if failure.cancelled { return }
                if entering {
                    self.leaveCloud(failed: address, message: failure.message)
                    return
                }
                self.allEntries = []
                self.loadError = failure.message.isEmpty ? "?" : failure.message
                self.sortEntries()
                self.table.reloadData()
                self.pendingSelection = []
                self.updateFooter()
                self.onSelectionChange?()
            }
        }
    }

    /// Voľné miesto úložiska na pozadí (`rclone about`; nie každá služba ho hlási).
    private func refreshCloudFree(_ address: String) {
        guard let parsed = CloudAddress.parse(address) else { return }
        cloudFreeRequest?.cancel()
        cloudFreeRequest = CloudController.shared.freeSpace(remote: parsed.name) { [weak self] free in
            guard let self, self.path == address else { return }
            self.cloudFreeRequest = nil
            self.freeSpace = (address, free)
            self.updateFooter()
        }
    }

    /// Do cloudu sa nedalo vojsť (rclone chýba, zlé heslo, úložisko neexistuje): panel sa vráti na predošlé miestne umiestnenie
    /// a ukáže sa okno s dôvodom a „Skúsiť znova“.
    private func leaveCloud(failed: String, message: String) {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let previous = tabs[tabIndex].back.last { !CloudAddress.isCloud($0) && !RsyncCommand.isRemote($0) && RsyncCommand.isDirectory($0) } ?? home
        while let last = tabs[tabIndex].back.last, last != previous { tabs[tabIndex].back.removeLast() }
        if !tabs[tabIndex].back.isEmpty { tabs[tabIndex].back.removeLast() }
        historyMove = true
        navigate(to: previous)
        historyMove = false
        showCloudProblem(address: failed, message: message)
    }

    private func showCloudProblem(address: String, message: String) {
        guard let window, window.attachedSheet == nil else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Cloudové úložisko sa nedá otvoriť")
        alert.informativeText = CloudAddress.display(message, limit: 600)
        alert.addButton(withTitle: L("Skúsiť znova"))
        alert.addButton(withTitle: L("Zavrieť"))
        alert.addButton(withTitle: L("Pomocné nástroje…"))
        alert.beginKeyedSheet(for: window) { [weak self] response in
            if response == .alertThirdButtonReturn {
                Dependencies.show(selecting: "net")
            } else if response == .alertFirstButtonReturn {
                self?.navigate(to: address)
            }
        }
    }
}

/// Lišta s kartami panela: klik kartu vyberie, malé „x“ ju zavrie.
final class TabBarView: NSView {
    static let height: CGFloat = 24

    var onSelect: ((Int) -> Void)?
    var onClose: ((Int) -> Void)?

    private let stack = NSStackView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        stack.orientation = .horizontal
        stack.distribution = .fillEqually
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ tabs: [(title: String, tip: String)], selected: Int) {
        stack.arrangedSubviews.forEach {
            stack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for (index, tab) in tabs.enumerated() {
            let item = TabItemView(title: tab.title, selected: index == selected)
            item.toolTip = tab.tip
            // Až po dokončení kliknutia – lišta sa pri zmene postaví nanovo aj s touto kartou.
            item.onSelect = { [weak self] in DispatchQueue.main.async { self?.onSelect?(index) } }
            item.onClose = { [weak self] in DispatchQueue.main.async { self?.onClose?(index) } }
            stack.addArrangedSubview(item)
        }
    }
}

final class TabItemView: NSView {
    var onSelect: (() -> Void)?
    var onClose: (() -> Void)?

    private let selected: Bool

    init(title: String, selected: Bool) {
        self.selected = selected
        super.init(frame: .zero)

        let label = NSTextField(labelWithString: title)
        label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: selected ? .semibold : .regular)
        label.textColor = selected ? .labelColor : .secondaryLabelColor
        label.lineBreakMode = .byTruncatingMiddle
        label.alignment = .center
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let close = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: L("Zavrieť kartu"))!,
                             target: self, action: #selector(closeTapped))
        close.isBordered = false
        close.imageScaling = .scaleProportionallyDown
        close.contentTintColor = .secondaryLabelColor
        close.toolTip = L("Zavrieť kartu (⌘W)")

        for view in [close, label] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            close.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            close.centerYAnchor.constraint(equalTo: centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: 12),
            close.heightAnchor.constraint(equalToConstant: 12),
            label.leadingAnchor.constraint(equalTo: close.trailingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ dirtyRect: NSRect) {
        (selected ? NSColor.quaternaryLabelColor : NSColor.quaternaryLabelColor.withAlphaComponent(0.04)).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill()
    }

    override func mouseDown(with event: NSEvent) {
        onSelect?()
    }

    @objc private func closeTapped() {
        onClose?()
    }
}

/// Príznak zrušenia pre počítanie veľkostí na pozadí.
final class SizeRun {
    private let lock = NSLock()
    private var cancelled = false

    var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }
}

/// Riadok menu pre vysúvateľný disk: klik na názov ho otvorí, ikonka ⏏ vpravo ho vysunie.
final class VolumeMenuRow: NSView {
    var onOpen: (() -> Void)?
    var onEject: (() -> Void)?

    private let label = NSTextField(labelWithString: "")
    private let image = NSImageView()
    private let ejectButton = NSButton()

    init(title: String, icon: NSImage) {
        super.init(frame: NSRect(x: 0, y: 0, width: 240, height: 22))
        autoresizingMask = [.width]

        image.image = icon
        label.stringValue = title
        label.font = NSFont.menuFont(ofSize: 0)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        ejectButton.image = NSImage(systemSymbolName: "eject.fill", accessibilityDescription: L("Vysunúť"))
        ejectButton.isBordered = false
        ejectButton.imageScaling = .scaleProportionallyDown
        ejectButton.target = self
        ejectButton.action = #selector(ejectTapped)
        ejectButton.toolTip = L("Vysunúť")

        for view in [image, label, ejectButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            image.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            image.centerYAnchor.constraint(equalTo: centerYAnchor),
            image.widthAnchor.constraint(equalToConstant: 16),
            image.heightAnchor.constraint(equalToConstant: 16),
            label.leadingAnchor.constraint(equalTo: image.trailingAnchor, constant: 6),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: ejectButton.leadingAnchor, constant: -10),
            ejectButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            ejectButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            ejectButton.widthAnchor.constraint(equalToConstant: 18),
            ejectButton.heightAnchor.constraint(equalToConstant: 16),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Vlastný riadok si zvýraznenie pod kurzorom kreslí sám.
    override func draw(_ dirtyRect: NSRect) {
        let highlighted = enclosingMenuItem?.isHighlighted ?? false
        if highlighted {
            NSColor.selectedContentBackgroundColor.setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: 5, dy: 0), xRadius: 4, yRadius: 4).fill()
        }
        label.textColor = highlighted ? .selectedMenuItemTextColor : .labelColor
        ejectButton.contentTintColor = highlighted ? .selectedMenuItemTextColor : .secondaryLabelColor
        super.draw(dirtyRect)
    }

    override func mouseUp(with event: NSEvent) {
        enclosingMenuItem?.menu?.cancelTracking()
        onOpen?()
    }

    @objc private func ejectTapped() {
        enclosingMenuItem?.menu?.cancelTracking()
        onEject?()
    }
}

/// Zelený pás s dobrou správou cez spodok panela. Na klik nereaguje (prepustí ho zoznamu pod sebou) a zmizne sám.
final class PaneBanner: NSView {
    let text: String

    init(text: String, maxWidth: CGFloat) {
        self.text = text
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.13, green: 0.45, blue: 0.2, alpha: 1).cgColor
        layer?.cornerRadius = 8
        layer?.zPosition = 200
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .boldSystemFont(ofSize: NSFont.systemFontSize + 1)
        label.textColor = .white
        label.alignment = .center
        label.isSelectable = false
        label.preferredMaxLayoutWidth = maxWidth - 36   // dlhý zoznam zväzkov sa zalomí
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
#endif
