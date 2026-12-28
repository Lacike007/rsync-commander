// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit
import PDFKit

/// Čo sa dá poslať do televízora a ako: podľa prípony. Čisté funkcie, skúšané v --cast-selftest.
enum CastMedia {
    enum Kind { case video, audio, image, pdf, presentation, keynote }

    static let video: Set<String> = ["mp4", "m4v", "mkv", "mov", "avi", "webm", "mpg", "mpeg", "ts", "m2ts", "wmv", "flv", "3gp", "ogv"]
    static let audio: Set<String> = ["mp3", "m4a", "aac", "flac", "wav", "ogg", "opus", "oga", "wma", "aif", "aiff"]
    static let image: Set<String> = ["jpg", "jpeg", "png", "gif", "webp", "bmp"]
    static let presentation: Set<String> = ["ppt", "pptx", "pps", "ppsx", "odp"]

    static func kind(_ path: String) -> Kind? {
        let ext = (path as NSString).pathExtension.lowercased()
        if video.contains(ext) { return .video }
        if audio.contains(ext) { return .audio }
        if image.contains(ext) { return .image }
        if ext == "pdf" { return .pdf }
        if presentation.contains(ext) { return .presentation }
        if ext == "key" { return .keynote }
        return nil
    }

    /// Otvoriť na projektore smie len obyčajný súbor (nie odkaz) druhu, ktorý posielanie pozná; nikdy skript, program ani balík.
    static func openable(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFREG && kind(path) != nil
    }

    struct Gathered {
        var paths: [String] = []
        var skipped = 0
    }

    /// Označené položky: priečinok sa rozbalí o jednu úroveň (podľa názvu), nepodporované sa spočítajú.
    /// Odkazy a nepravidelné súbory sa preskočia (do televízora ide len to, čo používateľ vybral ako obyčajný súbor).
    static func gather(_ selected: [String]) -> Gathered {
        var result = Gathered()
        let fm = FileManager.default
        func add(_ path: String) {
            var info = stat()
            guard lstat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, kind(path) != nil else { result.skipped += 1; return }
            result.paths.append(path)
        }
        for path in selected {
            var isDir: ObjCBool = false
            var info = stat()
            if lstat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFDIR, fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue {
                let names = ((try? fm.contentsOfDirectory(atPath: path)) ?? []).filter { !$0.hasPrefix(".") }
                    .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
                for name in names {
                    let child = (path as NSString).appendingPathComponent(name)
                    var childInfo = stat()
                    if lstat(child, &childInfo) == 0, (childInfo.st_mode & S_IFMT) == S_IFDIR { continue }
                    add(child)
                }
            } else {
                add(path)
            }
        }
        return result
    }

    static func timeText(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "0:00" }
        let total = Int(seconds)
        return total >= 3600 ? String(format: "%d:%02d:%02d", total / 3600, total % 3600 / 60, total % 60)
                             : String(format: "%d:%02d", total / 60, total % 60)
    }
}

/// Jedna položka zoznamu na prehranie: cesta, ktorú dostane motor, a popis v okne.
struct CastItem {
    var path: String
    var label: String
    var slide = false
}

enum CastPrepare {
    struct Failure: Error { var message: String }

