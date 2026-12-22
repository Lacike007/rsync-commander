import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// Funkcie a doplnky: skupiny funkcií podľa toho, čo chce človek ROBIŤ (nie podľa nástrojov), zo spoločného súboru features.json
/// (číta ho aj okno Qt na Linuxe a Windowse; rovnaká logika je v linux/rsc_features.py a obe sa skúšajú rovnakými prípadmi).
/// Nič sa tu neinštaluje samo: modul skladá presné príkazy, počíta stav skupiny z riadkov tabuľky Pomocných nástrojov
/// a rozhoduje, ktoré položky ponúk sa skryjú. Pridať skupinu = jeden záznam v features.json.
enum Features {
    struct Tool {
        let license: String?
        let url: String
        let brew: [String], brewCask: [String]
        let winget: String?
        let apt: [String]
        let platforms: [String]
        let system: Bool
        let installVia: [String: String]
    }
    struct Entry { let id: String; let optional: Bool }
    struct Group {
        let id: String
        let title: [String: String], summary: [String: String], download: [String: String]
        let tools: [Entry]
        let model: String?
        let menu: [String]
        let settings: String?
    }
    struct Content {
        var core: [String] = []
        var aliases: [String: String] = [:]
        var tools: [String: Tool] = [:]
        var groups: [Group] = []
        /// Karty okna Pomocné nástroje: karta → id riadkov (čo tu nie je, patrí do prvej karty).
        var helperTabs: [String: [String]] = [:]
    }
    struct ToolState: Equatable {
        var found: Bool, warning: Bool
        init(found: Bool, warning: Bool = false) { self.found = found; self.warning = warning }
    }
    enum Kind: Equatable { case ready, attention, missing, builtin }
    struct State: Equatable {
        var kind: Kind
        var missing: [String], optionalMissing: [String], warnings: [String]
    }
    struct Plan: Equatable {
        var run: [[String]]
        var settings: Bool
        var manual: [String]
    }
    struct GuideStep: Equatable {
        let tool: String
        let command: String?
        let url: String
        let license: String?
        let optional: Bool
    }

    static let platform = "mac"
    static let languages = ["sk", "en", "fr", "es", "cs", "pl"]
    /// Kľúče ponúk, ktoré appka vie skryť (rovnaké ako MENU_KEYS v rsc_features.py).
    static let menuKeys = ["transcribe", "translate", "tv", "mkv", "pdf", "ocr", "ai", "cloud"]
    static let hiddenKey = "featuresHidden"
    static let changed = Notification.Name("RscFeaturesChanged")

    // MARK: Načítanie

