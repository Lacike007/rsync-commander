// „Vymazať USB kľúč, kartu alebo externý disk“ na macOS: výber zariadení (diskutil), overenie, že je to stále to isté
// zariadenie, (podľa spôsobu) prepísanie nulami (diskutil secureErase 0) a nový oddiel (diskutil eraseDisk). Okno je v DeviceWipeUI.swift.
#if os(macOS)
import CryptoKit
import Foundation
import IOKit

enum DeviceWipe {
    struct Partition: Equatable {
        var id: String
        var name: String
        var mountPoint: String
        var size: Int64
        var uuid: String
    }

    struct Device: Equatable {
        var id: String            // disk4
        var media: String         // SanDisk Ultra
        var bus: String           // USB, Secure Digital
        var size: Int64
        var partitions: [Partition]
        /// Sériové číslo z hardvéru (USB / čítačka kariet); prázdne, keď ho zariadenie nehlási.
        var serial: String = ""
        /// Zariadenie je veľké (upozornenie, nie odmietnutie).
        var large: Bool { size > 128 * 1_000_000_000 }

        var title: String {
            let size = ByteCountFormatter.string(fromByteCount: self.size, countStyle: .file)
            let names = partitions.map { $0.name }.filter { !$0.isEmpty }
            return "\(media.isEmpty ? id : media) · \(size) · \(bus) · \(id)" + (names.isEmpty ? "" : " — " + names.joined(separator: ", "))
        }

        /// Odtlačok bez oddielov – po prepísaní nulami oddiely zmiznú, zariadenie je to isté.
        var baseIdentity: String { [id, media, bus, String(size), serial].joined(separator: "\n") }

        /// Rozloženie bez názvov a UUID (id a veľkosť oddielov): nemení sa odpojením zväzkov.
        var layout: String { ([baseIdentity] + partitions.map { $0.id + "|" + String($0.size) }).joined(separator: "\n") }

        /// Odtlačok na overenie tesne pred zápisom: zariadenie mohlo byť medzitým vymenené za iné.
        var identity: String {
            ([id, media, bus, String(size), serial] + partitions.map { $0.uuid + "|" + $0.name + "|" + String($0.size) }).joined(separator: "\n")
        }
    }

    enum FileSystem: String, CaseIterable {
        case exfat, fat32
        var title: String { self == .exfat ? "exFAT" : "FAT32" }
        var diskutilName: String { self == .exfat ? "ExFAT" : "FAT32" }
        var maxLabel: Int { 11 }   // exFAT aj FAT32: diskutil dlhší názov exFAT odmietne (overené)
    }

    /// Spôsob vymazania. Mená sú rovnaké ako v linux/rsc_wipe.py a v prepínači `--method`.
    enum Method: String, CaseIterable {
        /// Len nový prázdny súborový systém – rýchle; staré dáta sa obnovovacími nástrojmi dajú získať späť.
        case format
        /// Prepísanie celého zariadenia nulami a potom formátovanie – pomalé.
        case overwrite
    }

    // MARK: - Výber zariadení

    /// Najväčšie ponúkané zariadenie: 2 TiB (limit tabuľky MBR; skutočný „2 TB“ disk má 2,0004·10^12 B).
    static let maxSize: Int64 = 2 * (1 << 40)

    /// Dôvod, prečo zariadenie nemožno vymazať, alebo nil. `info` = `diskutil info -plist` celého disku.
    /// `systemDisks` = disky, na ktorých je systém, domovský priečinok alebo appka.
    /// `partitionContent` = obsah oddielov z `diskutil list -plist` (Apple_RAID…); `spansDisks` = oddiel je fyzická časť APFS kontajnera,
    /// ktorý má fyzické časti aj na inom disku (Fusion).
    static func refusal(_ info: [String: Any], systemDisks: Set<String>, allowImages: Bool = false,
                        partitionContent: [String] = [], spansDisks: Bool = false) -> String? {
        let id = info["DeviceIdentifier"] as? String ?? ""
        guard info["WholeDisk"] as? Bool == true, !id.isEmpty else { return L("Nie je to celé zariadenie, len oddiel.") }
        // Syntetický disk (APFS kontajner) nie je zariadenie – vymazať sa dá len fyzický disk pod ním.
        if info["APFSPhysicalStores"] != nil {
            return L("Je to APFS kontajner, nie fyzické zariadenie.")
        }
        if isVolumeSetMember(info, partitionContent: partitionContent) || spansDisks {
            return L("Zariadenie je súčasťou väčšieho zväzku (RAID, Fusion Drive alebo APFS kontajner na viacerých diskoch) – vymazaním by sa poškodil celý zväzok.")
        }
        let bus = info["BusProtocol"] as? String ?? ""
        let virtual = (info["VirtualOrPhysical"] as? String ?? "") == "Virtual" || bus == "Disk Image"
        if virtual && !allowImages { return L("Je to obraz disku alebo virtuálny disk.") }
        if !virtual {
            // Externé USB disky (HDD aj SSD) sa ponúkajú rovnako ako kľúče a karty; interné, systémové, zálohové a obrazy nie.
            guard ["USB", "Secure Digital"].contains(bus) else { return L("Nie je pripojené cez USB ani čítačku kariet (\(bus)).") }
            // Vstavaná čítačka kariet sa hlási ako interná; inak musí byť zariadenie externé.
            if info["Internal"] as? Bool == true && bus != "Secure Digital" { return L("Je to interný disk.") }
            let removable = info["Removable"] as? Bool == true || info["RemovableMedia"] as? Bool == true || info["Ejectable"] as? Bool == true
            if !removable { return L("Zariadenie sa nedá vysunúť – nevyzerá ako kľúč, karta ani externý disk.") }
        }
        if systemDisks.contains(id) { return L("Je na ňom systém, domovský priečinok alebo táto appka.") }
        if info["OSInternalMedia"] as? Bool == true { return L("Je to disk so systémom.") }
        let size = (info["Size"] as? NSNumber)?.int64Value ?? 0
        if size <= 0 { return L("Veľkosť zariadenia sa nedá zistiť.") }
        // Tabuľka oddielov MBR (eraseDisk … MBR) nezvládne viac ako 2 TiB; rovnaký limit ako na Linuxe a Windowse.
        if size > maxSize { return L("Zariadenie je väčšie ako 2 TiB – tabuľka oddielov MBR väčšie nezvládne.") }
        if info["Writable"] as? Bool == false || info["WritableMedia"] as? Bool == false { return L("Zariadenie je len na čítanie (prepínač zámku na karte?).") }
        return nil
    }

    /// Disk je členom AppleRAID, CoreStorage (Fusion) alebo má taký oddiel – `diskutil info -plist` aj `list -plist` ich označujú.
    static func isVolumeSetMember(_ info: [String: Any], partitionContent: [String] = []) -> Bool {
        let keys = ["RAIDMaster", "RAIDSlice", "RAIDSetMembers", "RAIDSetUUID", "RAIDMemberUUID",
                    "CoreStorageLVGUUID", "CoreStoragePVs", "CoreStorageRole", "CoreStoragePVUUID"]
        for key in keys {
            guard let value = info[key] else { continue }
            if let flag = value as? Bool { if flag { return true } } else if let text = value as? String { if !text.isEmpty { return true } } else { return true }
        }
        return partitionContent.contains { ["Apple_RAID", "Apple_RAID_Offline", "Apple_CoreStorage"].contains($0) }
    }

    /// Niektorý APFS kontajner z `diskutil list -plist` má fyzickú časť na tomto disku (`id`, `partIDs`) a aj na inom disku.
    static func apfsSpansDisks(_ entries: [[String: Any]], id: String, partIDs: Set<String>) -> Bool {
        func whole(_ store: String) -> String { store.range(of: "^disk[0-9]+", options: .regularExpression).map { String(store[$0]) } ?? store }
        for container in entries {
            let stores = (container["APFSPhysicalStores"] as? [[String: Any]] ?? []).compactMap { $0["DeviceIdentifier"] as? String }
            if stores.contains(where: { partIDs.contains($0) || whole($0) == id }) && stores.contains(where: { whole($0) != id }) { return true }
        }
        return false
    }

    static func plist(_ arguments: [String]) -> [String: Any]? {
        guard let output = run("/usr/sbin/diskutil", arguments, timeout: 60), output.status == 0,
              let object = try? PropertyListSerialization.propertyList(from: Data(output.out.utf8), format: nil) else { return nil }
        return object as? [String: Any]
    }

