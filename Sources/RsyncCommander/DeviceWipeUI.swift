// Nástroje → Vymazať USB kľúč, kartu alebo externý disk… (macOS): výber zariadenia, potvrdenie súčtom, priebeh v okne Prenosy.
#if canImport(AppKit)
import AppKit

final class DeviceWipeFlow: NSObject, NSTextFieldDelegate {
    private let window: NSWindow
    private let showTransfers: () -> Void
    private let finished: (String) -> Void
    private var devices: [DeviceWipe.Device] = []
    private let devicePopup = NSPopUpButton()
    private let fsPopup = NSPopUpButton()
    private let methodPopup = NSPopUpButton()
    private var alert: NSAlert?
    private var honest: NSTextField?
    private var stack: NSStackView?
    private let nameField = NSTextField(string: "USB")
    private let details = NSTextField(wrappingLabelWithString: "")
    private let field = NSTextField(string: "")
    private var answer = 0
    private var goButton: NSButton?
    private static var running: [DeviceWipeFlow] = []
    /// Dostane prípojné body zariadenia: true = na ňom beží iná práca (okno velenia ju zisťuje pri potvrdení).
    private let isBusy: ([String]) -> Bool
    /// Celý disk, ktorý tento tok zamkol v `DeviceBusy.disks` (druhé vymazanie či premenovanie ho nesmie vybrať).
    private var lockedDisk: String?

    static func start(window: NSWindow, showTransfers: @escaping () -> Void, isBusy: @escaping ([String]) -> Bool = { _ in false },
                      finished: @escaping (String) -> Void) {
        let flow = DeviceWipeFlow(window: window, showTransfers: showTransfers, isBusy: isBusy, finished: finished)
        running.append(flow)
        flow.load()
    }

    private init(window: NSWindow, showTransfers: @escaping () -> Void, isBusy: @escaping ([String]) -> Bool = { _ in false },
                 finished: @escaping (String) -> Void) {
        self.window = window
        self.showTransfers = showTransfers
        self.isBusy = isBusy
        self.finished = finished
    }

    private func done(_ status: String) {
        releaseDisk(waitForIdle: false)
        finished(status)
        Self.running.removeAll { $0 === self }
    }

    /// Spoločné hlásenie „zariadenie je zaneprázdnené“ pre vymazanie aj premenovanie (rovnaké slová ako v okne na Linuxe).
    static func showBusyAlert(on window: NSWindow, text: String? = nil) {
        let alert = NSAlert()
        alert.messageText = text ?? (Deletions.isActive ? L("Počkajte, kým skončí mazanie.") : L("Počkajte, kým skončí prebiehajúci prenos."))
        alert.addButton(withTitle: "OK")
        if window.isVisible && !window.isMiniaturized {
            alert.beginKeyedSheet(for: window)
        } else {
            ModalQueue.run {
                NSApp.activate(ignoringOtherApps: true)
                _ = alert.runKeyed()
            }
        }
    }

    /// Pri potvrdení: na zariadení nebeží iná práca a jeho disk nepoužíva iné vymazanie či premenovanie; potom ho zamkne.
    private func acquire(_ device: DeviceWipe.Device) -> Bool {
        if isBusy(device.partitions.map { $0.mountPoint }) {
            Self.showBusyAlert(on: window)
            return false
        }
        if !DeviceBusy.lock(device.id) {
            // Disk drží iné vymazanie či premenovanie, alebo macOS ešte dopisuje po zrušenom prepisovaní.
            Self.showBusyAlert(on: window, text: L("macOS ešte zapisuje na zariadenie (asi dopisuje skoršie prepisovanie), preto sa nenaformátovalo. Počkajte, kým jeho činnosť ustane, a skúste to znova."))
            return false
        }
        lockedDisk = device.id
        return true
    }

    /// Uvoľní zámok disku. Po „Prestať čakať“ môže macOS (storagekitd) na disk ešte zapisovať – vtedy sa zámok drží,
    /// kým zápisy neustanú (najviac 30 minút).
    private func releaseDisk(waitForIdle: Bool, task: ShredTask? = nil) {
        guard let disk = lockedDisk else { return }
        lockedDisk = nil
        guard waitForIdle else { DeviceBusy.unlock(disk); return }
        // Používateľ má vidieť, že zariadenie je ešte zamknuté, a potom, že je voľné (riadok v Prenosoch, tlačidlo Prenosy).
        task?.settling = .writing
        if let task { NotificationCenter.default.post(name: ShredTasks.changed, object: task) }
        DispatchQueue.global(qos: .utility).async {
            let quiet = DeviceWipe.waitUntilQuiet(disk)   // 5 tichých odberov po sebe (~30 s bez zápisu), najviac 30 minút
            DispatchQueue.main.async {
                DeviceBusy.unlock(disk)
                // Po limite bez ticha sa zámok uvoľní, ale „macOS dopísal“ by nebola pravda: ostane pôvodný text výsledku.
                task?.settling = quiet ? .released : .none
                if let task { NotificationCenter.default.post(name: ShredTasks.changed, object: task) }
            }
        }
    }

