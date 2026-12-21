// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Prehľad pomocných nástrojov, na ktorých stoja funkcie appky: čo je nainštalované, na čo to je
/// a ako doplniť, čo chýba. Otvára sa z menu a z Nastavení; pri prvom spustení sa ukáže sám,
/// ak niečo odporúčané chýba.
enum Dependencies {
    struct Tool {
        let name: String
        let purpose: String
        /// Cesta alebo verzia, ak je nástroj nájdený.
        let found: String?
        /// Poznámka k nájdenému nástroju, ktorý nestačí (napr. starý rsync).
        let warning: String?
        /// Príkaz alebo adresa, ako nástroj doplniť.
        let hint: String
        /// Skutočná cesta k programu (kvôli verzii a správcovi balíkov); nil, ak sa nezisťuje.
        var path: String? = nil
        /// Nainštalovaná verzia, ak sa dala zistiť.
        var version: [Int] = []
        var manager: ToolUpdates.Manager = .manual
        /// Stabilné id riadka pre okno Funkcie a doplnky, keď je názov preložený („model:translate“).
        var key: String? = nil
        /// id nástroja pre vlastnú cestu (ToolPaths); nil = riadok vlastnú cestu nemá.
        var toolID: String? = nil
        /// Vlastná cesta: použitá cesta a dôvod, prečo nastavená cesta neplatí.
        var custom: (path: String?, reason: String?) = (nil, nil)
        var id: String { key ?? name }
        var isFine: Bool { found != nil && warning == nil }
    }

