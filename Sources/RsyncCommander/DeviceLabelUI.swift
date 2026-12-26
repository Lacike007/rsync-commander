// Nástroje → Premenovať USB kľúč, kartu alebo externý disk… (macOS): výber zväzku, nové meno s kontrolou, premenovanie
// (diskutil rename) bez potvrdzovania – nič sa nemaže. Logika je v DeviceLabel.swift.
#if canImport(AppKit)
import AppKit

final class DeviceLabelFlow: NSObject, NSTextFieldDelegate {
    private let window: NSWindow
    /// Pred premenovaním dostane starý prípojný bod a vráti funkciu, ktorá po úspechu dostane nový (panely ho nasledujú).
    private let beforeRename: (String) -> (String) -> Void
    private let finished: (String) -> Void
    private var volumes: [DeviceLabel.Volume] = []
    private let volumePopup = NSPopUpButton()
    private let nameField = NSTextField(string: "")
    private let problem = NSTextField(wrappingLabelWithString: "")
    private var goButton: NSButton?
    private static var running: [DeviceLabelFlow] = []
    /// Dostane prípojné body zväzku: true = na ňom beží iná práca (okno velenia ju zisťuje pri potvrdení).
    private let isBusy: ([String]) -> Bool
    /// Celý disk, ktorý tento tok zamkol v `DeviceBusy.disks`.
    private var lockedDisk: String?

    static func start(window: NSWindow, beforeRename: @escaping (String) -> (String) -> Void, isBusy: @escaping ([String]) -> Bool = { _ in false },
                      finished: @escaping (String) -> Void) {
        let flow = DeviceLabelFlow(window: window, beforeRename: beforeRename, isBusy: isBusy, finished: finished)
        running.append(flow)
        flow.load()
    }

    private init(window: NSWindow, beforeRename: @escaping (String) -> (String) -> Void, isBusy: @escaping ([String]) -> Bool,
                 finished: @escaping (String) -> Void) {
        self.window = window
        self.beforeRename = beforeRename
        self.isBusy = isBusy
        self.finished = finished
    }

    private func done(_ status: String) {
        if let disk = lockedDisk { DeviceBusy.unlock(disk); lockedDisk = nil }
        finished(status)
        Self.running.removeAll { $0 === self }
    }

    private func load() {
        finished(L("Hľadám USB kľúče, karty a externé disky…"))
        DispatchQueue.global(qos: .userInitiated).async {
            let found = DeviceLabel.volumes()
            DispatchQueue.main.async { self.show(found.ok, refused: found.refused) }
        }
    }

