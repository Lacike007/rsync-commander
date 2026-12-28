#if canImport(AppKit)
import AppKit
import CryptoKit

/// Kontrolné súčty súborov (SHA-256, SHA-1, MD5, SHA-512, CRC32): výpočet, porovnanie s očakávanou hodnotou
/// a overenie podľa súboru so súčtami (SHA256SUMS, súbor.iso.sha256, výpis BSD `SHA256 (súbor) = …`).
/// Rovnaké správanie má okno pre Linux a Windows (ChecksumDialog v linux/rsync_commander.py).
enum Checksum {
    enum Algorithm: String, CaseIterable {
        case sha256, sha1, md5, sha512, crc32

        var title: String {
            switch self {
            case .sha256: return "SHA-256"
            case .sha1: return "SHA-1"
            case .md5: return "MD5"
            case .sha512: return "SHA-512"
            case .crc32: return "CRC32"
            }
        }

        /// Počet šestnástkových znakov súčtu.
        var hexLength: Int {
            switch self {
            case .sha256: return 64
            case .sha1: return 40
            case .md5: return 32
            case .sha512: return 128
            case .crc32: return 8
            }
        }

        /// Príkaz na serveri: GNU coreutils, inak BSD/macOS (shasum, md5 -r); CRC32 tam bežne nie je.
        var remoteTools: (gnu: String, bsd: String)? {
            switch self {
            case .sha256: return ("sha256sum", "shasum -a 256")
            case .sha1: return ("sha1sum", "shasum -a 1")
            case .md5: return ("md5sum", "md5 -r")
            case .sha512: return ("sha512sum", "shasum -a 512")
            case .crc32: return nil
            }
        }

        /// Celý príkaz pre súbory `quotedNames` (už obalené v úvodzovkách) v priečinku `directory`.
        func remoteCommand(directory: String, quotedNames: String) -> String? {
            guard let tools = remoteTools else { return nil }
            // Cez „sh -c“: prihlasovací shell na serveri nemusí byť sh (fish, csh).
            return "sh -c " + SSH.quote("cd -- \(SSH.quote(SSHCopy.remotePath(directory))) || exit 1; if command -v \(tools.gnu) >/dev/null 2>&1; then "
                + "\(tools.gnu) -- \(quotedNames); else \(tools.bsd) -- \(quotedNames); fi")
        }

        /// VirusTotal pozná súbory podľa SHA-256, SHA-1 aj MD5.
        var virusTotal: Bool { self == .sha256 || self == .sha1 || self == .md5 }

        /// Podľa dĺžky súčtu (64 znakov = SHA-256 …).
        static func guess(_ hex: String) -> Algorithm? {
            allCases.first { $0.hexLength == hex.count }
        }
    }

    /// Prípony a názvy súborov so súčtami.
    static func isListFile(_ name: String) -> Bool {
        let lower = name.lowercased()
        let ext = (lower as NSString).pathExtension
        if ["sha256", "sha1", "md5", "sha512", "sha256sum", "sha1sum", "md5sum", "sha512sum", "sfv"].contains(ext) { return true }
        return ["sha256sums", "sha1sums", "md5sums", "sha512sums", "checksums", "checksums.txt", "sha256sums.txt"].contains(lower)
    }

    /// Súčet zo schránky alebo z poľa: bez medzier, malými písmenami, bez predpony „sha256:“; nil, ak to súčet nie je.
    static func normalize(_ text: String) -> String? {
        var value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let colon = value.firstIndex(of: ":"), value[..<colon].allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) {
            value = String(value[value.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        }
        guard Algorithm.guess(value) != nil, value.allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return nil }
        return value
    }

    // MARK: Výpočet

    private static let crcTable: [UInt32] = (0..<256).map { n -> UInt32 in
        var c = UInt32(n)
        for _ in 0..<8 { c = c & 1 != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1 }
        return c
    }

