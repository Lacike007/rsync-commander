import Foundation

/// „Čo zaberá miesto“: veľkosť každej položky priečinka cez `du` (aj na serveri cez SSH), najväčšie navrchu.
/// To isté robí okno pre Linux a Windows (SpaceDialog v linux/rsync_commander.py).
enum SpaceUsage {
    struct Item: Equatable {
        let name: String
        /// Zabrané miesto v bajtoch (bloky na disku, ako ukazuje du).
        let size: Int64
        var isDirectory: Bool
    }

    /// Príkaz pre shell (lokálny aj na serveri, macOS aj Linux), veľkosť každej položky priečinka.
    /// -x: nejde do iných diskov pripojených vnútri.
    static func command(_ folder: String) -> String {
        // Najprv typ každej položky („T<TAB>D|F<TAB>názov“), potom jeden du pre všetky („kB<TAB>./názov“): pevný odkaz
        // zdieľaný viacerými položkami sa tak započíta len raz a du beží namiesto shellu (exec), takže sa dá zastaviť.
        // Názvy s novým riadkom sa vynechajú – nimi by sa dal podvrhnúť riadok (napr. „..“) a Do koša by mierilo inam.
        // Pri obrovskom priečinku (dlhý zoznam argumentov) ide du po dávkach cez xargs.
        let quoted = SSH.quote(folder.isEmpty ? "." : folder)
        return "cd -- \(quoted) || exit 1; nl=$(printf '\\n_'); nl=${nl%_}; set --; for f in * .[!.]* ..?*; do "
            + "case $f in *\"$nl\"*) continue;; esac; { [ -e \"$f\" ] || [ -L \"$f\" ]; } || continue; "
            + "t=F; [ -d \"$f\" ] && [ ! -L \"$f\" ] && t=D; printf 'T\\t%s\\t%s\\n' \"$t\" \"$f\"; set -- \"$@\" \"./$f\"; done; "
            + "[ $# -gt 0 ] || exit 0; if [ $# -gt 4000 ]; then printf '%s\\0' \"$@\" | xargs -0 du -sk -x -- 2>/dev/null; exit 0; fi; "
            + "exec du -sk -x -- \"$@\" 2>/dev/null"
    }

    /// Položky z výstupu príkazu `command`: (celkom, položky od najväčšej). Názov musí byť obyčajná položka priečinka.
    static func parse(_ output: String) -> (total: Int64, items: [Item]) {
        var types: [(name: String, isDirectory: Bool)] = []
        var seen = Set<String>()
        var sizes: [String: Int64] = [:]
        // Delí sa presne na znaku nového riadka: „\r\n“ je pre Swift jeden znak a riadky by sa zliali.
        for scalars in output.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: true) {
            let line = String(String.UnicodeScalarView(scalars))
            let fields = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            if fields.count == 3, fields[0] == "T", fields[1] == "D" || fields[1] == "F" {
                let itemName = String(fields[2])
                guard isPlainName(itemName), seen.insert(itemName).inserted else { continue }
                types.append((itemName, fields[1] == "D"))
            } else if let tab = line.firstIndex(of: "\t"), let kilobytes = Int64(line[..<tab]), kilobytes >= 0,
                      line[line.index(after: tab)...].hasPrefix("./") {
                // Výstup `du` prišiel zo servera: pretečenie sa nezastaví (násobenie ani súčet), veľkosť sa len obmedzí.
                let (bytes, overflow) = kilobytes.multipliedReportingOverflow(by: 1024)
                sizes[String(line[line.index(tab, offsetBy: 3)...])] = overflow ? Int64.max / 1_000_000 : min(bytes, Int64.max / 1_000_000)
            }
        }
        let items = types.map { Item(name: $0.name, size: sizes[$0.name] ?? 0, isDirectory: $0.isDirectory) }
        let total = items.reduce(Int64(0)) { $0 &+ $1.size }   // každá položka je najviac Int64.max/10⁶; zdroj má menej než 10⁶ položiek
        return (total, items.sorted { $0.size != $1.size ? $0.size > $1.size : $0.name < $1.name })
    }

    /// Obyčajný názov položky v priečinku: nie prázdny, „.“, „..“, bez lomky a nového riadku.
    static func isPlainName(_ name: String) -> Bool {
        // Bez riadiacich znakov a oddeľovačov riadkov: nimi by sa dal podvrhnúť riadok alebo zmiasť potvrdenie.
        !name.isEmpty && name != "." && name != ".." && !name.contains("/")
            && !name.unicodeScalars.contains { $0.value < 0x20 || [0x7f, 0x85, 0x2028, 0x2029].contains($0.value) }
    }
}

#if canImport(AppKit)
import AppKit

