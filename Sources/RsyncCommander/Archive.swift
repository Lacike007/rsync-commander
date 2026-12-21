import Foundation
#if os(Windows)
import WinSDK
#endif

/// Archívy ako priečinky, len na čítanie. Cesta v paneli je cesta k súboru archívu plus cesta
/// vnútri (`/x/a.zip/dir`), takže návrat o úroveň vyššie, karty aj história pracujú s bežným textom.
///
/// Číta ich systémový `tar` (bsdtar: zip, tar a jeho komprimované podoby, 7z, rar, cab, lha, cpio,
/// xar, deb, rpm) a ak je nainštalovaný, tak 7-Zip (`7zz`/`7z`: navyše arj a záloha pre archívy,
/// ktoré tar neprečíta). Nič sa do archívu nezapisuje.
enum Archives {
    /// Prípony, ktoré vie čítať bsdtar zo systému.
    static let tarExtensions: Set<String> = ["zip", "jar", "war", "tar", "tgz", "tbz", "tbz2", "txz", "tzst", "7z", "rar",
                                             "cpio", "cab", "lha", "lzh", "xar", "deb", "rpm"]
    /// Dvojité prípony `názov.tar.gz` a podobné.
    static let compressedTar: Set<String> = ["gz", "bz2", "xz", "zst", "lz", "lzma", "z"]
    /// Prípony, na ktoré treba 7-Zip.
    static let sevenZipOnly: Set<String> = ["arj"]

    /// bsdtar: na macOS je to systémový `tar`. Na Linuxe je `tar` GNU tar, ktorý zip, 7z ani rar nečíta
    /// a vypisuje inak – tam sa berie `bsdtar` z balíka libarchive-tools, ak je nainštalovaný.
    #if os(macOS)
    static let tarPath: String? = "/usr/bin/tar"
    #elseif os(Windows)
    /// Pribalený bsdtar z MSYS2 (UTF-8), záloha je `tar.exe` z Windowsu 10 a 11.
    static var tarPath: String? {
        let path = Platform.tar
        return FileManager.default.fileExists(atPath: path) ? path : nil
    }
    #else
    static var tarPath: String? {
        ["/usr/bin/bsdtar", "/usr/local/bin/bsdtar", "/bin/bsdtar"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }
    #endif

    /// Cesta k 7-Zipu, ak je nainštalovaný (Homebrew `sevenzip` dáva `7zz`, starší `p7zip` dáva `7z`).
    static var sevenZipPath: String? {
        #if os(Windows)
        let programs = [ProcessInfo.processInfo.environment["ProgramFiles"], ProcessInfo.processInfo.environment["ProgramFiles(x86)"]]
        for dir in programs.compactMap({ $0 }) {
            let path = dir + "\\7-Zip\\7z.exe"
            if FileManager.default.fileExists(atPath: path) { return path }
        }
        return nil
        #else
        if let own = ToolPaths.custom("7z") { return own }   // vlastná cesta z Pomocných nástrojov
        for dir in ["/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin", "/usr/bin"] {
            for name in ["7zz", "7z", "7za", "7zr"] {
                let path = dir + "/" + name
                if FileManager.default.isExecutableFile(atPath: path) { return path }
            }
        }
        return nil
        #endif
    }

    enum Handler { case tar, sevenZip }

    /// Nástroj, ktorým sa súbor s daným názvom otvorí; `nil` = nie je to archív, ktorý vieme čítať.
    static func handler(forName name: String) -> Handler? {
        let lower = name.lowercased()
        let ext = (lower as NSString).pathExtension
        let isTarFormat = tarExtensions.contains(ext)
            || (compressedTar.contains(ext) && ((lower as NSString).deletingPathExtension as NSString).pathExtension == "tar")
        // Bez bsdtar (Linux bez libarchive-tools) ostáva pre tie isté formáty 7-Zip, ak je.
        if isTarFormat { return tarPath != nil ? .tar : (sevenZipPath != nil ? .sevenZip : nil) }
        if sevenZipOnly.contains(ext) { return sevenZipPath == nil ? nil : .sevenZip }
        return nil
    }

    /// Je to lokálny súbor, do ktorého sa dá vojsť ako do priečinka?
    static func isArchiveFile(_ path: String) -> Bool {
        guard Platform.isAbsoluteLocal(path),
              handler(forName: (Platform.slashed(path) as NSString).lastPathComponent) != nil else { return false }
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && !isDirectory.boolValue
    }

    /// Rozdelí cestu na súbor archívu a cestu vnútri neho; `nil`, ak cesta cez žiadny archív nevedie.
    /// Archív je prvá časť cesty, ktorá je obyčajný súbor so známou príponou.
    static func split(_ raw: String) -> (archive: String, inner: String)? {
        guard Platform.isAbsoluteLocal(raw) else { return nil }
        // Na Windowse `C:\a\x.zip\vnútri` aj `C:/a/x.zip/vnútri`; sieťová cesta začína dvoma lomkami.
        let path = Platform.slashed(raw)
        let parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        var prefix = path.hasPrefix("//") ? "/" : ""
        for (index, part) in parts.enumerated() {
            prefix += (index == 0 && !path.hasPrefix("/")) ? part : "/" + part
            guard handler(forName: part) != nil, isArchiveFile(prefix) else { continue }
            return (prefix, parts[(index + 1)...].joined(separator: "/"))
        }
        return nil
    }

    static func isInside(_ path: String) -> Bool { split(path) != nil }
}

struct ArchiveItem {
    let name: String
    /// Názov presne tak, ako je uložený v archíve (bez lomky na konci) – ním sa položka vyberá pri rozbaľovaní.
    let raw: String
    let isDirectory: Bool
    let size: Int64?
    let modified: Date?
}

/// Obsah jedného archívu rozložený po priečinkoch. Kľúč je cesta vnútri archívu ("" = koreň).
struct ArchiveTree {
    private(set) var folders: [String: [ArchiveItem]] = ["": []]
    let handler: Archives.Handler

