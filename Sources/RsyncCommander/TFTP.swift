#if canImport(AppKit)
import AppKit
import Darwin

/// Klient TFTP (RFC 1350, režim octet) na nahranie firmvéru či konfigurácie do switcha, routera a podobných
/// zariadení a na stiahnutie súboru z nich. TFTP nemá heslo ani šifrovanie – je len pre miestnu sieť.
/// To isté robí okno pre Linux a Windows (TFTP / TFTPDialog v linux/rsync_commander.py).
enum TFTP {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static let blockSize = 512
    static let retries = 5
    static let timeout = 3.0
    static let sizeLimit: Int64 = 2 * 1024 * 1024 * 1024

    static func request(_ opcode: UInt16, _ name: String) -> Data {
        var data = Data([0, UInt8(opcode)])
        data.append(Data(name.utf8))
        data.append(0)
        data.append(Data("octet".utf8))
        data.append(0)
        return data
    }

    static func packet(_ opcode: UInt16, _ block: UInt16, _ payload: Data = Data()) -> Data {
        var data = Data([UInt8(opcode >> 8), UInt8(opcode & 0xFF), UInt8(block >> 8), UInt8(block & 0xFF)])
        data.append(payload)
        return data
    }

    static func errorText(_ data: Data) -> String {
        let code = data.count >= 4 ? Int(data[2]) << 8 | Int(data[3]) : 0
        let message = data.count > 4 ? String(decoding: data.dropFirst(4).prefix { $0 != 0 }, as: UTF8.self) : ""
        let known = [1: L("súbor sa nenašiel"), 2: L("prístup odmietnutý"), 3: L("zariadeniu došlo miesto"), 6: L("súbor už existuje")]
        return [known[code], message.isEmpty ? nil : message].compactMap { $0 }.joined(separator: " – ")
    }

    /// UDP spojenie so zariadením: prvá odpoveď určí jeho port (TID), pakety z iných portov sa zahadzujú.
    private final class Socket {
        let fd: Int32
        var peer = sockaddr_storage()
        var peerLength: socklen_t = 0
        var locked = false

        init(host: String, port: UInt16) throws {
            var hints = addrinfo(ai_flags: 0, ai_family: AF_UNSPEC, ai_socktype: SOCK_DGRAM, ai_protocol: IPPROTO_UDP,
                                 ai_addrlen: 0, ai_canonname: nil, ai_addr: nil, ai_next: nil)
            var result: UnsafeMutablePointer<addrinfo>?
            guard getaddrinfo(host, String(port), &hints, &result) == 0, let info = result else {
                throw Failure(message: L("Adresa „\(host)“ sa nenašla."))
            }
            defer { freeaddrinfo(result) }
            fd = socket(info.pointee.ai_family, SOCK_DGRAM, IPPROTO_UDP)
            guard fd >= 0 else { throw Failure(message: String(cString: strerror(errno))) }
            memcpy(&peer, info.pointee.ai_addr, Int(info.pointee.ai_addrlen))
            peerLength = info.pointee.ai_addrlen
            var wait = timeval(tv_sec: Int(TFTP.timeout), tv_usec: 0)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        }

        deinit { close(fd) }

