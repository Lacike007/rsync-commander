#if canImport(AppKit)
import AppKit
import ImageIO

/// Hromadná zmena dátumu zmeny a atribútov (len na čítanie, skrytý, spustiteľný) označených položiek,
/// voliteľne aj obsahu priečinkov. Dátum sa dá vziať aj z EXIF fotky (dátum fotenia).
/// To isté robí okno pre Linux a Windows (AttributesDialog v linux/rsync_commander.py).
enum Attributes {
    enum Switch: Int { case keep = 0, on, off }

    enum DateChoice: Equatable {
        case keep, now, exif
        case fixed(Date)
    }

    struct Options {
        var date: DateChoice = .keep
        var readOnly: Switch = .keep
        var hidden: Switch = .keep
        var executable: Switch = .keep
        var recursive = false
    }

    struct Outcome: Equatable {
        var changed = 0
        /// Fotky bez dátumu v EXIF (pri voľbe „podľa EXIF“).
        var withoutExif = 0
        var failed: [String] = []
        var stopped = false
    }

    /// Priebeh a zastavenie zmeny, ktorá beží mimo hlavného vlákna (okno ho číta časovačom).
    final class Run {
        private let lock = NSLock()
        private var stop = false
        private var state = (done: 0, total: 0, changed: 0)
        private var result: Outcome?

        var isStopped: Bool { lock.withLock { stop } }
        func cancel() { lock.withLock { stop = true } }
        /// `total` 0 = ešte sa zostavuje zoznam a `done` je počet nájdených.
        var progress: (done: Int, total: Int, changed: Int) {
            get { lock.withLock { state } }
            set { lock.withLock { state = newValue } }
        }
        var outcome: Outcome? {
            get { lock.withLock { result } }
            set { lock.withLock { result = newValue } }
        }
    }

    static let limit = 100_000
    /// Len pre testy: volá sa pred každou položkou (napodobnenie pomalého disku).
    static var beforeItem: ((String) -> Void)?

    /// Dátum fotenia z EXIF (DateTimeOriginal, inak DateTimeDigitized); čas je miestny ako vo fotoaparáte.
    static func exifDate(_ path: String) -> Date? {
        guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let text = (exif[kCGImagePropertyExifDateTimeOriginal] ?? exif[kCGImagePropertyExifDateTimeDigitized]) as? String
        else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return formatter.date(from: text)
    }

