// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Jeden riadok okna Informácie: popis a hodnota. `key` slúži na neskoršiu zmenu hodnoty (veľkosť priečinka).
struct InfoRow: Equatable {
    var label: String
    var value: String
    var key = ""
}

/// Čisté pomocné funkcie okna Informácie (bez okna a disku), aby sa dali skúšať v --info-selftest.
enum FileInfo {
    // MARK: Text

    /// Bez riadiacich a neviditeľných znakov, najviac 80 znakov – všetko, čo prišlo z cudzieho súboru (ffprobe, EXIF).
    static func clean(_ text: String, limit: Int = 80) -> String {
        let visible = AIAPI.visibleOnly(text).trimmingCharacters(in: .whitespaces)
        return visible.count > limit ? String(visible.prefix(limit)) + "…" : visible
    }

    /// „rwxr-xr-x (755)“; nastavené bity setuid/setgid/sticky sa píšu ako v ls (s, S, t, T).
    static func permissionString(_ mode: Int) -> String {
        let bits = mode & 0o7777
        let symbols: [(Int, Character)] = [(0o400, "r"), (0o200, "w"), (0o100, "x"), (0o040, "r"), (0o020, "w"), (0o010, "x"),
                                           (0o004, "r"), (0o002, "w"), (0o001, "x")]
        var text = symbols.map { bits & $0.0 != 0 ? $0.1 : "-" }
        if bits & 0o4000 != 0 { text[2] = bits & 0o100 != 0 ? "s" : "S" }
        if bits & 0o2000 != 0 { text[5] = bits & 0o010 != 0 ? "s" : "S" }
        if bits & 0o1000 != 0 { text[8] = bits & 0o001 != 0 ? "t" : "T" }
        return String(text) + " (" + String(bits, radix: 8) + ")"
    }

