// Len macOS: tento súbor potrebuje AppKit (klient podprocesu je v CastClient.swift).
#if canImport(AppKit)
import AppKit

/// Preklad súborov offline cez lokálnu Ollamu: jadro je to isté ako `rscc translate` a okno Linux/Windows (linux/rsc_translate.py),
/// appka ho spúšťa cez `rscc translate-serve` (JSON riadky na stdin a stdout, ako pri posielaní do TV). Ollamu ani model appka
/// sama neinštaluje ani nesťahuje (len po potvrdení, OllamaModels.swift). Tento súbor: overenie a čistenie udalostí, mená výsledných súborov, zoznam jazykov a formátov.
enum Translate {
    /// Jazyky jadra (kód → anglický názov); zhodu s linux/rsc_translate.py kontroluje --translate-selftest.
    static let languages: [(code: String, name: String)] = [
        ("sk", "Slovak"), ("cs", "Czech"), ("en", "English"), ("de", "German"), ("fr", "French"), ("es", "Spanish"),
        ("it", "Italian"), ("pt", "Portuguese"), ("pl", "Polish"), ("nl", "Dutch"), ("hu", "Hungarian"), ("ro", "Romanian"),
        ("bg", "Bulgarian"), ("uk", "Ukrainian"), ("ru", "Russian"), ("sl", "Slovenian"), ("hr", "Croatian"), ("sr", "Serbian"),
        ("sv", "Swedish"), ("da", "Danish"), ("no", "Norwegian"), ("fi", "Finnish"), ("el", "Greek"), ("tr", "Turkish"),
        ("ar", "Arabic"), ("he", "Hebrew"), ("hi", "Hindi"), ("ja", "Japanese"), ("ko", "Korean"), ("zh", "Chinese"),
        ("vi", "Vietnamese"), ("th", "Thai"), ("id", "Indonesian"), ("lt", "Lithuanian"), ("lv", "Latvian"), ("et", "Estonian"),
        ("ca", "Catalan"), ("is", "Icelandic"), ("bn", "Bengali"), ("fa", "Persian"), ("fil", "Filipino"), ("gu", "Gujarati"),
        ("kn", "Kannada"), ("ml", "Malayalam"), ("mr", "Marathi"), ("pa", "Punjabi"), ("sw", "Swahili"), ("ta", "Tamil"),
        ("te", "Telugu"), ("ur", "Urdu"), ("zu", "Zulu"),
    ].sorted { $0.1 < $1.1 }
    /// Názov jazyka v jazyku rozhrania (systémové názvy; keď ich systém nepozná, anglický), s veľkým prvým písmenom.
    static func languageLabel(_ code: String, ui: String = Lang.current) -> String {
        let english = languageName(code) ?? code
        guard let name = Locale(identifier: ui).localizedString(forLanguageCode: code), !name.isEmpty else { return english }
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Jazyky zoradené podľa názvu v jazyku rozhrania (kód, názov).
    static func sortedLanguages(ui: String = Lang.current) -> [(code: String, label: String)] {
        languages.map { ($0.code, languageLabel($0.code, ui: ui)) }
            .sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }

    // Predvolené voľby z Nastavení → AI → Preklad (okno Preložiť… ich predvyplní).
    static var defaultModel: String {
        get { UserDefaults.standard.string(forKey: "translateModel") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "translateModel") }
    }
    static var defaultTarget: String {
        get { let v = UserDefaults.standard.string(forKey: "translateTarget") ?? ""; return languageName(v) != nil ? v : "" }
        set { UserDefaults.standard.set(newValue, forKey: "translateTarget") }
    }
    static var defaultTone: String {
        get { let v = UserDefaults.standard.string(forKey: "translateTone") ?? ""; return ["formal", "informal"].contains(v) ? v : "" }
        set { UserDefaults.standard.set(newValue, forKey: "translateTone") }
    }

