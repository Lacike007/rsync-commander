#if canImport(AppKit)
import AppKit

/// Porovnanie dvoch súborov podľa obsahu: textové riadok po riadku (diff -u, farebne), binárne bajt po bajte (cmp).
/// Ak je nainštalovaný nástroj na porovnávanie (VS Code, BBEdit, Kaleidoscope), okno ponúkne otvoriť súbory v ňom.
/// To isté robí okno pre Linux a Windows (FileDiffDialog v linux/rsync_commander.py).
enum FileDiff {
    static let sizeLimit = 50 * 1024 * 1024
    static let outputLimit = 2 * 1024 * 1024

    enum Result: Equatable {
        case same
        case text(String)
        case binary(String)
        case failed(String)
    }

    /// Dvojica súborov z panelov: dva označené v aktívnom, alebo jeden v aktívnom a jeden (alebo rovnomenný) v druhom.
    static func pair(active: [FileEntry], passive: [FileEntry], passiveFolder: String) -> (String, String)? {
        let files = active.filter { !$0.isDirectory }
        if files.count == 2 { return (files[0].path, files[1].path) }
        guard files.count == 1 else { return nil }
        // Rovnomenný súbor v druhom paneli má prednosť (kurzor tam stojí vždy na niečom), inak súbor pod kurzorom.
        if !passiveFolder.isEmpty {
            let twin = (passiveFolder as NSString).appendingPathComponent(files[0].name)
            var isDirectory: ObjCBool = false
            if twin != files[0].path, FileManager.default.fileExists(atPath: twin, isDirectory: &isDirectory), !isDirectory.boolValue {
                return (files[0].path, twin)
            }
        }
        let others = passive.filter { !$0.isDirectory }
        return others.count == 1 && others[0].path != files[0].path ? (files[0].path, others[0].path) : nil
    }

    static func isText(_ path: String) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: 8192)) ?? Data()
        return !head.contains(0)
    }

    private static func run(_ tool: String, _ arguments: [String]) -> (Int32, String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return (-1, "") }
        var data = Data()
        while true {
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            if data.count < outputLimit { data.append(chunk) }
        }
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data.prefix(outputLimit), as: UTF8.self))
    }

    static func compare(_ left: String, _ right: String) -> Result {
        for path in [left, right] {
            // Cez odkaz na skutočný súbor; FIFO či zariadenie by porovnanie zaseklo.
            let real = (path as NSString).resolvingSymlinksInPath
            guard Checksum.isRegular(path),
                  let size = (try? FileManager.default.attributesOfItem(atPath: real))?[.size] as? Int else {
                return .failed(L("Súbor „\((path as NSString).lastPathComponent)“ sa nedá prečítať."))
            }
            if size > sizeLimit { return .failed(L("Súbor „\((path as NSString).lastPathComponent)“ je na porovnanie priveľký (viac ako 50 MB).")) }
        }
        if isText(left) && isText(right) {
            let (status, output) = run("/usr/bin/diff", ["-u", "--label", (left as NSString).lastPathComponent,
                                                         "--label", (right as NSString).lastPathComponent, "--", left, right])
            switch status {
            case 0: return .same
            case 1: return .text(output)
            default: break
            }
        }
        let (status, output) = run("/usr/bin/cmp", ["--", left, right])
        switch status {
        case 0: return .same
        case 1: return .binary(output.hasPrefix("cmp: EOF on ") ? L("Jeden súbor je začiatkom druhého, druhý je dlhší.")
                               : L("Súbory sa líšia: \(firstDifference(output) ?? output.trimmingCharacters(in: .whitespacesAndNewlines))"))
        default: return .failed(output.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }

    /// „a b differ: char 1234, line 5“ → „od bajtu 1234“.
    private static func firstDifference(_ output: String) -> String? {
        guard let range = output.range(of: #"(char|byte) (\d+)"#, options: [.regularExpression, .backwards]) else { return nil }
        let number = output[range].split(separator: " ").last.map(String.init) ?? ""
        return L("prvý rozdiel je na bajte \(number)")
    }

    /// Nástroje na porovnávanie, ktoré tu sú: (názov, príkaz).
    static var tools: [(name: String, command: [String])] {
        var found: [(String, [String])] = []
        if let vscode = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") {
            let code = vscode.appendingPathComponent("Contents/Resources/app/bin/code").path
            if FileManager.default.isExecutableFile(atPath: code) { found.append(("Visual Studio Code", [code, "--diff"])) }
        }
        for (name, path) in [("BBEdit", "/usr/local/bin/bbdiff"), ("Kaleidoscope", "/usr/local/bin/ksdiff"),
                             ("Kaleidoscope", "/opt/homebrew/bin/ksdiff")] where FileManager.default.isExecutableFile(atPath: path) {
            if !found.contains(where: { $0.0 == name }) { found.append((name, [path])) }
        }
        return found
    }

    /// Farebný výpis diff -u: pridané zelené, odobraté červené, hlavičky úsekov modré.
    static func attributed(_ diff: String) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize + 1, weight: .regular)
        let result = NSMutableAttributedString()
        for line in diff.split(separator: "\n", omittingEmptySubsequences: false) {
            var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
            if line.hasPrefix("+++") || line.hasPrefix("---") {
                attributes[.foregroundColor] = NSColor.secondaryLabelColor
            } else if line.hasPrefix("@@") {
                attributes[.foregroundColor] = NSColor.systemBlue
            } else if line.hasPrefix("+") {
                attributes[.foregroundColor] = NSColor.systemGreen
                attributes[.backgroundColor] = NSColor.systemGreen.withAlphaComponent(0.12)
            } else if line.hasPrefix("-") {
                attributes[.foregroundColor] = NSColor.systemRed
                attributes[.backgroundColor] = NSColor.systemRed.withAlphaComponent(0.12)
            }
            result.append(NSAttributedString(string: line + "\n", attributes: attributes))
        }
        return result
    }
}

