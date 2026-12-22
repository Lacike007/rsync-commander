// Len macOS: tento súbor potrebuje AppKit (klient podprocesu je v CastClient.swift).
#if canImport(AppKit)
import AppKit
import CryptoKit

/// Hľadanie uložených prepisov v dialógu: každá cesta musí dostať odpoveď `saved` (aj s chybou), inak by tlačidlo zostalo vypnuté.
/// Chyba jadra (`error`, `saved` s textom) alebo jeho zánik čakanie ukončí a ukáže sa používateľovi – dialóg sa nikdy nezasekne.
struct SavedLookup {
    var generation = 0   // číslo hľadania; odpovede z prechádzajúcej voľby modelu či jazyka sa zahodia
    var pending: Set<String> = []
    var saved: [String: (segments: Int, doneMs: Int)] = [:]
    var error = ""

    mutating func reset() { generation += 1; pending = []; saved = [:]; error = "" }

    /// Začne hľadanie pre `paths`; vráti číslo hľadania (posiela sa ako `tag`).
    mutating func begin(_ paths: [String]) -> Int {
        reset()
        pending = Set(paths)
        return generation
    }

    /// Spracuje udalosť; vráti true, keď sa zmenil stav (treba prekresliť).
    mutating func handle(_ event: TranscribeEvent) -> Bool {
        switch event {
        case .saved(let path, let segments, let doneMs, _, let tag, let message):
            guard tag == generation, pending.contains(path) else { return false }
            pending.remove(path)
            if segments > 0 { saved[path] = (segments, doneMs) }
            if !message.isEmpty { error = message }
            return true
        case .error(let message):
            pending = []
            error = message
            return true
        default:
            return false
        }
    }

    /// Jadro zaniklo bez odpovede.
    mutating func connectionLost() {
        guard !pending.isEmpty else { return }
        pending = []
        error = L("Jadro prepisu skončilo bez výsledku.")
    }
}

/// Prepis reči na text: jadro je to isté ako `rscc transcribe` a okno Linux/Windows (linux/rsc_transcribe.py), appka ho spúšťa cez
/// `rscc transcribe-serve` (JSON riadky na stdin a stdout, ako pri preklade). Jadro číta segmenty, ktoré whisper-cli vypisuje počas
/// behu, každý hotový hneď uloží do súkromného priečinka stavov a pri „Pokračovať“ nadviaže od konca posledného (`-ot`).
/// Tento súbor: overenie a čistenie udalostí, požiadavky, relácia prepisu, fronta úloh v Prenosoch.
enum Transcribe {
    /// Jazyky reči (kód → anglický názov), rovnaké ako v jadre; zhodu s linux/rsc_transcribe.py kontroluje --transcribe-selftest.
    static let languages = Translate.languages.filter { !["fil", "zu"].contains($0.code) }   // whisper nemá filipínčinu ani zulučinu
    static let formats = ["txt", "srt", "vtt"]

    static func languageName(_ code: String) -> String? { languages.first { $0.code == code }?.name }

    /// „3:07“ alebo „1:02:03“ z milisekúnd.
    static func clock(_ ms: Int) -> String {
        let seconds = max(0, ms) / 1000
        return seconds >= 3600 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds % 3600 / 60, seconds % 60)
                               : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// Súbor so stavmi jadro píše do podpriečinka `transcribe` tohto priečinka (rovnako ako stavy prekladu).
    static var stateBase: String { Translate.stateBase }

    /// Zámok zdrojového súboru: ten istý súbor (`<hash>.lock` v priečinku stavov, flock) ako v jadre (rsc_transcribe.SourceLock); naraz
    /// teda prepisuje najviac jedna úloha – nová cez `rscc transcribe-serve`, `rscc transcribe`, druhá inštancia aj starý jednoduchý
    /// prepis (OpenAI whisper). Zámok zaniká aj pri páde procesu. Vráti deskriptor, alebo nil, keď súbor práve prepisuje niekto iný.
    static var lockBaseOverride: String?   // len pre test