    init(handler: Archives.Handler) { self.handler = handler }

    func item(at inner: String) -> ArchiveItem? {
        let parent = (inner as NSString).deletingLastPathComponent
        let name = (inner as NSString).lastPathComponent
        return folders[parent]?.first { $0.name == name }
    }

    /// Pridá položku a doplní priečinky nad ňou, ktoré v archíve nemajú vlastný záznam.
    mutating func add(raw: String, isDirectory: Bool, size: Int64?, modified: Date?) {
        var stored = raw
        while stored.count > 1, stored.hasSuffix("/") { stored.removeLast() }
        let lead = stored.hasPrefix("./") ? "./" : (stored.hasPrefix("/") ? "/" : "")
        let parts = stored.split(separator: "/", omittingEmptySubsequences: true).map(String.init).filter { $0 != "." }
        // Cesty, ktoré by viedli mimo archívu, sa neukazujú a nedajú sa rozbaliť. Rovnako názvy
        // s novým riadkom: schránka a zoznamy ciest sú riadkové, taký názov by sa rozpadol na dve cesty.
        guard !parts.isEmpty, !parts.contains(".."),
              !stored.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" || $0.value == 0 }) else { return }
        for depth in 1...parts.count {
            let parent = parts[..<(depth - 1)].joined(separator: "/")
            let key = parts[..<depth].joined(separator: "/")
            let last = depth == parts.count
            let item = ArchiveItem(name: parts[depth - 1], raw: lead + key, isDirectory: last ? isDirectory : true,
                                   size: last && !isDirectory ? size : nil, modified: last ? modified : nil)
            if let index = folders[parent, default: []].firstIndex(where: { $0.name == item.name }) {
                // Vlastný záznam priečinka má prednosť pred doplneným (nesie dátum).
                if last { folders[parent]?[index] = item }
            } else {
                folders[parent, default: []].append(item)
            }
            if item.isDirectory, folders[key] == nil { folders[key] = [] }
        }
    }
}

enum ArchiveReader {
    private static var cache: [String: (stamp: String, tree: ArchiveTree)] = [:]
    private static let queue = DispatchQueue(label: "rsc.archive", qos: .userInitiated)

