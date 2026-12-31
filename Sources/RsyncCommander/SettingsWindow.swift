// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit
import UniformTypeIdentifiers

final class SettingsWindowController: NSObject, NSWindowDelegate, NSTabViewDelegate {
    let window: NSWindow
    private let shredToggle = NSButton(checkboxWithTitle: L("Pri mazaní ponúkať aj „Prepísať a zmazať“"), target: nil, action: nil)
    private let iconToggle = NSButton(checkboxWithTitle: L("Zobrazovať ikonu v menu lište"), target: nil, action: nil)
    private let quitToggle = NSButton(checkboxWithTitle: L("Zatvorením okna appku ukončiť (nebeží na pozadí)"), target: nil, action: nil)
    private let language = NSPopUpButton()
    private let codes = ["system"] + Lang.codes
    private let editor = NSPopUpButton()
    private let appearance = NSPopUpButton()
    private let overwriteToggle = NSButton(checkboxWithTitle: L("Pred prepísaním súborov v cieli sa opýtať"), target: nil, action: nil)
    private let confirmToggle = NSButton(checkboxWithTitle: L("Pred použitím uloženého hesla žiadať Touch ID alebo heslo k Macu"), target: nil, action: nil)
    private let updateToggle = NSButton(checkboxWithTitle: L("Raz denne skontrolovať, či vyšla nová verzia"), target: nil, action: nil)
    private let toolCheckToggle = NSButton(checkboxWithTitle: L("Raz týždenne skontrolovať novšie verzie nástrojov"), target: nil, action: nil)
    private let toolsButton = NSButton(title: L("Pomocné nástroje…"), target: nil, action: nil)
    private let savePasswordsToggle = NSButton(checkboxWithTitle: L("Ukladať heslá k serverom do Kľúčenky"), target: nil, action: nil)
    private let machinePolicyLabel = NSTextField(labelWithString: "")
    private let machinePolicyButton = NSButton(title: L("Zmeniť pre celý Mac…"), target: nil, action: nil)
    private let panesToggle = NSButton(checkboxWithTitle: L("Terminál: samotné rscc otvorí dva panely (inak len príkazy; panely vždy cez rscc ui)"), target: nil, action: nil)
    private let busyPopup = NSPopUpButton()
    private let busyChoices: [Preferences.WhenBusy] = [.ask, .queue, .now]
    private let folderToggle = NSButton(checkboxWithTitle: L("„Ukázať vo Finderi“ otvárať v Rsync Commanderi"), target: nil, action: nil)
    private let ejectToggle = NSButton(checkboxWithTitle: L("Pri odchode panela zo sieťového disku ponúknuť jeho vysunutie"), target: nil, action: nil)
    private let appearances = ["system", "light", "dark"]
    private let themePopup = NSPopUpButton()
    private var themeIDs: [String] = []
    private var wells: [NSColorWell] = []
    private let monospaced = NSButton(checkboxWithTitle: L("Neproporcionálne písmo (ako v DOS-e)"), target: nil, action: nil)
    private let customBox = NSStackView()
    private let recentPopup = NSPopUpButton()
    private let recentClear = NSButton(title: L("Vymazať"), target: nil, action: nil)
    private var editorChoices: [URL] = []
    private let tabs = NSTabView()
    private var startPopups: [String: NSPopUpButton] = [:]
    private let aiPane = AISettingsPane()
    private let apiPane = AIAPISettingsPane()
    private let mcpPane = MCPSettingsPane()
    private let whisperPane = WhisperSettingsPane()
    private let translatePane = TranslateSettingsPane()
    private let backupPane = DiskBackupSettingsPane()
    private var tabContents: [NSView] = []
    private var innerTabs: [NSTabView] = []
    private var tabsWidth: NSLayoutConstraint?
    private var tabsHeight: NSLayoutConstraint?

