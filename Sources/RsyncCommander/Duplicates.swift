#if canImport(AppKit)
import AppKit
import CryptoKit

/// Hľadanie duplicít podľa obsahu v priečinku a jeho podpriečinkoch: najprv rovnaká veľkosť, potom súčet
/// prvých 64 kB, nakoniec SHA-256 celého súboru. Prázdne, skryté súbory a odkazy sa preskakujú.
/// To isté robí okno pre Linux a Windows (DuplicatesDialog v linux/rsync_commander.py).
enum Duplicates {
    struct File {
        let path: String
        let size: Int64
        let modified: Date
    }

    static let fileLimit = 200_000

    private static func digest(_ path: String, limit: Int?, cancelled: () -> Bool) -> String? {
        guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        var read = 0
        while limit.map({ read < $0 }) ?? true {
            if cancelled() { return nil }
            let want = limit.map { min(1 << 20, $0 - read) } ?? 1 << 20
            // Chyba čítania: súčet časti súboru by sa nesmel vydávať za súčet celého.
            let chunk: Data
            do { chunk = try handle.read(upToCount: want) ?? Data() } catch { return nil }  // nil od read = koniec súboru
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
            read += chunk.count
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Skupiny rovnakých súborov (každá aspoň dva), najväčšie plytvanie navrchu.
    static func find(in folder: String, minimumSize: Int64 = 1, progress: (String) -> Void = { _ in },
                     cancelled: () -> Bool = { false }) -> [[File]] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
        var bySize: [Int64: [File]] = [:]
        var count = 0
        // Cesty ako v paneli (/tmp, nie /private/tmp), aby sa dali ukázať a skrátiť na relatívne.
        let base = URL(fileURLWithPath: folder, isDirectory: true)
        // resolvingSymlinksInPath z /private/var urobí /var, enumerator však vracia /private/var – preto realpath.
        let resolved = realpath(folder, nil).map { pointer -> String in
            defer { free(pointer) }
            return String(cString: pointer)
        } ?? folder
        func shown(_ path: String) -> String {
            path.hasPrefix(resolved + "/") ? (folder as NSString).appendingPathComponent(String(path.dropFirst(resolved.count + 1))) : path
        }
        if let walker = FileManager.default.enumerator(at: base,
                                                       includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsPackageDescendants]) {
            for case let url as URL in walker {
                if cancelled() { return [] }
                guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true,
                      values.isSymbolicLink != true, let size = values.fileSize.map(Int64.init), size >= max(1, minimumSize) else { continue }
                bySize[size, default: []].append(File(path: shown(url.path), size: size, modified: values.contentModificationDate ?? .distantPast))
                count += 1
                if count % 500 == 0 { progress(L("Prechádzam súbory: \(count)")) }
                if count >= fileLimit { break }
            }
        }
        var groups: [[File]] = []
        let candidates = bySize.values.filter { $0.count > 1 }
        for (index, same) in candidates.enumerated() {
            if cancelled() { return [] }
            progress(L("Porovnávam obsah: \(index + 1) z \(candidates.count)"))
            var byHead: [String: [File]] = [:]
            for file in same {
                if let head = digest(file.path, limit: 65536, cancelled: cancelled) { byHead[head, default: []].append(file) }
            }
            for heads in byHead.values where heads.count > 1 {
                // Malé súbory sú celé už v prvých 64 kB.
                if heads[0].size <= 65536 { groups.append(heads); continue }
                var byFull: [String: [File]] = [:]
                for file in heads {
                    if let full = digest(file.path, limit: nil, cancelled: cancelled) { byFull[full, default: []].append(file) }
                }
                groups += byFull.values.filter { $0.count > 1 }
            }
        }
        return groups.map { $0.sorted { $0.modified < $1.modified } }
            .sorted { Int64($0.count - 1) * $0[0].size > Int64($1.count - 1) * $1[0].size }
    }

    /// Miesto, ktoré duplicity zaberajú navyše (všetky kópie okrem jednej).
    static func wasted(_ groups: [[File]]) -> Int64 {
        groups.reduce(0) { $0 + Int64($1.count - 1) * ($1.first?.size ?? 0) }
    }
}