    /// Nastavenia → AI → Preklad: spúšťať Ollamu na čas prekladu a po ňom ju zastaviť (predvolene áno). Zastaví sa vždy len tá,
    /// ktorú spustila appka; Ollama, ktorú spustil používateľ sám, ostáva.
    static var autoOllama: Bool {
        get { UserDefaults.standard.object(forKey: "translateOllamaAuto") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "translateOllamaAuto") }
    }

    static let extensions: Set<String> = ["srt", "vtt", "txt", "md", "markdown", "docx", "odt", "epub"]
    /// Filmy (titulky z vybranej textovej stopy), PDF a obrázky (text dokumentu); zhodu s jadrom kontroluje --translate-selftest.
    static let filmExtensions: Set<String> = ["mkv", "mks", "webm"]
    static let pdfExtensions: Set<String> = ["pdf"]
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "tif", "tiff", "heic"]

    /// Čo je za zdroj: súbor s textom/dokument, film, PDF alebo obrázok.
    enum Source: Equatable { case text, film, pdf, image }

    static func source(_ path: String) -> Source? {
        let ext = (path as NSString).pathExtension.lowercased()
        if extensions.contains(ext) { return .text }
        if filmExtensions.contains(ext) { return .film }
        if pdfExtensions.contains(ext) { return .pdf }
        if imageExtensions.contains(ext) { return .image }
        return nil
    }

    static func isTranslatable(_ path: String) -> Bool { source(path) != nil }

    // Stropy pre nedôveryhodné dokumenty (rovnaké ako v jadre, linux/rsc_translate_media.py).
    static let maxPDFBytes: Int64 = 200 << 20
    static let maxImageBytes: Int64 = 100 << 20
    static let maxPages = 500
    static let maxTextBytes = 8 << 20
    static let ocrTotalSeconds: TimeInterval = 1800
    static let ocrPageSeconds: TimeInterval = 300
    static let maxImagePixels = 100_000_000
    /// Najviac filmov v jednom okne (každý má vlastný výber stopy).
    static let maxFilms = 6

    /// Titulková stopa filmu z udalosti `tracks`; `text` je false pri obrazových titulkoch (PGS, VobSub) a neznámych formátoch.
    struct SubtitleTrack: Equatable {
        var id: Int
        var lang: String
        var name: String
        var codec: String
        var codecID: String
        var forced: Bool
        var isDefault: Bool
        var text: Bool
        var reason: String

        /// ASS/SSA sa pri preklade prevedie na SRT (štýly sa zahodia).
        var isStyled: Bool { codecID == "S_TEXT/ASS" || codecID == "S_TEXT/SSA" }
        var isWebVTT: Bool { codecID == "S_TEXT/WEBVTT" }

        /// Text položky výberu: „1 · en · English · SubRip/SRT · vynútené“; pri vypnutej stope aj dôvod.
        var title: String {
            var parts = ["\(id)", lang, name.isEmpty ? codec : name + " (" + codec + ")"]
            if forced { parts.append(L("vynútené")) }
            if !text { parts.append(reason.isEmpty ? L("tento formát titulkov sa nedá preložiť") : reason) }
            return parts.filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    /// Predvolená stopa (rovnaké pravidlá ako `default_track` v jadre): prvá textová v zdrojovom jazyku, inak prvá textová; stopa
    /// v cieľovom jazyku sa vynechá, kým je iná možnosť; „forced“ sa vezme, až keď nie je iná.
    static func defaultTrack(_ tracks: [SubtitleTrack], source: String?, target: String?) -> Int? {
        func base(_ code: String?) -> String { (code ?? "").lowercased().split(separator: "-").first.map(String.init) ?? "" }
        let texts = tracks.filter { $0.text }
        guard !texts.isEmpty else { return nil }
        var pool = texts.filter { base($0.lang) != base(target) }
        if pool.isEmpty { pool = texts }
        let unforced = pool.filter { !$0.forced }
        if !unforced.isEmpty { pool = unforced }
        if let source, !source.isEmpty, let match = pool.first(where: { base($0.lang) == base(source) }) { return match.id }
        return pool.first?.id
    }

    /// Súbor s textami strán pre jadro (appka PDF a obrázok prečíta sama: PDFKit a Vision): `<stav>/translate/extract-<32 hex>.txt`,
    /// práva 0600, strany oddelené znakom \u{0C}. Jadro ho po prečítaní zmaže. Priečinok sa nikdy nevytvára cez odkaz.
    static func writePagesFile(_ pages: [String], stateBase: String = Translate.stateBase) throws -> String {
        let folder = stateBase + "/translate"
        let fm = FileManager.default
        var info = stat()
        if lstat(folder, &info) != 0 {
            try fm.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            guard lstat(folder, &info) == 0 else { throw QuickActions.OCRFailure(message: L("Priečinok pre rozpracované preklady nie je bezpečný: \(folder)")) }
        }
        guard (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == getuid() else {
            throw QuickActions.OCRFailure(message: L("Priečinok pre rozpracované preklady nie je bezpečný: \(folder)"))
        }
        // Text dokumentu patrí len nám: priečinok, do ktorého by mohol zapisovať niekto iný (skupina, ostatní), sa sprísni na 0700 (je náš).
        if (info.st_mode & 0o077) != 0 {
            // Cez deskriptor otvorený bez nasledovania odkazu: priečinok vymenený za odkaz po lstat sa nezmení.
            let dirFd = open(folder, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            var opened = stat()
            let ok = dirFd >= 0 && fstat(dirFd, &opened) == 0 && (opened.st_mode & S_IFMT) == S_IFDIR && opened.st_uid == getuid() && fchmod(dirFd, 0o700) == 0
            if dirFd >= 0 { close(dirFd) }
            guard ok else {
                throw QuickActions.OCRFailure(message: L("Priečinok pre rozpracované preklady nie je bezpečný: \(folder)"))
            }
        }
        let text = pages.map(cleanPage).joined(separator: "\u{0C}") + "\u{0C}"
        let data = Data(text.utf8)
        guard data.count <= 2 * maxTextBytes else { throw QuickActions.OCRFailure(message: L("Text dokumentu je príliš dlhý.")) }
        let path = folder + "/extract-" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() + ".txt"
        let fd = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard fd >= 0 else { throw QuickActions.OCRFailure(message: L("Súbor sa nepodarilo uložiť do „\(folder)“.")) }
        let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do { try handle.write(contentsOf: data) } catch {
            try? handle.close()
            unlink(path)
            throw QuickActions.OCRFailure(message: L("Súbor sa nepodarilo uložiť do „\(folder)“."))
        }
        try? handle.close()
        return path
    }

    /// Text strany pre jadro: bez znaku konca strany (je to oddeľovač), bez nulového znaku a ostatných riadiacich znakov.
    static func cleanPage(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter {
            $0 == "\n" || $0 == "\t" || !($0.properties.generalCategory == .control || $0.properties.generalCategory == .format)
        }))
    }

    static func languageName(_ code: String) -> String? { languages.first { $0.code == code }?.name }

    /// Meno výsledku vedľa originálu („zmluva.docx“ + sk → „zmluva (sk).docx“), rovnako ako `output_name` v jadre. Ak také meno
    /// už existuje, jadro pridá číslo; toto je meno pre prípad, že je voľné.
    /// PDF a obrázok dajú textový súbor („zmluva (sk).txt“), film „Film.sk.srt“ (jazyk za názvom, aby titulky načítal prehrávač;
    /// „.vtt“, keď je stopa WebVTT).
    static func outputName(path: String, code: String, webVTT: Bool = false) -> String {
        let name = (path as NSString).lastPathComponent
        var ext = (name as NSString).pathExtension
        var stem = (name as NSString).deletingPathExtension
        if stem.isEmpty { stem = name }
        let safe = String(code.lowercased().filter { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") || $0 == "-" })
        switch source(path) {
        case .pdf?, .image?:
            ext = "txt"
        case .film?:
            let parts = safe.split(separator: "-", maxSplits: 1).map(String.init)
            let shown = parts.count == 2 ? parts[0] + "-" + parts[1].uppercased() : safe
            return String(stem.prefix(150)) + "." + shown + "." + (webVTT ? "vtt" : "srt")
        default:
            break
        }
        return String(stem.prefix(150)) + " (" + safe + ")" + (ext.isEmpty ? "" : "." + ext)
    }

    /// Súbor s rozpracovaným prekladom, ktorý jadro píše do tohto priečinka (podpriečinok `translate`).
    static var stateBase: String {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/RsyncCommander").path
    }

    /// Slovenské texty z katalógu jadra → aktuálny jazyk (L() chce literál, preto zoznam).
    static func localizedNote(_ note: String) -> String {
        switch note {
        case "Najmenší model. V oficiálnej knižnici Ollamy nie je, appka ho preto nesťahuje; ak ho máte, použije ho.": return L("Najmenší model. V oficiálnej knižnici Ollamy nie je, appka ho preto nesťahuje; ak ho máte, použije ho.")
        case "Malý a rýchly; na jednoduché otázky a popis obrázkov.": return L("Malý a rýchly; na jednoduché otázky a popis obrázkov.")
        case "Dobrý pomer kvality a rýchlosti na bežnú prácu so súbormi.": return L("Dobrý pomer kvality a rýchlosti na bežnú prácu so súbormi.")
        case "Najlepšie odpovede, no pomalý; chce 32 GB RAM a grafickú kartu so 16 GB pamäte (na Macu s čipom Apple stačí 32 GB RAM).": return L("Najlepšie odpovede, no pomalý; chce 32 GB RAM a grafickú kartu so 16 GB pamäte (na Macu s čipom Apple stačí 32 GB RAM).")
        case "Rýchly, no kvalita je zreteľne slabšia (české slová, chybné rody).": return L("Rýchly, no kvalita je zreteľne slabšia (české slová, chybné rody).")
        case "Odporúčaný na dokumenty a titulky; takmer správna slovenčina.": return L("Odporúčaný na dokumenty a titulky; takmer správna slovenčina.")
        case "Najlepší štýl pre náročné texty, no pomalý; chce 32 GB RAM a grafickú kartu so 16 GB pamäte (na Macu s čipom Apple stačí 32 GB RAM).": return L("Najlepší štýl pre náročné texty, no pomalý; chce 32 GB RAM a grafickú kartu so 16 GB pamäte (na Macu s čipom Apple stačí 32 GB RAM).")
        default: return note
        }
    }

    static func etaText(_ seconds: Int) -> String {
        if seconds < 60 { return "\(max(seconds, 1)) s" }
        if seconds < 3600 { return "\((seconds + 30) / 60) min" }
        return "\(seconds / 3600) h \((seconds % 3600) / 60) min"
    }

    static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .binary) }

    /// Preložený text pre okno: z modelu, teda nedôveryhodný – bez riadiacich a smerových znakov (riadky ostávajú), po kusoch ohraničený.
    static func cleanLive(_ text: String) -> String {
        String(text.prefix(20_000)).replacingOccurrences(of: "\t", with: " ").components(separatedBy: "\n")
            .map(AIAPI.visibleOnly).joined(separator: "\n")
    }

    /// Text riadku v Prenosoch: „42 % · zostáva ~3 min · posledná veta“.
    static func progressNote(percent: Int, eta: Int?, last: String) -> String {
        var note = "\(percent) %"
        if let eta { note += " · " + L("zostáva ~\(etaText(eta))") }
        let sentence = last.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if !sentence.isEmpty { note += " · " + (sentence.count > 120 ? String(sentence.prefix(117)) + "…" : sentence) }
        return note
    }
}

/// Stav Ollamy a modelov z udalosti `status` (jadro: not_running | missing | ready); polia sú overené a texty vyčistené.
struct TranslateStatus: Equatable {
    struct CatalogItem: Equatable {
        var id: String
        var label: String
        var tier: String
        var note: String
        var installedAs: String?
        var disk: Int64
        var ram: Int64
        /// "all" (všetky jazyky z ponuky), "unknown" (katalóg jazyky modelu nepozná) alebo "list" (len `languageList`).
        var languages = "unknown"
        var languageList: [String] = []
        /// Meno pre `ollama pull` (nil, keď presný názov nie je známy – Hy-MT3).
        var pullName: String?
        /// "ram" / "gpu": model chce viac, než počítač má (len upozornenie).
        var shortOf: String?
        /// Skutočná veľkosť nainštalovaného modelu (keď ju Ollama povedala).
        var size: Int64?
        /// Model z katalógu lokálneho AI (iná licencia a po stiahnutí sa vyberie pre AI).
        var ai = false
    }

    struct OtherModel: Equatable {
        var name: String
        var size: Int64?
    }

    var state = "not_running"
    var model: String?
    var installed: [String] = []
    var skippedCloud: [String] = []
    var ram: Int64?
    var recommended: String?
    var message = ""
    var catalog: [CatalogItem] = []
    var aiCatalog: [CatalogItem] = []
    var aiRecommended: String?
    var aiOther: [OtherModel] = []
    /// Koľko zaberajú nedokončené sťahovania (0 = nič alebo sa to nedá bezpečne zistiť).
    var unfinished: Int64 = 0
    /// Celé súbory bez manifestu, ktoré ostávajú, kým beží Ollama, ktorú appka nespustila.
    var unfinishedKept: Int64 = 0
    /// Voľné miesto na disku s modelmi (nil = nedá sa zistiť).
    var free: Int64?
    /// Pomocník (Python, rscc.py) sa nedal spustiť – to nie je „Ollama nebeží“; krátky text do ponuky.
    var engineProblem: String?
    /// Program `ollama` je nájdený, takže ho appka vie spustiť sama; `appOnly`: je nainštalovaná len aplikácia (tú appka nespúšťa).
    var canStart = false
    var appOnly = false

    /// Ollama nebeží, no appka ju na čas prekladu spustí sama (program je nájdený a nastavenie to dovoľuje).
    var autoStartable: Bool { state == "not_running" && canStart && Translate.autoOllama && engineProblem == nil }

    var isReady: Bool { state == "ready" }

    private static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return n.doubleValue.isFinite ? n.doubleValue : nil
    }

    /// Meno modelu sa posiela späť (výber, mazanie): také, ktoré by čistenie zmenilo alebo skrátilo, sa neponúkne.
    private static func modelName(_ value: Any?) -> String? {
        guard let name = value as? String, !name.isEmpty, name.count <= 200, FileInfo.clean(name, limit: 200) == name else { return nil }
        return name
    }

    private static func names(_ value: Any?) -> [String] {
        ((value as? [Any]) ?? []).prefix(200).compactMap(modelName)
    }

    private static func languageKind(_ value: Any?) -> String {
        if let text = value as? String { return text == "all" ? "all" : "unknown" }
        return value is [Any] ? "list" : "unknown"
    }

    private static func languageCodes(_ value: Any?) -> [String] {
        ((value as? [Any]) ?? []).prefix(200).compactMap { ($0 as? String).map { FileInfo.clean($0, limit: 12) } }
    }

    private static func items(_ value: Any?, ai: Bool = false) -> [CatalogItem] {
        var result: [CatalogItem] = []
        for case let item as [String: Any] in ((value as? [Any]) ?? []).prefix(20) {
            guard let id = item["id"] as? String, let label = item["label"] as? String else { continue }
            let tier = (item["tier"] as? String) ?? ""
            result.append(CatalogItem(
                id: FileInfo.clean(id, limit: 120), label: FileInfo.clean(label, limit: 120),
                tier: ["minimum", "lowest", "recommended", "best"].contains(tier) ? tier : "",
                note: FileInfo.clean((item["note"] as? String) ?? "", limit: 300),
                installedAs: modelName(item["installed_as"]),
                disk: Int64(max(0, min(number(item["disk"]) ?? 0, 1e13))), ram: Int64(max(0, min(number(item["ram"]) ?? 0, 1e13))),
                languages: languageKind(item["languages"]), languageList: languageCodes(item["languages"]),
                pullName: (item["name"] as? String).map { FileInfo.clean($0, limit: 120) }.flatMap { $0.isEmpty ? nil : $0 },
                shortOf: (item["short_of"] as? String).flatMap { ["ram", "gpu"].contains($0) ? $0 : nil },
                size: number(item["size"]).flatMap { $0 > 0 && $0 < 1e15 ? Int64($0) : nil }, ai: ai))
        }
        return result
    }

    static func from(_ body: [String: Any]) -> TranslateStatus {
        var s = TranslateStatus()
        if let state = body["state"] as? String, ["not_running", "missing", "ready"].contains(state) { s.state = state }
        s.canStart = (body["can_start"] as? Bool) == true
        s.appOnly = (body["app_only"] as? Bool) == true
        s.model = (body["model"] as? String).map { FileInfo.clean($0, limit: 120) }.flatMap { $0.isEmpty ? nil : $0 }
        s.installed = names(body["installed"])
        s.skippedCloud = names(body["skipped_cloud"])
        if let r = number(body["ram"]), r > 0, r < 1e15 { s.ram = Int64(r) }
        s.recommended = (body["recommended"] as? String).map { FileInfo.clean($0, limit: 120) }.flatMap { $0.isEmpty ? nil : $0 }
        s.message = FileInfo.clean((body["message"] as? String) ?? "", limit: 600)
        if let f = number(body["free"]), f >= 0, f < 1e18 { s.free = Int64(f) }
        s.catalog = items(body["catalog"])
        if let size = number(body["unfinished"]), size > 0, size < 1e15 { s.unfinished = Int64(size) }
        if let size = number(body["unfinished_kept"]), size > 0, size < 1e15 { s.unfinishedKept = Int64(size) }
        // Katalóg lokálneho AI (odpovede priamo v appke) a nainštalované modely mimo oboch katalógov.
        s.aiCatalog = items(body["ai_catalog"], ai: true)
        s.aiRecommended = (body["ai_recommended"] as? String).map { FileInfo.clean($0, limit: 120) }.flatMap { $0.isEmpty ? nil : $0 }
        for case let item as [String: Any] in ((body["ai_other"] as? [Any]) ?? []).prefix(200) {
            guard let name = modelName(item["name"]) else { continue }
            s.aiOther.append(OtherModel(name: name, size: number(item["size"]).flatMap { $0 > 0 && $0 < 1e15 ? Int64($0) : nil }))
        }
        return s
    }

    /// Model, ktorý sa používateľovi odporučí stiahnuť (odporúčaný podľa pamäte; inak 12B).
    var pullName: String {
        if let recommended, recommended.contains(":") { return recommended }
        return "translategemma:12b"
    }

    /// „Pamäť RAM: 16 GB · odporúčaný model: TranslateGemma 12B“.
    var hardwareLine: String {
        guard let ram else { return L("Pamäť RAM sa nepodarilo zistiť.") }
        if let item = catalog.first(where: { $0.id == recommended }) {
            return L("Pamäť RAM: \(Translate.size(ram)) · odporúčaný model: \(item.label)")
        }
        return L("Pamäť RAM: \(Translate.size(ram)) · nestačí ani na najmenší model z katalógu")
    }

    /// Položka katalógu pre meno modelu z Ollamy (nil = model nie je v katalógu).
    func catalogItem(forModel name: String?) -> CatalogItem? {
        guard let name else { return nil }
        return catalog.first { $0.installedAs == name }
    }

    /// Podporuje model (podľa katalógu) jazyk? nil = katalóg to nevie (neznámy model alebo „unknown“).
    func supports(model: String?, language code: String) -> Bool? {
        guard let item = catalogItem(forModel: model) else { return nil }
        let base = String(code.split(separator: "-").first ?? "")
        switch item.languages {
        case "all": return Translate.languageName(base) != nil
        case "list": return item.languageList.contains(base)
        default: return nil
        }
    }

    /// Upozornenie pre okno (prázdne = netreba): model nepodporuje niektorý jazyk, alebo katalóg jeho jazyky nepozná. Nič neblokuje.
    func languageWarning(model: String?, languages codes: [String?]) -> String {
        let wanted = codes.compactMap { $0 }
        guard let item = catalogItem(forModel: model), !wanted.isEmpty, let model else { return "" }
        if item.languages == "unknown" { return L("Model \(model) nemá v katalógu uvedené podporované jazyky; výsledok pre vybrané jazyky nie je overený.") }
        if wanted.contains(where: { supports(model: model, language: $0) == false }) {
            return L("Model \(model) tento jazyk podľa svojej dokumentácie nepodporuje; výsledok môže byť zlý.")
        }
        return ""
    }

    /// Nainštalované modely z katalógu (najlepší posledný).
    var catalogModels: [CatalogItem] { catalog.filter { $0.installedAs != nil } }
}

