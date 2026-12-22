// Editor slovníka prekladu (tabuľka dvoch stĺpcov) a krátka pomoc „Čo je slovník a kde ho vziať?“.
// Súbor číta a zapisuje jadro (rsc_translate.py), aby formát poznalo len jedno miesto; okno pre Linux a Windows má to isté
// v linux/rsync_commander.py.
#if canImport(AppKit)
import AppKit

/// Jedna požiadavka na jadro a odpoveď na ňu (čítanie a zápis slovníka trvá zlomok sekundy).
enum GlossaryCore {
    static func ask(_ request: [String: Any], timeout: TimeInterval = 15) -> [String: Any]? {
        let command: (executable: String, arguments: [String])
        if let test = TranslateConnection.testCommand {
            command = test
        } else if let engine = CastClient.engineCommand() {
            command = (engine.python, [engine.script, "translate-serve"])
        } else {
            return nil
        }
        guard var input = try? JSONSerialization.data(withJSONObject: request) else { return nil }
        input.append(Data("\n{\"cmd\":\"quit\"}\n".utf8))
        let process = Process(), inPipe = Pipe(), outPipe = Pipe()
        process.executableURL = URL(fileURLWithPath: command.executable)
        process.arguments = command.arguments
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("PYTHON") }
        environment["RSYNCCOMMANDER_LANG"] = Lang.current
        process.environment = environment
        process.standardInput = inPipe
        process.standardOutput = outPipe
        process.standardError = FileHandle.nullDevice
        signal(SIGPIPE, SIG_IGN)
        guard (try? process.run()) != nil else { return nil }
        let done = DispatchSemaphore(value: 0)
        var output = Data()
        DispatchQueue.global(qos: .userInitiated).async {
            output = outPipe.fileHandleForReading.readDataToEndOfFile()
            done.signal()
        }
        DispatchQueue.global(qos: .userInitiated).async {
            try? inPipe.fileHandleForWriting.write(contentsOf: input)
            try? inPipe.fileHandleForWriting.close()
        }
        guard done.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            return nil
        }
        for line in output.split(separator: 0x0A) {
            if let body = (try? JSONSerialization.jsonObject(with: Data(line))) as? [String: Any],
               ((body["event"] as? String) ?? "").hasPrefix("glossary_") { return body }
        }
        return nil
    }
}

/// Textové pole bunky: vkladanie viacerých riadkov alebo stĺpcov rieši editor.
private final class GlossaryFieldEditor: NSTextView {
    var pasteRows: ((String) -> Bool)?
    override func paste(_ sender: Any?) {
        if let text = NSPasteboard.general.string(forType: .string), pasteRows?(text) == true { return }
        super.paste(sender)
    }
    override func pasteAsPlainText(_ sender: Any?) { paste(sender) }
}

private final class GlossaryTable: NSTableView {
    var pasteRows: ((String) -> Void)?
    @objc func paste(_ sender: Any?) {
        if let text = NSPasteboard.general.string(forType: .string) { pasteRows?(text) }
    }
}

final class GlossaryEditor: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate, NSWindowDelegate {
    struct Row: Equatable {
        var line: Int?          // riadok pôvodného súboru (od 0); nil = nová dvojica
        var source = ""
        var target = ""
        var isEmpty: Bool { GlossaryEditor.trim(source).isEmpty && GlossaryEditor.trim(target).isEmpty }
    }
    static let maxEntries = 200, maxSide = 100
    static let maxRows = 1000   // ako GLOSSARY_ROWS_MAX v jadre

