// Len macOS: tento súbor potrebuje AppKit.
#if canImport(AppKit)
import AppKit

/// Rýchla akcia „Preložiť…“: okno s jazykom, tónom a modelom, potom jeden riadok v Prenosoch na súbor. Keď Ollama nebeží alebo
/// chýba model, ukáže sa Pomocné nástroje (Ollama a model zvlášť, s postupom); appka sama nič neinštaluje ani nesťahuje.
enum TranslateUI {
    /// Položky ponuky Rýchle akcie: „Preložiť…“ (vypnuté, kým nie je Ollama a model) a „Ako nainštalovať prekladač…“.
    static func menuState() -> (ready: Bool, suffix: String) { menuState(TranslateController.shared.statusPeek()) }

    /// Kým stav nie je známy, položka je zapnutá a zistí sa po kliknutí. Zapnutá je aj vtedy, keď Ollama nebeží, no appka ju na čas
    /// prekladu spustí sama; ak by potom chýbal model, ukáže sa návod.
    static func menuState(_ known: TranslateStatus?) -> (ready: Bool, suffix: String) {
        let ready = known == nil || known?.isReady == true || known?.autoStartable == true
        if let problem = known?.engineProblem { return (false, " " + problem) }   // pomocník sa nedá spustiť: nie je to Ollama
        return (ready, ready ? "" : " " + L("(treba Ollamu a model)"))
    }

    static func begin(paths: [String], window: NSWindow?, done: @escaping ([String]) -> Void) {
        let files = paths.filter(Translate.isTranslatable)
        guard !files.isEmpty else { return }
        let films = files.filter { Translate.source($0) == .film }
        if films.count > Translate.maxFilms {
            notice(L("Naraz sa dá preložiť najviac \(Translate.maxFilms) videí."), L("Každé video má vlastný výber titulkov. Označte menej videí."))
            return
        }
        TranslateController.shared.refresh(force: false) { status in
            // Ollamu spustíme my (a po poslednom preklade zastavíme), keď nebeží a vieme ju spustiť; bežiacu cudziu nechávame tak.
            let wantLease = Translate.autoOllama && status.engineProblem == nil && ((status.state == "not_running" && status.canStart) || status.isReady)
            func proceed(_ status: TranslateStatus, leased: Bool) {
                func abort() { if leased { OllamaKeeper.shared.release() } }
                guard status.isReady else {
                    abort()
                    showInstallHelp(status: status)
                    return
                }
                func open(_ listings: [String: TranslateController.TrackListing]) {
                    present(paths: files, status: status, listings: listings) { options in
                        guard let options else { return abort() }
                        TranslateController.shared.showWindow = { TranslateWindowController.show($0, $1) }
                        TranslateController.shared.enqueue(paths: files, options: options, holdsLease: leased, done: done)
                    }
                }
                guard !films.isEmpty else { return open([:]) }
                // Titulky filmu sa najprv zistia (mkvmerge -J); bez MKVToolNix sa ponúkne doplnenie v Pomocných nástrojoch.
                TranslateController.shared.loadTracks(paths: films) { listings in
                    if let missing = listings.values.first(where: { $0.missing }) {
                        abort()
                        notice(L("Preklad súborov"), missing.message, offerTools: true)
                        return
                    }
                    for film in films {
                        let listing = listings[film] ?? .init()
                        if !listing.tracks.contains(where: { $0.text }) {
                            let name = (film as NSString).lastPathComponent
                            abort()
                            notice(L("Preklad súborov"), listing.message.isEmpty
                                   ? L("„\(name)“ nemá žiadne textové titulky, ktoré sa dajú preložiť (obrazové titulky sa nedajú).") : listing.message)
                            return
                        }
                    }
                    open(listings)
                }
            }
            guard wantLease else { return proceed(status, leased: false) }
            let starting = status.state == "not_running" ? OllamaStartRow.show() : nil
            OllamaKeeper.shared.acquire { ok, message in
                if let starting { OllamaStartRow.hide(starting) }
                guard ok else { return notice(L("Preklad súborov"), message) }
                TranslateController.shared.refresh(force: true) { fresh in proceed(fresh, leased: true) }
            }
        }
    }

