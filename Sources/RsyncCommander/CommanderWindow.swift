// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit
import SwiftUI

/// Príkazy z hlavného menu, ktoré sa týkajú okna s panelmi.
enum WindowCommand: Int {
    case filter, folderSizes, compare, saveJob, manageJobs
    case back, forward, newTab, nextTab, previousTab
    case multiRename, search, terminal, toggleHidden
    case pauseJob, cancelJob, scheduleJob
    case connect, preview, checksums, askAI, aiAgent, diffFiles, duplicates, tftp, serialConsole, attributes, spaceUsage
    case tidy, forgetPair, wipeDevice, aiPlan, openList, renameDevice, info, sendToTV, translate, translateHelp, cloud
}

extension NSTextField {
    /// Jednoriadkové pole do dialógu: dlhý text sa nezalamuje, ale posúva (ako pri premenovaní vo Finderi).
    static func singleLine(_ text: String, width: CGFloat) -> NSTextField {
        let field = NSTextField(string: text)
        field.frame = NSRect(x: 0, y: 0, width: width, height: 24)
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        return field
    }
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
    /// Viac prenosov, ktoré patria k sebe (synchronizácia po porovnaní).
    var onStartTogether: (([JobOptions]) -> Void)?

    private var buttons: [JobMode: NSButton] = [:]
    private let hiddenToggle = NSButton(checkboxWithTitle: L("Skryté súbory"), target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private var highlighted: JobMode?
    /// Tlačidlá s textom v lište pod panelmi – klasická téma ich kreslí ako lištu kláves z DOS-u.
    private var barButtons: [NSButton] = []
    private let logPane = LogPane()
    private let logToggle = NSButton()
    private var logJobID: UUID?
    /// Pri viacerých bežiacich prenosoch výber, ktorého výpis a priebeh sa ukazuje.
    private let jobPicker = NSPopUpButton()
    private let transfersButton = NSButton()
    private var pickerJobIDs: [UUID] = []
    private var collapsedBottom: NSLayoutConstraint!
    private var logHeight: NSLayoutConstraint!
    private weak var panesView: NSView?
    private static let minimumPanesHeight: CGFloat = 220
    private var expandedConstraints: [NSLayoutConstraint] = []

    private var keyField: NSTextField?
    /// Polia okna „Pripojiť sa k serveru“, ktoré vyplní hľadanie v sieti.
    private var discoveryFields: (kind: NSPopUpButton, server: NSTextField, port: NSTextField, button: NSButton)?
    private var discovery: Discovery?
    /// Číslo kontroly dostupnosti servera v okne „Pripojiť sa k serveru“; zavretie okna ho zvýši, takže neskorý výsledok sa zahodí.
    private var pingGeneration = 0
    private var pingCancel: ServerPing.Cancel?
    private var pingRecheck: (() -> Void)?
    private var pingObservers: [NSObjectProtocol] = []
    private var compare: CompareController?
    /// Počet rozbaľovaní z archívu, ktoré práve bežia (stráž vymazania a premenovania zariadenia).
    private var extracting = 0
    private var jobsEditor: SavedJobsEditor?
    private var scheduleEditor: ScheduleEditor?
    private var renamer: MultiRenameController?
    private var searcher: SearchController?
    private var checksummer: ChecksumController?
    private var aiAsker: AskAIController?
    private var differ: FileDiffController?
    private var duplicateFinder: DuplicatesController?
    private var tidier: TidyController?
    private var planner: AIPlanController?
    private var spaceWindow: SpaceUsageController?
    private var tftpWindow: TFTPController?
    private var serialWindow: SerialConsoleController?
    private var attributesWindow: AttributesController?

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

        // Čiara medzi panelmi a spodnou časťou sa dá chytiť a ťahať: mení výšku výpisu rsyncu.
        let separator = DividerView()
        separator.toolTip = L("Ťahaním zväčšíte alebo zmenšíte výpis pod panelmi")
        separator.onDrag = { [weak self] delta in self?.resizeLog(by: delta) }

        let content = NSView()
        logToggle.bezelStyle = .disclosure
        logToggle.setButtonType(.onOff)
        logToggle.title = ""
        logToggle.target = self
        logToggle.action = #selector(toggleLog)
        logToggle.toolTip = L("Zobraziť alebo skryť výpis rsyncu")
        logToggle.state = UserDefaults.standard.bool(forKey: "logPaneOpen") ? .on : .off

        transfersButton.title = L("Prenosy…")
        transfersButton.target = self
        transfersButton.action = #selector(showTransfers)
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

        jobPicker.controlSize = .small
        jobPicker.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        jobPicker.target = self
        jobPicker.action = #selector(jobPicked)
        jobPicker.toolTip = L("Beží viac prenosov naraz: ktorý ukázať vo výpise a v riadku s priebehom")
        jobPicker.isHidden = true
        jobPicker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // Budík: ukáže sa, len keď je niečo naplánované; klik ukáže naplánované prenosy.
        scheduleButton.bezelStyle = .rounded
        scheduleButton.controlSize = .small
        scheduleButton.image = NSImage(systemSymbolName: "alarm", accessibilityDescription: L("Naplánované prenosy"))
        scheduleButton.imagePosition = .imageLeading
        scheduleButton.target = self
        scheduleButton.action = #selector(scheduleMenu(_:))
        updateScheduleButton()
        NotificationCenter.default.addObserver(forName: TransferScheduler.didChange, object: nil, queue: .main) { [weak self] _ in
            self?.updateScheduleButton()
        }
        let bottomRow = NSStackView(views: [logToggle, jobPicker, statusLabel, pauseButton, cancelButton, scheduleButton, transfersButton])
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
            panes.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumPanesHeight),