    static func crc32(_ data: Data, previous: UInt32 = 0) -> UInt32 {
        var crc = previous ^ 0xFFFF_FFFF
        data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            for byte in bytes { crc = crcTable[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
        }
        return crc ^ 0xFFFF_FFFF
    }

    private static func hex<D: Sequence>(_ digest: D) -> String where D.Element == UInt8 {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Súčet súboru po kúskoch (aj pre veľké súbory); nil pri chybe alebo zrušení.
    /// Obyčajný súbor (aj cez odkaz) – nie FIFO, zariadenie či /dev/zero, ktoré by vlákno zasekli.
    static func isRegular(_ path: String) -> Bool {
        var info = stat()
        return stat(path, &info) == 0 && (info.st_mode & S_IFMT) == S_IFREG
    }

    static func file(_ path: String, _ algorithm: Algorithm, cancelled: () -> Bool = { false }) -> String? {
        guard isRegular(path), let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        var sha256 = SHA256(), sha512 = SHA512(), sha1 = Insecure.SHA1(), md5 = Insecure.MD5(), crc: UInt32 = 0
        while true {
            if cancelled() { return nil }
            let chunk: Data
            do { chunk = try handle.read(upToCount: 1 << 20) ?? Data() } catch { return nil }
            if chunk.isEmpty { break }
            switch algorithm {
            case .sha256: sha256.update(data: chunk)
            case .sha512: sha512.update(data: chunk)
            case .sha1: sha1.update(data: chunk)
            case .md5: md5.update(data: chunk)
            case .crc32: crc = crc32(chunk, previous: crc)
            }
        }
        switch algorithm {
        case .sha256: return hex(sha256.finalize())
        case .sha512: return hex(sha512.finalize())
        case .sha1: return hex(sha1.finalize())
        case .md5: return hex(md5.finalize())
        case .crc32: return String(format: "%08x", crc)
        }
    }

    // MARK: Súbory so súčtami

    struct Listed: Equatable {
        let hash: String
        let name: String
    }

    private static let bsdLine = try! NSRegularExpression(pattern: #"^(?:SHA-?256|SHA-?1|MD5|SHA-?512)\s*\((.+)\)\s*=\s*([0-9A-Fa-f]+)$"#, options: .dotMatchesLineSeparators)
    private static let gnuLine = try! NSRegularExpression(pattern: #"^(\\)?([0-9A-Fa-f]{8,128}) [ *](.+)$"#, options: .dotMatchesLineSeparators)
    /// „súčet názov“ s jednou medzerou (md5 -r z BSD); len pre výstup zo servera.
    private static let singleSpaceLine = try! NSRegularExpression(pattern: #"^([0-9A-Fa-f]{8,128}) (.+)$"#, options: .dotMatchesLineSeparators)
    private static let sfvLine = try! NSRegularExpression(pattern: #"^(.+?)\s+([0-9A-Fa-f]{8})$"#, options: .dotMatchesLineSeparators)

    /// Riadky súboru so súčtami. Holý súčet bez názvu (napr. v „x.iso.sha256“) patrí súboru `defaultName`.
    static func parseList(_ text: String, defaultName: String?, singleSpace: Bool = false) -> [Listed] {
        var result: [Listed] = []
        for raw in text.split(whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" }) {   // nie U+2028 v názve
            let line = String(raw.drop(while: { $0 == " " || $0 == "\t" }))   // medzera na konci patrí k názvu
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") { continue }
            let range = NSRange(line.startIndex..., in: line)
            func group(_ match: NSTextCheckingResult, _ index: Int) -> String {
                Range(match.range(at: index), in: line).map { String(line[$0]) } ?? ""
            }
            if let match = bsdLine.firstMatch(in: line, range: range) {
                result.append(Listed(hash: group(match, 2).lowercased(), name: group(match, 1)))
            } else if let match = gnuLine.firstMatch(in: line, range: range) {
                // Riadok začínajúci „\“ má v názve zapísané \\, \n a \r (zvyk sha256sum).
                var name = group(match, 3)
                if match.range(at: 1).location != NSNotFound { name = unescapeName(name) }
                result.append(Listed(hash: group(match, 2).lowercased(), name: name))
            } else if singleSpace, let match = singleSpaceLine.firstMatch(in: line, range: range) {
                result.append(Listed(hash: group(match, 1).lowercased(), name: group(match, 2)))
            } else if let hash = normalize(line), let defaultName {
                result.append(Listed(hash: hash, name: defaultName))
            } else if let match = sfvLine.firstMatch(in: line, range: range) {
                result.append(Listed(hash: group(match, 2).lowercased(), name: group(match, 1)))
            }
        }
        return result.filter { Algorithm.guess($0.hash) != nil && !$0.name.isEmpty }
    }

    /// Spätný zápis názvu z riadka so začiatočným „\“: \\ → \, \n → nový riadok, \r → návrat vozíka.
    static func unescapeName(_ name: String) -> String {
        var out = ""
        var pending = false
        for ch in name {
            if pending {
                pending = false
                switch ch {
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "\\": out.append("\\")
                default: out.append("\\"); out.append(ch)
                }
            } else if ch == "\\" {
                pending = true
            } else {
                out.append(ch)
            }
        }
        if pending { out.append("\\") }
        return out
    }

    /// Súbor „x.iso.sha256“ patrí súboru „x.iso“.
    static func defaultName(forList name: String) -> String? {
        let ext = (name as NSString).pathExtension.lowercased()
        guard ["sha256", "sha1", "md5", "sha512", "sha256sum", "sha1sum", "md5sum", "sha512sum"].contains(ext) else { return nil }
        let base = (name as NSString).deletingPathExtension
        return base.isEmpty ? nil : base
    }

    /// Formát GNU (`sha256sum -c` ho prečíta): „súčet  názov“.
    static func format(_ items: [(hash: String, name: String)]) -> String {
        items.map { "\($0.hash)  \($0.name)\n" }.joined()
    }

    /// Výstup príkazu na serveri („súčet  názov“ z coreutils, „súčet názov“ z md5 -r).
    /// Názov, ktorý sa vo výstupe objaví dvakrát, je konflikt (podstrčený riadok): nepatrí do `hashes`.
    static func parseRemote(_ output: String) -> (hashes: [String: String], conflicts: Set<String>) {
        var result: [String: String] = [:]
        var conflicts = Set<String>()
        for item in parseList(output, defaultName: nil, singleSpace: true) {
            if result[item.name] != nil || conflicts.contains(item.name) {
                result[item.name] = nil
                conflicts.insert(item.name)
            } else {
                result[item.name] = item.hash
            }
        }
        return (result, conflicts)
    }

    static func virusTotalURL(_ hash: String) -> URL? {
        URL(string: "https://www.virustotal.com/gui/file/\(hash)")
    }
}

// MARK: - Okno

/// Okno s kontrolnými súčtami označených súborov v paneli (lokálne alebo na serveri cez SSH).
final class ChecksumController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    static let fileLimit = 5000

    struct Row {
        /// Názov vzhľadom na priečinok panela (aj s podpriečinkom).
        let name: String
        var expected: String?
        var actual: String?
        var failed = false
    }

    let panel: NSWindow   // aj pre --dialog-snapshots
    private let table = NSTableView()
    private let algorithmPopup = NSPopUpButton()
    private let expectedField = NSTextField(string: "")
    private let status = NSTextField(labelWithString: "")
    private let spinner = StackSpinner()
    private let copyButton = NSButton()
    private let saveButton = NSButton()
    private let listButton = NSButton()
    private let virusButton = NSButton()
    private weak var parent: NSWindow?

    /// Priečinok panela: lokálna cesta alebo `server:/cesta`.
    private let folder: String
    private var rows: [Row] = []
    private var algorithm: Checksum.Algorithm = .sha256
    /// Súčty prišli zo súboru so súčtami – algoritmus je daný ním.
    private var fromList = false
    private var run = SizeRun()
    /// Priečinky, ktoré treba ešte prejsť (prechádzajú sa mimo hlavného vlákna).
    private var toWalk: (names: [String], directories: Set<String>)?
    /// Len pre testy: volá sa pred prechádzaním priečinkov (napodobnenie pomalého disku).
    static var walkHook: (() -> Void)?
    var selftestRows: [(name: String, actual: String?)] { rows.map { ($0.name, $0.actual) } }

    private var remote: RemoteLocation? { RemoteLocation(folder) }

    /// `names` sú názvy označených položiek v priečinku `folder`. Jeden súbor so súčtami sa rovno overí.
    init(folder: String, names: [String], directories: Set<String>) {
        self.folder = folder
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 460),
                         styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.minSize = NSSize(width: 740, height: 320)
        build()
        if names.count == 1, Checksum.isListFile(names[0]), !directories.contains(names[0]) {
            loadList(named: names[0])
        } else {
            if remote == nil && names.contains(where: directories.contains) {
                toWalk = (names, directories)
            } else {
                rows = names.filter { !directories.contains($0) }.prefix(Self.fileLimit).map { Row(name: $0) }
            }
            prefillFromClipboard()
            compute()
        }
    }

    private func build() {
        let title = NSTextField(labelWithString: L("Kontrolné súčty"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let place = NSTextField(labelWithString: L("V priečinku \(folder)"))
        place.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        place.textColor = .secondaryLabelColor
        place.lineBreakMode = .byTruncatingMiddle
        place.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for item in Checksum.Algorithm.allCases {
            algorithmPopup.addItem(withTitle: item.title)
            algorithmPopup.lastItem?.representedObject = item.rawValue
        }
        algorithmPopup.target = self
        algorithmPopup.action = #selector(algorithmChanged)
        expectedField.placeholderString = L("Očakávaný súčet – vložte ho napr. zo stránky na stiahnutie")
        expectedField.delegate = self
        expectedField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let algorithmLabel = NSTextField(labelWithString: L("Algoritmus:"))
        let compareLabel = NSTextField(labelWithString: L("Porovnať s:"))
        let options = NSStackView(views: [algorithmLabel, algorithmPopup, compareLabel, expectedField])
        options.orientation = .horizontal
        options.spacing = 8
        options.setCustomSpacing(18, after: algorithmPopup)

        for (id, heading, width) in [("name", L("Súbor"), 220.0), ("hash", L("Kontrolný súčet"), 360.0), ("result", L("Výsledok"), 120.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = heading
            column.width = width
            column.resizingMask = .userResizingMask
            table.addTableColumn(column)
        }
        table.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        table.rowHeight = 20
        table.dataSource = self
        table.delegate = self
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.init(1), for: .horizontal)

        func button(_ button: NSButton, _ title: String, _ action: Selector, tip: String? = nil) {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
            button.toolTip = tip
        }
        button(listButton, L("Overiť podľa súboru…"), #selector(chooseList),
               tip: L("Načíta súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …) a overí súbory v ňom uvedené"))
        button(virusButton, L("Hľadať na VirusTotal"), #selector(openVirusTotal),
               tip: L("Otvorí v prehliadači výsledok kontroly súboru podľa jeho súčtu. Súbor sa nikam neodosiela."))
        button(copyButton, L("Kopírovať"), #selector(copyTapped))
        button(saveButton, L("Uložiť…"), #selector(saveTapped), tip: L("Uloží súčty do súboru, ktorý prečíta aj sha256sum -c"))
        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
        close.bezelStyle = .rounded
        close.keyEquivalent = "\u{1b}"
        let bottom = NSStackView(views: [spinner, status, listButton, virusButton, copyButton, saveButton, close])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        let views: [NSView] = [title, place, options, scroll, bottom]
        let m: CGFloat = 18
        var constraints: [NSLayoutConstraint] = []
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            constraints.append(view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m))
            constraints.append(view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m))
        }
        constraints += [
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            place.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4),
            options.topAnchor.constraint(equalTo: place.bottomAnchor, constant: 10),
            scroll.topAnchor.constraint(equalTo: options.bottomAnchor, constant: 10),
            bottom.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ]
        NSLayoutConstraint.activate(constraints)
        panel.contentView = content
        panel.initialFirstResponder = expectedField
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    // MARK: Súbory

    /// Lokálne priečinky sa prejdú aj s podpriečinkami (skryté súbory a odkazy sa preskočia);
    /// na serveri sa počítajú len označené súbory.
    private static func expand(_ names: [String], directories: Set<String>, folder: String, run: SizeRun) -> [String] {
        var result: [String] = []
        for name in names {
            guard directories.contains(name) else { result.append(name); continue }
            if run.isCancelled { return [] }
            let base = URL(fileURLWithPath: (folder as NSString).appendingPathComponent(name), isDirectory: true)
            guard let walker = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.isRegularFileKey],
                                                              options: [.skipsHiddenFiles]) else { continue }
            // Enumerator vracia skutočnú cestu (/private/tmp namiesto /tmp), preto sa porovnáva s realpath.
            let real = realpath(base.path, nil).map { pointer -> String in
                defer { free(pointer) }
                return String(cString: pointer)
            } ?? base.path
            var found: [String] = []
            for case let url as URL in walker where (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true {
                let full = url.path
                let inner = full.hasPrefix(real + "/") ? String(full.dropFirst(real.count + 1))
                    : full.hasPrefix(base.path + "/") ? String(full.dropFirst(base.path.count + 1)) : url.lastPathComponent
                if run.isCancelled { return [] }
                found.append(name + "/" + inner)
                if result.count + found.count >= Self.fileLimit { break }
            }
            result += found.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            if result.count >= Self.fileLimit { break }
        }
        return Array(result.prefix(Self.fileLimit))
    }

    private func localPath(_ name: String) -> String {
        (folder as NSString).appendingPathComponent(name)
    }

    // MARK: Výpočet

    private func compute() {
        run.cancel()
        run = SizeRun()
        let run = self.run
        let algorithm = self.algorithm
        for index in rows.indices {
            rows[index].actual = nil
            rows[index].failed = false
        }
        table.reloadData()
        updateState()
        if let toWalk {
            spinner.startAnimation(nil)
            status.stringValue = L("Počítam…")
            let folder = self.folder
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                Self.walkHook?()
                let found = Self.expand(toWalk.names, directories: toWalk.directories, folder: folder, run: run)
                DispatchQueue.main.async {
                    guard let self, !run.isCancelled else { return }
                    self.toWalk = nil
                    self.rows = found.map { Row(name: $0) }
                    if found.isEmpty { self.spinner.stopAnimation(nil) }
                    self.compute()
                }
            }
            return
        }
        guard !rows.isEmpty else { return }
        spinner.startAnimation(nil)

        if let remote {
            // Názov s novým riadkom by na serveri (BSD) vyrobil falošný riadok so súčtom: na server sa neposiela.
            var skipped = 0
            for index in rows.indices where rows[index].name.contains("\n") || rows[index].name.contains("\r") {
                rows[index].failed = true
                skipped += 1
            }
            let names = rows.filter { !$0.failed }.map { SSH.quote($0.name) }.joined(separator: " ")
            let note = skipped > 0 ? L("Súbory s novým riadkom v názve sa na serveri nepočítajú: \(skipped)") : nil
            if names.isEmpty { finish(run, message: note); return }
            guard let command = algorithm.remoteCommand(directory: remote.path.isEmpty ? "." : remote.path, quotedNames: names) else {
                finish(run, message: L("\(algorithm.title) sa na serveri počítať nedá – zvoľte SHA-256, SHA-1, MD5 alebo SHA-512."))
                return
            }
            status.stringValue = L("Počítam na serveri…")
            remoteTask?.cancel()
            remoteTask = SSH.run(host: remote.host, command: command) { [weak self] _, output in
                guard let self, !run.isCancelled else { return }
                let found = Checksum.parseRemote(output)
                for index in self.rows.indices where !(self.rows[index].name.contains("\n") || self.rows[index].name.contains("\r")) {
                    self.rows[index].actual = found.hashes[self.rows[index].name]
                    self.rows[index].failed = self.rows[index].actual == nil
                }
                self.finish(run, message: note)
            }
            return
        }

        let names = rows.map(\.name)
        let paths = names.map(localPath)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            for (index, path) in paths.enumerated() {
                if run.isCancelled { return }
                DispatchQueue.main.async {
                    guard let self, !run.isCancelled else { return }
                    self.status.stringValue = paths.count > 1 ? L("Počítam \(index + 1) z \(paths.count)…") : L("Počítam…")
                }
                let value = Checksum.file(path, algorithm, cancelled: { run.isCancelled })
                DispatchQueue.main.async {
                    guard let self, !run.isCancelled, index < self.rows.count else { return }
                    self.rows[index].actual = value
                    self.rows[index].failed = value == nil
                    self.table.reloadData(forRowIndexes: [index], columnIndexes: IndexSet(0..<3))
                }
            }
            DispatchQueue.main.async { self?.finish(run, message: nil) }
        }
    }

    private func finish(_ run: SizeRun, message: String?) {
        guard !run.isCancelled else { return }
        spinner.stopAnimation(nil)
        table.reloadData()
        updateState(message: message)
    }

    /// Súčet z poľa „Porovnať s“ platí pre všetky súbory bez súčtu zo súboru so súčtami.
    private var typedExpected: String? { Checksum.normalize(expectedField.stringValue) }

    private func expected(_ row: Row) -> String? { row.expected ?? typedExpected }

    private enum Verdict { case pending, match, mismatch, missing, none }

    private func verdict(_ row: Row) -> Verdict {
        if row.failed { return .missing }
        guard let actual = row.actual else { return .pending }
        guard let wanted = expected(row) else { return .none }
        return actual == wanted ? .match : .mismatch
    }

    private func updateState(message: String? = nil) {
        let selected = selectedRows()
        copyButton.isEnabled = rows.contains { $0.actual != nil }
        saveButton.isEnabled = remote == nil && copyButton.isEnabled
        virusButton.isEnabled = algorithm.virusTotal && selected.count == 1 && rows[selected[0]].actual != nil
        algorithmPopup.isEnabled = !fromList
        listButton.isEnabled = remote == nil
        if let message {
            status.stringValue = message
            return
        }
        if toWalk != nil { return }
        let verdicts = rows.map(verdict)
        if verdicts.contains(.pending) { return }
        let match = verdicts.filter { $0 == .match }.count
        let mismatch = verdicts.filter { $0 == .mismatch }.count
        let missing = verdicts.filter { $0 == .missing }.count
        var parts: [String] = []
        if mismatch > 0 { parts.append(L("nezhoduje sa: \(mismatch)")) }
        if missing > 0 { parts.append(L("nedá sa prečítať: \(missing)")) }
        if match > 0 { parts.append(L("zhoduje sa: \(match)")) }
        if rows.isEmpty {
            status.stringValue = L("Žiadne súbory.")
        } else if match + mismatch == 0 && missing == 0 {
            status.stringValue = rows.count == 1 ? L("Hotovo. Na porovnanie vložte očakávaný súčet.")
                : L("Hotovo, súborov: \(rows.count).")
        } else if mismatch == 0 && missing == 0 {
            status.stringValue = rows.count == 1 ? L("✓ Súčet sa zhoduje.") : L("✓ Všetky súčty sa zhodujú (\(match)).")
        } else {
            status.stringValue = "✗ " + parts.joined(separator: ", ")
        }
    }

    // MARK: Akcie

    @objc private func algorithmChanged() {
        guard let raw = algorithmPopup.selectedItem?.representedObject as? String,
              let chosen = Checksum.Algorithm(rawValue: raw), chosen != algorithm else { return }
        algorithm = chosen
        compute()
    }

    private func select(_ chosen: Checksum.Algorithm) {
        algorithm = chosen
        algorithmPopup.selectItem(at: Checksum.Algorithm.allCases.firstIndex(of: chosen) ?? 0)
    }

    func controlTextDidChange(_ obj: Notification) {
        // Vložený súčet inej dĺžky prepne algoritmus (64 znakov = SHA-256, 32 = MD5 …).
        if !fromList, let typed = typedExpected, let guessed = Checksum.Algorithm.guess(typed), guessed != algorithm {
            select(guessed)
            compute()
            return
        }
        table.reloadData()
        updateState()
    }

    private func prefillFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string), text.count <= 200,
              let hash = Checksum.normalize(text), hash.count >= 32, let guessed = Checksum.Algorithm.guess(hash) else { return }
        expectedField.stringValue = hash
        select(guessed)
    }

