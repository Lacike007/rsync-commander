// Len macOS (BoundedProcess a okná potrebujú AppKit).
#if canImport(AppKit)
import AppKit

/// Novšie verzie pomocných nástrojov podľa Homebrew, ktorým boli nainštalované. Pýta sa len Homebrew (`brew outdated --json=v2`,
/// z jeho lokálnych zoznamov: bez `brew update`, bez siete), nič sa nesťahuje ani neinštaluje. Výsledok je „je novšia verzia X“,
/// „aktuálna“ alebo „nedá sa zistiť“ (ručne nainštalovaný nástroj je vždy „nedá sa zistiť“).
/// Čisté funkcie (rozbor výstupu, týždenný plán, uložený výsledok) sú oddelené od spúšťania, aby sa dali skúšať.
enum ToolLatest {
    enum Kind: String { case newer, current, unknown }
    struct Result: Equatable {
        var kind: Kind = .unknown
        var version: String = ""
    }
    static let unknown = Result()

    static let week: TimeInterval = 7 * 24 * 3600
    private static let lastKey = "lastToolCheck", storedKey = "toolLatest"

    // MARK: Týždenný plán

    /// Má sa týždenná kontrola spustiť? Čistá funkcia. Neznámy čas poslednej kontroly = áno; posledná kontrola „v budúcnosti“
    /// (hodiny sa vrátili späť) = áno, aby sa kontrola nikdy nezasekla.
    static func weeklyDue(last: Date?, now: Date, interval: TimeInterval = week) -> Bool {
        guard let last, last.timeIntervalSince1970 > 0 else { return true }
        if last > now.addingTimeInterval(3600) { return true }
        return now.timeIntervalSince(last) >= interval
    }

    // MARK: Rozbor výstupu Homebrew

