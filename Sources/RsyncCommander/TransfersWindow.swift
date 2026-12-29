// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Jeden riadok v okne prenosov.
final class TransferRow: NSView {
    private let title = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let progress = NSProgressIndicator()
    private let pause = NSButton()
    private let more = NSButton()
    private let stop = NSButton()
    /// Viditeľné tlačidlo s textom, kým vymazanie po zrušení čaká na macOS (krížik s bublinou si nikto nevšimne).
    private let stopWait = NSButton(title: "", target: nil, action: nil)
    /// Dodatočná akcia úlohy po jej skončení (`ShredTask.extraAction`).
    private let extra = NSButton(title: "", target: nil, action: nil)
    /// „Zobraziť preklad“ (`ShredTask.openAction`); spolu s `extra` v jednom rade.
    private let opener = NSButton(title: "", target: nil, action: nil)
    private let actions = NSStackView()

    var onPause: (() -> Void)?
    var onMore: ((NSButton) -> Void)?
    var onStop: (() -> Void)?
    var onStopWait: (() -> Void)?
    var onExtra: (() -> Void)?
    var onOpen: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)

        title.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        title.setContentHuggingPriority(.init(1), for: .horizontal)

        status.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        progress.style = .bar
        progress.minValue = 0
        progress.maxValue = 100
        progress.controlSize = .small

        func configure(_ button: NSButton, _ symbol: String, _ action: Selector) {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            button.isBordered = false
            button.target = self
            button.action = action
        }
        configure(pause, "pause.fill", #selector(pauseTapped))
        configure(more, "ellipsis.circle", #selector(moreTapped))
        configure(stop, "xmark.circle.fill", #selector(stopTapped))
        more.toolTip = L("Ďalšie možnosti")
        stopWait.bezelStyle = .rounded
        stopWait.controlSize = .small
        stopWait.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        stopWait.target = self
        stopWait.action = #selector(stopWaitTapped)
        stopWait.isHidden = true
        stopWait.lineBreakMode = .byTruncatingTail
        stopWait.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        extra.bezelStyle = .rounded
        extra.controlSize = .small
        extra.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        extra.target = self
        extra.action = #selector(extraTapped)
        extra.isHidden = true
        opener.bezelStyle = .rounded
        opener.controlSize = .small
        opener.font = extra.font
        opener.target = self
        opener.action = #selector(openTapped)
        opener.isHidden = true
        actions.setViews([opener, extra], in: .leading)
        actions.spacing = 8
        actions.isHidden = true

        let top = NSStackView(views: [title, pause, more, stop])
        top.orientation = .horizontal
        top.spacing = 8
        let separator = NSBox()
        separator.boxType = .separator
        let column = NSStackView(views: [top, progress, status, stopWait, actions, separator])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 5
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            top.widthAnchor.constraint(equalTo: column.widthAnchor),
            progress.widthAnchor.constraint(equalTo: column.widthAnchor),
            status.widthAnchor.constraint(equalTo: column.widthAnchor),
            stopWait.widthAnchor.constraint(lessThanOrEqualTo: column.widthAnchor),
            separator.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Riadok úlohy „Prepísať a zmazať“: bez pozastavenia a ďalších možností.
    func update(_ task: ShredTask) {
        title.stringValue = task.title
        title.toolTip = task.title
        let settling = !task.isActive && task.settling == .writing
        if task.isActive {
            status.attributedStringValue = task.isCloud ? Self.badged(task.statusText, symbol: "cloud.fill", color: .systemBlue)
                : task.isQuick ? Self.badged(task.statusText, symbol: "gearshape.fill", color: .systemBlue)
                : task.isMedia ? Self.badged(task.statusText, symbol: "film", color: .systemBlue)
                : Self.badged(task.statusText, symbol: "trash", color: .systemRed)
        } else if settling {
            status.attributedStringValue = Self.badged(task.statusText, symbol: "lock.fill", color: .systemOrange)
        } else if task.settling == .released {
            status.attributedStringValue = Self.badged(task.statusText, symbol: "lock.open.fill", color: .systemGreen)
        } else {
            status.attributedStringValue = NSAttributedString(string: task.statusText, attributes: [
                .font: status.font as Any, .foregroundColor: task.errors.isEmpty && task.damaged == nil ? NSColor.secondaryLabelColor : NSColor.systemRed])
        }
        status.toolTip = task.errors.isEmpty ? (!task.note.isEmpty ? task.note : (task.currentFile.isEmpty ? nil : task.currentFile)) : task.errors.prefix(8).joined(separator: "\n")
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.backgroundColor = nil
        pause.isHidden = true
        more.isHidden = true
        stop.toolTip = task.isActive ? (task.waitingForDevice && task.isCancelled ? L("Prestať čakať – zariadenie ostane nenaformátované a bude treba ho znova naformátovať") : (task.isMedia ? L("Zrušiť") : L("Zrušiť prepisovanie"))) : L("Odstrániť zo zoznamu")
        stop.isEnabled = !(task.isActive && AdminWipeTasks.ids.contains(task.id)) && !settling
        if settling { stop.toolTip = ShredTask.settlingText }
        // Čakanie po zrušení: druhá žiadosť „prestať čakať“ má vlastné tlačidlo s textom (rovnaký text ako v okne na Linuxe).
        let offerStopWait = task.isActive && task.isDeviceWipe && task.waitingForDevice && task.isCancelled && stop.isEnabled
        stopWait.title = L("Prestať čakať – zariadenie ostane nenaformátované a bude treba ho znova naformátovať")
        stopWait.toolTip = stopWait.title
        stopWait.isHidden = !offerStopWait
        extra.isHidden = (task.isActive && !task.extraWhileActive) || task.extraAction == nil
        extra.title = task.extraAction?.title ?? ""
        opener.isHidden = task.openAction == nil
        opener.title = task.openAction?.title ?? ""
        actions.isHidden = opener.isHidden && extra.isHidden
        stopWait.isEnabled = !task.isStopWaitRequested
        progress.isHidden = !task.isActive && !settling
        if settling {
            progress.isIndeterminate = true
            progress.startAnimation(nil)
        } else if task.isActive {
            if task.total > 0 {
                progress.isIndeterminate = false
                progress.stopAnimation(nil)
                progress.doubleValue = Double(task.done) / Double(task.total) * 100
            } else {
                progress.isIndeterminate = true
                progress.startAnimation(nil)
            }
        } else {
            progress.stopAnimation(nil)
        }
    }

    func update(_ job: RsyncJob) {
        pause.isHidden = false
        more.isHidden = false
        title.stringValue = job.options.shortTitle
        title.toolTip = job.options.shortTitle
        // Overovanie je zvýraznené (farba, štít): rsync pri ňom nehlási priebeh, aby nevyzeralo ako zaseknutý prenos.
        if job.isVerifying {
            status.attributedStringValue = Self.badged(job.statusText, symbol: "checkmark.shield", color: .systemBlue)
            status.toolTip = L("Po prenose sa zdroj a cieľ porovnávajú kontrolnými súčtami. Pri veľkých súboroch to chvíľu trvá.")
        } else if job.stalled && job.state == .running {
            status.attributedStringValue = Self.badged(job.statusText, symbol: "exclamationmark.triangle.fill", color: .systemOrange)
            status.toolTip = L("Môžete ho nechať čakať alebo zrušiť.")
        } else if job.state == .queued {
            // Čakajúci vo fronte: jemne jantárový (text, presýpacie hodiny a nádych pozadia riadku).
            status.attributedStringValue = Self.badged(job.statusText, symbol: "hourglass", color: .systemOrange)
            status.toolTip = job.awaitingAnswer ? nil : L("Spustí sa, keď skončia prenosy pred ním.")
        } else if job.verified && job.state == .succeeded {
            status.attributedStringValue = Self.badged(job.statusText, symbol: "checkmark.shield.fill", color: .systemGreen)
            status.toolTip = L("Zdroj a cieľ sa po prenose zhodujú (overené kontrolnými súčtami).")
        } else {
            status.attributedStringValue = NSAttributedString(string: job.statusText, attributes: [
                .font: status.font as Any, .foregroundColor: NSColor.secondaryLabelColor])
            status.toolTip = job.currentFile.isEmpty ? nil : job.currentFile
        }

        let active = job.state.isActive
        let queued = job.state == .queued
        wantsLayer = true
        layer?.cornerRadius = 6
        layer?.backgroundColor = queued ? NSColor.systemOrange.withAlphaComponent(0.08).cgColor : nil
        pause.isHidden = !active || queued
        pause.image = NSImage(systemSymbolName: job.state == .paused ? "play.fill" : "pause.fill", accessibilityDescription: nil)
        pause.toolTip = job.state == .paused ? L("Pokračovať") : L("Pozastaviť")
        stop.toolTip = active ? L("Zrušiť prenos") : L("Odstrániť zo zoznamu")

        progress.isHidden = !active
        if active {
            if queued {
                progress.isIndeterminate = false
                progress.stopAnimation(nil)
                progress.doubleValue = 0
            } else if let percent = job.percent {
                progress.isIndeterminate = false
                progress.stopAnimation(nil)
                progress.doubleValue = Double(percent)
            } else {
                progress.isIndeterminate = true
                progress.startAnimation(nil)
            }
        } else {
            progress.stopAnimation(nil)
        }
    }

    /// Text so symbolom na začiatku, celý vo farbe stavu.
    static func badged(_ text: String, symbol: String, color: NSColor) -> NSAttributedString {
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
        let result = NSMutableAttributedString()
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: NSFont.smallSystemFontSize, weight: .medium)
                .applying(.init(paletteColors: [color]))) {
            let attachment = NSTextAttachment()
            attachment.image = image
            result.append(NSAttributedString(attachment: attachment))
            result.append(NSAttributedString(string: " "))
        }
        result.append(NSAttributedString(string: text))
        result.addAttributes([.font: font, .foregroundColor: color], range: NSRange(location: 0, length: result.length))
        return result
    }

    @objc private func pauseTapped() { onPause?() }
    @objc private func moreTapped() { onMore?(more) }
    @objc private func stopTapped() { onStop?() }
    @objc private func stopWaitTapped() { onStopWait?() }
    @objc private func openTapped() { onOpen?() }
    @objc private func extraTapped() { onExtra?() }
}

