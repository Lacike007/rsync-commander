#if os(macOS)
import Foundation
import AppKit

/// Time Machine na pripojenom disku (len macOS): zistenie, či je zväzok cieľ zálohovania, stav zálohy, spustenie a zastavenie.
/// Všetko ide výhradne cez `tmutil` (bez shellu, bez súkromných rozhraní); výstup `-X` sa číta cez PropertyListSerialization.
/// Do záloh sa nikdy nezapisuje: appka ich môže len prezerať.
enum TimeMachine {
    struct Destination: Equatable {
        var id: String
        var name: String
        var mount: String
    }

    struct Status: Equatable {
        var running: Bool
        var percent: Double?      // 0…1, nil keď nie je známe
        var phase: String?
        var stopping: Bool
        var destinationID: String?
    }

    static func fullAccessMessage() -> String { L("Na toto potrebuje Rsync Commander úplný prístup k disku. Otvorte Nastavenia systému → Súkromie a bezpečnosť → Úplný prístup k disku, zapnite Rsync Commander a aplikáciu znova spustite.") }

    // MARK: - Čítanie výstupu tmutil (čisté funkcie, testované)

    private static func plistObject(_ text: String) -> [String: Any]? {
        guard let data = text.data(using: .utf8),
              let object = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return nil }
        return object
    }

    /// Ciele zálohovania z `tmutil destinationinfo -X`. Bez ID sa cieľ vynechá (nedá sa naň nič spustiť).
    static func parseDestinations(_ text: String) -> [Destination] {
        guard let object = plistObject(text) else { return [] }
        return (object["Destinations"] as? [[String: Any]] ?? []).compactMap { d in
            guard let id = d["ID"] as? String, !id.isEmpty else { return nil }
            return Destination(id: id, name: d["Name"] as? String ?? "", mount: d["MountPoint"] as? String ?? "")
        }
    }

    /// Cieľ, ktorého prípojný bod je presne tento zväzok (porovnáva sa cesta, nie meno).
    static func destination(forMount mount: String, in list: [Destination]) -> Destination? {
        let wanted = normalized(mount)
        guard !wanted.isEmpty else { return nil }
        return list.first { !$0.mount.isEmpty && normalized($0.mount) == wanted }
    }

    private static func normalized(_ path: String) -> String {
        var p = (path as NSString).standardizingPath
        while p.count > 1 && p.hasSuffix("/") { p.removeLast() }
        return p
    }

    /// Stav z `tmutil status -X`. Percent −1 (alebo chýbajúci) = neznáme; hodnoty nad 1 sa orežú.
    static func parseStatus(_ text: String) -> Status? {
        guard let o = plistObject(text) else { return nil }
        let running = (o["Running"] as? NSNumber)?.boolValue ?? false
        let raw = (o["Percent"] as? NSNumber)?.doubleValue ?? ((o["Progress"] as? [String: Any])?["Percent"] as? NSNumber)?.doubleValue
        let percent: Double? = (raw ?? -1) >= 0 ? min(1, raw ?? 0) : nil
        let stopping = (o["Stopping"] as? NSNumber)?.boolValue ?? false
        let dest = (o["DestinationID"] as? String) ?? ((o["Destination"] as? [String: Any])?["ID"] as? String)
        return Status(running: running, percent: percent, phase: o["BackupPhase"] as? String, stopping: stopping, destinationID: dest)
    }

    /// Čas poslednej zálohy z cesty od `tmutil latestbackup` (…/2026-12-20-115526.backup[/…]).
    static func backupDate(fromPath path: String) -> Date? {
        for part in path.split(separator: "/").reversed() where part.hasSuffix(".backup") {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd-HHmmss"
            if let date = f.date(from: String(part.dropLast(".backup".count))) { return date }
        }
        return nil
    }

    /// Kam otvoriť zálohy v paneli: priečinok nad poslednou zálohou, inak Backups.backupdb, inak kôreň disku.
    static func browsePath(latest: String?, mount: String, exists: (String) -> Bool) -> String {
        if let latest {
            let parts = latest.split(separator: "/").map(String.init)
            if let i = parts.firstIndex(where: { $0.hasSuffix(".backup") }), i >= 1 {
                let folder = "/" + parts[..<i].joined(separator: "/")
                if exists(folder) { return folder }
            }
        }
        let db = mount + "/Backups.backupdb"
        return exists(db) ? db : mount
    }

    // MARK: - Správy

    /// Zrozumiteľná správa z chyby `tmutil`; chýbajúce oprávnenie sa pozná podľa textu výstupu.
    static func failureMessage(status: Int32?, output: String) -> String {
        guard let status else { return L("Time Machine neodpovedal včas. Skúste to znova.") }
        let text = output.lowercased()
        if text.contains("full disk access") || text.contains("not permitted") {
            return fullAccessMessage()
        }
        if text.contains("administrator") || text.contains("as root") || text.contains("not authorized") {
            return L("Táto akcia vyžaduje správcu. Spustite zálohu v Nastaveniach systému → Time Machine.")
        }
        let clean = output.unicodeScalars.map { $0.properties.generalCategory == .control ? " " : String($0) }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let shown = String(clean.prefix(300))
        return shown.isEmpty ? L("Time Machine zlyhal (kód \(Int(status))).") : L("Time Machine zlyhal: \(shown)")
    }

    enum MenuState: Equatable { case idle, thisTarget, otherOrUnknown }

    /// Čo beží vzhľadom na tento cieľ. Beží záloha bez známeho cieľa (chýba DestinationID) sa NEberie ako zálohovanie na tento
    /// disk: položka Zastaviť by mohla zastaviť zálohu na iný disk.
    static func menuState(status: Status?, targetID: String) -> MenuState {
        guard let status, status.running else { return .idle }
        return status.destinationID == targetID ? .thisTarget : .otherOrUnknown
    }

    /// Riadok stavu pre menu.
    static func statusLine(_ status: Status?, latest: Date?, destinationMatches: Bool = true, destinationKnown: Bool = true) -> String {
        if let status, status.running {
            if !destinationKnown { return L("Prebieha záloha Time Machine") }
            if !destinationMatches { return L("Zálohuje sa na iný disk") }
            if status.stopping { return L("Zálohovanie sa zastavuje…") }
            if let p = status.percent { return L("Zálohuje sa: \(Int((p * 100).rounded())) %") }
            return L("Zálohuje sa…")
        }
        guard let latest else { return L("Posledná záloha: žiadna nie je dostupná") }
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return L("Posledná záloha: \(f.string(from: latest))")
    }

    // MARK: - tmutil

    private static func tmutil(_ args: [String], timeout: TimeInterval = 8) -> DeviceWipe.Output? {
        DeviceWipe.run("/usr/bin/tmutil", args, timeout: timeout)
    }

    /// Všetko, čo menu potrebuje vedieť: ciele, stav a cesta poslednej zálohy podľa prípojného bodu.
    struct Snapshot: Equatable {
        var destinations: [Destination] = []
        var status: Status?
        var latest: [String: String] = [:]
        /// false = nejaké volanie tmutil vypršalo (alebo sa ešte nenačítalo): neúplný údaj sa nikdy neukladá ako načítaný.
        var complete = true
        /// Zástupná hodnota, kým sa prvé načítanie ešte nedokončilo.
        static let loading = Snapshot(complete: false)
    }

    /// Načíta snímku cez tmutil. Volá sa len mimo hlavného vlákna, alebo s krátkym limitom (`timeout`).
    static func fetchSnapshot(timeout: TimeInterval) -> Snapshot {
        var snap = Snapshot()
        // nil = časový limit alebo chyba spustenia (neúplné); nenulový kód je platná odpoveď („nič nie je nastavené“).
        guard let info = tmutil(["destinationinfo", "-X"], timeout: timeout) else { snap.complete = false; return snap }
        if info.status == 0 { snap.destinations = parseDestinations(info.out).filter { !$0.mount.isEmpty } }
        guard !snap.destinations.isEmpty else { return snap }
        if let r = tmutil(["status", "-X"], timeout: timeout) {
            if r.status == 0 { snap.status = parseStatus(r.out) }
        } else { snap.complete = false }
        for d in snap.destinations {
            guard let r = tmutil(["latestbackup", "-d", d.mount], timeout: timeout) else { snap.complete = false; continue }
            if r.status == 0, let line = r.out.split(separator: "\n").first.map({ $0.trimmingCharacters(in: .whitespaces) }), line.hasPrefix("/") {
                snap.latest[d.mount] = line
            }
        }
        return snap
    }

    /// Medzipamäť pre menu: menu ukáže hneď, čo je v nej; obnova beží na pozadí a platí pri ďalšom otvorení.
    /// Hlavné vlákno nikdy nečaká na tmutil: kým nie je nič načítané, menu dostane zástupnú hodnotu (`Snapshot.loading`).
    final class Cache {
        private let lock = NSLock()
        private var value: Snapshot?
        private var refreshing = false
        private var dirty = false
        private let fetch: (TimeInterval) -> Snapshot
        private let queue: DispatchQueue

        init(queue: DispatchQueue = DispatchQueue(label: "rsc.timemachine", qos: .utility),
             fetch: @escaping (TimeInterval) -> Snapshot = { TimeMachine.fetchSnapshot(timeout: $0) }) {
            self.queue = queue
            self.fetch = fetch
        }

        var isLoaded: Bool { lock.lock(); defer { lock.unlock() }; return value != nil }

        /// Obnova na pozadí. Žiadosť, ktorá príde počas bežiacej obnovy, sa nezahodí: po jej skončení sa obnoví znova
        /// (inak by menu po spustení či zastavení zálohy ukázalo starý stav). `done` sa zavolá na pozadí po poslednom uložení.
        func refresh(done: (() -> Void)? = nil) {
            lock.lock()
            if refreshing { dirty = true; lock.unlock(); return }
            refreshing = true
            lock.unlock()
            queue.async { [self] in
                var again = true
                while again {
                    lock.lock(); dirty = false; lock.unlock()
                    let fresh = fetch(8)
                    lock.lock()
                    if fresh.complete { value = fresh }   // časom prerušený výsledok nahradí len chýbajúci údaj, nič novšie
                    again = dirty
                    if !again { refreshing = false }
                    lock.unlock()
                }
                done?()
            }
        }

        /// Hodnoty pre menu: z medzipamäte; keď tam nič nie je, zástupná `loading` (a obnova, ktorá ju naplní pri ďalšom otvorení).
        func snapshotForMenu() -> Snapshot {
            lock.lock()
            let cached = value
            lock.unlock()
            refresh()
            return cached ?? .loading
        }
    }

    static let cache = Cache()
    private static var observers: [NSObjectProtocol] = []

    /// Pri štarte appky a pri pripojení či odpojení disku obnoví medzipamäť (na pozadí).
    static func startWatching() {
        guard observers.isEmpty else { return }
        cache.refresh()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: nil) { _ in cache.refresh() })
        }
    }

    /// Odstráni riadiace znaky z cudzieho textu (názov zväzku) pred použitím v menu.
    static func safeTitle(_ text: String) -> String {
        let cleaned = text.unicodeScalars.map { $0.properties.generalCategory == .control ? " " : String($0) }.joined()
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Spustí obyčajnú zálohu Time Machine na tento cieľ; vráti chybovú správu alebo nil.
    static func startBackup(_ destination: Destination) -> String? {
        let r = tmutil(["startbackup", "--destination", destination.id], timeout: 20)
        if let r, r.status == 0 { return nil }
        return failureMessage(status: r?.status, output: (r?.err ?? "") + (r?.out ?? ""))
    }

    static func stopBackup() -> String? {
        let r = tmutil(["stopbackup"], timeout: 20)
        if let r, r.status == 0 { return nil }
        return failureMessage(status: r?.status, output: (r?.err ?? "") + (r?.out ?? ""))
    }

    // MARK: - Test

    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } }
        let dest = """
        <?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>Destinations</key><array>
        <dict><key>Kind</key><string>Local</string><key>ID</key><string>AAAA-1</string><key>Name</key><string>TimeMachine</string><key>MountPoint</key><string>/Volumes/TimeMachine</string></dict>
        <dict><key>Kind</key><string>Network</string><key>ID</key><string>BBBB-2</string><key>Name</key><string>NAS</string></dict>
        <dict><key>Name</key><string>bez id</string><key>MountPoint</key><string>/Volumes/X</string></dict>
        </array></dict></plist>
        """
        let list = parseDestinations(dest)
        expect(list.count == 2 && list[0] == Destination(id: "AAAA-1", name: "TimeMachine", mount: "/Volumes/TimeMachine"), "ciele sa prečítajú, bez ID sa vynechá")
        expect(destination(forMount: "/Volumes/TimeMachine/", in: list)?.id == "AAAA-1", "zhoda podľa prípojného bodu aj s lomkou")
        expect(destination(forMount: "/Volumes/TimeMachine 1", in: list) == nil, "podobné meno nie je zhoda")
        expect(destination(forMount: "/Volumes/NAS", in: list) == nil, "cieľ bez prípojného bodu nezodpovedá zväzku")
        expect(destination(forMount: "", in: list) == nil, "prázdna cesta nezodpovedá ničomu")
        expect(parseDestinations("nie plist").isEmpty && parseDestinations("<plist version=\"1.0\"><dict/></plist>").isEmpty, "zlý alebo prázdny výstup = žiadne ciele")

        func status(_ body: String) -> Status? { parseStatus("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict>\(body)</dict></plist>") }
        let idle = status("<key>Running</key><false/><key>Percent</key><real>-1</real>")
        expect(idle == Status(running: false, percent: nil, phase: nil, stopping: false, destinationID: nil), "nečinný stav")
        let busy = status("<key>Running</key><true/><key>BackupPhase</key><string>Copying</string><key>Percent</key><real>0.4237</real><key>DestinationID</key><string>AAAA-1</string>")
        expect(busy?.running == true && busy?.percent == 0.4237 && busy?.phase == "Copying" && busy?.destinationID == "AAAA-1", "beží záloha s percentami")
        expect(status("<key>Running</key><true/><key>Progress</key><dict><key>Percent</key><real>1.7</real></dict>")?.percent == 1, "percentá z vnoreného Progress sa orežú")
        expect(parseStatus("zle") == nil, "zlý výstup stavu = nil")

        let latest = "/Volumes/.timemachine/ID/2026-12-20-115526.backup/2026-12-20-115526.backup"
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: backupDate(fromPath: latest) ?? Date(timeIntervalSince1970: 0))
        expect(c.year == 2026 && c.month == 12 && c.day == 20 && c.hour == 11 && c.minute == 55 && c.second == 26, "dátum a čas poslednej zálohy z cesty")
        expect(backupDate(fromPath: "/x/Latest") == nil && backupDate(fromPath: "") == nil, "cesta bez dátumu = nil")

        expect(browsePath(latest: latest, mount: "/Volumes/TM", exists: { _ in true }) == "/Volumes/.timemachine/ID", "zálohy sa otvoria v priečinku nad poslednou zálohou")
        expect(browsePath(latest: latest, mount: "/Volumes/TM", exists: { $0 == "/Volumes/TM/Backups.backupdb" }) == "/Volumes/TM/Backups.backupdb", "inak Backups.backupdb")
        expect(browsePath(latest: nil, mount: "/Volumes/TM", exists: { _ in false }) == "/Volumes/TM", "inak kôreň disku")

        let fda = failureMessage(status: 1, output: "tmutil: requires Full Disk Access privileges")
        expect(fda == fullAccessMessage(), "chýbajúci úplný prístup má vlastnú správu")
        expect(failureMessage(status: 1, output: "Operation not permitted") == fda, "„Operation not permitted“ = správa o úplnom prístupe")
        expect(failureMessage(status: 1, output: "must be run as root") != fda, "správca je iná správa")
        let weird = failureMessage(status: 2, output: "chyba\u{1B}[31m\nzla\u{7}")
        expect(!weird.contains("\u{1B}") && !weird.contains("\u{7}") && !weird.contains("\n"), "riadiace znaky sa z chyby odstránia")
        expect(failureMessage(status: nil, output: "") != failureMessage(status: 1, output: ""), "časový limit má vlastnú správu")

        expect(statusLine(busy, latest: nil).contains("42"), "stav ukáže percentá")
        expect(statusLine(busy, latest: nil, destinationMatches: false) == L("Zálohuje sa na iný disk"), "záloha na iný cieľ sa pomenuje")
        expect(statusLine(idle, latest: nil) == L("Posledná záloha: žiadna nie je dostupná"), "bez zálohy sa to povie")
        expect(statusLine(idle, latest: Date()).hasPrefix(L("Posledná záloha: \("")")), "čas poslednej zálohy sa ukáže")

        expect(safeTitle("Disk\u{1B}[31m\n\u{7}x ") == "Disk [31m  x", "názov zväzku bez riadiacich znakov")
        // Medzipamäť: hlavné vlákno nikdy nečaká, prvé otvorenie dá zástupnú hodnotu, ďalšie už uložené.
        var timeouts: [TimeInterval] = []
        let tLock = NSLock()
        let sample = Snapshot(destinations: [Destination(id: "A", name: "TM", mount: "/Volumes/TM")], status: idle, latest: ["/Volumes/TM": latest])
        let q = DispatchQueue(label: "tm.test")
        let cc = Cache(queue: q) { t in tLock.lock(); timeouts.append(t); tLock.unlock(); return sample }
        expect(!cc.isLoaded, "medzipamäť je na začiatku prázdna")
        expect(cc.snapshotForMenu() == .loading && !Snapshot.loading.complete, "prvé otvorenie nečaká: zástupná hodnota")
        q.sync {}
        expect(timeouts == [8], "obnova na pozadí má limit 8 s")
        expect(cc.isLoaded && cc.snapshotForMenu() == sample, "druhé otvorenie berie uložené")
        q.sync {}
        // Zaseknutá obnova neblokuje otvorenie menu.
        let gate = DispatchSemaphore(value: 0)
        let slow = Cache(queue: DispatchQueue(label: "tm.slow")) { _ in gate.wait(); return sample }
        let started = Date()
        _ = slow.snapshotForMenu(); _ = slow.snapshotForMenu()
        expect(Date().timeIntervalSince(started) < 1, "zaseknutá obnova neblokuje otvorenie menu")
        gate.signal(); gate.signal()
        // Žiadosť o obnovu počas bežiacej sa nestratí: po skončení sa obnoví znova a uloží sa novší stav.
        let first = Snapshot(destinations: sample.destinations, status: idle, latest: [:])
        let second = sample
        var calls = 0
        let enter = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let dq = DispatchQueue(label: "tm.dirty")
        let dirty = Cache(queue: dq) { _ in
            calls += 1
            if calls == 1 { enter.signal(); release.wait(); return first }
            return second
        }
        dirty.refresh()
        enter.wait()
        dirty.refresh()   // príde, kým prvá beží
        release.signal()
        dq.sync {}
        expect(calls == 2 && dirty.snapshotForMenu() == second, "žiadosť počas obnovy sa nezahodí, uloží sa novší stav")
        dq.sync {}
        // Časom prerušený (neúplný) výsledok sa neuloží ako načítaný ani neprepíše staršie úplné údaje.
        var partial = Snapshot(destinations: [], status: nil, latest: [:]); partial.complete = false
        let pq = DispatchQueue(label: "tm.partial")
        var give = partial
        let pc = Cache(queue: pq) { _ in give }
        pc.refresh(); pq.sync {}
        expect(!pc.isLoaded, "neúplný výsledok nie je „načítaný“")
        give = sample
        pc.refresh(); pq.sync {}
        give = partial
        pc.refresh(); pq.sync {}
        expect(pc.isLoaded && pc.snapshotForMenu() == sample, "neúplný výsledok neprepíše úplný")
        pq.sync {}
        // Stav menu: záloha beží, ale nevie sa na ktorý disk → neutrálny stav bez Zastaviť.
        let unknown = status("<key>Running</key><true/><key>Percent</key><real>0.1</real>")
        expect(menuState(status: unknown, targetID: "AAAA-1") == .otherOrUnknown, "beží záloha bez ID cieľa: nie je to tento cieľ")
        expect(menuState(status: busy, targetID: "AAAA-1") == .thisTarget && menuState(status: busy, targetID: "ZZZ") == .otherOrUnknown, "záloha na tento / iný cieľ")
        expect(menuState(status: idle, targetID: "AAAA-1") == .idle && menuState(status: nil, targetID: "AAAA-1") == .idle, "nič nebeží")
        expect(statusLine(unknown, latest: nil, destinationMatches: false, destinationKnown: false) == L("Prebieha záloha Time Machine"), "neutrálny riadok stavu")
        return failures
    }
}
#endif