    /// PDF → JPEG 1920 px na šírku do súkromného priečinka; vráti cesty strán.
    static func renderSlides(pdf: String, into folder: String, prefix: String, cancelled: () -> Bool) throws -> [String] {
        guard let document = PDFDocument(url: URL(fileURLWithPath: pdf)) else {
            throw Failure(message: L("„\((pdf as NSString).lastPathComponent)“ sa nedá otvoriť ako PDF."))
        }
        if document.isLocked { throw Failure(message: L("„\((pdf as NSString).lastPathComponent)“ je zamknuté heslom.")) }
        let pages = min(document.pageCount, 300)
        var paths: [String] = []
        for i in 0..<pages {
            if cancelled() { throw Failure(message: "") }
            guard let page = document.page(at: i) else { continue }
            var box = page.bounds(for: .cropBox)
            if page.rotation % 180 != 0 { box = CGRect(x: 0, y: 0, width: box.height, height: box.width) }
            guard box.width > 1, box.height > 1 else { continue }
            let width = 1920
            // Obsah PDF určuje cudzí súbor: pomer sa obmedzí ešte ako Double (Int(1e300) by zhodilo appku).
            let ratio = (1920 * box.height / box.width).rounded()
            let height = ratio.isFinite ? Int(max(1, min(8000, ratio))) : 8000
            let thumb = page.thumbnail(of: NSSize(width: width, height: height), for: .cropBox)
            guard let cg = thumb.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { continue }
            context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let out = context.makeImage(),
                  let data = NSBitmapImageRep(cgImage: out).representation(using: .jpeg, properties: [.compressionFactor: 0.85]) else { continue }
            let path = (folder as NSString).appendingPathComponent(String(format: "%@-%04d.jpg", prefix, i + 1))
            try data.write(to: URL(fileURLWithPath: path), options: .atomic)
            paths.append(path)
        }
        if paths.isEmpty { throw Failure(message: L("„\((pdf as NSString).lastPathComponent)“ sa nedá otvoriť ako PDF.")) }
        return paths
    }

    /// Zdroje → zoznam položiek. Beží mimo hlavného vlákna; snímky idú do `folder` (0700, maže sa po skončení).
    static func items(from sources: [String], folder: String, cancelled: () -> Bool) throws -> [CastItem] {
        var items: [CastItem] = []
        let decks = sources.filter { [.pdf, .presentation, .keynote].contains(CastMedia.kind($0)) }.count
        var deck = 0
        for source in sources {
            let name = (source as NSString).lastPathComponent
            switch CastMedia.kind(source) {
            case .keynote:
                throw Failure(message: L("Prezentáciu z Keynote uložte ako PDF a pošlite PDF."))
            case .pdf, .presentation:
                deck += 1
                var pdf = source
                if CastMedia.kind(source) == .presentation {
                    guard let tool = QuickActions.officeTool() else {
                        throw Failure(message: L("Na prevod dokumentov do PDF treba LibreOffice. Stiahnete ho zo stránky libreoffice.org alebo nainštalujete príkazom:\n\nbrew install --cask libreoffice"))
                    }
                    let work = (folder as NSString).appendingPathComponent("office-\(deck)")
                    try FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                    pdf = try QuickActions.officeToPDF(source, folder: work, tool: tool)
                }
                let pages = try renderSlides(pdf: pdf, into: folder, prefix: "s\(deck)", cancelled: cancelled)
                for (i, page) in pages.enumerated() {
                    let label = L("Snímka \(i + 1)/\(pages.count)")
                    items.append(CastItem(path: page, label: decks > 1 ? name + " – " + label : label, slide: true))
                }
            default:
                items.append(CastItem(path: source, label: name))
            }
        }
        return items
    }
}

/// Okno s klávesmi: ovládanie z klávesnice, kým sa nepíše do textového poľa.
private final class CastKeyWindow: NSWindow {
    var keyHandler: ((NSEvent) -> Bool)?
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, !(firstResponder is NSText), keyHandler?(event) == true { return }
        super.sendEvent(event)
    }
}

/// Jeden pokus o poslanie: motor (podproces), okno so zariadeniami a potom ovládacie okno.
final class CastController: NSObject, NSWindowDelegate, NSTableViewDataSource, NSTableViewDelegate {
    static let shared = CastController()

    private var client: CastClient?
    private var tempFolder: String?
    private var preparing = false   // príprava snímkov beží: ďalšie Poslať (dvojklik) sa ignoruje
    private var engineErrored = false   // motor ohlásil chybu: nápoveda o firewalle ju nesmie prepísať
    private var activity: NSObjectProtocol?
    private var sources: [String] = []
    private var skipped = 0
    private var generation = 0

    // Okno zariadení
    private var deviceWindow: NSWindow?
    private var devices: [CastDevice] = []
    private let deviceTable = NSTableView()
    private let transcodeBox = NSButton(checkboxWithTitle: L("Previesť pre TV (ak súbor nejde prehrať)"), target: nil, action: nil)
    private let deviceNote = NSTextField(wrappingLabelWithString: "")
    private let sendButton = NSButton(title: L("Poslať"), target: nil, action: nil)
    private let refreshButton = NSButton(title: L("Obnoviť"), target: nil, action: nil)
    private var discovering = false
    private let mirrorButton = NSButton(title: L("Zrkadliť obrazovku…"), target: nil, action: nil)