/// Udalosť z `rscc translate-serve`; každé pole je overené podľa typu, texty vyčistené.
enum TranslateEvent: Equatable {
    case status(TranslateStatus)
    case saved(path: String, target: String, done: Int, total: Int, tag: Int)
    /// `text` = novo preložené úseky pre okno (nepovinné), `cut` = začiatok sa vynechal.
    case progress(path: String, done: Int, total: Int, percent: Int, eta: Int?, last: String, text: String = "", cut: Bool = false)
    case finished(path: String, output: String, warning: String)
    case partial(path: String, output: String, done: Int, total: Int)
    case glossary(path: String, entries: Int, message: String, map: NSDictionary = [:])
    case tracks(path: String, tag: Int, tracks: [Translate.SubtitleTrack], missing: Bool, message: String)
    /// Chýba MKVToolNix (film sa nedá prečítať): appka ponúkne Pomocné nástroje.
    case missingTool(path: String, message: String)
    case failed(path: String, cancelled: Bool, message: String, saved: (done: Int, total: Int)?, isPartial: Bool)
    /// Stav Ollamy spustenej appkou: starting, started_by_us, external, stopping, stopped, alebo failed (s textom).
    case ollama(state: String, cancelled: Bool, message: String)
    /// Sťahovanie modelu: progress, finished alebo failed.
    case pull(model: String, state: String, done: Int64, total: Int64, percent: Int, cancelled: Bool, message: String)
    case removed(model: String, ok: Bool, message: String)
    case unfinished(ok: Bool, freed: Int64, kept: Int64, message: String)
    case error(String)

