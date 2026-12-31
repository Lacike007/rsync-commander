#if canImport(AppKit)
import AppKit
import UniformTypeIdentifiers

/// Spolupráca s AI, ktorú už používate (Claude, ChatGPT, Gemini, Copilot), bez API kľúčov: appka otvorí okno služby
/// s vašou otázkou a súbory dá do schránky (vložíte ich ⌘V alebo pretiahnete z panela). Sama nič neodosiela.
/// Druhá časť: AI agent (Claude Code, Gemini CLI, Codex, GitHub Copilot CLI) v Termináli v priečinku panela.
/// To isté robí okno pre Linux a Windows (AskAIDialog v linux/rsync_commander.py).
enum AI {
    enum Service: String, CaseIterable {
        case claude, chatgpt, gemini, copilot, custom

        var title: String {
            switch self {
            case .claude: return "Claude"
            case .chatgpt: return "ChatGPT"
            case .gemini: return "Gemini"
            case .copilot: return "Copilot"
            case .custom: return L("Vlastná adresa")
            }
        }

        var home: String {
            switch self {
            case .claude: return "https://claude.ai"
            case .chatgpt: return "https://chatgpt.com"
            case .gemini: return "https://gemini.google.com/app"
            case .copilot: return "https://copilot.microsoft.com/"
            case .custom: return AI.customURL
            }
        }

        /// Vie služba prevziať otázku z odkazu? Claude (?q=), ChatGPT (?prompt=), Gemini (?q=, Google ho nepopisuje,
        /// preto ide otázka pri Gemini pre istotu aj do schránky). Copilot odkaz s otázkou nemá: otázka ide do schránky.
        var prefills: Bool {
            switch self {
            case .claude, .chatgpt, .gemini: return true
            case .copilot: return false
            case .custom: return AI.customURL.contains("{prompt}")
            }
        }
    }

    enum Agent: String, CaseIterable {
        case claude, gemini, codex, copilot

        var title: String {
            switch self {
            case .claude: return "Claude Code"
            case .gemini: return "Gemini CLI"
            case .codex: return "Codex CLI"
            case .copilot: return "GitHub Copilot CLI"
            }
        }

        /// Príkaz v termináli (GitHub Copilot CLI sa spúšťa ako `copilot`).
        var command: String { rawValue }

        var installURL: String {
            switch self {
            case .claude: return "https://code.claude.com/docs/en/quickstart"
            case .gemini: return "https://github.com/google-gemini/gemini-cli"
            case .codex: return "https://github.com/openai/codex"
            case .copilot: return "https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/install-copilot-cli"
            }
        }
    }

    // MARK: Nastavenia (rovnaké kľúče ako v okne pre Linux a Windows)