    /// Súbor features.json: v appke v Resources, pri behu zo zdrojákov (swift build) hľadá linux/features.json nad programom.
    static func fileURL() -> URL? {
        let fm = FileManager.default
        if let bundled = Bundle.main.resourcePath.map({ URL(fileURLWithPath: $0).appendingPathComponent("features.json") }),
           fm.fileExists(atPath: bundled.path) { return bundled }
        var folder = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<6 {
            let candidate = folder.appendingPathComponent("linux/features.json")
            if fm.fileExists(atPath: candidate.path) { return candidate }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    static func parse(_ data: Data) -> Content? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func table(_ value: Any?) -> [String: String] {
            guard let dict = value as? [String: Any] else { return [:] }
            return dict.compactMapValues { $0 as? String }
        }
        func strings(_ value: Any?) -> [String] { (value as? [Any] ?? []).compactMap { $0 as? String } }
        var content = Content()
        content.core = strings(root["core"])
        content.aliases = table(root["aliases"])
        content.helperTabs = (root["helperTabs"] as? [String: Any] ?? [:]).mapValues { strings($0) }
        for (name, raw) in root["tools"] as? [String: Any] ?? [:] {
            guard let tool = raw as? [String: Any] else { continue }
            let platforms = strings(tool["platforms"]).filter { ["mac", "linux", "windows"].contains($0) }
            content.tools[name] = Tool(license: tool["license"] as? String, url: tool["url"] as? String ?? "",
                                       brew: strings(tool["brew"]), brewCask: strings(tool["brewCask"]), winget: tool["winget"] as? String,
                                       apt: strings(tool["apt"]), platforms: platforms.isEmpty ? ["mac", "linux", "windows"] : platforms,
                                       system: tool["system"] as? Bool == true, installVia: table(tool["installVia"]))
        }
        for raw in root["groups"] as? [Any] ?? [] {
            guard let group = raw as? [String: Any], let id = group["id"] as? String else { continue }
            let entries: [Entry] = (group["tools"] as? [Any] ?? []).compactMap {
                guard let entry = $0 as? [String: Any], let id = entry["id"] as? String else { return nil }
                return Entry(id: id, optional: entry["optional"] as? Bool == true)
            }
            let model = group["model"] as? String
            content.groups.append(Group(id: id, title: table(group["title"]), summary: table(group["summary"]), download: table(group["download"]),
                                        tools: entries, model: ["transcribe", "translate"].contains(model ?? "") ? model : nil,
                                        menu: strings(group["menu"]).filter { menuKeys.contains($0) }, settings: group["settings"] as? String))
        }
        return content
    }

    static func load(from url: URL? = nil) -> Content {
        guard let url = url ?? fileURL(), let data = try? Data(contentsOf: url), let content = parse(data) else { return Content() }
        return content
    }

    static func text(_ table: [String: String], _ lang: String) -> String {
        Tips.text(table, lang)
    }

    // MARK: Kontrola obsahu

    static func validWinget(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9][A-Za-z0-9.+-]*$"#, options: .regularExpression) != nil
    }
    static func validPackage(_ value: String) -> Bool {
        value.range(of: #"^[A-Za-z0-9][A-Za-z0-9+.-]*$"#, options: .regularExpression) != nil
    }

    static func validate(_ content: Content) -> [String] {
        var errors: [String] = []
        var seen = Set<String>()
        for group in content.groups {
            if !seen.insert(group.id).inserted { errors.append("\(group.id): duplicate id") }
            for lang in languages {
                if (group.title[lang] ?? "").trimmingCharacters(in: .whitespaces).isEmpty { errors.append("\(group.id).title.\(lang)") }
                if (group.summary[lang] ?? "").trimmingCharacters(in: .whitespaces).isEmpty { errors.append("\(group.id).summary.\(lang)") }
                if !group.download.isEmpty, (group.download[lang] ?? "").trimmingCharacters(in: .whitespaces).isEmpty { errors.append("\(group.id).download.\(lang)") }
            }
            for entry in group.tools where content.tools[entry.id] == nil { errors.append("\(group.id): unknown tool \(entry.id)") }
            if Set(group.tools.map { $0.id }).count != group.tools.count { errors.append("\(group.id): tool listed twice") }
        }
        for (name, tool) in content.tools {
            if !tool.url.isEmpty, !tool.url.hasPrefix("https://") { errors.append("\(name): url is not https") }
            if !tool.system, tool.url.isEmpty { errors.append("\(name): no url") }
            for package in tool.apt + tool.brew + tool.brewCask where !validPackage(package) { errors.append("\(name): bad package \(package)") }
            if let winget = tool.winget, !validWinget(winget) { errors.append("\(name): bad winget id") }
        }
        let used = Set(content.groups.flatMap { $0.menu })
        for key in menuKeys where !used.contains(key) { errors.append("menu key \(key) has no group") }
        let inGroups = Set(content.groups.flatMap { $0.tools.map { $0.id } })
        for name in content.tools.keys where !inGroups.contains(name) { errors.append("tool \(name) is in no group") }
        return errors
    }

    // MARK: Skupiny a nástroje na tomto systéme

    static func groupTools(_ group: Group, _ content: Content, platform: String = platform) -> [(id: String, optional: Bool, tool: Tool)] {
        group.tools.compactMap { entry in
            guard let tool = content.tools[entry.id], tool.platforms.contains(platform) else { return nil }
            return (entry.id, entry.optional, tool)
        }
    }

    static func groupApplies(_ group: Group, _ content: Content, platform: String = platform) -> Bool {
        !groupTools(group, content, platform: platform).isEmpty || !group.menu.isEmpty || group.model != nil
    }

    static func groups(_ content: Content, platform: String = platform) -> [Group] {
        content.groups.filter { groupApplies($0, content, platform: platform) }
    }

    /// Zhoda skupín s tabuľkou nástrojov: každý nástroj skupiny je v tabuľke a každý riadok tabuľky je v nejakej skupine alebo v „core“.
    static func checkTables(_ content: Content, platform: String = platform, rowIDs: [String]) -> [String] {
        var errors: [String] = []
        let ids = Set(rowIDs)
        var inGroups = Set<String>()
        for group in content.groups {
            for item in groupTools(group, content, platform: platform) {
                inGroups.insert(item.id)
                if !ids.contains(item.id) { errors.append("\(platform): tool \(item.id) of group \(group.id) is not in the tools table") }
            }
            if let model = group.model, model != "transcribe", !ids.contains("model:" + model) {
                errors.append("\(platform): model row of group \(group.id) is not in the tools table")
            }
        }
        let models = Set(content.groups.compactMap { $0.model })
        for id in rowIDs {
            if id.hasPrefix("model:") {
                if !models.contains(String(id.dropFirst(6))) { errors.append("\(platform): model row \(id) is in no group") }
            } else if !inGroups.contains(id), !content.core.contains(id) {
                errors.append("\(platform): tools table row \(id) is in no group")
            }
        }
        return errors
    }

    // MARK: Stav

    static func groupState(_ group: Group, _ content: Content, states: [String: ToolState], platform: String = platform) -> State {
        let items = groupTools(group, content, platform: platform)
        var missing: [String] = [], optionalMissing: [String] = [], warnings: [String] = []
        for item in items where !item.tool.system {
            let state = states[item.id] ?? ToolState(found: false)
            if !state.found {
                if item.optional { optionalMissing.append(item.id) } else { missing.append(item.id) }
            } else if state.warning, !(group.model == "transcribe" && item.id == "whisper.cpp") {
                warnings.append(item.id)
            }
        }
        if group.model == "transcribe" {
            let whisper = states["whisper.cpp"] ?? ToolState(found: false)
            if !whisper.found || whisper.warning { missing.append("model:transcribe") }
        } else if group.model == "translate" {
            if !(states["model:translate"]?.found ?? false) { missing.append("model:translate") }
        }
        let kind: Kind
        if !missing.isEmpty { kind = .missing }
        else if !warnings.isEmpty { kind = .attention }
        else if items.isEmpty && group.model == nil { kind = .builtin }
        else { kind = .ready }
        return State(kind: kind, missing: missing, optionalMissing: optionalMissing, warnings: warnings)
    }

    static func installableMissing(_ state: State) -> [String] {
        (state.missing + state.optionalMissing).filter { !$0.hasPrefix("model:") }
    }

    // MARK: Príkazy

    static func manualCommand(_ tool: Tool) -> [String]? {
        if !tool.brew.isEmpty { return ["brew", "install"] + tool.brew }
        if !tool.brewCask.isEmpty { return ["brew", "install", "--cask"] + tool.brewCask }
        return nil
    }

    /// `brew install <vzorce>` a `brew install --cask <cask>` (jeden príkaz na druh); bez brew s plnou cestou nič.
    static func brewCommands(_ tools: [Tool], brew: String?) -> [[String]] {
        guard let brew, brew.hasPrefix("/") else { return [] }
        func unique(_ list: [String]) -> [String] {
            var seen = Set<String>()
            return list.filter { validPackage($0) && seen.insert($0).inserted }
        }
        var commands: [[String]] = []
        let formulae = unique(tools.flatMap { $0.brew })
        let casks = unique(tools.flatMap { $0.brewCask })
        if !formulae.isEmpty { commands.append([brew, "install"] + formulae) }
        if !casks.isEmpty { commands.append([brew, "install", "--cask"] + casks) }
        return commands
    }

    static func installPlan(_ group: Group, _ content: Content, state: State, brew: String?) -> Plan {
        let wanted = installableMissing(state).filter { content.tools[$0] != nil }
        let ids = wanted.filter { !(content.tools[$0]!.brew.isEmpty && content.tools[$0]!.brewCask.isEmpty) }
        let run = brewCommands(ids.map { content.tools[$0]! }, brew: brew)
        let covered = run.isEmpty ? Set<String>() : Set(ids)
        return Plan(run: run, settings: state.missing.contains { $0.hasPrefix("model:") }, manual: wanted.filter { !covered.contains($0) })
    }

    static func guide(_ content: Content, state: State) -> [GuideStep] {
        (state.missing + state.optionalMissing).compactMap { id in
            guard let tool = content.tools[id] else { return nil }
            return GuideStep(tool: id, command: manualCommand(tool).map { $0.map { ToolUpdatesText.quote($0) }.joined(separator: " ") },
                             url: tool.url.hasPrefix("https://") ? tool.url : "", license: tool.license, optional: state.optionalMissing.contains(id))
        }
    }

    // MARK: Skrývanie položiek ponúk

    static func parseHidden(_ value: String?) -> Set<String> {
        Set((value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) != nil })
    }

