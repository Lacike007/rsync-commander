import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Sieťové disky (SMB, AFP, NFS, WebDAV): rozpoznanie a poistka, aby prenos na disk, ktorý medzičasom zmizol,
/// nezapísal nič na tento počítač.
enum NetworkVolumes {
    struct Mount: Equatable {
        let point: String
        let type: String
        let network: Bool
        /// Odkiaľ je disk pripojený (statfs f_mntfromname, v /proc/self/mounts prvé pole): //pouzivatel@server/zdielanie.
        var source: String = ""
    }

    // Rovnaký zoznam ako NETWORK_FSTYPES v okne na Linuxe a Windowse (linux/rsync_commander.py).
    static let networkTypes: Set<String> = ["smbfs", "afpfs", "nfs", "nfs4", "webdav", "cifs", "smb3", "davfs", "ncpfs",
                                            "fuse.sshfs", "fuse.gvfsd-fuse", "fuse.davfs", "fuse.davfs2", "fuse.rclone",
                                            "fuse.afpfs", "fuse.smbnetfs", "fuse.curlftpfs", "ceph", "glusterfs",
                                            "9p", "fuse.s3fs", "fuse.glusterfs"]

    /// Je to sieťový súborový systém? Obyčajný „fuse“ s adresou http(s):// ako zdrojom je tiež sieť (WebDAV cez FUSE).
    static func isNetworkType(_ type: String, source: String) -> Bool {
        if networkTypes.contains(type) || type.hasPrefix("nfs") { return true }
        let lower = source.lowercased()
        return type == "fuse" && (lower.hasPrefix("http://") || lower.hasPrefix("https://"))
    }

