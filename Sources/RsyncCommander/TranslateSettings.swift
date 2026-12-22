// Nastavenia → AI → Preklad: stav Ollamy, nainštalované prekladové modely, odporúčanie podľa pamäte RAM, predvolený model, jazyk
// a tón (predvyplnia okno Preložiť…) a katalóg modelov s tlačidlami Stiahnuť / Zmazať… (po potvrdení, ModelDownloads) a
// „Nainštalovať Ollamu…“, keď chýba. Stav sa číta na pozadí (podproces jadra), hlavné vlákno nikdy nečaká.
#if canImport(AppKit)
import AppKit

final class TranslateSettingsPane: NSObject {
    let view = NSStackView()
    private let state = NSTextField(wrappingLabelWithString: "")
    private let models = NSTextField(wrappingLabelWithString: "")
    private let hardware = NSTextField(wrappingLabelWithString: "")
    private let modelPopup = NSPopUpButton()
    private let targetPopup = NSPopUpButton()
    private let tonePopup = NSPopUpButton()
    private let catalog = NSStackView()
    let install = NSButton(title: OllamaInstall.title, target: nil, action: nil)
    private let downloadNote = NSTextField(wrappingLabelWithString: "")
    private var installed = true
    private var observers: [NSObjectProtocol] = []
    private var actions: [ButtonAction] = []
    private var bar: (progress: NSProgressIndicator, label: NSTextField)?
    private var shownBusy: String?
    private let recheck = NSButton(title: L("Skontrolovať znova"), target: nil, action: nil)
    private let autoCheck = NSButton(checkboxWithTitle: L("Spúšťať a zastavovať Ollamu automaticky"), target: nil, action: nil)
    private let autoNote = NSTextField(wrappingLabelWithString: L("Počas prekladu beží program Ollama s modelom v pamäti; po preklade ho appka zastaví, aby nezaberal pamäť. Ollamu, ktorú ste spustili sami, appka nezastavuje."))
    private var serial = 0
    let glossaryList = NSStackView()
    private let glossaryScroll = NSScrollView()
    private var glossaryHeight: NSLayoutConstraint?
    let glossaryLanguage = NSPopUpButton()
    private var glossaryActions: [ButtonAction] = []
    let glossaryHelp = GlossaryHelpView(width: 410)
    private(set) var lastStatus: TranslateStatus?