    /// Otvorí okno voľby. Volá sa aj z odpovede jadra (po spustení Ollamy, po zistení stôp), preto cez `ModalLater`:
    /// inak by okno na odpoveď o uloženom preklade čakalo donekonečna a „Preložiť“ by ostalo sivé.
    static func present(paths: [String], status: TranslateStatus, listings: [String: TranslateController.TrackListing],
                        then: @escaping (TranslateOptions?) -> Void) {
        ModalLater.run { then(TranslateDialog(paths: paths, status: status, listings: listings).run()) }
    }

    private static func notice(_ title: String, _ text: String, offerTools: Bool = false) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        if offerTools { alert.addButton(withTitle: L("Pomocné nástroje…")) }
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        ModalLater.run { if alert.runKeyed() == .alertSecondButtonReturn { Dependencies.show(selecting: "media") } }
    }

    /// „Ako nainštalovať prekladač…“: Pomocné nástroje s čerstvým stavom Ollamy a modelu.
    static func showInstallHelp(status: TranslateStatus? = nil) {
        TranslateController.shared.refresh(force: true) { fresh in
            if fresh.engineProblem != nil {   // chýba Python alebo súčasť appky: Pomocné nástroje by tvrdili, že chýba Ollama
                let alert = NSAlert()
                alert.messageText = L("Preklad súborov")
                alert.informativeText = fresh.message
                alert.addButton(withTitle: "OK")
                NSApp.activate(ignoringOtherApps: true)
                ModalLater.run { _ = alert.runKeyed() }
                return
            }
            Dependencies.show(selecting: "net")
        }
    }
}

/// Kým sa Ollama spúšťa (najviac pár desiatok sekúnd), je v Prenosoch riadok „Spúšťam Ollamu…“; potom zmizne.
enum OllamaStartRow {
    static func show() -> ShredTask {
        let task = ShredTask(title: L("Spúšťam Ollamu na čas prekladu…"), total: 100)
        task.isMedia = true
        task.isQuick = true
        task.note = L("Ollamu spúšťa appka sama; po preklade ju zastaví.")
        ShredTasks.add(task)
        return task
    }

    static func hide(_ task: ShredTask) {
        task.state = .succeeded
        ShredTasks.remove(task)
    }
}