/// Okno „Čo zaberá miesto“ nad priečinkom panela: dvojklik na priečinok ide dovnútra, Hore späť.
final class SpaceUsageController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let panel: NSWindow   // aj pre --dialog-snapshots
    private let table = NSTableView()
    private let place = NSTextField(labelWithString: "")
    private let status = NSTextField(labelWithString: "")
    private let spinner = StackSpinner()
    private let upButton = NSButton()
    private let showButton = NSButton()
    private let trashButton = NSButton()
    private weak var parent: NSWindow?
    private var folder: String
    private var items: [SpaceUsage.Item] = []
    private var total: Int64 = 0
    private var process: Process?
    private var generation = 0
    private static let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    /// (priečinok, názov) – panel doň prejde a položku označí.
    var onShow: ((String, String) -> Void)?
    /// Po presune do koša sa panely obnovia.
    var onChange: (() -> Void)?

    private var remote: RemoteLocation? { RemoteLocation(folder) }

    init(folder: String) {
        self.folder = folder
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 520),
                         styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.minSize = NSSize(width: 520, height: 340)
        build()
        load()
    }

    private func build() {
        let title = NSTextField(labelWithString: L("Čo zaberá miesto"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        place.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        place.textColor = .secondaryLabelColor
        place.lineBreakMode = .byTruncatingMiddle
        place.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for (id, heading, width) in [("name", L("Názov"), 330.0), ("size", L("Veľkosť"), 100.0), ("bar", "", 170.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = heading
            column.width = width
            table.addTableColumn(column)
        }
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.rowHeight = 20
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openTapped)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.init(1), for: .horizontal)
        func setup(_ button: NSButton, _ title: String, _ action: Selector) {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
        }
        setup(upButton, L("O úroveň vyššie"), #selector(upTapped))
        setup(showButton, L("Ukázať v paneli"), #selector(showTapped))
        setup(trashButton, L("Presunúť do koša…"), #selector(trashTapped))
        trashButton.isHidden = remote != nil
        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
        close.bezelStyle = .rounded
        close.keyEquivalent = "\u{1b}"
        let bottom = NSStackView(views: [spinner, status, upButton, showButton, trashButton, close])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        let m: CGFloat = 18
        var constraints: [NSLayoutConstraint] = []
        for view in [title, place, scroll, bottom] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            constraints.append(view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m))
            constraints.append(view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m))
        }
        constraints += [
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            place.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4),
            scroll.topAnchor.constraint(equalTo: place.bottomAnchor, constant: 10),
            bottom.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ]
        NSLayoutConstraint.activate(constraints)
        panel.contentView = content
        panel.initialFirstResponder = table
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    /// Správa, ktorá sa má ukázať po najbližšom načítaní namiesto súčtu.
    private var notice: String?

    private var remoteTask: SSH.Task?

    private func stop() {
        if let process, process.isRunning { process.terminate() }
        process = nil
        remoteTask?.cancel()
        remoteTask = nil
    }

    private func load() {
        generation += 1
        let current = generation
        stop()
        items = []
        total = 0
        table.reloadData()
        place.stringValue = folder
        spinner.startAnimation(nil)
        status.stringValue = L("Počítam veľkosti…")
        updateButtons()
        let finish: (String) -> Void = { [weak self] output in
            guard let self, current == self.generation else { return }
            self.spinner.stopAnimation(nil)
            let parsed = SpaceUsage.parse(output)
            self.items = parsed.items
            self.total = parsed.total
            self.table.reloadData()
            self.status.stringValue = self.notice ?? (parsed.items.isEmpty ? L("Priečinok je prázdny alebo sa nedá prečítať.")
                : L("Spolu \(Self.sizeFormatter.string(fromByteCount: parsed.total)) · položiek: \(parsed.items.count)"))
            self.notice = nil
            self.updateButtons()
        }
        if let remote {
            remoteTask = SSH.run(host: remote.host, command: "sh -c " + SSH.quote(SpaceUsage.command(remote.path))) { _, output in finish(output) }
            return
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", SpaceUsage.command(folder)]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        self.process = process
        DispatchQueue.global(qos: .userInitiated).async {
            var output = ""
            if (try? process.run()) != nil {
                output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                process.waitUntilExit()
            }
            DispatchQueue.main.async { finish(output) }
        }
    }

    private var selectedItems: [SpaceUsage.Item] {
        table.selectedRowIndexes.compactMap { $0 < items.count ? items[$0] : nil }
    }

    private func child(_ name: String) -> String {
        if let remote { return remote.child(name) }
        return (folder as NSString).appendingPathComponent(name)
    }

    private var parentFolder: String? {
        if let remote { return remote.parent }
        return folder == "/" ? nil : (folder as NSString).deletingLastPathComponent
    }

    private func updateButtons() {
        upButton.isEnabled = parentFolder != nil
        showButton.isEnabled = selectedItems.count == 1
        trashButton.isEnabled = !selectedItems.isEmpty && !deleting
    }

    /// Kým beží presun do Koša z tohto okna, mazať sa odtiaľ znova nedá.
    private(set) var deleting = false

    func trash(_ names: [String]) {
        let folder = self.folder
        let started = Deletions.trash(names.map { child($0) }, host: panel, offerPermanent: false) { [weak self] _, failed in
            guard let self else { return }
            self.deleting = false
            self.onChange?()
            if self.folder == folder, self.panel.isVisible {
                // Správa o neúspechu sa ukáže po načítaní, inak by ju hneď prepísal súčet.
                self.notice = failed.isEmpty ? nil
                    : L("Do koša sa nepodarilo presunúť: \(failed.map { ($0 as NSString).lastPathComponent }.joined(separator: ", "))")
                self.load()
            }
            self.updateButtons()
        }
        if started {
            deleting = true
            updateButtons()
        }
    }

    @objc private func openTapped() {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        guard row >= 0, row < items.count else { return }
        if items[row].isDirectory {
            folder = child(items[row].name)
            load()
        } else {
            showTapped()
        }
    }

    @objc private func upTapped() {
        guard let up = parentFolder else { return }
        folder = up
        load()
    }

    @objc private func showTapped() {
        guard let item = selectedItems.first else { return }
        stop()
        parent?.endSheet(panel)
        onShow?(folder, item.name)
    }

    @objc private func trashTapped() {
        let chosen = selectedItems.filter { SpaceUsage.isPlainName($0.name) }
        guard remote == nil, !chosen.isEmpty else { return }
        let size = chosen.reduce(Int64(0)) { $0 + $1.size }
        let alert = NSAlert()
        alert.messageText = chosen.count == 1 ? L("Presunúť „\(chosen[0].name)“ do koša?")
            : L("Presunúť položky (\(chosen.count)) do koša?")
        alert.informativeText = L("Uvoľní sa približne \(Self.sizeFormatter.string(fromByteCount: size)), keď kôš vyprázdnite. Z koša ich ešte môžete vrátiť.")
        alert.addButton(withTitle: L("Presunúť do koša"))
        let offerShred = Preferences.offerOverwriteDelete
        if offerShred {
            alert.addButton(withTitle: L("Prepísať a zmazať…")).hasDestructiveAction = true
            alert.informativeText += "\n\n" + L("Ponuku „Prepísať a zmazať“ vypnete v Nastaveniach → Súbory a prenosy → Súbory.")
        }
        alert.addButton(withTitle: L("Zrušiť")).keyEquivalent = "\u{1b}"
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self else { return }
            if offerShred, response == .alertSecondButtonReturn {
                let paths = chosen.map { self.child($0.name) }
                if ShredTasks.hasActiveShred {
                    let busy = NSAlert()
                    busy.messageText = L("Prepisovanie ešte beží")
                    busy.addButton(withTitle: "OK")
                    busy.beginSheetModal(for: self.panel)
                    return
                }
                DispatchQueue.main.async {
                    ShredFlow.start(paths: paths, window: self.panel,
                                    showTransfers: { NSApp.sendAction(Selector(("showTransfers")), to: nil, from: nil) }) { status in
                        self.onChange?()
                        self.notice = status.isEmpty ? nil : status
                        self.load()
                    }
                }
                return
            }
            guard response == .alertFirstButtonReturn else { return }
            self.trash(chosen.map(\.name))
        }
    }

    @objc private func closeTapped() {
        stop()
        generation += 1
        parent?.endSheet(panel)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < items.count else { return nil }
        let item = items[row]
        switch tableColumn?.identifier.rawValue {
        case "size":
            let label = NSTextField(labelWithString: Self.sizeFormatter.string(fromByteCount: item.size))
            label.alignment = .right
            return label
        case "bar":
            let bar = NSLevelIndicator()
            bar.levelIndicatorStyle = .continuousCapacity
            bar.minValue = 0
            bar.maxValue = 1000
            bar.doubleValue = total > 0 ? Double(item.size) * 1000 / Double(total) : 0
            bar.fillColor = .controlAccentColor
            bar.warningValue = 2000
            bar.criticalValue = 2000
            bar.toolTip = total > 0 ? String(format: "%.1f %%", Double(item.size) * 100 / Double(total)) : nil
            return bar
        default:
            let label = NSTextField(labelWithString: (item.isDirectory ? "📁 " : "") + item.name)
            label.lineBreakMode = .byTruncatingMiddle
            return label
        }
    }
}
#endif
