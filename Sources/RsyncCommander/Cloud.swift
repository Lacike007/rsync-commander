// Len macOS: tento súbor potrebuje AppKit (klient podprocesu je v CastClient.swift).
#if canImport(AppKit)
import AppKit

/// Cloudové úložisko cez rclone: jadro je to isté ako `rscc cloud` a okno Linux/Windows (linux/rsc_cloud.py), appka ho spúšťa
/// cez `rscc cloud-serve` (JSON riadky na stdin a stdout, ako preklad cez `rscc translate-serve`). rclone appka neinštaluje ani
/// nepribaľuje. Tajomstvá (kľúče, heslá) idú len raz v požiadavke `add` a nikdy sa nezapisujú do protokolov, riadkov Prenosov
/// ani hlásení. Tento súbor: overenie a čistenie udalostí, spojenie s jadrom, fronta prenosu a príkazy (výpis, nový priečinok…).

// MARK: - Udalosti z jadra

struct CloudRemote: Equatable {
    var name: String
    var type: String
    var service: String?
}

struct CloudService: Equatable {
    var id: String
    var label: String
    var kind: String          // "keys" | "oauth" | "login"
    var experimental: Bool
}

struct CloudStatus: Equatable {
    var found = false
    var path: String?
    var version: String?
    var tooOld = false
    var minimum = "1.65"
    var untrusted = false
    var message = ""
    var remotes: [CloudRemote] = []
    var services: [CloudService] = []
    /// Pomocník (Python, rscc.py) sa nedal spustiť – to nie je „rclone chýba“.
    var engineProblem: String?

    /// rclone je nájdený, dôveryhodný a dosť nový.
    var isReady: Bool { found && !tooOld && !untrusted && engineProblem == nil }
}

struct CloudEntry: Equatable {
    var name: String
    var isDir: Bool
    var size: Int64?
    var modified: Date?
}

struct CloudQuestion: Equatable {
    struct Option: Equatable { var value: String; var help: String }
    var qid: Int
    var name: String
    var text: String
    var type: String
    var defaultValue: String
    var exclusive: Bool
    var options: [Option]
    /// Heslo alebo kód: okno ho pýta v poli, ktoré skrýva znaky (a bez predvolenej hodnoty).
    var secret = false
}

struct CloudVerify: Equatable {
    var state: String         // verified | size_only | nothing | mismatch | error
    var detail: String
}

/// Udalosť z `rscc cloud-serve`; každé pole je overené podľa typu a rozsahu, texty vyčistené (názvy z cloudu sú nedôveryhodné).
enum CloudEvent: Equatable {
    case status(CloudStatus)
    case listing(id: Int, entries: [CloudEntry], skipped: Int, truncated: Bool)
    case done(id: Int, op: String)
    case about(id: Int, total: Int64?, used: Int64?, free: Int64?)
    case progress(id: Int, bytes: Int64, total: Int64, speed: Double, eta: Int?, current: String)
    case finished(id: Int, bytes: Int64, files: Int, verify: CloudVerify?)
    case failed(id: Int, cancelled: Bool, message: String)
    case authURL(id: Int, url: String, rcloneOpens: Bool)
    case question(id: Int, CloudQuestion)
    case error(String)
    /// Len v appke: jadro skončilo alebo sa odmlčalo (nepríde od jadra).
    case disconnected(String)

    private static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    private static func int(_ value: Any?, max limit: Double = 1e9) -> Int? {
        guard let d = number(value), d >= 0, d <= limit, d == d.rounded() else { return nil }
        return Int(d)
    }

    private static func bytes(_ value: Any?) -> Int64? {
        guard let d = number(value), d >= 0, d <= 1e16 else { return nil }
        return Int64(d)
    }

    private static func bool(_ value: Any?) -> Bool? {
        guard let n = value as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }

    /// Čas z rclone (2026-01-01T10:20:30.123456789Z alebo s posunom) – desatinná časť sa zahodí; nič nezmyselné → nil.
    static func parseTime(_ value: Any?) -> Date? {
        guard var text = value as? String, !text.isEmpty, text.count <= 40, !CloudAddress.hasControl(text) else { return nil }
        if let dot = text.firstIndex(of: ".") {
            var end = text.index(after: dot)
            while end < text.endIndex, text[end].isASCII, text[end].isNumber { end = text.index(after: end) }
            text.removeSubrange(dot..<end)
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        guard let date = formatter.date(from: text), date.timeIntervalSince1970 > -62_000_000_000, date.timeIntervalSince1970 < 253_000_000_000 else { return nil }
        return date
    }

    static func parseStatus(_ body: [String: Any]) -> CloudStatus {
        var s = CloudStatus()
        if let info = body["rclone"] as? [String: Any] {
            s.found = bool(info["found"]) == true
            if s.found, let path = info["path"] as? String, path.hasPrefix("/"), !CloudAddress.hasControl(path), path.count < 1024 { s.path = path }
            s.version = (info["version"] as? String).map { CloudAddress.display($0, limit: 20) }.flatMap { $0.isEmpty ? nil : $0 }
            s.tooOld = bool(info["too_old"]) == true
            s.untrusted = bool(info["untrusted"]) == true
            if let minimum = info["minimum"] as? String, minimum.range(of: #"^\d{1,3}(\.\d{1,3}){1,3}$"#, options: .regularExpression) != nil { s.minimum = minimum }
            s.message = CloudAddress.display((info["message"] as? String) ?? "", limit: 400)
        }
        for case let item as [String: Any] in ((body["remotes"] as? [Any]) ?? []).prefix(500) {
            guard let name = item["name"] as? String, CloudAddress.validName(name) else { continue }
            let type = CloudAddress.display((item["type"] as? String) ?? "", limit: 40)
            let service = (item["service"] as? String).flatMap { Cloud.knownServices.contains($0) ? $0 : nil }
            s.remotes.append(CloudRemote(name: name, type: type, service: service))
        }
        for case let item as [String: Any] in ((body["services"] as? [Any]) ?? []).prefix(20) {
            guard let id = item["id"] as? String, Cloud.knownServices.contains(id), let kind = item["kind"] as? String,
                  ["keys", "oauth", "login"].contains(kind) else { continue }
            s.services.append(CloudService(id: id, label: CloudAddress.display((item["label"] as? String) ?? id, limit: 60), kind: kind,
                                           experimental: bool(item["experimental"]) == true))
        }
        return s
    }

    static func from(_ name: String, _ body: [String: Any]) -> CloudEvent? {
        let id = int(body["id"], max: 2_147_483_647) ?? 0
        switch name {
        case "status":
            return .status(parseStatus(body))
        case "listing":
            var entries: [CloudEntry] = []
            let raw = (body["entries"] as? [Any]) ?? []
            var capped = raw.count > Cloud.displayLimit
            var bad = 0
            for case let item as [String: Any] in raw {
                guard let entryName = item["name"] as? String, !CloudAddress.badEntryName(entryName) else { bad += 1; continue }
                if entries.count >= Cloud.displayLimit { capped = true; break }
                let isDir = bool(item["dir"]) == true
                entries.append(CloudEntry(name: entryName, isDir: isDir, size: isDir ? nil : bytes(item["size"]), modified: parseTime(item["mtime"])))
            }
            return .listing(id: id, entries: entries, skipped: (int(body["skipped"]) ?? 0) + bad, truncated: capped || bool(body["truncated"]) == true)
        case "done":
            let op = (body["op"] as? String) ?? ""
            return .done(id: id, op: ["mkdir", "rename", "delete", "add", "remove"].contains(op) ? op : "")
        case "about":
            guard bool(body["supported"]) != false else { return .about(id: id, total: nil, used: nil, free: nil) }
            return .about(id: id, total: bytes(body["total"]), used: bytes(body["used"]), free: bytes(body["free"]))
        case "progress":
            let total = bytes(body["total"]) ?? 0
            let done = min(bytes(body["bytes"]) ?? 0, total > 0 ? total : Int64.max)
            let speed = number(body["speed"]).map { max(0, min($0, 1e13)) } ?? 0
            return .progress(id: id, bytes: done, total: total, speed: speed, eta: int(body["eta"], max: 1e8),
                             current: CloudAddress.display((body["current"] as? String) ?? "", limit: 120))
        case "finished":
            var verify: CloudVerify?
            if let v = body["verify"] as? [String: Any], let state = v["state"] as? String, ["verified", "size_only", "nothing", "mismatch", "error"].contains(state) {
                verify = CloudVerify(state: state, detail: CloudAddress.display((v["detail"] as? String) ?? "", limit: 300))
            }
            return .finished(id: id, bytes: bytes(body["bytes"]) ?? 0, files: int(body["files"]) ?? 0, verify: verify)
        case "failed":
            return .failed(id: id, cancelled: bool(body["cancelled"]) == true, message: CloudAddress.display((body["message"] as? String) ?? "", limit: 400))
        case "auth_url":
            guard let url = body["url"] as? String, Cloud.isLocalAuthURL(url) else { return nil }
            return .authURL(id: id, url: url, rcloneOpens: bool(body["rclone_opens"]) == true)
        case "question":
            guard let qid = int(body["qid"], max: 1e9) else { return nil }
            var options: [CloudQuestion.Option] = []
            for case let item as [String: Any] in ((body["options"] as? [Any]) ?? []).prefix(200) {
                // Hodnota sa vracia jadru doslovne, preto sa čistí len odmietnutím: s riadiacimi znakmi alebo príliš dlhá sa vynechá.
                guard let value = item["value"] as? String, value.count <= 300, !CloudAddress.hasControl(value) else { continue }
                options.append(.init(value: value, help: CloudAddress.display((item["help"] as? String) ?? "", limit: 160)))
            }
            let rawDefault = (body["default"] as? String) ?? ""
            return .question(id: id, CloudQuestion(
                qid: qid, name: CloudAddress.display((body["name"] as? String) ?? "", limit: 80),
                text: CloudAddress.display((body["text"] as? String) ?? "", limit: 600), type: CloudAddress.display((body["type"] as? String) ?? "", limit: 20),
                defaultValue: bool(body["secret"]) != true && rawDefault.count <= 300 && !CloudAddress.hasControl(rawDefault) ? rawDefault : "",
                exclusive: bool(body["exclusive"]) == true, options: options, secret: bool(body["secret"]) == true))
        case "error":
            return .error(CloudAddress.display((body["message"] as? String) ?? "", limit: 300))
        default:
            return nil
        }
    }
}

/// Pomocné funkcie a konštanty cloudu.
enum Cloud {
    /// Služby jadra (rsc_cloud.SERVICES); zhodu s Pythonom kontroluje --cloud-selftest.
    static let knownServices: [String] = ["s3", "onedrive", "dropbox", "drive", "protondrive"]
    static let s3Providers = ["AWS", "Ceph", "Cloudflare", "DigitalOcean", "Minio", "Wasabi", "Other"]
    /// Najviac toľko položiek jedného priečinka sa v paneli ukáže (zvyšok sa nezobrazí a povie sa to); väčší výpis by zamrazil okno.
    static let displayLimit = 30_000
    /// Len pre --cloud-selftest.
    nonisolated(unsafe) static var lastPrepareOnMainThread: Bool?
    /// Pevný odkaz na Google Cloud Console (len https).
    /// Stránky Google Cloud Console k štyrom krokom vlastného kľúča (pevné odkazy, len https).
    static let googleDriveDownload = "https://www.google.com/drive/download/"
    static let googleSteps = [
        "https://console.cloud.google.com/projectcreate",
        "https://console.cloud.google.com/apis/library/drive.googleapis.com",
        "https://console.cloud.google.com/auth/overview",
        "https://console.cloud.google.com/auth/clients/create",
    ]

    /// Odkaz na prihlásenie, ktorý sa smie otvoriť: len http(s)://127.0.0.1 alebo localhost s cestou /auth (rclone počúva lokálne).
    static func isLocalAuthURL(_ url: String) -> Bool {
        url.count <= 600 && !CloudAddress.hasControl(url)
            && url.range(of: #"^https?://(127\.0\.0\.1|localhost)(:\d{2,5})?/auth[^\s"']*$"#, options: .regularExpression) != nil
    }

    /// Len pre --cloud-selftest: iný súbor so zoznamom úložísk.
    nonisolated(unsafe) static var testStoragesFile: String?

    /// Posledný známy zoznam úložísk (meno a typ, žiadne tajomstvo), ktorý zapisuje jadro (rsc_cloud.STORAGES_CACHE) po každom výpise,
    /// pridaní a odstránení. Ponuka priečinkov ho číta hneď: bez rclone a bez Kľúčenky.
    static func cachedStorages() -> [(name: String, label: String)] {
        let path = testStoragesFile ?? FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Application Support/RsyncCommander/cloud/storages.json"
        guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: 1 << 16), let list = (try? JSONSerialization.jsonObject(with: data)) as? [Any] else { return [] }
        let services = ["s3": "S3", "onedrive": "OneDrive", "dropbox": "Dropbox", "drive": "Google Drive", "protondrive": "Proton Drive"]
        return list.prefix(200).compactMap { entry in
            guard let item = entry as? [String: Any], let name = item["name"] as? String, CloudAddress.validName(name), let type = item["type"] as? String, type.count <= 40 else { return nil }
            return (name, "\(name) (\(services[type] ?? CloudAddress.display(type, limit: 40)), rclone)")
        }
    }

    /// Len pre --cloud-selftest: iný príkaz namiesto `rscc cloud list`.
    nonisolated(unsafe) static var testRefreshCommand: (executable: String, arguments: [String])?
    nonisolated(unsafe) private static var storagesRefreshed = false

    /// Konfigurácia rclone appky existuje, ale zoznam úložísk chýba alebo je starší (úložiská nastavené staršou verziou).
    static func storagesOutdated(folder: String) -> Bool {
        func changed(_ name: String) -> Date? { (try? FileManager.default.attributesOfItem(atPath: folder + "/" + name))?[.modificationDate] as? Date }
        guard let config = changed("rclone.conf") else { return false }
        guard let list = changed("storages.json") else { return true }
        return list < config
    }

    /// Argumenty jadra: pravidlá, kedy sa zoznam smie obnoviť (len zašifrovaná konfigurácia), sú v ňom.
    static let refreshArguments = ["cloud", "refresh-storages"]

    /// Po štarte, na pozadí a raz za spustenie: `rscc cloud refresh-storages` doplní zoznam pre ponuku priečinkov. Bez konfigurácie sa nespustí
    /// nič (ani Kľúčenka); výstup aj chyby sa zahadzujú.
    @discardableResult
    static func refreshStoragesIfOutdated(folder: String = FileManager.default.homeDirectoryForCurrentUser.path + "/Library/Application Support/RsyncCommander/cloud",
                                          done: (() -> Void)? = nil) -> Bool {
        guard !storagesRefreshed, storagesOutdated(folder: folder) else { return false }
        var command = testRefreshCommand
        if command == nil, let engine = CastClient.engineCommand() { command = (engine.python, [engine.script] + refreshArguments) }
        guard let command else { return false }
        storagesRefreshed = true
        let process = Process()
        process.executableURL = URL(fileURLWithPath: command.executable)
        process.arguments = command.arguments
        var environment = ProcessInfo.processInfo.environment
        environment["RSCC_CLOUD_PASS"] = nil
        environment["RSYNCCOMMANDER_LANG"] = Lang.current
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { _ in done?() }
        guard (try? process.run()) != nil else { return false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { if process.isRunning { process.terminate() } }
        return true
    }

    /// Len pre --cloud-selftest.
    static func testResetRefresh() { storagesRefreshed = false }

    static func serviceTitle(_ id: String) -> String {
        switch id {
        case "s3": return L("S3 (Amazon, MinIO, Wasabi, Cloudflare R2…)")
        case "onedrive": return "OneDrive"
        case "dropbox": return "Dropbox"
        case "drive": return "Google Drive"
        case "protondrive": return L("Proton Drive (experimentálne)")
        default: return CloudAddress.display(id, limit: 40)
        }
    }

    /// Predvolený názov nového úložiska podľa služby („onedrive“, potom „onedrive-2“ …); rovnako ako suggest_name v jadre.
    static func suggestName(service: String, existing: [String]) -> String {
        let base = ["drive": "gdrive", "protondrive": "proton"][service] ?? (CloudAddress.validName(service) ? service : "cloud")
        let taken = Set(existing.map { $0.lowercased() })
        var candidate = base
        var number = 1
        while taken.contains(candidate.lowercased()) {
            number += 1
            candidate = "\(base)-\(number)"
        }
        return candidate
    }

    /// Dôvod, prečo sa názov nedá použiť (neplatný alebo obsadený – bez ohľadu na veľkosť písmen), alebo nil.
    static func nameProblem(_ name: String, existing: [String]) -> String? {
        guard CloudAddress.validName(name) else { return L("Názov úložiska smie mať len písmená, číslice, „_“ a „-“ (2 až 32 znakov).") }
        if existing.contains(where: { $0.lowercased() == name.lowercased() }) { return L("Úložisko „\(name)“ už existuje.") }
        return nil
    }

    /// Priami potomkovia procesu (pgrep -P); prázdne, keď sa nedá zistiť.
    static func children(of pid: Int32) -> [Int32] {
        guard pid > 0 else { return [] }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        task.arguments = ["-P", String(pid)]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).compactMap { Int32($0) }
    }

    /// Po zabití jadra zabije aj jeho rclone, ak ešte beží (a stále je to rclone: číslo procesu sa medzitým mohlo uvoľniť).
    static func killLeftovers(_ pids: [Int32]) {
        for pid in pids where kill(pid, 0) == 0 {
            let task = Process()
            task.executableURL = URL(fileURLWithPath: "/bin/ps")
            task.arguments = ["-p", String(pid), "-o", "comm="]
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = FileHandle.nullDevice
            guard (try? task.run()) != nil else { continue }
            let name = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            task.waitUntilExit()
            guard (name as NSString).lastPathComponent == "rclone" else { continue }
            kill(-pid, SIGKILL)
            kill(pid, SIGKILL)
        }
    }

    static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    /// Stavy overenia jednotlivých položiek na (stav, veta): verified | size_only | mismatch | error | none.
    static func verifySummary(_ states: [String]) -> (state: String, sentence: String) {
        if states.isEmpty { return ("none", "") }
        if states.contains("mismatch") { return ("mismatch", L("Po skopírovaní sa súbory nezhodujú s originálom (kontrolný súčet).")) }
        if states.contains("error") { return ("error", L("Skopírované, ale overenie sa nepodarilo.")) }
        let real = states.filter { $0 != "nothing" }   // prázdny priečinok nemá čo overovať
        if real.isEmpty { return ("none", "") }
        if real.allSatisfy({ $0 == "verified" }) { return ("verified", L("overené kontrolným súčtom")) }
        return ("size_only", L("overená len veľkosť – kontrolný súčet sa tu nedal spoľahlivo použiť"))
    }

    /// Poznámka pod panelom: koľko položiek sa nezobrazilo a či je výpis skrátený.
    static func listingNote(skipped: Int, truncated: Bool, shown: Int = 0) -> String {
        var note = skipped > 0 ? L("\(skipped) položiek s nevhodným názvom sa nezobrazilo") : ""
        if truncated {
            let text = shown >= displayLimit ? L("zobrazených prvých \(displayLimit)") : L("výpis je skrátený")
            note += (note.isEmpty ? "" : " · ") + text
        }
        return note
    }
}

// MARK: - Spojenie s jadrom

/// Jeden podproces `rscc cloud-serve`; udalosti prichádzajú na hlavnom vlákne.
final class CloudConnection {
    private let client: CastClient
    var onEvent: ((CloudEvent) -> Void)?
    var onExit: (() -> Void)?
    var onOverflow: (() -> Void)?
    private(set) var launched = false

    /// Len pre --cloud-selftest: iný príkaz namiesto `rscc cloud-serve` (falošné jadro alebo skutočné s dočasným priečinkom).
    static var testCommand: (executable: String, arguments: [String])?
    /// Len pre --cloud-selftest: premenné prostredia pre jadro (dočasný HOME, cesta k rclone, heslo ku konfigurácii namiesto Kľúčenky).
    /// Pri bežnom štarte appky ostáva prázdne; heslo ku konfigurácii sa v tom prípade berie z Kľúčenky na strane Pythonu a premenná
    /// RSCC_CLOUD_PASS sa z prostredia jadra vždy odstráni.
    static var testEnvironment: [String: String] = [:]

    init?(arguments: [String]? = nil, executable: String? = nil) {
        if let test = Self.testCommand {
            client = CastClient(executable: test.executable, arguments: test.arguments)
        } else if let executable, let arguments {
            client = CastClient(executable: executable, arguments: arguments)
        } else if let command = CastClient.engineCommand() {
            client = CastClient(executable: command.python, arguments: [command.script, "cloud-serve"])
        } else {
            return nil
        }
        client.extraEnvironment = ["RSYNCCOMMANDER_LANG": Lang.current].merging(Self.testEnvironment) { _, test in test }
        client.dropEnvironment = ["RSCC_CLOUD_PASS"]
        client.maxLine = 64 << 20   // výpis veľkého priečinka je jeden riadok
        // Veľký výpis (stovky tisíc položiek) sa overuje a čistí mimo hlavného vlákna: okno nezamrzne.
        client.prepare = { name, body in
            Cloud.lastPrepareOnMainThread = Thread.isMainThread   // len pre --cloud-selftest: príprava beží mimo hlavného vlákna
            return CloudEvent.from(name, body)
        }
        client.onPrepared = { [weak self] value in
            if let event = value as? CloudEvent { self?.onEvent?(event) }
        }
        client.onExit = { [weak self] in self?.onExit?() }
        client.onOverflow = { [weak self] in self?.onOverflow?() }
    }

    func launch() throws {
        try client.launch()
        launched = true
    }

    func send(_ request: [String: Any]) { client.send(request) }
    /// Slušný koniec: požiada jadro o koniec; ak do sekundy nevyšlo, zabije ho.
    func close() { client.stop() }
    /// Pri ukončení appky: SIGTERM, jadro zruší prácu a zastaví rclone (počká na neho), až potom SIGKILL.
    func killNow(wait: TimeInterval = 3) { client.killNow(wait: wait) }
    /// Priami potomkovia jadra (rclone beží v samostatnej relácii, takže skupina jadra ho nezahŕňa).
    func childProcessIDs() -> [Int32] { Cloud.children(of: client.processID) }
    var isRunning: Bool { client.isRunning }
    var processID: Int32 { client.processID }
}

/// Zrušiteľná požiadavka (výpis panela): `cancel()` pošle jadru `stop` a výsledok, ktorý už príde, sa zahodí.
final class CloudRequest {
    let id: Int
    fileprivate(set) var cancelled = false
    private weak var controller: CloudController?
    fileprivate init(id: Int, controller: CloudController) { self.id = id; self.controller = controller }

    func cancel() {
        guard !cancelled else { return }
        cancelled = true
        controller?.stop(id: id)
    }
}

/// Výsledok kopírovania pre okno.
struct CloudTransferOutcome {
    var ok: Bool
    var cancelled: Bool
    var text: String
    var verify: String
}

// MARK: - Riadenie

/// Spoločné spojenie s jadrom (jedno, spúšťa sa pri prvom použití), stav rclone a fronta prenosu (jeden naraz).
final class CloudController {
    static let shared = CloudController()
    static let statusChanged = Notification.Name("CloudStatusChanged")

    private static let ttl: TimeInterval = 30
    private var connection: CloudConnection?
    private var handlers: [Int: (CloudEvent) -> Void] = [:]
    private var listingIDs: Set<Int> = []
    private var nextID = 1
    private var cache: (time: Date, status: CloudStatus)?
    private var refreshing = false
    private var refreshGeneration = 0
    private var statusWaiters: [(CloudStatus) -> Void] = []
    private(set) var transfer: TransferRun?

    /// Dá sa pre tento test poslať do podprocesu? (len --cloud-selftest)
    var isConnected: Bool { connection?.isRunning == true }
    var connectionProcessID: Int32 { connection?.processID ?? 0 }

    // MARK: Spojenie

    private func engineProblemText() -> String {
        TerminalCommand.script == nil ? L("Chýba súčasť aplikácie (rscc.py).")
            : L("Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova.")
    }

    /// Spojenie s jadrom; pri prvom použití ho spustí. nil + text chyby, keď sa nedá.
    private func ensureConnection() -> (CloudConnection?, String) {
        if let connection, connection.isRunning { return (connection, "") }
        guard let fresh = CloudConnection() else { return (nil, engineProblemText()) }
        fresh.onEvent = { [weak self, weak fresh] event in
            guard let self, let fresh, self.connection === fresh else { return }
            self.dispatch(event)
        }
        fresh.onExit = { [weak self, weak fresh] in
            guard let self, let fresh, self.connection === fresh else { return }
            self.connectionLost(L("Jadro cloudu skončilo bez odpovede."))
        }
        fresh.onOverflow = { [weak self, weak fresh] in
            guard let self, let fresh, self.connection === fresh else { return }
            // Zahodený riadok je takmer vždy veľký výpis: čakajúce výpisy zlyhajú, prenosy bežia ďalej.
            for id in self.listingIDs { self.finish(id, .failed(id: id, cancelled: false, message: L("Výpis cloudu je príliš veľký.")), keepAlive: false) }
        }
        do { try fresh.launch() } catch {
            return (nil, L("Jadro cloudu sa nepodarilo spustiť: ") + error.localizedDescription)
        }
        connection = fresh
        return (fresh, "")
    }

    private func connectionLost(_ message: String) {
        let lost = handlers
        handlers = [:]
        listingIDs = []
        connection?.onEvent = nil
        connection?.onExit = nil
        connection = nil
        for (_, handler) in lost { handler(.disconnected(message)) }
    }

    private func dispatch(_ event: CloudEvent) {
        switch event {
        case .listing(let id, _, _, _), .done(let id, _), .about(let id, _, _, _), .finished(let id, _, _, _), .failed(let id, _, _):
            finish(id, event, keepAlive: false)
        case .progress(let id, _, _, _, _, _), .authURL(let id, _, _), .question(let id, _):
            handlers[id]?(event)
        case .status:
            handlers[0]?(event)
        case .error(let message):
            // Chyba bez čísla požiadavky: dostane ju stavová požiadavka, ak čaká, inak sa zahodí (nepatrí žiadnemu riadku).
            handlers[0]?(.error(message))
        case .disconnected:
            break
        }
    }

    private func finish(_ id: Int, _ event: CloudEvent, keepAlive: Bool) {
        let handler = handlers[id]
        if !keepAlive { handlers[id] = nil; listingIDs.remove(id) }
        handler?(event)
    }

    /// Pošle požiadavku; `handler` dostane udalosti s týmto číslom na hlavnom vlákne (po `done`/`failed`/… sa odpojí). nil = jadro sa nedá spustiť.
    @discardableResult
    func request(_ body: [String: Any], isListing: Bool = false, handler: @escaping (CloudEvent) -> Void) -> CloudRequest {
        let (connection, problem) = ensureConnection()
        let id = nextID
        nextID = nextID >= 2_000_000_000 ? 1 : nextID + 1
        let request = CloudRequest(id: id, controller: self)
        guard let connection else {
            DispatchQueue.main.async { handler(.failed(id: id, cancelled: false, message: problem)) }
            return request
        }
        handlers[id] = { event in
            // Po zrušení sa zahodí všetko okrem konca požiadavky (ten zruší aj čakajúcu prácu v okne). Koniec je aj „hotovo“:
            // zrušenie tesne po `finished` by inak zahodilo poslednú udalosť a prenos by ostal visieť na „Ruším…“.
            if request.cancelled {
                switch event {
                case .failed, .disconnected, .finished, .done: break
                default: return
                }
            }
            handler(event)
        }
        if isListing { listingIDs.insert(id) }
        var full = body
        full["id"] = id
        connection.send(full)
        return request
    }

    fileprivate func stop(id: Int) {
        connection?.send(["cmd": "stop", "id": id])
    }

    // MARK: Stav rclone

    /// Posledný známy stav (aj starý) bez čakania; ak je starý alebo chýba, na pozadí sa obnoví.
    func statusPeek() -> CloudStatus? {
        if cache == nil || Date().timeIntervalSince(cache!.time) >= Self.ttl { refresh(force: false) { _ in } }
        return cache?.status
    }

    var isChecking: Bool { cache == nil || refreshing }

    func refresh(force: Bool, done: @escaping (CloudStatus) -> Void) {
        if !force, let cache, Date().timeIntervalSince(cache.time) < Self.ttl {
            done(cache.status)
            return
        }
        statusWaiters.append(done)
        guard !refreshing else { return }
        refreshing = true
        refreshGeneration += 1
        let generation = refreshGeneration
        func finish(_ status: CloudStatus) {
            guard refreshing else { return }
            refreshing = false
            cache = (Date(), status)
            let list = statusWaiters
            statusWaiters = []
            list.forEach { $0(status) }
            NotificationCenter.default.post(name: Self.statusChanged, object: nil)
        }
        func failure(_ text: String) -> CloudStatus {
            var s = CloudStatus()
            s.message = text
            s.engineProblem = text
            return s
        }
        let (connection, problem) = ensureConnection()
        guard connection != nil else { return finish(failure(problem)) }
        // Stavová požiadavka nemá číslo (jadro vráti `status` bez `id`): čaká sa na číslo 0, naraz jedna.
        handlers[0] = { [weak self] event in
            switch event {
            case .status(let status):
                self?.handlers[0] = nil
                finish(status)
            case .disconnected(let message):
                finish(failure(message))
            case .error(let message):
                self?.handlers[0] = nil
                finish(failure(message))
            default: break
            }
        }
        self.connection?.send(["cmd": "status"])
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            // Časovač patrí k TOMUTO obnoveniu: starý časovač už skončeného obnovenia nesmie predčasne ukončiť nasledujúce.
            guard let self, self.refreshing, self.refreshGeneration == generation else { return }
            self.handlers[0] = nil
            finish(failure(L("Jadro cloudu neodpovedalo včas.")))
        }
    }

    // MARK: Príkazy

    /// Výpis priečinka `cloud://MENO/cesta`; `completion` príde na hlavnom vlákne, ak výpis nebol zrušený.
    func list(address: String, completion: @escaping (Result<(entries: [CloudEntry], skipped: Int, truncated: Bool), CloudFailure>) -> Void) -> CloudRequest {
        guard let (name, path) = CloudAddress.parse(address) else {
            let request = CloudRequest(id: 0, controller: self)
            DispatchQueue.main.async { completion(.failure(CloudFailure(message: L("Neplatná cesta v cloude."), cancelled: false))) }
            return request
        }
        return request(["cmd": "ls", "remote": name, "path": path], isListing: true) { event in
            switch event {
            case .listing(_, let entries, let skipped, let truncated): completion(.success((entries, skipped, truncated)))
            case .failed(_, let cancelled, let message): completion(.failure(CloudFailure(message: message, cancelled: cancelled)))
            case .disconnected(let message): completion(.failure(CloudFailure(message: message, cancelled: false)))
            default: break
            }
        }
    }

    /// Voľné miesto úložiska (nie každá služba ho hlási): `nil` = neznáme.
    func freeSpace(remote: String, completion: @escaping (Int64?) -> Void) -> CloudRequest {
        request(["cmd": "about", "remote": remote]) { event in
            switch event {
            case .about(_, _, _, let free): completion(free)
            case .failed, .disconnected: completion(nil)
            default: break
            }
        }
    }

    /// Jednoduchá operácia (mkdir, rename, delete, remove): `completion(nil)` = hotovo, inak text chyby.
    @discardableResult
    func perform(_ body: [String: Any], completion: @escaping (String?) -> Void) -> CloudRequest {
        request(body) { event in
            switch event {
            case .done: completion(nil)
            case .failed(_, _, let message): completion(message.isEmpty ? "?" : message)
            case .disconnected(let message): completion(message)
            default: break
            }
        }
    }

    /// Ktoré z položiek už v cieli existujú (podľa mena): pri „up“ sa pozrie do priečinka v cloude, pri „down“ do miestneho priečinka.
    func existingTargets(direction: String, items: [String], remote: String, destination: String, completion: @escaping (Result<[String], CloudFailure>) -> Void) {
        func leaf(_ item: String) -> String {
            direction == "up" ? (item as NSString).lastPathComponent : CloudAddress.leaf(item)
        }
        if direction == "down" {
            let found = items.map(leaf).filter { !$0.isEmpty && (try? FileManager.default.attributesOfItem(atPath: (destination as NSString).appendingPathComponent($0))) != nil }
            DispatchQueue.main.async { completion(.success(found)) }
            return
        }
        guard let (name, path) = CloudAddress.parse(destination) else {
            DispatchQueue.main.async { completion(.failure(CloudFailure(message: L("Neplatná cesta v cloude."), cancelled: false))) }
            return
        }
        request(["cmd": "ls", "remote": name, "path": path], isListing: true) { event in
            switch event {
            case .listing(_, let entries, _, _):
                let names = Set(entries.map(\.name))
                completion(.success(items.map(leaf).filter { names.contains($0) }))
            case .failed(_, _, let message):
                // Cieľový priečinok ešte nemusí existovať (rclone ho vytvorí): prázdny výpis nie je chyba, ostatné áno.
                completion(.failure(CloudFailure(message: message, cancelled: false)))
            case .disconnected(let message): completion(.failure(CloudFailure(message: message, cancelled: false)))
            default: break
            }
        }
    }

    // MARK: Pridanie úložiska

    /// Prihlásenie a založenie úložiska; tajomstvá idú len v tele požiadavky. `onEvent` dostane auth_url a otázky.
    final class AddSession {
        fileprivate var request: CloudRequest?
        fileprivate weak var controller: CloudController?
        var id: Int { request?.id ?? 0 }
        func answer(qid: Int, value: String) {
            controller?.connection?.send(["cmd": "answer", "id": id, "qid": qid, "value": value])
        }
        func stop() { request?.cancel() }
        /// Tvrdé zrušenie len tohto pridávania: jadro zabije rclone tejto úlohy (ostatné úlohy a prenos bežia ďalej).
        func hardStop() { controller?.connection?.send(["cmd": "stop", "id": id, "hard": true]) }
    }

    /// Ako dlho sa čaká na odpoveď jadra na stavovú otázku, kým sa pokladá za nereagujúce (var len pre --cloud-selftest).
    static var helperAnswerWait: TimeInterval = 10

    /// Okno Pridať sa po „Zastaviť“ nedočkalo odpovede: pridávanie sa zruší natvrdo (zabije sa len jeho rclone) a okno sa zavrie.
    /// Jadro sa reštartuje len vtedy, keď samo prestalo odpovedať (na stavovú otázku neprišla odpoveď včas) A nebeží prenos
    /// (reštart by ho zabil); inak sa nechá žiť a zrušená úloha sa upratá sama.
    func abandonAdd(_ session: AddSession, done: ((_ restarted: Bool) -> Void)? = nil) {
        session.hardStop()
        guard connection != nil else { done?(false); return }
        var settled = false
        func settle(responsive: Bool) {
            guard !settled else { return }
            settled = true
            if !responsive && !self.hasTransfer {
                self.restartHelper()
                done?(true)
            } else {
                done?(false)
            }
        }
        refresh(force: true) { _ in settle(responsive: true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.helperAnswerWait) { settle(responsive: false) }
    }

    func add(_ body: [String: Any], onAuthURL: @escaping (String, Bool) -> Void, onQuestion: @escaping (CloudQuestion) -> Void,
             completion: @escaping (_ error: String?, _ cancelled: Bool) -> Void) -> AddSession {
        let session = AddSession()
        session.controller = self
        var full = body
        full["cmd"] = "add"
        var closed = false
        session.request = request(full) { event in
            guard !closed else { return }
            switch event {
            case .authURL(_, let url, let opens): onAuthURL(url, opens)
            case .question(_, let question): onQuestion(question)
            case .done:
                closed = true
                completion(nil, false)
            case .failed(_, let cancelled, let message):
                closed = true
                completion(cancelled ? nil : (message.isEmpty ? "?" : message), cancelled)
            case .disconnected(let message):
                closed = true
                completion(message, false)
            default: break
            }
        }
        cache = nil   // zoznam úložísk sa po zmene načíta znova
        return session
    }

    // MARK: Prenos

    /// Beží alebo čaká prenos do cloudu alebo z cloudu (jeden naraz).
    var hasTransfer: Bool { transfer?.task.isActive == true }

    /// Pri ukončení appky: jadro dostane SIGTERM a čas na zastavenie rclone (žiadny osirelý rclone).
    static var quitWait: TimeInterval = 3   // (var len pre --cloud-selftest)

    func shutdownForQuit() {
        guard let connection else { return }
        let children = connection.childProcessIDs()   // rclone pod jadrom: pred SIGTERM, kým jadro ešte žije
        connection.killNow(wait: Self.quitWait)        // hlavné vlákno nečaká dlhšie (jadro by čakalo na rclone až 14 s)
        Cloud.killLeftovers(children)
    }

    /// Jadro sa nedá donútiť k odpovedi (napr. visí rclone): zabije sa a ďalšia požiadavka spustí nové. Čakajúce požiadavky
    /// dostanú `disconnected`.
    func restartHelper() {
        let old = connection
        let children = old?.childProcessIDs() ?? []
        connectionLost(L("Jadro cloudu bolo zastavené."))
        old?.killNow(wait: 1.5)
        Cloud.killLeftovers(children)
    }

    final class TransferRun {
        let direction: String
        let items: [String]
        let remote: String
        let destination: String
        let overwrite: Bool
        let task: ShredTask
        let done: (CloudTransferOutcome) -> Void
        var index = 0
        var copied = 0
        var failures: [String] = []
        var states: [String] = []
        var movedBytes: Int64 = 0
        var cancelled = false
        var current: CloudRequest?
        init(direction: String, items: [String], remote: String, destination: String, overwrite: Bool, task: ShredTask, done: @escaping (CloudTransferOutcome) -> Void) {
            self.direction = direction; self.items = items; self.remote = remote; self.destination = destination
            self.overwrite = overwrite; self.task = task; self.done = done
        }
    }

    /// Zaradí kopírovanie do Prenosov (jeden riadok). `items`: pri „up“ miestne cesty, pri „down“ adresy cloud://…;
    /// `destination`: pri „up“ adresa priečinka v cloude, pri „down“ miestny priečinok. nil = prenos už beží.
    @discardableResult
    func startTransfer(direction: String, items: [String], destination: String, overwrite: Bool, done: @escaping (CloudTransferOutcome) -> Void) -> ShredTask? {
        guard !hasTransfer, !items.isEmpty, direction == "up" || direction == "down" else { return nil }
        let remote: String
        let target: String      // up: cesta v úložisku; down: miestny priečinok
        let localFolder: String
        if direction == "up" {
            guard let (name, path) = CloudAddress.parse(destination) else { return nil }
            remote = name; target = path
            localFolder = (items[0] as NSString).deletingLastPathComponent
        } else {
            guard let first = items.first, let (name, _) = CloudAddress.parse(first) else { return nil }
            remote = name; target = destination; localFolder = destination
        }
        func leaf(_ item: String) -> String { direction == "up" ? (item as NSString).lastPathComponent : CloudAddress.leaf(item) }
        let shown = items.prefix(3).map { CloudAddress.display(leaf($0), limit: 40) }.joined(separator: ", ") + (items.count > 3 ? "…" : "")
        let shownDestination = CloudAddress.display(destination, limit: 70)
        let task = ShredTask(title: L("Kopírovať: \(shown) → \(shownDestination)"), total: 100)
        task.isMedia = true
        task.isQuick = true
        task.isCloud = true
        task.paths = [localFolder]
        task.note = L("Čaká na rad…")
        let run = TransferRun(direction: direction, items: items, remote: remote, destination: target, overwrite: overwrite, task: task, done: done)
        task.onCancel = { [weak self, weak run] in
            DispatchQueue.main.async {
                guard let self, let run, self.transfer === run else { return }
                run.cancelled = true
                run.current?.cancel()
                run.task.note = L("Ruším…")
                NotificationCenter.default.post(name: ShredTasks.changed, object: run.task)
            }
        }
        transfer = run
        ShredTasks.add(task)
        next(run)
        return task
    }

    private func leafName(_ run: TransferRun, _ item: String) -> String {
        run.direction == "up" ? (item as NSString).lastPathComponent : CloudAddress.leaf(item)
    }

    private func next(_ run: TransferRun) {
        guard transfer === run else { return }
        if run.cancelled || run.index >= run.items.count { return conclude(run) }
        let item = run.items[run.index]
        let index = run.index
        let total = run.items.count
        let shown = CloudAddress.display(leafName(run, item), limit: 60)
        let verb = run.direction == "up" ? L("Nahrávam") : L("Sťahujem")
        run.task.done = Int64(index * 100 / total)
        run.task.note = "\(verb): \(shown)"
        NotificationCenter.default.post(name: ShredTasks.changed, object: run.task)
        var body: [String: Any] = ["cmd": "copy", "direction": run.direction, "remote": run.remote, "overwrite": run.overwrite, "verify": true]
        if run.direction == "up" {
            body["local"] = item
            body["path"] = run.destination
        } else {
            guard let (_, path) = CloudAddress.parse(item) else {
                run.failures.append("\(shown): " + L("Neplatná cesta v cloude."))
                run.index += 1
                return next(run)
            }
            body["local"] = run.destination
            body["path"] = path
        }
        run.current = request(body) { [weak self, weak run] event in
            guard let self, let run, self.transfer === run else { return }
            switch event {
            case .progress(_, let bytes, let totalBytes, let speed, _, _):
                let fraction = totalBytes > 0 ? min(1.0, Double(bytes) / Double(totalBytes)) : 0
                run.task.done = Int64(min(99, Int((Double(index) + fraction) * 100 / Double(total))))
                var note = "\(verb): \(shown) – \(Cloud.size(bytes))" + (totalBytes > 0 ? " / \(Cloud.size(totalBytes))" : "")
                if totalBytes > 0 { note += " (\(Int(fraction * 100)) %)" }
                if speed >= 1 { note += " · \(Cloud.size(Int64(speed)))/s" }
                if !run.cancelled { run.task.note = note }
                NotificationCenter.default.post(name: ShredTasks.changed, object: run.task)
            case .finished(_, let bytes, _, let verify):
                run.copied += 1
                run.movedBytes = RemoteFree.addSizes(run.movedBytes, bytes)
                if let verify { run.states.append(verify.state) }
                run.index += 1
                self.next(run)
            case .failed(_, let cancelled, let message):
                if !(cancelled || run.cancelled) { run.failures.append("\(shown): \(message)") }
                run.index += 1
                self.next(run)
            case .disconnected(let message):
                run.failures.append("\(shown): \(message)")
                run.index = run.items.count   // jadro je preč: ďalšie položky by zlyhali rovnako
                self.next(run)
            default: break
            }
        }
    }

    private func conclude(_ run: TransferRun) {
        guard transfer === run else { return }
        let total = run.items.count
        let (state, sentence) = Cloud.verifySummary(run.states)
        let cancelled = run.cancelled && run.copied + run.failures.count < total
        var outcome: CloudTransferOutcome
        let task = run.task
        if cancelled {
            outcome = CloudTransferOutcome(ok: false, cancelled: true, text: L("Zrušené – skopírované položky: \(run.copied) z \(total)"), verify: state)
            task.resultText = outcome.text
            task.state = .cancelled
        } else if !run.failures.isEmpty {
            let text = L("Nepodarilo sa skopírovať: \(run.failures.prefix(3).joined(separator: "; "))")
            outcome = CloudTransferOutcome(ok: false, cancelled: false, text: text, verify: state)
            task.errors = run.failures
            task.state = .failed(text)
        } else if state == "mismatch" || state == "error" {
            outcome = CloudTransferOutcome(ok: false, cancelled: false, text: sentence, verify: state)
            task.errors = [sentence]
            task.state = .failed(sentence)
        } else {
            let text = L("Skopírované: \(run.copied) (\(Cloud.size(run.movedBytes)))") + (sentence.isEmpty ? "" : " · " + sentence)
            outcome = CloudTransferOutcome(ok: true, cancelled: false, text: text, verify: state)
            task.done = 100
            task.resultText = text
            task.state = .succeeded
        }
        transfer = nil
        NotificationCenter.default.post(name: ShredTasks.changed, object: task)
        run.done(outcome)
    }
}

/// Dôvod zlyhania príkazu cloudu (text je už vyčistený).
struct CloudFailure: Error, Equatable {
    var message: String
    var cancelled: Bool
}
#endif