    static func lockSource(_ path: String) -> Int32? {
        let folder = (lockBaseOverride ?? stateBase) + "/transcribe"
        let fm = FileManager.default
        if let info = try? fm.attributesOfItem(atPath: folder) {
            guard info[.type] as? FileAttributeType == .typeDirectory else { return nil }
        } else if (try? fm.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) == nil {
            return nil
        }
        let key = SHA256.hash(data: Data(("lock\0" + URL(fileURLWithPath: path).standardizedFileURL.path).utf8))
            .map { String(format: "%02x", $0) }.joined().prefix(40)
        let lock = folder + "/" + key + ".lock"
        for _ in 0..<5 {
            let fd = open(lock, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { return nil }
            guard flock(fd, LOCK_EX | LOCK_NB) == 0 else { close(fd); return nil }
            var mine = stat(), onDisk = stat()
            if fstat(fd, &mine) == 0, stat(lock, &onDisk) == 0, mine.st_ino == onDisk.st_ino { return fd }
            close(fd)   // súbor medzitým zmazala iná úloha: zámok treba na tom, čo v priečinku naozaj je
        }
        return nil
    }

    static func unlockSource(_ path: String, _ fd: Int32) {
        let key = SHA256.hash(data: Data(("lock\0" + URL(fileURLWithPath: path).standardizedFileURL.path).utf8))
            .map { String(format: "%02x", $0) }.joined().prefix(40)
        unlink((lockBaseOverride ?? stateBase) + "/transcribe/" + key + ".lock")   // ešte pod zámkom
        close(fd)
    }

    /// Poznámka ku katalógovému modelu (rovnaká ako v Nastaveniach); vlastný model ju nemá.
    static func modelNote(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return Whisper.catalog.first { $0.file == name }?.note ?? L("vlastný model")
    }

    /// Riadok v Prenosoch: „42 % · posledná veta“ (alebo čas, keď dĺžka média nie je známa).
    static func progressNote(percent: Int?, doneMs: Int, last: String) -> String {
        var note = percent.map { "\($0) %" } ?? clock(doneMs)
        let sentence = last.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        if !sentence.isEmpty { note += " · " + (sentence.count > 120 ? String(sentence.prefix(117)) + "…" : sentence) }
        return note
    }
}

/// Udalosť z `rscc transcribe-serve`; každé pole je overené podľa typu, texty vyčistené.
enum TranscribeEvent: Equatable {
    struct ModelInfo: Equatable {
        var path: String
        var name: String
        var englishOnly: Bool
    }

    case models([ModelInfo], whisper: Bool, ffmpeg: Bool)
    case saved(path: String, segments: Int, doneMs: Int, durationMs: Int?, tag: Int, message: String)
    case segment(path: String, index: Int, start: Int, end: Int, text: String)
    case progress(path: String, percent: Int?, doneMs: Int, durationMs: Int?)
    case finished(path: String, outputs: [String])
    case partial(path: String, outputs: [String], segments: Int)
    case failed(path: String, cancelled: Bool, message: String, saved: (segments: Int, doneMs: Int)?, isPartial: Bool)
    case error(String)

    static func == (lhs: TranscribeEvent, rhs: TranscribeEvent) -> Bool { String(describing: lhs) == String(describing: rhs) }

    private static func int(_ value: Any?, max limit: Double = 1.5e9) -> Int? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite,
              n.doubleValue >= 0, n.doubleValue <= limit else { return nil }
        return Int(n.doubleValue)
    }

    private static func paths(_ value: Any?) -> [String] {
        ((value as? [Any]) ?? []).prefix(10).compactMap { ($0 as? String).flatMap { $0.hasPrefix("/") && !$0.contains("\0") ? $0 : nil } }
    }

