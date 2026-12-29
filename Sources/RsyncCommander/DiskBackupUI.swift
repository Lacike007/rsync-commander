// Len macOS: okná záloh na disk, sledovanie pripojenia diskov a spustenie po prihlásení. Rozhodovanie je v DiskBackupManager.swift.
#if canImport(AppKit)
import AppKit
import ServiceManagement

/// Spúšťanie appky po prihlásení. Testy a ukážky okien funkcie nahradia, aby nesiahli na skutočné prihlasovacie položky.
enum LoginStart {
    enum State: Equatable { case off, on, needsApproval }

    static var state: () -> State = {
        switch SMAppService.mainApp.status {
        case .enabled: return .on
        case .requiresApproval: return .needsApproval
        default: return .off
        }
    }

    static var set: (Bool) throws -> Void = { on in
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    /// Spustil appku systém ako prihlasovaciu položku? (Platí len počas spracovania udalosti otvorenia appky.)
    static func launchedByLogin(_ event: NSAppleEventDescriptor?) -> Bool {
        guard let event, event.eventID == AEEventID(kAEOpenApplication) else { return false }
        return event.paramDescriptor(forKeyword: AEKeyword(keyAEPropData))?.enumCodeValue == OSType(keyAELaunchedAsLogInItem)
    }
}

/// Pripojenie a odpojenie diskov a ich vysunutie po zálohe.
enum DiskBackupSystem {
    static func attach(_ manager: DiskBackupManager, busyPaths: @escaping () -> [String]) {
        manager.scan = { DiskBackupVolumes.all() }
        manager.volumeAt = { DiskBackupVolumes.at($0) }
        manager.eject = { volume, done in eject(volume, busyPaths: busyPaths, done: done) }
        manager.askNewDisk = { DiskBackupQuestion.newDisk($0, manager: manager) }
        manager.askRun = { DiskBackupQuestion.askRun($0, $1, unmarked: $2, manager: manager) }
        manager.closeQuestion = { DiskBackupQuestion.close($0) }
        let center = NSWorkspace.shared.notificationCenter
        func path(_ note: Notification, _ key: String = NSWorkspace.volumeURLUserInfoKey) -> String? {
            (note.userInfo?[key] as? URL)?.path
        }
        center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { note in
            if let point = path(note) { manager.didMount(point) }
        }
        center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { note in
            if let point = path(note) { manager.unmounted(point) }
        }
        center.addObserver(forName: NSWorkspace.didRenameVolumeNotification, object: nil, queue: .main) { note in
            if let old = path(note, NSWorkspace.oldVolumeURLUserInfoKey) { manager.unmounted(old) }
            if let point = path(note) { manager.didMount(point) }
        }
        manager.begin()
    }

    /// Ako vysunutie z panela, ale bez otázok: keď disk (aj iný jeho zväzok) používa iná úloha, ostane pripojený.
    private static func eject(_ volume: DiskBackupVolume, busyPaths: @escaping () -> [String], done: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let siblings = EjectGroup.siblings(of: volume.mount, in: EjectGroup.discover())
            DispatchQueue.main.async {
                let paths = busyPaths()
                if ([volume.mount] + siblings.map(\.mount)).contains(where: { NetworkVolumes.isUsed($0, by: paths) }) {
                    done(L("Disk ostal pripojený, lebo ho používa iná úloha."))
                    return
                }
                NotificationCenter.default.post(name: FilePane.volumeEjecting, object: volume.mount)
                DispatchQueue.global(qos: .userInitiated).async {
                    var problem: String?
                    do {
                        try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: volume.mount))
                    } catch {
                        let users = EjectGroup.users(of: [volume.mount])
                        problem = users.isEmpty ? error.localizedDescription : EjectGroup.busyText(users: users)
                    }
                    DispatchQueue.main.async { done(problem) }
                }
            }
        }
    }
}

// MARK: - Spoločné prvky

private func boldLabel(_ text: String, size: CGFloat = NSFont.systemFontSize) -> NSTextField {
    let label = NSTextField(labelWithString: text)
    label.font = NSFont.boldSystemFont(ofSize: size)
    return label
}

private func noteLabel(_ text: String, width: CGFloat) -> NSTextField {
    let label = NSTextField(wrappingLabelWithString: text)
    label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
    label.textColor = .secondaryLabelColor
    label.preferredMaxLayoutWidth = width
    return label
}

/// Výber počtu starších verzií: Všetky, 10, 5, 3, 2, Žiadne, Vlastný počet…
final class KeepPopUp: NSPopUpButton {
    private static let custom = -2, all = -1
    private(set) var keep: Int?
    var onChange: (() -> Void)?

    init() {
        super.init(frame: .zero, pullsDown: false)
        target = self
        action = #selector(chosen)
        setAccessibilityLabel(L("Staršie verzie každého súboru"))
        show(nil)
    }

    required init?(coder: NSCoder) { nil }

    func show(_ value: Int?) {
        keep = value
        removeAllItems()
        var values = [10, 5, 3, 2]
        if let value, value > 0, !values.contains(value) { values.append(value); values.sort(by: >) }
        func add(_ title: String, _ tag: Int) {
            menu?.addItem(withTitle: title, action: nil, keyEquivalent: "")
            menu?.items.last?.tag = tag
        }
        add(L("Všetky"), Self.all)
        for count in values { add("\(count)", count) }
        add(L("Žiadne"), 0)
        add(L("Vlastný počet…"), Self.custom)
        selectItem(withTag: value ?? Self.all)
    }

    @objc private func chosen() {
        let tag = selectedTag()
        if tag != Self.custom {
            keep = tag == Self.all ? nil : tag
            onChange?()
            return
        }
        let alert = NSAlert()
        alert.messageText = L("Koľko starších verzií každého súboru ponechať?")
        alert.informativeText = L("Číslo od 1 do 999.")
        let field = NSTextField(string: "\(keep.map { max(1, $0) } ?? 10)")
        field.frame = NSRect(x: 0, y: 0, width: 120, height: 24)
        alert.accessoryView = field
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        let finish: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard let self else { return }
            if response == .alertFirstButtonReturn, let number = Int(field.stringValue.trimmingCharacters(in: .whitespaces)),
               (1...DiskBackup.maxKeep).contains(number) {
                self.show(number)
                self.onChange?()
            } else {
                if response == .alertFirstButtonReturn { NSSound.beep() }
                self.show(self.keep)
            }
        }
        if let window { alert.beginKeyedSheet(for: window, completionHandler: finish) } else { finish(alert.runKeyed()) }
    }
}