    static func == (lhs: TranslateEvent, rhs: TranslateEvent) -> Bool { String(describing: lhs) == String(describing: rhs) }

    /// NSDictionary, nie [String: String]: Swift by dva zápisy toho istého výrazu (NFC a NFD) zlial do jedného.
    private static func glossaryMap(_ value: Any?) -> NSDictionary {
        guard let map = value as? NSDictionary, map.count <= GlossaryEditor.maxEntries,
              map.allKeys.allSatisfy({ $0 is String }), map.allValues.allSatisfy({ $0 is String }) else { return [:] }
        return map
    }

    private static func int(_ value: Any?, max limit: Double = 1e9) -> Int? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite,
              n.doubleValue >= 0, n.doubleValue <= limit else { return nil }
        return Int(n.doubleValue)
    }

    static func from(_ name: String, _ body: [String: Any]) -> TranslateEvent? {
        let path = (body["path"] as? String) ?? ""
        switch name {
        case "status":
            return .status(TranslateStatus.from(body))
        case "saved":
            return .saved(path: path, target: FileInfo.clean((body["target"] as? String) ?? "", limit: 20),
                          done: int(body["done"]) ?? 0, total: int(body["total"]) ?? 0, tag: int(body["tag"]) ?? 0)
        case "progress":
            let total = int(body["total"]) ?? 0
            let done = min(int(body["done"]) ?? 0, total)
            return .progress(path: path, done: done, total: total, percent: min(99, int(body["percent"]) ?? 0),
                             eta: int(body["eta"], max: 1e8), last: FileInfo.clean((body["last"] as? String) ?? "", limit: 200),
                             text: Translate.cleanLive((body["text"] as? String) ?? ""), cut: (body["cut"] as? Bool) == true)
        case "finished":
            return .finished(path: path, output: (body["output"] as? String) ?? "",
                             warning: FileInfo.clean((body["warning"] as? String) ?? "", limit: 400))
        case "partial":
            return .partial(path: path, output: (body["output"] as? String) ?? "", done: int(body["done"]) ?? 0, total: int(body["total"]) ?? 0)
        case "glossary":
            return .glossary(path: path, entries: int(body["entries"]) ?? 0, message: FileInfo.clean((body["message"] as? String) ?? "", limit: 300),
                             map: glossaryMap(body["map"]))
        case "tracks":
            var list: [Translate.SubtitleTrack] = []
            for case let item as [String: Any] in ((body["tracks"] as? [Any]) ?? []).prefix(500) {
                guard let id = int(item["id"], max: 1000) else { continue }
                list.append(Translate.SubtitleTrack(
                    id: id, lang: FileInfo.clean((item["lang"] as? String) ?? "", limit: 12), name: FileInfo.clean((item["name"] as? String) ?? "", limit: 100),
                    codec: FileInfo.clean((item["codec"] as? String) ?? "", limit: 60), codecID: FileInfo.clean((item["codec_id"] as? String) ?? "", limit: 60),
                    forced: (item["forced"] as? Bool) == true, isDefault: (item["default"] as? Bool) == true, text: (item["text"] as? Bool) == true,
                    reason: FileInfo.clean((item["reason"] as? String) ?? "", limit: 120)))
            }
            return .tracks(path: path, tag: int(body["tag"]) ?? 0, tracks: list, missing: (body["missing"] as? Bool) == true,
                           message: FileInfo.clean((body["message"] as? String) ?? "", limit: 600))
        case "failed":
            if (body["missing_tool"] as? Bool) == true {
                return .missingTool(path: path, message: FileInfo.clean((body["message"] as? String) ?? "", limit: 600))
            }
            var saved: (Int, Int)?
            if let s = body["saved"] as? [String: Any], let d = int(s["done"]), let t = int(s["total"]), d > 0, d < t { saved = (d, t) }
            return .failed(path: path, cancelled: (body["cancelled"] as? Bool) == true,
                           message: FileInfo.clean((body["message"] as? String) ?? "", limit: 300), saved: saved.map { (done: $0.0, total: $0.1) },
                           isPartial: (body["partial"] as? Bool) == true)
        case "ollama":
            let state = (body["state"] as? String) ?? ""
            guard ["starting", "started_by_us", "external", "stopping", "stopped", "failed"].contains(state) else { return nil }
            return .ollama(state: state, cancelled: (body["cancelled"] as? Bool) == true, message: FileInfo.clean((body["message"] as? String) ?? "", limit: 300))
        case "pull":
            let state = (body["state"] as? String) ?? ""
            guard ["progress", "finished", "failed"].contains(state) else { return nil }
            let total = Int64(int(body["total"], max: 1e14) ?? 0)
            return .pull(model: FileInfo.clean((body["model"] as? String) ?? "", limit: 200), state: state,
                         done: min(Int64(int(body["done"], max: 1e14) ?? 0), total), total: total, percent: min(99, int(body["percent"]) ?? 0),
                         cancelled: (body["cancelled"] as? Bool) == true, message: FileInfo.clean((body["message"] as? String) ?? "", limit: 600))
        case "removed":
            return .removed(model: FileInfo.clean((body["model"] as? String) ?? "", limit: 200), ok: (body["ok"] as? Bool) == true,
                            message: FileInfo.clean((body["message"] as? String) ?? "", limit: 600))
        case "unfinished":
            return .unfinished(ok: (body["ok"] as? Bool) == true, freed: Int64(int(body["freed"], max: 1e15) ?? 0),
                               kept: Int64(int(body["kept"], max: 1e15) ?? 0),
                               message: FileInfo.clean((body["message"] as? String) ?? "", limit: 600))
        case "error":
            return .error(FileInfo.clean((body["message"] as? String) ?? "", limit: 300))
        default:
            return nil
        }
    }
}