    static func from(_ name: String, _ body: [String: Any]) -> TranscribeEvent? {
        let path = (body["path"] as? String) ?? ""
        switch name {
        case "models":
            var list: [ModelInfo] = []
            for case let item as [String: Any] in ((body["models"] as? [Any]) ?? []).prefix(200) {
                guard let p = item["path"] as? String, p.hasPrefix("/") else { continue }
                list.append(ModelInfo(path: p, name: FileInfo.clean((item["name"] as? String) ?? "", limit: 120),
                                      englishOnly: (item["english_only"] as? Bool) == true))
            }
            return .models(list, whisper: (body["whisper_cli"] as? Bool) == true, ffmpeg: (body["ffmpeg"] as? Bool) == true)
        case "saved":
            return .saved(path: path, segments: int(body["segments"]) ?? 0, doneMs: int(body["done_ms"]) ?? 0,
                          durationMs: int(body["duration_ms"]), tag: int(body["tag"]) ?? 0,
                          message: FileInfo.clean((body["message"] as? String) ?? "", limit: 300))
        case "segment":
            let start = int(body["start"], max: 1.44e9) ?? 0
            let end = max(start, int(body["end"], max: 1.44e9) ?? start)
            // Text zo whisperu je nedôveryhodný: bez riadiacich a smerových znakov, najviac 2000 znakov, vždy len obyčajný text.
            return .segment(path: path, index: int(body["index"], max: 1e6) ?? 0, start: start, end: end,
                            text: FileInfo.clean((body["text"] as? String) ?? "", limit: 2000))
        case "progress":
            return .progress(path: path, percent: int(body["percent"], max: 100).map { min(99, $0) }, doneMs: int(body["done_ms"], max: 1.44e9) ?? 0,
                             durationMs: int(body["duration_ms"], max: 1.44e9))
        case "finished":
            return .finished(path: path, outputs: paths(body["outputs"]))
        case "partial":
            return .partial(path: path, outputs: paths(body["outputs"]), segments: int(body["segments"]) ?? 0)
        case "failed":
            var saved: (Int, Int)?
            if let s = body["saved"] as? [String: Any], let n = int(s["segments"]), let d = int(s["done_ms"], max: 1.44e9), n > 0 { saved = (n, d) }
            return .failed(path: path, cancelled: (body["cancelled"] as? Bool) == true,
                           message: FileInfo.clean((body["message"] as? String) ?? "", limit: 300),
                           saved: saved.map { (segments: $0.0, doneMs: $0.1) }, isPartial: (body["partial"] as? Bool) == true)
        case "error":
            return .error(FileInfo.clean((body["message"] as? String) ?? "", limit: 300))
        default:
            return nil
        }
    }
}

/// Voľby z okna „Prepísať reč na text“.
struct TranscribeOptions {
    var model: String
    var language = "auto"
    var translate = false
    var formats = ["txt"]
    var resume = false
    /// Súbory, ktoré majú rozpracovaný prepis (pokračuje sa len v nich).
    var resumable: Set<String> = []

    /// Požiadavka `start` pre jadro.
    func request(path: String) -> [String: Any] {
        ["cmd": "start", "path": path, "model": model, "language": language, "translate": translate, "formats": formats,
         "resume": resume && resumable.contains(path), "state_dir": Transcribe.stateBase]
    }

    /// Požiadavka `saved` / `partial` pre jadro (rovnaké voľby ako pri spustení).
    func request(_ cmd: String, path: String, tag: Int = 0) -> [String: Any] {
        ["cmd": cmd, "path": path, "model": model, "language": language, "translate": translate, "formats": formats,
         "state_dir": Transcribe.stateBase, "tag": tag]
    }
}

/// Spojenie s jadrom prepisu: jeden podproces `rscc transcribe-serve`; udalosti prichádzajú na hlavnom vlákne.
final class TranscribeConnection {
    private let client: CastClient
    var onEvent: ((TranscribeEvent) -> Void)?
    var onExit: (() -> Void)?
    private(set) var launched = false

    /// Len pre --transcribe-selftest: iný príkaz namiesto `rscc transcribe-serve`.
    static var testCommand: (executable: String, arguments: [String])?

    init?(arguments: [String]? = nil, executable: String? = nil) {
        if let test = Self.testCommand {
            client = CastClient(executable: test.executable, arguments: test.arguments)
        } else if let executable, let arguments {
            client = CastClient(executable: executable, arguments: arguments)
        } else if let command = CastClient.engineCommand() {
            client = CastClient(executable: command.python, arguments: [command.script, "transcribe-serve"])
        } else {
            return nil
        }
        client.extraEnvironment = ["RSYNCCOMMANDER_LANG": Lang.current]   // texty jadra (chyby) v jazyku appky
        client.onRaw = { [weak self] name, body in
            if let event = TranscribeEvent.from(name, body) { self?.onEvent?(event) }
        }
        client.onExit = { [weak self] in self?.onExit?() }
    }