    @objc private func chooseList() {
        let open = NSOpenPanel()
        open.directoryURL = URL(fileURLWithPath: folder, isDirectory: true)
        open.canChooseDirectories = false
        open.message = L("Vyberte súbor so súčtami (SHA256SUMS, súbor.iso.sha256 …)")
        open.beginSheetModal(for: panel) { [weak self] response in
            guard response == .OK, let url = open.url, let self else { return }
            let directory = url.deletingLastPathComponent().path
            if directory != (self.folder as NSString).standardizingPath {
                self.status.stringValue = L("Súbor so súčtami musí byť v priečinku panela.")
                return
            }
            self.loadList(named: url.lastPathComponent)
        }
    }

    private func loadList(named name: String) {
        let apply: (String?) -> Void = { [weak self] text in
            guard let self else { return }
            let items = Checksum.parseList(text ?? "", defaultName: Checksum.defaultName(forList: name))
            if self.toWalk != nil {   // súbor so súčtami vybraný, kým sa ešte prechádzali priečinky
                self.toWalk = nil
                self.run.cancel()
                self.spinner.stopAnimation(nil)
            }
            guard let first = items.first, let guessed = Checksum.Algorithm.guess(first.hash) else {
                self.rows = []
                self.table.reloadData()
                self.updateState(message: L("V súbore „\(name)“ sa nenašli žiadne súčty."))
                return
            }
            // Názvy s „..“ alebo absolútnou cestou zo súboru nepreberáme – overujú sa len súbory v tomto priečinku.
            let safe = items.filter { !$0.name.hasPrefix("/") && !$0.name.split(separator: "/").contains("..") }
            self.fromList = true
            self.select(guessed)
            self.expectedField.stringValue = ""
            self.expectedField.isEnabled = false
            self.expectedField.placeholderString = L("Súčty sú zo súboru „\(name)“")
            self.rows = safe.prefix(Self.fileLimit).map { Row(name: $0.name, expected: $0.hash) }
            self.compute()
        }
        if let remote {
            let directory = remote.path.isEmpty ? "." : remote.path
            SSH.run(host: remote.host, command: "cd -- \(SSH.quote(SSHCopy.remotePath(directory))) && head -c 1048576 -- \(SSH.quote(name))") { _, output in
                apply(output)
            }
        } else {
            // Len obyčajný súbor (rúra by čítanie zastavila, odkaz na zariadenie by nemal koniec) a najviac 1 MB.
            let path = localPath(name)
            var data: Data?
            if Checksum.isRegular(path), let handle = FileHandle(forReadingAtPath: path) {
                data = try? handle.read(upToCount: (1 << 20) + 1)
                try? handle.close()
            }
            apply(data.flatMap { $0.count <= 1 << 20 ? String(data: $0, encoding: .utf8) ?? String(data: $0, encoding: .isoLatin1) : nil })
        }
    }