    /// Označené položky a pri `recursive` aj všetko v priečinkoch (odkazy sa neprechádzajú).
    static func expand(_ paths: [String], recursive: Bool, run: Run? = nil) -> [String] {
        var result: [String] = []
        for path in paths {
            if run?.isStopped == true { break }
            result.append(path)
            guard recursive else { continue }
            // attributesOfItem nenasleduje odkaz: do priečinka cez odkaz sa nevchádza.
            guard (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeDirectory,
                  let walker = FileManager.default.enumerator(atPath: path) else { continue }
            for case let inner as String in walker {
                if run?.isStopped == true { return result }
                run?.progress = (result.count, 0, 0)
                result.append((path as NSString).appendingPathComponent(inner))
                if result.count >= limit { return result }
            }
        }
        return result
    }

    static func apply(_ paths: [String], _ options: Options, run: Run? = nil) -> Outcome {
        var outcome = Outcome()
        // Zoznam sa zostaví celý pred prvou zmenou: čo pribudne počas behu, sa už nemení.
        let items = expand(paths, recursive: options.recursive, run: run)
        for (index, path) in items.enumerated() {
            if run?.isStopped == true { break }
            run?.progress = (index, items.count, outcome.changed)
            beforeItem?(path)
            guard let info = try? FileManager.default.attributesOfItem(atPath: path),
                  info[.type] as? FileAttributeType != .typeSymbolicLink else { continue }
            let isDirectory = info[.type] as? FileAttributeType == .typeDirectory
            var changes: [FileAttributeKey: Any] = [:]
            switch options.date {
            case .keep: break
            case .now: changes[.modificationDate] = Date()
            case .fixed(let date): changes[.modificationDate] = date
            case .exif:
                if !isDirectory {
                    if let date = exifDate(path) { changes[.modificationDate] = date } else { outcome.withoutExif += 1 }
                }
            }
            var mode = (info[.posixPermissions] as? Int) ?? 0o644
            let original = mode
            switch options.readOnly {
            case .on: mode &= ~0o222
            case .off: mode |= 0o200
            case .keep: break
            }
            if !isDirectory {
                switch options.executable {
                // Spustiteľný pre tých, čo smú čítať (ako chmod +x pri bežnej masce).
                case .on: mode |= 0o100 | (mode & 0o040 != 0 ? 0o010 : 0) | (mode & 0o004 != 0 ? 0o001 : 0)
                case .off: mode &= ~0o111
                case .keep: break
                }
            }
            if mode != original { changes[.posixPermissions] = mode }
            // Všetko cez súbor otvorený bez nasledovania odkazu (podstrčený odkaz nič mimo nezmení);
            // dátum skôr než práva, kým sa ešte smie.
            var ok = !changes.isEmpty || options.hidden != .keep ? false : true
            let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            if fd >= 0 {
                var now = stat()
                let kind = fstat(fd, &now) == 0 ? now.st_mode & S_IFMT : 0
                // Ten istý súbor ako pri prvom pohľade (zariadenie a inode) – inak ho medzitým niekto podstrčil.
                let same = (info[.systemNumber] as? Int).map { Int(now.st_dev) == $0 } ?? false
                    && (info[.systemFileNumber] as? Int).map { Int(now.st_ino) == $0 } ?? false
                if same, kind == S_IFREG || kind == S_IFDIR {
                    ok = true
                    if let date = changes[.modificationDate] as? Date {
                        let seconds = date.timeIntervalSince1970
                        var times = [timespec(tv_sec: 0, tv_nsec: Int(UTIME_OMIT)),
                                     timespec(tv_sec: Int(seconds.rounded(.down)), tv_nsec: Int((seconds - seconds.rounded(.down)) * 1e9))]
                        if futimens(fd, &times) != 0 { ok = false }
                    }
                    if ok, let mode = changes[.posixPermissions] as? Int, fchmod(fd, mode_t(mode)) != 0 { ok = false }
                    if ok, options.hidden != .keep {
                        let flags = options.hidden == .on ? now.st_flags | UInt32(UF_HIDDEN) : now.st_flags & ~UInt32(UF_HIDDEN)
                        if fchflags(fd, flags) != 0 { ok = false }
                    }
                }
                close(fd)
            }
            if !ok, !changes.isEmpty || options.hidden != .keep { outcome.failed.append(path) }
            if ok, !changes.isEmpty || options.hidden != .keep { outcome.changed += 1 }
        }
        outcome.stopped = run?.isStopped == true
        return outcome
    }
}

final class AttributesController: NSObject {
    let panel: NSWindow   // aj pre --dialog-snapshots
    private let paths: [String]
    private let datePopup = NSPopUpButton()
    private let datePicker = NSDatePicker()
    private let readOnlyPopup = NSPopUpButton()
    private let hiddenPopup = NSPopUpButton()
    private let executablePopup = NSPopUpButton()
    private let recursiveToggle = NSButton(checkboxWithTitle: L("Aj všetko v označených priečinkoch"), target: nil, action: nil)
    private let status = NSTextField(wrappingLabelWithString: "")
    private let applyButton = NSButton()
    private let closeButton = NSButton()
    private(set) var run: Attributes.Run?
    private var poll: Timer?
    private var stoppedAt = Date.distantPast
    private var locked: [NSControl] = []
    private weak var parent: NSWindow?
    var onChange: (() -> Void)?

    init(paths: [String]) {
        self.paths = paths
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 480, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        build()
    }