    override init() {
        super.init()
        func heading(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
            return label
        }
        func small(_ field: NSTextField) {
            field.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            field.preferredMaxLayoutWidth = 410
        }
        for field in [state, models, hardware] { small(field) }
        models.textColor = .secondaryLabelColor
        hardware.textColor = .secondaryLabelColor
        let note = CollapsibleNote(L("Preklad súborov beží celý na tomto počítači cez program Ollama, nič sa neposiela na internet. Appka Ollamu ani modely nikdy sama neinštaluje ani nesťahuje: model stiahne alebo zmaže až po vašom kliknutí a potvrdení v katalógu nižšie. Preložiť… nájdete v menu AI a v rýchlych akciách po pravom kliku na súbor."))

        targetPopup.addItem(withTitle: L("podľa jazyka appky"))
        targetPopup.lastItem?.representedObject = ""
        for (code, name) in Translate.sortedLanguages() {
            targetPopup.addItem(withTitle: "\(name) (\(code))")
            targetPopup.lastItem?.representedObject = code
        }
        for (title, key) in [(L("neutrálny"), ""), (L("formálny"), "formal"), (L("neformálny"), "informal")] {
            tonePopup.addItem(withTitle: title)
            tonePopup.lastItem?.representedObject = key
        }
        selectStored()
        for popup in [modelPopup, targetPopup, tonePopup] {
            popup.target = self
            popup.action = #selector(changed(_:))
        }
        func row(_ title: String, _ popup: NSPopUpButton) -> NSView {
            let label = NSTextField(wrappingLabelWithString: title)   // „Idioma de destino predeterminado“ ide na dva riadky
            label.alignment = .right
            label.preferredMaxLayoutWidth = 150
            label.widthAnchor.constraint(equalToConstant: 150).isActive = true
            popup.widthAnchor.constraint(equalToConstant: 250).isActive = true
            let line = NSStackView(views: [label, popup])
            line.spacing = 8
            return line
        }
        let defaultsNote = NSTextField(wrappingLabelWithString: L("Predvolené voľby sa predvyplnia v okne Preložiť…; tam ich môžete vždy zmeniť."))
        small(defaultsNote)
        defaultsNote.textColor = .secondaryLabelColor

        autoCheck.state = Translate.autoOllama ? .on : .off
        autoCheck.target = self
        autoCheck.action = #selector(autoChanged)
        small(autoNote)
        autoNote.textColor = .secondaryLabelColor

        catalog.orientation = .vertical
        catalog.alignment = .leading
        catalog.spacing = 8

        recheck.bezelStyle = .rounded
        recheck.target = self
        recheck.action = #selector(recheckClicked)
        let site = NSButton(title: L("Otvoriť ollama.com"), target: self, action: #selector(openSite))
        site.bezelStyle = .rounded
        let guide = NSButton(title: L("Ako nainštalovať prekladač…"), target: self, action: #selector(openGuide))
        guide.bezelStyle = .rounded
        for button in [recheck, site, guide] { button.controlSize = .small }
        let firstButtons = NSStackView(views: [recheck, site])
        firstButtons.spacing = 8
        let buttons = NSStackView(views: [firstButtons, guide])
        buttons.orientation = .vertical
        buttons.alignment = .leading
        buttons.spacing = 6

        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 10
        state.stringValue = L("Zisťujem stav Ollamy…")
        install.bezelStyle = .rounded
        install.target = self
        install.action = #selector(installClicked)
        install.isHidden = true
        small(downloadNote)
        downloadNote.isHidden = true
        // Okno Preložiť… mohlo slovník jazyka zmeniť („Používať vždy pre tento jazyk“).
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            if let self, (note.object as? NSWindow) === self.view.window, self.view.window != nil { self.fillGlossaries() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: ModelDownloads.changed, object: nil, queue: .main) { [weak self] _ in self?.downloadsChanged() })
        // Po inštalácii v Termináli stačí vrátiť sa do okna: chýbajúca Ollama sa hľadá znova.
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, !self.installed, (note.object as? NSWindow) === self.view.window, self.view.window != nil else { return }
            self.refresh()
        })
        let glossaries = makeGlossarySection()
        let glossaryNote = NSTextField(wrappingLabelWithString: L("Okno Preložiť… vyberie slovník podľa cieľového jazyka. Pridaním sa doterajší slovník toho jazyka nahradí (súbor ostane)."))
        small(glossaryNote)
        glossaryNote.textColor = .secondaryLabelColor
        glossaryHelp.isHidden = true
        let helpLink = GlossaryHelpView.link(target: self, action: #selector(toggleGlossaryHelp))
        for item in [heading(L("Preklad súborov (offline)")), note, state, install, autoCheck, autoNote, models, hardware,
                     row(L("Predvolený model"), modelPopup), row(L("Predvolený cieľový jazyk"), targetPopup),
                     row(L("Predvolený tón"), tonePopup), defaultsNote, heading(L("Slovníky"))] + glossaries + [glossaryNote, helpLink, glossaryHelp, heading(L("Katalóg modelov")), catalog, downloadNote, buttons] as [NSView] {
            view.addArrangedSubview(item)
        }
        refresh()
    }

