// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Okno Pomocné nástroje: skutočné (meniteľné) okno s kartami podľa skupín; každá karta sa posúva zvlášť, nadpisová veta a tlačidlá
/// ostávajú stále viditeľné. Nie je modálne a funguje aj popri inom modálnom okne alebo hárku.
extension Dependencies {
    /// Karty v poradí, v akom sú v okne (rovnaké ako v okne Qt). Čo do ktorej patrí, hovorí „helperTabs“ vo features.json.
    static let tabIDs = ["base", "docs", "media", "net"]

    static func tabTitle(_ tab: String) -> String {
        switch tab {
        case "docs": return L("Dokumenty")
        case "media": return L("Zvuk a video")
        case "net": return L("Preklad a cloud")
        default: return L("Základ")
        }
    }

    /// Karta nástroja; neznámy nástroj (aj pri chýbajúcom features.json) patrí do prvej, nikdy sa nestratí.
    static func tab(of id: String, table: [String: [String]] = Features.content.helperTabs) -> String {
        tabIDs.first { table[$0]?.contains(id) == true } ?? tabIDs[0]
    }

    /// Koľko nástrojov chýba alebo je slabých (číslo v názve karty).
    static func problems(_ list: [Tool]) -> Int { list.filter { !$0.isFine }.count }

    /// Verzia a cesta na jednom riadku (predtým sa verzia pri rsync vypisovala dvakrát).
    static func detailLine(_ tool: Tool, pending: Bool) -> String? {
        guard let found = tool.found else { return nil }
        let version = tool.version.isEmpty ? nil : ToolUpdates.format(tool.version, tool.name)
        guard let version else {
            let detecting = pending && tool.path != nil && ToolUpdates.spec(named: tool.name) != nil
            return detecting ? L("zisťujem verziu…") + " · " + found : found
        }
        // rsync má v „found“ verziu aj cestu, rclone cestu aj verziu: verzia je už na začiatku riadku.
        let location = tool.name == "rsync" ? tool.path ?? found
            : found.components(separatedBy: " · ").filter { $0 != version && $0 != "v" + version }.joined(separator: " · ")
        return L("Verzia") + " " + version + " · " + location
    }

    /// Otvorí okno (alebo prenesie otvorené dopredu) a voliteľne vyberie kartu. Vracia sa hneď; verzie sa dočítajú na pozadí.
    static func show(selecting tab: String? = nil) {
        let controller: ToolsWindowController
        if let open = ToolsWindowController.shared, !open.closed {
            controller = open
        } else {
            controller = ToolsWindowController()
            ToolsWindowController.shared = controller
        }
        if let tab { controller.select(tab) }
        controller.present()
        controller.reload()
    }

    /// Zmena jazyka: otvorené okno sa postaví nanovo.
    static func rebuildWindow() {
        guard let open = ToolsWindowController.shared, !open.closed else { return }
        guard !open.asking else { return }   // otvorený výber súboru alebo otázka: okno sa nezatvorí pod nimi
        let tab = open.selectedTab
        let visible = open.window.isVisible
        open.window.close()
        ToolsWindowController.shared = nil
        if visible { show(selecting: tab) }
    }
}