// MARK: - Otázky po pripojení disku

/// Malé okno, ktoré neberie klávesnicu rozrobenej práci a nič neblokuje. Na jeden disk najviac jedno.
final class DiskBackupQuestion: NSObject, NSWindowDelegate {
    private static var open: [String: DiskBackupQuestion] = [:]
    let panel: NSPanel
    private let identity: String
    private let remember = NSButton(checkboxWithTitle: L("Pri tomto disku sa už nepýtať"), target: nil, action: nil)
    private var accept: () -> Void = {}
    private var decline: (Bool) -> Void = { _ in }

    static func newDisk(_ volume: DiskBackupVolume, manager: DiskBackupManager) {
        show(volume.identity) { newDiskQuestion(volume, manager: manager) }
    }

    static func askRun(_ item: DiskBackup, _ volume: DiskBackupVolume, unmarked: Bool, manager: DiskBackupManager) {
        show(volume.identity) { runQuestion(item, volume, unmarked: unmarked, manager: manager) }
    }

    static func newDiskQuestion(_ volume: DiskBackupVolume, manager: DiskBackupManager) -> DiskBackupQuestion {
        let question = DiskBackupQuestion(identity: volume.identity, title: L("Nový disk"),
                                          heading: L("Pripojili ste disk „\(volume.name)“"),
                                          text: L("Chcete naň pravidelne zálohovať? Nastavíte to raz a záloha sa potom spustí pri každom pripojení."),
                                          declineTitle: L("Teraz nie"), acceptTitle: L("Nastaviť zálohu…"), withRemember: true)
        question.accept = { DiskBackupWindowController.show(manager: manager, adding: volume) }
        question.decline = { never in if never { manager.ignore(volume.identity) } }
        return question
    }

    static func runQuestion(_ item: DiskBackup, _ volume: DiskBackupVolume, unmarked: Bool = false,
                            manager: DiskBackupManager) -> DiskBackupQuestion {
        var text = L("Zálohovať teraz?")
        if unmarked { text += " " + L("Na tomto disku zatiaľ nie je záloha z tejto appky.") }
        let question = DiskBackupQuestion(identity: volume.identity, title: L("Záloha na disk"),
                                          heading: L("Pripojili ste disk „\(volume.name)“"),
                                          text: text,
                                          declineTitle: L("Teraz nie"), acceptTitle: L("Zálohovať teraz"), withRemember: false)
        question.accept = { manager.run(item.id) }
        return question
    }

    private static func show(_ identity: String, _ make: () -> DiskBackupQuestion) {
        guard open[identity] == nil else { return }
        let question = make()
        open[identity] = question
        question.panel.center()
        question.panel.orderFrontRegardless()   // bez aktivácie appky a bez prevzatia klávesnice
    }

    static func close(_ identity: String) {
        guard let question = open.removeValue(forKey: identity) else { return }
        question.panel.orderOut(nil)
    }

    private init(identity: String, title: String, heading: String, text: String, declineTitle: String, acceptTitle: String, withRemember: Bool) {
        self.identity = identity
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 200),
                        styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.title = title
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        panel.autorecalculatesKeyViewLoop = true

        let icon = NSImageView()
        icon.image = NSImage(systemSymbolName: "externaldrive", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 30, weight: .regular))
        icon.contentTintColor = .controlAccentColor
        icon.setContentHuggingPriority(.required, for: .horizontal)
        let head = NSTextField(wrappingLabelWithString: heading)
        head.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize + 2)
        head.preferredMaxLayoutWidth = 370
        var lines: [NSView] = [head, noteLabel(text, width: 370)]
        if withRemember {
            let hint = noteLabel(L("Pre všetky disky sa otázka vypína v Nastavenia → Zálohy."), width: 350)
            lines.append(remember)
            lines.append(hint)
        }
        let column = NSStackView(views: lines)
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 6
        if withRemember { column.setCustomSpacing(14, after: lines[1]); column.setCustomSpacing(3, after: remember) }
        let body = NSStackView(views: [icon, column])
        body.orientation = .horizontal
        body.alignment = .top
        body.spacing = 14

        let no = NSButton(title: declineTitle, target: self, action: #selector(declined))
        no.keyEquivalent = "\u{1b}"
        let yes = NSButton(title: acceptTitle, target: self, action: #selector(accepted))
        yes.keyEquivalent = "\r"
        let buttons = NSStackView(views: [no, yes])
        buttons.spacing = 10

        let root = NSView()
        for view in [body, buttons] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            root.widthAnchor.constraint(equalToConstant: 480),
            body.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            body.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            body.trailingAnchor.constraint(lessThanOrEqualTo: root.trailingAnchor, constant: -20),
            buttons.topAnchor.constraint(equalTo: body.bottomAnchor, constant: 22),
            buttons.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -20),
            buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18),
        ])
        panel.contentView = root
        panel.setContentSize(root.fittingSize)
    }

    @objc private func accepted() {
        Self.close(identity)
        accept()
    }

    @objc private func declined() {
        Self.close(identity)
        decline(remember.state == .on)
    }

    func windowWillClose(_ notification: Notification) {
        Self.open[identity] = nil
    }
}

// MARK: - Okno „Zálohy na disk“

/// Tabuľka, v ktorej kláves ⌫ odoberie vybraný riadok.
private final class DeletableTable: NSTableView {
    var onDelete: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 51 || event.keyCode == 117 { onDelete?() } else { super.keyDown(with: event) }
    }
}

