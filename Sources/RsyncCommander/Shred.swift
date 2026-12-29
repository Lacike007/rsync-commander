// „Prepísať a zmazať“ pre okno na macOS. To isté pre okno Qt, rscc a rscc ui robí linux/rsc_shred.py –
// pravidlá sú rovnaké (pozri tam):
// - odkazy sa nesledujú (zmaže sa len odkaz), pevné odkazy (nlink > 1) sa neprepíšu, do iného disku sa nevstupuje;
// - súbor sa otvorí s O_NOFOLLOW a pred zápisom sa overí zariadenie + inode z plánu;
// - jeden prechod náhodnými dátami + fsync (F_FULLFSYNC), skrátenie na 0, náhodné meno, zmazanie.
#if os(macOS)
import Foundation
import Security

enum Shred {
    struct Item {
        enum Kind { case file, dir, link, special, hardlink }
        let path: String
        let kind: Kind
        var size: Int64 = 0
        var dev: dev_t = 0
        var ino: ino_t = 0
        /// Zariadenie + inode nadradeného priečinka v čase plánu.
        var parent: (dev_t, ino_t) = (0, 0)
    }

    struct Plan {
        var items: [Item] = []
        var problems: [String] = []
        var companions: [String] = []
        /// Všetky „._meno“, ktorých súbor či priečinok sa maže tiež (aj vnútri priečinkov). Idú pred ním.
        var sidecars: Set<String> = []
        var files: [Item] { items.filter { $0.kind == .file } }
        var hardlinks: [Item] { items.filter { $0.kind == .hardlink } }
        var total: Int64 { files.reduce(0) { RemoteFree.addSizes($0, $1.size) } }
    }

    private static func lstatOf(_ path: String) -> stat? {
        var st = stat()
        return lstat(path, &st) == 0 ? st : nil
    }

    private static func errorText() -> String { String(cString: strerror(errno)) }

    private static func classify(_ path: String, _ st: stat, _ parent: (dev_t, ino_t)) -> Item {
        let kind: Item.Kind
        switch st.st_mode & S_IFMT {
        case S_IFLNK: kind = .link
        case S_IFDIR: kind = .dir
        case S_IFREG: kind = st.st_nlink > 1 ? .hardlink : .file
        default: kind = .special
        }
        return Item(path: path, kind: kind, size: kind == .file ? Int64(st.st_size) : 0, dev: st.st_dev, ino: st.st_ino, parent: parent)
    }

    private static func identity(_ path: String) -> (dev_t, ino_t)? {
        var st = stat()
        return stat(path, &st) == 0 ? (st.st_dev, st.st_ino) : nil
    }

