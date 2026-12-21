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
    static let maxSetting = 64 * 1024
    static let maxPath = 4096

    /// id nástroja → prijateľné mená súboru (malými písmenami); rovnaká tabuľka ako rsc_paths.TOOL_NAMES.
    /// whisper-cli: len mená whisper.cpp; „whisper“ je zvyčajne Python openai-whisper s inými argumentmi.
    static let names: [String: [String]] = [
        "ffmpeg": ["ffmpeg"], "ffprobe": ["ffprobe"], "mkvmerge": ["mkvmerge"], "mkvextract": ["mkvextract"],
        "qpdf": ["qpdf"], "gs": ["gs", "gswin64c", "gswin32c"], "pdftotext": ["pdftotext"], "pdftoppm": ["pdftoppm"],
        "pdfinfo": ["pdfinfo"], "pdfunite": ["pdfunite"], "tesseract": ["tesseract"],
        "whisper-cli": ["whisper-cli", "whisper-cpp"], "rclone": ["rclone"], "ollama": ["ollama"], "git": ["git"],
        "soffice": ["soffice", "libreoffice"], "7z": ["7zz", "7z", "7za"], "bsdtar": ["bsdtar"],
    ]
    /// Spoločník leží vedľa hlavného programu (MKVToolNix, ffmpeg): bez vlastnej cesty sa berie súbor v jeho priečinku.
    static let companions = ["mkvextract": "mkvmerge", "ffprobe": "ffmpeg"]
    static let adminGid: gid_t = 80   // macOS: skupina „admin“
    static let hops = 40

    /// Len pre testy: nahradí uložené nastavenie.
    nonisolated(unsafe) static var overrideStored: [String: Any]?
    /// Len pre testy: je súbor na disku bez vlastníkov alebo na sieťovom disku?
    nonisolated(unsafe) static var noOwnerDetector: (String) -> Bool = { defaultNoOwner($0) }

    /// Uložené položky {id: cesta alebo {"path","shared"}}; pokazené alebo príliš veľké nastavenie = žiadne.
    static func storedRaw() -> [String: Any] {
        if let overrideStored { return overrideStored }
        return parseRaw(UserDefaults.standard.string(forKey: key))
    }

    static func parseRaw(_ text: String?) -> [String: Any] {
        guard let text, text.utf8.count <= maxSetting, let data = text.data(using: .utf8),
              let parsed = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        return parsed.filter { names[$0.key] != nil }
    }

    static func stored() -> [String: String] {
        var result: [String: String] = [:]
        for (tool, value) in storedRaw() {
            let path = (value as? String) ?? ((value as? [String: Any])?["path"] as? String)
            if let path, !path.trimmingCharacters(in: .whitespaces).isEmpty { result[tool] = path }
        }
        return result
    }

    static func baseName(_ path: String) -> String { ((path as NSString).lastPathComponent).lowercased() }

    // MARK: Kontrola dôveryhodnosti (port rsc_paths.trust_problem)

    private static func statOf(_ path: String) -> stat? {
        var info = stat()
        return stat(path, &info) == 0 ? info : nil
    }

    private static func lstatOf(_ path: String) -> stat? {
        var info = stat()
        return lstat(path, &info) == 0 ? info : nil
    }

    private static func real(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// Moja vlastná skupina (umask 002): vyžaduje POZITÍVNY dôkaz z lokálnych súborov (/etc/passwd, /etc/group) – názov skupiny = moje
    /// meno, gid = moja primárna skupina, žiadny iný člen ani iný používateľ s touto primárnou skupinou. Účty z adresárovej služby
    /// sa pri výpise nemusia objaviť, takže „nikoho iného som nenašiel“ nič nedokazuje. Na macOS súkromné skupiny neexistujú
    /// (staff je spoločná), tam nikdy. `passwd`/`group` = obsah súborov (pre testy).
    static func privateGroup(_ gid: gid_t, _ me: uid_t, passwd: String? = nil, group: String? = nil, mac: Bool? = nil) -> Bool {
        #if os(macOS)
        let isMac = mac ?? true
        #else
        let isMac = mac ?? false
        #endif
        if isMac { return false }
        guard let passwdText = passwd ?? (try? String(contentsOfFile: "/etc/passwd", encoding: .utf8)),
              let groupText = group ?? (try? String(contentsOfFile: "/etc/group", encoding: .utf8)) else { return false }
        var mine: [Substring]?
        for line in passwdText.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: ":", omittingEmptySubsequences: false)
            guard fields.count >= 4, let uid = UInt32(fields[2]), let primary = UInt32(fields[3]) else { continue }
            if primary == gid && uid != me { return false }
            if uid == me { if mine != nil { return false }; mine = fields }
        }
        guard let user = mine, UInt32(user[3]) == gid else { return false }
        var found = false
        for line in groupText.split(separator: "\n") where !line.hasPrefix("#") {
            let fields = line.split(separator: ":", omittingEmptySubsequences: false)
            guard fields.count >= 4, let id = UInt32(fields[2]), id == gid else { continue }
            let members = fields[3].split(separator: ",").filter { $0 != user[0] }
            if found || fields[0] != user[0] || !members.isEmpty { return false }
            found = true
        }
        return found
    }

    /// Zápis pre skupinu: root-vlastnený priečinok (takto sa skupine dôveruje ako správcovia), na macOS môj priečinok skupiny admin
    /// (Homebrew), a moja súkromná skupina.
    private static func groupWriteOK(_ info: stat, _ me: uid_t) -> Bool {
        if info.st_mode & 0o020 == 0 || info.st_uid == 0 { return true }
        #if os(macOS)
        if info.st_uid == me && info.st_gid == adminGid { return true }
        #endif
        return info.st_uid == me && privateGroup(info.st_gid, me)
    }

    private static func dirProblem(_ folder: String, _ me: uid_t, strict: Bool) -> String? {
        guard let info = statOf(folder), (info.st_mode & S_IFMT) == S_IFDIR else { return L("súbor alebo jeho priečinok nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie byť zapisovateľný pre iných)") }
        if info.st_uid != 0 && info.st_uid != me { return L("\(folder) nepatrí vám ani rootovi.") }
        if info.st_mode & 0o002 != 0 && (strict || !(info.st_mode & 0o1000 != 0 && info.st_uid == 0)) { return L("Priečinok \(folder) je zapisovateľný pre skupinu alebo ostatných.") }
        if !groupWriteOK(info, me) { return L("Priečinok \(folder) je zapisovateľný pre skupinu alebo ostatných.") }
        return nil
    }

    /// Prejde každý článok cesty od koreňa (aj odkazy na priečinky v ľubovoľnej hĺbke, vnorené odkazy, najviac `hops` skokov).
    private static func chainProblem(_ path: String, _ me: uid_t) -> (problem: String?, real: String) {
        let fail = L("súbor alebo jeho priečinok nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie byť zapisovateľný pre iných)")
        var resolved = "/"
        var count = 0
        var stack = Array(path.split(separator: "/", omittingEmptySubsequences: false).map(String.init).reversed())
        while let part = stack.popLast() {
            if part.isEmpty || part == "." { continue }
            if let problem = dirProblem(resolved, me, strict: false) { return (problem, resolved) }
            if part == ".." { resolved = (resolved as NSString).deletingLastPathComponent; if resolved.isEmpty { resolved = "/" }; continue }
            let candidate = (resolved as NSString).appendingPathComponent(part)
            guard let info = lstatOf(candidate) else { return (fail, candidate) }
            if (info.st_mode & S_IFMT) == S_IFLNK {
                count += 1
                if count > hops { return (fail, candidate) }
                if let problem = dirProblem(resolved, me, strict: true) { return (problem, candidate) }
                if info.st_uid != 0 && info.st_uid != me { return (L("\(candidate) nepatrí vám ani rootovi."), candidate) }
                guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: candidate) else { return (fail, candidate) }
                if target.hasPrefix("/") { resolved = "/" }
                stack.append(contentsOf: target.split(separator: "/", omittingEmptySubsequences: false).map(String.init).reversed())
            } else {
                resolved = candidate
            }
        }
        return (nil, resolved)
    }

    /// Prečo sa súbor nemá spustiť (už preložený text), alebo nil (to isté pravidlo ako rsc_cloud._usable v Pythone).
    static func trustProblem(_ path: String, uid: uid_t? = nil) -> String? {
        let me = uid ?? getuid()
        let fail = L("súbor alebo jeho priečinok nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie byť zapisovateľný pre iných)")
        guard path.hasPrefix("/") else { return fail }
        let chain = chainProblem(path, me)
        if let problem = chain.problem { return problem }
        let file = chain.real
        guard let info = statOf(file), (info.st_mode & S_IFMT) == S_IFREG, access(file, X_OK) == 0 else { return fail }
        if let problem = dirProblem((file as NSString).deletingLastPathComponent, me, strict: true) { return problem }
        if info.st_uid != 0 && info.st_uid != me { return L("\(file) nepatrí vám ani rootovi.") }
        if info.st_mode & 0o002 != 0 || (info.st_mode & 0o020 != 0 && !(info.st_uid == me && privateGroup(info.st_gid, me))) {
            return L("Súbor \(file) je zapisovateľný pre skupinu alebo ostatných.")
        }
        return nil
    }

    static func trusted(_ path: String, uid: uid_t? = nil) -> Bool { trustProblem(path, uid: uid) == nil }

    // MARK: Disk bez vlastníkov súborov a sieťový disk

    static let noOwnerFS: Set<String> = ["vfat", "exfat", "ntfs", "ntfs3", "fuseblk", "msdos", "cifs", "smb3", "nfs", "nfs4", "9p", "fuse.sshfs",
                                         "smbfs", "afpfs", "webdav", "fusefs", "macfuse"]

    static func defaultNoOwner(_ real: String) -> Bool {
        #if os(macOS)
        var fs = statfs()
        guard statfs(real, &fs) == 0 else { return false }
        let name = withUnsafePointer(to: &fs.f_fstypename) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 16) { String(cString: $0) }
        }
        return fs.f_flags & 0x00200000 != 0 || noOwnerFS.contains(name.lowercased())   // MNT_IGNORE_OWNERSHIP
        #else
        return false
        #endif
    }

    private static func badChars(_ path: String) -> Bool {
        path.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) || $0.value == 0x2028 || $0.value == 0x2029 }
    }

    /// Prečo sa cesta nedá použiť (už preložený text), alebo nil, keď je v poriadku.
    static func problem(tool: String, path: String, uid: uid_t? = nil) -> String? {
        guard let accepted = names[tool] else { return L("neznámy nástroj") }
        guard path.utf8.count <= maxPath else { return L("cesta je príliš dlhá") }
        guard !badChars(path) else { return L("cesta obsahuje nepovolené znaky") }
        guard path.hasPrefix("/") else { return L("cesta musí byť úplná (absolútna)") }
        guard let info = statOf(path) else { return L("súbor neexistuje") }
        let notFile = L("nie je to obyčajný súbor (priečinok ani balík .app sa nedá použiť; vyberte program vo vnútri)")
        guard (info.st_mode & S_IFMT) == S_IFREG else { return notFile }
        guard let resolved = real(path), let target = statOf(resolved) else { return L("súbor neexistuje") }
        guard (target.st_mode & S_IFMT) == S_IFREG else { return notFile }
        guard accepted.contains(baseName(path)) else { return L("názov súboru nezodpovedá programu") }
        guard access(path, X_OK) == 0 else { return L("súbor nie je spustiteľný") }
        if noOwnerDetector(resolved) { return L("Disk bez vlastníkov súborov alebo sieťový disk: skopírujte si program do svojho domovského priečinka.") }
        return trustProblem(path, uid: uid)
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
        var current = storedRaw()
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
        if overrideStored != nil { overrideStored = parseRaw(json); return }   // testy
        UserDefaults.standard.set(json, forKey: key)
    }
}
#endif