final class DiskBackupWindowController: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    static var current: DiskBackupWindowController?
    static var onVisibilityChange: () -> Void = {}

    let window: NSWindow
    private let manager: DiskBackupManager
    private let list = DeletableTable()
    private let sources = DeletableTable()
    private let addButton = NSButton(title: L("Pridať disk…"), target: nil, action: nil)
    private let nameLabel = boldLabel("", size: 18)
    private let infoLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let runButton = NSButton(title: L("Zálohovať teraz"), target: nil, action: nil)
    private let addFolder = NSButton(title: L("Pridať priečinok…"), target: nil, action: nil)
    private let removeFolder = NSButton(title: L("Odobrať"), target: nil, action: nil)
    private var radios: [NSButton] = []
    private let ejectBox = NSButton(checkboxWithTitle: L("Po úspešnej zálohe disk vysunúť"), target: nil, action: nil)
    private let keepPopup = KeepPopUp()
    private let keepNote = noteLabel("", width: 500)
    private let deleteButton = NSButton(title: L("Prestať zálohovať na tento disk…"), target: nil, action: nil)
    private let closeButton = NSButton(title: L("Zavrieť"), target: nil, action: nil)
    private let saveButton = NSButton(title: L("Uložiť"), target: nil, action: nil)
    private let detail = NSView()
    private let empty = NSTextField(wrappingLabelWithString: L("Zatiaľ nie je nastavená žiadna záloha. Pripojte externý disk alebo USB kľúč a stlačte „Pridať disk…“."))

    /// Upravovaná záloha; `isNew` = ešte nie je uložená.
    private var draft: DiskBackup?
    private var isNew = false
    private var rows: [DiskBackup] = []
    /// Záznamy od inej verzie appky (v zozname pod ostatnými) a ktorý z nich je vybraný.
    private var foreign: [UnusableBackup] = []
    private var foreignRow: Int?
    private var saving = false
    private var reloading = false
    /// Veľkosti priečinkov (počítajú sa na pozadí); -1 = priečinok sa nenašiel.
    private var sizes: [String: Int64] = [:]
    private var measuring: Set<String> = []
    private var closed = false
    private var addCandidates: [DiskBackupVolume] = []

    static func show(manager: DiskBackupManager = .shared, adding volume: DiskBackupVolume? = nil) {
        let controller = current ?? DiskBackupWindowController(manager: manager)
        current = controller
        controller.closed = false
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        controller.window.makeKeyAndOrderFront(nil)
        controller.refresh()
        if let volume { controller.add(volume) }
        onVisibilityChange()
    }

    init(manager: DiskBackupManager) {
        self.manager = manager
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 640),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init()
        window.title = L("Zálohy na disk")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.autorecalculatesKeyViewLoop = true
        build()
        window.center()
        NotificationCenter.default.addObserver(self, selector: #selector(backupsChanged), name: DiskBackupManager.didChange, object: nil)
    }

    private func scroll(_ table: NSTableView) -> NSScrollView {
        let view = NSScrollView()
        view.documentView = table
        view.hasVerticalScroller = true
        view.autohidesScrollers = true
        view.borderType = .bezelBorder
        return view
    }

    private func build() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("disk"))
        column.resizingMask = .autoresizingMask
        list.addTableColumn(column)
        list.headerView = nil
        list.rowHeight = 42
        list.style = .sourceList
        list.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        list.dataSource = self
        list.delegate = self
        list.setAccessibilityLabel(L("Disky so zálohou"))
        let listScroll = scroll(list)
        listScroll.borderType = .noBorder
        listScroll.drawsBackground = false

        for (id, width) in [("path", 380.0), ("size", 100.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.width = CGFloat(width)
            column.resizingMask = id == "path" ? .autoresizingMask : []
            sources.addTableColumn(column)
        }
        sources.headerView = nil
        sources.rowHeight = 24
        sources.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        sources.allowsMultipleSelection = true
        sources.dataSource = self
        sources.delegate = self
        sources.onDelete = { [weak self] in self?.removeFolderTapped() }
        sources.setAccessibilityLabel(L("Čo sa zálohuje"))
        let sourceScroll = scroll(sources)

        for (button, action) in [(addButton, #selector(addTapped)), (runButton, #selector(runTapped)), (addFolder, #selector(addFolderTapped)),
                                 (removeFolder, #selector(removeFolderTapped)), (deleteButton, #selector(deleteTapped)),
                                 (closeButton, #selector(closeTapped)), (saveButton, #selector(saveTapped)), (ejectBox, #selector(controlsChanged))] {
            button.target = self
            button.action = action
        }
        closeButton.keyEquivalent = "\u{1b}"
        saveButton.keyEquivalent = "\r"
        keepPopup.onChange = { [weak self] in self?.controlsChanged() }

        radios = [L("Zálohovať automaticky na pozadí"), L("Najprv sa opýtať"), L("Nerobiť nič, spustím ju ručne")].map {
            NSButton(radioButtonWithTitle: $0, target: self, action: #selector(controlsChanged))
        }
        let autoNote = noteLabel(L("Priebeh je v Prenosoch a dá sa kedykoľvek zrušiť."), width: 480)
        let autoNoteRow = NSStackView(views: [autoNote])
        autoNoteRow.edgeInsets = NSEdgeInsets(top: 0, left: 20, bottom: 0, right: 0)

        for label in [nameLabel, infoLabel] {
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        infoLabel.textColor = .secondaryLabelColor
        statusLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.maximumNumberOfLines = 2
        statusLabel.cell?.truncatesLastVisibleLine = true
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let titles = NSStackView(views: [nameLabel, infoLabel, statusLabel])
        titles.orientation = .vertical
        titles.alignment = .leading
        titles.spacing = 2
        titles.setHuggingPriority(.init(1), for: .horizontal)
        for label in [nameLabel, infoLabel, statusLabel] { label.setContentHuggingPriority(.init(1), for: .horizontal) }
        runButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        runButton.setContentHuggingPriority(.required, for: .horizontal)
        let header = NSStackView(views: [titles, runButton])
        header.alignment = .top
        header.distribution = .fill
        let folderButtons = NSStackView(views: [addFolder, removeFolder])
        let keepLabel = NSTextField(labelWithString: L("Staršie verzie každého súboru"))
        keepLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let keepRow = NSStackView(views: [keepLabel, keepPopup])
        keepRow.distribution = .fill
        keepPopup.widthAnchor.constraint(equalToConstant: 180).isActive = true
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [deleteButton, spacer, closeButton, saveButton])

        let what = boldLabel(L("Čo sa zálohuje")), when = boldLabel(L("Keď sa disk pripojí")), changes = boldLabel(L("Zmenené a zmazané súbory"))
        let body = NSStackView(views: [header, what, sourceScroll, folderButtons, when, radios[0], autoNoteRow, radios[1], radios[2], ejectBox,
                                       changes, keepRow, keepNote, bottom])
        body.orientation = .vertical
        body.alignment = .leading
        body.spacing = 8
        body.setCustomSpacing(18, after: header)
        body.setCustomSpacing(18, after: folderButtons)
        body.setCustomSpacing(2, after: radios[0])
        body.setCustomSpacing(18, after: ejectBox)
        body.setCustomSpacing(18, after: keepNote)
        body.translatesAutoresizingMaskIntoConstraints = false
        detail.addSubview(body)
        for view in [header, sourceScroll, keepRow, bottom] as [NSView] {
            view.widthAnchor.constraint(equalTo: body.widthAnchor).isActive = true
        }
        sourceScroll.setContentHuggingPriority(.init(1), for: .vertical)
        sourceScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 92).isActive = true

        empty.alignment = .center
        empty.textColor = .secondaryLabelColor
        empty.preferredMaxLayoutWidth = 360
        let emptyClose = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
        let emptyBox = NSStackView(views: [empty, emptyClose])
        emptyBox.orientation = .vertical
        emptyBox.spacing = 16
        emptyBox.identifier = NSUserInterfaceItemIdentifier("empty")

        let line = NSBox()
        line.boxType = .separator
        let root = NSView()
        for view in [listScroll, addButton, line, detail, emptyBox] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            listScroll.topAnchor.constraint(equalTo: root.topAnchor, constant: 8),
            listScroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            listScroll.widthAnchor.constraint(equalToConstant: 220),
            listScroll.bottomAnchor.constraint(equalTo: addButton.topAnchor, constant: -10),
            addButton.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            addButton.widthAnchor.constraint(equalToConstant: 196),
            addButton.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16),
            line.leadingAnchor.constraint(equalTo: listScroll.trailingAnchor),
            line.widthAnchor.constraint(equalToConstant: 1),
            line.topAnchor.constraint(equalTo: root.topAnchor),
            line.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            detail.leadingAnchor.constraint(equalTo: line.trailingAnchor),
            detail.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            detail.topAnchor.constraint(equalTo: root.topAnchor),
            detail.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            detail.widthAnchor.constraint(greaterThanOrEqualToConstant: 560),
            body.topAnchor.constraint(equalTo: detail.topAnchor, constant: 18),
            body.leadingAnchor.constraint(equalTo: detail.leadingAnchor, constant: 22),
            body.trailingAnchor.constraint(equalTo: detail.trailingAnchor, constant: -22),
            body.bottomAnchor.constraint(equalTo: detail.bottomAnchor, constant: -16),
            emptyBox.centerXAnchor.constraint(equalTo: detail.centerXAnchor),
            emptyBox.centerYAnchor.constraint(equalTo: detail.centerYAnchor),
        ])
        window.contentView = root
        window.setContentSize(NSSize(width: 800, height: 660))
        window.contentMinSize = NSSize(width: 800, height: 600)
    }

    // MARK: - Zobrazenie

    @objc private func backupsChanged() { refresh() }

    private func refresh() {
        var all = manager.items
        if let draft, isNew { all.append(draft) }
        // Uložená záloha, ktorú medzitým niekto zmazal, sa už neupravuje.
        if let draft, !isNew, !all.contains(where: { $0.id == draft.id }) { self.draft = nil }
        rows = all
        foreign = manager.store.unusable
        if let index = foreignRow, index >= foreign.count { foreignRow = nil }
        if draft == nil && foreignRow == nil {
            if let first = rows.first { open(first) } else if !foreign.isEmpty { foreignRow = 0 }
        }
        // Čo zapísal beh, sa prevezme; rozpísané voľby ostanú.
        if let draft, let stored = manager.items.first(where: { $0.id == draft.id }) {
            self.draft?.name = stored.name
            self.draft?.folder = stored.folder
            self.draft?.lastRun = stored.lastRun
            self.draft?.lastSuccess = stored.lastSuccess
            self.draft?.lastResult = stored.lastResult
            self.draft?.unfinished = stored.unfinished
        }
        reloading = true
        list.reloadData()
        if let index = foreignRow {
            list.selectRowIndexes([rows.count + index], byExtendingSelection: false)
        } else if let index = rows.firstIndex(where: { $0.id == draft?.id }) {
            list.selectRowIndexes([index], byExtendingSelection: false)
        }
        reloading = false
        showDetail()
    }

    private func open(_ item: DiskBackup) {
        foreignRow = nil
        draft = item
        sizes = [:]
        keepPopup.show(item.keep)
        ejectBox.state = item.ejectAfter ? .on : .off
        for (radio, trigger) in zip(radios, DiskBackup.Trigger.allCases) { radio.state = trigger == item.trigger ? .on : .off }
        sources.deselectAll(nil)
    }

    private var dirty: Bool {
        guard let draft else { return false }
        guard !isNew, let stored = manager.items.first(where: { $0.id == draft.id }) else { return true }
        return stored.sources != draft.sources || stored.trigger != draft.trigger || stored.ejectAfter != draft.ejectAfter || stored.keep != draft.keep
    }

    static func describe(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days == 0 { return L("dnes \(TransferSchedule.timeFormatter.string(from: date))") }
        if days == 1 { return L("včera") }
        if days > 1 && days <= 14 { return L("pred \(days) dňami") }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: Lang.current)
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    private func status(_ item: DiskBackup) -> String {
        if isNew && item.id == draft?.id { return L("neuložené") }
        var parts = [manager.volume(for: item) != nil ? L("pripojený") : L("nepripojený")]
        if manager.isBusy(item.id) {
            parts.append(L("zálohuje sa…"))
        } else if item.unfinished {
            parts.append(L("nedokončená"))
        } else if let date = item.lastSuccess {
            parts.append(Self.describe(date))
        }
        return parts.joined(separator: " · ")
    }

    private static func bytes(_ count: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: count, countStyle: .file)
    }

    private func showDetail() {
        let emptyBox = window.contentView?.subviews.first { $0.identifier?.rawValue == "empty" }
        detail.isHidden = draft == nil
        emptyBox?.isHidden = draft != nil
        empty.stringValue = foreignRow == nil
            ? L("Zatiaľ nie je nastavená žiadna záloha. Pripojte externý disk alebo USB kľúč a stlačte „Pridať disk…“.")
            : L("Túto zálohu nastavila iná verzia appky. Táto verzia ju nevie upraviť ani spustiť; nastavenie ostáva nezmenené.")
        // Skryté tlačidlá nesmú reagovať na Enter a Esc.
        saveButton.keyEquivalent = draft == nil ? "" : "\r"
        closeButton.keyEquivalent = draft == nil ? "" : "\u{1b}"
        guard let draft else { return }
        let volume = manager.volume(for: draft)
        nameLabel.stringValue = draft.name
        nameLabel.toolTip = draft.name
        if let volume {
            infoLabel.stringValue = volume.total > 0
                ? L("\(volume.kindTitle) · voľné \(Self.bytes(volume.free)) zo \(Self.bytes(volume.total))") : volume.kindTitle
        } else {
            infoLabel.stringValue = L("Disk nie je pripojený.")
        }
        infoLabel.toolTip = L("Priečinok záloh na disku: \(draft.folder)")
        statusLabel.stringValue = draft.lastResult ?? ""
        statusLabel.toolTip = draft.lastResult
        statusLabel.isHidden = statusLabel.stringValue.isEmpty
        runButton.isEnabled = volume != nil && !manager.isBusy(draft.id)
        runButton.title = manager.isBusy(draft.id) ? L("Zálohuje sa…") : L("Zálohovať teraz")
        if let keep = draft.keep {
            keepNote.stringValue = keep == 0
                ? L("Staršie verzie sa nevytvárajú: zmenený súbor sa na disku prepíše. Nič sa nezmaže.")
                : L("Pri každom súbore ostane najviac \(keep) starších verzií v priečinku „_verzie“, najstaršie appka po zálohe zmaže.")
        } else {
            keepNote.stringValue = L("Pri voľbe Všetky sa z disku nič samo nemaže; keď dochádza miesto, appka len upozorní.")
        }
        saveButton.isEnabled = dirty
        deleteButton.isEnabled = true
        removeFolder.isEnabled = !sources.selectedRowIndexes.isEmpty
        let selected = sources.selectedRowIndexes
        sources.reloadData()
        sources.selectRowIndexes(selected.filteredIndexSet { $0 < draft.sources.count }, byExtendingSelection: false)
        draft.sources.forEach(measure)
    }

    /// Veľkosť priečinka na pozadí – disk, ktorý neodpovedá, okno nezastaví.
    private func measure(_ path: String) {
        guard sizes[path] == nil, !measuring.contains(path) else { return }
        measuring.insert(path)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var total: Int64 = -1
            var isFolder: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isFolder), isFolder.boolValue {
                total = 0
                let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
                if let walker = FileManager.default.enumerator(at: URL(fileURLWithPath: path, isDirectory: true),
                                                               includingPropertiesForKeys: Array(keys), options: []) {
                    var count = 0
                    for case let url as URL in walker {
                        count += 1
                        if count % 500 == 0 {
                            var stop = false
                            DispatchQueue.main.sync { stop = self == nil || self?.closed == true }
                            if stop { total = -2; break }
                        }
                        let values = try? url.resourceValues(forKeys: keys)
                        if values?.isRegularFile == true { total = RemoteFree.addSizes(total, Int64(values?.fileSize ?? 0)) }
                    }
                }
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.measuring.remove(path)
                if total == -2 { return }
                self.sizes[path] = total
                if let row = self.draft?.sources.firstIndex(of: path), row < self.sources.numberOfRows {
                    self.sources.reloadData(forRowIndexes: [row], columnIndexes: [1])
                }
            }
        }
    }

    // MARK: - Tabuľky

    func numberOfRows(in tableView: NSTableView) -> Int {
        tableView === list ? rows.count + foreign.count : draft?.sources.count ?? 0
    }

    private static func cellLabel(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.lineBreakMode = .byTruncatingMiddle
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return label
    }

    private static func cell(_ view: NSView, inset: CGFloat = 4) -> NSTableCellView {
        let cell = NSTableCellView()
        view.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: inset),
            view.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -inset),
            view.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        if tableView === list {
            let other = row - rows.count
            guard rows.indices.contains(row) || foreign.indices.contains(other) else { return nil }
            let item = rows.indices.contains(row) ? rows[row]
                : DiskBackup(volume: foreign[other].volume, name: foreign[other].name, folder: "")
            let name = Self.cellLabel(item.name)
            name.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
            let state = Self.cellLabel(rows.indices.contains(row) ? status(item) : L("z inej verzie appky"))
            state.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            state.textColor = .secondaryLabelColor
            let texts = NSStackView(views: [name, state])
            texts.orientation = .vertical
            texts.alignment = .leading
            texts.spacing = 1
            let icon = NSImageView()
            let symbol = manager.volume(for: item)?.kind == .card ? "sdcard" : "externaldrive"
            icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            icon.setContentHuggingPriority(.required, for: .horizontal)
            icon.widthAnchor.constraint(equalToConstant: 20).isActive = true
            let stack = NSStackView(views: [icon, texts])
            stack.spacing = 6
            let cell = Self.cell(stack)
            cell.toolTip = item.name
            return cell
        }
        guard let path = draft?.sources[row] else { return nil }
        if tableColumn?.identifier.rawValue == "path" {
            let label = Self.cellLabel(path)
            label.toolTip = path
            return Self.cell(label)
        }
        let size = sizes[path]
        let label = Self.cellLabel(size == nil ? "…" : size! < 0 ? L("nenašiel sa") : Self.bytes(size!))
        label.alignment = .right
        label.textColor = .secondaryLabelColor
        return Self.cell(label)
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !reloading, let table = notification.object as? NSTableView else { return }
        if table === sources {
            removeFolder.isEnabled = !sources.selectedRowIndexes.isEmpty
            return
        }
        let row = list.selectedRow
        let other = row - rows.count
        if foreign.indices.contains(other) {
            leaveDraft { [weak self] leave in
                guard let self else { return }
                if leave {
                    self.discard()
                    self.foreignRow = other
                }
                self.refresh()
            }
            return
        }
        guard rows.indices.contains(row), rows[row].id != draft?.id else { return }
        let target = rows[row]
        leaveDraft { [weak self] leave in
            guard let self else { return }
            if leave { self.open(target) }
            self.refresh()
        }
    }

    // MARK: - Úpravy

    /// Pred odchodom z rozpísanej zálohy (iný disk, zatvorenie okna) sa opýta, čo so zmenami.
    private func leaveDraft(_ then: @escaping (Bool) -> Void) {
        guard dirty, let draft else { then(true); return }
        let alert = NSAlert()
        alert.messageText = L("Uložiť zmeny zálohy „\(draft.name)“?")
        alert.addButton(withTitle: L("Uložiť"))
        alert.addButton(withTitle: L("Zahodiť"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self else { return }
            // Ďalšia otázka (menej verzií, chýbajúci priečinok) sa ukáže až po zavretí tejto.
            DispatchQueue.main.async {
                switch response {
                case .alertFirstButtonReturn: self.save(then)
                case .alertSecondButtonReturn:
                    self.discard()
                    then(true)
                default: then(false)
                }
            }
        }
    }

    private func discard() {
        draft = nil
        isNew = false
    }

    private func say(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.beginKeyedSheet(for: window) { _ in }
    }

    /// Uloží rozpísanú zálohu; bez priečinka ju odmietne, menej verzií si nechá potvrdiť.
    private func save(_ then: @escaping (Bool) -> Void) {
        guard let draft else { then(true); return }
        if draft.sources.isEmpty {
            say(L("Zálohu nemožno uložiť"), L("Pridajte aspoň jeden priečinok, ktorý sa má zálohovať."))
            then(false)
            return
        }
        let store: (DiskBackup) -> Void = { [weak self] draft in
            guard let self else { return }
            self.isNew = false
            // Značku dostane len disk, ktorý si používateľ práve vybral. Pri úprave staršej zálohy môže byť pripojený
            // iný disk s rovnakým identifikátorom – o ňom rozhodne až otázka.
            let first = !self.manager.items.contains { $0.id == draft.id }
            self.manager.save(draft)
            if first { self.manager.mark(draft.id) }
            self.refresh()
            then(true)
        }
        let old = manager.items.first { $0.id == draft.id }
        // Nová záloha: priečinok (môže patriť inému počítaču) a verzie na disku sa zisťujú mimo hlavného vlákna.
        if old == nil {
            let mount = manager.volume(for: draft)?.mount, former = manager.store.former
            guard !saving else { then(false); return }
            saving = true
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let (fresh, found) = DiskBackupManager.resolve(draft, mount: mount, former: former)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.saving = false
                    // Medzitým zahodená alebo vybraná iná záloha: nič sa neuloží.
                    guard self.draft?.id == draft.id else { then(false); return }
                    self.draft?.id = fresh.id
                    self.draft?.folder = fresh.folder
                    if DiskBackupManager.mustConfirm(old: nil, new: fresh, versionsOnDisk: found) {
                        self.confirmFewer(fresh, store: { store(fresh) }, then: then)
                    } else {
                        store(fresh)
                    }
                }
            }
            return
        }
        if DiskBackupManager.mustConfirm(old: old, new: draft, versionsOnDisk: false) {
            confirmFewer(draft, store: { store(draft) }, then: then)
        } else {
            store(draft)
        }
    }

    private func confirmFewer(_ draft: DiskBackup, store: @escaping () -> Void, then: @escaping (Bool) -> Void) {
        let keep = draft.keep ?? 0
        let alert = NSAlert()
        alert.messageText = L("Ponechať menej starších verzií?")
        alert.informativeText = L("Po ďalšej zálohe appka z disku „\(draft.name)“ natrvalo zmaže verzie nad \(keep) pri každom súbore.")
        alert.addButton(withTitle: L("Uložiť"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.beginKeyedSheet(for: window) { response in
            if response == .alertFirstButtonReturn { store() } else { then(false) }
        }
    }

    @objc private func saveTapped() { save { _ in } }

    @objc private func controlsChanged() {
        guard draft != nil else { return }
        if let index = radios.firstIndex(where: { $0.state == .on }) { draft?.trigger = DiskBackup.Trigger.allCases[index] }
        draft?.ejectAfter = ejectBox.state == .on
        draft?.keep = keepPopup.keep
        showDetail()
    }

    @objc private func runTapped() {
        guard let id = draft?.id else { return }
        if dirty {
            save { [weak self] saved in if saved { self?.manager.run(id) } }
        } else {
            manager.run(id)
        }
    }

    @objc private func addFolderTapped() {
        guard draft != nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = L("Pridať")
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK else { return }
            DispatchQueue.main.async { self.addFolders(panel.urls.map(\.path)) }
        }
    }

    private func addFolders(_ paths: [String]) {
        guard let id = draft?.id else { return }
        // Cesta bez odkazov (číta disk, preto mimo hlavného vlákna).
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let real = paths.map { DiskBackup.realFolder($0) }
            DispatchQueue.main.async {
                if self?.draft?.id == id { self?.addResolved(real) }
            }
        }
    }

    private func addResolved(_ paths: [String]) {
        guard var item = draft else { return }
        let mount = manager.volume(for: item)?.mount
        var problems: [String] = []
        for path in paths {
            if let problem = DiskBackup.sourceProblem(path, existing: item.sources, mount: mount) {
                problems.append("\((path as NSString).lastPathComponent): \(problem)")
            } else {
                item.sources.append(path)
            }
        }
        draft = item
        showDetail()
        if !problems.isEmpty { say(L("Priečinok sa nepridal"), problems.joined(separator: "\n")) }
    }

    @objc private func removeFolderTapped() {
        guard var item = draft else { return }
        for index in sources.selectedRowIndexes.reversed() where item.sources.indices.contains(index) { item.sources.remove(at: index) }
        draft = item
        sources.deselectAll(nil)
        showDetail()
    }

    @objc private func deleteTapped() {
        guard let item = draft else { return }
        if isNew {
            discard()
            refresh()
            return
        }
        let alert = NSAlert()
        alert.messageText = L("Prestať zálohovať na disk „\(item.name)“?")
        alert.informativeText = L("Súbory, ktoré už sú na disku, tam ostanú. Zmaže sa len toto nastavenie.")
        if manager.isBusy(item.id) { alert.informativeText += " " + L("Bežiaca záloha sa zruší.") }
        alert.addButton(withTitle: L("Prestať zálohovať"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            self.discard()
            self.manager.remove(item.id)
            self.refresh()
        }
    }

    // MARK: - Pridať disk

    @objc private func addTapped() {
        addButton.isEnabled = false
        let manager = self.manager
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = manager.scan()
            DispatchQueue.main.async {
                guard let self else { return }
                self.addButton.isEnabled = true
                guard !self.closed else { return }
                self.showAddMenu(found)
            }
        }
    }

    private func showAddMenu(_ found: [DiskBackupVolume]) {
        let used = Set(manager.items.map(\.volume) + manager.store.unusable.map(\.volume))
        addCandidates = found.filter { !used.contains($0.identity) && !(isNew && draft?.volume == $0.identity) }
        let menu = NSMenu()
        menu.autoenablesItems = false
        for (index, volume) in addCandidates.enumerated() {
            let item = NSMenuItem(title: "\(volume.name)  –  \(volume.kindTitle)", action: #selector(addChosen(_:)), keyEquivalent: "")
            item.target = self
            item.tag = index
            if volume.identity.isEmpty {
                item.title += "  –  " + L("disk nemá identifikátor, nedá sa pridať")
                item.isEnabled = false
            } else if addCandidates.filter({ $0.identity == volume.identity }).count > 1 {
                item.title += "  –  " + L("dva disky s rovnakým identifikátorom")
                item.isEnabled = false
            }
            menu.addItem(item)
        }
        if addCandidates.isEmpty {
            let none = NSMenuItem(title: L("Nie je pripojený žiadny ďalší vhodný disk"), action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: addButton.bounds.height + 4), in: addButton)
    }

    @objc private func addChosen(_ sender: NSMenuItem) {
        if addCandidates.indices.contains(sender.tag) { add(addCandidates[sender.tag]) }
    }

    /// Nová (zatiaľ neuložená) záloha na pripojený disk.
    func add(_ volume: DiskBackupVolume) {
        if let existing = manager.items.first(where: { $0.volume == volume.identity }) {
            if existing.id != draft?.id {
                leaveDraft { [weak self] leave in
                    if leave { self?.open(existing); self?.refresh() }
                }
            }
            return
        }
        if isNew && draft?.volume == volume.identity { return }
        leaveDraft { [weak self] leave in
            guard let self, leave else { return }
            let computer = Host.current().localizedName ?? "Mac"
            var item = DiskBackup(volume: volume.identity, name: volume.name, folder: DiskBackup.defaultFolder(computer: computer))
            item.keep = self.manager.store.defaultKeep
            self.isNew = true
            self.open(item)
            self.refresh()
        }
    }

    // MARK: - Zatvorenie

    @objc private func closeTapped() { window.performClose(nil) }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard dirty else { return true }
        leaveDraft { [weak self] leave in
            if leave { self?.window.close() }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        closed = true
        discard()
        NotificationCenter.default.removeObserver(self)
        Self.current = nil
        DispatchQueue.main.async { Self.onVisibilityChange() }
    }
}

