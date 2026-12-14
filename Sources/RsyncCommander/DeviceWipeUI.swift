// Nástroje → Vymazať celý USB kľúč alebo kartu… (macOS): výber zariadenia, potvrdenie súčtom, priebeh v okne Prenosy.
#if canImport(AppKit)
import AppKit

final class DeviceWipeFlow: NSObject, NSTextFieldDelegate {
    private let window: NSWindow
    private let showTransfers: () -> Void
    private let finished: (String) -> Void
    private var devices: [DeviceWipe.Device] = []
    private let devicePopup = NSPopUpButton()
    private let fsPopup = NSPopUpButton()
    private let nameField = NSTextField(string: "USB")
    private let details = NSTextField(wrappingLabelWithString: "")
    private let field = NSTextField(string: "")
    private var answer = 0
    private var goButton: NSButton?
    private static var running: [DeviceWipeFlow] = []

    static func start(window: NSWindow, showTransfers: @escaping () -> Void, finished: @escaping (String) -> Void) {
        let flow = DeviceWipeFlow(window: window, showTransfers: showTransfers, finished: finished)
        running.append(flow)
        flow.load()
    }

    private init(window: NSWindow, showTransfers: @escaping () -> Void, finished: @escaping (String) -> Void) {
        self.window = window
        self.showTransfers = showTransfers
        self.finished = finished
    }

    private func done(_ status: String) {
        finished(status)
        Self.running.removeAll { $0 === self }
    }

    private func load() {
        finished(L("Hľadám USB kľúče a karty…"))
        DispatchQueue.global(qos: .userInitiated).async {
            let found = DeviceWipe.devices()
            DispatchQueue.main.async { self.show(found.ok, refused: found.refused) }
        }
    }

    private func show(_ found: [DeviceWipe.Device], refused: [(String, String)]) {
        devices = found
        guard !found.isEmpty else {
            let alert = NSAlert()
            alert.messageText = L("Nenašiel sa žiadny USB kľúč ani karta")
            var text = L("Pripojte kľúč alebo vložte kartu a zvoľte príkaz znova. Ponúkajú sa len zariadenia pripojené cez USB alebo čítačku kariet – interné disky nikdy.")
            if !refused.isEmpty {
                text += "\n\n" + L("Pripojené, ale nedá sa vymazať:") + "\n" + refused.prefix(6).map { "• \($0.0): \($0.1)" }.joined(separator: "\n")
            }
            alert.informativeText = text
            alert.addButton(withTitle: "OK")
            alert.beginKeyedSheet(for: window)
            done("")
            return
        }
        let alert = makeAlert(found)
        alert.beginSheetModal(for: window) { [self] response in
            guard response == .alertFirstButtonReturn, Int(field.stringValue.trimmingCharacters(in: .whitespaces)) == answer,
                  devicePopup.indexOfSelectedItem >= 0, devicePopup.indexOfSelectedItem < devices.count else {
                done("")
                return
            }
            let device = devices[devicePopup.indexOfSelectedItem]
            let fs = DeviceWipe.FileSystem.allCases[max(0, fsPopup.indexOfSelectedItem)]
            guard let name = DeviceWipe.label(nameField.stringValue, fs: fs) else { done(""); return }
            run(device, fs: fs, label: name)
        }
    }

    /// Dialóg na snímku (--dialog-snapshots) s vymyslenými zariadeniami.
    static func previewAlert(_ devices: [DeviceWipe.Device], window: NSWindow) -> NSAlert {
        let flow = DeviceWipeFlow(window: window, showTransfers: {}, finished: { _ in })
        flow.devices = devices
        running.append(flow)
        return flow.makeAlert(devices)
    }

    private func makeAlert(_ found: [DeviceWipe.Device]) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = L("Vymazať celý USB kľúč alebo kartu")
        alert.informativeText = L("Celé zariadenie sa prepíše nulami – všetky oddiely, súbory, voľné miesto aj staré zmazané súbory – a potom sa naformátuje ako jeden prázdny oddiel. Vrátiť sa to nedá.")