final class TranslateDialog: NSObject {
    private let paths: [String]
    private let status: TranslateStatus
    private let alert = NSAlert()
    private let target = NSPopUpButton()
    private let source = NSPopUpButton()
    private let tone = NSPopUpButton()
    private let model = NSPopUpButton()
    private let modelNote = NSTextField(wrappingLabelWithString: "")
    /// Pod modelom: keď Ollamu spustila appka, povie to a že ju po preklade zastaví.
    private let ollamaNote = NSTextField(wrappingLabelWithString: "")
    private let languageNote = NSTextField(wrappingLabelWithString: "")
    private let glossaryField = NSTextField(labelWithString: L("Bez slovníka"))
    private let glossaryPick = NSButton(title: L("Vybrať…"), target: nil, action: nil)
    private let glossaryClear = NSButton(title: L("Zrušiť výber"), target: nil, action: nil)
    private let glossaryError = NSTextField(wrappingLabelWithString: "")
    private var glossaryPath: String?
    private var glossaryMap: NSDictionary?   // obsah z posledného overenia
    private var glossaryChecking = false
    private var confirming = false   // beží posledné overenie slovníka po stlačení „Preložiť“
    private var glossaryGeneration = 0
    private let glossaryNew = NSButton(title: L("Nový…"), target: nil, action: nil)
    private let glossaryNote = NSTextField(wrappingLabelWithString: L("Väčšinou ho netreba: bežné slová model pozná."))
    let glossaryRemember = NSButton(checkboxWithTitle: L("Používať vždy pre tento jazyk"), target: nil, action: nil)
    private var glossaryByHand = false        // vybraný alebo zrušený v tomto okne: zmena cieľového jazyka ho už nemení
    private var glossaryFromSettings = false  // predvybraný slovník jazyka: keď je zlý, preklad sa neblokuje
    private var glossaryBefore: String?       // slovník jazyka pred zaškrtnutím „Používať vždy“
    private let checkLabel = NSTextField(wrappingLabelWithString: "")
    private let resumeYes = NSButton(radioButtonWithTitle: "", target: nil, action: nil)
    private let resumeNo = NSButton(radioButtonWithTitle: L("Začať odznova"), target: nil, action: nil)
    private let resumeBox = NSStackView()
    private let areaWidth: CGFloat = 440
    /// Šírka pravého stĺpca; poznámky v ňom sa musia zalomiť na ňu, inak sa z nich ukáže len prvý riadok.
    private let columnWidth: CGFloat = 300
    private let area = NSStackView()
    private weak var grid: NSGridView?
    /// Len pre --translate-selftest: namiesto modálneho okna.
    static var testRun: ((NSAlert) -> NSApplication.ModalResponse)?
    private var connection: TranslateConnection?
    private var saved: [String: (done: Int, total: Int)] = [:]
    private var pending = 0
    private var pendingPaths: Set<String> = []   // súbory, od ktorých čakáme odpoveď pre aktuálny jazyk (každá platí raz)
    private var generation = 0   // číslo hľadania uložených prekladov; odpovede z prechádzajúceho jazyka sa zahodia
    private let partialButton = NSButton(title: L("Uložiť doterajší preklad…"), target: nil, action: nil)
    private let listings: [String: TranslateController.TrackListing]
    private var trackPopups: [String: NSPopUpButton] = [:]
    private var pickedByUser: Set<String> = []
    private let sourceNote = NSTextField(wrappingLabelWithString: "")

    init(paths: [String], status: TranslateStatus, listings: [String: TranslateController.TrackListing] = [:]) {
        self.paths = paths
        self.status = status
        self.listings = listings
        super.init()
    }

    /// Filmy v okne (poradie ako v označení).
    private var films: [String] { paths.filter { Translate.source($0) == .film } }

    /// Vybraná stopa filmu (nil, keď nie je).
    private func chosenTrack(_ path: String) -> Translate.SubtitleTrack? {
        guard let popup = trackPopups[path], let id = popup.selectedItem?.representedObject as? Int else { return nil }
        return listings[path]?.tracks.first { $0.id == id }
    }

    /// Predvolené stopy podľa zdrojového a cieľového jazyka (len tam, kde používateľ nevybral sám).
    private func refreshDefaultTracks() {
        let sourceCode = source.selectedItem?.representedObject as? String
        for path in films where !pickedByUser.contains(path) {
            guard let popup = trackPopups[path], let tracks = listings[path]?.tracks,
                  let id = Translate.defaultTrack(tracks, source: sourceCode, target: targetCode),
                  let index = popup.itemArray.firstIndex(where: { ($0.representedObject as? Int) == id }) else { continue }
            popup.selectItem(at: index)
        }
        showSourceNote()
    }

    /// Čo sa stane s filmom, PDF a obrázkom (a poznámka k ASS/SSA).
    private func showSourceNote() {
        var lines: [String] = []
        if !films.isEmpty {
            lines.append(L("Titulky vzniknú vedľa videa (Video.sk.srt), prehrávač ich načíta sám. Video sa nezmení."))
            if films.contains(where: { chosenTrack($0)?.isStyled == true }) {
                lines.append(L("ASS/SSA sa prevedie na SRT: ostane text a časy, štýly sa zahodia."))
            }
        }
        if paths.contains(where: { [.pdf, .image].contains(Translate.source($0)) }) {
            lines.append(L("Preloží sa text dokumentu; výsledok bude textový súbor."))
        }
        sourceNote.stringValue = lines.joined(separator: "\n")
        sourceNote.isHidden = lines.isEmpty
    }

