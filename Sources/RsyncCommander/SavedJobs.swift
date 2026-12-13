import Foundation

/// Uložená úloha: pomenovaný prenos (režim, zdroje, cieľ a voľby), ktorý sa dá spustiť znova.
struct SavedJob: Codable {
    var id = UUID()
    var name: String
    var options: JobOptions
}

enum SavedJobs {
    private static let key = "savedJobs"

    static var all: [SavedJob] {
        get {
            guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
            return (try? JSONDecoder().decode([SavedJob].self, from: data)) ?? []
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: key) }
        }
    }

    /// Popis „odkiaľ → kam“ do zoznamov a potvrdení.
    static func summary(_ options: JobOptions) -> String {
        let sources = options.sources.count == 1
            ? options.sources[0] + (options.contentsOnly ? "/" : "")
            : L("Položky (\(options.sources.count)) z \((options.sources.first.map { ($0 as NSString).deletingLastPathComponent }) ?? "")")
        return "\(options.mode.title): \(sources) → \(options.destination)"
    }
}

// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Okno so zoznamom uložených úloh: spustiť, premenovať, odobrať.
final class SavedJobsEditor: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let panel: NSWindow   // aj pre --dialog-snapshots
    private let table = NSTableView()
    private let runButton = NSButton()
    private let scheduleButton = NSButton()
    private let renameButton = NSButton()
    private let removeButton = NSButton()
    private var jobs: [SavedJob] = []
    private weak var parent: NSWindow?

    var onRun: ((SavedJob) -> Void)?
    var onSchedule: ((SavedJob) -> Void)?

    override init() {
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 380),
                         styleMask: [.titled], backing: .buffered, defer: false)
        super.init()

        let title = NSTextField(labelWithString: L("Uložené úlohy"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("job"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 38
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(runTapped)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        func configure(_ button: NSButton, _ title: String, _ action: Selector) {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
        }
        configure(runButton, L("Spustiť"), #selector(runTapped))
        configure(scheduleButton, L("Naplánovať…"), #selector(scheduleTapped))
        configure(renameButton, L("Premenovať…"), #selector(renameTapped))
        configure(removeButton, L("Odobrať"), #selector(removeTapped))
        let done = NSButton(title: L("Hotovo"), target: self, action: #selector(doneTapped))
        done.bezelStyle = .rounded
        done.keyEquivalent = "\r"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [runButton, scheduleButton, renameButton, removeButton, spacer, done])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        for view in [title, scroll, bottom] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let m: CGFloat = 18
        NSLayoutConstraint.activate([
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            title.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            scroll.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 10),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
            bottom.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            bottom.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            bottom.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ])
        panel.contentView = content
        reload(select: nil)
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    private func reload(select id: UUID?) {
        jobs = SavedJobs.all
        table.reloadData()
        if let id, let index = jobs.firstIndex(where: { $0.id == id }) {
            table.selectRowIndexes([index], byExtendingSelection: false)
        }
        updateButtons()
    }

    private var selected: SavedJob? {
        let row = table.selectedRow
        return row >= 0 && row < jobs.count ? jobs[row] : nil
    }

    private func updateButtons() {
        let has = selected != nil
        runButton.isEnabled = has
        scheduleButton.isEnabled = has
        renameButton.isEnabled = has
        removeButton.isEnabled = has
    }

    @objc private func runTapped() {
        guard let job = selected else { return }
        parent?.endSheet(panel)
        onRun?(job)
    }

    @objc private func scheduleTapped() {
        guard let job = selected else { return }
        parent?.endSheet(panel)
        onSchedule?(job)
    }

    @objc private func renameTapped() {
        guard let job = selected else { return }
        let alert = NSAlert()
        alert.messageText = L("Premenovať úlohu")
        alert.informativeText = SavedJobs.summary(job.options)
        let field = NSTextField.singleLine(job.name, width: 420)
        alert.accessoryView = field
        alert.addButton(withTitle: L("Premenovať"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        alert.beginKeyedSheet(for: panel) { [weak self] response in
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard response == .alertFirstButtonReturn, !name.isEmpty else { return }
            var all = SavedJobs.all
            if let index = all.firstIndex(where: { $0.id == job.id }) { all[index].name = name }
            SavedJobs.all = all
            self?.reload(select: job.id)
        }
    }

    @objc private func removeTapped() {
        guard let job = selected else { return }
        SavedJobs.all.removeAll { $0.id == job.id }
        reload(select: nil)
    }

    @objc private func doneTapped() {
        parent?.endSheet(panel)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { jobs.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        updateButtons()
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < jobs.count else { return nil }
        let job = jobs[row]
        let name = NSTextField(labelWithString: job.name)
        name.lineBreakMode = .byTruncatingTail
        let detail = NSTextField(labelWithString: SavedJobs.summary(job.options))
        detail.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        detail.textColor = .secondaryLabelColor
        detail.lineBreakMode = .byTruncatingMiddle
        let cell = NSTableCellView()
        cell.toolTip = SavedJobs.summary(job.options)
        for view in [name, detail] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            cell.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6),
                view.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6),
            ])
        }
        NSLayoutConstraint.activate([
            name.topAnchor.constraint(equalTo: cell.topAnchor, constant: 3),
            detail.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 1),
        ])
        return cell
    }
}
#endif
