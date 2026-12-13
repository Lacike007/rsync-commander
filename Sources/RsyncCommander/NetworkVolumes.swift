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

    static let networkTypes: Set<String> = ["smbfs", "afpfs", "nfs", "nfs4", "webdav", "cifs", "smb3", "davfs",
                                            "fuse.sshfs", "fuse.gvfsd-fuse", "fuse.davfs", "fuse.rclone", "ceph", "glusterfs",
                                            "9p", "fuse.s3fs", "fuse.glusterfs"]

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
            return Mount(point: point, type: type, network: networkTypes.contains(type) || remote, source: source)
        }
        #elseif os(Linux)
        guard let text = try? String(contentsOfFile: "/proc/self/mounts", encoding: .utf8) else { return [] }
        return text.split(separator: "\n").compactMap { line in
            let fields = line.split(separator: " ")
            guard fields.count >= 3 else { return nil }
            // Medzery, nové riadky a iné znaky v ceste sú zapísané ako \040, \012 a pod.
            let point = unescapeMount(String(fields[1]))
            let type = String(fields[2])
            return Mount(point: point, type: type, network: networkTypes.contains(type) || type.hasPrefix("nfs"),
                         source: unescapeMount(String(fields[0])))
        }
        #else
        return []
        #endif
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
        host = host.lowercased()
        guard !host.isEmpty else { return "" }
        return host + "|" + fold(share)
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
    static func resolved(_ path: String, depth: Int = 0) -> String {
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

    static func localPaths(_ options: JobOptions) -> [String] {
        (options.sources + [options.destination]).filter { !$0.isEmpty && !RsyncCommand.isRemote($0) }
    }

    /// Leží cesta pod koreňom (na Macu bez ohľadu na veľkosť písmen), aj cez odkaz, ktorého cieľ zmizol?
    private static func lies(_ path: String, under root: String) -> Bool {
        let plain = standardized(path)
        let real = resolved(plain)
        return [root, resolved(root)].contains { contains(fold($0), fold(plain)) || contains(fold($0), fold(real)) }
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
            if paths.contains(where: { lies($0, under: root) }) { found.insert(root) }
        }
        return found.isEmpty ? nil : found.sorted()
    }

    /// Server a zdieľanie každého koreňa: už zapamätané ostávajú (okrem `adopt` – používateľ prenos uložil sám),
    /// ostatné sa vezmú z toho, čo je teraz pripojené.
    static func sources(for roots: [String], old: [String: String]?, mounts: [Mount], adopt: Bool = false) -> [String: String]? {
        var result: [String: String] = [:]
        for root in roots {
            let current = mounts.last { samePoint($0.point, root) && $0.network }.map { identity($0.source) } ?? ""
            let stored = old?.first { samePoint($0.key, root) }?.value ?? ""
            let value = adopt && !current.isEmpty ? current : (stored.isEmpty ? current : stored)
            if !value.isEmpty { result[root] = value }
        }
        return result.isEmpty ? nil : result
    }

    /// Zapamätá korene a servery sieťových diskov prenosu (pri vzniku prenosu, uložení plánu).
    static func remember(in options: inout JobOptions, mounts: [Mount]? = nil, adopt: Bool = false) {
        let list = mounts ?? self.mounts()
        let roots = self.roots(for: options, mounts: list)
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
    static func rootProblem(_ options: JobOptions, mounts: [Mount]? = nil) -> RootProblem? {
        guard let roots = options.networkRoots, !roots.isEmpty else { return nil }
        let list = mounts ?? self.mounts()
        for root in roots {
            guard let visible = list.last(where: { samePoint($0.point, root) }), visible.network else { return .missing(root) }
            // Zapamätané bez servera (staršie plány): ako predtým stačí, že tam je sieťový disk.
            if let stored = options.networkSources?[root], !stored.isEmpty, identity(visible.source) != stored {
                return .otherServer(root)
            }
        }
        return nil
    }

    static func missingRoot(_ options: JobOptions, mounts: [Mount]? = nil) -> String? {
        rootProblem(options, mounts: mounts)?.root
    }

    /// Používa niektorá z ciest (prenosu, panela) disk s týmto koreňom?
    static func isUsed(_ root: String, by paths: [String]) -> Bool {
        paths.contains { !$0.isEmpty && !RsyncCommand.isRemote($0) && contains(root, standardized($0)) }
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
              let host = want.host?.lowercased(), host == have.host?.lowercased() else { return false }
        func share(_ path: String) -> String {
            String(path.split(separator: "/").first ?? "").lowercased()
        }
        let wantedShare = share(want.path)
        // Bez zdieľania v adrese vyberá zdieľanie až Finder: stačí server.
        return wantedShare.isEmpty || wantedShare == share(have.path)
    }

    mutating func connecting(_ url: URL, mounted: Set<String>, at date: Date = Date()) {
        guard let clean = Self.clean(url) else { return }
        pending.removeAll { $0.url == clean || date.timeIntervalSince($0.since) > 600 }
        pending.append(Pending(url: clean, since: date, before: mounted))
    }

    /// Systém pripojil disk. Vráti true, ak ho pripojila appka (zhoda s čakajúcim pripojením).
    @discardableResult
    mutating func didMount(point: String, remount: URL?, network: Bool, signature: String?, source: String = "",
                           current: Set<String> = [], at date: Date = Date()) -> Bool {
        guard network else { return false }
        pending.removeAll { date.timeIntervalSince($0.since) > 600 }
        let index: Int?
        if let remount {
            // Pripojenie bez zdieľania (vyberá ho Finder) platí len krátko – po zrušení nesmie zabrať iný disk.
            index = pending.firstIndex { Self.matches($0.url, remount) && (Self.hasShare($0.url) || date.timeIntervalSince($0.since) <= 120) }
        } else {
            // Bez adresy od systému: práve jeden nový sieťový disk krátko po pripojení z appky a z rovnakého servera.
            index = pending.firstIndex { item in
                guard !item.before.contains(point), date.timeIntervalSince(item.since) <= 60,
                      current.subtracting(item.before).count == 1 else { return false }
                let have = NetworkVolumes.identity(source).split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
                guard let host = have.first, !host.isEmpty, let want = URLComponents(string: item.url),
                      want.host?.lowercased() == String(host) else { return false }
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
