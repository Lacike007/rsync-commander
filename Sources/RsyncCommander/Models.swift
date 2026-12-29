#if canImport(AppKit)
import AppKit
#else
import Foundation
#endif
#if os(Windows)
import WinSDK
#endif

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

/// Uložené heslá k serverom: zakázať ich môže správca pre celý počítač (súbor patrí rootovi / správcovi)
/// riadkom „saved-passwords = off“ v /etc/rsync-commander/policy.conf (vo Windowse %ProgramData%\Rsync Commander\
/// policy.conf), alebo jeden používateľ premennou RSCC_SAVED_PASSWORDS=off (tak ju posiela aj rscc cez ssh).
/// Potom sa heslo z peňaženky nečíta ani neukladá – pýta sa zakaždým.
enum PasswordPolicy {
    static var file: String {
        #if os(Windows)
        // ProgramData od Windowsu, nie z premennej prostredia (tú si používateľ nastaví sám a obišiel by zákaz).
        var raw: PWSTR?
        var programData = "C:\\ProgramData"
        var folder = FOLDERID_ProgramData
        if SHGetKnownFolderPath(&folder, 0, nil, &raw) == S_OK, let raw {
            programData = String(decodingCString: raw, as: UTF16.self)
            CoTaskMemFree(raw)
        }
        return programData + "\\Rsync Commander\\policy.conf"
        #else
        return "/etc/rsync-commander/policy.conf"
        #endif
    }

