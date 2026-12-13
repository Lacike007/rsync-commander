#if canImport(AppKit)
import AppKit
import Darwin
import IOKit
import IOKit.serial

/// Sériová konzola switcha, routera a pod. cez USB konzolový kábel: appka sama nájde kábel, zistí rýchlosť linky
/// (pošle Enter a hľadá čitateľnú odpoveď) a otvorí konzolu v zvolenom termináli cez `screen`, ktorý je v macOS.
/// To isté robí okno pre Linux a Windows (SerialConsole v linux/rsync_commander.py: tio/picocom/minicom/screen, PuTTY).
enum SerialConsole {
    struct Port: Equatable {
        let path: String
        let title: String
    }

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Poradie skúšania: 9600 (Cisco, HP/Aruba, Juniper, väčšina switchov), 115200 (MikroTik, Ubiquiti, routery s Linuxom) …
    static let probeOrder = [9600, 115200, 38400, 19200, 57600]
    static let speeds = [9600, 19200, 38400, 57600, 115200]

    /// Čipy bežných USB konzolových káblov (idVendor), keď kábel sám nepovie názov.
    static let chips = [0x0403: "FTDI", 0x067B: "Prolific PL2303", 0x1A86: "WCH CH340", 0x10C4: "Silicon Labs CP210x",
                        0x05A6: "Cisco USB Console", 0x0557: "ATEN", 0x2341: "Arduino"]

