#if canImport(AppKit)
import AppKit
import ImageIO
import PDFKit
import UniformTypeIdentifiers
import Vision

/// Rýchle akcie nad obrázkami ako vo Finderi: konverzia formátu, otočenie, spojenie do PDF.
/// Konverziu a otočenie robí systémový `sips`, spojenie do PDF PDFKit, dokumenty (docx, xlsx, pptx, odt…)
/// prevedie do PDF LibreOffice bez okna. Výsledky idú vedľa originálu.
enum QuickActions {
    enum Format: String, CaseIterable {
        case jpeg, png, heic, tiff, pdf

        var title: String {
            switch self {
            case .jpeg: return "JPEG"
            case .png: return "PNG"
            case .heic: return "HEIC"
            case .tiff: return "TIFF"
            case .pdf: return "PDF"
            }
        }

        var fileExtension: String {
            switch self {
            case .jpeg: return "jpg"
            case .tiff: return "tiff"
            default: return rawValue
            }
        }
    }

    enum Rotation: Int {
        case left = 270, right = 90
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func isImage(_ path: String) -> Bool {
        let ext = (path as NSString).pathExtension
        guard !ext.isEmpty, let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .image)
    }

    static func isPDF(_ path: String) -> Bool {
        (path as NSString).pathExtension.lowercased() == "pdf"
    }

    /// Dokumenty, ktoré prevedie do PDF LibreOffice (rovnaké ako v okne pre Linux a Windows).
    static let officeExtensions: Set<String> = ["doc", "docx", "odt", "rtf", "txt", "xls", "xlsx", "ods", "csv",
                                                "ppt", "pptx", "odp"]

    static func isOffice(_ path: String) -> Bool {
        officeExtensions.contains((path as NSString).pathExtension.lowercased())
    }