    static func value(_ key: String, in text: String) -> String? {
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
            let parts = line.split(separator: "=", maxSplits: 1)
            if parts.count == 2, parts[0].trimmingCharacters(in: .whitespaces).lowercased() == key {
                return parts[1].trimmingCharacters(in: .whitespaces).lowercased()
            }
        }
        return nil
    }

    static let offValues: Set<String> = ["off", "no", "false", "0", "never"]

    /// Zákaz správcu pre celý počítač (policy.conf).
    static var machineAllowed: Bool {
        guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return true }
        return !offValues.contains(value("saved-passwords", in: text) ?? "")
    }

    /// Osobné nastavenie používateľa („Ukladať heslá k serverom“) – vypnúť si ho môže každý sám, bez správcu.
    static let personalKey = "saveServerPasswords"
    static var personalAllowed: Bool {
        get { UserDefaults.standard.object(forKey: personalKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: personalKey) }
    }

    static var savedPasswordsAllowed: Bool {
        if let env = ProcessInfo.processInfo.environment["RSCC_SAVED_PASSWORDS"],
           offValues.contains(env.trimmingCharacters(in: .whitespaces).lowercased()) {
            return false
        }
        return personalAllowed && machineAllowed
    }

    /// Obsah policy.conf pre zmenu správcom (len pevný text, nič od používateľa).
    static func fileContents(allowed: Bool) -> String {
        "# Rsync Commander – nastavenie správcu pre celý počítač\nsaved-passwords = \(allowed ? "on" : "off")\n"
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
    /// Symbolické odkazy sa neprenášajú (rsync bez -l); pre MCP – odkaz by presmeroval neskorší prenos.
    var noLinks: Bool?
    /// Odpoveď na otázku pred prepísaním: neprepisovať súbory, ktoré sú v cieli novšie (--update).
    var updateOnly: Bool?
    /// Odkazy mimo prenášaného stromu sa nepreberú (--safe-links); pridáva sa až za rozdelené voľby navyše.
    var safeLinks: Bool?
    /// Súbor so vzormi (--exclude-from) pre položky, ktoré používateľ pri otázke o prepísaní preskočil.
    var skipListPath: String?
    /// Zoznam vyššie vznikol z odpovede „Preskočiť“ (nie z chránených vzorov): s openrsync sa prenos nespustí.
    var skippedByAnswer: Bool?
    /// Cesty v cieli, ktoré zrkadlenie nesmie zmazať (pozri TransferGuard.aliasedNames); etapa prenosu cez tento počítač
    /// ich dostane od neho, ostatné si úloha zistí sama.
    var protectedPaths: [String]?
    /// Súbor s pravidlami pre tieto cesty (--filter=merge); zapíše ho úloha pri spustení.
    var protectListPath: String?
    /// Server nemá rsync: prenos cez tar a ssh (bez overenia, súbory v cieli sa prepíšu).
    var viaSSH: Bool?
    /// Server → server cez tento počítač (A → dočasný priečinok → B) namiesto priameho prenosu z A na B.
    var viaMac: Bool?
    /// Zálohy so starými verziami: prepísané a zmazané súbory sa presunú do tohto priečinka v cieli
    /// (relatívna cesta, napr. „_verzie/2026-12-12_1500“; rsync --backup --backup-dir).
    var backupDir: String?
    /// Zálohy na disk: rozrobené súbory idú do DiskBackup.tempFolder v cieli (rsync --temp-dir). Po vytiahnutí disku tam
    /// ostanú a ďalšia záloha ich zmaže; inak by sa skryté zvyšky hromadili medzi zálohovanými súbormi.
    var ownTempDir: Bool?
    /// Zálohy do nového priečinka pri každom behu: nezmenené súbory sa len prepoja s predošlou zálohou
    /// („../2026-12-11_1500“, rsync --link-dest), takže nezaberajú miesto znova.
    var linkDest: String?
    /// Korene sieťových diskov (/Volumes/zdielane), na ktorých prenos pri vytvorení ležal. Pred spustením musia byť
    /// stále pripojené ako sieťové disky – inak by rsync zapisoval na tento počítač.
    var networkRoots: [String]?
    /// Server a zdieľanie každého koreňa („server|zdielanie“), aby na jeho mieste nebol pripojený iný server.
    var networkSources: [String: String]?
    /// Vlastný názov prenosu v okne Prenosy (záloha na disk: „Záloha: <disk>“).
    var title: String?

    /// Priečinok verzií: len bezpečná relatívna cesta (písmená, číslice, . _ -, bez „..“) – hodnota môže prísť
    /// z uložených nastavení alebo z iného programu a ide rovno do príkazu rsyncu.
    static func isSafeBackupDir(_ value: String) -> Bool {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-/"))
        let parts = value.split(separator: "/", omittingEmptySubsequences: false)
        // Dočasný priečinok ďalšieho spustenia (VersionRuns) je o príponu dlhší než ten od používateľa.
        return !value.isEmpty && value.count <= (value.contains(VersionRuns.mark) ? 260 : 200) && !value.hasPrefix("/") && !value.hasPrefix("-")
            && value.unicodeScalars.allSatisfy { allowed.contains($0) && $0.isASCII }
            && parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    /// Predošlá záloha pre --link-dest: presne „../meno“ (sused v tom istom priečinku záloh).
    static func isSafeLinkDest(_ value: String) -> Bool {
        guard value.hasPrefix("../") else { return false }
        let name = String(value.dropFirst(3))
        return !name.contains("/") && isSafeBackupDir(name)
    }

    var excludePatterns: [String] {
        var list = excludes
            .split(whereSeparator: { $0 == "," || $0 == "\n" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if excludeDSStore { list.insert(".DS_Store", at: 0) }
        return list
    }

    var shortTitle: String {
        if let title { return title }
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
/// Kde appka drží svoje súbory. Na macOS v `~/Library`, na Linuxe podľa zvyklostí XDG.
enum AppPaths {
    /// Prenosná verzia (Windows, Linux): priečinok appky so značkou portable.txt, ktorý jadru odovzdá okno alebo rscc
    /// v premennej RSC_PORTABLE_DIR (linux/rsc_paths.py). Platí len absolútna cesta, kde značka naozaj je.
    static var portableRoot: URL? {
        #if os(macOS)
        return nil
        #else
        guard let given = ProcessInfo.processInfo.environment["RSC_PORTABLE_DIR"], !given.isEmpty,
              given.hasPrefix("/") || Platform.isLocalDrivePath(given) else { return nil }
        let root = URL(fileURLWithPath: given, isDirectory: true)
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: root.appendingPathComponent("portable.txt").path, isDirectory: &isFolder),
              !isFolder.boolValue else { return nil }
        return root
        #endif
    }

    /// Logy prenosov.
    static var logs: URL {
        if let root = portableRoot {
            // Prenosná verzia: <priečinok appky>/data/logs (to isté miesto ukazuje okno aj rscc mcp).
            return root.appendingPathComponent("data", isDirectory: true).appendingPathComponent("logs", isDirectory: true)
        }
        #if os(macOS)
        return FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Logs/RsyncCommander", isDirectory: true)
        #elseif os(Windows)
        // %LOCALAPPDATA%\Rsync Commander\Logs – miesto pre dáta, ktoré sa nesynchronizujú medzi počítačmi.
        let local = ProcessInfo.processInfo.environment["LOCALAPPDATA"]
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("AppData\\Local").path
        return URL(fileURLWithPath: local, isDirectory: true).appendingPathComponent("Rsync Commander", isDirectory: true)
            .appendingPathComponent("Logs", isDirectory: true)
        #else
        let custom = ProcessInfo.processInfo.environment["XDG_STATE_HOME"] ?? ""
        let state = custom.hasPrefix("/") ? URL(fileURLWithPath: custom, isDirectory: true)
            : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/state", isDirectory: true)
        return state.appendingPathComponent("rsynccommander/logs", isDirectory: true)
        #endif
    }
}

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
        opts.skippedByAnswer = nil
        opts.viaMac = nil
        opts.networkRoots = nil
        opts.networkSources = nil
        return opts
    }

    static func save(_ options: JobOptions) {
        if let data = try? JSONEncoder().encode(options) {
            UserDefaults.standard.set(data, forKey: optionsKey)
        }
        // Vypnuté: nič sa nepamätá. Uchováva sa najviac 20, ukazuje sa toľko, koľko je v Nastaveniach.
        guard recentLimit > 0 else { return }
        var recents = (UserDefaults.standard.stringArray(forKey: recentsKey) ?? []).filter { $0 != options.destination }
        recents.insert(options.destination, at: 0)
        UserDefaults.standard.set(Array(recents.prefix(recentLimitChoices.last ?? 20)), forKey: recentsKey)
    }

    /// Pri odchode panela zo sieťového disku ponúknuť jeho vysunutie (predvolene vypnuté).
    static var offerEjectOnLeave: Bool {
        get { UserDefaults.standard.bool(forKey: "offerEjectOnLeave") }
        set { UserDefaults.standard.set(newValue, forKey: "offerEjectOnLeave") }
    }

    /// Ikona v menu lište. Keď je vypnutá, appka ostáva v Docku ako bežná aplikácia.
    static var showMenuBarIcon: Bool {
        get { UserDefaults.standard.object(forKey: "showMenuBarIcon") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "showMenuBarIcon") }
    }

    #if canImport(AppKit)
    /// Pri mazaní ponúkať aj „Prepísať a zmazať“ (predvolene zapnuté). Uložené v rscc-tui.json,
    /// aby rovnako platilo pre rscc rm a rscc ui (tam sa dá prepnúť tiež). Len okno na macOS.
    static var offerOverwriteDelete: Bool {
        get { TerminalCommand.sharedFlag("offerOverwriteDelete", fallback: true) }
        set { TerminalCommand.setSharedFlag("offerOverwriteDelete", newValue) }
    }
    #endif

    /// Zatvorenie hlavného okna ukončí appku (inak beží ďalej v menu lište alebo v Docku).
    static var quitOnWindowClose: Bool {
        get { UserDefaults.standard.bool(forKey: "quitOnWindowClose") }
        set { UserDefaults.standard.set(newValue, forKey: "quitOnWindowClose") }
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

    /// Pred použitím uloženého hesla k serveru žiadať Touch ID alebo heslo k Macu.
    static var confirmPasswordUse: Bool {
        get { UserDefaults.standard.bool(forKey: "confirmPasswordUse") }
        set { UserDefaults.standard.set(newValue, forKey: "confirmPasswordUse") }
    }

    /// Farebná značka obľúbenej položky: cesta → 1…7 (poradie vo FavoriteMark.colors).
    static var favoriteColors: [String: Int] {
        get { UserDefaults.standard.dictionary(forKey: "favoriteColors") as? [String: Int] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "favoriteColors") }
    }

    /// Vlastná ikona obľúbenej položky (emoji): cesta → znak.
    static var favoriteIcons: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "favoriteIcons") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "favoriteIcons") }
    }

    /// Nastaví značky položky; `from` je jej pôvodná cesta, ak sa pri úprave zmenila.
    static func setFavoriteMark(_ path: String?, from old: String? = nil, color: Int = 0, icon: String = "") {
        var colors = favoriteColors
        var icons = favoriteIcons
        if let old {
            colors[old] = nil
            icons[old] = nil
        }
        if let path {
            colors[path] = color > 0 ? color : nil
            icons[path] = icon.isEmpty ? nil : icon
        }
        favoriteColors = colors
        favoriteIcons = icons
    }

    /// Pred kopírovaním a presunom zistiť, čo by sa v cieli prepísalo, a opýtať sa.
    static var askBeforeOverwrite: Bool {
        get { UserDefaults.standard.object(forKey: "askBeforeOverwrite") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "askBeforeOverwrite") }
    }

    /// Raz denne pri štarte zistiť, či nevyšla nová verzia (jedna otázka na GitHub).
    static var checkForUpdates: Bool {
        get { UserDefaults.standard.object(forKey: "checkForUpdates") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "checkForUpdates") }
    }

    /// Čo urobiť s novým prenosom, keď už iný beží: opýtať sa, zaradiť do fronty, alebo spustiť hneď popri ňom.
    /// Staré nastavenie „Prenosy spúšťať po jednom (fronta)“ (queueTransfers) sa prenesie ako „do fronty“.
    enum WhenBusy: String { case ask, queue, now }

    static var whenBusy: WhenBusy {
        get {
            if let raw = UserDefaults.standard.string(forKey: "whenBusy"), let value = WhenBusy(rawValue: raw) { return value }
            return UserDefaults.standard.bool(forKey: "queueTransfers") ? .queue : .ask
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "whenBusy") }
    }

    /// Vzhľad okien: "system", "light" alebo "dark".
    static var appearance: String {
        get { UserDefaults.standard.string(forKey: "appearance") ?? "system" }
        set { UserDefaults.standard.set(newValue, forKey: "appearance") }
    }

    #if canImport(AppKit)
    static func applyAppearance() {
        switch appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }
    #endif

    /// Naposledy použité ciele v ponuke miest nad panelom, najviac toľko, koľko je v Nastaveniach.
    static var recentDestinations: [String] {
        Array((UserDefaults.standard.stringArray(forKey: recentsKey) ?? []).prefix(recentLimit))
    }

    /// Koľko naposledy použitých cieľov ukazovať (0 = nezobrazovať a nepamätať si ich).
    static let recentLimitChoices = [0, 3, 5, 10, 15, 20]
    static var recentLimit: Int {
        get { max(0, UserDefaults.standard.object(forKey: "recentLimit") as? Int ?? 5) }   // prefix(-1) by spadol
        set { UserDefaults.standard.set(newValue, forKey: "recentLimit") }
    }

    static func clearRecentDestinations() {
        UserDefaults.standard.removeObject(forKey: recentsKey)
    }
}