    private func selectedRows() -> [Int] {
        table.selectedRowIndexes.filter { $0 < rows.count }
    }

    private func linesForCopy() -> [(hash: String, name: String)] {
        let chosen = selectedRows()
        let source = chosen.isEmpty ? Array(rows.indices) : chosen
        return source.compactMap { index in rows[index].actual.map { (hash: $0, name: rows[index].name) } }
    }

    @objc private func copyTapped() {
        let lines = linesForCopy()
        guard !lines.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(lines.count == 1 ? lines[0].hash : Checksum.format(lines), forType: .string)
        status.stringValue = lines.count == 1 ? L("Súčet je v schránke.") : L("Súčty sú v schránke (\(lines.count)).")
    }

    @objc private func saveTapped() {
        let lines = rows.compactMap { row in row.actual.map { (hash: $0, name: row.name) } }
        guard !lines.isEmpty else { return }
        let save = NSSavePanel()
        save.directoryURL = URL(fileURLWithPath: folder, isDirectory: true)
        let suffix = algorithm.rawValue
        save.nameFieldStringValue = lines.count == 1 ? "\((lines[0].name as NSString).lastPathComponent).\(suffix)"
            : "\(algorithm.rawValue.uppercased())SUMS"
        save.beginSheetModal(for: panel) { [weak self] response in
            guard response == .OK, let url = save.url, let self else { return }
            do {
                try Data(Checksum.format(lines).utf8).write(to: url, options: .atomic)
                self.status.stringValue = L("Uložené do „\(url.lastPathComponent)“.")
            } catch {
                self.status.stringValue = error.localizedDescription
            }
        }
    }