/// Riadok naplánovaného prenosu: „⏰ Naplánované na 12:00“ s tlačidlami Spustiť teraz, Zmeniť čas, Zrušiť.
final class ScheduledRow: NSView {
    private let title = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let runNow = NSButton()
    private let edit = NSButton()
    private let remove = NSButton()

    var onRun: (() -> Void)?
    var onEdit: (() -> Void)?
    var onRemove: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        title.font = NSFont.systemFont(ofSize: NSFont.systemFontSize, weight: .medium)
        title.lineBreakMode = .byTruncatingMiddle
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        title.setContentHuggingPriority(.init(1), for: .horizontal)
        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        func configure(_ button: NSButton, _ symbol: String, _ tip: String, _ action: Selector) {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: tip)
            button.isBordered = false
            button.toolTip = tip
            button.target = self
            button.action = action
        }
        configure(runNow, "play.circle", L("Spustiť teraz"), #selector(runTapped))
        configure(edit, "clock", L("Zmeniť čas"), #selector(editTapped))
        configure(remove, "xmark.circle.fill", L("Zrušiť naplánovanie"), #selector(removeTapped))
        let top = NSStackView(views: [title, runNow, edit, remove])
        top.orientation = .horizontal
        top.spacing = 8
        let separator = NSBox()
        separator.boxType = .separator
        let column = NSStackView(views: [top, status, separator])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 5
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            column.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            top.widthAnchor.constraint(equalTo: column.widthAnchor),
            status.widthAnchor.constraint(equalTo: column.widthAnchor),
            separator.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(_ item: ScheduledTransfer, running: Bool) {
        // Prebehnutý jednorazový prenos (zlyhal – úspešný zo zoznamu zmizne) už nie je naplánovaný: bez budíka.
        let finished = item.nextRun == nil && !running
        title.stringValue = (finished ? (item.lastSucceeded == true ? "✓ " : "✗ ") : "⏰ ") + item.name
        runNow.toolTip = finished ? L("Spustiť znova") : L("Spustiť teraz")
        remove.toolTip = finished ? L("Odstrániť zo zoznamu") : L("Zrušiť naplánovanie")
        title.toolTip = SavedJobs.summary(item.options)
        var parts: [String] = []
        if running {
            parts.append(L("Práve beží"))
        } else if let when = item.nextRun {
            parts.append(item.attempt > 0 ? L("Ďalší pokus \(TransferSchedule.describe(when))")
                                          : L("Naplánované na \(TransferSchedule.describe(when))"))
        } else {
            parts.append(L("Už sa nespustí"))
        }
        if item.schedule.kind != .once { parts.append(item.schedule.summary) }
        switch item.backup?.style {
        case .versions?: parts.append(L("staré verzie v _verzie"))
        case .snapshots?: parts.append(L("snímky \((item.backup?.snapshots.count ?? 0) - (item.backup?.unfinished?.count ?? 0))/\(item.backup?.keep ?? 0)"))
        default: break
        }
        if let result = item.lastResult, !result.isEmpty {
            // Výsledok z prenosu už značku má („✓ Hotovo“) – nepridávať druhú.
            let marked = result.hasPrefix("✓") || result.hasPrefix("✗") || result.hasPrefix("⚠")
            parts.append(marked ? result : (item.lastSucceeded == true ? "✓ " : "✗ ") + result)
        }
        status.stringValue = parts.joined(separator: " · ")
        status.textColor = item.lastSucceeded == false ? .systemRed : .secondaryLabelColor
        runNow.isEnabled = !running
    }

    @objc private func runTapped() { onRun?() }
    @objc private func editTapped() { onEdit?() }
    @objc private func removeTapped() { onRemove?() }
}

/// Malé okno so zoznamom prenosov – náhrada za ikonu v menu lište, keď je vypnutá.
final class TransfersWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let stack = NSStackView()
    private let empty = NSTextField(labelWithString: L("Žiadne prenosy"))
    private var rows: [UUID: TransferRow] = [:]
    private var shredObserver: NSObjectProtocol?

    var jobs: () -> [RsyncJob] = { [] }
    var menuFor: (RsyncJob) -> NSMenu = { _ in NSMenu() }
    var onRemove: (RsyncJob) -> Void = { _ in }
    var onEditSchedule: (ScheduledTransfer) -> Void = { _ in }
    var onClose: (() -> Void)?

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 230),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = L("Prenosy")
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 360, height: 120)
        window.delegate = self

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false

        let document = FlippedView()
        document.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(stack)

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        scroll.documentView = document
        scroll.translatesAutoresizingMaskIntoConstraints = false

        empty.textColor = .secondaryLabelColor
        empty.translatesAutoresizingMaskIntoConstraints = false

        // Dole: dokončené prenosy (aj prebehnuté naplánované) preč naraz.
        let clear = NSButton(title: L("Vymazať dokončené"), target: self, action: #selector(clearFinished))
        clear.bezelStyle = .rounded
        clear.controlSize = .small
        clear.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(scroll)
        content.addSubview(empty)
        content.addSubview(clear)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: clear.topAnchor, constant: -8),
            clear.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
            clear.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),

            document.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            document.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            document.trailingAnchor.constraint(equalTo: scroll.contentView.trailingAnchor),

            stack.topAnchor.constraint(equalTo: document.topAnchor),
            stack.leadingAnchor.constraint(equalTo: document.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: document.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: document.bottomAnchor),

            empty.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])
        window.contentView = content
        window.center()
        window.setFrameAutosaveName("RsyncTransfers")
        // Priebeh prepisovania: existujúci riadok sa len obnoví, nový (alebo odstránený) znamená prekreslenie.
        shredObserver = NotificationCenter.default.addObserver(forName: ShredTasks.changed, object: nil, queue: .main) { [weak self] note in
            guard let self else { return }
            if let task = note.object as? ShredTask, let row = self.rows[task.id] {
                row.update(task)
            } else if self.window.isVisible {
                self.reload()
            }
        }
    }

    /// `activate: false` okno len ukáže, ale nevezme fokus oknu s panelmi.
    func show(activate: Bool = true) {
        reload()
        if activate {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFront(nil)
        }
    }

    @objc private func clearFinished() {
        for job in jobs() where !job.state.isActive { onRemove(job) }
        let scheduler = TransferScheduler.shared
        for item in scheduler.items where item.nextRun == nil && !scheduler.isRunning(item.id) { scheduler.remove(item.id) }
        ShredTasks.removeFinished()
        reload()
    }

    func reload() {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        rows.removeAll()
        let list = jobs()
        // Naplánované prenosy navrchu (aj jednorazové, ktoré už prebehli – s výsledkom, kým ich používateľ neodoberie).
        let scheduler = TransferScheduler.shared
        let scheduled = scheduler.items.sorted { ($0.nextRun ?? .distantFuture) < ($1.nextRun ?? .distantFuture) }
        empty.isHidden = !list.isEmpty || !scheduled.isEmpty || !ShredTasks.all.isEmpty
        for item in scheduled {
            let row = ScheduledRow()
            let id = item.id
            row.onRun = { scheduler.run(id) }
            row.onEdit = { [weak self] in
                guard let current = scheduler.items.first(where: { $0.id == id }) else { return }
                self?.onEditSchedule(current)
            }
            row.onRemove = { [weak self] in
                // Prebehnutý (už nenaplánovaný) sa len odstráni zo zoznamu, bez otázky o zrušení naplánovania.
                if scheduler.items.first(where: { $0.id == id })?.nextRun == nil && !scheduler.isRunning(id) {
                    scheduler.remove(id)
                    return
                }
                let alert = NSAlert()
                alert.messageText = L("Zrušiť naplánovaný prenos „\(item.name)“?")
                alert.informativeText = SavedJobs.summary(item.options)
                alert.addButton(withTitle: L("Zrušiť naplánovanie"))
                alert.addButton(withTitle: L("Nechať"))
                guard let window = self?.window else { return }
                alert.beginSheetModal(for: window) { response in
                    if response == .alertFirstButtonReturn { scheduler.remove(id) }
                }
            }
            row.update(item, running: scheduler.isRunning(id))
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        for task in ShredTasks.all {
            let row = TransferRow()
            row.onStop = { [weak task] in
                guard let task else { return }
                if task.isActive {
                    task.cancel()
                    // Okamžitá odpoveď na prvé stlačenie (zrušenie prepisovania zariadenia môže trvať aj minúty).
                    if task.isDeviceWipe && !task.waitingForDevice {
                        task.total = 0
                        task.note = L("Ruším…")
                    }
                    NotificationCenter.default.post(name: ShredTasks.changed, object: task)
                } else { ShredTasks.remove(task) }
            }
            row.onExtra = { [weak task] in task?.extraAction?.run() }
            row.onOpen = { [weak task] in task?.openAction?.run() }
            row.onStopWait = { [weak task] in
                guard let task, task.isActive else { return }
                task.stopWaitingNow()
                NotificationCenter.default.post(name: ShredTasks.changed, object: task)
            }
            row.update(task)
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            rows[task.id] = row
        }
        for job in list {
            let row = TransferRow()
            row.onPause = { [weak job] in job?.togglePause() }
            row.onStop = { [weak self, weak job] in
                guard let self, let job else { return }
                if job.state.isActive { job.cancel() } else { self.onRemove(job) }
            }
            row.onMore = { [weak self, weak job] button in
                guard let self, let job else { return }
                self.menuFor(job).popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 4), in: button)
            }
            row.update(job)
            stack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
            rows[job.id] = row
        }
    }

    func update(_ job: RsyncJob) {
        if let row = rows[job.id] {
            row.update(job)
        } else if window.isVisible {
            reload()
        }
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}
#endif