/// Voľby z okna „Preložiť…“.
struct TranslateOptions {
    var target: String
    var source: String?
    var tone: String?
    var model: String
    /// Cesta k slovníku („zdroj = cieľ“ na riadok), nil = bez slovníka.
    var glossary: String?
    /// Obsah slovníka pri spustení: celá dávka aj „Pokračovať“ prekladajú s ním, nie so súborom, aký je neskôr.
    var glossaryEntries: NSDictionary?
    var resume = false
    /// Súbory, ktoré majú rozpracovaný preklad (pokračuje sa len v nich).
    var resumable: Set<String> = []
    /// Film → číslo vybranej textovej stopy titulkov.
    var tracks: [String: Int] = [:]

    /// Požiadavka `start` pre jadro.
    func request(path: String) -> [String: Any] {
        var r: [String: Any] = ["cmd": "start", "path": path, "target": target, "model": model,
                                "resume": resume && resumable.contains(path), "state_dir": Translate.stateBase]
        if let source { r["source"] = source }
        if let track = tracks[path] { r["track"] = track }
        if let tone { r["tone"] = tone }
        if let glossaryEntries { r["glossary_entries"] = glossaryEntries }
        else if let glossary { r["glossary"] = glossary }
        r["auto"] = Translate.autoOllama
        return r
    }
}

/// Spojenie s jadrom prekladu: jeden podproces `rscc translate-serve`; udalosti prichádzajú na hlavnom vlákne.
final class TranslateConnection {
    private let client: CastClient
    var onEvent: ((TranslateEvent) -> Void)?
    var onExit: (() -> Void)?
    private(set) var launched = false

    /// Len pre --translate-selftest: iný príkaz namiesto `rscc translate-serve`.
    static var testCommand: (executable: String, arguments: [String])?

    init?(arguments: [String]? = nil, executable: String? = nil) {
        if let test = Self.testCommand {
            client = CastClient(executable: test.executable, arguments: test.arguments)
        } else if let executable, let arguments {
            client = CastClient(executable: executable, arguments: arguments)
        } else if let command = CastClient.engineCommand() {
            client = CastClient(executable: command.python, arguments: [command.script, "translate-serve"])
        } else {
            return nil
        }
        client.extraEnvironment = ["RSYNCCOMMANDER_LANG": Lang.current]   // texty jadra (chyby, poznámky) v jazyku appky
        client.onRaw = { [weak self] name, body in
            if let event = TranslateEvent.from(name, body) { self?.onEvent?(event) }
        }
        client.onExit = { [weak self] in self?.onExit?() }
    }

    func launch() throws {
        try client.launch()
        launched = true
    }

    func send(_ request: [String: Any]) { client.send(request) }
    /// Zruší bežiaci preklad (jadro uloží hotové úseky).
    func cancel() { client.send(["cmd": "stop"]) }
    /// Jadro pri konci stihne zastaviť Ollamu a uložiť preklad (najviac ~6 s); až potom SIGTERM a SIGKILL.
    static let closeWait: TimeInterval = 8
    /// Skončí jadro: požiada o koniec (neblokuje) a ak do `closeWait` neskončilo, zabije ho.
    func close() { client.stop(killAfter: Self.closeWait) }
    /// Pri ukončení appky: SIGTERM; jadro zruší prácu, uloží rozpracovaný preklad a zmaže dočasné súbory. Dostane na to
    /// najviac `wait` sekúnd (vráti sa hneď po skončení jadra), až potom SIGKILL.
    func killNow(wait: TimeInterval = 8) { client.killNow(wait: wait) }
    var isRunning: Bool { client.isRunning }
}

/// Spoločný stav a fronta prekladov (súbory sa prekladajú po jednom, aby jeden model nebežal viackrát naraz).
final class TranslateController {
    static let shared = TranslateController()

    private static let ttl: TimeInterval = 30
    private var cache: (time: Date, status: TranslateStatus)?
    private var refreshing = false
    private var waiters: [(TranslateStatus) -> Void] = []
    /// Poradové číslo dopytu: odpoveď, koniec procesu aj časovač smú ukončiť len ten svoj.
    private var query = 0
    /// Počas dopytu prišlo invalidate() alebo vynútené obnovenie: po ňom sa spustí ešte jeden.
    private var outdated = false
    /// Len pre testy: kratší limit čakania na stav.
    var statusTimeout: TimeInterval = 20

    private struct Pending {
        let path: String
        let options: TranslateOptions
        let task: ShredTask
        let batch: Batch
        let session: TranslateSession
        let done: ([String]) -> Void
    }
    private final class Batch { var failed = false }
    private var queue: [Pending] = []
    private var current: (pending: Pending, connection: TranslateConnection)?
    /// Fronta drží Ollamu (OllamaKeeper), kým sú v nej preklady; po poslednom sa uvoľní a naša Ollama sa o chvíľu zastaví.
    private var leaseHeld = false
    private var leaseToken = 0   // neúspech starého `acquire` nesmie zrušiť novšiu držbu
    private var awaitingLease = false   // „Pokračovať“: úloha sa spustí, až keď Ollama odpovie
    /// Okno s prekladom naživo (nastavuje TranslateUI): dávka a súbor z riadka v Prenosoch (nil = sledovať beh).
    var showWindow: ((TranslateBatch, TranslateSession?) -> Void)?
    private weak var lastTask: ShredTask?   // riadok drží zoznam Prenosov; po odobratí nič nedrží dávku
    private var ollamaRow: (task: ShredTask, text: String?)?

    init() {
        NotificationCenter.default.addObserver(forName: OllamaKeeper.changed, object: nil, queue: .main) { [weak self] _ in self?.refreshOllamaRow() }
    }

    /// Zabudnutý stav (po spustení alebo zastavení Ollamy je iný).
    func invalidate() {   // starý stav sa ukáže, no obnoví sa na pozadí
        cache = cache.map { (Date.distantPast, $0.status) }
        if refreshing { outdated = true }
    }

    private func endLeaseIfIdle() {
        guard leaseHeld, current == nil, queue.isEmpty else { return }
        leaseHeld = false
        awaitingLease = false   // zrušené počas čakania: odpoveď už nemusí prísť
        OllamaKeeper.shared.release()
        if let task = lastTask, OllamaKeeper.shared.stopsSoon, ollamaRow == nil, case .succeeded = task.state, task.extraAction == nil {
            ollamaRow = (task, task.resultText)
        }
        refreshOllamaRow()
    }

    /// Posledný hotový preklad ukáže, že Ollama sa o chvíľu zastaví, a nechá používateľa rozhodnúť (Nechať bežať / Zastaviť teraz).
    private func refreshOllamaRow() {
        guard let row = ollamaRow else { return }
        let keeper = OllamaKeeper.shared
        let base = (row.text.map { $0 + " · " } ?? "")
        if keeper.stopsSoon {
            row.task.resultText = base + L("Ollama sa o chvíľu zastaví.")
            row.task.extraAction = (L("Nechať Ollamu bežať"), { keeper.keepRunning() })
        } else if keeper.canStopNow {
            row.task.resultText = base + L("Ollama beží, kým appku neukončíte.")
            row.task.extraAction = (L("Zastaviť teraz"), { keeper.stopNow() })
        } else {
            row.task.resultText = row.text
            row.task.extraAction = nil
            ollamaRow = nil
        }
        NotificationCenter.default.post(name: ShredTasks.changed, object: row.task)
    }

    // MARK: Stav Ollamy

    /// Posledný známy stav (aj starý) bez čakania; ak je starý alebo chýba, na pozadí sa obnoví.
    func statusPeek() -> TranslateStatus? {
        if cache == nil || Date().timeIntervalSince(cache!.time) >= Self.ttl { refresh(force: false) { _ in } }
        return cache?.status
    }