        func send(_ data: Data) throws {
            let sent = data.withUnsafeBytes { bytes in
                withUnsafePointer(to: &peer) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, bytes.baseAddress, data.count, 0, $0, peerLength) }
                }
            }
            if sent < 0 { throw Failure(message: String(cString: strerror(errno))) }
        }

        /// Paket od zariadenia; nil po uplynutí času.
        func receive() -> Data? {
            var buffer = [UInt8](repeating: 0, count: 65536)
            while true {
                var from = sockaddr_storage()
                var length = socklen_t(MemoryLayout<sockaddr_storage>.size)
                let count = withUnsafeMutablePointer(to: &from) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, buffer.count, 0, $0, &length) }
                }
                if count < 0 { return nil }
                if !locked {
                    // Odpoveď musí prísť z tej istej adresy; jej port je odteraz port prenosu.
                    guard sameHost(from) else { continue }
                    peer = from
                    peerLength = length
                    locked = true
                } else if !samePeer(from) {
                    continue
                }
                return Data(buffer.prefix(count))
            }
        }

        private func address(_ storage: sockaddr_storage) -> (Data, UInt16) {
            var copy = storage
            return withUnsafePointer(to: &copy) { pointer in
                if storage.ss_family == sa_family_t(AF_INET) {
                    return pointer.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                        (withUnsafeBytes(of: $0.pointee.sin_addr) { Data($0) }, UInt16(bigEndian: $0.pointee.sin_port))
                    }
                }
                return pointer.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) {
                    (withUnsafeBytes(of: $0.pointee.sin6_addr) { Data($0) }, UInt16(bigEndian: $0.pointee.sin6_port))
                }
            }
        }

        private func sameHost(_ other: sockaddr_storage) -> Bool { address(other).0 == address(peer).0 }
        private func samePeer(_ other: sockaddr_storage) -> Bool { address(other) == address(peer) }
    }

    /// Pošle paket a čaká na odpoveď; pri tichu ho zopakuje. `accept` povie, či je odpoveď tá očakávaná.
    private static func exchange(_ socket: Socket, _ data: Data, accept: (Data) -> Bool, cancelled: () -> Bool) throws -> Data {
        for _ in 0..<retries {
            if cancelled() { throw Failure(message: L("Prenos bol zrušený.")) }
            try socket.send(data)
            while let reply = socket.receive() {
                if reply.count >= 2, reply[1] == 5 {
                    throw Failure(message: L("Zariadenie odmietlo prenos: \(errorText(reply))"))
                }
                if accept(reply) { return reply }
            }
        }
        throw Failure(message: L("Zariadenie neodpovedá. Skontrolujte adresu, či na ňom beží TFTP server (UDP port 69) a či ho nezablokoval firewall."))
    }

    private static func block(_ data: Data) -> UInt16 { data.count >= 4 ? UInt16(data[2]) << 8 | UInt16(data[3]) : 0 }

    /// Odošle súbor do zariadenia pod menom `remoteName`.
    static func put(_ path: String, host: String, port: UInt16, remoteName: String,
                    progress: (Int64, Int64) -> Void = { _, _ in }, cancelled: () -> Bool = { false }) throws {
        guard let handle = FileHandle(forReadingAtPath: path) else { throw Failure(message: L("Súbor sa nedá prečítať.")) }
        defer { try? handle.close() }
        let total = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0
        guard total <= sizeLimit else { throw Failure(message: L("Súbor je pre TFTP priveľký.")) }
        let socket = try Socket(host: host, port: port)
        _ = try exchange(socket, request(2, remoteName), accept: { $0.count >= 4 && $0[1] == 4 && block($0) == 0 }, cancelled: cancelled)
        var number: UInt16 = 0
        var sent: Int64 = 0
        while true {
            // Chyba čítania nie je koniec súboru: inak by sa odoslal skrátený súbor ako úspech.
            let chunk: Data
            do { chunk = try handle.read(upToCount: blockSize) ?? Data() }
            catch { throw Failure(message: error.localizedDescription) }
            number &+= 1
            let expected = number
            _ = try exchange(socket, packet(3, number, chunk), accept: { $0.count >= 4 && $0[1] == 4 && block($0) == expected },
                             cancelled: cancelled)
            sent += Int64(chunk.count)
            progress(sent, total)
            if chunk.count < blockSize { return }
        }
    }

    /// Stiahne `remoteName` zo zariadenia do súboru `path` (vznikne až po úspešnom prenose).
    static func get(_ remoteName: String, host: String, port: UInt16, to path: String,
                    progress: (Int64, Int64) -> Void = { _, _ in }, cancelled: () -> Bool = { false }) throws {
        let socket = try Socket(host: host, port: port)
        // Náhodný názov vytvorený výhradne a bez nasledovania odkazu: podstrčený odkaz by inak presmeroval zápis.
        let partial = ((path as NSString).deletingLastPathComponent as NSString)
            .appendingPathComponent(".tftp-\(UUID().uuidString.prefix(12)).part")
        let descriptor = open(partial, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o644)
        guard descriptor >= 0 else { throw Failure(message: L("Súbor sa nedá zapísať.")) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var finished = false
        defer {
            try? handle.close()
            if !finished { try? FileManager.default.removeItem(atPath: partial) }
        }
        var expected: UInt16 = 1
        var received: Int64 = 0
        var reply = try exchange(socket, request(1, remoteName), accept: { $0.count >= 4 && $0[1] == 3 && block($0) == 1 }, cancelled: cancelled)
        while true {
            let payload = reply.dropFirst(4)
            received += Int64(payload.count)
            if received > sizeLimit { throw Failure(message: L("Súbor je pre TFTP priveľký.")) }
            try handle.write(contentsOf: payload)
            progress(received, 0)
            let ack = packet(4, expected)
            if payload.count < blockSize {
                try socket.send(ack)
                break
            }
            expected &+= 1
            let next = expected
            reply = try exchange(socket, ack, accept: { $0.count >= 4 && $0[1] == 3 && block($0) == next }, cancelled: cancelled)
        }
        try handle.close()
        // rename(2) nahradí súbor (aj odkaz samotný) naraz; na priečinok nesiahne – zlyhá.
        guard rename(partial, path) == 0 else { throw Failure(message: L("Súbor sa nedá zapísať.")) }
        finished = true
    }

    /// Meno súboru zo zariadenia ako bezpečný názov v priečinku (bez ciest a „..“).
    static func localName(_ remote: String) -> String? {
        let name = remote.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? ""
        return name.isEmpty || name == "." || name == ".." ? nil : name
    }
}