// MARK: - Karta „Zálohy“ v Nastaveniach

final class DiskBackupSettingsPane: NSObject {
    let view = NSStackView()
    private let manager: DiskBackupManager
    private let askBox = NSButton(checkboxWithTitle: L("Pri prvom pripojení disku sa opýtať, či naň zálohovať"), target: nil, action: nil)
    private let keepPopup = KeepPopUp()
    private let loginBox = NSButton(checkboxWithTitle: L("Spúšťať Rsync Commander po prihlásení"), target: nil, action: nil)
    private let approval = noteLabel(L("Spúšťanie treba ešte povoliť v Nastaveniach systému → Všeobecné → Prihlasovacie položky."), width: 390)

    init(manager: DiskBackupManager = .shared) {
        self.manager = manager
        super.init()
        askBox.target = self
        askBox.action = #selector(askToggled)
        loginBox.target = self
        loginBox.action = #selector(loginToggled)
        keepPopup.onChange = { [weak self] in
            guard let self else { return }
            self.manager.store.defaultKeep = self.keepPopup.keep
        }
        keepPopup.widthAnchor.constraint(equalToConstant: 160).isActive = true
        // Dlhý text vedľa políčka sa zalomí; klik naň políčko prepne.
        func wrapping(_ box: NSButton) -> NSView {
            let label = NSTextField(wrappingLabelWithString: box.title)
            label.preferredMaxLayoutWidth = 385
            label.addGestureRecognizer(NSClickGestureRecognizer(target: box, action: #selector(NSButton.performClick(_:))))
            box.setAccessibilityLabel(box.title)
            box.title = ""
            let row = NSStackView(views: [box, label])
            row.alignment = .firstBaseline
            row.spacing = 7
            return row
        }
        let ask = wrapping(askBox), login = wrapping(loginBox)
        let askNote = noteLabel(L("Vypnuté: zálohu nastavíte v ponuke Úlohy → Zálohy na disk…"), width: 390)
        let keepRow = NSStackView(views: [NSTextField(labelWithString: L("Staršie verzie každého súboru")), keepPopup])
        keepRow.spacing = 8
        let keepNote = noteLabel(L("Pri každom disku sa dá zvoliť inak. Pri obmedzenom počte appka najstaršie verzie maže."), width: 390)
        let loginNote = noteLabel(L("Aby sa záloha spustila, aj keď appku neotvoríte."), width: 390)
        let views: [NSView] = [boldLabel(L("Nové disky")), ask, askNote, boldLabel(L("Predvolené pre nové zálohy")), keepRow, keepNote,
                               boldLabel(L("Beh na pozadí")), login, loginNote, approval]
        views.forEach { view.addArrangedSubview($0) }
        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 8
        view.setCustomSpacing(3, after: ask)
        view.setCustomSpacing(18, after: askNote)
        view.setCustomSpacing(18, after: keepNote)
        view.setCustomSpacing(3, after: login)
        refresh()
    }

    /// Zaškrtnutie ukazuje skutočný stav v systéme.
    func refresh() {
        askBox.state = manager.store.askNewDisks ? .on : .off
        keepPopup.show(manager.store.defaultKeep)
        let state = LoginStart.state()
        loginBox.state = state == .off ? .off : .on
        approval.isHidden = state != .needsApproval
    }

    @objc private func askToggled() {
        manager.store.askNewDisks = askBox.state == .on
    }

    @objc private func loginToggled() {
        do {
            try LoginStart.set(loginBox.state == .on)
        } catch {
            let alert = NSAlert()
            alert.messageText = L("Spúšťanie po prihlásení sa nepodarilo zmeniť")
            alert.informativeText = error.localizedDescription
            alert.addButton(withTitle: "OK")
            _ = alert.runKeyed()
        }
        refresh()
        NotificationCenter.default.post(name: CollapsibleNote.changed, object: nil)   // okno sa prispôsobí poznámke
    }
}

// MARK: - Ukážky okien do PNG

extension DiskBackupWindowController {
    /// `--disk-backup-preview <priečinok>`: všetky nové okná s vymyslenými diskami, svetlé aj tmavé. Nič sa neukáže na obrazovke.
    static func writePreviews(to folder: String) {
        _ = NSApplication.shared
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        LoginStart.state = { .off }
        LoginStart.set = { _ in }
        let manager = DiskBackupManager(store: .memory())
        DiskBackupManager.shared.store = manager.store
        manager.background = { $0() }
        manager.main = { $0() }
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-preview-\(Platform.pid)")
        defer { try? FileManager.default.removeItem(at: base) }
        var paths: [String] = []
        for (name, size) in [("Documents", 2_100_000), ("Pictures", 31_400_000), ("Projects", 840_000)] {
            let dir = base.appendingPathComponent(name)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try? Data(count: size).write(to: dir.appendingPathComponent("data.bin"))
            paths.append(dir.path)
        }
        let volume = DiskBackupVolume(identity: "A", mount: "/Volumes/Záloha doma", name: "Záloha doma", kind: .stick,
                                      total: 128_000_000_000, free: 84_200_000_000)
        var first = DiskBackup(volume: "A", name: "Záloha doma", folder: "Rsync Commander/Mac", sources: paths)
        first.lastSuccess = Date().addingTimeInterval(-600)
        first.lastResult = L("Záloha je hotová.")
        var second = DiskBackup(volume: "B", name: "Archív 2 TB", folder: "Rsync Commander/Mac", sources: paths)
        second.lastSuccess = Date().addingTimeInterval(-9 * 86_400)
        var third = DiskBackup(volume: "C", name: "Fotky", folder: "Rsync Commander/Mac", sources: paths)
        third.lastSuccess = Date().addingTimeInterval(-40 * 86_400)
        manager.save(first)
        manager.save(second)
        manager.save(third)
        manager.started(with: [volume])
        // Čakanie na veľkosti priečinkov, ktoré sa počítajú na pozadí.
        func settle() { RunLoop.main.run(until: Date().addingTimeInterval(0.8)) }

        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua)] {
            let look = NSAppearance(named: appearance)!
            NSApp.appearance = look
            func shoot(_ window: NSWindow, _ name: String) {
                guard let view = window.contentView else { return }
                window.appearance = look
                view.layoutSubtreeIfNeeded()
                guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                // Obsah okna nemá vlastné pozadie – doplní sa farba okna daného vzhľadu.
                let image = NSImage(size: view.bounds.size)
                image.lockFocus()
                look.performAsCurrentDrawingAppearance {
                    NSColor.windowBackgroundColor.setFill()
                    NSRect(origin: .zero, size: view.bounds.size).fill()
                }
                rep.draw(in: NSRect(origin: .zero, size: view.bounds.size), from: .zero, operation: .sourceOver,
                         fraction: 1, respectFlipped: true, hints: nil)
                image.unlockFocus()
                guard let tiff = image.tiffRepresentation, let out = NSBitmapImageRep(data: tiff) else { return }
                try? out.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name)-\(suffix).png"))
            }
            let main = DiskBackupWindowController(manager: manager)
            main.refresh()
            settle()
            shoot(main.window, "backups")
            var long = first
            long.name = "Veľmi dlhé meno externého disku, ktoré sa do okna určite nezmestí celé"
            long.sources = (1...30).map { "/Users/anna/Projects/veľmi/dlhá/cesta/k/priečinku/ktorý/sa/nezmestí/do/okna/číslo-\($0)" }
            long.keep = 7
            main.open(long)
            main.showDetail()
            settle()
            shoot(main.window, "backups-long")
            NotificationCenter.default.removeObserver(main)
            let empty = DiskBackupWindowController(manager: DiskBackupManager(store: .memory()))
            empty.refresh()
            shoot(empty.window, "backups-empty")
            NotificationCenter.default.removeObserver(empty)
            shoot(DiskBackupQuestion.newDiskQuestion(volume, manager: manager).panel, "question-new")
            shoot(DiskBackupQuestion.runQuestion(first, volume, manager: manager).panel, "question-run")
            let settings = SettingsWindowController()
            settings.showBackupsTabForPreview()
            shoot(settings.window, "settings-backups")
        }
    }
}
#endif
