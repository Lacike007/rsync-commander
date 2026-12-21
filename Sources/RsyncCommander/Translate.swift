// Len macOS: tento súbor potrebuje AppKit (klient podprocesu je v CastClient.swift).
#if canImport(AppKit)
import AppKit

/// Preklad súborov offline cez lokálnu Ollamu: jadro je to isté ako `rscc translate` a okno Linux/Windows (linux/rsc_translate.py),
/// appka ho spúšťa cez `rscc translate-serve` (JSON riadky na stdin a stdout, ako pri posielaní do TV). Ollamu ani model appka
/// neinštaluje ani nesťahuje. Tento súbor: overenie a čistenie udalostí, mená výsledných súborov, zoznam jazykov a formátov.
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

    static let extensions: Set<String> = ["srt", "vtt", "txt", "md", "markdown", "docx", "odt", "epub"]

    static func isTranslatable(_ path: String) -> Bool {
        extensions.contains((path as NSString).pathExtension.lowercased())
    }

    static func languageName(_ code: String) -> String? { languages.first { $0.code == code }?.name }

    /// Meno výsledku vedľa originálu („zmluva.docx“ + sk → „zmluva (sk).docx“), rovnako ako `output_name` v jadre. Ak také meno
    /// už existuje, jadro pridá číslo; toto je meno pre prípad, že je voľné.
    static func outputName(path: String, code: String) -> String {
        let name = (path as NSString).lastPathComponent
        let ext = (name as NSString).pathExtension
        var stem = (name as NSString).deletingPathExtension
        if stem.isEmpty { stem = name }
        let safe = String(code.lowercased().filter { ($0 >= "a" && $0 <= "z") || ($0 >= "0" && $0 <= "9") || $0 == "-" })
        return String(stem.prefix(150)) + " (" + safe + ")" + (ext.isEmpty ? "" : "." + ext)
    }

    /// Súbor s rozpracovaným prekladom, ktorý jadro píše do tohto priečinka (podpriečinok `translate`).
    static var stateBase: String {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/RsyncCommander").path
    }

    /// Slovenské texty z katalógu jadra → aktuálny jazyk (L() chce literál, preto zoznam).
    static func localizedNote(_ note: String) -> String {
        switch note {
        case "Najmenší model; presný názov v Ollame si overte v jej knižnici.": return L("Najmenší model; presný názov v Ollame si overte v jej knižnici.")
        case "Rýchly, no kvalita je zreteľne slabšia (české slová, chybné rody).": return L("Rýchly, no kvalita je zreteľne slabšia (české slová, chybné rody).")
        case "Odporúčaný na dokumenty a titulky; takmer správna slovenčina.": return L("Odporúčaný na dokumenty a titulky; takmer správna slovenčina.")
        case "Najlepší štýl pre náročné texty, no pomalý; chce 32 GB RAM alebo viac.": return L("Najlepší štýl pre náročné texty, no pomalý; chce 32 GB RAM alebo viac.")
        default: return note
        }
    }

    static func etaText(_ seconds: Int) -> String {
        if seconds < 60 { return "\(max(seconds, 1)) s" }
        if seconds < 3600 { return "\((seconds + 30) / 60) min" }
        return "\(seconds / 3600) h \((seconds % 3600) / 60) min"
    }

    static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .binary) }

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
    }

    var state = "not_running"
    var model: String?
    var installed: [String] = []
    var skippedCloud: [String] = []
    var ram: Int64?
    var recommended: String?
    var message = ""
    var catalog: [CatalogItem] = []
    /// Pomocník (Python, rscc.py) sa nedal spustiť – to nie je „Ollama nebeží“; krátky text do ponuky.
    var engineProblem: String?

    var isReady: Bool { state == "ready" }

    private static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return n.doubleValue.isFinite ? n.doubleValue : nil
    }

    private static func names(_ value: Any?) -> [String] {
        ((value as? [Any]) ?? []).prefix(200).compactMap { ($0 as? String).map { FileInfo.clean($0, limit: 120) } }.filter { !$0.isEmpty }
    }

    private static func languageKind(_ value: Any?) -> String {
        if let text = value as? String { return text == "all" ? "all" : "unknown" }
        return value is [Any] ? "list" : "unknown"
    }

    private static func languageCodes(_ value: Any?) -> [String] {
        ((value as? [Any]) ?? []).prefix(200).compactMap { ($0 as? String).map { FileInfo.clean($0, limit: 12) } }
    }

    static func from(_ body: [String: Any]) -> TranslateStatus {
        var s = TranslateStatus()
        if let state = body["state"] as? String, ["not_running", "missing", "ready"].contains(state) { s.state = state }
        s.model = (body["model"] as? String).map { FileInfo.clean($0, limit: 120) }.flatMap { $0.isEmpty ? nil : $0 }
        s.installed = names(body["installed"])
        s.skippedCloud = names(body["skipped_cloud"])
        if let r = number(body["ram"]), r > 0, r < 1e15 { s.ram = Int64(r) }
        s.recommended = (body["recommended"] as? String).map { FileInfo.clean($0, limit: 120) }.flatMap { $0.isEmpty ? nil : $0 }
        s.message = FileInfo.clean((body["message"] as? String) ?? "", limit: 600)
        for case let item as [String: Any] in ((body["catalog"] as? [Any]) ?? []).prefix(20) {
            guard let id = item["id"] as? String, let label = item["label"] as? String else { continue }
            let tier = (item["tier"] as? String) ?? ""
            s.catalog.append(CatalogItem(
                id: FileInfo.clean(id, limit: 120), label: FileInfo.clean(label, limit: 120),
                tier: ["minimum", "lowest", "recommended", "best"].contains(tier) ? tier : "",
                note: FileInfo.clean((item["note"] as? String) ?? "", limit: 300),
                installedAs: (item["installed_as"] as? String).map { FileInfo.clean($0, limit: 120) }.flatMap { $0.isEmpty ? nil : $0 },
                disk: Int64(max(0, min(number(item["disk"]) ?? 0, 1e13))), ram: Int64(max(0, min(number(item["ram"]) ?? 0, 1e13))),
                languages: Self.languageKind(item["languages"]), languageList: Self.languageCodes(item["languages"]),
                pullName: (item["name"] as? String).map { FileInfo.clean($0, limit: 120) }.flatMap { $0.isEmpty ? nil : $0 }))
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
    case progress(path: String, done: Int, total: Int, percent: Int, eta: Int?, last: String)
    case finished(path: String, output: String, warning: String)
    case partial(path: String, output: String, done: Int, total: Int)
    case glossary(path: String, entries: Int, message: String)
    case failed(path: String, cancelled: Bool, message: String, saved: (done: Int, total: Int)?, isPartial: Bool)
    case error(String)

    static func == (lhs: TranslateEvent, rhs: TranslateEvent) -> Bool { String(describing: lhs) == String(describing: rhs) }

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
                             eta: int(body["eta"], max: 1e8), last: FileInfo.clean((body["last"] as? String) ?? "", limit: 200))
        case "finished":
            return .finished(path: path, output: (body["output"] as? String) ?? "",
                             warning: FileInfo.clean((body["warning"] as? String) ?? "", limit: 400))
        case "partial":
            return .partial(path: path, output: (body["output"] as? String) ?? "", done: int(body["done"]) ?? 0, total: int(body["total"]) ?? 0)
        case "glossary":
            return .glossary(path: path, entries: int(body["entries"]) ?? 0, message: FileInfo.clean((body["message"] as? String) ?? "", limit: 300))
        case "failed":
            var saved: (Int, Int)?
            if let s = body["saved"] as? [String: Any], let d = int(s["done"]), let t = int(s["total"]), d > 0, d < t { saved = (d, t) }
            return .failed(path: path, cancelled: (body["cancelled"] as? Bool) == true,
                           message: FileInfo.clean((body["message"] as? String) ?? "", limit: 300), saved: saved.map { (done: $0.0, total: $0.1) },
                           isPartial: (body["partial"] as? Bool) == true)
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
    var resume = false
    /// Súbory, ktoré majú rozpracovaný preklad (pokračuje sa len v nich).
    var resumable: Set<String> = []

    /// Požiadavka `start` pre jadro.
    func request(path: String) -> [String: Any] {
        var r: [String: Any] = ["cmd": "start", "path": path, "target": target, "model": model,
                                "resume": resume && resumable.contains(path), "state_dir": Translate.stateBase]
        if let source { r["source"] = source }
        if let tone { r["tone"] = tone }
        if let glossary { r["glossary"] = glossary }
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
    /// Skončí jadro: požiada o koniec a po sekunde ho zabije.
    func close() { client.stop() }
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

    private struct Pending {
        let path: String
        let options: TranslateOptions
        let task: ShredTask
        let batch: Batch
        let done: ([String]) -> Void
    }
    private final class Batch { var failed = false }
    private var queue: [Pending] = []
    private var current: (pending: Pending, connection: TranslateConnection)?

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
        guard !refreshing else { return }
        refreshing = true
        func finish(_ status: TranslateStatus) {
            guard refreshing else { return }
            refreshing = false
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
            if self.refreshing {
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

    // MARK: Fronta úloh

    /// Zaradí súbory do Prenosov (jeden riadok na súbor). `done` dostane cesty vzniknutých súborov (hlavné vlákno).
    func enqueue(paths: [String], options: TranslateOptions, done: @escaping ([String]) -> Void) {
        let batch = Batch()
        for path in paths {
            let task = ShredTask(title: L("Prekladám: „\((path as NSString).lastPathComponent)“"), total: 100)
            task.isMedia = true
            task.isQuick = true
            task.paths = [(path as NSString).deletingLastPathComponent]
            task.note = L("Čaká na rad…")
            let pending = Pending(path: path, options: options, task: task, batch: batch, done: done)
            task.onCancel = { [weak self] in DispatchQueue.main.async { self?.cancel(pending) } }
            queue.append(pending)
            ShredTasks.add(task)
        }
        startNext()
    }

    private func cancel(_ pending: Pending) {
        if let index = queue.firstIndex(where: { $0.task === pending.task }) {
            queue.remove(at: index)
            pending.task.state = .cancelled
            NotificationCenter.default.post(name: ShredTasks.changed, object: pending.task)
        } else if let current, current.pending.task === pending.task {
            pending.task.note = L("Ruším…")
            current.connection.cancel()
            NotificationCenter.default.post(name: ShredTasks.changed, object: pending.task)
        }
    }

    private func startNext() {
        guard current == nil, !queue.isEmpty else { return }
        let pending = queue.removeFirst()
        let task = pending.task
        if pending.batch.failed {
            task.resultText = L("Preskočené: predchádzajúci preklad zlyhal.")
            task.state = .cancelled
            NotificationCenter.default.post(name: ShredTasks.changed, object: task)
            return startNext()
        }
        guard let connection = TranslateConnection() else {
            return fail(pending, message: TerminalCommand.script == nil ? L("Chýba súčasť aplikácie (rscc.py).")
                        : L("Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova."))
        }
        current = (pending, connection)
        task.note = L("Pripravujem…")
        var finished = false
        connection.onEvent = { [weak self] event in
            guard let self, !finished else { return }
            // Udalosti iných súborov (a cudzie) sa ignorujú; `error` bez cesty patrí tejto úlohe.
            switch event {
            case .progress(let p, _, _, _, _, _), .finished(let p, _, _), .failed(let p, _, _, _, _), .partial(let p, _, _, _):
                guard URL(fileURLWithPath: p).standardizedFileURL.path == URL(fileURLWithPath: pending.path).standardizedFileURL.path else { return }
            default: break
            }
            switch event {
            case .progress(_, _, _, let percent, let eta, let last):
                guard task.isActive else { return }
                task.done = Int64(percent)
                if !task.isCancelled { task.note = Translate.progressNote(percent: percent, eta: eta, last: last) }
                NotificationCenter.default.post(name: ShredTasks.changed, object: task)
            case .finished(_, let output, let warning):
                finished = true
                task.done = 100
                let name = (output as NSString).lastPathComponent
                task.resultText = L("Preložené: \(name)") + (warning.isEmpty ? "" : " · " + L("Varovania: \(warning)"))
                task.state = .succeeded
                self.complete(connection, pending, outputs: [output])
            case .failed(_, let cancelled, let message, let saved, _):
                finished = true
                let savedText = saved.map { L("Rozpracovaný preklad sa uložil (\($0.done) z \($0.total)).") } ?? ""
                if saved != nil { self.offerPartial(pending) }
                if cancelled || task.isCancelled {
                    task.resultText = saved.map { L("Zrušené – rozpracovaný preklad sa uložil (\($0.done) z \($0.total)). Môžete v ňom pokračovať.") }
                    task.state = .cancelled
                    self.complete(connection, pending, outputs: [])
                } else {
                    self.fail(pending, message: message + (savedText.isEmpty ? "" : " " + savedText), connection: connection)
                }
            case .error(let message):
                finished = true
                self.fail(pending, message: message, connection: connection)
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
        do { try connection.launch() } catch {
            current = nil
            return fail(pending, message: L("Jadro prekladu sa nepodarilo spustiť: ") + error.localizedDescription)
        }
        connection.send(pending.options.request(path: pending.path))
        if task.isCancelled { connection.cancel() }
    }

    private func complete(_ connection: TranslateConnection, _ pending: Pending, outputs: [String]) {
        connection.onEvent = nil
        connection.onExit = nil
        connection.close()
        current = nil
        NotificationCenter.default.post(name: ShredTasks.changed, object: pending.task)
        if !outputs.isEmpty { pending.done(outputs) }
        startNext()
    }

    private func fail(_ pending: Pending, message: String, connection: TranslateConnection? = nil) {
        pending.task.state = .failed(message)
        pending.task.errors = [message]
        pending.batch.failed = true
        connection?.onEvent = nil
        connection?.onExit = nil
        connection?.close()
        current = nil
        NotificationCenter.default.post(name: ShredTasks.changed, object: pending.task)
        // Jedno hlásenie na dávku: ďalšie súbory sa preskočia (zlyhali by rovnako).
        let alert = NSAlert()
        alert.messageText = L("Preklad súborov")
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { _ = alert.runKeyed() }
        startNext()
    }

    /// Riadok zastaveného alebo zlyhaného prekladu s uloženým stavom dostane tlačidlo „Uložiť doterajší preklad…“.
    private func offerPartial(_ pending: Pending) {
        let code = pending.options.target
        pending.task.extraAction = (L("Uložiť doterajší preklad…"), { [weak self] in
            self?.savePartial(path: pending.path, target: code) { pending.done($0) }
        })
    }

    /// Z uloženého stavu vznikne súbor „zmluva (sk, čiastočný).docx“ vedľa originálu (nepreložené úseky ostanú v pôvodnom
    /// jazyku); stav ostáva, takže „Pokračovať“ ďalej funguje. `done` dostane vzniknuté súbory (hlavné vlákno).
    func savePartial(path: String, target: String, done: @escaping ([String]) -> Void) {
        func report(_ text: String, warning: Bool) {
            let alert = NSAlert()
            alert.messageText = L("Preklad súborov")
            alert.informativeText = text
            alert.alertStyle = warning ? .warning : .informational
            alert.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.async { _ = alert.runKeyed() }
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
        connection.send(["cmd": "partial", "path": path, "target": target, "state_dir": Translate.stateBase])
    }

    /// Pri ukončení appky: jadro dostane SIGTERM a niekoľko sekúnd na zrušenie práce, uloženie stavu a zmazanie dočasných
    /// súborov (appka sa už pred ukončením pýta na bežiace úlohy); po lehote ho zabije SIGKILL (stav je aj tak uložený po každej požiadavke).
    func shutdownForQuit() {
        current?.connection.killNow()
    }
}
#endif