    @objc private func openVirusTotal() {
        let chosen = selectedRows()
        guard chosen.count == 1, algorithm.virusTotal, let hash = rows[chosen[0]].actual,
              let url = Checksum.virusTotalURL(hash) else { return }
        NSWorkspace.shared.open(url)
    }

    /// Výpočet na serveri; po zatvorení okna sa ssh ukončí.
    private var remoteTask: SSH.Task?

    func selftestClose() { closeTapped() }

    @objc private func closeTapped() {
        run.cancel()
        remoteTask?.cancel()
        parent?.endSheet(panel)
    }

    // MARK: Tabuľka

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableViewSelectionDidChange(_ notification: Notification) { updateState() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < rows.count, let id = tableColumn?.identifier.rawValue else { return nil }
        let item = rows[row]
        var text = ""
        var color = NSColor.labelColor
        switch id {
        case "name":
            text = item.name
        case "hash":
            text = item.actual ?? (item.failed ? "" : "…")
            color = item.actual == nil ? .secondaryLabelColor : .labelColor
        default:
            switch verdict(item) {
            case .match: text = L("✓ zhoduje sa"); color = .systemGreen
            case .mismatch: text = L("✗ nezhoduje sa"); color = .systemRed
            case .missing: text = remote == nil ? L("nedá sa prečítať") : L("chýba alebo sa nedá prečítať"); color = .systemRed
            case .pending, .none: text = ""
            }
        }
        let label = NSTextField(labelWithString: text)
        label.textColor = color
        label.lineBreakMode = id == "hash" ? .byTruncatingTail : .byTruncatingMiddle
        if id == "hash" { label.font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular) }
        label.toolTip = id == "hash" ? (item.actual.map { $0 + (expected(item).map { "\n" + L("očakávaný: ") + $0 } ?? "") }) : text
        label.isSelectable = id == "hash"
        let cell = NSTableCellView()
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
#endif