    /// Sériové porty s USB káblom; Bluetooth a ladiaca konzola Macu sa vynechajú.
    static func ports() -> [Port] {
        let matching = IOServiceMatching(kIOSerialBSDServiceValue) as NSMutableDictionary
        matching[kIOSerialBSDTypeKey] = kIOSerialBSDAllTypes
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var found: [Port] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            guard let path = IORegistryEntryCreateCFProperty(service, kIOCalloutDeviceKey as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String else { continue }
            func usb(_ key: String) -> Any? {
                IORegistryEntrySearchCFProperty(service, kIOServicePlane, key as CFString, kCFAllocatorDefault,
                                                IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents))
            }
            let product = (usb("USB Product Name") ?? usb("kUSBProductString")) as? String
            if let port = describe(path: path, product: product, vendorID: (usb("idVendor") as? NSNumber)?.intValue) {
                found.append(port)
            }
        }
        return found.sorted { $0.path < $1.path }
    }

    /// Názov portu pre výber; nil = port, ktorý nie je kábel ku konzole (Bluetooth slúchadlá, ladiaca konzola Macu).
    static func describe(path: String, product: String?, vendorID: Int?) -> Port? {
        let name = (path as NSString).lastPathComponent
        let usbName = name.range(of: "usb|serial|slab|wch", options: [.regularExpression, .caseInsensitive]) != nil
        guard vendorID != nil || usbName, !name.hasPrefix("cu.Bluetooth"), name != "cu.debug-console" else { return nil }
        let label = product?.trimmingCharacters(in: .whitespaces).nilIfEmpty ?? vendorID.flatMap { chips[$0] } ?? L("USB sériový port")
        return Port(path: path, title: "\(label) – \(name)")
    }

    /// Otvorí port na danej rýchlosti (8N1, bez riadenia toku), pošle Enter a vráti, čo zariadenie odpovedalo.
    static func probe(_ path: String, speed: Int, wait: TimeInterval = 0.7) throws -> Data {
        let fd = Darwin.open(path, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else {
            let code = errno
            if code == EBUSY { throw Failure(message: L("Port používa iný program (napr. už otvorená konzola).")) }
            if code == EACCES { throw Failure(message: L("K portu nemáte prístup.")) }
            throw Failure(message: String(cString: strerror(code)))
        }
        defer { close(fd) }
        var options = termios()
        if tcgetattr(fd, &options) == 0 {
            cfmakeraw(&options)
            cfsetspeed(&options, speed_t(speed))
            options.c_cflag |= tcflag_t(CLOCAL | CREAD)
            options.c_cflag &= ~tcflag_t(PARENB | CSTOPB | CRTSCTS | CSIZE)
            options.c_cflag |= tcflag_t(CS8)
            options.c_iflag &= ~tcflag_t(IXON | IXOFF | IXANY)
            tcsetattr(fd, TCSANOW, &options)
            tcflush(fd, TCIOFLUSH)
        }
        _ = write(fd, "\r", 1)
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 512)
        let end = Date().addingTimeInterval(wait)
        while Date() < end, data.count < 4096 {
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&descriptor, 1, 50) > 0 else { continue }
            let count = read(fd, &buffer, buffer.count)
            if count > 0 { data.append(contentsOf: buffer[0..<count]) } else if count == 0 { break }
        }
        return data
    }

    /// 0…1: podiel čitateľných znakov. Pri zlej rýchlosti prichádzajú nezmysly (vysoké bity, riadiace znaky).
    static func score(_ data: Data) -> Double {
        guard data.count >= 3 else { return 0 }
        let readable = data.filter { (0x20...0x7E).contains($0) || [0x09, 0x0A, 0x0D, 0x1B].contains($0) }.count
        return Double(readable) / Double(data.count)
    }

    /// Posledný neprázdny riadok odpovede (výzva ako „Switch>“ či „login:“) na zobrazenie.
    static func preview(_ data: Data) -> String {
        let text = String(decoding: data.filter { (0x20...0x7E).contains($0) || $0 == 0x0A || $0 == 0x0D }, as: UTF8.self)
        // „\r\n“ je v Swifte jeden znak, preto delenie cez CharacterSet.
        let line = text.components(separatedBy: .newlines).last { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        return String((line ?? "").trimmingCharacters(in: .whitespaces).prefix(40))
    }

    /// Rýchlosť, na ktorej zariadenie odpovedá čitateľne (nil = neodpovedalo), a jeho výzva.
    static func detect(_ path: String, cancelled: () -> Bool = { false },
                       probe: (String, Int) throws -> Data = { try SerialConsole.probe($0, speed: $1) }) throws -> (speed: Int?, reply: String) {
        var best: (speed: Int, score: Double, data: Data)?
        for speed in probeOrder where !cancelled() {
            let data = try probe(path, speed)
            let value = score(data)
            if value >= 0.9 { return (speed, preview(data)) }
            if value > (best?.score ?? 0.6) { best = (speed, value, data) }
        }
        return (best?.speed, best.map { preview($0.data) } ?? "")
    }

    /// Skript pre terminál: krátka nápoveda a `screen` na porte; so záznamom cez `script` do súboru `log`.
    static func script(port: String, speed: Int, log: String?) -> String {
        var command = ["/usr/bin/screen", port, "\(speed)"]
        if let log { command = ["/usr/bin/script", "-q", log] + command }
        let hint = L("Koniec: Ctrl-A, potom K a Y. Break (napr. obnova hesla): Ctrl-A, potom B.")
        return "#!/bin/zsh\nrm -f -- \"$0\"\nclear\nprintf '%s\\n' \(SSH.quote(hint))\nsleep 2\nexec "
            + command.map(RsyncCommand.shellQuote).joined(separator: " ") + "\n"
    }

    /// Meno záznamu relácie, napr. „konzola-usbserial-1420-2026-12-10-2105.log“.
    static func logName(port: String, date: Date = Date()) -> String {
        let device = (port as NSString).lastPathComponent.replacingOccurrences(of: "cu.", with: "")
            .replacingOccurrences(of: #"[^A-Za-z0-9._-]"#, with: "-", options: .regularExpression)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        return "\(L("konzola"))-\(device)-\(formatter.string(from: date)).log"
    }

    /// Záznam relácie v priečinku; existujúci súbor sa neprepíše (…-2.log, …-3.log).
    static func freeLogPath(folder: String, port: String) -> String {
        let base = (folder as NSString).appendingPathComponent(logName(port: port))
        var path = base
        var number = 2
        while (try? FileManager.default.attributesOfItem(atPath: path)) != nil {
            path = String(base.dropLast(4)) + "-\(number).log"
            number += 1
        }
        return path
    }

    static func open(port: String, speed: Int, log: String?) throws {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/screen") else {
            throw Failure(message: L("V systéme chýba program screen."))
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-serial-\(UUID().uuidString.prefix(8)).command")
        try script(port: port, speed: speed, log: log).write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        try TerminalApp.chosen.open(folder: NSHomeDirectory(), script: url)
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

final class SerialConsoleController: NSObject {
    let panel: NSWindow   // aj pre --dialog-snapshots
    private let folder: String?
    private let portPopup = NSPopUpButton()
    private let speedPopup = NSPopUpButton()
    private let logBox = NSButton(checkboxWithTitle: L("Uložiť záznam relácie do priečinka panela"), target: nil, action: nil)
    private let status = NSTextField(wrappingLabelWithString: "")
    private let openButton = NSButton()
    private var ports: [SerialConsole.Port] = []
    private var timer: Timer?
    private var running = false
    private var closed = false
    private var populated = false
    private weak var parent: NSWindow?

    /// `folder` = lokálny priečinok aktívneho panela na záznam relácie (nil = panel je na serveri či v archíve).
    init(folder: String?) {
        self.folder = folder
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 260), styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        build()
    }

    private func build() {
        let title = NSTextField(labelWithString: L("Sériová konzola"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let note = NSTextField(wrappingLabelWithString: L("Konzola switcha, routera a podobných zariadení cez USB konzolový kábel. Appka kábel nájde sama, zistí rýchlosť linky a otvorí konzolu v termináli (Nastavenia → AI → Terminál)."))
        note.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        speedPopup.addItem(withTitle: L("Zistiť automaticky"))
        speedPopup.lastItem?.tag = 0
        for speed in SerialConsole.speeds {
            speedPopup.addItem(withTitle: "\(speed) b/s")
            speedPopup.lastItem?.tag = speed
        }
        speedPopup.selectItem(withTag: UserDefaults.standard.integer(forKey: "serialSpeed"))
        if speedPopup.selectedItem == nil { speedPopup.selectItem(at: 0) }
        logBox.state = folder != nil && UserDefaults.standard.bool(forKey: "serialLog") ? .on : .off
        logBox.isEnabled = folder != nil
        if folder == nil { logBox.toolTip = L("Záznam sa ukladá do priečinka na disku – otvorte ho v paneli.") }
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: L("Kábel:")), portPopup],
            [NSTextField(labelWithString: L("Rýchlosť:")), speedPopup],
            [NSGridCell.emptyContentView, logBox],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        portPopup.widthAnchor.constraint(equalToConstant: 360).isActive = true
        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
        close.bezelStyle = .rounded
        close.keyEquivalent = "\u{1b}"
        openButton.title = L("Otvoriť konzolu")
        openButton.bezelStyle = .rounded
        openButton.target = self
        openButton.action = #selector(openTapped)
        openButton.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [spacer, close, openButton])
        bottom.orientation = .horizontal
        let column = NSStackView(views: [title, note, grid, status, bottom])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 10
        column.translatesAutoresizingMaskIntoConstraints = false
        let content = NSView()
        content.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18),
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 18),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -18),
            note.widthAnchor.constraint(equalToConstant: 484),
            status.widthAnchor.constraint(equalToConstant: 484),
            bottom.widthAnchor.constraint(equalToConstant: 484),
        ])
        panel.contentView = content
        // Okno presne na obsah (pevná výška nechávala prázdne miesto a naťahovala riadky mriežky).
        content.layoutSubtreeIfNeeded()
        panel.setContentSize(content.fittingSize)
        refreshPorts()
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
        // Kábel zapojený až teraz sa ukáže sám.
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in self?.refreshPorts() }
    }

    private func refreshPorts() {
        let found = SerialConsole.ports()
        guard found != ports || !populated else { return }
        let previous = portPopup.selectedItem?.representedObject as? String ?? UserDefaults.standard.string(forKey: "serialPort")
        // Kábel zapojený pri otvorenom okne má prednosť, inak naposledy použitý.
        let appeared = populated ? found.first { port in !ports.contains(port) } : nil
        populated = true
        ports = found
        portPopup.removeAllItems()
        for port in found {
            portPopup.addItem(withTitle: port.title)
            portPopup.lastItem?.representedObject = port.path
        }
        if found.isEmpty {
            portPopup.addItem(withTitle: L("Nenašiel sa žiadny kábel – zapojte USB konzolový kábel"))
            portPopup.isEnabled = false
        } else {
            portPopup.isEnabled = true
            let wanted = appeared?.path ?? previous
            if let index = found.firstIndex(where: { $0.path == wanted }) { portPopup.selectItem(at: index) }
        }
        openButton.isEnabled = !found.isEmpty && !running
    }

    @objc private func openTapped() {
        guard !running, let port = portPopup.selectedItem?.representedObject as? String else { return }
        let chosen = speedPopup.selectedTag()
        UserDefaults.standard.set(port, forKey: "serialPort")
        UserDefaults.standard.set(chosen, forKey: "serialSpeed")
        UserDefaults.standard.set(logBox.state == .on, forKey: "serialLog")
        let log = logBox.state == .on ? folder.map { SerialConsole.freeLogPath(folder: $0, port: port) } : nil
        guard chosen == 0 else {
            launch(port: port, speed: chosen, log: log, note: "")
            return
        }
        running = true
        openButton.isEnabled = false
        status.stringValue = L("Zisťujem rýchlosť linky…")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try SerialConsole.detect(port, cancelled: { self?.closed ?? true }) }
            DispatchQueue.main.async {
                guard let self, !self.closed else { return }
                self.running = false
                self.openButton.isEnabled = !self.ports.isEmpty
                switch result {
                case .failure(let error):
                    self.status.stringValue = "✗ " + error.localizedDescription
                case .success(let found):
                    if let speed = found.speed {
                        self.speedPopup.selectItem(withTag: 0)
                        let reply = found.reply.isEmpty ? "" : L(" – zariadenie odpovedá: \(found.reply)")
                        self.launch(port: port, speed: speed, log: log, note: L("✓ Rýchlosť \(speed) b/s") + reply)
                    } else {
                        self.launch(port: port, speed: 9600, log: log,
                                    note: L("Zariadenie neodpovedalo – konzola je na 9600 b/s. Ak v nej nič nevidíte, stlačte Enter, prípadne zvoľte inú rýchlosť."))
                    }
                }
            }
        }
    }

    private func launch(port: String, speed: Int, log: String?, note: String) {
        do {
            try SerialConsole.open(port: port, speed: speed, log: log)
            status.stringValue = note.isEmpty ? L("✓ Konzola je otvorená (\(speed) b/s).") : note
        } catch {
            status.stringValue = "✗ " + error.localizedDescription
        }
    }

    @objc private func closeTapped() {
        closed = true
        timer?.invalidate()
        timer = nil
        parent?.endSheet(panel)
    }
}
#endif
