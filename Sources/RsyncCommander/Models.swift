import AppKit

enum JobMode: String, CaseIterable, Codable, Identifiable {
    case copy, move, mirror, verify

    var id: String { rawValue }

    var title: String {
        switch self {
        case .copy: return L("Kopírovať")
        case .move: return L("Presunúť")
        case .mirror: return L("Zrkadliť")
        case .verify: return L("Overiť")
        }
    }

    var explanation: String {
        switch self {
        case .copy:
            return L("Skopíruje vybrané položky do cieľa. V cieli sa nič nemaže, existujúce zhodné súbory sa preskočia.")
        case .move:
            return L("Skopíruje položky do cieľa a potom ich zmaže zo zdroja. Ak je zapnuté overenie, zdroj sa zmaže až po úspešnom overení.")
        case .mirror:
            return L("Urobí z cieľa presnú kópiu zdroja – v cieli ZMAŽE všetko, čo v zdroji nie je (--delete).")
        case .verify:
            return L("Nič nekopíruje. Porovná zdroj s cieľom podľa kontrolných súčtov a vypíše rozdiely.")
        }
    }
}

struct JobOptions: Codable, Equatable {
    var mode: JobMode = .copy
    var sources: [String] = []
    var destination: String = ""

    /// Po prenose spustí druhý prechod s --checksum a porovná výsledok.
    var verifyAfter = true
    /// Pri priečinkoch kopíruje ich obsah (zdroj/), nie priečinok samotný.
    var contentsOnly = false
    var dryRun = false
    /// MB/s, 0 = bez limitu.
    var bwlimitMB: Double = 0

    var archive = true
    var compress = false
    var partial = true
    var checksumCompare = false
    var xattrs = false
    var excludeDSStore = true
    var excludes = ""
    var extraArgs = ""

    var openTerminal = false
    /// Zoznam súborov (cesty vzhľadom na zdroj) pre --files-from; používa ho porovnanie priečinkov.
    var filesFromPath: String?
    /// Odpoveď na otázku pred prepísaním: súbory, ktoré v cieli už sú, nechať tak (--ignore-existing).
    var ignoreExisting: Bool?
    /// Odpoveď na otázku pred prepísaním: neprepisovať súbory, ktoré sú v cieli novšie (--update).
    var updateOnly: Bool?
    /// Súbor so vzormi (--exclude-from) pre položky, ktoré používateľ pri otázke o prepísaní preskočil.
    var skipListPath: String?

    var excludePatterns: [String] {
        var list = excludes
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if excludeDSStore { list.insert(".DS_Store", at: 0) }
        return list
    }

    var shortTitle: String {
        let first = sources.first.map { ($0 as NSString).lastPathComponent } ?? "?"
        let more = sources.count > 1 ? " +\(sources.count - 1)" : ""
        let trimmed = destination.hasSuffix("/") && destination.count > 1 ? String(destination.dropLast()) : destination
        let dest = RsyncCommand.isRemote(destination) ? destination : (trimmed as NSString).lastPathComponent
        return "\(mode.title): \(first)\(more) → \(dest)"
    }
}

enum Phase: Equatable {
    case transfer(removeSources: Bool)
    case verify
    case cleanup

    var title: String {
        switch self {
        case .transfer(let remove): return remove ? L("Mazanie zdroja") : L("Prenos")
        case .verify: return L("Overovanie")
        case .cleanup: return L("Upratovanie")
        }
    }
}

/// Uložené predvoľby a naposledy použité ciele.
enum Preferences {
    private static let optionsKey = "lastOptions"
    private static let recentsKey = "recentDestinations"

    static func loadOptions() -> JobOptions {
        guard let data = UserDefaults.standard.data(forKey: optionsKey),
              var opts = try? JSONDecoder().decode(JobOptions.self, from: data) else {
            return JobOptions()
        }
        opts.sources = []
        opts.destination = ""
        opts.dryRun = false
        opts.filesFromPath = nil
        opts.ignoreExisting = nil
        opts.updateOnly = nil
        opts.skipListPath = nil
        return opts
    }