    // Zrkadlenie obrazovky (AirPlay riadi macOS): vymeniteľné v teste, aby sa nič naozaj neotváralo
    private var mirrorWindow: NSWindow?
    private(set) var mirrorFile: String?
    var openSettings: () -> Void = {
        let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension")!
        if !NSWorkspace.shared.open(url) {
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/System Settings.app"), configuration: NSWorkspace.OpenConfiguration())
        }
    }
    var openFile: (String) -> Void = { NSWorkspace.shared.open(URL(fileURLWithPath: $0)) }
    var runInstructionSheet: (NSAlert) -> NSApplication.ModalResponse = { $0.runModal() }
    private(set) var mirrorInstructionText = ""

    // Ovládacie okno
    private var controlWindow: CastKeyWindow?
    private var items: [CastItem] = []
    private let titleLabel = NSTextField(labelWithString: "")
    private let timeLabel = NSTextField(labelWithString: "0:00 / 0:00")
    private let statusLabel = NSTextField(wrappingLabelWithString: "")
    private let positionSlider = NSSlider(value: 0, minValue: 0, maxValue: 1, target: nil, action: nil)
    private let volumeSlider = NSSlider(value: 50, minValue: 0, maxValue: 100, target: nil, action: nil)
    private let muteButton = NSButton(checkboxWithTitle: L("Stlmiť"), target: nil, action: nil)
    private let playlistTable = NSTableView()
    private var lastStatus = CastStatus()
    private var everPlayed = false
    private var firewallTimer: Timer?
    private var settingRow = false
    private var deviceName = ""

    var isActive: Bool { client != nil }

    // Háčiky pre --cast-selftest (bez motora na sieti a bez výberu myšou)
    func selftestOpen(client c: CastClient, sources list: [String]) {
        shutdown()
        sources = list
        wire(c)
        client = c
        showDeviceWindow()
    }
    func selftestAdd(_ device: CastDevice) { addDevice(device); deviceTable.selectRowIndexes([0], byExtendingSelection: false); updateDeviceButtons() }
    func selftestSend() { sendClicked() }
    func selftestMirror() { mirrorClicked() }
    func selftestMirrorOpen() { mirrorOpenClicked() }
    var selftestMirrorState: (hasButton: Bool, buttonTip: String, windowOpen: Bool, text: String) {
        (mirrorButton.superview != nil, mirrorButton.toolTip ?? "", mirrorWindow != nil, mirrorInstructionText)
    }
    var selftestState: (generation: Int, awake: Bool, hasControl: Bool, deviceColumns: Int, playlistColumns: Int, sendEnabled: Bool, temp: String?) {
        (generation, activity != nil, controlWindow != nil, deviceTable.tableColumns.count, playlistTable.tableColumns.count, sendButton.isEnabled, tempFolder)
    }

    // MARK: Začiatok

    /// Vstup z panela: cesty označených položiek v lokálnom priečinku.
    func begin(paths: [String], status: @escaping (String) -> Void = { _ in }) {
        // Priečinky sa prechádzajú mimo hlavného vlákna: disk, ktorý neodpovedá, okno nezastaví.
        FileWork.run("cast", abandon: true, { CastMedia.gather(paths) }, slow: {
            status(L("Načítavam…"))
        }, silent: {
            status(L("Disk neodpovedá"))
        }, done: { [weak self] gathered in
            self?.begin(gathered)
        })
    }

    private func begin(_ gathered: CastMedia.Gathered) {
        guard !gathered.paths.isEmpty else {
            alert(L("Nič z označeného sa nedá poslať do televízora. Vyberte videá, hudbu, obrázky, PDF alebo prezentáciu."))
            return
        }
        guard let command = CastClient.engineCommand() else {
            alert(TerminalCommand.script == nil ? L("Chýba súčasť aplikácie (rscc.py).")
                  : L("Chýba Python 3 – nainštalujte ho (brew install python alebo xcode-select --install) a skúste znova."))
            return
        }
        shutdown()
        sources = gathered.paths
        skipped = gathered.skipped
        let c = CastClient(executable: command.python, arguments: [command.script, "cast-serve"])
        wire(c)
        do { try c.launch() } catch {
            alert(L("Motor na posielanie do TV sa nepodarilo spustiť: ") + error.localizedDescription)
            return
        }
        client = c
        showDeviceWindow()
        startDiscovery()
    }