    static func grouped(_ number: Int64) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = true
        return formatter.string(from: NSNumber(value: number)) ?? String(number)
    }

    /// „3,96 GB (4 252 017 623 bajtov)“.
    static func sizeText(_ bytes: Int64) -> String {
        if bytes < 1000 { return grouped(bytes) + " " + L("bajtov") }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) + " (" + grouped(bytes) + " " + L("bajtov") + ")"
    }

    struct Tally {
        var bytes: Int64 = 0
        var files = 0
        var folders = 0
        var unreadable = 0
    }

    /// Veľkosť priečinka: „12,4 GB (… bajtov) · 1 234 súborov, 56 priečinkov · 3 neprečítaných“.
    static func tallyText(_ tally: Tally, counting: Bool) -> String {
        var text = sizeText(tally.bytes) + " · " + L("\(grouped(Int64(tally.files))) súborov, \(grouped(Int64(tally.folders))) priečinkov")
        if tally.unreadable > 0 { text += " · " + L("\(grouped(Int64(tally.unreadable))) neprečítaných") }
        return counting ? text + " …" : text
    }

    // MARK: Quick Look

    private static let quickLookTypes: [UTType] = {
        var types: [UTType] = [.image, .pdf, .text, .rtf, .html, .audio, .presentation, .spreadsheet, .font, .vCard, .usdz,
                               .mpeg4Movie, .quickTimeMovie, .appleProtectedMPEG4Video]
        for id in ["com.apple.m4v-video", "org.openxmlformats.wordprocessingml.document", "com.microsoft.word.doc",
                   "com.apple.iwork.pages.sffpages", "com.apple.iwork.numbers.sffnumbers", "com.apple.iwork.keynote.sffkey",
                   "com.apple.application-bundle", "com.apple.package"] {
            if let type = UTType(id) { types.append(type) }
        }
        return types
    }()

    /// Odhad, či Quick Look ukáže obsah (mkv, avi, webm, neznáme binárne súbory a priečinky ho neukážu – tam je lepšia
    /// informácia). `isDirectory` je obyčajný priečinok; balíky (.app) majú vlastný typ a Quick Look ich ukáže.
    static func quickLookCanShow(ext: String, isDirectory: Bool) -> Bool {
        if isDirectory || ext.isEmpty { return false }
        // Balíky (.app…) majú pre prípony „app“ a „bundle“ iný typ než balík, preto zvlášť.
        if ["app", "bundle", "framework", "plugin", "appex"].contains(ext.lowercased()) { return true }
        guard let type = UTType(filenameExtension: ext.lowercased()) else { return false }
        return quickLookTypes.contains { type.conforms(to: $0) }
    }

    private static let mediaExtensions: Set<String> = ["mkv", "avi", "webm", "ogg", "ogv", "oga", "opus", "flac", "wmv", "wma", "flv",
                                                       "mov", "mp4", "m4v", "m4a", "mp3", "wav", "aac", "ac3", "mts", "m2ts", "ts", "3gp"]

    static func looksLikeMedia(ext: String) -> Bool {
        let lower = ext.lowercased()
        if mediaExtensions.contains(lower) { return true }
        guard let type = UTType(filenameExtension: lower) else { return false }
        return type.conforms(to: .audiovisualContent)
    }

    // MARK: ffprobe

    private static func codecName(_ raw: String, video: Bool) -> String {
        let names = ["h264": "H.264", "hevc": "H.265", "mpeg4": "MPEG-4", "mpeg2video": "MPEG-2", "vp8": "VP8", "vp9": "VP9",
                     "av1": "AV1", "ac3": "AC-3", "eac3": "E-AC-3", "aac": "AAC", "mp3": "MP3", "dts": "DTS", "flac": "FLAC",
                     "opus": "Opus", "vorbis": "Vorbis", "truehd": "TrueHD", "pcm_s16le": "PCM", "alac": "ALAC"]
        let key = raw.lowercased()
        return names[key] ?? clean(video ? raw.uppercased() : raw, limit: 24)
    }

    private static func layoutName(channels: Int?, layout: String?) -> String? {
        if let channels {
            switch channels {
            case 1: return "mono"
            case 2: return "stereo"
            case 6: return "5.1"
            case 8: return "7.1"
            case 3...16: return "\(channels) ch"
            default: break
            }
        }
        return layout.map { clean($0, limit: 24) }.flatMap { $0.isEmpty ? nil : $0 }
    }

    private static func number(_ value: Any?) -> Double? {
        let result: Double?
        if let text = value as? String { result = Double(text.trimmingCharacters(in: .whitespaces)) }
        else if let n = value as? NSNumber { result = n.doubleValue }
        else { result = nil }
        guard let result, result.isFinite else { return nil }
        return result
    }

    private static func decimal(_ value: Double, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.maximumFractionDigits = 2
        formatter.locale = locale
        return formatter.string(from: NSNumber(value: value)) ?? String(value)
    }

    /// „1:42:07“ alebo „3:25“.
    static func durationText(_ seconds: Double) -> String {
        let total = Int(min(max(seconds, 0), 1_000_000_000).rounded())
        let (h, m, s) = (total / 3600, total / 60 % 60, total % 60)
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// „24000/1001“ → 23,98.
    private static func frameRate(_ value: Any?, locale: Locale) -> String? {
        guard let text = value as? String else { return number(value).map { decimal($0, locale: locale) } }
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let a = Double(parts[0]), let b = Double(parts[1]), a.isFinite, b.isFinite, b > 0, a > 0 else { return nil }
        let fps = a / b
        return fps < 1000 ? decimal(fps, locale: locale) : nil
    }

    /// Z výstupu `ffprobe -print_format json` urobí riadky Dĺžka / Video / Zvuk / Titulky. Každé pole je voliteľné
    /// a kontroluje sa jeho typ; text zo súboru prejde cez `clean`. Cudzí alebo pokazený výstup dá prázdny zoznam.
    static func mediaRows(json: Data, locale: Locale = .current) -> [InfoRow] {
        guard let root = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any] else { return [] }
        var rows: [InfoRow] = []
        if let format = root["format"] as? [String: Any], let duration = number(format["duration"]), duration >= 0 {
            rows.append(InfoRow(label: L("Dĺžka"), value: durationText(duration)))
        }
        var subtitles: [String] = []
        let streams = (root["streams"] as? [Any] ?? []).prefix(64)
        var audioLines = 0
        for case let stream as [String: Any] in streams {
            let kind = (stream["codec_type"] as? String) ?? ""
            let codec = (stream["codec_name"] as? String).map { codecName($0, video: kind == "video") }
            let tags = stream["tags"] as? [String: Any]
            let language = (tags?["language"] as? String).map { clean($0, limit: 12) }.flatMap { $0.isEmpty || $0 == "und" ? nil : $0 }
            switch kind {
            case "video":
                // Obal albumu v mp3/flac je „video“ s jedným snímkom – ukáže sa rovnako, ale bez fps.
                var parts: [String] = []
                if let codec, !codec.isEmpty { parts.append(codec) }
                if let w = number(stream["width"]), let h = number(stream["height"]), w > 0, h > 0, w < 1_000_000, h < 1_000_000 {
                    parts.append("\(Int(w)) × \(Int(h))")
                }
                if let fps = frameRate(stream["avg_frame_rate"], locale: locale) ?? frameRate(stream["r_frame_rate"], locale: locale) {
                    parts.append(fps + " fps")
                }
                if let rate = number(stream["bit_rate"]), rate > 0 { parts.append(decimal(rate / 1_000_000, locale: locale) + " Mb/s") }
                if !parts.isEmpty { rows.append(InfoRow(label: L("Video"), value: parts.joined(separator: " · "))) }
            case "audio":
                guard audioLines < 16 else { continue }
                audioLines += 1
                var parts: [String] = []
                if let codec, !codec.isEmpty { parts.append(codec) }
                if let layout = layoutName(channels: number(stream["channels"]).map { Int(min(max($0, 0), 1000)) },
                                           layout: stream["channel_layout"] as? String) { parts.append(layout) }
                if let language { parts.append(language) }
                if !parts.isEmpty { rows.append(InfoRow(label: L("Zvuk"), value: parts.joined(separator: " · "))) }
            case "subtitle":
                if subtitles.count < 32 { subtitles.append(language ?? "?") }
            default:
                break
            }
        }
        if !subtitles.isEmpty { rows.append(InfoRow(label: L("Titulky"), value: subtitles.joined(separator: ", "))) }
        return rows
    }

    /// Len bežné formáty videa a zvuku: zoznamy skladieb (hls, concat) by ffprobe nechali otvárať iné súbory.
    /// Rovnaký zoznam ako FFPROBE_FORMATS v linux/rsc_info.py.
    static let probeFormats = "matroska,webm,mov,mp4,m4a,3gp,3g2,mj2,avi,mpegts,mpeg,flv,ogg,wav,flac,mp3,aac,ac3,eac3,dts,asf,aiff,amr,ape,wv"

    /// Spustí ffprobe bez shellu, bez vstupu, s časovým limitom 10 s a výstupom najviac 1 MiB. Nil pri chybe či prekročení.
    static func runProbe(ffprobe: String, path: String, run: SizeRun) -> Data? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffprobe)
        process.arguments = ["-v", "error", "-hide_banner", "-protocol_whitelist", "file",
                             "-format_whitelist", Self.probeFormats, "-print_format", "json",
                             "-show_format", "-show_streams", "--", "file:" + path]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        // Časový limit aj zrušenie (iná položka, zavretie okna) ukončia proces.
        let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 10, execute: watchdog)
        let poll = DispatchSource.makeTimerSource(queue: .global())
        poll.schedule(deadline: .now() + 0.2, repeating: 0.2)
        poll.setEventHandler { if run.isCancelled, process.isRunning { process.terminate() } }
        poll.resume()
        defer { watchdog.cancel(); poll.cancel() }
        var data = Data()
        let cap = 1 << 20
        while let chunk = try? out.fileHandleForReading.read(upToCount: 65536), !chunk.isEmpty {
            data.append(chunk)
            if data.count > cap {
                process.terminate()
                process.waitUntilExit()
                return nil
            }
        }
        process.waitUntilExit()
        return process.terminationStatus == 0 && !run.isCancelled ? data : nil
    }

    // MARK: Disk

    /// Spočíta súbory a priečinky bez nasledovania odkazov; neprečítateľné časti len spočíta. `progress` sa volá najviac
    /// raz za 0,3 s z pracovného vlákna. Pri zrušení vráti nil.
    static func countFolder(_ path: String, run: SizeRun, progress: @escaping (Tally) -> Void) -> Tally? {
        var tally = Tally()
        var rootStat = stat()
        // Odkaz na priečinok sa cez odkaz nepočíta (ukáže sa ako odkaz); prázdny výsledok.
        guard lstat(path, &rootStat) == 0, (rootStat.st_mode & S_IFMT) != S_IFLNK else { return run.isCancelled ? nil : Tally() }
        let rootDevice = rootStat.st_dev
        let keys: [URLResourceKey] = [.isRegularFileKey, .isDirectoryKey, .fileSizeKey]
        guard let walker = FileManager.default.enumerator(at: URL(fileURLWithPath: path, isDirectory: true),
                                                          includingPropertiesForKeys: keys,
                                                          options: [],
                                                          errorHandler: { _, _ in tally.unreadable += 1; return true }) else { return nil }
        var last = Date()
        for case let url as URL in walker {
            if run.isCancelled { return nil }
            if let values = try? url.resourceValues(forKeys: Set(keys)) {
                if values.isDirectory == true {
                    tally.folders += 1
                    // Prípojný bod (iný zväzok): počíta sa ako priečinok, ale dnu sa nevchádza.
                    var st = stat()
                    if lstat(url.path, &st) != 0 || st.st_dev != rootDevice { walker.skipDescendants() }
                } else {
                    tally.files += 1
                    if values.isRegularFile == true { tally.bytes = RemoteFree.addSizes(tally.bytes, Int64(values.fileSize ?? 0)) }
                }
            } else {
                tally.unreadable += 1
            }
            if Date().timeIntervalSince(last) > 0.3 {
                last = Date()
                progress(tally)
            }
        }
        return run.isCancelled ? nil : tally
    }
}