    private func build() {
        let title = NSTextField(labelWithString: L("Zmeniť dátum a atribúty"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let names = paths.map { ($0 as NSString).lastPathComponent }
        let summary = NSTextField(labelWithString: names.count == 1 ? names[0] : L("položiek: \(names.count)"))
        summary.textColor = .secondaryLabelColor
        summary.lineBreakMode = .byTruncatingMiddle
        datePopup.addItems(withTitles: [L("Nemeniť"), L("Teraz"), L("Podľa EXIF (dátum fotenia)"), L("Nastaviť na:")])
        datePopup.target = self
        datePopup.action = #selector(changed)
        datePicker.datePickerElements = [.yearMonthDay, .hourMinuteSecond]
        datePicker.dateValue = Date()
        let dateRow = NSStackView(views: [datePopup, datePicker])
        dateRow.orientation = .horizontal
        for popup in [readOnlyPopup, hiddenPopup, executablePopup] {
            popup.addItems(withTitles: [L("Nemeniť"), L("Zapnúť"), L("Vypnúť")])
            popup.target = self
            popup.action = #selector(changed)
        }
        recursiveToggle.isEnabled = false
        readCurrent()
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: L("Dátum zmeny:")), dateRow],
            [NSTextField(labelWithString: L("Len na čítanie:")), readOnlyPopup],
            [NSTextField(labelWithString: L("Skrytý:")), hiddenPopup],
            [NSTextField(labelWithString: L("Spustiteľný:")), executablePopup],
            [NSGridCell.emptyContentView, recursiveToggle],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowSpacing = 8
        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        let close = closeButton
        close.title = L("Zavrieť")
        close.target = self
        close.action = #selector(closeTapped)
        close.bezelStyle = .rounded
        close.keyEquivalent = "\u{1b}"
        applyButton.title = L("Použiť")
        applyButton.bezelStyle = .rounded
        applyButton.target = self
        applyButton.action = #selector(applyTapped)
        applyButton.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [spacer, close, applyButton])
        let column = NSStackView(views: [title, summary, grid, status, bottom])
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
            status.widthAnchor.constraint(equalToConstant: 444),
            bottom.widthAnchor.constraint(equalToConstant: 444),
            summary.widthAnchor.constraint(lessThanOrEqualToConstant: 444),
        ])
        panel.contentView = content
        // Okno presne na obsah (pevná výška nechávala prázdne miesto a naťahovala riadky mriežky).
        content.layoutSubtreeIfNeeded()
        panel.setContentSize(content.fittingSize)
        changed()
    }

    /// Dátum prvej položky a či sú medzi nimi priečinky. Disk, ktorý neodpovedá, okno nezastaví.
    private func readCurrent() {
        let paths = self.paths, initial = datePicker.dateValue
        FileWork.run("attributes:\(ObjectIdentifier(self))", { () -> (date: Date?, folders: Bool) in
            let date = (try? FileManager.default.attributesOfItem(atPath: paths[0]))?[.modificationDate] as? Date
            let folders = paths.contains { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0, isDirectory: &d) && d.boolValue }
            return (date, folders)
        }, slow: { [weak self] in
            self?.status.stringValue = L("Načítavam…")
        }, silent: { [weak self] in
            self?.status.stringValue = L("Disk neodpovedá")
        }, done: { [weak self] found in
            guard let self else { return }
            // Dátum, ktorý medzitým zadal používateľ, ostáva.
            if let date = found.date, self.datePicker.dateValue == initial { self.datePicker.dateValue = date }
            guard self.run == nil else {
                if found.folders { self.locked.append(self.recursiveToggle) }
                return
            }
            self.recursiveToggle.isEnabled = found.folders
            if [L("Načítavam…"), L("Disk neodpovedá")].contains(self.status.stringValue) { self.status.stringValue = "" }
        })
    }

    var selftestCurrent: (date: Date, folders: Bool, status: String) { (datePicker.dateValue, recursiveToggle.isEnabled, status.stringValue) }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    private func choice(_ popup: NSPopUpButton) -> Attributes.Switch {
        Attributes.Switch(rawValue: popup.indexOfSelectedItem) ?? .keep
    }

    private var options: Attributes.Options {
        var options = Attributes.Options()
        options.date = [.keep, .now, .exif, .fixed(datePicker.dateValue)][max(0, datePopup.indexOfSelectedItem)]
        options.readOnly = choice(readOnlyPopup)
        options.hidden = choice(hiddenPopup)
        options.executable = choice(executablePopup)
        options.recursive = recursiveToggle.state == .on && recursiveToggle.isEnabled
        return options
    }

    @objc private func changed() {
        datePicker.isEnabled = datePopup.indexOfSelectedItem == 3
        let current = options
        applyButton.isEnabled = current.date != .keep || current.readOnly != .keep || current.hidden != .keep || current.executable != .keep
    }

    /// Zmena beží mimo hlavného vlákna (pomalý alebo mŕtvy disk okno nezastaví); počas nej sa dá len zastaviť.
    @objc private func applyTapped() {
        guard run == nil else { return }
        let paths = self.paths, options = self.options
        let current = Attributes.Run()
        run = current
        let controls: [NSControl] = [datePopup, datePicker, readOnlyPopup, hiddenPopup, executablePopup, recursiveToggle, applyButton]
        locked = controls.filter(\.isEnabled)
        locked.forEach { $0.isEnabled = false }
        closeButton.title = L("Zastaviť")
        status.stringValue = L("položiek: \(paths.count)")
        DispatchQueue.global(qos: .userInitiated).async {
            current.outcome = Attributes.apply(paths, options, run: current)
        }
        // Aj počas listu (sheet) a sledovania myši.
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.showProgress() }
        RunLoop.main.add(timer, forMode: .common)
        poll = timer
    }

    private func showProgress() {
        guard let current = run else { return }
        guard let outcome = current.outcome else {
            if !current.isStopped {
                let progress = current.progress
                status.stringValue = progress.total > 0 ? L("\(progress.done) z \(progress.total)")
                    : L("položiek: \(max(progress.done, paths.count))")
            }
            return
        }
        poll?.invalidate()
        poll = nil
        run = nil
        locked.forEach { $0.isEnabled = true }
        closeButton.title = L("Zavrieť")
        changed()
        var text = L("Zmenené: \(outcome.changed)")
        if outcome.stopped { text = L("Zastavené.") + " " + text }
        if outcome.withoutExif > 0 { text += " · " + L("bez dátumu v EXIF: \(outcome.withoutExif)") }
        if !outcome.failed.isEmpty {
            text += " · " + L("nepodarilo sa: \(outcome.failed.count) (napr. \((outcome.failed[0] as NSString).lastPathComponent))")
        }
        status.stringValue = text
        onChange?()
    }

    /// Zavretie počas zmeny ju najprv zastaví a výsledok ostane v okne. Druhé zavretie (disk neodpovedá) okno
    /// zavrie: po rozrobenej položke sa už nič nemení.
    @objc private func closeTapped() {
        if let current = run, current.outcome == nil {
            if !current.isStopped {
                stoppedAt = Date()
                current.cancel()
                status.stringValue = L("Zastavuje sa… Ak disk neodpovedá, okno môžete zavrieť.")
                return
            }
            // Dvojklik na „Zastaviť“ nie je druhé zavretie.
            if Date().timeIntervalSince(stoppedAt) < 0.5 { return }
            poll?.invalidate()
            poll = nil
            onChange?()
        }
        showProgress()
        parent?.endSheet(panel)
    }

    var selftestState: (running: Bool, status: String) { (run != nil, status.stringValue) }
    func selftestApplyNow() {
        datePopup.selectItem(at: 1)
        changed()
        applyTapped()
    }
    func selftestClose() { closeTapped() }
}
#endif