            bar.topAnchor.constraint(equalTo: panes.bottomAnchor, constant: 10),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),

            separator.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 5),
            separator.heightAnchor.constraint(equalToConstant: DividerView.thickness),
            separator.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            separator.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),

            options.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 5),
            options.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            options.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),

            bottomRow.topAnchor.constraint(equalTo: options.bottomAnchor, constant: 10),
            bottomRow.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            bottomRow.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),

            logPane.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            logPane.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
        ])
        collapsedBottom = bottomRow.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10)
        let savedHeight = CGFloat(UserDefaults.standard.double(forKey: "logPaneHeight"))
        logHeight = logPane.heightAnchor.constraint(equalToConstant: max(LogPane.preferredHeight, min(savedHeight, 600)))
        // Pri malom okne ustúpi výpis, nie panely.
        logHeight.priority = .init(900)
        panesView = panes
        expandedConstraints = [
            logPane.topAnchor.constraint(equalTo: bottomRow.bottomAnchor, constant: 6),
            logHeight,
            logPane.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
        ]
        window.contentView = content
        applyLogVisibility()

        for pane in [left, right] {
            pane.taskPaths = { [weak self] in self?.activeTaskPaths() ?? [] }
            pane.onFocus = { [weak self, weak pane] in
                guard let self, let pane else { return }
                self.setActive(left: pane === self.left)
            }
            pane.onSelectionChange = { [weak self] in self?.syncDraft() }
            pane.onPathChange = { [weak self, weak pane] in
                self?.savePaths()
                self?.syncDraft()
                if let pane { self?.paneMoved(pane) }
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
                case .checksums: self.perform(.checksums)
                case .diffFiles: self.perform(.diffFiles)
                case .attributes: self.perform(.attributes)
                case .askAI: self.perform(.askAI)
                case .aiAgent: self.perform(.aiAgent)
                case .spaceUsage: self.perform(.spaceUsage)
                case .connect: self.connectDialog()
                case .edit: self.editSelection()
                case .refreshBoth: self.refreshPanes()
                }
            }
        }

        let defaults = UserDefaults.standard
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        // Uložené cesty sa prečítajú vopred: prvé presunutie ľavého panela by prepísalo uloženú cestu pravého.
        let lastPaths = ["left": defaults.string(forKey: "leftPath"), "right": defaults.string(forKey: "rightPath")]
        let lastTabs = ["left": defaults.stringArray(forKey: "leftTabs"), "right": defaults.stringArray(forKey: "rightTabs")]
        for (pane, key) in [(left, "left"), (right, "right")] {
            pane.side = key
            // Karty so servermi pri štarte neobnovujeme, rovnako ako uložený server v paneli.
            // Cesty na sieťových diskoch sa pri štarte nekontrolujú na hlavnom vlákne (nedostupný server by zavesil štart):
            // panel sa otvorí inde a do sieťového priečinka sa presunie, až keď sa na pozadí ukáže dosiahnuteľný.
            let kind = PaneHome.systemAvailability()
            let savedAll = (lastTabs[key].flatMap { $0 } ?? []).filter { kind($0) != .absent }
            let saved = savedAll.contains { kind($0) == .present } ? savedAll : []
            let lastRaw = lastPaths[key].flatMap { $0 }.flatMap { $0.isEmpty ? nil : $0 }
            let last = lastRaw.flatMap { kind($0) == .present ? $0 : nil }
            let lastNetwork = lastRaw.flatMap { kind($0) == .network ? $0 : nil }
            let current = last ?? home
            // Východzí priečinok z nastavení; ak chýba (USB kľúč nie je zasunutý), platí naposledy otvorený.
            let start = PaneHome.existingStart(key, availability: kind)
            let startNetwork = PaneHome.networkStart(key, availability: kind)
            if saved.count > 1 {
                let index = saved.firstIndex(of: current) ?? saved.firstIndex { kind($0) == .present } ?? 0
                pane.restoreTabs(saved, index: index)
                if let start { pane.navigate(to: start) }
            } else {
                pane.navigate(to: PaneHome.launchPath(start: start, last: last, home: home))
            }
            if start == nil, let deferred = startNetwork ?? (last == nil ? lastNetwork : nil) {
                pane.navigateWhenReachable(deferred)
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
        return PaneHome.systemAvailability()(path) == .present ? path : nil
    }

    // MARK: - Zobrazenie

    /// Ukáže okno. Ak prišli položky z Findera, otvorí ich priečinok v ľavom paneli a označí ich;
    /// `folder` sa otvorí v aktívnom paneli (appka ako predvolená na otváranie priečinkov).
    func show(sources: [String], mode: JobMode?, folder: String? = nil) {
        if let folder {
            active.navigate(to: folder)
        } else if let first = sources.first {
            let parent = (first as NSString).deletingLastPathComponent
            let names = Set(sources.filter { ($0 as NSString).deletingLastPathComponent == parent }
                .map { ($0 as NSString).lastPathComponent })
            if names.contains(where: { $0.hasPrefix(".") }), hiddenToggle.state != .on {
                // Skrytá položka má byť vidno: prepne sa prepínač aj oba panely (nastavenie sa neukladá).
                hiddenToggle.state = .on
                left.showHidden = true
                right.showHidden = true
            }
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
        // Cloudová adresa sa do náčrtu rsync príkazu nedostane (cloud nejde cez rsync).
        let selection = active.selectedPaths.filter { !CloudAddress.isCloud($0) }
        let destination = CloudAddress.isCloud(passive.path) ? "" : passive.path
        if draft.options.sources != selection { draft.options.sources = selection }
        if draft.options.destination != destination { draft.options.destination = destination }
        if draft.options.contentsOnly { draft.options.contentsOnly = false }
    }

    private func savePaths() {
        // Cloudové úložisko sa neukladá: po štarte sa nepripája samo (panel by sa otvoril v predošlom miestnom priečinku).
        func stored(_ path: String) -> String? { CloudAddress.isCloud(path) ? nil : path }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let defaults = UserDefaults.standard
        if let value = stored(left.path) { defaults.set(value, forKey: "leftPath") }
        if let value = stored(right.path) { defaults.set(value, forKey: "rightPath") }
        defaults.set(left.tabState.paths.map { stored($0) ?? home }, forKey: "leftTabs")
        defaults.set(right.tabState.paths.map { stored($0) ?? home }, forKey: "rightTabs")
    }

    /// Úloha, ktorej sa týkajú tlačidlá v stavovom riadku: bežiaca alebo pozastavená, inak čakajúca vo fronte.
    private var controllableJob: RsyncJob? {
        let all = jobs?() ?? []
        return all.first { $0.state == .running || $0.state == .paused } ?? all.first { $0.state == .queued }
    }

    var hasControllableJob: Bool { controllableJob != nil }

    /// Všetky prenosy, ktoré sa dajú zrušiť (bežiace, pozastavené, čakajúce), v poradí, v akom boli spustené.
    private var cancellableJobs: [RsyncJob] {
        (jobs?() ?? []).filter { $0.state.isActive }.reversed()
    }

    private func updateJobButtons() {
        let job = controllableJob
        pauseButton.isHidden = job == nil || job?.state == .queued
        cancelButton.isHidden = job == nil
        // Pri viacerých prenosoch tlačidlo otvára zoznam – šípka napovie, že sa vyberá.
        cancelButton.title = cancellableJobs.count > 1 ? L("Zrušiť prenos") + " ▾" : L("Zrušiť prenos")
        pauseButton.title = job?.state == .paused ? L("Pokračovať") : L("Pozastaviť")
    }

    @objc private func pauseTapped() {
        controllableJob?.togglePause()
        updateJobButtons()
    }

    @objc private func cancelTapped() {
        let all = cancellableJobs
        // Viac prenosov naraz (každé F5/F6 je samostatný prenos): vyberie sa, ktorý zrušiť, ostatné bežia ďalej.
        if all.count > 1 {
            let menu = NSMenu()
            menu.autoenablesItems = false
            for (i, job) in all.enumerated() {
                let item = NSMenuItem(title: "\(i + 1). \(job.options.shortTitle)   —   \(job.statusText)",
                                      action: #selector(cancelChosen(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = job
                menu.addItem(item)
            }
            menu.addItem(.separator())
            let every = NSMenuItem(title: L("Zrušiť všetky (\(all.count))…"), action: #selector(cancelEverything), keyEquivalent: "")
            every.target = self
            menu.addItem(every)
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: cancelButton.bounds.height + 4), in: cancelButton)
            return
        }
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

    /// Prenos vybraný zo zoznamu sa zruší hneď – výber v ponuke je už sám potvrdením.
    @objc private func cancelChosen(_ sender: NSMenuItem) {
        guard let job = sender.representedObject as? RsyncJob, job.state.isActive else { return }
        job.cancel()
        updateJobButtons()
    }

    @objc private func cancelEverything() {
        let all = cancellableJobs
        guard !all.isEmpty else { return }
        let alert = NSAlert()
        alert.messageText = L("Zrušiť všetky prenosy (\(all.count))?")
        alert.informativeText = L("Už prenesené súbory ostanú na mieste. Keď ten istý prenos spustíte znova, rsync preskočí hotové súbory a naviaže tam, kde skončil.")
        alert.addButton(withTitle: L("Zrušiť všetky"))
        alert.addButton(withTitle: L("Nechať bežať"))
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            all.filter { $0.state.isActive }.forEach { $0.cancel() }
            self?.updateJobButtons()
        }
    }

    func showStatus(_ text: String) {
        statusLabel.stringValue = text
    }

    // MARK: - Odchod panela zo sieťového disku

    /// Posledná cesta každého panela – na zistenie, z ktorého disku panel odišiel.
    private var lastPanePaths: [ObjectIdentifier: String] = [:]
    private var askingEject = false

    /// Panel odišiel zo sieťového disku, ktorý už nič nepoužíva: ponúknuť vysunutie (ak je to zapnuté v Nastaveniach).
    private func paneMoved(_ pane: FilePane) {
        let key = ObjectIdentifier(pane)
        let before = lastPanePaths[key]
        lastPanePaths[key] = pane.path
        guard Preferences.offerEjectOnLeave, let before, !askingEject,
              let root = NetworkVolumes.networkRoot(of: before, followLinks: false),
              NetworkVolumes.networkRoot(of: pane.path, followLinks: false) != root else { return }
        // Až po doručení oznámení o vysúvaní (panely sa vtedy presúvajú domov samy).
        DispatchQueue.main.async { [weak self] in self?.offerEject(root) }
    }

    /// Dá sa disk ešte ponúknuť na vysunutie (je pripojený a nič ho nepoužíva)? Overuje sa aj po zatvorení otázky.
    private func ejectable(_ root: String) -> Bool {
        guard !NetworkMountTracker.shared.ejecting.contains(root),
              NetworkVolumes.mounts().contains(where: { $0.point == root && $0.network }) else { return false }
        // Aj úlohy mimo prenosov (MKV, rýchle akcie, prepisovanie) držia disk.
        return !NetworkVolumes.isUsed(root, by: left.tabPaths + right.tabPaths + activeTaskPaths())
    }

    /// Cesty bežiacich prenosov a prepisovania (bez panelov, tie sa pri vysúvaní vrátia domov).
    private func activeTaskPaths() -> [String] {
        (jobs?() ?? []).filter { $0.state.isActive }
            .flatMap { ($0.options.networkRoots ?? []) + NetworkVolumes.localPaths($0.options) } + ShredTasks.activePaths
    }

    private func offerEject(_ root: String) {
        guard window.attachedSheet == nil, !askingEject, ejectable(root) else { return }
        let name = FileManager.default.displayName(atPath: root)
        askingEject = true
        let alert = NSAlert()
        alert.messageText = L("Vysunúť sieťový disk „\(name)“?")
        alert.informativeText = L("Panel z neho odišiel a nepoužíva ho iný panel ani prenos.")
        alert.addButton(withTitle: L("Vysunúť"))
        alert.addButton(withTitle: L("Nechať pripojený"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = L("Nepýtať sa")
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self else { return }
            self.askingEject = false
            if alert.suppressionButton?.state == .on { Preferences.offerEjectOnLeave = false }
            guard response == .alertFirstButtonReturn else { return }
            // Kým otázka visela, mohol disk niekto použiť (panel, prenos) alebo zmiznúť.
            guard self.ejectable(root) else { return }
            self.active.eject(volumePath: root, name: name)
        }
    }

    /// Kedy sa naposledy prepísal riadok s priebehom (pri bežiacom prenose najviac raz za sekundu).
    private var lastStatusUpdate = Date.distantPast
    private var lastStatusKey = ""

    func jobChanged(_ job: RsyncJob) {
        updateJobButtons()
        // Pri viacerých prenosoch naraz riadok ukazuje stále ten istý (sledovaný vo výpise, inak najstarší
        // bežiaci) – keby ukazoval ten, ktorý sa ozval naposledy, čas a rýchlosť by preblikávali medzi prenosmi.
        let all = jobs?() ?? []
        let running = all.filter { $0.state == .running || $0.state == .paused }
        let shown = running.first { $0.id == logJobID } ?? running.last ?? job
        updateJobPicker(running)
        let progressOnly = job.state == .running
        if progressOnly && job.id != shown.id { return }
        // Zmena fázy (prenos → overenie) sa ukáže hneď – overenie ďalší priebeh nehlási, takže zahodená
        // zmena by nechala v riadku „Prenos · 99 %“ až do konca.
        let key = "\(shown.id) \(shown.phase) \(shown.state)"
        if progressOnly && key == lastStatusKey && Date().timeIntervalSince(lastStatusUpdate) < 1 { return }
        lastStatusUpdate = Date()
        lastStatusKey = key
        var text = "\(shown.options.shortTitle)   —   \(shown.statusText)"
        if running.count > 1 { text += "   ·   " + L("Beží prenosov: \(running.count)") }
        let base: NSColor = shown.isVerifying ? .systemBlue : .secondaryLabelColor
        let line = NSMutableAttributedString(string: text, attributes: [.foregroundColor: base, .font: statusLabel.font as Any])
        // Čakajúce vo fronte jemne jantárovo, aby bolo vidno, že niečo čaká.
        let queued = all.filter { $0.state == .queued }.count
        if queued > 0 {
            line.append(NSAttributedString(string: "   ·   ", attributes: [.foregroundColor: base, .font: statusLabel.font as Any]))
            line.append(NSAttributedString(string: "⏳ " + L("Čaká vo fronte: \(queued)"),
                                           attributes: [.foregroundColor: NSColor.systemOrange, .font: statusLabel.font as Any]))
        }
        statusLabel.attributedStringValue = line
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

    /// Ťahanie deliacej čiary: nahor výpis zväčší (a panely zmenší), nadol naopak. Keď je výpis
    /// skrytý, ťahanie nahor ho otvorí; stiahnutie pod najmenšiu výšku ho zasa skryje.
    private func resizeLog(by delta: CGFloat) {
        let open = logToggle.state == .on
        if !open {
            guard delta > 4 else { return }
            logHeight.constant = LogPane.preferredHeight
            logToggle.state = .on
            toggleLog()
            return
        }
        let room = max(0, (panesView?.frame.height ?? 0) - Self.minimumPanesHeight)
        let wanted = logHeight.constant + delta
        if wanted < LogPane.preferredHeight - 30 {
            logToggle.state = .off
            toggleLog()
            return
        }
        logHeight.constant = max(LogPane.preferredHeight, min(wanted, logHeight.constant + room))
        UserDefaults.standard.set(Double(logHeight.constant), forKey: "logPaneHeight")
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

    /// Tlačidlo Prenosy… je farebné, kým niečo beží (prenos, mazanie, vymazanie zariadenia) alebo kým macOS po zrušenom
    /// prepisovaní ešte zapisuje na zamknuté zariadenie – aby bolo vidno, že sa niečo deje, aj keď je okno Prenosy zavreté.
    func showTransfersBusy(_ busy: Bool, waitingForDevice: Bool) {
        // Farebný text s bodkou (farba orámovania sa v neaktívnom okne nekreslí): modrá = beží, oranžová = čaká sa na macOS.
        if busy {
            transfersButton.attributedTitle = NSAttributedString(string: "● " + L("Prenosy…"), attributes: [
                .foregroundColor: waitingForDevice ? NSColor.systemOrange : NSColor.controlAccentColor,
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)])
        } else {
            transfersButton.attributedTitle = NSAttributedString(string: L("Prenosy…"), attributes: [
                .foregroundColor: NSColor.controlTextColor, .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)])
        }
        transfersButton.toolTip = waitingForDevice ? ShredTask.settlingText : L("Okno so zoznamom prenosov")
    }

    /// Výpis začne sledovať túto úlohu; ak už beží, doplní sa doterajší výstup z logu.
    /// Výber prenosu sa ukáže len pri viacerých bežiacich; zoznam sa prestavia len pri zmene bežiacich prenosov.
    private func updateJobPicker(_ running: [RsyncJob]) {
        let ordered = Array(running.reversed())   // v poradí spustenia
        let ids = ordered.map(\.id)
        if ids != pickerJobIDs {
            pickerJobIDs = ids
            jobPicker.removeAllItems()
            for (index, job) in ordered.enumerated() {
                jobPicker.addItem(withTitle: "\(index + 1). \(job.options.shortTitle)")
            }
        }
        jobPicker.isHidden = ids.count < 2
        if let id = logJobID, let index = ids.firstIndex(of: id) { jobPicker.selectItem(at: index) }
    }

    @objc private func jobPicked() {
        let index = jobPicker.indexOfSelectedItem
        guard pickerJobIDs.indices.contains(index),
              let job = (jobs?() ?? []).first(where: { $0.id == pickerJobIDs[index] }) else { return }
        follow(job)
        lastStatusUpdate = .distantPast
        jobChanged(job)
    }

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

    private let scheduleButton = NSButton(title: "", target: nil, action: nil)

    private func updateScheduleButton() {
        let pending = TransferScheduler.shared.pending
        scheduleButton.isHidden = pending.isEmpty
        scheduleButton.title = pending.count > 1 ? "\(pending.count)" : ""
        if let next = pending.first, let when = next.nextRun {
            scheduleButton.toolTip = L("Naplánované: „\(next.name)“ \(TransferSchedule.describe(when))")
                + (pending.count > 1 ? " · " + L("spolu \(pending.count)") : "")
        }
    }

    /// Ponuka naplánovaných prenosov: čo a kedy, Spustiť teraz, Zrušiť naplánovanie, okno Prenosy.
    @objc private func scheduleMenu(_ sender: NSButton) {
        let scheduler = TransferScheduler.shared
        let menu = NSMenu()
        for item in scheduler.pending {
            guard let when = item.nextRun else { continue }
            let entry = NSMenuItem(title: "⏰ \(item.name) – \(TransferSchedule.describe(when))", action: nil, keyEquivalent: "")
            entry.toolTip = SavedJobs.summary(item.options)
            let sub = NSMenu()
            let run = NSMenuItem(title: L("Spustiť teraz"), action: #selector(runScheduled(_:)), keyEquivalent: "")
            run.target = self
            run.representedObject = item.id
            let cancel = NSMenuItem(title: L("Zrušiť naplánovanie"), action: #selector(cancelScheduled(_:)), keyEquivalent: "")
            cancel.target = self
            cancel.representedObject = item.id
            sub.addItem(run)
            sub.addItem(cancel)
            entry.submenu = sub
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        let open = NSMenuItem(title: L("Otvoriť okno Prenosy"), action: #selector(showTransfers), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 4), in: sender)
    }

    @objc private func runScheduled(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID { TransferScheduler.shared.run(id) }
    }

    @objc private func cancelScheduled(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let item = TransferScheduler.shared.items.first(where: { $0.id == id }) else { return }
        let alert = NSAlert()
        alert.messageText = L("Zrušiť naplánovaný prenos „\(item.name)“?")
        alert.informativeText = SavedJobs.summary(item.options)
        alert.addButton(withTitle: L("Zrušiť naplánovanie"))
        alert.addButton(withTitle: L("Nechať"))
        alert.beginKeyedSheet(for: window) { response in
            if response == .alertFirstButtonReturn { TransferScheduler.shared.remove(id) }
        }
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
        case .connect: connectDialog()
        case .cloud: cloudDialog()
        case .openList: openFileList()
        case .forgetPair: forgetPairDialog()
        case .preview: active.togglePreview()
        case .info: active.toggleInfo()
        case .sendToTV: active.sendToTV()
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
        case .checksums: checksums()
        case .diffFiles: diffFiles()
        case .duplicates: findDuplicates()
        case .spaceUsage: spaceUsage()
        case .tftp: tftp()
        case .serialConsole: serialConsole()
        case .attributes: changeAttributes()
        case .askAI: askAI()
        case .translate: translateSelection()
        case .translateHelp: TranslateUI.showInstallHelp()
        case .tidy: tidyFolder()
        case .aiPlan: aiPlan()
        case .wipeDevice:
            // Ako v okne na Linuxe: kým beží prenos, nevymazáva sa; pri potvrdení sa to kontroluje znova podľa konkrétneho zariadenia.
            if deviceWorkActivity().any { DeviceWipeFlow.showBusyAlert(on: window); return }
            DeviceWipeFlow.start(window: window, showTransfers: { [weak self] in self?.onShowTransfers?() },
                                 isBusy: { [weak self] mounts in self?.deviceIsBusy(mountPoints: mounts) ?? false }) { [weak self] text in
                self?.statusLabel.stringValue = text
            }
        case .renameDevice:
            if deviceWorkActivity().any { DeviceWipeFlow.showBusyAlert(on: window); return }
            DeviceLabelFlow.start(window: window, beforeRename: { [weak self] oldMount in
                // Panely vo zväzku sa po premenovaní presunú do jeho nového prípojného bodu (inak by ostali na zmiznutej ceste).
                let inside = [self?.left, self?.right].compactMap { $0 }.filter { !$0.isRemote && !oldMount.isEmpty && ($0.path == oldMount || $0.path.hasPrefix(oldMount + "/")) }
                let suffixes = inside.map { String($0.path.dropFirst(oldMount.count)) }
                let panes = [self?.left, self?.right].compactMap { $0 }.filter { !$0.isRemote }
                return { newMount in
                    guard !newMount.isEmpty else { return }
                    // Karty v pozadí len dostanú novú uloženú cestu; aktívna karta sa presunie nižšie. Pri zlyhaní (prázdny newMount) sa nič nemení.
                    if !oldMount.isEmpty && newMount != oldMount { panes.forEach { $0.retargetInactiveTabs(from: oldMount, to: newMount) } }
                    for (pane, suffix) in zip(inside, suffixes) {
                        let target = newMount + suffix
                        pane.navigate(to: RsyncCommand.isDirectory(target) ? target : newMount)
                    }
                }
            }, isBusy: { [weak self] mounts in self?.deviceIsBusy(mountPoints: mounts) ?? false }) { [weak self] text in
                self?.statusLabel.stringValue = text
            }
        case .aiAgent: openAIAgent()
        case .terminal: openTerminalHere()
        case .saveJob: saveJobDialog()
        case .manageJobs: manageJobs()
        case .scheduleJob: scheduleDialog()
        }
    }

    /// Rozbehnutá práca, ktorá by mohla siahať na zariadenie: lokálne cesty prenosov (aj čakajúcich, pozastavených, ssh+tar
    /// a spustených plánovačom – všetky sú `RsyncJob`) a príznak „nezistiteľné“ pre prácu bez známych ciest: úloha
    /// Prepísať a zmazať (okrem vymazaní zariadení, tie stráži zámok disku), otvorené porovnanie priečinkov, rozbaľovanie z archívu.
    private func deviceWorkActivity() -> (paths: [String], unknown: Bool, any: Bool) {
        let active = (jobs?() ?? []).filter { $0.state.isActive }
        var paths: [String] = []
        for job in active { paths += job.options.sources + [job.options.destination] }
        let shredding = ShredTasks.all.contains { $0.isActive && !$0.isDeviceWipe }
        let comparing = compare?.isComparing == true
        let unknown = shredding || comparing || extracting > 0
        return (paths, unknown, !active.isEmpty || unknown)
    }

    private func deviceIsBusy(mountPoints: [String]) -> Bool {
        let work = deviceWorkActivity()
        return DeviceBusy.conflict(mountPoints: mountPoints, activePaths: work.paths, unknown: work.unknown)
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

    /// Archív je len na čítanie: všetko, čo by doň zapisovalo alebo s ním pracovalo ako s priečinkom
    /// na disku, sa odmietne s vysvetlením. Vráti true, ak sa panel týka archívu.
    private func refusesArchive(_ panes: FilePane...) -> Bool {
        // Cloud tu nič z toho nevie (nástroje nad súbormi, porovnanie, úpravy, uložené prenosy): povie sa to vetou.
        if refusesCloud(panes) { return true }
        guard panes.contains(where: { $0.isArchive }) else { return false }
        warn(L("Archív je len na čítanie"),
             L("Vnútri archívu sa dá prechádzať, otvárať súbory a kopírovať ich von (F5). Meniť obsah archívu ani v ňom spúšťať nástroje appka nevie."))
        return true
    }

    /// Položky z archívu sa najprv rozbalia do dočasného priečinka; ostatné cesty prejdú bez zmeny.
    private func withExtracted(_ sources: [String], then start: @escaping ([String]) -> Void) {
        guard sources.contains(where: { Archives.isInside($0) }) else {
            start(sources)
            return
        }
        guard sources.allSatisfy({ Archives.isInside($0) }) else {
            warn(L("Položky sú z viacerých miest"), L("Naraz sa dajú prenášať položky z jedného archívu."))
            return
        }
        statusLabel.stringValue = L("Rozbaľujem z archívu…")
        extracting += 1
        ArchiveReader.extract(sources) { [weak self] extracted, failure in
            guard let self else { return }
            self.extracting -= 1
            self.statusLabel.stringValue = ""
            guard let extracted else {
                self.warn(L("Z archívu sa nepodarilo rozbaliť"), failure ?? "")
                return
            }
            start(extracted)
        }
    }

    private func run(_ mode: JobMode) {
        let source = active
        let target = passive

        if target.isArchive, refusesArchive(target) { return }
        if target.isVirtual {
            warn(L("Do zoznamu výsledkov sa kopírovať nedá"), L("V druhom paneli otvorte priečinok, kam sa má kopírovať."))
            return
        }
        if source.isVirtual, source.selectedPaths.isEmpty {
            warn(L("Nie je nič označené"), L("Označte v zozname výsledkov súbory alebo priečinky, ktoré chcete \(mode == .move ? L("presunúť") : L("skopírovať"))."))
            return
        }
        if source.isVirtual, let clash = Self.sameNames(source.selectedPaths) {
            warn(L("Viac položiek má rovnaký názov"), L("„\(clash)“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich."))
            return
        }
        if source.isCloud || target.isCloud {
            // Cloud: len kopírovanie medzi cloudom a miestnym panelom (rclone, nie rsync).
            if mode != .copy { warn(CloudRefusal.title, mode == .move ? CloudRefusal.move : CloudRefusal.mirror); return }
            guard !source.selectedPaths.isEmpty else {
                warn(L("Nie je nič označené"), L("Označte v aktívnom paneli súbory alebo priečinky, ktoré chcete skopírovať."))
                return
            }
            cloudTransfer(sources: source.selectedPaths, destination: target.path, move: false)
            return
        }
        if source.isArchive {
            // Z archívu sa dá len kopírovať von označené položky.
            guard mode == .copy else {
                _ = refusesArchive(source)
                return
            }
            guard !source.selectedPaths.isEmpty else {
                warn(L("Nie je nič označené"), L("Označte v archíve súbory alebo priečinky, ktoré chcete skopírovať."))
                return
            }
            transfer(sources: source.selectedPaths, to: target.path, move: false)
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
            let alreadyThere = source.isVirtual
                ? selection.contains { ($0 as NSString).deletingLastPathComponent == dest }
                : !options.contentsOnly && dest == source.path
            if alreadyThere {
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

        startChecked(options) { [weak self] in
            self?.draft.options.dryRun = false
            self?.highlight(nil)
        }
    }

    /// Spustí prenos; zo servera na iný server najprv skontroluje dvojicu (nastavenie prístupu, prenos cez Mac).
    /// Kontrola miesta pred nahrávaním beží (až ~15 s) alebo čaká otázka „Pokračovať aj tak“: ďalšie štarty vtedy čakajú
    /// vo fronte v poradí a každý sa po skončení kontroly skontroluje a spustí zvlášť. Rovnaký štart sa ignoruje.
    private struct PendingStart: Equatable {
        let options: JobOptions
        let started: (() -> Void)?
        static func == (a: PendingStart, b: PendingStart) -> Bool { a.options == b.options }
    }
    private var startQueue = StartQueue<PendingStart>()

    private func startChecked(_ options: JobOptions, started: (() -> Void)? = nil) {
        switch startQueue.submit(PendingStart(options: options, started: started)) {
        case .runNow: checkNextStart()
        case .queued: statusLabel.stringValue = L("Kontrolujem voľné miesto na serveri…")
        case .duplicate: statusLabel.stringValue = L("Kontrolujem voľné miesto na serveri…")
        }
    }

    /// Skontroluje štart, ktorý je na rade (`startQueue.current`); po skončení kontroly sa posunie na ďalší.
    private func checkNextStart() {
        guard let entry = startQueue.current else { return }
        let options = entry.options, started = entry.started
        // Každá cesta kontroly (aj chyba) sa musí skončiť `finishCheck`, inak by ďalšie štarty uviazli.
        // Nahrávanie na server: ak sa položky podľa `df` nezmestia, najprv sa opýta (df je približné, preto sa neodmieta).
        RemoteFree.checkUpload(options, short: { [weak self] needed, free in
            guard let self else { return }
            let fmt = { (bytes: Int64) in ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = L("Na serveri nemusí byť dosť miesta")
            alert.informativeText = L("Prenášané položky majú \(fmt(needed)), na serveri je podľa df voľných \(fmt(free)). Údaj je približný (kvóty, prepísané súbory), prenos sa dá aj tak spustiť.")
            alert.addButton(withTitle: L("Pokračovať aj tak"))
            alert.addButton(withTitle: L("Zrušiť"))
            alert.beginKeyedSheet(for: self.window) { response in
                if response == .alertFirstButtonReturn { self.startCheckedNow(options, started: started) }
                self.finishCheck()
            }
        }, otherwise: { [weak self] in
            self?.startCheckedNow(options, started: started)
            self?.finishCheck()
        })
    }

    private func finishCheck() {
        if startQueue.finish() != nil { checkNextStart() }
    }

    private func startCheckedNow(_ options: JobOptions, started: (() -> Void)? = nil) {
        guard PairFlow.isPair(options) || PairFlow.refusal(options) != nil else {
            if onStart?(options) == true { started?() }
            return
        }
        PairFlow.run(options, window: window, status: { [weak self] text in
            self?.statusLabel.stringValue = text
        }, start: { [weak self] ready in
            if self?.onStart?(ready) == true { started?() }
        })
    }

    /// Panel → Otvoriť zoznam súborov…: cesty z textového súboru (alebo zo zoznamu kontrolných súčtov) ako virtuálny panel.
    private func openFileList() {
        let pane = active
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = false
        open.allowsMultipleSelection = false
        open.message = L("Vyberte textový súbor so zoznamom ciest (jedna na riadok) alebo zoznam kontrolných súčtov.")
        open.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = open.url else { return }
            guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= 16 * 1024 * 1024,
                  let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8) else {
                self.warn(L("Zoznam sa nedá prečítať"), L("Čaká sa textový súbor v UTF-8 (najviac 16 MB)."))
                return
            }
            let base = url.deletingLastPathComponent().path
            let found = FileList.paths(fromText: text, base: base)
            guard !found.paths.isEmpty else {
                self.warn(L("V zozname nie je žiadna existujúca položka"), L("Cesty sa berú ako absolútne alebo vzhľadom na priečinok so zoznamom. Chýba: \(found.missing)"))
                return
            }
            pane.showVirtual(title: url.lastPathComponent, folder: base, paths: found.paths)
            pane.focus()
            self.statusLabel.stringValue = L("Zo zoznamu: \(found.paths.count) položiek") + (found.missing > 0 ? " · " + L("chýba: \(found.missing)") : "")
        }
    }

    /// Panel → Zrušiť prístup medzi servermi…: kľúč, ktorý appka nastavila pre prenos zo servera v aktívnom
    /// paneli na server v druhom paneli.
    private func forgetPairDialog() {
        guard let a = RemoteLocation(active.path), let b = RemoteLocation(passive.path), a.host != b.host else {
            warn(L("Otvorte dva servery"), L("V aktívnom paneli otvorte server, z ktorého sa prenášalo, a v druhom paneli server, na ktorý sa prenášalo. Potom zvoľte tento príkaz znova."))
            return
        }
        PairFlow.forget(a: a.host, b: b.host, window: window) { [weak self] text in
            self?.statusLabel.stringValue = text
        }
    }

    /// Názov, ktorý je medzi cestami viackrát (položky z rôznych priečinkov virtuálneho panela), alebo nil.
    static func sameNames(_ paths: [String]) -> String? {
        var seen = Set<String>()
        for path in paths {
            let name = (path as NSString).lastPathComponent
            if !seen.insert(name.lowercased()).inserted { return name }
        }
        return nil
    }

    /// Prenos položiek pustených myšou alebo vložených zo schránky.
    private func transfer(sources: [String], to destination: String, move: Bool, fromArchive: Bool = false) {
        guard !sources.isEmpty, !destination.isEmpty else { return }
        guard sources.allSatisfy({ RsyncCommand.isSafeExternalPath($0) }) else {
            warn(L("Tieto položky sa preniesť nedajú"), L("Schránka alebo ťahaný obsah neobsahuje platné cesty k súborom."))
            return
        }
        if CloudAddress.isCloud(destination) || sources.contains(where: { CloudAddress.isCloud($0) }) {
            cloudTransfer(sources: sources, destination: destination, move: move)
            return
        }
        if Archives.isInside(destination) || (move && sources.contains(where: { Archives.isInside($0) })) {
            warn(L("Archív je len na čítanie"), L("Do archívu sa nedá kopírovať a položky sa z neho nedajú presunúť – dajú sa len skopírovať von."))
            return
        }
        if sources.contains(where: { Archives.isInside($0) }) {
            withExtracted(sources) { [weak self] extracted in
                self?.transfer(sources: extracted, to: destination, move: false, fromArchive: true)
            }
            return
        }
        if let clash = Self.sameNames(sources) {
            warn(L("Viac položiek má rovnaký názov"), L("„\(clash)“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich."))
            return
        }
        let remote = sources.filter { RsyncCommand.isRemote($0) }
        if !remote.isEmpty && (remote.count != sources.count
                               || Set(remote.map { RemoteLocation($0)?.host ?? $0 }).count > 1) {
            warn(L("Položky sú z viacerých miest"), L("Naraz sa dajú prenášať položky z tohto Macu alebo z jedného servera."))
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
        // Položky rozbalené zo stiahnutého archívu nesú značku karantény; tá sa prenáša len s rozšírenými
        // atribútmi. Vstavaný rsync z macOS ich prenášať spoľahlivo nevie, tam kópia značku nedostane.
        if fromArchive && RsyncTool.current.isModern { options.xattrs = true }
        startChecked(options) { [weak self] in
            self?.draft.options.dryRun = false
            self?.highlight(nil)
        }
    }

    // MARK: - Nástroje

    private func multiRename() {
        if refusesArchive(active) { return }
        let pane = active
        if pane.isVirtual {
            warn(L("Hromadné premenovanie funguje v priečinku"), L("Položky v zozname výsledkov sú z rôznych priečinkov. Premenujte ich jednotlivo (F2), alebo otvorte ich priečinok."))
            return
        }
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
        if refusesArchive(active) { return }
        let pane = active
        guard !pane.path.isEmpty, !pane.isRemote || RemoteLocation(pane.path) != nil else { return }
        let controller = SearchController(folder: pane.path, showHidden: pane.showHidden)
        controller.onGo = { folder, name in
            pane.navigate(to: folder, select: [name])
            pane.focus()
        }
        controller.onPanel = { title, folder, paths in
            pane.showVirtual(title: title, folder: folder, paths: paths)
            pane.focus()
        }
        searcher = controller
        controller.begin(on: window)
    }

    /// Kontrolné súčty označených súborov; jeden súbor so súčtami (SHA256SUMS …) sa rovno overí.
    private func checksums() {
        if refusesArchive(active) { return }
        let pane = active
        let chosen = pane.selectedEntries
        guard !pane.path.isEmpty, !chosen.isEmpty else {
            warn(L("Nie sú označené žiadne súbory"), L("Označte súbory, ktorým chcete spočítať kontrolný súčet, alebo súbor so súčtami (napr. SHA256SUMS)."))
            return
        }
        if pane.isRemote, RemoteLocation(pane.path) == nil {
            warn(L("Na tomto serveri sa súčty počítať nedajú"), L("Server je pripojený priamo cez rsync, bez ssh, takže na ňom nejde spustiť príkaz."))
            return
        }
        if pane.isRemote, chosen.allSatisfy(\.isDirectory) {
            warn(L("Na serveri sa počítajú len súbory"), L("Označte súbory – priečinky na serveri sa neprechádzajú."))
            return
        }
        let controller = ChecksumController(folder: pane.path, names: chosen.map(\.name),
                                            directories: Set(chosen.filter(\.isDirectory).map(\.name)))
        checksummer = controller
        controller.begin(on: window)
    }

    /// Dátum zmeny a atribúty označených položiek (lokálne).
    private func changeAttributes() {
        if refusesCloud([active]) { return }
        let pane = active
        guard !pane.isRemote, !pane.isArchive else {
            warn(L("Atribúty sa menia na tomto počítači"), L("Otvorte v paneli priečinok na disku."))
            return
        }
        let paths = pane.selectedPaths
        guard !paths.isEmpty else {
            warn(L("Nie sú označené žiadne súbory"), L("Označte súbory alebo priečinky, ktorým chcete zmeniť dátum či atribúty."))
            return
        }
        let controller = AttributesController(paths: paths)
        controller.onChange = { pane.reload() }
        attributesWindow = controller
        controller.begin(on: window)
    }

    /// TFTP: označený súbor do zariadenia (switch, router …) alebo súbor zo zariadenia do priečinka panela.
    private func tftp() {
        if refusesCloud([active]) { return }
        let pane = active
        guard !pane.isRemote, !pane.isArchive, !pane.path.isEmpty else {
            warn(L("TFTP pracuje s priečinkom na tomto počítači"), L("Otvorte v paneli priečinok na disku."))
            return
        }
        let file = pane.selectedEntries.filter { !$0.isDirectory }.first?.path
        let controller = TFTPController(folder: pane.path, file: file)
        controller.onDownloaded = { path in pane.navigate(to: pane.path, select: [(path as NSString).lastPathComponent]) }
        tftpWindow = controller
        controller.begin(on: window)
    }

    /// Sériová konzola switcha a pod. cez USB kábel; záznam relácie ide do lokálneho priečinka aktívneho panela.
    private func serialConsole() {
        let pane = active
        let controller = SerialConsoleController(folder: pane.isRemote || pane.isArchive || pane.isCloud || pane.path.isEmpty ? nil : pane.path)
        serialWindow = controller
        controller.begin(on: window)
    }

    /// Čo zaberá miesto v priečinku aktívneho panela (aj na serveri).
    private func spaceUsage() {
        if refusesCloud([active]) { return }
        let pane = active
        guard !pane.isArchive, !pane.path.isEmpty, !pane.isRemote || RemoteLocation(pane.path) != nil else {
            warn(L("Veľkosti sa v archíve nepočítajú"), L("Otvorte v paneli priečinok na disku alebo na serveri."))
            return
        }
        let controller = SpaceUsageController(folder: pane.path)
        controller.onShow = { folder, name in
            pane.navigate(to: folder, select: [name])
            pane.focus()
        }
        controller.onChange = { [weak self] in
            self?.left.reloadIfLocal()
            self?.right.reloadIfLocal()
        }
        spaceWindow = controller
        controller.begin(on: window)
    }

    /// Roztriedenie súborov aktívneho priečinka do podpriečinkov podľa návrhu AI (len názvy, s náhľadom).
    /// AI → Čo s označenými? (AI): AI navrhne kroky z pevného zoznamu akcií, vykonajú sa po odsúhlasení.
    /// Priečinok „druhého panela“, kam smie návrh AI kopírovať: len miestny (nie archív, výsledky hľadania, server ani cloud:
    /// súbory by inak odišli mimo tohto počítača).
    static func aiPlanTarget(path: String, isArchive: Bool, isVirtual: Bool, isRemote: Bool, isCloud: Bool) -> String? {
        path.isEmpty || isArchive || isVirtual || isRemote || isCloud || CloudAddress.isCloud(path) ? nil : path
    }

    private func aiPlan() {
        if refusesCloud([active]) { return }
        let pane = active
        guard !pane.isRemote, !pane.isArchive, !pane.isVirtual, !pane.path.isEmpty else {
            warn(L("Návrh funguje pre položky na tomto počítači"), L("Otvorte v paneli priečinok na disku a označte súbory."))
            return
        }
        let selection = pane.selectedPaths
        guard !selection.isEmpty else {
            warn(L("Nie je nič označené"), L("Označte súbory alebo priečinky, s ktorými chcete niečo urobiť."))
            return
        }
        guard AIAPI.ready else {
            warn(L("Najprv zapnite AI s kľúčom"), L("Návrh krokov robí AI cez API. Nastavte ju v Nastavenia → AI s kľúčom."))
            NotificationCenter.default.post(name: AI.showSettings, object: "api")
            return
        }
        // Kopírovanie len do priečinka na tomto počítači – súbory nesmú odísť na server z návrhu AI.
        let other = Self.aiPlanTarget(path: passive.path, isArchive: passive.isArchive, isVirtual: passive.isVirtual, isRemote: passive.isRemote, isCloud: passive.isCloud)
        let controller = AIPlanController(paths: selection, otherPane: other)
        controller.onChange = { [weak self] in
            self?.left.reloadIfLocal()
            self?.right.reloadIfLocal()
        }
        controller.onCopy = { [weak self] paths in
            guard let self, let other else { return }
            self.transfer(sources: paths, to: other, move: false)
        }
        planner = controller
        controller.begin(on: window)
    }

    private func tidyFolder() {
        if refusesCloud([active]) { return }
        let pane = active
        guard !pane.isRemote, !pane.isArchive, !pane.isVirtual, !pane.path.isEmpty else {
            warn(L("Roztriediť sa dá priečinok na tomto počítači"), L("Otvorte v paneli priečinok na disku."))
            return
        }
        guard AIAPI.ready else {
            warn(L("Najprv zapnite AI s kľúčom"), L("Roztriedenie navrhuje AI cez API. Nastavte ju v Nastavenia → AI s kľúčom."))
            NotificationCenter.default.post(name: AI.showSettings, object: "api")
            return
        }
        let controller = TidyController(folder: pane.path, showHidden: showsHidden)
        controller.onChange = { [weak self] in
            self?.left.reloadIfLocal()
            self?.right.reloadIfLocal()
        }
        tidier = controller
        controller.begin(on: window)
    }

    /// Duplicity (rovnaký obsah) v priečinku aktívneho panela a jeho podpriečinkoch.
    private func findDuplicates() {
        if refusesCloud([active]) { return }
        let pane = active
        guard !pane.isRemote, !pane.isArchive, !pane.path.isEmpty else {
            warn(L("Duplicity sa hľadajú na tomto počítači"), L("Otvorte v paneli priečinok na disku."))
            return
        }
        let controller = DuplicatesController(folder: pane.path)
        controller.onShow = { folder, name in
            pane.navigate(to: folder, select: [name])
            pane.focus()
        }
        controller.onPanel = { title, folder, paths in
            pane.showVirtual(title: title, folder: folder, paths: paths)
            pane.focus()
        }
        controller.onChange = { [weak self] in
            self?.left.reloadIfLocal()
            self?.right.reloadIfLocal()
        }
        duplicateFinder = controller
        controller.begin(on: window)
    }

    /// Dva súbory podľa obsahu: dva označené v aktívnom paneli, alebo súbor v aktívnom a v druhom paneli.
    private func diffFiles() {
        if refusesCloud([active, passive]) { return }
        guard !active.isRemote, !active.isArchive, !passive.isArchive else {
            warn(L("Porovnať sa dajú súbory na tomto počítači"), L("Súbory zo servera alebo z archívu najprv skopírujte na disk."))
            return
        }
        let others = passive.isRemote ? [] : passive.selectedEntries
        guard let pair = FileDiff.pair(active: active.selectedEntries, passive: others,
                                       passiveFolder: passive.isRemote ? "" : passive.path) else {
            warn(L("Ktoré súbory porovnať?"), L("Označte dva súbory v jednom paneli, alebo súbor v každom paneli (prípadne rovnomenný súbor v druhom paneli)."))
            return
        }
        let controller = FileDiffController(left: pair.0, right: pair.1)
        differ = controller
        controller.begin(on: window)
    }

    /// Označené súbory do Claude, ChatGPT či Gemini s otázkou (okno služby v prehliadači, súbory v schránke).
    private func askAI() {
        if refusesCloud([active]) { return }
        let pane = active
        let files = pane.selectedEntries.filter { !$0.isDirectory }.map(\.path)
        guard !pane.isRemote, !pane.isArchive else {
            warn(L("AI funguje so súbormi na tomto počítači"), L("Súbory zo servera alebo z archívu najprv skopírujte na disk."))
            return
        }
        guard !files.isEmpty else {
            warn(L("Nie sú označené žiadne súbory"), L("Označte súbory, s ktorými má AI pracovať. Priečinky sa do AI vložiť nedajú – na prácu s celým priečinkom je AI agent (AI → Otvoriť AI agenta v tomto priečinku)."))
            return
        }
        let controller = AskAIController(paths: files)
        aiAsker = controller
        controller.begin(on: window)
    }

    /// Súbory na preklad označené v aktívnom paneli (menu AI → Preložiť…).
    var translatableSelection: [String] {
        active.selectedEntries.filter { !$0.isDirectory }.map(\.path).filter(Translate.isTranslatable)
    }

    /// AI → Preložiť…: rovnaké okno ako rýchla akcia po pravom kliku, pre označené súbory aktívneho panela.
    private func translateSelection() {
        let pane = active
        guard !pane.isRemote, !pane.isArchive else {
            warn(L("Preklad funguje so súbormi na tomto počítači"), L("Súbory zo servera alebo z archívu najprv skopírujte na disk."))
            return
        }
        let files = translatableSelection
        guard !files.isEmpty else {
            warn(L("Nie sú označené súbory na preklad"), L("Označte titulky (srt, vtt), text (txt, md), dokument (docx, odt, pdf), knihu (epub), obrázok alebo film (mkv) s titulkami."))
            return
        }
        pane.startTranslate(files)
    }

    /// Claude Code (alebo Gemini CLI, Codex) v Termináli v priečinku aktívneho panela.
    private func openAIAgent() {
        if refusesCloud([active]) { return }
        let pane = active
        guard !pane.isRemote, !pane.isArchive, !pane.path.isEmpty else {
            warn(L("AI agent sa spúšťa v priečinku na tomto počítači"), L("Na serveri ho spustíte sami v Termináli (Nástroje → Otvoriť Terminál v tomto priečinku), ak je tam nainštalovaný."))
            return
        }
        do {
            try AI.openAgent(in: pane.path)
        } catch {
            warn(L("Terminál sa nepodarilo otvoriť"), error.localizedDescription)
        }
    }

    /// Otvorí Terminál v priečinku aktívneho panela; na serveri sa doň prihlási cez SSH.
    private func openTerminalHere() {
        if refusesArchive(active) { return }
        let pane = active
        let terminal = TerminalApp.chosen
        guard pane.isRemote else {
            do { try terminal.open(folder: pane.path, script: nil) }
            catch { warn(L("Terminál sa nepodarilo otvoriť"), error.localizedDescription) }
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
            try terminal.open(folder: NSHomeDirectory(), script: url)
        } catch {
            warn(L("Terminál sa nepodarilo otvoriť"), error.localizedDescription)
        }
    }

    // MARK: - Uložené úlohy

    /// Uloží prenos z aktívneho panela do druhého ako pomenovanú úlohu.
    private func saveJobDialog() {
        if refusesCloud([active, passive], message: CloudRefusal.scheduled) { return }
        if refusesArchive(active, passive) { return }
        let source = active
        let target = passive
        guard !source.path.isEmpty, !target.path.isEmpty else { return }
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

    /// Úlohy → Naplánovať prenos…: označené položky (alebo obsah priečinka) do druhého panela v zvolený čas.
    private func scheduleDialog() {
        if refusesCloud([active, passive], message: CloudRefusal.scheduled) { return }
        if refusesArchive(active, passive) { return }
        let source = active
        let target = passive
        guard !source.path.isEmpty, !target.path.isEmpty else { return }
        if source.isRemote && RemoteLocation(source.path) == nil {
            warn(L("Zdroj musí byť lokálny priečinok"), L("Vzdialené umiestnenie sa dá použiť iba ako cieľ. Prepnite sa do panela s lokálnymi súbormi."))
            return
        }
        var options = draft.options
        let selection = source.selectedPaths
        options.mode = .copy
        options.sources = selection.isEmpty ? [source.path] : selection
        options.contentsOnly = selection.isEmpty
        options.destination = target.path
        options.filesFromPath = nil
        options.skipListPath = nil
        if let problem = RsyncCommand.remoteProblem(in: options.sources + [options.destination]) {
            warn(problem.title, problem.message)
            return
        }
        schedule(options, name: Preferences.shortName(source.path) + " → " + Preferences.shortName(target.path))
    }

    private func schedule(_ options: JobOptions, name: String) {
        let editor = ScheduleEditor()
        scheduleEditor = editor
        editor.present(options: options, name: name, on: window) { [weak self] item in
            TransferScheduler.shared.add(item)
            if let when = item.nextRun {
                self?.statusLabel.stringValue = L("Naplánované: „\(item.name)“ \(TransferSchedule.describe(when)) – vidno ho v okne Prenosy.")
            }
        }
    }

    private func manageJobs() {
        let editor = SavedJobsEditor()
        editor.onRun = { [weak self] job in
            DispatchQueue.main.async { self?.runSaved(job) }
        }
        editor.onSchedule = { [weak self] job in
            DispatchQueue.main.async { self?.schedule(job.options, name: job.name) }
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
            startChecked(options)
            return
        }
        let alert = NSAlert()
        alert.messageText = L("Spustiť úlohu „\(job.name)“?")
        alert.informativeText = SavedJobs.summary(options)
        alert.addButton(withTitle: L("Spustiť"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard response == .alertFirstButtonReturn else { return }
            DispatchQueue.main.async { self?.startChecked(options) }
        }
    }

    // MARK: - Porovnanie priečinkov

    @objc private func compareFolders() {
        if refusesArchive(left, right) { return }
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
            DispatchQueue.main.async { self?.onStartTogether?(jobs) }
        }
        controller.onPanes = { [weak self] leftPaths, rightPaths in
            guard let self else { return }
            if !leftPaths.isEmpty { self.left.showVirtual(title: L("Rozdiely"), folder: self.left.path, paths: leftPaths) }
            if !rightPaths.isEmpty { self.right.showVirtual(title: L("Rozdiely"), folder: self.right.path, paths: rightPaths) }
            self.active.focus()
        }
        compare = controller
        controller.begin(on: window)
    }

    // MARK: - Nový priečinok a mazanie

    @objc private func newFolder() {
        if active.isCloud { cloudNewFolder(active); return }
        if refusesArchive(active) { return }
        let pane = active
        if pane.isVirtual {
            warn(L("V zozname výsledkov sa priečinok vytvoriť nedá"), L("Stlačte ⌫ – vrátite sa do priečinka, z ktorého sa hľadalo."))
            return
        }
        let remote = RemoteLocation(pane.path)
        if pane.isRemote && remote == nil {
            warn(L("Tu sa priečinok vytvoriť nedá"), L("Vo vzdialenom umiestnení sa priečinky vytvárať nedajú. Pri kopírovaní si rsync cieľový priečinok vytvorí sám."))
            return
        }
        let alert = NSAlert()
        alert.messageText = L("Nový priečinok")
        alert.informativeText = L("Vytvorí sa v: \(pane.path)")
        let field = NSTextField.singleLine(L("Nový priečinok"), width: 420)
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
        if active.isCloud { cloudRename(active); return }
        if refusesArchive(active) { return }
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
        let field = NSTextField.singleLine(oldName, width: 420)
        alert.accessoryView = field
        alert.addButton(withTitle: L("Premenovať"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        // Ako vo Finderi: označí sa meno bez prípony, aby sa dalo hneď písať.
        DispatchQueue.main.async {
            let stem = (oldName as NSString).deletingPathExtension
            let length = (stem.isEmpty || oldName.hasPrefix(".") && !oldName.dropFirst().contains(".")) ? oldName.utf16.count : stem.utf16.count
            field.currentEditor()?.selectedRange = NSRange(location: 0, length: length)
        }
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
                let command = "{ [ -e \(SSH.quote(newPath)) ] || [ -L \(SSH.quote(newPath)) ]; } && exit 17; mv -- \(SSH.quote(remoteItem.path)) \(SSH.quote(newPath))"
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
                if pane.isVirtual {
                    pane.virtualRenamed(from: source.path, to: target.path)
                    self.passive.reloadIfLocal()
                    pane.focus()
                    return
                }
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
        if active.isCloud { cloudDelete(active); return }
        if refusesArchive(active) { return }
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
        alert.messageText = paths.count == 1 ? L("Zmazať „\(names[0])“?") : L("Zmazať položky (\(paths.count))?")
        alert.informativeText = L("Z priečinka \(pane.path):\n\n\(list)")
            + (folders > 0 ? L("\n\nPriečinky sa zmažú aj s celým obsahom.") : "")
            + L("\n\nZ Koša sa dajú položky obnoviť, zmazanie natrvalo sa vrátiť nedá.")
        alert.addButton(withTitle: L("Presunúť do Koša"))
        alert.addButton(withTitle: L("Zmazať natrvalo"))
        alert.buttons[1].hasDestructiveAction = true
        // „Prepísať a zmazať“ ako posledná voľba (USB kľúče, karty); v Nastaveniach sa dá vypnúť.
        let offerShred = Preferences.offerOverwriteDelete
        if offerShred {
            alert.addButton(withTitle: L("Prepísať a zmazať…")).hasDestructiveAction = true
            alert.informativeText += "\n\n" + L("Ponuku „Prepísať a zmazať“ vypnete v Nastaveniach → Súbory a prenosy → Súbory.")
        }
        alert.addButton(withTitle: L("Zrušiť")).keyEquivalent = "\u{1b}"
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self else { return }
            let permanent: Bool
            switch response {
            case .alertFirstButtonReturn: permanent = false
            case .alertSecondButtonReturn: permanent = true
            case .alertThirdButtonReturn where offerShred:
                // Druhý dialóg (sheet) až po zatvorení tohto.
                DispatchQueue.main.async {
                    ShredFlow.start(paths: paths, window: self.window, showTransfers: { [weak self] in self?.onShowTransfers?() }) { status in
                        self.left.reload()
                        self.right.reload()
                        if !status.isEmpty { self.statusLabel.stringValue = status }
                        pane.focus()
                    }
                }
                return
            default: return
            }
            self.statusLabel.stringValue = L("Mažem \(paths.count == 1 ? names[0] : L("položky (\(paths.count))"))…")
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
        alert.messageText = paths.count == 1 ? L("Zmazať „\(names[0])“?") : L("Zmazať položky (\(paths.count))?")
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
            self.statusLabel.stringValue = L("Mažem \(paths.count == 1 ? names[0] : L("položky (\(paths.count))"))…")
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
        let server = NSTextField(string: "")
        server.placeholderString = "server.example.com"
        let user = NSTextField(string: "")
        user.placeholderString = NSUserName()
        let port = NSTextField(string: "")
        port.placeholderString = "22"
        let folder = NSTextField(string: "")
        folder.placeholderString = L("/var/www  (prázdne = domovský priečinok)")
        let favorite = NSButton(checkboxWithTitle: L("Pridať do obľúbených (len SSH)"), target: nil, action: nil)
        favorite.state = .on
        let name = NSTextField(string: "")
        name.placeholderString = L("Názov v obľúbených (nepovinné)")
        let key = NSTextField(string: "")
        key.placeholderString = L("nepovinné – napr. ~/.ssh/id_ed25519")
        keyField = key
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
            let key = ServerPing.checkKey(alias: host, port: number)
            if !manual && !ServerPing.needsCheck(key: key, last: lastKey) { return }
            lastKey = key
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
            pingObservers.append(NotificationCenter.default.addObserver(forName: NSControl.textDidEndEditingNotification, object: field, queue: .main) { _ in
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
        alert.accessoryView = grid
        alert.addButton(withTitle: L("Pripojiť"))
        alert.addButton(withTitle: L("Zrušiť"))
        if FileZillaImport.isAvailable {
            alert.addButton(withTitle: L("Importovať z FileZilly…"))
        }
        alert.window.initialFirstResponder = server
        recheck()

        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self else { return }
            self.keyField = nil
            self.discoveryFields = nil
            self.discovery = nil
            self.pingGeneration += 1
            self.pingCancel?.cancel()
            self.pingCancel = nil
            self.pingRecheck = nil
            self.pingObservers.forEach { NotificationCenter.default.removeObserver($0) }
            self.pingObservers = []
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
                // Prázdne pole nechá názov, ktorý už obľúbená položka má.
                if !label.isEmpty { names[location] = label }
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
                    // Disk, ktorý systém potom pripojí, patrí appke: pri uspaní a zmene siete sa odpojí.
                    NetworkMountTracker.shared.connecting(url)
                    NSWorkspace.shared.open(url)
                    self.statusLabel.stringValue = L("Finder pripája disk – po pripojení ho nájdete v ponuke Disky.")
                }
            }
        }
    }

    // MARK: - Úprava v editore

    @objc private func editSelection() {
        if refusesArchive(active) { return }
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
            keyField?.stringValue = (url.path as NSString).abbreviatingWithTildeInPath
        }
    }

    // MARK: - Import z FileZilly

    private func importFromFileZilla() {
        let ask = NSAlert()
        ask.messageText = L("Importovať miesta z FileZilly?")
        ask.informativeText = L("Miesta typu SFTP sa pridajú do obľúbených aj s portom, používateľom, kľúčovým súborom a priečinkom. Miesta typu FTP rsync nepodporuje, tie sa preskočia. Vo FileZille sa nič nezmení.")
        let passwords = NSButton(checkboxWithTitle: L("Importovať aj uložené heslá do Kľúčenky macOS"), target: nil, action: nil)
        passwords.state = .on
        ask.accessoryView = passwords
        ask.addButton(withTitle: L("Importovať"))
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
                self.warn(L("Import z FileZilly dokončený"),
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
/// Vodorovná deliaca čiara, ktorá sa dá ťahať myšou. Vidno z nej tenkú čiaru, chytiť sa dá
/// v celom páse okolo nej.
final class DividerView: NSView {
    static let thickness: CGFloat = 11
    /// Posun od posledného volania v bodoch; kladný = ťahanie nahor.
    var onDrag: ((CGFloat) -> Void)?
    private var lastY: CGFloat = 0

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: 0, y: (bounds.height - 1) / 2, width: bounds.width, height: 1).fill()
        // Tri bodky v strede naznačia, že sa čiara dá chytiť.
        NSColor.tertiaryLabelColor.setFill()
        for offset in [-8, 0, 8] as [CGFloat] {
            NSBezierPath(ovalIn: NSRect(x: bounds.midX + offset - 1.5, y: bounds.midY - 1.5, width: 3, height: 3)).fill()
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeUpDown)
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        lastY = event.locationInWindow.y
    }

    override func mouseDragged(with event: NSEvent) {
        let y = event.locationInWindow.y
        onDrag?(y - lastY)
        lastY = y
    }
}

// MARK: - Cloudové úložisko (rclone)

extension CommanderWindowController {
    /// Funkcia, ktorá cloud zatiaľ nepozná: povie to vetou a nič nerobí (nikdy potichu a nikdy cez cloud://… ako cestu).
    fileprivate func refusesCloud(_ panes: [FilePane], message: String? = nil) -> Bool {
        guard panes.contains(where: { $0.isCloud }) else { return false }
        warn(CloudRefusal.title, message ?? CloudRefusal.feature)
        return true
    }

    /// Panel → Cloudové úložisko…: stav rclone a zoznam úložísk sa zisťuje na pozadí (jadro, rclone).
    fileprivate func cloudDialog() {
        statusLabel.stringValue = L("Zisťujem cloud…")
        CloudController.shared.refresh(force: true) { [weak self] status in
            guard let self else { return }
            self.statusLabel.stringValue = ""
            guard status.isReady else {
                CloudUI.showMissing(status, window: self.window)
                return
            }
            CloudUI.showStorages(status: status, parent: self.window) { [weak self] name in
                guard let self, let address = CloudAddress.format(name) else { return }
                self.active.navigate(to: address)
                self.active.focus()
            }
        }
    }

    fileprivate func cloudMessage(_ text: String) -> String { CloudAddress.display(text, limit: 600) }

    fileprivate func cloudNewFolder(_ pane: FilePane) {
        guard let (remote, base) = CloudAddress.parse(pane.path) else { return }
        let alert = NSAlert()
        alert.messageText = L("Nový priečinok")
        alert.informativeText = L("Vytvorí sa v: \(CloudAddress.display(pane.path, limit: 120))")
        let field = NSTextField.singleLine(L("Nový priečinok"), width: 420)
        alert.accessoryView = field
        alert.addButton(withTitle: L("Vytvoriť"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            guard !name.contains("\\"), let full = CloudAddress.cleanPath(base.isEmpty ? name : base + "/" + name), !full.isEmpty else {
                self.warn(L("Priečinok sa nepodarilo vytvoriť"), L("Neplatná cesta v cloude."))
                return
            }
            let first = name.split(separator: "/").first.map(String.init) ?? name
            self.statusLabel.stringValue = L("Pracujem s cloudom…")
            CloudController.shared.perform(["cmd": "mkdir", "remote": remote, "path": full]) { [weak self] error in
                guard let self else { return }
                self.statusLabel.stringValue = ""
                if let error { self.warn(L("Nepodarilo sa"), self.cloudMessage(error)) }
                if pane.path == CloudAddress.format(remote, base) { pane.navigate(to: pane.path, select: [first]) }
                pane.focus()
            }
        }
    }

    fileprivate func cloudRename(_ pane: FilePane) {
        let paths = pane.selectedPaths
        guard paths.count == 1, let (remote, path) = CloudAddress.parse(paths[0]), !path.isEmpty else {
            warn(paths.isEmpty ? L("Nie je nič označené") : L("Označených je viac položiek"),
                 L("Na premenovanie označte v aktívnom paneli práve jednu položku."))
            return
        }
        let oldName = (path as NSString).lastPathComponent
        let alert = NSAlert()
        alert.messageText = L("Premenovať")
        alert.informativeText = L("Nový názov:")
        let field = NSTextField.singleLine(oldName, width: 420)
        alert.accessoryView = field
        alert.addButton(withTitle: L("Premenovať"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, name != oldName else { return }
            guard !name.contains("\\"), !CloudAddress.badEntryName(name) else {
                self.warn(L("Nepodarilo sa"), L("Neplatná cesta v cloude."))
                return
            }
            self.statusLabel.stringValue = L("Pracujem s cloudom…")
            CloudController.shared.perform(["cmd": "rename", "remote": remote, "path": path, "new_name": name]) { [weak self] error in
                guard let self else { return }
                self.statusLabel.stringValue = ""
                if let error { self.warn(L("Nepodarilo sa"), self.cloudMessage(error)) }
                pane.navigate(to: pane.path, select: [name])
                pane.focus()
            }
        }
    }

    /// Zmazanie v cloude: potvrdenie, že ide o natrvalo (predvolené je Zrušiť); priečinok sa maže aj s obsahom.
    fileprivate func cloudDelete(_ pane: FilePane) {
        let chosen = pane.selectedEntries
        guard !chosen.isEmpty else {
            warn(L("Nie je nič označené"), L("Označte v aktívnom paneli položky, ktoré chcete zmazať."))
            return
        }
        let items = chosen.compactMap { entry -> (remote: String, path: String, isDir: Bool)? in
            guard let (remote, path) = CloudAddress.parse(entry.path), !path.isEmpty else { return nil }
            return (remote, path, entry.isDirectory)
        }
        guard items.count == chosen.count else {
            warn(L("Nepodarilo sa"), L("Neplatná cesta v cloude."))
            return
        }
        var list = chosen.prefix(8).map { "• " + CloudAddress.display($0.name, limit: 80) }.joined(separator: "\n")
        if chosen.count > 8 { list += "\n…" }
        var text = L("V cloude sa zmažú natrvalo:") + "\n\n" + list
        if chosen.contains(where: { $0.isDirectory }) { text += "\n\n" + L("Priečinok sa zmaže aj so všetkým, čo je v ňom.") }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Zmazať položky (\(chosen.count))?")
        alert.informativeText = text
        alert.addButton(withTitle: L("Zrušiť"))
        alert.addButton(withTitle: L("Zmazať"))
        alert.buttons[1].hasDestructiveAction = true
        alert.buttons[0].keyEquivalent = "\r"
        alert.buttons[1].keyEquivalent = ""
        alert.beginKeyedSheet(for: window) { [weak self] response in
            guard let self, response == .alertSecondButtonReturn else { return }
            self.statusLabel.stringValue = L("Pracujem s cloudom…")
            var errors: [String] = []
            func next(_ index: Int) {
                guard index < items.count else {
                    self.statusLabel.stringValue = ""
                    if !errors.isEmpty { self.warn(L("Nepodarilo sa"), self.cloudMessage(errors.prefix(5).joined(separator: "\n"))) }
                    pane.reload()
                    pane.focus()
                    return
                }
                let item = items[index]
                CloudController.shared.perform(["cmd": "delete", "remote": item.remote, "path": item.path, "dir": item.isDir, "confirm": true]) { error in
                    if let error { errors.append("\(CloudAddress.display((item.path as NSString).lastPathComponent, limit: 60)): \(error)") }
                    next(index + 1)
                }
            }
            next(0)
        }
    }

    /// F5 a ťahanie medzi cloudom a miestnym panelom (oba smery). Všetko ostatné sa odmietne vetou: presun, zrkadlenie,
    /// cloud ↔ cloud, cloud ↔ server, archívy.
    func cloudTransfer(sources: [String], destination: String, move: Bool) {
        let title = CloudRefusal.title
        if move { warn(title, CloudRefusal.move); return }
        if CloudController.shared.hasTransfer {
            warn(title, L("Prenos do cloudu alebo z cloudu už beží. Počkajte, kým skončí, alebo ho zrušte v okne Prenosy."))
            return
        }
        if let clash = Self.sameNames(sources) {
            warn(L("Viac položiek má rovnaký názov"), L("„\(clash)“ je medzi označenými viackrát (z rôznych priečinkov). Do jedného priečinka sa naraz preniesť nedajú – jedna by prepísala druhú. Označte len jednu z nich."))
            return
        }
        let up = CloudAddress.isCloud(destination)
        let fromCloud = sources.map { CloudAddress.isCloud($0) }
        if (up && fromCloud.contains(true)) || (!up && !fromCloud.allSatisfy { $0 }) {
            warn(title, CloudRefusal.between)
            return
        }
        let remote: String
        let target: String
        if up {
            guard let parsed = CloudAddress.parse(destination) else { warn(title, L("Neplatná cesta v cloude.")); return }
            remote = parsed.name
            target = destination
            if sources.contains(where: { RsyncCommand.isRemote($0) || !Platform.isAbsoluteLocal($0) }) { warn(title, CloudRefusal.between); return }
            if sources.contains(where: { Archives.isInside($0) }) {
                warn(title, L("Z archívu sa do cloudu zatiaľ kopírovať nedá. Najprv ho rozbaľte."))
                return
            }
            if let missing = sources.first(where: { (try? FileManager.default.attributesOfItem(atPath: $0)) == nil }) {
                warn(title, L("Zdroj „\(CloudAddress.display((missing as NSString).lastPathComponent, limit: 80))“ neexistuje na tomto počítači."))
                return
            }
        } else {
            let parsed = sources.compactMap { CloudAddress.parse($0) }
            guard parsed.count == sources.count, let first = parsed.first else { warn(title, L("Neplatná cesta v cloude.")); return }
            if Set(parsed.map(\.name)).count > 1 { warn(title, CloudRefusal.between); return }
            if parsed.contains(where: { $0.path.isEmpty }) {
                warn(title, L("Koreň úložiska sa takto meniť nedá (treba cestu k súboru alebo priečinku)."))
                return
            }
            if RsyncCommand.isRemote(destination) || !Platform.isAbsoluteLocal(destination) { warn(title, CloudRefusal.between); return }
            if Archives.isInside(destination) {
                warn(L("Archív je len na čítanie"), L("Z archívu sa dá len kopírovať von."))
                return
            }
            if !RsyncCommand.isDirectory(destination) {
                warn(title, L("Cieľový priečinok na tomto počítači neexistuje."))
                return
            }
            remote = first.name
            target = destination
        }
        let direction = up ? "up" : "down"
        statusLabel.stringValue = L("Kontrolujem cieľ…")
        CloudController.shared.existingTargets(direction: direction, items: sources, remote: remote, destination: target) { [weak self] result in
            guard let self else { return }
            self.statusLabel.stringValue = ""
            switch result {
            case .failure(let failure):
                self.warn(title, self.cloudMessage(failure.message))
            case .success(let existing):
                self.cloudConfirmed(direction: direction, items: sources, destination: target, existing: existing)
            }
        }
    }

    /// Po kontrole cieľa: existujúce položky sa nikdy neprepíšu potichu – opýta sa (prepísať / preskočiť / zrušiť).
    private func cloudConfirmed(direction: String, items: [String], destination: String, existing: [String]) {
        func leaf(_ item: String) -> String { direction == "up" ? (item as NSString).lastPathComponent : CloudAddress.leaf(item) }
        func start(_ items: [String], overwrite: Bool) {
            guard !items.isEmpty else {
                statusLabel.stringValue = L("Nič sa neskopírovalo – všetko už v cieli je.")
                return
            }
            let started = CloudController.shared.startTransfer(direction: direction, items: items, destination: destination, overwrite: overwrite) { [weak self] outcome in
                guard let self else { return }
                self.left.reload()
                self.right.reload()
                if !outcome.ok && !outcome.cancelled {
                    self.warn(L("Kopírovanie do cloudu a z cloudu"), self.cloudMessage(outcome.text))
                } else {
                    self.statusLabel.stringValue = outcome.text
                }
            }
            if started == nil { warn(CloudRefusal.title, L("Prenos do cloudu alebo z cloudu už beží. Počkajte, kým skončí, alebo ho zrušte v okne Prenosy.")) }
            else { onShowTransfers?() }
        }
        guard !existing.isEmpty else { return start(items, overwrite: false) }
        let names = existing.prefix(8).map { "• " + CloudAddress.display($0, limit: 80) }.joined(separator: "\n") + (existing.count > 8 ? "\n…" : "")
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = L("Cieľ už obsahuje položky")
        alert.informativeText = L("V cieli už existuje:") + "\n\n" + names
        alert.addButton(withTitle: L("Preskočiť existujúce"))
        alert.addButton(withTitle: L("Prepísať"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.buttons[1].hasDestructiveAction = true
        alert.beginKeyedSheet(for: window) { response in
            switch response {
            case .alertFirstButtonReturn: start(items.filter { !existing.contains(leaf($0)) }, overwrite: false)
            case .alertSecondButtonReturn: start(items, overwrite: true)
            default: break
            }
        }
    }
}

#endif