    var onMenuBarIconChange: (() -> Void)?
    var onLanguageChange: ((String) -> Void)?
    var onClose: (() -> Void)?

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 200),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = L("Nastavenia")
        window.isReleasedWhenClosed = false
        window.delegate = self

        iconToggle.target = self
        iconToggle.action = #selector(iconToggled)
        iconToggle.state = Preferences.showMenuBarIcon ? .on : .off
        shredToggle.target = self
        shredToggle.action = #selector(shredToggled)
        shredToggle.state = Preferences.offerOverwriteDelete ? .on : .off
        quitToggle.target = self
        quitToggle.action = #selector(quitToggled)
        quitToggle.state = Preferences.quitOnWindowClose ? .on : .off
        quitToggle.toolTip = L("Naplánované prenosy sa spúšťajú, len kým appka beží.")

        let note = NSTextField(wrappingLabelWithString: L("Zapnuté: po zatvorení okna ostane appka v menu lište, kde vidno aj priebeh prenosov. Vypnuté: appka ostane v Docku ako bežná aplikácia a priebeh ukazuje okno Prenosy a odznak na ikone v Docku."))
        note.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 410

        language.addItems(withTitles: [L("Podľa systému")] + Lang.codes.map { Lang.titles[$0] ?? $0 })
        language.selectItem(at: codes.firstIndex(of: Lang.setting) ?? 0)
        language.target = self
        language.action = #selector(languageChosen)
        let languageRow = NSStackView(views: [NSTextField(labelWithString: "Jazyk / Language:"), language])
        languageRow.orientation = .horizontal
        languageRow.spacing = 8

        appearance.addItems(withTitles: [L("Podľa systému"), L("Svetlý"), L("Tmavý")])
        appearance.selectItem(at: appearances.firstIndex(of: Preferences.appearance) ?? 0)
        appearance.target = self
        appearance.action = #selector(appearanceChosen)
        let appearanceRow = NSStackView(views: [NSTextField(labelWithString: L("Vzhľad:")), appearance])
        appearanceRow.orientation = .horizontal
        appearanceRow.spacing = 8

        // Téma panelov: klasické farby alebo vlastné.
        themeIDs = ["system"] + Themes.presets.map { $0.id } + ["custom"]
        themePopup.addItems(withTitles: [L("Bežný vzhľad macOS")] + Themes.presets.map { $0.title } + [L("Vlastné farby")])
        themePopup.selectItem(at: themeIDs.firstIndex(of: Themes.currentID) ?? 0)
        themePopup.target = self
        themePopup.action = #selector(themeChosen)
        let themeRow = NSStackView(views: [NSTextField(labelWithString: L("Téma okna:")), themePopup])
        themeRow.orientation = .horizontal
        themeRow.spacing = 8

        func well(_ title: String) -> [NSView] {
            let control = NSColorWell()
            control.target = self
            control.action = #selector(customChanged)
            control.widthAnchor.constraint(equalToConstant: 40).isActive = true
            control.heightAnchor.constraint(equalToConstant: 22).isActive = true
            wells.append(control)
            return [NSTextField(labelWithString: title), control]
        }
        let wellGrid = NSGridView(views: [
            well(L("Pozadie:")) + well(L("Súbory:")) + well(L("Priečinky:")),
            well(L("Kurzor:")) + well(L("Text v kurzore:")) + well(L("Veľkosť a dátum:")),
        ])
        wellGrid.rowSpacing = 6
        wellGrid.columnSpacing = 6
        for index in [0, 2, 4] { wellGrid.column(at: index).xPlacement = .trailing }
        monospaced.target = self
        monospaced.action = #selector(customChanged)
        customBox.orientation = .vertical
        customBox.alignment = .leading
        customBox.spacing = 8
        customBox.addArrangedSubview(wellGrid)
        customBox.addArrangedSubview(monospaced)
        loadCustom()

        overwriteToggle.target = self
        overwriteToggle.action = #selector(overwriteToggled)
        overwriteToggle.state = Preferences.askBeforeOverwrite ? .on : .off
        overwriteToggle.toolTip = L("Pred kopírovaním a presunom appka zistí, ktoré súbory v cieli už sú a líšia sa, a spýta sa, čo s nimi. Pri veľkých priečinkoch na serveri to chvíľu trvá.")

        confirmToggle.target = self
        confirmToggle.action = #selector(confirmToggled)
        confirmToggle.state = Preferences.confirmPasswordUse ? .on : .off
        confirmToggle.toolTip = L("Heslo k serveru uložené v Kľúčenke appka použije až po potvrdení odtlačkom alebo heslom k Macu – pri každom novom spojení so serverom. Chráni pred tým, kto si sadne k odomknutému Macu.")

        folderToggle.target = self
        folderToggle.action = #selector(folderToggled)
        folderToggle.state = FolderHandler.isDefault ? .on : .off
        folderToggle.toolTip = L("„Ukázať vo Finderi“ v iných aplikáciách (napr. stiahnuté súbory v prehliadači) otvorí priečinok v paneli tejto appky a položku v ňom označí. Vo Finderi samotnom sa priečinky otvárajú ďalej vo Finderi a príkaz open v Termináli ich tiež pošle Finderu – macOS iné nastavenie pre priečinky nedovolí. Vypnutím sa vráti Finder.")

        ejectToggle.target = self
        ejectToggle.action = #selector(ejectToggled)
        ejectToggle.state = Preferences.offerEjectOnLeave ? .on : .off

        savePasswordsToggle.target = self
        savePasswordsToggle.action = #selector(savePasswordsToggled)
        savePasswordsToggle.toolTip = L("Vypnuté: heslo k serveru sa nikdy neuloží ani nepoužije z Kľúčenky – appka sa pýta zakaždým. Vypnúť si to môže každý sám; zapnúť len vtedy, keď to správca Macu nezakázal.")
        machinePolicyLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        machinePolicyLabel.textColor = .secondaryLabelColor
        machinePolicyButton.target = self
        machinePolicyButton.action = #selector(machinePolicyTapped)
        machinePolicyButton.bezelStyle = .rounded
        machinePolicyButton.controlSize = .small
        updatePasswordControls()

        panesToggle.target = self
        panesToggle.action = #selector(panesToggled)
        panesToggle.state = TerminalCommand.panesByDefault ? .on : .off
        panesToggle.toolTip = L("Platí pre príkaz rscc v Termináli. Zapnuté: samotné rscc otvorí dvojpanelové rozhranie. Vypnuté: vypíše prehľad príkazov. Príkazy ako rscc copy, skripty a cron sa správajú vždy rovnako. To isté nastavíte aj príkazom rscc ui --default / --no-default alebo v paneloch cez F9.")

        updateToggle.target = self
        updateToggle.action = #selector(updateToggled)
        updateToggle.state = Preferences.checkForUpdates ? .on : .off
        updateToggle.toolTip = L("Pri štarte, najviac raz za deň, sa appka spýta GitHubu na číslo posledného vydania. Neposiela pri tom nič o vás ani o vašich súboroch (GitHub vidí len vašu IP adresu, ako pri návšteve stránky) a nič sama nesťahuje. Je to jej jediné spojenie mimo vašich serverov. Jediná výnimka: raz za deň si z toho istého vydania na GitHube stiahne aj malý podpísaný manifest aktualizácie (súbory .json a .sig) s najnižšími bezpečnými verziami nástrojov; je to zoznam, nie program.")

        toolCheckToggle.target = self
        toolCheckToggle.action = #selector(toolCheckToggled)
        toolCheckToggle.state = ToolLatest.weeklyEnabled ? .on : .off
        toolCheckToggle.toolTip = L("Predvolene vypnuté. Raz za 7 dní, pri štarte a na pozadí, sa appka spýta len Homebrew, či má niektorý pomocný nástroj novšiu verziu, a stiahne podpísaný zoznam najnižších bezpečných verzií z vydania na GitHube. Nič sa nesťahuje ani neinštaluje; výsledok sa ukáže potichu v Pomocných nástrojoch.")

        toolsButton.target = self
        toolsButton.action = #selector(toolsTapped)
        toolsButton.bezelStyle = .rounded

        busyPopup.addItems(withTitles: [L("Opýtať sa"), L("Zaradiť do fronty"), L("Spustiť hneď popri ňom")])
        busyPopup.selectItem(at: busyChoices.firstIndex(of: Preferences.whenBusy) ?? 0)
        busyPopup.target = self
        busyPopup.action = #selector(busyChosen)
        busyPopup.toolTip = L("Prenos vo fronte počká, kým skončí všetko, čo bežalo, keď ste ho zadali, a prenosy pred ním vo fronte. V okne Prenosy sa dá spustiť hneď alebo posunúť vo fronte.")

        for count in Preferences.recentLimitChoices {
            recentPopup.addItem(withTitle: count == 0 ? L("Nezobrazovať") : "\(count)")
        }
        recentPopup.selectItem(at: Preferences.recentLimitChoices.firstIndex(of: Preferences.recentLimit) ?? 2)
        recentPopup.target = self
        recentPopup.action = #selector(recentLimitChosen)
        recentPopup.toolTip = L("Ciele posledných prenosov v ponuke s obľúbenými nad panelom. Nezobrazovať: appka si ich ani nepamätá.")
        recentClear.target = self
        recentClear.action = #selector(recentClearTapped)
        recentClear.bezelStyle = .rounded
        recentClear.controlSize = .small
        recentClear.isEnabled = !Preferences.recentDestinations.isEmpty
        recentClear.toolTip = L("Zabudne všetky naposledy použité ciele.")
        let busyRow = NSStackView(views: [NSTextField(labelWithString: L("Keď už beží iný prenos:")), busyPopup])
        busyRow.orientation = .horizontal
        busyRow.spacing = 8
        let recentRow = NSStackView(views: [NSTextField(labelWithString: L("Naposledy použité ciele:")), recentPopup, recentClear])
        recentRow.orientation = .horizontal
        recentRow.spacing = 8

        rebuildEditors()
        editor.target = self
        editor.action = #selector(editorChosen)
        let editorRow = NSStackView(views: [NSTextField(labelWithString: "Editor (F4):"), editor])
        editorRow.orientation = .horizontal
        editorRow.spacing = 8

        // Verzia nainštalovanej appky, malým písmom pod nastaveniami.
        let version = NSTextField(labelWithString: "Rsync Commander \(UpdateCheck.currentVersion)")
        version.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        version.textColor = .secondaryLabelColor
        version.isSelectable = true
        let shredNote = NSTextField(wrappingLabelWithString: L("Súbor sa pred zmazaním prepíše náhodnými dátami, takže ho bežné záchranné programy neobnovia. Určené pre USB kľúče a pamäťové karty; na SSD to nie je spoľahlivé."))
        shredNote.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        shredNote.textColor = .secondaryLabelColor
        shredNote.preferredMaxLayoutWidth = 385
        let terminalButton = NSButton(title: L("Terminálová verzia…"), target: self, action: #selector(terminalTapped))
        terminalButton.bezelStyle = .rounded

        // Stĺpec volieb jednej karty (odsadená poznámka patrí k políčku nad ňou).
        func column(_ views: [NSView], notes: [NSView] = []) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.orientation = .vertical
            stack.alignment = .leading
            stack.spacing = 10
            for noteView in notes {
                if let index = views.firstIndex(of: noteView), index > 0 { stack.setCustomSpacing(4, after: views[index - 1]) }
                stack.setCustomSpacing(14, after: noteView)
            }
            return stack
        }
        func page(_ column: NSView) -> NSView {
            let page = NSView()
            column.translatesAutoresizingMaskIntoConstraints = false
            page.addSubview(column)
            NSLayoutConstraint.activate([
                column.topAnchor.constraint(equalTo: page.topAnchor, constant: 20),
                column.bottomAnchor.constraint(lessThanOrEqualTo: page.bottomAnchor, constant: -20),
                column.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: 24),
                column.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -24),
                column.widthAnchor.constraint(equalToConstant: 412),
            ])
            return page
        }
        // Vnútorné karty (Súbory / Prenosy, Základ / AI v appke / MCP): veľkosť podľa najvyššej z nich.
        func inner(_ items: [(NSView, String, String)]) -> NSView {
            let tabView = NSTabView()
            tabView.controlSize = .small
            tabView.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            for (view, id, label) in items {
                let item = NSTabViewItem(identifier: id)
                item.label = label
                item.view = view
                tabView.addTabViewItem(item)
            }
            innerTabs.append(tabView)
            tabView.delegate = self
            let fitting = items.map { $0.0.fittingSize }
            let holder = InnerTabsHolder(tabView: tabView, pages: items.map { $0.0 })
            holder.addSubview(tabView)
            tabView.translatesAutoresizingMaskIntoConstraints = false
            let width = tabView.widthAnchor.constraint(equalToConstant: (fitting.map(\.width).max() ?? 440) + 16)
            let height = tabView.heightAnchor.constraint(equalToConstant: (fitting.map(\.height).max() ?? 300) + 36)
            holder.width = width
            holder.height = height
            NSLayoutConstraint.activate([
                tabView.topAnchor.constraint(equalTo: holder.topAnchor, constant: 10),
                tabView.bottomAnchor.constraint(equalTo: holder.bottomAnchor, constant: -10),
                tabView.leadingAnchor.constraint(equalTo: holder.leadingAnchor, constant: 10),
                tabView.trailingAnchor.constraint(equalTo: holder.trailingAnchor, constant: -10),
                width, height,
            ])
            return holder
        }

        let general = page(column([iconToggle, note, quitToggle, languageRow, updateToggle, toolCheckToggle, toolsButton, version], notes: [note]))
        let looks = page(column([appearanceRow, themeRow, customBox]))
        let startNote = NSTextField(wrappingLabelWithString: L("Použije sa pri spustení a keď disk s otvoreným priečinkom zmizne (napr. po vytiahnutí USB kľúča)."))
        startNote.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        startNote.textColor = .secondaryLabelColor
        startNote.preferredMaxLayoutWidth = 385
        let startTitle = NSTextField(labelWithString: L("Východzie priečinky panelov"))
        startTitle.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        var startViews: [NSView] = [startTitle]
        for (side, label) in [("left", L("Ľavý panel:")), ("right", L("Pravý panel:"))] {
            let popup = NSPopUpButton()
            popup.target = self
            popup.action = #selector(startFolderChosen(_:))
            popup.identifier = NSUserInterfaceItemIdentifier(side)
            startPopups[side] = popup
            refreshStartPopup(side)
            let row = NSStackView(views: [NSTextField(labelWithString: label), popup])
            row.orientation = .horizontal
            row.spacing = 8
            startViews.append(row)
        }
        startViews.append(startNote)
        let files = page(column([editorRow, overwriteToggle, wrappingCheckbox(shredToggle), shredNote, folderToggle, recentRow]
                                + startViews, notes: [shredNote, startNote]))
        let transfersPage = page(column([busyRow, wrappingCheckbox(ejectToggle)]))
        // Voľba platí len pre heslá – pri prihlásení SSH kľúčom sa heslo nepoužije, a teda ani Touch ID.
        let confirmNote = NSTextField(wrappingLabelWithString: L("Platí pre servery s heslom. Prihlásenie SSH kľúčom sa na Touch ID nepýta a otvorené spojenie so serverom appka ešte 10 minút znova použije."))
        confirmNote.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        confirmNote.textColor = .secondaryLabelColor
        confirmNote.preferredMaxLayoutWidth = 385
        let security = page(column([savePasswordsToggle, passwordsPolicyRow(), confirmToggle, confirmNote], notes: [confirmNote]))
        let terminal = page(column([wrappingCheckbox(panesToggle), terminalButton]))
        let pages = [(general, "general", L("Všeobecné")), (looks, "looks", L("Vzhľad")),
                     (inner([(files, "files", L("Súbory")), (transfersPage, "transfers", L("Prenosy"))]), "filesTransfers", L("Súbory a prenosy")),
                     (page(backupPane.view), "backups", L("Zálohy")),
                     (security, "security", L("Bezpečnosť")), (terminal, "terminal", L("Terminál")),
                     (inner([(page(aiPane.view), "ai", L("Základ")), (ScrollPage(page(apiPane.view)), "aiapi", L("AI v appke")),
                             (page(mcpPane.view), "mcp", "MCP"), (page(whisperPane.view), "whisper", L("Prepis reči")),
                             (ScrollPage(page(translatePane.view)), "translate", L("Preklad"))]), "aiTabs", L("AI"))]
        for (view, id, label) in pages {
            let item = NSTabViewItem(identifier: id)
            item.label = label
            item.view = view
            tabs.addTabViewItem(item)
        }
        tabContents = pages.map { $0.0 }
        tabs.delegate = self
        tabs.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(tabs)
        let width = tabs.widthAnchor.constraint(equalToConstant: 460)
        let height = tabs.heightAnchor.constraint(equalToConstant: 400)
        NSLayoutConstraint.activate([
            tabs.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            tabs.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            tabs.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            tabs.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            width, height,
        ])
        tabsWidth = width
        tabsHeight = height
        aiPane.setUpLocal = { [weak self] in self?.showLocalAI() }
        fitTabs()
        // Rozbalená poznámka („Viac…“) môže kartu predĺžiť – okno sa zväčší, horný okraj ostane na mieste.
        NotificationCenter.default.addObserver(forName: CollapsibleNote.changed, object: nil, queue: .main) { [weak self] _ in
            self?.fitTabs(keepTop: true)
        }
        window.contentView = root
        window.center()
    }

    /// Zaškrtávacie políčko s dlhým textom: text vedľa neho sa zalomí na viac riadkov (namiesto „…“), klik naň prepína.
    private func wrappingCheckbox(_ box: NSButton) -> NSView {
        let label = NSTextField(wrappingLabelWithString: box.title)
        label.preferredMaxLayoutWidth = 385
        label.toolTip = box.toolTip
        label.addGestureRecognizer(NSClickGestureRecognizer(target: box, action: #selector(NSButton.performClick(_:))))
        box.title = ""
        box.setAccessibilityLabel(label.stringValue)
        let row = NSStackView(views: [box, label])
        row.orientation = .horizontal
        row.alignment = .firstBaseline
        row.spacing = 7
        return row
    }

    /// Veľkosť kariet podľa najvyššej z nich (pri zmene obsahu sa okno prispôsobí, horný okraj ostane).
    /// Šírka podľa najširšej karty (okno pri prepínaní neskáče do strán), výška podľa vybranej karty –
    /// krátke karty tak nemajú prázdne miesto po najdlhšej (AI). Horný okraj okna ostane na mieste.
    private func fitTabs(keepTop: Bool = false) {
        for holder in tabContents.compactMap({ $0 as? InnerTabsHolder }) { holder.fit() }
        let fitting = tabContents.map(\.fittingSize)
        let selected = (tabs.selectedTabViewItem?.view ?? tabContents.first)?.fittingSize.height ?? 400
        tabsWidth?.constant = (fitting.map(\.width).max() ?? 460) + 16
        tabsHeight?.constant = selected + 40
        guard keepTop, let root = window.contentView else { return }
        let top = window.frame.maxY
        root.layoutSubtreeIfNeeded()
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: root.fittingSize))
        frame.origin = NSPoint(x: window.frame.minX, y: top - frame.height)
        // Spodok okna (tlačidlá) ostane na obrazovke: keď by vyšiel pod ňu, okno sa posunie hore.
        if let visible = window.screen?.visibleFrame, frame.minY < visible.minY {
            frame.origin.y = min(visible.minY, visible.maxY - frame.height)
        }
        window.setFrame(frame, display: true, animate: window.isVisible)
    }

    func tabView(_ tabView: NSTabView, didSelect tabViewItem: NSTabViewItem?) {
        guard !tabContents.isEmpty else { return }
        fitTabs(keepTop: true)
    }

    /// Každú kartu vykreslí do <priečinok>/settings-<id>.png (ladenie rozloženia).
    static func writeSnapshots(to folder: String) {
        let controller = SettingsWindowController()
        controller.window.appearance = NSAppearance(named: .aqua)
        let root = controller.window.contentView!
        func shoot(_ id: String) {
            root.layoutSubtreeIfNeeded()
            guard let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { return }
            root.cacheDisplay(in: root.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent("settings-\(id).png"))
        }
        for item in controller.tabs.tabViewItems {
            controller.tabs.selectTabViewItem(item)
            if let holder = item.view as? InnerTabsHolder {
                for sub in holder.tabView.tabViewItems {
                    holder.tabView.selectTabViewItem(sub)
                    RunLoop.main.run(until: Date().addingTimeInterval(1.5))   // stav Ollamy a katalógy prídu z jadra
                    shoot((sub.identifier as? String) ?? "tab")
                }
            } else {
                shoot((item.identifier as? String) ?? "tab")
            }
        }
    }

    // Len pre --translate-selftest (okno sa v ňom neotvára).
    var translatePageForTest: ScrollPage? { translatePane.view.enclosingScrollView as? ScrollPage }
    func showTranslateForTest() {
        tabs.selectTabViewItem(withIdentifier: "aiTabs")
        for tabView in innerTabs where tabView.indexOfTabViewItem(withIdentifier: "translate") != NSNotFound { tabView.selectTabViewItem(withIdentifier: "translate") }
        fitTabs(keepTop: true)
    }
    func showOtherTabForTest() { tabs.selectTabViewItem(at: 0) }
    func showBackupsTabForPreview() {
        tabs.selectTabViewItem(withIdentifier: "backups")
        fitTabs()
        window.contentView?.layoutSubtreeIfNeeded()
        if let size = window.contentView?.fittingSize { window.setContentSize(size) }
    }
    func toggleGlossaryHelpForTest() {
        translatePane.glossaryHelp.isHidden.toggle()
        fitTabs(keepTop: true)
    }
    var glossaryHelpTopForTest: CGFloat? {
        translatePageForTest?.documentView.map { translatePane.glossaryHelp.convert(translatePane.glossaryHelp.bounds, to: $0).minY }
    }

    func show() {
        // „Nepýtať sa“ v otázke o vysunutí ho mohlo medzitým vypnúť.
        ejectToggle.state = Preferences.offerEjectOnLeave ? .on : .off
        quitToggle.state = Preferences.quitOnWindowClose ? .on : .off
        backupPane.refresh()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func showLocalAI() {
        apiPane.chooseLocal()
        for tabView in innerTabs where tabView.indexOfTabViewItem(withIdentifier: "aiapi") != NSNotFound { tabView.selectTabViewItem(withIdentifier: "aiapi") }
        fitTabs(keepTop: true)
    }

    func showAI(api: Bool = false, translate: Bool = false, whisper: Bool = false) {
        tabs.selectTabViewItem(withIdentifier: "aiTabs")
        for tabView in innerTabs where tabView.indexOfTabViewItem(withIdentifier: "ai") != NSNotFound {
            tabView.selectTabViewItem(withIdentifier: translate ? "translate" : whisper ? "whisper" : api || AIAPI.enabled ? "aiapi" : "ai")
        }
        show()
    }

    @objc private func shredToggled() {
        Preferences.offerOverwriteDelete = shredToggle.state == .on
    }

    @objc private func terminalTapped() {
        NSApp.activate(ignoringOtherApps: true)
        TerminalCommand.show()
    }

    @objc private func quitToggled() {
        Preferences.quitOnWindowClose = quitToggle.state == .on
    }

    @objc private func iconToggled() {
        Preferences.showMenuBarIcon = iconToggle.state == .on
        onMenuBarIconChange?()
    }

    /// Zoznam nájdených editorov, zvolený (aj vlastný) a možnosť vybrať inú aplikáciu.
    private func rebuildEditors() {
        editorChoices = Editors.installed
        if let current = Editors.current, !editorChoices.contains(current) {
            editorChoices.insert(current, at: 0)
        }
        editor.removeAllItems()
        for url in editorChoices {
            editor.addItem(withTitle: Editors.name(url))
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 16, height: 16)
            editor.lastItem?.image = icon
        }
        editor.menu?.addItem(.separator())
        editor.addItem(withTitle: L("Iná aplikácia…"))
        if let current = Editors.current, let index = editorChoices.firstIndex(of: current) {
            editor.selectItem(at: index)
        }
    }

    @objc private func editorChosen() {
        let index = editor.indexOfSelectedItem
        if index >= 0, index < editorChoices.count {
            Editors.current = editorChoices[index]
            return
        }
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.message = L("Vyberte aplikáciu, v ktorej sa majú súbory upravovať")
        panel.prompt = L("Vybrať")
        if panel.runModal() == .OK, let url = panel.url {
            Editors.current = url
        }
        rebuildEditors()
    }

    /// Farby vlastnej témy do ovládacích prvkov; upravovať sa dajú, len keď je zvolená.
    private func loadCustom() {
        let theme = Themes.custom
        let colors = [theme.backgroundColor, theme.textColor, theme.folderColor,
                      theme.selectionColor, theme.selectionTextColor, theme.secondaryColor]
        for (well, color) in zip(wells, colors) { well.color = color }
        monospaced.state = theme.monospaced ? .on : .off
        let enabled = Themes.currentID == "custom"
        wells.forEach { $0.isEnabled = enabled }
        monospaced.isEnabled = enabled
    }

    @objc private func themeChosen() {
        let id = themeIDs[max(0, themePopup.indexOfSelectedItem)]
        // Vlastné farby začínajú z témy, ktorá bola zvolená doteraz.
        if id == "custom", UserDefaults.standard.data(forKey: "themeCustom") == nil, let current = Themes.current {
            Themes.custom = current
        }
        Themes.currentID = id
        loadCustom()
    }

    @objc private func customChanged() {
        guard wells.count == 6 else { return }
        // Hlavičky a klasický vzhľad (rámik, čiary) sa dedia z témy, z ktorej vlastné farby vyšli.
        let base = Themes.custom
        Themes.custom = PaneTheme(background: wells[0].color.hexString, text: wells[1].color.hexString,
                                  folder: wells[2].color.hexString, secondary: wells[5].color.hexString,
                                  selection: wells[3].color.hexString, selectionText: wells[4].color.hexString,
                                  monospaced: monospaced.state == .on, header: base.header, classic: base.classic)
    }

    @objc private func recentLimitChosen() {
        let index = max(0, recentPopup.indexOfSelectedItem)
        Preferences.recentLimit = Preferences.recentLimitChoices[min(index, Preferences.recentLimitChoices.count - 1)]
        // Vypnuté = nepamätať si: doterajšie sa zmažú, aby neostali uložené potichu.
        if Preferences.recentLimit == 0 { Preferences.clearRecentDestinations() }
        recentClear.isEnabled = !Preferences.recentDestinations.isEmpty
    }

    @objc private func recentClearTapped() {
        Preferences.clearRecentDestinations()
        recentClear.isEnabled = false
    }

    /// Výber východzieho priečinka panela: „Naposledy otvorený“ / „Vždy tento priečinok: ~/cesta“ / „Vybrať…“.
    private func refreshStartPopup(_ side: String) {
        guard let popup = startPopups[side] else { return }
        popup.removeAllItems()
        popup.addItem(withTitle: L("Naposledy otvorený priečinok"))
        if let start = PaneHome.startFolder(side) {
            popup.addItem(withTitle: L("Vždy tento priečinok:") + " " + (start as NSString).abbreviatingWithTildeInPath)
            popup.item(at: 1)?.toolTip = start
            popup.selectItem(at: 1)
        }
        popup.menu?.addItem(.separator())
        popup.addItem(withTitle: L("Vybrať…"))
        if PaneHome.startFolder(side) == nil { popup.selectItem(at: 0) }
    }

    @objc private func startFolderChosen(_ sender: NSPopUpButton) {
        let side = sender.identifier?.rawValue ?? "left"
        let index = sender.indexOfSelectedItem
        if index == 0 {
            PaneHome.setStartFolder(side, nil)
        } else if sender.titleOfSelectedItem == L("Vybrať…") {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.allowsMultipleSelection = false
            panel.prompt = L("Vybrať")
            if let start = PaneHome.startFolder(side) { panel.directoryURL = URL(fileURLWithPath: (start as NSString).expandingTildeInPath) }
            if panel.runModal() == .OK, let url = panel.url, url.isFileURL {
                PaneHome.setStartFolder(side, url.path)
            }
        }
        refreshStartPopup(side)
    }

    @objc private func ejectToggled() {
        Preferences.offerEjectOnLeave = ejectToggle.state == .on
    }

    @objc private func overwriteToggled() {
        Preferences.askBeforeOverwrite = overwriteToggle.state == .on
    }

    // MARK: Uložené heslá – osobne bez správcu, pre celý Mac len s heslom správcu

    private func passwordsPolicyRow() -> NSView {
        let row = NSStackView(views: [machinePolicyLabel, machinePolicyButton])
        row.spacing = 8
        return row
    }

    private func updatePasswordControls() {
        let machine = PasswordPolicy.machineAllowed
        savePasswordsToggle.isEnabled = machine
        savePasswordsToggle.state = machine && PasswordPolicy.personalAllowed ? .on : .off
        machinePolicyLabel.stringValue = machine ? L("Pre všetkých používateľov tohto Macu: povolené")
                                                 : L("Pre všetkých používateľov tohto Macu: zakázané správcom")
        confirmToggle.isEnabled = machine && PasswordPolicy.personalAllowed
    }

    @objc private func savePasswordsToggled() {
        let on = savePasswordsToggle.state == .on
        PasswordPolicy.personalAllowed = on
        updatePasswordControls()
        if !on { offerDeletingPasswords() }
    }

    /// Po vypnutí: zmazať aj už uložené heslá? Len z Kľúčenky tohto používateľa.
    private func offerDeletingPasswords() {
        let alert = NSAlert()
        alert.messageText = L("Zmazať aj uložené heslá k serverom?")
        alert.informativeText = L("Zmažú sa len heslá k serverom vo vašej Kľúčenke (API kľúče k AI ostanú). Ostatní používatelia tohto Macu majú vlastné Kľúčenky – svoje uložené heslá si musí každý zmazať sám. Nech ich zmažete alebo nie, kým je ukladanie vypnuté, appka ich nepoužije.")
        alert.addButton(withTitle: L("Zmazať moje uložené heslá"))
        alert.addButton(withTitle: L("Nechať"))
        guard alert.runKeyed() == .alertFirstButtonReturn else { return }
        let count = Keychain.deleteServerPasswords()
        let done = NSAlert()
        done.messageText = L("Zmazané heslá k serverom: \(count)")
        done.addButton(withTitle: "OK")
        _ = done.runKeyed()
    }

    @objc private func machinePolicyTapped() {
        let allow = !PasswordPolicy.machineAllowed
        let alert = NSAlert()
        alert.messageText = allow ? L("Povoliť uložené heslá na tomto Macu?") : L("Zakázať uložené heslá pre všetkých používateľov tohto Macu?")
        alert.informativeText = (allow
            ? L("Používatelia si potom môžu heslá k serverom ukladať do svojich Kľúčeniek (každý si to môže sám vypnúť).")
            : L("Žiadny používateľ tohto Macu si heslo k serveru neuloží ani nepoužije z Kľúčenky – appka sa bude pýtať zakaždým. Zrušiť to môže len správca."))
            + "\n\n" + L("macOS sa opýta na heslo správcu. Nastavenie sa zapíše do \(PasswordPolicy.file).")
        alert.addButton(withTitle: allow ? L("Povoliť…") : L("Zakázať…"))
        alert.addButton(withTitle: L("Zrušiť"))
        guard alert.runKeyed() == .alertFirstButtonReturn else { return }
        // Pevný text (on/off), nič od používateľa – cez okno macOS na heslo správcu.
        let contents = PasswordPolicy.fileContents(allowed: allow).replacingOccurrences(of: "\n", with: "\\n")
        let command = "mkdir -p /etc/rsync-commander && printf '\(contents)' > \(PasswordPolicy.file) && chown root:wheel \(PasswordPolicy.file) && chmod 644 \(PasswordPolicy.file)"
        var error: NSDictionary?
        NSAppleScript(source: "do shell script \"\(command)\" with administrator privileges")?.executeAndReturnError(&error)
        updatePasswordControls()
        if error != nil || PasswordPolicy.machineAllowed != allow {
            if (error?[NSAppleScript.errorNumber] as? Int) == -128 { return }   // používateľ zrušil
            let failure = NSAlert()
            failure.alertStyle = .warning
            failure.messageText = L("Nastavenie sa nepodarilo zmeniť")
            failure.informativeText = (error?[NSAppleScript.errorMessage] as? String) ?? ""
            failure.addButton(withTitle: "OK")
            _ = failure.runKeyed()
            return
        }
        if !allow { offerDeletingPasswords() }
    }

    @objc private func confirmToggled() {
        Preferences.confirmPasswordUse = confirmToggle.state == .on
    }

    @objc private func toolsTapped() {
        Dependencies.show()
    }

    @objc private func folderToggled() {
        let wanted = folderToggle.state == .on
        FolderHandler.set(wanted) { [weak self] ok in
            guard let self else { return }
            self.folderToggle.state = FolderHandler.isDefault ? .on : .off
            if !ok {
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = L("Nastavenie sa nepodarilo zmeniť")
                alert.informativeText = L("macOS zmenu neprijal.")
                alert.addButton(withTitle: "OK")
                ModalQueue.run { _ = alert.runKeyed() }
            }
        }
    }

    @objc private func panesToggled() {
        TerminalCommand.panesByDefault = panesToggle.state == .on
    }

    @objc private func updateToggled() {
        Preferences.checkForUpdates = updateToggle.state == .on
    }

    @objc private func toolCheckToggled() {
        ToolLatest.weeklyEnabled = toolCheckToggle.state == .on
    }

    @objc private func busyChosen() {
        Preferences.whenBusy = busyChoices[max(0, busyPopup.indexOfSelectedItem)]
    }

    @objc private func appearanceChosen() {
        Preferences.appearance = appearances[max(0, appearance.indexOfSelectedItem)]
        Preferences.applyAppearance()
    }

    @objc private func languageChosen() {
        let code = codes[max(0, language.indexOfSelectedItem)]
        // Okno sa pri zmene jazyka postaví nanovo, preto až po dokončení tejto akcie.
        DispatchQueue.main.async { [onLanguageChange] in onLanguageChange?(code) }
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}
/// Táto appka namiesto Findera: „Ukázať vo Finderi“ v iných aplikáciách (globálne nastavenie NSFileViewer,
/// ktoré AppKit číta pri každom takom príkaze) a kde to macOS dovolí aj predvolená appka pre priečinky.
/// macOS 14 a novší zmenu pre priečinky odmieta (vyhradil ich Finderu); vtedy ostáva len prvá časť.
enum FolderHandler {
    private static let key = "NSFileViewer" as CFString