    static func serializeHidden(_ hidden: Set<String>) -> String { hidden.sorted().joined(separator: ",") }

    /// Položka ponuky je skrytá, keď sú skryté VŠETKY skupiny, ktoré ju majú.
    static func menuHidden(_ content: Content, hidden: Set<String>, key: String) -> Bool {
        let owners = content.groups.filter { $0.menu.contains(key) }.map { $0.id }
        return !owners.isEmpty && owners.allSatisfy { hidden.contains($0) }
    }

    static func setGroupHidden(_ hidden: Set<String>, id: String, isHidden: Bool) -> Set<String> {
        var result = hidden
        if isHidden { result.insert(id) } else { result.remove(id) }
        return result
    }

    /// Ktoré položky ponuky ostanú viditeľné: `kinds` = „item“, „hidden“, „sep“. Oddeľovač zmizne na začiatku, na konci a pri susedstve s iným.
    static func tidySeparators(_ kinds: [String]) -> [Bool] {
        var visible = kinds.map { $0 == "item" }
        var lastItem = false
        var pending: Int? = nil
        for (index, kind) in kinds.enumerated() {
            if kind == "sep" {
                if lastItem && pending == nil { pending = index }
            } else if kind == "item" {
                if let p = pending { visible[p] = true; pending = nil }
                lastItem = true
            }
        }
        return visible
    }