    /// Plán bez sledovania odkazov. `include`: priečinky, ktorých OBSAH sa prepíše tiež (Kôš na kľúči).
    static func plan(_ paths: [String], include: [String] = []) -> Plan {
        var result = Plan()
        var seen = Set<String>()

        func walk(_ path: String, _ topDev: dev_t, _ parent: (dev_t, ino_t), keepDir: Bool = false) {
            guard let st = lstatOf(path) else {
                result.problems.append("\(path): \(errorText())")
                return
            }
            let item = classify(path, st, parent)
            if item.kind == .dir {
                guard st.st_dev == topDev else {
                    result.problems.append(L("\(path): iný disk vnútri priečinka – vynechaný"))
                    return
                }
                guard let names = try? FileManager.default.contentsOfDirectory(atPath: path) else {
                    result.problems.append("\(path): \(L("priečinok sa nedá prečítať"))")
                    return
                }
                for name in names.sorted() {
                    walk((path as NSString).appendingPathComponent(name), topDev, (st.st_dev, st.st_ino))
                    // FileManager na FAT/exFAT „._meno“ vo výpise skrýva – bez tohto by sa neprepísali.
                    let side = (path as NSString).appendingPathComponent("._" + name)
                    if !name.hasPrefix("._"), let found = lstatOf(side), found.st_mode & S_IFMT == S_IFREG, isAppleDouble(side) {
                        walk(side, topDev, (st.st_dev, st.st_ino))
                    }
                }
                if keepDir { return }
            }
            if seen.insert(path).inserted { result.items.append(item) }
        }

        let chosen = Set(paths.map { ($0 as NSString).standardizingPath })
        for raw in paths {
            let path = (raw as NSString).standardizingPath
            if forbidden(path) {
                result.problems.append(L("\(path): celý disk, domovský priečinok ani systémový priečinok sa takto nemaže"))
                continue
            }
            guard let st = lstatOf(path), let parent = identity((path as NSString).deletingLastPathComponent) else {
                result.problems.append("\(path): \(errorText())")
                continue
            }
            walk(path, st.st_dev, parent)
            // Skrytý „._meno“ (macOS na FAT/exFAT): prepíše sa tiež.
            let name = (path as NSString).lastPathComponent
            let companion = ((path as NSString).deletingLastPathComponent as NSString).appendingPathComponent("._" + name)
            if !name.hasPrefix("._"), !seen.contains(companion), !chosen.contains(companion),
               let cst = lstatOf(companion), cst.st_mode & S_IFMT == S_IFREG, isAppleDouble(companion) {
                walk(companion, cst.st_dev, parent)
                result.companions.append(companion)
            }
        }
        for folder in include {
            if let st = lstatOf(folder), st.st_mode & S_IFMT == S_IFDIR,
               let parent = identity((folder as NSString).deletingLastPathComponent) {
                walk(folder, st.st_dev, parent, keepDir: true)
            }
        }
        sidecarsFirst(&result)
        return result
    }

    /// „._meno“ zaradí tesne pred jeho súbor či priečinok: macOS ho na FAT/exFAT premenuje aj zmaže spolu s ním,
    /// takže potom by sa už nedal prepísať a jeho zmazanie by vyzeralo ako chyba.
    private static func sidecarsFirst(_ result: inout Plan) {
        let present = Set(result.items.map(\.path))
        var owned: [String: Item] = [:]
        for item in result.items where item.kind == .file {
            let name = (item.path as NSString).lastPathComponent
            guard name.hasPrefix("._"), name.count > 2 else { continue }
            let owner = ((item.path as NSString).deletingLastPathComponent as NSString).appendingPathComponent(String(name.dropFirst(2)))
            if present.contains(owner), isAppleDouble(item.path) { owned[owner] = item }
        }
        guard !owned.isEmpty else { return }
        result.sidecars = Set(owned.values.map(\.path))
        var ordered: [Item] = []
        func emit(_ item: Item) {
            if let side = owned[item.path] { emit(side) }
            ordered.append(item)
        }
        for item in result.items where !result.sidecars.contains(item.path) { emit(item) }
        result.items = ordered
    }

