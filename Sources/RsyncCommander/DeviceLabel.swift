// „Premenovať USB kľúč, kartu alebo externý disk“ na macOS: zmení sa len meno zväzku (diskutil rename <oddiel> <meno>),
// žiadne dáta ani tabuľka oddielov. Zariadenia a ich overenie sú z DeviceWipe (len USB/SD, nikdy interné/systémové disky).
// Okno je v DeviceLabelUI.swift, headless režimy --label-list / --label-device / --label-selftest sú v main.swift.
#if os(macOS)
import Foundation

enum DeviceLabel {
    /// Druh súborového systému z hľadiska pravidiel mena.
    enum Kind: Equatable {
        case fat          // MS-DOS (FAT12/16/32): 11 bajtov, veľké písmená
        case exfat        // 11 bajtov UTF-8 (overené: diskutil rename dlhšie meno odmietne)
        case general      // APFS, HFS+: 255 bajtov UTF-8
        case unsupported  // NTFS (macOS len číta) a ostatné
    }

    struct Volume: Equatable {
        var id: String            // disk4s1
        var deviceID: String      // disk4
        var media: String         // DataTraveler 2.0
        var name: String
        var fsType: String        // diskutil FilesystemType: msdos, exfat, apfs, hfs, ntfs…
        var fsTitle: String       // FAT32, exFAT, APFS, HFS+, NTFS
        var size: Int64
        var mountPoint: String
        var uuid: String
        var writable = true
        var locked = false
        /// Systémový oddiel (EFI, zavádzací, obnova) alebo APFS zväzok s rolou (Preboot, Recovery, VM, Update…).
        var system = false
        /// Odtlačok zariadenia a rozloženia oddielov bez mien (DeviceWipe.Device.layout) – nemení sa premenovaním.
        var deviceLayout: String

        var kind: Kind { DeviceLabel.kind(fsType) }

        /// Text, z ktorého sa robí odtlačok: zariadenie + rozloženie + id, veľkosť, meno, systém a UUID oddielu.
        var identityText: String { [deviceLayout, id, String(size), name, fsType, uuid].joined(separator: "\n") }
        var identity: String { RemotePair.sha256Hex(Data(identityText.utf8)) }

        var title: String {
            let size = ByteCountFormatter.string(fromByteCount: self.size, countStyle: .file)
            return [name.isEmpty ? id : name, fsTitle, size, media.isEmpty ? deviceID : media, id].joined(separator: " · ")
        }

        /// Dôvod, prečo sa zväzok nedá premenovať, alebo nil.
        var refusal: String? {
            if system { return DeviceLabel.systemText }
            if kind == .unsupported {
                return fsType == "ntfs" ? L("NTFS macOS vie len čítať – zväzok sa tu premenovať nedá.")
                                        : L("Súborový systém „\(fsTitle)“ sa tu premenovať nedá.")
            }
            if locked { return L("Zväzok je zamknutý (šifrovaný) – najprv ho odomknite.") }
            if !writable { return L("Zariadenie je len na čítanie (prepínač zámku na karte?).") }
            if mountPoint.isEmpty { return L("Zväzok nie je pripojený – pripojte ho a skúste znova.") }
            return nil
        }
    }

    static var systemText: String { L("Systémový oddiel (EFI/obnova) – nepremenúva sa.") }

    /// APFS zväzok s rolou inou než Data (alebo bez roly) je systémový.
    static func hasSystemRole(_ roles: [String]) -> Bool {
        roles.contains { !["", "data", "none"].contains($0.trimmingCharacters(in: .whitespaces).lowercased()) }
    }

    /// Roly APFS zväzkov z `diskutil apfs list -plist`: id zväzku → roly. nil = zoznam sa nepodarilo prečítať.
    static func apfsRoles() -> [String: [String]]? {
        guard let data = DeviceWipe.plist(["apfs", "list", "-plist"]), let containers = data["Containers"] as? [[String: Any]] else { return nil }
        var map: [String: [String]] = [:]
        for container in containers {
            for v in container["Volumes"] as? [[String: Any]] ?? [] {
                if let id = v["DeviceIdentifier"] as? String { map[id] = v["Roles"] as? [String] ?? [] }
            }
        }
        return map
    }

    struct Refused { var id: String; var name: String; var reason: String; var unformatted = false }

