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
        var isFine: Bool { found != nil && warning == nil }
    }

    private static func firstExecutable(_ names: [String]) -> String? {
        for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin", "/bin"] {
            for name in names where FileManager.default.isExecutableFile(atPath: dir + "/" + name) { return dir + "/" + name }
        }
        return nil
    }

    static func tools() -> [Tool] {
        let rsync = RsyncTool.current
        let brew = firstExecutable(["brew"])
        return [
            Tool(name: "rsync", purpose: L("kopírovanie, presun, zrkadlenie a overenie – jadro appky"),
                 found: "\(rsync.version) – \(rsync.path)",
                 warning: rsync.isModern ? nil : L("vstavaný v macOS: funguje s obmedzeniami, odporúča sa 3.1 alebo novší"),
                 hint: "brew install rsync"),
            Tool(name: "ssh", purpose: L("pripojenie na servery (SSH / SFTP)"),
                 found: firstExecutable(["ssh"]), warning: nil, hint: L("súčasť macOS")),
            Tool(name: "tar", purpose: L("archívy ako priečinky: zip, tar, tar.gz / bz2 / xz / zst, 7z, rar, cab, lha, cpio, xar, deb, rpm"),
                 found: Archives.tarPath,
                 warning: nil, hint: L("súčasť macOS")),
            Tool(name: "7-Zip", purpose: L("archívy arj a tie 7z a rar, ktoré tar neprečíta"),
                 found: Archives.sevenZipPath, warning: nil, hint: "brew install sevenzip"),
            Tool(name: "LibreOffice", purpose: L("dokumenty (docx, xlsx, pptx, odt…) v rýchlej akcii Vytvoriť PDF"),
                 found: QuickActions.officeTool(), warning: nil, hint: "brew install --cask libreoffice"),
            Tool(name: "Ghostscript", purpose: L("zmenšenie PDF v rýchlej akcii PDF (licencia AGPL; appka ho len volá, nepribaľuje)"),
                 found: PDFTools.ghostscript(), warning: nil, hint: "brew install ghostscript"),
            Tool(name: "qpdf", purpose: L("zamknutie PDF silným šifrovaním AES-256 (bez neho sa použije slabšie RC4 128-bit)"),
                 found: PDFTools.qpdf(), warning: nil, hint: "brew install qpdf"),
            // Len či je whisper nainštalovaný; modely sa spravujú v Nastavenia → AI → Prepis reči.
            Tool(name: "whisper.cpp", purpose: L("rýchla akcia Prepísať reč na text (lokálne, nič sa neposiela)"),
                 found: Whisper.tool("whisper-cli") ?? Whisper.tool("whisper-cpp") ?? Whisper.tool("whisper"),
                 warning: Whisper.modelWarning ?? ((Whisper.tool("whisper-cli") ?? Whisper.tool("whisper-cpp")) != nil && Whisper.model() == nil
                    ? L("chýba model – stiahnite ho v Nastavenia → AI → Prepis reči") : nil),
                 hint: L("brew install whisper-cpp – modely sa spravujú v Nastavenia → AI → Prepis reči")),
            Tool(name: "ffmpeg", purpose: L("prevod zvuku a videa pre Prepísať reč na text"),
                 found: Whisper.tool("ffmpeg"), warning: nil, hint: "brew install ffmpeg"),
            Tool(name: "MKVToolNix", purpose: L("rýchla akcia Zvukové stopy a titulky… (GPL, appka ho nepribaľuje, iba volá)"),
                 found: MKV.tool("mkvmerge").flatMap { _ in MKV.tool("mkvextract") }, warning: nil, hint: "brew install mkvtoolnix"),
            // Ollama a model sú dve veci: program (appka ho nepribaľuje ani neinštaluje) a prekladový model.
            translateOllamaTool(brew: brew),
            translateModelTool(),
            Tool(name: "Homebrew", purpose: L("inštalácia chýbajúcich nástrojov príkazom brew"),
                 found: brew, warning: nil, hint: "https://brew.sh"),
        ]
    }

    private static func translateOllamaTool(brew: String?) -> Tool {
        let purpose = L("program, v ktorom beží prekladový model (rýchla akcia Preložiť…; všetko ostáva na tomto počítači)")
        let program = firstExecutable(["ollama"]) ?? (FileManager.default.fileExists(atPath: "/Applications/Ollama.app") ? "/Applications/Ollama.app" : nil)
        let hint = (brew != nil ? "brew install ollama" : "https://ollama.com") + " · " + L("potom ho spustite: ollama serve (alebo aplikácia Ollama)")
        guard let status = TranslateController.shared.statusPeek() else {
            return Tool(name: "Ollama", purpose: purpose, found: L("zisťujem…"), warning: nil, hint: hint)   // zistí sa na pozadí
        }
        let running = status.state != "not_running"
        let found: String? = program.map { $0 + " · " + (running ? L("beží") : L("nebeží")) } ?? (running ? L("beží na tomto počítači") : nil)
        return Tool(name: "Ollama", purpose: purpose, found: found,
                    warning: found != nil && !running ? L("nebeží – spustite ju: ollama serve") : nil, hint: hint)
    }

    private static func translateModelTool() -> Tool {
        let name = L("Prekladový model")
        guard let status = TranslateController.shared.statusPeek() else {
            return Tool(name: name, purpose: L("preklad súborov bez internetu; zisťujem…"), found: L("zisťujem…"), warning: nil, hint: "")
        }
        let models = status.catalogModels
        let found = models.isEmpty ? (status.installed.isEmpty ? nil : status.installed.prefix(3).joined(separator: ", "))
            : models.compactMap { $0.installedAs }.joined(separator: ", ")
        let weak = models.count == 1 && models[0].tier == "lowest" ? Translate.localizedNote(models[0].note) : nil
        return Tool(name: name, purpose: L("preklad súborov bez internetu; \(status.hardwareLine)"), found: found, warning: weak,
                    hint: "ollama pull " + status.pullName)
    }

    /// Okno s prehľadom. „Skontrolovať znova“ ho otvorí nanovo s čerstvým stavom.
    static func show() {
        _ = TranslateController.shared.statusPeek()   // stav Ollamy sa obnoví na pozadí; „Skontrolovať znova“ ho ukáže
        let alert = NSAlert()
        alert.messageText = L("Pomocné nástroje")
        let list = tools()
        alert.informativeText = list.allSatisfy { $0.isFine }
            ? L("Všetko, čo appka vie využiť, je nainštalované.")
            : L("Appka funguje aj bez označených nástrojov, len niektoré funkcie budú obmedzené. Príkazy spustite v Termináli a potom dajte Skontrolovať znova.")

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
            let text = NSStackView(views: [label(tool.name, bold: true), label(tool.purpose, small: true),
                                           label(state, small: tool.isFine, selectable: true)])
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
        alert.accessoryView = grid
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: L("Skontrolovať znova"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runKeyed() == .alertSecondButtonReturn {
            // Ollama a model sa zisťujú podprocesom: najprv čerstvý stav, potom nové okno.
            TranslateController.shared.refresh(force: true) { _ in show() }
        }
    }

    /// Pri prvom spustení (raz): ukáže prehľad, ak niečo odporúčané chýba.
    static func checkAtFirstLaunch() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "dependenciesShown") else { return }
        defaults.set(true, forKey: "dependenciesShown")
        // Homebrew samotný nie je dôvod – stačí, keď chýba nástroj, ktorý appka využije.
        if tools().contains(where: { !$0.isFine && $0.name != "Homebrew" && $0.name != "Ollama" && $0.name != L("Prekladový model") }) { show() }
    }
}
#endif