final class TFTPController: NSObject {
    let panel: NSWindow   // aj pre --dialog-snapshots
    private let folder: String
    private let file: String?
    private let hostField = NSTextField(string: "")
    private let portField = NSTextField(string: "")
    private let modePopup = NSPopUpButton()
    private let nameField = NSTextField(string: "")
    private let progress = NSProgressIndicator()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let goButton = NSButton()
    private var running = false
    private var cancelled = false
    private weak var parent: NSWindow?
    var onDownloaded: ((String) -> Void)?

    /// `file` = označený súbor na odoslanie (nil = len sťahovanie do `folder`).
    init(folder: String, file: String?) {
        self.folder = folder
        self.file = file
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        build()
    }

    private func build() {
        let title = NSTextField(labelWithString: L("TFTP – zariadenie v sieti"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let note = NSTextField(wrappingLabelWithString: L("Na nahranie firmvéru alebo konfigurácie do switcha, routera, telefónu a pod. a na stiahnutie súboru z neho. TFTP nemá heslo ani šifrovanie – používajte ho len v miestnej sieti."))
        note.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        hostField.placeholderString = "192.168.1.1"
        hostField.stringValue = UserDefaults.standard.string(forKey: "tftpHost") ?? ""
        portField.stringValue = "\(UserDefaults.standard.object(forKey: "tftpPort") as? Int ?? 69)"
        portField.widthAnchor.constraint(equalToConstant: 60).isActive = true
        modePopup.addItems(withTitles: [L("Odoslať súbor do zariadenia"), L("Stiahnuť súbor zo zariadenia")])
        modePopup.target = self
        modePopup.action = #selector(modeChanged)
        if file == nil { modePopup.selectItem(at: 1); modePopup.item(at: 0)?.isEnabled = false; modePopup.autoenablesItems = false }
        nameField.placeholderString = L("napr. firmware.bin")
        nameField.stringValue = file.map { ($0 as NSString).lastPathComponent } ?? ""
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: L("Zariadenie:")), hostField],
            [NSTextField(labelWithString: L("Port:")), portField],
            [NSTextField(labelWithString: L("Smer:")), modePopup],
            [NSTextField(labelWithString: L("Názov v zariadení:")), nameField],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        hostField.widthAnchor.constraint(equalToConstant: 300).isActive = true
        nameField.widthAnchor.constraint(equalToConstant: 300).isActive = true
        progress.isIndeterminate = false
        progress.minValue = 0
        progress.maxValue = 1
        progress.isHidden = true
        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
        close.bezelStyle = .rounded
        close.keyEquivalent = "\u{1b}"
        goButton.bezelStyle = .rounded
        goButton.target = self
        goButton.action = #selector(goTapped)
        goButton.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [spacer, close, goButton])
        bottom.orientation = .horizontal
        let column = NSStackView(views: [title, note, grid, progress, status, bottom])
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
            progress.widthAnchor.constraint(equalToConstant: 484),
            bottom.widthAnchor.constraint(equalToConstant: 484),
        ])
        panel.contentView = content
        // Okno presne na obsah (pevná výška nechávala prázdne miesto a naťahovala riadky mriežky).
        content.layoutSubtreeIfNeeded()
        panel.setContentSize(content.fittingSize)
        panel.initialFirstResponder = hostField
        modeChanged()
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    private var uploading: Bool { modePopup.indexOfSelectedItem == 0 }

    @objc private func modeChanged() {
        goButton.title = uploading ? L("Odoslať") : L("Stiahnuť")
        status.stringValue = uploading ? L("Odošle sa: \(file ?? "")") : L("Uloží sa do: \(folder)")
    }

    @objc private func goTapped() {
        guard !running else { return }
        let host = hostField.stringValue.trimmingCharacters(in: .whitespaces)
        let name = nameField.stringValue.trimmingCharacters(in: .whitespaces)
        guard let port = UInt16(portField.stringValue.trimmingCharacters(in: .whitespaces)), port > 0 else {
            status.stringValue = L("Port je číslo od 1 do 65535.")
            return
        }
        guard !host.isEmpty, host.range(of: #"^[A-Za-z0-9.:%_-]+$"#, options: .regularExpression) != nil else {
            status.stringValue = L("Zadajte adresu zariadenia, napr. 192.168.1.1.")
            return
        }
        guard !name.isEmpty, !name.contains("\0") else {
            status.stringValue = L("Zadajte názov súboru v zariadení.")
            return
        }
        UserDefaults.standard.set(host, forKey: "tftpHost")
        UserDefaults.standard.set(Int(port), forKey: "tftpPort")
        var target = ""
        if !uploading {
            guard let local = TFTP.localName(name) else {
                status.stringValue = L("Zadajte názov súboru v zariadení.")
                return
            }
            target = (folder as NSString).appendingPathComponent(local)
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: target, isDirectory: &isDirectory), isDirectory.boolValue {
                status.stringValue = L("V priečinku je podpriečinok s menom „\(local)“ – zvoľte iný názov.")
                return
            }
            if FileManager.default.fileExists(atPath: target) {
                let alert = NSAlert()
                alert.messageText = L("„\(local)“ už v priečinku je")
                alert.informativeText = L("Prepísať ho súborom zo zariadenia?")
                alert.addButton(withTitle: L("Prepísať"))
                alert.addButton(withTitle: L("Zrušiť"))
                guard alert.runModal() == .alertFirstButtonReturn else { return }
            }
        }
        running = true
        cancelled = false
        goButton.isEnabled = false
        progress.isHidden = false
        progress.isIndeterminate = !uploading
        progress.doubleValue = 0
        if !uploading { progress.startAnimation(nil) }
        status.stringValue = uploading ? L("Odosielam…") : L("Sťahujem…")
        let (upload, file) = (uploading, self.file)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let report: (Int64, Int64) -> Void = { done, total in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if total > 0 { self.progress.doubleValue = Double(done) / Double(total) }
                    self.status.stringValue = (upload ? L("Odosielam…") : L("Sťahujem…")) + " " +
                        ByteCountFormatter.string(fromByteCount: done, countStyle: .file)
                }
            }
            var failure: String?
            do {
                if upload, let file {
                    try TFTP.put(file, host: host, port: port, remoteName: name, progress: report, cancelled: { self?.cancelled ?? true })
                } else {
                    try TFTP.get(name, host: host, port: port, to: target, progress: report, cancelled: { self?.cancelled ?? true })
                }
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.running = false
                self.goButton.isEnabled = true
                self.progress.stopAnimation(nil)
                self.progress.isIndeterminate = false
                self.progress.doubleValue = failure == nil ? 1 : 0
                if let failure {
                    self.status.stringValue = "✗ " + failure
                } else {
                    self.status.stringValue = upload ? L("✓ Odoslané.") : L("✓ Stiahnuté do „\((target as NSString).lastPathComponent)“.")
                    if !upload { self.onDownloaded?(target) }
                }
            }
        }
    }

    @objc private func closeTapped() {
        cancelled = true
        parent?.endSheet(panel)
    }
}
#endif