    private func show(_ found: [DeviceLabel.Volume], refused: [DeviceLabel.Refused]) {
        volumes = found
        let alert = NSAlert()
        guard !found.isEmpty else {
            let unformatted = refused.filter { $0.unformatted }
            let others = refused.filter { !$0.unformatted }
            var text: String
            if unformatted.isEmpty {
                alert.messageText = L("Nenašiel sa žiadny zväzok na premenovanie")
                text = L("Pripojte USB kľúč, kartu alebo externý disk a zvoľte príkaz znova.")
            } else {
                alert.messageText = L("Na zariadení sa nenašiel žiadny zväzok")
                text = unformatted.prefix(6).map { "• \($0.name)" }.joined(separator: "\n") + "\n\n"
                    + L("Zariadenie môže byť prázdne, zašifrované alebo v tvare, ktorý tento systém nevie prečítať. Ak je prázdne, naformátujte ho príkazom Vymazať USB kľúč, kartu alebo externý disk… a zvoľte príkaz znova.")
            }
            if !others.isEmpty {
                text += "\n\n" + L("Pripojené, ale nedá sa premenovať:") + "\n" + others.prefix(6).map { "• \($0.name): \($0.reason)" }.joined(separator: "\n")
            }
            alert.informativeText = text
            alert.addButton(withTitle: "OK")
            alert.beginKeyedSheet(for: window)
            done("")
            return
        }
        alert.messageText = L("Premenovať USB kľúč, kartu alebo externý disk")
        alert.informativeText = L("Mení sa len meno. Súbory ostanú nedotknuté.")
        volumePopup.removeAllItems()
        volumePopup.addItems(withTitles: found.map { $0.title })
        // Disk, na ktorom už beží iné vymazanie alebo premenovanie, sa nedá vybrať.
        volumePopup.autoenablesItems = false
        for (index, volume) in found.enumerated() where DeviceBusy.disks.contains(DeviceBusy.wholeDisk(volume.deviceID)) { volumePopup.item(at: index)?.isEnabled = false }
        if let first = found.firstIndex(where: { !DeviceBusy.disks.contains(DeviceBusy.wholeDisk($0.deviceID)) }) { volumePopup.selectItem(at: first) }
        volumePopup.target = self
        volumePopup.action = #selector(volumeChanged)
        nameField.delegate = self
        nameField.translatesAutoresizingMaskIntoConstraints = false
        nameField.widthAnchor.constraint(equalToConstant: 220).isActive = true
        problem.preferredMaxLayoutWidth = 440
        problem.textColor = .systemRed
        problem.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        func label(_ text: String) -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.alignment = .right
            return field
        }
        let grid = NSGridView(views: [[label(L("Zväzok:")), volumePopup], [label(L("Meno:")), nameField]])
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.cell(for: volumePopup)?.xPlacement = .leading
        grid.cell(for: nameField)?.xPlacement = .leading
        let stack = NSStackView(views: [grid, problem])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.frame = NSRect(origin: .zero, size: NSSize(width: 460, height: stack.fittingSize.height + 14))
        alert.accessoryView = stack
        let go = alert.addButton(withTitle: L("Premenovať"))
        goButton = go
        let cancel = alert.addButton(withTitle: L("Zrušiť"))
        cancel.keyEquivalent = "\u{1b}"
        alert.window.initialFirstResponder = nameField
        volumeChanged()
        alert.beginKeyedSheet(for: window) { [self] response in
            guard response == .alertFirstButtonReturn, let volume = selected,
                  let name = DeviceLabel.check(nameField.stringValue, kind: volume.kind).name else { done(""); return }
            // Pri potvrdení: na zväzku nebeží iná práca a jeho disk nepoužíva iné vymazanie či premenovanie.
            let disk = DeviceBusy.wholeDisk(volume.deviceID)
            guard !isBusy([volume.mountPoint]), DeviceBusy.lock(disk) else {
                DeviceWipeFlow.showBusyAlert(on: window)
                done("")
                return
            }
            lockedDisk = disk
            run(volume, name: name)
        }
    }

    private var selected: DeviceLabel.Volume? {
        let index = volumePopup.indexOfSelectedItem
        return index >= 0 && index < volumes.count ? volumes[index] : nil
    }

    @objc private func volumeChanged() {
        nameField.stringValue = selected?.name ?? ""
        validate()
    }

    func controlTextDidChange(_ obj: Notification) { validate() }

    private func validate() {
        guard let volume = selected else { goButton?.isEnabled = false; return }
        let checked = DeviceLabel.check(nameField.stringValue, kind: volume.kind)
        // Prázdne pole ani nezmenené meno nehlásia chybu; tlačidlo je len vypnuté.
        let blank = nameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        problem.stringValue = blank ? "" : (checked.problem ?? "")
        let ok = checked.name != nil && checked.name != volume.name
        goButton?.isEnabled = ok
        goButton?.keyEquivalent = ok ? "\r" : ""
    }

    private func run(_ volume: DeviceLabel.Volume, name: String) {
        finished(L("Premenovávam…"))
        let restore = beforeRename(volume.mountPoint)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = DeviceLabel.rename(volume.id, to: name, identity: volume.identity)
            DispatchQueue.main.async { self.finish(result, restore: restore) }
        }
    }

    private func finish(_ result: DeviceLabel.Result, restore: (String) -> Void) {
        restore(result.ok ? result.newMount : "")
        if result.ok {
            done(L("Premenované na „\(result.name)“."))
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Premenovanie sa nepodarilo.")
        alert.informativeText = result.message
        alert.addButton(withTitle: "OK")
        if window.isVisible && !window.isMiniaturized {
            alert.beginKeyedSheet(for: window)
        } else {
            ModalQueue.run {
                NSApp.activate(ignoringOtherApps: true)
                _ = alert.runKeyed()
            }
        }
        done("")
    }
}
#endif