    private func wire(_ c: CastClient) {
        c.onDevice = { [weak self] device in self?.addDevice(device) }
        c.onDiscoverDone = { [weak self] in self?.discoverFinished() }
        c.onError = { [weak self] message in self?.engineError(message) }
        c.onStatus = { [weak self] status in self?.apply(status) }
        c.onExit = { [weak self, weak c] in
            guard let self, let c, c === self.client, !c.stopped else { return }
            self.statusLabel.stringValue = L("Spojenie s motorom na posielanie do TV sa skončilo.")
            self.deviceNote.stringValue = self.statusLabel.stringValue
            self.discovering = false
            self.updateDeviceButtons()
        }
    }

    private func alert(_ text: String) {
        let a = NSAlert()
        a.messageText = L("Poslať do TV alebo projektora")
        a.informativeText = text
        ModalQueue.run { a.runModal() }
    }

    // MARK: Okno zariadení

    private func showDeviceWindow() {
        devices = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 420), styleMask: [.titled, .closable],
                              backing: .buffered, defer: false)
        window.title = L("Poslať do TV alebo projektora")
        window.isReleasedWhenClosed = false
        window.delegate = self
        let name = NSTableColumn(identifier: .init("name")); name.title = L("Zariadenie"); name.width = 260
        let model = NSTableColumn(identifier: .init("model")); model.title = L("Model"); model.width = 150
        let kind = NSTableColumn(identifier: .init("kind")); kind.title = L("Typ"); kind.width = 90
        if deviceTable.tableColumns.isEmpty { for column in [name, model, kind] { deviceTable.addTableColumn(column) } }   // tabuľka je jedináčik: stĺpce sa pridajú raz
        deviceTable.dataSource = self
        deviceTable.delegate = self
        deviceTable.allowsEmptySelection = true
        deviceTable.target = self
        deviceTable.doubleAction = #selector(sendClicked)
        let scroll = NSScrollView()
        scroll.documentView = deviceTable
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true

        let summary = NSTextField(wrappingLabelWithString: L("Na televízor alebo projektor v tej istej sieti sa pošle \(sources.count) súborov.")
                                  + (skipped > 0 ? " " + L("Nepodporované súbory (\(skipped)) sa preskočili.") : ""))
        transcodeBox.state = .off
        deviceNote.textColor = .secondaryLabelColor
        deviceNote.font = .systemFont(ofSize: 11)
        deviceNote.stringValue = L("Hľadám zariadenia…")
        sendButton.target = self; sendButton.action = #selector(sendClicked); sendButton.keyEquivalent = "\r"
        refreshButton.target = self; refreshButton.action = #selector(refreshClicked)
        let cancel = NSButton(title: L("Zrušiť"), target: self, action: #selector(cancelDevices)); cancel.keyEquivalent = "\u{1b}"
        mirrorButton.target = self; mirrorButton.action = #selector(mirrorClicked)
        mirrorButton.toolTip = L("Projektor alebo TV s Miracastom (Windows) alebo AirPlay (Mac) – zrkadlí sa celá obrazovka")
        let buttons = NSStackView(views: [refreshButton, mirrorButton, NSView(), cancel, sendButton])
        buttons.orientation = .horizontal
        let stack = NSStackView(views: [summary, scroll, transcodeBox, deviceNote, buttons])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        for view in [scroll, buttons, summary, deviceNote] { view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true }
        window.contentView = stack
        window.setContentSize(NSSize(width: 520, height: 420))
        deviceWindow = window
        updateDeviceButtons()
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func startDiscovery() {
        devices = []
        deviceTable.reloadData()
        discovering = true
        deviceNote.stringValue = L("Hľadám zariadenia…")
        updateDeviceButtons()
        client?.discover()
    }

    private func addDevice(_ device: CastDevice) {
        guard deviceWindow != nil, !devices.contains(where: { $0.id == device.id }), devices.count < 100 else { return }
        devices.append(device)
        deviceTable.reloadData()
        if deviceTable.selectedRow < 0 {
            let last = UserDefaults.standard.string(forKey: "castLastDeviceID")
            if let row = devices.firstIndex(where: { $0.id == last }) { deviceTable.selectRowIndexes([row], byExtendingSelection: false) }
            else if devices.count == 1 { deviceTable.selectRowIndexes([0], byExtendingSelection: false) }
        }
        updateDeviceButtons()
    }

    private func discoverFinished() {
        discovering = false
        if devices.isEmpty {
            deviceNote.stringValue = L("Nenašlo sa nič. Počítač a televízor musia byť v tej istej sieti a firewall musí povoliť prichádzajúce spojenia. Podporované sú televízory a projektory s DLNA a Chromecast; AirPlay nájdete v Ovládacom centre macOS.")
        } else {
            deviceNote.stringValue = L("Nájdené zariadenia: \(devices.count). Ak televízor nevidíte, skontrolujte, či je v tej istej sieti.")
        }
        updateDeviceButtons()
    }

    private func updateDeviceButtons() {
        sendButton.isEnabled = !preparing && deviceTable.selectedRow >= 0 && client?.isRunning == true
        refreshButton.isEnabled = !preparing && !discovering && client?.isRunning == true
    }

    private func engineError(_ message: String) {
        if controlWindow != nil { engineErrored = true; statusLabel.stringValue = message; statusLabel.textColor = .systemRed }
        else if deviceWindow != nil { deviceNote.stringValue = message }
    }

    @objc private func refreshClicked() { startDiscovery() }

    /// macOS nemá Miracast: ukáže sa návod na AirPlay v Ovládacom centre, tlačidlo otvorí nastavenia displejov; potom malé okno s Otvoriť.
    @objc private func mirrorClicked() {
        let a = NSAlert()
        a.messageText = L("Zrkadlenie obrazovky")
        mirrorInstructionText = L("Kliknite v lište na Ovládacie centrum → Zrkadlenie obrazovky a vyberte televízor alebo projektor (AirPlay).")
        a.informativeText = mirrorInstructionText
        a.addButton(withTitle: L("Otvoriť nastavenia displejov"))
        a.addButton(withTitle: L("Zavrieť"))
        if runInstructionSheet(a) == .alertFirstButtonReturn { openSettings() }
        mirrorFile = sources.first { FileManager.default.fileExists(atPath: $0) }
        mirrorWindow?.close()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 130), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L("Zrkadlenie obrazovky")
        window.isReleasedWhenClosed = false
        window.level = .floating
        let text = NSTextField(wrappingLabelWithString: L("Keď je obrazovka na projektore, kliknite na Otvoriť – súbor sa otvorí na celú obrazovku."))
        let open = NSButton(title: L("Otvoriť"), target: self, action: #selector(mirrorOpenClicked)); open.keyEquivalent = "\r"
        open.isEnabled = mirrorFile != nil
        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(mirrorCloseClicked))
        let row = NSStackView(views: [NSView(), close, open])
        let stack = NSStackView(views: [text, row])
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        for view in [text, row] { view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true }
        window.contentView = stack
        window.setContentSize(NSSize(width: 380, height: 130))
        mirrorWindow = window
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    var refusedOpen: (() -> Void)?   // háčik pre --cast-selftest (inak sa ukáže okno)
    @objc private func mirrorOpenClicked() {
        guard let file = mirrorFile else { return }
        guard CastMedia.openable(file) else {
            if let hook = refusedOpen { hook() } else {
                alert(L("Nič z označeného sa nedá poslať do televízora. Vyberte videá, hudbu, obrázky, PDF alebo prezentáciu."))
            }
            return
        }
        openFile(file)
    }
    @objc private func mirrorCloseClicked() { mirrorWindow?.close(); mirrorWindow = nil }

    @objc private func cancelDevices() { deviceWindow?.close() }

    @objc private func sendClicked() {
        let row = deviceTable.selectedRow
        guard sendButton.isEnabled, !preparing, row >= 0, row < devices.count, let c = client else { return }
        preparing = true
        removeTemp()   // nikdy nenechať pozostatok po staršom pokuse
        let device = devices[row]
        UserDefaults.standard.set(device.id, forKey: "castLastDeviceID")
        UserDefaults.standard.set(device.name, forKey: "castLastDeviceName")
        let transcode = transcodeBox.state == .on
        sendButton.isEnabled = false
        refreshButton.isEnabled = false
        deviceNote.stringValue = L("Pripravujem snímky a súbory…")
        // Súkromný priečinok pre snímky: 0700, maže sa po skončení.
        let folder = (NSTemporaryDirectory() as NSString).appendingPathComponent("rsc-cast-" + UUID().uuidString)
        do {
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch {
            preparing = false
            alert(error.localizedDescription)
            updateDeviceButtons()
            return
        }
        tempFolder = folder
        generation += 1
        let mine = generation
        let list = sources
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result: Result<[CastItem], Error>
            do { result = .success(try CastPrepare.items(from: list, folder: folder, cancelled: { self?.generation != mine })) }
            catch { result = .failure(error) }
            DispatchQueue.main.async {
                guard let self, self.generation == mine, self.client === c else { return }
                switch result {
                case .failure(let error):
                    let message = (error as? CastPrepare.Failure)?.message ?? error.localizedDescription
                    self.preparing = false
                    self.removeTemp()
                    self.alert(message)
                    self.updateDeviceButtons()
                    self.deviceNote.stringValue = ""
                case .success(let prepared):
                    self.preparing = false
                    self.items = prepared
                    self.openControl(device: device)
                    c.send(["cmd": "start", "device": device.id, "items": prepared.map { $0.path }, "transcode": transcode,
                            "ffmpeg": (Whisper.tool("ffmpeg") as Any?) ?? NSNull(), "ffprobe": (Whisper.tool("ffprobe") as Any?) ?? NSNull()])
                }
            }
        }
    }

    // MARK: Ovládacie okno

    private func openControl(device: CastDevice) {
        let closing = deviceWindow
        deviceWindow = nil
        closing?.delegate = nil
        closing?.close()
        deviceName = device.name
        everPlayed = false
        engineErrored = false
        lastStatus = CastStatus()
        let window = CastKeyWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 520),
                                   styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = L("Na TV: \(device.name)")
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.keyHandler = { [weak self] event in self?.handleKey(event) ?? false }
        window.minSize = NSSize(width: 460, height: 400)

        titleLabel.font = .boldSystemFont(ofSize: 13)
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.stringValue = items.first?.label ?? ""
        timeLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        positionSlider.target = self; positionSlider.action = #selector(positionMoved)
        positionSlider.isEnabled = false
        volumeSlider.target = self; volumeSlider.action = #selector(volumeMoved)
        muteButton.target = self; muteButton.action = #selector(muteClicked)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.stringValue = L("Pripájam sa k zariadeniu…")

        func button(_ title: String, _ tip: String, _ cmd: @escaping () -> Void) -> NSButton {
            let b = NSButton(title: title, target: nil, action: nil)
            let t = ClosureTarget(cmd)
            objc_setAssociatedObject(b, "castTarget", t, .OBJC_ASSOCIATION_RETAIN)
            b.target = t; b.action = #selector(ClosureTarget.fire)
            b.toolTip = tip
            b.bezelStyle = .rounded
            return b
        }
        let row = NSStackView(views: [
            button("⏮", L("Predošlá položka (p)")) { [weak self] in self?.client?.send(["cmd": "previous"]) },
            button("−1 min", L("O minútu späť (↓)")) { [weak self] in self?.client?.send(["cmd": "seek_by", "seconds": -60]) },
            button("−10 s", L("O 10 sekúnd späť (←)")) { [weak self] in self?.client?.send(["cmd": "seek_by", "seconds": -10]) },
            button("⏯", L("Prehrať alebo pozastaviť (medzerník)")) { [weak self] in self?.client?.send(["cmd": "toggle"]) },
            button("+10 s", L("O 10 sekúnd vpred (→)")) { [weak self] in self?.client?.send(["cmd": "seek_by", "seconds": 10]) },
            button("+1 min", L("O minútu vpred (↑)")) { [weak self] in self?.client?.send(["cmd": "seek_by", "seconds": 60]) },
            button("⏭", L("Ďalšia položka (n)")) { [weak self] in self?.client?.send(["cmd": "next"]) },
            button("■", L("Zastaviť a zavrieť (Esc)")) { [weak self] in self?.controlWindow?.close() },
        ])
        row.orientation = .horizontal
        row.distribution = .fillEqually
        row.spacing = 6

        let speaker = NSTextField(labelWithString: L("Hlasitosť"))
        let volumeRow = NSStackView(views: [speaker, volumeSlider, muteButton])
        volumeRow.orientation = .horizontal
        volumeRow.spacing = 8

        let column = NSTableColumn(identifier: .init("item")); column.title = L("Zoznam"); column.width = 500
        if playlistTable.tableColumns.isEmpty { playlistTable.addTableColumn(column) }   // jedináčik: stĺpec sa pridá raz
        playlistTable.dataSource = self
        playlistTable.delegate = self
        playlistTable.target = self
        playlistTable.doubleAction = #selector(playlistDoubleClicked)
        playlistTable.reloadData()
        let scroll = NSScrollView()
        scroll.documentView = playlistTable
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 120).isActive = true

        let stack = NSStackView(views: [titleLabel, positionSlider, timeLabel, row, volumeRow, scroll, statusLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        for view in [titleLabel, positionSlider, row, volumeRow, scroll, statusLabel] {
            view.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32).isActive = true
        }
        window.contentView = stack
        window.setContentSize(NSSize(width: 560, height: 520))
        controlWindow = window
        keepAwake(true)
        // Ak sa do 10 sekúnd nezačne prehrávať, pravdepodobne ho blokuje firewall.
        firewallTimer?.invalidate()
        firewallTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
            guard let self, !self.everPlayed, self.lastStatus.error.isEmpty, !self.engineErrored, self.controlWindow != nil else { return }
            self.statusLabel.stringValue = L("Televízor sa k tomuto počítaču nedostane – povoľte prichádzajúce spojenia pre Python (macOS sa môže opýtať) vo firewalle a skontrolujte, či sú oba v tej istej sieti.")
            self.statusLabel.textColor = .systemOrange
        }
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    private func keepAwake(_ on: Bool) {
        if on, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.idleSystemSleepDisabled], reason: "Rsync Commander: posielanie do TV")
        } else if !on, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
    }

    func apply(_ s: CastStatus) {
        guard controlWindow != nil else { return }
        lastStatus = s
        if s.isFinal { keepAwake(false) }   // relácia skončila: okno ostane s posledným stavom, počítač už smie zaspať
        if s.state == "playing" { everPlayed = true }
        if !s.title.isEmpty {
            titleLabel.stringValue = (s.count > 1 ? "\(s.index + 1)/\(s.count)  " : "") + s.title
        }
        let isSlide = s.index < items.count && items[s.index].slide
        positionSlider.isEnabled = s.duration > 0 && !isSlide
        positionSlider.maxValue = max(s.duration, 1)
        if !sliderDragging { positionSlider.doubleValue = min(s.position, positionSlider.maxValue) }
        timeLabel.stringValue = s.duration > 0 ? CastMedia.timeText(s.position) + " / " + CastMedia.timeText(s.duration) : (isSlide ? "" : CastMedia.timeText(s.position))
        if s.volume >= 0, !volumeDragging { volumeSlider.integerValue = s.volume }
        muteButton.state = s.muted ? .on : .off
        let names = ["playing": L("Prehráva sa"), "paused": L("Pozastavené"), "buffering": L("Načítava sa…"),
                     "loading": L("Načítava sa…"), "stopped": L("Zastavené"), "error": L("Chyba"), "idle": L("Pripravené")]
        var text = names[s.state] ?? ""
        if !s.error.isEmpty { text += " – " + s.error }
        if !s.hint.isEmpty { text += "\n" + s.hint }
        statusLabel.stringValue = text
        statusLabel.textColor = s.state == "error" ? .systemRed : .secondaryLabelColor
        if s.index < items.count, playlistTable.selectedRow != s.index {
            settingRow = true
            playlistTable.selectRowIndexes([s.index], byExtendingSelection: false)
            playlistTable.scrollRowToVisible(s.index)
            settingRow = false
        }
    }

    private var sliderDragging: Bool { positionSlider.isHighlighted }
    private var volumeDragging: Bool { volumeSlider.isHighlighted }

    @objc private func positionMoved() {
        timeLabel.stringValue = CastMedia.timeText(positionSlider.doubleValue) + " / " + CastMedia.timeText(lastStatus.duration)
        if NSApp.currentEvent?.type != .leftMouseDragged {
            client?.send(["cmd": "seek_to", "seconds": positionSlider.doubleValue.rounded()])
        }
    }

    @objc private func volumeMoved() {
        if NSApp.currentEvent?.type != .leftMouseDragged { client?.send(["cmd": "set_volume", "value": volumeSlider.integerValue]) }
    }

    @objc private func muteClicked() { client?.send(["cmd": "mute", "on": muteButton.state == .on]) }

    @objc private func playlistDoubleClicked() {
        let row = playlistTable.clickedRow
        if row >= 0, row < items.count { client?.send(["cmd": "jump", "index": row]) }
    }

    /// Klávesy: medzerník, šípky, +/-, m, n/p, Esc.
    private func handleKey(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else { return false }
        switch event.keyCode {
        case 53: controlWindow?.close(); return true
        case 49: client?.send(["cmd": "toggle"]); return true
        case 123: client?.send(["cmd": "seek_by", "seconds": -10]); return true
        case 124: client?.send(["cmd": "seek_by", "seconds": 10]); return true
        case 125: client?.send(["cmd": "seek_by", "seconds": -60]); return true
        case 126: client?.send(["cmd": "seek_by", "seconds": 60]); return true
        default: break
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "+", "=": client?.send(["cmd": "volume_by", "delta": 5]); return true
        case "-": client?.send(["cmd": "volume_by", "delta": -5]); return true
        case "m": client?.send(["cmd": "mute", "on": !lastStatus.muted]); return true
        case "n": client?.send(["cmd": "next"]); return true
        case "p": client?.send(["cmd": "previous"]); return true
        default: return false
        }
    }

    // MARK: Koniec

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === deviceWindow || window === controlWindow { shutdown() }
    }

    /// Zastaví prehrávanie, zabije podproces, zmaže snímky, uvoľní uspávanie. Bezpečné volať opakovane.
    func shutdown() {
        generation += 1
        preparing = false
        firewallTimer?.invalidate()
        firewallTimer = nil
        let c = client
        client = nil
        c?.stop()
        keepAwake(false)
        let d = deviceWindow, w = controlWindow
        deviceWindow = nil
        controlWindow = nil
        d?.delegate = nil; w?.delegate = nil
        d?.close(); w?.close()
        mirrorWindow?.close(); mirrorWindow = nil
        removeTemp()
        items = []
    }

    /// Pri ukončení aplikácie: bez čakania na plynulé zastavenie.
    func shutdownForQuit() {
        let c = client
        client = nil
        c?.killNow()
        removeTemp()
    }

    private func removeTemp() {
        if let folder = tempFolder { try? FileManager.default.removeItem(atPath: folder) }
        tempFolder = nil
    }

    // MARK: Tabuľky

    func numberOfRows(in tableView: NSTableView) -> Int { tableView === deviceTable ? devices.count : items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let text: String
        var image: NSImage?
        if tableView === deviceTable {
            guard row < devices.count else { return nil }
            let d = devices[row]
            switch tableColumn?.identifier.rawValue {
            case "model": text = d.model
            case "kind": text = d.kindLabel
            default:
                text = d.name
                image = NSImage(systemSymbolName: d.kind == "chromecast" ? "dot.radiowaves.right" : "tv", accessibilityDescription: nil)
            }
        } else {
            guard row < items.count else { return nil }
            text = items[row].label
        }
        let field = NSTextField(labelWithString: text)
        field.lineBreakMode = .byTruncatingMiddle
        guard let image else { return field }
        let icon = NSImageView(image: image)
        let stack = NSStackView(views: [icon, field])
        stack.spacing = 6
        return stack
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        if (notification.object as? NSTableView) === deviceTable { updateDeviceButtons() }
    }
}
#endif