    /// Zoznam jazykov so slovníkom (najviac štyri riadky, ďalšie sa posúvajú) a riadok na pridanie.
    private func makeGlossarySection() -> [NSView] {
        glossaryList.orientation = .vertical
        glossaryList.alignment = .leading
        glossaryList.spacing = 4
        glossaryList.translatesAutoresizingMaskIntoConstraints = false
        let document = GlossaryFlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(glossaryList)
        glossaryScroll.documentView = document
        glossaryScroll.drawsBackground = false
        glossaryScroll.hasVerticalScroller = true
        glossaryScroll.autohidesScrollers = true
        let height = glossaryScroll.heightAnchor.constraint(equalToConstant: 20)
        glossaryHeight = height
        NSLayoutConstraint.activate([
            height, glossaryScroll.widthAnchor.constraint(equalToConstant: 410),
            document.topAnchor.constraint(equalTo: glossaryScroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: glossaryScroll.contentView.leadingAnchor),
            document.widthAnchor.constraint(equalTo: glossaryScroll.contentView.widthAnchor),
            glossaryList.topAnchor.constraint(equalTo: document.topAnchor),
            glossaryList.bottomAnchor.constraint(equalTo: document.bottomAnchor),
            glossaryList.leadingAnchor.constraint(equalTo: document.leadingAnchor),
        ])
        for (code, name) in Translate.sortedLanguages() {
            glossaryLanguage.addItem(withTitle: "\(name) (\(code))")
            glossaryLanguage.lastItem?.representedObject = code
        }
        let own = Translate.defaultTarget.isEmpty ? Lang.current : Translate.defaultTarget
        if let index = glossaryLanguage.itemArray.firstIndex(where: { ($0.representedObject as? String) == own }) { glossaryLanguage.selectItem(at: index) }
        glossaryLanguage.widthAnchor.constraint(equalToConstant: 190).isActive = true
        let pick = NSButton(title: L("Vybrať…"), target: self, action: #selector(pickGlossary))
        let new = NSButton(title: L("Nový…"), target: self, action: #selector(newGlossary))
        for button in [pick, new] {
            button.bezelStyle = .rounded
            button.controlSize = .small
        }
        let add = NSStackView(views: [glossaryLanguage, pick, new])
        add.spacing = 8
        fillGlossaries()
        return [glossaryScroll, add]
    }

    func fillGlossaries() {
        for old in glossaryList.arrangedSubviews { glossaryList.removeArrangedSubview(old); old.removeFromSuperview() }
        glossaryActions = []
        let map = TranslateGlossary.all
        for (code, name) in Translate.sortedLanguages() {
            guard let path = map[code] else { continue }
            let label = NSTextField(labelWithString: "\(name) – \((path as NSString).lastPathComponent)")
            label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            label.lineBreakMode = .byTruncatingMiddle
            label.toolTip = path
            label.widthAnchor.constraint(equalToConstant: 240).isActive = true
            var views: [NSView] = [label]
            for (title, action) in [(L("Upraviť"), { [weak self] in _ = self?.editGlossary(path, code: code) }),
                                    (L("Odobrať"), { [weak self] in TranslateGlossary.set(code, nil); self?.fillGlossaries() })] {
                let handler = ButtonAction(action)
                glossaryActions.append(handler)
                let button = NSButton(title: title, target: handler, action: #selector(ButtonAction.fire))
                button.bezelStyle = .rounded
                button.controlSize = .small
                views.append(button)
            }
            let line = NSStackView(views: views)
            line.spacing = 6
            glossaryList.addArrangedSubview(line)
        }
        if glossaryList.arrangedSubviews.isEmpty {
            let none = NSTextField(labelWithString: L("Žiadny jazyk zatiaľ nemá vlastný slovník."))
            none.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            none.textColor = .secondaryLabelColor
            glossaryList.addArrangedSubview(none)
        }
        glossaryList.layoutSubtreeIfNeeded()
        let rows = glossaryList.arrangedSubviews
        let shown = rows.prefix(4).reduce(CGFloat(0)) { $0 + $1.fittingSize.height } + CGFloat(max(0, min(rows.count, 4) - 1)) * glossaryList.spacing
        glossaryHeight?.constant = shown
        NotificationCenter.default.post(name: CollapsibleNote.changed, object: self)   // okno Nastavení sa prispôsobí výške
    }

    private var addCode: String { (glossaryLanguage.selectedItem?.representedObject as? String) ?? "en" }

    func addGlossary(_ url: URL, code: String) {
        TranslateGlossary.set(code, url.path)
        fillGlossaries()
    }

    @objc private func pickGlossary() {
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = false
        open.message = L("Vyberte súbor so slovníkom")
        guard open.runModal() == .OK, let url = open.url else { return }
        usePicked(url, code: addCode)
    }

    /// Vybraný súbor sa hneď prečíta: zlý sa jazyku nepriradí a povie sa, na ktorom riadku.
    func usePicked(_ url: URL, code: String) {
        let content = TranslateGlossary.read(url.path)
        // `invalid` = čo by preklad odmietol (limity): taký súbor sa jazyku nepriradí.
        let message = content.map { $0.message.isEmpty ? $0.invalid : $0.message } ?? L("Slovník sa nepodarilo prečítať.")
        guard message.isEmpty else {
            TranslateGlossary.broken(url.path, message, missing: content?.missing ?? false)
            return
        }
        addGlossary(url, code: code)
    }

    @objc func newGlossary() {
        let code = addCode
        if let url = TranslateGlossary.new(code, assigns: true) { addGlossary(url, code: code) }
    }

    func editGlossary(_ path: String, code: String) {
        if let url = TranslateGlossary.edit(path, code: code, assigns: true) { addGlossary(url, code: code) }
    }

    @objc private func toggleGlossaryHelp() {
        glossaryHelp.isHidden.toggle()
        NotificationCenter.default.post(name: CollapsibleNote.changed, object: self)
    }

    private func selectStored() {
        if let index = targetPopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == Translate.defaultTarget }) {
            targetPopup.selectItem(at: index)
        }
        if let index = tonePopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == Translate.defaultTone }) {
            tonePopup.selectItem(at: index)
        }
    }

    @objc private func changed(_ sender: NSPopUpButton) {
        let value = (sender.selectedItem?.representedObject as? String) ?? ""
        if sender === modelPopup { Translate.defaultModel = value }
        if sender === targetPopup { Translate.defaultTarget = value }
        if sender === tonePopup { Translate.defaultTone = value }
    }

    @objc private func autoChanged() {
        Translate.autoOllama = autoCheck.state == .on
        refresh()
    }

    @objc private func recheckClicked() { refresh() }
    @objc private func openSite() { NSWorkspace.shared.open(URL(string: "https://ollama.com")!) }
    @objc private func openGuide() { TranslateUI.showInstallHelp() }

    /// Stav Ollamy sa zisťuje v podprocese jadra (odpoveď príde na hlavnom vlákne); okno medzitým ostáva živé.
    func refresh() {
        serial += 1
        let mine = serial
        recheck.isEnabled = false
        TranslateController.shared.refresh(force: true) { [weak self] status in
            guard let self, mine == self.serial else { return }
            self.recheck.isEnabled = true
            DispatchQueue.global(qos: .utility).async {
                let program = Dependencies.firstExecutable(["ollama"]) != nil || FileManager.default.fileExists(atPath: "/Applications/Ollama.app")
                DispatchQueue.main.async { if mine == self.serial { self.fill(status, program: program) } }
            }
        }
    }

    func fill(_ status: TranslateStatus, program: Bool) {
        lastStatus = status
        installed = program || status.state != "not_running" || status.engineProblem != nil
        install.isHidden = installed
        if let problem = status.engineProblem {
            state.stringValue = status.message.isEmpty ? problem : status.message
        } else if status.state != "not_running" {
            state.stringValue = OllamaKeeper.shared.runsByUs ? "Ollama: " + L("beží (spustila ju appka, po preklade sa zastaví)") : L("Ollama: beží")
        } else if program && Translate.autoOllama && status.canStart {
            state.stringValue = "Ollama: " + L("nebeží – appka ju spustí sama na čas prekladu")
        } else {
            state.stringValue = program ? L("Ollama: nebeží (je nainštalovaná – spustite ju)") : L("Ollama: nie je nainštalovaná")
        }
        let installedList = status.installed.isEmpty ? L("žiadne") : status.installed.prefix(12).joined(separator: ", ")
        models.stringValue = L("Nainštalované modely: \(installedList)")
        hardware.stringValue = status.hardwareLine
        let wanted = Translate.defaultModel
        modelPopup.removeAllItems()
        modelPopup.addItem(withTitle: L("Automaticky (najlepší nainštalovaný)"))
        modelPopup.lastItem?.representedObject = ""
        for name in status.installed {
            modelPopup.addItem(withTitle: name)
            modelPopup.lastItem?.representedObject = name
        }
        if !wanted.isEmpty, !status.installed.contains(wanted) {
            modelPopup.addItem(withTitle: wanted + " (" + L("nenainštalovaný") + ")")   // voľba sa nestratí, kým je Ollama vypnutá
            modelPopup.lastItem?.representedObject = wanted
        }
        if let index = modelPopup.itemArray.firstIndex(where: { ($0.representedObject as? String) == wanted }) { modelPopup.selectItem(at: index) }
        fillCatalog(status)
        NotificationCenter.default.post(name: CollapsibleNote.changed, object: self)   // karta so stavom a katalógom narástla
    }

    private func fillCatalog(_ status: TranslateStatus) {
        for old in catalog.arrangedSubviews { catalog.removeArrangedSubview(old); old.removeFromSuperview() }
        actions = []
        bar = nil
        let downloads = ModelDownloads.shared
        shownBusy = downloads.current.map { "pull " + $0.model + ($0.cancelling ? " stop" : "") } ?? downloads.removing.map { "remove " + $0 }
        for item in status.catalog { catalog.addArrangedSubview(catalogRow(item, status)) }
        downloadNote.isHidden = downloads.message == nil
        downloadNote.stringValue = downloads.message?.text ?? ""
        downloadNote.textColor = downloads.message?.isError == true ? .systemRed : .secondaryLabelColor
        showProgress()
    }

    /// Zmena sťahovania: kým beží to isté, mení sa len pruh; inak sa katalóg postaví znova.
    private func downloadsChanged() {
        let downloads = ModelDownloads.shared
        let busy = downloads.current.map { "pull " + $0.model + ($0.cancelling ? " stop" : "") } ?? downloads.removing.map { "remove " + $0 }
        if busy != shownBusy {
            if let lastStatus { fillCatalog(lastStatus) }
            if !downloads.isBusy { refresh() }
        } else {
            showProgress()
        }
    }

    private func showProgress() {
        guard let bar, let current = ModelDownloads.shared.current else { return }
        bar.progress.doubleValue = Double(current.percent)
        bar.label.stringValue = current.cancelling ? L("Ruším…")
            : current.total > 0 ? "\(current.percent) % · " + L("\(Translate.size(current.done)) z \(Translate.size(current.total))") : L("Pripravujem…")
    }

    private func catalogRow(_ item: TranslateStatus.CatalogItem, _ status: TranslateStatus) -> NSView {
        var title = item.label
        if item.id == status.recommended { title += "  · " + L("odporúčaný pre tento počítač") }
        let head = NSTextField(wrappingLabelWithString: title)
        head.preferredMaxLayoutWidth = 270
        head.font = NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize)
        let disk = Translate.size(item.disk), ram = Translate.size(item.ram)
        var facts = [L("na disku \(disk) · pamäť RAM od \(ram)"),
                     item.languages == "all" ? L("Jazyky: všetky z ponuky")
                        : item.languages == "list" ? L("Jazyky:") + " " + item.languageList.joined(separator: ", ")
                        : L("Jazyky: nie sú známe (preklad sa nezakazuje)")]
        if !item.note.isEmpty { facts.append(Translate.localizedNote(item.note)) }
        let info = NSTextField(wrappingLabelWithString: facts.joined(separator: "\n"))
        info.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        info.textColor = .secondaryLabelColor
        info.preferredMaxLayoutWidth = 270
        let texts = NSStackView(views: [head, info])
        texts.orientation = .vertical
        texts.alignment = .leading
        texts.spacing = 2
        texts.widthAnchor.constraint(equalToConstant: 275).isActive = true
        // Tlačidlá ako pri modeloch na prepis reči: Stiahnuť (veľkosť) / Nainštalovaný + Zmazať… / priebeh so Zrušiť.
        let downloads = ModelDownloads.shared
        let side = NSStackView()
        side.orientation = .vertical
        side.alignment = .trailing
        side.spacing = 4
        if let current = downloads.current, current.model == item.pullName {
            let progress = NSProgressIndicator()
            progress.isIndeterminate = false
            progress.maxValue = 100
            progress.widthAnchor.constraint(equalToConstant: 120).isActive = true
            let label = NSTextField(labelWithString: "")
            label.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
            label.textColor = .secondaryLabelColor
            bar = (progress, label)
            let cancel = button(L("Zrušiť")) { downloads.cancel() }
            cancel.isEnabled = !current.cancelling
            for view in [progress, label, cancel] as [NSView] { side.addArrangedSubview(view) }
        } else if item.installedAs != nil {
            let mark = NSTextField(labelWithString: "✓ " + L("Nainštalovaný"))
            mark.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            let remove = button(downloads.removing == item.installedAs ? L("Mažem…") : L("Zmazať…")) { downloads.remove(item) }
            remove.isEnabled = !downloads.isBusy && status.engineProblem == nil
            side.addArrangedSubview(mark)
            side.addArrangedSubview(remove)
        } else if item.pullName != nil {
            let get = button(L("Stiahnuť (\(Translate.size(item.disk)))")) { downloads.download(item, free: status.free) }
            get.isEnabled = !downloads.isBusy && installed && status.engineProblem == nil
            if !installed { get.toolTip = L("Najprv nainštalujte Ollamu.") }
            side.addArrangedSubview(get)
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let line = NSStackView(views: [texts, spacer, side])
        line.alignment = .top
        line.spacing = 6
        line.widthAnchor.constraint(equalToConstant: 410).isActive = true
        if let name = item.pullName { texts.toolTip = "ollama pull " + name }
        return line
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> NSButton {
        let handler = ButtonAction(action)
        actions.append(handler)
        let button = NSButton(title: title, target: handler, action: #selector(ButtonAction.fire))
        button.bezelStyle = .rounded
        button.controlSize = .small
        return button
    }

    @objc private func installClicked() { OllamaInstall.run() }
}

final class GlossaryFlippedView: NSView {
    override var isFlipped: Bool { true }
}
#endif