    enum ChangedChoice { case reload, saveNew, cancel }
    /// Súbor sa medzitým zmenil na disku. Predvolené je zrušiť (nič sa nestratí).
    /// `gone` = súbor už na disku nie je (niet čo načítať), `assigns` = nový súbor sa stane slovníkom jazyka.
    static var askChanged: (_ gone: Bool, _ assigns: Bool) -> ChangedChoice = { gone, assigns in
        let alert = NSAlert()
        alert.messageText = L("Súbor slovníka sa medzitým zmenil na disku.")
        var notes = gone ? [L("Súbor už na disku nie je (zmazaný, presunutý alebo premenovaný).")] : []
        if assigns { notes.append(L("Nový súbor sa stane slovníkom tohto jazyka.")) }
        alert.informativeText = notes.joined(separator: "\n")
        alert.addButton(withTitle: L("Zrušiť"))
        alert.addButton(withTitle: L("Uložiť ako nový súbor"))
        if !gone { alert.addButton(withTitle: L("Načítať znova (moje zmeny sa stratia)")) }
        switch alert.runKeyed() {
        case .alertSecondButtonReturn: return .saveNew
        case .alertThirdButtonReturn: return .reload
        default: return .cancel
        }
    }
    /// Tabuľka má chybu a zmeny: true = otvoriť pôvodný súbor bez nich.
    static var askOpenOriginal: (String) -> Bool = { problem in
        let alert = NSAlert()
        alert.messageText = L("Tabuľka má chybu: \(problem)")
        alert.addButton(withTitle: L("Pokračovať v úprave"))
        alert.addButton(withTitle: L("Otvoriť pôvodný súbor bez mojich zmien"))
        return alert.runKeyed() == .alertSecondButtonReturn
    }
    /// Vloženie jedného stĺpca by prepísalo vyplnené bunky.
    static var askOverwrite: (Int) -> Bool = { count in
        let alert = NSAlert()
        alert.messageText = L("Vloženie prepíše vyplnené bunky (\(count)).")
        alert.addButton(withTitle: L("Zrušiť"))
        alert.addButton(withTitle: L("Prepísať"))
        return alert.runKeyed() == .alertSecondButtonReturn
    }
    static var askQuit: () -> Bool = {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Slovník má neuložené zmeny.")
        alert.addButton(withTitle: L("Pokračovať v úprave"))
        alert.addButton(withTitle: L("Zahodiť a ukončiť"))
        return alert.runKeyed() == .alertSecondButtonReturn
    }
    /// Otvorené editory (slabo): pri ukončení appky sa na neuložené zmeny treba opýtať.
    private static let open = NSHashTable<GlossaryEditor>.weakObjects()
    /// True = appka smie skončiť (žiadne neuložené zmeny, alebo ich používateľ chce zahodiť).
    static func confirmQuit() -> Bool { !open.allObjects.contains { $0.editing && $0.changed } || askQuit() }