    /// Celý disk, domovský priečinok a priečinky priamo v koreni (/Users, /System…) sa ako celok nemažú –
    /// ani natrvalo, ani prepísaním (rovnako ako rsc_shred.forbidden).
    static func forbidden(_ path: String) -> Bool {
        let real = (path as NSString).resolvingSymlinksInPath
        if real == "/" || mountRoot(real) == real || mountRoot(path) == path { return true }
        // Dátový zväzok systému a jeho priečinky prvej úrovne (Users, Applications…).
        let data = "/System/Volumes/Data"
        if real == data || (real as NSString).deletingLastPathComponent == data { return true }
        if let a = identity(real), let home = identity(NSHomeDirectory()), a == home { return true }
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: real, isDirectory: &isDir), isDir.boolValue,
           (real as NSString).deletingLastPathComponent == "/" || (path as NSString).deletingLastPathComponent == "/" {
            return true
        }
        return false
    }

    /// Skrytý „._meno“ od macOS (AppleDouble) sa spozná podľa značky 00 05 16 07 na začiatku – bežný súbor,
    /// ktorý sa len volá „._niečo“, sa k výberu nepridá.
    static func isAppleDouble(_ path: String) -> Bool {
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var st = stat()
        var magic = [UInt8](repeating: 0, count: 4)
        return fstat(fd, &st) == 0 && st.st_mode & S_IFMT == S_IFREG && read(fd, &magic, 4) == 4 && magic == [0, 5, 0x16, 7]
    }

    struct ShredError: Error { let text: String }
    /// written = koľko bajtov aktuálneho súboru sa už prepísalo (0 = súbor je nedotknutý).
    struct Cancelled: Error { var written: Int64 = 0 }
    /// Zápis zlyhal uprostred súboru (vytiahnutý kľúč, chyba disku) – súbor je už čiastočne prepísaný.
    struct Damaged: Error { let text: String }

    /// Nadradený priečinok položky, otvorený a overený proti plánu (zariadenie + inode). Všetky operácie idú
    /// cez jeho popisovač (openat, renameat, unlinkat) – podvrhnutý odkaz namiesto niektorého nadradeného
    /// priečinka tak nepresmeruje mazanie mimo vybraných položiek.
    private final class Parent {
        let fd: Int32
        let name: String

        init(_ item: Item) throws {
            let folder = (item.path as NSString).deletingLastPathComponent
            name = (item.path as NSString).lastPathComponent
            fd = open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            guard fd >= 0 else { throw ShredError(text: errorText()) }
            var st = stat()
            // Pri nezhode sa popisovač zatvorí v deinit (objekt je už celý vytvorený) – nie tu, inak dvakrát.
            guard fstat(fd, &st) == 0, st.st_dev == item.parent.0, st.st_ino == item.parent.1 else {
                throw ShredError(text: L("priečinok sa medzitým zmenil – vynechané"))
            }
        }

        deinit { close(fd) }

        func lstat(_ name: String) -> stat? {
            var st = stat()
            return fstatat(fd, name, &st, AT_SYMLINK_NOFOLLOW) == 0 ? st : nil
        }

        func randomName() throws -> String {
            for _ in 0..<20 {
                var bytes = [UInt8](repeating: 0, count: 8)
                _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
                let candidate = bytes.map { String(format: "%02x", $0) }.joined()
                if lstat(candidate) == nil { return candidate }
            }
            throw ShredError(text: L("nenašlo sa voľné náhodné meno"))
        }
    }

    /// FAT, exFAT a FUSE: prázdny súbor tam nemá stále číslo (inode). Neznámy systém sa za taký nepovažuje.
    static func unstableInodes(_ folder: String) -> Bool {
        var fs = statfs()
        guard statfs(folder, &fs) == 0 else { return false }
        let kind = withUnsafePointer(to: &fs.f_fstypename) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) } }.lowercased()
        return kind == "msdos" || kind == "exfat" || kind.hasPrefix("fuse") || kind.hasPrefix("macfuse") || kind.hasPrefix("osxfuse")
    }

    /// Prázdne súbory nemajú na FAT/exFAT a diskoch cez FUSE stále číslo (inode): pri prázdnom bežnom súbore (len na
    /// takom systéme) v tom istom, už overenom priečinku preto iné číslo nevadí – nie je v ňom obsah, o ktorý by sa prišlo.
    private static func same(_ st: stat, _ item: Item) -> Bool {
        st.st_dev == item.dev && (st.st_ino == item.ino
            || (item.kind == .file && item.size == 0 && st.st_mode & S_IFMT == S_IFREG && st.st_size == 0
                && unstableInodes((item.path as NSString).deletingLastPathComponent)))
    }

    private static func overwrite(_ parent: Parent, _ item: Item, progress: (Int64) -> Void, cancelled: () -> Bool) throws {
        let changed = L("súbor sa medzitým zmenil – neprepísaný")
        guard let st = parent.lstat(parent.name), st.st_mode & S_IFMT == S_IFREG, same(st, item) else {
            throw ShredError(text: changed)
        }
        // O_NONBLOCK: podstrčená rúra (FIFO) by inak open zablokovala; pre bežný súbor nič nemení.
        let fd = openat(parent.fd, parent.name, O_WRONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fd >= 0 else { throw ShredError(text: errorText()) }
        defer { close(fd) }
        var fst = stat()
        guard fstat(fd, &fst) == 0, fst.st_mode & S_IFMT == S_IFREG, same(fst, item) else {
            throw ShredError(text: changed)
        }
        guard fst.st_nlink <= 1 else { throw ShredError(text: L("súbor má medzitým ďalšie meno (pevný odkaz) – neprepísaný")) }
        let size = Int64(fst.st_size)
        var written: Int64 = 0
        var block = [UInt8](repeating: 0, count: 1 << 20)
        lseek(fd, 0, SEEK_SET)
        while written < size {
            if cancelled() { throw Cancelled(written: written) }
            let count = Int(min(Int64(block.count), size - written))
            guard SecRandomCopyBytes(kSecRandomDefault, count, &block) == errSecSuccess else {
                throw ShredError(text: L("náhodné dáta sa nepodarilo vytvoriť"))
            }
            var offset = 0
            while offset < count {
                let done = block.withUnsafeBytes { write(fd, $0.baseAddress! + offset, count - offset) }
                if done < 0 && errno == EINTR { continue }   // prerušené signálom – skúsi sa znova
                guard done > 0 else { throw written > 0 ? Damaged(text: errorText()) : ShredError(text: errorText()) }
                offset += done
                written += Int64(done)
                progress(Int64(done))
            }
        }
        // F_FULLFSYNC: aby dáta naozaj odišli z vyrovnávacej pamäte disku, nie len zo systému.
        if fcntl(fd, F_FULLFSYNC) != 0 { fsync(fd) }
        guard ftruncate(fd, 0) == 0 else { throw Damaged(text: errorText()) }
        if fcntl(fd, F_FULLFSYNC) != 0 { fsync(fd) }
    }

    /// Overí, že meno je stále tá istá položka (zariadenie + inode, aj pri odkaze), a zmaže ju. scrub (prepisovanie):
    /// predtým ju premenuje na náhodné meno, aby pôvodné meno neostalo v adresári. Bez neho (obyčajné zmazanie) sa
    /// maže pod pôvodným menom – prerušené mazanie tak nenechá súbory s náhodnými menami.
    private static func remove(_ parent: Parent, _ item: Item, scrub: Bool) throws {
        let changed = ShredError(text: scrub ? L("súbor sa medzitým zmenil – neprepísaný") : L("medzitým sa zmenil, nezmazaný"))
        guard let st = parent.lstat(parent.name) else { throw ShredError(text: errorText()) }
        if item.kind == .link {
            guard st.st_mode & S_IFMT == S_IFLNK, same(st, item) else { throw changed }
        } else {
            guard same(st, item), st.st_mode & S_IFMT != S_IFLNK else { throw changed }
        }
        if !scrub {
            guard unlinkat(parent.fd, parent.name, item.kind == .dir ? AT_REMOVEDIR : 0) == 0 else { throw ShredError(text: errorText()) }
            return
        }
        let target = try parent.randomName()
        guard renameat(parent.fd, parent.name, parent.fd, target) == 0 else { throw ShredError(text: errorText()) }
        guard unlinkat(parent.fd, target, item.kind == .dir ? AT_REMOVEDIR : 0) == 0 else {
            let problem = errorText()
            // Napr. do priečinka medzitým pribudol súbor: vráti sa pôvodné meno, nech nezostane pod náhodným –
            // RENAME_EXCL: len ak to meno medzitým nikto nezabral.
            renameatx_np(parent.fd, target, parent.fd, parent.name, UInt32(RENAME_EXCL))
            throw ShredError(text: problem)
        }
    }

    /// Vykoná plán. progress(bajty spolu, cesta). Vráti (chyby, čiastočne prepísaný súbor pri zrušení).
    /// overwrite: false = len zmazať (rovnaké pravidlá: bez odkazov, bez iných diskov) – „Len zmazať natrvalo“.
    static func run(_ plan: Plan, progress: ((Int64, String) -> Void)? = nil,
                    cancelled: () -> Bool = { false }, overwrite doOverwrite: Bool = true) -> (errors: [String], damaged: String?) {
        var errors: [String] = []
        var done: Int64 = 0
        for planned in plan.items {
            var item = planned
            if cancelled() { return (errors, nil) }
            var parent: Parent?
            // „._meno“, ktoré medzitým odstránil sám systém spolu s jeho súborom, nie je chyba.
            func gone() -> Bool {
                guard plan.sidecars.contains(item.path), let parent else { return false }
                var st = stat()
                return fstatat(parent.fd, parent.name, &st, AT_SYMLINK_NOFOLLOW) != 0 && errno == ENOENT
            }
            do {
                let opened = try Parent(item)
                parent = opened
                if item.kind == .file && doOverwrite {
                    do {
                        try overwrite(opened, item, progress: { count in
                            done += count
                            progress?(done, item.path)
                        }, cancelled: cancelled)
                    } catch let stop as Cancelled {
                        return (errors, stop.written > 0 ? item.path : nil)
                    } catch let error as Damaged {
                        return (errors + ["\(item.path): \(error.text)"], item.path)
                    }
                    // Skrátený na nulu: na FAT/exFAT tým dostane iné číslo (inode), preto sa ďalej overuje ako prázdny.
                    item.size = 0
                }
                // Odkaz, špeciálny súbor, druhé meno pevného odkazu: zmaže sa len meno.
                try remove(opened, item, scrub: doOverwrite)
            } catch let error as ShredError {
                if !gone() { errors.append("\(item.path): \(error.text)") }
            } catch {
                if !gone() { errors.append("\(item.path): \(error.localizedDescription)") }
            }
            if item.kind != .file { progress?(done, item.path) }
        }
        return (errors, nil)
    }

    // MARK: - Kôš na tom istom disku

    static func mountRoot(_ path: String) -> String {
        var fs = statfs()
        guard statfs(path, &fs) == 0 else { return "/" }
        return withUnsafePointer(to: &fs.f_mntonname) { $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) } }
    }

    /// Kôš tohto používateľa na kľúči či karte (<disk>/.Trashes/<uid>); na systémovom disku sa nehľadá.
    static func trashFolders(_ path: String) -> [String] {
        let root = mountRoot(path)
        guard root != "/", root != mountRoot(NSHomeDirectory()), root != "/System/Volumes/Data" else { return [] }
        // .Trashes aj <uid> musia byť skutočné priečinky na tom istom disku (nie odkaz inam).
        guard let rootStat = lstatOf(root) else { return [] }
        var path = root
        for part in [".Trashes", "\(getuid())"] {
            path = (path as NSString).appendingPathComponent(part)
            guard let st = lstatOf(path), st.st_mode & S_IFMT == S_IFDIR, st.st_dev == rootStat.st_dev else { return [] }
        }
        guard lstatOf(path)?.st_uid == getuid() else { return [] }
        return [path]
    }

    static func trashSummary(_ path: String) -> (folders: [String], count: Int, bytes: Int64) {
        let folders = trashFolders(path)
        guard !folders.isEmpty else { return ([], 0, 0) }
        let content = plan([], include: folders)
        return (folders, content.items.filter { $0.kind != .dir }.count, content.total)
    }

    // MARK: - Druh disku

    struct DiskInfo {
        enum Kind { case flash, hdd, ssd, network, unknown }
        var kind: Kind = .unknown
        var fs = ""
        var encrypted: Bool?
        var cow = false
        var cloud = false
    }

    private static let cloudParts = ["/Library/Mobile Documents/", "/Library/CloudStorage/", "/Dropbox/", "/OneDrive",
                                     "/Google Drive/", "/pCloudDrive/", "/MEGA/", "/Nextcloud/", "/ownCloud/"]

    static func diskInfo(_ path: String) -> DiskInfo {
        var info = DiskInfo()
        let real = (path as NSString).resolvingSymlinksInPath
        info.cloud = cloudParts.contains { (real + "/").contains($0) }
        var fs = statfs()
        if statfs(path, &fs) == 0 {
            info.fs = withUnsafePointer(to: &fs.f_fstypename) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MFSTYPENAMELEN)) { String(cString: $0) }
            }.lowercased()
            if fs.f_flags & UInt32(MNT_LOCAL) == 0 || ["smbfs", "nfs", "afpfs", "webdav"].contains(info.fs) {
                info.kind = .network
                return info
            }
        }
        info.cow = ["apfs", "zfs"].contains(info.fs)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        process.arguments = ["info", "-plist", mountRoot(path)]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return info }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else { return info }
        let proto = plist["BusProtocol"] as? String ?? ""
        if proto == "Secure Digital" || (proto == "USB" && plist["RemovableMedia"] as? Bool == true) {
            info.kind = .flash
        } else if plist["SolidState"] as? Bool == true {
            info.kind = .ssd
        } else {
            info.kind = .hdd
        }
        info.encrypted = (plist["FileVault"] as? Bool == true) || (plist["Encryption"] as? Bool == true)
        return info
    }

    /// (varovania, dobré správy) pre potvrdzovací dialóg – rovnaké texty ako rsc_shred.advice.
    static func advice(_ info: DiskInfo) -> (warnings: [String], good: [String]) {
        var warnings: [String] = []
        var good: [String] = []
        let fs = info.fs.isEmpty ? "" : " (\(info.fs))"
        switch info.kind {
        case .network:
            warnings.append(L("Disk: sieťový disk\(fs). Server si môže držať staršie verzie alebo snapshoty a prepisuje sa cez sieť – nedá sa zaručiť, že sa súbor nedá obnoviť."))
        case .ssd:
            warnings.append(L("Disk: SSD\(fs). Tu prepísanie nezaručí, že sa súbor nedá obnoviť – SSD zapisuje nové dáta inam a pôvodné môžu ostať aj v snapshotoch a zálohách."))
        case _ where info.cow:
            warnings.append(L("Disk: súborový systém\(fs) zapisuje nové dáta inam (copy-on-write) a môže mať snapshoty – prepísanie nezaručí, že sa súbor nedá obnoviť."))
        case .flash:
            good.append(L("Disk: USB kľúč alebo pamäťová karta\(fs). Súbor sa prepíše náhodnými dátami a zmaže. Bežné záchranné programy ho už neobnovia; laboratórne čítanie čipov to úplne nevylúči."))
        case .hdd:
            good.append(L("Disk: pevný disk (HDD)\(fs). Súbor sa prepíše náhodnými dátami a zmaže – bežné ani odborné záchranné programy ho už neobnovia."))
        case .unknown:
            warnings.append(L("Druh disku sa nepodarilo zistiť\(fs). Na USB kľúči, karte a pevnom disku prepísanie funguje; na SSD a sieťovom disku nie je spoľahlivé."))
        }
        if info.cloud { warnings.append(L("Priečinok sa synchronizuje do cloudu – služba si môže držať staršie verzie súboru.")) }
        if info.encrypted == true && info.kind != .flash { good.append(L("Disk je šifrovaný – bežné „Zmazať natrvalo“ tu stačí.")) }
        return (warnings, good)
    }

    static func unreliable(_ info: DiskInfo) -> Bool {
        [.ssd, .network, .unknown].contains(info.kind) || info.cow || info.cloud
    }

    /// Malý súčet na potvrdenie: dve čísla 2–9.
    static func captcha() -> (question: String, answer: Int) {
        let a = Int.random(in: 2...9)
        let b = Int.random(in: 2...9)
        return ("\(a) + \(b) =", a + b)
    }
}
#endif