    var isChecking: Bool { cache == nil || refreshing }

    /// Zistí stav (podproces `status`), `done` príde na hlavnom vlákne. Čerstvý stav z pamäte hneď (ak nie `force`).
    func refresh(force: Bool, done: @escaping (TranslateStatus) -> Void) {
        if !force, let cache, Date().timeIntervalSince(cache.time) < Self.ttl {
            done(cache.status)
            return
        }
        waiters.append(done)
        guard !refreshing else {
            if force { outdated = true }
            return
        }
        startQuery()
    }

    private func startQuery() {
        refreshing = true
        outdated = false
        query += 1
        let mine = query
        func current() -> Bool { refreshing && query == mine }
        func finish(_ status: TranslateStatus) {
            guard current() else { return }
            refreshing = false
            // Stav zo starého dopytu nikomu: čakajúci dostanú až ten nový.
            if outdated { return startQuery() }
            cache = (Date(), status)
            let list = waiters
            waiters = []
            list.forEach { $0(status) }
            NotificationCenter.default.post(name: Self.statusChanged, object: nil)
        }
        func failure(_ text: String, short: String = L("(prekladač sa nedá spustiť)")) -> TranslateStatus {
            var s = TranslateStatus()
            s.message = text
            s.engineProblem = short
            return s
        }
        guard let connection = TranslateConnection() else {
            return finish(TerminalCommand.script == nil ? failure(L("Chýba súčasť aplikácie (rscc.py)."), short: L("(prekladač sa nedá spustiť: chýba súčasť aplikácie)"))
                          : failure(L("Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova."),
                                    short: L("(prekladač sa nedá spustiť: chýba Python)")))
        }
        connection.onEvent = { event in
            if case .status(let status) = event {
                finish(status)
                connection.onEvent = nil   // zruší slučku odkazov (spojenie drží vlastné spätné volanie)
                connection.onExit = nil
                connection.close()
            }
        }
        connection.onExit = { finish(failure(L("Jadro prekladu skončilo bez odpovede."))) }
        do { try connection.launch() } catch {
            return finish(failure(L("Jadro prekladu sa nepodarilo spustiť: ") + error.localizedDescription))
        }
        connection.send(["cmd": "status"])
        DispatchQueue.main.asyncAfter(deadline: .now() + statusTimeout) {
            if current() {
                var late = TranslateStatus()
                late.message = L("Ollama neodpovedala včas.")
                finish(late)
                connection.onEvent = nil
                connection.onExit = nil
                connection.close()
            }
        }
    }

    static let statusChanged = Notification.Name("TranslateStatusChanged")

    // MARK: Titulkové stopy filmov

    /// Výsledok zisťovania stôp jedného filmu: zoznam, `missing` = chýba MKVToolNix, inak `message` s dôvodom.
    struct TrackListing {
        var tracks: [Translate.SubtitleTrack] = []
        var missing = false
        var message = ""
    }