    /// Len pre --translate-selftest: namiesto modálneho okna.
    static var testRun: ((GlossaryEditor) -> Void)?
    static var askDiscard: () -> Bool = {
        let alert = NSAlert()
        alert.messageText = L("Zahodiť zmeny?")
        alert.addButton(withTitle: L("Pokračovať v úprave"))
        alert.addButton(withTitle: L("Zahodiť"))
        return alert.runKeyed() == .alertSecondButtonReturn
    }
    /// Súbor, ktorý sa nedá prečítať: true = otvoriť ho ako text.
    static var askBroken: (String) -> Bool = { message in
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: L("Otvoriť ako text"))
        alert.addButton(withTitle: L("Zrušiť"))
        return alert.runKeyed() == .alertFirstButtonReturn
    }

    private let path: String?
    private var lines: [String]
    private var isTable: Bool       // .csv: do pôvodného súboru sa nepíše, uloží sa kópia v appke
    private var digest: String?     // odtlačok súboru pri čítaní: cudzie zmeny sa pri uložení neprepíšu
    private let code: String
    private(set) var rows: [Row]
    private var original: [Row]
    private var result: URL?
    var assigns = false   // uložený súbor sa stane slovníkom jazyka (otvorené z Nastavení)
    private var running = false
    private var editing = false   // beží `run()` (aj v teste bez modálneho okna)

    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 400), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let table: NSTableView = GlossaryTable()
    private let problemLabel = NSTextField(wrappingLabelWithString: "")
    let saveButton = NSButton(title: L("Uložiť"), target: nil, action: nil)
    private lazy var fieldEditor: GlossaryFieldEditor = {
        let editor = GlossaryFieldEditor()
        editor.isFieldEditor = true
        editor.pasteRows = { [weak self] text in
            guard let self else { return false }
            return self.paste(text, at: self.table.editedRow, column: self.table.editedColumn)
        }
        return editor
    }()

    init(code: String, path: String? = nil, lines: [String]? = nil, rows: [Row] = [], table: Bool = false, digest: String? = nil) {
        self.code = code
        self.path = path
        self.lines = lines ?? [L("# Jedna dvojica na riadok: zdroj = cieľ")]
        isTable = table
        self.digest = digest
        original = rows
        self.rows = rows + [Row()]
        super.init()
        build()
        Self.open.add(self)
    }

    private func build() {
        window.title = L("Slovník: \(Translate.languageLabel(code, ui: Lang.current))")
        window.isReleasedWhenClosed = false
        window.delegate = self
        let width: CGFloat = 480
        func wrapping(_ text: String) -> NSTextField {
            let field = NSTextField(wrappingLabelWithString: text)
            field.preferredMaxLayoutWidth = width
            field.widthAnchor.constraint(equalToConstant: width).isActive = true
            return field
        }
        let intro = wrapping(L("Každý riadok je jeden výraz a jeho preklad, napríklad „Mr. Smith“ → „pán Smith“."))
        for (index, title) in [L("Výraz v origináli"), L("Preklad")].enumerated() {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("\(index)"))
            column.title = title
            column.width = 230
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 22
        table.gridStyleMask = [.solidVerticalGridLineMask, .solidHorizontalGridLineMask]
        table.allowsMultipleSelection = true
        table.allowsColumnReordering = false
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        (table as? GlossaryTable)?.pasteRows = { [weak self] text in
            guard let self else { return }
            let row = self.table.selectedRow >= 0 ? self.table.selectedRow : self.rows.count - 1
            _ = self.paste(text, at: row, column: 0, always: true)
        }
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        scroll.widthAnchor.constraint(equalToConstant: width).isActive = true
        scroll.heightAnchor.constraint(equalToConstant: 250).isActive = true

        let add = NSButton(title: "+", target: self, action: #selector(addClicked))
        add.toolTip = L("Pridať riadok")
        add.setAccessibilityLabel(L("Pridať riadok"))
        let remove = NSButton(title: "−", target: self, action: #selector(removeClicked))
        remove.toolTip = L("Odstrániť riadok")
        remove.setAccessibilityLabel(L("Odstrániť riadok"))
        for button in [add, remove] {
            button.bezelStyle = .rounded
            button.widthAnchor.constraint(equalToConstant: 40).isActive = true
        }
        let asText = NSButton(title: L("Otvoriť ako text"), target: self, action: #selector(asTextClicked))
        asText.bezelStyle = .rounded
        func spread(_ left: [NSView], _ right: [NSView]) -> NSView {
            let spacer = NSView()
            spacer.setContentHuggingPriority(.init(1), for: .horizontal)
            let row = NSStackView(views: left + [spacer] + right)
            row.spacing = 8
            row.widthAnchor.constraint(equalToConstant: width).isActive = true
            return row
        }
        let cancel = NSButton(title: L("Zrušiť"), target: self, action: #selector(cancelClicked))
        cancel.keyEquivalent = "\u{1b}"
        saveButton.target = self
        saveButton.action = #selector(saveClicked)
        saveButton.keyEquivalent = "\r"
        saveButton.keyEquivalentModifierMask = .command   // samotný Enter patrí tabuľke (ďalšia bunka)
        for button in [cancel, saveButton] { button.bezelStyle = .rounded }

        problemLabel.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        problemLabel.textColor = .systemRed
        problemLabel.preferredMaxLayoutWidth = width
        problemLabel.widthAnchor.constraint(equalToConstant: width).isActive = true
        problemLabel.heightAnchor.constraint(equalToConstant: 32).isActive = true

        var views: [NSView] = [intro, scroll, spread([add, remove], [asText])]
        if isTable {
            let note = wrapping(L("Súbor z tabuľky ostane bez zmeny; upravený slovník sa uloží ako kópia v appke."))
            note.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            note.textColor = .secondaryLabelColor
            views.append(note)
        }
        views += [problemLabel, spread([], [cancel, saveButton])]
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let root = NSView()
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor), stack.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor), stack.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        ])
        window.contentView = root
        window.setContentSize(root.fittingSize)
        table.reloadData()
        validate()
    }

    /// Ukáže okno; vráti uložený (alebo ako text otvorený) súbor, nil = zrušené.
    func run() -> URL? {
        editing = true
        defer { editing = false }
        if let test = Self.testRun {
            test(self)
            return result
        }
        NSApp.activate(ignoringOtherApps: true)
        window.center()
        running = true
        // Prázdny riadok je pripravený na písanie.
        RunLoop.main.perform(inModes: [.modalPanel]) { [weak self] in
            guard let self, self.running else { return }
            self.edit(row: self.rows.count - 1, column: 0)
        }
        NSApp.runModal(for: window)
        running = false
        window.orderOut(nil)
        return result
    }

    private func finish(_ url: URL?) {
        result = url
        if running { ModalStop.stop(window) }
    }

    // MARK: tabuľka

    static func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let tableColumn, rows.indices.contains(row) else { return nil }
        let column = tableColumn.identifier.rawValue == "1" ? 1 : 0
        let field = NSTextField(string: column == 0 ? rows[row].source : rows[row].target)
        field.isBordered = false
        field.drawsBackground = false
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.cell?.wraps = false
        field.delegate = self
        field.setAccessibilityLabel(tableColumn.title)
        return field
    }

    private func edit(row: Int, column: Int) {
        guard rows.indices.contains(row) else { return }
        table.selectRowIndexes([row], byExtendingSelection: false)
        table.scrollRowToVisible(row)
        table.editColumn(column, row: row, with: nil, select: true)
    }

    func controlTextDidChange(_ note: Notification) {
        guard let field = note.object as? NSTextField else { return }
        let row = table.row(for: field), column = table.column(for: field)
        if row >= 0, column >= 0 { set(row, column, field.stringValue) }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        let row = table.row(for: control), column = table.column(for: control)
        switch selector {
        case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
            move(from: row, column, forward: true)
        case #selector(NSResponder.insertBacktab(_:)):
            move(from: row, column, forward: false)
        case #selector(NSResponder.cancelOperation(_:)):
            cancelClicked()
        default:
            return false
        }
        return true
    }

    /// Enter a Tab: originál → preklad → originál ďalšieho riadku (na konci pribudne nový); Shift-Tab opačne.
    private func move(from row: Int, _ column: Int, forward: Bool) {
        guard row >= 0, column >= 0 else { return }
        if forward, column == 1, row == rows.count - 1, !rows[row].isEmpty { appendEmptyRow() }
        let cell = row * 2 + column + (forward ? 1 : -1)
        window.makeFirstResponder(table)
        if cell >= 0, cell < rows.count * 2 { edit(row: cell / 2, column: cell % 2) }
    }

    func windowWillReturnFieldEditor(_ sender: NSWindow, to client: Any?) -> Any? {
        client is NSTextField && table.row(for: client as! NSTextField) >= 0 ? fieldEditor : nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        cancelClicked()
        return false
    }

    // MARK: úpravy

    private func appendEmptyRow() {
        rows.append(Row())
        table.insertRows(at: [rows.count - 1], withAnimation: [])
    }

    func set(_ row: Int, _ column: Int, _ text: String) {
        guard rows.indices.contains(row) else { return }
        if column == 0 { rows[row].source = text } else { rows[row].target = text }
        if row == rows.count - 1, !rows[row].isEmpty { appendEmptyRow() }
        validate()
    }

    /// Dva stĺpce z tabuľkového programu (tabulátor) alebo riadky „a = b“ naplnia riadky od zvoleného. False = obyčajný
    /// text jednej bunky (vloží ho pole samo).
    @discardableResult
    func paste(_ text: String, at row: Int, column: Int, always: Bool = false) -> Bool {
        let pieces = text.components(separatedBy: .newlines).filter { !Self.trim($0).isEmpty }
        let structured = pieces.count > 1 || pieces.first.map { $0.contains("\t") || $0.contains(" = ") } == true
        guard structured || always, !pieces.isEmpty else { return false }
        guard pieces.count + filled.count <= Self.maxRows else {
            problemLabel.stringValue = L("Vložených riadkov je priveľa: tabuľka ich zobrazí najviac \(Self.maxRows).")
            return true
        }
        let pairs: [(String, String?)] = pieces.map { piece in
            if piece.contains("\t") {
                var cells = piece.components(separatedBy: "\t").map(Self.trim)
                while cells.count > 1, cells.last?.isEmpty == true { cells.removeLast() }
                return (cells[0], cells.count > 1 ? cells.dropFirst().joined(separator: " ") : nil)
            }
            if let cut = piece.range(of: "=") {
                return (Self.trim(String(piece[..<cut.lowerBound])), Self.trim(String(piece[cut.upperBound...])))
            }
            return (Self.trim(piece), nil)
        }
        if window.firstResponder === fieldEditor { window.makeFirstResponder(table) }
        var at = max(0, min(row, rows.count - 1))
        if !rows[at].isEmpty, pairs.first?.1 != nil { at = rows.count - 1 }   // hotová dvojica sa neprepíše
        var next = rows, over = 0
        for (first, second) in pairs {
            if !next.indices.contains(at) { next.append(Row()) }
            if let second {
                if !next[at].isEmpty { next.insert(Row(), at: at) }
                next[at].source = first
                next[at].target = second
            } else {
                let old = Self.trim(column == 1 ? next[at].target : next[at].source)
                if !old.isEmpty, old != first { over += 1 }
                if column == 1 { next[at].target = first } else { next[at].source = first }
            }
            at += 1
        }
        if over > 0, !Self.askOverwrite(over) { return true }
        rows = next
        if rows.last?.isEmpty != true { rows.append(Row()) }
        table.reloadData()
        validate()
        return true
    }

    func remove(_ indexes: IndexSet) {
        if window.firstResponder === fieldEditor { window.makeFirstResponder(table) }
        for index in indexes.reversed() where rows.indices.contains(index) { rows.remove(at: index) }
        if rows.last?.isEmpty != true { rows.append(Row()) }
        table.reloadData()
        validate()
    }

    @objc private func addClicked() {
        if rows.last?.isEmpty != true { appendEmptyRow() }
        edit(row: rows.count - 1, column: 0)
    }

    @objc private func removeClicked() {
        var chosen = table.selectedRowIndexes
        if table.editedRow >= 0 { chosen.insert(table.editedRow) }
        remove(chosen)
    }

    // MARK: uloženie

    /// Vyplnené dvojice bez okrajových medzier.
    private var filled: [Row] {
        rows.filter { !$0.isEmpty }.map { Row(line: $0.line, source: Self.trim($0.source), target: Self.trim($0.target)) }
    }

    var changed: Bool { filled != original }

    /// Prečo sa nedá uložiť (prázdne = dá). Tie isté pravidlá stráži aj jadro.
    var problem: String {
        for (index, row) in rows.enumerated() where !row.isEmpty {
            let number = index + 1, sides = [Self.trim(row.source), Self.trim(row.target)]
            if sides.contains(where: \.isEmpty) { return L("Riadok \(number): doplňte obe strany.") }
            if sides.contains(where: { $0.unicodeScalars.count > Self.maxSide }) { return L("Riadok \(number): najviac \(Self.maxSide) znakov na každej strane.") }
            let banned: Set<Unicode.GeneralCategory> = [.control, .surrogate, .lineSeparator, .paragraphSeparator]
            if sides.joined().unicodeScalars.contains(where: { banned.contains($0.properties.generalCategory) }) { return L("Riadok \(number): obsahuje riadiaci znak.") }
            if sides[0].contains("=") || sides[0].hasPrefix("#") { return L("Riadok \(number): výraz v origináli nesmie obsahovať „=“ ani začínať znakom „#“.") }
        }
        let count = filled.count
        return count > Self.maxEntries ? L("Najviac \(Self.maxEntries) položiek (teraz \(count)).") : ""
    }

    var problemShown: String { problemLabel.stringValue }

    private func validate() {
        let problem = problem
        problemLabel.stringValue = problem
        saveButton.isEnabled = problem.isEmpty
    }

    /// Zapíše slovník (keď ho treba) a vráti jeho súbor; nil = chyba je ukázaná v okne.
    private func write() -> URL? {
        guard problem.isEmpty else {
            validate()
            return nil
        }
        if let path, !changed { return URL(fileURLWithPath: path) }
        let copy = path == nil || isTable
        var request: [String: Any] = ["cmd": "glossary_write",
                                      "lines": isTable ? [L("# Jedna dvojica na riadok: zdroj = cieľ")] + lines.filter { Self.trim($0).hasPrefix("#") } : lines,
                                      "rows": filled.map { [copy && isTable ? NSNull() : $0.line.map { $0 as Any } ?? NSNull(), $0.source, $0.target] as [Any] }]
        if copy {
            request["folder"] = TranslateGlossary.folder
            request["name"] = TranslateGlossary.fileName(code)
            if let path { request["source"] = path }
        } else {
            request["path"] = path
        }
        if let digest { request["hash"] = digest }
        var answer = GlossaryCore.ask(request)
        if answer?["changed"] as? Bool == true {
            switch Self.askChanged(answer?["gone"] as? Bool == true, assigns) {
            case .cancel: return nil
            case .reload:
                reload()
                return nil
            case .saveNew:
                // Môj obsah ako nový súbor v priečinku appky; zmenený súbor ostane tak, ako je.
                for key in ["path", "source", "hash"] { request[key] = nil }
                request["folder"] = TranslateGlossary.folder
                request["name"] = TranslateGlossary.fileName(code)
                answer = GlossaryCore.ask(request)
            }
        }
        if let saved = answer?["path"] as? String, !saved.isEmpty { return URL(fileURLWithPath: saved) }
        problemLabel.stringValue = L("Slovník sa nepodarilo uložiť.") + " " + ((answer?["message"] as? String) ?? "")
        return nil
    }

    /// Obsah z disku namiesto rozpísaných zmien; keď sa nedá prečítať, ostanú zmeny a povie sa prečo.
    private func reload() {
        guard let path else { return }
        let read = TranslateGlossary.read(path)
        guard let read, read.message.isEmpty else {
            problemLabel.stringValue = read?.message ?? L("Slovník sa nepodarilo prečítať.")
            return
        }
        if window.firstResponder === fieldEditor { window.makeFirstResponder(table) }
        (lines, isTable, digest, original) = (read.lines, read.table, read.digest, read.rows)
        rows = read.rows + [Row()]
        table.reloadData()
        validate()
    }

    @objc func saveClicked() {
        if let url = write() { finish(url) }
    }

    /// Súbor z tabuľky bez úprav sa otvorí ten pôvodný; inak sa najprv uloží, aby v editore bolo to, čo vidno. S chybou
    /// v tabuľke sa nič nezapisuje: otvorí sa pôvodný súbor (pri zmenách po potvrdení).
    @objc func asTextClicked() {
        let problem = problem
        if !problem.isEmpty, path == nil {
            problemLabel.stringValue = L("Tabuľka má chybu: \(problem)")
            return
        }
        if let path, !problem.isEmpty || !changed, TranslateGlossary.read(path)?.missing != false {   // cez jadro, s časovým limitom
            problemLabel.stringValue = L("Súbor sa nedá otvoriť: \(AIAPI.visibleOnly((path as NSString).lastPathComponent))")
            return
        }
        if !problem.isEmpty, let path {
            if !changed || Self.askOpenOriginal(problem) {
                TranslateGlossary.openEditor(URL(fileURLWithPath: path))
                finish(nil)
            }
            return
        }
        if let url = write() {
            TranslateGlossary.openEditor(url)
            finish(url)
        }
    }

    @objc func cancelClicked() {
        let unsaved = filled != original
        if !unsaved || Self.askDiscard() { finish(nil) }
    }
}

