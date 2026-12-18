#if canImport(AppKit)
import AppKit
import PDFKit

/// Rýchle akcie nad PDF (podmenu PDF): rozdeliť na strany, vybrať strany, otočiť, zmenšiť, zamknúť, odomknúť.
/// Všetko okrem zmenšenia robí PDFKit (žiadny externý program); zmenšenie volá Ghostscript, ak ho používateľ
/// nainštaloval (appka ho nepribaľuje). Originál sa nikdy neprepíše: výsledok vzniká vedľa neho s príponou
/// v mene („zmluva (strany 1-3).pdf“) a pri obsadenom mene dostane číslo. Hesla idú len cez PDFKit, nikdy cez príkazový riadok.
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

    /// Zapíše dokument do skrytého súboru vedľa a hotový ho presunie na voľné meno (nič neprepíše).
    static func save(_ document: PDFDocument, folder: String, base: String,
                     options: [PDFDocumentWriteOption: Any]? = nil) throws -> String {
        let temp = (folder as NSString).appendingPathComponent(".rsc-pack-" + UUID().uuidString.prefix(8) + ".pdf")
        defer { try? FileManager.default.removeItem(atPath: temp) }
        guard document.write(to: URL(fileURLWithPath: temp), withOptions: options) else {
            throw Failure(message: L("PDF sa nepodarilo zapísať do „\(folder)“."))
        }
        return try QuickActions.placeFree(temp, folder: folder, base: base, ext: "pdf")
    }

    static func newDocument(pages: [PDFPage]) -> PDFDocument {
        let document = PDFDocument()
        for page in pages {
            document.insert((page.copy() as? PDFPage) ?? page, at: document.pageCount)
        }
        return document
    }

    // MARK: Rozdeliť na strany

    /// Každá strana do súboru „zmluva 01.pdf“ v novom priečinku „zmluva – strany“ (pri obsadenom mene „… 2“).
    /// Vráti vytvorené priečinky.
    static func split(_ paths: [String]) throws -> [String] {
        let fm = FileManager.default
        var made: [String] = []
        for path in paths {
            let document = try openReadable(path)
            let count = document.pageCount
            guard count > 0 else { throw Failure(message: L("„\((path as NSString).lastPathComponent)“ nemá žiadne strany.")) }
            let parent = folder(of: path), name = base(of: path)
            // Priečinok vznikne cez mkdir, ktoré nikdy nepoužije existujúci (ani podstrčený odkaz).
            var target = ""
            for n in 1...1000 {
                let candidate = (parent as NSString).appendingPathComponent(n == 1 ? name + " – " + L("strany") : name + " – " + L("strany") + " \(n)")
                if mkdir(candidate, 0o755) == 0 { target = candidate; break }
                if errno != EEXIST { throw Failure(message: L("Priečinok sa nepodarilo vytvoriť.") + "\n\n" + String(cString: strerror(errno))) }
            }
            guard !target.isEmpty else { throw Failure(message: L("Priečinok sa nepodarilo vytvoriť.")) }
            let width = max(2, String(count).count)
            do {
                for index in 0..<count {
                    guard let page = document.page(at: index) else { continue }
                    let number = String(repeating: "0", count: width - String(index + 1).count) + String(index + 1)
                    _ = try save(newDocument(pages: [page]), folder: target, base: name + " " + number)
                }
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
            let document = try openReadable(path)
            do {
                jobs.append((path, document, try parsePages(text, count: document.pageCount)))
            } catch {
                throw Failure(message: "„\((path as NSString).lastPathComponent)“: " + error.localizedDescription)
            }
        }
        let label = pagesLabel(text)
        return try jobs.map { path, document, indexes in
            let chosen = indexes.compactMap { document.page(at: $0) }
            return try save(newDocument(pages: chosen), folder: folder(of: path), base: base(of: path) + " (" + L("strany") + " \(label))")
        }
    }

    // MARK: Otočiť

    /// Otočí všetky strany (text prázdny) alebo vybrané o 90, 180 alebo 270 ° v smere hodín → „zmluva (otočené).pdf“.
    static func rotate(_ paths: [String], degrees: Int, pages text: String) throws -> [String] {
        guard [90, 180, 270].contains(degrees) else { throw Failure(message: L("Uhol môže byť 90, 180 alebo 270 °.")) }
        var jobs: [(String, PDFDocument, [Int])] = []
        for path in paths {
            let document = try openReadable(path)
            let all = Array(0..<document.pageCount)
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                jobs.append((path, document, all))
            } else {
                do {
                    jobs.append((path, document, try parsePages(text, count: document.pageCount)))
                } catch {
                    throw Failure(message: "„\((path as NSString).lastPathComponent)“: " + error.localizedDescription)
                }
            }
        }
        return try jobs.map { path, document, indexes in
            let chosen = Set(indexes)
            let copy = newDocument(pages: (0..<document.pageCount).compactMap { document.page(at: $0) })
            for index in chosen {
                if let page = copy.page(at: index) { page.rotation = (page.rotation + degrees) % 360 }
            }
            return try save(copy, folder: folder(of: path), base: base(of: path) + " (" + L("otočené") + ")")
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

    static func lock(_ paths: [String], password: String) throws -> [String] {
        guard !password.isEmpty else { throw Failure(message: L("Heslo nesmie byť prázdne.")) }
        try checkPassword(password)
        var jobs: [(String, PDFDocument)] = []
        for path in paths {
            let document = try open(path)
            if document.isEncrypted {
                throw Failure(message: L("„\((path as NSString).lastPathComponent)“ je už zamknuté heslom."))
            }
            jobs.append((path, document))
        }
        return try jobs.map { path, document in
            try save(document, folder: folder(of: path), base: base(of: path) + " (" + L("zamknuté") + ")",
                     options: [.userPasswordOption: password, .ownerPasswordOption: password])
        }
    }

    /// Odomknutie známym heslom → „zmluva (odomknuté).pdf“ bez hesla.
    static func unlock(_ paths: [String], password: String) throws -> [String] {
        try checkPassword(password)
        var jobs: [(String, PDFDocument)] = []
        for path in paths {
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
            return try save(fresh, folder: folder(of: path), base: base(of: path) + " (" + L("odomknuté") + ")")
        }
    }

    // MARK: Zmenšiť (Ghostscript)

    /// gs z Homebrew, MacPorts alebo /usr/local. RSYNCCOMMANDER_GS ho prebije (testy).
    static func ghostscript() -> String? {
        let fm = FileManager.default
        if let forced = ProcessInfo.processInfo.environment["RSYNCCOMMANDER_GS"] {
            return fm.isExecutableFile(atPath: forced) ? forced : nil
        }
        return ["/opt/homebrew/bin/gs", "/usr/local/bin/gs", "/opt/local/bin/gs", "/usr/bin/gs"].first { fm.isExecutableFile(atPath: $0) }
    }

    static let ghostscriptMissing = L("Na zmenšenie PDF treba Ghostscript. Nainštalujete ho príkazom:\n\nbrew install ghostscript")

    /// Zmenší PDF → „zmluva (zmenšené).pdf“. Keď výsledok nie je menší, nevznikne nič a ohlási sa to.
    static func compress(_ paths: [String], quality: Quality) throws -> [String] {
        guard let tool = ghostscript() else { throw Failure(message: ghostscriptMissing) }
        let fm = FileManager.default
        var made: [String] = []
        for path in paths {
            let name = (path as NSString).lastPathComponent
            _ = try openReadable(path)
            let parent = folder(of: path)
            let temp = (parent as NSString).appendingPathComponent(".rsc-pack-" + UUID().uuidString.prefix(8) + ".pdf")
            defer { try? fm.removeItem(atPath: temp) }
            let p = Process()
            // Cesta je vždy absolútna (začína „/“), takže ju gs nevezme za prepínač.
            p.setExact(tool: tool, arguments: ["-q", "-dNOPAUSE", "-dBATCH", "-dSAFER", "-sDEVICE=pdfwrite",
                                               "-dCompatibilityLevel=1.5", "-dPDFSETTINGS=" + quality.setting,
                                               "-dDetectDuplicateImages=true", "-sOutputFile=" + temp, "-f", path])
            let output = Pipe()
            p.standardOutput = output
            p.standardError = output
            p.standardInput = FileHandle.nullDevice
            try p.run()
            // Zaseknutý gs sa po pol hodine ukončí.
            let timeout = DispatchWorkItem { if p.isRunning { p.terminate() } }
            DispatchQueue.global().asyncAfter(deadline: .now() + 1800, execute: timeout)
            let data = output.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            timeout.cancel()
            let after = (try? fm.attributesOfItem(atPath: temp)[.size] as? Int) ?? 0
            guard p.terminationStatus == 0, after > 0 else {
                let detail = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                throw Failure(message: L("„\(name)“ sa nepodarilo zmenšiť (Ghostscript).") + (detail.isEmpty ? "" : "\n\n" + String(detail.prefix(400))))
            }
            let before = (try? fm.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
            guard after < before else {
                throw Failure(message: L("„\(name)“ sa nezmenšilo (\(before) → \(after) bajtov), PDF je už optimalizované. Skúste menšiu kvalitu."))
            }
            made.append(try QuickActions.placeFree(temp, folder: parent, base: base(of: path) + " (" + L("zmenšené") + ")", ext: "pdf"))
        }
        return made
    }

    // MARK: Okná s voľbami

    private static func field(secure: Bool, width: CGFloat = 260) -> NSTextField {
        let f: NSTextField = secure ? NSSecureTextField() : NSTextField()
        f.widthAnchor.constraint(equalToConstant: width).isActive = true
        return f
    }

    private static func present(_ alert: NSAlert, window: NSWindow?, focus: NSView?, _ done: @escaping (NSApplication.ModalResponse) -> Void) {
        alert.layout()
        alert.window.initialFirstResponder = focus
        if let window { alert.beginKeyedSheet(for: window, completionHandler: done) } else { done(alert.runKeyed()) }
    }

    /// Okno „Vybrať strany“: čo zadá používateľ, sa overí až pri práci (chyba sa ukáže v bežnom okne).
    static func askPages(count: Int, window: NSWindow?, completion: @escaping (String) -> Void) {
        let alert = NSAlert()
        alert.messageText = count > 1 ? L("Vybrať strany z PDF (\(count))") : L("Vybrať strany z PDF")
        alert.informativeText = L("Napíšte strany, napríklad 1-3,7. Nové PDF vznikne vedľa originálu, originál ostane.")
        alert.addButton(withTitle: L("Vybrať strany"))
        alert.addButton(withTitle: L("Zrušiť"))
        let pages = field(secure: false)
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
