#if canImport(AppKit)
import AppKit
import PDFKit

/// Rýchle akcie nad PDF (podmenu PDF): rozdeliť na strany, vybrať strany, otočiť, zmenšiť, zamknúť, odomknúť.
/// Všetko okrem zmenšenia robí PDFKit (žiadny externý program); zmenšenie volá Ghostscript, ak ho používateľ
/// nainštaloval (appka ho nepribaľuje). Originál sa nikdy neprepíše: výsledok vzniká vedľa neho s príponou
/// v mene („zmluva (strany 1-3).pdf“) a pri obsadenom mene dostane číslo. Zamykanie robí qpdf (AES-256), ak je; inak PDFKit (RC4 128-bit,
/// o čom dialóg píše). Hesla nikdy nejdú cez príkazový riadok: PDFKit ich berie v procese, qpdf zo súboru s právami 0600.
enum PDFTools {
    typealias Failure = QuickActions.Failure

    enum Quality: String, CaseIterable {
        case small, medium, print

        var title: String {
            switch self {
            case .small: return L("Malé (najmenší súbor)")
            case .medium: return L("Stredné (do e-mailu)")
            case .print: return L("Na tlač")
            }
        }
        /// Predvoľba Ghostscriptu (-dPDFSETTINGS).
        var setting: String {
            switch self {
            case .small: return "/screen"
            case .medium: return "/ebook"
            case .print: return "/printer"
            }
        }
    }

    // MARK: Strany

