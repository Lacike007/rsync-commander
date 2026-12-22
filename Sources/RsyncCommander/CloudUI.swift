// Len macOS: tento súbor potrebuje AppKit.
#if canImport(AppKit)
import AppKit

/// Okná cloudu: „Cloudové úložisko…“ (zoznam úložísk, Pridať, Odstrániť, Otvoriť v paneli), pridanie úložiska a vysvetlenie,
/// keď rclone chýba. Texty z cloudu aj z rclone sú nedôveryhodné: ukazujú sa ako čistý text (`CloudAddress.display`).
/// Pole s tajomstvom je `NSSecureTextField` a po odoslaní sa vyprázdni; tajomstvo sa nikdy nedostane do hlásenia ani do riadku Prenosov.
enum CloudUI {
    private static var storages: CloudStoragesController?

    /// rclone chýba, je príliš starý alebo nedôveryhodný (alebo sa nedá spustiť jadro): vysvetlenie, ako ho doplniť, a tlačidlo do Pomocných nástrojov.
    static func showMissing(_ status: CloudStatus, window: NSWindow?) {
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L("Cloudové úložisko")
        if let problem = status.engineProblem {
            alert.informativeText = CloudAddress.display(problem, limit: 600)
        } else {
            let text: String
            if status.untrusted {
                text = L("rclone na zadanej ceste nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie ho môcť meniť nikto iný).")
            } else if status.found {
                text = L("rclone je príliš starý (\(status.version ?? "?"), treba aspoň \(status.minimum)). Aktualizujte ho (rclone.org).")
            } else {
                text = L("rclone nie je nainštalovaný. Je to voliteľný nástroj, ktorý appka nebalí; nainštalujte ho z rclone.org.")
            }
            let hint = RsyncInstaller.brewPath != nil ? "brew install rclone" : "https://rclone.org/downloads/"
            alert.informativeText = text + "\n\n" + L("Cloudové úložiská (S3, OneDrive, Dropbox, Google Drive, Proton Drive) fungujú cez program rclone (licencia MIT).")
                + "\n\n" + L("Inštalácia:") + "\n" + hint
        }
        alert.addButton(withTitle: L("Pomocné nástroje…"))
        alert.addButton(withTitle: L("Zavrieť"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runKeyed() == .alertFirstButtonReturn { Dependencies.show() }
    }

    static func showStorages(status: CloudStatus, parent: NSWindow?, openInPane: @escaping (String) -> Void) {
        let controller = storages ?? CloudStoragesController()
        storages = controller
        controller.show(status: status, parent: parent, openInPane: openInPane)
    }
}

/// Okno so zoznamom nastavených úložísk.
final class CloudStoragesController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate {
    private let window: NSWindow
    private let table = NSTableView()
    private let note = NSTextField(wrappingLabelWithString: "")
    private let addButton = NSButton(title: L("Pridať…"), target: nil, action: nil)
    private let removeButton = NSButton(title: L("Odstrániť…"), target: nil, action: nil)
    private let openButton = NSButton(title: L("Otvoriť v paneli"), target: nil, action: nil)
    private var status = CloudStatus()
    private var openInPane: ((String) -> Void)?
    private var addDialog: CloudAddDialog?

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 360), styleMask: [.titled, .closable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = L("Cloudové úložisko")
        window.isReleasedWhenClosed = false
        window.delegate = self

        let info = NSTextField(wrappingLabelWithString: L("Súbory zostávajú v cloude; appka ich len zobrazuje a kopíruje (F5) medzi cloudom a týmto počítačom. Úložisko otvoríte v paneli ako cloud://názov/."))
        info.preferredMaxLayoutWidth = 480
        for (id, title, width) in [("name", L("Názov"), 180.0), ("service", L("Služba"), 280.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = title
            column.width = width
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
        scroll.widthAnchor.constraint(equalToConstant: 480).isActive = true
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 480
        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
        close.keyEquivalent = "\u{1b}"
        for (button, action) in [(addButton, #selector(addTapped)), (removeButton, #selector(removeTapped)), (openButton, #selector(openTapped))] {
            button.target = self
            button.action = action
            button.bezelStyle = .rounded
        }
        close.bezelStyle = .rounded
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let row = NSStackView(views: [addButton, removeButton, openButton, spacer, close])
        row.orientation = .horizontal
        let stack = NSStackView(views: [info, scroll, note, row])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        row.widthAnchor.constraint(equalToConstant: 480).isActive = true
        window.contentView = stack
        stack.layoutSubtreeIfNeeded()
        window.setContentSize(stack.fittingSize)
    }

    func show(status: CloudStatus, parent: NSWindow?, openInPane: @escaping (String) -> Void) {
        self.openInPane = openInPane
        apply(status)
        if !window.isVisible, let parent { window.setFrameOrigin(NSPoint(x: parent.frame.midX - window.frame.width / 2, y: parent.frame.midY - window.frame.height / 2)) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func apply(_ new: CloudStatus) {
        status = new
        table.reloadData()
        if !new.message.isEmpty {
            note.stringValue = new.message
        } else if new.remotes.isEmpty {
            note.stringValue = L("Zatiaľ nie je nastavené žiadne úložisko. Pridajte ho tlačidlom Pridať…")
        } else {
            note.stringValue = L("rclone \(new.version ?? "?")")
        }
        addButton.isEnabled = new.message.isEmpty && new.isReady
        updateButtons()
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
        dialog.begin(on: window) { [weak self] added in
            self?.addDialog = nil
            if added { self?.refresh() }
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
                    failure.beginKeyedSheet(for: self.window)
                }
                self.refresh()
            }
        }
    }

    @objc private func openTapped() {
        guard let name = selectedName else { return }
        window.close()
        openInPane?(name)
    }

    @objc private func closeTapped() { window.close() }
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
    // Google Drive: predvolená je jednoduchá cesta (spoločný kľúč rclone), vlastný kľúč až po zaškrtnutí
    private let googleOwn = NSButton(checkboxWithTitle: L("Vlastná aplikácia (voliteľné)"), target: nil, action: nil)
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
        let guide = label(L("Vlastný kľúč vydrží aj po zrušení spoločného: v Google Cloud Console založte projekt, zapnite „Google Drive API“, nastavte obrazovku súhlasu OAuth a vytvorte klienta typu „Desktop app“. Jeho client_id a client_secret vložte sem. Postup krok za krokom je v návode (docs/HOWTO.sk.md)."))
        let console = NSButton(title: L("Otvoriť Google Cloud Console"), target: self, action: #selector(openConsole))
        console.bezelStyle = .rounded
        googleOwnBox = NSStackView(views: [guide, console, form([("client_id:", googleID), ("client_secret:", googleSecret)])])
        googleOwnBox.orientation = .vertical
        googleOwnBox.alignment = .leading
        googleOwnBox.spacing = 8
        googleOwn.target = self
        googleOwn.action = #selector(googleOwnChanged)
        let google = NSStackView(views: [label(L("Otvorí sa prehliadač, v ktorom sa prihlásite. Heslo nevidíme a nikde sa neukladá; appka dostane len prístupový token, ktorý je v zašifrovanom nastavení.")),
                                         label(L("Toto používa spoločný kľúč rclone. Google ho počas roka 2026 ruší, takže môže kedykoľvek prestať fungovať. Potom pridajte úložisko znova s vlastným kľúčom.")), googleOwn, googleOwnBox])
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

    @objc private func openConsole() {
        if let url = URL(string: Cloud.googleConsole), url.scheme == "https" { NSWorkspace.shared.open(url) }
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
        func trimmed(_ field: NSTextField) -> String { field.stringValue.trimmingCharacters(in: .whitespaces) }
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
                    problem(L("Vyplňte client_id aj client_secret, alebo vypnite „Vlastná aplikácia“."))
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

    @objc private func startTapped() {
        guard !running, let body = read() else { return }
        running = true
        let oauth = services.first { $0.id == serviceID }?.kind == "oauth"
        formBox.isHidden = true
        progressBox.isHidden = false
        questionBox.isHidden = true
        addButton.isHidden = true
        closeButton.isHidden = true
        stopButton.isHidden = false
        stopButton.isEnabled = true
        stopButton.keyEquivalent = "\u{1b}"
        progressLabel.stringValue = oauth ? L("Prihláste sa v prehliadači…") : L("Pridávam úložisko…")
        openLink.isHidden = true
        progressBar.startAnimation(nil)
        resize()
        session = CloudController.shared.add(body, onAuthURL: { [weak self] url, rcloneOpens in
            self?.authURL(url, rcloneOpens: rcloneOpens)
        }, onQuestion: { [weak self] question in
            self?.ask(question)
        }, completion: { [weak self] error, cancelled in
            self?.finish(error: error, cancelled: cancelled)
        })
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
            self.end(added: false)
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
        googleOwn.state = own ? .on : .off
        googleOwnChanged()
    }
    var testGoogleFields: (box: NSView, id: NSTextField, secret: NSSecureTextField) { (googleOwnBox, googleID, googleSecret) }
    func testRead() -> [String: Any]? { read() }
    var testPanel: NSPanel { panel }
    var testHint: String { hint.stringValue }
    var testFields: (s3Secret: NSSecureTextField, questionSecret: NSSecureTextField, questionText: NSTextField) { (s3Secret, questionSecret, questionText) }
    func testStart(body: [String: Any]) {
        running = true
        session = CloudController.shared.add(body, onAuthURL: { _, _ in }, onQuestion: { [weak self] in self?.ask($0) },
                                             completion: { [weak self] error, cancelled in self?.finish(error: error, cancelled: cancelled) })
    }
    func testStop() { stopTapped() }
    func testClose() { closeTapped() }
    func testAsk(_ question: CloudQuestion) { running = true; ask(question) }

    @objc private func closeTapped() {
        if running { stopTapped(); return }
        end(added: false)   // end() vyprázdni polia s tajomstvom
    }

    private func authURL(_ url: String, rcloneOpens: Bool) {
        // Otvorí sa len lokálny odkaz na prihlásenie (rclone počúva na 127.0.0.1); čokoľvek iné sa zahodí.
        guard running, Cloud.isLocalAuthURL(url) else { return }
        pendingURL = url
        progressLabel.stringValue = L("Prihláste sa v prehliadači…") + "\n\n" + L("Ak sa prehliadač neotvoril, otvorte tento odkaz:") + "\n" + url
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
        if cancelled { return end(added: false) }
        if let error {
            // Chyba: formulár sa vráti (polia s tajomstvom sú už prázdne) a dôvod je pod názvom.
            progressBox.isHidden = true
            questionBox.isHidden = true
            formBox.isHidden = false
            stopButton.isHidden = true
            addButton.isHidden = false
            closeButton.isHidden = false
            problem(CloudAddress.display(error, limit: 600))
            return
        }
        end(added: true)
    }
}

extension CloudAddDialog: NSTextFieldDelegate {
    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === nameField { nameEdited = true }
    }
}
#endif