    func launch() throws {
        try client.launch()
        launched = true
    }

    func send(_ request: [String: Any]) { client.send(request) }
    /// Zastaví bežiaci prepis (jadro zabije whisper-cli a nechá uložené segmenty).
    func cancel() { client.send(["cmd": "stop"]) }
    func close() { client.stop() }
    /// Pri ukončení appky: SIGTERM; jadro zabije whisper-cli, uloží stav a zmaže dočasné súbory (najviac `wait` sekúnd, potom SIGKILL).
    func killNow(wait: TimeInterval = 8) { client.killNow(wait: wait) }
    var isRunning: Bool { client.isRunning }
}

/// Stav jedného prepisu pre okno a Prenosy (len hlavné vlákno).
final class TranscribeSession {
    enum State { case waiting, running, finished, stopped, failed }

    let path: String
    var options: TranscribeOptions
    var segments: [(start: Int, end: Int, text: String)] = []
    var percent: Int?
    var doneMs = 0
    var durationMs: Int?
    var state: State = .waiting
    var message = ""
    var outputs: [String] = []
    /// Súbory, ktoré naposledy vznikli (hotový prepis alebo „Uložiť doterajší prepis…“): okno ich ukazuje ako „Uložené: …“.
    var savedFiles: [String] = []
    var task: ShredTask?
    /// Zmena segmentov alebo stavu: okno sa prekreslí.
    var onChange: (() -> Void)?
    /// Okno sa vytvorí pri prvom zobrazení (TranscribeUI).
    var window: AnyObject?
    /// Aspoň jeden segment je uložený: dá sa pokračovať a uložiť doterajší prepis.
    var hasSaved = false

    init(path: String, options: TranscribeOptions) {
        self.path = path
        self.options = options
    }

    func addSegment(index: Int, start: Int, end: Int, text: String) {
        if index < segments.count { segments[index] = (start, end, text) } else { segments.append((start, end, text)) }
    }

    /// Celý doterajší text, jeden segment na riadok (to, čo sa kopíruje).
    var text: String { segments.map(\.text).joined(separator: "\n") + (segments.isEmpty ? "" : "\n") }
    var isRunning: Bool { state == .waiting || state == .running }
}

/// Spoločná fronta prepisov (súbory sa prepisujú po jednom, aby jeden model nebežal viackrát naraz).
final class TranscribeController {
    static let shared = TranscribeController()

    private struct Pending {
        let session: TranscribeSession
        let batch: Batch
        let done: ([String]) -> Void
    }
    private final class Batch { var failed = false }
    private var queue: [Pending] = []
    private var current: (pending: Pending, connection: TranscribeConnection)?
    /// Okno stavu sa ukáže pri prvom súbore dávky (ostatné z riadka v Prenosoch).
    var showWindow: ((TranscribeSession) -> Void)?

    /// Zaradí súbory do Prenosov (jeden riadok na súbor). `done` dostane cesty vzniknutých súborov (hlavné vlákno).
    @discardableResult
    func enqueue(paths: [String], options: TranscribeOptions, done: @escaping ([String]) -> Void) -> [TranscribeSession] {
        let batch = Batch()
        var sessions: [TranscribeSession] = []
        for path in paths {
            var own = options
            own.resume = options.resume && options.resumable.contains(path)
            let session = TranscribeSession(path: path, options: own)
            let task = ShredTask(title: L("Prepisujem: „\((path as NSString).lastPathComponent)“"), total: 100)
            task.isMedia = true
            task.isQuick = true
            task.paths = [(path as NSString).deletingLastPathComponent]
            task.note = L("Čaká na rad…")
            session.task = task
            let pending = Pending(session: session, batch: batch, done: done)
            task.onCancel = { [weak self] in DispatchQueue.main.async { self?.cancel(pending) } }
            task.extraAction = (L("Zobraziť prepis"), { [weak self] in self?.showWindow?(session) })
            task.extraWhileActive = true
            queue.append(pending)
            sessions.append(session)
            ShredTasks.add(task)
        }
        if let first = sessions.first { showWindow?(first) }
        startNext()
        return sessions
    }