/// Panel, ktorý sa dá zavrieť Escapom aj ⌘W (aj keď je kurzor vo vybratom texte).
private final class ToolsPanel: NSPanel {
    override func cancelOperation(_ sender: Any?) { performClose(nil) }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if (event.keyCode == 53 && modifiers.isEmpty) || (modifiers == .command && event.charactersIgnoringModifiers == "w") {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

private final class ToolsDocumentView: NSView {
    override var isFlipped: Bool { true }
}

/// Riadok jedného nástroja (id slúži testu: na každej karte práve jeden riadok na nástroj).
final class ToolRowView: NSStackView {
    var toolID = ""
}

final class ToolsWindowController: NSObject, NSWindowDelegate, NSTabViewDelegate {
    static var shared: ToolsWindowController?
    private static let contentSize = NSSize(width: 660, height: 640)

    let window: NSWindow
    let tabView = NSTabView()
    private(set) var scrolls: [String: NSScrollView] = [:]
    private(set) var lists: [String: NSStackView] = [:]
    private let header = NSTextField(wrappingLabelWithString: "")
    private let checkButton = NSButton(title: "", target: nil, action: nil)
    private let checkNote = NSTextField(wrappingLabelWithString: "")
    private let featuresButton = NSButton(title: L("Funkcie a doplnky…"), target: nil, action: nil)
    private let againButton = NSButton(title: L("Skontrolovať znova"), target: nil, action: nil)
    let closeButton = NSButton(title: L("Zavrieť"), target: nil, action: nil)
    private var actions: [ButtonAction] = []
    private var latest = ToolLatest.stored   // posledný uložený výsledok kontroly novších verzií (potichu v riadkoch)
    private var checking = false
    private var refreshing = false   // „Skontrolovať znova“ čaká na stav Ollamy a rclone
    private var current: [Dependencies.Tool] = []
    private var pending = true
    /// Číslo poslednej obnovy: výsledok staršej sa zahodí.
    private var generation = 0
    private(set) var closed = false
    /// Je otvorený výber súboru alebo otázka z tohto okna: tlačidlá aj zatvorenie počkajú. Panel funguje aj popri modálnom
    /// okne (worksWhenModal), takže samotný `runModal()` by ho nezablokoval.
    private(set) var asking = false
    /// Tlačidlo (nástroj, akcia), na ktoré sa má vrátiť zameranie klávesnicou po vymenení riadkov.
    private var focusWanted: (tool: String, action: String)?

    var selectedTab: String { (tabView.selectedTabViewItem?.identifier as? String) ?? Dependencies.tabIDs[0] }

    /// `visible` = plocha obrazovky, do ktorej sa okno musí zmestiť (test podstrčí malú).
    init(visible: NSRect? = nil) {
        let screen = visible ?? (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let panel = ToolsPanel(contentRect: NSRect(origin: .zero, size: Self.contentSize),
                               styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        panel.hidesOnDeactivate = false
        panel.worksWhenModal = true
        panel.isFloatingPanel = false
        window = panel
        super.init()
        window.title = L("Pomocné nástroje")
        window.isReleasedWhenClosed = false
        window.delegate = self
        // Okná vytvorené v kóde si slučku klávesy Tab samy neprepočítavajú – bez toho by nové riadky v nej neboli.
        window.autorecalculatesKeyViewLoop = true
        tabView.delegate = self

        for tab in Dependencies.tabIDs {
            let scroll = NSScrollView()
            scroll.hasVerticalScroller = true
            scroll.drawsBackground = false
            let document = ToolsDocumentView()
            let list = NSStackView()
            list.orientation = .vertical
            list.alignment = .leading
            list.spacing = 10
            list.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
            list.translatesAutoresizingMaskIntoConstraints = false
            document.translatesAutoresizingMaskIntoConstraints = false
            document.addSubview(list)
            scroll.documentView = document
            let clip = scroll.contentView
            NSLayoutConstraint.activate([
                list.topAnchor.constraint(equalTo: document.topAnchor), list.leadingAnchor.constraint(equalTo: document.leadingAnchor),
                list.trailingAnchor.constraint(equalTo: document.trailingAnchor), list.bottomAnchor.constraint(equalTo: document.bottomAnchor),
                document.topAnchor.constraint(equalTo: clip.topAnchor), document.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
                document.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
            ])
            let item = NSTabViewItem(identifier: tab)
            item.label = Dependencies.tabTitle(tab)
            item.view = scroll
            tabView.addTabViewItem(item)
            scrolls[tab] = scroll
            lists[tab] = list
        }

        checkButton.bezelStyle = .rounded
        checkButton.controlSize = .small
        checkButton.target = self
        checkButton.action = #selector(checkTapped)
        checkNote.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        checkNote.textColor = .secondaryLabelColor
        for (button, action) in [(featuresButton, #selector(featuresTapped)), (againButton, #selector(againTapped)), (closeButton, #selector(closeTapped))] {
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
        }
        closeButton.keyEquivalent = "\r"

        let content = NSView()
        for view in [header, tabView, checkButton, checkNote, featuresButton, againButton, closeButton] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        for field in [header, checkNote] { field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            header.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            header.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            tabView.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 10),
            tabView.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 13),
            tabView.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -13),
            checkButton.topAnchor.constraint(equalTo: tabView.bottomAnchor, constant: 8),
            checkButton.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            checkNote.topAnchor.constraint(equalTo: checkButton.bottomAnchor, constant: 4),
            checkNote.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            checkNote.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            featuresButton.topAnchor.constraint(equalTo: checkNote.bottomAnchor, constant: 10),
            featuresButton.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            featuresButton.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            againButton.centerYAnchor.constraint(equalTo: featuresButton.centerYAnchor),
            againButton.leadingAnchor.constraint(equalTo: featuresButton.trailingAnchor, constant: 8),
            closeButton.centerYAnchor.constraint(equalTo: featuresButton.centerYAnchor),
            closeButton.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            closeButton.leadingAnchor.constraint(greaterThanOrEqualTo: againButton.trailingAnchor, constant: 12),
        ])
        window.contentView = content
        fit(in: screen)
        NotificationCenter.default.addObserver(forName: ModelDownloads.finished, object: nil, queue: .main) { [weak self] _ in
            if let self, self.window.isVisible { self.reload() }
        }
    }

    func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        window.recalculateKeyViewLoop()
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if asking { NSSound.beep() }
        return !asking
    }

