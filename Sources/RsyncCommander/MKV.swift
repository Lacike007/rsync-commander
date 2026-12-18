// Zvukové stopy a titulky v MKV: zoznam stôp (`mkvmerge -J`), nový súbor bez vybraných stôp (`mkvmerge`) a titulky
// zvlášť (`mkvextract`). MKVToolNix (GPL) appka nepribaľuje – len ho volá, keď je nainštalovaný. Tento súbor je jadro bez okien:
// parsovanie, zostavenie príkazov, pomenovanie a spustenie s priebehom. Rovnaké správanie má linux/rsync_commander.py.
import Foundation

enum MKV {
    static let extensions: Set<String> = ["mkv", "mka", "mks", "webm"]

    static func isSupported(_ path: String) -> Bool {
        extensions.contains((path as NSString).pathExtension.lowercased())
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Práca bola zrušená používateľom; čiastočné výstupy sú už zmazané.
    struct Cancelled: Error {}

    // MARK: - Stopy

    enum Kind: String { case video, audio, subtitles, other }

    struct Track: Equatable {
        let id: Int
        let kind: Kind
        /// Kodek na zobrazenie (skrátený a očistený).
        let codec: String
        let codecID: String
        /// Dvojpísmenový kód jazyka, ak ho poznáme, inak kód z MKV; „und“ = neurčený.
        let language: String
        let name: String
        let isDefault: Bool
        let isForced: Bool
        /// Rozlíšenie alebo počet kanálov.
        let detail: String
    }

    struct Info: Equatable {
        var tracks: [Track]
        var duration: Double?
    }

    /// Z trojpísmenových kódov ISO 639-2 (mkvmerge) na dvojpísmenové.
    static let code2: [String: String] = {
        let table = ["cs": "cze ces", "sk": "slo slk", "en": "eng", "de": "ger deu", "hu": "hun", "pl": "pol", "fr": "fre fra",
                     "es": "spa", "it": "ita", "ru": "rus", "uk": "ukr", "pt": "por", "nl": "dut nld", "sv": "swe", "da": "dan",
                     "no": "nor nob nno", "fi": "fin", "hr": "hrv", "sr": "srp", "sl": "slv", "ro": "rum ron", "bg": "bul",
                     "el": "gre ell", "tr": "tur", "ja": "jpn", "zh": "chi zho", "ko": "kor", "ar": "ara", "he": "heb",
                     "hi": "hin", "th": "tha", "vi": "vie", "id": "ind", "et": "est", "lv": "lav", "lt": "lit"]
        var map: [String: String] = [:]
        for (short, longs) in table { for long in longs.split(separator: " ") { map[String(long)] = short } }
        return map
    }()

    /// Text z cudzieho súboru na zobrazenie: bez riadiacich a smerových znakov, najviac `limit` znakov.
    static func clean(_ text: String, limit: Int = 200) -> String {
        var out = ""
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v < 0x20 || v == 0x7F || (0x80...0x9F).contains(v) || (0x200B...0x200F).contains(v)
                || (0x202A...0x202E).contains(v) || (0x2066...0x2069).contains(v) || v == 0xFEFF || v == 0x2028 || v == 0x2029 {
                out.append(" ")
            } else {
                out.unicodeScalars.append(scalar)
            }
        }
        out = out.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
        return out.count > limit ? String(out.prefix(limit)) + "…" : out
    }

    /// Jazyk do mena súboru: len písmená, číslice, „-“ a „_“.
    static func fileSafe(_ text: String) -> String {
        let safe = String(text.lowercased().unicodeScalars.filter {
            ("a"..."z").contains(Character($0)) || ("0"..."9").contains(Character($0)) || $0 == "-" || $0 == "_"
        }.prefix(12))
        return safe.isEmpty ? "und" : safe
    }

    static func normalizeLanguage(_ raw: String) -> String {
        let value = raw.trimmingCharacters(in: .whitespaces).lowercased()
        if value.isEmpty { return "und" }
        return code2[value] ?? value
    }

    private static func shortCodec(_ codec: String) -> String {
        let table = ["AVC/H.264/MPEG-4p10": "H.264", "HEVC/H.265/MPEG-H": "H.265", "SubRip/SRT": "SRT", "HDMV PGS": "PGS"]
        return table[codec] ?? codec
    }

    private static func int(_ value: Any?) -> Int? {
        if let n = value as? Int { return n }
        if let n = value as? Double, n.isFinite, n >= 0, n < 1e9 { return Int(n) }
        return nil
    }