    // MARK: Uložené nastavenie

    private static var cached: Content?
    static var content: Content {
        if let cached { return cached }
        let loaded = load()
        cached = loaded
        return loaded
    }

    static var hidden: Set<String> {
        get { parseHidden(UserDefaults.standard.string(forKey: hiddenKey)) }
        set {
            UserDefaults.standard.set(serializeHidden(newValue), forKey: hiddenKey)
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    /// Je položka ponuky s týmto kľúčom skrytá? (Používajú ju ponuky, pravé tlačidlo aj rýchle akcie.)
    static func isMenuHidden(_ key: String) -> Bool {
        menuHidden(content, hidden: hidden, key: key)
    }
}

/// Zloženie príkazu na zobrazenie (rovnaké úvodzovky ako pri Aktualizovať).
enum ToolUpdatesText {
    static func quote(_ part: String) -> String {
        part.range(of: #"^[\w@%+=:,./-]+$"#, options: .regularExpression) != nil ? part : "\"" + part.replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

#if canImport(AppKit)
extension Features {
    /// Okno je otvorené (prvé spustenie: Pomocné nástroje sa nikdy neukážu cez neho).
    /// Okno Funkcie sa zavrelo (prvé spustenie: počká na to prehľad jadra).
    static let closed = Notification.Name("RSCFeaturesClosed")
    static var isOpen: Bool { FeaturesWindowController.shared?.window.isVisible ?? false }

    static func show() {
        let controller = FeaturesWindowController.shared ?? FeaturesWindowController()
        FeaturesWindowController.shared = controller
        controller.refresh()
        NSApp.activate(ignoringOtherApps: true)
        controller.window.makeKeyAndOrderFront(nil)
    }

    /// Stavy nástrojov z riadkov tabuľky Pomocných nástrojov.
    static func states(from rows: [Dependencies.Tool]) -> [String: ToolState] {
        var result: [String: ToolState] = [:]
        for row in rows {
            let id = content.aliases[row.id] ?? row.id
            result[id] = ToolState(found: row.found != nil && row.found != L("zisťujem…"), warning: row.warning != nil)
        }
        return result
    }

    static func title(_ id: String) -> String {
        switch id {
        case "model:transcribe": return L("model na prepis reči")
        case "model:translate": return L("prekladový model")
        default: return id
        }
    }
}

/// Okno „Funkcie a doplnky“: karty skupín, v každej stav, licencie, tlačidlo Nainštalovať (len ak existuje bezpečný spôsob a až po
/// potvrdení presného príkazu), návod ručne a vypínač „Zobrazovať v ponukách“. Stav sa zisťuje na pozadí.
final class FeaturesWindowController: NSObject, NSWindowDelegate {
    static var shared: FeaturesWindowController?
    let window: NSWindow
    private let stack = NSStackView()
    private var states: [String: Features.ToolState]?
    private var expanded = Set<String>()
    private var generation = 0
    private var actions: [ButtonAction] = []

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 640),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = L("Funkcie a doplnky")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 520, height: 360)
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let document = FlippedView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 20, bottom: 16, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: document.topAnchor), stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor), stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),
        ])
        scroll.documentView = document
        let clip = scroll.contentView
        document.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([document.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
                                     document.trailingAnchor.constraint(equalTo: clip.trailingAnchor),
                                     document.topAnchor.constraint(equalTo: clip.topAnchor)])
        window.contentView = scroll
        window.center()
        NotificationCenter.default.addObserver(forName: Features.changed, object: nil, queue: .main) { [weak self] _ in self?.render() }
        NotificationCenter.default.addObserver(forName: ModelDownloads.finished, object: nil, queue: .main) { [weak self] _ in
            if let self, self.window.isVisible { self.refresh() }
        }
    }

    func windowWillClose(_ notification: Notification) {
        generation += 1
        NotificationCenter.default.post(name: Features.closed, object: nil)
    }

    /// Pre test: obrázok okna s danými stavmi nástrojov (bez zobrazenia na obrazovke).
    func snapshot(states fake: [String: Features.ToolState], expanded open: Set<String> = []) -> NSBitmapImageRep? {
        states = fake
        expanded = open
        render()
        window.appearance = NSAppearance(named: .aqua)
        guard let view = window.contentView else { return nil }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    /// Stav nástrojov na pozadí (Ollama sa najprv zistí nanovo); kým nie je známy, karty ukážu „zisťujem stav…“.
    func refresh() {
        generation += 1
        let mine = generation
        states = nil
        render()
        TranslateController.shared.refresh(force: false) { [weak self] _ in
            Dependencies.toolsInBackground { rows in
                guard let self, self.generation == mine else { return }
                self.states = Features.states(from: rows)
                self.render()
            }
        }
    }

    private func label(_ text: String, small: Bool = false, bold: Bool = false, selectable: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = bold ? .boldSystemFont(ofSize: 14) : .systemFont(ofSize: small ? NSFont.smallSystemFontSize : NSFont.systemFontSize)
        if small { field.textColor = .secondaryLabelColor }
        field.isSelectable = selectable
        field.preferredMaxLayoutWidth = 560
        return field
    }

    private func render() {
        actions = []
        for view in stack.arrangedSubviews { stack.removeArrangedSubview(view); view.removeFromSuperview() }
        let content = Features.content
        let intro = label(L("Tu si vyberiete, čo v appke chcete používať. Skupiny sú podľa toho, čo chcete robiť. Nič sa neinštaluje, kým sami nekliknete, a pred každou inštaláciou uvidíte presný príkaz."))
        stack.addArrangedSubview(intro)
        let lang = Lang.current
        let hidden = Features.hidden
        for group in Features.groups(content) {
            stack.addArrangedSubview(card(group, content, lang: lang, hidden: hidden))
        }
        let refresh = NSButton(title: L("Obnoviť"), target: self, action: #selector(refreshTapped))
        let helpers = NSButton(title: L("Pomocné nástroje…"), target: self, action: #selector(helpersTapped))
        let row = NSStackView(views: [refresh, helpers])
        row.spacing = 8
        stack.addArrangedSubview(row)
        stack.layoutSubtreeIfNeeded()
    }

    private func card(_ group: Features.Group, _ content: Features.Content, lang: String, hidden: Set<String>) -> NSView {
        let state = states.map { Features.groupState(group, content, states: $0) }
        let mark = NSImageView()
        let symbol: String, tint: NSColor
        switch state?.kind {
        case .ready?, .builtin?: (symbol, tint) = ("checkmark.circle.fill", .systemGreen)
        case .attention?: (symbol, tint) = ("exclamationmark.triangle.fill", .systemOrange)
        case .missing?: (symbol, tint) = ("xmark.circle.fill", .systemRed)
        case nil: (symbol, tint) = ("ellipsis.circle", .secondaryLabelColor)
        }
        mark.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        mark.contentTintColor = tint
        let head = NSStackView(views: [mark, label(Features.text(group.title, lang), bold: true)])
        head.spacing = 8
        var views: [NSView] = [head, label(Features.text(group.summary, lang), small: true)]
        views.append(label(statusText(state), small: state?.kind == .ready || state?.kind == .builtin))
        let tools = Features.groupTools(group, content).filter { !$0.tool.system }
        if !tools.isEmpty {
            let named = tools.map { item in item.tool.license.map { "\(item.id) – \(L("licencia")) \($0)" } ?? item.id }.joined(separator: ", ")
            views.append(label(L("Programy mimo appky (nie sú jej súčasťou): \(named)"), small: true))
        }
        let download = Features.text(group.download, lang)
        if !download.isEmpty { views.append(label(L("Veľkosť sťahovania: \(download)"), small: true)) }
        var buttons: [NSView] = []
        if let state {
            let plan = Features.installPlan(group, content, state: state, brew: RsyncInstaller.brewPath)
            if !plan.run.isEmpty {
                buttons.append(button(L("Nainštalovať")) { [weak self] in self?.install(group, plan: plan, lang: lang) })
            }
            if plan.run.isEmpty, (state.missing + state.optionalMissing).contains("Ollama") {   // bez Homebrew: stránka na stiahnutie
                buttons.append(button(OllamaInstall.title) { OllamaInstall.run() })
            }
            if state.kind == .missing || state.kind == .attention || !state.optionalMissing.isEmpty {
                let open = expanded.contains(group.id)
                buttons.append(button(open ? L("Skryť návod") : L("Ako na to ručne")) { [weak self] in
                    guard let self else { return }
                    if open { self.expanded.remove(group.id) } else { self.expanded.insert(group.id) }
                    self.render()
                })
            }
            if let tab = group.settings {
                buttons.append(button(tab == "ai" ? L("Nastavenia AI…") : L("Nastavenia modelu…")) { Features.openSettings(tab: tab) })
            }
            if expanded.contains(group.id) { views.append(guideView(group, content, state: state, plan: plan)) }
        }
        if !buttons.isEmpty {
            let row = NSStackView(views: buttons)
            row.spacing = 8
            views.append(row)
        }
        if !group.menu.isEmpty {
            let toggle = NSButton(checkboxWithTitle: L("Zobrazovať v ponukách"), target: nil, action: nil)
            toggle.state = hidden.contains(group.id) ? .off : .on
            let action = ButtonAction { [weak toggle] in
                guard let toggle else { return }
                Features.hidden = Features.setGroupHidden(Features.hidden, id: group.id, isHidden: toggle.state == .off)
            }
            actions.append(action)
            toggle.target = action
            toggle.action = #selector(ButtonAction.fire)
            views.append(toggle)
        }
        let inner = NSStackView(views: views)
        inner.orientation = .vertical
        inner.alignment = .leading
        inner.spacing = 5
        inner.edgeInsets = NSEdgeInsets(top: 10, left: 12, bottom: 10, right: 12)
        let box = CardView()
        inner.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(inner)
        NSLayoutConstraint.activate([
            inner.topAnchor.constraint(equalTo: box.topAnchor), inner.bottomAnchor.constraint(equalTo: box.bottomAnchor),
            inner.leadingAnchor.constraint(equalTo: box.leadingAnchor), inner.trailingAnchor.constraint(equalTo: box.trailingAnchor),
            box.widthAnchor.constraint(equalToConstant: 600),
        ])
        return box
    }

    private func statusText(_ state: Features.State?) -> String {
        guard let state else { return L("zisťujem stav…") }
        let names = { (ids: [String]) in ids.map { Features.title($0) }.joined(separator: ", ") }
        switch state.kind {
        case .builtin: return L("súčasť systému – nič netreba inštalovať")
        case .ready: return L("pripravené") + (state.optionalMissing.isEmpty ? "" : "; " + L("nepovinné, chýba: \(names(state.optionalMissing))"))
        case .attention: return L("pozor: \(names(state.warnings))") + (state.optionalMissing.isEmpty ? "" : "; " + L("nepovinné, chýba: \(names(state.optionalMissing))"))
        case .missing: return L("chýba: \(names(state.missing))") + (state.optionalMissing.isEmpty ? "" : "; " + L("nepovinné, chýba: \(names(state.optionalMissing))"))
        }
    }

    private func guideView(_ group: Features.Group, _ content: Features.Content, state: Features.State, plan: Features.Plan) -> NSView {
        var lines: [String] = []
        for step in Features.guide(content, state: state) {
            var line = "• " + step.tool + (step.optional ? " (" + L("nepovinné") + ")" : "") + ": "
            if let command = step.command { line += L("v Termináli spustite") + " " + command + (step.url.isEmpty ? "" : " " + L("alebo stiahnite zo stránky") + " " + step.url) }
            else { line += step.url.isEmpty ? "" : L("stiahnite zo stránky") + " " + step.url }
            lines.append(line)
        }
        if RsyncInstaller.brewPath == nil, !lines.isEmpty { lines.append("• Homebrew: " + L("najprv ho nainštalujte zo stránky") + " https://brew.sh") }
        if state.missing.contains(where: { $0.hasPrefix("model:") }) {
            lines.append("• " + L("Model sa nesťahuje sám: otvorte Nastavenia modelu… a stiahnite ho tam."))
        }
        lines.append(L("Potom v tomto okne kliknite na Obnoviť."))
        let field = label(lines.joined(separator: "\n"), small: true, selectable: true)
        field.allowsEditingTextAttributes = true
        return field
    }

    private func button(_ title: String, _ action: @escaping () -> Void) -> NSButton {
        let handler = ButtonAction(action)
        actions.append(handler)
        let button = NSButton(title: title, target: handler, action: #selector(ButtonAction.fire))
        button.bezelStyle = .rounded
        button.controlSize = .small
        return button
    }

    /// Presný príkaz najprv; spustí sa až po potvrdení, viditeľne v Termináli.
    private func install(_ group: Features.Group, plan: Features.Plan, lang: String) {
        let shown = plan.run.map { $0.map { ToolUpdatesText.quote($0) }.joined(separator: " ") }.joined(separator: "\n")
        let alert = NSAlert()
        alert.messageText = L("Nainštalovať: \(Features.text(group.title, lang))?")
        alert.informativeText = (plan.run.count > 1 ? L("Spustia sa tieto príkazy v Termináli (Homebrew):") : L("Spustí sa tento príkaz v Termináli (Homebrew):"))
            + "\n\n" + shown + "\n\n" + L("Nič sa nezmení, kým to nepotvrdíte.")
        alert.addButton(withTitle: L("Nainštalovať"))
        alert.addButton(withTitle: L("Zrušiť"))
        if plan.run.contains(where: { $0.contains("ollama") }) {   // inštalácia Ollamy: predvolené Zrušiť
            alert.buttons[0].keyEquivalent = ""
            alert.buttons[1].keyEquivalent = "\r"
        }
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runKeyed() == .alertFirstButtonReturn else { return }
        ToolUpdates.runInTerminal(plan.run, title: Features.text(group.title, lang), install: true)
    }

    @objc private func refreshTapped() { refresh() }
    @objc private func helpersTapped() { Dependencies.show() }
}

/// Karta skupiny: zaoblený rám s jemným pozadím (farby sa berú pri každom kreslení, aby sedeli aj pri tmavom vzhľade).
private final class CardView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        NSColor.controlBackgroundColor.setFill()
        path.fill()
        NSColor.separatorColor.setStroke()
        path.stroke()
    }
}

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class ButtonAction: NSObject {
    private let body: () -> Void
    init(_ body: @escaping () -> Void) { self.body = body }
    @objc func fire() { body() }
}

extension Features {
    /// Nastavenia modelu / AI: „whisper“ a „translate“ sú podkarty Nastavenia → AI.
    static func openSettings(tab: String) {
        (NSApp.delegate as? AppDelegate)?.openAISettings(tab: tab)
    }
}
#endif
