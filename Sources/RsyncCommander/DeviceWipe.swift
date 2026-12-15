// „Vymazať celý USB kľúč alebo kartu“ na macOS: výber zariadení (diskutil), overenie, že je to stále to isté
// zariadenie, prepísanie nulami (diskutil secureErase 0) a nový oddiel (diskutil eraseDisk). Okno je v DeviceWipeUI.swift.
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
        /// Zariadenie je veľké – skôr disk než kľúč (upozornenie, nie odmietnutie).
        var large: Bool { size > 128 * 1_000_000_000 }

        var title: String {
            let size = ByteCountFormatter.string(fromByteCount: self.size, countStyle: .file)
            let names = partitions.map { $0.name }.filter { !$0.isEmpty }
            return "\(media.isEmpty ? id : media) · \(size) · \(bus) · \(id)" + (names.isEmpty ? "" : " — " + names.joined(separator: ", "))
        }

        /// Odtlačok bez oddielov – po prepísaní nulami oddiely zmiznú, zariadenie je to isté.
        var baseIdentity: String { [id, media, bus, String(size), serial].joined(separator: "\n") }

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

    // MARK: - Výber zariadení

    /// Dôvod, prečo zariadenie nemožno vymazať, alebo nil. `info` = `diskutil info -plist` celého disku.
    /// `systemDisks` = disky, na ktorých je systém, domovský priečinok alebo appka.
    static func refusal(_ info: [String: Any], systemDisks: Set<String>, allowImages: Bool = false) -> String? {
        let id = info["DeviceIdentifier"] as? String ?? ""
        guard info["WholeDisk"] as? Bool == true, !id.isEmpty else { return L("Nie je to celé zariadenie, len oddiel.") }
        // Syntetický disk (APFS kontajner) nie je zariadenie – vymazať sa dá len fyzický disk pod ním.
        if info["APFSPhysicalStores"] != nil {
            return L("Je to APFS kontajner, nie fyzické zariadenie.")
        }
        let bus = info["BusProtocol"] as? String ?? ""
        let virtual = (info["VirtualOrPhysical"] as? String ?? "") == "Virtual" || bus == "Disk Image"
        if virtual && !allowImages { return L("Je to obraz disku alebo virtuálny disk.") }
        if !virtual {
            guard ["USB", "Secure Digital"].contains(bus) else { return L("Nie je pripojené cez USB ani čítačku kariet (\(bus)).") }
            // Vstavaná čítačka kariet sa hlási ako interná; inak musí byť zariadenie externé.
            if info["Internal"] as? Bool == true && bus != "Secure Digital" { return L("Je to interný disk.") }
            let removable = info["Removable"] as? Bool == true || info["RemovableMedia"] as? Bool == true || info["Ejectable"] as? Bool == true
            if !removable { return L("Zariadenie sa nedá vysunúť – nevyzerá ako kľúč ani karta.") }
        }
        // Točiaci sa disk cez USB je takmer vždy externý disk so zálohami, nie kľúč ani karta.
        if info["SolidState"] as? Bool == false && !virtual { return L("Je to pevný disk (točiaci sa) – to nie je kľúč ani karta.") }
        if systemDisks.contains(id) { return L("Je na ňom systém, domovský priečinok alebo táto appka.") }
        if info["OSInternalMedia"] as? Bool == true { return L("Je to disk so systémom.") }
        let size = (info["Size"] as? NSNumber)?.int64Value ?? 0
        if size <= 0 { return L("Veľkosť zariadenia sa nedá zistiť.") }
        if size > 2_000_000_000_000 { return L("Zariadenie je väčšie ako 2 TB – to nie je kľúč ani karta.") }
        if info["Writable"] as? Bool == false || info["WritableMedia"] as? Bool == false { return L("Zariadenie je len na čítanie (prepínač zámku na karte?).") }
        return nil
    }

    static func plist(_ arguments: [String]) -> [String: Any]? {
        guard let output = run("/usr/sbin/diskutil", arguments), output.status == 0,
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

    /// Ciele Time Machine: mená a prípojné body (`tmutil destinationinfo -X`).
    static func timeMachine() -> (names: Set<String>, mounts: Set<String>) {
        guard let output = run("/usr/bin/tmutil", ["destinationinfo", "-X"]), output.status == 0,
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
            if let reason = refusal(info, systemDisks: system, allowImages: allowImages) {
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
    }

    /// Prepíše celé zariadenie nulami a vytvorí jeden oddiel. `progress` dostáva 0…1 (z ľubovoľného vlákna).
    static func wipe(_ device: Device, fs: FileSystem, label: String, progress: @escaping (Double) -> Void,
                     cancelled: @escaping () -> Bool) -> Result {
        guard let label = self.label(label, fs: fs) else {
            return Result(ok: false, cancelled: false, overwritten: false, message: L("Neplatné meno oddielu."), needsAdmin: false)
        }
        if fs == .fat32 && device.size < 64_000_000 {
            return Result(ok: false, cancelled: false, overwritten: false,
                          message: L("FAT32 potrebuje zariadenie aspoň 64 MB – zvoľte exFAT."), needsAdmin: false)
        }
        // Tesne pred zápisom: je to stále to isté zariadenie a stále spĺňa pravidlá?
        let now = devices().ok.first { $0.id == device.id }
        guard let now, now.identity == device.identity else {
            return Result(ok: false, cancelled: false, overwritten: false,
                          message: L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nevymazalo. Vyberte ho znova."), needsAdmin: false)
        }
        let unmount = run("/usr/sbin/diskutil", ["unmountDisk", "/dev/" + device.id])
        if unmount?.status != 0 {
            return Result(ok: false, cancelled: false, overwritten: false,
                          message: L("Zariadenie sa nedá odpojiť – zatvorte súbory a programy, ktoré ho používajú.") + " " + firstLine((unmount?.err ?? "") + (unmount?.out ?? "")),
                          needsAdmin: false)
        }
        // Po odpojení, tesne pred zápisom: na tom mieste musí byť stále to isté zariadenie (kľúč mohol byť vymenený).
        guard currentBaseIdentity(device.id) == device.baseIdentity else {
            return Result(ok: false, cancelled: false, overwritten: false,
                          message: L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nevymazalo. Vyberte ho znova."), needsAdmin: false)
        }
        var wasCancelled = false
        let erase = runStreaming("/usr/sbin/diskutil", ["secureErase", "0", "/dev/" + device.id], line: { text in
            // „[ / 0%..10%..20%.. ] 23% 0:03:21“ – posledné percento na riadku.
            let numbers = text.split(whereSeparator: { !$0.isNumber && $0 != "%" }).filter { $0.hasSuffix("%") }
            if let last = numbers.last, let value = Double(last.dropLast()) { progress(min(1, value / 100)) }
        }, cancelled: {
            if cancelled() { wasCancelled = true; return true }
            return false
        })
        let overwritten = erase.status == 0 && !wasCancelled
        if erase.status != 0 && !wasCancelled {
            let text = erase.err + erase.out
            let lower = text.lowercased()
            let admin = lower.contains("ownership") || lower.contains("permission") || lower.contains("not permitted") || lower.contains("-69877")
            return Result(ok: false, cancelled: false, overwritten: false,
                          message: admin ? L("macOS na vymazanie tohto zariadenia vyžaduje heslo správcu.")
                            : L("Prepisovanie zlyhalo:") + " " + firstLine(text) + "\n" + L("Zariadenie môže byť čiastočne prepísané a je odpojené – naformátujte ho znova (napr. v Diskovej utilite)."),
                          needsAdmin: admin)
        }
        // Pred formátovaním znova: je na tom mieste stále to isté zariadenie (kľúč mohol byť vytiahnutý a vložený iný)?
        let after = plist(["info", "-plist", device.id])
        let afterBase = after.map { [device.id, ($0["MediaName"] as? String ?? "").trimmingCharacters(in: .whitespaces),
                                     $0["BusProtocol"] as? String ?? "", String(($0["Size"] as? NSNumber)?.int64Value ?? 0),
                                     hardwareSerial(device.id)].joined(separator: "\n") }
        guard afterBase == device.baseIdentity else {
            return Result(ok: false, cancelled: wasCancelled, overwritten: overwritten,
                          message: L("Zariadenie sa počas vymazávania odpojilo alebo zmenilo – nový oddiel sa nevytvoril."), needsAdmin: false)
        }
        // Aj po zrušení sa zariadenie naformátuje, aby ostalo použiteľné.
        let format = run("/usr/sbin/diskutil", ["eraseDisk", fs.diskutilName, label, "MBR", "/dev/" + device.id])
        guard let format, format.status == 0 else {
            return Result(ok: false, cancelled: wasCancelled, overwritten: overwritten,
                          message: L("Nový oddiel sa nepodarilo vytvoriť – naformátujte zariadenie v Diskovej utilite.") + " " + firstLine((format?.err ?? "") + (format?.out ?? "")),
                          needsAdmin: false)
        }
        progress(1)
        return Result(ok: !wasCancelled, cancelled: wasCancelled, overwritten: overwritten,
                      message: wasCancelled
                        ? L("Prepisovanie zrušené – zariadenie je prepísané len čiastočne, ale naformátované ako \(fs.title) „\(label)“.")
                        : L("Hotovo. Zariadenie je celé prepísané nulami a naformátované ako \(fs.title) „\(label)“."),
                      needsAdmin: false)
    }

    /// To isté s heslom správcu (bez priebehu): pevný príkaz, len overené meno zariadenia a oddielu.
    static func wipeAsAdmin(_ device: Device, fs: FileSystem, label: String) -> Result {
        guard let label = self.label(label, fs: fs), device.id.range(of: "^disk[0-9]+$", options: .regularExpression) != nil else {
            return Result(ok: false, cancelled: false, overwritten: false, message: L("Neplatné meno oddielu."), needsAdmin: false)
        }
        // Najprv len heslo (macOS si ho na pár minút zapamätá), až potom kontrola zariadenia – okno s heslom môže
        // byť otvorené dlho a kľúč sa medzitým dá vymeniť.
        var authError: NSDictionary?
        _ = NSAppleScript(source: "do shell script \"/usr/bin/true\" with administrator privileges")?.executeAndReturnError(&authError)
        if let authError {
            let cancelled = (authError[NSAppleScript.errorNumber] as? Int) == -128
            return Result(ok: false, cancelled: cancelled, overwritten: false,
                          message: cancelled ? L("Zrušené – nič sa nevymazalo.") : L("Vymazanie zlyhalo:") + " " + (authError[NSAppleScript.errorMessage] as? String ?? ""),
                          needsAdmin: false)
        }
        guard let now = devices().ok.first(where: { $0.id == device.id }), now.identity == device.identity else {
            return Result(ok: false, cancelled: false, overwritten: false,
                          message: L("Zariadenie sa medzičasom zmenilo alebo odpojilo – nič sa nevymazalo. Vyberte ho znova."), needsAdmin: false)
        }
        // Meno oddielu obsahuje len písmená, číslice, medzeru, _ a - (overené vyššie) – v úvodzovkách je bezpečné.
        // Tesne pred prepísaním ten istý príkaz znova overí veľkosť a názov média (hash názvu, aby sa do príkazu nedostal voľný text);
        // pri nezhode sa reťaz zastaví a nič sa nezapíše. Sériové číslo sa overilo tesne vyššie.
        let mediaHash = SHA256.hash(data: Data((device.media + "\n").utf8)).map { String(format: "%02x", $0) }.joined()
        let info = "/usr/sbin/diskutil info -plist /dev/\(device.id)"
        let guardSize = "[ $(\(info) | /usr/bin/plutil -extract Size raw -o - -) = \(device.size) ]"
        let guardMedia = "[ $(\(info) | /usr/bin/plutil -extract MediaName raw -o - - | /usr/bin/sed 's/ *$//' | /usr/bin/shasum -a 256 | /usr/bin/cut -d' ' -f1) = \(mediaHash) ]"
        let command = "/usr/sbin/diskutil unmountDisk /dev/\(device.id) && \(guardSize) && \(guardMedia) && /usr/sbin/diskutil secureErase 0 /dev/\(device.id) && /usr/sbin/diskutil eraseDisk \(fs.diskutilName) '\(label)' MBR /dev/\(device.id)"
        var error: NSDictionary?
        let script = NSAppleScript(source: "do shell script \"\(command)\" with administrator privileges")
        _ = script?.executeAndReturnError(&error)
        if let error {
            let cancelled = (error[NSAppleScript.errorNumber] as? Int) == -128
            return Result(ok: false, cancelled: cancelled, overwritten: false,
                          message: cancelled ? L("Zrušené – nič sa nevymazalo.") : L("Vymazanie zlyhalo:") + " " + (error[NSAppleScript.errorMessage] as? String ?? ""),
                          needsAdmin: false)
        }
        return Result(ok: true, cancelled: false, overwritten: true,
                      message: L("Hotovo. Zariadenie je celé prepísané nulami a naformátované ako \(fs.title) „\(label)“."), needsAdmin: false)
    }

    // MARK: - Pomocné

    private static func firstLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.first { !$0.isEmpty } ?? ""
    }

    struct Output { var status: Int32; var out: String; var err: String }

    static func run(_ tool: String, _ arguments: [String]) -> Output? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        var outData = Data(), errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async { outData = out.fileHandleForReading.readDataToEndOfFile(); group.leave() }
        errData = err.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        p.waitUntilExit()
        return Output(status: p.terminationStatus, out: String(decoding: outData, as: UTF8.self), err: String(decoding: errData, as: UTF8.self))
    }

    /// Spustí nástroj, výstup posiela po kúskoch (aj „\r“ priebeh) a skončí ho, keď `cancelled()` vráti true.
    static func runStreaming(_ tool: String, _ arguments: [String], line: @escaping (String) -> Void,
                             cancelled: @escaping () -> Bool) -> Output {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        p.standardInput = FileHandle.nullDevice
        let lock = NSLock()
        var all = "", errors = ""
        out.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            let text = String(decoding: data, as: UTF8.self)
            lock.lock(); all += text; lock.unlock()
            line(text)
        }
        err.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { return }
            lock.lock(); errors += String(decoding: data, as: UTF8.self); lock.unlock()
        }
        guard (try? p.run()) != nil else { return Output(status: -1, out: "", err: L("diskutil sa nepodarilo spustiť.")) }
        while p.isRunning {
            if cancelled() { p.terminate() }
            Thread.sleep(forTimeInterval: 0.3)
        }
        p.waitUntilExit()
        out.fileHandleForReading.readabilityHandler = nil
        err.fileHandleForReading.readabilityHandler = nil
        lock.lock(); defer { lock.unlock() }
        return Output(status: p.terminationStatus, out: all, err: errors)
    }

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
        var huge = stick; huge["Size"] = NSNumber(value: 3_000_000_000_000)
        expect(refusal(huge, systemDisks: []) != nil, "nad 2 TB sa odmietne")
        var locked = stick; locked["WritableMedia"] = false
        expect(refusal(locked, systemDisks: []) != nil, "zamknutá karta sa odmietne")
        var hdd = stick; hdd["SolidState"] = false
        expect(refusal(hdd, systemDisks: []) != nil, "točiaci sa USB disk sa odmietne")
        var fixed = stick; fixed["Removable"] = false; fixed["Ejectable"] = false; fixed["RemovableMedia"] = false
        expect(refusal(fixed, systemDisks: []) != nil, "nevysúvateľné zariadenie sa odmietne")
        expect(label("Fotky 2026", fs: .exfat) == "Fotky 2026" && label("fotky", fs: .fat32) == "FOTKY", "meno oddielu")
        expect(label("a'b", fs: .exfat) == nil && label("x;rm", fs: .exfat) == nil && label("-x", fs: .exfat) == nil
               && label("Príliš dlhé meno oddielu", fs: .exfat) == nil && label("TWELVECHARSX", fs: .fat32) == nil && label("Čaj", fs: .exfat) == nil,
               "nepovolené meno oddielu sa odmietne")
        let a = Device(id: "disk4", media: "SanDisk", bus: "USB", size: 32, partitions: [Partition(id: "disk4s1", name: "A", mountPoint: "", size: 30, uuid: "U1")])
        var b = a; b.partitions[0].uuid = "U2"
        expect(a.identity != b.identity, "vymenený kľúč s rovnakým modelom sa rozpozná")
        return failures
    }
}
#endif