    /// Kým beží `body` (výber súboru, otázka), okno nič nerobí a nedá sa zavrieť; `body` zavolá odovzdané „hotovo“.
    func whileAsking(_ body: (_ done: @escaping () -> Void) -> Void) {
        guard !asking, !closed else { return }
        asking = true
        updateButtons()
        body { [weak self] in
            guard let self else { return }
            self.asking = false
            self.updateButtons()
        }
    }

    private static func buttons(in view: NSView) -> [NSButton] {
        view.subviews.flatMap { ($0 as? NSButton).map { [$0] } ?? buttons(in: $0) }
    }

    private func updateButtons() {
        for list in lists.values {
            for button in Self.buttons(in: list) { button.isEnabled = !asking }
        }
        checkButton.isEnabled = !asking && !pending && !checking
        againButton.isEnabled = !asking && !refreshing
        closeButton.isEnabled = !asking
        updateFeaturesButton()
    }

    /// Vlastný dialóg: bez iného modálneho okna ako hárok tohto okna, inak (okno otvorené nad modálnym dialógom) ako ďalší
    /// modálny dialóg nad ním.
    private func present(_ sheet: (@escaping (NSApplication.ModalResponse) -> Void) -> Void, modal: () -> NSApplication.ModalResponse,
                         then: @escaping (NSApplication.ModalResponse) -> Void) {
        whileAsking { done in
            let finish: (NSApplication.ModalResponse) -> Void = { response in done(); then(response) }
            if NSApp.modalWindow == nil { sheet(finish) } else { finish(modal()) }
        }
    }

    /// Okno nikdy väčšie než viditeľná plocha; rozumné minimum.
    private func fit(in screen: NSRect) {
        window.contentMinSize = NSSize(width: min(560, screen.width), height: min(400, screen.height - 40))
        let wanted = window.frameRect(forContentRect: NSRect(origin: .zero, size: Self.contentSize)).size
        let size = NSSize(width: min(wanted.width, screen.width), height: min(wanted.height, screen.height))
        window.setFrame(NSRect(x: (screen.midX - size.width / 2).rounded(), y: (screen.midY - size.height / 2).rounded(),
                               width: size.width, height: size.height), display: false)
    }

    func select(_ tab: String) {
        if Dependencies.tabIDs.contains(tab) { tabView.selectTabViewItem(withIdentifier: tab) }
    }