        devicePopup.removeAllItems()
        devicePopup.addItems(withTitles: found.map { $0.title })
        devicePopup.target = self
        devicePopup.action = #selector(deviceChanged)
        fsPopup.removeAllItems()
        fsPopup.addItems(withTitles: DeviceWipe.FileSystem.allCases.map { $0.title })
        fsPopup.target = self
        fsPopup.action = #selector(deviceChanged)
        nameField.delegate = self
        nameField.widthAnchor.constraint(equalToConstant: 160).isActive = true
        details.preferredMaxLayoutWidth = 440
        details.textColor = .secondaryLabelColor
        details.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)

        func label(_ text: String) -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.alignment = .right
            return field
        }
        let grid = NSGridView(views: [[label(L("Zariadenie:")), devicePopup],
                                      [label(L("Systém súborov:")), fsPopup],
                                      [label(L("Meno:")), nameField]])
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.cell(for: fsPopup)?.xPlacement = .leading
        grid.cell(for: nameField)?.xPlacement = .leading

        let honest = NSTextField(wrappingLabelWithString: L("Kľúče a karty majú vlastný radič, ktorý časť pamäte skrýva (rezerva, opotrebované bunky). Prepísanie celého zariadenia spoľahlivo zabráni obnove bežnými nástrojmi (PhotoRec, Recuva…), ale nie laboratórnemu čítaniu čipov. Pre veľmi citlivé dáta: šifrovaný kľúč, alebo kľúč fyzicky zničiť."))
        honest.preferredMaxLayoutWidth = 440
        honest.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)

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

        let stack = NSStackView(views: [grid, details, honest, row])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        deviceChanged()
        stack.frame = NSRect(origin: .zero, size: NSSize(width: 460, height: stack.fittingSize.height + 14))
        alert.accessoryView = stack

        let go = alert.addButton(withTitle: L("Vymazať celé zariadenie"))
        go.hasDestructiveAction = true
        go.isEnabled = false
        go.keyEquivalent = ""
        goButton = go
        let cancel = alert.addButton(withTitle: L("Zrušiť"))
        cancel.keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = field
        return alert
    }

    @objc private func deviceChanged() {
        let index = devicePopup.indexOfSelectedItem
        guard index >= 0, index < devices.count else { return }
        let device = devices[index]
        var lines: [String] = []
        if device.partitions.isEmpty {
            lines.append(L("Na zariadení nie sú žiadne oddiely."))
        } else {
            lines.append(L("Zmizne:"))
            for part in device.partitions {
                let size = ByteCountFormatter.string(fromByteCount: part.size, countStyle: .file)
                lines.append("• " + (part.name.isEmpty ? part.id : "„\(part.name)“") + " (\(size))" + (part.mountPoint.isEmpty ? "" : " – \(part.mountPoint)"))
            }
        }
        if device.serial.isEmpty {
            lines.append(L("Zariadenie nehlási sériové číslo – pred zápisom sa dá overiť len podľa modelu, veľkosti a oddielov. Nevymieňajte kľúč, kým vymazávanie nezačne."))
        } else {
            lines.append(L("Sériové číslo: \(device.serial)"))
        }
        if device.large {
            lines.append(L("Pozor: zariadenie je väčšie ako 128 GB – skontrolujte, či to nie je externý disk so zálohami."))
        }
        let fs = DeviceWipe.FileSystem.allCases[max(0, fsPopup.indexOfSelectedItem)]
        if fs == .fat32 && device.size > 32_000_000_000 {
            lines.append(L("FAT32 na zariadení nad 32 GB nepoužije Windows na formátovanie, ale macOS ho vytvorí; súbory nad 4 GB sa naň nezmestia."))
        }
        if DeviceWipe.label(nameField.stringValue, fs: fs) == nil {
            lines.append(L("Meno: najviac \(fs.maxLabel) znakov – písmená bez diakritiky, číslice, medzera, _ a -."))
        }
        details.stringValue = lines.joined(separator: "\n")
        updateGo()
    }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === nameField { deviceChanged() } else { updateGo() }
    }

    private func updateGo() {
        let fs = DeviceWipe.FileSystem.allCases[max(0, fsPopup.indexOfSelectedItem)]
        let ok = Int(field.stringValue.trimmingCharacters(in: .whitespaces)) == answer && DeviceWipe.label(nameField.stringValue, fs: fs) != nil
        goButton?.isEnabled = ok
        goButton?.keyEquivalent = ok ? "\r" : ""
    }

    private func run(_ device: DeviceWipe.Device, fs: DeviceWipe.FileSystem, label: String) {
        let task = ShredTask(title: L("Vymazať celé zariadenie: \(device.media.isEmpty ? device.id : device.media)"), total: device.size)
        ShredTasks.add(task)
        showTransfers()
        finished(L("Prepisujem celé zariadenie – priebeh je v okne Prenosy."))
        DispatchQueue.global(qos: .userInitiated).async {
            var last = Date.distantPast
            let result = DeviceWipe.wipe(device, fs: fs, label: label, progress: { fraction in
                guard Date().timeIntervalSince(last) > 0.5 || fraction >= 1 else { return }
                last = Date()
                DispatchQueue.main.async {
                    guard task.isActive else { return }
                    task.done = Int64(Double(device.size) * fraction)
                    NotificationCenter.default.post(name: ShredTasks.changed, object: task)
                }
            }, cancelled: { task.isCancelled })
            DispatchQueue.main.async { self.finish(task, result, device: device, fs: fs, label: label) }
        }
    }

    private func finish(_ task: ShredTask, _ result: DeviceWipe.Result, device: DeviceWipe.Device, fs: DeviceWipe.FileSystem, label: String) {
        if result.needsAdmin {
            task.state = .failed(L("Treba heslo správcu"))
            task.resultText = nil
            NotificationCenter.default.post(name: ShredTasks.changed, object: task)
            let alert = NSAlert()
            alert.messageText = L("Treba heslo správcu")
            alert.informativeText = result.message + "\n\n" + L("Po zadaní hesla sa zariadenie vymaže bez zobrazenia priebehu – môže to trvať aj desiatky minút.")
            alert.addButton(withTitle: L("Pokračovať s heslom"))
            alert.addButton(withTitle: L("Zrušiť"))
            alert.beginKeyedSheet(for: window) { [self] response in
                guard response == .alertFirstButtonReturn else { done(""); return }
                let retry = ShredTask(title: task.title, total: device.size)
                ShredTasks.add(retry)
                DispatchQueue.global(qos: .userInitiated).async {
                    let second = DeviceWipe.wipeAsAdmin(device, fs: fs, label: label)
                    DispatchQueue.main.async { self.finish(retry, second, device: device, fs: fs, label: label) }
                }
            }
            return
        }
        task.resultText = result.message
        task.done = result.ok ? device.size : task.done
        task.state = result.ok ? .succeeded : (result.cancelled ? .cancelled : .failed(result.message))
        NotificationCenter.default.post(name: ShredTasks.changed, object: task)
        let alert = NSAlert()
        alert.messageText = result.ok ? L("Zariadenie je vymazané") : (result.cancelled ? L("Vymazanie zrušené") : L("Vymazanie zlyhalo"))
        alert.informativeText = result.message
        alert.addButton(withTitle: "OK")
        alert.beginKeyedSheet(for: window)
        done(result.ok ? L("Zariadenie je vymazané.") : "")
    }
}
#endif