    /// soffice z LibreOffice: v /Applications, ~/Applications alebo kdekoľvek, kde ho systém pozná
    /// (podľa identifikátora aplikácie). Premenná RSYNCCOMMANDER_SOFFICE ho prebije (testy).
    static func officeTool() -> String? {
        let fm = FileManager.default
        if let forced = ProcessInfo.processInfo.environment["RSYNCCOMMANDER_SOFFICE"] {
            return fm.isExecutableFile(atPath: forced) ? forced : nil
        }
        if let own = ToolPaths.custom("soffice") { return own }   // vlastná cesta z Pomocných nástrojov
        var apps = ["/Applications/LibreOffice.app", NSHomeDirectory() + "/Applications/LibreOffice.app"]
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "org.libreoffice.script") {
            apps.append(url.path)
        }
        return apps.map { $0 + "/Contents/MacOS/soffice" }.first { fm.isExecutableFile(atPath: $0) }
    }

    /// Prvý užitočný riadok výstupu LibreOffice (pred chybou vypisuje varovania).
    static func officeDetail(_ output: String) -> String {
        let lines = output.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let useful = lines.filter { !$0.lowercased().hasPrefix("warning") && !$0.lowercased().hasPrefix("javaldx") }
        return String((useful.first ?? lines.first ?? "").prefix(200))
    }

    /// Nastavenia vlastného profilu LibreOffice pre prevod: dokument nesmie nič sťahovať zo siete (obrázky,
    /// prepojené súbory či tabuľky z webu by prezradili autorovi, že a odkiaľ ste ho otvorili), aktualizovať
    /// prepojenia ani spúšťať makrá. Výsledné PDF použije kópie, ktoré sú uložené v dokumente.
    static let officeLockdown = """
<?xml version="1.0" encoding="UTF-8"?>
<oor:items xmlns:oor="http://openoffice.org/2001/registry" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
<item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="BlockUntrustedRefererLinks" oor:op="fuse"><value>true</value></prop></item>
<item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="DisableMacrosExecution" oor:op="fuse"><value>true</value></prop></item>
<item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="MacroSecurityLevel" oor:op="fuse"><value>3</value></prop></item>
<item oor:path="/org.openoffice.Office.Writer/Content/Update"><prop oor:name="Link" oor:op="fuse"><value>2</value></prop></item>
<item oor:path="/org.openoffice.Office.Calc/Content/Update"><prop oor:name="Link" oor:op="fuse"><value>1</value></prop></item>
</oor:items>
"""

    static func lockDownOffice(profile: String) throws {
        let user = (profile as NSString).appendingPathComponent("user")
        try FileManager.default.createDirectory(atPath: user, withIntermediateDirectories: true)
        try Data(officeLockdown.utf8).write(to: URL(fileURLWithPath: (user as NSString).appendingPathComponent("registrymodifications.xcu")))
    }

    /// Najdlhší čas prevodu jedného dokumentu v sekundách (test ho skráti).
    nonisolated(unsafe) static var officeTimeout: TimeInterval = 300

    /// Súbor je celé PDF: začína „%PDF-“ a v poslednom kilobajte je „%%EOF“ (ako pdf_file_complete v okne Qt).
    static func isCompletePDF(_ path: String) -> Bool {
        guard let file = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? file.close() }
        guard let head = try? file.read(upToCount: 5), head == Data("%PDF-".utf8), let size = try? file.seekToEnd() else { return false }
        try? file.seek(toOffset: size > 1024 ? size - 1024 : 0)
        guard let tail = try? file.readToEnd() else { return false }
        return tail.range(of: Data("%%EOF".utf8)) != nil
    }

    /// Prevedie dokument do PDF v `folder`. Dokument sa skopíruje pod jednoduchým menom a LibreOffice dostane
    /// vlastný profil – inak by sa pri otvorenom LibreOffice príkaz potichu pripojil k nemu a nič nevytvoril.
    static func officeToPDF(_ path: String, folder: String, tool: String) throws -> String {
        let fm = FileManager.default
        let name = (path as NSString).lastPathComponent
        let job = (folder as NSString).appendingPathComponent("doc-" + UUID().uuidString.prefix(8))
        try fm.createDirectory(atPath: job, withIntermediateDirectories: true)
        let source = (job as NSString).appendingPathComponent("document." + (path as NSString).pathExtension.lowercased())
        try PDFTools.copyContent(from: path, to: source)   // obsah, nie odkaz (relatívny odkaz by v pracovnom priečinku visel)
        let profileFolder = (folder as NSString).appendingPathComponent("profile")
        do {
            try lockDownOffice(profile: profileFolder)
        } catch {
            // Bez zapísaného zámku (makrá vypnuté, bez aktualizácie odkazov) sa cudzí dokument nekonvertuje.
            try? fm.removeItem(atPath: job)
            throw Failure(message: L("„\(name)“ sa nepodarilo previesť do PDF (LibreOffice).") + " " + error.localizedDescription)
        }
        let profile = URL(fileURLWithPath: profileFolder).absoluteString
        let p = Process()
        p.setExact(tool: tool, arguments: ["-env:UserInstallation=" + profile, "--headless", "--norestore", "--nologo",
                                           "--convert-to", "pdf", "--outdir", job, source])
        let output = Pipe()
        p.standardOutput = output
        p.standardError = output
        p.standardInput = FileHandle.nullDevice
        try p.run()
        QuickWork.register(p)
        // Zaseknutý LibreOffice (napr. okno s otázkou) sa po 5 minútach ukončí.
        let timedOut = LockedFlag()
        let timeout = DispatchWorkItem { if p.isRunning { timedOut.set(); p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + officeTimeout, execute: timeout)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        QuickWork.unregister(p)
        timeout.cancel()
        let made = (job as NSString).appendingPathComponent("document.pdf")
        // Zrušený, vypršaný, signálom zabitý či s chybou skončený LibreOffice mohol nechať rozpísané PDF: nikdy sa nepoužije.
        if QuickWork.current?.isCancelled == true || timedOut.isSet || p.terminationReason == .uncaughtSignal
            || ![0, 81].contains(p.terminationStatus) {   // 81 = LibreOffice žiada reštart (nový profil); rozhodne úplnosť PDF
            try? fm.removeItem(atPath: made)
            try QuickWork.checkCancelled()
            let detail = timedOut.isSet ? L("Trvalo to viac ako 5 minút.") : officeDetail(String(decoding: data, as: UTF8.self))
            throw Failure(message: L("„\(name)“ sa nepodarilo previesť do PDF (LibreOffice).") + (detail.isEmpty ? "" : " " + detail))
        }
        guard isCompletePDF(made) else {
            try? fm.removeItem(atPath: made)
            let detail = officeDetail(String(decoding: data, as: UTF8.self))
            throw Failure(message: L("„\(name)“ sa nepodarilo previesť do PDF (LibreOffice).") + (detail.isEmpty ? "" : " " + detail))
        }
        return made
    }

    /// Voľná cesta v priečinku: „meno.ext“, inak „meno 2.ext“, „meno 3.ext“… ako Finder. Obsadené je aj meno
    /// mŕtveho odkazu (fileExists by ho prešiel a zápis by išiel tam, kam odkaz mieri).
    static func freePath(folder: String, base: String, ext: String) -> String {
        let fm = FileManager.default
        var candidate = (folder as NSString).appendingPathComponent(base + "." + ext)
        var n = 2
        while (try? fm.attributesOfItem(atPath: candidate)) != nil {
            candidate = (folder as NSString).appendingPathComponent("\(base) \(n).\(ext)")
            n += 1
        }
        return candidate
    }

    // MARK: Rozpoznať text (OCR na tomto počítači, framework Vision – nič sa neodosiela)

    struct OCRFailure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Text z obrázka alebo PDF; každý súbor dostane vedľa seba „meno.txt“. Vráti vytvorené súbory.
    static func recognizeText(_ paths: [String]) throws -> [String] {
        var made: [String] = []
        var empty: [String] = []
        for path in paths {
            try QuickWork.checkCancelled()
            let text = try ocrText(path).trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (path as NSString).lastPathComponent
            if text.isEmpty {
                empty.append(name)
                continue
            }
            let target = freePath(folder: (path as NSString).deletingLastPathComponent,
                                  base: (name as NSString).deletingPathExtension, ext: "txt")
            try Data((text + "\n").utf8).write(to: URL(fileURLWithPath: target), options: .withoutOverwriting)
            made.append(target)
        }
        if made.isEmpty, !empty.isEmpty {
            throw OCRFailure(message: L("V súboroch sa nenašiel žiadny text: \(empty.prefix(5).joined(separator: ", "))"))
        }
        return made
    }

    static func ocrText(_ path: String) throws -> String {
        try documentPages(path).joined(separator: "\n\n")
    }

    /// Text po stranách: PDF strana po strane (strana, ktorá už text má, sa nečíta znova; sken sa vykreslí a rozpozná Vision), obrázok
    /// ako jedna „strana“. Používa to rozpoznanie textu aj preklad dokumentu. `limits` (preklad) obmedzí veľkosť súboru, počet strán
    /// a celý čas a odmietne PDF zamknuté heslom; `cancelled` sa pýta pred každou stranou.
    static func documentPages(_ path: String, limits: Bool = false, cancelled: () -> Bool = { false }) throws -> [String] {
        let url = URL(fileURLWithPath: path)
        let name = (path as NSString).lastPathComponent
        if limits {
            let size = ((try? FileManager.default.attributesOfItem(atPath: path)[.size]) as? NSNumber)?.int64Value ?? 0
            if size > (isPDF(path) ? Translate.maxPDFBytes : Translate.maxImageBytes) {
                throw OCRFailure(message: isPDF(path) ? L("PDF je príliš veľké.") : L("Obrázok je príliš veľký."))
            }
        }
        if isPDF(path) {
            guard let document = PDFDocument(url: url) else {
                throw OCRFailure(message: L("„\(name)“ sa nedá otvoriť."))
            }
            if limits {
                if document.isLocked { throw OCRFailure(message: L("„\(name)“ je zamknuté heslom. Najprv ho odomknite (PDF → Odomknúť…).")) }
                if document.pageCount > Translate.maxPages { throw OCRFailure(message: L("PDF má priveľa strán (najviac \(Translate.maxPages)).")) }
            }
            let deadline = Date().addingTimeInterval(Translate.ocrTotalSeconds)
            var pages: [String] = []
            var total = 0
            for index in 0..<document.pageCount {
                if cancelled() { throw OCRFailure(message: L("Zrušené.")) }
                if limits, Date() > deadline { throw OCRFailure(message: L("Rozpoznanie textu trvalo príliš dlho.")) }
                guard let page = document.page(at: index) else {
                    if limits { pages.append("") }
                    continue
                }
                // Strana, ktorá už text má (nie je to sken), sa nečíta znova.
                let readPage: () throws -> String? = {
                    if let existing = page.string, existing.trimmingCharacters(in: .whitespacesAndNewlines).count > 20 { return existing }
                    let bounds = page.bounds(for: .mediaBox)
                    let scale = min(3, 2400 / max(bounds.width, bounds.height, 1))
                    let image = page.thumbnail(of: NSSize(width: bounds.width * scale, height: bounds.height * scale), for: .mediaBox)
                    guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
                    return try recognize(cgImage, orientation: .up)
                }
                // Jedna strana (PDFKit, Vision) sa nedá prerušiť: pri prekladu beží bokom a čaká sa najviac pageSeconds (a do konca
                // celkového času); zrušenie alebo čas skončí prácu hneď, výsledok neskoro dobehnutej strany sa zahodí.
                let read: String?
                if limits {
                    let remaining = max(1, deadline.timeIntervalSinceNow)
                    let unsafeRead = UncheckedBox(readPage)
                    read = try bounded(seconds: min(Translate.ocrPageSeconds, remaining), cancelled: cancelled) { try unsafeRead.value() }
                } else {
                    read = try readPage()
                }
                guard let text = read else {
                    if limits { pages.append("") }
                    continue
                }
                total += text.utf8.count
                if limits, total > Translate.maxTextBytes { throw OCRFailure(message: L("Text dokumentu je príliš dlhý.")) }
                pages.append(text)
            }
            return pages
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw OCRFailure(message: L("„\(name)“ sa nedá otvoriť ako obrázok."))
        }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        if limits {   // rozmery každého obrazu (viacstránkový TIFF, HEIC, GIF) z hlavičky, ešte pred dekódovaním: kompresná bomba by zaplnila pamäť
            let count = CGImageSourceGetCount(source)
            var total = 0.0
            if count < 1 || count > 64 { throw OCRFailure(message: L("„\(name)“ sa nedá otvoriť ako obrázok.")) }
            for index in 0..<count {
                let info = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
                let width = (info?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
                let height = (info?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
                total += width * height
                if width <= 0 || height <= 0 || width * height > Double(Translate.maxImagePixels) || total > Double(Translate.maxImagePixels) * 4 {
                    throw OCRFailure(message: L("Obrázok má priveľa bodov (najviac \(Translate.maxImagePixels / 1_000_000) miliónov)."))
                }
            }
        }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw OCRFailure(message: L("„\(name)“ sa nedá otvoriť ako obrázok."))
        }
        let raw = (properties?[kCGImagePropertyOrientation] as? UInt32) ?? 1
        return [try recognize(image, orientation: CGImagePropertyOrientation(rawValue: raw) ?? .up)]
    }

    /// Neprenosná hodnota (PDFKit/Vision objekty nie sú Sendable) odovzdaná do jednej úlohy na pozadí.
    private struct UncheckedBox<Value>: @unchecked Sendable { let value: Value; init(_ value: Value) { self.value = value } }

    private final class BoundedResult<Value>: @unchecked Sendable {
        let lock = NSLock()
        var result: Result<Value, Error>?
    }

    /// Spustí `work` bokom a čaká najviac `seconds`; `cancelled` sa pýta každých 0,2 s. Zrušenie alebo čas = chyba hneď (práca, ktorú
    /// nemožno prerušiť, dobehne sama a jej výsledok sa zahodí). `cancelled` musí byť bezpečné z iného vlákna (ShredTask.isCancelled je pod zámkom).
    static func bounded<Value>(seconds: TimeInterval, cancelled: () -> Bool, _ work: @escaping @Sendable () throws -> Value) throws -> Value {
        let box = BoundedResult<Value>()
        let finished = DispatchSemaphore(value: 0)
        DispatchQueue.global(qos: .userInitiated).async {
            let outcome = Result { try work() }
            box.lock.lock(); box.result = outcome; box.lock.unlock()
            finished.signal()
        }
        let end = Date().addingTimeInterval(seconds)
        while finished.wait(timeout: .now() + 0.2) == .timedOut {
            if cancelled() { throw OCRFailure(message: L("Zrušené.")) }
            if Date() > end { throw OCRFailure(message: L("Rozpoznanie textu trvalo príliš dlho.")) }
        }
        box.lock.lock(); defer { box.lock.unlock() }
        return try box.result!.get()
    }

    static func recognize(_ image: CGImage, orientation: CGImagePropertyOrientation) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        try VNImageRequestHandler(cgImage: image, orientation: orientation).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    private static func sips(_ arguments: [String]) throws {
        let p = Process()
        p.setExact(tool: sipsTool, arguments: arguments)
        let errors = Pipe()
        p.standardOutput = FileHandle.nullDevice
        p.standardError = errors
        try p.run()
        QuickWork.register(p)
        let data = errors.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        QuickWork.unregister(p)
        try QuickWork.checkCancelled()
        guard p.terminationStatus == 0, p.terminationReason != .uncaughtSignal else {
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure(message: text.isEmpty ? L("sips skončil s chybou \(p.terminationStatus)") : text)
        }
    }

    /// Nástroj na prevod obrázkov; test ho nahradí falošným.
    nonisolated(unsafe) static var sipsTool = "/usr/bin/sips"

    /// Voľby konverzie z okna „Konvertovať obrázok“. Posledné sa pamätajú.
    struct ConvertOptions: Equatable {
        var format: Format = .jpeg
        /// 1–100; platí pre JPEG a HEIC.
        var quality: Int = 85
        /// Dlhšia strana v pixeloch; nil = pôvodná veľkosť. Menšie obrázky sa nezväčšujú.
        var maxSide: Int? = nil

        static let sizes: [Int?] = [nil, 3000, 1600, 800]

        var usesQuality: Bool { format == .jpeg || format == .heic }

        static var saved: ConvertOptions {
            get {
                let d = UserDefaults.standard
                var o = ConvertOptions()
                if let f = d.string(forKey: "convertFormat").flatMap(Format.init(rawValue:)) { o.format = f }
                let q = d.integer(forKey: "convertQuality")
                if (1...100).contains(q) { o.quality = q }
                let m = d.integer(forKey: "convertMaxSide")
                o.maxSide = m > 0 ? m : nil
                return o
            }
            set {
                let d = UserDefaults.standard
                d.set(newValue.format.rawValue, forKey: "convertFormat")
                d.set(newValue.quality, forKey: "convertQuality")
                d.set(newValue.maxSide ?? 0, forKey: "convertMaxSide")
            }
        }
    }

    /// Rozmery obrázka v pixeloch bez načítania celých dát.
    static func pixelSize(_ path: String) -> (Int, Int)? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int, let h = props[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return (w, h)
    }

    static func convert(_ paths: [String], to format: Format) throws -> [String] {
        try convert(paths, ConvertOptions(format: format, quality: 0, maxSide: nil))
    }

    /// Každý súbor prevedie podľa volieb; vráti cesty nových súborov. Kvalita 0 = predvolená v sips.
    static func convert(_ paths: [String], _ options: ConvertOptions) throws -> [String] {
        var made: [String] = []
        for path in paths {
            try QuickWork.checkCancelled()
            let folder = (path as NSString).deletingLastPathComponent
            let base = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            var args = ["-s", "format", options.format.rawValue]
            if options.usesQuality && options.quality > 0 {
                args += ["-s", "formatOptions", String(min(100, options.quality))]
            }
            // sips píše do súkromného priečinka vedľa; zabitý či zlyhaný sips tak nenechá rozpísaný cieľ. Hotový súbor
            // dostane voľné meno bez prepisovania.
            // Originál sa otvorí raz: obsah aj práva sú z toho istého súboru, aj keď ho niekto počas prevodu vymení.
            func failure(_ reason: String? = nil) -> Failure {
                Failure(message: L("„\((path as NSString).lastPathComponent)“ sa nepodarilo previesť.") + (reason.map { "\n\n" + $0 } ?? ""))
            }
            var source = stat()
            guard let input = openRegular(AT_FDCWD, URL(fileURLWithPath: path).resolvingSymlinksInPath().path, &source) else {
                throw failure(String(cString: strerror(errno)))
            }
            defer { close(input) }
            let work = try PDFTools.makeWork(in: folder)
            defer { try? FileManager.default.removeItem(atPath: work) }
            let temp = (work as NSString).appendingPathComponent("result." + options.format.fileExtension)
            // Prípona ostáva: podľa nej sips spozná niektoré formáty.
            let ext = (path as NSString).pathExtension
            let copy = (work as NSString).appendingPathComponent(ext.isEmpty ? "source" : "source." + ext)
            guard copyData(input, toNew: copy, in: AT_FDCWD) else { throw failure(String(cString: strerror(errno))) }
            if let side = options.maxSide, let (w, h) = pixelSize(copy), max(w, h) > side {
                args += ["-Z", String(side)]
            }
            try sips(args + [copy, "--out", temp])
            var info = stat()
            guard lstat(temp, &info) == 0, info.st_size > 0 else {
                throw Failure(message: L("„\((path as NSString).lastPathComponent)“ sa nepodarilo previesť."))
            }
            try QuickWork.checkCancelled()
            guard limitPermissions(of: temp, to: source, from: input) else {
                throw Failure(message: L("„\((path as NSString).lastPathComponent)“ sa nepodarilo previesť."))
            }
            do {
                made.append(try placeFree(temp, folder: folder, base: base, ext: options.format.fileExtension))
            } catch {
                // „deny delete“ by nedovolil zmazať ani pracovný priečinok.
                let fd = open(temp, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
                if fd >= 0 { clearACL(fd); close(fd) }
                throw error
            }
        }
        return made
    }

    /// Prevedený súbor nesmie byť prístupnejší než originál (súkromná fotka ostane súkromná): práva nanajvýš ako on
    /// a jeho ACL, keď niečo zakazuje. Mení sa cez popisovač; `made` leží v našom pracovnom priečinku. false = nepodarilo sa, súbor sa nesmie zverejniť.
    private static func limitPermissions(of made: String, to original: stat, from source: Int32) -> Bool {
        let fd = open(made, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return false }
        var limit = original
        limit.st_mode |= 0o600   // nový súbor je náš
        guard applyMode(fd, original: limit, made: info.st_mode, sameOwner: false) else { return false }
        errno = 0
        guard let acl = acl_get_fd_np(source, ACL_TYPE_EXTENDED) else { return noACL() && clearACL(fd) }
        defer { acl_free(UnsafeMutableRawPointer(acl)) }
        guard aclHasEntries(acl, denyOnly: true) else { return clearACL(fd) }
        return carryACL(from: source, to: fd, sameOwner: original.st_uid == info.st_uid)
    }

    /// Okno ako „Konvertovať obrázok“ vo Finderi: formát, kvalita, veľkosť.
    static func askOptions(count: Int, window: NSWindow?, completion: @escaping (ConvertOptions) -> Void) {
        var options = ConvertOptions.saved
        let alert = NSAlert()
        alert.messageText = count > 1 ? L("Konvertovať obrázky (\(count))") : L("Konvertovať obrázok")
        alert.informativeText = L("Nové súbory vzniknú vedľa originálov, originály ostanú.")
        alert.addButton(withTitle: L("Konvertovať"))
        alert.addButton(withTitle: L("Zrušiť"))

        let format = NSPopUpButton()
        for f in Format.allCases { format.addItem(withTitle: f.title) }
        format.selectItem(at: Format.allCases.firstIndex(of: options.format) ?? 0)

        let slider = NSSlider(value: Double(options.quality), minValue: 10, maxValue: 100, target: nil, action: nil)
        slider.numberOfTickMarks = 10
        slider.allowsTickMarkValuesOnly = false
        slider.widthAnchor.constraint(equalToConstant: 180).isActive = true
        let value = NSTextField(labelWithString: "")
        value.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let hint = NSTextField(labelWithString: "")
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor

        let size = NSPopUpButton()
        for side in ConvertOptions.sizes {
            size.addItem(withTitle: side.map { L("Najviac \($0) px na dlhšej strane") } ?? L("Pôvodná veľkosť"))
        }
        size.selectItem(at: ConvertOptions.sizes.firstIndex(of: options.maxSide) ?? 0)

        func refresh() {
            options.format = Format.allCases[max(0, format.indexOfSelectedItem)]
            options.quality = Int(slider.doubleValue.rounded())
            options.maxSide = ConvertOptions.sizes[max(0, size.indexOfSelectedItem)]
            value.stringValue = "\(options.quality) %"
            slider.isEnabled = options.usesQuality
            value.textColor = options.usesQuality ? .labelColor : .disabledControlTextColor
            hint.stringValue = !options.usesQuality ? L("Pri formáte \(options.format.title) sa kvalita nenastavuje (ukladá sa bez strát).")
                : options.quality >= 90 ? L("Vysoká kvalita, väčší súbor.")
                : options.quality >= 70 ? L("Bežná kvalita, rozdiel pri pozeraní takmer nevidno.")
                : L("Menší súbor, môže byť vidieť straty.")
        }
        let handler = ClosureTarget { refresh() }
        for control in [format, slider, size] as [NSControl] {
            control.target = handler
            control.action = #selector(ClosureTarget.fire)
        }
        refresh()

        let qualityRow = NSStackView(views: [slider, value])
        qualityRow.spacing = 8
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: L("Formát:")), format],
            [NSTextField(labelWithString: L("Kvalita:")), qualityRow],
            [NSGridCell.emptyContentView, hint],
            [NSTextField(labelWithString: L("Veľkosť:")), size],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.rowSpacing = 8
        grid.frame = NSRect(x: 0, y: 0, width: 400, height: grid.fittingSize.height)
        alert.accessoryView = grid

        func done(_ response: NSApplication.ModalResponse) {
            withExtendedLifetime(handler) {}
            guard response == .alertFirstButtonReturn else { return }
            ConvertOptions.saved = options
            completion(options)
        }
        if let window { alert.beginKeyedSheet(for: window, completionHandler: done) } else { done(alert.runKeyed()) }
    }

    /// Otočí obrázky na mieste, ako „Otočiť doľava/doprava“ vo Finderi.
    static func rotate(_ paths: [String], _ rotation: Rotation) throws {
        for path in paths {
            try QuickWork.checkCancelled()
            // Pracuje sa na kópii (práva, rozšírené atribúty a ACL sa prenesú) a hotová sa vymení za originál jedným
            // premenovaním: zabitý sips nikdy nepoškodí originál. Odkaz sa rozloží, aby sa vymenil cieľ, nie odkaz.
            let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            let folder = (real as NSString).deletingLastPathComponent
            // Výmena premenovaním by prešla aj pri súbore len na čítanie či zamknutom vo Finderi; ten sa meniť nesmie.
            guard access(real, W_OK) == 0 else {
                throw Failure(message: L("„\((path as NSString).lastPathComponent)“ sa nepodarilo previesť.") + "\n\n" + String(cString: strerror(errno)))
            }
            func failure() -> Failure {
                Failure(message: L("„\((path as NSString).lastPathComponent)“ sa nepodarilo previesť."))
            }
            // Priečinok aj pôvodný súbor sa otvoria pred zásahom: na zdieľanom disku môže niekto súbor medzitým vymeniť
            // za odkaz, a nič sa nesmie zapísať (ani zmeniť práva) cez takú cestu.
            let name = (real as NSString).lastPathComponent
            let parent = open(folder, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            guard parent >= 0 else { throw failure() }
            defer { close(parent) }
            var original = stat()
            guard let source = openRegular(parent, name, &original) else { throw failure() }
            defer { close(source) }
            // sips uloží len prvú stranu (snímku): viacstranový TIFF či animovaný GIF by o ostatné prišiel.
            if let images = CGImageSourceCreateWithURL(URL(fileURLWithPath: real) as CFURL, nil), CGImageSourceGetCount(images) > 1 {
                throw Failure(message: L("„\((path as NSString).lastPathComponent)“ má viac strán alebo snímok. Otočenie by zachovalo len prvú, preto ostal nezmenený."))
            }
            // Otáča sa vždy kópia v súkromnom priečinku: súbor v zdieľanom priečinku sa po mene znova neotvára a nič sa na
            // ňom nemení. („sips na mieste“ aj tak píše cez dočasný súbor a premenovanie, takže pevné odkazy ani cudzieho
            // vlastníka neudrží; v priečinku bez práva zápisu zlyhá a súbor ostane, ako bol.)
            let work = try PDFTools.makeWork(in: folder)
            defer { try? FileManager.default.removeItem(atPath: work) }
            let workFolder = openat(parent, (work as NSString).lastPathComponent, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard workFolder >= 0 else { throw failure() }
            defer { close(workFolder) }
            let copyName = "copy." + (real as NSString).pathExtension
            let copy = (work as NSString).appendingPathComponent(copyName)
            guard copyData(source, toNew: copyName, in: workFolder) else {
                throw Failure(message: failure().message + "\n\n" + String(cString: strerror(errno)))
            }
            try sips(["-r", String(rotation.rawValue), copy])
            var info = stat()
            guard let result = openRegular(workFolder, copyName, &info) else { throw failure() }
            defer { close(result) }
            guard info.st_size > 0 else { throw failure() }
            try QuickWork.checkCancelled()
            // sips kópiu nahradí novým súborom bez práv a rozšírených atribútov (napr. štítkov Findera).
            guard restoreMetadata(from: source, to: result, original: original, result: info) else { throw failure() }
            // Keď sa originál medzitým zmenil (synchronizácia, iný program), novší obsah sa neprepíše.
            var now = stat()
            guard fstatat(parent, name, &now, AT_SYMLINK_NOFOLLOW) == 0, now.st_dev == original.st_dev, now.st_ino == original.st_ino,
                  now.st_size == original.st_size, now.st_mtimespec.tv_sec == original.st_mtimespec.tv_sec,
                  now.st_mtimespec.tv_nsec == original.st_mtimespec.tv_nsec else { throw failure() }
            guard renameat(workFolder, copyName, parent, name) == 0 else {
                let problem = errno
                clearACL(result)   // „deny delete“ by nedovolil zmazať ani pracovný priečinok
                errno = problem
                throw Failure(message: L("Súbor sa nepodarilo uložiť do „\(folder)“.") + "\n\n" + String(cString: strerror(errno)))
            }
        }
    }

    /// Obyčajný súbor `name` v otvorenom priečinku; odkaz ani zvláštny súbor sa neotvorí.
    private static func openRegular(_ folder: Int32, _ name: String, _ info: inout stat) -> Int32? {
        let fd = openat(folder, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            close(fd)
            return nil
        }
        return fd
    }

    /// Obsah otvoreného súboru do nového súkromného súboru `name`; false = `errno` povie prečo.
    private static func copyData(_ source: Int32, toNew name: String, in folder: Int32) -> Bool {
        let target = openat(folder, name, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard target >= 0 else { return false }
        let copied = fcopyfile(source, target, nil, copyfile_flags_t(COPYFILE_DATA)) == 0
        let problem = errno
        close(target)
        errno = problem
        return copied
    }

    private static func aclHasEntries(_ acl: acl_t, denyOnly: Bool = false) -> Bool {
        var entry: acl_entry_t?
        var which = ACL_FIRST_ENTRY.rawValue
        while acl_get_entry(acl, which, &entry) == 0, let found = entry {
            var tag = ACL_UNDEFINED_TAG
            if !denyOnly || (acl_get_tag_type(found, &tag) == 0 && tag == ACL_EXTENDED_DENY) { return true }
            which = ACL_NEXT_ENTRY.rawValue
        }
        return false
    }

    /// `errno` po neúspešnom čítaní ACL: súbor žiadne nemá, alebo ich disk nepozná.
    private static func noACL() -> Bool { [ENOENT, ENOTSUP, EOPNOTSUPP].contains(errno) }

    /// Zruší všetky záznamy ACL; true aj keď žiadne neboli.
    @discardableResult
    static func clearACL(_ fd: Int32) -> Bool {
        errno = 0
        guard let made = acl_get_fd_np(fd, ACL_TYPE_EXTENDED) else { return noACL() }
        defer { acl_free(UnsafeMutableRawPointer(made)) }
        guard aclHasEntries(made) else { return true }
        guard let empty = acl_init(0) else { return false }
        defer { acl_free(UnsafeMutableRawPointer(empty)) }
        return acl_set_fd_np(fd, empty, ACL_TYPE_EXTENDED) == 0
    }

    /// ACL originálu na nový súbor; záznamy zdedené z priečinka, ktoré originál nemal, sa zrušia. Po cudzom vlastníkovi
    /// sa ACL neprenáša a zákaz sa potichu nezahodí. false = originál sa nesmie vymeniť.
    private static func carryACL(from source: Int32, to target: Int32, sameOwner: Bool) -> Bool {
        errno = 0
        let acl = acl_get_fd_np(source, ACL_TYPE_EXTENDED)
        if acl == nil, !noACL() { return false }
        defer { if let acl { acl_free(UnsafeMutableRawPointer(acl)) } }
        if let acl, aclHasEntries(acl) {
            if sameOwner { return acl_set_fd_np(target, acl, ACL_TYPE_EXTENDED) == 0 }
            if aclHasEntries(acl, denyOnly: true) { return false }
        }
        return clearACL(target)
    }

    /// Rozšírené atribúty, ACL, práva, príznaky a dátum vytvorenia – len cez popisovače. false = práva či ACL sa nedali
    /// preniesť, originál sa nesmie vymeniť.
    private static func restoreMetadata(from source: Int32, to target: Int32, original: stat, result: stat) -> Bool {
        let sameOwner = result.st_uid == original.st_uid
        _ = fcopyfile(source, target, nil, copyfile_flags_t(COPYFILE_XATTR))
        // Práva pred ACL: zákaz v ACL by ich nastavenie mohol zablokovať.
        guard applyMode(target, original: original, made: result.st_mode, sameOwner: sameOwner),
              carryACL(from: source, to: target, sameOwner: sameOwner) else { return false }
        var list = attrlist()
        list.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        list.commonattr = attrgroup_t(ATTR_CMN_CRTIME)
        var born = original.st_birthtimespec
        _ = fsetattrlist(target, &list, &born, MemoryLayout<timespec>.size, 0)
        _ = fchflags(target, original.st_flags & UInt32(UF_HIDDEN | UF_NODUMP))
        return true
    }

    /// Práva nového súboru: setuid a setgid nikdy; po cudzom vlastníkovi najviac prienik s tým, čo nový súbor má;
    /// v inej skupine dostane skupina len to, čo ostatní.
    static func keptMode(_ original: mode_t, made: mode_t, sameOwner: Bool, sameGroup: Bool) -> mode_t {
        var mode = original & 0o777
        if !sameOwner { mode &= made }
        if !sameGroup { mode &= 0o707 | ((mode & 0o007) << 3) }
        return mode
    }

    /// Nastavenie práv; test ho nahradí zlyhávajúcim.
    nonisolated(unsafe) static var setMode: (Int32, mode_t) -> Int32 = { fchmod($0, $1) }

    /// Skupina a práva cez popisovač. Rozhoduje skutočný výsledok, nie návratová hodnota: na disku bez práv (FAT,
    /// exFAT, niektoré sieťové) sa nastaviť nedajú, ale nový súbor má rovnaké ako originál, takže to nevadí.
    private static func applyMode(_ fd: Int32, original: stat, made: mode_t, sameOwner: Bool) -> Bool {
        var info = stat()
        guard fstat(fd, &info) == 0 else { return false }
        let sameGroup = info.st_gid == original.st_gid || fchown(fd, uid_t.max, original.st_gid) == 0
        let wanted = keptMode(original.st_mode, made: made, sameOwner: sameOwner, sameGroup: sameGroup)
        _ = setMode(fd, wanted)
        return fstat(fd, &info) == 0 && info.st_mode & 0o777 & ~wanted == 0
    }

    /// Formáty rýchlej akcie Zbaliť; ZIP je prvý, lebo ho rozbalí každý systém bez ďalších programov.
    enum PackFormat: CaseIterable {
        case zip, sevenZip, tarGz
        var title: String {
            switch self {
            case .zip: return "ZIP"
            case .sevenZip: return "7z"
            case .tarGz: return "tar.gz"
            }
        }
        var ext: String {
            switch self {
            case .zip: return "zip"
            case .sevenZip: return "7z"
            case .tarGz: return "tar.gz"
            }
        }
        var tarOptions: [String] {
            switch self {
            case .zip: return ["--format", "zip"]
            case .sevenZip: return ["--format", "7zip", "--options", "7zip:compression=lzma2"]
            case .tarGz: return ["-z", "--format", "pax"]
            }
        }
    }

    /// Zbalí súbory a priečinky do archívu vedľa nich ako „Komprimovať“ vo Finderi: jedna položka → „meno.zip“,
    /// viac → „Archív.zip“. Systémový tar (libarchive) zapíše mená v UTF-8 a odkazy ako odkazy; bez --no-mac-metadata
    /// by pridal súbory ._meno a rozšírené atribúty (aj adresu, odkiaľ bol súbor stiahnutý). Vlastník sa neukladá,
    /// aby archív neprezradil meno účtu. Archív vzniká v skrytom priečinku vedľa a až hotový dostane voľné meno
    /// bez prepisovania (podstrčený odkaz s rovnakým menom ho nepresmeruje).
    /// Pracovné priečinky .rsc-pack-* staršie ako deň: zvyšky balenia, ktoré prerušilo ukončenie appky.
    /// Len priečinky (nie odkazy) vlastnené týmto používateľom.
    static func sweepStaleWork(in folder: String) {
        let fm = FileManager.default
        guard let names = try? fm.contentsOfDirectory(atPath: folder) else { return }
        let limit = Date().addingTimeInterval(-86_400)
        for name in names where name.hasPrefix(".rsc-pack-") {
            let path = (folder as NSString).appendingPathComponent(name)
            guard let attributes = try? fm.attributesOfItem(atPath: path),
                  attributes[.type] as? FileAttributeType == .typeDirectory,
                  (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == getuid(),
                  let modified = attributes[.modificationDate] as? Date, modified < limit else { continue }
            try? fm.removeItem(atPath: path)
        }
    }

    static func pack(_ paths: [String], as format: PackFormat = .zip) throws -> String {
        guard let first = paths.first else { throw Failure(message: L("Nie je čo zbaliť.")) }
        let folder = (first as NSString).deletingLastPathComponent
        let names = paths.map { ($0 as NSString).lastPathComponent }
        let base = names.count == 1 ? names[0] : L("Archív")
        sweepStaleWork(in: folder)
        var template = Array(((folder as NSString).appendingPathComponent(".rsc-pack-XXXXXX")).utf8CString)
        guard let made = mkdtemp(&template) else {
            throw Failure(message: L("Archív \(format.title) sa nepodarilo vytvoriť.") + "\n\n" + String(cString: strerror(errno)))
        }
        let work = String(cString: made)
        defer { try? FileManager.default.removeItem(atPath: work) }
        let built = (work as NSString).appendingPathComponent("archive." + format.ext)
        let p = Process()
        // Meno začínajúce „@“ by bsdtar aj za „--“ bral ako archív, ktorého obsah má pribaliť, a „-C…“ ako
        // zmenu priečinka (zbalil by potom niečo iné než vybrané): dostanú „./“ a -s ho z mien v archíve odstráni.
        let operands = names.map { $0.hasPrefix("@") || $0.hasPrefix("-") ? "./" + $0 : $0 }
        p.setExact(tool: "/usr/bin/tar", arguments: ["-c"] + format.tarOptions
                   + ["--no-mac-metadata", "--uid", "0", "--gid", "0", "--uname", "", "--gname", "",
                      "-s", "|^\\./||", "-f", built, "-C", folder, "--"] + operands)
        let errors = Pipe()
        p.standardOutput = FileHandle.nullDevice
        p.standardError = errors
        try p.run()
        QuickWork.register(p)
        let data = errors.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        QuickWork.unregister(p)
        guard p.terminationStatus == 0 else {
            let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw Failure(message: L("Archív \(format.title) sa nepodarilo vytvoriť.") + (text.isEmpty ? "" : "\n\n" + text))
        }
        try QuickWork.checkCancelled()
        return try placeFree(built, folder: folder, base: base, ext: format.ext)
    }

    /// Presunie hotový súbor na voľné meno tak, aby nič neprepísal: keď sa meno medzitým obsadí, skúsi ďalšie.
    static func placeFree(_ source: String, folder: String, base: String, ext: String) throws -> String {
        for _ in 0..<100 {
            let target = freePath(folder: folder, base: base, ext: ext)
            if renamex_np(source, target, UInt32(RENAME_EXCL)) == 0 { return target }
            if errno == EEXIST { continue }
            // Disk bez RENAME_EXCL (niektoré sieťové a FAT): obyčajný presun, meno je overené tesne predtým.
            if errno == ENOTSUP || errno == EINVAL, rename(source, target) == 0 { return target }
            break
        }
        throw Failure(message: L("Súbor sa nepodarilo uložiť do „\(folder)“.") + "\n\n" + String(cString: strerror(errno)))
    }

    /// Spojí obrázky, PDF a dokumenty (v danom poradí) do jedného PDF pomenovaného po prvom súbore.
    static func makePDF(_ paths: [String]) throws -> String {
        guard let first = paths.first else { throw Failure(message: L("Nie je čo spojiť.")) }
        var sources = paths
        var work: String?
        defer { if let work { try? FileManager.default.removeItem(atPath: work) } }
        if paths.contains(where: isOffice) {
            let folder = (NSTemporaryDirectory() as NSString).appendingPathComponent("rsc-office-" + UUID().uuidString.prefix(8))
            work = folder
            // Word a Excel z Microsoft Office sa tu nepoužívajú: sú v sandboxe a pri každom prevode si pýtajú
            // prístup k priečinku (skúšané 2026-12-08: vlastný priečinok, ich kontajner aj spoločný priečinok Office).
            guard let tool = officeTool() else {
                throw Failure(message: L("Na prevod dokumentov do PDF treba LibreOffice. Stiahnete ho zo stránky libreoffice.org alebo nainštalujete príkazom:\n\nbrew install --cask libreoffice"))
            }
            sources = try paths.map { isOffice($0) ? try officeToPDF($0, folder: folder, tool: tool) : $0 }
            try QuickWork.checkCancelled()
        }
        let document = PDFDocument()
        for (path, original) in zip(sources, paths) {
            if isPDF(path) {
                guard let source = PDFDocument(url: URL(fileURLWithPath: path)) else {
                    throw Failure(message: L("„\((original as NSString).lastPathComponent)“ sa nedá otvoriť ako PDF."))
                }
                for i in 0..<source.pageCount {
                    if let page = source.page(at: i) { document.insert(page, at: document.pageCount) }
                }
            } else {
                guard let image = NSImage(contentsOfFile: path), let page = PDFPage(image: image) else {
                    throw Failure(message: L("„\((path as NSString).lastPathComponent)“ sa nedá otvoriť ako obrázok."))
                }
                document.insert(page, at: document.pageCount)
            }
        }
        let folder = (first as NSString).deletingLastPathComponent
        let base = ((first as NSString).lastPathComponent as NSString).deletingPathExtension
        // Zrušená akcia nič nezverejní; PDF vzniká v súkromnom priečinku a až hotové dostane voľné meno (bez prepisovania).
        try QuickWork.checkCancelled()
        let privateWork = try PDFTools.makeWork(in: folder)
        defer { try? FileManager.default.removeItem(atPath: privateWork) }
        let temp = (privateWork as NSString).appendingPathComponent("result.pdf")
        guard document.write(to: URL(fileURLWithPath: temp)) else {
            throw Failure(message: L("PDF sa nepodarilo zapísať do „\(folder)“."))
        }
        try QuickWork.checkCancelled()
        return try placeFree(temp, folder: folder, base: base, ext: "pdf")
    }
}
/// Príznak nastavený z iného vlákna (vypršanie časovača).
final class LockedFlag {
    private let lock = NSLock()
    private var value = false
    func set() { lock.lock(); value = true; lock.unlock() }
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
}
/// Cieľ pre akciu ovládacieho prvku, ktorý zavolá blok.
final class ClosureTarget: NSObject {
    private let block: () -> Void
    init(_ block: @escaping () -> Void) { self.block = block }
    @objc func fire() { block() }
}
#endif
