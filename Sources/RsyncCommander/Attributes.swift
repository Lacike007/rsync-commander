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
    }

    static let limit = 100_000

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
    static func expand(_ paths: [String], recursive: Bool) -> [String] {
        var result: [String] = []
        for path in paths {
            result.append(path)
            guard recursive else { continue }
            // attributesOfItem nenasleduje odkaz: do priečinka cez odkaz sa nevchádza.
            guard (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType == .typeDirectory,
                  let walker = FileManager.default.enumerator(atPath: path) else { continue }
            for case let inner as String in walker {
                result.append((path as NSString).appendingPathComponent(inner))
                if result.count >= limit { return result }
            }
        }
        return result
    }

    static func apply(_ paths: [String], _ options: Options) -> Outcome {
        var outcome = Outcome()
        for path in expand(paths, recursive: options.recursive) {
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
        datePicker.dateValue = (try? FileManager.default.attributesOfItem(atPath: paths[0])[.modificationDate] as? Date) ?? Date()
        let dateRow = NSStackView(views: [datePopup, datePicker])
        dateRow.orientation = .horizontal
        for popup in [readOnlyPopup, hiddenPopup, executablePopup] {
            popup.addItems(withTitles: [L("Nemeniť"), L("Zapnúť"), L("Vypnúť")])
            popup.target = self
            popup.action = #selector(changed)
        }
        let hasFolders = paths.contains { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0, isDirectory: &d) && d.boolValue }
        recursiveToggle.isEnabled = hasFolders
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
        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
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

    @objc private func applyTapped() {
        let outcome = Attributes.apply(paths, options)
        var text = L("Zmenené: \(outcome.changed)")
        if outcome.withoutExif > 0 { text += " · " + L("bez dátumu v EXIF: \(outcome.withoutExif)") }
        if !outcome.failed.isEmpty {
            text += " · " + L("nepodarilo sa: \(outcome.failed.count) (napr. \((outcome.failed[0] as NSString).lastPathComponent))")
        }
        status.stringValue = text
        onChange?()
    }

    @objc private func closeTapped() {
        parent?.endSheet(panel)
    }
}
#endif