    private func load() {
        finished(L("Hľadám USB kľúče, karty a externé disky…"))
        DispatchQueue.global(qos: .userInitiated).async {
            let found = DeviceWipe.devices()
            DispatchQueue.main.async { self.show(found.ok, refused: found.refused) }
        }
    }

    private func show(_ found: [DeviceWipe.Device], refused: [(String, String)]) {
        devices = found
        guard !found.isEmpty else {
            let alert = NSAlert()
            alert.messageText = L("Nenašiel sa žiadny USB kľúč, karta ani externý disk")
            var text = L("Pripojte zariadenie alebo vložte kartu a zvoľte príkaz znova. Ponúkajú sa len zariadenia pripojené cez USB alebo čítačku kariet (aj externé disky) – interné disky nikdy.")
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
            guard acquire(device) else { done(""); return }
            run(device, fs: fs, label: name, method: method)
        }
    }

    /// Dialóg na snímku (--dialog-snapshots) s vymyslenými zariadeniami.
    static func previewAlert(_ devices: [DeviceWipe.Device], window: NSWindow) -> NSAlert {
        let flow = DeviceWipeFlow(window: window, showTransfers: {}, finished: { _ in })
        flow.devices = devices
        running.append(flow)
        return flow.makeAlert(devices)
    }

    /// Vybraný spôsob; pri každom otvorení dialógu je predvolene `overwrite` (nič sa si nepamätá).
    private var method: DeviceWipe.Method {
        methodPopup.indexOfSelectedItem == 0 ? .format : .overwrite
    }