    static func save(_ options: JobOptions) {
        if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: optionsKey)
        }
        var recents = recentDestinations.filter { $0 != options.destination }
        recents.insert(options.destination, at: 0)
        UserDefaults.standard.set(Array(recents.prefix(8)), forKey: recentsKey)
    }

    /// Ikona v menu lište. Keď je vypnutá, appka ostáva v Docku ako bežná aplikácia.
    static var showMenuBarIcon: Bool {
        get { UserDefaults.standard.object(forKey: "showMenuBarIcon") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "showMenuBarIcon") }
    }

    // MARK: Obľúbené miesta v ponuke panela

    private static let favoritesKey = "favorites"

    static var defaultFavorites: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [home.path] + ["Desktop", "Documents", "Downloads"].map { home.appendingPathComponent($0).path }
    }

    static var favorites: [String] {
        get { UserDefaults.standard.stringArray(forKey: favoritesKey) ?? defaultFavorites }
        set { UserDefaults.standard.set(newValue, forKey: favoritesKey) }
    }

    static func resetFavorites() {
        UserDefaults.standard.removeObject(forKey: favoritesKey)
    }

    /// Radenie obľúbených: podľa abecedy, alebo vo vlastnom poradí, v akom sú uložené.
    static var favoritesAlphabetical: Bool {
        get { UserDefaults.standard.bool(forKey: "favoritesAlphabetical") }
        set { UserDefaults.standard.set(newValue, forKey: "favoritesAlphabetical") }
    }

    /// Obľúbené rozdelené na priečinky a servery, v nastavenom poradí.
    static func orderedFavorites() -> (folders: [String], servers: [String]) {
        var folders = favorites.filter { !RsyncCommand.isRemote($0) }
        var servers = favorites.filter { RsyncCommand.isRemote($0) }
        if favoritesAlphabetical {
            let byTitle: (String, String) -> Bool = {
                favoriteTitle($0).localizedStandardCompare(favoriteTitle($1)) == .orderedAscending
            }
            folders.sort(by: byTitle)
            servers.sort(by: byTitle)
        }
        return (folders, servers)
    }

    /// Krátky názov priečinka do viet typu „Pridať „X“ do obľúbených“.
    static func shortName(_ path: String) -> String {
        let title = favoriteTitle(path)
        return title.components(separatedBy: "  —  ").first ?? title
    }

    /// Vlastné názvy obľúbených položiek: cesta alebo adresa servera → názov.
    static var favoriteNames: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "favoriteNames") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "favoriteNames") }
    }

    static func favoriteTitle(_ path: String) -> String {
        // Vlastný názov má prednosť a zobrazí sa sám; adresa či cesta je v bubline položky.
        if let name = favoriteNames[path], !name.isEmpty { return name }
        let home = FileManager.default.homeDirectoryForCurrentUser
        switch path {
        case home.path: return L("Domov")
        case home.appendingPathComponent("Desktop").path: return L("Plocha")
        case home.appendingPathComponent("Documents").path: return L("Dokumenty")
        case home.appendingPathComponent("Downloads").path: return L("Stiahnuté")
        case "/": return L("Počítač (/)")
        default: break
        }
        if RsyncCommand.isRemote(path) { return path }
        let name = (path as NSString).lastPathComponent
        // Pri rovnakých názvoch pomôže vidieť aj nadradený priečinok.
        let parent = ((path as NSString).deletingLastPathComponent as NSString).lastPathComponent
        return parent.isEmpty || parent == "/" ? name : "\(name)  —  \(parent)"
    }

    /// Pred kopírovaním a presunom zistiť, čo by sa v cieli prepísalo, a opýtať sa.
    static var askBeforeOverwrite: Bool {
        get { UserDefaults.standard.object(forKey: "askBeforeOverwrite") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "askBeforeOverwrite") }
    }

    /// Fronta: ďalší prenos počká, kým dobehne ten, čo práve beží.
    static var queueTransfers: Bool {
        get { UserDefaults.standard.bool(forKey: "queueTransfers") }
        set { UserDefaults.standard.set(newValue, forKey: "queueTransfers") }
    }

    /// Vzhľad okien: "system", "light" alebo "dark".
    static var appearance: String {
        get { UserDefaults.standard.string(forKey: "appearance") ?? "system" }
        set { UserDefaults.standard.set(newValue, forKey: "appearance") }
    }

    static func applyAppearance() {
        switch appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    static var recentDestinations: [String] {
        UserDefaults.standard.stringArray(forKey: recentsKey) ?? []
    }
}