/// Neaktivujúci panel: nechá klávesnicu panelu so súbormi; Esc a medzerník ho zatvoria, aj keď má fokus.
private final class InfoPanel: NSPanel {
    override func cancelOperation(_ sender: Any?) { performClose(nil) }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 || event.keyCode == 49 { performClose(nil) } else { super.keyDown(with: event) }
    }
}

/// Okno Informácie: jedno spoločné, neviazané; kým je otvorené, sleduje výber v aktívnom paneli ako Quick Look.
final class FileInfoWindow: NSObject, NSWindowDelegate {
    static let shared = FileInfoWindow()

    private let panel: NSPanel
    private let iconView = NSImageView()
    private let nameLabel = NSTextField(wrappingLabelWithString: "")
    private let gridHolder = NSView()
    private var rows: [InfoRow] = []
    /// Číslo poslednej požiadavky: výsledok staršej (pomalej) požiadavky sa zahodí.
    private var generation = 0
    private var run = SizeRun()
    /// Disk môže visieť (mŕtvy sieťový disk), preto má vlastnú frontu a nezdržiava ostatné.
    private static let maxDiskJobs = 2
    private var diskJobs = 0   // len z hlavného vlákna
    /// Výber ukázaný len zo zoznamu pre plné diskové miesta: ukáže sa znova, keď sa miesto uvoľní.
    private var retry: (() -> Void)?