#if canImport(AppKit)
/// Farebná značka a ikona obľúbenej položky. Farby sú systémové farby macOS. Ikona je znak emoji;
/// pre znaky z ponuky nesie appka vlastný obrázok (Microsoft Fluent Emoji 3D, licencia MIT,
/// `Resources/Emoji`, sťahuje `scripts/fetch_emoji.py`), ostatné znaky kreslí písmo systému.
enum FavoriteMark {
    static var colors: [(title: String, color: NSColor)] {
        [(L("Červená"), .systemRed), (L("Oranžová"), .systemOrange), (L("Žltá"), .systemYellow),
         (L("Zelená"), .systemGreen), (L("Modrá"), .systemBlue), (L("Fialová"), .systemPurple),
         (L("Sivá"), .systemGray)]
    }

    /// Ponuka hotových ikon (poradie = paleta vo formulári, 10 v riadku); do poľa sa dá napísať
    /// aj ľubovoľný iný znak (⌃⌘medzerník). Zoznam musí sedieť s `scripts/fetch_emoji.py`.
    static let icons = ["⭐️", "❤️", "🏠", "🏢", "💼", "📁", "📂", "🗂", "🗄", "📦",
                        "📄", "📚", "🧾", "📊", "📅", "✉️", "📌", "🔖", "🏷", "🗑",
                        "📷", "🖼", "🎬", "🎵", "🎨", "🎮", "🎓", "🎁", "🛒", "💰",
                        "🖥", "💻", "📱", "🖨", "💾", "💿", "🌐", "☁️", "🔒", "🔑",
                        "🛠", "🧰", "⚙️", "🧪", "🚀", "⚡️", "🔥", "✈️", "🌳", "☕️"]

