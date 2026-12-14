// „Prepísať a zmazať“ v okne na macOS: potvrdenie so súčtom a priebeh so zrušením. Jadro je v Shred.swift.
#if canImport(AppKit)
import AppKit

final class ShredFlow: NSObject, NSTextFieldDelegate {
    private let paths: [String]
    private let window: NSWindow
    private let finished: (String) -> Void
    private var answer = 0
    private var goButton: NSButton?
    private let field = NSTextField(string: "")
    private var cancelled = false
    private let lock = NSLock()
    /// Kým beží, drží sa sám (dialóg a vlákno naň len slabo odkazujú).
    private static var running: [ShredFlow] = []

    /// Spustí potvrdenie; `finished` dostane text do stavového riadka (aj pri chybách – tie ukáže zvlášť).
    static func start(paths: [String], window: NSWindow, finished: @escaping (String) -> Void) {
        let flow = ShredFlow(paths: paths, window: window, finished: finished)
        running.append(flow)
        flow.prepare()
    }

    private init(paths: [String], window: NSWindow, finished: @escaping (String) -> Void) {
        self.paths = paths
        self.window = window
        self.finished = finished
    }

    private func done(_ status: String) {
        finished(status)
        Self.running.removeAll { $0 === self }
    }

    private static func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }

    /// Plán, druh disku a Kôš na disku zistí mimo hlavného vlákna (diskutil chvíľu trvá).
    private func prepare() {
        let paths = paths
        DispatchQueue.global(qos: .userInitiated).async {
            let plan = Shred.plan(paths)
            let folder = (paths[0] as NSString).deletingLastPathComponent
            let info = Shred.diskInfo(folder)
            let trash = Shred.trashSummary(folder)
            DispatchQueue.main.async { self.confirm(plan: plan, info: info, trash: trash) }
        }
    }

    private func box(_ text: String, good: Bool) -> NSView {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        label.preferredMaxLayoutWidth = 304
        label.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 6
        container.layer?.borderWidth = 1
        let tint: NSColor = good ? .systemGreen : .systemOrange
        container.layer?.backgroundColor = tint.withAlphaComponent(0.16).cgColor
        container.layer?.borderColor = tint.withAlphaComponent(0.55).cgColor
        container.addSubview(label)
        container.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 320),
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
        ])
        return container
    }

    private func small(_ text: String) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        label.preferredMaxLayoutWidth = 320
        return label
    }

    /// Pre --dialog-snapshots: potvrdenie pre zadaný druh disku (bez spustenia).
    static func previewAlert(paths: [String], info: Shred.DiskInfo, trashCount: Int) -> NSAlert {
        let flow = ShredFlow(paths: paths, window: NSWindow(), finished: { _ in })
        return flow.makeAlert(plan: Shred.plan(paths), info: info, trash: ([], trashCount, Int64(trashCount) * 1_300_000)).alert
    }

    private func confirm(plan: Shred.Plan, info: Shred.DiskInfo, trash: (folders: [String], count: Int, bytes: Int64)) {
        let (alert, trashBox, plainIndex) = makeAlert(plan: plan, info: info, trash: trash)
        let answer = self.answer
        alert.beginSheetModal(for: window) { [self] response in
            if response == .alertFirstButtonReturn, Int(field.stringValue.trimmingCharacters(in: .whitespaces)) == answer {
                let full = trashBox.state == .on ? Shred.plan(paths, include: trash.folders) : plan
                self.run(full)
            } else if let plainIndex, response == plainIndex {
                self.deletePermanently()
            } else {
                self.done("")
            }
        }
    }

    private func makeAlert(plan: Shred.Plan, info: Shred.DiskInfo, trash: (folders: [String], count: Int, bytes: Int64))
        -> (alert: NSAlert, trashBox: NSButton, plainIndex: NSApplication.ModalResponse?) {
        let names = paths.map { ($0 as NSString).lastPathComponent }
        let unreliable = Shred.unreliable(info)
        let advice = Shred.advice(info)
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = paths.count == 1 ? L("Prepísať a zmazať „\(names[0])“?") : L("Prepísať a zmazať položky (\(paths.count))?")

        var views: [NSView] = advice.warnings.map { box($0, good: false) } + advice.good.map { box($0, good: true) }
        let files = plan.files.count
        var summary = L("Prepíše sa súborov: \(files) (\(Self.size(plan.total))).")
        if !plan.companions.isEmpty {
            summary += " " + L("Aj skryté súbory so značkami macOS (._meno): \(plan.companions.count).")
        }
        summary += " " + L("Priebeh uvidíte v okne, prepisovanie sa dá zrušiť.")
        views.append(small(summary))
        if !plan.hardlinks.isEmpty {
            views.append(small(L("Súbory s ďalším menom (pevný odkaz): \(plan.hardlinks.count) – neprepíšu sa, lebo by sa zničili aj pod druhým menom; zmaže sa len toto meno.")))
        }
        if !plan.problems.isEmpty {
            views.append(small(L("Vynechá sa:") + "\n" + plan.problems.prefix(4).joined(separator: "\n")))
        }
        let trashBox = NSButton(checkboxWithTitle: L("V Koši na tomto disku je \(trash.count) položiek (\(Self.size(trash.bytes))). Prepísať aj tie."),
                                target: nil, action: nil)
        if trash.count > 0 {
            views.append(trashBox)
        }
        let (question, answer) = Shred.captcha()
        self.answer = answer
        let prompt = NSTextField(labelWithString: L("Na potvrdenie napíšte výsledok:") + " " + question)
        prompt.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        field.placeholderString = "?"
        field.delegate = self
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 50).isActive = true
        let row = NSStackView(views: [prompt, field])
        row.orientation = .horizontal
        row.spacing = 8
        views.append(row)
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.frame = NSRect(origin: .zero, size: stack.fittingSize)
        alert.accessoryView = stack

        let go = alert.addButton(withTitle: unreliable ? L("Prepísať a zmazať aj tak") : L("Prepísať a zmazať"))
        go.hasDestructiveAction = true
        go.isEnabled = false
        go.keyEquivalent = ""
        goButton = go
        var plainIndex: NSApplication.ModalResponse?
        if unreliable {
            let plain = alert.addButton(withTitle: L("Len zmazať natrvalo"))
            plain.hasDestructiveAction = true
            plain.keyEquivalent = ""
            plainIndex = .alertSecondButtonReturn
        }
        let cancel = alert.addButton(withTitle: L("Zrušiť"))
        cancel.keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = field
        return (alert, trashBox, plainIndex)
    }

    func controlTextDidChange(_ obj: Notification) {
        let ok = Int(field.stringValue.trimmingCharacters(in: .whitespaces)) == answer
        goButton?.isEnabled = ok
        goButton?.keyEquivalent = ok ? "\r" : ""
    }

    /// „Len zmazať natrvalo“ s rovnakými pravidlami ako prepisovanie (odkazy, iné disky).
    private func deletePermanently() {
        let paths = paths
        DispatchQueue.global(qos: .userInitiated).async {
            let plan = Shred.plan(paths)
            let result = Shred.run(plan, overwrite: false)
            let errors = plan.problems + result.errors
            DispatchQueue.main.async {
                self.report(errors, damaged: nil, status: L("Zmazané natrvalo: \(paths.count - min(paths.count, errors.count))"))
            }
        }
    }

    private func run(_ plan: Shred.Plan) {
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 120), styleMask: [.titled], backing: .buffered, defer: false)
        let title = NSTextField(labelWithString: L("Prepisujem a mažem…"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let bar = NSProgressIndicator()
        bar.isIndeterminate = plan.total == 0
        bar.minValue = 0
        bar.maxValue = Double(max(plan.total, 1))
        bar.startAnimation(nil)
        let current = NSTextField(labelWithString: "")
        current.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        current.lineBreakMode = .byTruncatingMiddle
        let stop = NSButton(title: L("Zrušiť"), target: self, action: #selector(cancelTapped))
        stop.keyEquivalent = "\u{1b}"
        let stack = NSStackView(views: [title, bar, current, stop])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 16, right: 20)
        stack.translatesAutoresizingMaskIntoConstraints = false
        bar.translatesAutoresizingMaskIntoConstraints = false
        bar.widthAnchor.constraint(equalToConstant: 380).isActive = true
        current.widthAnchor.constraint(equalToConstant: 380).isActive = true
        sheet.contentView = stack
        window.beginSheet(sheet)

        let total = plan.total
        DispatchQueue.global(qos: .userInitiated).async {
            var lastUpdate = Date.distantPast
            let result = Shred.run(plan, progress: { done, path in
                // Najviac 10-krát za sekundu, nech hlavné vlákno nezahltíme.
                guard Date().timeIntervalSince(lastUpdate) > 0.1 || done == total else { return }
                lastUpdate = Date()
                DispatchQueue.main.async {
                    bar.doubleValue = Double(done)
                    current.stringValue = "\((path as NSString).lastPathComponent) – \(Self.size(done)) / \(Self.size(total))"
                }
            }, cancelled: { [self] in self.isCancelled })
            DispatchQueue.main.async {
                self.window.endSheet(sheet)
                let removed = plan.items.filter { $0.kind != .dir }.count - result.errors.count
                self.report(result.errors, damaged: result.damaged,
                            status: self.isCancelled ? L("Prepisovanie zrušené") : L("Prepísané a zmazané: \(max(0, removed))"))
            }
        }
    }

    private var isCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    @objc private func cancelTapped() {
        lock.lock()
        cancelled = true
        lock.unlock()
    }

    private func report(_ errors: [String], damaged: String?, status: String) {
        if !errors.isEmpty || damaged != nil {
            let alert = NSAlert()
            alert.messageText = damaged != nil ? L("Prepisovanie zrušené") : L("Niektoré položky sa nepodarilo prepísať a zmazať")
            var text = errors.prefix(8).joined(separator: "\n")
            if let damaged {
                text = L("Súbor „\((damaged as NSString).lastPathComponent)“ sa stihol prepísať len čiastočne – jeho obsah je už poškodený, meno ostalo. Ostatné nezmazané položky sú nedotknuté.")
                    + (text.isEmpty ? "" : "\n\n" + text)
            }
            alert.informativeText = text
            alert.addButton(withTitle: "OK")
            alert.beginKeyedSheet(for: window)
        }
        done(status)
    }
}
#endif