    /// Dočasný priečinok na rozbalené položky. Začína na `rsc-`, takže zvyšky zmaže appka pri štarte.
    /// Vytvára ho `mkdtemp` (nový priečinok s náhodným menom a právami 0700), takže sa nedá podstrčiť vopred.
    private static let scratch: URL = {
        #if !os(Windows)
        var template = Array(FileManager.default.temporaryDirectory.appendingPathComponent("rsc-archive-XXXXXX").path.utf8CString)
        if mkdtemp(&template) != nil { return URL(fileURLWithPath: String(cString: template), isDirectory: true) }
        #endif
        // Windows: dočasný priečinok používateľa je len jeho, stačí náhodné meno.
        return FileManager.default.temporaryDirectory.appendingPathComponent("rsc-archive-\(UUID().uuidString)", isDirectory: true)
    }()

    private static func stamp(_ archive: String) -> String {
        let attributes = try? FileManager.default.attributesOfItem(atPath: archive)
        return "\(attributes?[.size] ?? 0)-\((attributes?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
    }

    /// Spustí nástroj a vráti jeho výstup. Argumenty idú cez `setExact`, lebo názvy vnútri archívu
    /// musia sedieť bajt po bajte (`Process` by diakritiku rozložil).
    static func run(_ tool: String, _ arguments: [String]) -> (status: Int32, output: Data, errors: String) {
        let process = Process()
        process.setExact(tool: tool, arguments: arguments)
        var environment = ProcessInfo.processInfo.environment
        // Anglické mesiace vo výpise a názvy v UTF-8. Linux nemusí mať en_US, C.UTF-8 má vždy.
        #if os(macOS)
        environment["LC_ALL"] = "en_US.UTF-8"
        #else
        environment["LC_ALL"] = "C.UTF-8"
        #endif
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        do { try process.run() } catch { return (-1, Data(), error.localizedDescription) }
        var errorData = Data()
        let reading = DispatchGroup()
        reading.enter()
        DispatchQueue.global().async {
            errorData = err.fileHandleForReading.readDataToEndOfFile()
            reading.leave()
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        reading.wait()
        process.waitUntilExit()
        return (process.terminationStatus, data, String(decoding: errorData, as: UTF8.self))
    }

    // MARK: - Výpis

    /// Výpis archívu; odpoveď príde na hlavnom vlákne. Výsledok sa pamätá, kým sa súbor nezmení.
    static func list(_ archive: String, completion: @escaping (ArchiveTree?, String?) -> Void) {
        let current = stamp(archive)
        if let known = cache[archive], known.stamp == current {
            completion(known.tree, nil)
            return
        }
        queue.async {
            let (tree, failure) = read(archive)
            DispatchQueue.main.async {
                if let tree {
                    if cache.count > 8 { cache.removeAll() }
                    cache[archive] = (current, tree)
                }
                completion(tree, failure)
            }
        }
    }

    /// Synchrónny výpis (na pozadí alebo v testoch).
    static func read(_ archive: String) -> (ArchiveTree?, String?) {
        guard var preferred = Archives.handler(forName: (archive as NSString).lastPathComponent) else {
            return (nil, L("Tento typ archívu appka nevie čítať."))
        }
        // Len pre testy: prečítať archív cez 7-Zip, aj keby ho zvládol tar.
        if CommandLine.arguments.contains("--force-7zip") { preferred = .sevenZip }
        var failure = ""
        if preferred == .tar, let tar = Archives.tarPath {
            let result = run(tar, ["-tvf", Platform.path(archive, for: tar), "--numeric-owner"])
            if result.status == 0 {
                var tree = ArchiveTree(handler: .tar)
                parseTar(decodeListing(result.output), into: &tree)
                return (tree, nil)
            }
            failure = result.errors
        }
        // 7-Zip: jediná možnosť pre arj a záloha, keď tar archív neprečíta (napr. novší rar).
        if let sevenZip = Archives.sevenZipPath {
            let result = run(sevenZip, ["l", "-slt", "-sccUTF-8", "-p", "--", archive])
            if result.status == 0 {
                var tree = ArchiveTree(handler: .sevenZip)
                parseSevenZip(String(decoding: result.output, as: UTF8.self), archive: archive, into: &tree)
                return (tree, nil)
            }
            if failure.isEmpty { failure = result.errors.isEmpty ? String(decoding: result.output, as: UTF8.self) : result.errors }
        }
        let reason = failure.split(separator: "\n").last.map(String.init) ?? ""
        return (nil, reason.isEmpty ? L("Archív sa nedá prečítať.") : reason)
    }

    /// Výpis nástroja ako text. Na Windowse `tar.exe` končí riadky `\r\n` a názvy mimo ASCII píše
    /// v kódovej stránke systému (napr. 1250), nie v UTF-8.
    static func decodeListing(_ data: Data) -> String {
        #if os(Windows)
        var text = String(data: data, encoding: .utf8)
        if text == nil {
            let pages: [UInt32: String.Encoding] = [1250: .windowsCP1250, 1251: .windowsCP1251, 1252: .windowsCP1252,
                                                    1253: .windowsCP1253, 1254: .windowsCP1254, 932: .shiftJIS]
            text = String(data: data, encoding: pages[GetACP()] ?? .windowsCP1252)
        }
        return (text ?? String(decoding: data, as: UTF8.self)).replacingOccurrences(of: "\r\n", with: "\n")
        #else
        return String(decoding: data, as: UTF8.self)
        #endif
    }

    /// Dátum z výpisu: mesiac po anglicky, alebo (tar.exe na Windowse) v jazyku systému.
    private static func listedDate(_ text: String, time: Bool) -> Date? {
        if let date = (time ? withTime : withYear).date(from: text) { return date }
        let local = DateFormatter()
        local.locale = Locale.current
        local.dateFormat = time ? "MMM d HH:mm yyyy" : "MMM d yyyy"
        return local.date(from: text)
    }

    private static let withYear: DateFormatter = formatter("MMM d yyyy")
    private static let withTime: DateFormatter = formatter("MMM d HH:mm yyyy")
    private static let sevenZipDate: DateFormatter = formatter("yyyy-MM-dd HH:mm:ss")

    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = format
        return f
    }