    @objc private func trackChanged(_ sender: NSPopUpButton) {
        if let path = trackPopups.first(where: { $0.value === sender })?.key { pickedByUser.insert(path) }
        showSourceNote()
        findSaved()
    }

    private var targetCode: String { (target.selectedItem?.representedObject as? String) ?? "en" }

    private func small(_ field: NSTextField) {
        field.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        field.textColor = .secondaryLabelColor
        field.preferredMaxLayoutWidth = areaWidth
    }

    /// Ukáže okno; nil = zrušené.
    func run() -> TranslateOptions? {
        alert.messageText = paths.count > 1 ? L("Preložiť súbory (\(paths.count))") : L("Preložiť súbor")
        alert.informativeText = (paths.count == 1 ? (paths[0] as NSString).lastPathComponent : L("Súbory: \(paths.count)"))
            + "\n" + L("Nový súbor vznikne vedľa originálu, originál ostane. Všetko beží na tomto počítači.")
        for (code, name) in Translate.sortedLanguages() {
            for popup in [target, source] {
                popup.addItem(withTitle: "\(name) (\(code))")
                popup.lastItem?.representedObject = code
            }
        }
        source.insertItem(withTitle: L("Automaticky"), at: 0)
        source.item(at: 0)?.representedObject = nil
        source.selectItem(at: 0)
        let own = Translate.defaultTarget.isEmpty ? Lang.current : Translate.defaultTarget
        target.selectItem(at: target.itemArray.firstIndex { ($0.representedObject as? String) == (Translate.languageName(own) != nil ? own : "en") } ?? 0)
        for (title, key) in [(L("neutrálny"), ""), (L("formálny"), "formal"), (L("neformálny"), "informal")] {
            tone.addItem(withTitle: title)
            tone.lastItem?.representedObject = key
        }
        for name in status.installed { model.addItem(withTitle: name) }
        if let current = status.model, let index = model.itemTitles.firstIndex(of: current) { model.selectItem(at: index) }
        if let index = model.itemTitles.firstIndex(of: Translate.defaultModel) { model.selectItem(at: index) }
        if let index = tone.itemArray.firstIndex(where: { ($0.representedObject as? String) == Translate.defaultTone }) { tone.selectItem(at: index) }
        source.target = self
        source.action = #selector(languageChanged)
        model.target = self
        model.action = #selector(modelChanged)
        target.target = self
        target.action = #selector(targetChanged)
        small(modelNote)
        small(ollamaNote)
        ollamaNote.stringValue = OllamaKeeper.shared.runsByUs ? L("Ollamu spustila appka na čas prekladu; po preklade ju zastaví.") : ""
        ollamaNote.isHidden = ollamaNote.stringValue.isEmpty
        ollamaNote.textColor = .secondaryLabelColor
        small(languageNote)
        languageNote.textColor = .systemOrange
        let glossaryArea = makeGlossaryArea()
        small(checkLabel)
        checkLabel.stringValue = L("Kontrolujem uložený preklad…")

        resumeYes.target = self
        resumeYes.action = #selector(resumeChanged)
        resumeNo.target = self
        resumeNo.action = #selector(resumeChanged)
        resumeBox.orientation = .vertical
        resumeBox.alignment = .leading
        resumeBox.spacing = 4
        let resumeNote = NSTextField(wrappingLabelWithString: L("Pokračovanie používa pôvodné voľby (jazyky, tón, model)."))
        small(resumeNote)
        partialButton.bezelStyle = .rounded
        partialButton.controlSize = .small
        partialButton.target = self
        partialButton.action = #selector(savePartialClicked)
        for view in [resumeYes, resumeNo, resumeNote, partialButton] as [NSView] { resumeBox.addArrangedSubview(view) }
        resumeBox.isHidden = true

        func row(_ title: String, _ view: NSView) -> [NSView] {
            let label = NSTextField(labelWithString: title)
            label.alignment = .right
            return [label, view]
        }
        small(sourceNote)
        var trackRows: [[NSView]] = []
        for path in films {
            let popup = NSPopUpButton()
            popup.autoenablesItems = false
            popup.lineBreakMode = .byTruncatingTail
            for track in listings[path]?.tracks ?? [] {
                popup.addItem(withTitle: track.title)
                popup.lastItem?.representedObject = track.id
                popup.lastItem?.isEnabled = track.text
            }
            popup.target = self
            popup.action = #selector(trackChanged(_:))
            trackPopups[path] = popup
            let name = (path as NSString).lastPathComponent
            trackRows.append(row(films.count == 1 ? L("Titulky videa") : String(name.prefix(24)), popup))
        }
        let grid = NSGridView(views: [row(L("Preložiť do"), target), row(L("Z jazyka"), source)] + trackRows + [[NSGridCell.emptyContentView, sourceNote], row(L("Tón"), tone),
                                      row(L("Model"), model), [NSGridCell.emptyContentView, modelNote], [NSGridCell.emptyContentView, ollamaNote],
                                      [NSGridCell.emptyContentView, languageNote],
                                      row(L("Slovník (nepovinný)"), glossaryArea)])
        for popup in trackPopups.values { popup.widthAnchor.constraint(equalToConstant: 300).isActive = true }
        grid.rowSpacing = 8
        grid.columnSpacing = 10
        grid.column(at: 0).xPlacement = .trailing
        grid.column(at: 1).width = columnWidth
        // Pre „Kontrolujem…“ a pre voľbu pokračovania je vyhradené pevné miesto, aby sa okno po ukázaní nemuselo meniť.
        let resumeArea = NSView()
        resumeArea.translatesAutoresizingMaskIntoConstraints = false
        for view in [checkLabel, resumeBox] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            resumeArea.addSubview(view)
            view.topAnchor.constraint(equalTo: resumeArea.topAnchor).isActive = true
            view.leadingAnchor.constraint(equalTo: resumeArea.leadingAnchor).isActive = true
            view.trailingAnchor.constraint(lessThanOrEqualTo: resumeArea.trailingAnchor).isActive = true
        }
        resumeArea.heightAnchor.constraint(equalToConstant: 76).isActive = true
        resumeArea.widthAnchor.constraint(equalToConstant: areaWidth).isActive = true
        self.grid = grid
        for view in [grid, resumeArea] as [NSView] { area.addArrangedSubview(view) }
        area.orientation = .vertical
        area.alignment = .leading
        area.spacing = 10
        alert.accessoryView = area
        let translate = alert.addButton(withTitle: L("Preložiť"))
        translate.target = self
        translate.action = #selector(translateClicked)
        alert.addButton(withTitle: L("Zrušiť"))
        for note in [sourceNote, modelNote, ollamaNote, languageNote, glossaryError] { note.preferredMaxLayoutWidth = columnWidth }
        showModelNote()
        showLanguageNote()
        refreshDefaultTracks()
        applyLanguageGlossary()
        findSaved()
        fitArea()
        NSApp.activate(ignoringOtherApps: true)
        let response = Self.testRun?(alert) ?? alert.runKeyed()
        connection?.close()
        connection = nil
        guard response == .alertFirstButtonReturn, let chosen = model.titleOfSelectedItem else { return nil }
        let resuming = isResuming
        var options = TranslateOptions(target: targetCode, source: source.selectedItem?.representedObject as? String,
                                       tone: (tone.selectedItem?.representedObject as? String).flatMap { $0.isEmpty ? nil : $0 },
                                       model: chosen, glossary: resuming && paths.allSatisfy({ saved[$0] != nil }) ? nil : glossaryPath, resume: resuming, resumable: Set(saved.keys))
        if options.glossary != nil { options.glossaryEntries = glossaryMap }
        for path in films { if let track = chosenTrack(path) { options.tracks[path] = track.id } }
        return options
    }

    private var isResuming: Bool { !saved.isEmpty && resumeYes.state == .on }

    @objc private func modelChanged() {
        showModelNote()
        showLanguageNote()
        fitArea()
    }

    @objc private func languageChanged() {
        showLanguageNote()
        refreshDefaultTracks()
        fitArea()
    }

    /// Upozornenie (nič neblokuje), keď model podľa svojej dokumentácie nepodporuje zdrojový alebo cieľový jazyk.
    private func showLanguageNote() {
        languageNote.stringValue = status.languageWarning(model: model.titleOfSelectedItem,
                                                          languages: [source.selectedItem?.representedObject as? String, targetCode])
        languageNote.isHidden = languageNote.stringValue.isEmpty
    }

    /// Spojenie s jadrom pre okno (uložené preklady, slovník); vytvorí sa pri prvej potrebe.
    private func openConnection() -> TranslateConnection? {
        if let connection { return connection }
        let created = TranslateConnection()
        created?.onEvent = { [weak self] event in self?.handle(event) }
        do { try created?.launch() } catch { return nil }
        connection = created
        return created
    }

    private func handle(_ event: TranslateEvent) {
        switch event {
        case .saved(let path, let target, let done, let total, let tag):
            guard target == targetCode, tag == generation, paths.contains(path), pendingPaths.contains(path) else { return }
            pendingPaths.remove(path)
            pending = pendingPaths.count
            if done > 0 { saved[path] = (done, total) }
            showSaved()
        case .glossary(let path, _, let message, let map):
            guard glossaryChecking, path == glossaryPath else { return }
            glossaryMap = message.isEmpty ? map : nil
            glossaryChecking = false
            let confirming = self.confirming
            self.confirming = false
            if confirming, message.isEmpty, pending == 0 { return Self.finish(alert.window) }
            if !message.isEmpty {
                let name = String(((glossaryPath ?? "") as NSString).lastPathComponent.prefix(40))
                glossaryError.stringValue = glossaryFromSettings ? L("Slovník „\(name)“ sa nepoužije: \(message)") : message
                if !confirming || glossaryFromSettings { glossaryPath = nil }   // ručne vybraný sa po oprave súboru overí ďalším „Preložiť“
            }
            updateEnabled()
        default:
            break
        }
    }

    /// Riadok slovníka: názov súboru, tlačidlá a pod nimi miesto pevnej výšky pre poznámku, chybu alebo „Používať vždy“.
    func makeGlossaryArea() -> NSView {
        for field in [glossaryNote, glossaryError] {
            small(field)
            field.preferredMaxLayoutWidth = 300
        }
        glossaryError.textColor = .systemRed
        glossaryError.stringValue = ""
        glossaryField.lineBreakMode = .byTruncatingMiddle
        glossaryField.textColor = .secondaryLabelColor
        glossaryField.setContentCompressionResistancePriority(.init(1), for: .horizontal)
        for (button, action) in [(glossaryPick, #selector(pickGlossary)), (glossaryNew, #selector(newGlossary)), (glossaryClear, #selector(clearGlossary))] {
            button.bezelStyle = .rounded
            button.controlSize = .small
            button.target = self
            button.action = action
        }
        glossaryRemember.controlSize = .small
        glossaryRemember.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        glossaryRemember.target = self
        glossaryRemember.action = #selector(rememberGlossary)
        let buttons = NSStackView(views: [glossaryPick, glossaryNew, glossaryClear])
        buttons.spacing = 6
        let slot = NSView()
        for view in [glossaryNote, glossaryError, glossaryRemember] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            slot.addSubview(view)
            view.topAnchor.constraint(equalTo: slot.topAnchor).isActive = true
            view.leadingAnchor.constraint(equalTo: slot.leadingAnchor).isActive = true
            view.trailingAnchor.constraint(lessThanOrEqualTo: slot.trailingAnchor).isActive = true
        }
        let height = max(36, glossaryNote.sizeThatFits(NSSize(width: 300, height: 1000)).height)
        slot.heightAnchor.constraint(equalToConstant: height).isActive = true
        let help = GlossaryHelpView.link(target: self, action: #selector(glossaryHelpClicked))
        let area = NSStackView(views: [glossaryField, buttons, help, slot])
        area.orientation = .vertical
        area.alignment = .leading
        area.spacing = 5
        area.widthAnchor.constraint(equalToConstant: 300).isActive = true
        slot.widthAnchor.constraint(equalTo: area.widthAnchor).isActive = true
        updateGlossary()
        return area
    }

    /// Riadky mriežky bez poznámky nezaberajú miesto; keď pribudne dlhšia poznámka, otvorené okno sa zväčší (nikdy nezmenší).
    private func fitArea() {
        guard let grid, alert.accessoryView === area else { return }
        for note in [sourceNote, modelNote, ollamaNote, languageNote] {
            grid.cell(for: note)?.row?.isHidden = note.stringValue.isEmpty
            note.isHidden = note.stringValue.isEmpty
        }
        area.layoutSubtreeIfNeeded()
        let height = area.fittingSize.height
        guard area.frame.width != areaWidth || height > area.frame.height else { return }
        area.setFrameSize(NSSize(width: areaWidth, height: height))
        if alert.window.isVisible { alert.layout() }
    }

    /// Slovník zvoleného cieľového jazyka z Nastavení, kým si používateľ v okne nevybral sám.
    func applyLanguageGlossary() {
        guard !glossaryByHand else { return updateGlossary() }
        useGlossary(TranslateGlossary.path(for: targetCode), fromSettings: true)
    }

    private func useGlossary(_ path: String?, fromSettings: Bool) {
        glossaryFromSettings = fromSettings
        glossaryPath = path
        glossaryMap = nil
        glossaryError.stringValue = ""
        glossaryBefore = nil
        glossaryChecking = false
        confirming = false
        if let path, let connection = openConnection() {
            glossaryChecking = true
            connection.send(["cmd": "check_glossary", "path": path])
        }
        updateEnabled()
    }

    /// „Preložiť“: slovník sa mohol od výberu upraviť, preto sa overí znova. Zlý nechá okno otvorené a povie prečo.
    @objc func translateClicked() {
        glossaryError.stringValue = ""
        let onlyResuming = isResuming && paths.allSatisfy { saved[$0] != nil }   // pokračovanie má slovník v uloženom stave
        guard let path = glossaryPath, !onlyResuming, let connection = openConnection() else { return Self.finish(alert.window) }
        confirming = true
        glossaryChecking = true
        updateEnabled()
        connection.send(["cmd": "check_glossary", "path": path])
    }

    /// Zatvorí okno ako stlačené „Preložiť“ (v teste sa nahradí).
    static var finish: (NSWindow) -> Void = { ModalStop.stop($0, code: .alertFirstButtonReturn) }

    func chooseGlossary(_ url: URL) {
        glossaryByHand = true
        glossaryGeneration += 1
        useGlossary(url.path, fromSettings: false)
    }

    // Len pre --translate-selftest (okno sa v ňom neotvára).
    var chosenGlossary: String? { glossaryChecking ? nil : glossaryPath }
    var glossaryShown: (name: String, error: String, checking: Bool) { (glossaryField.stringValue, glossaryError.stringValue, glossaryChecking) }
    func useTargetForTest(_ code: String) {
        target.removeAllItems()
        target.addItem(withTitle: code)
        target.lastItem?.representedObject = code
        targetChanged()
    }
    func closeForTest() { connection?.close(); connection = nil }

    private func updateGlossary() {
        glossaryField.stringValue = glossaryPath.map { ($0 as NSString).lastPathComponent } ?? L("Bez slovníka")
        glossaryField.toolTip = glossaryPath
        let usable = glossaryPath != nil && !glossaryChecking
        glossaryError.isHidden = glossaryError.stringValue.isEmpty
        glossaryNote.isHidden = glossaryPath != nil || !glossaryError.isHidden
        glossaryRemember.isHidden = !usable || !glossaryError.isHidden
        glossaryRemember.state = usable && TranslateGlossary.path(for: targetCode) == glossaryPath ? .on : .off
    }

    @objc private func pickGlossary() {
        let open = NSOpenPanel()
        open.canChooseFiles = true
        open.canChooseDirectories = false
        open.message = L("Vyberte súbor so slovníkom")
        guard open.runModal() == .OK, let url = open.url else { return }
        chooseGlossary(url)
    }

    @objc func newGlossary() {
        if let url = TranslateGlossary.new(targetCode) { chooseGlossary(url) }
    }

    @objc private func glossaryHelpClicked() { GlossaryHelpView.showWindow() }

    @objc func clearGlossary() {
        glossaryByHand = true
        useGlossary(nil, fromSettings: false)
    }

    @objc private func rememberGlossary() {
        guard let path = glossaryPath else { return }
        if glossaryRemember.state == .on {
            glossaryBefore = TranslateGlossary.path(for: targetCode)
            TranslateGlossary.set(targetCode, path)
        } else {
            TranslateGlossary.set(targetCode, glossaryBefore == path ? nil : glossaryBefore)
        }
    }

    /// Poznámka ku katalógovému modelu (napr. že 4B je slabší); neznámy model nemá poznámku.
    private func showModelNote() {
        let name = model.titleOfSelectedItem
        guard let item = status.catalog.first(where: { name != nil && $0.installedAs == name }) else {
            modelNote.stringValue = ""
            return
        }
        var text = Translate.localizedNote(item.note)
        if item.id == status.recommended { text = L("odporúčaný") + " – " + text }
        modelNote.stringValue = text
    }

    @objc private func targetChanged() {
        showLanguageNote()
        refreshDefaultTracks()
        glossaryBefore = nil
        applyLanguageGlossary()
        findSaved()
    }

    /// Doterajší preklad rozpracovaných súborov ako súbory „… (sk, čiastočný).…“; stav ostáva.
    @objc private func savePartialClicked() {
        let code = targetCode
        for path in saved.keys.sorted() {
            TranslateController.shared.savePartial(path: path, target: code, track: chosenTrack(path)?.id) { _ in }
        }
    }

    @objc private func resumeChanged(_ sender: NSButton) {
        resumeYes.state = sender === resumeYes ? .on : .off
        resumeNo.state = sender === resumeYes ? .off : .on
        updateEnabled()
    }

    /// Rozpracované preklady do zvoleného jazyka sa hľadajú v jadre (hash celého zdroja môže chvíľu trvať).
    private func findSaved() {
        generation += 1
        saved = [:]
        resumeBox.isHidden = true
        let code = targetCode
        let connection = openConnection()
        guard let connection else {
            pending = 0
            showSaved()
            return
        }
        pending = paths.count
        pendingPaths = Set(paths)
        checkLabel.isHidden = false
        updateEnabled()
        for path in paths {
            var request: [String: Any] = ["cmd": "saved", "path": path, "target": code, "state_dir": Translate.stateBase, "tag": generation]
            if let track = chosenTrack(path) { request["track"] = track.id }
            connection.send(request)
        }
    }

    private func showSaved() {
        checkLabel.isHidden = pending == 0
        resumeBox.isHidden = saved.isEmpty || pending != 0
        if let only = saved.first, paths.count == 1 {
            resumeYes.title = L("Pokračovať v rozpracovanom preklade (\(only.value.done) z \(only.value.total))")
        } else {
            resumeYes.title = L("Pokračovať v rozpracovaných prekladoch (\(saved.count) súborov)")
        }
        if !saved.isEmpty { resumeYes.state = .on; resumeNo.state = .off }
        updateEnabled()
    }

    private func updateEnabled() {
        let resuming = isResuming
        for control in [source, tone, model, glossaryPick, glossaryNew, glossaryRemember] { control.isEnabled = !resuming }
        glossaryClear.isEnabled = !resuming && glossaryPath != nil
        updateGlossary()
        fitArea()
        alert.buttons.first?.isEnabled = pending == 0 && model.numberOfItems > 0 && !glossaryChecking
    }
}
#endif
