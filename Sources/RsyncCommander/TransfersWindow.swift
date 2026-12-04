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

    var onPause: (() -> Void)?
    var onMore: ((NSButton) -> Void)?
    var onStop: (() -> Void)?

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

        let top = NSStackView(views: [title, pause, more, stop])
        top.orientation = .horizontal
        top.spacing = 8
        let separator = NSBox()
        separator.boxType = .separator
        let column = NSStackView(views: [top, progress, status, separator])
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
            separator.widthAnchor.constraint(equalTo: column.widthAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(_ job: RsyncJob) {
        title.stringValue = job.options.shortTitle
        title.toolTip = job.options.shortTitle
        status.stringValue = job.statusText
        status.toolTip = job.currentFile.isEmpty ? nil : job.currentFile

        let active = job.state.isActive
        let queued = job.state == .queued
        pause.isHidden = !active || queued
        pause.image = NSImage(systemSymbolName: job.state == .paused ? "play.fill" : "pause.fill", accessibilityDescription: nil)
        pause.toolTip = job.state == .paused ? L("Pokračovať") : L("Pozastaviť")
        stop.toolTip = active ? L("Zrušiť úlohu") : L("Odstrániť zo zoznamu")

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

    @objc private func pauseTapped() { onPause?() }
    @objc private func moreTapped() { onMore?(more) }
    @objc private func stopTapped() { onStop?() }
}

/// Malé okno so zoznamom prenosov – náhrada za ikonu v menu lište, keď je vypnutá.
final class TransfersWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let stack = NSStackView()
    private let empty = NSTextField(labelWithString: L("Žiadne prenosy"))
    private var rows: [UUID: TransferRow] = [:]

    var jobs: () -> [RsyncJob] = { [] }
    var menuFor: (RsyncJob) -> NSMenu = { _ in NSMenu() }
    var onRemove: (RsyncJob) -> Void = { _ in }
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

        let content = NSView()
        content.addSubview(scroll)
        content.addSubview(empty)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: content.bottomAnchor),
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

    func reload() {
        for view in stack.arrangedSubviews {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        rows.removeAll()
        let list = jobs()
        empty.isHidden = !list.isEmpty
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