    /// Riadok `tar -tv`: práva, odkazy, vlastník, skupina, veľkosť, mesiac, deň, čas alebo rok, názov.
    /// Za ôsmym poľom je presne jedna medzera, takže názov ostane celý aj s medzerami na začiatku.
    static func parseTar(_ text: String, into tree: inout ArchiveTree) {
        let now = Date()
        let year = Calendar.current.component(.year, from: now)
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            var fields: [Substring] = []
            var index = line.startIndex
            while fields.count < 8, index < line.endIndex {
                while index < line.endIndex, line[index] == " " { index = line.index(after: index) }
                let start = index
                while index < line.endIndex, line[index] != " " { index = line.index(after: index) }
                if start < index { fields.append(line[start..<index]) }
            }
            guard fields.count == 8, index < line.endIndex else { continue }
            var name = String(line[line.index(after: index)...])
            let kind = fields[0].first
            if kind == "l", let arrow = name.range(of: " -> ", options: .backwards) { name = String(name[..<arrow.lowerBound]) }
            if kind == "h", let link = name.range(of: " link to ", options: .backwards) { name = String(name[..<link.lowerBound]) }
            var modified: Date?
            if fields[7].contains(":") {
                // Bez roku: tar tak píše dátumy z posledného polroka.
                modified = listedDate("\(fields[5]) \(fields[6]) \(fields[7]) \(year)", time: true)
                if let date = modified, date.timeIntervalSince(now) > 86_400 * 2 {
                    modified = listedDate("\(fields[5]) \(fields[6]) \(fields[7]) \(year - 1)", time: true)
                }
            } else {
                modified = listedDate("\(fields[5]) \(fields[6]) \(fields[7])", time: false)
            }
            name = unescapeTar(name)
            tree.add(raw: name, isDirectory: kind == "d" || name.hasSuffix("/"), size: Int64(fields[4]), modified: modified)
        }
    }