    /// Zistí titulkové stopy filmov (jadro: mkvmerge -J, na pozadí); `done` príde raz na hlavnom vlákne.
    func loadTracks(paths: [String], done: @escaping ([String: TrackListing]) -> Void) {
        guard !paths.isEmpty else { return done([:]) }
        var results: [String: TrackListing] = [:]
        var finished = false
        guard let connection = TranslateConnection() else {
            return done(Dictionary(uniqueKeysWithValues: paths.map { ($0, TrackListing(message: L("Jadro prekladu sa nepodarilo spustiť: ") + L("Chýba súčasť aplikácie (rscc.py)."))) }))
        }
        func end() {
            guard !finished else { return }
            finished = true
            for path in paths where results[path] == nil { results[path] = TrackListing(message: L("Jadro prekladu neodpovedalo včas.")) }
            connection.onEvent = nil
            connection.onExit = nil
            connection.close()
            done(results)
        }
        connection.onEvent = { event in
            if case .tracks(let path, _, let tracks, let missing, let message) = event, paths.contains(path) {
                results[path] = TrackListing(tracks: tracks, missing: missing, message: message)
                if results.count == paths.count { end() }
            }
        }
        connection.onExit = { end() }
        do { try connection.launch() } catch {
            results = Dictionary(uniqueKeysWithValues: paths.map { ($0, TrackListing(message: L("Jadro prekladu sa nepodarilo spustiť: ") + error.localizedDescription)) })
            return end()
        }
        for path in paths { connection.send(["cmd": "tracks", "path": path]) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { end() }
    }

    // MARK: Fronta úloh

    /// Zaradí súbory do Prenosov (jeden riadok na súbor). `done` dostane cesty vzniknutých súborov (hlavné vlákno).
    @discardableResult
    func enqueue(paths: [String], options: TranslateOptions, holdsLease: Bool = false, done: @escaping ([String]) -> Void) -> [TranslateSession] {
        if holdsLease {   // dialóg už Ollamu zabezpečil: tento zámok preberá fronta (druhý sa vráti)
            if leaseHeld { OllamaKeeper.shared.release() } else { leaseHeld = true }
            leaseToken += 1
        }
        let batch = Batch()
        let group = TranslateBatch(done: done)
        for path in paths {
            let session = TranslateSession(path: path, options: options, batch: group)
            group.sessions.append(session)
            add(session, group: group, batch: batch)
        }
        showWindow?(group, nil)
        startNext()
        return group.sessions
    }

    /// Riadok v Prenosoch a miesto vo fronte pre jeden súbor.
    private func add(_ session: TranslateSession, group: TranslateBatch, batch: Batch) {
        let task = ShredTask(title: L("Prekladám: „\((session.path as NSString).lastPathComponent)“"), total: 100)
        task.isMedia = true
        task.isQuick = true
        task.paths = [(session.path as NSString).deletingLastPathComponent]
        task.note = L("Čaká na rad…")
        session.task = task
        let pending = Pending(path: session.path, options: session.options, task: task, batch: batch, session: session, done: group.done)
        let id = task.id
        task.onCancel = { [weak self] in DispatchQueue.main.async { self?.cancel(id) } }
        task.openAction = (L("Zobraziť preklad"), { [weak self] in self?.showWindow?(group, session) })
        queue.append(pending)
        ShredTasks.add(task)
    }

    /// „Pokračovať“ v okne: ten istý súbor s pôvodnými voľbami nadviaže na uložený stav (bez okna Preložiť…).
    func resume(_ session: TranslateSession) {
        guard session.task?.isActive != true, let group = session.batch else { return }
        var options = session.options
        options.resume = true
        options.resumable = [session.path]
        session.restart(options)
        group.picked = session
        if !leaseHeld, Translate.autoOllama {   // front drží Ollamu, kým v ňom niečo je (ako po okne „Preložiť…“)
            leaseHeld = true
            leaseToken += 1
            let token = leaseToken
            awaitingLease = true
            add(session, group: group, batch: Batch())
            group.changed()
            OllamaKeeper.shared.acquire { [weak self] ok, _ in
                guard let self, self.leaseToken == token else { return }
                if !ok { self.leaseHeld = false }   // nepodarilo sa: nič sa nedrží, chybu ohlási sama úloha
                self.awaitingLease = false
                self.startNext()
            }
            return
        }
        add(session, group: group, batch: Batch())
        group.changed()
        startNext()
    }

    func stop(_ session: TranslateSession) {
        guard let task = session.task, task.isActive else { return }
        session.batch?.picked = session   // okno ostane na zastavenom súbore, aj keď ide ďalší
        task.cancel()
    }

    private func cancel(_ id: UUID) {
        guard let pending = queue.first(where: { $0.task.id == id }) ?? current.flatMap({ $0.pending.task.id == id ? $0.pending : nil }) else { return }
        if let index = queue.firstIndex(where: { $0.task === pending.task }) {
            queue.remove(at: index)
            pending.task.state = .cancelled
            pending.session.end(.stopped, pending.task.statusText)
            NotificationCenter.default.post(name: ShredTasks.changed, object: pending.task)
            endLeaseIfIdle()
        } else if let current, current.pending.task === pending.task {
            pending.task.note = L("Ruším…")
            current.connection.cancel()
            pending.session.batch?.changed()
            NotificationCenter.default.post(name: ShredTasks.changed, object: pending.task)
        }
    }

    private func startNext() {
        guard current == nil else { return }
        guard !queue.isEmpty else { return endLeaseIfIdle() }
        guard !awaitingLease else { return }
        let pending = queue.removeFirst()
        let task = pending.task
        if pending.batch.failed {
            task.resultText = L("Preskočené: predchádzajúci preklad zlyhal.")
            task.state = .cancelled
            pending.session.end(.stopped, task.resultText ?? "")
            NotificationCenter.default.post(name: ShredTasks.changed, object: task)
            return startNext()
        }
        guard let connection = TranslateConnection() else {
            return fail(pending, message: TerminalCommand.script == nil ? L("Chýba súčasť aplikácie (rscc.py).")
                        : L("Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova."))
        }
        current = (pending, connection)
        task.note = L("Pripravujem…")
        let session = pending.session
        session.state = .running
        session.batch?.last = session
        session.batch?.changed()
        var finished = false
        connection.onEvent = { [weak self] event in
            guard let self, !finished else { return }
            // Udalosti iných súborov (a cudzie) sa ignorujú; `error` bez cesty patrí tejto úlohe.
            switch event {
            case .progress(let p, _, _, _, _, _, _, _), .finished(let p, _, _), .failed(let p, _, _, _, _), .partial(let p, _, _, _), .missingTool(let p, _):
                guard URL(fileURLWithPath: p).standardizedFileURL.path == URL(fileURLWithPath: pending.path).standardizedFileURL.path else { return }
            default: break
            }
            switch event {
            case .progress(_, let count, let total, let percent, let eta, let last, let text, let cut):
                guard task.isActive else { return }
                session.progress(done: count, total: total, eta: eta, note: last, text: text, cut: cut)
                task.done = Int64(percent)
                if !task.isCancelled {
                    task.note = Translate.progressNote(percent: percent, eta: eta, last: last)
                        + (OllamaKeeper.shared.runsByUs ? " · " + L("Ollama spustená appkou") : "")
                }
                NotificationCenter.default.post(name: ShredTasks.changed, object: task)
            case .finished(_, let output, let warning):
                finished = true
                task.done = 100
                let name = (output as NSString).lastPathComponent
                task.resultText = L("Preložené: \(name)") + (warning.isEmpty ? "" : " · " + L("Varovania: \(warning)"))
                task.state = .succeeded
                session.warned = !warning.isEmpty
                session.hasSaved = false
                session.savedFiles = [output]
                session.end(.finished, task.resultText ?? "")
                self.complete(connection, pending, outputs: [output])
            case .failed(_, let cancelled, let message, let saved, _):
                finished = true
                let savedText = saved.map { L("Rozpracovaný preklad sa uložil (\($0.done) z \($0.total)).") } ?? ""
                if saved != nil {
                    session.hasSaved = true
                    self.offerPartial(pending)
                }
                if cancelled || task.isCancelled {
                    task.resultText = saved.map { L("Zrušené – rozpracovaný preklad sa uložil (\($0.done) z \($0.total)). Môžete v ňom pokračovať.") }
                    task.state = .cancelled
                    session.end(.stopped, task.statusText)
                    self.complete(connection, pending, outputs: [])
                } else {
                    self.fail(pending, message: message + (savedText.isEmpty ? "" : " " + savedText), connection: connection)
                }
            case .missingTool(_, let message):
                finished = true
                self.fail(pending, message: message, connection: connection, offerTools: true)
            case .error(let message):
                finished = true
                self.fail(pending, message: message, connection: connection)
            case .ollama(let state, _, _):
                if state == "starting" { session.starting = true }
                if state == "started_by_us" { session.starting = false; session.startedByUs = true }
                if state == "external" { session.starting = false }
                session.batch?.changed()
            default:
                break
            }
        }
        connection.onExit = { [weak self] in
            guard let self, !finished, self.current?.pending.task === task else { return }
            finished = true
            if task.isCancelled {
                task.state = .cancelled
                self.complete(connection, pending, outputs: [])
            } else {
                self.fail(pending, message: L("Jadro prekladu skončilo bez výsledku."), connection: connection)
            }
        }
        func launchNow(pagesFile: String?) {
            // Text dokumentu v súbore nesmie ostať, keď sa žiadosť nikdy neodošle (zrušené pred odoslaním, jadro sa nespustilo).
            func discard() { if let pagesFile { unlink(pagesFile) } }
            if task.isCancelled {
                discard()
                finished = true
                task.state = .cancelled
                return complete(connection, pending, outputs: [])
            }
            do { try connection.launch() } catch {
                discard()
                current = nil
                return fail(pending, message: L("Jadro prekladu sa nepodarilo spustiť: ") + error.localizedDescription)
            }
            var request = pending.options.request(path: pending.path)
            if let pagesFile { request["pages_file"] = pagesFile }
            connection.send(request)
            if task.isCancelled { connection.cancel() }
        }
        // PDF a obrázok si appka prečíta sama (PDFKit, Vision – na tomto počítači); jadro dostane len text strán. Pri pokračovaní
        // je text už v uloženom stave, takže sa nič nerozpoznáva znova.
        let kind = Translate.source(pending.path)
        let resuming = pending.options.resume && pending.options.resumable.contains(pending.path)
        if (kind == .pdf || kind == .image) && !resuming {
            task.note = L("Čítam text dokumentu…")
            session.note = task.note
            session.batch?.changed()
            let path = pending.path
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Result { try QuickActions.documentPages(path, limits: true, cancelled: { task.isCancelled }) }
                DispatchQueue.main.async { [weak self] in
                    guard let self, !finished, self.current?.pending.task === task else { return }
                    if task.isCancelled {
                        finished = true
                        task.state = .cancelled
                        self.complete(connection, pending, outputs: [])
                        return
                    }
                    switch result {
                    case .failure(let error):
                        finished = true
                        self.fail(pending, message: error.localizedDescription, connection: connection)
                    case .success(let pages):
                        do { launchNow(pagesFile: try Translate.writePagesFile(pages)) } catch {
                            finished = true
                            self.fail(pending, message: error.localizedDescription, connection: connection)
                        }
                    }
                }
            }
        } else {
            launchNow(pagesFile: nil)
        }
    }

    private func complete(_ connection: TranslateConnection, _ pending: Pending, outputs: [String]) {
        if pending.session.isRunning { pending.session.end(.stopped, pending.task.statusText) }   // zrušené pred odoslaním a pod.
        connection.onEvent = nil
        connection.onExit = nil
        connection.close()
        current = nil
        lastTask = pending.task
        NotificationCenter.default.post(name: ShredTasks.changed, object: pending.task)
        if !outputs.isEmpty { pending.done(outputs) }
        startNext()
    }

    private func fail(_ pending: Pending, message: String, connection: TranslateConnection? = nil, offerTools: Bool = false) {
        pending.task.state = .failed(message)
        pending.task.errors = [message]
        pending.session.end(.failed, message)
        pending.batch.failed = true
        connection?.onEvent = nil
        connection?.onExit = nil
        connection?.close()
        current = nil
        lastTask = pending.task
        NotificationCenter.default.post(name: ShredTasks.changed, object: pending.task)
        // Jedno hlásenie na dávku: ďalšie súbory sa preskočia (zlyhali by rovnako).
        let alert = NSAlert()
        alert.messageText = L("Preklad súborov")
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        if offerTools { alert.addButton(withTitle: L("Pomocné nástroje…")) }
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        ModalLater.run { if alert.runKeyed() == .alertSecondButtonReturn { Dependencies.show(selecting: "media") } }
        startNext()
    }