final class DuplicatesController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    private enum Row {
        case group(Int)
        case file(Int, Int)
    }

    let panel: NSWindow   // aj pre --dialog-snapshots
    private let folder: String
    private let table = NSTableView()
    private let status = NSTextField(labelWithString: "")
    private let spinner = StackSpinner()
    private let markButton = NSButton()
    private let trashButton = NSButton()
    private let showButton = NSButton()
    private let panelButton = NSButton()
    private weak var parent: NSWindow?
    private(set) var groups: [[Duplicates.File]] = []
    private var rows: [Row] = []
    private(set) var marked: Set<String> = []
    /// Beží presun do Koša: označovanie ani mazanie sa nedá.
    private(set) var deleting = false
    private var closed = false
    private var run = SizeRun()
    private static let sizeFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()
    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()

    /// (priečinok, názov) – panel doň prejde a súbor označí.
    var onShow: ((String, String) -> Void)?
    /// (názov, priečinok, celé cesty) – všetky duplicity v paneli ako zoznam (virtuálny panel).
    var onPanel: ((String, String, [String]) -> Void)?
    /// Po presune do koša sa panely obnovia.
    var onChange: (() -> Void)?

    init(folder: String) {
        self.folder = folder
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 520),
                         styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.minSize = NSSize(width: 640, height: 340)
        build()
        search()
    }

    private func build() {
        let title = NSTextField(labelWithString: L("Hľadať duplicity"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let place = NSTextField(labelWithString: L("Rovnaký obsah v priečinku \(folder) a jeho podpriečinkoch"))
        place.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        place.textColor = .secondaryLabelColor
        place.lineBreakMode = .byTruncatingMiddle
        place.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        for (id, heading, width) in [("mark", "", 26.0), ("path", L("Súbor"), 470.0), ("date", L("Zmenené"), 150.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = heading
            column.width = width
            if id == "mark" { column.minWidth = 26; column.maxWidth = 26 }
            table.addTableColumn(column)
        }
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.rowHeight = 20
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(showTapped)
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
        func setup(_ button: NSButton, _ title: String, _ action: Selector, tip: String? = nil) {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
            button.toolTip = tip
        }
        setup(markButton, L("Označiť všetky okrem najstaršieho"), #selector(markTapped),
              tip: L("V každej skupine ostane neoznačený najstarší súbor (zvyčajne originál)."))
        setup(showButton, L("Ukázať v paneli"), #selector(showTapped))
        setup(trashButton, L("Presunúť označené do koša…"), #selector(trashTapped))
        setup(panelButton, L("Všetky do panela"), #selector(panelTapped),
              tip: L("Všetky duplicity sa ukážu v paneli ako zoznam – dajú sa porovnať, kopírovať či mazať ako v priečinku. ⌫ sa vráti do priečinka."))
        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
        close.bezelStyle = .rounded
        close.keyEquivalent = "\u{1b}"
        // Stav na vlastnom riadku – vedľa piatich tlačidiel by sa z neho ukázalo len „Hľa…“.
        let statusRow = NSStackView(views: [spinner, status])
        statusRow.orientation = .horizontal
        statusRow.spacing = 6
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [markButton, showButton, panelButton, trashButton, spacer, close])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        let views: [NSView] = [title, place, scroll, statusRow, bottom]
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
            place.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4),
            scroll.topAnchor.constraint(equalTo: place.bottomAnchor, constant: 10),
            statusRow.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 8),
            bottom.topAnchor.constraint(equalTo: statusRow.bottomAnchor, constant: 10),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ]
        NSLayoutConstraint.activate(constraints)
        panel.contentView = content
        updateButtons()
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    private func search() {
        run.cancel()
        run = SizeRun()
        let run = self.run
        let folder = self.folder
        spinner.startAnimation(nil)
        status.stringValue = L("Hľadám…")
        DispatchQueue.global(qos: .userInitiated).async {
            let found = Duplicates.find(in: folder, progress: { text in
                DispatchQueue.main.async { [weak self] in if !run.isCancelled { self?.status.stringValue = text } }
            }, cancelled: { run.isCancelled })
            DispatchQueue.main.async { [weak self] in
                guard let self, !run.isCancelled else { return }
                self.spinner.stopAnimation(nil)
                self.groups = found
                self.rebuild()
            }
        }
    }

    private func rebuild() {
        rows = []
        for (g, group) in groups.enumerated() {
            rows.append(.group(g))
            for f in group.indices { rows.append(.file(g, f)) }
        }
        table.reloadData()
        updateStatus()
        updateButtons()
    }

    private func updateStatus() {
        if groups.isEmpty {
            status.stringValue = L("Žiadne duplicity sa nenašli.")
            return
        }
        let wasted = Self.sizeFormatter.string(fromByteCount: Duplicates.wasted(groups))
        var text = L("Skupín: \(groups.count), navyše zaberajú \(wasted)")
        if !marked.isEmpty {
            let size = groups.flatMap { $0 }.filter { marked.contains($0.path) }.reduce(Int64(0)) { $0 + $1.size }
            text += " · " + L("označené: \(marked.count) (\(Self.sizeFormatter.string(fromByteCount: size)))")
        }
        status.stringValue = text
    }

    var canMark: Bool { markButton.isEnabled }
    var canTrash: Bool { trashButton.isEnabled }

    private func updateButtons() {
        markButton.isEnabled = !groups.isEmpty && !deleting
        panelButton.isEnabled = !groups.isEmpty
        trashButton.isEnabled = !marked.isEmpty && !deleting
        showButton.isEnabled = selectedFile() != nil
    }

    private func selectedFile() -> Duplicates.File? {
        let row = table.selectedRow >= 0 ? table.selectedRow : table.clickedRow
        guard row >= 0, row < rows.count, case .file(let g, let f) = rows[row] else { return nil }
        return groups[g][f]
    }

    private func relative(_ path: String) -> String {
        let prefix = folder.hasSuffix("/") ? folder : folder + "/"
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path
    }

    @objc func markTapped() {
        guard !deleting else { return }
        marked = Set(groups.flatMap { $0.dropFirst().map(\.path) })
        table.reloadData()
        updateStatus()
        updateButtons()
    }

    @objc private func toggleMark(_ sender: NSButton) {
        let row = sender.tag
        guard !deleting, row < rows.count, case .file(let g, let f) = rows[row] else { return }
        let path = groups[g][f].path
        if sender.state == .on { marked.insert(path) } else { marked.remove(path) }
        updateStatus()
        updateButtons()
    }

    /// Zmizla by celá skupina? Súbor, ktorý práve maže iné mazanie (napr. z predošlého okna duplicít), sa za
    /// ostávajúci nepočíta.
    static func wouldLoseGroup(_ groups: [[String]], marked: Set<String>, busy: (String) -> Bool) -> Bool {
        groups.contains { group in
            group.contains { marked.contains($0) } && group.allSatisfy { marked.contains($0) || busy($0) }
        }
    }

    /// Súbor má stále veľkosť a čas zmeny z hľadania.
    static func unchanged(_ file: Duplicates.File) -> Bool {
        guard let values = try? URL(fileURLWithPath: file.path).resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) else { return false }
        return Int64(values.fileSize ?? -1) == file.size && (values.contentModificationDate ?? .distantPast) == file.modified
    }

    /// Zoznam mohol zostarnúť: každý označený súbor musí byť nezmenený a z jeho skupiny musí ostať nezmenený
    /// neoznačený súbor, ktorý práve nemaže iné mazanie.
    static func stale(_ groups: [[Duplicates.File]], marked: Set<String>, busy: (String) -> Bool) -> Bool {
        groups.contains { group in
            group.contains { marked.contains($0.path) }
                && (group.contains { marked.contains($0.path) && !unchanged($0) }
                    || !group.contains { !marked.contains($0.path) && !busy($0.path) && unchanged($0) })
        }
    }

    private func refuse(_ message: String, _ detail: String = "") {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = detail
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: panel)
    }

    func trashMarked() {
        guard !deleting else { return }
        // Kým bola otázka otvorená, mohol sa zoznam zmeniť (iné okno, iná appka, iné mazanie).
        let busy = Deletions.busyFilter()
        if Self.wouldLoseGroup(groups.map { $0.map(\.path) }, marked: marked, busy: busy) {
            refuse(L("V niektorej skupine sú označené všetky súbory"), L("Aspoň jeden súbor z každej skupiny musí ostať. Odznačte ho a skúste znova."))
            return
        }
        let paths = groups.flatMap { $0.map(\.path) }.filter { marked.contains($0) }
        let snapshot = groups, chosen = marked
        var groupOf: [String: [Duplicates.File]] = [:]
        for group in snapshot { for file in group { groupOf[file.path] = group } }
        // Súbory sa čítajú len vo vlákne mazania (pomalý disk nezdrží okno): najprv celý výber – pri zmene sa nespraví
        // nič – a potom ešte tesne pred každým súborom.
        var changed = false
        let preflight: () -> Bool = {
            changed = Self.stale(snapshot, marked: chosen, busy: busy)
            return !changed
        }
        let stillSafe: (String) -> Bool = { path in
            guard let group = groupOf[path] else { return false }
            return group.contains { $0.path == path && Self.unchanged($0) }
                && group.contains { !chosen.contains($0.path) && Self.unchanged($0) }
        }
        let started = Deletions.trash(paths, host: panel, offerPermanent: false, preflight: preflight, guardItem: stillSafe) { [weak self] removed, failed in
            guard let self else { return }
            self.deleting = false
            let gone = Set(removed)
            self.groups = self.groups.map { $0.filter { !gone.contains($0.path) } }.filter { $0.count > 1 }
            self.marked.subtract(gone)
            self.rebuild()
            self.onChange?()
            if changed { self.refuse(L("medzitým sa zmenil, nezmazaný")) }
            if !failed.isEmpty { self.status.stringValue = L("Do koša sa nepodarilo presunúť: \(failed.count)") }
        }
        if started {
            deleting = true
            table.reloadData()
            updateButtons()
        }
    }

    /// Pred prepisovaním overí výber na pozadí (pomalý disk nezdrží okno). Zatiaľ sa označovať ani mazať nedá;
    /// keď používateľ medzitým panel zavrie, nezačne sa nič.
    func verifyBeforeShred(then start: @escaping () -> Void) {
        guard !deleting else { return }
        let snapshot = groups, chosen = marked, busy = Deletions.busyFilter()
        deleting = true
        table.reloadData()
        updateButtons()
        DispatchQueue.global(qos: .userInitiated).async {
            let changed = Self.stale(snapshot, marked: chosen, busy: busy)
            DispatchQueue.main.async {
                self.deleting = false
                self.table.reloadData()
                self.updateButtons()
                if self.closed { return }
                if changed {
                    self.refuse(L("medzitým sa zmenil, nezmazaný"))
                    return
                }
                start()
            }
        }
    }

    @objc private func trashTapped() {
        guard !deleting else { return }
        // Nikdy nezmizne celá skupina: aspoň jeden súbor z každej musí ostať.
        if Self.wouldLoseGroup(groups.map { $0.map(\.path) }, marked: marked, busy: Deletions.busyFilter()) {
            let alert = NSAlert()
            alert.messageText = L("V niektorej skupine sú označené všetky súbory")
            alert.informativeText = L("Aspoň jeden súbor z každej skupiny musí ostať. Odznačte ho a skúste znova.")
            alert.addButton(withTitle: "OK")
            alert.beginSheetModal(for: panel)
            return
        }
        let alert = NSAlert()
        alert.messageText = L("Presunúť označené súbory (\(marked.count)) do koša?")
        alert.informativeText = L("Z koša ich ešte môžete vrátiť.")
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
                let paths = self.marked.sorted()
                if ShredTasks.hasActiveShred {
                    let busy = NSAlert()
                    busy.messageText = L("Prepisovanie ešte beží")
                    busy.addButton(withTitle: "OK")
                    busy.beginSheetModal(for: self.panel)
                    return
                }
                self.verifyBeforeShred {
                    ShredFlow.start(paths: paths, window: self.panel,
                                    showTransfers: { NSApp.sendAction(Selector(("showTransfers")), to: nil, from: nil) }) { status in
                        // Zmazané súbory už neexistujú; ostatné ostávajú označené.
                        if !status.isEmpty { self.status.stringValue = status }
                        FileWork.run("shredded:" + (paths.first ?? ""), {
                            Set(paths.filter { !FileManager.default.fileExists(atPath: $0) })
                        }) { gone in
                            self.groups = self.groups.map { $0.filter { !gone.contains($0.path) } }.filter { $0.count > 1 }
                            self.marked.subtract(gone)
                            self.rebuild()
                            self.onChange?()
                            if !status.isEmpty { self.status.stringValue = status }
                        }
                    }
                }
                return
            }
            guard response == .alertFirstButtonReturn else { return }
            self.trashMarked()
        }
    }

    private func close() {
        closed = true
        run.cancel()
        parent?.endSheet(panel)
    }

    @objc private func panelTapped() {
        let paths = groups.flatMap { $0.map(\.path) }
        guard !paths.isEmpty else { return }
        close()
        onPanel?(L("Duplicity (\(groups.count) skupín)"), folder, paths)
    }

    @objc private func showTapped() {
        guard let file = selectedFile() else { return }
        close()
        onShow?((file.path as NSString).deletingLastPathComponent, (file.path as NSString).lastPathComponent)
    }

    @objc func closeTapped() {
        close()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableViewSelectionDidChange(_ notification: Notification) { updateButtons() }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool {
        if case .file = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, isGroupRow row: Int) -> Bool {
        if case .group = rows[row] { return true }
        return false
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < rows.count else { return nil }
        switch rows[row] {
        case .group(let g):
            let group = groups[g]
            let label = NSTextField(labelWithString: L("\(group.count) × \(Self.sizeFormatter.string(fromByteCount: group[0].size))"))
            label.font = NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize)
            return label
        case .file(let g, let f):
            let file = groups[g][f]
            switch tableColumn?.identifier.rawValue {
            case "mark":
                let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(toggleMark(_:)))
                box.tag = row
                box.state = marked.contains(file.path) ? .on : .off
                box.isEnabled = !deleting
                return box
            case "date":
                let label = NSTextField(labelWithString: Self.dateFormatter.string(from: file.modified))
                label.textColor = .secondaryLabelColor
                return label
            default:
                let label = NSTextField(labelWithString: relative(file.path))
                label.lineBreakMode = .byTruncatingMiddle
                label.toolTip = file.path
                return label
            }
        }
    }
}
#endif