    /// Verzia z cudzieho výstupu na zobrazenie: len bežné znaky a rozumná dĺžka, inak prázdny text.
    static func cleanShown(_ text: String) -> String {
        text.range(of: #"\A[0-9][A-Za-z0-9.+~_-]{0,39}\z"#, options: .regularExpression) != nil ? text : ""
    }

    /// Z výstupu `brew outdated --json=v2` názov → najnovšia verzia, len pre `names` (čokoľvek iné sa zahodí). nil = výstup nie je
    /// použiteľný JSON (potom sa nedá povedať nič, ani „aktuálna“). Obrovský alebo nezmyselný vstup nepadne.
    static func parseBrewOutdated(_ data: Data, names: Set<String>) -> [String: String]? {
        guard data.count <= 2 * 1024 * 1024,
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              object["formulae"] != nil || object["casks"] != nil else { return nil }
        var found: [String: String] = [:]
        for key in ["formulae", "casks"] {
            guard let list = object[key] as? [Any] else { continue }
            for case let item as [String: Any] in list.prefix(2000) {
                guard let name = item["name"] as? String ?? item["token"] as? String, names.contains(name),
                      let current = item["current_version"] as? String else { continue }
                let shown = cleanShown(current)
                if !shown.isEmpty { found[name] = shown }
            }
        }
        return found
    }

    /// Prostredie pre `brew`: najmenšie, bez automatickej aktualizácie a štatistík.
    static func brewEnvironment(_ source: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env = ToolUpdates.safeEnvironment(source)
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        env["HOMEBREW_NO_ANALYTICS"] = "1"
        env["HOMEBREW_NO_ENV_HINTS"] = "1"
        env["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
        return env
    }

    /// Príkazy (bez shellu), ktorými sa Homebrew pýta na zastarané balíky: jeden pre vzorce, jeden pre cask-y.
    static func brewCommands(brew: String, formulae: [String], casks: [String]) -> [(kind: String, command: [String])] {
        guard brew.hasPrefix("/") else { return [] }
        var list: [(String, [String])] = []
        if !formulae.isEmpty { list.append(("formulae", [brew, "outdated", "--json=v2", "--formula"] + formulae)) }
        if !casks.isEmpty { list.append(("casks", [brew, "outdated", "--json=v2", "--cask"] + casks)) }
        return list
    }

    /// Spustí Homebrew a vyhodnotí; volať z vlákna na pozadí. `run` je vložené kvôli testom: (príkaz) → výstup alebo nil.
    static func check(entries: [(name: String, manager: ToolUpdates.Manager)], brew: String?,
                      run: (([String]) -> Data?)? = nil) -> [String: Result] {
        var results: [String: Result] = [:]
        for entry in entries { results[entry.name] = unknown }
        guard let brew else { return results }
        let run = run ?? { command in
            BoundedProcess.run(path: command[0], arguments: Array(command.dropFirst()), environment: brewEnvironment(),
                               timeout: 60, wantStderr: false, cap: 2 * 1024 * 1024)?.out
        }
        var byFormula: [String: String] = [:], byCask: [String: String] = [:]   // názov balíka → názov nástroja
        for entry in entries {
            switch entry.manager {
            case .homebrewFormula(let package): byFormula[package] = entry.name
            case .homebrewCask(let package): byCask[package] = entry.name
            case .manual: break
            }
        }
        for item in brewCommands(brew: brew, formulae: byFormula.keys.sorted(), casks: byCask.keys.sorted()) {
            let owners = item.kind == "formulae" ? byFormula : byCask
            guard let data = run(item.command), let outdated = parseBrewOutdated(data, names: Set(owners.keys)) else { continue }
            for (package, tool) in owners {
                if let version = outdated[package] { results[tool] = Result(kind: .newer, version: version) }
                else { results[tool] = Result(kind: .current) }
            }
        }
        return results
    }

    // MARK: Uložený výsledok

    static func serialize(_ results: [String: Result], installed: [String: String], now: Date) -> String {
        var tools: [String: Any] = [:]
        for (name, result) in results { tools[name] = ["kind": result.kind.rawValue, "version": result.version, "installed": installed[name] ?? ""] }
        let data = (try? JSONSerialization.data(withJSONObject: ["checked": now.timeIntervalSince1970, "tools": tools], options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    /// Uložený výsledok späť; poškodené alebo cudzie údaje = prázdny výsledok.
    static func parse(_ text: String?) -> (checked: Date?, results: [String: Result], installed: [String: String]) {
        guard let text, text.utf8.count <= 64 * 1024, let data = text.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tools = object["tools"] as? [String: Any] else { return (nil, [:], [:]) }
        var results: [String: Result] = [:], installed: [String: String] = [:]
        for (name, value) in tools.prefix(64) {
            guard name.count <= 40, let item = value as? [String: Any], let raw = item["kind"] as? String, let kind = Kind(rawValue: raw) else { continue }
            let shown = kind == .newer ? cleanShown(item["version"] as? String ?? "") : ""
            if kind == .newer && shown.isEmpty { continue }
            results[name] = Result(kind: kind, version: shown)
            let then = item["installed"] as? String ?? ""
            installed[name] = then.count <= 40 ? then : ""
        }
        var checked: Date?
        if let seconds = object["checked"] as? Double, seconds.isFinite, seconds > 0 { checked = Date(timeIntervalSince1970: seconds) }
        return (checked, results, installed)
    }

    /// Uložený výsledok sa ukáže len vtedy, keď je nástroj stále v tej verzii, pri ktorej sa kontrolovalo.
    static func visible(_ results: [String: Result], installedThen: [String: String], name: String, installedNow: String) -> Result {
        guard let result = results[name], !installedNow.isEmpty, installedThen[name] == installedNow else { return unknown }
        return result
    }

    // MARK: Nastavenia a beh na pozadí

    static var weeklyEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "weeklyToolCheck") as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: "weeklyToolCheck") }
    }

    static var stored: (checked: Date?, results: [String: Result], installed: [String: String]) {
        parse(UserDefaults.standard.string(forKey: storedKey))
    }

    static func store(_ results: [String: Result], installed: [String: String]) {
        guard !results.isEmpty else { return }
        let now = Date()
        UserDefaults.standard.set(serialize(results, installed: installed, now: now), forKey: storedKey)
        UserDefaults.standard.set(now, forKey: lastKey)
    }

    /// Nástroje, ktoré sa dajú skontrolovať: (názov, správca balíkov) z `Dependencies.baseTools()`; spúšťa verzie → z vlákna na pozadí.
    static func entriesAndVersions() -> (entries: [(name: String, manager: ToolUpdates.Manager)], installed: [String: String]) {
        var entries: [(name: String, manager: ToolUpdates.Manager)] = []
        var installed: [String: String] = [:]
        for tool in Dependencies.tools() {
            guard let spec = ToolUpdates.spec(named: tool.name), tool.path != nil, !tool.version.isEmpty else { continue }
            entries.append((tool.name, ToolUpdates.detectManager(path: tool.path ?? "", spec: spec)))
            installed[tool.name] = ToolUpdates.format(tool.version, tool.name)
        }
        return (entries, installed)
    }

    /// Pri štarte (po chvíli): najviac raz za 7 dní, len keď je to v Nastaveniach zapnuté (predvolene vypnuté); na pozadí, potichu,
    /// výsledok sa len uloží. Zároveň (raz za deň) obnoví podpísaný zoznam najnižších bezpečných verzií.
    static func runAtLaunch() {
        let defaults = UserDefaults.standard
        let weekly = weeklyEnabled && weeklyDue(last: defaults.object(forKey: lastKey) as? Date, now: Date())
        ToolMinimums.refreshIfNeeded(force: false, allowed: weeklyEnabled || Preferences.checkForUpdates) { _ in }
        guard weekly else { return }
        DispatchQueue.global(qos: .utility).async {
            let gathered = entriesAndVersions()
            let results = check(entries: gathered.entries, brew: RsyncInstaller.brewPath)
            DispatchQueue.main.async { store(results, installed: gathered.installed) }
        }
    }
}
#endif
