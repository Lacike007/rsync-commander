#if os(macOS)
import Foundation

/// Vysunutie disku so všetkými zväzkami toho istého fyzického disku (ako vo Finderi): zoskupenie je čistá funkcia,
/// zisťovanie ide cez `diskutil info -plist`, vysunutie cez `diskutil unmount` (nikdy nie násilne) a `diskutil eject`.
enum EjectGroup {
    struct Volume: Equatable {
        var mount: String
        var name: String
        var bsd: String            // disk4s1
        var whole: String          // ParentWholeDisk: disk4 (pri APFS syntetizovaný disk, napr. disk5)
        var store: String = ""     // APFS: fyzický oddiel kontajnera (disk4s2); inak prázdne
        var isInternal: Bool = false
        var network: Bool = false
        var unknown: Bool = false  // diskutil info zlyhal alebo APFS kontajner s viac fyzickými oddielmi: nevie sa, kam patrí
    }

    /// „disk4s2“ → „disk4“; nič iné sa nepovažuje za disk.
    static func wholeDisk(of bsd: String) -> String? {
        guard bsd.hasPrefix("disk") else { return nil }
        let digits = bsd.dropFirst(4).prefix(while: { $0.isNumber })
        return digits.isEmpty ? nil : "disk" + digits
    }

    /// Fyzický disk zväzku: pri APFS disk fyzického oddielu (syntetizovaný disk nie je disk, ktorý sa dá vysunúť).
    static func physicalDisk(_ v: Volume) -> String? {
        if !v.store.isEmpty { return wholeDisk(of: v.store) }
        return wholeDisk(of: v.whole.isEmpty ? v.bsd : v.whole)
    }

    /// Je to zväzok, ktorý sa smie ponúknuť na vysunutie spolu s ostatnými? (nie interný, nie sieťový, nie systémový)
    static func eligible(_ v: Volume) -> Bool {
        if v.isInternal || v.network || v.mount.isEmpty || v.mount == "/" { return false }
        if v.mount.hasPrefix("/System/") || v.mount.hasPrefix("/private/") || v.mount.hasPrefix("/dev/") { return false }
        return physicalDisk(v) != nil
    }

    /// Ostatné pripojené zväzky na tom istom fyzickom disku ako `mount` (bez neho). Prázdne, ak je `mount`
    /// interný/sieťový/systémový alebo nie je v zozname.
    static func siblings(of mount: String, in volumes: [Volume]) -> [Volume] {
        // Čo sa nedá spoľahlivo zistiť, znehodnotí celú skupinu: radšej sa vysunie len jeden zväzok.
        guard !volumes.contains(where: { $0.unknown }),
              let clicked = volumes.first(where: { $0.mount == mount }), eligible(clicked),
              let disk = physicalDisk(clicked) else { return [] }
        var seen: Set<String> = [clicked.mount]
        return volumes.filter { v in
            guard v.mount != clicked.mount, eligible(v), physicalDisk(v) == disk else { return false }
            return seen.insert(v.mount).inserted
        }.sorted { $0.mount.localizedStandardCompare($1.mount) == .orderedAscending }
    }

    /// Zväzok z `diskutil info -plist`; nil, ak nie je pripojený.
    static func volume(from info: [String: Any], network: Bool) -> Volume? {
        guard let mount = info["MountPoint"] as? String, !mount.isEmpty,
              let bsd = info["DeviceIdentifier"] as? String else { return nil }
        var store = ""
        var unknown = false
        if let stores = info["APFSPhysicalStores"] as? [[String: Any]] {
            if stores.count > 1 { unknown = true }   // Fusion a pod.: viac fyzických oddielov, nevie sa, ktorý disk sa vysúva
            if let first = stores.first?["APFSPhysicalStore"] as? String { store = first }
        }
        let isInternal = info["Internal"] as? Bool ?? true   // neznáme = radšej interný (nič sa neponúkne)
        return Volume(mount: mount, name: info["VolumeName"] as? String ?? (mount as NSString).lastPathComponent,
                      bsd: bsd, whole: info["ParentWholeDisk"] as? String ?? "", store: store,
                      isInternal: isInternal, network: network, unknown: unknown)
    }

