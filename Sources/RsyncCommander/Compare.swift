import Foundation

/// Jeden rozdiel medzi ľavým a pravým priečinkom.
struct CompareItem {
    enum Kind {
        case onlyLeft, onlyRight, newerLeft, newerRight, differs
    }

    /// Cesta vzhľadom na porovnávané priečinky.
    let path: String
    let kind: Kind
    /// Smer prenosu: true = zľava doprava.
    var toRight: Bool
    var checked: Bool
    /// Názov, ktorý rsync nevie ukázať jednoznačne (nový riadok \#012 / \#015 a doslovné „\#012“ splývajú): ukáže sa
    /// ako rozdiel, ale synchronizovať sa nedá – inak by sa mohol preniesť iný súbor.
    var ambiguous = false

    /// Pri súbore, ktorý je len na jednej strane, sa smer zmeniť nedá.
    var canFlip: Bool { kind != .onlyLeft && kind != .onlyRight }
}

/// Porovnanie dvoch priečinkov dvoma skúšobnými behmi rsyncu (tam a späť) s voľbou --update.
/// Nič sa pri ňom neprenáša ani nemaže.
enum FolderCompare {
    private static let lineRegex = try! NSRegularExpression(pattern: #"^([<>ch.])([fdLDS])(\S{7,14}) (.+)$"#,
        options: .dotMatchesLineSeparators)   // „.“ inak nezachytí U+2028/U+0085 v názve súboru

    static func contentsArgument(_ path: String) -> String {
        if let remote = RemoteLocation(path) { return remote.contentsArgument }
        var local = (path as NSString).expandingTildeInPath
        if !local.hasSuffix("/") { local += "/" }
        return local
    }

    static func arguments(from source: String, to target: String, options: JobOptions,
                          checksum: Bool, tool: RsyncTool) -> [String] {
        var args = [options.archive ? "-a" : "-rlt", "-u", "--dry-run", "--itemize-changes"]
        if checksum { args.append("--checksum") }
        // -8 nechá názvy s diakritikou tak, ako sú (vstavaný rsync to robí v prostredí LC_ALL=C sám).
        if tool.isModern { args.append("-8") }
        for pattern in options.excludePatterns { args.append("--exclude=\(pattern)") }
        if let host = [source, target].compactMap({ RemoteLocation($0)?.host }).first {
            args += SSH.shellArguments(for: host) + RsyncCommand.protectionArguments(tool: tool)
        }
        return args + ["--", Platform.toolPath(contentsArgument(source)), Platform.toolPath(contentsArgument(target))]
    }

    /// Z výpisu --itemize-changes vyberie súbory, ktoré by sa preniesli: (cesta, je nový).
    static func parse(_ output: String) -> [(path: String, isNew: Bool)] {
        var result: [(String, Bool)] = []
        for raw in output.split(separator: "\n") {
            let line = String(raw)
            let ns = line as NSString
            guard let m = lineRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let action = ns.substring(with: m.range(at: 1))
            let type = ns.substring(with: m.range(at: 2))
            // "." = líšia sa len práva či čas; priečinky vzniknú samy so súbormi.
            guard action != ".", type == "f" || type == "L" else { continue }
            var path = ns.substring(with: m.range(at: 4))
            if type == "L", let arrow = path.range(of: " -> ") { path = String(path[..<arrow.lowerBound]) }
            result.append((path, ns.substring(with: m.range(at: 3)).hasPrefix("+")))
        }
        return result
    }