    /// Riadok zastaveného alebo zlyhaného prekladu s uloženým stavom dostane tlačidlo „Uložiť doterajší preklad…“.
    private func offerPartial(_ pending: Pending) {
        let code = pending.options.target
        // Bez odkazu na úlohu samotnú (riadok by inak nikdy nezanikol).
        let (path, track, session, done) = (pending.path, pending.options.tracks[pending.path], pending.session, pending.done)
        pending.task.extraAction = (L("Uložiť doterajší preklad…"), { [weak self] in
            self?.savePartial(path: path, target: code, track: track) { made in
                session.savedFiles = made
                session.batch?.changed()
                done(made)
            }
        })
    }

    /// Z uloženého stavu vznikne súbor „zmluva (sk, čiastočný).docx“ vedľa originálu (nepreložené úseky ostanú v pôvodnom
    /// jazyku); stav ostáva, takže „Pokračovať“ ďalej funguje. `done` dostane vzniknuté súbory (hlavné vlákno).
    func savePartial(path: String, target: String, track: Int? = nil, done: @escaping ([String]) -> Void) {
        func report(_ text: String, warning: Bool) {
            let alert = NSAlert()
            alert.messageText = L("Preklad súborov")
            alert.informativeText = text
            alert.alertStyle = warning ? .warning : .informational
            alert.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            ModalLater.run { _ = alert.runKeyed() }
        }
        guard let connection = TranslateConnection() else { return report(L("Jadro prekladu sa nepodarilo spustiť: "), warning: true) }
        var finished = false
        func end() {
            finished = true
            connection.onEvent = nil
            connection.onExit = nil
            connection.close()
        }
        connection.onEvent = { event in
            guard !finished else { return }
            switch event {
            case .partial(_, let output, _, _):
                end()
                report(L("Uložený doterajší preklad: \((output as NSString).lastPathComponent)"), warning: false)
                done([output])
            case .failed(_, _, let message, _, true), .error(let message):
                end()
                report(message, warning: true)
            default: break
            }
        }
        connection.onExit = { if !finished { end(); report(L("Jadro prekladu skončilo bez výsledku."), warning: true) } }
        do { try connection.launch() } catch { return report(L("Jadro prekladu sa nepodarilo spustiť: ") + error.localizedDescription, warning: true) }
        var request: [String: Any] = ["cmd": "partial", "path": path, "target": target, "state_dir": Translate.stateBase]
        if let track { request["track"] = track }
        connection.send(request)
    }

    /// Pri ukončení appky: jadro dostane SIGTERM a niekoľko sekúnd na zrušenie práce, uloženie stavu a zmazanie dočasných
    /// súborov (appka sa už pred ukončením pýta na bežiace úlohy); po lehote ho zabije SIGKILL (stav je aj tak uložený po každej požiadavke).
    func shutdownForQuit() {
        current?.connection.killNow()
    }
}
/// Ollama spustená appkou na čas prekladu: jedno trvalé spojenie s jadrom (`rscc translate-serve`) ju drží, kým ju appka potrebuje
/// (dialóg Preložiť…, front prekladov), a po poslednom preklade ju jadro po krátkej výdrži zastaví. Zastaví sa LEN tá, ktorú spustila
/// appka (jadro to hlási ako started_by_us); Ollama, ktorú spustil používateľ, ostáva. Pri ukončení appky sa zastaví hneď.
final class OllamaKeeper {
    static let shared = OllamaKeeper()
    static let changed = Notification.Name("OllamaKeeperChanged")

    enum State: Equatable { case idle, starting, external, ours, stopping }
    private(set) var state: State = .idle { didSet { if state != oldValue { notify() } } }
    /// „Nechať bežať“: naša Ollama sa nezastaví po preklade, až pri ukončení appky.
    private(set) var kept = false
    private var refs = 0
    private var connection: TranslateConnection?
    private var waiters: [(Bool, String) -> Void] = []

    /// Len pre testy: iné spojenie namiesto `rscc translate-serve` (rovnako ako TranslateConnection.testCommand).
    var isHeld: Bool { refs > 0 }
    /// Ollama beží a spustila ju appka.
    var runsByUs: Bool { state == .ours }
    /// Po poslednom preklade: naša Ollama sa o chvíľu zastaví (kým ju používateľ nenechá bežať).
    var stopsSoon: Bool { state == .ours && refs == 0 && !kept }
    /// „Zastaviť teraz“ sa ponúka len keď Ollamu nechala bežať a práve ju nepoužíva žiadny preklad (jadro by zastavenie aj tak odložilo).
    var canStopNow: Bool { state == .ours && kept && refs == 0 }

    private func notify() {
        TranslateController.shared.invalidate()
        NotificationCenter.default.post(name: Self.changed, object: nil)
    }

    /// Zabezpečí bežiacu Ollamu (spustí ju, ak treba a ak to dovoľuje nastavenie). `done(true, "")` = beží a držíme ju (po skončení
    /// treba zavolať `release()`); `done(false, text)` = nepodarilo sa, nič sa nedrží.
    func acquire(done: @escaping (Bool, String) -> Void) {
        refs += 1
        if connection == nil || connection?.isRunning != true {
            guard let fresh = TranslateConnection() else {
                refs -= 1
                return done(false, TerminalCommand.script == nil ? L("Chýba súčasť aplikácie (rscc.py).")
                            : L("Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova."))
            }
            fresh.onEvent = { [weak self, weak fresh] event in
                guard let self, let fresh, self.connection === fresh, case .ollama(let state, _, let message) = event else { return }
                self.handle(state: state, message: message)
            }
            fresh.onExit = { [weak self, weak fresh] in
                guard let self, let fresh, self.connection === fresh else { return }
                self.connection = nil
                self.state = .idle
                self.kept = false
                let list = self.waiters
                self.waiters = []
                self.refs = 0
                list.forEach { $0(false, L("Jadro prekladu skončilo bez výsledku.")) }
            }
            do { try fresh.launch() } catch {
                refs -= 1
                return done(false, L("Jadro prekladu sa nepodarilo spustiť: ") + error.localizedDescription)
            }
            connection = fresh
        }
        waiters.append(done)
        connection?.send(["cmd": "ollama_acquire", "auto": Translate.autoOllama])
    }

    private func handle(state new: String, message: String) {
        switch new {
        case "starting": state = .starting
        case "started_by_us": state = .ours; resolve(true, "")
        case "external": state = .external; resolve(true, "")
        case "stopping": state = .stopping
        case "stopped":
            state = .idle
            kept = false
            if refs == 0 { closeConnection() }
        case "failed":
            state = .idle
            refs = max(0, refs - waiters.count)
            resolve(false, message.isEmpty ? L("Ollamu sa nepodarilo spustiť.") : message)
            if refs == 0 { closeConnection() }
        default: break
        }
    }

    private func resolve(_ ok: Bool, _ message: String) {
        let list = waiters
        waiters = []
        list.forEach { $0(ok, message) }
    }

    private func closeConnection() {
        guard let old = connection else { return }
        connection = nil
        old.onEvent = nil
        old.onExit = nil
        old.close()
    }

    /// Úloha Ollamu už nepotrebuje. Naša Ollama sa po krátkej výdrži zastaví (jadro), cudzia sa nechá bežať a spojenie sa zavrie.
    func release() {
        guard refs > 0 else { return }
        refs -= 1
        guard refs == 0 else { return }
        if state == .ours || state == .stopping || state == .starting {
            connection?.send(["cmd": "ollama_release"])
            notify()
        } else {
            kept = false
            closeConnection()
            state = .idle
        }
    }

    func keepRunning() {
        guard state == .ours else { return }
        kept = true
        connection?.send(["cmd": "ollama_keep"])
        notify()
    }

    func stopNow() {
        kept = false
        connection?.send(["cmd": "ollama_stop"])
        notify()
    }

    /// Pri ukončení appky: spojenie dostane SIGTERM a jadro naše Ollamu zastaví.
    func shutdownForQuit() {
        connection?.killNow()
    }
}
#endif
