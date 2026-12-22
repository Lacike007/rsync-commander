// Len macOS: tento súbor potrebuje AppKit.
#if canImport(AppKit)
import AppKit

/// Okná cloudu: karta „Cloud“ v okne „Pripojiť sa k serveru“ (zoznam úložísk, Pridať, Odstrániť, Otvoriť v paneli) a pridanie
/// úložiska. Texty z cloudu aj z rclone sú nedôveryhodné: ukazujú sa ako čistý text (`CloudAddress.display`).
/// Pole s tajomstvom je `NSSecureTextField` a po odoslaní sa vyprázdni; tajomstvo sa nikdy nedostane do hlásenia ani do riadku Prenosov.

/// Obsah karty Cloud: zoznam nastavených úložísk, alebo vysvetlenie, keď rclone chýba.
final class CloudStoragesView: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let view = NSStackView()
    let table = NSTableView()
    let note = NSTextField(wrappingLabelWithString: "")
    let missingText = NSTextField(wrappingLabelWithString: "")
    let addButton = NSButton(title: L("Pridať…"), target: nil, action: nil)
    let removeButton = NSButton(title: L("Odstrániť…"), target: nil, action: nil)
    let openButton = NSButton(title: L("Otvoriť v paneli"), target: nil, action: nil)
    let toolsButton = NSButton(title: L("Pomocné nástroje…"), target: nil, action: nil)
    let closeButton = NSButton(title: L("Zavrieť"), target: nil, action: nil)
    private var listViews: [NSView] = []
    private var status = CloudStatus()
    private var addDialog: CloudAddDialog?
    private var pendingAdded: String?   // práve pridané úložisko: po načítaní sa vyberie
    private var isDefault = false
    private(set) var loaded = false
    private var closed = false
    var onOpen: ((String) -> Void)?
    var onClose: (() -> Void)?
    var onTools: (() -> Void)?

    /// rclone chýba, je príliš starý alebo nedôveryhodný (alebo sa nedá spustiť jadro): vysvetlenie, ako ho doplniť.
    static func missingExplanation(_ status: CloudStatus) -> String {
        if let problem = status.engineProblem { return CloudAddress.display(problem, limit: 600) }
        let text: String
        if status.untrusted {
            text = L("rclone na zadanej ceste nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie ho môcť meniť nikto iný).")
        } else if status.found {
            text = L("rclone je príliš starý (\(status.version ?? "?"), treba aspoň \(status.minimum)). Aktualizujte ho (rclone.org).")
        } else {
            text = L("rclone nie je nainštalovaný. Je to voliteľný nástroj, ktorý appka nebalí; nainštalujte ho z rclone.org.")
        }
        let hint = RsyncInstaller.brewPath != nil ? "brew install rclone" : "https://rclone.org/downloads/"
        return text + "\n\n" + L("Inštalácia:") + "\n" + hint
    }

    func build(width: CGFloat) {
        let info = NSTextField(wrappingLabelWithString: L("Súbory zostávajú v cloude; appka ich len zobrazuje a kopíruje (F5) medzi cloudom a týmto počítačom. Úložisko otvoríte v paneli ako cloud://názov/."))
        let how = NSTextField(wrappingLabelWithString: L("Cloudové úložiská (S3, OneDrive, Dropbox, Google Drive, Proton Drive) fungujú cez program rclone (licencia MIT)."))
        for label in [info, how, note, missingText] { label.preferredMaxLayoutWidth = width }
        how.textColor = .secondaryLabelColor
        missingText.isSelectable = true
        for (id, title, share) in [("name", L("Názov"), 0.38), ("service", L("Služba"), 0.58)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title
            column.width = width * share
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = false
        table.target = self
        table.doubleAction = #selector(openTapped)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: 180).isActive = true
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        note.textColor = .secondaryLabelColor
        for (button, action) in [(addButton, #selector(addTapped)), (removeButton, #selector(removeTapped)), (openButton, #selector(openTapped)),
                                 (toolsButton, #selector(toolsTapped)), (closeButton, #selector(closeTapped))] {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
        }
        closeButton.keyEquivalent = "\u{1b}"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        // Dva rady: pri dlhších prekladoch by sa päť tlačidiel do jedného nezmestilo.
        let manage = NSStackView(views: [addButton, removeButton, toolsButton])
        manage.orientation = .horizontal
        let done = NSStackView(views: [spacer, closeButton, openButton])
        done.orientation = .horizontal
        listViews = [info, scroll, note, addButton, removeButton, openButton]
        view.setViews([how, info, missingText, scroll, note, manage, done], in: .leading)
        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 10
        done.widthAnchor.constraint(equalToConstant: width).isActive = true
        missingText.widthAnchor.constraint(equalToConstant: width).isActive = true
        showMissing(false)
        addButton.isEnabled = false
        updateButtons()
    }

    private func showMissing(_ missing: Bool) {
        listViews.forEach { $0.isHidden = missing }
        missingText.isHidden = !missing
        toolsButton.isHidden = !missing
        setDefault(isDefault)
    }

    var isMissing: Bool { !missingText.isHidden }
    var primaryButton: NSButton { isMissing ? toolsButton : openButton }
    var keyButtons: [NSButton] { (isMissing ? [toolsButton, closeButton] : [addButton, removeButton, openButton, closeButton]).filter { $0.isEnabled } }

    /// Enter patrí tlačidlu tejto karty len vtedy, keď je zobrazená.
    func setDefault(_ on: Bool) {
        isDefault = on
        for button in [addButton, removeButton, openButton, toolsButton] { button.keyEquivalent = "" }
        if on { primaryButton.keyEquivalent = "\r" }
    }

    /// Stav sa číta raz, pri prvom zobrazení karty (na pozadí).
    func load() {
        guard !loaded else { return }
        loaded = true
        note.stringValue = L("Zisťujem cloud…")
        CloudController.shared.refresh(force: true) { [weak self] fresh in self?.apply(fresh) }
    }

    func close() { closed = true }

    /// Len pre --cloud-selftest a --dialog-snapshots: stav ukázať bez jadra.
    func testApply(_ status: CloudStatus) { loaded = true; apply(status) }

    private func apply(_ new: CloudStatus) {
        guard !closed else { return }   // okno sa medzitým zavrelo
        status = new
        table.reloadData()
        if !new.isReady {
            missingText.stringValue = Self.missingExplanation(new)
            showMissing(true)
            if isDefault { view.window?.defaultButtonCell = toolsButton.cell as? NSButtonCell }
            return
        }
        showMissing(false)
        if !new.message.isEmpty {
            note.stringValue = new.message
        } else if new.remotes.isEmpty {
            note.stringValue = L("Zatiaľ nie je nastavené žiadne úložisko. Pridajte ho tlačidlom Pridať…")
        } else {
            note.stringValue = L("rclone \(new.version ?? "?")")
        }
        addButton.isEnabled = new.message.isEmpty
        selectAdded()
        updateButtons()
    }

    /// Pridané úložisko: zoznam sa načíta znova a nové sa vyberie, „Otvoriť v paneli“ je predvolené tlačidlo.
    func added(_ name: String?) {
        pendingAdded = name
        refresh()
    }

    private func selectAdded() {
        guard let name = pendingAdded, let index = status.remotes.firstIndex(where: { $0.name == name }) else { return }
        pendingAdded = nil
        table.selectRowIndexes([index], byExtendingSelection: false)
        table.scrollRowToVisible(index)
        note.stringValue = L("Úložisko „\(name)“ je pripojené.")
        setDefault(isDefault)
        view.window?.makeFirstResponder(table)
    }

    private func updateButtons() {
        let has = table.selectedRow >= 0 && table.selectedRow < status.remotes.count
        removeButton.isEnabled = has
        openButton.isEnabled = has
    }

    private var selectedName: String? { table.selectedRow >= 0 && table.selectedRow < status.remotes.count ? status.remotes[table.selectedRow].name : nil }

    /// Načíta zoznam znova (po pridaní alebo odstránení).
    private func refresh() {
        note.stringValue = L("Načítavam…")
        CloudController.shared.refresh(force: true) { [weak self] fresh in self?.apply(fresh) }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { status.remotes.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < status.remotes.count, let column = tableColumn else { return nil }
        let remote = status.remotes[row]
        let cell = NSTextField(labelWithString: column.identifier.rawValue == "name" ? remote.name
            : CloudAddress.display(remote.service.map(Cloud.serviceTitle) ?? remote.type, limit: 80))
        cell.lineBreakMode = .byTruncatingTail
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    @objc private func addTapped() {
        let services = status.services.isEmpty
            ? Cloud.knownServices.map { CloudService(id: $0, label: $0, kind: $0 == "s3" ? "keys" : ($0 == "protondrive" ? "login" : "oauth"), experimental: $0 == "protondrive") }
            : status.services
        let dialog = CloudAddDialog(existing: status.remotes.map(\.name), services: services)
        addDialog = dialog
        guard let window = view.window else { return }
        dialog.begin(on: window) { [weak self] added in
            let name = self?.addDialog?.addedName
            self?.addDialog = nil
            if added { self?.added(name) }
        }
    }

    @objc private func removeTapped() {
        guard let name = selectedName else { return }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Odstrániť úložisko „\(name)“ z appky?")
        alert.informativeText = L("Súbory v cloude ostanú. Odstráni sa len prístup k úložisku; na ďalšie použitie sa treba znova prihlásiť.")
        alert.addButton(withTitle: L("Zrušiť"))
        alert.addButton(withTitle: L("Odstrániť"))
        alert.buttons[1].hasDestructiveAction = true
        alert.buttons[0].keyEquivalent = "\r"
        alert.buttons[1].keyEquivalent = ""
        guard let window = view.window else { return }
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self, response == .alertSecondButtonReturn else { return }
            self.removeButton.isEnabled = false
            CloudController.shared.perform(["cmd": "remove", "remote": name, "confirm": true]) { [weak self] error in
                guard let self else { return }
                if let error {
                    let failure = NSAlert()
                    failure.messageText = L("Nepodarilo sa")
                    failure.informativeText = CloudAddress.display(error, limit: 600)
                    failure.addButton(withTitle: "OK")
                    if let window = self.view.window { failure.beginKeyedSheet(for: window) }
                }
                self.refresh()
            }
        }
    }

    @objc private func openTapped() {
        guard let name = selectedName else { return }
        onOpen?(name)
    }

    @objc private func toolsTapped() { onTools?() }
    @objc private func closeTapped() { onClose?() }
}

/// Pridanie úložiska: služba, názov (predvolený podľa služby) a údaje; prihlásenie v prehliadači sa dá zastaviť.
/// Ďalšie otázky rclone (napr. ktorý disk OneDrive) sa pýtajú priamo v okne.
final class CloudAddDialog: NSObject {
    private let panel: NSPanel
    private let existing: [String]
    private let services: [CloudService]
    private var session: CloudController.AddSession?
    private var running = false
    private var finished: ((Bool) -> Void)?
    private weak var parent: NSWindow?
    private var openedURL = ""
    private(set) var addedName: String?
    private var pendingName = ""
    /// Koľkokrát sa okno samo dalo dopredu (raz pre každý výsledok a otázku).
    private(set) var cameForward = 0
    private var signInSeen = false   // v tomto behu prišiel odkaz na prihlásenie (bol otvorený prehliadač)
    /// Aktivácia appky (--cloud-selftest ju nahradí, aby test nebral používateľovi popredie).
    static var activateApp: () -> Void = {
        NSApp.activate(ignoringOtherApps: true)
        NSApp.requestUserAttention(.informationalRequest)   // keď systém popredie nedovolí, poskočí ikona v Docku
    }
    private var pendingURL = ""
    private var pendingQuestion: CloudQuestion?

    private let servicePopup = NSPopUpButton()
    private let nameField = NSTextField(string: "")
    private let hint = NSTextField(wrappingLabelWithString: "")
    private var nameEdited = false
    // S3
    private let s3Provider = NSPopUpButton()
    private let s3Endpoint = NSTextField(string: "")
    private let s3Region = NSTextField(string: "")
    private let s3Access = NSTextField(string: "")
    private let s3Secret = NSSecureTextField(string: "")
    // OneDrive, Dropbox
    private let ownApp = NSButton(checkboxWithTitle: L("Vlastná aplikácia (voliteľné)"), target: nil, action: nil)
    private let oauthID = NSTextField(string: "")
    private let oauthSecret = NSSecureTextField(string: "")
    // Google Drive: predvolený je vlastný kľúč (spoločný Google pre nových ľudí často odmietne)
    private let googleOwn = NSButton(radioButtonWithTitle: L("Vlastný kľúč (odporúčané)"), target: nil, action: nil)
    private let googleShared = NSButton(radioButtonWithTitle: L("Spoločný kľúč rclone"), target: nil, action: nil)
    private var sharedKeyRun = false   // beží prihlásenie so spoločným kľúčom: ukazuje sa rada a Zrušiť vracia do formulára
    private var run = 0                // odpovede zrušeného pridávania sa ignorujú
    private(set) var googleStepButtons: [NSButton] = []
    let googleDownload = NSButton(title: L("Stiahnuť Google Drive…"), target: nil, action: nil)
    private var googleOwnBox = NSStackView()
    private let googleID = NSTextField(string: "")
    private let googleSecret = NSSecureTextField(string: "")
    // Proton Drive
    private let protonUser = NSTextField(string: "")
    private let protonPassword = NSSecureTextField(string: "")
    private let proton2FA = NSTextField(string: "")
    // Priebeh
    private let progressLabel = NSTextField(wrappingLabelWithString: "")
    private let progressBar = NSProgressIndicator()
    private let openLink = NSButton(title: L("Otvoriť odkaz v prehliadači"), target: nil, action: nil)
    private let questionLabel = NSTextField(wrappingLabelWithString: "")
    private let choice = NSPopUpButton()
    private let comboChoice = NSComboBox()
    private let questionText = NSTextField(string: "")
    private let questionSecret = NSSecureTextField(string: "")   // otázka na heslo alebo kód: znaky sa skrývajú
    private var timedOut = false
    /// Po „Zastaviť“ sa tak dlho čaká na odpoveď jadra; potom sa okno zavrie samo a jadro sa zabije (spustí sa nové pri ďalšom použití).
    static var stopTimeout: TimeInterval = 10
    private let questionOK = NSButton(title: "OK", target: nil, action: nil)

    private var formBox = NSStackView()
    private var progressBox = NSStackView()
    private var questionBox = NSStackView()
    private var pages: [String: NSView] = [:]
    private let addButton = NSButton(title: L("Pridať"), target: nil, action: nil)
    private let stopButton = NSButton(title: L("Zastaviť"), target: nil, action: nil)
    private let closeButton = NSButton(title: L("Zrušiť"), target: nil, action: nil)
    private let width: CGFloat = 480

    init(existing: [String], services: [CloudService]) {
        self.existing = existing
        self.services = services.filter { Cloud.knownServices.contains($0.id) }
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 520, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        panel.title = L("Pridať cloudové úložisko")
        build()
    }

    private func label(_ text: String, color: NSColor? = nil) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.preferredMaxLayoutWidth = width
        if let color { field.textColor = color }
        return field
    }

    private func form(_ rows: [(String, NSView)]) -> NSGridView {
        let grid = NSGridView(views: rows.map { [NSTextField(labelWithString: $0.0), $0.1] })
        grid.columnSpacing = 10
        grid.rowSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).width = 300
        return grid
    }

    private func build() {
        for service in services { servicePopup.addItem(withTitle: Cloud.serviceTitle(service.id)); servicePopup.lastItem?.representedObject = service.id }
        servicePopup.target = self
        servicePopup.action = #selector(serviceChanged)
        nameField.placeholderString = L("napríklad onedrive")
        nameField.delegate = self
        hint.textColor = .secondaryLabelColor
        hint.stringValue = L("Názov úložiska: písmená, číslice, „_“ a „-“ (2 až 32 znakov).")
        hint.preferredMaxLayoutWidth = width
        s3Provider.addItems(withTitles: Cloud.s3Providers)
        s3Endpoint.placeholderString = "https://s3.example.com"
        ownApp.target = self
        ownApp.action = #selector(ownAppChanged)
        proton2FA.placeholderString = ""

        let s3 = form([(L("Poskytovateľ:"), s3Provider), (L("Adresa servera (endpoint):"), s3Endpoint), (L("Región:"), s3Region),
                       (L("Prístupový kľúč:"), s3Access), (L("Tajný kľúč:"), s3Secret)])
        let oauthNote = label(L("Otvorí sa prehliadač, v ktorom sa prihlásite. Heslo nevidíme a nikde sa neukladá; appka dostane len prístupový token, ktorý je v zašifrovanom nastavení."))
        let oauth = NSStackView(views: [oauthNote, ownApp, form([("client_id:", oauthID), ("client_secret:", oauthSecret)])])
        oauth.orientation = .vertical
        oauth.alignment = .leading
        oauth.spacing = 8
        let steps = [(L("1. Vytvorte projekt (ľubovoľný názov)."), L("Vytvoriť projekt")),
                     (L("2. Zapnite Google Drive API tlačidlom „Enable“."), L("Zapnúť Drive API")),
                     (L("3. Súhlas OAuth: „Get started“, názov aplikácie, váš e-mail, Audience „External“, „Create“. Potom v „Audience“ kliknite „Publish app“ – v testovacom režime prihlásenie po 7 dňoch vyprší."), L("Obrazovka súhlasu")),
                     (L("4. Klient: Application type „Desktop app“, „Create“. Hneď skopírujte Client ID a Client secret a vložte ich sem."), L("Vytvoriť klienta"))]
        var rows: [[NSView]] = []
        for (index, step) in steps.enumerated() {
            let text = label(step.0)
            text.preferredMaxLayoutWidth = 300
            text.isSelectable = true
            let button = NSButton(title: step.1, target: self, action: #selector(openGoogleStep(_:)))
            button.bezelStyle = .rounded
            button.tag = index
            button.toolTip = Cloud.googleSteps[index]
            googleStepButtons.append(button)
            rows.append([text, button])
        }
        let grid = NSGridView(views: rows)
        grid.columnSpacing = 10
        grid.rowSpacing = 8
        grid.column(at: 0).width = 300
        let unverified = label(L("Pri prihlásení Google upozorní, že aplikácia nie je overená: zvoľte „Advanced“ a pokračujte."))
        unverified.isSelectable = true
        googleOwnBox = NSStackView(views: [grid, form([("client_id:", googleID), ("client_secret:", googleSecret)]), unverified])
        googleOwnBox.orientation = .vertical
        googleOwnBox.alignment = .leading
        googleOwnBox.spacing = 8
        for radio in [googleOwn, googleShared] {
            radio.target = self
            radio.action = #selector(googleOwnChanged)
        }
        googleOwn.state = .on
        let relies = label(L("Pripojenie Google Drive cez rclone nemusí fungovať. O prihlásení rozhoduje Google a rclone, Rsync Commander naň nemá vplyv. Odporúčame oficiálnu appku Google Drive; disk sa potom ukáže medzi cloudovými úložiskami."))
        relies.isSelectable = true
        googleDownload.target = self
        googleDownload.action = #selector(openGoogleDrive)
        googleDownload.bezelStyle = .rounded
        googleDownload.toolTip = Cloud.googleDriveDownload
        let google = NSStackView(views: [relies, googleDownload,
                                         label(L("Otvorí sa prehliadač, v ktorom sa prihlásite. Heslo nevidíme a nikde sa neukladá; appka dostane len prístupový token, ktorý je v zašifrovanom nastavení.")),
                                         googleOwn, googleOwnBox, googleShared, label(L("Bez prípravy, ale Google pre tento kľúč obmedzuje nové prihlásenia a počas roka 2026 ho ruší, takže vás môže odmietnuť."))])
        google.orientation = .vertical
        google.alignment = .leading
        google.spacing = 8
        let warning = label(L("Experimentálne: rclone má podporu Proton Drive ešte v beta verzii a môže prestať fungovať. Mimo skúšobného používania ju nepoužívajte na jediné kópie dôležitých súborov."), color: .systemOrange)
        let proton = NSStackView(views: [warning, form([(L("Používateľ:"), protonUser), (L("Heslo:"), protonPassword), (L("Kód 2FA (ak ho máte):"), proton2FA)])])
        proton.orientation = .vertical
        proton.alignment = .leading
        proton.spacing = 8
        pages = ["s3": s3, "onedrive": oauth, "dropbox": oauth, "drive": google, "protondrive": proton]

        let top = form([(L("Služba:"), servicePopup), (L("Názov:"), nameField)])
        formBox = NSStackView(views: [top, hint, s3, oauth, google, proton])
        formBox.orientation = .vertical
        formBox.alignment = .leading
        formBox.spacing = 10

        progressBar.style = .bar
        progressBar.isIndeterminate = true
        progressBar.translatesAutoresizingMaskIntoConstraints = false
        progressBar.widthAnchor.constraint(equalToConstant: width).isActive = true
        openLink.bezelStyle = .rounded
        openLink.target = self
        openLink.action = #selector(openLinkTapped)
        progressLabel.preferredMaxLayoutWidth = width
        progressLabel.isSelectable = true
        progressBox = NSStackView(views: [progressLabel, progressBar, openLink])
        progressBox.orientation = .vertical
        progressBox.alignment = .leading
        progressBox.spacing = 10

        questionLabel.preferredMaxLayoutWidth = width
        questionOK.bezelStyle = .rounded
        questionOK.target = self
        questionOK.action = #selector(questionAnswered)
        questionOK.keyEquivalent = "\r"
        for control in [choice, comboChoice, questionText, questionSecret] as [NSView] { control.translatesAutoresizingMaskIntoConstraints = false; control.widthAnchor.constraint(equalToConstant: 360).isActive = true }
        questionBox = NSStackView(views: [questionLabel, choice, comboChoice, questionText, questionSecret, questionOK])
        questionBox.orientation = .vertical
        questionBox.alignment = .leading
        questionBox.spacing = 10

        for (button, action) in [(addButton, #selector(startTapped)), (stopButton, #selector(stopTapped)), (closeButton, #selector(closeTapped))] {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
        }
        addButton.keyEquivalent = "\r"
        closeButton.keyEquivalent = "\u{1b}"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [spacer, stopButton, closeButton, addButton])
        buttons.orientation = .horizontal
        buttons.widthAnchor.constraint(equalToConstant: width).isActive = true
        let all = NSStackView(views: [formBox, progressBox, questionBox, buttons])
        all.orientation = .vertical
        all.alignment = .leading
        all.spacing = 16
        all.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        panel.contentView = all
        progressBox.isHidden = true
        questionBox.isHidden = true
        stopButton.isHidden = true
        ownAppChanged()
        googleOwnChanged()
        serviceChanged()
    }

    private var serviceID: String { (servicePopup.selectedItem?.representedObject as? String) ?? "s3" }

    private func resize() {
        panel.contentView?.layoutSubtreeIfNeeded()
        if let size = panel.contentView?.fittingSize { panel.setContentSize(size) }
    }

    func begin(on window: NSWindow, completion: @escaping (Bool) -> Void) {
        parent = window
        finished = completion
        window.beginSheet(panel) { _ in }
    }

    /// Polia s tajomstvom sa vyprázdnia vždy: po odoslaní, pri Zrušiť, pri zavretí aj pri chybe.
    private func wipeSecrets() {
        for field in [s3Secret, oauthSecret, googleSecret, protonPassword, questionSecret] { field.stringValue = "" }
        proton2FA.stringValue = ""
    }

    private func end(added: Bool) {
        wipeSecrets()
        session = nil
        running = false
        parent?.endSheet(panel)
        panel.orderOut(nil)
        let done = finished
        finished = nil
        done?(added)
    }

    // MARK: Formulár

    @objc private func serviceChanged() {
        for (id, page) in pages { page.isHidden = id != serviceID }
        // Predvolený názov podľa služby, kým ho používateľ sám nezmenil.
        if !nameEdited { nameField.stringValue = Cloud.suggestName(service: serviceID, existing: existing) }
        resize()
    }

    @objc private func ownAppChanged() {
        for field in [oauthID, oauthSecret] { field.isEnabled = ownApp.state == .on }
    }

    @objc private func googleOwnChanged() {
        googleOwnBox.isHidden = googleOwn.state != .on
        resize()
    }

    @objc private func openGoogleDrive() {
        if let url = URL(string: Cloud.googleDriveDownload), url.scheme == "https" { NSWorkspace.shared.open(url) }
    }

    @objc private func openGoogleStep(_ sender: NSButton) {
        guard Cloud.googleSteps.indices.contains(sender.tag), let url = URL(string: Cloud.googleSteps[sender.tag]), url.scheme == "https" else { return }
        NSWorkspace.shared.open(url)
    }

    private func problem(_ text: String) {
        hint.stringValue = text
        hint.textColor = .systemRed
        resize()
    }

    /// Prečíta polia, overí ich a polia s tajomstvom vyprázdni. nil = chyba je ukázaná v okne.
    private func read() -> [String: Any]? {
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        if let text = Cloud.nameProblem(name, existing: existing) {
            problem(text)
            return nil
        }
        hint.textColor = .secondaryLabelColor
        hint.stringValue = L("Názov úložiska: písmená, číslice, „_“ a „-“ (2 až 32 znakov).")
        var body: [String: Any] = ["service": serviceID, "name": name]
        func trimmed(_ field: NSTextField) -> String { field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) }
        switch serviceID {
        case "s3":
            body["provider"] = s3Provider.titleOfSelectedItem ?? "Other"
            body["endpoint"] = trimmed(s3Endpoint)
            body["region"] = trimmed(s3Region)
            body["access_key"] = trimmed(s3Access)
            body["secret_key"] = s3Secret.stringValue
            if trimmed(s3Access).isEmpty || s3Secret.stringValue.isEmpty {
                problem(L("Vyplňte prístupový aj tajný kľúč."))
                return nil
            }
            s3Secret.stringValue = ""
        case "onedrive", "dropbox":
            if ownApp.state == .on {
                body["client_id"] = trimmed(oauthID)
                body["client_secret"] = trimmed(oauthSecret)
            }
            oauthSecret.stringValue = ""
        case "drive":
            if googleOwn.state == .on {
                body["client_id"] = trimmed(googleID)
                body["client_secret"] = trimmed(googleSecret)
                if trimmed(googleID).isEmpty || trimmed(googleSecret).isEmpty {
                    problem(L("Vyplňte client_id aj client_secret, alebo zvoľte „Spoločný kľúč rclone“."))
                    return nil
                }
            }
            googleSecret.stringValue = ""
        default:
            body["user"] = trimmed(protonUser)
            body["password"] = protonPassword.stringValue
            body["two_factor"] = trimmed(proton2FA)
            if trimmed(protonUser).isEmpty || protonPassword.stringValue.isEmpty {
                problem(L("Vyplňte používateľa aj heslo."))
                return nil
            }
            protonPassword.stringValue = ""
            proton2FA.stringValue = ""
        }
        return body
    }

    // MARK: Pridávanie

    /// Po prihlásení v prehliadači je appka v pozadí: okno (aj minimalizované) sa vráti dopredu aj s týmto listom.
    private func comeForward() {
        guard signInSeen else { return }   // S3, Proton, chyba pred prihlásením: okno je stále vpredu
        cameForward += 1
        var window = parent
        while let up = window?.sheetParent { window = up }
        Self.activateApp()
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if window.isVisible {
            window.makeKeyAndOrderFront(nil)
            if panel.isVisible { panel.makeKey() }
        }
    }

    @objc private func startTapped() {
        guard !running, let body = read() else { return }
        pendingName = body["name"] as? String ?? ""
        running = true
        signInSeen = false
        timedOut = false
        sharedKeyRun = body["service"] as? String == "drive" && body["client_id"] == nil
        run += 1
        let current = run
        let oauth = services.first { $0.id == serviceID }?.kind == "oauth"
        formBox.isHidden = true
        progressBox.isHidden = false
        questionBox.isHidden = true
        addButton.isHidden = true
        closeButton.isHidden = true
        stopButton.isHidden = false
        stopButton.isEnabled = true
        stopButton.keyEquivalent = "\u{1b}"
        progressLabel.stringValue = oauth ? waitingText() : L("Pridávam úložisko…")
        openLink.isHidden = true
        progressBar.startAnimation(nil)
        resize()
        session = CloudController.shared.add(body, onAuthURL: { [weak self] url, rcloneOpens in
            guard self?.run == current else { return }
            self?.authURL(url, rcloneOpens: rcloneOpens)
        }, onQuestion: { [weak self] question in
            guard self?.run == current else { return }
            self?.ask(question)
        }, completion: { [weak self] error, cancelled in
            guard self?.run == current else { return }
            self?.finish(error: error, cancelled: cancelled)
        })
    }

    private func waitingText() -> String {
        L("Prihláste sa v prehliadači…") + (sharedKeyRun ? "\n\n" + L("Ak Google napíše, že aplikácia dosiahla limit prihlásení, zrušte to a použite vlastný kľúč.") : "")
    }

    private func showForm() {
        progressBox.isHidden = true
        questionBox.isHidden = true
        formBox.isHidden = false
        stopButton.isHidden = true
        addButton.isHidden = false
        closeButton.isHidden = false
    }

    /// Zrušené prihlásenie so spoločným kľúčom (Google ho odmietol len vo svojom okne): späť do formulára, s menom a vlastným kľúčom.
    private func backToOwnKey() {
        sharedKeyRun = false
        run += 1
        wipeSecrets()
        session = nil
        running = false
        pendingQuestion = nil
        progressBar.stopAnimation(nil)
        googleOwn.state = .on
        hint.textColor = .secondaryLabelColor
        hint.stringValue = L("Názov úložiska: písmená, číslice, „_“ a „-“ (2 až 32 znakov).")
        showForm()
        googleOwnChanged()
    }

    @objc private func stopTapped() {
        guard running else { return }
        session?.stop()
        stopButton.isEnabled = false
        progressLabel.stringValue = L("Ruším…")
        questionBox.isHidden = true
        progressBox.isHidden = false
        resize()
        scheduleStopTimeout()
    }

    private var stopToken = 0

    /// Pridávanie po zrušení neodpovedá (visí rclone): okno sa zavrie samo a zruší sa natvrdo len toto pridávanie. Jadro sa
    /// nezabíja (bežiaci prenos by zanikol), len keď samo prestane odpovedať a žiadny prenos nebeží.
    private func scheduleStopTimeout() {
        stopToken += 1
        let token = stopToken
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.stopTimeout) { [weak self] in
            guard let self, self.running, self.stopToken == token else { return }
            self.timedOut = true
            if let session = self.session { CloudController.shared.abandonAdd(session) }
            self.progressBar.stopAnimation(nil)
            if self.sharedKeyRun { self.backToOwnKey() } else { self.end(added: false) }
        }
    }

    /// Len pre --cloud-selftest: viditeľné stavy okna bez zobrazenia.
    var testState: (running: Bool, timedOut: Bool, secretsEmpty: Bool, questionSecretShown: Bool) {
        (running, timedOut, [s3Secret, oauthSecret, googleSecret, protonPassword, questionSecret].allSatisfy { $0.stringValue.isEmpty },
         !questionSecret.isHidden)
    }
    /// Len pre --cloud-selftest a --dialog-snapshots: stránka Google Drive v oboch stavoch voľby vlastného kľúča.
    func testGoogle(own: Bool) {
        if let index = servicePopup.itemArray.firstIndex(where: { $0.representedObject as? String == "drive" }) { servicePopup.selectItem(at: index) }
        serviceChanged()
        (own ? googleOwn : googleShared).state = .on
        googleOwnChanged()
    }
    var testGoogleFields: (box: NSView, id: NSTextField, secret: NSSecureTextField) { (googleOwnBox, googleID, googleSecret) }
    func testRead() -> [String: Any]? { read() }
    var testPanel: NSPanel { panel }
    var testChoice: (own: Bool, shared: Bool, name: String, progress: String, form: Bool) {
        (googleOwn.state == .on, googleShared.state == .on, nameField.stringValue, progressLabel.stringValue, !formBox.isHidden)
    }
    func testName(_ value: String) { nameField.stringValue = value; nameEdited = true }
    /// Ako tlačidlo Pridať, ale proti falošnému jadru testu.
    func testAdd() { startTapped() }
    var testHint: String { hint.stringValue }
    var testFields: (s3Secret: NSSecureTextField, questionSecret: NSSecureTextField, questionText: NSTextField) { (s3Secret, questionSecret, questionText) }
    func testStart(body: [String: Any]) {
        running = true
        session = CloudController.shared.add(body, onAuthURL: { _, _ in }, onQuestion: { [weak self] in self?.ask($0) },
                                             completion: { [weak self] error, cancelled in self?.finish(error: error, cancelled: cancelled) })
    }
    func testStop() { stopTapped() }
    func testFinish(name: String, error: String?, cancelled: Bool) { running = true; pendingName = name; finish(error: error, cancelled: cancelled) }
    func testClose() { closeTapped() }
    func testAsk(_ question: CloudQuestion) { running = true; ask(question) }
    func testAuthURL() { running = true; authURL("http://127.0.0.1:53682/auth?state=test", rcloneOpens: true) }

    @objc private func closeTapped() {
        if running { stopTapped(); return }
        end(added: false)   // end() vyprázdni polia s tajomstvom
    }

    private func authURL(_ url: String, rcloneOpens: Bool) {
        // Otvorí sa len lokálny odkaz na prihlásenie (rclone počúva na 127.0.0.1); čokoľvek iné sa zahodí.
        guard running, Cloud.isLocalAuthURL(url) else { return }
        pendingURL = url
        signInSeen = true
        progressLabel.stringValue = waitingText() + "\n\n" + L("Ak sa prehliadač neotvoril, otvorte tento odkaz:") + "\n" + url
        openLink.isHidden = false
        resize()
        if !rcloneOpens { open(again: false) }
    }

    private func open(again: Bool) {
        guard Cloud.isLocalAuthURL(pendingURL), again || pendingURL != openedURL, let url = URL(string: pendingURL) else { return }
        openedURL = pendingURL
        NSWorkspace.shared.open(url)
    }

    @objc private func openLinkTapped() { open(again: true) }

    /// Ďalšia otázka rclone (napr. ktorý disk): výber zo zoznamu alebo vlastný text. Zastaviť zruší pridanie.
    private func ask(_ question: CloudQuestion) {
        guard running else { return }
        comeForward()
        pendingQuestion = question
        questionLabel.stringValue = L("Cloudové úložisko – otázka") + "\n\n" + (question.text.isEmpty ? question.name : question.text)
        choice.isHidden = true
        comboChoice.isHidden = true
        questionText.isHidden = true
        questionSecret.isHidden = true
        questionSecret.stringValue = ""
        let labels = question.options.map { $0.value + ($0.help.isEmpty ? "" : " – " + $0.help) }
        if !question.options.isEmpty {
            let current = question.options.firstIndex { $0.value == question.defaultValue } ?? 0
            if question.exclusive {
                choice.removeAllItems()
                choice.addItems(withTitles: labels.map { CloudAddress.display($0, limit: 160) })
                choice.selectItem(at: current)
                choice.isHidden = false
            } else {
                comboChoice.removeAllItems()
                comboChoice.addItems(withObjectValues: labels.map { CloudAddress.display($0, limit: 160) })
                comboChoice.selectItem(at: current)
                comboChoice.isHidden = false
            }
        } else if question.secret {
            questionSecret.isHidden = false
        } else {
            questionText.stringValue = question.defaultValue
            questionText.isHidden = false
        }
        questionBox.isHidden = false
        progressBox.isHidden = true
        resize()
    }

    @objc private func questionAnswered() {
        guard let question = pendingQuestion else { return }
        var answer: String?
        if !question.options.isEmpty {
            if question.exclusive {
                let index = choice.indexOfSelectedItem
                answer = question.options.indices.contains(index) ? question.options[index].value : nil
            } else {
                let index = comboChoice.indexOfSelectedItem
                answer = index >= 0 && question.options.indices.contains(index) ? question.options[index].value : comboChoice.stringValue
            }
        } else if question.secret {
            answer = questionSecret.stringValue
        } else {
            answer = questionText.stringValue
        }
        guard let answer else { return }
        questionSecret.stringValue = ""
        pendingQuestion = nil
        session?.answer(qid: question.qid, value: answer)
        questionBox.isHidden = true
        progressBox.isHidden = false
        resize()
    }

    private func finish(error: String?, cancelled: Bool) {
        if timedOut { return }   // okno sa už zavrelo samo (jadro sa zabilo)
        progressBar.stopAnimation(nil)
        running = false
        session = nil
        pendingQuestion = nil
        if cancelled { return sharedKeyRun ? backToOwnKey() : end(added: false) }
        comeForward()
        if let error {
            // Chyba: formulár sa vráti (polia s tajomstvom sú už prázdne) a dôvod je pod názvom.
            showForm()
            problem(CloudAddress.display(error, limit: 600))
            return
        }
        addedName = pendingName
        end(added: true)
    }
}

extension CloudAddDialog: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === nameField { nameEdited = true }
    }
}
#endif
