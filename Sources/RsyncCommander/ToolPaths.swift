import Foundation
#if os(Windows)
/// Windows: vlastné cesty rieši okno Qt (linux/rsc_paths.py); jadro ich nepoužíva.
enum ToolPaths {
    static func custom(_ tool: String) -> String? { nil }
    static func customForName(_ name: String) -> String? { nil }
}
#else
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Vlastná cesta k pomocnému programu („Vybrať cestu…“ v Pomocných nástrojoch). Nastavenie `toolPaths` (JSON {id: cesta}) je spoločné
/// s oknom Qt a rscc (linux/rsc_paths.py): rovnaké id, rovnaké mená súborov, rovnaká kontrola dôveryhodnosti. Bez nastavenej cesty
/// sa nič nemení: každé hľadanie programu sa najprv opýta `custom`, a keď vráti nil, hľadá ako doteraz. Cesta sa použije len ako
/// argv[0] (bez shellu a bez argumentov) a len keď prejde kontrolou; neplatná sa ticho ignoruje.
enum ToolPaths {
    static let key = "toolPaths"

    /// id nástroja → prijateľné mená súboru (malými písmenami); rovnaká tabuľka ako rsc_paths.TOOL_NAMES.
    static let names: [String: [String]] = [
        "ffmpeg": ["ffmpeg"], "ffprobe": ["ffprobe"], "mkvmerge": ["mkvmerge"], "mkvextract": ["mkvextract"],
        "qpdf": ["qpdf"], "gs": ["gs", "gswin64c", "gswin32c"], "pdftotext": ["pdftotext"], "pdftoppm": ["pdftoppm"],
        "pdfinfo": ["pdfinfo"], "pdfunite": ["pdfunite"], "tesseract": ["tesseract"],
        "whisper-cli": ["whisper-cli", "whisper-cpp", "whisper"], "rclone": ["rclone"], "ollama": ["ollama"], "git": ["git"],
        "soffice": ["soffice", "libreoffice"], "7z": ["7zz", "7z", "7za"], "bsdtar": ["bsdtar"],
    ]
    /// Spoločník leží vedľa hlavného programu (MKVToolNix, ffmpeg): bez vlastnej cesty sa berie súbor v jeho priečinku.
    static let companions = ["mkvextract": "mkvmerge", "ffprobe": "ffmpeg"]
    static let adminGid: gid_t = 80   // macOS: skupina „admin“

    /// Len pre testy: nahradí uložené nastavenie.
    nonisolated(unsafe) static var overrideStored: [String: String]?

    static func stored() -> [String: String] {
        if let overrideStored { return overrideStored }
        return parse(UserDefaults.standard.string(forKey: key))
    }

    static func parse(_ text: String?) -> [String: String] {
        guard let text, let data = text.data(using: .utf8),
              let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        var result: [String: String] = [:]
        for (tool, value) in parsed {
            if names[tool] != nil, let path = value as? String, !path.trimmingCharacters(in: .whitespaces).isEmpty { result[tool] = path }
        }
        return result
    }

    static func baseName(_ path: String) -> String { ((path as NSString).lastPathComponent).lowercased() }

    // MARK: Kontrola dôveryhodnosti (port rsc_paths.trusted_executable)

    private static func statOf(_ path: String) -> stat? {
        var info = stat()
        return stat(path, &info) == 0 ? info : nil
    }

    private static func isLink(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFLNK
    }

