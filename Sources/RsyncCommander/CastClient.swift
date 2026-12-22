// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Zariadenie z udalosti `device` (televízor alebo projektor). Texty prišli z cudzej siete, preto sú vyčistené.
struct CastDevice: Equatable {
    var id: String
    var kind: String   // "dlna" | "chromecast"
    var name: String
    var model: String

    var kindLabel: String { kind == "chromecast" ? "Chromecast" : "DLNA" }

    static func from(_ body: [String: Any]) -> CastDevice? {
        guard let id = body["id"] as? String, !id.isEmpty, id.count <= 200 else { return nil }
        let kind = (body["kind"] as? String) == "chromecast" ? "chromecast" : "dlna"
        let name = FileInfo.clean((body["name"] as? String) ?? "")
        return CastDevice(id: FileInfo.clean(id, limit: 200), kind: kind, name: name.isEmpty ? L("Bez názvu") : name,
                          model: FileInfo.clean((body["model"] as? String) ?? ""))
    }
}

/// Stav prehrávania z udalosti `status`; každé pole je overené podľa typu a texty sú vyčistené.
struct CastStatus: Equatable {
    var state = "idle"
    var index = 0
    var count = 0
    var title = ""
    var position = 0.0
    var duration = 0.0
    var volume = -1
    var muted = false
    var device = ""
    var error = ""
    var hint = ""
    var isFinal = false   // relácia skončila (server zavretý, zariadenie zastavené)

    private static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        let d = n.doubleValue
        return d.isFinite ? d : nil
    }

    static func from(_ body: [String: Any]) -> CastStatus {
        var s = CastStatus()
        let states = ["playing", "paused", "buffering", "stopped", "error", "idle", "loading"]
        if let state = body["state"] as? String, states.contains(state) { s.state = state }
        if let i = number(body["index"]), abs(i) < 1_000_000 { s.index = max(0, Int(i)) }
        if let c = number(body["count"]), abs(c) < 1_000_000 { s.count = max(0, Int(c)) }
        s.title = FileInfo.clean((body["title"] as? String) ?? "", limit: 200)
        if let p = number(body["position"]), p >= 0, p < 1e7 { s.position = p }
        if let d = number(body["duration"]), d >= 0, d < 1e7 { s.duration = d }
        if let v = number(body["volume"]), v >= 0, v <= 100 { s.volume = Int(v.rounded()) }
        if let m = body["muted"] as? Bool { s.muted = m }
        s.device = FileInfo.clean((body["device"] as? String) ?? "")
        s.error = FileInfo.clean((body["error"] as? String) ?? "", limit: 300)
        s.hint = FileInfo.clean((body["hint"] as? String) ?? "", limit: 700)
        s.isFinal = (body["final"] as? Bool) == true
        return s
    }
}

/// Rozdeľovač riadkov z rúry: riadok nad limit sa zahodí celý (aj jeho pokračovanie), nedôverčivé dáta nerastú bez hraníc.
struct CastLineSplitter {
    static let maxLine = 1 << 20
    /// Najdlhší povolený riadok tohto rozdeľovača (cloud: výpis veľkého priečinka je jeden riadok a môže mať niekoľko MiB).
    var limit = CastLineSplitter.maxLine
    private var buffer = Data()
    private var skipping = false
    private(set) var dropped = 0

    mutating func feed(_ data: Data) -> [Data] {
        var lines: [Data] = []
        for byte in data {
            if byte == 0x0A {
                if skipping { skipping = false } else if !buffer.isEmpty { lines.append(buffer) }
                buffer.removeAll(keepingCapacity: true)
            } else if !skipping {
                buffer.append(byte)
                if buffer.count > limit {
                    skipping = true
                    dropped += 1
                    buffer.removeAll(keepingCapacity: false)
                }
            }
        }
        return lines
    }
}

/// Klient protokolu JSON riadkov: `<python> rscc.py cast-serve` ako podproces. Všetky spätné volania idú na hlavnom vlákne.
final class CastClient {
    var onDevice: ((CastDevice) -> Void)?
    var onDiscoverDone: (() -> Void)?
    var onStatus: ((CastStatus) -> Void)?
    var onError: ((String) -> Void)?
    /// Protokol prekladu používa ten istý klient (JSON riadky): keď je nastavené, dostane každú udalosť (názov a celé telo) a
    /// typované spätné volania cast sa nepoužijú.
    var onRaw: ((String, [String: Any]) -> Void)?
    var onExit: (() -> Void)?
    /// Riadok nad limitom sa zahodil (zavolá sa na hlavnom vlákne).
    var onOverflow: (() -> Void)?
    /// Voliteľné: náročnejšia príprava udalosti (veľký výpis) MIMO hlavného vlákna; jej výsledok dostane `onPrepared` na hlavnom vlákne
    /// a `onRaw` sa vtedy nepoužije. Funkcia musí byť čistá (nesmie siahať na stav okna).
    var prepare: ((String, [String: Any]) -> Any?)?
    var onPrepared: ((Any) -> Void)?