    private func makeAlert(_ found: [DeviceWipe.Device]) -> NSAlert {
        let alert = NSAlert()
        self.alert = alert
        alert.alertStyle = .critical
        alert.messageText = L("Vymazať USB kľúč, kartu alebo externý disk")
        methodPopup.removeAllItems()
        methodPopup.addItems(withTitles: [L("Len naformátovať (rýchle)"), L("Prepísať celé zariadenie a naformátovať (pomalé)")])
        methodPopup.selectItem(at: 1)
        methodPopup.target = self
        methodPopup.action = #selector(deviceChanged)

        devicePopup.removeAllItems()
        devicePopup.addItems(withTitles: found.map { $0.title })
        // Disk, na ktorom už beží iné vymazanie alebo premenovanie, sa nedá vybrať.
        devicePopup.autoenablesItems = false
        for (index, device) in found.enumerated() where DeviceBusy.disks.contains(device.id) { devicePopup.item(at: index)?.isEnabled = false }
        if let first = found.firstIndex(where: { !DeviceBusy.disks.contains($0.id) }) { devicePopup.selectItem(at: first) }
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
                                      [label(L("Spôsob:")), methodPopup],
                                      [label(L("Systém súborov:")), fsPopup],
                                      [label(L("Meno:")), nameField]])
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.cell(for: fsPopup)?.xPlacement = .leading
        grid.cell(for: methodPopup)?.xPlacement = .leading
        grid.cell(for: nameField)?.xPlacement = .leading

        let honest = NSTextField(wrappingLabelWithString: L("Kľúče, karty a SSD disky majú vlastný radič, ktorý časť pamäte skrýva (rezerva, opotrebované bunky). Prepísanie celého zariadenia spoľahlivo zabráni obnove bežnými nástrojmi (PhotoRec, Recuva…), ale nie laboratórnemu čítaniu čipov. Pre veľmi citlivé dáta: šifrovaný kľúč, alebo kľúč fyzicky zničiť."))
        honest.preferredMaxLayoutWidth = 440
        honest.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        self.honest = honest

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
        self.stack = stack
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
        // Vysvetlenie spôsobu: pre prepísanie platí doterajšia veta (s upozornením o flash pamäti pod ňou), pre formátovanie nová.
        let wasHidden = honest?.isHidden ?? false
        if method == .format {
            alert?.informativeText = L("Vytvorí sa nový prázdny súborový systém. Pôvodné dáta sa obnovovacími nástrojmi dajú získať späť.")
            honest?.isHidden = true
        } else {
            alert?.informativeText = L("Celé zariadenie sa prepíše nulami – všetky oddiely, súbory, voľné miesto aj staré zmazané súbory – a potom sa naformátuje ako jeden prázdny oddiel. Vrátiť sa to nedá.")
            honest?.isHidden = false
        }
        if honest?.isHidden != wasHidden, let stack, let alert {
            stack.frame = NSRect(origin: .zero, size: NSSize(width: 460, height: stack.fittingSize.height + 14))
            alert.layout()
        }
        let device = devices[index]
        var lines: [String] = []
        if device.partitions.isEmpty {
            lines.append(L("Na zariadení nie sú žiadne oddiely."))
        } else {
            lines.append(L("Zmizne:"))
            for part in device.partitions {
                let size = ByteCountFormatter.string(fromByteCount: part.size, countStyle: .file)
                lines.append("• " + (part.name.isEmpty ? part.id : quoted(part.name)) + " (\(size))" + (part.mountPoint.isEmpty ? "" : " – \(part.mountPoint)"))
            }
        }
        if device.serial.isEmpty {
            lines.append(L("Zariadenie nehlási sériové číslo – pred zápisom sa dá overiť len podľa modelu, veľkosti a oddielov. Nevymieňajte zariadenie, kým vymazávanie nezačne."))
        } else {
            lines.append(L("Sériové číslo: \(device.serial)"))
        }
        if device.large {
            lines.append(L("Toto je veľké zariadenie (\(ByteCountFormatter.string(fromByteCount: device.size, countStyle: .file))) – skontrolujte, že je to naozaj to, čo chcete vymazať."))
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

    private func run(_ device: DeviceWipe.Device, fs: DeviceWipe.FileSystem, label: String, method: DeviceWipe.Method) {
        // Formátovanie nemá percentá (total 0 = neurčitý priebeh) a zrušiť sa nedá – tlačidlo Zastaviť je vypnuté.
        // Kým diskutil nepošle prvé percento, je priebeh neurčitý (total 0) – lišta sa hýbe, nevyzerá zaseknuto.
        // Vysvetlenie je v `note` (riadok Prenosov ho ukazuje namiesto veľkostí, kým je priebeh neurčitý).
        let task = ShredTask(title: L("Vymazať celé zariadenie: \(device.media.isEmpty ? device.id : device.media)"), total: 0)
        task.isDeviceWipe = true
        let idleNote = method == .overwrite ? L("Prepisujem celé zariadenie – zisťujem priebeh…") : L("Formátujem zariadenie…")
        if method == .format { AdminWipeTasks.ids.insert(task.id) }
        task.note = idleNote
        let state = WaitState()
        ShredTasks.add(task)
        showTransfers()
        finished(method == .overwrite ? L("Prepisujem celé zariadenie – priebeh je v okne Prenosy.") : "")
        DispatchQueue.global(qos: .userInitiated).async {
            var last = Date.distantPast
            let result = DeviceWipe.wipe(device, fs: fs, label: label, method: method, progress: { fraction in
                guard Date().timeIntervalSince(last) > 0.5 || fraction >= 1 else { return }
                last = Date()
                DispatchQueue.main.async {
                    // Po zrušení a počas čakania na zariadenie oneskorené percento do riadku nepatrí.
                    guard task.isActive, !state.waiting, !task.isCancelled else { return }
                    if task.total == 0 { task.total = device.size; task.note = "" }
                    task.done = Int64(Double(device.size) * fraction)
                    NotificationCenter.default.post(name: ShredTasks.changed, object: task)
                }
            }, cancelled: { task.isCancelled }, waiting: { text in
                // Čakanie po zrušení: až teraz môže druhé stlačenie Zastaviť znamenať „prestať čakať“.
                if !text.isEmpty && task.isCancelled { task.armStopWait() }
                // Čakanie na uvoľnenie zariadenia: neurčitý priebeh s vysvetlením. Zastaviť ostáva zapnuté (pri prepisovaní):
                // prvé stlačenie zruší prepisovanie, druhé (po zrušení) ukončí čakanie. Prázdny text = čakanie skončilo.
                DispatchQueue.main.async {
                    guard task.isActive else { return }
                    if text.isEmpty {
                        state.waiting = false
                        task.waitingForDevice = false
                        task.note = task.isCancelled && method == .overwrite ? L("Formátujem zariadenie…") : idleNote
                    } else {
                        state.waiting = true
                        task.waitingForDevice = true
                        task.total = 0
                        task.note = text
                    }
                    NotificationCenter.default.post(name: ShredTasks.changed, object: task)
                }
            }, stopWaiting: { task.isStopWaitRequested })
            DispatchQueue.main.async { self.finish(task, result, device: device, fs: fs, label: label, method: method) }
        }
    }

    /// Okno velenia mohlo medzitým zmiznúť (zavreté, minimalizované): nevidiac list by výsledok nikto nevidel – vtedy bežný dialóg.
    private func present(_ alert: NSAlert, _ completion: ((NSApplication.ModalResponse) -> Void)? = nil) {
        if window.isVisible && !window.isMiniaturized {
            alert.beginKeyedSheet(for: window, completionHandler: completion)
        } else {
            ModalQueue.run {
                NSApp.activate(ignoringOtherApps: true)
                let response = alert.runKeyed()
                completion?(response)
            }
        }
    }

    private func finish(_ task: ShredTask, _ result: DeviceWipe.Result, device: DeviceWipe.Device, fs: DeviceWipe.FileSystem, label: String, method: DeviceWipe.Method) {
        if result.needsAdmin {
            let reference = result.reference
            task.state = .failed(L("Treba heslo správcu"))
            task.resultText = nil
            NotificationCenter.default.post(name: ShredTasks.changed, object: task)
            let alert = NSAlert()
            alert.messageText = L("Treba heslo správcu")
            alert.informativeText = result.message + "\n\n" + (method == .overwrite
                ? L("Po zadaní hesla sa zariadenie vymaže bez zobrazenia priebehu – môže to trvať aj desiatky minút.")
                : L("Po zadaní hesla sa zariadenie naformátuje."))
            alert.addButton(withTitle: L("Pokračovať s heslom"))
            alert.addButton(withTitle: L("Zrušiť"))
            present(alert) { [self] response in
                guard response == .alertFirstButtonReturn else { done(""); return }
                // Kým sa čakalo na heslo, mohol sa na zariadení rozbehnúť prenos.
                if isBusy(device.partitions.map { $0.mountPoint }) { Self.showBusyAlert(on: window); done(""); return }
                // wipeAsAdmin nehlási priebeh: neurčitá lišta (total 0) s vysvetlením, nie prázdna lišta, ktorá vyzerá zaseknuto.
                let retry = ShredTask(title: task.title, total: 0)
                retry.isDeviceWipe = true
                retry.note = method == .overwrite ? L("Prepisujem celé zariadenie – s heslom správcu sa priebeh nezobrazuje.") : L("Formátujem zariadenie…")
                AdminWipeTasks.ids.insert(retry.id)   // wipeAsAdmin sa zrušiť nedá – tlačidlo Zastaviť je vypnuté
                ShredTasks.add(retry)
                DispatchQueue.global(qos: .userInitiated).async {
                    let second = DeviceWipe.wipeAsAdmin(device, fs: fs, label: label, method: method, reference: reference)
                    DispatchQueue.main.async { self.finish(retry, second, device: device, fs: fs, label: label, method: method) }
                }
            }
            return
        }
        task.resultText = result.message
        task.note = ""
        task.waitingForDevice = false
        task.done = result.ok ? device.size : task.done
        task.state = result.ok ? .succeeded : (result.cancelled ? .cancelled : .failed(result.message))
        NotificationCenter.default.post(name: ShredTasks.changed, object: task)
        // Po „Prestať čakať“ môže zariadenie ešte dopisovať démon macOS: disk ostane zamknutý, kým zápisy neustanú.
        // Formátovanie, ktoré zlyhalo, po sebe zápisy nenecháva: čaká sa len po prepisovaní (alebo po „Prestať čakať“).
        releaseDisk(waitForIdle: !result.ok && (method == .overwrite || task.isStopWaitRequested), task: task)
        let alert = NSAlert()
        alert.messageText = result.ok ? (method == .overwrite ? L("Zariadenie je vymazané") : L("Zariadenie je naformátované")) : (result.cancelled ? L("Vymazanie zrušené") : L("Vymazanie zlyhalo"))
        alert.informativeText = result.message
        alert.addButton(withTitle: "OK")
        present(alert)
        done(result.ok ? (method == .overwrite ? L("Zariadenie je vymazané.") : L("Zariadenie je naformátované.")) : "")
    }
}

/// Stav jedného vymazania pre okno Prenosy (len z hlavného vlákna).
private final class WaitState { var waiting = false }

/// Úlohy vymazania s heslom správcu: bežia v jednom príkaze a zrušiť sa nedajú (len z hlavného vlákna).
enum AdminWipeTasks {
    static var ids = Set<UUID>()
}
#endif