    static var showInMenu: Bool {
        get { UserDefaults.standard.object(forKey: "aiShowInMenu") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "aiShowInMenu") }
    }

    static var service: Service {
        get { Service(rawValue: UserDefaults.standard.string(forKey: "aiService") ?? "") ?? .claude }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "aiService") }
    }

    static var customURL: String {
        get { UserDefaults.standard.string(forKey: "aiCustomURL") ?? "" }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "aiCustomURL") }
    }

    static var useClaudeApp: Bool {
        get { UserDefaults.standard.object(forKey: "aiClaudeApp") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "aiClaudeApp") }
    }

    /// Posledná voľba v okne „Spýtať sa AI“: odpoveď priamo v appke cez API.
    static var answerHere: Bool {
        get { UserDefaults.standard.bool(forKey: "aiAnswerHere") }
        set { UserDefaults.standard.set(newValue, forKey: "aiAnswerHere") }
    }

    /// Pokyn pre AI cez API pri otázke k súborom; odpovedá v jazyku otázky (bez otázky v jazyku appky).
    static var systemPrompt: String {
        let language = Lang.titles[Lang.current] ?? "English"
        return "You are an assistant inside Rsync Commander, a file manager. The user selected files; each attached file is "
            + "preceded by a line with its name. Do what the user asks with them. Answer in the language of the user's request; "
            + "if there is no request text, answer in \(language). Use plain text or simple Markdown, no preamble."
    }

    static var agent: Agent {
        get { Agent(rawValue: UserDefaults.standard.string(forKey: "aiAgent") ?? "") ?? .claude }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "aiAgent") }
    }

    /// Nastavenia otvorené rovno na karte AI (z menu panela).
    static let showSettings = Notification.Name("RsyncCommanderShowAISettings")

    static var claudeAppInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") != nil
    }

    // MARK: Otázka

    /// Najdlhšia otázka, ktorá ide cez odkaz; dlhšia ide cez schránku.
    static let promptLimit = 6000
    static let textFileLimit = 200_000

    static var presets: [String] { [
        L("Zhrň obsah v niekoľkých bodoch."),
        L("Prelož do slovenčiny."),
        L("Skontroluj gramatiku a chyby a navrhni opravy."),
        L("Popíš, čo je na obrázku."),
        L("Vysvetli, čo robí tento kód alebo skript."),
        L("Vytiahni dôležité údaje (dátumy, sumy, mená) do tabuľky."),
        L("Navrhni výstižnejšie názvy týchto súborov."),
    ] }

    /// Odkaz s otázkou; nil, keď adresa nie je https (vlastná adresa) alebo by bol odkaz pridlhý.
    static func url(_ service: Service, prompt: String, desktopApp: Bool) -> URL? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?#")
        let encoded = prompt.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        if encoded.count > promptLimit * 3 { return nil }
        let text: String
        switch service {
        case .claude:
            text = (desktopApp ? "claude://claude.ai/new" : "https://claude.ai/new") + (prompt.isEmpty ? "" : "?q=" + encoded)
        case .chatgpt:
            text = "https://chatgpt.com/" + (prompt.isEmpty ? "" : "?prompt=" + encoded)
        case .gemini:
            text = "https://gemini.google.com/app" + (prompt.isEmpty ? "" : "?q=" + encoded)
        case .copilot:
            return nil   // Copilot nemá odkaz s otázkou: otvorí sa len stránka, otázka ide do schránky
        case .custom:
            guard customURL.lowercased().hasPrefix("https://") else { return nil }
            text = customURL.replacingOccurrences(of: "{prompt}", with: encoded)
        }
        return URL(string: text)
    }

    /// Textový súbor, ktorého obsah sa zmestí do otázky (UTF-8, bez nulových bajtov, najviac 200 kB).
    static func text(of path: String) -> String? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              attributes[.type] as? FileAttributeType == .typeRegular,
              let size = attributes[.size] as? Int, size <= textFileLimit,
              let data = FileManager.default.contents(atPath: path), !data.prefix(8192).contains(0),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return text
    }

    /// Obsah všetkých súborov ako text pre otázku, ak sú všetky textové a spolu sa zmestia; inak nil.
    static func inlineText(_ paths: [String]) -> String? {
        var parts: [String] = []
        var total = 0
        for path in paths {
            guard let text = text(of: path) else { return nil }
            total += text.count
            if total > promptLimit { return nil }
            parts.append("--- \((path as NSString).lastPathComponent) ---\n\(text)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }

    static func compose(_ prompt: String, inline: String?) -> String {
        guard let inline else { return prompt }
        return prompt.isEmpty ? inline : prompt + "\n\n" + inline
    }

    /// Súbory do schránky ako vo Finderi (⌘C); jeden obrázok aj ako obrázok – ten vloží každý prehliadač.
    static func copyFiles(_ paths: [String]) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let items: [NSPasteboardItem] = paths.map { path in
            let item = NSPasteboardItem()
            let url = URL(fileURLWithPath: path)
            item.setString(url.absoluteString, forType: .fileURL)
            if paths.count == 1, let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image),
               let image = NSImage(contentsOf: url), let tiff = image.tiffRepresentation,
               let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
                item.setData(png, forType: .png)
            }
            return item
        }
        pasteboard.writeObjects(items)
    }

    static func copyText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Agent v Termináli

    /// Skript pre Terminál: spustí agenta v priečinku cez prihlasovací shell (aby ho našiel v PATH);
    /// keď nie je nainštalovaný, napíše kde ho zohnať. Potom ostane shell v tom priečinku.
    static func agentScript(_ agent: Agent, folder: String) -> String {
        let missing = L("\(agent.title) nie je nainštalovaný. Návod: \(agent.installURL)")
        let inner = "cd -- \(SSH.quote(SSHCopy.remotePath(folder))) || exit 1; if command -v \(agent.command) >/dev/null 2>&1; then "
            + "\(agent.command); else printf '%s\\n' \(SSH.quote(missing)); fi; exec \"$SHELL\" -l"
        return "#!/bin/zsh\nrm -f -- \"$0\"\nclear\nexec \"$SHELL\" -l -c \(SSH.quote(inner))\n"
    }

    static func openAgent(in folder: String) throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-ai-\(UUID().uuidString.prefix(8)).command")
        try agentScript(agent, folder: folder).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        try TerminalApp.chosen.open(folder: folder, script: url)
    }

    /// Cesta k agentovi podľa prihlasovacieho shellu (tam býva ~/.local/bin a pod.); nil = nenájdený.
    static func locate(_ agent: Agent, completion: @escaping (String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh")
            process.arguments = ["-l", "-c", "command -v \(agent.command)"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            process.standardInput = FileHandle.nullDevice
            var found: String?
            if (try? process.run()) != nil {
                let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
                DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: timer)
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                timer.cancel()
                let line = String(decoding: data, as: UTF8.self).split(separator: "\n").last.map(String.init) ?? ""
                if process.terminationStatus == 0, line.hasPrefix("/") { found = line }
            }
            DispatchQueue.main.async { completion(found) }
        }
    }
}