final class FileDiffController: NSObject {
    let panel: NSWindow   // aj pre --dialog-snapshots
    private let left: String
    private let right: String
    private let textView = NSTextView()
    private let status = NSTextField(labelWithString: "")
    private let spinner = StackSpinner()
    private let toolPopup = NSPopUpButton()
    private weak var parent: NSWindow?

    init(left: String, right: String) {
        self.left = left
        self.right = right
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 560),
                         styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.minSize = NSSize(width: 560, height: 320)
        build()
        compare()
    }

    private func build() {
        let title = NSTextField(labelWithString: L("Porovnať súbory"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        func path(_ prefix: String, _ text: String, _ color: NSColor) -> NSTextField {
            let label = NSTextField(labelWithString: "\(prefix) \(text)")
            label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = color
            label.lineBreakMode = .byTruncatingMiddle
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return label
        }
        let first = path("−", left, .systemRed)
        let second = path("+", right, .systemGreen)

        textView.isEditable = false
        textView.isRichText = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = true
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.autoresizingMask = [.width]
        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.borderType = .bezelBorder

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.init(1), for: .horizontal)

        let tools = FileDiff.tools
        toolPopup.pullsDown = true
        toolPopup.addItem(withTitle: L("Otvoriť v…"))
        for tool in tools {
            toolPopup.addItem(withTitle: tool.name)
            toolPopup.lastItem?.representedObject = tool.command
            toolPopup.lastItem?.target = self
            toolPopup.lastItem?.action = #selector(openInTool(_:))
        }
        toolPopup.isHidden = tools.isEmpty
        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
        close.bezelStyle = .rounded
        close.keyEquivalent = "\u{1b}"
        let bottom = NSStackView(views: [spinner, status, toolPopup, close])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        let views: [NSView] = [title, first, second, scroll, bottom]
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
            first.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),
            second.topAnchor.constraint(equalTo: first.bottomAnchor, constant: 2),
            scroll.topAnchor.constraint(equalTo: second.bottomAnchor, constant: 10),
            bottom.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ]
        NSLayoutConstraint.activate(constraints)
        panel.contentView = content
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    private func compare() {
        spinner.startAnimation(nil)
        status.stringValue = L("Porovnávam…")
        let (left, right) = (self.left, self.right)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = FileDiff.compare(left, right)
            DispatchQueue.main.async { [weak self] in self?.show(result) }
        }
    }

    private func show(_ result: FileDiff.Result) {
        spinner.stopAnimation(nil)
        switch result {
        case .same:
            status.stringValue = L("✓ Súbory sú rovnaké.")
            status.textColor = .systemGreen
        case .text(let diff):
            let added = diff.split(separator: "\n").filter { $0.hasPrefix("+") && !$0.hasPrefix("+++") }.count
            let removed = diff.split(separator: "\n").filter { $0.hasPrefix("-") && !$0.hasPrefix("---") }.count
            status.stringValue = L("Riadky navyše: \(added), chýbajúce: \(removed)")
                + (diff.utf8.count >= FileDiff.outputLimit ? " " + L("(výpis je skrátený)") : "")
            textView.textStorage?.setAttributedString(FileDiff.attributed(diff))
        case .binary(let text):
            status.stringValue = "✗ " + text
            status.textColor = .systemRed
        case .failed(let text):
            status.stringValue = text
            status.textColor = .systemRed
        }
    }

    @objc private func openInTool(_ sender: NSMenuItem) {
        guard let command = sender.representedObject as? [String], let tool = command.first else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = Array(command.dropFirst()) + [left, right]
        try? process.run()
    }

    @objc private func closeTapped() {
        parent?.endSheet(panel)
    }
}
#endif