    private let executable: String
    private let arguments: [String]
    private var process: Process?
    private var input: FileHandle?
    private let writeQueue = DispatchQueue(label: "rsc.cast.write")
    /// Premenné prostredia navyše pre podproces (napr. jazyk rozhrania).
    var extraEnvironment: [String: String] = [:]
    /// Premenné, ktoré sa podprocesu z prostredia appky nepodajú.
    var dropEnvironment: [String] = []
    /// Najdlhší prijatý riadok (bajty); dlhší sa zahodí celý.
    var maxLine: Int {
        get { splitter.limit }
        set { splitter.limit = newValue }
    }
    private(set) var stopped = false
    private var splitter = CastLineSplitter()

    init(executable: String, arguments: [String]) {
        self.executable = executable
        self.arguments = arguments
    }

    /// Python 3 a rscc.py ako pri MCP; nil + text chyby, keď chýbajú.
    static func engineCommand() -> (python: String, script: String)? {
        guard let script = TerminalCommand.script?.path, let python = TerminalCommand.python() else { return nil }
        return (python, script)
    }

    var isRunning: Bool { process?.isRunning ?? false }
    var processID: Int32 { process?.processIdentifier ?? 0 }

    func launch() throws {
        signal(SIGPIPE, SIG_IGN)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = arguments
        let inPipe = Pipe(), outPipe = Pipe()
        p.standardInput = inPipe
        p.standardOutput = outPipe
        p.standardError = FileHandle.nullDevice
        // Obmedzené prostredie: bez cudzích premenných pre Python.
        var env = ProcessInfo.processInfo.environment
        for key in env.keys where key.hasPrefix("PYTHON") { env.removeValue(forKey: key) }
        env["PYTHONUNBUFFERED"] = "1"
        for key in dropEnvironment { env.removeValue(forKey: key) }
        for (key, value) in extraEnvironment { env[key] = value }
        p.environment = env
        outPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard let self else { handle.readabilityHandler = nil; return }
            if data.isEmpty {
                handle.readabilityHandler = nil
                DispatchQueue.main.async { self.onExit?() }
                return
            }
            let before = self.splitter.dropped
            let limit = self.splitter.limit
            for line in self.splitter.feed(data) {
                guard let event = CastClient.parse(line, limit: limit) else { continue }
                if let prepare = self.prepare {
                    let prepared = prepare(event.name, event.body)
                    DispatchQueue.main.async { if !self.stopped, let prepared { self.onPrepared?(prepared) } }
                    continue
                }
                DispatchQueue.main.async { self.dispatch(event.name, event.body) }
            }
            if self.splitter.dropped != before { DispatchQueue.main.async { self.onOverflow?() } }
        }
        try p.run()
        process = p
        input = inPipe.fileHandleForWriting
    }

    /// Jeden riadok → (udalosť, telo); neplatný JSON, iný typ než objekt či chýbajúca udalosť dá nil.
    static func parse(_ line: Data, limit: Int = CastLineSplitter.maxLine) -> (name: String, body: [String: Any])? {
        guard line.count <= limit,
              let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let name = object["event"] as? String else { return nil }
        return (name, object)
    }

    private func dispatch(_ name: String, _ body: [String: Any]) {
        guard !stopped else { return }
        if let onRaw { return onRaw(name, body) }
        switch name {
        case "device": if let device = CastDevice.from(body) { onDevice?(device) }
        case "discover_done": onDiscoverDone?()
        case "status": onStatus?(CastStatus.from(body))
        case "error": onError?(FileInfo.clean((body["message"] as? String) ?? "", limit: 300))
        default: break   // neznáme udalosti sa ignorujú
        }
    }

    static func encode(_ request: [String: Any]) -> Data? {
        guard JSONSerialization.isValidJSONObject(request),
              var data = try? JSONSerialization.data(withJSONObject: request, options: [.withoutEscapingSlashes]) else { return nil }
        data.append(0x0A)
        return data
    }

    func send(_ request: [String: Any]) {
        guard !stopped, let data = CastClient.encode(request), let handle = input else { return }
        writeQueue.async { try? handle.write(contentsOf: data) }
    }

    func discover() { send(["cmd": "discover"]) }

    /// Zastaví prehrávanie, požiada motor o koniec; ak do `killAfter` sekúnd nevyšiel, zabije ho. Neblokuje.
    func stop(killAfter: TimeInterval = 1) {
        guard !stopped else { return }
        send(["cmd": "stop"])
        send(["cmd": "quit"])
        stopped = true
        let handle = input
        writeQueue.async { try? handle?.close() }
        let p = process
        DispatchQueue.global().asyncAfter(deadline: .now() + killAfter) { CastClient.kill(p) }
    }

    /// Hneď (pri ukončení aplikácie): podproces dostane SIGTERM a ak ostane, SIGKILL.
    func killNow(wait: TimeInterval = 1.5) {
        stopped = true
        try? input?.close()
        CastClient.kill(process, wait: wait)   // motor na SIGTERM zastaví zariadenie; čaká sa najviac 1,5 s, vráti sa hneď po skončení
    }

    private static func kill(_ p: Process?, wait: TimeInterval = 0.2) {
        guard let p, p.isRunning else { return }
        p.terminate()
        let deadline = Date().addingTimeInterval(wait)
        while p.isRunning && Date() < deadline { usleep(10_000) }
        if p.isRunning { Foundation.kill(p.processIdentifier, SIGKILL) }
    }
}
#endif