    /// „Pokračovať“ v zastavenom prepise: nový beh nadviaže na uložené segmenty.
    func resume(_ session: TranscribeSession, done: @escaping ([String]) -> Void) {
        guard !session.isRunning else { return }
        var options = session.options
        options.resume = true
        options.resumable = [session.path]
        enqueue(paths: [session.path], options: options, done: done)
    }

    func stop(_ session: TranscribeSession) {
        guard let task = session.task, task.isActive else { return }
        task.cancel()
    }

    private func cancel(_ pending: Pending) {
        let session = pending.session
        if let index = queue.firstIndex(where: { $0.session === session }) {
            queue.remove(at: index)
            session.state = .stopped
            session.message = L("Zrušené – nedokončený súbor sa zmazal")
            session.task?.state = .cancelled
            session.onChange?()
            if let task = session.task { NotificationCenter.default.post(name: ShredTasks.changed, object: task) }
        } else if let current, current.pending.session === session {
            session.task?.note = L("Ruším…")
            current.connection.cancel()
            session.onChange?()
            if let task = session.task { NotificationCenter.default.post(name: ShredTasks.changed, object: task) }
        }
    }

    private func startNext() {
        guard current == nil, !queue.isEmpty else { return }
        let pending = queue.removeFirst()
        let session = pending.session
        guard let task = session.task else { return startNext() }
        if pending.batch.failed {
            task.resultText = L("Preskočené: predchádzajúci prepis zlyhal.")
            task.state = .cancelled
            session.state = .stopped
            session.message = task.resultText ?? ""
            session.onChange?()
            NotificationCenter.default.post(name: ShredTasks.changed, object: task)
            return startNext()
        }
        guard let connection = TranscribeConnection() else {
            return fail(pending, message: TerminalCommand.script == nil ? L("Chýba súčasť aplikácie (rscc.py).")
                        : L("Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova."))
        }
        current = (pending, connection)
        task.note = L("Pripravujem…")
        session.state = .running
        var finished = false
        connection.onEvent = { [weak self] event in
            guard let self, !finished else { return }
            // Udalosti iných súborov sa ignorujú; `error` bez cesty patrí tejto úlohe.
            switch event {
            case .segment(let p, _, _, _, _), .progress(let p, _, _, _), .finished(let p, _), .failed(let p, _, _, _, _), .partial(let p, _, _):
                guard URL(fileURLWithPath: p).standardizedFileURL.path == URL(fileURLWithPath: session.path).standardizedFileURL.path else { return }
            default: break
            }
            switch event {
            case .segment(_, let index, let start, let end, let text):
                session.addSegment(index: index, start: start, end: end, text: text)
                session.hasSaved = true
                session.onChange?()
            case .progress(_, let percent, let doneMs, let durationMs):
                guard task.isActive else { return }
                session.percent = percent
                session.doneMs = doneMs
                session.durationMs = durationMs
                task.done = Int64(percent ?? 0)
                if !task.isCancelled { task.note = Transcribe.progressNote(percent: percent, doneMs: doneMs, last: session.segments.last?.text ?? "") }
                session.onChange?()
                NotificationCenter.default.post(name: ShredTasks.changed, object: task)
            case .finished(_, let outputs):
                finished = true
                task.done = 100
                task.resultText = L("Prepísané: \(outputs.map { ($0 as NSString).lastPathComponent }.joined(separator: ", "))")
                task.state = .succeeded
                session.state = .finished
                session.outputs = outputs
                session.savedFiles = outputs
                session.message = task.resultText ?? ""
                session.onChange?()
                self.complete(connection, pending, outputs: outputs)
            case .failed(_, let cancelled, let message, let saved, _):
                finished = true
                session.hasSaved = saved != nil
                if cancelled || task.isCancelled {
                    let text = saved.map { L("Zastavené – prepis sa uložil (\($0.segments) segmentov). Môžete v ňom pokračovať.") } ?? L("Zrušené – nedokončený súbor sa zmazal")
                    task.resultText = text
                    task.state = .cancelled
                    session.state = .stopped
                    session.message = text
                    session.onChange?()
                    self.complete(connection, pending, outputs: [])
                } else {
                    let savedText = saved.map { L("Rozpracovaný prepis sa uložil (\($0.segments) segmentov).") } ?? ""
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
            guard let self, !finished, self.current?.pending.session === session else { return }
            finished = true
            if task.isCancelled {
                task.state = .cancelled
                session.state = .stopped
                session.onChange?()
                self.complete(connection, pending, outputs: [])
            } else {
                self.fail(pending, message: L("Jadro prepisu skončilo bez výsledku."), connection: connection)
            }
        }
        do { try connection.launch() } catch {
            current = nil
            return fail(pending, message: L("Jadro prepisu sa nepodarilo spustiť: ") + error.localizedDescription)
        }
        connection.send(session.options.request(path: session.path))
        if task.isCancelled { connection.cancel() }
    }

    private func complete(_ connection: TranscribeConnection, _ pending: Pending, outputs: [String]) {
        connection.onEvent = nil
        connection.onExit = nil
        connection.close()
        current = nil
        if let task = pending.session.task { NotificationCenter.default.post(name: ShredTasks.changed, object: task) }
        if !outputs.isEmpty { pending.done(outputs) }
        startNext()
    }

    private func fail(_ pending: Pending, message: String, connection: TranscribeConnection? = nil) {
        let session = pending.session
        session.task?.state = .failed(message)
        session.task?.errors = [message]
        session.state = .failed
        session.message = message
        session.onChange?()
        pending.batch.failed = true
        connection?.onEvent = nil
        connection?.onExit = nil
        connection?.close()
        current = nil
        if let task = session.task { NotificationCenter.default.post(name: ShredTasks.changed, object: task) }
        // Jedno hlásenie na dávku: ďalšie súbory sa preskočia (zlyhali by rovnako).
        let alert = NSAlert()
        alert.messageText = L("Prepísať reč na text")
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.alertStyle = .warning
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.async { _ = alert.runKeyed() }
        startNext()
    }

    /// Z uloženého stavu vznikne „meno (čiastočný).txt“ (a srt/vtt podľa volieb) vedľa originálu; stav ostáva, takže „Pokračovať“
    /// ďalej funguje. `done` dostane vzniknuté súbory (hlavné vlákno).
    func savePartial(path: String, options: TranscribeOptions, done: @escaping ([String]) -> Void) {
        func report(_ text: String, warning: Bool) {
            let alert = NSAlert()
            alert.messageText = L("Prepísať reč na text")
            alert.informativeText = text
            alert.alertStyle = warning ? .warning : .informational
            alert.addButton(withTitle: "OK")
            NSApp.activate(ignoringOtherApps: true)
            DispatchQueue.main.async { _ = alert.runKeyed() }
        }
        guard let connection = TranscribeConnection() else { return report(L("Jadro prepisu sa nepodarilo spustiť: "), warning: true) }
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
            case .partial(_, let outputs, _):
                end()
                report(L("Uložený doterajší prepis:") + "\n" + outputs.map { ($0 as NSString).lastPathComponent }.joined(separator: "\n"), warning: false)
                done(outputs)
            case .failed(_, _, let message, _, true), .error(let message):
                end()
                report(message, warning: true)
            default: break
            }
        }
        connection.onExit = { if !finished { end(); report(L("Jadro prepisu skončilo bez výsledku."), warning: true) } }
        do { try connection.launch() } catch { return report(L("Jadro prepisu sa nepodarilo spustiť: ") + error.localizedDescription, warning: true) }
        connection.send(options.request("partial", path: path))
    }

    /// Pri ukončení appky: jadro dostane SIGTERM a niekoľko sekúnd na zabitie whisper-cli, uloženie stavu a zmazanie dočasných súborov.
    func shutdownForQuit() {
        current?.connection.killNow()
    }
}
#endif
