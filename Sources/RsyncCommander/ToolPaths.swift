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
import Darwin.membership   // mbr_uuid_to_id (ACL)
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
        guard let passwdText = passwd ?? readLocal("/etc/passwd"), let groupText = group ?? readLocal("/etc/group") else { return false }
        var mine: [String]?
        for line in lines(passwdText) where line.utf8.first != 0x23 {
            let fields = splitBytes(line, 0x3A)
            guard fields.count >= 4, let uid = asciiID(fields[2]), let primary = asciiID(fields[3]) else { continue }
            if primary == UInt64(gid) && uid != UInt64(me) { return false }
            if uid == UInt64(me) { if mine != nil { return false }; mine = fields }
        }
        guard let user = mine, asciiID(user[3]) == UInt64(gid) else { return false }
        var found = false
        for line in lines(groupText) where line.utf8.first != 0x23 {
            let fields = splitBytes(line, 0x3A)
            guard fields.count >= 4, let id = asciiID(fields[2]), id == UInt64(gid) else { continue }
            let members = splitBytes(fields[3], 0x2C).map { trimmed($0) }.filter { !$0.isEmpty && !sameBytes($0, user[0]) }
            if found || !sameBytes(fields[0], user[0]) || !members.isEmpty { return false }
            found = true
        }
        return found
    }

    // MARK: Pomocné funkcie nad bajtmi UTF-8 (Character by zlepil „/“ alebo „:“ s kombinujúcim znakom, a „\r\n“ je jeden Character)

    static let localFileCap = 2_000_000

    static func readLocal(_ path: String) -> String? {
        guard let data = FileManager.default.contents(atPath: path), data.count <= localFileCap else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func splitBytes(_ text: String, _ separator: UInt8) -> [String] {
        text.utf8.split(separator: separator, omittingEmptySubsequences: false).map { String(decoding: $0, as: UTF8.self) }
    }

    /// Riadky podľa \n; koncové \r sa odstráni.
    static func lines(_ text: String) -> [String] {
        splitBytes(text, 0x0A).map { line in
            var bytes = Array(line.utf8)
            if bytes.last == 0x0D { bytes.removeLast() }
            return String(decoding: bytes, as: UTF8.self)
        }
    }

    static func sameBytes(_ a: String, _ b: String) -> Bool { Array(a.utf8) == Array(b.utf8) }

    /// Orezanie medzier (ASCII) na okrajoch, ako `str.strip()` pre bežné medzery.
    static func trimmed(_ text: String) -> String {
        var bytes = Array(text.utf8)
        let spaces: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0B, 0x0C, 0x0D]
        while let last = bytes.last, spaces.contains(last) { bytes.removeLast() }
        while let first = bytes.first, spaces.contains(first) { bytes.removeFirst() }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// uid/gid: len ASCII číslice, 1 až 10 znakov (rovnako ako Python `[0-9]{1,10}`).
    static func asciiID(_ text: String) -> UInt64? {
        let bytes = Array(text.utf8)
        guard (1...10).contains(bytes.count), bytes.allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }) else { return nil }
        return UInt64(String(decoding: bytes, as: UTF8.self))
    }

    static func isAbsolute(_ path: String) -> Bool { path.utf8.first == 0x2F }

    /// Zápis pre skupinu: root-vlastnený priečinok (takto sa skupine dôveruje ako správcovia), na macOS môj priečinok skupiny admin
    /// (Homebrew), a moja súkromná skupina.
    private static func groupWriteOK(_ info: stat, _ me: uid_t) -> Bool {
        if info.st_mode & 0o020 == 0 || info.st_uid == 0 { return true }
        #if os(macOS)
        if info.st_uid == me && info.st_gid == adminGid { return true }
        #endif
        return info.st_uid == me && privateGroup(info.st_gid, me)
    }

    // MARK: ACL (port rsc_paths._acl_problem)

    struct ACLEntry {
        var allow: Bool
        var inheritOnly: Bool
        var rights: UInt64
        var user: Bool?   // nil = nedá sa zistiť, komu patrí
        var id: UInt32
    }

    /// zápis dát/add_file (1<<2), delete (1<<4), append/add_subdirectory (1<<5), delete_child (1<<6), writesecurity (1<<12), chown (1<<13)
    static let aclDangerous: UInt64 = 1 << 2 | 1 << 4 | 1 << 5 | 1 << 6 | 1 << 12 | 1 << 13

    /// Dáva niektorý povoľovací záznam nebezpečné právo niekomu inému než mne, rootovi (a, ak `adminOK`, skupine admin)?
    /// Zamietacie záznamy („everyone deny delete“ na domovskom priečinku) a záznamy len na dedenie sa na objekt nevzťahujú.
    static func aclAllowsOthers(_ entries: [ACLEntry], _ me: uid_t, adminOK: Bool) -> Bool {
        entries.contains { entry in
            if !entry.allow || entry.inheritOnly || entry.rights & aclDangerous == 0 { return false }
            if entry.user == true && (entry.id == 0 || entry.id == me) { return false }
            if entry.user == false && entry.id == adminGid && adminOK { return false }
            return true
        }
    }

    /// Len pre testy: nahradí čítanie ACL. nil = ACL sa nedá prečítať.
    nonisolated(unsafe) static var aclReader: (String, Bool) -> [ACLEntry]? = { defaultACL($0, follow: $1) }

    #if os(macOS)
    /// Bez ACL prázdne pole, iná chyba nil. Volá sa až po úspešnom stat/lstat, takže ENOENT tu znamená „bez ACL“.
    static func defaultACL(_ path: String, follow: Bool) -> [ACLEntry]? {
        errno = 0
        guard let acl = follow ? acl_get_file(path, ACL_TYPE_EXTENDED) : acl_get_link_np(path, ACL_TYPE_EXTENDED) else {
            return errno == ENOENT || errno == ENOTSUP || errno == EOPNOTSUPP ? [] : nil
        }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        var result: [ACLEntry] = []
        var entry: acl_entry_t?
        var which = ACL_FIRST_ENTRY.rawValue
        while acl_get_entry(acl, which, &entry) == 0, let current = entry {
            which = ACL_NEXT_ENTRY.rawValue
            var tag = ACL_UNDEFINED_TAG
            var rights: acl_permset_mask_t = 0
            var flags: acl_flagset_t?
            guard acl_get_tag_type(current, &tag) == 0, acl_get_permset_mask_np(current, &rights) == 0,
                  acl_get_flagset_np(UnsafeMutableRawPointer(current), &flags) == 0, let flagset = flags else { return nil }
            let inheritOnly = acl_get_flag_np(flagset, ACL_ENTRY_ONLY_INHERIT)
            if inheritOnly < 0 { return nil }
            var item = ACLEntry(allow: tag != ACL_EXTENDED_DENY, inheritOnly: inheritOnly != 0, rights: UInt64(rights), user: nil, id: 0)
            if let qualifier = acl_get_qualifier(current) {
                var id: id_t = 0
                var type: Int32 = -1
                if mbr_uuid_to_id(qualifier.assumingMemoryBound(to: UInt8.self), &id, &type) == 0 && (type == 0 || type == 1) {
                    item.user = type == 0
                    item.id = id
                }
                acl_free(qualifier)
            }
            result.append(item)
        }
        return result
    }
    #else
    /// Linux: POSIX ACL sa len zistí (xattr system.posix_acl_access); jeho prítomnosť je jeden „neznámy“ záznam.
    static func defaultACL(_ path: String, follow: Bool) -> [ACLEntry]? {
        typealias GetXattr = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>, UnsafeMutableRawPointer?, Int) -> Int
        guard let symbol = dlsym(dlopen(nil, RTLD_NOW), follow ? "getxattr" : "lgetxattr") else { return nil }
        if unsafeBitCast(symbol, to: GetXattr.self)(path, "system.posix_acl_access", nil, 0) >= 0 {
            return [ACLEntry(allow: true, inheritOnly: false, rights: aclDangerous, user: nil, id: 0)]
        }
        return errno == ENODATA || errno == ENOTSUP || errno == EOPNOTSUPP ? [] : nil
    }
    #endif

    /// Pustí ACL zapisovať aj niekoho iného? Skupine admin sa dôveruje len tam, kde už teraz: pri priečinku roota alebo mojom.
    /// Linux: ACL spolu so zápisom pre skupinu (maska ACL) ruší aj výnimku pre súkromnú skupinu a priečinok roota.
    private static func aclProblem(_ path: String, _ info: stat, _ me: uid_t, follow: Bool = true) -> (unsafe: Bool, unreadable: Bool) {
        #if !os(macOS)
        if !follow || info.st_mode & 0o020 == 0 { return (false, false) }
        #endif
        guard let entries = aclReader(path, follow) else { return (false, true) }
        let adminOK = (info.st_mode & S_IFMT) != S_IFREG && (info.st_uid == 0 || info.st_uid == me)
        return (aclAllowsOthers(entries, me, adminOK: adminOK), false)
    }

    private static func dirProblem(_ folder: String, _ me: uid_t, strict: Bool) -> String? {
        guard let info = statOf(folder), (info.st_mode & S_IFMT) == S_IFDIR else { return L("súbor alebo jeho priečinok nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie byť zapisovateľný pre iných)") }
        if info.st_uid != 0 && info.st_uid != me { return L("\(folder) nepatrí vám ani rootovi.") }
        if info.st_mode & 0o002 != 0 && (strict || !(info.st_mode & 0o1000 != 0 && info.st_uid == 0)) { return L("Priečinok \(folder) je zapisovateľný pre skupinu alebo ostatných.") }
        if !groupWriteOK(info, me) { return L("Priečinok \(folder) je zapisovateľný pre skupinu alebo ostatných.") }
        let acl = aclProblem(folder, info, me)
        if acl.unreadable { return L("súbor alebo jeho priečinok nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie byť zapisovateľný pre iných)") }
        if acl.unsafe { return L("Priečinok \(folder) je zapisovateľný pre skupinu alebo ostatných.") }
        return nil
    }

    /// Prejde každý článok cesty od koreňa (aj odkazy na priečinky v ľubovoľnej hĺbke, vnorené odkazy, najviac `hops` skokov).
    private static func chainProblem(_ path: String, _ me: uid_t) -> (problem: String?, real: String) {
        let fail = L("súbor alebo jeho priečinok nie je dôveryhodný (musí patriť vám alebo správcovi a nesmie byť zapisovateľný pre iných)")
        var resolved = "/"
        var count = 0
        var stack = Array(splitBytes(path, 0x2F).reversed())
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
                let acl = aclProblem(candidate, info, me, follow: false)
                if acl.unreadable { return (fail, candidate) }
                if acl.unsafe { return (L("Súbor \(candidate) je zapisovateľný pre skupinu alebo ostatných."), candidate) }
                if noOwnerDetector(resolved) { return (noOwnerReason(), candidate) }
                guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: candidate) else { return (fail, candidate) }
                if isAbsolute(target) { resolved = "/" }
                stack.append(contentsOf: splitBytes(target, 0x2F).reversed())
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
        guard isAbsolute(path) else { return fail }
        let chain = chainProblem(path, me)
        if let problem = chain.problem { return problem }
        let file = chain.real
        if noOwnerDetector(file) { return noOwnerReason() }   // aj pre programy nájdené automaticky (rclone, Ollama)
        guard let info = statOf(file), (info.st_mode & S_IFMT) == S_IFREG, access(file, X_OK) == 0 else { return fail }
        if let problem = dirProblem((file as NSString).deletingLastPathComponent, me, strict: true) { return problem }
        if info.st_uid != 0 && info.st_uid != me { return L("\(file) nepatrí vám ani rootovi.") }
        if info.st_mode & 0o002 != 0 || (info.st_mode & 0o020 != 0 && !(info.st_uid == me && privateGroup(info.st_gid, me))) {
            return L("Súbor \(file) je zapisovateľný pre skupinu alebo ostatných.")
        }
        let acl = aclProblem(file, info, me)
        if acl.unreadable { return fail }
        if acl.unsafe { return L("Súbor \(file) je zapisovateľný pre skupinu alebo ostatných.") }
        return nil
    }

    static func trusted(_ path: String, uid: uid_t? = nil) -> Bool { trustProblem(path, uid: uid) == nil }

    // MARK: Disk bez vlastníkov súborov a sieťový disk

    /// Zrkadlí rsc_paths.NO_OWNER_FS (Linux ho používa v Pythone; tu je tabuľka rovnaká, aby sa nerozišla).
    static let noOwnerFS: Set<String> = [
        "vfat", "exfat", "ntfs", "ntfs3", "fuseblk", "msdos",
        "cifs", "smb3", "smbfs", "nfs", "nfs4", "9p", "afpfs", "webdav", "davfs", "fuse.davfs2", "ceph", "glusterfs", "lustre", "afs",
        "fuse.sshfs", "fusefs", "macfuse", "fuse.rclone", "fuse.gvfsd-fuse", "virtiofs", "vboxsf", "fuse.vmhgfs-fuse", "prl_fs",
    ]

    static func noOwnerReason() -> String { L("Disk bez vlastníkov súborov alebo sieťový disk: program na ňom by sa dal podmeniť. Skopírujte si ho na miestny disk.") }

    static func defaultNoOwner(_ real: String) -> Bool {
        #if os(macOS)
        var fs = statfs()
        guard statfs(real, &fs) == 0 else { return false }
        let name = withUnsafePointer(to: &fs.f_fstypename) { pointer in
            pointer.withMemoryRebound(to: CChar.self, capacity: 16) { String(cString: $0) }
        }
        // bez vlastníkov súborov (MNT_IGNORE_OWNERSHIP), nie miestny (MNT_LOCAL chýba: sieť, FUSE) alebo známy typ
        return fs.f_flags & 0x00200000 != 0 || fs.f_flags & 0x00001000 == 0 || noOwnerFS.contains(name.lowercased())
        #else
        return false
        #endif
    }

    /// Riadiace znaky (C0, DEL, C1), U+2028/2029 a riadiace znaky smeru písma; výslovné množiny rovnako ako rsc_paths._BAD_RANGES.
    /// ZWJ, ZWNJ, U+00AD a selektory variantov sú povolené (emoji, perčina, indické písma).
    static let badRanges: [ClosedRange<UInt32>] = [0x0000...0x001F, 0x007F...0x009F, 0x061C...0x061C, 0x200E...0x200F, 0x2028...0x2029, 0x202A...0x202E, 0x2066...0x2069]

    static func badChars(_ path: String) -> Bool {
        path.unicodeScalars.contains { scalar in badRanges.contains { $0.contains(scalar.value) } }
    }

    /// „long“ (viac než maxPath bajtov UTF-8), „chars“ alebo „ok“, v tomto poradí; rovnaká tabuľka prípadov ako v Pythone (path_verdict).
    static func pathVerdict(_ path: String) -> String {
        if path.utf8.count > maxPath { return "long" }
        return badChars(path) ? "chars" : "ok"
    }

    /// Prečo sa cesta nedá použiť (už preložený text), alebo nil, keď je v poriadku.
    static func problem(tool: String, path: String, uid: uid_t? = nil) -> String? {
        guard let accepted = names[tool] else { return L("neznámy nástroj") }
        switch pathVerdict(path) {
        case "long": return L("cesta je príliš dlhá")
        case "chars": return L("cesta obsahuje nepovolené znaky")
        default: break
        }
        guard isAbsolute(path) else { return L("cesta musí byť úplná (absolútna)") }
        guard let info = statOf(path) else { return L("súbor neexistuje") }
        let notFile = L("nie je to obyčajný súbor (priečinok ani balík .app sa nedá použiť; vyberte program vo vnútri)")
        guard (info.st_mode & S_IFMT) == S_IFREG else { return notFile }
        guard let resolved = real(path), let target = statOf(resolved) else { return L("súbor neexistuje") }
        guard (target.st_mode & S_IFMT) == S_IFREG else { return notFile }
        guard accepted.contains(baseName(path)) else { return L("názov súboru nezodpovedá programu") }
        guard access(path, X_OK) == 0 else { return L("súbor nie je spustiteľný") }
        if noOwnerDetector(resolved) { return noOwnerReason() }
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