    private static func real(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private static func groupWriteOK(_ info: stat, _ me: uid_t) -> Bool {
        if info.st_mode & 0o020 == 0 || info.st_uid == 0 { return true }
        #if os(macOS)
        return info.st_uid == me && info.st_gid == adminGid
        #else
        return false
        #endif
    }

    private static func dirTrusted(_ folder: String, _ me: uid_t) -> Bool {
        guard let info = statOf(folder), (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == 0 || info.st_uid == me,
              info.st_mode & 0o002 == 0 else { return false }
        return groupWriteOK(info, me)
    }

    private static func ancestorsTrusted(_ folder: String, _ me: uid_t) -> Bool {
        var current = folder
        while true {
            guard let info = statOf(current), (info.st_mode & S_IFMT) == S_IFDIR, info.st_uid == 0 || info.st_uid == me else { return false }
            if info.st_mode & 0o002 != 0 && !(info.st_mode & 0o1000 != 0 && info.st_uid == 0) { return false }
            if !groupWriteOK(info, me) { return false }
            let parent = (current as NSString).deletingLastPathComponent
            if parent == current || parent.isEmpty { return true }
            current = parent
        }
    }

    private static func linkChainTrusted(_ path: String, _ me: uid_t) -> Bool {
        var current = URL(fileURLWithPath: path).standardized.path
        for _ in 0..<40 {
            if !isLink(current) { return true }
            guard let folder = real((current as NSString).deletingLastPathComponent),
                  dirTrusted(folder, me), ancestorsTrusted(folder, me) else { return false }
            var info = stat()
            guard lstat(current, &info) == 0, info.st_uid == 0 || info.st_uid == me,
                  let link = try? FileManager.default.destinationOfSymbolicLink(atPath: current) else { return false }
            current = link.hasPrefix("/") ? URL(fileURLWithPath: link).standardized.path
                : URL(fileURLWithPath: folder).appendingPathComponent(link).standardized.path
        }
        return false
    }

    /// Obyčajný spustiteľný súbor, ktorý nemohol podhodiť niekto iný (to isté pravidlo ako rsc_cloud._usable v Pythone).
    static func trusted(_ path: String, uid: uid_t? = nil) -> Bool {
        guard let resolved = real(path), let info = statOf(resolved), (info.st_mode & S_IFMT) == S_IFREG,
              access(resolved, X_OK) == 0 else { return false }
        let me = uid ?? getuid()
        if info.st_uid != 0 && info.st_uid != me { return false }
        if info.st_mode & 0o022 != 0 { return false }
        let folder = (resolved as NSString).deletingLastPathComponent
        let given = (URL(fileURLWithPath: path).standardized.path as NSString).deletingLastPathComponent
        return dirTrusted(folder, me) && ancestorsTrusted(folder, me) && dirTrusted(given, me) && linkChainTrusted(path, me)
    }

    /// Prečo sa cesta nedá použiť (už preložený text), alebo nil, keď je v poriadku.
    static func problem(tool: String, path: String, uid: uid_t? = nil) -> String? {
        guard let accepted = names[tool] else { return L("neznámy nástroj") }
        guard path.hasPrefix("/"), !path.contains("\0") else { return L("cesta musí byť úplná (absolútna)") }
        guard let info = statOf(path) else { return L("súbor neexistuje") }
        let notFile = L("nie je to obyčajný súbor (priečinok ani balík .app sa nedá použiť; vyberte program vo vnútri)")
        guard (info.st_mode & S_IFMT) == S_IFREG else { return notFile }
        guard let resolved = real(path), let target = statOf(resolved) else { return L("súbor neexistuje") }
        guard (target.st_mode & S_IFMT) == S_IFREG else { return notFile }
        guard accepted.contains(baseName(path)) else { return L("názov súboru nezodpovedá programu") }
        guard access(path, X_OK) == 0 else { return L("súbor nie je spustiteľný") }
        guard trusted(path, uid: uid) else {
            return L("súbor alebo jeho priečinok nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie byť zapisovateľný pre iných)")
        }
        return nil
    }

    /// (použitá cesta, dôvod, prečo nastavená cesta neplatí).
    static func status(_ tool: String, uid: uid_t? = nil) -> (path: String?, reason: String?) {
        let paths = stored()
        var chosen = paths[tool]
        if chosen == nil, let main = companions[tool], let mainPath = paths[main] {
            let sibling = ((mainPath as NSString).deletingLastPathComponent as NSString).appendingPathComponent(tool)
            if problem(tool: tool, path: sibling, uid: uid) != nil { return (nil, nil) }
            chosen = sibling
        }
        guard let path = chosen else { return (nil, nil) }
        if let reason = problem(tool: tool, path: path, uid: uid) { return (nil, reason) }
        return (path, nil)
    }

    static func custom(_ tool: String) -> String? { status(tool).path }

    /// Podľa mena programu, ktoré hľadá volajúci (7zz, libreoffice…); holé meno bez priečinka.
    static func customForName(_ name: String) -> String? {
        guard !name.contains("/"), let tool = names.first(where: { $0.value.contains(name.lowercased()) })?.key else { return nil }
        return custom(tool)
    }

    /// Nový obsah nastavenia po zmene: (JSON, nil) alebo (nil, dôvod). `path` nil = vrátiť predvolené.
    static func changed(tool: String, path: String?, uid: uid_t? = nil) -> (json: String?, reason: String?) {
        guard names[tool] != nil else { return (nil, L("neznámy nástroj")) }
        var current = stored()
        if let path {
            if let reason = problem(tool: tool, path: path, uid: uid) { return (nil, reason) }
            current[tool] = path
        } else {
            current.removeValue(forKey: tool)
        }
        guard let data = try? JSONSerialization.data(withJSONObject: current, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return (nil, L("neznámy nástroj")) }
        return (text, nil)
    }

    static func save(_ json: String) {
        if overrideStored != nil { overrideStored = parse(json); return }   // testy
        UserDefaults.standard.set(json, forKey: key)
    }
}
#endif