    func present() {
        // Popri modálnom okne musí byť nad ním, inak by ostalo schované.
        window.level = NSApp.modalWindow != nil ? .modalPanel : .normal
        updateFeaturesButton()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    /// Okno Funkcie nie je panel pre modálny režim – počas modálneho okna by sa nedalo ovládať.
    private func updateFeaturesButton() {
        featuresButton.isEnabled = !asking && NSApp.modalWindow == nil
    }

    func windowDidBecomeKey(_ notification: Notification) {
        if NSApp.modalWindow == nil { window.level = .normal }
        updateFeaturesButton()
    }

    func windowWillClose(_ notification: Notification) {
        closed = true
        generation += 1
        // Až po dobehnutí akcie tlačidla, ktorá okno zavrela.
        DispatchQueue.main.async { if Self.shared === self { Self.shared = nil } }
    }

    // MARK: Obnova

    /// Zoznam hneď, verzie a správca balíkov sa dočítajú na pozadí.
    func reload() {
        _ = TranslateController.shared.statusPeek()   // stav Ollamy sa obnoví na pozadí
        _ = CloudController.shared.statusPeek()       // rclone sa zistí na pozadí
        let base = Dependencies.baseTools()
        let mine = begin(base)
        // Medzitým doinštalovaný alebo aktualizovaný rsync z Homebrew: zisťuje sa (spúšťa `rsync --version`) mimo
        // hlavného vlákna a zoznam sa dopočíta s novým.
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            RsyncTool.refresh()
            DispatchQueue.main.async {
                guard let self, !self.closed, mine == self.generation else { return }
                self.readDetails(Dependencies.baseTools(), generation: mine)
            }
        }
    }

    private func readDetails(_ base: [Dependencies.Tool], generation mine: Int) {
        Dependencies.toolsInBackground(base: base) { [weak self] list in
            guard let self, self.finish(list, generation: mine) else { return }
            // Kým stav Ollamy alebo rclone nebol známy, riadok hovorí „zisťujem…“: po zistení sa zoznam doplní.
            guard list.contains(where: { $0.found == L("zisťujem…") }) else { return }
            TranslateController.shared.refresh(force: false) { _ in
                CloudController.shared.refresh(force: false) { _ in
                    DispatchQueue.main.async {
                        if !self.closed, mine == self.generation { self.reload() }
                    }
                }
            }
        }
    }

    /// Nová obnova: ukáže predbežný zoznam a vráti jej číslo.
    func begin(_ base: [Dependencies.Tool]) -> Int {
        generation += 1
        render(base, pending: true)
        return generation
    }

    /// Výsledok obnovy s daným číslom; po zavretí okna alebo novšej obnove sa zahodí (false).
    @discardableResult
    func finish(_ list: [Dependencies.Tool], generation number: Int) -> Bool {
        guard !closed, number == generation else { return false }
        render(list, pending: false)
        return true
    }

    @objc private func againTapped() {
        guard !asking else { return }
        refreshing = true
        againButton.isEnabled = false
        // Ollama a model sa zisťujú podprocesom: najprv čerstvý stav, potom nový zoznam.
        TranslateController.shared.refresh(force: true) { [weak self] _ in
            CloudController.shared.refresh(force: true) { _ in
                guard let self, !self.closed else { return }
                self.refreshing = false
                self.updateButtons()
                self.reload()
            }
        }
    }

    @objc private func closeTapped() { window.performClose(nil) }

    @objc private func featuresTapped() {
        guard !asking else { return }
        window.close()
        Features.show()
    }

