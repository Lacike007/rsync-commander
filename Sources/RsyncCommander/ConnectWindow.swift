// Len macOS: tento súbor potrebuje AppKit.
#if canImport(AppKit)
import AppKit

/// Okno „Pripojiť sa k serveru“: karta Server (SSH/SFTP, SMB, AFP, NFS) a karta Cloud (úložiská cez rclone). Vlastné okno (nie NSAlert),
/// aby mala každá karta svoje tlačidlá a Enter na karte Cloud nikdy nespustil pripojenie k serveru. Stav cloudu sa číta až pri prvom
/// zobrazení karty Cloud (karta Server sa otvorí bez rclone a bez Kľúčenky).
final class ConnectWindow: NSObject, NSTabViewDelegate {
    enum Tab: Int { case server, cloud }
    enum Result: Equatable { case connect, cancel, importFileZilla, tools, cloud(String) }

    let panel: NSPanel
    let kind = NSPopUpButton()
    let server = NSTextField(string: "")
    let user = NSTextField(string: "")
    let port = NSTextField(string: "")
    let folder = NSTextField(string: "")
    let favorite = NSButton(checkboxWithTitle: L("Pridať do obľúbených (len SSH)"), target: nil, action: nil)
    let name = NSTextField(string: "")
    let key = NSTextField(string: "")
    let cloud = CloudStoragesView()
    let tabs = NSTabView()
    let connectButton = NSButton(title: L("Pripojiť"), target: nil, action: nil)
    let cancelButton = NSButton(title: L("Zrušiť"), target: nil, action: nil)
    private var importButton: NSButton?
    private weak var parent: NSWindow?
    private var finished: ((Result) -> Void)?
    private var result = Result.cancel

    /// Polia, ktoré vyplní hľadanie v sieti.
    private var discoveryFields: (kind: NSPopUpButton, server: NSTextField, port: NSTextField, button: NSButton)?
    private var discovery: Discovery?
    /// Číslo kontroly dostupnosti servera; zavretie okna ho zvýši, takže neskorý výsledok sa zahodí.
    private var pingGeneration = 0
    private var pingCancel: ServerPing.Cancel?
    private var pingRecheck: (() -> Void)?
    private var pingObservers: [NSObjectProtocol] = []