    /// Pripojené disky podľa tabuľky systému – bez čakania na server (MNT_NOWAIT), zaseknutý disk nič nezdrží.
    static func mounts() -> [Mount] {
        #if canImport(Darwin)
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return [] }
        let capacity = Int(count) + 4
        let buffer = UnsafeMutablePointer<statfs>.allocate(capacity: capacity)
        defer { buffer.deallocate() }
        let filled = getfsstat(buffer, Int32(capacity * MemoryLayout<statfs>.stride), MNT_NOWAIT)
        guard filled > 0 else { return [] }
        return (0..<Int(filled)).map { index in
            var fs = buffer[index]
            let point = withUnsafeBytes(of: &fs.f_mntonname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            let type = withUnsafeBytes(of: &fs.f_fstypename) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            // Bez príznaku „local“ je disk vzdialený (to isté hlási volumeIsLocalKey); autofs je len mapa.
            let remote = fs.f_flags & UInt32(MNT_LOCAL) == 0 && !["autofs", "devfs", "nullfs"].contains(type)
            let source = withUnsafeBytes(of: &fs.f_mntfromname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            return Mount(point: point, type: type, network: isNetworkType(type, source: source) || remote, source: source)
        }
        #elseif os(Linux)
        guard let data = FileManager.default.contents(atPath: "/proc/self/mounts") else { return [] }
        return parseMounts(data)
        #else
        return []
        #endif
    }

    /// Tabuľka pripojených diskov z Linuxu (/proc/self/mounts) po riadkoch; riadok s neplatným UTF-8 (názov prípojného
    /// bodu s cudzím bajtom) sa prečíta zhovievavo, nezahodí sa celá tabuľka (inak by prenos nemal žiadnu stráž).
    static func parseMounts(_ data: Data) -> [Mount] {
        data.split(separator: 0x0A, omittingEmptySubsequences: true).compactMap { rawLine in
            let line = String(decoding: rawLine, as: UTF8.self)
            let fields = line.split(separator: " ")
            guard fields.count >= 3 else { return nil }
            // Medzery, nové riadky a iné znaky v ceste sú zapísané ako \040, \012 a pod.
            let point = unescapeMount(String(fields[1]))
            let type = String(fields[2])
            let source = unescapeMount(String(fields[0]))
            return Mount(point: point, type: type, network: isNetworkType(type, source: source), source: source)
        }
    }

    /// Osmičkové zápisy \NNN z tabuľky pripojených diskov (\040 medzera, \012 nový riadok, \134 spätná lomka).
    static func unescapeMount(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        var bytes: [UInt8] = []
        let raw = Array(text.utf8)
        var index = 0
        while index < raw.count {
            if raw[index] == 0x5C, index + 3 < raw.count,
               raw[(index + 1)...(index + 3)].allSatisfy({ $0 >= 0x30 && $0 <= 0x37 }),
               let value = UInt8(String(decoding: raw[(index + 1)...(index + 3)], as: UTF8.self), radix: 8) {
                bytes.append(value)
                index += 4
            } else {
                bytes.append(raw[index])
                index += 1
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Macová súborová schéma nerozlišuje veľkosť písmen (APFS, SMB); inde áno.
    static let caseInsensitive: Bool = {
        #if os(macOS)
        return true
        #else
        return false
        #endif
    }()

    private static func fold(_ text: String) -> String { caseInsensitive ? text.lowercased() : text }

    /// Rovnaký prípojný bod (na Macu bez ohľadu na veľkosť písmen: /Volumes/nas = /Volumes/NAS).
    static func samePoint(_ a: String, _ b: String) -> Bool { fold(a) == fold(b) }

    /// Identita servera a zdieľania z „odkiaľ je pripojený“: „server|zdielanie“ (server malými písmenami, bez
    /// používateľa; zdieľanie na Macu malými). Prázdna, ak tvar nepoznáme (vtedy sa server neporovnáva).
    static func identity(_ source: String) -> String {
        let text = source.trimmingCharacters(in: .whitespaces)
        var host = "", share = ""
        func split(_ rest: Substring) {
            let parts = rest.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            host = String(parts.first ?? "")
            share = parts.count > 1 ? String(parts[1]) : ""
        }
        if text.hasPrefix("//") {
            split(text.dropFirst(2))
        } else if let range = text.range(of: "://") {
            split(text[range.upperBound...])
        } else if !text.hasPrefix("/"), let colon = text.firstIndex(of: ":"), !text[..<colon].contains("/") {
            host = String(text[..<colon])
            share = String(text[text.index(after: colon)...])
        } else {
            return ""
        }
        if let at = host.lastIndex(of: "@") { host = String(host[host.index(after: at)...]) }
        if let colon = host.lastIndex(of: ":"), !host.hasPrefix("["), host[host.index(after: colon)...].allSatisfy(\.isNumber) {
            host = String(host[..<colon])
        }
        share = (share.removingPercentEncoding ?? share).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        host = normalizedHost(host)
        guard !host.isEmpty else { return "" }
        return host + "|" + fold(share)
    }

    /// Názov servera bez rozdielu v tvare: malé písmená, bez „.local“ a „._smb._tcp.local“ (nas = NAS.local =
    /// NAS._smb._tcp.local). IP adresy ostávajú presné (prípony sa ich netýkajú).
    static func normalizedHost(_ host: String) -> String {
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        for suffix in ["._smb._tcp.local", "._afpovertcp._tcp.local", ".local"] where name.hasSuffix(suffix) && name.count > suffix.count {
            name = String(name.dropLast(suffix.count))
            break
        }
        return name
    }

    /// Identita z názvu priečinka v gvfs (smb-share:server=nas,share=data; sftp:host=nas,user=ja).
    static func gvfsIdentity(_ name: String) -> String {
        guard let colon = name.firstIndex(of: ":") else { return "" }
        var values: [String: String] = [:]
        for part in name[name.index(after: colon)...].split(separator: ",") {
            let pair = part.split(separator: "=", maxSplits: 1)
            if pair.count == 2 { values[String(pair[0])] = String(pair[1]) }
        }
        func decode(_ text: String?) -> String { (text ?? "").removingPercentEncoding ?? (text ?? "") }
        let host = normalizedHost(decode(values["server"] ?? values["host"]))
        let share = decode(values["share"]).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return host.isEmpty ? "" : host + "|" + fold(share)
    }

    /// Identita pripojeného disku: pri gvfs z názvu priečinka, inak z toho, odkiaľ je pripojený.
    static func identity(of mount: Mount, root: String) -> String {
        mount.type == "fuse.gvfsd-fuse" && !samePoint(mount.point, root)
            ? gvfsIdentity((root as NSString).lastPathComponent) : identity(mount.source)
    }

    /// Leží cesta na disku s týmto koreňom (len reťazce, na disk sa nesiaha)?
    static func contains(_ root: String, _ path: String) -> Bool {
        root == "/" || path == root || path.hasPrefix(root.hasSuffix("/") ? root : root + "/")
    }

    /// Disk, na ktorom cesta leží: najdlhší bod pripojenia, ktorý je jej predponou. Pri viacerých záznamoch na tom
    /// istom mieste (pripojené cez seba) je viditeľný posledný v tabuľke.
    static func mount(containing path: String, in mounts: [Mount]) -> Mount? {
        var best: Mount?
        for item in mounts where contains(item.point, path) {
            if best == nil || item.point.count >= best!.point.count { best = item }
        }
        return best
    }

    private static func standardized(_ path: String) -> String {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL.path
    }

    /// Cesta bez odkazov (symlinkov); časť, ktorá ešte neexistuje (cieľ prenosu), sa len pripojí.
    /// Pre testy: zavolá sa pri každom rozbaľovaní odkazov (na ten sa pristupuje na disk).
    static var resolveHook: ((String) -> Void)?

    static func resolved(_ path: String, depth: Int = 0) -> String {
        if depth == 0 { resolveHook?(path) }
        #if os(Windows)
        return path
        #else
        var head = path
        var tail: [String] = []
        while head != "/" && !head.isEmpty && !FileManager.default.fileExists(atPath: head) {
            // Odkaz, ktorého cieľ zmizol (odpojený disk): ide sa za ním, aby bolo vidieť, kam patrí.
            if depth < 8, let target = try? FileManager.default.destinationOfSymbolicLink(atPath: head) {
                let absolute = target.hasPrefix("/") ? target : ((head as NSString).deletingLastPathComponent as NSString).appendingPathComponent(target)
                var result = resolved(URL(fileURLWithPath: absolute).standardizedFileURL.path, depth: depth + 1)
                for part in tail { result = (result as NSString).appendingPathComponent(part) }
                return result
            }
            tail.insert((head as NSString).lastPathComponent, at: 0)
            head = (head as NSString).deletingLastPathComponent
        }
        guard let real = realpath(head.isEmpty ? "/" : head, nil) else { return path }
        defer { free(real) }
        var result = String(cString: real)
        for part in tail { result = (result as NSString).appendingPathComponent(part) }
        return result
        #endif
    }

    /// Koreň sieťového disku, na ktorom cesta leží (napr. /Volumes/zdielane), inak nil. Najprv len podľa reťazca;
    /// odkazy sa rozbaľujú (s prístupom na disk) až vtedy, keď cesta podľa reťazca leží na lokálnom disku.
    static func networkRoot(of path: String, mounts: [Mount]? = nil, followLinks: Bool = true) -> String? {
        guard !path.isEmpty, !RsyncCommand.isRemote(path) else { return nil }
        let list = mounts ?? self.mounts()
        let plain = standardized(path)
        guard let found = mount(containing: plain, in: list) else { return nil }
        if found.network { return found.point }
        guard followLinks else { return nil }
        let real = resolved(plain)
        guard real != plain, let target = mount(containing: real, in: list), target.network else { return nil }
        return target.point
    }

    /// Korene z okna: JSON {"koreň": "server|zdieľanie"} (identita môže byť prázdna). Nil = neplatný vstup.
    static func parseRoots(_ text: String) -> (roots: [String], sources: [String: String]?)? {
        guard let data = text.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object.count <= 64 else { return nil }
        var sources: [String: String] = [:]
        for (root, value) in object {
            guard !root.isEmpty, !root.contains("\u{0}"), let identity = value as? String else { return nil }
            if !identity.isEmpty { sources[root] = identity }
        }
        return (object.keys.sorted(), sources.isEmpty ? nil : sources)
    }

    static func localPaths(_ options: JobOptions) -> [String] {
        (options.sources + [options.destination]).filter { !$0.isEmpty && !RsyncCommand.isRemote($0) }
    }

    /// Leží cesta na sieťovom disku (alebo na autofs, ktorého stat by disk pripojil)? Len podľa reťazcov a tabuľky.
    private static func onNetwork(_ path: String, _ mounts: [Mount]) -> Bool {
        var best: Mount?
        for item in mounts where contains(fold(item.point), fold(path)) {
            if best == nil || item.point.count >= best!.point.count { best = item }
        }
        return best.map { $0.network || $0.type == "autofs" } ?? false
    }

    /// Cesta s rozbalenými odkazmi po jednom (lstat a readlink len na lokálnych častiach): zastaví sa, len čo časť cesty
    /// leží na sieťovom disku alebo autofs – na nedostupný server sa tak nikdy nesiahne (realpath by mohol visieť).
    static func linkResolved(_ path: String, mounts: [Mount], hops: Int = 0) -> String {
        if hops == 0 { resolveHook?(path) }
        #if os(Windows)
        return path
        #else
        // Vlastné čistenie (., .., //): standardizedFileURL by z /private/var spravil späť /var – odkaz by sa točil dookola.
        // „..“ sa rieši až počas prechodu, keď je časť pred ním už bez odkazov (ako realpath).
        let expanded = (path as NSString).expandingTildeInPath
        let absolute = expanded.hasPrefix("/") ? expanded : FileManager.default.currentDirectoryPath + "/" + expanded
        let parts = absolute.split(separator: "/").map(String.init).filter { $0 != "." }
        var current = ""
        for (index, part) in parts.enumerated() {
            if part == ".." {
                current = (current as NSString).deletingLastPathComponent
                if current == "/" { current = "" }
                continue
            }
            let next = current + "/" + part
            let rest = parts[(index + 1)...].joined(separator: "/")
            if onNetwork(next, mounts) {
                // Ďalej sa na disk nesiaha; zvyšok sa len textovo vyčistí („..“), nech „/mnt/nas/../x“ nie je pod /mnt/nas.
                var clean: [String] = next.split(separator: "/").map(String.init)
                for piece in rest.split(separator: "/").map(String.init) where piece != "." {
                    if piece == ".." { if !clean.isEmpty { clean.removeLast() } } else { clean.append(piece) }
                }
                return "/" + clean.joined(separator: "/")
            }
            var info = stat()
            if hops < 40, lstat(next, &info) == 0, info.st_mode & S_IFMT == S_IFLNK,
               let target = try? FileManager.default.destinationOfSymbolicLink(atPath: next) {
                let base = target.hasPrefix("/") ? target : (current.isEmpty ? "/" : current) + "/" + target
                return linkResolved(rest.isEmpty ? base : base + "/" + rest, mounts: mounts, hops: hops + 1)
            }
            current = next
        }
        return current.isEmpty ? "/" : current
        #endif
    }

    /// Leží cesta pod koreňom (na Macu bez ohľadu na veľkosť písmen), aj cez odkaz, ktorého cieľ zmizol? Najprv len
    /// podľa reťazcov; odkazy sa rozbaľujú (prístup na disk) až keď reťazec nerozhodol a cesta ani koreň neležia na sieti.
    private static func lies(_ path: String, under root: String, mounts: [Mount]) -> Bool {
        let plain = standardized(path)
        if contains(fold(root), fold(plain)) { return true }
        if onNetwork(plain, mounts) { return false }
        let real = linkResolved(plain, mounts: mounts)
        if contains(fold(root), fold(real)) { return true }
        if mounts.contains(where: { samePoint($0.point, root) }) || onNetwork(root, mounts) { return false }
        let realRoot = linkResolved(root, mounts: mounts)
        return contains(fold(realRoot), fold(plain)) || contains(fold(realRoot), fold(real))
    }

    /// Korene sieťových diskov, ktoré prenos používa – zapamätajú sa pri vytvorení prenosu. Už zapamätané korene
    /// sa zlúčia s nájdenými a ostávajú, kým pod nimi niektorá cesta leží (aj keď disk práve nie je pripojený,
    /// cez odkaz na zmiznutý disk, alebo s inou veľkosťou písmen).
    static func roots(for options: JobOptions, mounts: [Mount]? = nil) -> [String]? {
        let list = mounts ?? self.mounts()
        let paths = localPaths(options)
        var found = Set(paths.compactMap { networkRoot(of: $0, mounts: list) })
        for root in options.networkRoots ?? [] {
            if found.contains(where: { samePoint($0, root) }) { continue }
            if paths.contains(where: { lies($0, under: root, mounts: list) }) { found.insert(root) }
        }
        return found.isEmpty ? nil : found.sorted()
    }

    /// Server a zdieľanie každého koreňa: už zapamätané ostávajú (okrem `adopt` – používateľ prenos uložil sám),
    /// ostatné sa vezmú z toho, čo je teraz pripojené.
    static func sources(for roots: [String], old: [String: String]?, mounts: [Mount], adopt: Bool = false) -> [String: String]? {
        var result: [String: String] = [:]
        for root in roots {
            let current = visibleMount(root, in: mounts).flatMap { $0.network ? identity(of: $0, root: root) : nil } ?? ""
            let stored = old?.first { samePoint($0.key, root) }?.value ?? ""
            let value = adopt && !current.isEmpty ? current : (stored.isEmpty ? current : stored)
            if !value.isEmpty { result[root] = value }
        }
        return result.isEmpty ? nil : result
    }

    /// Zapamätá korene a servery sieťových diskov prenosu (pri vzniku prenosu, uložení plánu).
    static func remember(in options: inout JobOptions, mounts: [Mount]? = nil, adopt: Bool = false,
                         reread: (() -> [Mount])? = nil, trigger: ((String) -> Void)? = nil) {
        var list = mounts ?? self.mounts()
        let roots = self.roots(for: options, mounts: list)
        #if !os(Windows)
        // Automount: disk sa pripojí až pri prvom prístupe; po jednom stat sa tabuľka prečíta znova, aby sa uložil server.
        var touchedAny = false
        for root in roots ?? [] where visibleMount(root, in: list)?.type == "autofs" {
            (trigger ?? { _ = triggerAutomount($0) })(root)
            touchedAny = true
        }
        if touchedAny { list = reread?() ?? (mounts == nil ? self.mounts() : list) }
        #endif
        options.networkSources = sources(for: roots ?? [], old: options.networkSources, mounts: list, adopt: adopt)
        options.networkRoots = roots
    }

    enum RootProblem: Equatable {
        /// Disk nie je pripojený ako sieťový disk.
        case missing(String)
        /// Na jeho mieste je pripojený iný server (alebo iné zdieľanie).
        case otherServer(String)

        var root: String {
            switch self {
            case .missing(let root), .otherServer(let root): return root
            }
        }
    }

    /// Zapamätaný sieťový disk, ktorý teraz nie je pripojený ako ten istý sieťový disk (odpojený, obyčajný priečinok
    /// na jeho mieste, alebo iný server). Pri viacerých pripojeniach na tom istom mieste platí posledné. Nil = v poriadku.
    static func rootProblem(_ options: JobOptions, mounts: [Mount]? = nil,
                            reread: (() -> [Mount])? = nil, trigger: ((String) -> Void)? = nil) -> RootProblem? {
        #if os(Windows)
        return nil   // Windows: sieťové disky overuje okno (WNet…), jadro tabuľku diskov nemá
        #else
        guard let roots = options.networkRoots, !roots.isEmpty else { return nil }
        var list = mounts ?? self.mounts()
        for root in roots {
            var visible = visibleMount(root, in: list)
            // Automount (autofs; systemd x-systemd.automount): disk sa pripojí až pri prvom prístupe. Jeden stat
            // koreňa spustí vlastný automount systému (nič nové nepripájame), potom sa tabuľka prečíta znova.
            if visible?.type == "autofs" {
                (trigger ?? { _ = triggerAutomount($0) })(root)
                list = reread?() ?? (mounts == nil ? self.mounts() : list)
                visible = visibleMount(root, in: list)
            }
            guard let visible, visible.network else { return .missing(root) }
            // Zapamätané bez servera (staršie plány): ako predtým stačí, že tam je sieťový disk.
            if let stored = options.networkSources?[root] ?? options.networkSources?.first(where: { samePoint($0.key, root) })?.value,
               !stored.isEmpty, identity(of: visible, root: root) != stored {
                return .otherServer(root)
            }
        }
        return nil
        #endif
    }

    /// Čo je na mieste koreňa viditeľné: posledný záznam tabuľky; pri gvfs (Linux) priečinok zdieľania v pripojenom
    /// gvfs-fuse – podľa výpisu priečinka gvfs (názov musí byť v ňom), nie podľa prístupu na samotné zdieľanie
    /// (ten by mohol gvfs pripojiť).
    static func visibleMount(_ root: String, in list: [Mount]) -> Mount? {
        if let exact = list.last(where: { samePoint($0.point, root) }) { return exact }
        let parent = (root as NSString).deletingLastPathComponent
        let name = (root as NSString).lastPathComponent
        guard let gvfs = list.last(where: { $0.type == "fuse.gvfsd-fuse" && samePoint($0.point, parent) }),
              let names = try? FileManager.default.contentsOfDirectory(atPath: gvfs.point), names.contains(name) else { return nil }
        return Mount(point: gvfs.point, type: gvfs.type, network: true, source: "")
    }

    private static let automountLock = NSLock()
    private final class AutomountTry { var running = true; let at: Date; init(_ at: Date) { self.at = at } }
    private static var automountTried: [String: AutomountTry] = [:]
    /// Pre testy: hodiny a samotný stat koreňa.
    static var automountClock: () -> Date = { Date() }
    static var automountTouch: (String) -> Void = { root in var info = stat(); _ = stat(root, &info) }

    /// Jeden stat koreňa spustí systémový automount; čaká najviac 3 s (volá sa z hlavného vlákna). Pokus sa pre koreň
    /// opakuje najviac raz za 60 s a nikdy sa nezačne nový, kým predchádzajúci stat ešte visí (zaseknutý server).
    /// Vráti true, keď sa stat naozaj spustil.
    @discardableResult
    static func triggerAutomount(_ root: String) -> Bool {
        let now = automountClock()
        let attempt = AutomountTry(now)
        automountLock.lock()
        if let old = automountTried[root], old.running || now.timeIntervalSince(old.at) < 60 {
            automountLock.unlock()
            return false
        }
        automountTried[root] = attempt
        automountLock.unlock()
        let done = DispatchSemaphore(value: 0)
        let touch = automountTouch
        DispatchQueue.global().async {
            touch(root)
            automountLock.lock()
            attempt.running = false
            automountLock.unlock()
            done.signal()
        }
        _ = done.wait(timeout: .now() + 3)
        return true
    }

    /// Pre testy: zabudne pokusy o automount.
    static func resetAutomountCache() {
        automountLock.lock()
        automountTried = [:]
        automountLock.unlock()
    }

    static func missingRoot(_ options: JobOptions, mounts: [Mount]? = nil,
                            reread: (() -> [Mount])? = nil, trigger: ((String) -> Void)? = nil) -> String? {
        rootProblem(options, mounts: mounts, reread: reread, trigger: trigger)?.root
    }

    /// Používa niektorá z ciest (prenosu, panela) disk s týmto koreňom?
    static func isUsed(_ root: String, by paths: [String], mounts: [Mount]? = nil) -> Bool {
        // Veľkosť písmen (macOS) a odkazy sa riešia ako pri korenoch prenosov.
        let list = mounts ?? self.mounts()
        return paths.contains { !$0.isEmpty && !RsyncCommand.isRemote($0) && lies($0, under: root, mounts: list) }
    }
}

/// Sieťové disky, ktoré pripojila táto appka (Pripojiť k serveru, Pripojiť znova). Uchováva sa adresa (bez hesla)
/// a kam ich systém pripojil; disky pripojené inak sem nepatria a appka na ne nesiaha.
struct NetworkMountBook: Codable, Equatable {
    struct Record: Codable, Equatable {
        /// smb://pouzivatel@server/zdielanie (bez hesla).
        var url: String
        /// Kam ho systém pripojil (/Volumes/zdielanie); nil = práve nie je pripojený.
        var point: String?
        /// Podpis siete v čase pripojenia (rozhrania a brány).
        var network: String?

        /// „server/zdielanie“ do ponuky.
        var title: String {
            guard let parts = URLComponents(string: url) else { return url }
            let path = parts.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return (parts.host ?? "") + (path.isEmpty ? "" : "/" + path)
        }
    }

    /// Čakajúce pripojenie: adresa, kedy, a ktoré sieťové disky boli pripojené predtým.
    struct Pending: Equatable {
        var url: String
        var since: Date
        var before: Set<String>
    }

    static let limit = 10
    var records: [Record] = []
    var pending: [Pending] = []

    private enum CodingKeys: String, CodingKey { case records }

    /// Adresa bez hesla; nil, ak to nie je sieťový disk.
    static func clean(_ url: URL) -> String? {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let scheme = parts.scheme?.lowercased(), ["smb", "afp", "nfs", "cifs", "webdav", "webdavs", "http", "https"].contains(scheme),
              let host = parts.host, !host.isEmpty else { return nil }
        parts.password = nil
        return parts.url?.absoluteString
    }

    /// Adresa na opätovné pripojenie: len sieťová schéma, bez hesla; inak nil (z UserDefaults môže prísť čokoľvek).
    static func safeURL(_ text: String) -> URL? {
        guard let url = URL(string: text), let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              parts.password == nil, let cleaned = clean(url) else { return nil }
        return URL(string: cleaned)
    }

    /// Po načítaní z UserDefaults: záznamy s cudzou schémou alebo heslom sa zahodia.
    mutating func sanitize() {
        records = records.compactMap { record in
            guard let url = Self.safeURL(record.url) else { return nil }
            var record = record
            record.url = url.absoluteString
            return record
        }
    }

    static func hasShare(_ url: String) -> Bool {
        guard let parts = URLComponents(string: url) else { return false }
        return !parts.path.split(separator: "/").isEmpty
    }

    /// Patrí pripojený disk (podľa adresy na opätovné pripojenie) k adrese, ktorú appka otvorila?
    static func matches(_ wanted: String, _ remount: URL) -> Bool {
        guard let want = URLComponents(string: wanted), let have = URLComponents(url: remount, resolvingAgainstBaseURL: false),
              let host = want.host.map(NetworkVolumes.normalizedHost), host == have.host.map(NetworkVolumes.normalizedHost) else { return false }
        func share(_ path: String) -> String {
            String(path.split(separator: "/").first ?? "").lowercased()
        }
        let wantedShare = share(want.path)
        // Bez zdieľania v adrese vyberá zdieľanie až Finder: stačí server.
        return wantedShare.isEmpty || wantedShare == share(have.path)
    }

    /// Čakajúce pripojenie platí najviac 10 minút; to bez zdieľania (vyberá ho Finder) len 120 s – po zrušení
    /// nesmie zabrať iný disk.
    private mutating func expire(at date: Date) {
        pending.removeAll { item in
            let age = date.timeIntervalSince(item.since)
            return age > 600 || (!Self.hasShare(item.url) && age > 120)
        }
    }

    mutating func connecting(_ url: URL, mounted: Set<String>, at date: Date = Date()) {
        guard let clean = Self.clean(url) else { return }
        expire(at: date)
        pending.removeAll { $0.url == clean }
        pending.append(Pending(url: clean, since: date, before: mounted))
    }

    /// Systém pripojil disk. Vráti true, ak ho pripojila appka (zhoda s čakajúcim pripojením).
    @discardableResult
    mutating func didMount(point: String, remount: URL?, network: Bool, signature: String?, source: String = "",
                           current: Set<String> = [], at date: Date = Date()) -> Bool {
        guard network else { return false }
        expire(at: date)
        let index: Int?
        if let remount {
            // Pripojenie bez zdieľania (vyberá ho Finder) platí len krátko – po zrušení nesmie zabrať iný disk.
            index = pending.firstIndex { Self.matches($0.url, remount) }
        } else {
            // Bez adresy od systému: práve jeden nový sieťový disk krátko po pripojení z appky a z rovnakého servera.
            index = pending.firstIndex { item in
                guard !item.before.contains(point), date.timeIntervalSince(item.since) <= 60,
                      current.subtracting(item.before).count == 1 else { return false }
                let have = NetworkVolumes.identity(source).split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
                guard let host = have.first, !host.isEmpty, let want = URLComponents(string: item.url),
                      want.host.map(NetworkVolumes.normalizedHost) == String(host) else { return false }
                let wantedShare = NetworkVolumes.identity("//x/" + (want.path.split(separator: "/").first.map(String.init) ?? "")).split(separator: "|").last.map(String.init) ?? ""
                return !Self.hasShare(item.url) || (have.count > 1 && wantedShare == String(have[1]))
            }
        }
        guard let index else { return false }
        let url = pending.remove(at: index).url
        records.removeAll { $0.url == url || $0.point == point }
        records.append(Record(url: url, point: point, network: signature))
        while records.count > Self.limit, let old = records.firstIndex(where: { $0.point == nil }) { records.remove(at: old) }
        return true
    }

    /// Disk zmizol (odpojila ho appka alebo niekto iný): ostáva v ponuke na opätovné pripojenie.
    mutating func didUnmount(point: String) {
        for index in records.indices where records[index].point == point { records[index].point = nil }
    }

    /// Používateľ disk sám vysunul: appka ho už neponúka.
    mutating func forget(point: String) {
        records.removeAll { $0.point == point }
    }

    mutating func forget(url: String) {
        records.removeAll { $0.url == url }
    }

    /// Pri štarte: záznam platí, len ak je disk stále pripojený z toho istého servera.
    mutating func adopt(remountURLs: [String: URL]) {
        for index in records.indices {
            guard let point = records[index].point else { continue }
            if let remount = remountURLs[point], Self.matches(records[index].url, remount) { continue }
            records[index].point = nil
        }
    }

    func owned(mounted: Set<String>) -> [Record] {
        records.filter { $0.point.map { mounted.contains($0) } ?? false }
    }

    func reconnectList(mounted: Set<String>) -> [Record] {
        records.filter { record in record.point.map { !mounted.contains($0) } ?? true }
    }
}

// Len macOS: sledovanie uspania a siete a odpájanie potrebuje AppKit a Network.
#if canImport(AppKit)
import AppKit
import Network

/// Odpojí sieťové disky, ktoré pripojila appka, pred uspaním a pri zmene siete – aby sa po prebudení v cudzej sieti
/// systém nepripájal k serveru s rovnakou adresou (a neposlal mu NTLM odtlačok hesla). Sama nikdy nič nepripája.
final class NetworkMountTracker {
    static let shared = NetworkMountTracker()
    private static let key = "networkMounts"

    /// Lokálne cesty (a zapamätané korene) bežiacich a čakajúcich prenosov.
    var busyPaths: () -> [String] = { [] }
    /// Krátka poznámka do riadka stavu v okne s panelmi.
    var status: (String) -> Void = { _ in }

    private(set) var book = NetworkMountBook()
    private var monitor: NWPathMonitor?
    private var signature: String?
    /// Disky, ktoré sa odpoja až po skončení prenosu, ktorý ich používa.
    private var postponed: Set<String> = []
    /// Disky, ktoré používateľ práve vysúva sám (po odpojení sa zabudnú).
    private var userEjecting: Set<String> = []
    /// Disky, ktoré sa práve odpájajú (panel z nich odchádza – ponuka na vysunutie by bola navyše).
    private(set) var ejecting: Set<String> = []
    private var started = false

    func begin() {
        guard !started else { return }
        started = true
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode(NetworkMountBook.self, from: data) {
            book = saved
            book.sanitize()
        }
        var remounts: [String: URL] = [:]
        for mount in NetworkVolumes.mounts() where mount.network {
            if let url = Self.remountURL(mount.point) { remounts[mount.point] = url }
        }
        book.adopt(remountURLs: remounts)
        save()

        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(forName: NSWorkspace.didMountNotification, object: nil, queue: .main) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            self?.didMount(url.path)
        }
        center.addObserver(forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main) { [weak self] note in
            guard let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL else { return }
            self?.didUnmount(url.path)
        }
        center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.unmountOwned()
        }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            // Podpis siete: stav, rozhrania a brány. Prvé hlásenie len zapamätá, kde sme.
            let interfaces = path.availableInterfaces.map(\.name).sorted().joined(separator: ",")
            let gateways = path.gateways.map { "\($0)" }.sorted().joined(separator: ",")
            let current = "\(path.status)|\(interfaces)|\(gateways)"
            DispatchQueue.main.async { self?.networkChanged(current) }
        }
        monitor.start(queue: DispatchQueue(label: "rsynccommander.network"))
        self.monitor = monitor
    }

    private func save() {
        if let data = try? JSONEncoder().encode(book) { UserDefaults.standard.set(data, forKey: Self.key) }
    }

    private static func remountURL(_ point: String) -> URL? {
        (try? URL(fileURLWithPath: point).resourceValues(forKeys: [.volumeURLForRemountingKey]))?.volumeURLForRemounting
    }

    private var mountedNetwork: Set<String> {
        Set(NetworkVolumes.mounts().filter(\.network).map(\.point))
    }

    /// Pred otvorením adresy (Pripojiť k serveru): disk, ktorý potom systém pripojí, patrí appke.
    func connecting(_ url: URL) {
        book.connecting(url, mounted: mountedNetwork)
    }

    /// Ponuka Disky: disky, ktoré appka pripojila a už nie sú pripojené.
    var reconnectList: [NetworkMountBook.Record] { book.reconnectList(mounted: mountedNetwork) }

    /// Pripojiť znova – len na klik používateľa.
    func reconnect(_ url: String) {
        guard let target = NetworkMountBook.safeURL(url) else { return }
        connecting(target)
        NSWorkspace.shared.open(target)
        status(L("Finder pripája disk – po pripojení ho nájdete v ponuke Disky."))
    }

    /// Používateľ vysúva disk sám (ponuka Disky, otázka pri odchode panela): po odpojení sa neponúka znova.
    func userEjects(_ point: String) {
        userEjecting.insert(point)
        ejecting.insert(point)
    }

    private func didMount(_ point: String) {
        let all = NetworkVolumes.mounts()
        let found = all.last { $0.point == point }
        guard found?.network == true, !book.pending.isEmpty else { return }
        if book.didMount(point: point, remount: Self.remountURL(point), network: true, signature: signature,
                         source: found?.source ?? "", current: Set(all.filter(\.network).map(\.point))) { save() }
    }

    private func didUnmount(_ point: String) {
        ejecting.remove(point)
        postponed.remove(point)
        if userEjecting.remove(point) != nil {
            book.forget(point: point)
        } else {
            book.didUnmount(point: point)
        }
        save()
    }

    private func networkChanged(_ current: String) {
        defer { signature = current }
        guard let previous = signature, previous != current else { return }
        unmountOwned()
    }

    /// Odpojí disky appky; tie, ktoré používa prenos, až po jeho skončení.
    private func unmountOwned() {
        let owned = book.owned(mounted: mountedNetwork)
        guard !owned.isEmpty else { return }
        let busy = busyPaths()
        var waiting: [String] = []
        var done: [String] = []
        for record in owned {
            guard let point = record.point else { continue }
            if NetworkVolumes.isUsed(point, by: busy) {
                postponed.insert(point)
                waiting.append((point as NSString).lastPathComponent)
            } else {
                unmount(point)
                done.append((point as NSString).lastPathComponent)
            }
        }
        if !done.isEmpty {
            status(L("Sieťové disky odpojené (\(done.joined(separator: ", "))) – znova ich pripojíte v ponuke Disky."))
        }
        if !waiting.isEmpty {
            status(L("Sieťový disk \(waiting.joined(separator: ", ")) sa odpojí po skončení prenosu."))
        }
    }

    /// Volá AppDelegate po skončení prenosu: odložené disky sa odpoja, ak ich už nič nepoužíva a sieť je iná
    /// ako pri pripojení (po uspaní v tej istej sieti ostanú pripojené).
    func transfersChanged() {
        guard !postponed.isEmpty else { return }
        let busy = busyPaths()
        let mounted = mountedNetwork
        for point in postponed where !NetworkVolumes.isUsed(point, by: busy) {
            postponed.remove(point)
            guard mounted.contains(point), let record = book.owned(mounted: mounted).first(where: { $0.point == point }) else { continue }
            if record.network != signature {
                unmount(point)
                status(L("Sieťové disky odpojené (\((point as NSString).lastPathComponent)) – znova ich pripojíte v ponuke Disky."))
            }
        }
    }

    private func unmount(_ point: String) {
        ejecting.insert(point)
        // Panely na disku sa vrátia domov, inak by bol „používaný“.
        NotificationCenter.default.post(name: FilePane.volumeEjecting, object: point)
        FileManager.default.unmountVolume(at: URL(fileURLWithPath: point), options: [.withoutUI]) { [weak self] error in
            guard let error else { return }
            DispatchQueue.main.async {
                self?.ejecting.remove(point)
                self?.status(L("Sieťový disk \((point as NSString).lastPathComponent) sa nepodarilo odpojiť: \(error.localizedDescription)"))
            }
        }
    }
}
#endif