// MARK: - Okno „Spýtať sa AI“

final class AskAIController: NSObject, NSTextViewDelegate {
    let panel: NSWindow   // aj pre --dialog-snapshots
    private let paths: [String]
    private let inline: String?
    private lazy var attachments = AIAPI.attachments(paths, provider: AIAPI.provider)
    private let servicePopup = NSPopUpButton()
    private let presetPopup = NSPopUpButton()
    private let promptView = NSTextView()
    private let inlineToggle = NSButton(checkboxWithTitle: L("Vložiť obsah textových súborov priamo do otázky"), target: nil, action: nil)
    private let appToggle = NSButton(checkboxWithTitle: L("Otvoriť v appke Claude"), target: nil, action: nil)
    private let hint = NSTextField(wrappingLabelWithString: "")
    private let goButton = NSButton()
    private weak var parent: NSWindow?

    init(paths: [String]) {
        self.paths = paths
        inline = AI.inlineText(paths)
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
                         styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.minSize = NSSize(width: 480, height: 380)
        build()
        update()
    }

    private func build() {
        let title = NSTextField(labelWithString: L("Spýtať sa AI"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let names = paths.map { ($0 as NSString).lastPathComponent }
        let summary = NSTextField(labelWithString: names.count == 1 ? names[0]
            : L("Súbory (\(names.count)): \(names.prefix(4).joined(separator: ", "))\(names.count > 4 ? " …" : "")"))
        summary.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        summary.textColor = .secondaryLabelColor
        summary.lineBreakMode = .byTruncatingMiddle
        summary.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for service in AI.Service.allCases where service != .custom || !AI.customURL.isEmpty {
            servicePopup.addItem(withTitle: service == .custom ? (URL(string: AI.customURL)?.host ?? service.title) : service.title)
            servicePopup.lastItem?.representedObject = service.rawValue
        }
        // Odpoveď priamo v appke (AI v appke); kým nie je nastavená, položka vedie do Nastavení.
        servicePopup.menu?.addItem(.separator())
        servicePopup.addItem(withTitle: AIAPI.ready ? L("Odpoveď tu – \(AIAPI.provider.short) (API)") : L("Odpoveď priamo tu (AI v appke)…"))
        servicePopup.lastItem?.representedObject = AIAPI.ready ? "api" : "api-setup"
        let current = AI.answerHere && AIAPI.ready ? "api" : AI.service.rawValue
        servicePopup.selectItem(at: max(0, servicePopup.itemArray.firstIndex { $0.representedObject as? String == current } ?? 0))
        servicePopup.target = self
        servicePopup.action = #selector(changed)
        appToggle.state = AI.useClaudeApp ? .on : .off
        appToggle.target = self
        appToggle.action = #selector(changed)
        appToggle.isHidden = !AI.claudeAppInstalled
        let serviceRow = NSStackView(views: [NSTextField(labelWithString: L("Služba:")), servicePopup, appToggle])
        serviceRow.orientation = .horizontal
        serviceRow.spacing = 8

        presetPopup.addItem(withTitle: L("Hotová otázka…"))
        presetPopup.addItems(withTitles: AI.presets)
        presetPopup.target = self
        presetPopup.action = #selector(presetChosen)

        promptView.isRichText = false
        promptView.font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        promptView.delegate = self
        promptView.isVerticallyResizable = true
        promptView.autoresizingMask = [.width]
        promptView.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView()
        scroll.documentView = promptView
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        let promptLabel = NSTextField(labelWithString: L("Čo má AI so súbormi urobiť?"))

        inlineToggle.state = inline != nil ? .on : .off
        inlineToggle.isHidden = inline == nil
        inlineToggle.target = self
        inlineToggle.action = #selector(changed)

        hint.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor

        let settings = NSButton(title: L("Nastavenia AI…"), target: self, action: #selector(settingsTapped))
        settings.bezelStyle = .rounded
        let cancel = NSButton(title: L("Zrušiť"), target: self, action: #selector(cancelTapped))
        cancel.bezelStyle = .rounded
        cancel.keyEquivalent = "\u{1b}"
        goButton.bezelStyle = .rounded
        goButton.target = self
        goButton.action = #selector(goTapped)
        goButton.keyEquivalent = "\r"
        goButton.keyEquivalentModifierMask = [.command]
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [settings, spacer, cancel, goButton])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        let views: [NSView] = [title, summary, serviceRow, presetPopup, promptLabel, scroll, inlineToggle, hint, bottom]
        let m: CGFloat = 18
        var constraints: [NSLayoutConstraint] = []
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            constraints.append(view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m))
            if view !== presetPopup && view !== serviceRow {
                constraints.append(view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m))
            }
        }
        constraints += [
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            summary.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4),
            serviceRow.topAnchor.constraint(equalTo: summary.bottomAnchor, constant: 12),
            promptLabel.topAnchor.constraint(equalTo: serviceRow.bottomAnchor, constant: 14),
            presetPopup.topAnchor.constraint(equalTo: promptLabel.bottomAnchor, constant: 6),
            scroll.topAnchor.constraint(equalTo: presetPopup.bottomAnchor, constant: 6),
            scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 90),
            inlineToggle.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8),
            hint.topAnchor.constraint(equalTo: inlineToggle.bottomAnchor, constant: 8),
            bottom.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 14),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ]
        NSLayoutConstraint.activate(constraints)
        panel.contentView = content
        panel.initialFirstResponder = promptView
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    private var chosen: AI.Service {
        AI.Service(rawValue: servicePopup.selectedItem?.representedObject as? String ?? "") ?? .claude
    }

    private var prompt: String {
        AI.compose(promptView.string.trimmingCharacters(in: .whitespacesAndNewlines),
                   inline: inlineToggle.state == .on ? inline : nil)
    }

    private var isAPI: Bool { servicePopup.selectedItem?.representedObject as? String == "api" }

    private var usesApp: Bool { !isAPI && chosen == .claude && AI.claudeAppInstalled && appToggle.state == .on }

    /// Ide otázka cez odkaz? (Nie pri Gemini a pri príliš dlhej otázke.)
    private var viaLink: Bool {
        chosen.prefills && AI.url(chosen, prompt: prompt, desktopApp: usesApp) != nil
    }

    /// Pokyn, pri ktorom treba niečo vložiť (⌘V) či pretiahnuť: červený a tučný, inak si ho ľudia nevšimnú.
    private func emphasize(_ on: Bool) {
        hint.textColor = on ? .systemRed : .secondaryLabelColor
        hint.font = on ? NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize) : NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
    }

    private func update() {
        emphasize(false)
        if servicePopup.selectedItem?.representedObject as? String == "api-setup" {
            servicePopup.selectItem(at: 0)
            parent?.endSheet(panel)
            NotificationCenter.default.post(name: AI.showSettings, object: "api")
            return
        }
        if isAPI {
            appToggle.isHidden = true
            inlineToggle.isHidden = true
            goButton.title = L("Odoslať")
            hint.stringValue = AIAPI.summary(attachments, provider: AIAPI.provider) + " " + L("Odpoveď sa ukáže v novom okne.")
            return
        }
        inlineToggle.isHidden = inline == nil
        let service = chosen
        appToggle.isHidden = service != .claude || !AI.claudeAppInstalled
        goButton.title = L("Otvoriť \(servicePopup.selectedItem?.title ?? service.title)")
        let inlined = inlineToggle.state == .on && inline != nil
        let name = servicePopup.selectedItem?.title ?? service.title
        emphasize(!(viaLink && inlined))
        if viaLink {
            hint.stringValue = inlined
                ? L("Otvorí sa \(name) s vašou otázkou aj obsahom súborov. Pred odoslaním ju ešte uvidíte a môžete upraviť.")
                : L("Otvorí sa \(name) s vašou otázkou. Súbory budú v schránke – v okne AI ich vložte (⌘V) alebo ich tam pretiahnite z panela. Odošlete až vy.")
        } else if prompt.isEmpty {
            hint.stringValue = L("Otvorí sa \(name). Súbory budú v schránke – vložte ich (⌘V) alebo ich tam pretiahnite z panela.")
        } else {
            hint.stringValue = (service.prefills ? L("Otázka je na odkaz pridlhá.") : L("\(name) nevie prevziať otázku z odkazu."))
                + " " + (inlined ? L("Otázka aj obsah súborov budú v schránke – v okne AI ich vložte (⌘V).")
                    : L("Otázka bude v schránke – vložte ju (⌘V) a súbory tam pretiahnite z panela."))
        }
    }

    func textDidChange(_ notification: Notification) { update() }

    @objc private func changed() { update() }

    @objc private func presetChosen() {
        let index = presetPopup.indexOfSelectedItem
        guard index > 0, index - 1 < AI.presets.count else { return }
        promptView.string = AI.presets[index - 1]
        presetPopup.selectItem(at: 0)
        update()
    }

    @objc private func settingsTapped() {
        parent?.endSheet(panel)
        NotificationCenter.default.post(name: AI.showSettings, object: nil)
    }

    @objc private func cancelTapped() {
        parent?.endSheet(panel)
    }

    @objc private func goTapped() {
        AI.answerHere = isAPI
        if isAPI {
            let question = promptView.string.trimmingCharacters(in: .whitespacesAndNewlines)
            parent?.endSheet(panel)
            let folder = ((paths.first ?? NSHomeDirectory()) as NSString).deletingLastPathComponent
            let window = AIAnswerController(question: question, attachments: attachments, folder: folder)
            window.start(system: AI.systemPrompt, prompt: question.isEmpty ? "Describe these files briefly." : question,
                         attachments: attachments)
            return
        }
        let service = chosen
        AI.service = service
        if service == .claude, AI.claudeAppInstalled { AI.useClaudeApp = appToggle.state == .on }
        let text = prompt
        let inlined = inlineToggle.state == .on && inline != nil
        let target: URL?
        if viaLink {
            target = AI.url(service, prompt: text, desktopApp: usesApp)
            // Gemini odkaz s otázkou oficiálne nepopisuje: keď sú súbory už v otázke, je v schránke aj celá otázka.
            if !inlined { AI.copyFiles(paths) } else if service == .gemini { AI.copyText(text) }
        } else {
            target = service == .custom ? (AI.customURL.lowercased().hasPrefix("https://")
                ? URL(string: AI.customURL.replacingOccurrences(of: "{prompt}", with: "")) : nil)
                : (usesApp ? URL(string: "claude://claude.ai/new") : URL(string: service.home))
            if text.isEmpty { AI.copyFiles(paths) } else { AI.copyText(text) }
        }
        parent?.endSheet(panel)
        if let target { NSWorkspace.shared.open(target) }
    }
}