    /// Celé disky, na ktorých je systém (/), domovský priečinok alebo táto appka.
    /// nil = systémový disk sa nepodarilo zistiť (vtedy sa nič neponúkne).
    static func systemDisks() -> Set<String>? {
        var result = Set<String>()
        for path in ["/", "/System/Volumes/Data", NSHomeDirectory(), Bundle.main.bundlePath] {
            // diskutil pozná len prípojný bod zväzku, nie ľubovoľnú cestu.
            let volume = (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeURLKey]))?.volume?.path ?? path
            guard let info = plist(["info", "-plist", volume]), let parent = info["ParentWholeDisk"] as? String else {
                if path == "/" || path == NSHomeDirectory() || path == Bundle.main.bundlePath { return nil }
                continue
            }
            do {
                result.insert(parent)
                // APFS: zväzok leží na syntetickom disku; fyzický disk je „APFSPhysicalStores“.
                if let stores = info["APFSPhysicalStores"] as? [[String: Any]] {
                    for store in stores {
                        if let id = store["APFSPhysicalStore"] as? String, let whole = plist(["info", "-plist", id])?["ParentWholeDisk"] as? String {
                            result.insert(whole)
                        }
                    }
                }
            }
        }
        return result
    }

    /// Sériové číslo zariadenia z registra IOKit (USB „USB Serial Number“ / „Serial Number“), hľadá sa smerom k rodičom.
    static func hardwareSerial(_ bsdName: String) -> String {
        guard bsdName.range(of: "^disk[0-9]+$", options: .regularExpression) != nil,
              let matching = IOBSDNameMatching(kIOMainPortDefault, 0, bsdName) else { return "" }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return "" }
        defer { IOObjectRelease(service) }
        for key in ["USB Serial Number", "kUSBSerialNumberString", "Serial Number", "SerialNumber"] {
            if let value = IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                                           IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) {
                let text = (value as? String ?? (value as? Data).map { String(decoding: $0, as: UTF8.self) } ?? "")
                    .unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }.map(String.init).joined()
                    .trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { return text }
            }
        }
        return ""
    }

    /// Počet bajtov zapísaných na zariadenie od jeho pripojenia (štatistika ovládača IOBlockStorageDriver v IOKit; číta sa
    /// bez práv správcu). Slúži na skutočný priebeh prepisovania, keď `diskutil secureErase` percentá nehlási. nil = nedá sa zistiť.
    static func bytesWritten(_ bsdName: String) -> Int64? {
        guard bsdName.range(of: "^disk[0-9]+$", options: .regularExpression) != nil,
              let matching = IOBSDNameMatching(kIOMainPortDefault, 0, bsdName) else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let value = IORegistryEntrySearchCFProperty(service, kIOServicePlane, "Statistics" as CFString, kCFAllocatorDefault,
                                                          IOOptionBits(kIORegistryIterateParents | kIORegistryIterateRecursively)),
              let stats = value as? [String: Any], let bytes = stats["Bytes (Write)"] as? NSNumber else { return nil }
        return bytes.int64Value
    }

    /// Zapisuje práve niekto na zariadenie? (dva odbery štatistiky zápisov v odstupe; nedá sa zistiť = nie)
    static func deviceIsBeingWritten(_ bsdName: String, gap: TimeInterval = 6, stop: () -> Bool = { false }) -> Bool {
        guard let first = bytesWritten(bsdName) else { return false }
        var left = gap   // prerušiteľné: zrušenie nečaká celých 6 s
        while left > 0, !stop() { let slice = min(0.25, left); Thread.sleep(forTimeInterval: slice); left -= slice }
        if stop() { return false }
        guard let second = bytesWritten(bsdName) else { return false }
        return second > first
    }

    /// Odber pre `waitUntilQuiet`: keď sa štatistika zápisov nedá prečítať (zariadenie vytiahnuté, alebo sa len na chvíľu
    /// stratilo), počká sa rovnako dlho ako pri bežnom odbere – ticho bez čakania by zámok uvoľnilo okamžite.
    static func writtenOrUnknown(_ bsdName: String, gap: TimeInterval = 6) -> Bool {
        guard bytesWritten(bsdName) != nil else { Thread.sleep(forTimeInterval: gap); return false }
        return deviceIsBeingWritten(bsdName, gap: gap)
    }

    /// Čaká, kým na zariadenie nikto nezapisuje `quiet` odberov po sebe (jeden tichý odber nestačí: pomalý kľúč medzi
    /// dávkami zápisov démona macOS aj niekoľko sekúnd mlčí), najviac `limit` sekúnd. Vráti true, keď sa ticha dočkal.
    @discardableResult
    static func waitUntilQuiet(_ bsdName: String, quiet: Int = 5, limit: TimeInterval = 1800,
                               writing: (String) -> Bool = { writtenOrUnknown($0) }, now: () -> TimeInterval = { monotonic() }) -> Bool {
        let deadline = now() + limit
        var calm = 0
        while calm < quiet {
            if now() >= deadline { return false }
            calm = writing(bsdName) ? 0 : calm + 1
        }
        return true
    }

    /// Podiel zapísaného z veľkosti zariadenia (0…0,99), alebo nil, keď údaje nie sú. Pred dokončením sa nikdy neukáže 100 %.
    static func writtenFraction(baseline: Int64?, now: Int64?, size: Int64) -> Double? {
        guard let baseline, let now, size > 0, now >= baseline else { return nil }
        return min(0.99, Double(now - baseline) / Double(size))
    }

    /// Ciele Time Machine: mená a prípojné body (`tmutil destinationinfo -X`).
    static func timeMachine() -> (names: Set<String>, mounts: Set<String>) {
        guard let output = run("/usr/bin/tmutil", ["destinationinfo", "-X"], timeout: 60), output.status == 0,
              let object = try? PropertyListSerialization.propertyList(from: Data(output.out.utf8), format: nil) as? [String: Any] else { return ([], []) }
        var names = Set<String>(), mounts = Set<String>()
        for d in object["Destinations"] as? [[String: Any]] ?? [] {
            if let name = d["Name"] as? String, !name.isEmpty { names.insert(name) }
            if let mount = d["MountPoint"] as? String, !mount.isEmpty { mounts.insert(mount) }
        }
        return (names, mounts)
    }

    static var allowImages: Bool { ProcessInfo.processInfo.environment["RSC_WIPE_TEST_IMAGES"] == "1" }

    /// Zariadenia, ktoré sa dajú vymazať, a tie ostatné s dôvodom (pre vysvetlenie, prečo tam kľúč nie je).
    static func devices() -> (ok: [Device], refused: [(String, String)]) {
        guard let list = plist(["list", "-plist"]), let whole = list["WholeDisks"] as? [String] else { return ([], []) }
        // Bez istoty, kde je systém a domovský priečinok, sa neponúkne nič.
        guard let system = systemDisks() else {
            return ([], [(L("Tento Mac"), L("Nepodarilo sa zistiť, na ktorom disku je systém – z bezpečnosti sa neponúka žiadne zariadenie."))])
        }
        let backups = timeMachine()
        var ok: [Device] = []
        var refused: [(String, String)] = []
        let entries = list["AllDisksAndPartitions"] as? [[String: Any]] ?? []
        for id in whole {
            guard let info = plist(["info", "-plist", id]) else { continue }
            let entryForRefusal = (list["AllDisksAndPartitions"] as? [[String: Any]] ?? []).first { $0["DeviceIdentifier"] as? String == id } ?? [:]
            let partsForRefusal = entryForRefusal["Partitions"] as? [[String: Any]] ?? []
            let content = partsForRefusal.compactMap { $0["Content"] as? String } + [entryForRefusal["Content"] as? String].compactMap { $0 }
            let spans = apfsSpansDisks(list["AllDisksAndPartitions"] as? [[String: Any]] ?? [], id: id,
                                       partIDs: Set(partsForRefusal.compactMap { $0["DeviceIdentifier"] as? String }))
            if let reason = refusal(info, systemDisks: system, allowImages: allowImages, partitionContent: content, spansDisks: spans) {
                // Interné a syntetické disky (APFS kontajnery) nikoho nezaujímajú – vysvetlenie len pre externé.
                if info["Internal"] as? Bool != true && (info["VirtualOrPhysical"] as? String) != "Virtual" {
                    refused.append(((info["MediaName"] as? String ?? id), reason))
                }
                continue
            }
            let entry = entries.first { $0["DeviceIdentifier"] as? String == id } ?? [:]
            var parts = (entry["Partitions"] as? [[String: Any]] ?? []).map { p in
                Partition(id: p["DeviceIdentifier"] as? String ?? "", name: p["VolumeName"] as? String ?? "",
                          mountPoint: p["MountPoint"] as? String ?? "", size: (p["Size"] as? NSNumber)?.int64Value ?? 0,
                          uuid: p["VolumeUUID"] as? String ?? p["DiskUUID"] as? String ?? "")
            }
            // APFS: zväzky sú na syntetickom disku, ktorého fyzický oddiel leží na tomto zariadení.
            let partIDs = Set(parts.map { $0.id })
            for container in entries {
                let stores = (container["APFSPhysicalStores"] as? [[String: Any]] ?? []).compactMap { $0["DeviceIdentifier"] as? String }
                guard stores.contains(where: { partIDs.contains($0) }) else { continue }
                for v in container["APFSVolumes"] as? [[String: Any]] ?? [] {
                    parts.append(Partition(id: v["DeviceIdentifier"] as? String ?? "", name: v["VolumeName"] as? String ?? "",
                                           mountPoint: v["MountPoint"] as? String ?? "", size: (v["Size"] as? NSNumber)?.int64Value ?? 0,
                                           uuid: v["VolumeUUID"] as? String ?? ""))
                }
            }
            // Disk so zálohami Time Machine sa nikdy neponúkne (aj keď je to „len kľúč“).
            if let backup = parts.first(where: { p in (!p.name.isEmpty && backups.names.contains(p.name)) || (!p.mountPoint.isEmpty && backups.mounts.contains(p.mountPoint))
                                                    || (!p.mountPoint.isEmpty && FileManager.default.fileExists(atPath: p.mountPoint + "/Backups.backupdb")) }) {
                refused.append(((info["MediaName"] as? String ?? id),
                                L("Je na ňom záloha Time Machine („\(backup.name)“). Ak ho naozaj chcete vymazať, najprv ho odoberte v Nastaveniach systému → Time Machine.")))
                continue
            }
            ok.append(Device(id: id, media: (info["MediaName"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                             bus: info["BusProtocol"] as? String ?? "", size: (info["Size"] as? NSNumber)?.int64Value ?? 0,
                             partitions: parts, serial: hardwareSerial(id)))
        }
        return (ok, refused)
    }

    /// Odtlačok zariadenia bez oddielov podľa `diskutil info` a sériového čísla z IOKit (rovnaký tvar ako `baseIdentity`);
    /// nil = zariadenie sa nedá prečítať.
    static func currentBaseIdentity(_ id: String) -> String? {
        guard id.range(of: "^disk[0-9]+$", options: .regularExpression) != nil, let info = plist(["info", "-plist", id]) else { return nil }
        return [id, (info["MediaName"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                info["BusProtocol"] as? String ?? "", String((info["Size"] as? NSNumber)?.int64Value ?? 0),
                hardwareSerial(id)].joined(separator: "\n")
    }

    /// Meno nového oddielu: len písmená bez diakritiky, číslice, medzera, „_“ a „-“; FAT32 veľkými písmenami.
    static func label(_ raw: String, fs: FileSystem) -> String? {
        let text = raw.trimmingCharacters(in: .whitespaces)
        let allowed = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 _-")
        guard !text.isEmpty, text.count <= fs.maxLabel, text.allSatisfy({ allowed.contains($0) }), !text.hasPrefix("-") else { return nil }
        return fs == .fat32 ? text.uppercased() : text
    }

    // MARK: - Vymazanie

    struct Result {
        var ok: Bool
        var cancelled: Bool
        /// Prepísanie dobehlo celé (pri zrušení sa zariadenie aj tak naformátuje, ale prepísané je len čiastočne).
        var overwritten: Bool
        var message: String
        var needsAdmin: Bool
        /// Pri `needsAdmin`: zariadenie po odpojení (to, s čím `wipe` porovnával) – s ním sa porovnáva pri pokuse s heslom.
        var reference: Device? = nil
    }

    /// Jedna spoločná veta pre všetky výsledky, po ktorých zariadenie ostalo nenaformátované: čo to znamená a čo robiť.
    /// Názvy ponuky a spôsobu sú tie, ktoré používateľ vidí (rovnaké reťazce ako v ponuke a v dialógu).
    static var howToFormatAgain: String {
        let menu = L("Vymazať USB kľúč, kartu alebo externý disk…"), method = L("Len naformátovať (rýchle)")
        return L("Zariadenie ostane nepoužiteľné, kým ho znova nenaformátujete: Nástroje → \(menu) → \(method) (alebo v Diskovej utilite).")
    }

    /// Monotónne hodiny (nezávislé od zmeny systémového času) pre všetky čakacie rozpočty.
    static func monotonic() -> TimeInterval { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000_000 }

    /// Neúspech príkazu so heslom správcu (AppleScript): `cancelled` = používateľ zavrel okno s heslom.
    struct AdminFailure { var cancelled: Bool; var message: String }

    /// Argumenty `diskutil` pre prepísanie nulami (spôsob `overwrite`).
    static func overwriteArguments(_ device: Device) -> [String] { ["secureErase", "0", "/dev/" + device.id] }

    /// Argumenty `diskutil` pre nový oddiel (obidva spôsoby). `label` je už overené.
    static func formatArguments(_ device: Device, fs: FileSystem, label: String) -> [String] {
        ["eraseDisk", fs.diskutilName, label, "MBR", "/dev/" + device.id]
    }

    /// Príkaz s právami správcu: odpojenie, kontrola veľkosti a názvu média, (podľa spôsobu) prepísanie a nový oddiel.
    /// `label` je už overené (len písmená, číslice, medzera, _ a -), `device.id` je `diskN`.
    static func adminCommand(_ device: Device, fs: FileSystem, label: String, method: Method) -> String {
        let mediaHash = SHA256.hash(data: Data((device.media + "\n").utf8)).map { String(format: "%02x", $0) }.joined()
        let info = "/usr/sbin/diskutil info -plist /dev/\(device.id)"
        let guardSize = "[ $(\(info) | /usr/bin/plutil -extract Size raw -o - -) = \(device.size) ]"
        let guardMedia = "[ $(\(info) | /usr/bin/plutil -extract MediaName raw -o - - | /usr/bin/sed 's/ *$//' | /usr/bin/shasum -a 256 | /usr/bin/cut -d' ' -f1) = \(mediaHash) ]"
        let overwrite = method == .overwrite ? " && /usr/sbin/diskutil secureErase 0 /dev/\(device.id)" : ""
        return "/usr/sbin/diskutil unmountDisk /dev/\(device.id) && \(guardSize) && \(guardMedia)\(overwrite) && /usr/sbin/diskutil eraseDisk \(fs.diskutilName) '\(label)' MBR /dev/\(device.id)"
    }

    /// Vonkajšie závislosti vymazania; v teste sa nahrádzajú predstieranými (žiadne skutočné zariadenie, hodiny ani spánok).
    struct Hooks {
        /// Tretí parameter: zrušenie (nil = nedá sa zrušiť). Časový limit: `eraseDisk` 30 min, ostatné (list, info, unmountDisk) 60 s.
        var run: (String, [String], (() -> Bool)?) -> Output? = {
            DeviceWipe.run($0, $1, timeout: $1.first == "eraseDisk" ? 1800 : 60, cancelled: $2)
        }
        var runStreaming: (String, [String], @escaping (String) -> Void, @escaping () -> Bool) -> Output = {
            DeviceWipe.runStreaming($0, $1, line: $2, cancelled: $3)
        }
        /// Zariadenie s oddielmi podľa `diskutil list` (nil = zmizlo alebo sa nedá ponúknuť).
        var listDevice: (String) -> Device? = { id in DeviceWipe.devices().ok.first { $0.id == id } }
        var baseIdentity: (String) -> String? = { DeviceWipe.currentBaseIdentity($0) }
        var beingWritten: (String, @escaping () -> Bool) -> Bool = { DeviceWipe.deviceIsBeingWritten($0, stop: $1) }
        var bytesWritten: (String) -> Int64? = { DeviceWipe.bytesWritten($0) }
        var sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
        var now: () -> TimeInterval = { DeviceWipe.monotonic() }
        /// Spustí príkaz s heslom správcu (AppleScript `do shell script … with administrator privileges`); nil = prešiel.
        var admin: (String) -> AdminFailure? = { command in
            var error: NSDictionary?
            _ = NSAppleScript(source: "do shell script \"\(command)\" with administrator privileges")?.executeAndReturnError(&error)
            guard let error else { return nil }
            return AdminFailure(cancelled: (error[NSAppleScript.errorNumber] as? Int) == -128,
                                message: error[NSAppleScript.errorMessage] as? String ?? "")
        }
    }

    /// Vymaže zariadenie a vytvorí jeden oddiel: `overwrite` ho najprv prepíše nulami, `format` len vytvorí nový prázdny
    /// súborový systém (bez priebehu, nedá sa zrušiť). Kontroly sú pri obidvoch rovnaké.
    /// `progress` dostáva 0…1 (z ľubovoľného vlákna; neklesá a pred skutočným dokončením formátovania nepresiahne 0,99).
    /// `waiting` dostane text, keď sa čaká na uvoľnenie zariadenia (po zrušení prepisovania macOS ešte dopisuje; aj pri
    /// krátkej zaneprázdnenosti), a prázdny text, keď čakanie skončilo. `stopWaiting` je druhá, výslovná žiadosť
    /// „prestať čakať“ na zariadenie po zrušení prepisovania (zariadenie sa potom nenaformátuje).
    static func wipe(_ device: Device, fs: FileSystem, label: String, method: Method = .overwrite,
                     progress: @escaping (Double) -> Void, cancelled: @escaping () -> Bool,
                     waiting: @escaping (String) -> Void = { _ in },
                     stopWaiting: @escaping () -> Bool = { false }, hooks: Hooks = Hooks()) -> Result {
        guard let label = self.label(label, fs: fs) else {
            return Result(ok: false, cancelled: false, overwritten: false, message: L("Neplatné meno oddielu."), needsAdmin: false)
        }
        if fs == .fat32 && device.size < 64_000_000 {
            return Result(ok: false, cancelled: false, overwritten: false,
                          message: L("FAT32 potrebuje zariadenie aspoň 64 MB – zvoľte exFAT."), needsAdmin: false)
        }
        let changedBefore = Result(ok: false, cancelled: false, overwritten: false,
                                   message: L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nevymazalo. Vyberte ho znova."), needsAdmin: false)
        // Tesne pred zápisom: je to stále to isté zariadenie a stále spĺňa pravidlá?
        guard let listed = hooks.listDevice(device.id), listed.identity == device.identity else { return changedBefore }
        let unmount = hooks.run("/usr/sbin/diskutil", ["unmountDisk", "/dev/" + device.id], { cancelled() })
        if cancelled() {   // zrušené počas odpájania: nič sa nezačalo
            return Result(ok: false, cancelled: true, overwritten: false, message: L("Zrušené – nič sa nevymazalo."), needsAdmin: false)
        }
        if unmount?.status != 0 {
            return Result(ok: false, cancelled: false, overwritten: false,
                          message: L("Zariadenie sa nedá odpojiť – zatvorte súbory a programy, ktoré ho používajú.") + " " + firstLine((unmount?.err ?? "") + (unmount?.out ?? "")),
                          needsAdmin: false)
        }
        // Po odpojení, tesne pred zápisom: na tom mieste musí byť stále to isté zariadenie (kľúč mohol byť vymenený).
        // Odpojené oddiely sa hlásia o niečo inak (napr. UUID zväzku), preto sa tu zafixuje „odpojený“ odtlačok, s ktorým
        // sa porovnáva pri každom ďalšom pokuse; rozloženie (id a veľkosti oddielov) a základ musia sedieť s výberom.
        guard let reference = hooks.listDevice(device.id), reference.baseIdentity == device.baseIdentity,
              reference.layout == device.layout else { return changedBefore }
        // Kým oddiely ešte existujú (celý formát, prvý pokus prepisovania), porovnáva sa plný odtlačok vrátane UUID oddielov;
        // po začatí prepisovania už môže sedieť len základný odtlačok (oddiely zmizli).
        var partitionsIntact = true
        func stillSame() -> Bool {
            if partitionsIntact {
                guard let now = hooks.listDevice(device.id) else { return false }
                return now.identity == reference.identity && now.baseIdentity == device.baseIdentity
            }
            // Jedno zlyhané `diskutil info` (umierajúci kľúč) nesmie ukončiť čakanie: nil sa skúsi až 3×, odlišný odtlačok hneď zlyhá.
            for attempt in 0..<3 {
                if let current = hooks.baseIdentity(device.id) { return current == device.baseIdentity }
                if attempt < 2 { hooks.sleep(1) }
            }
            return false
        }
        // Priebeh: neklesá (dva zdroje – percentá z diskutil a štatistika zápisov) a nie je 100 %, kým formát nedobehol.
        let reportLock = NSLock()
        var lastReported = -1.0
        func report(_ fraction: Double, final: Bool = false) {
            let value = final ? 1 : min(0.99, max(0, fraction))
            // Spätné volanie je pod zámkom: hodnoty prichádzajú v poradí (aj z dvoch vlákien) a po 1 už nič.
            reportLock.lock()
            if value > lastReported { lastReported = value; progress(value) }
            reportLock.unlock()
        }
        func nap(_ seconds: TimeInterval, until stop: () -> Bool) {
            var left = seconds
            while left > 0, !stop() { let slice = min(0.25, left); hooks.sleep(slice); left -= slice }
        }
        /// `retryWhileBusy` s oznámením konca čakania (prázdny text) a rýchlou reakciou na zastavenie.
        func retrying<T>(limit: TimeInterval, text: String, attempt: () -> T, isBusy: (T) -> Bool,
                         stopped: () -> Bool) -> (value: T?, timedOut: Bool, stopped: Bool) {
            var announced = false
            let result = retryWhileBusy(limit: limit, interval: busyInterval, attempt: attempt, isBusy: isBusy, stopped: stopped,
                                        sleep: { nap($0, until: stopped) }, now: hooks.now, onWait: { announced = true; waiting(text) })
            if announced { waiting("") }
            return result
        }
        let busyText = L("Zariadenie je zaneprázdnené – skúšam znova…")
        let longWait = L("Čakám, kým macOS zastaví prepisovanie – môže to trvať niekoľko minút. Zariadenie nevyťahujte.")
        let afterCancelText = L("Prepisovanie zrušené, ale macOS ešte dopisuje na zariadenie, preto sa nenaformátovalo. Počkajte, kým jeho činnosť ustane.") + " " + howToFormatAgain
        var wasCancelled = false
        var overwritten = false
        var stillWriting = false
        var eraseStarted = false   // náš `eraseDisk` sa už spustil: oddiely mohli zmiznúť, mení sa pravdivý text aj porovnanie
        if method == .overwrite {
            // Zrušené ešte pred spustením prepisovania: nič sa nezačalo, zariadenie ostáva tak, ako je (len odpojené).
            if cancelled() { return Result(ok: false, cancelled: true, overwritten: false, message: L("Zrušené – nič sa nevymazalo."), needsAdmin: false) }
            var identityLost = false
            var cancelledBeforeSpawn = false
            // Hneď po predchádzajúcom zrušenom prepisovaní môže byť zariadenie ešte chvíľu zaneprázdnené – krátko sa počká.
            let attempt: () -> Output? = {
                // Pred KAŽDÝM pokusom: je na tom mieste stále to isté zariadenie?
                guard stillSame() else { identityLost = true; return nil }
                // Zrušenie, ktoré prišlo počas kontroly: `secureErase` by sa potom minúty nedal zastaviť, preto sa nespustí.
                if cancelled() { cancelledBeforeSpawn = true; return nil }
                // `diskutil secureErase 0` na USB často nehlási percentá vôbec; vtedy sa priebeh berie zo štatistiky zápisov ovládača.
                let baseline = hooks.bytesWritten(device.id)
                let seen = NSLock()
                var sawPercent = false
                var running = true
                DispatchQueue.global(qos: .utility).async {
                    var waited = 0.0
                    while true {
                        Thread.sleep(forTimeInterval: 0.25)
                        waited += 0.25
                        seen.lock(); let stop = !running, real = sawPercent; seen.unlock()
                        if stop { return }
                        guard waited >= 2 else { continue }
                        waited = 0
                        if !real, let f = writtenFraction(baseline: baseline, now: hooks.bytesWritten(device.id), size: device.size) { report(f) }
                    }
                }
                defer { seen.lock(); running = false; seen.unlock() }
                let parser = PercentParser()
                let output = hooks.runStreaming("/usr/sbin/diskutil", overwriteArguments(device), { text in
                    if let value = parser.feed(text) { seen.lock(); sawPercent = true; seen.unlock(); report(value) }
                }, {
                    if cancelled() { wasCancelled = true; return true }
                    return false
                })
                // Zaneprázdnené zariadenie sa neotvorilo, nič sa nezapísalo; inak už oddiely nemusia existovať.
                if !(output.status != 0 && isBusyText(output.err + output.out)) { partitionsIntact = false }
                return output
            }
            let isBusyErase: (Output?) -> Bool = { out in
                guard let out else { return false }
                return !wasCancelled && out.status != 0 && isBusyText(out.err + out.out)
            }
            var started = retrying(limit: busyRetryShort, text: busyText, attempt: attempt, isBusy: isBusyErase, stopped: { cancelled() })
            // Zaneprázdnené aj po 30 s: ak na zariadenie niekto stále zapisuje (dopisuje skoršie prepisovanie), nejde o oprávnenia – čaká sa ďalej.
            if started.timedOut && !identityLost && hooks.beingWritten(device.id, { cancelled() }) {
                stillWriting = true
                started = retrying(limit: busyWaitAfterCancel, text: longWait, attempt: attempt, isBusy: isBusyErase, stopped: { cancelled() })
            }
            if identityLost { return changedBefore }   // zlyhalo len zaneprázdnené zariadenie, nič sa nezapísalo
            if started.stopped || cancelledBeforeSpawn {
                return Result(ok: false, cancelled: true, overwritten: false, message: L("Zrušené – nič sa nevymazalo."), needsAdmin: false)
            }
            guard let erase = started.value.flatMap({ $0 }) else { return changedBefore }
            overwritten = erase.status == 0 && !wasCancelled
            if erase.status != 0 && !wasCancelled {
                let text = erase.err + erase.out
                if isBusyText(text) && !needsAdminText(text) {
                    // Zaneprázdnené ani po čakaní: ak sa na zariadenie stále zapisuje, ide o dopisovanie, inak o chýbajúce práva.
                    if stillWriting {
                        return Result(ok: false, cancelled: false, overwritten: false,
                                      message: L("macOS ešte zapisuje na zariadenie (asi dopisuje skoršie prepisovanie), preto sa nenaformátovalo. Počkajte, kým jeho činnosť ustane, a skúste to znova."),
                                      needsAdmin: false)
                    }
                    return Result(ok: false, cancelled: false, overwritten: false,
                                  message: L("macOS na vymazanie tohto zariadenia vyžaduje heslo správcu."), needsAdmin: true, reference: reference)
                }
                let admin = needsAdminText(text)
                return Result(ok: false, cancelled: false, overwritten: false,
                              message: admin ? L("macOS na vymazanie tohto zariadenia vyžaduje heslo správcu.")
                                : L("Prepisovanie zlyhalo:") + " " + firstLine(text) + "\n" + L("Zariadenie môže byť čiastočne prepísané a je odpojené.") + " " + howToFormatAgain,
                              needsAdmin: admin, reference: admin ? reference : nil)
            }
            stillWriting = false
        } else if cancelled() {
            return Result(ok: false, cancelled: true, overwritten: false, message: L("Zrušené – nič sa nevymazalo."), needsAdmin: false)
        }
        // Pred formátovaním (a pred každým ďalším pokusom): je na tom mieste stále to isté zariadenie
        // (kľúč mohol byť vytiahnutý a vložený iný)?
        var identityLost = false
        // Aj po zrušení sa zariadenie naformátuje, aby ostalo použiteľné. Po zrušení prepisovania ho ešte môže chvíľu
        // držať démon macOS (storagekitd), ktorý dopisuje – kým nie je voľné, `eraseDisk` hlási -69877; čaká sa až 15 minút
        // alebo kým používateľ druhýkrát nestlačí Zastaviť (`stopWaiting`).
        let afterCancel = wasCancelled && method == .overwrite
        let attempt: () -> Output? = {
            guard stillSame() else { identityLost = true; return nil }
            // Od spustenia `eraseDisk` môžu oddiely zmiznúť: ďalej sa porovnáva len základný odtlačok.
            eraseStarted = true
            partitionsIntact = false
            return hooks.run("/usr/sbin/diskutil", formatArguments(device, fs: fs, label: label), nil)
        }
        let isBusy: (Output?) -> Bool = { out in out.map { $0.status != 0 && isBusyText($0.err + $0.out) } ?? false }
        var tries = retrying(limit: afterCancel ? busyWaitAfterCancel : busyRetryShort, text: afterCancel ? longWait : busyText, attempt: attempt, isBusy: isBusy,
                             stopped: { afterCancel ? stopWaiting() : cancelled() })
        // Zaneprázdnené aj po 30 s: ak na zariadenie niekto stále zapisuje (dopisuje prerušené prepisovanie), nejde o oprávnenia – čaká sa ďalej.
        if tries.timedOut && !afterCancel && !tries.stopped && hooks.beingWritten(device.id, { cancelled() }) {
            stillWriting = true
            tries = retrying(limit: busyWaitAfterCancel, text: longWait, attempt: attempt, isBusy: isBusy, stopped: { cancelled() })
        }
        if identityLost {
            // „Nič sa nevymazalo“ platí len vtedy, keď sa nezačalo nič (len formát bez spusteného `eraseDisk`).
            return Result(ok: false, cancelled: wasCancelled, overwritten: overwritten,
                          message: method == .format && !eraseStarted ? changedBefore.message
                            : L("Zariadenie sa počas vymazávania odpojilo alebo zmenilo – nový oddiel sa nevytvoril.") + " " + howToFormatAgain, needsAdmin: false)
        }
        if tries.stopped {
            if afterCancel {
                return Result(ok: false, cancelled: true, overwritten: false,
                              message: afterCancelText,
                              needsAdmin: false)
            }
            if overwritten {
                // Prepisovanie dobehlo celé; zrušené bolo až čakanie pred formátom.
                return Result(ok: false, cancelled: true, overwritten: true,
                              message: L("Prepisovanie dobehlo, ale po zrušení sa zariadenie nenaformátovalo. Je prepísané nulami a bez oddielov.") + " " + howToFormatAgain,
                              needsAdmin: false)
            }
            return Result(ok: false, cancelled: true, overwritten: false, message: L("Zrušené – nič sa nevymazalo."), needsAdmin: false)
        }
        let formatValue: Output? = tries.value.flatMap { $0 }
        guard let format = formatValue, format.status == 0 else {
            let text = (formatValue?.err ?? "") + (formatValue?.out ?? "")
            if tries.timedOut && (afterCancel || stillWriting || overwritten) {
                // Po DOKONČENOM prepisovaní ostáva `overwritten`; text hovorí, že zariadenie je prepísané a bez oddielov.
                return Result(ok: false, cancelled: afterCancel, overwritten: overwritten,
                              message: afterCancel
                                ? afterCancelText
                                : overwritten
                                ? L("Prepisovanie dobehlo, ale zariadenie sa nenaformátovalo. Je prepísané nulami a bez oddielov.") + " " + howToFormatAgain
                                : L("macOS ešte zapisuje na zariadenie (asi dopisuje skoršie prepisovanie), preto sa nenaformátovalo. Počkajte, kým jeho činnosť ustane, a skúste to znova.") + " " + howToFormatAgain,
                              needsAdmin: false)
            }
            if method == .format, let value = formatValue, needsAdminText(text) || isBusyText(value.err + value.out) {
                // Ak náš `eraseDisk` už začal, zariadenie môže byť bez oddielov – dialóg o hesle to musí povedať pravdivo.
                return Result(ok: false, cancelled: false, overwritten: false,
                              message: L("macOS na vymazanie tohto zariadenia vyžaduje heslo správcu."), needsAdmin: true, reference: eraseStarted ? nil : reference)
            }
            return Result(ok: false, cancelled: wasCancelled, overwritten: overwritten,
                          message: L("Nový oddiel sa nepodarilo vytvoriť.") + " " + firstLine(text) + " " + howToFormatAgain,
                          needsAdmin: false)
        }
        report(1, final: true)   // formát naozaj dobehol
        if method == .format {
            return Result(ok: true, cancelled: false, overwritten: false,
                          message: L("Zariadenie je naformátované.") + " (\(fs.title) \(quoted(label)))", needsAdmin: false)
        }
        return Result(ok: !wasCancelled, cancelled: wasCancelled, overwritten: overwritten,
                      message: wasCancelled
                        ? L("Prepisovanie zrušené – zariadenie je prepísané len čiastočne, ale naformátované ako \(fs.title) „\(label)“.")
                        : L("Hotovo. Zariadenie je celé prepísané nulami a naformátované ako \(fs.title) „\(label)“."),
                      needsAdmin: false)
    }

    // Čakanie na uvoľnenie zariadenia: -69877 „Couldn't open device“ znamená, že ho ešte niekto drží (po zrušení prepisovania démon macOS).
    static let busyInterval: TimeInterval = 5
    static let busyRetryShort: TimeInterval = 30
    static let busyWaitAfterCancel: TimeInterval = 15 * 60

    /// Opakuje `attempt`, kým je výsledok „zaneprázdnené“, najviac `limit` sekúnd; `onWait` sa zavolá raz pri prvom čakaní.
    /// Hodiny a spánok sa dajú nahradiť (test).
    static func retryWhileBusy<T>(limit: TimeInterval, interval: TimeInterval, attempt: () -> T, isBusy: (T) -> Bool,
                                  stopped: () -> Bool = { false },
                                  sleep: (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
                                  now: () -> TimeInterval = { DeviceWipe.monotonic() },
                                  onWait: () -> Void = {}) -> (value: T?, timedOut: Bool, stopped: Bool) {
        let start = now()
        // Zastavené ešte pred prvým pokusom: pokus sa vôbec nespustí (value = nil).
        if stopped() { return (nil, false, true) }
        var value = attempt()
        var announced = false
        while isBusy(value) {
            if stopped() { return (value, false, true) }
            if now() - start >= limit { return (value, true, false) }
            if !announced { announced = true; onWait() }
            sleep(interval)
            // „Prestať čakať“ počas spánku: ďalší pokus (kontrola totožnosti + eraseDisk) sa už nespustí.
            if stopped() { return (value, false, true) }
            value = attempt()
        }
        return (value, false, false)
    }

    /// Text bez riadiacich sekvencií terminálu (ESC [ … písmeno, ESC ] … BEL) a bez ostatných riadiacich znakov okrem \r a \n.
    static func stripTerminal(_ text: String) -> String {
        var out = ""
        var scalars = text.unicodeScalars.makeIterator()
        while let c = scalars.next() {
            if c == "\u{1b}" {
                guard let next = scalars.next() else { break }
                if next == "[" {
                    while let d = scalars.next(), !(d.value >= 0x40 && d.value <= 0x7e) {}
                } else if next == "]" {
                    while let d = scalars.next(), d != "\u{07}" {}
                }
                continue
            }
            if c == "\r" || c == "\n" || c.value >= 0x20 && c.value != 0x7f { out.unicodeScalars.append(c) }
        }
        return out
    }

    /// Posledné úplné percento v texte od `diskutil secureErase` – skutočný tvar je „[ - 0%..10%........ ] 10.9% “ (s desatinami;
    /// čiarka alebo bodka). Čítajú sa len čísla ZA zatváracou „]“; škála „0%..10%..“ v hranatých zátvorkách (aj nedokončená na
    /// konci kúska) sa nikdy nepoužije. 0…1, nil, keď tam úplné percento nie je.
    static func parsePercent(_ text: String) -> Double? {
        var clean = stripTerminal(text).replacingOccurrences(of: ",", with: ".")
        if let open = clean.lastIndex(of: "["), !clean[open...].contains("]") { clean = String(clean[..<open]) }   // škála ešte nie je celá
        if let close = clean.lastIndex(of: "]") { clean = String(clean[clean.index(after: close)...]) }
        var last: Double?
        var token = ""
        func valid(_ t: String) -> Bool {
            let parts = t.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count <= 2, let whole = parts.first, !whole.isEmpty, whole.count <= 3, whole.allSatisfy({ $0.isASCII && $0.isNumber }) else { return false }
            return parts.count == 1 || (!parts[1].isEmpty && parts[1].count <= 4 && parts[1].allSatisfy { $0.isASCII && $0.isNumber })
        }
        for ch in clean {
            if ch == ".", token.isEmpty { continue }   // bodky pred číslom nepatria k nemu
            if (ch.isASCII && ch.isNumber) || ch == "." { token.append(ch); if token.count > 8 { token = "!" } }
            else {
                if ch == "%", valid(token), let v = Double(token), v <= 100 { last = v / 100 }
                token = ""
            }
        }
        return last
    }

    /// Skladá výstup po kúskoch: „10.9%“ rozdelené na „10.“ + „9%“ sa prečíta až celé (pamätá si posledných 600 znakov).
    final class PercentParser {
        private var tail = ""
        func feed(_ chunk: String) -> Double? {
            tail += chunk
            if tail.count > 600 { tail = String(tail.suffix(600)) }
            return DeviceWipe.parsePercent(tail)
        }
    }


    /// Overenie pred pokusom s heslom: je na tom mieste stále to isté zariadenie? `reference` je zariadenie po odpojení, s ktorým
    /// porovnával `wipe` (odpojené oddiely hlásia iné UUID/názvy než pripojené); bez neho (formát už začal meniť oddiely) sa
    /// porovná len základ. Platí základ + rozloženie a plný odtlačok buď z výberu, alebo z odpojeného stavu.
    static func sameForAdmin(_ now: Device, device: Device, reference: Device?) -> Bool {
        guard now.baseIdentity == device.baseIdentity else { return false }
        guard let reference else { return true }
        return now.layout == reference.layout && (now.identity == reference.identity || now.identity == device.identity)
    }

    /// To isté s heslom správcu (bez priebehu): pevný príkaz, len overené meno zariadenia a oddielu. `reference` viď `sameForAdmin`.
    static func wipeAsAdmin(_ device: Device, fs: FileSystem, label: String, method: Method = .overwrite,
                            reference: Device? = nil, hooks: Hooks = Hooks()) -> Result {
        guard let label = self.label(label, fs: fs), device.id.range(of: "^disk[0-9]+$", options: .regularExpression) != nil else {
            return Result(ok: false, cancelled: false, overwritten: false, message: L("Neplatné meno oddielu."), needsAdmin: false)
        }
        // Najprv len heslo (macOS si ho na pár minút zapamätá), až potom kontrola zariadenia – okno s heslom môže
        // byť otvorené dlho a kľúč sa medzitým dá vymeniť.
        if let failure = hooks.admin("/usr/bin/true") {
            return Result(ok: false, cancelled: failure.cancelled, overwritten: false,
                          message: failure.cancelled ? L("Zrušené – nič sa nevymazalo.") : L("Vymazanie zlyhalo:") + " " + failure.message,
                          needsAdmin: false)
        }
        guard let now = hooks.listDevice(device.id), sameForAdmin(now, device: device, reference: reference) else {
            return Result(ok: false, cancelled: false, overwritten: false,
                          message: L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nevymazalo. Vyberte ho znova."), needsAdmin: false)
        }
        // Meno oddielu obsahuje len písmená, číslice, medzeru, _ a - (overené vyššie) – v úvodzovkách je bezpečné.
        // Tesne pred prepísaním ten istý príkaz znova overí veľkosť a názov média (hash názvu, aby sa do príkazu nedostal voľný text);
        // pri nezhode sa reťaz zastaví a nič sa nezapíše. Sériové číslo sa overilo tesne vyššie.
        let command = adminCommand(device, fs: fs, label: label, method: method)
        if let failure = hooks.admin(command) {
            return Result(ok: false, cancelled: failure.cancelled, overwritten: false,
                          message: failure.cancelled ? L("Zrušené – nič sa nevymazalo.") : L("Vymazanie zlyhalo:") + " " + failure.message,
                          needsAdmin: false)
        }
        if method == .format {
            return Result(ok: true, cancelled: false, overwritten: false,
                          message: L("Zariadenie je naformátované.") + " (\(fs.title) \(quoted(label)))", needsAdmin: false)
        }
        return Result(ok: true, cancelled: false, overwritten: true,
                      message: L("Hotovo. Zariadenie je celé prepísané nulami a naformátované ako \(fs.title) „\(label)“."), needsAdmin: false)
    }

    // MARK: - Pomocné

    /// Skutočná chyba oprávnení. „-69877 Couldn't open device“ sem nepatrí: znamená „zariadenie je zaneprázdnené“ (isBusyText)
    /// a ako chýbajúce práva sa berie až po opakovaných pokusoch.
    static func needsAdminText(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("ownership") || lower.contains("permission") || lower.contains("not permitted")
            || lower.contains("authoriz") || lower.contains("privilege")
    }

    static func isBusyText(_ text: String) -> Bool {
        let lower = text.lowercased()
        return lower.contains("-69877") || lower.contains("couldn't open device")
    }

    private static func firstLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
    }

    struct Output { var status: Int32; var out: String; var err: String }

    // MARK: - Spúšťanie nástrojov (každý popisovač sa zatvorí presne raz, na každej ceste)

    private static func setCloexec(_ fd: Int32) {
        let flags = fcntl(fd, F_GETFD)
        if flags >= 0 { _ = fcntl(fd, F_SETFD, flags | FD_CLOEXEC) }
    }

    private static func makePipe() -> (read: Int32, write: Int32)? {
        var fds: [Int32] = [-1, -1]
        guard pipe(&fds) == 0 else { return nil }
        setCloexec(fds[0]); setCloexec(fds[1])
        return (fds[0], fds[1])
    }

    private final class Flag {
        private let lock = NSLock()
        private var on = false
        func set() { lock.lock(); on = true; lock.unlock() }
        var value: Bool { lock.lock(); defer { lock.unlock() }; return on }
    }

    /// Číta všetky popisovače, kým nehlásia koniec (EOF/EIO), takže sa nestratí ani posledný výstup (napr. chyba -69877 na
    /// stderr); EINTR sa opakuje. Ak sa nič nedeje a `finished()` platí (nástroj skončil), skončí aj bez EOF (vnuk drží rúru).
    private static func pump(_ fds: [Int32], onData: (Int, Data) -> Void, finished: () -> Bool, abort: () -> Bool = { false }) {
        var open = fds
        var buffer = [UInt8](repeating: 0, count: 4096)
        while open.contains(where: { $0 >= 0 }) {
            if abort() { break }
            var set = open.map { pollfd(fd: $0, events: Int16(POLLIN), revents: 0) }   // záporný fd poll ignoruje
            let ready = poll(&set, nfds_t(set.count), 200)
            if ready < 0 { if errno == EINTR { continue }; break }
            if ready == 0 { if finished() { break }; continue }
            for i in set.indices where set[i].revents != 0 {
                let n = read(open[i], &buffer, buffer.count)
                if n > 0 { onData(i, Data(buffer[0..<n])) }
                else if n < 0 && (errno == EINTR || errno == EAGAIN) { continue }
                else { open[i] = -1 }
            }
        }
    }

    /// Spustí nástroj a počká na výsledok. `timeout` (sekundy, nil = bez limitu) a `cancelled`: po ich vypršaní/zavolaní sa
    /// nástroj ukončí (SIGTERM, po 2 s SIGKILL) a vráti sa nil – volajúci pri nil vždy zlyhajú bezpečne. Zaseknutý `diskutil`
    /// (umierajúci kľúč) tak nezmrazí vymazanie; ak sa ani po SIGKILL nechce skončiť, nečaká sa naň.
    static func run(_ tool: String, _ arguments: [String], timeout: TimeInterval? = nil, cancelled: (() -> Bool)? = nil) -> Output? {
        guard let out = makePipe() else { return nil }
        guard let err = makePipe() else { close(out.read); close(out.write); return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle(fileDescriptor: out.write, closeOnDealloc: false)
        p.standardError = FileHandle(fileDescriptor: err.write, closeOnDealloc: false)
        p.standardInput = FileHandle.nullDevice
        let exited = Flag()
        let done = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in exited.set(); done.signal() }
        do { try p.run() } catch {
            close(out.read); close(out.write); close(err.read); close(err.write)
            return nil
        }
        close(out.write); close(err.write)   // v rodičovi; dieťa má vlastné kópie
        let started = monotonic()
        var aborted = false
        var outData = Data(), errData = Data()
        pump([out.read, err.read], onData: { i, data in if i == 0 { outData.append(data) } else { errData.append(data) } },
             finished: { exited.value },
             abort: {
                 if let timeout, monotonic() - started >= timeout { aborted = true }
                 if let cancelled, cancelled() { aborted = true }
                 return aborted
             })
        if aborted && !exited.value {
            p.terminate()
            if done.wait(timeout: .now() + 2) == .timedOut {
                kill(p.processIdentifier, SIGKILL)
                if done.wait(timeout: .now() + 3) == .timedOut { close(out.read); close(err.read); return nil }   // nezabije sa: nečaká sa
            }
        } else {
            done.wait()   // waitUntilExit by dalo pauzy po desiatkach milisekúnd
        }
        close(out.read); close(err.read)
        if aborted { return nil }
        return Output(status: p.terminationStatus, out: String(decoding: outData, as: UTF8.self), err: String(decoding: errData, as: UTF8.self))
    }

    /// Spustí nástroj, výstup posiela po kúskoch (aj „\r“ priebeh) a skončí ho, keď `cancelled()` vráti true.
    /// `diskutil` pri výstupe do rúry zbiera text do veľkého bufera a priebeh nepošle vôbec, preto jeho štandardný výstup
    /// ide cez pseudoterminál (openpty); riadiace sekvencie sa z textu odstránia. Keď pseudoterminál nejde, použije sa rúra
    /// (aspoň konečný výstup). Argumenty sú pevné, nič sa neinterpretuje.
    static func runStreaming(_ tool: String, _ arguments: [String], line: @escaping (String) -> Void,
                             cancelled: @escaping () -> Bool) -> Output {
        let failed = Output(status: -1, out: "", err: L("diskutil sa nepodarilo spustiť."))
        guard let err = makePipe() else { return failed }
        var master: Int32 = -1, slave: Int32 = -1
        var outRead: Int32 = -1, outWrite: Int32 = -1
        if openpty(&master, &slave, nil, nil, nil) == 0 {
            outRead = master; outWrite = slave
            setCloexec(master); setCloexec(slave)
        } else if let fallback = makePipe() {
            outRead = fallback.read; outWrite = fallback.write
        } else {
            close(err.read); close(err.write)
            return failed
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        p.standardOutput = FileHandle(fileDescriptor: outWrite, closeOnDealloc: false)
        p.standardError = FileHandle(fileDescriptor: err.write, closeOnDealloc: false)
        p.standardInput = FileHandle.nullDevice
        let exited = DispatchSemaphore(value: 0)
        p.terminationHandler = { _ in exited.signal() }
        do { try p.run() } catch {
            close(outRead); close(outWrite); close(err.read); close(err.write)
            return failed
        }
        close(outWrite); close(err.write)   // v rodičovi; dieťa má vlastné kópie, po jeho skončení čítanie hlási koniec
        let lock = NSLock()
        var all = "", errors = ""
        var finished = false
        let reader = DispatchGroup()
        reader.enter()
        Thread.detachNewThread {
            var pending = Data()   // nedokončený znak UTF-8 na konci kúska
            func emit(_ bytes: Data) {
                pending.append(bytes)
                var cut = pending.count
                // Neukončená viacbajtová sekvencia ostane na ďalší kúsok.
                var back = 0
                while back < min(3, pending.count), pending[pending.count - 1 - back] & 0xC0 == 0x80 { back += 1 }
                if back < min(3, pending.count), pending[pending.count - 1 - back] & 0xC0 == 0xC0 { cut = pending.count - 1 - back }
                let text = String(decoding: pending[0..<cut], as: UTF8.self)
                pending = Data(pending[cut...])
                guard !text.isEmpty else { return }
                lock.lock(); all += text; if all.count > 16_000 { all = String(all.suffix(8_000)) }; lock.unlock()   // spinner nenarastá donekonečna
                line(text)
            }
            pump([outRead, err.read], onData: { i, data in
                if i == 0 { emit(data) } else { lock.lock(); errors += String(decoding: data, as: UTF8.self); lock.unlock() }
            }, finished: { lock.lock(); defer { lock.unlock() }; return finished })
            if !pending.isEmpty {
                let rest = String(decoding: pending, as: UTF8.self)
                lock.lock(); all += rest; lock.unlock()
                line(rest)
            }
            reader.leave()
        }
        var terminated: TimeInterval?
        while exited.wait(timeout: .now() + 0.3) == .timedOut {
            if cancelled() {
                if terminated == nil { p.terminate(); terminated = monotonic() }
                else if monotonic() - terminated! > 5 { kill(p.processIdentifier, SIGKILL) }
            }
        }
        lock.lock(); finished = true; lock.unlock()
        reader.wait()   // čitateľ skončí najneskôr ~200 ms po `finished`; až potom sa popisovače zatvoria
        close(outRead); close(err.read)
        lock.lock(); defer { lock.unlock() }
        return Output(status: p.terminationStatus, out: stripTerminal(all), err: errors)
    }

    /// Počet otvorených popisovačov tohto procesu (test úniku).
    static func openDescriptorCount() -> Int { (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd"))?.count ?? -1 }

    // MARK: - Self-test

    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }
        let stick: [String: Any] = ["DeviceIdentifier": "disk4", "WholeDisk": true, "BusProtocol": "USB", "Internal": false,
                                    "Removable": true, "Ejectable": true, "VirtualOrPhysical": "Physical", "Size": NSNumber(value: 32_000_000_000),
                                    "Writable": true, "WritableMedia": true]
        expect(refusal(stick, systemDisks: []) == nil, "USB kľúč sa ponúkne")
        var sd = stick; sd["BusProtocol"] = "Secure Digital"; sd["Internal"] = true
        expect(refusal(sd, systemDisks: []) == nil, "karta vo vstavanej čítačke sa ponúkne")
        var internalDisk = stick; internalDisk["BusProtocol"] = "Apple Fabric"; internalDisk["Internal"] = true
        expect(refusal(internalDisk, systemDisks: []) != nil, "interný disk sa odmietne")
        var nvme = stick; nvme["BusProtocol"] = "PCI-Express"
        expect(refusal(nvme, systemDisks: []) != nil, "NVMe/Thunderbolt sa odmietne")
        var internalUSB = stick; internalUSB["Internal"] = true
        expect(refusal(internalUSB, systemDisks: []) != nil, "interné USB zariadenie sa odmietne")
        var partition = stick; partition["WholeDisk"] = false
        expect(refusal(partition, systemDisks: []) != nil, "oddiel sa odmietne")
        var image = stick; image["BusProtocol"] = "Disk Image"; image["VirtualOrPhysical"] = "Virtual"
        expect(refusal(image, systemDisks: []) != nil && refusal(image, systemDisks: [], allowImages: true) == nil, "obraz disku len v teste")
        expect(refusal(stick, systemDisks: ["disk4"]) != nil, "disk so systémom/domovom/appkou sa odmietne")
        var synthesized = image; synthesized["APFSPhysicalStores"] = [["APFSPhysicalStore": "disk4s2"]]
        expect(refusal(synthesized, systemDisks: [], allowImages: true) != nil, "APFS kontajner sa odmietne")
        var huge = stick; huge["Size"] = NSNumber(value: 4_000_000_000_000)
        expect(refusal(huge, systemDisks: []) != nil, "zariadenie nad 2 TiB (limit MBR) sa odmietne")
        var atLimit = stick; atLimit["Size"] = NSNumber(value: maxSize)
        var overLimit = stick; overLimit["Size"] = NSNumber(value: maxSize + 1)
        var twoTB = stick; twoTB["Size"] = NSNumber(value: 2_000_398_934_016)
        expect(refusal(atLimit, systemDisks: []) == nil && refusal(overLimit, systemDisks: []) != nil && refusal(twoTB, systemDisks: []) == nil,
               "limit 2 TiB: presne 2 TiB a „2 TB“ disk sa ponúknu, o bajt viac nie")
        var zero = stick; zero["Size"] = NSNumber(value: 0)
        expect(refusal(zero, systemDisks: []) != nil, "nulová veľkosť sa odmietne")
        var locked = stick; locked["WritableMedia"] = false
        expect(refusal(locked, systemDisks: []) != nil, "zamknutá karta sa odmietne")
        var hdd = stick; hdd["SolidState"] = false; hdd["Size"] = NSNumber(value: 1_500_000_000_000)
        expect(refusal(hdd, systemDisks: []) == nil, "externý USB pevný disk sa ponúkne")
        var usbSSD = stick; usbSSD["SolidState"] = true; usbSSD["Size"] = NSNumber(value: 1_000_000_000_000)
        expect(refusal(usbSSD, systemDisks: []) == nil, "externé USB SSD sa ponúkne")
        var internalSSD = usbSSD; internalSSD["Internal"] = true; internalSSD["BusProtocol"] = "PCI-Express"
        expect(refusal(internalSSD, systemDisks: []) != nil, "interné SSD sa odmietne")
        var internalHDD = hdd; internalHDD["Internal"] = true; internalHDD["BusProtocol"] = "SATA"
        expect(refusal(internalHDD, systemDisks: []) != nil, "interný pevný disk sa odmietne")
        expect(refusal(hdd, systemDisks: ["disk4"]) != nil, "systémový USB disk sa odmietne")
        var osMedia = hdd; osMedia["OSInternalMedia"] = true
        expect(refusal(osMedia, systemDisks: []) != nil, "disk so systémom (OSInternalMedia) sa odmietne")
        var hddImage = hdd; hddImage["BusProtocol"] = "Disk Image"; hddImage["VirtualOrPhysical"] = "Virtual"
        expect(refusal(hddImage, systemDisks: []) != nil, "obraz disku sa odmietne aj bez SolidState")
        var fixed = stick; fixed["Removable"] = false; fixed["Ejectable"] = false; fixed["RemovableMedia"] = false
        expect(refusal(fixed, systemDisks: []) != nil, "nevysúvateľné zariadenie sa odmietne")
        var raidMember = stick; raidMember["RAIDSetUUID"] = "6C1B6A3C-0000-0000-0000-000000000000"
        var raidMaster = stick; raidMaster["RAIDMaster"] = true
        var raidNotMaster = stick; raidNotMaster["RAIDMaster"] = false
        var csMember = stick; csMember["CoreStorageRole"] = "Physical Volume"
        var csPVs = stick; csPVs["CoreStoragePVs"] = ["disk4s2"]
        expect(refusal(raidMember, systemDisks: []) != nil && refusal(raidMaster, systemDisks: []) != nil, "člen AppleRAID sa odmietne")
        expect(refusal(csMember, systemDisks: []) != nil && refusal(csPVs, systemDisks: []) != nil, "člen CoreStorage (Fusion) sa odmietne")
        expect(refusal(raidNotMaster, systemDisks: []) == nil, "RAIDMaster = false nie je dôvod na odmietnutie")
        expect(refusal(stick, systemDisks: [], partitionContent: ["Apple_RAID"]) != nil
               && refusal(stick, systemDisks: [], partitionContent: ["Apple_CoreStorage"]) != nil
               && refusal(stick, systemDisks: [], partitionContent: ["EFI", "Microsoft Basic Data"]) == nil, "oddiel Apple_RAID / Apple_CoreStorage sa odmietne, bežné oddiely nie")
        expect(refusal(stick, systemDisks: [], spansDisks: true) != nil, "APFS kontajner na viacerých diskoch sa odmietne")
        let fusionList: [[String: Any]] = [
            ["DeviceIdentifier": "disk4", "Partitions": [["DeviceIdentifier": "disk4s2"]]],
            ["DeviceIdentifier": "disk5", "APFSPhysicalStores": [["DeviceIdentifier": "disk4s2"], ["DeviceIdentifier": "disk9s2"]]]]
        let plainList: [[String: Any]] = [
            ["DeviceIdentifier": "disk4", "Partitions": [["DeviceIdentifier": "disk4s2"]]],
            ["DeviceIdentifier": "disk5", "APFSPhysicalStores": [["DeviceIdentifier": "disk4s2"]]],
            ["DeviceIdentifier": "disk6", "APFSPhysicalStores": [["DeviceIdentifier": "disk9s2"], ["DeviceIdentifier": "disk10s2"]]]]
        expect(apfsSpansDisks(fusionList, id: "disk4", partIDs: ["disk4s2"]), "Fusion: fyzická časť kontajnera aj na inom disku")
        expect(!apfsSpansDisks(plainList, id: "disk4", partIDs: ["disk4s2"]), "APFS kontajner len na tomto disku sa neodmieta; cudzí kontajner nezáleží")
        // Čakanie na zariadenie: ochrana pred spustením vymazania/premenovania, kým na zariadení beží iná práca.
        expect(DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: ["/Volumes/USB/foto/a.jpg"]), "busy: zdroj pod prípojným bodom")
        expect(DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: ["/Volumes/USB"]), "busy: samotný prípojný bod")
        expect(DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: ["/Volumes/USB/../USB/x"]), "busy: cesta s „..“ sa najprv upraví")
        expect(DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: ["/volumes/usb/x"]), "busy: veľkosť písmen sa nerozlišuje (/volumes/usb/x ≡ /Volumes/USB)")
        expect(DeviceBusy.conflict(mountPoints: ["/volumes/usb"], activePaths: ["/Volumes/USB/Foto"]), "busy: veľkosť písmen aj opačne")
        expect(!DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: ["/volumes/usb2/x"]), "busy: iná zložka s inou veľkosťou písmen nie je konflikt")
        expect(!DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: ["/Volumes/USB2/x", "/Volumes/USBX", "/Users/me"]), "busy: predpona po znakoch nie je predpona po zložkách")
        expect(!DeviceBusy.conflict(mountPoints: [], activePaths: ["/Volumes/USB/x"]), "busy: odpojené zariadenie nemá cesty")
        expect(DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: [], unknown: true), "busy: nezistiteľná práca = konzervatívne zaneprázdnené")
        expect(!DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: ["user@host:/Volumes/USB/x", "rsync://h/Volumes/USB", "h::mod"]), "busy: vzdialená cesta sa počíta len svojou lokálnou stranou")
        expect(DeviceBusy.conflict(mountPoints: ["/Volumes/A B/"], activePaths: ["/Volumes/A B/x"]), "busy: koncové lomítko a medzery")
        expect(DeviceBusy.conflict(mountPoints: ["/"], activePaths: ["/Users/x"]), "busy: koreň zahŕňa všetko")
        expect(DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: ["/Volumes"]), "busy: práca nad /Volumes zahŕňa aj zariadenie")
        expect(DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: ["/Volumes/"]), "busy: /Volumes/ s lomítkom")
        // Panel či úloha dosiahnuté cez symbolický odkaz sa porovnávajú podľa skutočnej cesty (bez prístupu na sieťový disk)
        do {
            let fm = FileManager.default
            let tmpReal = realpath(NSTemporaryDirectory(), nil).map { p -> String in defer { free(p) }; return String(cString: p) } ?? NSTemporaryDirectory()
            let root = tmpReal + "/rsc-busy-" + UUID().uuidString.prefix(8)
            try? fm.createDirectory(atPath: root + "/vol/sub", withIntermediateDirectories: true)
            try? fm.createSymbolicLink(atPath: root + "/link", withDestinationPath: root + "/vol")
            try? fm.createSymbolicLink(atPath: root + "/rel", withDestinationPath: "vol/sub")
            expect(DeviceBusy.conflict(mountPoints: [root + "/vol"], activePaths: [root + "/link/sub/x"]), "busy: cesta cez odkaz na zariadenie je konflikt")
            expect(DeviceBusy.conflict(mountPoints: [root + "/vol"], activePaths: [root + "/rel/x"]), "busy: relatívny odkaz na zariadenie je konflikt")
            expect(!DeviceBusy.conflict(mountPoints: [root + "/vol"], activePaths: [root + "/inde"]), "busy: iná cesta nie je konflikt")
            expect(NetworkVolumes.isUsed(root + "/vol", by: [root + "/link/sub"], mounts: []), "disk: panel cez odkaz drží disk")
            expect(!NetworkVolumes.isUsed(root + "/vol", by: [root + "/inde"], mounts: []), "disk: iná cesta disk nedrží")
            // Úlohy mimo prenosov (MKV, rýchle akcie, prepisovanie) držia disk svojimi cestami, kým bežia
            let held = ShredTask(title: "x", total: 0)
            held.isMedia = true
            held.paths = [root + "/link/film.mkv"]
            ShredTasks.add(held)
            expect(NetworkVolumes.isUsed(root + "/vol", by: ShredTasks.activePaths, mounts: []), "disk: bežiaca úloha drží disk")
            held.state = .succeeded
            expect(!NetworkVolumes.isUsed(root + "/vol", by: ShredTasks.activePaths, mounts: []), "disk: skončená úloha ho uvoľní")
            ShredTasks.remove(held)
            try? fm.removeItem(atPath: root)
        }
        expect(DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: ["/"]), "busy: práca nad koreňom zahŕňa aj zariadenie")
        expect(!DeviceBusy.conflict(mountPoints: ["/Volumes/USB"], activePaths: ["/Volumes/USB2", "/Users"]), "busy: susedný zväzok ani iný strom nie je nadradený")
        DeviceBusy.disks = []
        expect(DeviceBusy.lock("disk4") && !DeviceBusy.lock("disk4") && DeviceBusy.lock("disk5"), "zámok disku: druhý pokus o ten istý disk sa odmietne")
        DeviceBusy.unlock("disk4")
        expect(DeviceBusy.lock("disk4"), "zámok disku: po uvoľnení sa dá znova")
        DeviceBusy.disks = []
        do {
            var answers = [true, false, false, true, false, false, false], asked = 0, t: TimeInterval = 0
            let ok = waitUntilQuiet("disk4", quiet: 3, limit: 100, writing: { _ in asked += 1; t += 6; return answers.isEmpty ? false : answers.removeFirst() }, now: { t })
            expect(ok && asked == 7, "zámok po „Prestať čakať“: ticho sa počíta až po odberoch bez zápisu idúcich po sebe (\(asked))")
            asked = 0; t = 0
            let never = waitUntilQuiet("disk4", quiet: 3, limit: 60, writing: { _ in asked += 1; t += 6; return true }, now: { t })
            expect(!never && asked == 10, "zámok po „Prestať čakať“: pri stálom zápise skončí až na limite (\(asked))")
        }
        expect(label("Fotky 2026", fs: .exfat) == "Fotky 2026" && label("fotky", fs: .fat32) == "FOTKY", "meno oddielu")
        expect(label("a'b", fs: .exfat) == nil && label("x;rm", fs: .exfat) == nil && label("-x", fs: .exfat) == nil
               && label("Príliš dlhé meno oddielu", fs: .exfat) == nil && label("TWELVECHARSX", fs: .fat32) == nil && label("Čaj", fs: .exfat) == nil,
               "nepovolené meno oddielu sa odmietne")
        let a = Device(id: "disk4", media: "SanDisk", bus: "USB", size: 32, partitions: [Partition(id: "disk4s1", name: "A", mountPoint: "", size: 30, uuid: "U1")])
        var b = a; b.partitions[0].uuid = "U2"
        expect(a.identity != b.identity, "vymenený kľúč s rovnakým modelom sa rozpozná")
        // Spôsoby: overwrite je bajt po bajte ako doteraz, format neobsahuje prepisovanie.
        let dev = Device(id: "disk4", media: "SanDisk Ultra", bus: "USB", size: 32_008_437_760, partitions: [])
        func oldAdminCommand(_ device: Device, fs: FileSystem, label: String) -> String {   // snímka pôvodného tvaru
            let mediaHash = SHA256.hash(data: Data((device.media + "\n").utf8)).map { String(format: "%02x", $0) }.joined()
            let info = "/usr/sbin/diskutil info -plist /dev/\(device.id)"
            let guardSize = "[ $(\(info) | /usr/bin/plutil -extract Size raw -o - -) = \(device.size) ]"
            let guardMedia = "[ $(\(info) | /usr/bin/plutil -extract MediaName raw -o - - | /usr/bin/sed 's/ *$//' | /usr/bin/shasum -a 256 | /usr/bin/cut -d' ' -f1) = \(mediaHash) ]"
            return "/usr/sbin/diskutil unmountDisk /dev/\(device.id) && \(guardSize) && \(guardMedia) && /usr/sbin/diskutil secureErase 0 /dev/\(device.id) && /usr/sbin/diskutil eraseDisk \(fs.diskutilName) '\(label)' MBR /dev/\(device.id)"
        }
        for fs in FileSystem.allCases {
            let over = adminCommand(dev, fs: fs, label: "FOTKY", method: .overwrite)
            let quick = adminCommand(dev, fs: fs, label: "FOTKY", method: .format)
            expect(over == oldAdminCommand(dev, fs: fs, label: "FOTKY"), "overwrite: príkaz správcu sa nezmenil (\(fs.rawValue))")
            expect(!quick.contains("secureErase") && quick.contains("eraseDisk \(fs.diskutilName) 'FOTKY' MBR /dev/disk4")
                   && quick.contains("unmountDisk") && quick.contains("plutil -extract Size") && quick.contains("plutil -extract MediaName"),
                   "format: príkaz správcu bez prepisovania, s kontrolami (\(fs.rawValue))")
            expect(quick == over.replacingOccurrences(of: " && /usr/sbin/diskutil secureErase 0 /dev/disk4", with: ""), "format = overwrite bez kroku prepisovania")
        }
        expect(overwriteArguments(dev) == ["secureErase", "0", "/dev/disk4"], "argumenty prepisovania")
        expect(formatArguments(dev, fs: .exfat, label: "X") == ["eraseDisk", "ExFAT", "X", "MBR", "/dev/disk4"], "argumenty formátovania")
        expect(Method(rawValue: "format") == .format && Method(rawValue: "overwrite") == .overwrite && Method.allCases.count == 2, "mená spôsobov")
        expect(needsAdminText("Error: -69877: ownership") && !needsAdminText("busy"), "rozpoznanie hesla správcu")
        // Zaneprázdnené zariadenie (démon macOS ešte dopisuje) nie je chyba oprávnení; skutočné oprávnenia áno.
        let busy = "Started erase on disk4\nUnmounting disk\nError: -69877: Couldn't open device"
        expect(isBusyText(busy) && !needsAdminText(busy) && isBusyText("couldn't open device") && !isBusyText("Error: -69825: bad"),
               "zaneprázdnené zariadenie sa nepovažuje za chýbajúce práva")
        expect(needsAdminText("Operation not permitted") && needsAdminText("requires authorization") && !needsAdminText("Error: -69877: Couldn't open device"),
               "skutočné chyby oprávnení")
        // Percentá: šum z pseudoterminálu (ESC, \r, spinner), rozdelené kúsky, viac čísel.
        let spin = "\u{1b}[K[  \\   \\   \\   \\ ] "
        expect(parsePercent("Started erase on disk4\r\n\r" + spin) == nil, "spinner bez percent nedá nič")
        expect(parsePercent("\r\u{1b}[K[ / 0%..10%..20%.. ] 23% 0:03:21") == 0.23, "posledné percento na riadku")
        expect(parsePercent("[ - 0%..10%..") == nil && parsePercent("100%") == 1 && parsePercent("\u{1b}[1m7%\u{1b}[0m") == 0.07, "percentá s ESC")
        expect(parsePercent("\r\u{1b}[K[ - 0%..10%.............................................. ] 10.9% ") == 0.109
               && parsePercent("[ / 0%..10%.......... ] 0.0% ") == 0 && parsePercent("[ \\ 0%..10%..20%.. ] 99.95% ") == 0.9995, "skutočný tvar s desatinami")
        expect(parsePercent("10.9.9%") == nil && parsePercent(".%") == nil && parsePercent("1.%") == nil && parsePercent("Error 12345%") == nil && parsePercent("150%") == nil && parsePercent("%") == nil, "neplatné percentá sa ignorujú")
        expect(stripTerminal("a\u{1b}[K\rb\u{1b}]0;title\u{07}c\u{08}d\n") == "a\rbcd\n", "odstránenie riadiacich sekvencií")
        // Politika čakania so zameniteľnými hodinami: 3 zaneprázdnené pokusy, potom voľné.
        do {
            var t: TimeInterval = 0, calls = 0, announced = 0
            let r = retryWhileBusy(limit: 900, interval: 5, attempt: { () -> Int in calls += 1; return calls <= 3 ? 1 : 0 }, isBusy: { $0 == 1 },
                                   sleep: { t += $0 }, now: { t }, onWait: { announced += 1 })
            expect(r.value == 0 && !r.timedOut && !r.stopped && calls == 4 && t == 15 && announced == 1, "čakanie skončí, keď sa zariadenie uvoľní (jedno oznámenie)")
            t = 0; calls = 0
            let never = retryWhileBusy(limit: 900, interval: 5, attempt: { () -> Int in calls += 1; return 1 }, isBusy: { $0 == 1 }, sleep: { t += $0 }, now: { t })
            expect(never.timedOut && !never.stopped && t == 900 && calls == 181, "čakanie sa po limite vzdá")
            t = 0
            let short = retryWhileBusy(limit: 30, interval: 5, attempt: { 1 }, isBusy: { $0 == 1 }, sleep: { t += $0 }, now: { t })
            expect(short.timedOut && t == 30, "krátke čakanie 30 s")
            t = 0; calls = 0
            let first = retryWhileBusy(limit: 30, interval: 5, attempt: { () -> Int in calls += 1; return 0 }, isBusy: { $0 == 1 }, sleep: { t += $0 }, now: { t })
            expect(calls == 1 && t == 0 && !first.timedOut, "voľné zariadenie sa nečaká")
            t = 0; calls = 0
            let stop = retryWhileBusy(limit: 900, interval: 5, attempt: { () -> Int in calls += 1; return 1 }, isBusy: { $0 == 1 }, stopped: { calls >= 2 }, sleep: { t += $0 }, now: { t })
            expect(stop.stopped && !stop.timedOut && calls == 2, "zrušenie preruší čakanie")
            // „Prestať čakať“ počas spánku: po prebudení sa už žiadny ďalší pokus nespustí a výsledok ostáva z posledného pokusu.
            t = 0; calls = 0
            var halt = false
            let midSleep = retryWhileBusy(limit: 900, interval: 5, attempt: { () -> Int in calls += 1; return 1 }, isBusy: { $0 == 1 }, stopped: { halt },
                                          sleep: { t += $0; halt = true }, now: { t })
            expect(midSleep.stopped && !midSleep.timedOut && calls == 1 && midSleep.value == 1, "zastavenie počas spánku: žiadny ďalší pokus")
        }
        expect(writtenFraction(baseline: 100, now: 100 + 500, size: 1000) == 0.5 && writtenFraction(baseline: 0, now: 5000, size: 1000) == 0.99
               && writtenFraction(baseline: nil, now: 5, size: 10) == nil && writtenFraction(baseline: 10, now: 5, size: 10) == nil, "priebeh zo zápisov ovládača")
        expect(bytesWritten("sda") == nil && bytesWritten("disk4;x") == nil, "názov zariadenia pre štatistiku sa overuje")
        // Pseudoterminál: výstup bez bufera (printf s \r) a koniec s kódom.
        do {
            var seen = ""
            let r = runStreaming("/usr/bin/printf", ["\\033[K 5%%\\r 6%%\\n"], line: { seen += $0 }, cancelled: { false })
            expect(r.status == 0 && parsePercent(seen) == 0.06 && r.out.contains("6%"), "pseudoterminál doručí výstup")
            let e = runStreaming("/bin/sh", ["-c", "echo chyba >&2; exit 3"], line: { _ in }, cancelled: { false })
            expect(e.status == 3 && e.err.contains("chyba"), "chyba a kód ostanú")
            var polled = 0
            let c = runStreaming("/bin/sleep", ["30"], line: { _ in }, cancelled: { polled += 1; return polled > 1 })
            expect(c.status != 0 && polled < 20, "zrušenie skončí nástroj")
        }
        // Priebeh po kúskoch: „10.9%“ rozdelené na kúsky, škála na konci kúska, desatinná čiarka, nikdy zo škály.
        do {
            let a = PercentParser()
            expect(a.feed("\r\u{1b}[K[ - 0%..10%.......... ] 10.") == nil && a.feed("9%") == 0.109, "percento rozdelené na kúsky sa prečíta celé")
            let b = PercentParser()
            expect(b.feed("[ / 0%..10%..20%.. ] ") == nil && b.feed("[ / 0%..10%..20%.. ") == nil, "škála na konci kúska nedá percento")
            expect(b.feed("] 12,5% ") == 0.125, "desatinná čiarka")
            let c = PercentParser()
            _ = c.feed("[ - 0%..10%.. ] 23% ")
            expect(c.feed("\r[ \\ 0%..10%..20%") == 0.23, "nová, nedokončená škála neprebije posledné percento")
            let tail = PercentParser()
            for _ in 0..<500 { _ = tail.feed("[ - 0%..10%..20%.. ] 7.5% \r") }
            expect(tail.feed("") == 0.075, "dlhý výstup sa orezáva, posledné percento ostáva")
        }
        do {
            var esc = CancelEscalation()
            let t0 = Date(timeIntervalSinceReferenceDate: 1000)
            esc.request(at: t0)
            expect(!esc.stopWaiting, "prvé zrušenie nie je „prestať čakať“")
            esc.request(at: t0.addingTimeInterval(0.8))
            expect(!esc.stopWaiting, "dvojklik do 2 s sa nepočíta ako druhá žiadosť")
            esc.request(at: t0.addingTimeInterval(2.5))
            expect(!esc.stopWaiting, "druhá žiadosť PRED oznámením čakania sa ignoruje (zariadenie by ostalo nenaformátované)")
            esc.arm()
            esc.request(at: t0.addingTimeInterval(3))
            expect(esc.stopWaiting, "druhá žiadosť po 2 s a po oznámení čakania ukončí čakanie")
            var quit = CancelEscalation()
            quit.arm()
            quit.request(at: t0)
            quit.request(at: t0.addingTimeInterval(5), escalating: false)
            expect(!quit.stopWaiting, "zrušenie z dialógu o ukončení nie je druhá žiadosť")
            // Po zrušenom prepisovaní: riadok hovorí, že zariadenie je zamknuté, potom že je voľné; „Vymazať dokončené“ ho dovtedy nechá.
            let settle = ShredTask(title: "s", total: 0)
            settle.resultText = "zrušené"
            settle.state = .cancelled
            expect(settle.statusText == "zrušené" && !ShredTasks.hasSettling, "bez čakania na macOS ostáva text výsledku")
            ShredTasks.add(settle)
            settle.settling = .writing
            expect(settle.statusText == ShredTask.settlingText && ShredTasks.hasSettling, "kým macOS dopisuje, riadok hovorí, že zariadenie je zamknuté")
            ShredTasks.removeFinished()
            expect(ShredTasks.all.contains { $0 === settle }, "riadok zamknutého zariadenia sa nedá odstrániť medzi dokončenými")
            settle.settling = .released
            expect(settle.statusText == ShredTask.releasedText && !ShredTasks.hasSettling, "po dopísaní riadok hovorí, že zariadenie je voľné")
            ShredTasks.removeFinished()
            expect(!ShredTasks.all.contains { $0 === settle }, "po uvoľnení sa riadok dá odstrániť")
            let task = ShredTask(title: "x", total: 0)
            task.note = "Poznámka / s lomkou"
            expect(task.statusText == "Poznámka / s lomkou", "poznámka sa ukáže namiesto veľkostí (aj s lomkou)")
            task.total = 100
            expect(task.statusText.contains("/") && !task.statusText.contains("Poznámka"), "po zistení veľkosti sa ukážu veľkosti")
            expect(!task.isStopWaitRequested, "nové zrušenie bez druhej žiadosti")
            task.cancel(); task.cancel()
            expect(task.isCancelled && !task.isStopWaitRequested, "dvojité zrušenie hneď po sebe nie je druhá žiadosť")
            task.armStopWait()
            expect(!task.isStopWaitRequested, "oznámenie čakania samo nie je žiadosť")
        }
        // Úniky popisovačov: každý pomocník 300× (aj s neexistujúcim nástrojom) – počet otvorených popisovačov nesmie rásť.
        do {
            let before = openDescriptorCount()
            for _ in 0..<300 {
                _ = run("/bin/sh", ["-c", "echo out; echo err >&2"])
                _ = run("/nonexistent/tool", [])
                _ = runStreaming("/bin/sh", ["-c", "echo out; echo err >&2"], line: { _ in }, cancelled: { false })
                _ = runStreaming("/nonexistent/tool", [], line: { _ in }, cancelled: { false })
            }
            let after = openDescriptorCount()
            expect(before > 0 && after <= before + 2, "popisovače sa neunikajú (pred \(before), po \(after))")
            let r = run("/bin/sh", ["-c", "printf data; echo chyba -69877 >&2; exit 4"])
            expect(r?.status == 4 && r?.out == "data" && r?.err.contains("-69877") == true, "run: výstup aj chyba sa načítajú celé")
            let s = runStreaming("/bin/sh", ["-c", "echo chyba -69877 >&2; exit 5"], line: { _ in }, cancelled: { false })
            expect(s.status == 5 && s.err.contains("-69877"), "runStreaming: chyba na stderr sa po skončení nestratí")
        }
        failures += wipeFlowTests()
        return failures
    }

    /// Priebeh vymazania s predstieranými závislosťami (bez zariadenia, bez skutočného čakania).
    static func wipeFlowTests() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }
        let dev = Device(id: "disk4", media: "SanDisk", bus: "USB", size: 1000,
                         partitions: [Partition(id: "disk4s1", name: "A", mountPoint: "/Volumes/A", size: 900, uuid: "U1")], serial: "S1")
        var unmounted = dev; unmounted.partitions[0].mountPoint = ""; unmounted.partitions[0].uuid = "DU1"
        var swapped = unmounted; swapped.partitions[0].uuid = "OTHER"
        let ok = Output(status: 0, out: "", err: "")
        let busy = Output(status: 1, out: "", err: "Error: -69877: Couldn't open device")
        final class Fake {
            var t: TimeInterval = 0
            var eraseCalls = 0, formatCalls = 0, listCalls = 0
            var cancelFlag = false, written = false
            var list: (Fake) -> Device?
            var erase: (Fake, @escaping (String) -> Void, () -> Bool) -> Output
            var format: (Fake) -> Output
            var waits: [String] = [], reported: [Double] = []
            init(list: @escaping (Fake) -> Device?, erase: @escaping (Fake, @escaping (String) -> Void, () -> Bool) -> Output, format: @escaping (Fake) -> Output) {
                self.list = list; self.erase = erase; self.format = format
            }
        }
        func hooks(_ f: Fake, base: String) -> Hooks {
            var h = Hooks()
            h.sleep = { f.t += $0 }
            h.now = { f.t }
            h.run = { _, args, _ in
                if args.first == "eraseDisk" { f.formatCalls += 1; return f.format(f) }
                return Output(status: 0, out: "", err: "")
            }
            h.runStreaming = { _, _, line, cancelled in f.eraseCalls += 1; return f.erase(f, line, cancelled) }
            h.listDevice = { _ in f.listCalls += 1; return f.list(f) }
            h.baseIdentity = { _ in base }
            h.beingWritten = { _, _ in f.written }
            h.bytesWritten = { _ in nil }
            return h
        }
        let normalList: (Fake) -> Device? = { f in f.listCalls == 1 ? dev : unmounted }
        func run(_ f: Fake, method: Method = .overwrite, base: String? = nil, cancelled: @escaping () -> Bool = { false },
                 stop: @escaping () -> Bool = { false }) -> Result {
            wipe(dev, fs: .exfat, label: "Foto", method: method, progress: { f.reported.append($0) }, cancelled: cancelled,
                 waiting: { f.waits.append($0) }, stopWaiting: stop, hooks: hooks(f, base: base ?? dev.baseIdentity))
        }
        let busyText = L("Zariadenie je zaneprázdnené – skúšam znova…")
        let longWait = L("Čakám, kým macOS zastaví prepisovanie – môže to trvať niekoľko minút. Zariadenie nevyťahujte.")
        // Bežný priebeh.
        do {
            let f = Fake(list: normalList, erase: { _, _, _ in ok }, format: { _ in ok })
            let r = run(f)
            expect(r.ok && r.overwritten && f.eraseCalls == 1 && f.formatCalls == 1 && f.reported.last == 1 && f.waits.isEmpty, "wipe: bežný priebeh")
        }
        // Zaneprázdnené dvakrát, potom voľné: jedno oznámenie čakania a jeho koniec.
        do {
            let f = Fake(list: normalList, erase: { f, _, _ in f.eraseCalls <= 2 ? busy : ok }, format: { _ in ok })
            let r = run(f)
            expect(r.ok && f.eraseCalls == 3 && f.waits == [busyText, ""], "wipe: čakanie sa oznámi a výslovne skončí (\(f.waits))")
        }
        // Zmena zariadenia medzi 1. a 2. pokusom: druhé prepisovanie sa nespustí.
        do {
            let f = Fake(list: { f in f.listCalls == 1 ? dev : (f.eraseCalls >= 1 ? swapped : unmounted) },
                         erase: { _, _, _ in busy }, format: { _ in ok })
            let r = run(f)
            expect(!r.ok && f.eraseCalls == 1 && f.formatCalls == 0 && r.message.contains(L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nevymazalo. Vyberte ho znova.")) && !r.overwritten,
                   "wipe: zmena zariadenia medzi pokusmi zastaví ďalšie prepisovanie")
            var otherSerial = unmounted; otherSerial.serial = "S2"
            let g = Fake(list: { f in f.listCalls == 1 ? dev : (f.listCalls == 2 ? unmounted : otherSerial) }, erase: { _, _, _ in busy }, format: { _ in ok })
            _ = run(g)
            expect(g.eraseCalls == 0, "wipe: zmena sériového čísla pred prvým pokusom")
        }
        // Zaneprázdnené, na zariadenie sa zapisuje: čaká sa a výsledok nie je „treba heslo“.
        do {
            let f = Fake(list: normalList, erase: { _, _, _ in busy }, format: { _ in ok })
            f.written = true
            let r = run(f)
            expect(!r.ok && !r.needsAdmin && !r.cancelled && r.message.hasPrefix(L("macOS ešte zapisuje na zariadenie (asi dopisuje skoršie prepisovanie), preto sa nenaformátovalo. Počkajte, kým jeho činnosť ustane, a skúste to znova."))
                   && f.t >= 900 && f.formatCalls == 0, "wipe: busy so zápismi = dopisovanie, nie heslo správcu (\(r.message))")
            expect(f.waits == [busyText, "", longWait, ""], "wipe: oznámenia čakania (\(f.waits))")
            let g = Fake(list: normalList, erase: { _, _, _ in busy }, format: { _ in ok })
            let q = run(g)
            expect(q.needsAdmin && !q.ok && g.eraseCalls == 7 && g.t == 30, "wipe: busy bez zápisov = heslo správcu po 30 s (\(g.eraseCalls), \(g.t))")
        }
        // Prepisovanie dobehlo, zrušenie počas krátkeho čakania pred formátom: pravdivý výsledok.
        do {
            let f = Fake(list: normalList, erase: { _, _, _ in ok }, format: { _ in busy })
            let r = run(f, cancelled: { f.formatCalls >= 1 })
            expect(!r.ok && r.cancelled && r.overwritten && f.formatCalls == 1 && r.message.contains(L("Prepisovanie dobehlo, ale po zrušení sa zariadenie nenaformátovalo. Je prepísané nulami a bez oddielov.")),
                   "wipe: prepisovanie dobehlo + zrušenie pred formátom = prepísané, nenaformátované (\(r.message))")
        }
        // Zrušené počas prepisovania; druhá žiadosť ukončí čakanie a ďalší pokus o formát sa už nespustí.
        do {
            let f = Fake(list: normalList, erase: { f, _, cancelled in f.cancelFlag = true; _ = cancelled(); return Output(status: 15, out: "", err: "") },
                         format: { _ in busy })
            let r = run(f, cancelled: { f.cancelFlag }, stop: { f.formatCalls >= 3 })
            expect(!r.ok && r.cancelled && !r.needsAdmin && f.formatCalls == 3 && f.t < 100
                   && r.message == L("Prepisovanie zrušené, ale macOS ešte dopisuje na zariadenie, preto sa nenaformátovalo. Počkajte, kým jeho činnosť ustane.") + " " + howToFormatAgain
                   && howToFormatAgain.contains(L("Len naformátovať (rýchle)")) && howToFormatAgain.contains(L("Vymazať USB kľúč, kartu alebo externý disk…")),
                   "wipe: druhá žiadosť ukončí čakanie po zrušení (\(f.formatCalls), \(f.t))")
            expect(f.waits == [longWait, ""], "wipe: čakanie po zrušení sa oznámi a skončí (\(f.waits))")
        }
        // Formát: zmena zariadenia medzi pokusmi o eraseDisk.
        do {
            let f = Fake(list: { f in f.listCalls <= 2 ? (f.listCalls == 1 ? dev : unmounted) : swapped },
                         erase: { _, _, _ in ok }, format: { _ in busy })
            let r = run(f, method: .format)
            expect(!r.ok && f.formatCalls == 0 && r.message.contains(L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nevymazalo. Vyberte ho znova.")), "wipe format: zmena pred prvým eraseDisk")
        }
        // Priebeh: neklesá, škála sa neberie, najviac 0,99 do dokončenia formátu.
        do {
            let f = Fake(list: normalList, erase: { _, line, _ in
                line("[ - 0%..10%.. ] 10."); line("9%"); line("\r[ \\ 0%..20%.. ] "); line("5.0% "); line("100%")
                return ok
            }, format: { _ in ok })
            let r = run(f)
            expect(r.ok && f.reported == [0.109, 0.99, 1.0], "wipe: priebeh neklesá a pred formátom nepresiahne 0,99 (\(f.reported))")
        }
        // Zrušenie, ktoré príde medzi kontrolou odtlačku a spustením: `secureErase` sa vôbec nespustí.
        do {
            let f = Fake(list: { f in f.listCalls >= 3 ? { f.cancelFlag = true; return unmounted }() : (f.listCalls == 1 ? dev : unmounted) },
                         erase: { _, _, _ in ok }, format: { _ in ok })
            let r = run(f, cancelled: { f.cancelFlag })
            expect(!r.ok && r.cancelled && f.eraseCalls == 0 && f.formatCalls == 0 && r.message == L("Zrušené – nič sa nevymazalo."),
                   "wipe: zrušenie po kontrole odtlačku, pred spustením, nespustí secureErase (\(f.eraseCalls), \(r.message))")
        }
        // retryWhileBusy: zastavené ešte pred prvým pokusom = pokus sa nespustí.
        do {
            var calls = 0
            let r = retryWhileBusy(limit: 30, interval: 5, attempt: { () -> Int in calls += 1; return 0 }, isBusy: { $0 == 1 }, stopped: { true })
            expect(calls == 0 && r.stopped && r.value == nil, "retryWhileBusy: zastavenie pred prvým pokusom")
        }
        // Jedno zlyhané `diskutil info` počas čakania po zrušení nesmie ukončiť čakanie; odlišný odtlačok áno.
        do {
            var infoCalls = 0
            let f = Fake(list: normalList, erase: { f, _, c in f.cancelFlag = true; _ = c(); return Output(status: 15, out: "", err: "") },
                         format: { f in f.formatCalls <= 2 ? busy : ok })
            var h = hooks(f, base: dev.baseIdentity)
            h.baseIdentity = { _ in infoCalls += 1; return infoCalls == 1 || infoCalls == 3 ? nil : dev.baseIdentity }
            let r = wipe(dev, fs: .exfat, label: "Foto", method: .overwrite, progress: { _ in }, cancelled: { f.cancelFlag },
                         waiting: { _ in }, stopWaiting: { false }, hooks: h)
            expect(r.cancelled && f.formatCalls == 3 && r.message.contains(L("Prepisovanie zrušené – zariadenie je prepísané len čiastočne, ale naformátované ako \(FileSystem.exfat.title) „\("Foto")“.")), "wipe: ojedinelé zlyhanie info nekončí čakanie (\(f.formatCalls), \(r.message))")
            let g = Fake(list: normalList, erase: { f, _, c in f.cancelFlag = true; _ = c(); return Output(status: 15, out: "", err: "") }, format: { _ in busy })
            var h2 = hooks(g, base: dev.baseIdentity)
            h2.baseIdentity = { _ in nil }
            let q = wipe(dev, fs: .exfat, label: "Foto", method: .overwrite, progress: { _ in }, cancelled: { g.cancelFlag },
                         waiting: { _ in }, stopWaiting: { false }, hooks: h2)
            expect(!q.ok && g.formatCalls == 0, "wipe: trvalo nečitateľné zariadenie po zrušení nič nespustí")
        }
        // Formát: náš eraseDisk už začal (oddiely zmizli), potom busy: nie „nič sa nevymazalo“.
        do {
            let f = Fake(list: { f in f.listCalls == 1 ? dev : (f.formatCalls >= 1 ? nil : unmounted) },
                         erase: { _, _, _ in ok }, format: { f in f.formatCalls == 1 ? busy : ok })
            let r = run(f, method: .format)
            expect(r.ok && f.formatCalls == 2, "wipe format: po spustenom eraseDisk sa ďalší pokus porovná len podľa základu (\(f.formatCalls), \(r.message))")
            let g = Fake(list: { f in f.listCalls == 1 ? dev : (f.listCalls == 2 ? unmounted : swapped) }, erase: { _, _, _ in ok }, format: { _ in busy })
            let lost = run(g, method: .format)
            expect(!lost.ok && g.formatCalls == 0 && lost.message.contains(L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nevymazalo. Vyberte ho znova.")), "wipe format: zmena pred eraseDisk = nič sa nevymazalo")
            let h = Fake(list: normalList, erase: { _, _, _ in ok }, format: { f in f.formatCalls >= 1 ? ok : ok })
            var hh = hooks(h, base: dev.baseIdentity)
            var baseCalls = 0
            hh.baseIdentity = { _ in baseCalls += 1; return "iný odtlačok" }
            hh.run = { _, args, _ in if args.first == "eraseDisk" { h.formatCalls += 1; return busy }; return ok }
            let m = wipe(dev, fs: .exfat, label: "Foto", method: .format, progress: { _ in }, cancelled: { false }, hooks: hh)
            expect(!m.ok && h.formatCalls == 1 && !m.message.contains(L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nevymazalo. Vyberte ho znova.")) && m.message.contains(L("Zariadenie sa počas vymazávania odpojilo alebo zmenilo – nový oddiel sa nevytvoril.")),
                   "wipe format: zmena po spustenom eraseDisk nehlási „nič sa nevymazalo“ (\(m.message))")
        }
        // Prepisovanie dobehlo celé, formát je potom dlho zaneprázdnený: výsledok drží `overwritten` a pravdivý text.
        do {
            let f = Fake(list: normalList, erase: { _, _, _ in ok }, format: { _ in busy })
            f.written = true
            let r = run(f)
            expect(!r.ok && r.overwritten && r.message == L("Prepisovanie dobehlo, ale zariadenie sa nenaformátovalo. Je prepísané nulami a bez oddielov.") + " " + howToFormatAgain,
                   "wipe: dokončené prepisovanie + busy formát = overwritten, pravdivý text (\(r.message))")
        }
        // Zrušenie počas odpájania: nič sa nezačalo.
        do {
            let f = Fake(list: normalList, erase: { _, _, _ in ok }, format: { _ in ok })
            var h = hooks(f, base: dev.baseIdentity)
            h.run = { _, args, cancel in if args.first == "unmountDisk" { f.cancelFlag = true }; return nil }
            let r = wipe(dev, fs: .exfat, label: "Foto", progress: { _ in }, cancelled: { f.cancelFlag }, hooks: h)
            expect(r.cancelled && f.eraseCalls == 0 && r.message == L("Zrušené – nič sa nevymazalo."), "wipe: zrušenie pri odpájaní")
        }
        // Vymazanie s heslom: po odpojení sa odtlačok hlási inak (UUID zväzku) – kontrola cez `reference` prejde,
        // vymenený kľúč sa odmietne; príkaz sa spustí len po úspešnej kontrole.
        do {
            let f = Fake(list: normalList, erase: { _, _, _ in Output(status: 1, out: "", err: "Error: ownership") }, format: { _ in ok })
            let first = run(f)
            expect(first.needsAdmin && first.reference == unmounted && dev.identity != unmounted.identity, "wipe: needsAdmin nesie odpojený odtlačok")
            var ran: [String] = []
            func adminHooks(_ listed: Device?, fail: AdminFailure? = nil) -> Hooks {
                var h = Hooks()
                h.listDevice = { _ in listed }
                h.admin = { command in ran.append(command); return fail }
                return h
            }
            let good = wipeAsAdmin(dev, fs: .exfat, label: "Foto", method: .overwrite, reference: first.reference, hooks: adminHooks(unmounted))
            expect(good.ok && good.overwritten && ran.count == 2 && ran[0] == "/usr/bin/true" && ran[1] == adminCommand(dev, fs: .exfat, label: "Foto", method: .overwrite),
                   "admin: bežný pokus po odpojení prejde kontrolou (\(good.message))")
            ran = []
            let again = wipeAsAdmin(dev, fs: .exfat, label: "Foto", method: .format, reference: nil, hooks: adminHooks(dev))
            expect(again.ok && !again.overwritten && ran.count == 2, "admin: zariadenie ešte pripojené (rovnaký odtlačok) prejde")
            ran = []
            let swap = wipeAsAdmin(dev, fs: .exfat, label: "Foto", method: .overwrite, reference: first.reference, hooks: adminHooks(swapped))
            expect(!swap.ok && ran == ["/usr/bin/true"] && swap.message.contains(L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nevymazalo. Vyberte ho znova.")), "admin: vymenený kľúč sa odmietne a príkaz sa nespustí")
            ran = []
            var otherSerial = unmounted; otherSerial.serial = "S2"
            let serial = wipeAsAdmin(dev, fs: .exfat, label: "Foto", method: .overwrite, reference: first.reference, hooks: adminHooks(otherSerial))
            var otherLayout = unmounted; otherLayout.partitions[0].size = 1
            let layout = wipeAsAdmin(dev, fs: .exfat, label: "Foto", method: .overwrite, reference: first.reference, hooks: adminHooks(otherLayout))
            expect(!serial.ok && !layout.ok && ran == ["/usr/bin/true", "/usr/bin/true"], "admin: iné sériové číslo alebo rozloženie sa odmietne")
            ran = []
            let gone = wipeAsAdmin(dev, fs: .exfat, label: "Foto", reference: first.reference, hooks: adminHooks(nil))
            expect(!gone.ok && ran == ["/usr/bin/true"], "admin: zmiznuté zariadenie sa odmietne")
            ran = []
            let denied = wipeAsAdmin(dev, fs: .exfat, label: "Foto", reference: first.reference,
                                     hooks: adminHooks(unmounted, fail: AdminFailure(cancelled: true, message: "")))
            expect(denied.cancelled && !denied.ok && ran == ["/usr/bin/true"] && denied.message == L("Zrušené – nič sa nevymazalo."), "admin: zrušené okno s heslom")
            ran = []
            let failed = wipeAsAdmin(dev, fs: .exfat, label: "Foto", hooks: adminHooks(dev, fail: AdminFailure(cancelled: false, message: "chyba")))
            expect(!failed.ok && !failed.cancelled && failed.message.contains("chyba"), "admin: zlyhanie sa ohlási")
            let bad = wipeAsAdmin(dev, fs: .exfat, label: "a'b", hooks: adminHooks(dev))
            expect(!bad.ok && ran.count == 1, "admin: neplatné meno sa odmietne pred príkazom")
        }
        // Časový limit a zrušenie pomocníkov: zaseknutý nástroj sa ukončí, výsledok je nil.
        do {
            let t0 = monotonic()
            let r = DeviceWipe.run("/bin/sleep", ["30"], timeout: 1)
            expect(r == nil && monotonic() - t0 < 6, "run: časový limit ukončí zaseknutý nástroj")
            let t1 = monotonic()
            let c = DeviceWipe.run("/bin/sleep", ["30"], cancelled: { monotonic() - t1 > 0.5 })
            expect(c == nil && monotonic() - t1 < 6, "run: zrušenie ukončí nástroj")
            let fast = DeviceWipe.run("/bin/sh", ["-c", "echo ok"], timeout: 5)
            expect(fast?.status == 0 && fast?.out == "ok\n", "run: rýchly nástroj s limitom prejde")
            expect(!deviceIsBeingWritten("disk999", gap: 6, stop: { true }), "deviceIsBeingWritten: neexistujúce zariadenie")
        }
        return failures
    }
}
/// Je na zariadení rozbehnutá iná práca (prenos, mazanie, porovnanie…)? Čistá logika; zbiera ju okno velenia.
/// Zároveň zámok celých diskov pre bežiace vymazania a premenovania (len z hlavného vlákna).
enum DeviceBusy {
    /// Celé disky (disk4), na ktorých práve beží vymazanie alebo premenovanie.
    static var disks = Set<String>()

    static func lock(_ disk: String) -> Bool {
        guard !disk.isEmpty, !disks.contains(disk) else { return false }
        disks.insert(disk)
        return true
    }

    static func unlock(_ disk: String) { disks.remove(disk) }

    /// Celý disk (disk4) z identifikátora disku alebo oddielu (disk4s1).
    static func wholeDisk(_ id: String) -> String {
        id.range(of: "^disk[0-9]+", options: .regularExpression).map { String(id[$0]) } ?? id
    }

    /// Zložky cesty malými písmenami (disky macOS veľkosť nerozlišujú: `/volumes/usb/x` je ten istý strom ako `/Volumes/USB`;
    /// zhoda navyše je len konzervatívna – viac konfliktov, nikdy menej).
    private static func components(_ path: String) -> [String] {
        // Ručne (nie `standardizingPath`): ten ráta „/private/var“ → „/var“ len keď cesta existuje, takže tá istá cesta cez odkaz
        // a bez neho by sa porovnávala inak.
        var result: [String] = []
        for part in (path as NSString).expandingTildeInPath.split(separator: "/", omittingEmptySubsequences: true).map(String.init) {
            if part == "." { continue }
            if part == ".." { _ = result.popLast(); continue }
            result.append(part.lowercased())
        }
        if result.count > 1, result[0] == "private", ["var", "tmp", "etc"].contains(result[1]) { result.removeFirst() }
        return result
    }

    /// Lokálna strana cesty: vzdialené cesty (user@host:/…, rsync://, host::modul) sa nepočítajú.
    static func isLocal(_ path: String) -> Bool { !path.isEmpty && !RsyncCommand.isRemote(path) }

    /// `unknown` = beží práca, ktorej cesty sa nedajú zistiť: radšej sa odmietne.
    static func conflict(mountPoints: [String], activePaths: [String], unknown: Bool = false) -> Bool {
        if unknown { return true }
        let roots = mountPoints.filter { !$0.isEmpty }.map(components)
        guard !roots.isEmpty else { return false }
        let mounts = NetworkVolumes.mounts()
        for path in activePaths where isLocal(path) {
            let parts = components(path)
            // Odkazy sa čítajú bez prístupu na cieľ a na sieťovom disku sa končí (visiaci SMB/NFS by zablokoval okno, toto beží
            // v hlavnom vlákne); cesta na sieťovom disku sa porovnáva len textom.
            let resolved = components(PaneHome.resolveWithoutTouchingNetwork(
                (path as NSString).expandingTildeInPath, hops: 8,
                networkRoot: { NetworkVolumes.networkRoot(of: $0, mounts: mounts, followLinks: false) },
                readLink: { try? FileManager.default.destinationOfSymbolicLink(atPath: $0) }))
            // Oba smery: cesta práce pod prípojným bodom, aj prípojný bod pod cestou práce (záloha celého „/“ či „/Volumes“
            // číta aj toto zariadenie).
            for root in roots where parts.starts(with: root) || resolved.starts(with: root)
                || root.starts(with: parts) || root.starts(with: resolved) { return true }
        }
        return false
    }
}
#endif