    /// bsdtar vo výpise píše spätnú lomku ako `\\` a riadiace znaky ako `\n`, `\t` alebo `\ooo`.
    /// Vráti názov tak, ako je naozaj uložený – inak by sa pri rozbaľovaní vybral iný člen archívu.
    static func unescapeTar(_ text: String) -> String {
        guard text.contains("\\") else { return text }
        var bytes: [UInt8] = []
        let source = Array(text.utf8)
        var index = 0
        let simple: [UInt8: UInt8] = [UInt8(ascii: "\\"): 0x5c, UInt8(ascii: "n"): 0x0a, UInt8(ascii: "t"): 0x09,
                                      UInt8(ascii: "r"): 0x0d, UInt8(ascii: "a"): 0x07, UInt8(ascii: "b"): 0x08,
                                      UInt8(ascii: "f"): 0x0c, UInt8(ascii: "v"): 0x0b]
        func octal(_ byte: UInt8) -> Bool { byte >= 0x30 && byte <= 0x37 }
        while index < source.count {
            let byte = source[index]
            guard byte == 0x5c, index + 1 < source.count else {
                bytes.append(byte)
                index += 1
                continue
            }
            let next = source[index + 1]
            if let plain = simple[next] {
                bytes.append(plain)
                index += 2
            } else if index + 3 < source.count, octal(next), octal(source[index + 2]), octal(source[index + 3]),
                      let value = UInt8(String(decoding: source[(index + 1)...(index + 3)], as: UTF8.self), radix: 8) {
                bytes.append(value)
                index += 4
            } else {
                bytes.append(byte)
                index += 1
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Výstup `7z l -slt`: bloky riadkov `Kľúč = hodnota` oddelené prázdnym riadkom.
    static func parseSevenZip(_ text: String, archive: String, into tree: inout ArchiveTree) {
        var body = text.replacingOccurrences(of: "\r\n", with: "\n")
        if let marker = body.range(of: "\n----------\n") { body = String(body[marker.upperBound...]) }
        for block in body.components(separatedBy: "\n\n") {
            var values: [String: String] = [:]
            for line in block.split(separator: "\n") {
                guard let equals = line.range(of: " = ") else { continue }
                values[String(line[..<equals.lowerBound])] = String(line[equals.upperBound...])
            }
            guard let path = values["Path"], !path.isEmpty, path != archive else { continue }
            let folder = values["Folder"] == "+" || (values["Attributes"] ?? "").hasPrefix("D")
            let modified = values["Modified"].flatMap { sevenZipDate.date(from: String($0.prefix(19))) }
            tree.add(raw: path, isDirectory: folder, size: values["Size"].flatMap { Int64($0) }, modified: modified)
        }
    }

    // MARK: - Rozbalenie

    /// Vzor pre `tar`: názov doslova, bez významu znakov `* ? [ \`.
    static func tarPattern(_ raw: String) -> String {
        var result = ""
        for character in raw {
            if "*?[\\".contains(character) { result.append("\\") }
            result.append(character)
        }
        return result
    }

    /// Rozbalí položky panela (celé cesty vnútri jedného archívu) do dočasného priečinka a vráti
    /// cesty k rozbaleným položkám v rovnakom poradí. Odpoveď príde na hlavnom vlákne.
    static func extract(_ paths: [String], completion: @escaping ([String]?, String?) -> Void) {
        let located = paths.compactMap { Archives.split($0) }
        guard located.count == paths.count, let archive = located.first?.archive,
              located.allSatisfy({ $0.archive == archive && !$0.inner.isEmpty }) else {
            completion(nil, L("Položky musia byť z jedného archívu."))
            return
        }
        list(archive) { tree, failure in
            guard let tree else {
                completion(nil, failure)
                return
            }
            let items = located.compactMap { tree.item(at: $0.inner) }
            guard items.count == located.count else {
                completion(nil, L("Položka sa v archíve nenašla. Obnovte panel (⌘R)."))
                return
            }
            let destination = scratch.appendingPathComponent(UUID().uuidString, isDirectory: true)
            queue.async {
                let failure = unpack(archive, items: items, handler: tree.handler, to: destination)
                let results = located.map { destination.appendingPathComponent($0.inner).path }
                // attributesOfItem odkaz nenasleduje: správne rozbalený odkaz, ktorého cieľ tu nie je, nechýba.
                let missing = results.first { (try? FileManager.default.attributesOfItem(atPath: $0)) == nil }
                DispatchQueue.main.async {
                    if failure == nil, missing == nil {
                        completion(results, nil)
                    } else {
                        try? FileManager.default.removeItem(at: destination)
                        completion(nil, failure ?? L("Položku sa nepodarilo rozbaliť."))
                    }
                }
            }
        }
    }

    private static func unpack(_ archive: String, items: [ArchiveItem], handler: Archives.Handler, to destination: URL) -> String? {
        do {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            return error.localizedDescription
        }
        let result: (status: Int32, output: Data, errors: String)
        switch handler {
        case .tar:
            // tar sám odmietne cesty s „..“ aj zápis cez symbolický odkaz mimo cieľa.
            guard let tar = Archives.tarPath else { return L("Program bsdtar nie je nainštalovaný.") }
            result = run(tar, ["-xf", Platform.path(archive, for: tar), "-C", Platform.path(destination.path, for: tar), "--no-same-owner"]
                         + Platform.tarExtractGuard(for: tar) + ["--"]
                         + items.map { tarPattern($0.raw) })
        case .sevenZip:
            guard let sevenZip = Archives.sevenZipPath else { return L("7-Zip nie je nainštalovaný.") }
            result = run(sevenZip, ["x", "-y", "-p", "-spd", "-sccUTF-8", "-o" + destination.path, "--", archive] + items.map { $0.raw })
        }
        guard result.status == 0 else {
            let reason = result.errors.split(separator: "\n").last.map(String.init)
            return reason ?? L("Položku sa nepodarilo rozbaliť.")
        }
        return secure(destination, quarantineFrom: archive)
    }

    /// Po rozbalení: priečinky a súbory dostanú práva na čítanie a zápis pre vlastníka (archív ich
    /// môže niesť bez nich – potom by sa nedali označiť ani zmazať) a stratia setuid/setgid.
    /// Archív stiahnutý z internetu nesie značku karantény; rozbalené položky ju dostanú tiež, aby
    /// macOS pri ich otvorení varoval rovnako, ako keby ich rozbalil Finder. Ak sa značka nedá
    /// nastaviť, rozbalenie sa berie ako neúspešné. Symbolické odkazy sa nesledujú.
    private static func secure(_ destination: URL, quarantineFrom archive: String) -> String? {
        #if os(Windows)
        // Značka „stiahnuté z internetu“ (Mark of the Web) z archívu prejde na každý rozbalený súbor,
        // takže Windows pred jeho spustením varuje rovnako ako pri súbore rozbalenom Prieskumníkom.
        guard let zone = try? Data(contentsOf: URL(fileURLWithPath: archive + ":Zone.Identifier")), !zone.isEmpty else {
            return nil
        }
        var failed = false
        // Vlastný prechod bez nasledovania odkazov (symlink, junction): typ sa zisťuje bez nich,
        // takže sa nikdy nezapíše mimo priečinka s rozbalenými súbormi.
        func visit(_ path: String) {
            guard let type = (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType else { return }
            if type == .typeDirectory {
                for child in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] { visit(path + "\\" + child) }
            } else if type == .typeRegular {
                // Bez .atomic: zápis ide rovno do prúdu súboru, nie cez dočasný súbor a premenovanie.
                do { try zone.write(to: URL(fileURLWithPath: path + ":Zone.Identifier")) } catch { failed = true }
            }
        }
        visit(destination.path)
        return failed ? L("Rozbaleným súborom sa nepodarilo nastaviť značku karantény.") : nil
        #else
        var quarantine: [UInt8] = []
        #if os(macOS)
        let name = "com.apple.quarantine"
        let length = getxattr(archive, name, nil, 0, 0, 0)
        if length > 0 {
            quarantine = [UInt8](repeating: 0, count: length)
            if getxattr(archive, name, &quarantine, length, 0, 0) != length { quarantine = [] }
        }
        #endif
        var failed = false
        func visit(_ path: String) {
            var info = stat()
            guard lstat(path, &info) == 0 else { return }
            let kind = info.st_mode & S_IFMT
            if kind == S_IFDIR {
                chmod(path, (info.st_mode & 0o777) | 0o700)
            } else if kind == S_IFREG {
                chmod(path, (info.st_mode & 0o777) | 0o600)
            }
            #if os(macOS)
            if !quarantine.isEmpty, kind == S_IFDIR || kind == S_IFREG,
               setxattr(path, name, quarantine, quarantine.count, 0, XATTR_NOFOLLOW) != 0 {
                failed = true
            }
            #endif
            if kind == S_IFDIR {
                for child in (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? [] { visit(path + "/" + child) }
            }
        }
        visit(destination.path)
        return failed ? L("Rozbaleným súborom sa nepodarilo nastaviť značku karantény.") : nil
        #endif
    }

    /// Zmaže všetko, čo tento beh appky rozbalil.
    static func cleanUp() {
        try? FileManager.default.removeItem(at: scratch)
    }
}