    /// Výstup `mkvmerge -J`. Metadáta sú z cudzieho súboru: čokoľvek chýba alebo má zlý typ sa ticho obíde.
    static func parse(_ data: Data) throws -> Info {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw Failure(message: L("mkvmerge nevrátil čitateľný zoznam stôp."))
        }
        let container = root["container"] as? [String: Any]
        if (container?["recognized"] as? Bool) != true {
            let errors = (root["errors"] as? [Any])?.compactMap { $0 as? String }.joined(separator: " ") ?? ""
            throw Failure(message: L("Súbor nie je video ani zvuk vo formáte, ktorý mkvmerge pozná.") + (errors.isEmpty ? "" : " " + clean(errors)))
        }
        var tracks: [Track] = []
        var seen = Set<Int>()
        for raw in (root["tracks"] as? [Any]) ?? [] {
            guard let t = raw as? [String: Any], let id = int(t["id"]), !seen.contains(id) else { continue }
            seen.insert(id)
            let kind = Kind(rawValue: (t["type"] as? String) ?? "") ?? .other
            let p = (t["properties"] as? [String: Any]) ?? [:]
            var language = "und"
            if let ietf = (p["language_ietf"] as? String)?.split(separator: "-").first.map(String.init), !ietf.isEmpty, ietf.lowercased() != "und" {
                language = normalizeLanguage(ietf)
            } else if let old = p["language"] as? String {
                language = normalizeLanguage(old)
            }
            var detail = ""
            if kind == .video, let dims = p["pixel_dimensions"] as? String { detail = clean(dims, limit: 20).replacingOccurrences(of: "x", with: "×") }
            if kind == .audio, let ch = int(p["audio_channels"]) {
                detail = [1: "mono", 2: "stereo", 6: "5.1", 8: "7.1"][ch] ?? "\(ch) ch"
            }
            tracks.append(Track(id: id, kind: kind, codec: clean(shortCodec((t["codec"] as? String) ?? "?"), limit: 60),
                                codecID: clean((p["codec_id"] as? String) ?? "", limit: 60), language: clean(language, limit: 12),
                                name: clean((p["track_name"] as? String) ?? ""),
                                isDefault: (p["default_track"] as? Bool) == true, isForced: (p["forced_track"] as? Bool) == true,
                                detail: detail))
        }
        guard !tracks.isEmpty else { throw Failure(message: L("V súbore sa nenašla žiadna stopa.")) }
        var duration: Double?
        if let ns = (container?["properties"] as? [String: Any])?["duration"] as? Double, ns.isFinite, ns > 0 { duration = ns / 1e9 }
        return Info(tracks: tracks.sorted { $0.id < $1.id }, duration: duration)
    }

    // MARK: - Nástroje

    private static var searchPath: [String] {
        let home = NSHomeDirectory()
        let env = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(String.init)
        var apps: [String] = []
        for folder in ["/Applications", home + "/Applications"] {
            for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where name.hasPrefix("MKVToolNix") && name.hasSuffix(".app") {
                apps.append(folder + "/" + name + "/Contents/MacOS")
            }
        }
        return env + ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin", home + "/.local/bin"] + apps
    }

    static func tool(_ name: String) -> String? {
        for dir in searchPath where dir.hasPrefix("/") {
            let path = (dir as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: path) { return path }
        }
        return nil
    }

    /// Cesta, ktorú nástroj nikdy nevezme za prepínač.
    static func safeArgument(_ path: String) -> String { path.hasPrefix("-") ? "./" + path : path }

    // MARK: - Príkazy a mená

    /// Čo ostane v novom súbore: ponechané stopy a predvolená stopa zvuku a titulkov (nil = žiadna).
    struct Selection {
        var keep: Set<Int>
        var defaultAudio: Int?
        var defaultSubtitles: Int?
    }

    /// Predvolené: všetko ponechané; predvolená stopa podľa príznakov v súbore (zvuk má vždy nejakú).
    static func initialSelection(_ tracks: [Track]) -> Selection {
        let audio = tracks.filter { $0.kind == .audio }
        let subs = tracks.filter { $0.kind == .subtitles }
        return Selection(keep: Set(tracks.map { $0.id }),
                         defaultAudio: (audio.first { $0.isDefault } ?? audio.first)?.id,
                         defaultSubtitles: subs.first { $0.isDefault }?.id)
    }

    /// Argumenty `mkvmerge` (bez programu). Predvolené príznaky dostanú všetky ponechané zvuky a titulky:
    /// 1 len vybraná stopa (zvuk: ak nie je vybraná ponechaná, prvá ponechaná), ostatné 0.
    static func remuxArguments(source: String, output: String, tracks: [Track], selection: Selection) -> [String] {
        var args = ["--gui-mode", "-o", output]
        let kept = tracks.filter { selection.keep.contains($0.id) }
        for (kind, option, none) in [(Kind.video, "--video-tracks", "--no-video"), (.audio, "--audio-tracks", "--no-audio"),
                                     (.subtitles, "--subtitle-tracks", "--no-subtitles")] where tracks.contains(where: { $0.kind == kind }) {
            let ids = kept.filter { $0.kind == kind }.map { String($0.id) }
            args += ids.isEmpty ? [none] : [option, ids.joined(separator: ",")]
        }
        let keptAudio = kept.filter { $0.kind == .audio }
        let audioDefault = keptAudio.contains { $0.id == selection.defaultAudio } ? selection.defaultAudio : keptAudio.first?.id
        let subDefault = kept.contains { $0.kind == .subtitles && $0.id == selection.defaultSubtitles } ? selection.defaultSubtitles : nil
        for track in kept where track.kind == .audio || track.kind == .subtitles {
            let chosen = track.kind == .audio ? audioDefault : subDefault
            args += ["--default-track-flag", "\(track.id):\(track.id == chosen ? 1 : 0)"]
        }
        return args + [safeArgument(source)]
    }

    /// „film (upravené).mkv“, potom „film (upravené 2).mkv“ … Nikdy nie existujúci súbor ani samotný zdroj.
    static func freeRemuxPath(source: String) -> String {
        let folder = (source as NSString).deletingLastPathComponent
        let ext = (source as NSString).pathExtension.lowercased()
        let stem = ((source as NSString).lastPathComponent as NSString).deletingPathExtension
        let fm = FileManager.default
        var n = 1
        while true {
            let label = n == 1 ? "upravené" : "upravené \(n)"
            let candidate = (folder as NSString).appendingPathComponent("\(stem) (\(label)).\(ext)")
            if (try? fm.attributesOfItem(atPath: candidate)) == nil && candidate != source { return candidate }
            n += 1
        }
    }

    /// Dočasný súbor, do ktorého mkvmerge píše; až hotový sa premenuje na cieľové meno.
    static func partialPath(for output: String) -> String {
        let folder = (output as NSString).deletingLastPathComponent
        let ext = (output as NSString).pathExtension
        let stem = ((output as NSString).lastPathComponent as NSString).deletingPathExtension
        return (folder as NSString).appendingPathComponent(".\(stem).part.\(ext)")
    }

    static func subtitleExtension(_ codecID: String) -> String {
        switch codecID {
        case "S_TEXT/UTF8", "S_TEXT/ASCII": return "srt"
        case "S_TEXT/ASS": return "ass"
        case "S_TEXT/SSA": return "ssa"
        case "S_TEXT/WEBVTT": return "vtt"
        case "S_HDMV/PGS": return "sup"
        case "S_VOBSUB": return "idx"
        default: return "sub"
        }
    }

    /// Cieľové súbory titulkov: „film.cs.srt“, „film.cs.forced.srt“, pri zhode „film.cs.2.srt“. Nič sa neprepíše.
    static func subtitleTargets(source: String, tracks: [Track], exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> [(track: Track, path: String)] {
        let folder = (source as NSString).deletingLastPathComponent
        let stem = ((source as NSString).lastPathComponent as NSString).deletingPathExtension
        var used = Set<String>()
        var result: [(Track, String)] = []
        for track in tracks where track.kind == .subtitles {
            let base = "\(stem).\(fileSafe(track.language))" + (track.isForced ? ".forced" : "")
            let ext = subtitleExtension(track.codecID)
            var n = 1
            var path: String
            repeat {
                path = (folder as NSString).appendingPathComponent(base + (n == 1 ? "" : ".\(n)") + "." + ext)
                n += 1
            } while used.contains(path.lowercased()) || exists(path) || (ext == "idx" && exists(String(path.dropLast(3)) + "sub"))
            used.insert(path.lowercased())
            result.append((track, path))
        }
        return result
    }

    static func extractArguments(source: String, targets: [(track: Track, path: String)]) -> [String] {
        ["--gui-mode", safeArgument(source), "tracks"] + targets.map { "\($0.track.id):\($0.path)" }
    }

    // MARK: - Spustenie

    /// Riadok výstupu v `--gui-mode`: „#GUI#progress 42%“.
    static func progress(in line: String) -> Int? {
        guard line.hasPrefix("#GUI#progress") else { return nil }
        let value = line.dropFirst("#GUI#progress".count).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "%", with: "")
        guard let number = Double(value), number.isFinite else { return nil }
        return max(0, min(100, Int(number)))
    }

    struct RunResult {
        var status: Int32 = 0
        var cancelled = false
        var warnings: [String] = []
        var errors: [String] = []
        var output = ""
    }

    /// Spustí nástroj bez shellu a číta výstup po riadkoch (`#GUI#progress`, `#GUI#warning`, `#GUI#error`).
    /// Zrušenie: SIGTERM, po 3 s SIGKILL. Blokuje volajúce vlákno – volať mimo hlavného.
    static func run(tool: String, arguments: [String], capture: Bool = false, timeout: TimeInterval? = nil,
                    isCancelled: @escaping () -> Bool = { false }, progress report: ((Int) -> Void)? = nil) -> RunResult {
        var result = RunResult()
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = capture ? FileHandle.nullDevice : pipe
        do { try p.run() } catch {
            result.status = 127
            result.errors = [error.localizedDescription]
            return result
        }
        let started = Date()
        let lock = NSLock()
        var killedByUs = false
        let watcher = DispatchQueue(label: "rsc.mkv.watch")
        watcher.async {
            var terminatedAt: Date?
            while p.isRunning {
                if terminatedAt == nil, isCancelled() || (timeout.map { Date().timeIntervalSince(started) > $0 } ?? false) {
                    lock.lock(); killedByUs = true; lock.unlock()
                    p.terminate()
                    terminatedAt = Date()
                } else if let at = terminatedAt, Date().timeIntervalSince(at) > 3 {
                    kill(p.processIdentifier, SIGKILL)
                    terminatedAt = Date()
                }
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
        var buffer = Data()
        func handle(_ line: String) {
            if capture { return }
            if let percent = progress(in: line) { report?(percent) }
            else if line.hasPrefix("#GUI#warning") { result.warnings.append(clean(String(line.dropFirst("#GUI#warning".count)))) }
            else if line.hasPrefix("#GUI#error") { result.errors.append(clean(String(line.dropFirst("#GUI#error".count)))) }
            else if line.hasPrefix("Error:") { result.errors.append(clean(line)) }
        }
        var captured = Data()
        while true {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            if capture {
                if captured.count < 64_000_000 { captured.append(chunk) }
                continue
            }
            buffer.append(chunk)
            while let index = buffer.firstIndex(where: { $0 == 10 || $0 == 13 }) {
                handle(String(decoding: buffer[buffer.startIndex..<index], as: UTF8.self))
                buffer.removeSubrange(buffer.startIndex...index)
            }
            if buffer.count > 1_000_000 { buffer.removeAll() }
        }
        if !buffer.isEmpty { handle(String(decoding: buffer, as: UTF8.self)) }
        p.waitUntilExit()
        lock.lock(); let killed = killedByUs; lock.unlock()
        result.status = p.terminationStatus
        result.cancelled = killed && isCancelled()
        if capture { result.output = String(decoding: captured, as: UTF8.self) }
        if killed && !result.cancelled { result.errors.append("timeout") }
        return result
    }

    /// Zoznam stôp súboru (mkvmerge -J). Beží mimo hlavného vlákna.
    static func identify(_ path: String, mkvmerge: String) throws -> Info {
        let r = run(tool: mkvmerge, arguments: ["-J", safeArgument(path)], capture: true, timeout: 60)
        // mkvmerge -J vracia 0, 1 (varovania) aj 2 (chyba) – pri 2 býva v JSON „errors“.
        guard let data = r.output.data(using: .utf8), !data.isEmpty else {
            throw Failure(message: L("mkvmerge nevie prečítať súbor."))
        }
        return try parse(data)
    }

    struct Made {
        var paths: [String]
        var warnings: [String]
    }

    private static func failure(_ r: RunResult, tool: String) -> Failure {
        let detail = r.errors.first ?? ""
        return Failure(message: L("\(tool) skončil s chybou \(Int(r.status))") + (detail.isEmpty ? "" : ": " + detail))
    }

    /// Uloží nový súbor bez nevybraných stôp vedľa originálu. Pri zrušení či chybe zmaže nedokončený súbor.
    static func remux(source: String, tracks: [Track], selection: Selection, mkvmerge: String,
                      isCancelled: @escaping () -> Bool, progress: @escaping (Int) -> Void) throws -> Made {
        let fm = FileManager.default
        var target = freeRemuxPath(source: source)
        let partial = partialPath(for: target)
        try? fm.removeItem(atPath: partial)   // zvyšok po spadnutej appke
        let r = run(tool: mkvmerge, arguments: remuxArguments(source: source, output: partial, tracks: tracks, selection: selection),
                    isCancelled: isCancelled, progress: progress)
        func discard() { try? fm.removeItem(atPath: partial) }
        if r.cancelled { discard(); throw Cancelled() }
        guard r.status == 0 || r.status == 1 else { discard(); throw failure(r, tool: "mkvmerge") }
        if isCancelled() { discard(); throw Cancelled() }
        // Premenovanie neprepíše existujúci súbor; ak medzitým vznikol rovnaký názov, vezme sa ďalší voľný.
        for _ in 0..<50 {
            do {
                try fm.moveItem(atPath: partial, toPath: target)
                return Made(paths: [target], warnings: r.warnings)
            } catch {
                if (try? fm.attributesOfItem(atPath: target)) != nil { target = freeRemuxPath(source: source); continue }
                discard()
                throw Failure(message: L("Hotový súbor sa nepodarilo uložiť: \(error.localizedDescription)"))
            }
        }
        discard()
        throw Failure(message: L("Hotový súbor sa nepodarilo uložiť."))
    }

    /// Vytiahne vybrané titulky do súborov vedľa filmu. Pri zrušení či chybe zmaže súbory, ktoré vznikli.
    static func extractSubtitles(source: String, tracks: [Track], mkvextract: String,
                                 isCancelled: @escaping () -> Bool, progress: @escaping (Int) -> Void) throws -> Made {
        let targets = subtitleTargets(source: source, tracks: tracks)
        guard !targets.isEmpty else { throw Failure(message: L("Nie sú vybrané žiadne titulky.")) }
        let fm = FileManager.default
        func discard() {
            for t in targets {
                try? fm.removeItem(atPath: t.path)
                if t.path.hasSuffix(".idx") { try? fm.removeItem(atPath: String(t.path.dropLast(3)) + "sub") }
            }
        }
        let r = run(tool: mkvextract, arguments: extractArguments(source: source, targets: targets), isCancelled: isCancelled, progress: progress)
        if r.cancelled { discard(); throw Cancelled() }
        guard r.status == 0 || r.status == 1 else { discard(); throw failure(r, tool: "mkvextract") }
        return Made(paths: targets.map { $0.path }, warnings: r.warnings)
    }
}

// MARK: - Samotesty (--mkv-selftest)

extension MKV {
    static let cannedJSON = """
    {"container":{"recognized":true,"supported":true,"type":"Matroska","properties":{"duration":5400000000000}},
     "errors":[],
     "tracks":[
      {"id":0,"type":"video","codec":"HEVC/H.265/MPEG-H","properties":{"codec_id":"V_MPEGH/ISO/HEVC","pixel_dimensions":"1920x1080","default_track":true}},
      {"id":1,"type":"audio","codec":"AC-3","properties":{"codec_id":"A_AC3","language":"eng","audio_channels":6,"default_track":true,"track_name":"Original"}},
      {"id":2,"type":"audio","codec":"AAC","properties":{"codec_id":"A_AAC","language":"slo","language_ietf":"sk","audio_channels":2,"track_name":"Dabing \\u202Eevil\\u0007 <b>x</b>"}},
      {"id":3,"type":"subtitles","codec":"SubRip/SRT","properties":{"codec_id":"S_TEXT/UTF8","language":"cze","forced_track":true}},
      {"id":4,"type":"subtitles","codec":"HDMV PGS","properties":{"codec_id":"S_HDMV/PGS","language":"eng"}},
      {"id":5,"type":"subtitles","codec":"SubStationAlpha","properties":{"codec_id":"S_TEXT/ASS","language":"cze"}},
      {"id":6,"type":"buttons","codec":"VobBtn","properties":{}}
     ]}
    """

    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } }
        let fm = FileManager.default
        let work = NSTemporaryDirectory() + "rsc-mkv-" + UUID().uuidString.prefix(8)
        try? fm.createDirectory(atPath: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(atPath: work) }

        // Parsovanie
        guard let info = try? parse(Data(cannedJSON.utf8)) else { return ["parsovanie zoznamu stôp zlyhalo"] }
        expect(info.tracks.count == 7, "všetky stopy sa prečítajú (\(info.tracks.count))")
        expect(info.duration == 5400, "dĺžka v sekundách")
        expect(info.tracks[0].detail == "1920×1080" && info.tracks[0].codec == "H.265", "video: rozlíšenie a kodek")
        expect(info.tracks[1].detail == "5.1" && info.tracks[1].language == "en" && info.tracks[1].isDefault, "zvuk: kanály, jazyk eng → en, predvolená")
        expect(info.tracks[2].language == "sk", "language_ietf má prednosť")
        expect(info.tracks[2].name == "Dabing evil <b>x</b>", "názov stopy bez riadiacich a smerových znakov (\(info.tracks[2].name))")
        expect(info.tracks[3].isForced && info.tracks[3].codec == "SRT" && info.tracks[4].codec == "PGS", "titulky: príznaky a skrátené kodeky")
        expect(info.tracks[6].kind == .other, "neznámy typ stopy sa nezahodí, ale nie je zvuk ani titulky")
        for garbage in ["", "nie json", "[]", "{}", "{\"container\":{\"recognized\":false},\"errors\":[\"x\"]}",
                        "{\"container\":{\"recognized\":true},\"tracks\":[]}", "{\"container\":{\"recognized\":true},\"tracks\":[5,\"a\",{\"id\":\"x\"}]}"] {
            expect((try? parse(Data(garbage.utf8))) == nil, "nepoužiteľný výstup sa odmietne: \(garbage.prefix(30))")
        }
        let hostile = "{\"container\":{\"recognized\":true,\"properties\":{\"duration\":\"x\"}},\"tracks\":[{\"id\":1,\"type\":7,\"codec\":null,\"properties\":{\"language\":5,\"track_name\":\"\(String(repeating: "é", count: 500))\",\"audio_channels\":\"6\"}},{\"id\":1,\"type\":\"audio\"}]}"
        if let h = try? parse(Data(hostile.utf8)) {
            expect(h.tracks.count == 1 && h.tracks[0].kind == .other && h.tracks[0].name.count <= 201 && h.tracks[0].language == "und" && h.duration == nil,
                   "zlé typy, duplicitné id a dlhé názvy sa obídu")
        } else { failures.append("zlé typy by sa mali obísť, nie zhodiť čítanie") }

        // Príkazy
        let t = info.tracks
        var sel = initialSelection(t)
        expect(sel.keep == [0, 1, 2, 3, 4, 5, 6] && sel.defaultAudio == 1 && sel.defaultSubtitles == nil, "začiatočný výber: všetko, predvolený zvuk podľa príznaku")
        expect(remuxArguments(source: "/m/f.mkv", output: "/m/.f.part.mkv", tracks: t, selection: sel) ==
               ["--gui-mode", "-o", "/m/.f.part.mkv", "--video-tracks", "0", "--audio-tracks", "1,2", "--subtitle-tracks", "3,4,5",
                "--default-track-flag", "1:1", "--default-track-flag", "2:0", "--default-track-flag", "3:0", "--default-track-flag", "4:0",
                "--default-track-flag", "5:0", "/m/f.mkv"], "príkaz: všetko ponechané")
        sel.keep = [0, 2]
        sel.defaultAudio = 1
        expect(remuxArguments(source: "/m/f.mkv", output: "o.mkv", tracks: t, selection: sel) ==
               ["--gui-mode", "-o", "o.mkv", "--video-tracks", "0", "--audio-tracks", "2", "--no-subtitles", "--default-track-flag", "2:1", "/m/f.mkv"],
               "príkaz: zahodená predvolená stopa zvuku → prvá ponechaná; bez titulkov")
        sel.keep = [0, 1, 2, 5]
        sel.defaultAudio = 2
        sel.defaultSubtitles = 5
        let changed = remuxArguments(source: "-film.mkv", output: "o.mkv", tracks: t, selection: sel)
        expect(changed == ["--gui-mode", "-o", "o.mkv", "--video-tracks", "0", "--audio-tracks", "1,2", "--subtitle-tracks", "5",
                           "--default-track-flag", "1:0", "--default-track-flag", "2:1", "--default-track-flag", "5:1", "./-film.mkv"],
               "príkaz: zmenená predvolená stopa zvuku a titulkov, názov s „-“ nie je prepínač")
        sel.keep = [1]
        expect(remuxArguments(source: "/m/f.mkv", output: "o.mkv", tracks: t, selection: sel).contains("--no-video"), "bez videa: --no-video")
        expect(remuxArguments(source: "/m/a.mka", output: "o.mka", tracks: [t[1]], selection: MKV.Selection(keep: [1], defaultAudio: 1, defaultSubtitles: nil)) ==
               ["--gui-mode", "-o", "o.mka", "--audio-tracks", "1", "--default-track-flag", "1:1", "/m/a.mka"], "zvuk bez videa a titulkov: bez zbytočných prepínačov")

        // Mená
        for name in ["film.mkv", "film (upravené).mkv", "film (upravené 2).mkv"] { fm.createFile(atPath: work + "/" + name, contents: Data()) }
        expect(freeRemuxPath(source: work + "/film.mkv") == work + "/film (upravené 3).mkv", "nový súbor sa nepomenuje ako existujúci")
        expect(freeRemuxPath(source: work + "/nový.MKV") == work + "/nový (upravené).mkv", "prvé meno bez čísla, prípona malými")
        expect(partialPath(for: work + "/film (upravené 3).mkv") == work + "/.film (upravené 3).part.mkv", "dočasný súbor je skrytý")
        fm.createFile(atPath: work + "/film.cs.forced.srt", contents: Data())
        let targets = subtitleTargets(source: work + "/film.mkv", tracks: t)
        expect(targets.map { ($0.path as NSString).lastPathComponent } == ["film.cs.forced.2.srt", "film.en.sup", "film.cs.ass"],
               "mená titulkov: jazyk, forced, prípona podľa kodeku, zhoda → .2 (\(targets.map { ($0.path as NSString).lastPathComponent }))")
        expect(extractArguments(source: "/m/f.mkv", targets: [(t[3], "/m/f.cs.srt")]) == ["--gui-mode", "/m/f.mkv", "tracks", "3:/m/f.cs.srt"], "príkaz na vytiahnutie titulkov")
        let twice = subtitleTargets(source: "/m/f.mkv", tracks: [t[3], t[3]], exists: { _ in false })
        expect(twice.count == 2 && twice[0].path != twice[1].path, "dva rovnaké jazyky v jednom behu sa neprepíšu")
        expect(subtitleExtension("S_VOBSUB") == "idx" && subtitleExtension("S_TEXT/WEBVTT") == "vtt" && subtitleExtension("?") == "sub", "prípony kodekov")
        expect(fileSafe("../../x y") == "x" || fileSafe("../../x y") == "xy", "jazyk v mene súboru je očistený (\(fileSafe("../../x y")))")

        // Priebeh
        expect(progress(in: "#GUI#progress 42%") == 42 && progress(in: "#GUI#progress 100%") == 100 && progress(in: "#GUI#progress zz") == nil
               && progress(in: "iný riadok") == nil && progress(in: "#GUI#progress 900%") == 100, "čítanie priebehu")

        // Falošný mkvmerge: úspech, chyba, zrušenie
        func fake(_ name: String, _ body: String) -> String {
            let p = work + "/" + name
            try? ("#!/bin/sh\n" + body + "\n").write(toFile: p, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: p)
            return p
        }
        let source = work + "/zdroj.mkv"
        fm.createFile(atPath: source, contents: Data("original".utf8))
        let ok = fake("ok.sh", "out=$3; echo '#GUI#progress 50%'; echo '#GUI#warning pozor'; echo '#GUI#progress 100%'; printf novy > \"$out\"; exit 1")
        var seen: [Int] = []
        if let made = try? remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: ok, isCancelled: { false }, progress: { seen.append($0) }) {
            expect(made.paths == [work + "/zdroj (upravené).mkv"] && fm.contents(atPath: made.paths[0]) == Data("novy".utf8), "úspech: súbor je vedľa originálu")
            expect(made.warnings == ["pozor"] && seen == [50, 100], "varovania a priebeh sa odovzdajú (\(seen))")
            expect(fm.contents(atPath: source) == Data("original".utf8), "originál sa nezmení")
            expect(!fm.fileExists(atPath: partialPath(for: made.paths[0])), "dočasný súbor po úspechu nezostane")
            expect((try? remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: ok, isCancelled: { false }, progress: { _ in }))?.paths == [work + "/zdroj (upravené 2).mkv"],
                   "druhé uloženie neprepíše prvé")
        } else { failures.append("falošný mkvmerge: úspech zlyhal") }
        let bad = fake("bad.sh", "out=$3; printf cast > \"$out\"; echo '#GUI#error Chyba pri zápise'; exit 2")
        do { _ = try remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: bad, isCancelled: { false }, progress: { _ in }); failures.append("chyba mkvmerge sa musí prejaviť") }
        catch { expect(error.localizedDescription.contains("Chyba pri zápise"), "text chyby sa ukáže (\(error.localizedDescription))") }
        let leftovers = ((try? fm.contentsOfDirectory(atPath: work)) ?? []).filter { $0.contains(".part.") }
        expect(leftovers.isEmpty, "po chybe nezostane nedokončený súbor (\(leftovers))")
        let slow = fake("slow.sh", "out=$3; printf cast > \"$out\"; echo '#GUI#progress 10%'; sleep 30")
        var cancelFlag = false
        let begun = Date()
        do {
            _ = try remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: slow, isCancelled: { cancelFlag }, progress: { _ in cancelFlag = true })
            failures.append("zrušenie sa musí prejaviť")
        } catch is Cancelled {
            expect(Date().timeIntervalSince(begun) < 10, "zrušenie skončí rýchlo")
        } catch { failures.append("zrušenie vrátilo inú chybu: \(error)") }
        expect(((try? fm.contentsOfDirectory(atPath: work)) ?? []).filter { $0.contains(".part.") }.isEmpty, "po zrušení nezostane nedokončený súbor")
        let ext = fake("ext.sh", "shift; shift; shift; for a in \"$@\"; do printf x > \"${a#*:}\"; done; echo '#GUI#progress 100%'; sleep 30")
        cancelFlag = false
        let before = Set((try? fm.contentsOfDirectory(atPath: work)) ?? [])
        do { _ = try extractSubtitles(source: source, tracks: t.filter { $0.kind == .subtitles }, mkvextract: ext, isCancelled: { cancelFlag }, progress: { _ in cancelFlag = true }); failures.append("zrušenie extrakcie") }
        catch is Cancelled {} catch { failures.append("zrušenie extrakcie: \(error)") }
        expect(Set((try? fm.contentsOfDirectory(atPath: work)) ?? []) == before, "po zrušení sa zmažú vytiahnuté titulky")
        let missing = work + "/neexistuje"
        expect((try? remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: missing, isCancelled: { false }, progress: { _ in })) == nil, "chýbajúci program sa ohlási")

        // Skutočný beh (len ak je nainštalovaný mkvmerge a ffmpeg)
        if let mkvmerge = tool("mkvmerge"), let mkvextract = tool("mkvextract"), let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"].first(where: { fm.isExecutableFile(atPath: $0) }) {
            try? "1\n00:00:00,000 --> 00:00:01,000\nAhoj\n\n".write(toFile: work + "/a.srt", atomically: true, encoding: .utf8)
            try? "1\n00:00:00,000 --> 00:00:01,000\nHello\n\n".write(toFile: work + "/b.srt", atomically: true, encoding: .utf8)
            let movie = work + "/real.mkv"
            let args = ["-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=d=2:s=64x64:r=10", "-f", "lavfi", "-i", "sine=d=2", "-f", "lavfi", "-i", "sine=f=800:d=2",
                        "-i", work + "/a.srt", "-i", work + "/b.srt", "-map", "0", "-map", "1", "-map", "2", "-map", "3", "-map", "4",
                        "-c:v", "mpeg4", "-c:a", "aac", "-c:s", "srt", "-metadata:s:a:0", "language=slo", "-metadata:s:a:1", "language=eng",
                        "-metadata:s:s:0", "language=cze", "-metadata:s:s:1", "language=eng", movie]
            if run(tool: ffmpeg, arguments: args).status == 0, let real = try? identify(movie, mkvmerge: mkvmerge) {
                expect(real.tracks.map { $0.kind } == [.video, .audio, .audio, .subtitles, .subtitles], "skutočný súbor: stopy")
                var s = initialSelection(real.tracks)
                s.keep = [0, 2, 3, 4]
                s.defaultAudio = 2
                s.defaultSubtitles = 4
                if let made = try? remux(source: movie, tracks: real.tracks, selection: s, mkvmerge: mkvmerge, isCancelled: { false }, progress: { _ in }),
                   let out = try? identify(made.paths[0], mkvmerge: mkvmerge) {
                    expect(out.tracks.map { $0.kind } == [.video, .audio, .subtitles, .subtitles] && out.tracks[1].language == "en", "skutočný beh: zvuk 1 zahodený, jazyky ostali")
                    expect(out.tracks[1].isDefault && out.tracks[3].isDefault && !out.tracks[2].isDefault, "skutočný beh: predvolené príznaky")
                } else { failures.append("skutočný beh: uloženie nového súboru zlyhalo") }
                if let made = try? extractSubtitles(source: movie, tracks: real.tracks.filter { $0.kind == .subtitles }, mkvextract: mkvextract, isCancelled: { false }, progress: { _ in }) {
                    expect(made.paths.map { ($0 as NSString).lastPathComponent } == ["real.cs.srt", "real.en.srt"] && (try? String(contentsOfFile: made.paths[0], encoding: .utf8))?.contains("Ahoj") == true,
                           "skutočný beh: titulky zvlášť")
                } else { failures.append("skutočný beh: vytiahnutie titulkov zlyhalo") }
            } else { failures.append("skutočný beh: ffmpeg nevyrobil skúšobný súbor") }
        }
        return failures
    }
}