    static func kind(_ fsType: String) -> Kind {
        switch fsType.lowercased() {
        case "msdos": return .fat
        case "exfat": return .exfat
        case "apfs", "hfs": return .general
        default: return .unsupported
        }
    }

    static func title(fsType: String, fsName: String) -> String {
        switch fsType.lowercased() {
        case "msdos": return fsName.contains("16") ? "FAT16" : (fsName.contains("12") ? "FAT12" : "FAT32")
        case "exfat": return "exFAT"
        case "apfs": return "APFS"
        case "hfs": return "HFS+"
        case "ntfs": return "NTFS"
        default: return fsName.isEmpty ? fsType : fsName
        }
    }

    // MARK: - Meno

    /// Riadiace znaky, oddeľovače riadka a odseku a formátovacie znaky meniace smer písma (rovnako ako rsc_label.check_name).
    static func badScalar(_ c: Unicode.Scalar) -> Bool {
        switch c.properties.generalCategory {
        case .control, .lineSeparator, .paragraphSeparator: return true
        default: break
        }
        return (0x202A...0x202E).contains(c.value) || (0x2066...0x2069).contains(c.value)
    }

    /// Skontroluje a upraví nové meno podľa súborového systému. `name` = hotové meno (FAT veľkými písmenami), inak `problem` = vysvetlenie.
    static func check(_ raw: String, kind: Kind) -> (name: String?, problem: String?) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return (nil, L("Meno nesmie byť prázdne.")) }
        // Pravidlá sa kontrolujú na skalároch Unicode (nie na grafémových zhlukoch: „-“ + kombinujúci znak je stále „-“ na začiatku).
        let scalars = Array(text.unicodeScalars)
        // Meno sa nikdy nezačína „-“: diskutil by ho mohol vziať za voľbu.
        if scalars.first == "-" { return (nil, L("Meno nesmie začínať pomlčkou.")) }
        let controls = scalars.contains { badScalar($0) }
        func has(_ set: Set<Unicode.Scalar>) -> Bool { scalars.contains { set.contains($0) } }
        switch kind {
        case .fat:
            // Rovnaké pravidlá ako pri vymazaní (DeviceWipe.label): najviac 11 znakov, bez diakritiky, veľké písmená.
            if let name = DeviceWipe.label(text, fs: .fat32) { return (name, nil) }
            return (nil, L("Meno: najviac \(DeviceWipe.FileSystem.fat32.maxLabel) znakov – písmená bez diakritiky, číslice, medzera, _ a -."))
        case .exfat:
            let forbidden = Set("\"*/:<>?\\|".unicodeScalars)
            if controls || has(forbidden) || text.utf8.count > 11 {
                return (nil, L("Meno: najviac 11 bajtov (písmeno s diakritikou má 2), bez lomítok, dvojbodky, úvodzoviek a znakov * ? < > |."))
            }
            return (text, nil)
        case .general:
            if controls || has(["/", ":"]) || scalars.first == "." || text.utf8.count > 255 {
                return (nil, L("Meno: najviac 255 bajtov, bez „/“ a „:“, nesmie začínať bodkou."))
            }
            return (text, nil)
        case .unsupported:
            return (nil, L("Súborový systém sa tu premenovať nedá."))
        }
    }

    // MARK: - Výpis

    /// Prečíta zväzok z `diskutil info -plist <oddiel>`; nil = nie je to zväzok so súborovým systémom (EFI, kontajner, rezerva).
    static func volume(from info: [String: Any], id: String, device: DeviceWipe.Device) -> Volume? {
        let fsType = (info["FilesystemType"] as? String ?? "").lowercased()
        let content = info["Content"] as? String ?? ""
        let boot = content == "EFI" || content == "Apple_Boot" || content == "Apple_APFS_Recovery" || content == "Apple_APFS_ISC"
            || content == "C12A7328-F81F-11D2-BA4B-00A0C93EC93B"
        if fsType.isEmpty && !boot { return nil }
        let size = (info["Size"] as? NSNumber)?.int64Value ?? (info["TotalSize"] as? NSNumber)?.int64Value ?? 0
        var volume = Volume(id: id, deviceID: device.id, media: device.media, name: info["VolumeName"] as? String ?? "",
                            fsType: fsType, fsTitle: title(fsType: fsType, fsName: info["FilesystemName"] as? String ?? ""),
                            size: size, mountPoint: info["MountPoint"] as? String ?? "",
                            uuid: info["VolumeUUID"] as? String ?? info["DiskUUID"] as? String ?? "", deviceLayout: device.layout)
        // Zväzok môže byť len na čítanie, aj keď zariadenie nie je (NTFS, zamknutá karta).
        if info["WritableVolume"] as? Bool == false || info["Writable"] as? Bool == false { volume.writable = false }
        if info["Locked"] as? Bool == true { volume.locked = true }
        if boot { volume.system = true }
        return volume
    }

    /// Zväzky zariadení, ktoré ponúka DeviceWipe.devices(), a tie, ktoré sa nedajú premenovať (s dôvodom).
    static func volumes(devices: () -> (ok: [DeviceWipe.Device], refused: [(String, String)]) = { DeviceWipe.devices() },
                        info: (String) -> [String: Any]? = { DeviceWipe.plist(["info", "-plist", $0]) },
                        roles: () -> [String: [String]]? = { DeviceLabel.apfsRoles() })
        -> (ok: [Volume], refused: [Refused]) {
        let found = devices()
        var ok: [Volume] = []
        var apfsRoles: [String: [String]]??   // načíta sa až pri prvom APFS zväzku
        var refused = found.refused.map { Refused(id: "", name: $0.0, reason: $0.1) }
        for device in found.ok {
            // Zariadenie bez tabuľky oddielov má súborový systém na celom disku.
            let ids = device.partitions.isEmpty ? [device.id] : device.partitions.map { $0.id }
            let before = ok.count + refused.count
            defer {
                // Zariadenie je, ale nemá žiadny zväzok (bez oddielov alebo bez súborového systému): nie je naformátované.
                if ok.count + refused.count == before {
                    refused.append(Refused(id: "", name: device.media.isEmpty ? device.id : device.media, reason: L("Žiadny zväzok (prázdne, zašifrované alebo nečitateľné)."), unformatted: true))
                }
            }
            for id in ids where !id.isEmpty {
                guard let data = info(id), var volume = volume(from: data, id: id, device: device) else { continue }
                if volume.fsType == "apfs" && !volume.system {
                    if apfsRoles == nil { apfsRoles = .some(roles()) }
                    // Roly sa nedali zistiť = zväzok sa radšej nepremenúva.
                    if let map = apfsRoles!, let r = map[id] { volume.system = hasSystemRole(r) } else { volume.system = true }
                }
                if let reason = volume.refusal { refused.append(Refused(id: id, name: volume.name.isEmpty ? id : volume.name, reason: reason)) } else { ok.append(volume) }
            }
        }
        return (ok, refused)
    }

    // MARK: - Premenovanie

    struct Result {
        var ok: Bool
        var name = ""
        var message = ""
        var needsAdmin = false
        var oldMount = ""
        var newMount = ""
    }

    /// Vonkajšie závislosti; v teste sa nahrádzajú predstieranými.
    struct Hooks {
        var run: ([String]) -> DeviceWipe.Output? = { DeviceWipe.run("/usr/sbin/diskutil", $0, timeout: 60) }
        var list: () -> (ok: [Volume], refused: [Refused]) = { DeviceLabel.volumes() }
    }

    static var changedText: String { L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nezmenilo. Vyberte ho znova.") }

    /// Argumenty diskutil: meno je samostatný prvok (žiadny shell) a nikdy nezačína „-“.
    static func arguments(_ volume: Volume, name: String) -> [String] { ["rename", volume.id, name] }

    /// Premenuje zväzok. `identity` = odtlačok zo zoznamu (Volume.identity): musí sedieť s tým, čo je pripojené teraz.
    static func rename(_ id: String, to raw: String, identity: String, hooks: Hooks = Hooks()) -> Result {
        guard id.range(of: "^disk[0-9]+(s[0-9]+)?$", options: .regularExpression) != nil else {
            return Result(ok: false, message: changedText)
        }
        let now = hooks.list()
        guard let volume = now.ok.first(where: { $0.id == id }) else {
            if let reason = now.refused.first(where: { $0.id == id })?.reason { return Result(ok: false, message: reason) }
            return Result(ok: false, message: changedText)
        }
        guard volume.identity == identity else { return Result(ok: false, message: changedText) }
        let checked = check(raw, kind: volume.kind)
        guard let name = checked.name else { return Result(ok: false, message: checked.problem ?? changedText) }
        if name == volume.name { return Result(ok: true, name: name, oldMount: volume.mountPoint, newMount: volume.mountPoint) }
        let output = hooks.run(arguments(volume, name: name))
        // Časový limit alebo chýbajúci výstup: premenovanie mohlo prebehnúť – skutočný stav sa zistí novým výpisom.
        if output == nil {
            if let after = hooks.list().ok.first(where: { $0.id == id }), after.name == name {
                return Result(ok: true, name: after.name, oldMount: volume.mountPoint, newMount: after.mountPoint)
            }
            return Result(ok: false, message: L("Premenovanie sa nepodarilo."))
        }
        guard let output else { return Result(ok: false, message: L("Premenovanie sa nepodarilo.")) }
        if output.status != 0 {
            let text = output.err.isEmpty ? output.out : output.err + "\n" + output.out
            if DeviceWipe.needsAdminText(text) {
                return Result(ok: false, message: L("Tento zväzok vyžaduje práva správcu – premenujte ho v Diskovej utilite."), needsAdmin: true)
            }
            let line = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty }
            return Result(ok: false, message: line ?? L("Premenovanie sa nepodarilo."))
        }
        // Skutočné meno a nový prípojný bod (FAT sa môže líšiť veľkosťou písmen, pri kolízii má bod príponu „ 1“).
        let after = hooks.list().ok.first { $0.id == id }
        return Result(ok: true, name: after?.name ?? name, oldMount: volume.mountPoint, newMount: after?.mountPoint ?? "")
    }

    // MARK: - Skúška bez skutočných zariadení

    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }
        let device = DeviceWipe.Device(id: "disk4", media: "DataTraveler 2.0", bus: "USB", size: 32_000_000_000,
                                       partitions: [DeviceWipe.Partition(id: "disk4s1", name: "FOTKY", mountPoint: "/Volumes/FOTKY", size: 31_000_000_000, uuid: "U1")],
                                       serial: "SN1")
        func vol(_ fs: String, name: String = "FOTKY", mount: String = "/Volumes/FOTKY") -> Volume {
            volume(from: ["FilesystemType": fs, "FilesystemName": fs == "msdos" ? "MS-DOS FAT32" : fs, "VolumeName": name, "MountPoint": mount,
                          "Size": 31_000_000_000, "VolumeUUID": "U1"], id: "disk4s1", device: device)!
        }
        // Pravidlá mena podľa súborového systému
        expect(check("fotky", kind: .fat).name == "FOTKY", "FAT: veľké písmená")
        expect(check("  Dovolenka ", kind: .fat).name == "DOVOLENKA", "FAT: medzery na okrajoch sa orežú")
        expect(check("DOVOLENKA 2", kind: .fat).name == "DOVOLENKA 2", "FAT: presne 11 znakov")
        expect(check("ABCDEFGHIJKL", kind: .fat).name == nil, "FAT: 12 znakov sa odmietne")
        expect(check("Fotky č", kind: .fat).name == nil, "FAT: diakritika sa odmietne")
        expect(check("A/B", kind: .fat).name == nil, "FAT: lomítko sa odmietne")
        expect(check("Moje fotky", kind: .exfat).name == "Moje fotky", "exFAT: 10 bajtov prejde")
        expect(check("Moje fotky 1", kind: .exfat).name == nil, "exFAT: 12 bajtov sa odmietne")
        expect(check("Čižmy ľa", kind: .exfat).name == "Čižmy ľa" && check("Čižmy ľad", kind: .exfat).name == nil, "exFAT: limit sa počíta v bajtoch UTF-8 (11 ok, 12 nie)")
        for bad in ["a/b", "a:b", "a*b", "a?b", "a<b", "a>b", "a|b", "a\"b", "a\\b", "a\nb", "a\tb"] {
            expect(check(bad, kind: .exfat).name == nil, "exFAT: zakázaný znak \(bad.debugDescription)")
        }
        expect(check("Fotky: leto", kind: .general).name == nil, "APFS: dvojbodka sa odmietne")
        expect(check("a/b", kind: .general).name == nil, "APFS: lomítko sa odmietne")
        expect(check(".skryte", kind: .general).name == nil, "APFS: bodka na začiatku sa odmietne")
        expect(check("Fotky z leta ✓", kind: .general).name == "Fotky z leta ✓", "APFS: Unicode prejde")
        expect(check(String(repeating: "a", count: 255), kind: .general).name != nil, "APFS: 255 bajtov prejde")
        expect(check(String(repeating: "a", count: 256), kind: .general).name == nil, "APFS: 256 bajtov sa odmietne")
        expect(check(String(repeating: "č", count: 128), kind: .general).name == nil, "APFS: 256 bajtov UTF-8 (128×č) sa odmietne")
        expect(check("   ", kind: .general).name == nil && check("", kind: .fat).problem != nil, "prázdne meno sa odmietne")
        for kind in [Kind.fat, .exfat, .general] {
            expect(check("-fotky", kind: kind).name == nil && check(" -rf", kind: kind).name == nil, "meno s „-“ na začiatku sa odmietne (\(kind))")
        }
        expect(check("X", kind: .unsupported).name == nil, "nepodporovaný systém: nič neprejde")
        // Grafémové zhluky: kombinujúci znak nesmie schovať zakázaný znak
        for kind in [Kind.fat, .exfat, .general] {
            expect(check("-\u{301}x", kind: kind).name == nil && check("-\u{301}x", kind: kind).problem == L("Meno nesmie začínať pomlčkou."), "„-“ + kombinujúci znak sa odmietne (\(kind))")
        }
        expect(check("a/\u{301}b", kind: .exfat).name == nil && check("a/\u{301}b", kind: .general).name == nil && check("a/\u{301}b", kind: .fat).name == nil, "„/“ + kombinujúci znak sa odmietne")
        expect(check("a:\u{301}b", kind: .general).name == nil && check("a:\u{301}b", kind: .exfat).name == nil, "„:“ + kombinujúci znak sa odmietne")
        expect(check(".\u{301}x", kind: .general).name == nil, "„.“ + kombinujúci znak na začiatku sa odmietne")
        for bad in ["a\u{2028}b", "a\u{2029}b", "a\u{202E}b", "a\u{202A}b", "a\u{2066}b", "a\u{2069}b", "a\u{7F}b", "a\u{85}b", "a\u{0}b"] {
            expect(check(bad, kind: .exfat).name == nil && check(bad, kind: .general).name == nil, "zakázaný skalár \(bad.unicodeScalars.map { $0.value })")
        }
        expect(check("Fotky\u{301}", kind: .general).name != nil && check("a\u{200D}b", kind: .general).name != nil, "bežné kombinujúce znaky a ZWJ prejdú")

        // Druhy súborových systémov a dôvody odmietnutia
        expect(vol("msdos").kind == .fat && vol("exfat").kind == .exfat && vol("apfs").kind == .general && vol("hfs").kind == .general, "druhy systémov")
        expect(vol("msdos").fsTitle == "FAT32" && vol("hfs").fsTitle == "HFS+", "názvy systémov")
        expect(vol("ntfs").refusal != nil && vol("ntfs").kind == .unsupported, "NTFS sa odmietne")
        expect(vol("ext4").refusal != nil, "neznámy systém sa odmietne")
        expect(vol("exfat", mount: "").refusal != nil, "nepripojený zväzok sa odmietne")
        var locked = vol("apfs"); locked.locked = true
        expect(locked.refusal != nil, "zamknutý zväzok sa odmietne")
        var readonly = vol("exfat"); readonly.writable = false
        expect(readonly.refusal != nil, "zväzok len na čítanie sa odmietne")
        expect(vol("exfat").refusal == nil, "bežný exFAT sa ponúkne")
        expect(volume(from: ["FilesystemType": "msdos", "Content": "EFI"], id: "disk4s1", device: device)?.refusal == systemText, "oddiel EFI sa odmietne s dôvodom")
        expect(volume(from: ["Content": "EFI"], id: "disk4s1", device: device)?.refusal == systemText, "oddiel EFI bez systému súborov sa odmietne s dôvodom")
        expect(hasSystemRole(["Preboot"]) && hasSystemRole(["Recovery"]) && hasSystemRole(["VM"]) && hasSystemRole(["Update"]) && hasSystemRole(["Data", "Backup"])
               && !hasSystemRole([]) && !hasSystemRole(["Data"]) && !hasSystemRole([""]), "roly APFS: systémové a bežné")
        let apfsInfo: (String) -> [String: Any]? = { _ in ["FilesystemType": "apfs", "VolumeName": "V", "MountPoint": "/Volumes/V", "Size": 5] }
        func apfsList(_ roles: [String: [String]]?) -> (ok: [Volume], refused: [Refused]) {
            volumes(devices: { ([device], []) }, info: apfsInfo, roles: { roles })
        }
        expect(apfsList(["disk4s1": []]).ok.count == 1 && apfsList(["disk4s1": ["Data"]]).ok.count == 1, "APFS bez roly alebo Data sa ponúkne")
        let sysList = apfsList(["disk4s1": ["Recovery"]])
        expect(sysList.ok.isEmpty && sysList.refused.contains { $0.id == "disk4s1" && $0.reason == systemText }, "APFS Recovery sa odmietne s dôvodom")
        expect(apfsList(nil).ok.isEmpty && apfsList(["disk9s9": []]).ok.isEmpty, "APFS: roly neznáme = odmietnuté")
        expect(volume(from: ["VolumeName": ""], id: "disk4s2", device: device) == nil, "oddiel bez súborového systému sa nenavrhuje")

        // Zoznam z predstieraných zariadení
        let listed = volumes(devices: { ([device], [("Interný", "dôvod")]) }, info: { _ in ["FilesystemType": "ntfs", "VolumeName": "N", "MountPoint": "/Volumes/N", "Size": 5] })
        expect(listed.ok.isEmpty && listed.refused.count == 2 && listed.refused.contains { $0.id == "disk4s1" }, "zoznam: NTFS je v odmietnutých s id")

        // Premenovanie s predstieranými závislosťami
        final class Fake {
            var volume: Volume
            var calls: [[String]] = []
            var output = DeviceWipe.Output(status: 0, out: "", err: "")
            var refused: [Refused] = []
            init(_ v: Volume) { volume = v }
        }
        func hooks(_ f: Fake) -> Hooks {
            Hooks(run: { args in
                f.calls.append(args)
                if f.output.status == 0 { f.volume.name = args[2]; f.volume.mountPoint = "/Volumes/" + args[2] }
                return f.output
            }, list: { (f.refused.isEmpty ? [f.volume] : [], f.refused) })
        }
        let f = Fake(vol("exfat"))
        let idBefore = f.volume.identity
        var r = rename("disk4s1", to: " Novemeno ", identity: idBefore, hooks: hooks(f))
        expect(r.ok && r.name == "Novemeno" && f.calls == [["rename", "disk4s1", "Novemeno"]], "premenovanie: presný argv a ok")
        expect(r.oldMount == "/Volumes/FOTKY" && r.newMount == "/Volumes/Novemeno", "premenovanie: starý a nový prípojný bod")
        // Meno ostáva samostatným prvkom aj s medzerami a znakmi shellu
        let g = Fake(vol("exfat"))
        r = rename("disk4s1", to: "A B;$x", identity: g.volume.identity, hooks: hooks(g))
        expect(g.calls == [["rename", "disk4s1", "A B;$x"]], "premenovanie: meno je jeden argument bez shellu")
        // „-meno“ sa nespustí
        let h = Fake(vol("exfat"))
        r = rename("disk4s1", to: "-fs", identity: h.volume.identity, hooks: hooks(h))
        expect(!r.ok && h.calls.isEmpty, "premenovanie: meno s „-“ sa nespustí")
        // Zmenený odtlačok: žiadne volanie
        let i = Fake(vol("exfat"))
        r = rename("disk4s1", to: "NOVE", identity: "zly", hooks: hooks(i))
        expect(!r.ok && i.calls.isEmpty && r.message == changedText, "zmenený odtlačok: nič sa nespustí")
        let j = Fake(vol("exfat"))
        let stale = j.volume.identity
        j.volume.name = "INE"        // medzitým premenované inde
        r = rename("disk4s1", to: "NOVE", identity: stale, hooks: hooks(j))
        expect(!r.ok && j.calls.isEmpty, "zmenené meno od výpisu: nič sa nespustí")
        let k = Fake(vol("exfat"))
        let kid = k.volume.identity
        k.volume.size += 1
        expect(!rename("disk4s1", to: "NOVE", identity: kid, hooks: hooks(k)).ok && k.calls.isEmpty, "zmenená veľkosť: nič sa nespustí")
        let k2 = Fake(vol("exfat")); let k2id = k2.volume.identity
        k2.volume.deviceLayout += "\nX"
        expect(!rename("disk4s1", to: "NOVE", identity: k2id, hooks: hooks(k2)).ok && k2.calls.isEmpty, "zmenené zariadenie: nič sa nespustí")
        let k3 = Fake(vol("exfat")); let k3id = k3.volume.identity
        k3.volume.fsType = "msdos"
        expect(!rename("disk4s1", to: "NOVE", identity: k3id, hooks: hooks(k3)).ok && k3.calls.isEmpty, "zmenený súborový systém: nič sa nespustí")
        // Zmizlý zväzok a nesprávne id
        let l = Fake(vol("exfat")); let lid = l.volume.identity
        l.volume.id = "disk4s2"
        expect(!rename("disk4s1", to: "NOVE", identity: lid, hooks: hooks(l)).ok && l.calls.isEmpty, "zmizol zväzok: nič sa nespustí")
        expect(!rename("disk4s1 -x", to: "NOVE", identity: lid, hooks: hooks(l)).ok && !rename("../disk4", to: "N", identity: lid, hooks: hooks(l)).ok && l.calls.isEmpty, "neplatné id sa odmietne")
        // NTFS (po výpise odmietnutý)
        let m = Fake(vol("ntfs")); m.refused = [Refused(id: "disk4s1", name: "N", reason: m.volume.refusal ?? "")]
        r = rename("disk4s1", to: "NOVE", identity: m.volume.identity, hooks: hooks(m))
        expect(!r.ok && m.calls.isEmpty && !r.message.isEmpty, "NTFS: odmietnuté bez volania")
        // FAT: veľké písmená v argumente
        let n = Fake(vol("msdos"))
        _ = rename("disk4s1", to: "dovolenka", identity: n.volume.identity, hooks: hooks(n))
        expect(n.calls == [["rename", "disk4s1", "DOVOLENKA"]], "FAT: do diskutil ide veľkými písmenami")
        // Rovnaké meno: nič sa nespustí
        let o = Fake(vol("exfat"))
        r = rename("disk4s1", to: "FOTKY", identity: o.volume.identity, hooks: hooks(o))
        expect(r.ok && o.calls.isEmpty, "rovnaké meno: nič sa nespustí")
        // Chyby diskutil
        let p = Fake(vol("exfat"))
        p.output = DeviceWipe.Output(status: 1, out: "", err: "Error: -69842: Couldn't rename: ownership of the volume is required\n")
        r = rename("disk4s1", to: "NOVE", identity: p.volume.identity, hooks: hooks(p))
        expect(!r.ok && r.needsAdmin && r.message.contains(L("Tento zväzok vyžaduje práva správcu – premenujte ho v Diskovej utilite.")), "oprávnenia: text o správcovi a Diskovej utilite")
        let q = Fake(vol("exfat"))
        q.output = DeviceWipe.Output(status: 1, out: "Started rename\n", err: "\nError: -69847: Couldn't rename the volume\nVeľa ďalšieho\n")
        r = rename("disk4s1", to: "NOVE", identity: q.volume.identity, hooks: hooks(q))
        expect(!r.ok && !r.needsAdmin && r.message == "Error: -69847: Couldn't rename the volume", "iná chyba: prvý riadok diskutil")
        let s = Fake(vol("exfat"))
        var timedOut = hooks(s); timedOut.run = { _ in nil }
        r = rename("disk4s1", to: "NOVE", identity: s.volume.identity, hooks: timedOut)
        expect(!r.ok && !r.message.isEmpty, "časový limit: zlyhanie so správou")
        // Časový limit, ale premenovanie prebehlo: skutočný stav = úspech
        let s2 = Fake(vol("exfat"))
        var late = hooks(s2)
        late.run = { args in s2.volume.name = args[2]; s2.volume.mountPoint = "/Volumes/" + args[2]; return nil }
        r = rename("disk4s1", to: "NOVE", identity: s2.volume.identity, hooks: late)
        expect(r.ok && r.name == "NOVE" && r.newMount == "/Volumes/NOVE" && r.oldMount == "/Volumes/FOTKY", "časový limit, ale premenované: úspech podľa výpisu")
        return failures
    }
}
#endif
