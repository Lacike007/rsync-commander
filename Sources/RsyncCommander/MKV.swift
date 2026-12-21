// Zvukové stopy a titulky v MKV: zoznam stôp (`mkvmerge -J`), nový súbor bez vybraných stôp (`mkvmerge`) a titulky
// zvlášť (`mkvextract`). MKVToolNix (GPL) appka nepribaľuje – len ho volá, keď je nainštalovaný. Tento súbor je jadro bez okien:
// parsovanie, zostavenie príkazov, pomenovanie a spustenie s priebehom. Rovnaké správanie má linux/rsync_commander.py.
// Len macOS: v Linuxe a vo Windowse robí to isté linux/rsc_mkv.py (renamex_np je len v Darwine).
#if canImport(AppKit)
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

    /// Kategórie, ktoré sa z textu z cudzieho súboru zahodia (rovnako ako `unicodedata.category(ch)[0] == "C"` v Pythone).
    private static func isInvisible(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .control, .format, .privateUse, .unassigned, .surrogate: return true
        default: return false
        }
    }

    /// Text z cudzieho súboru na zobrazenie: bez riadiacich, formátovacích (aj smerových) a nepriradených znakov, medzery
    /// zlúčené, najviac `limit` znakov Unicode (nie grafémových zhlukov – tisíc spojovacích znakov by inak prešlo ako jeden).
    /// Číta sa len po prvý prebytočný znak, nie celý (možno obrovský) text.
    static func clean(_ text: String, limit: Int = 200) -> String {
        var out = String.UnicodeScalarView()
        var count = 0
        var pendingSpace = false
        var truncated = false
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if v == 0x20 || v == 0x09 || v == 0x0A || v == 0x0D || v == 0x2028 || v == 0x2029 {
                pendingSpace = count > 0
                continue
            }
            if isInvisible(scalar) { continue }
            if count + (pendingSpace ? 2 : 1) > limit { truncated = true; break }
            if pendingSpace { out.append(" "); count += 1; pendingSpace = false }
            out.append(scalar)
            count += 1
        }
        return String(out) + (truncated ? "…" : "")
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
        // JSONSerialization dáva true/false ako NSNumber, ktoré sa dá prečítať ako 1/0 – logická hodnota nie je číslo.
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let d = number.doubleValue
        guard d.isFinite, d >= 0, d < 1e9, d == d.rounded() else { return nil }
        return Int(d)
    }

    /// Najviac toľko stôp sa prijme (viac je podozrivý alebo poškodený súbor).
    static let maxTracks = 500
    static let containerTypes: Set<String> = ["Matroska", "WebM"]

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
        guard let type = container?["type"] as? String, containerTypes.contains(type) else {
            throw Failure(message: L("Súbor nie je Matroska ani WebM."))
        }
        let rawTracks = (root["tracks"] as? [Any]) ?? []
        if rawTracks.count > maxTracks { throw Failure(message: L("Súbor má priveľa stôp.")) }
        var tracks: [Track] = []
        var seen = Set<Int>()
        for raw in rawTracks {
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
        if let own = ToolPaths.customForName(name) { return own }   // vlastná cesta z Pomocných nástrojov (len keď prešla kontrolou)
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
    static func freeRemuxPath(source: String, label base: String = "upravené") -> String {
        let folder = (source as NSString).deletingLastPathComponent
        let ext = (source as NSString).pathExtension.lowercased()
        let stem = ((source as NSString).lastPathComponent as NSString).deletingPathExtension
        let fm = FileManager.default
        var n = 1
        while true {
            let label = n == 1 ? base : "\(base) \(n)"
            let candidate = (folder as NSString).appendingPathComponent("\(stem) (\(label)).\(ext)")
            if (try? fm.attributesOfItem(atPath: candidate)) == nil && candidate != source { return candidate }
            n += 1
        }
    }

    /// Existuje v priečinku čokoľvek s týmto menom? Aj symbolický odkaz (aj visiaci) sa počíta (lstat, nenasleduje odkazy).
    static func entryExists(_ path: String) -> Bool {
        var st = stat()
        return lstat(path, &st) == 0
    }

    /// Súkromný (0700) pracovný priečinok v cieľovom priečinku (ten istý zväzok). Nástroje píšu len do neho, nikdy priamo na
    /// odhadnuteľné meno vedľa filmu – tam môže ležať cudzí symbolický odkaz.
    static func makeWorkDir(in folder: String) throws -> String {
        var template = Array(((folder as NSString).appendingPathComponent(".rsc-mkv-XXXXXX")).utf8CString)
        guard mkdtemp(&template) != nil else {
            throw Failure(message: L("Nepodarilo sa vytvoriť dočasný priečinok: \(String(cString: strerror(errno)))"))
        }
        let dir = String(cString: template)
        // Značka „toto je pracovný priečinok appky“: čistenie zmaže len priečinky, ktoré ju majú (súborový systém bez
        // vlastníkov – FAT, exFAT, SMB – kontrolu vlastníka nahradiť nevie).
        let fd = open(dir + "/" + workMarker, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o600)
        if fd >= 0 {
            let text = Array("rsc-mkv \(UUID().uuidString)\n".utf8)
            _ = text.withUnsafeBufferPointer { write(fd, $0.baseAddress, $0.count) }
            close(fd)
        }
        return dir
    }

    static let workMarker = ".rsc-mkv-work"
    static let workKeep = ".keep"
    /// Čo v pracovnom priečinku nástroje vytvárajú (výstup, súbory titulkov); čokoľvek iné čistenie nechá na pokoji.
    static let workFileExtensions: Set<String> = ["mkv", "mka", "mks", "webm", "srt", "ass", "ssa", "vtt", "sup", "idx", "sub", "textst"]

    /// Pracovný priečinok s cudzím obsahom (hotový film) sa už nikdy nezmaže automaticky: značka preč, `.keep` dnu a, ak sa
    /// dá, priečinok dostane viditeľné meno vedľa filmu (bez prepísania). Vráti jeho výslednú cestu.
    static func keepWorkDir(_ work: String, source: String) -> String {
        unlink(work + "/" + workMarker)
        let fd = open(work + "/" + workKeep, O_CREAT | O_WRONLY | O_NOFOLLOW, 0o600)
        if fd >= 0 { close(fd) }
        let folder = (source as NSString).deletingLastPathComponent
        let stem = ((source as NSString).lastPathComponent as NSString).deletingPathExtension
        for n in 1..<100 {
            let candidate = (folder as NSString).appendingPathComponent("\(stem) – nedokončené uloženie (rsc)" + (n == 1 ? "" : " \(n)"))
            if renamex_np(work, candidate, UInt32(RENAME_EXCL)) == 0 { return candidate }
            if errno != EEXIST { break }
        }
        return work
    }

    /// Skúšobný zásah: nahradí `renamex_np(RENAME_EXCL)` (vráti 0 alebo errno), aby sa dal vyskúšať postup pre súborové
    /// systémy bez podpory (SMB, NFS, FAT, exFAT).
    nonisolated(unsafe) static var exclusiveRename: ((String, String) -> Int32)?
    nonisolated(unsafe) static var hardLink: ((String, String) -> Int32)?

    /// Premenovanie bez prepísania a bez nasledovania odkazu na cieli. true = hotovo, false = meno je obsadené.
    /// Postup: renamex_np(RENAME_EXCL); ak ho súborový systém nepozná (ENOTSUP/EINVAL), tvrdý odkaz + zmazanie zdroja
    /// (EEXIST = obsadené); ak ani ten nejde, zabratie mena prázdnym súborom (O_CREAT|O_EXCL) a premenovanie naň.
    static func moveNoReplace(_ from: String, _ to: String) throws -> Bool {
        let rc: Int32
        if let hook = exclusiveRename { rc = hook(from, to) }
        else { rc = renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 ? 0 : errno }
        if rc == 0 { return true }
        if rc == EEXIST { return false }
        guard rc == ENOTSUP || rc == EINVAL else { throw Failure(message: String(cString: strerror(rc))) }
        let linked: Int32 = hardLink.map { $0(from, to) } ?? (link(from, to) == 0 ? 0 : errno)
        if linked == 0 {
            unlink(from)
            return true
        }
        if linked == EEXIST { return false }
        // Bez tvrdých odkazov: najprv sa meno zaberie, až potom sa naň premenuje (nikdy kontrola a premenovanie).
        let fd = open(to, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        if fd < 0 {
            if errno == EEXIST { return false }
            throw Failure(message: String(cString: strerror(errno)))
        }
        close(fd)
        if rename(from, to) != 0 {
            let err = errno
            unlink(to)
            throw Failure(message: String(cString: strerror(err)))
        }
        return true
    }

    /// Zabudnuté pracovné priečinky `.rsc-mkv-*` (po páde appky) v `folder`. Zmaže len skutočný priečinok (lstat, nie odkaz),
    /// ktorý má našu značku, nemá `.keep`, je starší ako `maxAge` a obsahuje len súbory, aké vytvárajú naše nástroje
    /// (obyčajné súbory so známou príponou). Čokoľvek iné sa nechá. Maže sa súbor po súbore (unlink, rmdir) bez
    /// nasledovania odkazov, nikdy rekurzívne. Vráti zmazané cesty.
    @discardableResult
    static func sweepStale(in folder: String, maxAge: TimeInterval = 86_400, now: Date = Date()) -> [String] {
        var removed: [String] = []
        let pfd = open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard pfd >= 0 else { return removed }
        defer { close(pfd) }
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] where name.hasPrefix(".rsc-mkv-") && !name.contains("/") {
            if sweepOne(parent: pfd, name: name, maxAge: maxAge, now: now) { removed.append((folder as NSString).appendingPathComponent(name)) }
        }
        return removed
    }

    /// Jeden kandidát, všetko cez deskriptory (openat s O_NOFOLLOW), takže výmena priečinka za odkaz po kontrole nič nezmení.
    static func sweepOne(parent pfd: Int32, name: String, maxAge: TimeInterval, now: Date) -> Bool {
        let dfd = openat(pfd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dfd >= 0 else { return false }
        defer { close(dfd) }
        var st = stat()
        guard fstat(dfd, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR, st.st_uid == getuid(),
              now.timeIntervalSince(Date(timeIntervalSince1970: TimeInterval(st.st_mtimespec.tv_sec))) >= maxAge else { return false }
        let dupFd = dup(dfd)
        guard dupFd >= 0, let dir = fdopendir(dupFd) else { if dupFd >= 0 { close(dupFd) }; return false }
        var entries: [String] = []
        while let ent = readdir(dir) {
            let n = withUnsafePointer(to: &ent.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { String(cString: $0) } }
            if n == "." || n == ".." { continue }
            entries.append(n)
        }
        closedir(dir)
        guard entries.contains(workMarker), !entries.contains(workKeep) else { return false }
        // Živá práca sa pozná podľa najnovšej zmeny priečinka AJ jeho súborov (mkvmerge dopisuje do výstupu celé hodiny, kým
        // mtime priečinka ostáva z jeho vzniku).
        var newest = TimeInterval(st.st_mtimespec.tv_sec)
        for entry in entries {
            var es = stat()
            guard fstatat(dfd, entry, &es, AT_SYMLINK_NOFOLLOW) == 0, (es.st_mode & S_IFMT) == S_IFREG else { return false }
            newest = max(newest, TimeInterval(es.st_mtimespec.tv_sec))
            if entry == workMarker {
                let mfd = openat(dfd, entry, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
                guard mfd >= 0 else { return false }
                defer { close(mfd) }
                var ms = stat()
                guard fstat(mfd, &ms) == 0, (ms.st_mode & S_IFMT) == S_IFREG else { return false }
                var head = [UInt8](repeating: 0, count: 64)
                let n = read(mfd, &head, 64)
                guard n > 0, String(decoding: head[0..<n], as: UTF8.self).hasPrefix("rsc-mkv ") else { return false }
            } else if !workFileExtensions.contains((entry as NSString).pathExtension.lowercased()) { return false }
        }
        guard now.timeIntervalSince(Date(timeIntervalSince1970: newest)) >= maxAge else { return false }
        for entry in entries where entry != workMarker { unlinkat(dfd, entry, 0) }
        unlinkat(dfd, workMarker, 0)
        return unlinkat(pfd, name, AT_REMOVEDIR) == 0
    }

    /// Súbor z pracovného priečinka na konečné meno; obsadené meno → „názov.2.prípona“, 3, … Vráti výslednú cestu.
    /// `companion` = prípona druhého súboru dvojice (VobSub: `.idx` + `.sub`): voľné musia byť OBE mená, inak sa skúša ďalšie číslo.
    static func publishNumbered(_ tmp: String, as path: String, companion: String? = nil) throws -> String {
        let ns = path as NSString
        let base = ns.deletingPathExtension, ext = ns.pathExtension
        for n in 1..<1000 {
            let target = n == 1 ? path : "\(base).\(n)" + (ext.isEmpty ? "" : "." + ext)
            if entryExists(target) { continue }
            if let companion, entryExists((target as NSString).deletingPathExtension + "." + companion) { continue }
            if try moveNoReplace(tmp, target) { return target }
        }
        throw Failure(message: L("Hotový súbor sa nepodarilo uložiť."))
    }

    /// Dvojica VobSub (.idx + .sub) na konečné mená: najprv sa uloží .sub a až potom .idx, takže pri neúspechu nezostane
    /// osirotený .idx. Keď sa .idx uložiť nepodarí, vráti sa späť len .sub, ktorý práve uložilo toto volanie (nič iné sa
    /// nemaže). Obsadené mená → ďalšie číslo. Vráti konečnú cestu .idx; .sub je vedľa nej.
    static func publishPair(idx tmpIdx: String, sub tmpSub: String, as path: String) throws -> String {
        let ns = path as NSString
        let base = ns.deletingPathExtension, ext = ns.pathExtension
        for n in 1..<1000 {
            let target = n == 1 ? path : "\(base).\(n)" + (ext.isEmpty ? "" : "." + ext)
            let subTarget = (target as NSString).deletingPathExtension + ".sub"
            if entryExists(target) || entryExists(subTarget) { continue }
            guard try moveNoReplace(tmpSub, subTarget) else { continue }
            do {
                if try moveNoReplace(tmpIdx, target) { return target }
            } catch {
                _ = try? moveNoReplace(subTarget, tmpSub)   // len vlastný práve uložený súbor
                throw error
            }
            _ = try? moveNoReplace(subTarget, tmpSub)       // .idx obsadil niekto iný: skúsi sa ďalšie číslo
        }
        throw Failure(message: L("Hotový súbor sa nepodarilo uložiť."))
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
    static func subtitleTargets(source: String, tracks: [Track], exists: (String) -> Bool = { MKV.entryExists($0) }) -> [(track: Track, path: String)] {
        let folder = (source as NSString).deletingLastPathComponent
        let stem = ((source as NSString).lastPathComponent as NSString).deletingPathExtension
        var used = Set<String>()
        var result: [(Track, String)] = []
        for track in tracks where track.kind == .subtitles {
            let base = "\(stem).\(fileSafe(track.language))" + (track.isForced ? ".forced" : "")
            let ext = subtitleExtension(track.codecID)
            var n = 1
            var path: String
            var companion: String?   // VobSub: .idx + .sub; aj .sub patrí tejto stope
            repeat {
                path = (folder as NSString).appendingPathComponent(base + (n == 1 ? "" : ".\(n)") + "." + ext)
                companion = ext == "idx" ? String(path.dropLast(3)) + "sub" : nil
                n += 1
            } while used.contains(path.lowercased()) || exists(path) || (companion.map { used.contains($0.lowercased()) || exists($0) } ?? false)
            used.insert(path.lowercased())
            if let companion { used.insert(companion.lowercased()) }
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
        return Int(max(0, min(100, number)))   // najprv obmedziť: Int(1e30) by zhodilo appku
    }

    struct RunResult {
        var status: Int32 = 0
        var cancelled = false
        var warnings: [String] = []
        var errors: [String] = []
        var output = ""
    }

    /// Spustí nástroj bez shellu (posix_spawn, vlastná relácia a skupina procesov) a číta výstup po riadkoch
    /// (`#GUI#progress`, `#GUI#warning`, `#GUI#error`). Zrušenie či časový limit: SIGTERM celej skupine, po 3 s SIGKILL;
    /// po skončení sa zabijú aj zvyšky skupiny. Blokuje volajúce vlákno – volať mimo hlavného.
    static func run(tool: String, arguments: [String], capture: Bool = false, timeout: TimeInterval? = nil,
                    isCancelled: @escaping () -> Bool = { false }, progress report: ((Int) -> Void)? = nil) -> RunResult {
        var result = RunResult()
        var fds: [Int32] = [0, 0]
        guard pipe(&fds) == 0 else { result.status = 127; result.errors = [String(cString: strerror(errno))]; return result }
        var actions: posix_spawn_file_actions_t? = nil
        posix_spawn_file_actions_init(&actions)
        posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        posix_spawn_file_actions_adddup2(&actions, fds[1], 1)
        if capture { posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0) }
        else { posix_spawn_file_actions_adddup2(&actions, fds[1], 2) }
        var attr: posix_spawnattr_t? = nil
        posix_spawnattr_init(&attr)
        posix_spawnattr_setflags(&attr, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF))
        var emptyMask = sigset_t(), allSignals = sigset_t()
        sigemptyset(&emptyMask); sigfillset(&allSignals)
        posix_spawnattr_setsigmask(&attr, &emptyMask)
        posix_spawnattr_setsigdefault(&attr, &allSignals)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attr) }
        var argv: [UnsafeMutablePointer<CChar>?] = ([tool] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var pid: pid_t = 0
        let spawned = posix_spawn(&pid, tool, &actions, &attr, argv, environ)
        close(fds[1])
        guard spawned == 0 else {
            close(fds[0])
            result.status = 127
            result.errors = [String(cString: strerror(spawned))]
            return result
        }
        let started = Date()
        let lock = NSLock()
        var killedByUs = false
        var exited = false
        func signalGroup(_ sig: Int32) {
            lock.lock(); defer { lock.unlock() }
            if !exited { kill(-pid, sig) }   // pid je vedúci vlastnej skupiny (POSIX_SPAWN_SETSID)
        }
        let watcher = DispatchQueue(label: "rsc.mkv.watch")
        watcher.async {
            var terminatedAt: Date?
            while true {
                lock.lock(); let done = exited; lock.unlock()
                if done { return }
                if terminatedAt == nil, isCancelled() || (timeout.map { Date().timeIntervalSince(started) > $0 } ?? false) {
                    lock.lock(); killedByUs = true; lock.unlock()
                    signalGroup(SIGTERM)
                    terminatedAt = Date()
                } else if let at = terminatedAt, Date().timeIntervalSince(at) > 3 {
                    signalGroup(SIGKILL)
                    terminatedAt = Date()
                }
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
        _ = fcntl(fds[0], F_SETFL, fcntl(fds[0], F_GETFL) | O_NONBLOCK)
        var buffer = Data()
        func handle(_ line: String) {
            if capture { return }
            if let percent = progress(in: line) { report?(percent) }
            else if line.hasPrefix("#GUI#warning") { result.warnings.append(clean(String(line.dropFirst("#GUI#warning".count)))) }
            else if line.hasPrefix("#GUI#error") { result.errors.append(clean(String(line.dropFirst("#GUI#error".count)))) }
            else if line.hasPrefix("Error:") { result.errors.append(clean(line)) }
        }
        var captured = Data()
        var chunk = [UInt8](repeating: 0, count: 65536)
        var exitedAt: Date?
        var groupKilled = false
        readLoop: while true {
            // Skončenie vedúceho procesu sa zistí bez zberu (zombie drží pid), aby kill(-pid) nezasiahol cudziu skupinu.
            if exitedAt == nil {
                var info = siginfo_t()
                if waitid(P_PID, id_t(pid), &info, WEXITED | WNOWAIT | WNOHANG) == 0, info.si_pid == pid {
                    exitedAt = Date()
                    kill(-pid, SIGKILL); groupKilled = true   // zvyšky skupiny držiace rúru
                }
            }
            if let exitedAt, Date().timeIntervalSince(exitedAt) > 2 { break }   // krátka lehota na dočítanie, nie večné čakanie na EOF
            var pfd = pollfd(fd: fds[0], events: Int16(POLLIN), revents: 0)
            if poll(&pfd, 1, 50) <= 0 { continue }
            while true {
                let n = read(fds[0], &chunk, chunk.count)
                if n > 0 {
                    if capture {
                        if captured.count < 64_000_000 { captured.append(contentsOf: chunk[0..<n]) }
                        continue
                    }
                    buffer.append(contentsOf: chunk[0..<n])
                    while let index = buffer.firstIndex(where: { $0 == 10 || $0 == 13 }) {
                        handle(String(decoding: buffer[buffer.startIndex..<index], as: UTF8.self))
                        buffer.removeSubrange(buffer.startIndex...index)
                    }
                    if buffer.count > 1_000_000 { buffer.removeAll() }
                } else if n == 0 { break readLoop }
                else if errno == EINTR { continue }
                else if errno == EAGAIN { break }
                else { break readLoop }
            }
        }
        close(fds[0])
        if !buffer.isEmpty { handle(String(decoding: buffer, as: UTF8.self)) }
        var raw: Int32 = 0
        // Skupina sa zabije PRED zberom vedúceho (kým zombie drží pid); potom sa už s pid nepracuje.
        lock.lock(); if !groupKilled { kill(-pid, SIGKILL) }; exited = true; lock.unlock()
        while waitpid(pid, &raw, 0) < 0 && errno == EINTR {}
        lock.lock(); let killed = killedByUs; lock.unlock()
        let signalNumber = raw & 0x7f
        result.status = signalNumber == 0 ? (raw >> 8) & 0xff : 128 + signalNumber
        result.cancelled = killed && isCancelled()
        if capture { result.output = String(decoding: captured, as: UTF8.self) }
        if killed && !result.cancelled { result.errors.append("timeout") }
        return result
    }

    /// Zoznam stôp súboru (mkvmerge -J). Beží mimo hlavného vlákna.
    static func identify(_ path: String, mkvmerge: String) throws -> Info {
        sweepStale(in: (path as NSString).deletingLastPathComponent)   // po páde appky zabudnuté pracovné priečinky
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

    /// Práva nového súboru podľa zdroja (len čítanie a zápis, bez x a bez setuid): nástroj ich inak určí podľa umask. Na FAT,
    /// exFAT a sieťových zväzkoch chmod nemusí ísť – to nie je chyba.
    static func matchMode(of source: String, to path: String) {
        var info = stat()
        guard stat(source, &info) == 0 else { return }
        _ = chmod(path, info.st_mode & 0o666)
    }

    static func fileSize(_ path: String) -> Int64 {
        var info = stat()
        return stat(path, &info) == 0 ? Int64(info.st_size) : 0
    }

    private static func sizeText(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    /// Odmietnutie pre miesto. Nový súbor je pri ponechaní všetkých stôp len o pár desatín percenta iný než zdroj, takže menej
    /// než 99 % zdroja sa tam určite nezmestí. Keď sa stopy odstraňujú, veľkosť sa vopred nedá odhadnúť (výstup môže byť oveľa
    /// menší), preto sa odmietne len pri takmer plnom disku; inak rozhodne skutočný zápis (`noSpace`).
    static func spaceRefused(sourceSize: Int64, free: Int64, dropping: Bool) -> Bool {
        if dropping { return free < 16 << 20 }
        return sourceSize > 0 && free < sourceSize - sourceSize / 100
    }

    /// Nástroj skončil chybou, pretože sa minulo miesto (text chyby alebo takmer plný zväzok): zrozumiteľná správa.
    static func noSpace(_ r: RunResult, folder: String) -> Failure? {
        let text = (r.errors + r.warnings).joined(separator: " ").lowercased()
        let full = text.contains("no space left") || text.contains(String(cString: strerror(ENOSPC)).lowercased())
            || (RemoteFree.usableFree(at: folder).map { $0 < 1 << 20 } ?? false)
        return full ? Failure(message: L("Na disku sa minulo miesto, nový súbor sa nepodarilo dokončiť. Nedokončený súbor sa zmazal.")) : nil
    }

    private static func failure(_ r: RunResult, tool: String) -> Failure {
        let detail = r.errors.first ?? ""
        return Failure(message: L("\(tool) skončil s chybou \(Int(r.status))") + (detail.isEmpty ? "" : ": " + detail))
    }

    /// Hotový súbor sa nepodarilo uložiť pod konečným menom z iného dôvodu než „meno je obsadené“: nikdy sa nezmaže. Pokúsi sa
    /// ho dať na viditeľné meno vedľa filmu („… (upravené – nedokončené uloženie).mkv“); ak ani to nejde, ostane pracovný
    /// priečinok a ohlási sa jeho cesta. Vráti text chyby pre používateľa; `keepWork` povie, že pracovný priečinok sa nemaže.
    static func rescueFinished(_ partial: String, source: String, reason: String) -> (message: String, keepWork: Bool) {
        for _ in 0..<50 {
            let rescue = freeRemuxPath(source: source, label: "upravené – nedokončené uloženie")
            if let moved = try? moveNoReplace(partial, rescue) {
                if moved { return (L("Hotový súbor sa nepodarilo uložiť: \(reason). Ostal ako „\(rescue)“."), false) }
                continue
            }
            break
        }
        let work = keepWorkDir((partial as NSString).deletingLastPathComponent, source: source)
        return (L("Hotový súbor sa nepodarilo uložiť: \(reason). Ostal v priečinku „\(work)“."), true)
    }

    /// Uloží nový súbor bez nevybraných stôp vedľa originálu. Pri zrušení či chybe zmaže nedokončený súbor; hotový súbor,
    /// ktorý sa len nepodarilo uložiť, nezmaže nikdy.
    static func remux(source: String, tracks: [Track], selection: Selection, mkvmerge: String,
                      isCancelled: @escaping () -> Bool, progress: @escaping (Int) -> Void) throws -> Made {
        let fm = FileManager.default
        var target = freeRemuxPath(source: source)
        let folder = (target as NSString).deletingLastPathComponent
        // Miesto: odmietne sa len keď je voľné miesto spoľahlivo známe a nový súbor sa tam určite nezmestí.
        let dropping = tracks.contains { $0.kind != .other && !selection.keep.contains($0.id) }
        let sourceSize = fileSize(source)
        if let free = RemoteFree.usableFree(at: folder), spaceRefused(sourceSize: sourceSize, free: free, dropping: dropping) {
            throw Failure(message: L("Na disku nie je dosť voľného miesta pre nový súbor „\((source as NSString).lastPathComponent)“ (treba asi \(sizeText(dropping ? 16 << 20 : sourceSize - sourceSize / 100)), voľné je \(sizeText(free)))."))
        }
        let work = try makeWorkDir(in: folder)
        var keepWork = false
        defer { if !keepWork { try? fm.removeItem(atPath: work) } }
        let partial = (work as NSString).appendingPathComponent("out." + (target as NSString).pathExtension)
        let r = run(tool: mkvmerge, arguments: remuxArguments(source: source, output: partial, tracks: tracks, selection: selection),
                    isCancelled: isCancelled, progress: progress)
        if r.cancelled { throw Cancelled() }
        guard r.status == 0 || r.status == 1 else { throw noSpace(r, folder: folder) ?? failure(r, tool: "mkvmerge") }
        if isCancelled() { throw Cancelled() }
        // Hotový výstup musí existovať (inak by sa „zachraňoval“ neexistujúci súbor).
        var made = stat()
        guard lstat(partial, &made) == 0 else { throw Failure(message: L("mkvmerge nevytvoril výstupný súbor.")) }
        matchMode(of: source, to: partial)
        // Premenovanie neprepíše nič (ani odkaz); ak medzitým vznikol rovnaký názov, vezme sa ďalší voľný.
        for _ in 0..<50 {
            do {
                if try moveNoReplace(partial, target) { return Made(paths: [target], warnings: r.warnings) }
                target = freeRemuxPath(source: source)
            } catch {
                let rescued = rescueFinished(partial, source: source, reason: error.localizedDescription)
                keepWork = rescued.keepWork
                throw Failure(message: rescued.message)
            }
        }
        throw Failure(message: L("Hotový súbor sa nepodarilo uložiť."))
    }

    /// Vytiahne vybrané titulky do súborov vedľa filmu. Pri zrušení či chybe zmaže súbory, ktoré vznikli.
    static func extractSubtitles(source: String, tracks: [Track], mkvextract: String,
                                 isCancelled: @escaping () -> Bool, progress: @escaping (Int) -> Void) throws -> Made {
        let targets = subtitleTargets(source: source, tracks: tracks)
        guard !targets.isEmpty else { throw Failure(message: L("Nie sú vybrané žiadne titulky.")) }
        let fm = FileManager.default
        let work = try makeWorkDir(in: (source as NSString).deletingLastPathComponent)
        var keepWork = false
        defer { if !keepWork { try? fm.removeItem(atPath: work) } }
        let tmpTargets = targets.map { (track: $0.track, path: (work as NSString).appendingPathComponent(($0.path as NSString).lastPathComponent)) }
        let r = run(tool: mkvextract, arguments: extractArguments(source: source, targets: tmpTargets), isCancelled: isCancelled, progress: progress)
        if r.cancelled { throw Cancelled() }
        guard r.status == 0 || r.status == 1 else { throw noSpace(r, folder: (source as NSString).deletingLastPathComponent) ?? failure(r, tool: "mkvextract") }
        if isCancelled() { throw Cancelled() }
        for tmp in tmpTargets {
            matchMode(of: source, to: tmp.path)
            if tmp.path.hasSuffix(".idx") { matchMode(of: source, to: String(tmp.path.dropLast(3)) + "sub") }
        }
        var published: [String] = []
        do {
            for (tmp, t) in zip(tmpTargets, targets) {
                guard fm.fileExists(atPath: tmp.path) else { throw Failure(message: L("mkvextract nevytvoril súbor titulkov.")) }
                let tmpSub = String(tmp.path.dropLast(3)) + "sub"
                let pair = t.path.hasSuffix(".idx") && fm.fileExists(atPath: tmpSub)   // VobSub: .idx + .sub
                if pair {
                    let final = try publishPair(idx: tmp.path, sub: tmpSub, as: t.path)
                    published.append(final)
                    published.append(String(final.dropLast(3)) + "sub")
                } else {
                    published.append(try publishNumbered(tmp.path, as: t.path))
                }
            }
        } catch {
            // Chyba pri ukladaní (aj obsadené meno druhého súboru dvojice): nič sa nemaže, hotové súbory ostanú tam, kde
            // sú, a zvyšok v pracovnom priečinku.
            keepWork = true
            let kept = keepWorkDir(work, source: source)
            throw Failure(message: L("Hotový súbor sa nepodarilo uložiť: \(error.localizedDescription). Ostal v priečinku „\(kept)“."))
        }
        return Made(paths: published, warnings: r.warnings)
    }
}

// MARK: - Viac filmov naraz

/// Výber sa robí podľa JAZYKA (rovnaký pre všetky filmy): čo ponechať zo zvuku a titulkov, predvolený jazyk zvuku, či ponechať
/// video a či uložiť titulky aj zvlášť. Čisté funkcie `batchLanguages` a `batchPlan` nerobia žiadny vstup/výstup;
/// `runBatch` ich použije na každý film a robí to isté ako okno jedného filmu (`remux`, `extractSubtitles`).
extension MKV {
    struct BatchOptions: Equatable {
        var audio: Set<String>
        var subtitles: Set<String>
        var defaultAudio: String?
        var keepVideo = true
        var extractSubtitles = false
    }

    struct LanguageCount: Equatable {
        let language: String
        let films: Int
    }

    /// Zjednotenie jazykov zo všetkých filmov; počet = v koľkých filmoch je aspoň jedna stopa toho jazyka. Viac filmov skôr, potom podľa kódu.
    static func batchLanguages(_ films: [[Track]]) -> (audio: [LanguageCount], subtitles: [LanguageCount]) {
        func counts(_ kind: Kind) -> [LanguageCount] {
            var table: [String: Int] = [:]
            for tracks in films {
                for language in Set(tracks.filter { $0.kind == kind }.map { $0.language }) { table[language, default: 0] += 1 }
            }
            return table.map { LanguageCount(language: $0.key, films: $0.value) }
                .sorted { $0.films != $1.films ? $0.films > $1.films : $0.language < $1.language }
        }
        return (counts(.audio), counts(.subtitles))
    }

    struct BatchPlan {
        var selection: Selection
        /// Neprázdne = film sa nespracuje (žiadny zvuk by neostal, alebo by neostalo nič).
        var skip: String?
        /// Niečo sa odstráni alebo zmení predvolená stopa; inak nový súbor nemá zmysel.
        var changes: Bool
    }

    /// Čo z jedného filmu ponechať. Predvolený zvuk: stopa jazyka `defaultAudio` (viac stôp: tá, čo bola predvolená v súbore,
    /// inak prvá); taký jazyk film nemá → pôvodná predvolená, ak ostáva, inak prvá ponechaná. Predvolené titulky ostanú, len keď ostávajú.
    static func batchPlan(_ tracks: [Track], options: BatchOptions) -> BatchPlan {
        var keep = Set<Int>()
        for track in tracks {
            switch track.kind {
            case .video where options.keepVideo: keep.insert(track.id)
            case .audio where options.audio.contains(track.language): keep.insert(track.id)
            case .subtitles where options.subtitles.contains(track.language): keep.insert(track.id)
            default: break
            }
        }
        let keptAudio = tracks.filter { $0.kind == .audio && keep.contains($0.id) }
        if tracks.contains(where: { $0.kind == .audio }) && keptAudio.isEmpty {
            return BatchPlan(selection: Selection(keep: keep, defaultAudio: nil, defaultSubtitles: nil), skip: L("by neostala žiadna zvuková stopa"), changes: false)
        }
        if keep.isEmpty {
            return BatchPlan(selection: Selection(keep: keep, defaultAudio: nil, defaultSubtitles: nil), skip: L("nič by neostalo"), changes: false)
        }
        var defaultAudio: Int?
        if !keptAudio.isEmpty {
            let pool = keptAudio.filter { options.defaultAudio != nil && $0.language == options.defaultAudio }
            defaultAudio = (pool.first { $0.isDefault } ?? pool.first ?? keptAudio.first { $0.isDefault } ?? keptAudio.first)?.id
        }
        let defaultSubtitles = tracks.first { $0.kind == .subtitles && keep.contains($0.id) && $0.isDefault }?.id
        let dropped = tracks.contains { $0.kind != .other && !keep.contains($0.id) }
        let flagsChanged = tracks.contains { track in
            (track.kind == .audio || track.kind == .subtitles) && keep.contains(track.id)
                && track.isDefault != (track.id == defaultAudio || track.id == defaultSubtitles)
        }
        return BatchPlan(selection: Selection(keep: keep, defaultAudio: defaultAudio, defaultSubtitles: defaultSubtitles),
                         skip: nil, changes: dropped || flagsChanged)
    }

    struct BatchItem {
        enum Status { case done, skipped, failed, cancelled }
        let file: String
        var status: Status
        var paths: [String] = []
        var reason = ""
    }

    struct BatchResult {
        var items: [BatchItem] = []
        var warnings: [String] = []
        var cancelled = false
        var paths: [String] { items.flatMap { $0.paths } }
        func count(_ status: BatchItem.Status) -> Int { items.filter { $0.status == status }.count }
    }

    /// Spracuje filmy jeden po druhom. `progress(percent, label)`: celkový priebeh a „n/m: názov“. Zrušenie zastaví aktuálny film
    /// (nedokončený súbor sa zmaže) aj zvyšné; hotové ostanú.
    static func runBatch(files: [String], options: BatchOptions, mkvmerge: String, mkvextract: String,
                         isCancelled: @escaping () -> Bool, progress: @escaping (Int, String) -> Void) -> BatchResult {
        var result = BatchResult()
        let total = files.count
        for (index, file) in files.enumerated() {
            let label = "\(index + 1)/\(total): \((file as NSString).lastPathComponent)"
            func report(_ percent: Int, _ low: Int = 0, _ high: Int = 100) {
                progress((index * 100 + low + (high - low) * percent / 100) / total, label)
            }
            if isCancelled() {
                result.cancelled = true
                result.items.append(BatchItem(file: file, status: .cancelled))
                continue
            }
            report(0)
            let tracks: [Track]
            do { tracks = try identify(file, mkvmerge: mkvmerge).tracks } catch {
                if isCancelled() { result.cancelled = true; result.items.append(BatchItem(file: file, status: .cancelled)) }
                else { result.items.append(BatchItem(file: file, status: .failed, reason: error.localizedDescription)) }
                continue
            }
            let plan = batchPlan(tracks, options: options)
            let subtitleTracks = options.extractSubtitles ? tracks.filter { $0.kind == .subtitles && plan.selection.keep.contains($0.id) } : []
            if let skip = plan.skip ?? ((!plan.changes && subtitleTracks.isEmpty) ? L("nič sa neodstráni") : nil) {
                result.items.append(BatchItem(file: file, status: .skipped, reason: skip))
                continue
            }
            var item = BatchItem(file: file, status: .done)
            let middle = plan.changes && !subtitleTracks.isEmpty ? 90 : 100
            do {
                if plan.changes {
                    let made = try remux(source: file, tracks: tracks, selection: plan.selection, mkvmerge: mkvmerge,
                                         isCancelled: isCancelled, progress: { report($0, 0, middle) })
                    item.paths += made.paths
                    result.warnings += made.warnings
                }
                if !subtitleTracks.isEmpty {
                    let made = try extractSubtitles(source: file, tracks: subtitleTracks, mkvextract: mkvextract,
                                                    isCancelled: isCancelled, progress: { report($0, middle < 100 ? middle : 0, 100) })
                    item.paths += made.paths
                    result.warnings += made.warnings
                }
            } catch is Cancelled {
                item.status = .cancelled
                result.cancelled = true
            } catch {
                item.status = .failed
                item.reason = error.localizedDescription
            }
            result.items.append(item)
        }
        if !result.cancelled { progress(100, "\(total)/\(total)") }
        return result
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
        let hostile = "{\"container\":{\"recognized\":true,\"type\":\"Matroska\",\"properties\":{\"duration\":\"x\"}},\"tracks\":[{\"id\":1,\"type\":7,\"codec\":null,\"properties\":{\"language\":5,\"track_name\":\"\(String(repeating: "é", count: 500))\",\"audio_channels\":\"6\"}},{\"id\":1,\"type\":\"audio\"}]}"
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
            expect(!((try? fm.contentsOfDirectory(atPath: work)) ?? []).contains { $0.hasPrefix(".rsc-mkv-") }, "pracovný priečinok po úspechu zmizne")
            expect((try? remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: ok, isCancelled: { false }, progress: { _ in }))?.paths == [work + "/zdroj (upravené 2).mkv"],
                   "druhé uloženie neprepíše prvé")
        } else { failures.append("falošný mkvmerge: úspech zlyhal") }
        let bad = fake("bad.sh", "out=$3; printf cast > \"$out\"; echo '#GUI#error Chyba pri zápise'; exit 2")
        do { _ = try remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: bad, isCancelled: { false }, progress: { _ in }); failures.append("chyba mkvmerge sa musí prejaviť") }
        catch { expect(error.localizedDescription.contains("Chyba pri zápise"), "text chyby sa ukáže (\(error.localizedDescription))") }
        let leftovers = ((try? fm.contentsOfDirectory(atPath: work)) ?? []).filter { $0.hasPrefix(".rsc-mkv-") }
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
        expect(((try? fm.contentsOfDirectory(atPath: work)) ?? []).filter { $0.hasPrefix(".rsc-mkv-") }.isEmpty, "po zrušení nezostane nedokončený súbor")
        let ext = fake("ext.sh", "shift; shift; shift; for a in \"$@\"; do printf x > \"${a#*:}\"; done; echo '#GUI#progress 100%'; sleep 30")
        cancelFlag = false
        let before = Set((try? fm.contentsOfDirectory(atPath: work)) ?? [])
        do { _ = try extractSubtitles(source: source, tracks: t.filter { $0.kind == .subtitles }, mkvextract: ext, isCancelled: { cancelFlag }, progress: { _ in cancelFlag = true }); failures.append("zrušenie extrakcie") }
        catch is Cancelled {} catch { failures.append("zrušenie extrakcie: \(error)") }
        expect(Set((try? fm.contentsOfDirectory(atPath: work)) ?? []) == before, "po zrušení sa zmažú vytiahnuté titulky")
        let missing = work + "/neexistuje"
        expect((try? remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: missing, isCancelled: { false }, progress: { _ in })) == nil, "chýbajúci program sa ohlási")

        // Symbolické odkazy na cieľových menách: nič sa nezapíše cez odkaz, výsledok dostane ďalšie meno
        func leftoverWork() -> [String] { ((try? fm.contentsOfDirectory(atPath: work)) ?? []).filter { $0.hasPrefix(".rsc-mkv-") } }
        let outside = work + "/outside.txt"
        fm.createFile(atPath: outside, contents: Data("precious".utf8))
        let gone = work + "/nikde/x.srt"
        for stale in ["film.cs.forced.srt", "film.en.sup", "film.cs.ass", "film.cs.forced.2.srt"] { try? fm.removeItem(atPath: work + "/" + stale) }
        try? fm.createSymbolicLink(atPath: work + "/film.cs.forced.srt", withDestinationPath: gone)      // visiaci
        try? fm.createSymbolicLink(atPath: work + "/film.en.sup", withDestinationPath: outside)          // na existujúci cudzí súbor
        let linkTargets = subtitleTargets(source: work + "/film.mkv", tracks: t).map { ($0.path as NSString).lastPathComponent }
        expect(!linkTargets.contains("film.cs.forced.srt") && !linkTargets.contains("film.en.sup"), "odkaz (aj visiaci) sa počíta za obsadené meno (\(linkTargets))")
        let okExt = fake("okext.sh", "shift; shift; shift; for a in \"$@\"; do printf sub > \"${a#*:}\"; done; echo '#GUI#progress 100%'")
        if let made = try? extractSubtitles(source: work + "/film.mkv", tracks: t.filter { $0.kind == .subtitles }, mkvextract: okExt, isCancelled: { false }, progress: { _ in }) {
            expect(!fm.fileExists(atPath: work + "/nikde") && fm.contents(atPath: outside) == Data("precious".utf8), "extrakcia nezapísala cez odkaz")
            expect(made.paths.allSatisfy { (try? fm.destinationOfSymbolicLink(atPath: $0)) == nil && fm.contents(atPath: $0) == Data("sub".utf8) }, "výsledky sú obyčajné súbory (\(made.paths))")
            expect(leftoverWork().isEmpty, "pracovný priečinok po extrakcii zmizne")
        } else { failures.append("extrakcia popri odkazoch zlyhala") }
        // odkaz, ktorý vznikne až počas behu (po výbere mien)
        let csOnly = t.filter { $0.kind == .subtitles && $0.id == 5 }
        let raceOut = subtitleTargets(source: work + "/film.mkv", tracks: csOnly)[0].path
        let raceExt = fake("raceext.sh", "shift; shift; shift; for a in \"$@\"; do printf sub > \"${a#*:}\"; done; ln -s '\(outside)' '\(raceOut)'")
        if let made = try? extractSubtitles(source: work + "/film.mkv", tracks: csOnly, mkvextract: raceExt, isCancelled: { false }, progress: { _ in }) {
            expect(fm.contents(atPath: outside) == Data("precious".utf8) && made.paths.allSatisfy { $0 != raceOut }, "odkaz vzniknutý počas extrakcie sa neprepíše (\(made.paths))")
        } else { failures.append("extrakcia s odkazom počas behu zlyhala") }
        // remux: odkaz na mieste výstupu
        let linkOut = freeRemuxPath(source: source)
        try? fm.createSymbolicLink(atPath: linkOut, withDestinationPath: outside)
        if let made = try? remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: ok, isCancelled: { false }, progress: { _ in }) {
            expect(made.paths[0] != linkOut && fm.contents(atPath: outside) == Data("precious".utf8), "remux: odkaz na mieste výstupu sa neprepíše")
        } else { failures.append("remux popri odkaze zlyhal") }
        let racePath = freeRemuxPath(source: source)
        let raceMerge = fake("racemerge.sh", "out=$3; printf novy > \"$out\"; ln -s '\(outside)' '\(racePath)'; exit 0")
        if let made = try? remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: raceMerge, isCancelled: { false }, progress: { _ in }) {
            expect(made.paths[0] != racePath && fm.contents(atPath: outside) == Data("precious".utf8), "remux: odkaz vzniknutý počas behu sa neprepíše")
        } else { failures.append("remux s odkazom počas behu zlyhal") }
        expect(leftoverWork().isEmpty, "po všetkých behoch nezostal pracovný priečinok")

        // Bezpečnostné opravy
        // clean(): limit podľa znakov Unicode (nie grafémových zhlukov), formátovacie a nepriradené znaky preč
        let marks = "a" + String(repeating: "\u{0301}", count: 10_000)
        expect(clean(marks).unicodeScalars.count <= 201, "clean: 10 000 spojovacích znakov sa skráti na limit (\(clean(marks).unicodeScalars.count))")
        expect(clean("a\u{061C}b\u{E000}c\u{0378}d\u{200E}e") == "abcde", "clean: U+061C, súkromné, nepriradené a smerové znaky preč (\(clean("a\u{061C}b\u{E000}c\u{0378}d")))")
        expect(clean("  a \t\n b  ") == "a b" && clean(String(repeating: "x", count: 300)) == String(repeating: "x", count: 200) + "…", "clean: medzery a limit")
        func json(_ tracks: String, type: String = "Matroska") -> Data {
            Data("{\"container\":{\"recognized\":true,\"type\":\"\(type)\"},\"tracks\":[\(tracks)]}".utf8)
        }
        let badIDs = (try? parse(json("{\"id\":-1,\"type\":\"audio\"},{\"id\":true,\"type\":\"audio\"},{\"id\":false,\"type\":\"audio\"},{\"id\":2.5,\"type\":\"audio\"},{\"id\":3,\"type\":\"audio\"}")))
        expect(badIDs?.tracks.map { $0.id } == [3], "záporné, logické a desatinné čísla stôp sa obídu (\(badIDs?.tracks.map { $0.id } ?? []))")
        func trackList(_ n: Int) -> String { (0..<n).map { "{\"id\":\($0),\"type\":\"audio\"}" }.joined(separator: ",") }
        expect((try? parse(json(trackList(501)))) == nil && (try? parse(json(trackList(500))))?.tracks.count == 500, "501 stôp sa odmietne, 500 prejde")
        for other in ["AVI", "MPEG-4", "Ogg/OGM"] { expect((try? parse(json("{\"id\":0,\"type\":\"audio\"}", type: other))) == nil, "kontajner \(other) sa odmietne") }
        expect((try? parse(json("{\"id\":0,\"type\":\"audio\"}", type: "WebM"))) != nil, "WebM prejde")
        // VobSub a titulky .sub (DVB) v tom istom jazyku: žiadna zhoda mien
        let vob = Track(id: 10, kind: .subtitles, codec: "VobSub", codecID: "S_VOBSUB", language: "de", name: "", isDefault: false, isForced: false, detail: "")
        let dvb = Track(id: 11, kind: .subtitles, codec: "DVB", codecID: "S_DVBSUB", language: "de", name: "", isDefault: false, isForced: false, detail: "")
        for order in [[vob, dvb], [dvb, vob]] {
            let names = subtitleTargets(source: "/m/f.mkv", tracks: order, exists: { _ in false }).map { ($0.path as NSString).lastPathComponent }
            let all = names + names.filter { $0.hasSuffix(".idx") }.map { String($0.dropLast(3)) + "sub" }
            expect(Set(all.map { $0.lowercased() }).count == all.count && names.count == 2, "VobSub + DVB: rôzne mená vrátane .sub (\(all))")
        }
        // Premenovanie bez prepísania na súborovom systéme bez RENAME_EXCL (ENOTSUP/EINVAL)
        defer { exclusiveRename = nil; hardLink = nil }
        for failure in [ENOTSUP, EINVAL] {
            exclusiveRename = { _, _ in failure }
            for linkMode in ["link", "placeholder"] {
                hardLink = linkMode == "link" ? nil : { _, _ in ENOTSUP }
                let from = work + "/fb-\(linkMode)-\(failure).tmp", to = work + "/fb-\(linkMode)-\(failure).out"
                fm.createFile(atPath: from, contents: Data("hotovo".utf8))
                expect((try? moveNoReplace(from, to)) == true && fm.contents(atPath: to) == Data("hotovo".utf8) && !entryExists(from),
                       "záloha \(linkMode) (errno \(failure)): súbor je na cieli, zdroj preč")
                fm.createFile(atPath: from, contents: Data("druhy".utf8))
                expect((try? moveNoReplace(from, to)) == false && fm.contents(atPath: to) == Data("hotovo".utf8) && entryExists(from), "záloha \(linkMode): obsadené meno sa neprepíše")
                let dangling = work + "/fb-dangling-\(linkMode)-\(failure)"
                try? fm.createSymbolicLink(atPath: dangling, withDestinationPath: work + "/nikde/x")
                expect((try? moveNoReplace(from, dangling)) == false && !fm.fileExists(atPath: work + "/nikde"), "záloha \(linkMode): visiaci odkaz je obsadené meno")
            }
        }
        exclusiveRename = { _, _ in EINVAL }
        let rf = work + "/race.tmp"
        fm.createFile(atPath: rf, contents: Data("x".utf8))
        let raced = work + "/race.out"
        hardLink = { _, to in fm.createFile(atPath: to, contents: Data("cudzi".utf8)); return ENOTSUP }   // meno vznikne tesne pred zabratím
        expect((try? moveNoReplace(rf, raced)) == false && fm.contents(atPath: raced) == Data("cudzi".utf8), "záloha: súbor, ktorý vznikol medzitým, sa neprepíše")
        exclusiveRename = nil; hardLink = nil
        // Uloženie zlyhá z iného dôvodu než obsadené meno: hotový súbor sa nezmaže
        let okMerge = fake("ok2.sh", "out=$3; printf hotovy > \"$out\"; exit 0")
        for stale in try! fm.contentsOfDirectory(atPath: work) where stale.hasPrefix("zdroj (upravené") { try? fm.removeItem(atPath: work + "/" + stale) }
        exclusiveRename = { _, _ in EIO }
        do { _ = try remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: okMerge, isCancelled: { false }, progress: { _ in }); failures.append("zlyhanie uloženia sa musí ohlásiť") }
        catch { expect(error.localizedDescription.contains("nedokončené uloženie (rsc)"), "zlyhanie uloženia: ohlási cestu (\(error.localizedDescription))") }
        let kept = ((try? fm.contentsOfDirectory(atPath: work)) ?? []).filter { $0.contains("nedokončené uloženie (rsc)") }
        expect(kept.count == 1 && leftoverWork().isEmpty && fm.contents(atPath: work + "/" + kept[0] + "/out.mkv") == Data("hotovy".utf8)
               && !entryExists(work + "/" + kept[0] + "/" + workMarker) && entryExists(work + "/" + kept[0] + "/" + workKeep),
               "zlyhanie uloženia: hotový súbor ostal vo viditeľnom priečinku bez značky (\(kept))")
        // takýto priečinok čistenie nikdy nezmaže, ani keď je starý
        if let k = kept.first {
            try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-9 * 86_400)], ofItemAtPath: work + "/" + k)
            sweepStale(in: work, now: Date().addingTimeInterval(9 * 86_400))
            expect(fm.contents(atPath: work + "/" + k + "/out.mkv") == Data("hotovy".utf8), "čistenie: ponechaný priečinok s hotovým súborom prežije")
        }
        for k in kept { try? fm.removeItem(atPath: work + "/" + k) }
        var calls = 0
        exclusiveRename = { from, to in calls += 1; return calls == 1 ? EIO : (renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 ? 0 : errno) }
        do { _ = try remux(source: source, tracks: t, selection: initialSelection(t), mkvmerge: okMerge, isCancelled: { false }, progress: { _ in }); failures.append("zlyhanie uloženia sa musí ohlásiť (2)") }
        catch {
            let saved = ((try? fm.contentsOfDirectory(atPath: work)) ?? []).filter { $0.contains("nedokončené uloženie") }
            expect(saved.count == 1 && fm.contents(atPath: work + "/" + saved[0]) == Data("hotovy".utf8) && leftoverWork().isEmpty && error.localizedDescription.contains("nedokončené uloženie"),
                   "zlyhanie uloženia: hotový súbor dostal viditeľné meno (\(saved))")
        }
        exclusiveRename = nil
        // Zabudnuté pracovné priečinky: starý označený sa zmaže; nový, bez značky, s `.keep`, s cudzím súborom, odkaz aj súbor nie
        let sweepDir = work + "/sweep"
        try? fm.createDirectory(atPath: sweepDir, withIntermediateDirectories: true)
        let victim = work + "/victim"
        try? fm.createDirectory(atPath: victim, withIntermediateDirectories: true)
        fm.createFile(atPath: victim + "/keep.txt", contents: Data("x".utf8))
        func marked(_ name: String, files: [String] = ["out.mkv"], marker: Bool = true, age: Double = 3) -> String {
            let d = sweepDir + "/.rsc-mkv-" + name
            try? fm.createDirectory(atPath: d, withIntermediateDirectories: true)
            if marker { fm.createFile(atPath: d + "/" + workMarker, contents: Data("rsc-mkv TOKEN\n".utf8)) }
            for f in files { fm.createFile(atPath: d + "/" + f, contents: Data("x".utf8)) }
            // Čistenie sa riadi najnovšou zmenou priečinka aj súborov: všetko dostane ten istý vek.
            for entry in (try? fm.contentsOfDirectory(atPath: d)) ?? [] {
                try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-age * 86_400)], ofItemAtPath: d + "/" + entry)
            }
            try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-age * 86_400)], ofItemAtPath: d)
            return d
        }
        let old = marked("OLD111"), fresh = marked("NEW222", age: 0), noMarker = marked("NOM333", marker: false)
        // živá práca: priečinok je starý, ale výstup sa práve dopisuje (nový mtime súboru) → nezmaže sa
        let live = marked("LIV000", files: ["out.mkv"])
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: live + "/out.mkv")
        let keepDir = marked("KEP444"); fm.createFile(atPath: keepDir + "/" + workKeep, contents: Data())
        let extra = marked("EXT555", files: ["out.mkv", "poznamky.txt"])
        let linkInside = marked("LNK666", files: [])
        try? fm.createSymbolicLink(atPath: linkInside + "/out.mkv", withDestinationPath: victim + "/keep.txt")
        let nested = marked("NES777", files: [])
        try? fm.createDirectory(atPath: nested + "/sub", withIntermediateDirectories: true)
        let link = sweepDir + "/.rsc-mkv-LNK888", plain = sweepDir + "/.rsc-mkv-FIL999"
        try? fm.createSymbolicLink(atPath: link, withDestinationPath: victim)
        fm.createFile(atPath: plain, contents: Data())
        try? fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3 * 86_400)], ofItemAtPath: victim)
        let swept = sweepStale(in: sweepDir)
        expect(swept == [old] && !entryExists(old), "čistenie: starý označený priečinok preč (\(swept))")
        expect(entryExists(live), "čistenie: starý priečinok so živým výstupom (nový mtime súboru) ostal")
        expect([fresh, noMarker, keepDir, extra, linkInside, nested, link, plain].allSatisfy { entryExists($0) }, "čistenie: nový, bez značky, s .keep, s cudzím súborom, vnorený, odkaz aj súbor ostali")
        expect(fm.contents(atPath: victim + "/keep.txt") == Data("x".utf8) && entryExists(linkInside + "/out.mkv"), "čistenie: odkaz vnútri sa nenasledoval")
        // Priečinok vymenený za odkaz: cez deskriptory sa neotvorí a cieľ ostane; značka FIFO nezavesí čistenie
        let swapDir = sweepDir + "/.rsc-mkv-SWP000"
        try? fm.createSymbolicLink(atPath: swapDir, withDestinationPath: victim)
        let pfdTest = open(sweepDir, O_RDONLY | O_DIRECTORY)
        let swapDone = sweepOne(parent: pfdTest, name: ".rsc-mkv-SWP000", maxAge: 0, now: Date().addingTimeInterval(9 * 86_400))
        close(pfdTest)
        expect(!swapDone && fm.contents(atPath: victim + "/keep.txt") == Data("x".utf8), "čistenie: odkaz namiesto priečinka sa nedotkne cieľa")
        let fifoDir = marked("FIF000", marker: false)
        mkfifo(fifoDir + "/" + workMarker, 0o600)
        let fifoStart = Date()
        let fifoSwept = sweepStale(in: sweepDir)
        expect(Date().timeIntervalSince(fifoStart) < 5 && entryExists(fifoDir) && !fifoSwept.contains(fifoDir), "čistenie: značka FIFO nezavesí a nič sa nezmaže")
        // Zrušenie zabije aj podproces nástroja (vlastná skupina procesov)
        let pidFile = work + "/child.pid"
        let spawner = fake("spawner.sh", "sleep 60 &\necho $! > '\(pidFile)'\necho '#GUI#progress 1%'\nwait")
        var stop = false
        _ = run(tool: spawner, arguments: [], isCancelled: { stop }, progress: { _ in stop = true })
        Thread.sleep(forTimeInterval: 0.3)
        let childPID = Int32((try? String(contentsOfFile: pidFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        expect(childPID > 0 && kill(childPID, 0) != 0, "zrušenie zabilo aj podproces (pid \(childPID))")
        if childPID > 0 { kill(childPID, SIGKILL) }
        // Poradie otázok pri ukončení: „počkať“ v ktoromkoľvek dialógu zastaví pýtanie aj zrušenie
        var asked: [Int] = []
        expect(!QuitFlow.confirmAll([{ asked.append(1); return true }, { asked.append(2); return false }, { asked.append(3); return true }]) && asked == [1, 2], "ukončenie: po prvom „počkať“ sa už nepýta (\(asked))")
        expect(QuitFlow.confirmAll([{ true }, { true }]) && QuitFlow.confirmAll([]), "ukončenie: všetko „ukončiť“ → ukončí sa")
        let w1 = UUID(), j1 = UUID(), j2 = UUID(), s1 = UUID(), q1 = UUID()
        let askedSig = QuitFlow.signature(wipes: [w1], shreds: [], media: [], quick: [], jobs: [], scheduled: [s1])
        expect(!QuitFlow.changed(asked: askedSig, now: askedSig) && !QuitFlow.changed(asked: askedSig, now: []), "ukončenie: nezmenený alebo ukončený stav → odpovede platia")
        expect(QuitFlow.changed(asked: askedSig, now: QuitFlow.signature(wipes: [w1], shreds: [], media: [], quick: [], jobs: [j1], scheduled: [s1])), "ukončenie: nový prenos počas dialógov → odpovede neplatia")
        expect(QuitFlow.changed(asked: askedSig, now: QuitFlow.signature(wipes: [w1], shreds: [], media: [], quick: [q1], jobs: [], scheduled: [s1])), "ukončenie: nová rýchla akcia počas dialógov → odpovede neplatia")
        expect(QuitFlow.signature(wipes: [], shreds: [], media: [], quick: [], jobs: [j2], scheduled: [s1]).count == 1, "ukončenie: naplánované sa pri bežiacom prenose nepýtajú")
        // Nezmyselný priebeh z výstupu nástroja nezhodí appku (Int(1e30) by zhodilo)
        expect(progress(in: "#GUI#progress 1e30%") == 100 && progress(in: "#GUI#progress -1e300%") == 0 && progress(in: "#GUI#progress inf%") == nil
               && progress(in: "#GUI#progress nan%") == nil, "priebeh: obrovské hodnoty sa obmedzia")
        // Práva podľa zdroja: len čítanie a zápis, bez x
        let modeSrc = work + "/mode-src.mkv", modeDst = work + "/mode-dst.mkv"
        fm.createFile(atPath: modeSrc, contents: Data("a".utf8)); fm.createFile(atPath: modeDst, contents: Data("b".utf8))
        chmod(modeSrc, 0o755); chmod(modeDst, 0o666)
        matchMode(of: modeSrc, to: modeDst)
        func modeOf(_ p: String) -> Int { Int((try? fm.attributesOfItem(atPath: p)[.posixPermissions] as? NSNumber)??.intValue ?? -1) }
        expect(modeOf(modeDst) == 0o644, "práva: výsledok má práva zdroja bez x (\(String(modeOf(modeDst), radix: 8)))")
        chmod(modeSrc, 0o600); matchMode(of: modeSrc, to: modeDst)
        expect(modeOf(modeDst) == 0o600, "práva: súkromný zdroj → súkromný výsledok")
        matchMode(of: work + "/neexistuje", to: modeDst); matchMode(of: modeSrc, to: work + "/neexistuje2")
        expect(modeOf(modeDst) == 0o600, "práva: chýbajúci zdroj či cieľ nič nepokazí")
        // Miesto: pri ponechaní všetkých stôp sa odmietne, keď sa výstup určite nezmestí; pri odstraňovaní len pri takmer plnom disku
        expect(spaceRefused(sourceSize: 10_000_000_000, free: 5_000_000_000, dropping: false)
               && !spaceRefused(sourceSize: 10_000_000_000, free: 9_950_000_000, dropping: false)
               && !spaceRefused(sourceSize: 10_000_000_000, free: 5_000_000_000, dropping: true)
               && spaceRefused(sourceSize: 10_000_000_000, free: 1_000_000, dropping: true)
               && !spaceRefused(sourceSize: 0, free: 0, dropping: false), "miesto: odmietne sa len to, čo sa určite nezmestí")
        let enospc = RunResult(status: 2, cancelled: false, warnings: [], errors: ["Error: No space left on device"], output: "")
        expect(noSpace(enospc, folder: work) != nil && noSpace(RunResult(status: 2, errors: ["Error: iné"]), folder: work) == nil, "miesto: ENOSPC z nástroja sa pozná")
        // Dvojica VobSub: voľné musia byť obe mená
        let pairDir = work + "/pair"; try? fm.createDirectory(atPath: pairDir, withIntermediateDirectories: true)
        fm.createFile(atPath: pairDir + "/f.cs.sub", contents: Data("cudzie".utf8))
        fm.createFile(atPath: pairDir + "/tmp.idx", contents: Data("i".utf8))
        let pairPlaced = try? publishNumbered(pairDir + "/tmp.idx", as: pairDir + "/f.cs.idx", companion: "sub")
        expect(pairPlaced == pairDir + "/f.cs.2.idx" && fm.contents(atPath: pairDir + "/f.cs.sub") == Data("cudzie".utf8), "dvojica: obsadené .sub → ďalšie číslo, cudzí súbor ostal (\(pairPlaced ?? "nil"))")
        // VobSub dvojica: .sub sa ukladá prvý; keď sa .idx uložiť nepodarí, nezostane osirotený .idx ani cudzí súbor sa nezmaže
        let duo = pairDir + "/duo"
        try? fm.createDirectory(atPath: duo, withIntermediateDirectories: true)
        func freshPair() { fm.createFile(atPath: duo + "/t.idx", contents: Data("i".utf8)); fm.createFile(atPath: duo + "/t.sub", contents: Data("s".utf8)) }
        defer { exclusiveRename = nil }
        freshPair()
        let okPair = try? publishPair(idx: duo + "/t.idx", sub: duo + "/t.sub", as: duo + "/m.cs.idx")
        expect(okPair == duo + "/m.cs.idx" && fm.contents(atPath: duo + "/m.cs.idx") == Data("i".utf8) && fm.contents(atPath: duo + "/m.cs.sub") == Data("s".utf8), "dvojica: obe súčasti uložené (\(okPair ?? "nil"))")
        fm.createFile(atPath: duo + "/foreign.idx", contents: Data("cudzie".utf8))
        freshPair()
        exclusiveRename = { from, to in to.hasSuffix(".idx") ? EIO : (renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 ? 0 : errno) }
        var pairFailed = false
        do { _ = try publishPair(idx: duo + "/t.idx", sub: duo + "/t.sub", as: duo + "/x.idx") } catch { pairFailed = true }
        expect(pairFailed && !fm.fileExists(atPath: duo + "/x.idx") && !fm.fileExists(atPath: duo + "/x.sub")
               && fm.contents(atPath: duo + "/t.sub") == Data("s".utf8) && fm.contents(atPath: duo + "/t.idx") == Data("i".utf8)
               && fm.contents(atPath: duo + "/foreign.idx") == Data("cudzie".utf8) && fm.contents(atPath: duo + "/m.cs.sub") == Data("s".utf8),
               "dvojica: zlyhané uloženie .idx nenechá osirotený .idx ani .sub, cudzie súbory ostanú")
        // .idx obsadí niekto iný práve medzi uložením .sub a .idx: vráti sa len vlastný .sub a skúsi sa ďalšie číslo
        freshPair()
        var idxCalls = 0
        exclusiveRename = { from, to in
            if to.hasSuffix("/y.idx") { idxCalls += 1; fm.createFile(atPath: to, contents: Data("cudzi".utf8)); return EEXIST }
            return renamex_np(from, to, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
        }
        let racedPair = try? publishPair(idx: duo + "/t.idx", sub: duo + "/t.sub", as: duo + "/y.idx")
        exclusiveRename = nil
        expect(racedPair == duo + "/y.2.idx" && idxCalls == 1 && fm.contents(atPath: duo + "/y.idx") == Data("cudzi".utf8)
               && !fm.fileExists(atPath: duo + "/y.sub") && fm.contents(atPath: duo + "/y.2.sub") == Data("s".utf8),
               "dvojica: obsadené .idx počas ukladania → vlastný .sub späť, ďalšie číslo, cudzí súbor ostal (\(racedPair ?? "nil"))")
        // Rýchle akcie: každá má svoj token; zrušenie jednej nezabije nástroj druhej (ani nástroj mimo akcie)
        func sleeper(_ seconds: String = "30") -> Process {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sleep"); p.arguments = [seconds]; try? p.run(); return p
        }
        func waitDead(_ p: Process) -> Bool {
            let t = Date(); while p.isRunning && Date().timeIntervalSince(t) < 5 { Thread.sleep(forTimeInterval: 0.05) }
            return !p.isRunning
        }
        let tokenA = QuickToken(), tokenB = QuickToken()
        let toolA = sleeper(), toolB = sleeper(), toolFree = sleeper()
        QuickWork.with(tokenA) { expect(QuickWork.register(toolA), "rýchla akcia: nástroj A sa zaregistruje") }
        QuickWork.with(tokenB) { expect(QuickWork.register(toolB), "rýchla akcia: nástroj B sa zaregistruje") }
        expect(QuickWork.register(toolFree), "rýchla akcia: nástroj mimo akcie sa nesleduje (true)")
        tokenA.cancel()
        expect(waitDead(toolA), "rýchla akcia: zrušenie A zabilo nástroj A")
        expect(toolB.isRunning && toolFree.isRunning, "rýchla akcia: zrušenie A nezabilo nástroj B ani nástroj mimo akcie")
        var cancelledA = false, cancelledB = false, cancelledOutside = false
        QuickWork.with(tokenA) { do { try QuickWork.checkCancelled() } catch { cancelledA = true } }
        QuickWork.with(tokenB) { do { try QuickWork.checkCancelled() } catch { cancelledB = true } }
        do { try QuickWork.checkCancelled() } catch { cancelledOutside = true }
        expect(cancelledA && !cancelledB && !cancelledOutside, "rýchla akcia: zrušená akcia sa zastaví medzi položkami, ostatné nie")
        let lateA = sleeper()
        QuickWork.with(tokenA) { expect(!QuickWork.register(lateA), "rýchla akcia: po zrušení sa nový nástroj hneď ukončí") }
        expect(waitDead(lateA), "rýchla akcia: nástroj spustený po zrušení neostal bežať")
        // tá istá akcia z iného vlákna bez tokenu nič nezruší (vlákno si nesie token samo)
        tokenB.unregister(toolB); toolB.terminate(); toolFree.terminate(); _ = waitDead(toolB); _ = waitDead(toolFree)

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
        failures += batchSelfTest(in: work)
        return failures
    }

    /// Dávka: čisté funkcie (jazyky, výber, preskočenie) a beh s falošnými nástrojmi (úspech, preskočenie, chyba, zrušenie).
    static func batchSelfTest(in work: String) -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { failures.append("dávka: " + what) } }
        let fm = FileManager.default
        func track(_ id: Int, _ kind: Kind, _ language: String = "und", isDefault: Bool = false, forced: Bool = false) -> Track {
            Track(id: id, kind: kind, codec: "X", codecID: "", language: language, name: "", isDefault: isDefault, isForced: forced, detail: "")
        }
        let film1 = [track(0, .video), track(1, .audio, "sk", isDefault: true), track(2, .audio, "en"), track(3, .subtitles, "cs", forced: true),
                     track(4, .subtitles, "en", isDefault: true), track(5, .subtitles, "de")]
        let film2 = [track(0, .video), track(1, .audio, "de", isDefault: true)]
        let film3 = [track(0, .video), track(1, .audio, "en", isDefault: true), track(2, .audio, "en"), track(3, .subtitles, "en")]
        let languages = batchLanguages([film1, film2, film3])
        expect(languages.audio == [LanguageCount(language: "en", films: 2), LanguageCount(language: "de", films: 1), LanguageCount(language: "sk", films: 1)]
               && languages.subtitles == [LanguageCount(language: "en", films: 2), LanguageCount(language: "cs", films: 1), LanguageCount(language: "de", films: 1)],
               "zjednotenie jazykov s počtom filmov (\(languages))")
        expect(batchLanguages([]).audio.isEmpty && batchLanguages([]).subtitles.isEmpty, "bez filmov nie sú jazyky")
        var options = BatchOptions(audio: ["sk", "en"], subtitles: ["en"], defaultAudio: "en")
        var plan = batchPlan(film1, options: options)
        expect(plan.selection.keep == [0, 1, 2, 4] && plan.selection.defaultAudio == 2 && plan.selection.defaultSubtitles == 4 && plan.skip == nil && plan.changes,
               "výber podľa jazyka, predvolený anglický zvuk, predvolené titulky ostanú (\(plan))")
        options.defaultAudio = nil
        expect(batchPlan(film1, options: options).selection.defaultAudio == 1, "bez predvoleného jazyka ostane pôvodná predvolená stopa")
        plan = batchPlan(film1, options: BatchOptions(audio: ["en"], subtitles: [], defaultAudio: "sk"))
        expect(plan.selection.keep == [0, 2] && plan.selection.defaultAudio == 2 && plan.selection.defaultSubtitles == nil, "jazyk predvoleného zvuku film nemá → prvá ponechaná; titulky preč")
        plan = batchPlan(film3, options: BatchOptions(audio: ["en"], subtitles: ["en"], defaultAudio: "en"))
        expect(plan.selection.keep == [0, 1, 2, 3] && plan.selection.defaultAudio == 1 && !plan.changes, "nič sa neodstráni ani nezmení → bez zmeny")
        expect(batchPlan(film2, options: BatchOptions(audio: ["sk", "en"], subtitles: ["en"], defaultAudio: "en")).skip != nil, "film, z ktorého by neostal zvuk, sa preskočí")
        expect(batchPlan([track(0, .video)], options: BatchOptions(audio: [], subtitles: [], keepVideo: false)).skip != nil, "nič by neostalo → preskočiť")
        plan = batchPlan([track(0, .subtitles, "en"), track(1, .subtitles, "cs")], options: BatchOptions(audio: [], subtitles: ["en"]))
        expect(plan.skip == nil && plan.selection.keep == [0] && plan.changes, "súbor len s titulkami nemá zvuk, takže sa nepreskakuje")
        expect(!batchPlan(film1, options: BatchOptions(audio: ["sk", "en"], subtitles: ["en"], defaultAudio: "en", keepVideo: false)).selection.keep.contains(0), "bez „ponechať video“ video odpadne")
        expect(!batchPlan([track(0, .video), track(1, .audio, "en", isDefault: true), track(2, .other)], options: BatchOptions(audio: ["en"], subtitles: [])).changes,
               "stopa iného druhu (tlačidlá) sa nepočíta za odstránenú")

        // Falošné nástroje
        let bdir = work + "/batch"
        try? fm.createDirectory(atPath: bdir, withIntermediateDirectories: true)
        func json(_ tracks: String) -> String {
            "{\"container\":{\"recognized\":true,\"type\":\"Matroska\"},\"errors\":[],\"tracks\":[\(tracks)]}"
        }
        let video = "{\"id\":0,\"type\":\"video\",\"codec\":\"AVC\",\"properties\":{\"codec_id\":\"V_MPEG4/ISO/AVC\"}}"
        func audio(_ id: Int, _ lang: String, _ def: Bool = false) -> String {
            "{\"id\":\(id),\"type\":\"audio\",\"codec\":\"AAC\",\"properties\":{\"codec_id\":\"A_AAC\",\"language\":\"\(lang)\",\"default_track\":\(def)}}"
        }
        let sub = "{\"id\":3,\"type\":\"subtitles\",\"codec\":\"SRT\",\"properties\":{\"codec_id\":\"S_TEXT/UTF8\",\"language\":\"eng\"}}"
        func tool(_ name: String, delay: String) -> String {
            let path = bdir + "/" + name
            try? json([video, audio(1, "slo", true), audio(2, "eng"), sub].joined(separator: ",")).write(toFile: path + ".json", atomically: true, encoding: .utf8)
            try? json([video, audio(1, "ger", true)].joined(separator: ",")).write(toFile: path + ".silent", atomically: true, encoding: .utf8)
            let body = "#!/bin/sh\nif [ \"$1\" = \"-J\" ]; then case \"$2\" in *silent*) cat \"$0.silent\";; *) cat \"$0.json\";; esac; exit 0; fi\n"
                + "echo \"$@\" >> \"$0.log\"\nout=\"$3\"\nfor last; do :; done\ncase \"$last\" in *bad*) echo \"#GUI#error Rozbite\"; exit 2;; esac\n"
                + "echo data > \"$out\"\nfor i in 1 2 3 4; do echo \"#GUI#progress $((i*25))%\"; sleep \(delay); done\n"
            try? body.write(toFile: path, atomically: true, encoding: .utf8)
            try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
            return path
        }
        let merge = tool("bmerge", delay: "0.05")
        let extractTool = bdir + "/bextract"
        try? "#!/bin/sh\nshift; shift; shift; for a in \"$@\"; do echo sub > \"${a#*:}\"; done\necho \"#GUI#progress 100%\"\n".write(toFile: extractTool, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: extractTool)
        var films: [String] = []
        for name in ["a.mkv", "b silent.mkv", "c.mkv"] {
            fm.createFile(atPath: bdir + "/" + name, contents: Data("x".utf8))
            films.append(bdir + "/" + name)
        }
        let opts = BatchOptions(audio: ["sk", "en"], subtitles: ["en"], defaultAudio: "en")
        var marks: [(Int, String)] = []
        var result = runBatch(files: films, options: opts, mkvmerge: merge, mkvextract: extractTool, isCancelled: { false }, progress: { marks.append(($0, $1)) })
        expect(result.items.map { $0.status } == [.done, .skipped, .done] && !result.cancelled, "dva filmy hotové, jeden bez zvuku preskočený (\(result.items.map { $0.status }))")
        expect(!result.items[1].reason.isEmpty && fm.fileExists(atPath: bdir + "/a (upravené).mkv") && fm.fileExists(atPath: bdir + "/c (upravené).mkv")
               && !fm.fileExists(atPath: bdir + "/b silent (upravené).mkv") && fm.contents(atPath: films[0]) == Data("x".utf8), "nové súbory vedľa originálov, preskočený nemá výstup, originál nezmenený")
        let percents = marks.map { $0.0 }
        expect(percents == percents.sorted() && percents.last == 100 && marks.contains { $0.1.hasPrefix("1/3: a.mkv") } && marks.contains { $0.1.hasPrefix("3/3: c.mkv") },
               "priebeh rastie do 100 a nesie „n/m: názov“ (\(percents.prefix(3))…\(percents.suffix(2)))")
        let log = ((try? String(contentsOfFile: merge + ".log", encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
        expect(log.count == 2 && log[0].contains("--audio-tracks 1,2") && log[0].contains("--subtitle-tracks 3") && log[0].contains("--default-track-flag 2:1") && log[0].contains("--default-track-flag 1:0"),
               "mkvmerge dostal výber podľa jazyka a predvolený anglický zvuk (\(log.first ?? ""))")
        var withSubs = opts
        withSubs.extractSubtitles = true
        result = runBatch(files: [films[0]], options: withSubs, mkvmerge: merge, mkvextract: extractTool, isCancelled: { false }, progress: { _, _ in })
        expect(result.items.first?.status == .done && fm.fileExists(atPath: bdir + "/a.en.srt") && result.paths.contains { $0.hasSuffix("a.en.srt") }, "titulky sa uložia aj zvlášť (\(result.paths))")
        result = runBatch(files: [films[0], films[2]], options: BatchOptions(audio: ["sk", "en"], subtitles: ["en"], defaultAudio: nil), mkvmerge: merge, mkvextract: extractTool,
                          isCancelled: { false }, progress: { _, _ in })
        expect(result.items.map { $0.status } == [.skipped, .skipped] && result.items.allSatisfy { !$0.reason.isEmpty }, "keď sa na filme nič nemení, nový súbor sa nerobí")
        fm.createFile(atPath: bdir + "/bad.mkv", contents: Data("x".utf8))
        result = runBatch(files: [bdir + "/bad.mkv", films[0]], options: opts, mkvmerge: merge, mkvextract: extractTool, isCancelled: { false }, progress: { _, _ in })
        expect(result.items.map { $0.status } == [.failed, .done] && result.items[0].reason.contains("Rozbite"), "zlyhaný film sa nahlási a ostatné pokračujú (\(result.items.map { $0.status }))")
        func leftover() -> [String] { ((try? fm.contentsOfDirectory(atPath: bdir)) ?? []).filter { $0.hasPrefix(".rsc-mkv-") } }
        var cancel = false
        result = runBatch(files: [films[0], films[2], films[0]], options: opts, mkvmerge: merge, mkvextract: extractTool, isCancelled: { cancel },
                          progress: { _, label in if label.hasPrefix("2/3") { cancel = true } })
        expect(result.cancelled && result.items.map { $0.status } == [.done, .cancelled, .cancelled] && result.paths.count == 1,
               "zrušenie zastaví aktuálny aj zvyšné, hotový film ostane (\(result.items.map { $0.status }))")
        expect(leftover().isEmpty, "po zrušení nezostali čiastočné súbory (\(leftover()))")
        let slowMerge = tool("slowmerge", delay: "0.3")
        cancel = false
        let began = Date()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { cancel = true }
        result = runBatch(files: [films[0], films[2]], options: opts, mkvmerge: slowMerge, mkvextract: extractTool, isCancelled: { cancel }, progress: { _, _ in })
        expect(result.cancelled && Date().timeIntervalSince(began) < 5 && result.items.map { $0.status } == [.cancelled, .cancelled] && result.paths.isEmpty,
               "zrušenie počas filmu ho preruší (\(result.items.map { $0.status }))")
        expect(leftover().isEmpty, "po zrušení počas filmu nič nezostalo")
        return failures
    }
}
#endif
