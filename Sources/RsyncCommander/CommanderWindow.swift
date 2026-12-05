import AppKit
import SwiftUI

/// Príkazy z hlavného menu, ktoré sa týkajú okna s panelmi.
enum WindowCommand: Int {
    case filter, folderSizes, compare, saveJob, manageJobs
    case back, forward, newTab, nextTab, previousTab
    case multiRename, search, terminal, toggleHidden
    case pauseJob, cancelJob
}

/// Dvojpanelové okno: aktívny panel je zdroj, druhý panel je cieľ.
final class CommanderWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let left = FilePane()
    private let right = FilePane()
    private var activeIsLeft = true
    private let draft: JobDraft

    /// Vráti true, ak sa úloha naozaj spustila.
    var onStart: ((JobOptions) -> Bool)?

    private var buttons: [JobMode: NSButton] = [:]
    private let hiddenToggle = NSButton(checkboxWithTitle: L("Skryté súbory"), target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private var highlighted: JobMode?
    /// Tlačidlá s textom v lište pod panelmi – klasická téma ich kreslí ako lištu kláves z DOS-u.
    private var barButtons: [NSButton] = []
    private let logPane = LogPane()
    private let logToggle = NSButton()
    private var logJobID: UUID?
    private var collapsedBottom: NSLayoutConstraint!
    private var expandedConstraints: [NSLayoutConstraint] = []

    private var keyField: NSTextField?
    private var compare: CompareController?
    private var jobsEditor: SavedJobsEditor?
    private var renamer: MultiRenameController?
    private var searcher: SearchController?

    var onClose: (() -> Void)?
    var onShowTransfers: (() -> Void)?
    /// Všetky úlohy, najnovšia prvá – na tlačidlá Pozastaviť a Zrušiť v stavovom riadku.
    var jobs: (() -> [RsyncJob])?
    private let pauseButton = NSButton()
    private let cancelButton = NSButton()

    private var active: FilePane { activeIsLeft ? left : right }
    private var passive: FilePane { activeIsLeft ? right : left }

    override init() {
        draft = JobDraft(options: Preferences.loadOptions())
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 680),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        build()
    }

    private func build() {
        window.title = "Rsync Commander"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 960, height: 520)
        window.delegate = self

        let panes = NSStackView(views: [left, right])
        panes.orientation = .horizontal
        panes.distribution = .fillEqually
        panes.spacing = 10

        func makeButton(_ mode: JobMode, _ action: Selector) -> NSButton {
            let button = NSButton(title: mode.title, target: self, action: action)
            button.bezelStyle = .rounded
            button.toolTip = mode.explanation
            buttons[mode] = button
            return button
        }
        let copy = makeButton(.copy, #selector(copyAction))
        let move = makeButton(.move, #selector(moveAction))
        let mirror = makeButton(.mirror, #selector(mirrorAction))
        let verify = makeButton(.verify, #selector(verifyAction))
        let compareButton = NSButton(title: L("Porovnať…"), target: self, action: #selector(compareFolders))
        compareButton.bezelStyle = .rounded
        compareButton.toolTip = L("Porovná priečinky v oboch paneloch a ukáže rozdiely. Pri každom súbore sa dá zvoliť, či a ktorým smerom sa prenesie (⌘D).")

        let newDir = NSButton(title: L("Nový priečinok  F7"), target: self, action: #selector(newFolder))
        newDir.bezelStyle = .rounded
        newDir.toolTip = L("Vytvorí priečinok v aktívnom paneli (F7 alebo ⇧⌘N)")
        let edit = NSButton(title: L("Upraviť  F4"), target: self, action: #selector(editSelection))
        edit.bezelStyle = .rounded
        edit.toolTip = L("Otvorí označený súbor v textovom editore. Súbor zo servera sa stiahne a po uložení nahrá späť.")
        let rename = NSButton(title: L("Premenovať  F2"), target: self, action: #selector(renameSelection))
        rename.bezelStyle = .rounded
        rename.toolTip = L("Premenuje označenú položku v aktívnom paneli (F2 alebo ⇧F6)")
        let delete = NSButton(title: L("Zmazať  F8"), target: self, action: #selector(deleteSelection))
        delete.bezelStyle = .rounded
        delete.toolTip = L("Zmaže označené položky v aktívnom paneli vrátane obsahu priečinkov (F8 alebo ⌘⌫)")
        let gap = NSView()
        gap.widthAnchor.constraint(equalToConstant: 10).isActive = true

        let swap = NSButton(image: NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: L("Vymeniť panely"))!,
                            target: self, action: #selector(swapPanes))
        swap.bezelStyle = .rounded
        swap.toolTip = L("Vymeniť obsah panelov")
        let same = NSButton(title: "=", target: self, action: #selector(samePath))
        same.bezelStyle = .rounded
        same.toolTip = L("Otvoriť v druhom paneli rovnaký priečinok ako v aktívnom")
        let refresh = NSButton(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: L("Obnoviť"))!,
                               target: self, action: #selector(refreshPanes))
        refresh.bezelStyle = .rounded
        refresh.toolTip = L("Obnoviť oba panely (⌘R)")
        hiddenToggle.target = self
        hiddenToggle.action = #selector(toggleHidden)
        hiddenToggle.toolTip = L("Zobrazí aj súbory a priečinky, ktorých názov sa začína bodkou (⇧⌘.)")
        // Voľba sa pamätá medzi spusteniami.
        if UserDefaults.standard.bool(forKey: "showHidden") {
            hiddenToggle.state = .on
            left.showHidden = true
            right.showHidden = true
        }

        let help = NSButton(title: "", target: self, action: #selector(openHelp))
        help.bezelStyle = .helpButton
        help.toolTip = L("Návod (otvorí sa v prehliadači)")

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bar = NSStackView(views: [copy, move, mirror, verify, compareButton, gap, newDir, edit, rename, delete, spacer, hiddenToggle, same, swap, refresh, help])
        bar.orientation = .horizontal
        bar.spacing = 8
        barButtons = [copy, move, mirror, verify, compareButton, newDir, edit, rename, delete, same]

        let options = NSHostingView(rootView: OptionsView(draft: draft))
        options.setContentHuggingPriority(.required, for: .vertical)
        options.setContentCompressionResistancePriority(.required, for: .vertical)

        statusLabel.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.stringValue = L("Tab prepína panely · Enter otvorí · medzerník náhľad · ⌫ o úroveň vyššie · F4 upraviť · F5 kopírovať · F6 presunúť · F2 premenovať · F7 nový priečinok · F8 zmazať")

        let separator = NSBox()
        separator.boxType = .separator

        let content = NSView()
        logToggle.bezelStyle = .disclosure
        logToggle.setButtonType(.onOff)
        logToggle.title = ""
        logToggle.target = self
        logToggle.action = #selector(toggleLog)
        logToggle.toolTip = L("Zobraziť alebo skryť výpis rsyncu")
        logToggle.state = UserDefaults.standard.bool(forKey: "logPaneOpen") ? .on : .off

        let transfersButton = NSButton(title: L("Prenosy…"), target: self, action: #selector(showTransfers))
        transfersButton.bezelStyle = .rounded
        transfersButton.controlSize = .small
        transfersButton.toolTip = L("Okno so zoznamom prenosov")

        statusLabel.setContentHuggingPriority(.init(1), for: .horizontal)
        func jobButton(_ button: NSButton, _ title: String, _ action: Selector, tip: String) {
            button.title = title
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.target = self
            button.action = action
            button.toolTip = tip
            button.isHidden = true
        }
        jobButton(pauseButton, L("Pozastaviť"), #selector(pauseTapped), tip: L("Pozastaví alebo znova spustí bežiaci prenos (⌘P)"))
        jobButton(cancelButton, L("Zrušiť prenos"), #selector(cancelTapped), tip: L("Zruší bežiaci prenos (⌘.). Už prenesené súbory ostanú, neskôr sa dá pokračovať."))

        let bottomRow = NSStackView(views: [logToggle, statusLabel, pauseButton, cancelButton, transfersButton])
        bottomRow.orientation = .horizontal
        bottomRow.spacing = 6

        for view in [panes, bar, separator, options, bottomRow, logPane] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let m: CGFloat = 14
        NSLayoutConstraint.activate([
            panes.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            panes.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            panes.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
            panes.heightAnchor.constraint(greaterThanOrEqualToConstant: 220),

            bar.topAnchor.constraint(equalTo: panes.bottomAnchor, constant: 10),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),

            separator.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 10),
            separator.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            separator.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),

            options.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 10),
            options.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            options.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),

            bottomRow.topAnchor.constraint(equalTo: options.bottomAnchor, constant: 10),
            bottomRow.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            bottomRow.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),

            logPane.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            logPane.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
        ])
        collapsedBottom = bottomRow.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10)
        expandedConstraints = [
            logPane.topAnchor.constraint(equalTo: bottomRow.bottomAnchor, constant: 6),
            logPane.heightAnchor.constraint(equalToConstant: LogPane.preferredHeight),
            logPane.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
        ]
        window.contentView = content
        applyLogVisibility()

        for pane in [left, right] {
            pane.onFocus = { [weak self, weak pane] in
                guard let self, let pane else { return }
                self.setActive(left: pane === self.left)
            }
            pane.onSelectionChange = { [weak self] in self?.syncDraft() }
            pane.onPathChange = { [weak self] in
                self?.savePaths()
                self?.syncDraft()
            }
            pane.onSlowLoad = { [weak self] in
                // Načítanie trvalo dlho = systém sa zrejme pýtal na povolenie.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.bringBack() }
            }
            pane.onTransfer = { [weak self] sources, destination, move in
                self?.transfer(sources: sources, to: destination, move: move)
            }
            pane.onCommand = { [weak self] command in
                guard let self else { return }
                switch command {
                case .switchPane: self.passive.focus()
                case .copy: self.run(.copy)
                case .move: self.run(.move)
                case .newFolder: self.newFolder()
                case .delete: self.deleteSelection()
                case .rename: self.renameSelection()
                case .connect: self.connectDialog()
                case .edit: self.editSelection()
                }
            }
        }

        let defaults = UserDefaults.standard
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for (pane, key) in [(left, "left"), (right, "right")] {
            // Karty so servermi pri štarte neobnovujeme, rovnako ako uložený server v paneli.
            let saved = (defaults.stringArray(forKey: key + "Tabs") ?? []).filter { RsyncCommand.isDirectory($0) }
            let current = validPath(defaults.string(forKey: key + "Path")) ?? home
            if saved.count > 1 {
                pane.restoreTabs(saved, index: saved.firstIndex(of: current) ?? 0)
            } else {
                pane.navigate(to: current)
            }
        }
        setActive(left: true)

        NotificationCenter.default.addObserver(self, selector: #selector(applyTheme), name: Themes.changed, object: nil)
        applyTheme()

        window.center()
        window.setFrameAutosaveName("RsyncCommander")
    }

    /// Téma prefarbí celé okno: pozadie, titulok a podľa jasu pozadia aj svetlé či tmavé ovládacie prvky.
    @objc private func applyTheme() {
        if let theme = Themes.current {
            window.appearance = NSAppearance(named: theme.isDark ? .darkAqua : .aqua)
            window.backgroundColor = theme.backgroundColor
            window.titlebarAppearsTransparent = true
        } else {
            window.appearance = nil
            window.backgroundColor = .windowBackgroundColor
            window.titlebarAppearsTransparent = false
        }
        styleBar()
    }

    /// V klasickej téme vyzerajú tlačidlá ako spodná lišta Norton Commandera: čierny text na
    /// tyrkysovom podklade bez rámika. Volá sa po každej zmene nadpisu, lebo ten farbu zahodí.
    private func styleBar() {
        let theme = Themes.current
        for button in barButtons {
            let title = button.title.trimmingCharacters(in: .whitespaces)
            guard let theme, theme.isClassic else {
                if !button.isBordered {
                    button.isBordered = true
                    button.layer?.backgroundColor = nil
                    button.title = title
                }
                continue
            }
            let lit = buttons.contains { $0.key == highlighted && $0.value === button }
            button.isBordered = false
            button.wantsLayer = true
            button.layer?.backgroundColor = (lit ? theme.headerColor : theme.selectionColor).cgColor
            button.attributedTitle = NSAttributedString(string: " \(title) ", attributes: [
                .font: theme.font(), .foregroundColor: theme.selectionTextColor,
            ])
        }
    }

    private func validPath(_ path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        // Uložený server pri štarte neotvárame – hneď by sa pýtal na spojenie alebo heslo.
        return RsyncCommand.isDirectory(path) ? path : nil
    }

    // MARK: - Zobrazenie

    /// Ukáže okno. Ak prišli položky z Findera, otvorí ich priečinok v ľavom paneli a označí ich.
    func show(sources: [String], mode: JobMode?) {
        if let first = sources.first {
            let parent = (first as NSString).deletingLastPathComponent
            let names = Set(sources.filter { ($0 as NSString).deletingLastPathComponent == parent }
                .map { ($0 as NSString).lastPathComponent })
            left.showHidden = left.showHidden || names.contains { $0.hasPrefix(".") }
            left.navigate(to: parent, select: names)
            setActive(left: true)
        } else {
            left.reloadIfLocal()
            right.reloadIfLocal()
        }
        highlight(mode)
        updateJobButtons()
        // Kým je okno otvorené, appka má ikonu v Docku a je v ⌘Tab – inak by sa okno po
        // systémovom dialógu (napr. povolenie prístupu k priečinku) stratilo za ostatnými.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        active.focus()
        DispatchQueue.main.async { RsyncInstaller.promptIfNeeded() }
    }

    private func highlight(_ mode: JobMode?) {
        highlighted = mode
        for (key, button) in buttons {
            button.bezelColor = key == mode ? .controlAccentColor : nil
        }
        styleBar()
    }

    private func setActive(left isLeft: Bool) {
        activeIsLeft = isLeft
        left.setActive(isLeft)
        right.setActive(!isLeft)
        for (mode, button) in buttons {
            let key = mode == .copy ? "  F5" : mode == .move ? "  F6" : ""
            button.title = isLeft ? "\(mode.title) →\(key)" : "← \(mode.title)\(key)"
        }
        styleBar()
        syncDraft()
    }

    /// Premietne aktuálny výber do náhľadu príkazu.
    private func syncDraft() {
        let selection = active.selectedPaths
        if draft.options.sources != selection { draft.options.sources = selection }
        if draft.options.destination != passive.path { draft.options.destination = passive.path }
        if draft.options.contentsOnly { draft.options.contentsOnly = false }
    }

    private func savePaths() {
        UserDefaults.standard.set(left.path, forKey: "leftPath")
        UserDefaults.standard.set(right.path, forKey: "rightPath")
        UserDefaults.standard.set(left.tabState.paths, forKey: "leftTabs")
        UserDefaults.standard.set(right.tabState.paths, forKey: "rightTabs")
    }

    /// Úloha, ktorej sa týkajú tlačidlá v stavovom riadku: bežiaca alebo pozastavená, inak čakajúca vo fronte.
    private var controllableJob: RsyncJob? {
        let all = jobs?() ?? []
        return all.first { $0.state == .running || $0.state == .paused } ?? all.first { $0.state == .queued }
    }

    var hasControllableJob: Bool { controllableJob != nil }

    private func updateJobButtons() {
        let job = controllableJob
        pauseButton.isHidden = job == nil || job?.state == .queued
        cancelButton.isHidden = job == nil
        pauseButton.title = job?.state == .paused ? L("Pokračovať") : L("Pozastaviť")
    }

    @objc private func pauseTapped() {
        controllableJob?.togglePause()
        updateJobButtons()
    }

    @objc private func cancelTapped() {
        guard let job = controllableJob else { return }
        let alert = NSAlert()
        alert.messageText = L("Zrušiť prenos?")
        alert.informativeText = L("\(job.options.shortTitle)\n\nUž prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.")
        alert.addButton(withTitle: L("Zrušiť prenos"))
        alert.addButton(withTitle: L("Nechať bežať"))
        alert.beginKeyedSheet(for: window) { response in
            if response == .alertFirstButtonReturn { job.cancel() }
        }
    }

    func showStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    func jobChanged(_ job: RsyncJob) {
        updateJobButtons()
        statusLabel.stringValue = "\(job.options.shortTitle)   —   \(job.statusText)"
        if !job.state.isActive {
            left.reload()
            right.reload()
        }
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }

    // MARK: - Výpis rsyncu v okne

    @objc private func toggleLog() {
        UserDefaults.standard.set(logToggle.state == .on, forKey: "logPaneOpen")
        applyLogVisibility()
    }

    private func applyLogVisibility() {
        let open = logToggle.state == .on
        if open {
            collapsedBottom.isActive = false
            logPane.isHidden = false
            NSLayoutConstraint.activate(expandedConstraints)
        } else {
            NSLayoutConstraint.deactivate(expandedConstraints)
            logPane.isHidden = true
            collapsedBottom.isActive = true
        }
    }

    /// Výpis začne sledovať túto úlohu; ak už beží, doplní sa doterajší výstup z logu.
    func follow(_ job: RsyncJob) {
        logJobID = job.id
        logPane.clear()
        if let existing = try? String(contentsOf: job.logURL, encoding: .utf8) {
            logPane.append(existing)
        }
    }

    func jobOutput(_ job: RsyncJob, _ text: String) {
        if job.id == logJobID { logPane.append(text) }
    }

    @objc private func showTransfers() {
        onShowTransfers?()
    }

    /// Vráti okno dopredu, ak ho medzitým prekryl systémový dialóg.
    private func bringBack() {
        guard window.isVisible, !NSApp.isActive || !window.isKeyWindow else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // Po doinštalovaní rsyncu si ho všimneme pri návrate do okna.
        if !RsyncTool.current.isModern {
            RsyncTool.refresh()
            draft.objectWillChange.send()
        }
        left.reloadIfLocal()
        right.reloadIfLocal()
    }

    // MARK: - Akcie

    /// ⌘W: zavrie kartu aktívneho panela. Vráti false, ak má panel len jednu – vtedy sa zavrie okno.
    func closeTab() -> Bool {
        active.closeTab()
    }

    var showsHidden: Bool { hiddenToggle.state == .on }

    func perform(_ command: WindowCommand) {
        switch command {
        case .filter: active.toggleFilter()
        case .folderSizes: active.computeFolderSizes()
        case .compare: compareFolders()
        case .back: active.goBack()
        case .forward: active.goForward()
        case .newTab: active.newTab()
        case .nextTab: active.cycleTab(by: 1)
        case .previousTab: active.cycleTab(by: -1)
        case .toggleHidden:
            hiddenToggle.state = hiddenToggle.state == .on ? .off : .on
            toggleHidden()
        case .pauseJob: pauseTapped()
        case .cancelJob: cancelTapped()
        case .multiRename: multiRename()
        case .search: searchFiles()
        case .terminal: openTerminalHere()
        case .saveJob: saveJobDialog()
        case .manageJobs: manageJobs()
        }
    }

    @objc private func copyAction() { run(.copy) }
    @objc private func moveAction() { run(.move) }
    @objc private func mirrorAction() { run(.mirror) }
    @objc private func verifyAction() { run(.verify) }

    @objc private func openHelp() {
        NSWorkspace.shared.open(Help.url)
    }

    @objc private func swapPanes() {
        let (l, r) = (left.path, right.path)
        left.navigate(to: r)
        right.navigate(to: l)
    }

    @objc private func samePath() {
        passive.navigate(to: active.path)
    }

    @objc private func refreshPanes() {
        left.reload()
        right.reload()
    }

    @objc private func toggleHidden() {
        let show = hiddenToggle.state == .on
        UserDefaults.standard.set(show, forKey: "showHidden")
        left.showHidden = show
        right.showHidden = show
    }

    private func run(_ mode: JobMode) {
        let source = active
        let target = passive

        if source.isRemote && target.isRemote {
            warn(L("Medzi dvoma servermi sa prenášať nedá"), L("rsync vie prenášať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok."))
            return
        }
        if source.isRemote && RemoteLocation(source.path) == nil {
            warn(L("Zdroj musí byť lokálny priečinok"), L("Vzdialené umiestnenie sa dá použiť iba ako cieľ. Prepnite sa do panela s lokálnymi súbormi."))
            return
        }
        guard !target.path.isEmpty else { return }

        var options = draft.options
        options.mode = mode
        options.destination = target.path

        let selection = source.selectedPaths
        if selection.isEmpty {
            // Bez označenia má zmysel len porovnať alebo zrkadliť celé priečinky proti sebe.
            guard mode == .mirror || mode == .verify else {
                warn(L("Nie je nič označené"), L("Označte v aktívnom paneli súbory alebo priečinky, ktoré chcete \(mode == .copy ? L("skopírovať") : L("presunúť"))."))
                return
            }
            options.sources = [source.path]
            options.contentsOnly = true
        } else {
            options.sources = selection
            options.contentsOnly = false
        }

        if !target.isRemote && !source.isRemote {
            let dest = URL(fileURLWithPath: target.path).standardizedFileURL.path
            if options.contentsOnly && dest == source.path {
                warn(L("Oba panely ukazujú ten istý priečinok"), L("V druhom paneli otvorte cieľový priečinok."))
                return
            }
            if !options.contentsOnly && dest == source.path {
                warn(L("Zdroj a cieľ sú rovnaké"), L("Označené položky už v cieľovom priečinku sú. V druhom paneli otvorte iný priečinok."))
                return
            }
            if selection.contains(where: { dest == $0 || dest.hasPrefix($0 + "/") }) {
                warn(L("Cieľ je vnútri zdroja"), L("Cieľový priečinok leží v jednej z označených položiek."))
                return
            }
        }

        if let problem = RsyncCommand.remoteProblem(in: options.sources + [options.destination]) {
            warn(problem.title, problem.message)
            return
        }

        if onStart?(options) == true {
            draft.options.dryRun = false
            highlight(nil)
        }
    }

    /// Prenos položiek pustených myšou alebo vložených zo schránky.
    private func transfer(sources: [String], to destination: String, move: Bool) {
        guard !sources.isEmpty, !destination.isEmpty else { return }
        guard sources.allSatisfy({ RsyncCommand.isSafeExternalPath($0) }) else {
            warn(L("Tieto položky sa preniesť nedajú"), L("Schránka alebo ťahaný obsah neobsahuje platné cesty k súborom."))
            return
        }
        let remote = sources.filter { RsyncCommand.isRemote($0) }
        if !remote.isEmpty && (remote.count != sources.count
                               || Set(remote.map { RemoteLocation($0)?.host ?? $0 }).count > 1) {
            warn(L("Položky sú z viacerých miest"), L("Naraz sa dajú prenášať položky z tohto Macu alebo z jedného servera."))
            return
        }
        if !remote.isEmpty && RsyncCommand.isRemote(destination) {
            warn(L("Medzi dvoma servermi sa prenášať nedá"), L("rsync vie prenášať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok."))
            return
        }
        if remote.contains(where: { RemoteLocation($0) == nil }) {
            warn(L("Zdroj musí byť lokálny priečinok"), L("Vzdialené umiestnenie sa dá použiť iba ako cieľ. Prepnite sa do panela s lokálnymi súbormi."))
            return
        }
        if remote.isEmpty && !RsyncCommand.isRemote(destination) {
            let dest = URL(fileURLWithPath: destination).standardizedFileURL.path
            let paths = sources.map { URL(fileURLWithPath: $0).standardizedFileURL.path }
            if paths.contains(where: { ($0 as NSString).deletingLastPathComponent == dest }) {
                warn(L("Zdroj a cieľ sú rovnaké"), L("Položky už v cieľovom priečinku sú."))
                return
            }
            if paths.contains(where: { dest == $0 || dest.hasPrefix($0 + "/") }) {
                warn(L("Cieľ je vnútri zdroja"), L("Cieľový priečinok leží v jednej z prenášaných položiek."))
                return
            }
        }
        if let problem = RsyncCommand.remoteProblem(in: sources + [destination]) {
            warn(problem.title, problem.message)
            return
        }
        var options = draft.options
        options.mode = move ? .move : .copy
        options.sources = sources
        options.destination = destination
        options.contentsOnly = false
        options.filesFromPath = nil
        if onStart?(options) == true {
            draft.options.dryRun = false
            highlight(nil)
        }
    }

    // MARK: - Nástroje

    private func multiRename() {
        let pane = active
        let names = pane.selectedEntries.map { $0.name }
        guard !names.isEmpty else {
            warn(L("Nie je nič označené"), L("Označte v aktívnom paneli položky, ktoré chcete premenovať."))
            return
        }
        if pane.isRemote && RemoteLocation(pane.path) == nil { return }
        let controller = MultiRenameController(folder: pane.path, names: names, existing: pane.allNames)
        controller.onDone = { [weak self] selection, failure in
            pane.navigate(to: pane.path, select: selection)
            self?.passive.reloadIfLocal()
            pane.focus()
            if let failure {
                DispatchQueue.main.async { self?.warn(L("Premenovanie sa nedokončilo"), failure) }
            }
        }
        renamer = controller
        controller.begin(on: window)
    }

    private func searchFiles() {
        let pane = active
        guard !pane.path.isEmpty, !pane.isRemote || RemoteLocation(pane.path) != nil else { return }
        let controller = SearchController(folder: pane.path, showHidden: pane.showHidden)
        controller.onGo = { folder, name in
            pane.navigate(to: folder, select: [name])
            pane.focus()
        }
        searcher = controller
        controller.begin(on: window)
    }

    /// Otvorí Terminál v priečinku aktívneho panela; na serveri sa doň prihlási cez SSH.
    private func openTerminalHere() {
        let pane = active
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        guard pane.isRemote else {
            NSWorkspace.shared.open([URL(fileURLWithPath: pane.path, isDirectory: true)], withApplicationAt: terminal,
                                    configuration: NSWorkspace.OpenConfiguration())
            return
        }
        guard let remote = RemoteLocation(pane.path), RsyncCommand.isSafeExternalPath(remote.full) else {
            warn(L("Tu sa Terminál otvoriť nedá"), L("Terminál sa dá otvoriť v lokálnom priečinku alebo na serveri cez SSH."))
            return
        }
        var arguments = ["/usr/bin/ssh", "-t"]
        if let port = SSH.port(for: remote.host) { arguments += ["-p", "\(port)"] }
        if let key = SSH.keyFile(for: remote.host) { arguments += ["-i", (key as NSString).expandingTildeInPath] }
        let shell = "exec \"$SHELL\" -l"
        arguments += ["--", remote.host, remote.path.isEmpty ? shell : "cd -- \(SSH.quote(remote.path)) && \(shell)"]
        let script = "#!/bin/zsh\nrm -f -- \"$0\"\nclear\nexec " + arguments.map(RsyncCommand.shellQuote).joined(separator: " ") + "\n"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-ssh-\(UUID().uuidString.prefix(8)).command")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            NSWorkspace.shared.open([url], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
        } catch {
            warn(L("Terminál sa nepodarilo otvoriť"), error.localizedDescription)
        }
    }

    // MARK: - Uložené úlohy

    /// Uloží prenos z aktívneho panela do druhého ako pomenovanú úlohu.
    private func saveJobDialog() {
        let source = active
        let target = passive
        guard !source.path.isEmpty, !target.path.isEmpty else { return }
        if source.isRemote && target.isRemote {
            warn(L("Medzi dvoma servermi sa prenášať nedá"), L("rsync vie prenášať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok."))
            return
        }
        var options = draft.options
        let selection = source.selectedPaths
        options.sources = selection.isEmpty ? [source.path] : selection
        options.contentsOnly = selection.isEmpty
        options.destination = target.path
        options.dryRun = false
        options.filesFromPath = nil

        let alert = NSAlert()
        alert.messageText = L("Uložiť ako úlohu")
        alert.informativeText = (selection.isEmpty
            ? L("Obsah priečinka \(source.path)")
            : L("Označené položky (\(selection.count)) z \(source.path)"))
            + L("\n→ \(target.path)\n\nUloží sa aj aktuálne nastavenie volieb pod panelmi. Úlohu potom spustíte z menu Úlohy.")
        let name = NSTextField(string: Preferences.shortName(source.path) + " → " + Preferences.shortName(target.path))
        let mode = NSPopUpButton()
        mode.addItems(withTitles: JobMode.allCases.map { $0.title })
        func label(_ text: String) -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.alignment = .right
            return field
        }
        let grid = NSGridView(views: [[label(L("Názov:")), name], [label(L("Režim:")), mode]])
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.cell(for: mode)?.xPlacement = .leading
        name.widthAnchor.constraint(equalToConstant: 320).isActive = true
        grid.setFrameSize(grid.fittingSize)
        alert.accessoryView = grid
        alert.addButton(withTitle: L("Uložiť"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = name
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            options.mode = JobMode.allCases[max(0, mode.indexOfSelectedItem)]
            let title = name.stringValue.trimmingCharacters(in: .whitespaces)
            SavedJobs.all.append(SavedJob(name: title.isEmpty ? options.shortTitle : title, options: options))
            self.statusLabel.stringValue = L("Úloha uložená – nájdete ju v menu Úlohy.")
        }
    }

    private func manageJobs() {
        let editor = SavedJobsEditor()
        editor.onRun = { [weak self] job in
            DispatchQueue.main.async { self?.runSaved(job) }
        }
        jobsEditor = editor
        editor.begin(on: window)
    }

    /// Spustí uloženú úlohu. Zrkadlenie a presun si potvrdenie pýtajú samy.
    func runSaved(_ job: SavedJob) {
        let options = job.options
        if let missing = options.sources.first(where: { !RsyncCommand.isRemote($0) && !FileManager.default.fileExists(atPath: $0) }) {
            warn(L("Zdroj úlohy sa nenašiel"), missing)
            return
        }
        if let problem = RsyncCommand.remoteProblem(in: options.sources + [options.destination]) {
            warn(problem.title, problem.message)
            return
        }
        if options.mode == .mirror || options.mode == .move {
            _ = onStart?(options)
            return
        }
        let alert = NSAlert()
        alert.messageText = L("Spustiť úlohu „\(job.name)“?")
        alert.informativeText = SavedJobs.summary(options)
        alert.addButton(withTitle: L("Spustiť"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            DispatchQueue.main.async { _ = self?.onStart?(options) }
        }
    }

    // MARK: - Porovnanie priečinkov

    @objc private func compareFolders() {
        if left.isRemote && right.isRemote {
            warn(L("Medzi dvoma servermi sa porovnávať nedá"), L("rsync vie pracovať len medzi týmto Macom a serverom. V jednom z panelov otvorte lokálny priečinok."))
            return
        }
        for pane in [left, right] where pane.isRemote && RemoteLocation(pane.path) == nil {
            warn(L("Toto umiestnenie sa porovnať nedá"), L("Porovnávať sa dá lokálny priečinok a priečinok na serveri cez SSH."))
            return
        }
        guard !left.path.isEmpty, !right.path.isEmpty else { return }
        if left.path == right.path {
            warn(L("Oba panely ukazujú ten istý priečinok"), L("V druhom paneli otvorte priečinok, s ktorým chcete porovnávať."))
            return
        }
        if let problem = RsyncCommand.remoteProblem(in: [left.path, right.path]) {
            warn(problem.title, problem.message)
            return
        }
        var options = draft.options
        options.sources = []
        options.destination = ""
        let controller = CompareController(left: left.path, right: right.path, options: options)
        controller.onSync = { [weak self] jobs in
            // Úlohy sa spúšťajú až po zatvorení okna s porovnaním.
            DispatchQueue.main.async { jobs.forEach { _ = self?.onStart?($0) } }
        }
        compare = controller
        controller.begin(on: window)
    }

    // MARK: - Nový priečinok a mazanie

    @objc private func newFolder() {
        let pane = active
        let remote = RemoteLocation(pane.path)
        if pane.isRemote && remote == nil {
            warn(L("Tu sa priečinok vytvoriť nedá"), L("Vo vzdialenom umiestnení sa priečinky vytvárať nedajú. Pri kopírovaní si rsync cieľový priečinok vytvorí sám."))
            return
        }
        let alert = NSAlert()
        alert.messageText = L("Nový priečinok")
        alert.informativeText = L("Vytvorí sa v: \(pane.path)")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.stringValue = L("Nový priečinok")
        alert.accessoryView = field
        alert.addButton(withTitle: L("Vytvoriť"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            if let remote {
                let first = name.split(separator: "/").first.map(String.init) ?? name
                let path = RemoteLocation(remote.child(name))?.path ?? name
                SSH.run(host: remote.host, command: "mkdir -p -- \(SSH.quote(path))") { status, output in
                    if status == 0 {
                        pane.navigate(to: pane.path, select: [first])
                        pane.focus()
                    } else {
                        self.warn(L("Priečinok sa nepodarilo vytvoriť"), output)
                    }
                }
                return
            }
            // Lomky v názve vytvoria vnorené priečinky (napr. „2026/december“).
            let target = URL(fileURLWithPath: pane.path).appendingPathComponent(name)
            do {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                let first = name.split(separator: "/").first.map(String.init) ?? name
                pane.reload()
                pane.navigate(to: pane.path, select: [first])
                self.passive.reload()
                pane.focus()
            } catch {
                DispatchQueue.main.async { self.warn(L("Priečinok sa nepodarilo vytvoriť"), error.localizedDescription) }
            }
        }
    }

    @objc private func renameSelection() {
        let pane = active
        let paths = pane.selectedPaths
        guard paths.count == 1 else {
            warn(paths.isEmpty ? L("Nie je nič označené") : L("Označených je viac položiek"),
                 L("Na premenovanie označte v aktívnom paneli práve jednu položku."))
            return
        }
        let source = URL(fileURLWithPath: paths[0])
        let remoteItem = RemoteLocation(paths[0])
        let oldName = remoteItem?.lastComponent ?? source.lastPathComponent

        let alert = NSAlert()
        alert.messageText = L("Premenovať „\(oldName)“")
        alert.informativeText = L("V priečinku: \(pane.path)")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        field.stringValue = oldName
        alert.accessoryView = field
        alert.addButton(withTitle: L("Premenovať"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, name != oldName else { return }
            guard !name.contains("/"), name != ".", name != ".." else {
                DispatchQueue.main.async { self.warn(L("Neplatný názov"), L("Názov nesmie obsahovať lomku.")) }
                return
            }
            if let remoteItem, let folder = RemoteLocation(pane.path) {
                let newPath = RemoteLocation(folder.child(name))?.path ?? name
                let command = "[ -e \(SSH.quote(newPath)) ] && exit 17; mv -- \(SSH.quote(remoteItem.path)) \(SSH.quote(newPath))"
                SSH.run(host: folder.host, command: command) { status, output in
                    if status == 0 {
                        pane.navigate(to: pane.path, select: [name])
                        pane.focus()
                    } else if status == 17 {
                        self.warn(L("Názov je už použitý"), L("V tomto priečinku už existuje položka „\(name)“."))
                    } else {
                        self.warn(L("Premenovanie zlyhalo"), output)
                    }
                }
                return
            }
            let target = source.deletingLastPathComponent().appendingPathComponent(name)
            // Zmena iba veľkosti písmen je na bežnom (case-insensitive) disku ten istý súbor – tú povolíme.
            let caseOnly = name.lowercased() == oldName.lowercased()
            if FileManager.default.fileExists(atPath: target.path) && !caseOnly {
                DispatchQueue.main.async { self.warn(L("Názov je už použitý"), L("V tomto priečinku už existuje položka „\(name)“.")) }
                return
            }
            do {
                try FileManager.default.moveItem(at: source, to: target)
                pane.navigate(to: pane.path, select: [name])
                self.passive.reload()
                pane.focus()
            } catch {
                DispatchQueue.main.async { self.warn(L("Premenovanie zlyhalo"), error.localizedDescription) }
            }
        }
        // Predvyberieme názov bez prípony, aby sa dal hneď prepísať.
        DispatchQueue.main.async {
            let stem = (oldName as NSString).deletingPathExtension
            if !stem.isEmpty, stem != oldName, let editor = field.currentEditor() {
                editor.selectedRange = NSRange(location: 0, length: (stem as NSString).length)
            }
        }
    }

    @objc private func deleteSelection() {
        let pane = active
        let paths = pane.selectedPaths
        guard !paths.isEmpty else {
            warn(L("Nie je nič označené"), L("Označte v aktívnom paneli položky, ktoré chcete zmazať."))
            return
        }
        let names = paths.map { RemoteLocation($0)?.lastComponent ?? ($0 as NSString).lastPathComponent }
        let folders = pane.selectedEntries.filter { $0.isDirectory }.count
        if pane.isRemote {
            deleteRemote(pane: pane, paths: paths, names: names, folders: folders)
            return
        }
        var list = names.prefix(8).map { "• \($0)" }.joined(separator: "\n")
        if names.count > 8 { list += L("\n… a ďalších \(names.count - 8)") }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = paths.count == 1 ? L("Zmazať „\(names[0])“?") : L("Zmazať \(paths.count) položiek?")
        alert.informativeText = L("Z priečinka \(pane.path):\n\n\(list)")
            + (folders > 0 ? L("\n\nPriečinky sa zmažú aj s celým obsahom.") : "")
            + L("\n\nZ Koša sa dajú položky obnoviť, zmazanie natrvalo sa vrátiť nedá.")
        alert.addButton(withTitle: L("Presunúť do Koša"))
        alert.addButton(withTitle: L("Zmazať natrvalo"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.buttons[1].hasDestructiveAction = true
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self else { return }
            let permanent: Bool
            switch response {
            case .alertFirstButtonReturn: permanent = false
            case .alertSecondButtonReturn: permanent = true
            default: return
            }
            self.statusLabel.stringValue = L("Mažem \(paths.count == 1 ? names[0] : L("\(paths.count) položiek"))…")
            DispatchQueue.global(qos: .userInitiated).async {
                var errors: [String] = []
                for path in paths {
                    let url = URL(fileURLWithPath: path)
                    do {
                        if permanent {
                            try FileManager.default.removeItem(at: url)
                        } else {
                            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                        }
                    } catch {
                        errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
                    }
                }
                DispatchQueue.main.async {
                    self.left.reload()
                    self.right.reload()
                    let done = paths.count - errors.count
                    self.statusLabel.stringValue = permanent ? L("Zmazané natrvalo: \(done)") : L("Presunuté do Koša: \(done)")
                    if !errors.isEmpty {
                        self.warn(L("Niektoré položky sa nepodarilo zmazať"),
                                  errors.prefix(8).joined(separator: "\n")
                                    + (permanent ? "" : L("\n\nNa niektorých diskoch Kôš nie je – skúste Zmazať natrvalo.")))
                    }
                    pane.focus()
                }
            }
        }
    }

    /// Na serveri Kôš nie je – ponúkame len zmazanie natrvalo.
    private func deleteRemote(pane: FilePane, paths: [String], names: [String], folders: Int) {
        guard let folder = RemoteLocation(pane.path) else { return }
        let remotePaths = paths.compactMap { RemoteLocation($0)?.path }.filter { !$0.isEmpty && $0 != "/" }
        guard remotePaths.count == paths.count else { return }

        var list = names.prefix(8).map { "• \($0)" }.joined(separator: "\n")
        if names.count > 8 { list += L("\n… a ďalších \(names.count - 8)") }
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = paths.count == 1 ? L("Zmazať „\(names[0])“?") : L("Zmazať \(paths.count) položiek?")
        alert.informativeText = L("Zo servera \(pane.path):\n\n\(list)")
            + (folders > 0 ? L("\n\nPriečinky sa zmažú aj s celým obsahom.") : "")
            + L("\n\nNa serveri Kôš nie je – zmazanie sa nedá vrátiť.")
        alert.addButton(withTitle: L("Zmazať natrvalo"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.buttons[0].hasDestructiveAction = true
        alert.buttons[0].keyEquivalent = ""
        alert.buttons[1].keyEquivalent = "\r"
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            self.statusLabel.stringValue = L("Mažem \(paths.count == 1 ? names[0] : L("\(paths.count) položiek"))…")
            let command = "rm -rf -- " + remotePaths.map { SSH.quote($0) }.joined(separator: " ")
            SSH.run(host: folder.host, command: command) { status, output in
                pane.reload()
                if status == 0 {
                    self.statusLabel.stringValue = L("Zmazané natrvalo: \(paths.count)")
                } else {
                    self.warn(L("Niektoré položky sa nepodarilo zmazať"), output)
                }
                pane.focus()
            }
        }
    }

    // MARK: - Pripojenie k serveru

    private func connectDialog() {
        let pane = active
        let alert = NSAlert()
        alert.messageText = L("Pripojiť sa k serveru")
        alert.informativeText = L("SSH / SFTP: prehliadanie a prenos cez rsync. Použite tie isté údaje ako pre SFTP; server musí mať nainštalovaný rsync. SMB, AFP a NFS pripojí Finder ako disk a nájdete ho potom v ponuke Disky.")

        let kind = NSPopUpButton()
        kind.addItems(withTitles: ["SSH / SFTP", L("SMB (Windows, NAS)"), "AFP", "NFS"])
        let server = NSTextField()
        server.placeholderString = "server.example.com"
        let user = NSTextField()
        user.placeholderString = NSUserName()
        let port = NSTextField()
        port.placeholderString = "22"
        let folder = NSTextField()
        folder.placeholderString = L("/var/www  (prázdne = domovský priečinok)")
        let favorite = NSButton(checkboxWithTitle: L("Pridať do obľúbených (len SSH)"), target: nil, action: nil)
        favorite.state = .on
        let name = NSTextField()
        name.placeholderString = L("Názov v obľúbených (nepovinné)")
        let key = NSTextField()
        key.placeholderString = L("nepovinné – napr. ~/.ssh/id_ed25519")
        keyField = key
        let chooseKey = NSButton(title: L("Vybrať…"), target: self, action: #selector(chooseKeyFile))
        chooseKey.bezelStyle = .rounded
        let keyRow = NSStackView(views: [key, chooseKey])
        keyRow.orientation = .horizontal
        keyRow.spacing = 6

        if let current = RemoteLocation(pane.path) {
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
            [label("Server:"), server],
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
        alert.accessoryView = grid
        alert.addButton(withTitle: L("Pripojiť"))
        alert.addButton(withTitle: L("Zrušiť"))
        if FileZillaImport.isAvailable {
            alert.addButton(withTitle: L("Importovať z FileZilly…"))
        }
        alert.window.initialFirstResponder = server

        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self else { return }
            self.keyField = nil
            if response == .alertThirdButtonReturn {
                DispatchQueue.main.async { self.importFromFileZilla() }
                return
            }
            guard response == .alertFirstButtonReturn else { return }
            var host = server.stringValue.trimmingCharacters(in: .whitespaces)
            var login = user.stringValue.trimmingCharacters(in: .whitespaces)
            // Server sa dá napísať aj ako user@server.
            if login.isEmpty, let at = host.firstIndex(of: "@") {
                login = String(host[..<at])
                host = String(host[host.index(after: at)...])
            }
            guard !host.isEmpty else { return }
            guard SSH.isValidHost(login.isEmpty ? host : "\(login)@\(host)"), !login.contains("@") else {
                DispatchQueue.main.async {
                    self.warn(L("Neplatný server alebo používateľ"),
                              L("Zadajte názov alebo adresu servera, napr. server.example.com, a meno používateľa bez medzier."))
                }
                return
            }
            let portNumber = Int(port.stringValue.trimmingCharacters(in: .whitespaces))
            let path = folder.stringValue.trimmingCharacters(in: .whitespaces)

            if kind.indexOfSelectedItem == 0 {
                let target = login.isEmpty ? host : "\(login)@\(host)"
                SSH.setPort(portNumber, for: target)
                let keyPath = key.stringValue.trimmingCharacters(in: .whitespaces)
                if !keyPath.isEmpty && SSH.isPuTTYKey(keyPath) {
                    self.warn(L("Kľúč je vo formáte PuTTY (.ppk)"),
                              L("ssh v macOS tento formát nevie čítať. Preveďte ho na formát OpenSSH:\n\nbrew install putty\nputtygen kluc.ppk -O private-openssh -o ~/.ssh/kluc\n\na potom vyberte prevedený súbor."))
                    return
                }
                SSH.setKeyFile(keyPath.isEmpty ? nil : keyPath, for: target)
                let raw = "\(target):\(path)"
                let location = RemoteLocation(raw)?.full ?? raw
                if favorite.state == .on, !Preferences.favorites.contains(location) {
                    Preferences.favorites.append(location)
                }
                let label = name.stringValue.trimmingCharacters(in: .whitespaces)
                var names = Preferences.favoriteNames
                names[location] = label.isEmpty ? nil : label
                Preferences.favoriteNames = names
                pane.navigate(to: location)
                pane.focus()
            } else {
                var components = URLComponents()
                components.scheme = ["ssh", "smb", "afp", "nfs"][kind.indexOfSelectedItem]
                components.host = host
                if !login.isEmpty { components.user = login }
                components.port = portNumber
                components.path = path.isEmpty ? "" : (path.hasPrefix("/") ? path : "/" + path)
                if let url = components.url {
                    NSWorkspace.shared.open(url)
                    self.statusLabel.stringValue = L("Finder pripája disk – po pripojení ho nájdete v ponuke Disky.")
                }
            }
        }
    }

    // MARK: - Úprava v editore

    @objc private func editSelection() {
        let pane = active
        let files = pane.selectedEntries.filter { !$0.isDirectory }
        guard !files.isEmpty else {
            warn(L("Nie je nič označené"), L("Označte v aktívnom paneli súbor, ktorý chcete upraviť."))
            return
        }
        guard files.count <= 10 else {
            warn(L("Priveľa súborov naraz"), L("Naraz sa dá otvoriť najviac 10 súborov."))
            return
        }
        if pane.isRemote {
            let editor = RemoteEditor.shared
            editor.onStatus = { [weak self] text in self?.statusLabel.stringValue = text }
            editor.onFailure = { [weak self] title, text in self?.warn(title, text) }
            files.forEach { editor.edit($0.path) }
        } else {
            Editors.open(files.map { $0.url })
        }
    }

    @objc private func chooseKeyFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        panel.message = L("Vyberte súbor so súkromným kľúčom (nie .pub)")
        panel.prompt = L("Vybrať")
        if panel.runModal() == .OK, let url = panel.url {
            keyField?.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }

    // MARK: - Import z FileZilly

    private func importFromFileZilla() {
        let ask = NSAlert()
        ask.messageText = L("Preniesť miesta z FileZilly?")
        ask.informativeText = L("Miesta typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom. Miesta typu FTP rsync nepodporuje, tie sa preskočia. Vo FileZille sa nič nezmení.")
        let passwords = NSButton(checkboxWithTitle: L("Preniesť aj uložené heslá do Kľúčenky macOS"), target: nil, action: nil)
        passwords.state = .on
        ask.accessoryView = passwords
        ask.addButton(withTitle: L("Preniesť"))
        ask.addButton(withTitle: L("Zrušiť"))
        ask.beginKeyedSheet(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let outcome = FileZillaImport.run(includePasswords: passwords.state == .on)
            var lines: [String] = []
            if !outcome.imported.isEmpty {
                lines.append(L("Pridané do obľúbených (\(outcome.imported.count)): ") + outcome.imported.joined(separator: ", "))
            }
            if !outcome.updated.isEmpty {
                lines.append(L("Už v obľúbených, nastavenia aktualizované (\(outcome.updated.count)): ") + outcome.updated.joined(separator: ", "))
            }
            if outcome.passwords > 0 {
                lines.append(L("Heslá uložené do Kľúčenky: \(outcome.passwords)"))
            }
            if !outcome.skipped.isEmpty {
                lines.append(L("Preskočené (\(outcome.skipped.count)): ") + outcome.skipped.map { "\($0.0) – \($0.1)" }.joined(separator: "; "))
            }
            lines += outcome.warnings
            DispatchQueue.main.async {
                self.warn(L("Prenos z FileZilly dokončený"),
                          lines.isEmpty ? L("Vo FileZille sa nenašli žiadne miesta.") : lines.joined(separator: "\n\n"))
            }
        }
    }

    private func warn(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.beginKeyedSheet(for: window)
    }
}