    /// Zoznam pripojených zväzkov mimo systémových (len pod /Volumes). Volá sa mimo hlavného vlákna.
    static func discover(mounts: [NetworkVolumes.Mount] = NetworkVolumes.mounts(),
                         info: (String) -> [String: Any]? = { DeviceWipe.plist(["info", "-plist", $0]) }) -> [Volume] {
        mounts.filter { $0.point.hasPrefix("/Volumes/") }.compactMap { m in
            // Zlyhané diskutil info = neznámy zväzok (skupina sa nenavrhne), nie zväzok, ktorý sa dá potichu vynechať.
            guard let data = info(m.point) else {
                return Volume(mount: m.point, name: (m.point as NSString).lastPathComponent, bsd: "", whole: "", network: m.network, unknown: true)
            }
            return volume(from: data, network: m.network)
        }
    }

    /// Je skupina zistená znova po potvrdení presne tá potvrdená (prípojné body, BSD názvy aj fyzický disk)?
    static func sameGroup(confirmed: [Volume], now: [Volume]) -> Bool {
        guard let first = confirmed.first, let current = now.first(where: { $0.mount == first.mount }) else { return false }
        let key = { (v: Volume) in "\(v.mount)|\(v.bsd)|\(physicalDisk(v) ?? "?")" }
        let wanted = Set(confirmed.map(key))
        let found = Set(([current] + siblings(of: first.mount, in: now)).map(key))
        return wanted == found && wanted.count == confirmed.count
    }

    /// Mená zväzkov, na ktorých beží úloha (cesty prenosov a prepisovania). `used(koreň, cesty)` je NetworkVolumes.isUsed.
    static func busyNames(_ volumes: [Volume], taskPaths: [String], used: (String, [String]) -> Bool) -> [String] {
        volumes.filter { used($0.mount, taskPaths) }.map { $0.name }
    }

    struct Outcome: Equatable {
        var busy: [String] = []        // mená zväzkov, ktoré sa nepodarilo odpojiť (používané)
        var ejectError: String?        // chyba posledného kroku (vysunutie disku)
        var notRemounted: [String] = []  // zväzky odpojené nami, ktoré sa nepodarilo pripojiť späť (disk ostal pripojený)
        var changed = false              // zoznam zväzkov sa po potvrdení zmenil: nič sa nevysunulo
        var ok: Bool { busy.isEmpty && ejectError == nil }
    }

    /// Odpojí všetky zväzky (bez sily) a až keď sa to podarí všetkým, vysunie fyzický disk.
    /// `run` dostane argumenty diskutil a vráti (stav, text chyby).
    static func ejectAll(_ volumes: [Volume], run: ([String]) -> (status: Int32, message: String)) -> Outcome {
        var outcome = Outcome()
        var disks: [String] = []
        var unmounted: [Volume] = []
        for v in volumes {
            if let d = physicalDisk(v), !disks.contains(d) { disks.append(d) }
            let r = run(["unmount", v.mount])
            if r.status != 0 { outcome.busy.append(v.name) } else { unmounted.append(v) }
        }
        guard outcome.busy.isEmpty else {
            // Disk ostáva pripojený, preto sa späť pripoja zväzky, ktoré sme odpojili my (len tie, v poradí odpojenia).
            for v in unmounted {
                if v.bsd.isEmpty || run(["mount", v.bsd]).status != 0 { outcome.notRemounted.append(v.name) }
            }
            return outcome
        }
        for d in disks {
            let r = run(["eject", d])
            if r.status != 0 { outcome.ejectError = r.message.isEmpty ? d : r.message; break }
        }
        if outcome.ejectError != nil {
            // Disk zostal pripojený, takže zväzky odpojené týmto volaním sa pripoja späť (ako pri používanom zväzku).
            for v in unmounted {
                if v.bsd.isEmpty || run(["mount", v.bsd]).status != 0 { outcome.notRemounted.append(v.name) }
            }
        }
        return outcome
    }