    init(panePath: String, tab: Tab) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        panel.title = L("Pripojiť sa k serveru")
        build(panePath: panePath, tab: tab)
    }

    private func build(panePath: String, tab: Tab) {
        kind.addItems(withTitles: ["SSH / SFTP", L("SMB (Windows, NAS)"), "AFP", "NFS"])
        server.placeholderString = "server.example.com"
        user.placeholderString = NSUserName()
        port.placeholderString = "22"
        folder.placeholderString = L("/var/www  (prázdne = domovský priečinok)")
        favorite.state = .on
        name.placeholderString = L("Názov v obľúbených (nepovinné)")
        key.placeholderString = L("nepovinné – napr. ~/.ssh/id_ed25519")
        let chooseKey = NSButton(title: L("Vybrať…"), target: self, action: #selector(chooseKeyFile))
        chooseKey.bezelStyle = .rounded
        let keyRow = NSStackView(views: [key, chooseKey])
        keyRow.orientation = .horizontal
        keyRow.spacing = 6
        // Počítače v sieti ohlásené cez Bonjour (SSH, SMB) – výber vyplní server, port a typ.
        let nearby = NSButton(title: L("V sieti…"), target: self, action: #selector(findNearby(_:)))
        nearby.bezelStyle = .rounded
        nearby.toolTip = L("Nájde počítače v miestnej sieti, ktoré ohlasujú SSH alebo zdieľanie súborov (Bonjour / mDNS)")
        let serverRow = NSStackView(views: [server, nearby])
        serverRow.orientation = .horizontal
        serverRow.spacing = 6
        discoveryFields = (kind, server, port, nearby)
        // Odpovedá SSH port servera? Obyčajné TCP spojenie na pozadí, nič sa neprihlasuje.
        let pingLabel = NSTextField(labelWithString: "")
        pingLabel.lineBreakMode = .byTruncatingTail
        let pingButton = NSButton(title: L("Overiť znova"), target: self, action: #selector(recheckPing))
        pingButton.bezelStyle = .rounded
        pingButton.controlSize = .small
        pingButton.toolTip = L("Skúsi obyčajné TCP spojenie na port SSH servera: preloží meno (DNS dotaz) a krátko sa pripojí; neprihlasuje sa a nič neposiela")
        let pingRow = NSStackView(views: [pingLabel, pingButton])
        pingRow.orientation = .horizontal
        pingRow.spacing = 8
        pingGeneration += 1
        // Kontrola beží `ssh -G` (vyhodnocuje aj `Match exec` z konfigurácie), preto sa nespúšťa pri každom opustení poľa:
        // pri otvorení okna, po výbere z „V sieti…“ a na „Overiť znova“ hneď; pri ručnom písaní až 1 s po skončení úprav
        // a len keď sa hodnota od poslednej kontroly zmenila.
        var lastKey: String?
        var debounce: DispatchWorkItem?
        func recheck(manual: Bool = true) {
            debounce?.cancel()
            var host = server.stringValue.trimmingCharacters(in: .whitespaces)
            let login = user.stringValue.trimmingCharacters(in: .whitespaces)
            if kind.indexOfSelectedItem != 0 || host.isEmpty || !ServerPing.isValidAlias(host) {
                pingGeneration += 1
                pingCancel?.cancel()
                lastKey = nil
                pingLabel.stringValue = ""
                pingButton.isEnabled = kind.indexOfSelectedItem == 0
                return
            }
            if !login.isEmpty && !host.contains("@") && SSH.isValidHost("\(login)@\(host)") { host = "\(login)@\(host)" }
            let number = Int(port.stringValue.trimmingCharacters(in: .whitespaces))
            let checked = ServerPing.checkKey(alias: host, port: number)
            if !manual && !ServerPing.needsCheck(key: checked, last: lastKey) { return }
            lastKey = checked
            pingGeneration += 1
            pingCancel?.cancel()
            let cancel = ServerPing.Cancel()
            pingCancel = cancel
            let generation = pingGeneration
            func show(_ status: ServerPing.Status) {
                let look = ServerPing.description(status)
                let text = NSMutableAttributedString(string: "● ", attributes: [.foregroundColor: look.color])
                text.append(NSAttributedString(string: look.text, attributes: [.foregroundColor: NSColor.secondaryLabelColor]))
                pingLabel.attributedStringValue = text
            }
            show(.checking)
            pingButton.isEnabled = false
            // Mimo hlavného vlákna (preklad mena a spojenie trvajú až 8 s); výsledok sa vráti na hlavné vlákno.
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                ServerPing.checkAll([(host, number)], cancel: cancel) { _, status in
                    DispatchQueue.main.async {
                        guard let self, self.pingGeneration == generation, self.discoveryFields != nil else { return }
                        show(status)
                        pingButton.isEnabled = true
                    }
                }
            }
        }
        pingRecheck = { recheck(manual: true) }
        // Po úprave servera, portu či používateľa sa overí znova po 1 s (Enter v poli ostáva na „Pripojiť“).
        for field in [server, port, user] {
            pingObservers.append(NotificationCenter.default.addObserver(forName: NSControl.textDidEndEditingNotification, object: field, queue: .main) { [weak self] _ in
                debounce?.cancel()
                let item = DispatchWorkItem { [weak self] in
                    guard let self, self.pingRecheck != nil, self.discoveryFields != nil else { return }
                    recheck(manual: false)
                }
                debounce = item
                DispatchQueue.main.asyncAfter(deadline: .now() + ServerPing.typingDebounce, execute: item)
            })
        }
        kind.target = self
        kind.action = #selector(recheckPing)

        if let current = RemoteLocation(panePath) {
            let parts = current.host.split(separator: "@", maxSplits: 1).map(String.init)
            server.stringValue = parts.last ?? current.host
            if parts.count == 2 { user.stringValue = parts[0] }
            folder.stringValue = current.path
            if let saved = SSH.port(for: current.host) { port.stringValue = "\(saved)" }
            if let savedKey = SSH.keyFile(for: current.host) { key.stringValue = savedKey }
            name.stringValue = Preferences.favoriteNames[current.full] ?? ""
        }

        func label(_ text: String) -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.alignment = .right
            return field
        }
        let grid = NSGridView(views: [
            [label(L("Typ:")), kind],
            [label("Server:"), serverRow],
            [NSGridCell.emptyContentView, pingRow],
            [label(L("Používateľ:")), user],
            [label("Port:"), port],
            [label(L("Kľúčový súbor:")), keyRow],
            [label(L("Priečinok:")), folder],
            [label(L("Názov:")), name],
            [NSGridCell.emptyContentView, favorite],
        ])
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        server.widthAnchor.constraint(equalToConstant: 300).isActive = true
        port.widthAnchor.constraint(equalToConstant: 70).isActive = true
        grid.cell(for: port)?.xPlacement = .leading
        grid.cell(for: kind)?.xPlacement = .leading
        grid.setFrameSize(grid.fittingSize)
        for (button, action) in [(connectButton, #selector(connectTapped)), (cancelButton, #selector(cancelTapped))] {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
        }
        cancelButton.keyEquivalent = "\u{1b}"
        var buttons: [NSView] = []
        if FileZillaImport.isAvailable {
            let importer = NSButton(title: L("Importovať z FileZilly…"), target: self, action: #selector(importTapped))
            importer.bezelStyle = .rounded
            importButton = importer
            buttons.append(importer)
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        buttons += [spacer, cancelButton, connectButton]
        let info = NSTextField(wrappingLabelWithString: L("SSH / SFTP: prehliadanie a prenos cez rsync. Použite tie isté údaje ako pre SFTP; server musí mať nainštalovaný rsync. SMB, AFP a NFS pripojí Finder ako disk a nájdete ho potom v ponuke Disky."))
        let width = max(grid.fittingSize.width, 460)
        info.preferredMaxLayoutWidth = width
        info.textColor = .secondaryLabelColor
        let buttonRow = NSStackView(views: buttons)
        buttonRow.orientation = .horizontal
        let serverPage = page([info, grid, buttonRow])
        buttonRow.widthAnchor.constraint(equalToConstant: width).isActive = true
        info.widthAnchor.constraint(equalToConstant: width).isActive = true

        cloud.onClose = { [weak self] in self?.end(.cancel) }
        cloud.onTools = { [weak self] in self?.end(.tools) }
        cloud.onOpen = { [weak self] storage in self?.end(.cloud(storage)) }
        cloud.build(width: width)
        let cloudPage = page([cloud.view])

        // Rozmer kariet sa určí vopred a počas zobrazenia sa nemení (väčšia z oboch).
        let sizes = [serverPage.frame.size, cloudPage.frame.size]
        for (index, content) in [serverPage, cloudPage].enumerated() {
            let item = NSTabViewItem(identifier: index)
            item.label = index == 0 ? L("Server") : L("Cloud")
            item.view = content
            tabs.addTabViewItem(item)
        }
        tabs.translatesAutoresizingMaskIntoConstraints = false
        tabs.widthAnchor.constraint(equalToConstant: sizes.map(\.width).max()! + 20).isActive = true
        tabs.heightAnchor.constraint(equalToConstant: sizes.map(\.height).max()! + 40).isActive = true
        let all = NSStackView(views: [tabs])
        all.orientation = .vertical
        all.edgeInsets = NSEdgeInsets(top: 14, left: 14, bottom: 12, right: 14)
        panel.contentView = all
        tabs.delegate = self
        panel.autorecalculatesKeyViewLoop = true
        tabs.selectTabViewItem(at: tab.rawValue)
        tabChanged()
        recheck()
        AlertKeys.attach(window: panel) { [weak self] in self?.keyButtons ?? [] }
        all.layoutSubtreeIfNeeded()
        panel.setContentSize(all.fittingSize)
    }

    /// Obsah karty: prvky pod sebou s okrajom, prichytené vľavo hore (kartu roztiahne NSTabView, obsah sa v nej nehýbe).
    private func page(_ views: [NSView]) -> NSView {
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: content.trailingAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: content.bottomAnchor),
        ])
        content.setFrameSize(stack.fittingSize)
        return content
    }

    var selectedTab: Tab { tabs.selectedTabViewItem.flatMap { Tab(rawValue: tabs.indexOfTabViewItem($0)) } ?? .server }

    /// Tlačidlá viditeľnej karty (šípky a Tab medzi nimi, Esc stlačí zrušenie).
    private var keyButtons: [NSButton] {
        selectedTab == .server ? [importButton, cancelButton, connectButton].compactMap { $0 } : cloud.keyButtons
    }

    func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) { tabChanged() }

    private func tabChanged() {
        let isCloud = selectedTab == .cloud
        connectButton.keyEquivalent = isCloud ? "" : "\r"
        cloud.setDefault(isCloud)
        panel.defaultButtonCell = (isCloud ? cloud.primaryButton : connectButton).cell as? NSButtonCell
        if isCloud {
            cloud.load()
            panel.makeFirstResponder(cloud.table)
        } else {
            panel.makeFirstResponder(server)
        }
        panel.initialFirstResponder = isCloud ? cloud.table : server
    }

    func begin(on window: NSWindow, completion: @escaping (Result) -> Void) {
        parent = window
        finished = completion
        window.beginSheet(panel) { [weak self] _ in self?.closed() }
    }

    /// Len pre --cloud-selftest: obsluha dokončenia bez zobrazenia listu (nič sa neukáže na obrazovke).
    func testBegin(completion: @escaping (Result) -> Void) { finished = completion }
    func testEnter() -> Bool {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                     characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
        return panel.performKeyEquivalent(with: event)
    }

    private func end(_ value: Result) {
        result = value
        if let parent { parent.endSheet(panel) } else { closed() }
    }

    private func closed() {
        cloud.close()   // neskorý stav z rclone sa zahodí
        discoveryFields = nil
        discovery = nil
        pingGeneration += 1
        pingCancel?.cancel()
        pingCancel = nil
        pingRecheck = nil
        pingObservers.forEach { NotificationCenter.default.removeObserver($0) }
        pingObservers = []
        panel.orderOut(nil)
        let done = finished
        finished = nil
        done?(result)
    }

    @objc private func connectTapped() { end(.connect) }
    @objc private func cancelTapped() { end(.cancel) }
    @objc private func importTapped() { end(.importFileZilla) }

    @objc private func findNearby(_ sender: NSButton) {
        guard discovery == nil else { return }
        sender.isEnabled = false
        sender.title = L("Hľadám…")
        let search = Discovery()
        discovery = search
        search.search { [weak self, weak sender] found in
            guard let self, let sender else { return }
            self.discovery = nil
            sender.isEnabled = true
            sender.title = L("V sieti…")
            let menu = NSMenu()
            if found.isEmpty {
                let none = NSMenuItem(title: L("V sieti sa nič nenašlo (SSH, SMB)"), action: nil, keyEquivalent: "")
                none.isEnabled = false
                menu.addItem(none)
            }
            for item in found {
                let entry = NSMenuItem(title: "\(item.name) – \(item.host)\(item.port == 22 || item.port == 445 ? "" : ":\(item.port)") (\(item.kind == "smb" ? "SMB" : "SSH"))",
                                       action: #selector(self.nearbyChosen(_:)), keyEquivalent: "")
                entry.target = self
                entry.representedObject = item
                menu.addItem(entry)
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
        }
    }

    @objc private func nearbyChosen(_ sender: NSMenuItem) {
        guard let item = sender.representedObject as? Discovery.Found, let fields = discoveryFields else { return }
        fields.server.stringValue = item.host
        fields.kind.selectItem(at: item.kind == "smb" ? 1 : 0)
        fields.port.stringValue = item.kind == "ssh" && item.port != 22 ? "\(item.port)" : ""
        pingRecheck?()
    }

    @objc private func recheckPing() { pingRecheck?() }

    @objc private func chooseKeyFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        panel.message = L("Vyberte súbor so súkromným kľúčom (nie .pub)")
        panel.prompt = L("Vybrať")
        if panel.runModal() == .OK, let url = panel.url {
            key.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }
}
#endif
