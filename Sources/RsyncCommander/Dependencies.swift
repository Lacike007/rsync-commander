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
        /// Vysvetlenie pod riadkom (rsync: odkiaľ je a prečo nie ten od Applu).
        var note: String? = nil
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
    /// tam okno (`show()`) a `checkAtFirstLaunch()` zisťujú verzie na pozadí.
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
                let need = ToolUpdates.format(merged.minimum ?? [], tool.name)
                let why = merged.entry.map { ToolMinimums.reason($0) } ?? (spec.reason != nil ? L("staré verzie majú známe diery v -dSAFER (appka s nimi nepracuje)") : "")
                updated = Tool(name: tool.name, purpose: tool.purpose, found: tool.found,
                               warning: L("príliš stará verzia \(ToolUpdates.format(version, tool.name)) (treba \(need) alebo novšiu)") + (why.isEmpty ? "" : " – " + why),
                               hint: tool.hint, path: path, version: version, manager: updated.manager, key: tool.key)
                updated.toolID = tool.toolID
                updated.custom = tool.custom
                updated.note = tool.note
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
            rsyncTool(rsync),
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
                 found: MKV.tool("mkvextract").flatMap { _ in MKV.tool("mkvmerge") }, warning: nil, hint: "brew install mkvtoolnix",
                 path: MKV.tool("mkvmerge")),
            // Ollama a model sú dve veci: program (appka ho nepribaľuje ani neinštaluje) a prekladový model.
            translateOllamaTool(brew: brew),
            translateModelTool(),
            cloudTool(brew: brew),
            Tool(name: "Homebrew", purpose: L("inštalácia chýbajúcich nástrojov príkazom brew"),
                 found: brew, warning: nil, hint: "https://brew.sh"),
        ]
    }

    static func rsyncTool(_ rsync: RsyncTool) -> Tool {
        let origin: String
        switch rsync.source {
        case .bundled: origin = L("Používa sa rsync pribalený v appke (GNU rsync, GPL-3.0). Aktualizuje sa s novou verziou appky; novší z Homebrew má prednosť.")
        case .homebrew: origin = L("Používa sa rsync z Homebrew (je aspoň taký nový ako pribalený). Aktualizuje sa cez Homebrew.")
        case .other: origin = rsync.isMissing ? "" : L("Používa sa vlastný rsync.")
        }
        let why = L("Prečo nie rsync od Applu: macOS má vstavaný openrsync. Pri presune sa vie navždy zaseknúť a pri zrkadlení s verziami zmaže súbory bez uloženia starších verzií, hoci ohlási úspech. Appka ho preto na prenosy nikdy nepoužíva.")
        var tool = Tool(name: "rsync", purpose: L("kopírovanie, presun, zrkadlenie a overenie – jadro appky"),
                        found: rsync.isMissing ? nil : "\(rsync.version) – \(rsync.path)",
                        warning: rsync.isMissing || rsync.isModern ? nil : L("vstavaný v macOS: funguje s obmedzeniami, odporúča sa 3.1 alebo novší"),
                        hint: "brew install rsync", path: rsync.isMissing ? nil : rsync.path)
        tool.note = origin.isEmpty ? why : origin + "\n" + why
        if let custom = rsync.ignoredCustom {
            tool.note = L("Vlastný rsync \(custom) sa nepoužíva: je starší než tento, alebo sa nedá použiť.") + "\n" + (tool.note ?? "")
        }
        return tool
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
        return Tool(name: name, purpose: L("preklad súborov bez internetu. \(status.hardwareLine)"), found: found, warning: weak,
                    hint: "ollama pull " + status.pullName, key: "model:translate")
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
                show(selecting: "base")
            case .waitForFeatures:
                // Príznak ostáva nenastavený: ak sa appka skončí skôr, skontroluje sa pri ďalšom spustení.
                var token: NSObjectProtocol?
                token = NotificationCenter.default.addObserver(forName: Features.closed, object: nil, queue: .main) { _ in
                    if let token { NotificationCenter.default.removeObserver(token) }
                    defaults.set(true, forKey: "dependenciesShown")
                    show(selecting: "base")
                }
            }
        }
    }
}
#endif