    static var isDefault: Bool {
        (CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String)
            == Bundle.main.bundleIdentifier
    }

    static func set(_ on: Bool, completion: @escaping (Bool) -> Void) {
        let value: CFString? = on ? Bundle.main.bundleIdentifier as CFString? : nil
        CFPreferencesSetValue(key, value, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let saved = CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let app = on ? Bundle.main.bundleURL : URL(fileURLWithPath: "/System/Library/CoreServices/Finder.app")
        // Pokus o predvolenú appku pre priečinky; jeho chyba nevadí (novšie macOS ho odmietnu).
        NSWorkspace.shared.setDefaultApplication(at: app, toOpen: .folder) { _ in
            DispatchQueue.main.async { completion(saved && isDefault == on) }
        }
    }
}
/// Obal vnútorných kariet: drží veľkosť podľa najvyššej vnútornej karty (pri „Viac…“ sa prepočíta).
final class InnerTabsHolder: NSView {
    let tabView: NSTabView
    let pages: [NSView]
    var width: NSLayoutConstraint?
    var height: NSLayoutConstraint?

    init(tabView: NSTabView, pages: [NSView]) {
        self.tabView = tabView
        self.pages = pages
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { nil }

    /// Šírka podľa najširšej vnútornej karty, výška podľa vybranej.
    func fit() {
        for case let page as ScrollPage in pages { page.fit() }
        let fitting = pages.map(\.fittingSize)
        width?.constant = (fitting.map(\.width).max() ?? 440) + 16
        height?.constant = (tabView.selectedTabViewItem?.view?.fittingSize.height ?? fitting.first?.height ?? 300) + 36
    }
}

/// Vysoká karta (Preklad: slovníky a katalóg modelov) sa posúva: okno Nastavení ostane pohodlne nízke a posuvník je stále vidno.
final class ScrollPage: NSScrollView {
    /// Najväčšia výška karty; s okrajmi, dvoma radmi kariet a titulkom má okno najviac asi 640 bodov.
    static let tallest: CGFloat = 510
    /// Toľko z okna je mimo karty (titulok, okraje, dva rady kariet).
    static let chrome: CGFloat = 130
    private let page: NSView
    private var width: NSLayoutConstraint?
    private var height: NSLayoutConstraint?