// MARK: - Karta AI v Nastaveniach

/// Dlhá poznámka v Nastaveniach: ukáže prvú vetu a „Viac…“, ktoré rozbalí celý text (a „Menej“ ho zbalí).
final class CollapsibleNote: NSStackView {
    static let changed = Notification.Name("CollapsibleNoteChanged")
    private let label = NSTextField(wrappingLabelWithString: "")
    private let toggle = NSButton(title: "", target: nil, action: nil)
    private let full: String
    private let short: String
    private(set) var expanded = false

    init(_ text: String, width: CGFloat = 410) {
        full = text
        short = CollapsibleNote.firstSentence(text)
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 1
        label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = width
        label.stringValue = short
        addArrangedSubview(label)
        if short != full {
            toggle.isBordered = false
            toggle.contentTintColor = .linkColor
            toggle.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            toggle.title = L("Viac…")
            toggle.target = self
            toggle.action = #selector(flip)
            addArrangedSubview(toggle)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func flip() {
        expanded.toggle()
        label.stringValue = expanded ? full : short
        toggle.title = expanded ? L("Menej") : L("Viac…")
        NotificationCenter.default.post(name: CollapsibleNote.changed, object: self)
    }

    /// Prvá veta: po „.“, „!“, „?“ alebo „…“, za ktorými ide medzera a veľké písmeno – nie po skratke (napr., e.g. …).
    static func firstSentence(_ text: String) -> String {
        let chars = Array(text)
        let abbreviations: Set<String> = ["napr", "např", "np", "e.g", "i.e", "ex", "z.B", "resp", "tj", "t.j", "p.ej", "cf", "vs"]
        var index = 0
        while index + 2 < chars.count {
            if ".!?…".contains(chars[index]) && chars[index + 1] == " " && chars[index + 2].isUppercase {
                var start = index
                while start > 0 && !chars[start - 1].isWhitespace && chars[start - 1] != "(" { start -= 1 }
                let word = String(chars[start..<index])
                if chars[index] != "." || !abbreviations.contains(word) { return String(chars[...index]) }
            }
            index += 1
        }
        return text
    }
}

final class AISettingsPane: NSObject, NSTextFieldDelegate {
    let view = NSStackView()
    private let showToggle = NSButton(checkboxWithTitle: L("Zobrazovať AI v menu po pravom kliku"), target: nil, action: nil)
    private let servicePopup = NSPopUpButton()
    private let customField = NSTextField(string: "")
    private let appToggle = NSButton(checkboxWithTitle: L("Claude otvárať v appke Claude (ak je nainštalovaná)"), target: nil, action: nil)
    private let agentPopup = NSPopUpButton()
    private let terminalPopup = NSPopUpButton()
    private let agentStatus = NSTextField(labelWithString: "")
    private let agentLink = NSButton()
    /// „Nastaviť lokálne AI…“: okno Nastavení prepne na kartu „AI v appke“.
    var setUpLocal: (() -> Void)?
    override init() {
        super.init()
        func note(_ text: String) -> NSTextField {
            let label = NSTextField(wrappingLabelWithString: text)
            label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            label.preferredMaxLayoutWidth = 410
            return label
        }
        func heading(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
            return label
        }
        func link(_ title: String, _ url: String) -> NSButton {
            let button = NSButton(title: title, target: self, action: #selector(openLink(_:)))
            button.isBordered = false
            button.contentTintColor = .linkColor
            button.toolTip = url
            button.identifier = NSUserInterfaceItemIdentifier(url)
            return button
        }

        let intro = CollapsibleNote(L("Rsync Commander vie poslať súbory do AI, ktorú už používate – Claude, ChatGPT, Gemini alebo Copilot. Netreba žiadny kľúč ani nastavovanie: appka otvorí okno služby v prehliadači (alebo v appke Claude) s vašou otázkou a súbory dá do schránky, odkiaľ ich vložíte (⌘V) alebo ich pretiahnete z panela. Sama nič neodosiela – o odoslaní rozhodnete vy v okne AI."))
        let how = CollapsibleNote(L("Ako na to: označte súbory → pravý klik → AI → Spýtať sa AI… Vyberte hotovú otázku (zhrnutie, preklad, kontrola chýb, popis obrázka …) alebo napíšte vlastnú. Prihlásiť sa treba v prehliadači, ako pri bežnom používaní služby."))

        showToggle.state = AI.showInMenu ? .on : .off
        showToggle.target = self
        showToggle.action = #selector(showToggled)

        for service in AI.Service.allCases {
            servicePopup.addItem(withTitle: service.title)
        }
        servicePopup.selectItem(at: AI.Service.allCases.firstIndex(of: AI.service) ?? 0)
        servicePopup.target = self
        servicePopup.action = #selector(serviceChosen)
        let serviceRow = NSStackView(views: [NSTextField(labelWithString: L("Predvolená služba:")), servicePopup])
        serviceRow.orientation = .horizontal
        serviceRow.spacing = 8
        customField.placeholderString = "https://…/?q={prompt}"
        customField.stringValue = AI.customURL
        customField.delegate = self
        customField.widthAnchor.constraint(equalToConstant: 300).isActive = true
        let customRow = NSStackView(views: [NSTextField(labelWithString: L("Vlastná adresa:")), customField])
        customRow.orientation = .horizontal
        customRow.spacing = 8
        let customNote = note(L("Napríklad firemný ChatGPT alebo iná služba na vlastnej adrese (len https). {prompt} sa nahradí otázkou; bez neho sa otázka dá do schránky."))

        appToggle.state = AI.useClaudeApp ? .on : .off
        appToggle.target = self
        appToggle.action = #selector(appToggled)
        appToggle.isEnabled = AI.claudeAppInstalled
        appToggle.toolTip = AI.claudeAppInstalled ? nil : L("Appka Claude sa nenašla.")

        let links = NSStackView(views: [link("claude.ai", "https://claude.ai"), link("chatgpt.com", "https://chatgpt.com"),
                                        link("gemini.google.com", "https://gemini.google.com"),
                                        link("copilot.microsoft.com", "https://copilot.microsoft.com"),
                                        link(L("Appka Claude"), "https://claude.ai/download")])
        links.orientation = .horizontal
        links.spacing = 12

        for agent in AI.Agent.allCases { agentPopup.addItem(withTitle: agent.title) }
        agentPopup.selectItem(at: AI.Agent.allCases.firstIndex(of: AI.agent) ?? 0)
        agentPopup.target = self
        agentPopup.action = #selector(agentChosen)
        let agentRow = NSStackView(views: [NSTextField(labelWithString: L("Agent:")), agentPopup])
        agentRow.orientation = .horizontal
        agentRow.spacing = 8
        // Terminál: len nainštalované; platí aj pre „Otvoriť Terminál v tomto priečinku“.
        let terminals = TerminalApp.installed
        for terminal in terminals {
            terminalPopup.addItem(withTitle: terminal.title)
            terminalPopup.lastItem?.representedObject = terminal.rawValue
        }
        terminalPopup.selectItem(at: terminals.firstIndex(of: TerminalApp.chosen) ?? 0)
        terminalPopup.target = self
        terminalPopup.action = #selector(terminalChosen)
        let terminalRow = NSStackView(views: [NSTextField(labelWithString: L("Terminál:")), terminalPopup])
        terminalRow.orientation = .horizontal
        terminalRow.spacing = 8
        terminalPopup.toolTip = L("V ňom sa otvorí AI agent aj „Otvoriť Terminál v tomto priečinku“.")
        agentStatus.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        agentLink.isBordered = false
        agentLink.contentTintColor = .linkColor
        agentLink.target = self
        agentLink.action = #selector(openLink(_:))
        let agentStatusRow = NSStackView(views: [agentStatus, agentLink])
        agentStatusRow.orientation = .horizontal
        agentStatusRow.spacing = 8
        let agentNote = CollapsibleNote(L("AI agent pracuje priamo so súbormi v priečinku: vie ich čítať, upravovať, premenovať či triediť – na všetko sa najprv opýta. Spustí sa v Termináli cez pravý klik → AI → Otvoriť AI agenta v tomto priečinku (alebo v hornom menu AI). Inštaluje sa raz podľa návodu na odkaze; Claude Code vyžaduje predplatné Claude alebo účet API."))
        let privacy = CollapsibleNote(L("Čo do AI vložíte, spracuje daná služba podľa svojich podmienok. Citlivé a firemné súbory posielajte len tam, kde to smiete (napr. do firemného ChatGPT)."))

        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 10
        let localNote = note(L("Lokálne AI: model môže bežať priamo na tomto počítači cez program Ollama – bez kľúča."))
        let localButton = NSButton(title: L("Nastaviť lokálne AI…"), target: self, action: #selector(localTapped))
        localButton.bezelStyle = .rounded
        for item in [localNote, localButton, heading(L("AI v prehliadači")), intro, how, showToggle, serviceRow, customRow, customNote, appToggle, links,
                     heading(L("AI agent v Termináli")), agentRow, terminalRow, agentStatusRow, agentNote,
                     privacy] as [NSView] {
            view.addArrangedSubview(item)
        }
        view.setCustomSpacing(6, after: localNote)
        view.setCustomSpacing(18, after: localButton)
        view.setCustomSpacing(18, after: links)
        view.setCustomSpacing(18, after: agentNote)
        refreshAgent()
    }

    @objc private func openLink(_ sender: NSButton) {
        if let id = sender.identifier?.rawValue, let url = URL(string: id) { NSWorkspace.shared.open(url) }
    }

    @objc private func localTapped() { setUpLocal?() }
    @objc private func showToggled() { AI.showInMenu = showToggle.state == .on }
    @objc private func appToggled() { AI.useClaudeApp = appToggle.state == .on }

    @objc private func serviceChosen() {
        AI.service = AI.Service.allCases[max(0, servicePopup.indexOfSelectedItem)]
    }

    func controlTextDidChange(_ obj: Notification) { AI.customURL = customField.stringValue }

    @objc private func terminalChosen() {
        if let raw = terminalPopup.selectedItem?.representedObject as? String, let terminal = TerminalApp(rawValue: raw) {
            TerminalApp.chosen = terminal
        }
    }

    @objc private func agentChosen() {
        AI.agent = AI.Agent.allCases[max(0, agentPopup.indexOfSelectedItem)]
        refreshAgent()
    }

    private func refreshAgent() {
        let agent = AI.agent
        agentStatus.stringValue = L("Hľadám…")
        agentStatus.textColor = .secondaryLabelColor
        agentLink.title = L("Návod na inštaláciu")
        agentLink.identifier = NSUserInterfaceItemIdentifier(agent.installURL)
        AI.locate(agent) { [weak self] path in
            guard let self, AI.agent == agent else { return }
            if let path {
                self.agentStatus.stringValue = L("✓ Nainštalovaný: \(path)")
                self.agentStatus.textColor = .systemGreen
                self.agentLink.title = L("Dokumentácia")
            } else {
                self.agentStatus.stringValue = L("Nie je nainštalovaný.")
                self.agentStatus.textColor = .systemOrange
            }
        }
    }
}

// MARK: - Karta MCP v Nastaveniach

/// Rsync Commander ako nástroj pre Claude Desktop, Claude Code a iné aplikácie s MCP (rscc mcp).
final class MCPSettingsPane: NSObject {
    let view = NSStackView()
    private let mcpStatus = NSTextField(wrappingLabelWithString: "")

    override init() {
        super.init()
        func heading(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
            return label
        }
        func small(_ text: String) -> NSTextField {
            let label = NSTextField(wrappingLabelWithString: text)
            label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            label.preferredMaxLayoutWidth = 400
            return label
        }
        let mcpNote = CollapsibleNote(L("Claude Desktop, Claude Code a ďalšie aplikácie s podporou MCP môžu Rsync Commander používať ako nástroj: prezrieť priečinky aj na serveri, porovnať ich, kopírovať s overením kontrolnými súčtami a povedať, ktorý prenos zlyhal a prečo. Pred každým krokom sa vás aplikácia opýta. Presun a zrkadlenie (mažú súbory) sú vypnuté, kým ich nepovolíte (--allow-changes). Heslá k serverom sa berú len z Kľúčenky."))
        // Príklady po jednom na riadok: „Príklady: „…“ · „…““ → nadpis a odrážky (platí pre každý jazyk).
        let examples = L("Príklady: „Zálohuj priečinok Dokumenty na server zaloha:/data a over, že dorazil celý.“ · „Porovnaj ~/Projekty s kópiou na serveri a povedz, čo na nej chýba.“ · „Ktorý prenos dnes zlyhal a prečo?“ · „Nájdi v Stiahnutých všetky PDF faktúry.“")
        var items = examples.components(separatedBy: " · ")
        var title = ""
        if let first = items.first, let colon = first.firstIndex(of: ":") {
            title = first[..<colon].trimmingCharacters(in: .whitespaces) + ":"
            items[0] = first[first.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let exampleViews: [NSView] = [heading(title)] + items.map { small("•  " + $0) }
        let codeButton = NSButton(title: L("Skopírovať príkaz pre Claude Code"), target: self, action: #selector(copyMCPCode))
        let desktopButton = NSButton(title: L("Skopírovať nastavenie pre Claude Desktop"), target: self, action: #selector(copyMCPDesktop))
        for button in [codeButton, desktopButton] { button.bezelStyle = .rounded }
        mcpStatus.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        mcpStatus.textColor = .secondaryLabelColor
        mcpStatus.preferredMaxLayoutWidth = 410

        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 10
        for item in [heading(L("Rsync Commander ako nástroj pre AI (MCP)")), mcpNote] + exampleViews
                    + [codeButton, desktopButton, mcpStatus] as [NSView] {
            view.addArrangedSubview(item)
        }
        view.setCustomSpacing(18, after: mcpNote)
        view.setCustomSpacing(18, after: exampleViews.last!)
    }

    /// Python a rscc.py v appke – Claude ich spustí priamo (netreba ~/.local/bin ani PATH aplikácie Claude).
    private func mcpCommand() -> (python: String, script: String)? {
        guard let script = TerminalCommand.script?.path else { return nil }
        guard let python = TerminalCommand.python() else {
            mcpStatus.stringValue = L("Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova.")
            mcpStatus.textColor = .systemRed
            return nil
        }
        return (python, script)
    }

    private func copyToClipboard(_ text: String, _ done: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        mcpStatus.stringValue = done
        mcpStatus.textColor = .systemGreen
    }

    @objc private func copyMCPCode() {
        guard let command = mcpCommand() else { return }
        let quoted = [command.python, command.script].map { "'" + $0.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        copyToClipboard("claude mcp add rsync-commander -- \(quoted[0]) \(quoted[1]) mcp",
                        L("✓ Skopírované. Vložte príkaz do Terminálu (raz) a v Claude Code sa objavia nástroje Rsync Commandera."))
    }

    @objc private func copyMCPDesktop() {
        guard let command = mcpCommand() else { return }
        let entry: [String: Any] = ["mcpServers": ["rsync-commander": ["command": command.python, "args": [command.script, "mcp"]]]]
        guard let data = try? JSONSerialization.data(withJSONObject: entry, options: [.prettyPrinted, .withoutEscapingSlashes]),
              let text = String(data: data, encoding: .utf8) else { return }
        copyToClipboard(text, L("✓ Skopírované. V Claude Desktop: Nastavenia → Developer → Edit Config, vložte časť „rsync-commander“ do „mcpServers“ a Claude reštartujte."))
    }

}
#endif