    /// Tlačidlo „Skontrolovať novšie verzie“: na pozadí sa opýta Homebrew a výsledok sa potichu pripíše pod nástroje.
    @objc private func checkTapped() {
        guard !checking, !closed, !pending, !asking else { return }
        checking = true
        render(current, pending: false)
        let entries = current.compactMap { tool -> (name: String, manager: ToolUpdates.Manager)? in
            tool.path != nil && !tool.version.isEmpty && ToolUpdates.spec(named: tool.name) != nil ? (tool.name, tool.manager) : nil
        }
        let installed = Dictionary(current.filter { !$0.version.isEmpty }.map { ($0.name, ToolUpdates.format($0.version, $0.name)) }, uniquingKeysWith: { first, _ in first })
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let results = ToolLatest.check(entries: entries, brew: RsyncInstaller.brewPath)
            DispatchQueue.main.async {
                ToolLatest.store(results, installed: installed)
                // Tlačidlo je výslovná žiadosť používateľa: obnoví sa aj podpísaný zoznam najnižších verzií.
                ToolMinimums.refreshIfNeeded(force: true, allowed: true) { changed in
                    guard let self, !self.closed else { return }
                    self.checking = false
                    self.latest = ToolLatest.stored
                    if changed { self.reload() } else { self.render(self.current, pending: self.pending) }
                }
            }
        }
    }

    // MARK: Obsah

    /// Vymení riadky na všetkých kartách; karty, vybraná karta aj posunutie ostávajú.
    func render(_ list: [Dependencies.Tool], pending: Bool) {
        // Zameranie na tlačidle riadku: riadky sa vymenia, preto si ho treba zapamätať (predbežný zoznam tlačidlá nemá).
        if let focused = window.firstResponder as? NSButton, let action = focused.identifier?.rawValue,
           let row = sequence(first: focused.superview, next: { $0?.superview }).compactMap({ $0 as? ToolRowView }).first {
            focusWanted = (row.toolID, action)
        }
        current = list
        self.pending = pending
        actions = []
        header.stringValue = !pending && list.allSatisfy { $0.isFine }
            ? L("Všetko, čo appka vie využiť, je nainštalované.")
            : L("Appka funguje aj bez označených nástrojov, len niektoré funkcie budú obmedzené. Príkazy spustite v Termináli a potom dajte Skontrolovať znova.")
        checkButton.title = checking ? L("Kontrolujem novšie verzie…") : L("Skontrolovať novšie verzie")
        checkButton.isEnabled = !pending && !checking
        if let checked = latest.checked {
            let formatter = DateFormatter()
            formatter.dateStyle = .short
            formatter.timeStyle = .short
            checkNote.stringValue = L("Posledná kontrola novších verzií: \(formatter.string(from: checked)). Pýta sa len Homebrew, ktorým bol nástroj nainštalovaný, z jeho lokálnych zoznamov (brew update ich obnoví); nič sa nesťahuje ani neinštaluje.")
        } else {
            checkNote.stringValue = ""
        }
        for tab in Dependencies.tabIDs {
            guard let stack = lists[tab], let scroll = scrolls[tab] else { continue }
            let offset = scroll.contentView.bounds.origin.y
            for view in stack.arrangedSubviews {
                stack.removeArrangedSubview(view)
                view.removeFromSuperview()
            }
            let tools = list.filter { Dependencies.tab(of: $0.id) == tab }
            for (index, tool) in tools.enumerated() {
                if index > 0 {
                    let line = NSBox()
                    line.boxType = .separator
                    stack.addArrangedSubview(line)
                    line.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
                }
                let row = row(tool, pending: pending)
                stack.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
            }
            let count = Dependencies.problems(tools)
            tabView.tabViewItem(at: tabView.indexOfTabViewItem(withIdentifier: tab)).label =
                Dependencies.tabTitle(tab) + (count > 0 ? " (\(count))" : "")
            if scroll.window != nil, let document = scroll.documentView {
                window.contentView?.layoutSubtreeIfNeeded()
                let limit = max(0, document.frame.height - scroll.contentView.bounds.height)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: min(offset, limit)))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
        }
        updateButtons()
        window.recalculateKeyViewLoop()
        restoreFocus()
    }

    private func restoreFocus() {
        guard let wanted = focusWanted else { return }
        // Používateľ sa medzitým presunul inam: zameranie sa mu neberie.
        guard window.firstResponder === window || window.firstResponder == nil else { focusWanted = nil; return }
        let row = lists[selectedTab]?.arrangedSubviews.compactMap { $0 as? ToolRowView }.first { $0.toolID == wanted.tool }
        if let button = row.map({ Self.buttons(in: $0) })?.first(where: { $0.identifier?.rawValue == wanted.action }) {
            window.makeFirstResponder(button)
            focusWanted = nil
        } else if !pending {
            focusWanted = nil
        }
    }

    private func label(_ text: String, small: Bool = false, bold: Bool = false, secondary: Bool = false, selectable: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        let size = small ? NSFont.smallSystemFontSize : NSFont.systemFontSize
        field.font = bold ? .boldSystemFont(ofSize: size) : .systemFont(ofSize: size)
        if secondary { field.textColor = .secondaryLabelColor }
        field.isSelectable = selectable
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    /// Jeden riadok s cestou: skráti sa uprostred, celý je v bublinovej nápovede a dá sa označiť.
    private func pathLabel(_ text: String, secondary: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        if secondary { field.textColor = .secondaryLabelColor }
        field.lineBreakMode = .byTruncatingMiddle
        field.maximumNumberOfLines = 1
        field.cell?.usesSingleLineMode = true
        field.isSelectable = true
        field.toolTip = text
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    private func button(_ id: String, _ title: String, _ action: @escaping () -> Void) -> NSButton {
        let handler = ButtonAction(action)
        actions.append(handler)
        let button = NSButton(title: title, target: handler, action: #selector(ButtonAction.fire))
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.identifier = NSUserInterfaceItemIdentifier(id)
        button.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        return button
    }

    private func row(_ tool: Dependencies.Tool, pending: Bool) -> ToolRowView {
        let detecting = tool.found == L("zisťujem…")
        let symbol = detecting ? "ellipsis.circle" : tool.isFine ? "checkmark.circle.fill" : (tool.found == nil ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
        let mark = NSImageView()
        mark.image = NSImage(systemSymbolName: symbol, accessibilityDescription: detecting ? L("zisťujem…") : tool.isFine ? L("nainštalované") : L("chýba"))
        mark.contentTintColor = detecting ? .secondaryLabelColor : tool.isFine ? .systemGreen : (tool.found == nil ? .systemRed : .systemOrange)
        mark.widthAnchor.constraint(equalToConstant: 20).isActive = true

        var views: [NSView] = [label(tool.name, bold: true)]
        if !tool.purpose.isEmpty { views.append(label(tool.purpose, small: true, secondary: true)) }
        if let line = Dependencies.detailLine(tool, pending: pending) { views.append(pathLabel(line)) }
        if tool.found == nil {
            views.append(label(L("chýba") + " – " + tool.hint, selectable: true))
        } else if let warning = tool.warning {
            views.append(label(warning, selectable: true))
            if !tool.hint.isEmpty { views.append(label(tool.hint, small: true, selectable: true)) }
        }
        var link: NSTextField?
        if let note = tool.note { views.append(label(note, small: true, secondary: true)) }
        // Pribalený rsync sa nehľadá v Homebrew ani na stránke: mení sa s appkou.
        let bundled = tool.name == "rsync" && tool.path != nil && tool.path == RsyncTool.bundledPath
        if !bundled, !pending, tool.found != nil, !tool.version.isEmpty, latest.checked != nil, let spec = ToolUpdates.spec(named: tool.name) {
            // Tichý riadok po kontrole novších verzií: nič sa nevyskakuje, len sa pripíše pod nástroj.
            let found = ToolLatest.visible(latest.results, installedThen: latest.installed, name: tool.name, installedNow: ToolUpdates.format(tool.version, tool.name))
            switch found.kind {
            case .newer: views.append(label(L("Je novšia verzia \(found.version)"), bold: true))
            case .current: views.append(label(L("Podľa Homebrew je aktuálna"), small: true, secondary: true))
            case .unknown:
                if tool.manager == .manual, spec.downloadURL.hasPrefix("https://"), let url = URL(string: spec.downloadURL) {
                    views.append(label(L("Novšia verzia: nedá sa zistiť (nainštalované ručne) –"), small: true, secondary: true))
                    let field = NSTextField(labelWithAttributedString: NSAttributedString(string: spec.downloadURL, attributes: [
                        .link: url, .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)]))
                    field.allowsEditingTextAttributes = true
                    field.isSelectable = true
                    field.lineBreakMode = .byTruncatingMiddle
                    field.toolTip = spec.downloadURL
                    field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
                    link = field
                    views.append(field)
                } else {
                    views.append(label(L("Novšia verzia: nedá sa zistiť"), small: true, secondary: true))
                }
            }
        }
        if let line = Dependencies.customLine(tool) {
            // Platná cesta na jeden riadok; pri neplatnej je dôležitý dôvod, preto sa zalomí.
            if tool.custom.path != nil {
                views.append(pathLabel(line, secondary: true))
                views.append(label(L("vlastná cesta – aktualizujte si ho sami"), small: true, secondary: true))
            } else {
                views.append(label(line, small: true, selectable: true))
            }
        }
        var buttons: [NSView] = []
        if !pending, bundled {
            if RsyncInstaller.brewRsyncPresent {
                buttons.append(button("update", L("Aktualizovať")) { [weak self] in
                    self?.whileAsking { done in
                        ToolUpdates.confirmAndUpdate(tool: "rsync", manager: .homebrewFormula("rsync"))
                        done()
                    }
                })
            } else {
                buttons.append(button("install", L("Nainštalovať cez Homebrew")) { [weak self] in
                    self?.whileAsking { done in
                        RsyncInstaller.prompt()
                        done()
                    }
                })
            }
        } else if !pending, tool.found != nil, tool.custom.path == nil, let spec = ToolUpdates.spec(named: tool.name) {
            if tool.manager == .manual {
                buttons.append(button("update", L("Otvoriť stránku")) { ToolUpdates.openDownloadPage(spec) })
            } else {
                buttons.append(button("update", L("Aktualizovať")) { [weak self] in
                    self?.whileAsking { done in
                        ToolUpdates.confirmAndUpdate(tool: tool.name, manager: tool.manager)
                        done()
                    }
                })
            }
        }
        if !pending, tool.name == "Ollama", tool.found == nil {
            buttons.append(button("install", OllamaInstall.title) { [weak self] in
                self?.whileAsking { done in
                    OllamaInstall.run()
                    done()
                }
            })
        }
        if !pending, tool.toolID != nil {
            buttons.append(button("pick", L("Vybrať cestu…")) { [weak self] in self?.choosePath(tool) })
            if tool.custom.path != nil || tool.custom.reason != nil {
                buttons.append(button("reset", L("Vrátiť predvolené")) { [weak self] in self?.changePath(tool, nil) })
            }
        }
        if !buttons.isEmpty {
            let line = NSStackView(views: buttons)
            line.spacing = 6
            views.append(line)
        }

        let text = NSStackView(views: views)
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 3
        for view in views where view is NSTextField && view !== link {
            view.widthAnchor.constraint(equalTo: text.widthAnchor).isActive = true
        }
        link?.widthAnchor.constraint(lessThanOrEqualTo: text.widthAnchor).isActive = true
        text.setHuggingPriority(.defaultLow, for: .horizontal)
        let row = ToolRowView()
        row.toolID = tool.id
        row.orientation = .horizontal
        row.addArrangedSubview(mark)
        row.addArrangedSubview(text)
        row.alignment = .top
        row.spacing = 8
        row.distribution = .fill
        return row
    }

    // MARK: Vlastná cesta

    private func choosePath(_ tool: Dependencies.Tool) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = true   // program leží vo vnútri balíka .app (Contents/MacOS)
        panel.message = L("Vybrať cestu…") + " – " + tool.name
        let currentPath = tool.custom.path ?? tool.path ?? ""
        panel.directoryURL = URL(fileURLWithPath: currentPath.hasPrefix("/") ? (currentPath as NSString).deletingLastPathComponent : "/usr/local/bin")
        present({ panel.beginSheetModal(for: window, completionHandler: $0) }, modal: { panel.runModal() }) { [weak self] response in
            if response == .OK, let url = panel.url { self?.changePath(tool, url.path) }
        }
    }

    /// „Vybrať cestu…“ / „Vrátiť predvolené“: overí sa hneď, neplatná cesta sa neuloží a ukáže sa dôvod; inak sa zoznam obnoví.
    private func changePath(_ tool: Dependencies.Tool, _ path: String?) {
        guard !closed, let id = tool.toolID else { return }
        if let reason = Dependencies.applyPath(toolID: id, path: path) {
            let problem = NSAlert()
            problem.messageText = L("Vybrať cestu…")
            problem.informativeText = reason
            problem.addButton(withTitle: "OK")
            present({ problem.beginKeyedSheet(for: window, completionHandler: $0) }, modal: { problem.runKeyed() }) { _ in }
            return
        }
        reload()
    }
}
#endif