    /// Zoznam strán „1-3,7“ → indexy od nuly v zadanom poradí (opakovanie sa vynechá). Prísne: žiadne
    /// nuly, strany za koncom dokumentu, opačné rozsahy ani nečíselné texty.
    static func parsePages(_ text: String, count: Int) throws -> [Int] {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Failure(message: L("Zadajte strany, napríklad 1-3,7.")) }
        func number(_ part: Substring, in token: String) throws -> Int {
            let digits = part.trimmingCharacters(in: .whitespaces)
            guard !digits.isEmpty, digits.count <= 9, digits.allSatisfy({ $0 >= "0" && $0 <= "9" }), let n = Int(digits) else {
                throw Failure(message: L("„\(token)“ nie je číslo strany ani rozsah (napríklad 1-3,7)."))
            }
            guard n >= 1, n <= count else {
                throw Failure(message: L("Strana \(n) v dokumente nie je – dokument má strán: \(count)."))
            }
            return n
        }
        var result: [Int] = []
        var seen = Set<Int>()
        for rawToken in trimmed.split(separator: ",", omittingEmptySubsequences: false) {
            let token = rawToken.trimmingCharacters(in: .whitespaces)
            let ends = token.split(separator: "-", omittingEmptySubsequences: false)
            guard ends.count <= 2 else { throw Failure(message: L("„\(token)“ nie je číslo strany ani rozsah (napríklad 1-3,7).")) }
            let first = try number(ends[0], in: token)
            let last = ends.count == 2 ? try number(ends[1], in: token) : first
            guard first <= last else {
                throw Failure(message: L("Rozsah „\(token)“ je opačne – píšte od menšej strany k väčšej."))
            }
            for n in first...last where seen.insert(n).inserted { result.append(n - 1) }
        }
        return result
    }

    /// Text strán do mena súboru: „1-3,7“ (bez medzier).
    static func pagesLabel(_ text: String) -> String {
        text.filter { !$0.isWhitespace }
    }

    // MARK: Otváranie a ukladanie

    static func open(_ path: String) throws -> PDFDocument {
        let name = (path as NSString).lastPathComponent
        guard let document = PDFDocument(url: URL(fileURLWithPath: path)) else {
            throw Failure(message: L("„\(name)“ sa nedá otvoriť ako PDF."))
        }
        return document
    }

    /// PDF, z ktorého sa dá čítať: zamknuté heslom sa odmietne s radou.
    static func openReadable(_ path: String) throws -> PDFDocument {
        let document = try open(path)
        if document.isLocked {
            throw Failure(message: L("„\((path as NSString).lastPathComponent)“ je zamknuté heslom. Najprv ho odomknite (PDF → Odomknúť…)."))
        }
        return document
    }

    static func folder(of path: String) -> String { (path as NSString).deletingLastPathComponent }
    static func base(of path: String) -> String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }

    /// Súkromný pracovný priečinok (0700, vytvorí ho mkdtemp) v cieľovom priečinku; volajúci ho vždy zmaže (defer).
    /// Pred tým sa zmažú zvyšky starších (>24 h) po prerušenej práci.
    static func makeWork(in folder: String) throws -> String {
        sweepStaleWork(in: folder)
        var template = Array(((folder as NSString).appendingPathComponent(".rsc-pack-XXXXXX")).utf8CString)
        guard mkdtemp(&template) != nil else {
            throw Failure(message: L("Priečinok sa nepodarilo vytvoriť.") + "\n\n" + String(cString: strerror(errno)))
        }
        let path = String(cString: template)
        // ACL zdedené z cieľového priečinka by pracovný priečinok otvorilo iným; zruší sa skôr, než doň čokoľvek príde.
        let fd = Darwin.open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        let cleared = fd >= 0 && QuickActions.clearACL(fd)
        let problem = errno
        if fd >= 0 { Darwin.close(fd) }
        guard cleared else {
            rmdir(path)
            throw Failure(message: L("Priečinok sa nepodarilo vytvoriť.") + "\n\n" + String(cString: strerror(problem)))
        }
        return path
    }

    /// Súkromný priečinok pre súbor s heslom v systémovom dočasnom priečinku (nie vedľa PDF: tam môže byť synchronizovaný
    /// alebo sieťový disk). Zvyšky po páde zmaže `AppDelegate.sweepTemporaryFiles` (prefix „rsc-“).
    static func makeSecretDir() throws -> String {
        var template = Array((NSTemporaryDirectory() as NSString).appendingPathComponent("rsc-pw-XXXXXX").utf8CString)
        guard mkdtemp(&template) != nil else {
            throw Failure(message: L("Priečinok sa nepodarilo vytvoriť.") + "\n\n" + String(cString: strerror(errno)))
        }
        return String(cString: template)
    }

    /// Zmaže strom bez nasledovania odkazov: všetko ide cez deskriptory (openat/unlinkat); odkaz sa len odpojí.
    private static func removeTree(parentFD: Int32, name: String) {
        var info = stat()
        guard fstatat(parentFD, name, &info, AT_SYMLINK_NOFOLLOW) == 0 else { return }
        if (info.st_mode & S_IFMT) == S_IFDIR {
            let fd = openat(parentFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW)
            if fd >= 0 {
                let copy = dup(fd)
                if copy >= 0, let dir = fdopendir(copy) {
                    var names: [String] = []
                    while let entry = readdir(dir) {
                        let n = withUnsafePointer(to: &entry.pointee.d_name) {
                            $0.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { String(cString: $0) }
                        }
                        if n != "." && n != ".." { names.append(n) }
                    }
                    closedir(dir)
                    for n in names { removeTree(parentFD: fd, name: n) }
                } else if copy >= 0 { close(copy) }
                close(fd)
            }
            unlinkat(parentFD, name, AT_REMOVEDIR)
        } else {
            unlinkat(parentFD, name, 0)
        }
    }

    /// Pracovné priečinky `.rsc-pack-*` a `.rsc-rotate-*` staršie ako 24 h: zvyšky prerušenej práce. Len skutočné priečinky
    /// (nie odkazy) vlastnené týmto používateľom; maže sa cez deskriptory, takže odkaz vnútri nikam nevedie.
    static func sweepStaleWork(in folder: String, olderThan age: TimeInterval = 86_400) {
        let fd = Darwin.open(folder, O_RDONLY | O_DIRECTORY)
        guard fd >= 0 else { return }
        defer { close(fd) }
        let copy = dup(fd)
        guard copy >= 0, let dir = fdopendir(copy) else { if copy >= 0 { close(copy) }; return }
        var names: [String] = []
        while let entry = readdir(dir) {
            let n = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(NAME_MAX) + 1) { String(cString: $0) }
            }
            if n.hasPrefix(".rsc-pack-") || n.hasPrefix(".rsc-rotate-") { names.append(n) }
        }
        closedir(dir)
        let limit = Date().timeIntervalSince1970 - age
        for n in names {
            var info = stat()
            guard fstatat(fd, n, &info, AT_SYMLINK_NOFOLLOW) == 0, (info.st_mode & S_IFMT) == S_IFDIR,
                  info.st_uid == getuid(), Double(info.st_mtimespec.tv_sec) < limit else { continue }
            removeTree(parentFD: fd, name: n)
        }
    }

    /// Skopíruje OBSAH súboru (odkazy sa nasledujú) do nového súboru `destination` (O_EXCL | O_NOFOLLOW, 0600). Samotné
    /// `copyItem` by skopírovalo odkaz ako odkaz: kontrola hlavičky a gs by potom mohli čítať rôzny obsah.
    static func copyContent(from path: String, to destination: String) throws {
        let input = Darwin.open(path, O_RDONLY)
        guard input >= 0 else { throw Failure(message: L("„\((path as NSString).lastPathComponent)“ sa nedá otvoriť ako PDF.")) }
        defer { close(input) }
        var info = stat()
        guard fstat(input, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw Failure(message: L("„\((path as NSString).lastPathComponent)“ sa nedá otvoriť ako PDF."))
        }
        let output = Darwin.open(destination, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard output >= 0 else {
            throw Failure(message: L("PDF sa nepodarilo zapísať do „\((destination as NSString).deletingLastPathComponent)“.") + "\n\n" + String(cString: strerror(errno)))
        }
        defer { close(output) }
        var buffer = [UInt8](repeating: 0, count: 1 << 20)
        while true {
            let n = read(input, &buffer, buffer.count)
            if n < 0 { throw Failure(message: L("„\((path as NSString).lastPathComponent)“ sa nedá otvoriť ako PDF.")) }
            if n == 0 { break }
            var done = 0
            while done < n {
                let w = buffer.withUnsafeBytes { write(output, $0.baseAddress! + done, n - done) }
                if w <= 0 {
                    throw Failure(message: L("PDF sa nepodarilo zapísať do „\((destination as NSString).deletingLastPathComponent)“.") + "\n\n" + String(cString: strerror(errno)))
                }
                done += w
            }
        }
    }

    /// Výsledok dostane práva originálu (len čítanie a zápis), aby z privátneho súboru nevznikla otvorenejšia kópia;
    /// priečinok so stranami k tomu dostane x tam, kde je r, a majiteľ vždy rwx.
    static func matchMode(of original: String, to result: String, directory: Bool = false) {
        var info = stat()
        guard stat(original, &info) == 0 else { return }
        var mode = info.st_mode & 0o666
        if directory { mode = ((mode | ((mode & 0o444) >> 2)) | 0o700) & 0o777 }   // majiteľ vždy rwx (inak by sa do priečinka nedalo zapisovať)
        chmod(result, mode)
    }

    /// Zapíše dokument do súkromného priečinka vedľa a hotový ho presunie na voľné meno (nič neprepíše).
    /// `original` je súbor, od ktorého výsledok preberie práva.
    static func save(_ document: PDFDocument, folder: String, base: String, like original: String,
                     options: [PDFDocumentWriteOption: Any]? = nil) throws -> String {
        let work = try makeWork(in: folder)
        defer { try? FileManager.default.removeItem(atPath: work) }
        let temp = (work as NSString).appendingPathComponent("result.pdf")
        guard document.write(to: URL(fileURLWithPath: temp), withOptions: options) else {
            throw Failure(message: L("PDF sa nepodarilo zapísať do „\(folder)“."))
        }
        matchMode(of: original, to: temp)
        return try QuickActions.placeFree(temp, folder: folder, base: base, ext: "pdf")
    }

    // MARK: Spúšťanie programov

    /// Spustí program a vráti kód a spojený výstup; po `timeout` sekundách ho ukončí.
    static func run(_ tool: String, _ arguments: [String], cwd: String? = nil, environment: [String: String]? = nil,
                    timeout: TimeInterval = 600) throws -> (status: Int32, output: String) {
        let p = Process()
        p.setExact(tool: tool, arguments: arguments)
        if let cwd { p.currentDirectoryURL = URL(fileURLWithPath: cwd) }
        if let environment { p.environment = environment }
        let output = Pipe()
        p.standardOutput = output
        p.standardError = output
        p.standardInput = FileHandle.nullDevice
        try p.run()
        QuickWork.register(p)
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        QuickWork.unregister(p)
        killer.cancel()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// „10.03.1“ → [10, 3, 1]; text za číslami sa zahodí.
    static func versionNumbers(_ text: String) -> [Int] {
        var numbers: [Int] = []
        for part in text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false) {
            let digits = part.prefix { $0.isNumber }
            guard let n = Int(digits) else { break }
            numbers.append(n)
            if digits.count != part.count { break }
        }
        return numbers
    }

    /// Je verzia `a` nižšia ako `b`? (chýbajúce čísla sa berú ako nuly; prázdna = neznáma = nižšia)
    static func versionLess(_ a: [Int], _ b: [Int]) -> Bool {
        if a.isEmpty { return true }
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x < y }
        }
        return false
    }

    private static let versionLock = NSLock()
    private static var versionCache: [String: [Int]] = [:]

    /// Verzia programu z `--version`, raz za beh (podľa cesty a času zmeny); [] keď sa nedá zistiť. Neúspešné zisťovanie sa
    /// nezapamätá (skúsi sa znova) a zámok sa počas behu programu nedrží.
    static func toolVersion(_ tool: String, environment: [String: String]? = nil) -> [Int] {
        let mtime = ((try? FileManager.default.attributesOfItem(atPath: tool)[.modificationDate]) as? Date)?.timeIntervalSince1970 ?? 0
        let key = tool + "|\(mtime)"
        versionLock.lock()
        let known = versionCache[key]
        versionLock.unlock()
        if let known { return known }
        var found: [Int] = []
        if let result = try? run(tool, ["--version"], environment: environment, timeout: 60) {
            let line = result.output.split(separator: "\n").first.map(String.init) ?? ""
            // qpdf: „qpdf version 11.9.0“, gs: „10.04.0“.
            let token = line.split(separator: " ").last(where: { $0.first?.isNumber == true }).map(String.init) ?? line
            found = versionNumbers(token)
        }
        if !found.isEmpty {
            versionLock.lock(); versionCache[key] = found; versionLock.unlock()
        }
        return found
    }

    static func newDocument(pages: [PDFPage]) -> PDFDocument {
        let document = PDFDocument()
        for page in pages {
            document.insert((page.copy() as? PDFPage) ?? page, at: document.pageCount)
        }
        return document
    }

    // MARK: Rozdeliť na strany

    /// Nad toľko strán sa pred rozdelením pýta (vznikne toľko súborov).
    static let splitConfirmPages = 200
    static func needsSplitConfirm(count: Int) -> Bool { count > splitConfirmPages }

    enum SpaceState { case ok, warn, refuse }

    /// refuse: voľného miesta je menej než dvojnásobok originálu (pevná poistka); warn: v najhoršom prípade (počet strán ×
    /// veľkosť originálu, lebo spoločné zdroje sa kopírujú do každej strany) by miesta nebolo, ale zvyčajne stačí.
    static func splitSpaceState(size: Int64, count: Int, free: Int64) -> SpaceState {
        if free < 2 * size { return .refuse }
        return Int64(count) * size > free ? .warn : .ok
    }

    /// Voľné miesto na disku (test ho môže nahradiť).
    static var freeSpace: (String) -> Int64? = { folder in RemoteFree.usableFree(at: folder) }

    private static func fmt(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
    /// Veľkosť súboru; odkaz sa nasleduje (veľkosť cieľa, nie odkazu).
    static func fileSize(_ path: String) -> Int64 {
        var info = stat()
        return stat(path, &info) == 0 ? Int64(info.st_size) : 0
    }

    static func checkSplitSpace(_ path: String, count: Int, folder: String) throws {
        let size = fileSize(path)
        guard let free = freeSpace(folder) else { return }
        if splitSpaceState(size: size, count: count, free: free) == .refuse {
            throw Failure(message: L("Na disku nie je dosť voľného miesta na rozdelenie „\((path as NSString).lastPathComponent)“ (treba aspoň \(fmt(2 * size)), voľné je \(fmt(free)))."))
        }
    }

    /// Riadky pre potvrdenie rozdelenia: veľa strán, alebo v najhoršom prípade nedostatok miesta (rozdelenie sa tým nezakáže).
    static func splitWarnings(_ paths: [String]) -> [String] {
        var lines: [String] = []
        for path in paths {
            let count = PDFDocument(url: URL(fileURLWithPath: path))?.pageCount ?? 0
            if needsSplitConfirm(count: count) {
                lines.append(L("„\((path as NSString).lastPathComponent)“ má \(count) strán. Rozdelením vznikne toľko súborov."))
            }
            if let free = freeSpace(folder(of: path)), splitSpaceState(size: fileSize(path), count: count, free: free) == .warn {
                lines.append(L("Rozdelenie môže zabrať až ~\(fmt(Int64(count) * fileSize(path))), voľných je \(fmt(free))."))
            }
        }
        return lines
    }

    /// Každá strana do súboru „zmluva 01.pdf“ v novom priečinku „zmluva – strany“ (pri obsadenom mene „… 2“).
    /// Vráti vytvorené priečinky.
    static func split(_ paths: [String]) throws -> [String] {
        let fm = FileManager.default
        var made: [String] = []
        for path in paths {
            try QuickWork.checkCancelled()
            let document = try openReadable(path)
            let count = document.pageCount
            guard count > 0 else { throw Failure(message: L("„\((path as NSString).lastPathComponent)“ nemá žiadne strany.")) }
            let parent = folder(of: path), name = base(of: path)
            try checkSplitSpace(path, count: count, folder: parent)
            // Priečinok vznikne cez mkdir, ktoré nikdy nepoužije existujúci (ani podstrčený odkaz); práva dostane na konci.
            var target = ""
            for n in 1...1000 {
                let candidate = (parent as NSString).appendingPathComponent(n == 1 ? name + " – " + L("strany") : name + " – " + L("strany") + " \(n)")
                if mkdir(candidate, 0o700) == 0 { target = candidate; break }
                if errno != EEXIST { throw Failure(message: L("Priečinok sa nepodarilo vytvoriť.") + "\n\n" + String(cString: strerror(errno))) }
            }
            guard !target.isEmpty else { throw Failure(message: L("Priečinok sa nepodarilo vytvoriť.")) }
            let width = max(2, String(count).count)
            do {
                for index in 0..<count {
                    guard let page = document.page(at: index) else { continue }
                    let number = String(repeating: "0", count: width - String(index + 1).count) + String(index + 1)
                    _ = try save(newDocument(pages: [page]), folder: target, base: name + " " + number, like: path)
                }
                matchMode(of: path, to: target, directory: true)
            } catch {
                try? fm.removeItem(atPath: target)   // polovičný priečinok sa nenechá
                throw error
            }
            made.append(target)
        }
        return made
    }

    // MARK: Vybrať strany

    /// Vybrané strany do nového PDF „zmluva (strany 1-3).pdf“. Rozsahy sa overia pre všetky súbory skôr,
    /// než sa čokoľvek zapíše.
    static func extract(_ paths: [String], pages text: String) throws -> [String] {
        var jobs: [(String, PDFDocument, [Int])] = []
        for path in paths {
            try QuickWork.checkCancelled()
            let document = try openReadable(path)
            do {
                jobs.append((path, document, try parsePages(text, count: document.pageCount)))
            } catch {
                throw Failure(message: quoted((path as NSString).lastPathComponent) + ": " + error.localizedDescription)
            }
        }
        let label = pagesLabel(text)
        return try jobs.map { path, document, indexes in
            let chosen = indexes.compactMap { document.page(at: $0) }
            return try save(newDocument(pages: chosen), folder: folder(of: path), base: base(of: path) + " (" + L("strany") + " \(label))", like: path)
        }
    }

    // MARK: Otočiť

    /// Otočí všetky strany (text prázdny) alebo vybrané o 90, 180 alebo 270 ° v smere hodín → „zmluva (otočené).pdf“.
    static func rotate(_ paths: [String], degrees: Int, pages text: String) throws -> [String] {
        guard [90, 180, 270].contains(degrees) else { throw Failure(message: L("Uhol môže byť 90, 180 alebo 270 °.")) }
        var jobs: [(String, PDFDocument, [Int])] = []
        for path in paths {
            try QuickWork.checkCancelled()
            let document = try openReadable(path)
            let all = Array(0..<document.pageCount)
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                jobs.append((path, document, all))
            } else {
                do {
                    jobs.append((path, document, try parsePages(text, count: document.pageCount)))
                } catch {
                    throw Failure(message: quoted((path as NSString).lastPathComponent) + ": " + error.localizedDescription)
                }
            }
        }
        return try jobs.map { path, document, indexes in
            let chosen = Set(indexes)
            let copy = newDocument(pages: (0..<document.pageCount).compactMap { document.page(at: $0) })
            for index in chosen {
                if let page = copy.page(at: index) { page.rotation = (page.rotation + degrees) % 360 }
            }
            return try save(copy, folder: folder(of: path), base: base(of: path) + " (" + L("otočené") + ")", like: path)
        }
    }

    // MARK: Zamknúť a odomknúť

    /// Nový riadok alebo NUL v hesle sa odmietne (rovnako ako v okne pre Linux a Windows, kde by sa v súbore
    /// s argumentmi pre qpdf zmenil na ďalšie argumenty).
    static func checkPassword(_ password: String) throws {
        if password.contains(where: { $0 == "\n" || $0 == "\r" || $0 == "\0" }) {
            throw Failure(message: L("Heslo nesmie obsahovať nový riadok."))
        }
    }

    /// qpdf z Homebrew, MacPorts alebo /usr/local. RSYNCCOMMANDER_QPDF ho prebije (testy).
    static func qpdf() -> String? {
        let fm = FileManager.default
        if let forced = ProcessInfo.processInfo.environment["RSYNCCOMMANDER_QPDF"] {
            return fm.isExecutableFile(atPath: forced) ? forced : nil
        }
        if let own = ToolPaths.custom("qpdf") { return own }   // vlastná cesta z Pomocných nástrojov
        return ["/opt/homebrew/bin/qpdf", "/usr/local/bin/qpdf", "/opt/local/bin/qpdf"].first { fm.isExecutableFile(atPath: $0) }
    }

    /// Poznámka do okna zamknutia, keď qpdf chýba: PDFKit vie len RC4 128-bit.
    static var weakEncryptionNote: String? {
        qpdf() == nil ? L("Bez programu qpdf sa PDF zamkne slabším šifrovaním (RC4 128-bit). Silné šifrovanie AES-256 dostanete po inštalácii qpdf: brew install qpdf") : nil
    }

    static func lock(_ paths: [String], password: String) throws -> [String] {
        guard !password.isEmpty else { throw Failure(message: L("Heslo nesmie byť prázdne.")) }
        try checkPassword(password)
        let tool = qpdf()
        // Od qpdf 11.7 sú heslá pomenované voľby (smú začínať „-“); staršie ich berú ako pozície, tam také heslo nejde.
        let named = tool.map { !versionLess(toolVersion($0), [11, 7]) } ?? false
        if tool != nil, !named, password.hasPrefix("-") {
            throw Failure(message: L("Heslo nesmie začínať pomlčkou: táto verzia qpdf to nevie. Zvoľte iné heslo alebo aktualizujte qpdf (treba 11.7)."))
        }
        var jobs: [(String, PDFDocument)] = []
        for path in paths {
            try QuickWork.checkCancelled()
            let document = try open(path)
            if document.isEncrypted {
                throw Failure(message: L("„\((path as NSString).lastPathComponent)“ je už zamknuté heslom."))
            }
            jobs.append((path, document))
        }
        return try jobs.map { path, document in
            let label = base(of: path) + " (" + L("zamknuté") + ")"
            guard let tool else {
                return try save(document, folder: folder(of: path), base: label, like: path,
                                options: [.userPasswordOption: password, .ownerPasswordOption: password])
            }
            let parent = folder(of: path)
            let work = try makeWork(in: parent)
            defer { try? FileManager.default.removeItem(atPath: work) }
            // Heslo ide len v súbore s argumentmi (0600) v súkromnom priečinku; cesty idú ako obyčajné argumenty.
            let lines = named ? ["--encrypt", "--user-password=" + password, "--owner-password=" + password, "--bits=256", "--"]
                              : ["--encrypt", password, password, "256", "--"]
            // Súbor s heslom nie je vedľa PDF (synchronizovaný či sieťový priečinok), ale v súkromnom priečinku v systémovom /tmp.
            let secretDir = try makeSecretDir()
            defer { try? FileManager.default.removeItem(atPath: secretDir) }
            let argfile = (secretDir as NSString).appendingPathComponent("args.txt")
            guard FileManager.default.createFile(atPath: argfile, contents: Data((lines.joined(separator: "\n") + "\n").utf8),
                                                 attributes: [.posixPermissions: 0o600]) else {
                throw Failure(message: L("PDF sa nepodarilo zapísať do „\(parent)“."))
            }
            let result = (work as NSString).appendingPathComponent("result.pdf")
            let done = try run(tool, ["@" + argfile, path, result], cwd: work, timeout: 600)
            guard done.status == 0 || done.status == 3, FileManager.default.fileExists(atPath: result) else {
                let detail = done.output.replacingOccurrences(of: password, with: "***").trimmingCharacters(in: .whitespacesAndNewlines)
                throw Failure(message: L("PDF sa nepodarilo zapísať do „\(parent)“.") + (detail.isEmpty ? "" : "\n\n" + String(detail.suffix(400))))
            }
            matchMode(of: path, to: result)
            return try QuickActions.placeFree(result, folder: parent, base: label, ext: "pdf")
        }
    }

    /// Odomknutie známym heslom → „zmluva (odomknuté).pdf“ bez hesla.
    static func unlock(_ paths: [String], password: String) throws -> [String] {
        try checkPassword(password)
        var jobs: [(String, PDFDocument)] = []
        for path in paths {
            try QuickWork.checkCancelled()
            let document = try open(path)
            let name = (path as NSString).lastPathComponent
            guard document.isEncrypted else { throw Failure(message: L("„\(name)“ nie je zamknuté heslom.")) }
            if document.isLocked, !document.unlock(withPassword: password) {
                throw Failure(message: L("„\(name)“: heslo nesedí."))
            }
            jobs.append((path, document))
        }
        return try jobs.map { path, document in
            // PDFKit by dokument s heslom zapísal znova zamknutý: strany sa preto prenesú do nového dokumentu.
            let fresh = newDocument(pages: (0..<document.pageCount).compactMap { document.page(at: $0) })
            return try save(fresh, folder: folder(of: path), base: base(of: path) + " (" + L("odomknuté") + ")", like: path)
        }
    }

    // MARK: Zmenšiť (Ghostscript)

    /// gs z Homebrew, MacPorts alebo /usr/local. RSYNCCOMMANDER_GS ho prebije (testy).
    static func ghostscript() -> String? {
        let fm = FileManager.default
        if let forced = ProcessInfo.processInfo.environment["RSYNCCOMMANDER_GS"] {
            return fm.isExecutableFile(atPath: forced) ? forced : nil
        }
        if let own = ToolPaths.custom("gs") { return own }   // vlastná cesta z Pomocných nástrojov
        return ["/opt/homebrew/bin/gs", "/usr/local/bin/gs", "/opt/local/bin/gs", "/usr/bin/gs"].first { fm.isExecutableFile(atPath: $0) }
    }

    static let ghostscriptMissing = L("Na zmenšenie PDF treba Ghostscript. Nainštalujete ho príkazom:\n\nbrew install ghostscript")

    /// Prostredie pre gs bez všetkých GS_* (GS_OPTIONS, GS_LIB, GS_DEVICE, GS_FONTPATH… by zmenili jeho správanie).
    static func ghostscriptEnvironment() -> [String: String] {
        ProcessInfo.processInfo.environment.filter { !$0.key.uppercased().hasPrefix("GS_") }
    }

    /// Staré Ghostscripty majú známe diery v -dSAFER; pod 10.03.1 sa nepracuje.
    static let ghostscriptMinimum = [10, 3, 1]
    static func checkGhostscriptVersion(_ tool: String) throws {
        let version = toolVersion(tool, environment: ghostscriptEnvironment())
        // Podpísaný manifest vydania môže minimum len zvýšiť, a len s block=true (inak je to len upozornenie v Pomocných nástrojoch).
        let minimum = ToolMinimums.blockingMinimum(toolName: "Ghostscript", builtin: ghostscriptMinimum)
        if versionLess(version, minimum) {
            let shown = version.isEmpty ? "?" : version.map(String.init).joined(separator: ".")
            if minimum == ghostscriptMinimum {
                throw Failure(message: L("Ghostscript \(shown) je príliš starý (treba 10.03.1 alebo novší). Aktualizujte ho."))
            }
            throw Failure(message: L("Ghostscript \(shown) je príliš starý (treba \(minimum.map(String.init).joined(separator: ".")) alebo novší). Aktualizujte ho."))
        }
    }

    /// Do Ghostscriptu ide len súbor, ktorý je naozaj PDF: `%PDF-` hneď na začiatku. Súbor začínajúci `%!` je PostScript
    /// (alebo polyglot PostScript + PDF), ktorý by gs vykonal ako program.
    static func checkHeader(_ path: String) throws {
        let name = (path as NSString).lastPathComponent
        guard let handle = FileHandle(forReadingAtPath: path) else {
            throw Failure(message: L("„\(name)“ sa nedá otvoriť ako PDF."))
        }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: 1024)) ?? Data()
        if head.starts(with: Array("%!".utf8)) || !head.starts(with: Array("%PDF-".utf8)) {
            throw Failure(message: quoted(name) + ": " + L("Súbor nie je PDF."))
        }
    }

    /// Zmenší PDF → „zmluva (zmenšené).pdf“. Keď výsledok nie je menší, nevznikne nič a ohlási sa to.
    /// gs beží v súkromnom pracovnom priečinku a s krátkymi menami (source.pdf → result.pdf): meno priečinka s „%“
    /// sa tak nevezme za formát výstupu.
    static func compress(_ paths: [String], quality: Quality) throws -> [String] {
        guard let tool = ghostscript() else { throw Failure(message: ghostscriptMissing) }
        try checkGhostscriptVersion(tool)
        let fm = FileManager.default
        var made: [String] = []
        for path in paths {
            try QuickWork.checkCancelled()
            let name = (path as NSString).lastPathComponent
            try checkHeader(path)
            _ = try openReadable(path)
            let parent = folder(of: path)
            let originalSize = fileSize(path)
            if let free = freeSpace(parent), free < 2 * originalSize {
                throw Failure(message: L("Na disku nie je dosť voľného miesta na zmenšenie „\(name)“ (treba aspoň \(fmt(2 * originalSize)), voľné je \(fmt(free)))."))
            }
            let work = try makeWork(in: parent)
            defer { try? fm.removeItem(atPath: work) }
            let source = (work as NSString).appendingPathComponent("source.pdf")
            let result = (work as NSString).appendingPathComponent("result.pdf")
            try copyContent(from: path, to: source)   // obsah (nie odkaz); hlavička sa overuje na kópii, ktorú číta gs
            try checkHeader(source)
            let done = try run(tool, ["-q", "-dNOPAUSE", "-dBATCH", "-dSAFER", "-sDEVICE=pdfwrite", "-dCompatibilityLevel=1.5",
                                      "-dPDFSETTINGS=" + quality.setting, "-dDetectDuplicateImages=true", "-sOutputFile=result.pdf", "-f", "source.pdf"],
                               cwd: work, environment: ghostscriptEnvironment(), timeout: 600)   // zaseknutý gs sa po 10 minútach ukončí
            let after = (try? fm.attributesOfItem(atPath: result)[.size] as? Int) ?? 0
            guard done.status == 0, after > 0 else {
                let detail = done.output.trimmingCharacters(in: .whitespacesAndNewlines)
                throw Failure(message: L("„\(name)“ sa nepodarilo zmenšiť (Ghostscript).") + (detail.isEmpty ? "" : "\n\n" + String(detail.prefix(400))))
            }
            let before = Int(fileSize(source))
            guard after < before else {
                throw Failure(message: L("„\(name)“ sa nezmenšilo (\(before) → \(after) bajtov), PDF je už optimalizované. Skúste menšiu kvalitu."))
            }
            matchMode(of: path, to: result)
            made.append(try QuickActions.placeFree(result, folder: parent, base: base(of: path) + " (" + L("zmenšené") + ")", ext: "pdf"))
        }
        return made
    }

    // MARK: Okná s voľbami

    private static func field(secure: Bool, width: CGFloat = 260) -> NSTextField {
        let f: NSTextField = secure ? NSSecureTextField() : NSTextField()
        f.widthAnchor.constraint(equalToConstant: width).isActive = true
        f.heightAnchor.constraint(equalToConstant: 24).isActive = true   // inak mriežka prvé z dvoch polí stlačí
        return f
    }

    /// Samotest a --dialog-snapshots: hotové okno sa namiesto otvorenia odovzdá sem.
    nonisolated(unsafe) static var previewAlert: ((NSAlert) -> Void)?

    private static func present(_ alert: NSAlert, window: NSWindow?, focus: NSView?, _ done: @escaping (NSApplication.ModalResponse) -> Void) {
        alert.sizeAccessory()
        alert.layout()
        alert.window.initialFirstResponder = focus
        if let previewAlert { previewAlert(alert); return }
        if let window { alert.beginKeyedSheet(for: window, completionHandler: done) } else { done(alert.runKeyed()) }
    }

    /// Pred rozdelením veľkého PDF sa používateľ pýta (vznikne veľa súborov).
    static func askSplit(lines: [String], window: NSWindow?, completion: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = L("Rozdeliť na strany")
        alert.informativeText = lines.joined(separator: "\n") + "\n\n" + L("Pokračovať?")
        alert.addButton(withTitle: L("Rozdeliť na strany"))
        alert.addButton(withTitle: L("Zrušiť"))
        present(alert, window: window, focus: nil) { response in
            if response == .alertFirstButtonReturn { completion() }
        }
    }

    /// Okno „Vybrať strany“: čo zadá používateľ, sa overí až pri práci (chyba sa ukáže v bežnom okne).
    static func askPages(count: Int, window: NSWindow?, completion: @escaping (String) -> Void) {
        let alert = NSAlert()
        alert.messageText = count > 1 ? L("Vybrať strany z PDF (\(count))") : L("Vybrať strany z PDF")
        alert.informativeText = L("Napíšte strany, napríklad 1-3,7. Nové PDF vznikne vedľa originálu, originál ostane.")
        alert.addButton(withTitle: L("Vybrať strany"))
        alert.addButton(withTitle: L("Zrušiť"))
        let pages = NSTextField.singleLine("", width: 260)   // pole priamo v okne musí mať rozmer, inak ho NSAlert neukáže
        pages.placeholderString = "1-3,7"
        alert.accessoryView = pages
        present(alert, window: window, focus: pages) { response in
            if response == .alertFirstButtonReturn { completion(pages.stringValue) }
        }
    }

    static let rotations: [(title: String, degrees: Int)] = [(L("o 90 ° doprava"), 90), (L("o 180 °"), 180), (L("o 90 ° doľava"), 270)]

    static func askRotate(count: Int, window: NSWindow?, completion: @escaping (Int, String) -> Void) {
        let alert = NSAlert()
        alert.messageText = count > 1 ? L("Otočiť strany PDF (\(count))") : L("Otočiť strany PDF")
        alert.informativeText = L("Nové PDF vznikne vedľa originálu, originál ostane. Prázdne pole znamená všetky strany.")
        alert.addButton(withTitle: L("Otočiť"))
        alert.addButton(withTitle: L("Zrušiť"))
        let angle = NSPopUpButton()
        for r in rotations { angle.addItem(withTitle: r.title) }
        let pages = field(secure: false)
        pages.placeholderString = L("všetky, alebo napríklad 2,4-6")
        let grid = NSGridView(views: [[NSTextField(labelWithString: L("Otočiť:")), angle], [NSTextField(labelWithString: L("Strany:")), pages]])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        grid.frame = NSRect(x: 0, y: 0, width: 360, height: grid.fittingSize.height)
        alert.accessoryView = grid
        present(alert, window: window, focus: pages) { response in
            if response == .alertFirstButtonReturn { completion(rotations[max(0, angle.indexOfSelectedItem)].degrees, pages.stringValue) }
        }
    }

    /// Heslo: pri zamykaní sa pýta dvakrát (aby sa nezamklo preklepom); polia sú maskované.
    static func askPassword(count: Int, confirm: Bool, window: NSWindow?, completion: @escaping (String) -> Void) {
        let alert = NSAlert()
        if confirm {
            alert.messageText = count > 1 ? L("Zamknúť PDF heslom (\(count))") : L("Zamknúť PDF heslom")
            alert.informativeText = L("Heslo sa bude pýtať pri otvorení. Keď ho zabudnete, PDF sa nedá otvoriť. Nové PDF vznikne vedľa originálu.")
                + (weakEncryptionNote.map { "\n\n" + $0 } ?? "")
        } else {
            alert.messageText = count > 1 ? L("Odomknúť PDF (\(count))") : L("Odomknúť PDF")
            alert.informativeText = L("Zadajte aktuálne heslo. Nové PDF bez hesla vznikne vedľa originálu.")
        }
        alert.addButton(withTitle: confirm ? L("Zamknúť") : L("Odomknúť"))
        alert.addButton(withTitle: L("Zrušiť"))
        let first = field(secure: true), second = field(secure: true)
        var rows: [[NSView]] = [[NSTextField(labelWithString: L("Heslo:")), first]]
        if confirm { rows.append([NSTextField(labelWithString: L("Znova:")), second]) }
        let grid = NSGridView(views: rows)
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        grid.frame = NSRect(x: 0, y: 0, width: 360, height: grid.fittingSize.height)
        alert.accessoryView = grid
        present(alert, window: window, focus: first) { response in
            guard response == .alertFirstButtonReturn else { return }
            if confirm, first.stringValue != second.stringValue || first.stringValue.isEmpty {
                let warn = NSAlert()
                warn.messageText = L("Heslá sa nezhodujú alebo sú prázdne.")
                _ = warn.runKeyed()
                return
            }
            completion(first.stringValue)
        }
    }
}
#endif