    /// Názov súboru v `Resources/Emoji`: kódy znaku bez voliča U+FE0F, napr. ⭐️ → "2b50".
    static func key(_ icon: String) -> String {
        icon.unicodeScalars.filter { $0.value != 0xFE0F }.map { String($0.value, radix: 16) }.joined(separator: "-")
    }

    private static var bundled: [String: NSImage?] = [:]

    /// Obrázok ikony pribalený k appke, ak pre daný znak existuje.
    static func bundledImage(_ icon: String) -> NSImage? {
        let name = key(icon)
        if let known = bundled[name] { return known }
        let url = Bundle.main.resourceURL?.appendingPathComponent("Emoji/\(name).png")
        let image = name.isEmpty ? nil : url.flatMap { NSImage(contentsOf: $0) }
        bundled[name] = image
        return image
    }

    /// Ikona v danej veľkosti: pribalený obrázok, inak znak nakreslený písmom systému.
    static func glyph(_ icon: String, side: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            if let image = bundledImage(icon) {
                NSGraphicsContext.current?.imageInterpolation = .high
                image.draw(in: rect)
            } else {
                let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: side * 0.8)]
                let size = (icon as NSString).size(withAttributes: attributes)
                (icon as NSString).draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                                        withAttributes: attributes)
            }
            return true
        }
    }

    static func color(_ index: Int) -> NSColor? {
        colors.indices.contains(index - 1) ? colors[index - 1].color : nil
    }

    /// Z toho, čo používateľ napísal, ostane jeden znak (emoji môže byť zložené z viacerých kódov).
    static func icon(from text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).first.map(String.init) ?? ""
    }

    /// Farebný krúžok do ponuky farieb.
    static func dot(_ color: NSColor, diameter: CGFloat = 11) -> NSImage {
        NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: rect.midX - diameter / 2, y: rect.midY - diameter / 2,
                                        width: diameter, height: diameter)).fill()
            return true
        }
    }

    /// Ikona položky 16×16: vlastné emoji alebo `base`, s farebnou značkou v rohu.
    static func image(for path: String, base: NSImage?) -> NSImage? {
        let icon = Preferences.favoriteIcons[path] ?? ""
        let tag = color(Preferences.favoriteColors[path] ?? 0)
        guard !icon.isEmpty || tag != nil else { return base }
        return NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
            if !icon.isEmpty {
                glyph(icon, side: 16).draw(in: rect)
            } else {
                base?.draw(in: rect)
            }
            if let tag {
                // Značka v pravom dolnom rohu s tenkým lemom, aby bola čitateľná na každej ikone.
                let badge = NSRect(x: rect.maxX - 8, y: 0, width: 8, height: 8)
                NSColor.windowBackgroundColor.setFill()
                NSBezierPath(ovalIn: badge).fill()
                tag.setFill()
                NSBezierPath(ovalIn: badge.insetBy(dx: 1, dy: 1)).fill()
            }
            return true
        }
    }
}
#endif