    init(_ page: NSView) {
        self.page = page
        super.init(frame: .zero)
        drawsBackground = false
        hasVerticalScroller = true
        autohidesScrollers = false
        let document = GlossaryFlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        page.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(page)
        documentView = document
        let width = widthAnchor.constraint(equalToConstant: 460), height = heightAnchor.constraint(equalToConstant: 400)
        self.width = width
        self.height = height
        NSLayoutConstraint.activate([
            width, height,
            document.topAnchor.constraint(equalTo: contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            document.widthAnchor.constraint(equalTo: contentView.widthAnchor),
            page.topAnchor.constraint(equalTo: document.topAnchor),
            page.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            page.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: document.trailingAnchor),
        ])
        fit()
    }

    required init?(coder: NSCoder) { nil }

    /// Výška karty pre obrazovku s danou viditeľnou výškou.
    static func limit(screen: CGFloat) -> CGFloat { max(260, min(tallest, screen - chrome)) }

    func fit() {
        scrollerStyle = .legacy   // systém ho vie vrátiť na „len pri posúvaní“, preto pri každom prispôsobení znova
        let size = page.fittingSize
        let screen = (window?.screen ?? NSScreen.main)?.visibleFrame.height ?? 800
        width?.constant = size.width + NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
        height?.constant = min(size.height, Self.limit(screen: screen))
    }
}
#endif