    static func realRun(_ args: [String]) -> (status: Int32, message: String) {
        guard let o = DeviceWipe.run("/usr/sbin/diskutil", args, timeout: 60) else { return (-1, "diskutil") }
        return (o.status, (o.err.isEmpty ? o.out : o.err).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } }
        func v(_ mount: String, _ bsd: String, whole: String, store: String = "", int: Bool = false, net: Bool = false) -> Volume {
            Volume(mount: mount, name: (mount as NSString).lastPathComponent, bsd: bsd, whole: whole, store: store, isInternal: int, network: net)
        }
        // USB SSD: exFAT „Lab“ (disk4s1), APFS kontajner na disk4s2 (syntetizovaný disk5) so zväzkami „TimeMachine“ a „Prenos“
        let ssd = [v("/Volumes/Lab", "disk4s1", whole: "disk4"),
                   v("/Volumes/TimeMachine", "disk5s1", whole: "disk5", store: "disk4s2"),
                   v("/Volumes/Prenos", "disk5s2", whole: "disk5", store: "disk4s2")]
        let other = v("/Volumes/Kluc", "disk6s1", whole: "disk6")
        let internalVol = v("/Volumes/Data", "disk3s5", whole: "disk3", store: "disk0s2", int: true)
        let all = ssd + [other, internalVol, v("/", "disk3s1s1", whole: "disk3", store: "disk0s2", int: true),
                         v("/Volumes/Share", "disk9s1", whole: "disk9", net: true)]
        expect(siblings(of: "/Volumes/Lab", in: all).map { $0.name } == ["Prenos", "TimeMachine"], "Lab: súrodenci cez APFS kontajner")
        expect(siblings(of: "/Volumes/Prenos", in: all).map { $0.name } == ["Lab", "TimeMachine"], "APFS zväzok: súrodenci vrátane oddielu mimo kontajnera")
        expect(siblings(of: "/Volumes/Kluc", in: all).isEmpty, "kľúč s jedným zväzkom: bez ponuky")
        expect(siblings(of: "/Volumes/Data", in: all).isEmpty, "interný disk: bez ponuky")
        expect(siblings(of: "/", in: all).isEmpty, "systémový zväzok: bez ponuky")
        expect(siblings(of: "/Volumes/Share", in: all).isEmpty, "sieťový zväzok: bez ponuky")
        expect(siblings(of: "/Volumes/Neexistuje", in: all).isEmpty, "neznámy zväzok: bez ponuky")
        let mixed = ssd + [v("/Volumes/Interny", "disk4s9", whole: "disk4", int: true), v("/Volumes/Siet", "disk4s8", whole: "disk4", net: true)]
        expect(siblings(of: "/Volumes/Lab", in: mixed).count == 2, "interný a sieťový zväzok sa medzi súrodencov nedostane")
        expect(physicalDisk(v("/Volumes/X", "disk12s3", whole: "disk12")) == "disk12", "disk s dvojciferným číslom")
        expect(wholeDisk(of: "disk4s2") == "disk4" && wholeDisk(of: "/dev/rdisk4") == nil && wholeDisk(of: "disk") == nil, "názov disku")
        // diskutil info
        let apfs: [String: Any] = ["MountPoint": "/Volumes/Prenos", "DeviceIdentifier": "disk5s2", "ParentWholeDisk": "disk5", "VolumeName": "Prenos",
                                   "Internal": false, "APFSPhysicalStores": [["APFSPhysicalStore": "disk4s2"]]]
        let parsed = volume(from: apfs, network: false)
        expect(parsed?.store == "disk4s2" && parsed.flatMap(physicalDisk) == "disk4", "plist: fyzický oddiel APFS")
        expect(volume(from: ["DeviceIdentifier": "disk4s1", "MountPoint": ""], network: false) == nil, "plist: nepripojený zväzok")
        expect(volume(from: ["DeviceIdentifier": "disk4s1", "MountPoint": "/Volumes/A", "ParentWholeDisk": "disk4"], network: false)?.isInternal == true,
               "plist bez príznaku Internal sa berie ako interný")
        let found = discover(mounts: [NetworkVolumes.Mount(point: "/Volumes/Lab", type: "exfat", network: false),
                                      NetworkVolumes.Mount(point: "/System/Volumes/Data", type: "apfs", network: false)],
                             info: { _ in ["MountPoint": "/Volumes/Lab", "DeviceIdentifier": "disk4s1", "ParentWholeDisk": "disk4", "Internal": false] })
        expect(found.count == 1 && found[0].mount == "/Volumes/Lab", "discover: len zväzky pod /Volumes")
        // vysunutie: poradie krokov, používaný zväzok, nikdy force
        var calls: [[String]] = []
        let good = ejectAll(ssd) { calls.append($0); return (0, "") }
        expect(good.ok && calls == [["unmount", "/Volumes/Lab"], ["unmount", "/Volumes/TimeMachine"], ["unmount", "/Volumes/Prenos"], ["eject", "disk4"]],
               "vysunutie: odpojí všetky a vysunie disk raz")
        calls = []
        let busy = ejectAll(ssd) { calls.append($0); return ($0.last == "/Volumes/Lab" ? 1 : 0, "busy") }
        expect(busy.busy == ["Lab"] && !busy.ok && !calls.contains { $0.first == "eject" }, "používaný zväzok: pomenuje sa a disk sa nevysunie")
        expect(calls == [["unmount", "/Volumes/Lab"], ["unmount", "/Volumes/TimeMachine"], ["unmount", "/Volumes/Prenos"],
                         ["mount", "disk5s1"], ["mount", "disk5s2"]] && busy.notRemounted.isEmpty,
               "používaný zväzok: späť sa pripoja len tie, ktoré sme odpojili, v poradí; používaný sa nepripája")
        expect(!calls.joined().contains("force") && !calls.joined().contains("-f"), "nikdy násilne")
        calls = []
        let remountFail = ejectAll(ssd) { calls.append($0); return ($0.last == "/Volumes/Prenos" || $0.last == "disk5s1" ? 1 : 0, "x") }
        expect(remountFail.busy == ["Prenos"] && remountFail.notRemounted == ["TimeMachine"] && calls.filter { $0.first == "mount" }.count == 2,
               "zlyhanie pripojenia späť sa vráti")
        calls = []
        _ = ejectAll(ssd) { calls.append($0); return (0, "") }
        expect(!calls.contains { $0.first == "mount" } && calls.filter { $0.first == "eject" }.count == 1, "všetko v poriadku: bez pripájania, jedno vysunutie")
        let bad = ejectAll(ssd) { ($0.first == "eject" ? 1 : 0, "chyba") }
        expect(bad.ejectError == "chyba" && bad.busy.isEmpty, "chyba vysunutia disku sa vráti")
        // zlyhané info alebo APFS s viac fyzickými oddielmi = bez skupiny
        let unknownInfo = discover(mounts: [NetworkVolumes.Mount(point: "/Volumes/Lab", type: "exfat", network: false),
                                            NetworkVolumes.Mount(point: "/Volumes/Zle", type: "exfat", network: false)],
                                   info: { $0 == "/Volumes/Zle" ? nil : ["MountPoint": $0, "DeviceIdentifier": "disk4s1", "ParentWholeDisk": "disk4", "Internal": false] })
        expect(unknownInfo.count == 2 && unknownInfo[1].unknown && siblings(of: "/Volumes/Lab", in: unknownInfo).isEmpty, "zlyhané diskutil info: skupina neznáma")
        let fusion: [String: Any] = ["MountPoint": "/Volumes/F", "DeviceIdentifier": "disk7s1", "ParentWholeDisk": "disk7", "Internal": false,
                                     "APFSPhysicalStores": [["APFSPhysicalStore": "disk4s2"], ["APFSPhysicalStore": "disk6s2"]]]
        expect(volume(from: fusion, network: false)?.unknown == true && siblings(of: "/Volumes/Lab", in: ssd + [volume(from: fusion, network: false)!]).isEmpty,
               "APFS s viac fyzickými oddielmi: bez skupiny")
        // po potvrdení sa skupina overí znova
        expect(sameGroup(confirmed: [ssd[0]] + siblings(of: "/Volumes/Lab", in: ssd), now: ssd), "znova zistená skupina je tá istá")
        var changedNow = ssd; changedNow[1].bsd = "disk8s1"
        expect(!sameGroup(confirmed: ssd, now: changedNow), "zmenený BSD názov: nič sa nevysunie")
        expect(!sameGroup(confirmed: ssd, now: Array(ssd.dropLast())), "zväzok zmizol: nič sa nevysunie")
        expect(!sameGroup(confirmed: ssd, now: ssd + [v("/Volumes/Novy", "disk4s5", whole: "disk4")]), "pribudol zväzok: nič sa nevysunie")
        var otherDisk = ssd; otherDisk[0] = v("/Volumes/Lab", "disk4s1", whole: "disk9")
        expect(!sameGroup(confirmed: ssd, now: otherDisk), "iný fyzický disk: nič sa nevysunie")
        // úloha na súrodencovi blokuje vysunutie všetkých
        expect(busyNames(ssd, taskPaths: ["/Volumes/Prenos/x"], used: { r, p in p.contains { $0.hasPrefix(r + "/") } }) == ["Prenos"], "úloha na súrodencovi sa pomenuje")
        expect(busyNames(ssd, taskPaths: [], used: { _, _ in false }).isEmpty, "bez úlohy nič neblokuje")
        // chyba posledného vysunutia: odpojené zväzky sa pripoja späť
        calls = []
        let ejectFail = ejectAll(ssd) { calls.append($0); return ($0.first == "eject" ? 1 : 0, "chyba") }
        expect(ejectFail.ejectError == "chyba" && calls.suffix(4).map { $0.joined(separator: " ") } == ["eject disk4", "mount disk4s1", "mount disk5s1", "mount disk5s2"] && ejectFail.notRemounted.isEmpty,
               "chyba vysunutia: odpojené zväzky sa pripoja späť")
        return failures
    }
}
#endif