    private let queue = DispatchQueue(label: "rsc.info", qos: .userInitiated, attributes: .concurrent)

    var isVisible: Bool { panel.isVisible }

    private override init() {
        panel = InfoPanel(contentRect: NSRect(x: 0, y: 0, width: 440, height: 200),
                          styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel],
                          backing: .buffered, defer: true)
        super.init()
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.delegate = self
        panel.setFrameAutosaveName("RSCInfoPanel")
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([iconView.widthAnchor.constraint(equalToConstant: 48), iconView.heightAnchor.constraint(equalToConstant: 48)])
        nameLabel.font = .boldSystemFont(ofSize: 14)
        nameLabel.isSelectable = true
        nameLabel.preferredMaxLayoutWidth = 340
        let header = NSStackView(views: [iconView, nameLabel])
        header.orientation = .horizontal
        header.spacing = 12
        header.alignment = .centerY
        gridHolder.translatesAutoresizingMaskIntoConstraints = false
        gridHolder.widthAnchor.constraint(equalToConstant: 408).isActive = true
        let stack = NSStackView(views: [header, gridHolder])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 440, height: 200))
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            stack.topAnchor.constraint(equalTo: content.topAnchor),
            stack.widthAnchor.constraint(equalToConstant: 440),
        ])
        panel.contentView = content
        panel.center()
    }

    // MARK: Zobrazenie

    func close() {
        generation += 1
        run.cancel()
        panel.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) {
        generation += 1
        run.cancel()
    }

    /// Ukáže informácie o označených položiach (alebo o priečinku, keď nie je nič označené). `plainLocal`: panel je obyčajný
    /// priečinok na disku; inak (server, archív, virtuálny panel) sa ukáže len to, čo vie zoznam – žiadny prístup k disku ani sieti.
    private func releaseDiskJob() {
        diskJobs -= 1
        if let again = retry, panel.isVisible, diskJobs < Self.maxDiskJobs {
            retry = nil
            again()
        }
    }

    func show(entries: [FileEntry], plainLocal: Bool) {
        generation += 1
        let mine = generation
        run.cancel()
        run = SizeRun()
        let myRun = run
        if !panel.isVisible { panel.orderFront(nil) }
        // Najviac 2 diskové úlohy naraz (zaseknutý stat sa nedá zrušiť); bez voľného miesta len údaje zo zoznamu.
        retry = plainLocal && diskJobs >= Self.maxDiskJobs
            ? { [weak self] in self?.show(entries: entries, plainLocal: true) } : nil
        let plainLocal = plainLocal && diskJobs < Self.maxDiskJobs
        switch entries.count {
        case 0:
            setContent(name: L("Nič nie je označené"), icon: NSWorkspace.shared.icon(for: .data), rows: [])
        case 1 where plainLocal:
            showLocal(entries[0], mine: mine, run: myRun)
        case 1:
            showListing(entries[0])
        default:
            showMany(entries, plainLocal: plainLocal, mine: mine, run: myRun)
        }
    }

    private func genericIcon(name: String, isDirectory: Bool) -> NSImage {
        let ext = (name as NSString).pathExtension
        if isDirectory { return NSWorkspace.shared.icon(for: .folder) }
        return NSWorkspace.shared.icon(for: UTType(filenameExtension: ext) ?? .data)
    }

    private func typeText(name: String, isDirectory: Bool) -> String? {
        if isDirectory { return L("Priečinok") }
        let ext = (name as NSString).pathExtension
        return UTType(filenameExtension: ext)?.localizedDescription.map { FileInfo.clean($0) }
    }

    /// Zdroj iba zo zoznamu: nijaký dotaz na disk ani server.
    private func showListing(_ entry: FileEntry) {
        var list = [InfoRow(label: L("Cesta"), value: FileInfo.clean(entry.path, limit: 4096))]
        if let type = typeText(name: entry.name, isDirectory: entry.isDirectory) { list.append(InfoRow(label: L("Typ"), value: type)) }
        if let size = entry.size { list.append(InfoRow(label: L("Veľkosť"), value: FileInfo.sizeText(size))) }
        if let date = entry.modified { list.append(InfoRow(label: L("Zmenené"), value: Self.dateText(date))) }
        setContent(name: entry.name, icon: genericIcon(name: entry.name, isDirectory: entry.isDirectory), rows: list)
    }

    private func showMany(_ entries: [FileEntry], plainLocal: Bool, mine: Int, run: SizeRun) {
        var rows = [InfoRow(label: L("Počet položiek"), value: FileInfo.grouped(Int64(entries.count)))]
        let files = entries.filter { !$0.isDirectory }
        let folders = entries.filter { $0.isDirectory }
        let known = files.reduce(Int64(0)) { RemoteFree.addSizes($0, $1.size ?? 0) }
        if folders.isEmpty {
            rows.append(InfoRow(label: L("Veľkosť"), value: FileInfo.sizeText(known), key: "size"))
        } else if plainLocal {
            rows.append(InfoRow(label: L("Veľkosť"), value: L("počítam…"), key: "size"))
        } else if known > 0 {
            rows.append(InfoRow(label: L("Veľkosť"), value: FileInfo.sizeText(known) + " + " + L("priečinky"), key: "size"))
        }
        setContent(name: L("Označené položky"), icon: NSWorkspace.shared.icon(for: .data), rows: rows)
        guard plainLocal, !folders.isEmpty else { return }
        let paths = folders.map { $0.path }
        diskJobs += 1
        queue.async { [weak self] in
            defer { DispatchQueue.main.async { self?.releaseDiskJob() } }
            var total = FileInfo.Tally(bytes: known, files: files.count)
            for path in paths {
                var st = stat()
                if lstat(path, &st) == 0, (st.st_mode & S_IFMT) == S_IFLNK { total.files += 1; continue }
                let base = total
                guard let done = FileInfo.countFolder(path, run: run, progress: { part in
                    var shown = base
                    shown.bytes = RemoteFree.addSizes(shown.bytes, part.bytes); shown.files += part.files; shown.folders += part.folders; shown.unreadable += part.unreadable
                    DispatchQueue.main.async { self?.update(key: "size", value: FileInfo.tallyText(shown, counting: true), mine: mine) }
                }) else { return }
                total.bytes = RemoteFree.addSizes(total.bytes, done.bytes); total.files += done.files; total.folders += done.folders; total.unreadable += done.unreadable
                total.folders += 1
            }
            DispatchQueue.main.async { self?.update(key: "size", value: FileInfo.tallyText(total, counting: false), mine: mine) }
        }
    }

    private struct Gathered {
        var rows: [InfoRow] = []
        var icon: NSImage?
        var isDirectory = false
        var isRegular = false
    }

    private func showLocal(_ entry: FileEntry, mine: Int, run: SizeRun) {
        let path = entry.path
        let name = entry.name
        // Hneď ukážeme názov a cestu; zvyšok príde z pozadia.
        setContent(name: name, icon: genericIcon(name: name, isDirectory: entry.isDirectory),
                   rows: [InfoRow(label: L("Cesta"), value: FileInfo.clean(path, limit: 4096))])
        diskJobs += 1
        queue.async { [weak self] in
            defer { DispatchQueue.main.async { self?.releaseDiskJob() } }
            let found = Self.gather(path: path, name: name)
            DispatchQueue.main.async {
                guard let self, self.generation == mine else { return }
                self.rows += found.rows
                if let icon = found.icon { self.iconView.image = icon }
                self.rebuild()
            }
            if found.isDirectory {
                // Git: vlastná fronta úloh, pomalý git nezdržuje počítanie priečinka (a naopak). Len miestne priečinky (sem sa
                // vzdialené panely nedostanú).
                if let git = GitInfo.findGit() {
                    self?.queue.async {
                        guard let result = GitInfo.gather(path: path, git: git, cancel: run, partial: { part in
                            let shown = GitInfo.rows(part)
                            DispatchQueue.main.async { self?.setGit(shown, mine: mine) }
                        }), !run.isCancelled else { return }
                        let shown = GitInfo.rows(result)
                        DispatchQueue.main.async { self?.setGit(shown, mine: mine) }
                    }
                }
                if let done = FileInfo.countFolder(path, run: run, progress: { part in
                    DispatchQueue.main.async { self?.update(key: "size", value: FileInfo.tallyText(part, counting: true), mine: mine) }
                }) {
                    DispatchQueue.main.async { self?.update(key: "size", value: FileInfo.tallyText(done, counting: false), mine: mine) }
                }
                return
            }
            guard found.isRegular, !run.isCancelled else { return }
            let ext = (name as NSString).pathExtension
            var extra: [InfoRow] = Self.imageRows(path: path, ext: ext)
            if FileInfo.looksLikeMedia(ext: ext) || Self.isAudioVideoType(ext: ext) {
                if let ffprobe = Whisper.tool("ffprobe") {
                    if let data = FileInfo.runProbe(ffprobe: ffprobe, path: path, run: run) {
                        extra += FileInfo.mediaRows(json: data)
                    }
                } else {
                    extra.append(InfoRow(label: L("Video a zvuk"), value: L("podrobnosti ukáže ffprobe (súčasť ffmpeg)")))
                }
            }
            guard !extra.isEmpty else { return }
            DispatchQueue.main.async {
                guard let self, self.generation == mine else { return }
                self.rows += extra
                self.rebuild()
            }
        }
    }

    private static func isAudioVideoType(ext: String) -> Bool {
        guard let type = UTType(filenameExtension: ext.lowercased()) else { return false }
        return type.conforms(to: .audiovisualContent)
    }

    static func dateText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .medium
        return formatter.string(from: date)
    }

    /// Rozmery a čas odfotenia z hlavičky obrázka; pixely sa nedekódujú.
    private static func imageRows(path: String, ext: String) -> [InfoRow] {
        guard let type = UTType(filenameExtension: ext.lowercased()), type.conforms(to: .image),
              let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return [] }
        var rows: [InfoRow] = []
        if let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue, let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue,
           w > 0, h > 0 {
            rows.append(InfoRow(label: L("Rozmery"), value: "\(w) × \(h)"))
        }
        if let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
           let raw = exif[kCGImagePropertyExifDateTimeOriginal] as? String {
            let parser = DateFormatter()
            parser.locale = Locale(identifier: "en_US_POSIX")
            parser.dateFormat = "yyyy:MM:dd HH:mm:ss"
            let text = parser.date(from: String(raw.prefix(32))).map(dateText) ?? FileInfo.clean(raw)
            if !text.isEmpty { rows.append(InfoRow(label: L("Odfotené"), value: text)) }
        }
        return rows
    }

    /// Všetko zo systému o jednej miestnej položke; beží na pozadí. Odkazy sa nenasledujú (opisujú sa samy).
    private static func gather(path: String, name: String) -> Gathered {
        var found = Gathered()
        let fm = FileManager.default
        let url = URL(fileURLWithPath: path)
        guard let attrs = try? fm.attributesOfItem(atPath: path) else {
            found.rows.append(InfoRow(label: L("Typ"), value: L("Nedá sa prečítať")))
            return found
        }
        let kind = attrs[.type] as? FileAttributeType
        found.isDirectory = kind == .typeDirectory
        found.isRegular = kind == .typeRegular
        found.icon = NSWorkspace.shared.icon(forFile: path)
        let values = try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey, .contentAccessDateKey, .volumeNameKey,
                                                       .volumeLocalizedFormatDescriptionKey, .volumeAvailableCapacityKey,
                                                       .volumeTotalCapacityKey])
        var type = values?.localizedTypeDescription.map { FileInfo.clean($0) } ?? ""
        let linkTarget = kind == .typeSymbolicLink ? try? fm.destinationOfSymbolicLink(atPath: path) : nil
        if linkTarget != nil {
            // Typ cieľa len na pomenovanie; ak cieľ nie je dosiahnuteľný, ostane len „Odkaz“.
            let target = url.resolvingSymlinksInPath()
            let targetType = (try? target.resourceValues(forKeys: [.localizedTypeDescriptionKey]))?.localizedTypeDescription
            type = L("Odkaz") + (targetType.map { " → " + FileInfo.clean($0) } ?? "")
        }
        if !type.isEmpty { found.rows.append(InfoRow(label: L("Typ"), value: type)) }
        if found.isDirectory {
            found.rows.append(InfoRow(label: L("Veľkosť"), value: L("počítam…"), key: "size"))
        } else if let size = (attrs[.size] as? NSNumber)?.int64Value {
            found.rows.append(InfoRow(label: L("Veľkosť"), value: FileInfo.sizeText(size), key: "size"))
        }
        if let date = attrs[.creationDate] as? Date { found.rows.append(InfoRow(label: L("Vytvorené"), value: dateText(date))) }
        if let date = attrs[.modificationDate] as? Date { found.rows.append(InfoRow(label: L("Zmenené"), value: dateText(date))) }
        if let date = values?.contentAccessDate { found.rows.append(InfoRow(label: L("Naposledy otvorené"), value: dateText(date))) }
        if let mode = (attrs[.posixPermissions] as? NSNumber)?.intValue {
            found.rows.append(InfoRow(label: L("Práva"), value: FileInfo.permissionString(mode)))
        }
        let owner = (attrs[.ownerAccountName] as? String).map { FileInfo.clean($0) }
        let group = (attrs[.groupOwnerAccountName] as? String).map { FileInfo.clean($0) }
        if owner != nil || group != nil {
            found.rows.append(InfoRow(label: L("Vlastník"), value: [owner, group].compactMap { $0 }.joined(separator: " : ")))
        }
        if let linkTarget { found.rows.append(InfoRow(label: L("Odkaz na"), value: FileInfo.clean(linkTarget, limit: 4096))) }
        if let volume = values?.volumeName {
            var disk = FileInfo.clean(volume)
            if let format = values?.volumeLocalizedFormatDescription { disk += " · " + FileInfo.clean(format) }
            if let free = values?.volumeAvailableCapacity, let total = values?.volumeTotalCapacity, total > 0 {
                let fmt = { (n: Int) in ByteCountFormatter.string(fromByteCount: Int64(n), countStyle: .file) }
                disk += " · " + L("voľných \(fmt(free)) z \(fmt(total))")
            }
            found.rows.append(InfoRow(label: L("Disk"), value: disk))
        }
        return found
    }

    // MARK: Zostavenie okna

    private func setContent(name: String, icon: NSImage, rows list: [InfoRow]) {
        rows = list
        let shown = FileInfo.clean(name, limit: 200)
        panel.title = shown.isEmpty ? L("Informácie") : shown
        nameLabel.stringValue = shown
        iconView.image = icon
        rebuild()
    }

    private func update(key: String, value: String, mine: Int) {
        guard generation == mine, let index = rows.firstIndex(where: { $0.key == key }), rows[index].value != value else { return }
        rows[index].value = value
        rebuild()
    }

    /// Oddiel Git: nahradí predošlé riadky so `key == "git"` (pri čiastkovom a konečnom výsledku).
    private func setGit(_ gitRows: [InfoRow], mine: Int) {
        guard generation == mine else { return }
        rows.removeAll { $0.key == "git" }
        rows += gitRows
        rebuild()
    }

    private func rebuild() {
        gridHolder.subviews.forEach { $0.removeFromSuperview() }
        let cells: [[NSView]] = rows.map { row in
            let label = NSTextField(labelWithString: row.label)
            label.textColor = .secondaryLabelColor
            label.alignment = .right
            let value = NSTextField(wrappingLabelWithString: row.value)
            value.isSelectable = true
            value.preferredMaxLayoutWidth = 250
            value.lineBreakMode = .byWordWrapping
            return [label, value]
        }
        let grid = NSGridView(views: cells)
        grid.translatesAutoresizingMaskIntoConstraints = false
        grid.rowSpacing = 6
        grid.columnSpacing = 10
        if grid.numberOfColumns == 2 {
            grid.column(at: 0).xPlacement = .trailing
            grid.column(at: 1).xPlacement = .leading
            for index in 0..<grid.numberOfRows { grid.row(at: index).rowAlignment = .firstBaseline }
        }
        gridHolder.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.leadingAnchor.constraint(equalTo: gridHolder.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: gridHolder.trailingAnchor),
            grid.topAnchor.constraint(equalTo: gridHolder.topAnchor),
            grid.bottomAnchor.constraint(equalTo: gridHolder.bottomAnchor),
        ])
        guard let content = panel.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let size = content.subviews.first?.fittingSize ?? content.frame.size
        var frame = panel.frameRect(forContentRect: NSRect(origin: .zero, size: NSSize(width: 440, height: max(size.height, 90))))
        // Horný ľavý roh ostane na mieste.
        frame.origin = NSPoint(x: panel.frame.minX, y: panel.frame.maxY - frame.height)
        panel.setFrame(frame, display: true)
    }
}
#endif