/// Fronta štartov prenosov, kým beží kontrola voľného miesta na serveri: jedna kontrola naraz, ďalšie štarty čakajú
/// v poradí a po skončení kontroly sa každý skontroluje a spustí zvlášť. Rovnaký štart (rovnaké zdroje, cieľ a voľby,
/// napr. dvojitý F5) sa ignoruje. Čistá logika bez okien (testuje ju --pane-selftest).
struct StartQueue<Item: Equatable> {
    enum Outcome: Equatable { case runNow, queued, duplicate }
    private(set) var current: Item?
    private(set) var pending: [Item] = []

    var isBusy: Bool { current != nil }

    mutating func submit(_ item: Item) -> Outcome {
        if current == item || pending.contains(item) { return .duplicate }
        if current == nil { current = item; return .runNow }
        pending.append(item)
        return .queued
    }

    /// Kontrola skončila (spustením, zrušením aj chybou): vráti ďalší štart na kontrolu, alebo nil.
    mutating func finish() -> Item? {
        current = pending.isEmpty ? nil : pending.removeFirst()
        return current
    }
}

/// Zoznam zdrojov pre jadro (--sources-file): cesty v UTF-8, každá ukončená NUL.
enum SourcesFile {
    /// Cesty zo súboru, alebo nil, keď zoznam nie je celý a v poriadku (chýba, je prázdny, useknutý, má prázdnu
    /// položku, cestu s pomlčkou na začiatku alebo neplatné UTF-8). Vlastný dočasný súbor okna po prečítaní zmaže.
    static func read(_ path: String) -> [String]? {
        guard let data = FileManager.default.contents(atPath: path), data.last == 0 else { return nil }
        var sources: [String] = []
        for part in data.dropLast().split(separator: 0, omittingEmptySubsequences: false) {
            guard let text = String(bytes: part, encoding: .utf8), !text.isEmpty, !text.hasPrefix("-") else { return nil }
            sources.append(text)
        }
        if (path as NSString).lastPathComponent.hasPrefix("rsc-sources-") {
            try? FileManager.default.removeItem(atPath: path)
        }
        return sources
    }
}