    static func merge(leftToRight: [(path: String, isNew: Bool)],
                      rightToLeft: [(path: String, isNew: Bool)]) -> [CompareItem] {
        let back = Dictionary(rightToLeft.map { ($0.path, $0.isNew) }, uniquingKeysWith: { a, _ in a })
        var items: [CompareItem] = []
        var seen = Set<String>()
        for entry in leftToRight where seen.insert(entry.path).inserted {
            if back[entry.path] != nil {
                // Preniesol by sa oboma smermi: rovnaký čas, iný obsah – rozhodnúť musí človek.
                items.append(CompareItem(path: entry.path, kind: .differs, toRight: true, checked: false))
            } else {
                items.append(CompareItem(path: entry.path, kind: entry.isNew ? .onlyLeft : .newerLeft,
                                         toRight: true, checked: true))
            }
        }
        for entry in rightToLeft where seen.insert(entry.path).inserted {
            items.append(CompareItem(path: entry.path, kind: entry.isNew ? .onlyRight : .newerRight,
                                     toRight: false, checked: true))
        }
        // Nejednoznačný názov ostane v zozname ako rozdiel (porovnanie nesmie povedať „zhodujú sa“), no neoznačený.
        for index in items.indices where items[index].path.contains("\\#012") || items[index].path.contains("\\#015") {
            items[index].ambiguous = true
            items[index].checked = false
        }
        return items.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// Bežiace porovnanie; dá sa zrušiť.
    final class Run {
        private let lock = NSLock()
        private var process: Process?
        private var cancelled = false

        var isCancelled: Bool {
            lock.lock()
            defer { lock.unlock() }
            return cancelled
        }

        func cancel() {
            lock.lock()
            cancelled = true
            let running = process
            lock.unlock()
            if running?.isRunning == true { running?.terminateTree() }
        }

        fileprivate func set(_ p: Process?) {
            lock.lock()
            process = p
            let late = cancelled
            lock.unlock()
            // Zrušené skôr, než sa proces spustil.
            if late, p?.isRunning == true { p?.terminateTree() }
        }
    }

    static func rsync(_ args: [String], host: String?, tool: RsyncTool, run: Run) -> (Int32, String, String) {
        let p = Process()
        p.setExact(tool: tool.path, arguments: args)
        var env = SSH.environment(host: host)
        env["LC_ALL"] = "C"
        p.environment = env
        p.standardInput = FileHandle.nullDevice
        let out = Pipe()
        let err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do {
            try p.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }
        run.set(p)
        var errData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global().async {
            errData = err.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        p.waitUntilExit()
        run.set(nil)
        return (p.terminationStatus, RsyncCommand.decodeOutput(data), String(decoding: errData, as: UTF8.self))
    }

    /// `completion(rozdiely, chyba)` sa volá na hlavnom vlákne; po zrušení sa nezavolá.
    @discardableResult
    static func compare(left: String, right: String, options: JobOptions, checksum: Bool,
                        tool: RsyncTool = .current,
                        completion: @escaping ([CompareItem]?, String?) -> Void) -> Run {
        let run = Run()
        // Aj porovnanie spúšťa rsync na serveri: neplatný server alebo cesta, ktorú by starý rsync vzal ako prepínač.
        if let problem = RsyncCommand.remoteProblem(in: [left, right], tool: tool) {
            DispatchQueue.main.async { completion(nil, problem.message) }
            return run
        }
        let host = [left, right].compactMap { RemoteLocation($0)?.host }.first
        DispatchQueue.global(qos: .userInitiated).async {
            // Čo vie rsync na serveri; so starým sa názvy so špeciálnymi znakmi odmietnu.
            let tool = ServerRsync.tool(tool, paths: [left, right], extraArgs: "")
            if let problem = RsyncCommand.remoteProblem(in: [left, right], tool: tool) {
                DispatchQueue.main.async { if !run.isCancelled { completion(nil, problem.message) } }
                return
            }
            var lists: [[(path: String, isNew: Bool)]] = []
            var failure: String?
            for (source, target) in [(left, right), (right, left)] {
                let args = arguments(from: source, to: target, options: options, checksum: checksum, tool: tool)
                let (status, output, errors) = rsync(args, host: host, tool: tool, run: run)
                if run.isCancelled { return }
                // 24 = niektoré súbory medzitým zmizli; výpis je aj tak použiteľný.
                if status != 0 && status != 24 {
                    let lines = errors.split(separator: "\n").map(String.init)
                        .filter { !$0.hasPrefix("rsync error:") && !$0.trimmingCharacters(in: .whitespaces).isEmpty }
                    failure = lines.first ?? "rsync \(status)"
                    break
                }
                lists.append(parse(output))
            }
            let items = failure == nil ? merge(leftToRight: lists[0], rightToLeft: lists[1]) : nil
            DispatchQueue.main.async { completion(items, failure) }
        }
        return run
    }

    /// Cesta z výstupu rsyncu (možno nepriateľský server) smie byť len relatívna a bez „..“.
    static func isSafeRelative(_ path: String) -> Bool {
        !path.isEmpty && !path.hasPrefix("/") && !path.contains("\n") && !path.contains("\0")
            && !path.components(separatedBy: "/").contains("..")
    }

    /// Zoznam súborov pre `rsync --files-from`; nebezpečné cesty (absolútne, s „..“) vynechá.
    static func writeList(_ paths: [String]) -> String? {
        let paths = paths.filter(isSafeRelative)
        guard !paths.isEmpty else { return nil }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-files-\(UUID().uuidString).txt")
        // Len pre vlastníka: na Linuxe je dočasný priečinok spoločné /tmp.
        // Každý záznam s "./": rsync inak berie riadky začínajúce # alebo ; za komentár.
        let text = paths.map { "./" + $0 }.joined(separator: "\n") + "\n"
        return FileManager.default.createFile(atPath: url.path, contents: Data(text.utf8),
                                              attributes: [.posixPermissions: 0o600]) ? url.path : nil
    }
}

// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Okno s rozdielmi medzi panelmi: pri každom súbore zaškrtávacie políčko a smer prenosu.
final class CompareController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let panel: NSWindow   // aj pre --dialog-snapshots
    private let table = PaneTableView()
    private let status = NSTextField(labelWithString: "")
    private let spinner = StackSpinner()
    private let checksum = NSButton(checkboxWithTitle: L("Porovnať aj obsah súborov (kontrolné súčty, pomalšie)"), target: nil, action: nil)
    private let syncButton = NSButton()
    private let again = NSButton()
    private let summarize = NSButton()
    private let toPanes = NSButton()
    private var items: [CompareItem] = []
    private var run: FolderCompare.Run?
    /// Práve beží porovnávanie (číta oba priečinky). Otvorené okno s hotovým výsledkom sa nepočíta.
    private(set) var isComparing = false
    private weak var parent: NSWindow?

    private let left: String
    private let right: String
    private let options: JobOptions

    /// Úlohy na spustenie: najviac jedna zľava doprava a jedna sprava doľava.
    var onSync: (([JobOptions]) -> Void)?
    /// Rozdielne položky do panelov ako zoznam (virtuálny panel): ľavé do ľavého, pravé do pravého (len na tomto počítači).
    var onPanes: (([String], [String]) -> Void)?

    /// Rozdielne položky, ktoré na danej strane existujú (len strana na tomto počítači, bez nejednoznačných názvov).
    static func panePaths(_ items: [CompareItem], root: String, left: Bool) -> [String] {
        guard RemoteLocation(root) == nil, !RsyncCommand.isRemote(root) else { return [] }
        // Cesty prichádzajú z výstupu rsync (možno nepriateľský server): absolútne, s „..“ či mimo koreňa vypadnú.
        let base = (root as NSString).standardizingPath
        return items.filter { !$0.ambiguous && ($0.kind != (left ? .onlyRight : .onlyLeft)) }
            .filter { item in
                FolderCompare.isSafeRelative(item.path)
                    && ((root as NSString).appendingPathComponent(item.path) as NSString).standardizingPath.hasPrefix(base == "/" ? "/" : base + "/")
            }
            .map { (root as NSString).appendingPathComponent($0.path) }
            .filter { FileManager.default.fileExists(atPath: $0) }
    }

    init(left: String, right: String, options: JobOptions) {
        self.left = left
        self.right = right
        self.options = options
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 540),
                         styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.minSize = NSSize(width: 640, height: 360)

        let title = NSTextField(labelWithString: L("Porovnanie priečinkov"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        func pathLabel(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingMiddle
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            return label
        }
        let leftLabel = pathLabel(L("Vľavo: \(left)"))
        let rightLabel = pathLabel(L("Vpravo: \(right)"))

        func column(_ id: String, _ title: String, width: CGFloat, flexible: Bool = false) {
            let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            col.title = title
            col.width = width
            col.minWidth = flexible ? 160 : width
            if !flexible { col.maxWidth = width }
            col.resizingMask = flexible ? .autoresizingMask : []
            table.addTableColumn(col)
        }
        column("check", "", width: 26)
        column("direction", L("Smer"), width: 48)
        column("path", L("Súbor"), width: 480, flexible: true)
        column("state", L("Stav"), width: 190)
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 20
        table.allowsMultipleSelection = true
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .reverseSequentialColumnAutoresizingStyle
        table.onKey = { [weak self] event in
            guard let self, event.keyCode == 49 else { return false }
            self.toggleSelected()
            return true
        }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.init(1), for: .horizontal)
        let statusRow = NSStackView(views: [spinner, status])
        statusRow.orientation = .horizontal
        statusRow.spacing = 6

        func button(_ title: String, _ action: Selector) -> NSButton {
            let b = NSButton(title: title, target: self, action: action)
            b.bezelStyle = .rounded
            return b
        }
        let all = button(L("Označiť všetko"), #selector(checkAll))
        let none = button(L("Zrušiť označenie"), #selector(checkNone))
        again.title = L("Porovnať znova")
        again.bezelStyle = .rounded
        again.target = self
        again.action = #selector(compareAgain)
        checksum.toolTip = L("Bez tejto voľby sa súbory porovnávajú podľa veľkosti a času zmeny.")
        let spacer1 = NSView()
        spacer1.setContentHuggingPriority(.init(1), for: .horizontal)
        // Zhrnutie rozdielov cez AI: odošlú sa len cesty a druh rozdielu, nie obsah súborov (najprv sa ukáže čo).
        summarize.title = L("Zhrnúť (AI)")
        summarize.bezelStyle = .rounded
        summarize.target = self
        summarize.action = #selector(summarizeTapped)
        summarize.isHidden = !AIAPI.ready
        summarize.isEnabled = false
        toPanes.title = L("Do panelov")
        toPanes.bezelStyle = .rounded
        toPanes.target = self
        toPanes.action = #selector(toPanesTapped)
        toPanes.toolTip = L("Rozdielne položky sa ukážu v paneloch ako zoznam (ľavé vľavo, pravé vpravo) – dajú sa kopírovať, presúvať či mazať ako v priečinku. ⌫ sa vráti do priečinka.")
        toPanes.isEnabled = false
        toPanes.isHidden = RsyncCommand.isRemote(left) && RsyncCommand.isRemote(right)
        let tools = NSStackView(views: [all, none, spacer1, checksum, summarize, toPanes, again])
        tools.orientation = .horizontal
        tools.spacing = 8

        let close = button(L("Zavrieť"), #selector(closeTapped))
        close.keyEquivalent = "\u{1b}"
        syncButton.title = L("Synchronizovať označené")
        syncButton.bezelStyle = .rounded
        syncButton.target = self
        syncButton.action = #selector(syncTapped)
        syncButton.keyEquivalent = "\r"
        let hint = pathLabel(L("Medzerník označí alebo odznačí vybrané riadky. Klik na šípku otočí smer. Nič sa nemaže."))
        hint.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [hint, close, syncButton])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        let views: [NSView] = [title, leftLabel, rightLabel, tools, scroll, statusRow, bottom]
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let m: CGFloat = 18
        var constraints: [NSLayoutConstraint] = []
        for view in views {
            constraints.append(view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m))
            constraints.append(view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m))
        }
        constraints += [
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            leftLabel.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 6),
            rightLabel.topAnchor.constraint(equalTo: leftLabel.bottomAnchor, constant: 2),
            tools.topAnchor.constraint(equalTo: rightLabel.bottomAnchor, constant: 10),
            scroll.topAnchor.constraint(equalTo: tools.bottomAnchor, constant: 8),
            statusRow.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 6),
            bottom.topAnchor.constraint(equalTo: statusRow.bottomAnchor, constant: 12),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ]
        NSLayoutConstraint.activate(constraints)
        panel.contentView = content
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
        start()
    }

    @objc private func toPanesTapped() {
        let items = items, left = left, right = right
        FileWork.run("compare-panes", abandon: true, {
            (Self.panePaths(items, root: left, left: true), Self.panePaths(items, root: right, left: false))
        }) { [weak self] l, r in
            guard let self, self.panel.sheetParent != nil, !l.isEmpty || !r.isEmpty else { return }
            self.panel.sheetParent?.endSheet(self.panel)
            self.onPanes?(l, r)
        }
    }

    @objc private func summarizeTapped() {
        guard !items.isEmpty else { return }
        let prompt = AIAPI.comparePrompt(left: left, right: right, items: items)
        let language = Lang.titles[Lang.current] ?? "English"
        AIAnswerController.review(title: L("Zhrnutie porovnania"),
                                  system: "You explain folder comparisons for users of a file manager. Answer in \(language).",
                                  prompt: prompt, shown: prompt,
                                  note: L("Odošlú sa len cesty rozdielov (\(min(items.count, 300))), nie obsah súborov, do \(AIAPI.endpointHost(AIAPI.provider))."),
                                  folder: NSHomeDirectory())
    }

    // MARK: - Porovnanie

    private func start() {
        run?.cancel()
        isComparing = true
        items = []
        summarize.isEnabled = false
        toPanes.isEnabled = false
        table.reloadData()
        spinner.startAnimation(nil)
        status.stringValue = L("Porovnávam…")
        again.isEnabled = false
        syncButton.isEnabled = false
        run = FolderCompare.compare(left: left, right: right, options: options,
                                    checksum: checksum.state == .on) { [weak self] items, failure in
            guard let self else { return }
            self.isComparing = false
            self.spinner.stopAnimation(nil)
            self.again.isEnabled = true
            self.items = items ?? []
            self.summarize.isEnabled = !self.items.isEmpty
            self.toPanes.isEnabled = !self.items.isEmpty
            self.table.reloadData()
            if let failure {
                self.status.stringValue = L("Porovnanie zlyhalo: \(failure)")
            } else {
                self.updateStatus()
            }
        }
    }

    private func updateStatus() {
        let checked = items.filter { $0.checked }
        syncButton.isEnabled = !checked.isEmpty
        syncButton.title = checked.isEmpty ? L("Synchronizovať označené") : L("Synchronizovať označené (\(checked.count))")
        if items.isEmpty {
            status.stringValue = L("Priečinky sa zhodujú – nie je čo prenášať.")
            return
        }
        let toRight = checked.filter { $0.toRight }.count
        let unclear = items.filter { $0.kind == .differs && !$0.checked }.count
        var text = L("Rozdielov: \(items.count) · označené doprava: \(toRight), doľava: \(checked.count - toRight)")
        if unclear > 0 { text += L(" · nerozhodnuté: \(unclear)") }
        status.stringValue = text
    }

    // MARK: - Akcie

    private func setChecked(_ value: Bool, rows: IndexSet) {
        for row in rows where row < items.count && !items[row].ambiguous { items[row].checked = value }
        table.reloadData(forRowIndexes: rows, columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
        updateStatus()
    }

    private func toggleSelected() {
        let rows = table.selectedRowIndexes
        guard let first = rows.first, first < items.count else { return }
        setChecked(!items[first].checked, rows: rows)
    }

    @objc private func checkAll() { setChecked(true, rows: IndexSet(integersIn: 0..<items.count)) }
    @objc private func checkNone() { setChecked(false, rows: IndexSet(integersIn: 0..<items.count)) }
    @objc private func compareAgain() { start() }

    @objc private func checkTapped(_ sender: NSButton) {
        let row = table.row(for: sender)
        guard row >= 0, row < items.count else { return }
        setChecked(sender.state == .on, rows: [row])
    }

    @objc private func directionTapped(_ sender: NSButton) {
        let row = table.row(for: sender)
        guard row >= 0, row < items.count, items[row].canFlip, !items[row].ambiguous else { return }
        items[row].toRight.toggle()
        items[row].checked = true
        table.reloadData(forRowIndexes: [row], columnIndexes: IndexSet(integersIn: 0..<table.numberOfColumns))
        updateStatus()
    }

    @objc private func closeTapped() {
        run?.cancel()
        isComparing = false     // po zrušení sa dokončenie nezavolá
        parent?.endSheet(panel)
    }

    @objc private func syncTapped() {
        // Nejednoznačné názvy sa nesynchronizujú nikdy (aj keby boli označené) – mohol by sa preniesť iný súbor.
        let checked = items.filter { $0.checked && !$0.ambiguous }
        guard !checked.isEmpty else { return }
        var jobs: [JobOptions] = []
        for (toRight, source, target) in [(true, left, right), (false, right, left)] {
            let paths = checked.filter { $0.toRight == toRight }.map { $0.path }.filter(FolderCompare.isSafeRelative)
            guard !paths.isEmpty, let list = FolderCompare.writeList(paths) else { continue }
            var job = options
            job.mode = .copy
            job.sources = [source]
            job.destination = target
            job.contentsOnly = true
            job.dryRun = false
            job.filesFromPath = list
            jobs.append(job)
        }
        run?.cancel()
        isComparing = false     // po zrušení sa dokončenie nezavolá
        parent?.endSheet(panel)
        onSync?(jobs)
    }

    // MARK: - Tabuľka

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    private func stateText(_ item: CompareItem) -> String {
        switch item.kind {
        case .onlyLeft: return L("len vľavo")
        case .onlyRight: return L("len vpravo")
        case .newerLeft: return item.toRight ? L("novší vľavo") : L("novší vľavo – prepíše sa starším")
        case .newerRight: return item.toRight ? L("novší vpravo – prepíše sa starším") : L("novší vpravo")
        case .differs: return L("líši sa, rovnaký čas")
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn, row < items.count else { return nil }
        let item = items[row]
        switch column.identifier.rawValue {
        case "check":
            let box = NSButton(checkboxWithTitle: "", target: self, action: #selector(checkTapped(_:)))
            box.state = item.checked ? .on : .off
            box.isEnabled = !item.ambiguous
            if item.ambiguous { box.toolTip = L("Názov s novým riadkom sa nedá synchronizovať – skopírujte ho ručne.") }
            return box
        case "direction":
            let arrow = NSButton(title: item.kind == .differs && !item.checked ? "≠" : (item.toRight ? "→" : "←"),
                                 target: self, action: #selector(directionTapped(_:)))
            arrow.isBordered = false
            arrow.font = NSFont.systemFont(ofSize: 14, weight: .medium)
            arrow.contentTintColor = item.checked ? .labelColor : .tertiaryLabelColor
            arrow.isEnabled = item.canFlip && !item.ambiguous
            arrow.toolTip = item.canFlip ? L("Kliknutím otočíte smer prenosu") : nil
            return arrow
        default:
            let isPath = column.identifier.rawValue == "path"
            let label = NSTextField(labelWithString: isPath ? item.path : stateText(item))
            label.lineBreakMode = isPath ? .byTruncatingMiddle : .byTruncatingTail
            label.textColor = isPath ? (item.checked ? .labelColor : .secondaryLabelColor) : .secondaryLabelColor
            if isPath { label.toolTip = item.path }
            let cell = NSTableCellView()
            label.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(label)
            cell.textField = label
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
                label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
                label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            ])
            return cell
        }
    }
}
#endif