    static func firstExecutable(_ names: [String]) -> String? {
        for name in names { if let own = ToolPaths.customForName(name) { return own } }   // vlastná cesta z Pomocných nástrojov
        for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin", "/bin"] {
            for name in names where FileManager.default.isExecutableFile(atPath: dir + "/" + name) { return dir + "/" + name }
        }
        return nil
    }

    /// Pozor: blokuje, kým sa neprečítajú verzie (každá najviac pár sekúnd). Z hlavného vlákna ho nevolať –
    /// tam `show()` a `checkAtFirstLaunch()` zisťujú verzie na pozadí.
    static func tools() -> [Tool] {
        enrich(baseTools())
    }

    /// Nástroje s verziami: verzie sa čítajú na pozadí, výsledok príde na hlavné vlákno.
    static func toolsInBackground(base: [Tool]? = nil, completion: @escaping ([Tool]) -> Void) {
        let start = base
        DispatchQueue.global(qos: .userInitiated).async {
            let result = enrich(start ?? baseTools())
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Doplní verzie (súbežne, každá s časovým limitom), správcu balíkov a upozornenie „príliš stará“.
    private static func enrich(_ base: [Tool]) -> [Tool] {
        var result = base
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: base.count) { index in
            let tool = base[index]
            guard let spec = ToolUpdates.spec(named: tool.name), let path = tool.path else { return }
            let version = ToolUpdates.installedVersion(spec, path: path)
            var updated = tool
            updated.version = version
            updated.manager = ToolUpdates.detectManager(path: path, spec: spec)
            // Zabudované minimum je dolná hranica; podpísaný manifest vydania ho môže len zvýšiť.
            let merged = ToolMinimums.effective(toolName: tool.name, builtin: spec.minimum)
            if updated.warning == nil, ToolUpdates.isTooOld(version, minimum: merged.minimum) {
                let need = ToolUpdates.format(merged.minimum ?? [])
                let why = merged.entry.map { ToolMinimums.reason($0) } ?? (spec.reason != nil ? L("staré verzie majú známe diery v -dSAFER (appka s nimi nepracuje)") : "")
                updated = Tool(name: tool.name, purpose: tool.purpose, found: tool.found,
                               warning: L("príliš stará verzia \(ToolUpdates.format(version)) (treba \(need) alebo novšiu)") + (why.isEmpty ? "" : " – " + why),
                               hint: tool.hint, path: path, version: version, manager: updated.manager, key: tool.key)
                updated.toolID = tool.toolID
                updated.custom = tool.custom
            }
            lock.lock(); result[index] = updated; lock.unlock()
        }
        return result
    }

    /// Id riadkov tabuľky (pre kontrolu zhody so skupinami v okne Funkcie a doplnky; nič sa nespúšťa, len čítajú sa názvy).
    static func rowIDs() -> [String] { baseTools().map { $0.id } }

    /// Riadok → id nástroja pre vlastnú cestu (rovnaké ako v okne Qt); rsync, ssh, tar a Homebrew vlastnú cestu nemajú.
    static let rowToolIDs = ["7-Zip": "7z", "LibreOffice": "soffice", "Ghostscript": "gs", "qpdf": "qpdf", "whisper.cpp": "whisper-cli",
                             "ffmpeg": "ffmpeg", "MKVToolNix": "mkvmerge", "Ollama": "ollama", "rclone": "rclone"]

    /// Doplní riadkom id nástroja a stav jeho vlastnej cesty.
    static func annotate(_ list: [Tool]) -> [Tool] {
        list.map { tool in
            var result = tool
            if let id = rowToolIDs[tool.name], tool.key == nil {
                result.toolID = id
                result.custom = ToolPaths.status(id)
            }
            return result
        }
    }

    /// Riadok o vlastnej ceste pod nástrojom: platná, alebo neplatná s tým, čo sa používa namiesto nej.
    static func customLine(_ tool: Tool) -> String? {
        if let path = tool.custom.path { return L("vlastná cesta: \(path)") }
        guard let reason = tool.custom.reason else { return nil }
        let instead = tool.found.map { L("používa sa \($0)") } ?? L("nenašlo sa")
        return L("vlastná cesta neplatí: \(reason)") + " – " + instead
    }

    /// Uloží (alebo pri nil zruší) vlastnú cestu; vráti dôvod odmietnutia (nič sa neuloží), inak nil.
    static func applyPath(toolID: String, path: String?) -> String? {
        let result = ToolPaths.changed(tool: toolID, path: path)
        guard let json = result.json else { return result.reason ?? L("neznámy nástroj") }
        ToolPaths.save(json)
        return nil
    }

    static func baseTools() -> [Tool] {
        annotate(baseToolsRaw())
    }

    private static func baseToolsRaw() -> [Tool] {
        let rsync = RsyncTool.current
        let brew = firstExecutable(["brew"])
        return [
            Tool(name: "rsync", purpose: L("kopírovanie, presun, zrkadlenie a overenie – jadro appky"),
                 found: "\(rsync.version) – \(rsync.path)",
                 warning: rsync.isModern ? nil : L("vstavaný v macOS: funguje s obmedzeniami, odporúča sa 3.1 alebo novší"),
                 hint: "brew install rsync", path: rsync.path),
            Tool(name: "ssh", purpose: L("pripojenie na servery (SSH / SFTP)"),
                 found: firstExecutable(["ssh"]), warning: nil, hint: L("súčasť macOS")),
            Tool(name: "tar", purpose: L("archívy ako priečinky: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm"),
                 found: Archives.tarPath,
                 warning: nil, hint: L("súčasť macOS")),
            Tool(name: "7-Zip", purpose: L("archívy arj a tie 7z a rar, ktoré tar neprečíta"),
                 found: Archives.sevenZipPath, warning: nil, hint: "brew install sevenzip", path: Archives.sevenZipPath),
            Tool(name: "LibreOffice", purpose: L("dokumenty (docx, xlsx, pptx, odt…) v rýchlej akcii Vytvoriť PDF"),
                 found: QuickActions.officeTool(), warning: nil, hint: "brew install --cask libreoffice", path: QuickActions.officeTool()),
            Tool(name: "Ghostscript", purpose: L("zmenšenie PDF v rýchlej akcii PDF (licencia AGPL; appka ho len volá, nepribaľuje)"),
                 found: PDFTools.ghostscript(), warning: nil, hint: "brew install ghostscript", path: PDFTools.ghostscript()),
            Tool(name: "qpdf", purpose: L("zamknutie PDF silným šifrovaním AES-256 (bez neho sa použije slabšie RC4 128-bit)"),
                 found: PDFTools.qpdf(), warning: nil, hint: "brew install qpdf", path: PDFTools.qpdf()),
            // Len či je whisper nainštalovaný; modely sa spravujú v Nastavenia → AI → Prepis reči.
            Tool(name: "whisper.cpp", purpose: L("rýchla akcia Prepísať reč na text (lokálne, nič sa neposiela)"),
                 found: Whisper.tool("whisper-cli") ?? Whisper.tool("whisper-cpp") ?? Whisper.tool("whisper"),
                 warning: Whisper.modelWarning ?? ((Whisper.tool("whisper-cli") ?? Whisper.tool("whisper-cpp")) != nil && Whisper.model() == nil
                    ? L("chýba model – stiahnite ho v Nastavenia → AI → Prepis reči") : nil),
                 hint: L("brew install whisper-cpp – modely sa spravujú v Nastavenia → AI → Prepis reči")),
            Tool(name: "ffmpeg", purpose: L("prevod zvuku a videa pre Prepísať reč na text"),
                 found: Whisper.tool("ffmpeg"), warning: nil, hint: "brew install ffmpeg", path: Whisper.tool("ffmpeg")),
            Tool(name: "MKVToolNix", purpose: L("rýchla akcia Zvukové stopy a titulky… (GPL, appka ho nepribaľuje, iba volá)"),
                 found: MKV.tool("mkvmerge").flatMap { _ in MKV.tool("mkvextract") }, warning: nil, hint: "brew install mkvtoolnix",
                 path: MKV.tool("mkvmerge")),
            // Ollama a model sú dve veci: program (appka ho nepribaľuje ani neinštaluje) a prekladový model.
            translateOllamaTool(brew: brew),
            translateModelTool(),
            cloudTool(brew: brew),
            Tool(name: "Homebrew", purpose: L("inštalácia chýbajúcich nástrojov príkazom brew"),
                 found: brew, warning: nil, hint: "https://brew.sh"),
        ]
    }

    private static func translateOllamaTool(brew: String?) -> Tool {
        let purpose = L("program, v ktorom beží prekladový model (rýchla akcia Preložiť…; všetko ostáva na tomto počítači)")
        let program = firstExecutable(["ollama"]) ?? (FileManager.default.fileExists(atPath: "/Applications/Ollama.app") ? "/Applications/Ollama.app" : nil)
        let auto = Translate.autoOllama
        // Pri automatickom spúšťaní netreba radiť „spustite ju sami“.
        let hint = (brew != nil ? "brew install ollama" : "https://ollama.com") + (auto ? "" : " · " + L("potom ho spustite: ollama serve (alebo aplikácia Ollama)"))
        guard let status = TranslateController.shared.statusPeek() else {
            return Tool(name: "Ollama", purpose: purpose, found: L("zisťujem…"), warning: nil, hint: hint)   // zistí sa na pozadí
        }
        return ollamaTool(status: status, program: program, hint: hint, purpose: purpose, auto: auto, byApp: OllamaKeeper.shared.runsByUs)
    }

    /// Stav Ollamy v Pomocných nástrojoch: beží (cudzia / spustená appkou), alebo nebeží – a keď ju appka vie spustiť sama, nie je to
    /// upozornenie.
    static func ollamaTool(status: TranslateStatus, program: String?, hint: String, purpose: String, auto: Bool, byApp: Bool) -> Tool {
        let running = status.state != "not_running"
        let selfStarting = auto && status.canStart && !running
        let stateText = running ? (byApp ? L("beží (spustila ju appka, po preklade sa zastaví)") : L("beží"))
            : (selfStarting ? L("nebeží – appka ju spustí sama na čas prekladu") : L("nebeží"))
        let found: String? = program.map { $0 + " · " + stateText } ?? (running ? L("beží na tomto počítači") : nil)
        return Tool(name: "Ollama", purpose: purpose, found: found,
                    warning: found != nil && !running && !selfStarting ? L("nebeží – spustite ju: ollama serve") : nil, hint: hint)
    }

    /// rclone (cloudové úložisko): voliteľný program, appka ho nepribaľuje. Stav sa zisťuje na pozadí cez jadro.
    private static func cloudTool(brew: String?) -> Tool {
        let purpose = L("cloudové úložisko (S3, OneDrive, Dropbox, Google Drive, Proton Drive; licencia MIT, appka ho nepribaľuje)")
        let hint = brew != nil ? "brew install rclone" : "https://rclone.org/downloads/"
        guard let status = CloudController.shared.statusPeek() else {
            return Tool(name: "rclone", purpose: purpose, found: L("zisťujem…"), warning: nil, hint: hint)
        }
        guard status.found, let path = status.path else {
            return Tool(name: "rclone", purpose: purpose, found: nil, warning: nil, hint: hint)
        }
        let warning: String? = status.untrusted ? L("nedôveryhodný (musí patriť vám alebo správcovi a nesmie byť zapisovateľný pre iných)")
            : status.tooOld ? L("príliš starý (treba aspoň \(status.minimum))") : nil
        return Tool(name: "rclone", purpose: purpose, found: path + (status.version.map { " · " + $0 } ?? ""), warning: warning, hint: hint, path: path)
    }

    private static func translateModelTool() -> Tool {
        let name = L("Prekladový model")
        guard let status = TranslateController.shared.statusPeek() else {
            return Tool(name: name, purpose: L("preklad súborov bez internetu; zisťujem…"), found: L("zisťujem…"), warning: nil, hint: "", key: "model:translate")
        }
        let models = status.catalogModels
        let found = models.isEmpty ? (status.installed.isEmpty ? nil : status.installed.prefix(3).joined(separator: ", "))
            : models.compactMap { $0.installedAs }.joined(separator: ", ")
        let weak = models.count == 1 && models[0].tier == "lowest" ? Translate.localizedNote(models[0].note) : nil
        return Tool(name: name, purpose: L("preklad súborov bez internetu; \(status.hardwareLine)"), found: found, warning: weak,
                    hint: "ollama pull " + status.pullName, key: "model:translate")
    }

    /// Stav otvoreného okna Pomocné nástroje (trieda, aby sa dal zachytiť do zatvorení bez premenných).
    private final class ToolsWindow {
        let alert = NSAlert()
        var base: [Tool]
        var handlers: [NSObject] = []
        var latest = ToolLatest.stored   // posledný uložený výsledok kontroly novších verzií (potichu v riadkoch)
        var checking = false
        var current: [Tool]
        var closed = false
        init(base: [Tool]) { self.base = base; current = base }

        func fill(_ list: [Tool], pending: Bool) {
            alert.informativeText = !pending && list.allSatisfy { $0.isFine }
                ? L("Všetko, čo appka vie využiť, je nainštalované.")
                : L("Appka funguje aj bez označených nástrojov, len niektoré funkcie budú obmedzené. Príkazy spustite v Termináli a potom dajte Skontrolovať znova.")
            let built = Dependencies.grid(for: list, pending: pending, latest: latest, checking: checking, onCheck: { [weak self] in self?.startCheck() },
                                          onPath: { [weak self] tool, path in self?.changePath(tool, path) })
            handlers = built.handlers
            alert.accessoryView = built.view
        }

        /// „Vybrať cestu…“ / „Vrátiť predvolené“ v riadku: overí sa hneď, neplatná cesta sa neuloží a ukáže sa dôvod; inak sa zoznam obnoví.
        func changePath(_ tool: Tool, _ path: String?) {
            guard let id = tool.toolID else { return }
            if let reason = Dependencies.applyPath(toolID: id, path: path) {
                let problem = NSAlert()
                problem.messageText = L("Vybrať cestu…")
                problem.informativeText = reason
                problem.runModal()
                return
            }
            let fresh = Dependencies.baseTools()
            base = fresh
            current = fresh
            fill(fresh, pending: true)
            alert.layout()
            Dependencies.toolsInBackground(base: fresh) { [self] list in
                guard !closed else { return }
                current = list
                fill(list, pending: false)
                alert.layout()
            }
        }

        /// Tlačidlo „Skontrolovať novšie verzie“: na pozadí sa opýta Homebrew a výsledok sa potichu pripíše pod nástroje.
        func startCheck() {
            guard !checking, !closed else { return }
            checking = true
            fill(current, pending: false)
            alert.layout()
            let entries = current.compactMap { tool -> (name: String, manager: ToolUpdates.Manager)? in
                tool.path != nil && !tool.version.isEmpty && ToolUpdates.spec(named: tool.name) != nil ? (tool.name, tool.manager) : nil
            }
            let installed = Dictionary(current.filter { !$0.version.isEmpty }.map { ($0.name, ToolUpdates.format($0.version)) }, uniquingKeysWith: { first, _ in first })
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                let results = ToolLatest.check(entries: entries, brew: RsyncInstaller.brewPath)
                DispatchQueue.main.async { [self] in
                    ToolLatest.store(results, installed: installed)
                    latest = ToolLatest.stored
                    // Tlačidlo je výslovná žiadosť používateľa: obnoví sa aj podpísaný zoznam najnižších verzií.
                    ToolMinimums.refreshIfNeeded(force: true, allowed: true) { [self] changed in
                        checking = false
                        guard !closed else { return }
                        if changed {
                            Dependencies.toolsInBackground(base: base) { [self] list in
                                guard !closed else { return }
                                current = list
                                fill(list, pending: false)
                                alert.layout()
                            }
                        } else {
                            fill(current, pending: false)
                            alert.layout()
                        }
                    }
                }
            }
        }
    }

    /// Okno s prehľadom. Zobrazí sa hneď; verzie a správca balíkov sa dočítajú na pozadí a riadky sa doplnia.
    /// „Skontrolovať znova“ ho otvorí nanovo s čerstvým stavom (Ollama a model sa najprv zistia nanovo).
    static func show() {
        _ = TranslateController.shared.statusPeek()   // stav Ollamy sa obnoví na pozadí
        _ = CloudController.shared.statusPeek()       // rclone sa zistí na pozadí
        let base = baseTools()
        let window = ToolsWindow(base: base)
        let alert = window.alert
        alert.messageText = L("Pomocné nástroje")
        window.fill(base, pending: true)
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: L("Skontrolovať znova"))
        alert.addButton(withTitle: L("Funkcie a doplnky…"))
        NSApp.activate(ignoringOtherApps: true)
        toolsInBackground(base: base) { list in
            guard !window.closed else { return }
            window.current = list
            window.fill(list, pending: false)
            alert.layout()
        }
        let answer = alert.runKeyed()
        window.closed = true
        withExtendedLifetime(window.handlers) {}
        if answer == .alertThirdButtonReturn {
            Features.show()
        } else if answer == .alertSecondButtonReturn {
            // Ollama a model sa zisťujú podprocesom: najprv čerstvý stav, potom nové okno.
            TranslateController.shared.refresh(force: true) { _ in
                CloudController.shared.refresh(force: true) { _ in show() }
            }
        }
    }

    static func grid(for list: [Tool], pending: Bool, latest: (checked: Date?, results: [String: ToolLatest.Result], installed: [String: String]),
                             checking: Bool, onCheck: @escaping () -> Void, onPath: @escaping (Tool, String?) -> Void = { _, _ in }) -> (view: NSView, handlers: [NSObject]) {
        func label(_ text: String, small: Bool = false, bold: Bool = false, selectable: Bool = false) -> NSTextField {
            let field = NSTextField(wrappingLabelWithString: text)
            field.font = bold ? NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
                : NSFont.systemFont(ofSize: small ? NSFont.smallSystemFontSize : NSFont.systemFontSize)
            if small { field.textColor = .secondaryLabelColor }
            field.isSelectable = selectable
            // Zalomenie na šírku stĺpca už pri meraní, inak by okno vyšlo nižšie a spodok by sa odrezal.
            field.preferredMaxLayoutWidth = 420
            return field
        }
        var rows: [[NSView]] = []
        var handlers: [NSObject] = []
        for tool in list {
            let mark = NSImageView()
            let symbol = tool.isFine ? "checkmark.circle.fill" : (tool.found == nil ? "xmark.circle.fill" : "exclamationmark.triangle.fill")
            mark.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tool.isFine ? L("nainštalované") : L("chýba"))
            mark.contentTintColor = tool.isFine ? .systemGreen : (tool.found == nil ? .systemRed : .systemOrange)
            let state: String
            if let found = tool.found {
                state = tool.warning.map { found + "\n" + $0 + "\n" + tool.hint } ?? found
            } else {
                state = L("chýba") + " – " + tool.hint
            }
            var views: [NSView] = [label(tool.name, bold: true), label(tool.purpose, small: true),
                         label(state, small: tool.isFine, selectable: true)]
            if !tool.version.isEmpty { views.insert(label(L("Verzia") + " " + ToolUpdates.format(tool.version), small: true), at: 2) }
            else if pending, tool.path != nil, ToolUpdates.spec(named: tool.name) != nil {
                views.insert(label(L("zisťujem verziu…"), small: true), at: 2)
            }
            if !pending, tool.found != nil, !tool.version.isEmpty, latest.checked != nil, let spec = ToolUpdates.spec(named: tool.name) {
                // Tichý riadok po kontrole novších verzií: nič sa nevyskakuje, len sa pripíše pod nástroj.
                let found = ToolLatest.visible(latest.results, installedThen: latest.installed, name: tool.name, installedNow: ToolUpdates.format(tool.version))
                switch found.kind {
                case .newer: views.append(label(L("Je novšia verzia \(found.version)"), bold: true))
                case .current: views.append(label(L("Podľa Homebrew je aktuálna"), small: true))
                case .unknown:
                    if tool.manager == .manual, spec.downloadURL.hasPrefix("https://") {
                        views.append(label(L("Novšia verzia: nedá sa zistiť (nainštalované ručne) –"), small: true))
                        let link = NSTextField(labelWithAttributedString: NSAttributedString(string: spec.downloadURL, attributes: [
                            .link: URL(string: spec.downloadURL) as Any, .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)]))
                        link.allowsEditingTextAttributes = true
                        link.isSelectable = true
                        views.append(link)
                    } else {
                        views.append(label(L("Novšia verzia: nedá sa zistiť"), small: true))
                    }
                }
            }
            if let line = customLine(tool) {
                let field = label(line, small: true)
                field.lineBreakMode = .byTruncatingMiddle   // dlhá cesta sa skráti uprostred, celá je v bublinovej nápovede
                field.maximumNumberOfLines = 1
                field.toolTip = line
                views.append(field)
                if tool.custom.path != nil { views.append(label(L("vlastná cesta – aktualizujte si ho sami"), small: true)) }
            }
            var buttons: [NSView] = []
            if !pending, tool.found != nil, tool.custom.path == nil, let spec = ToolUpdates.spec(named: tool.name) {
                let handler = UpdateButtonHandler(tool: tool, spec: spec)
                handlers.append(handler)
                let button: NSButton
                switch tool.manager {
                case .manual:
                    button = NSButton(title: L("Otvoriť stránku"), target: handler, action: #selector(UpdateButtonHandler.openPage))
                default:
                    button = NSButton(title: L("Aktualizovať"), target: handler, action: #selector(UpdateButtonHandler.update))
                }
                button.bezelStyle = .rounded
                button.controlSize = .small
                buttons.append(button)
            }
            if !pending, tool.toolID != nil {
                let handler = PathButtonHandler(tool: tool, onPath: onPath)
                handlers.append(handler)
                let pick = NSButton(title: L("Vybrať cestu…"), target: handler, action: #selector(PathButtonHandler.choose))
                pick.bezelStyle = .rounded
                pick.controlSize = .small
                buttons.append(pick)
                if tool.custom.path != nil || tool.custom.reason != nil {
                    let reset = NSButton(title: L("Vrátiť predvolené"), target: handler, action: #selector(PathButtonHandler.reset))
                    reset.bezelStyle = .rounded
                    reset.controlSize = .small
                    buttons.append(reset)
                }
            }
            if !buttons.isEmpty {
                let line = NSStackView(views: buttons)
                line.orientation = .horizontal
                line.spacing = 6
                views.append(line)
            }
            let text = NSStackView(views: views)
            text.orientation = .vertical
            text.alignment = .leading
            text.spacing = 2
            rows.append([mark, text])
        }
        let grid = NSGridView(views: rows)
        grid.rowSpacing = 12
        grid.columnSpacing = 10
        grid.column(at: 0).width = 20
        grid.column(at: 1).width = 420
        for index in 0..<rows.count { grid.row(at: index).yPlacement = .top }
        grid.layoutSubtreeIfNeeded()
        grid.setFrameSize(grid.fittingSize)
        // Pod zoznamom: tlačidlo „Skontrolovať novšie verzie“ a poznámka o poslednej kontrole.
        let handler = CheckButtonHandler(onCheck)
        handlers.append(handler)
        let button = NSButton(title: checking ? L("Kontrolujem novšie verzie…") : L("Skontrolovať novšie verzie"), target: handler, action: #selector(CheckButtonHandler.run))
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.isEnabled = !pending && !checking
        var footer: [NSView] = [button]
        if let checked = latest.checked {
            let formatter = DateFormatter()
            formatter.dateStyle = .short
            formatter.timeStyle = .short
            footer.append(label(L("Posledná kontrola novších verzií: \(formatter.string(from: checked)). Pýta sa len Homebrew, ktorým bol nástroj nainštalovaný, z jeho lokálnych zoznamov (brew update ich obnoví); nič sa nesťahuje ani neinštaluje."), small: true))
        }
        let stack = NSStackView(views: [grid] + footer)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.layoutSubtreeIfNeeded()
        stack.setFrameSize(stack.fittingSize)
        return (stack, handlers)
    }

    /// Cieľ tlačidla „Skontrolovať novšie verzie“.
    private final class CheckButtonHandler: NSObject {
        let action: () -> Void
        init(_ action: @escaping () -> Void) { self.action = action }
        @objc func run() { action() }
    }

    /// Cieľ tlačidiel „Vybrať cestu…“ / „Vrátiť predvolené“ v riadku nástroja.
    private final class PathButtonHandler: NSObject {
        let tool: Tool
        let onPath: (Tool, String?) -> Void
        init(tool: Tool, onPath: @escaping (Tool, String?) -> Void) { self.tool = tool; self.onPath = onPath }
        @objc func choose() {
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = false
            panel.allowsMultipleSelection = false
            panel.treatsFilePackagesAsDirectories = true   // program leží vo vnútri balíka .app (Contents/MacOS)
            panel.message = L("Vybrať cestu…") + " – " + tool.name
            let current = tool.custom.path ?? tool.path ?? ""
            panel.directoryURL = URL(fileURLWithPath: current.hasPrefix("/") ? (current as NSString).deletingLastPathComponent : "/usr/local/bin")
            guard panel.runModal() == .OK, let url = panel.url else { return }
            onPath(tool, url.path)
        }
        @objc func reset() { onPath(tool, nil) }
    }

    /// Cieľ tlačidiel „Aktualizovať“ / „Otvoriť stránku“ v riadku nástroja.
    private final class UpdateButtonHandler: NSObject {
        let tool: Tool
        let spec: ToolUpdates.Spec
        init(tool: Tool, spec: ToolUpdates.Spec) { self.tool = tool; self.spec = spec }
        @objc func update() { ToolUpdates.confirmAndUpdate(tool: tool.name, manager: tool.manager) }
        @objc func openPage() { ToolUpdates.openDownloadPage(spec) }
    }

    /// Jadro appky: len tieto riadky môžu pri prvom spustení samy otvoriť prehľad. Všetko ostatné (voliteľné programy a modely)
    /// rieši okno Funkcie a doplnky, ktoré ponúka posledná karta tipov – dve okná nikdy naraz.
    static let coreIDs: Set<String> = ["rsync", "ssh"]

    enum FirstLaunchAction: Equatable { case show, waitForFeatures, nothing }

    /// Rozhodnutie pri prvom spustení: jadro (rsync, ssh) sa nesmie nikdy prehliadnuť. Ak je otvorené okno Funkcie, prehľad
    /// počká, kým sa zavrie (nie „nikdy“); príznak „už ukázané“ sa nastaví až keď sa rozhodlo.
    static func firstLaunchAction(featuresOpen: Bool, coreProblem: Bool) -> FirstLaunchAction {
        if !coreProblem { return .nothing }
        return featuresOpen ? .waitForFeatures : .show
    }

    /// Pri prvom spustení (raz): ukáže prehľad, ak chýba alebo je slabé jadro (rsync, ssh); ak je práve otvorené okno Funkcie,
    /// počká na jeho zatvorenie (dve okná naraz nie).
    static func checkAtFirstLaunch() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "dependenciesShown") else { return }
        toolsInBackground { list in
            let problem = list.contains(where: { !$0.isFine && coreIDs.contains($0.id) })
            switch firstLaunchAction(featuresOpen: Features.isOpen, coreProblem: problem) {
            case .nothing:
                defaults.set(true, forKey: "dependenciesShown")
            case .show:
                defaults.set(true, forKey: "dependenciesShown")
                show()
            case .waitForFeatures:
                // Príznak ostáva nenastavený: ak sa appka skončí skôr, skontroluje sa pri ďalšom spustení.
                var token: NSObjectProtocol?
                token = NotificationCenter.default.addObserver(forName: Features.closed, object: nil, queue: .main) { _ in
                    if let token { NotificationCenter.default.removeObserver(token) }
                    defaults.set(true, forKey: "dependenciesShown")
                    show()
                }
            }
        }
    }
}
#endif