/// Krátka pomoc k slovníku: v Nastaveniach sa rozbalí pod odkazom, z okna Preložiť… sa otvorí v okienku.
final class GlossaryHelpView: NSStackView {
    static var title: String { L("Čo je slovník a kde ho vziať?") }
    static let terminology = [("https://iate.europa.eu", "IATE"),
                              ("https://learn.microsoft.com/en-us/globalization/reference/microsoft-terminology", "Microsoft Terminology")]
    /// Otvorenie odkazu po kliknutí (v teste sa nahradí).
    static var open: (URL) -> Void = { NSWorkspace.shared.open($0) }

    static func link(target: AnyObject, action: Selector) -> NSButton {
        let button = NSButton(title: title, target: target, action: action)
        button.isBordered = false
        button.contentTintColor = .linkColor
        button.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        return button
    }

    static func showWindow() {
        let alert = NSAlert()
        alert.messageText = title
        alert.accessoryView = GlossaryHelpView(width: 380)
        alert.addButton(withTitle: L("Zavrieť"))
        _ = alert.runKeyed()
    }

    init(width: CGFloat) {
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 6
        let text = NSTextField(wrappingLabelWithString: L("Slovník je zoznam výrazov, ktoré sa majú preložiť presne podľa vás: mená, odborné pojmy, názvy vo firme. Bežné slová doň netreba, model ich pozná.\n\nPríklady:\nGreen Valley → Green Valley (meno ostane)\nMr. Smith → pán Smith\nprinter → tlačiareň\n\nVytvoríte ho tlačidlom „Nový…“: vpíšete dvojice, alebo do tabuľky vložíte dva stĺpce skopírované z tabuľkového programu. Cez „Vybrať…“ sa dá použiť aj súbor s dvoma stĺpcami uložený ako CSV (UTF-8) alebo text s tabulátormi.\n\nÚradné výrazy si môžete vyhľadať na týchto stránkach a potrebné si prepísať:"))
        text.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        text.textColor = .secondaryLabelColor
        text.preferredMaxLayoutWidth = width
        text.widthAnchor.constraint(equalToConstant: width).isActive = true
        addArrangedSubview(text)
        for (index, item) in Self.terminology.enumerated() {
            let button = Self.link(target: self, action: #selector(openLink(_:)))
            button.title = item.1
            button.tag = index
            button.toolTip = item.0
            addArrangedSubview(button)
        }
        layoutSubtreeIfNeeded()
        setFrameSize(fittingSize)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func openLink(_ sender: NSButton) {
        if let url = URL(string: Self.terminology[sender.tag].0) { Self.open(url) }
    }
}
#endif
