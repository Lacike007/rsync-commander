import AppKit
import SwiftUI

/// Dvojpanelové okno: aktívny panel je zdroj, druhý panel je cieľ.
final class CommanderWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let left = FilePane()
    private let right = FilePane()
    private var activeIsLeft = true
    private let draft: JobDraft

    /// Vráti true, ak sa úloha naozaj spustila.
    var onStart: ((JobOptions) -> Bool)?

    private var buttons: [JobMode: NSButton] = [:]
    private let hiddenToggle = NSButton(checkboxWithTitle: L("Skryté súbory"), target: nil, action: nil)
    private let statusLabel = NSTextField(labelWithString: "")
    private var highlighted: JobMode?

    private var active: FilePane { activeIsLeft ? left : right }
    private var passive: FilePane { activeIsLeft ? right : left }

    override init() {
        draft = JobDraft(options: Preferences.loadOptions())
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1060, height: 680),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        build()
    }

    private func build() {
        window.title = "Rsync Commander"
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 820, height: 520)
        window.delegate = self

        let panes = NSStackView(views: [left, right])
        panes.orientation = .horizontal
        panes.distribution = .fillEqually
        panes.spacing = 10

        func makeButton(_ mode: JobMode, _ action: Selector) -> NSButton {
            let button = NSButton(title: mode.title, target: self, action: action)
            button.bezelStyle = .rounded
            button.toolTip = mode.explanation
            buttons[mode] = button
            return button
        }
        let copy = makeButton(.copy, #selector(copyAction))
        let move = makeButton(.move, #selector(moveAction))
        let mirror = makeButton(.mirror, #selector(mirrorAction))
        let verify = makeButton(.verify, #selector(verifyAction))

        let newDir = NSButton(title: L("Nový priečinok  F7"), target: self, action: #selector(newFolder))
        newDir.bezelStyle = .rounded
        newDir.toolTip = L("Vytvorí priečinok v aktívnom paneli (F7 alebo ⇧⌘N)")
        let rename = NSButton(title: L("Premenovať  F2"), target: self, action: #selector(renameSelection))
        rename.bezelStyle = .rounded
        rename.toolTip = L("Premenuje označenú položku v aktívnom paneli (F2 alebo ⇧F6)")
        let delete = NSButton(title: L("Zmazať  F8"), target: self, action: #selector(deleteSelection))
        delete.bezelStyle = .rounded
        delete.toolTip = L("Zmaže označené položky v aktívnom paneli vrátane obsahu priečinkov (F8 alebo ⌘⌫)")
        let gap = NSView()
        gap.widthAnchor.constraint(equalToConstant: 10).isActive = true

        let swap = NSButton(image: NSImage(systemSymbolName: "arrow.left.arrow.right", accessibilityDescription: L("Vymeniť panely"))!,
                            target: self, action: #selector(swapPanes))
        swap.bezelStyle = .rounded
        swap.toolTip = L("Vymeniť obsah panelov")
        let same = NSButton(title: "=", target: self, action: #selector(samePath))
        same.bezelStyle = .rounded
        same.toolTip = L("Otvoriť v druhom paneli rovnaký priečinok ako v aktívnom")
        let refresh = NSButton(image: NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: L("Obnoviť"))!,
                               target: self, action: #selector(refreshPanes))
        refresh.bezelStyle = .rounded
        refresh.toolTip = L("Obnoviť oba panely (⌘R)")
        hiddenToggle.target = self
        hiddenToggle.action = #selector(toggleHidden)

        let help = NSButton(title: "", target: self, action: #selector(openHelp))
        help.bezelStyle = .helpButton
        help.toolTip = L("Návod (otvorí sa v prehliadači)")

        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bar = NSStackView(views: [copy, move, mirror, verify, gap, newDir, rename, delete, spacer, hiddenToggle, same, swap, refresh, help])
        bar.orientation = .horizontal
        bar.spacing = 8

        let options = NSHostingView(rootView: OptionsView(draft: draft))
        options.setContentHuggingPriority(.required, for: .vertical)
        options.setContentCompressionResistancePriority(.required, for: .vertical)

        statusLabel.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingMiddle
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusLabel.stringValue = L("Tab prepína panely · Enter otvorí · medzerník náhľad · ⌫ o úroveň vyššie · F5 kopírovať · F6 presunúť · F2 premenovať · F7 nový priečinok · F8 zmazať")

        let separator = NSBox()
        separator.boxType = .separator

        let content = NSView()
        for view in [panes, bar, separator, options, statusLabel] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let m: CGFloat = 14
        NSLayoutConstraint.activate([
            panes.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            panes.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            panes.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
            panes.heightAnchor.constraint(greaterThanOrEqualToConstant: 220),

            bar.topAnchor.constraint(equalTo: panes.bottomAnchor, constant: 10),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),

            separator.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 10),
            separator.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            separator.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),

            options.topAnchor.constraint(equalTo: separator.bottomAnchor, constant: 10),
            options.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            options.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),

            statusLabel.topAnchor.constraint(equalTo: options.bottomAnchor, constant: 10),
            statusLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m),
            statusLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m),
            statusLabel.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
        ])
        window.contentView = content

        for pane in [left, right] {
            pane.onFocus = { [weak self, weak pane] in
                guard let self, let pane else { return }
                self.setActive(left: pane === self.left)
            }
            pane.onSelectionChange = { [weak self] in self?.syncDraft() }
            pane.onPathChange = { [weak self] in
                self?.savePaths()
                self?.syncDraft()
            }
            pane.onSlowLoad = { [weak self] in
                // Načítanie trvalo dlho = systém sa zrejme pýtal na povolenie.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self?.bringBack() }
            }
            pane.onCommand = { [weak self] command in
                guard let self else { return }
                switch command {
                case .switchPane: self.passive.focus()
                case .copy: self.run(.copy)
                case .move: self.run(.move)
                case .newFolder: self.newFolder()
                case .delete: self.deleteSelection()
                case .rename: self.renameSelection()
                }
            }
        }

        let defaults = UserDefaults.standard
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        left.navigate(to: validPath(defaults.string(forKey: "leftPath")) ?? home)
        right.navigate(to: validPath(defaults.string(forKey: "rightPath")) ?? home)
        setActive(left: true)

        window.center()
        window.setFrameAutosaveName("RsyncCommander")
    }

    private func validPath(_ path: String?) -> String? {
        guard let path, !path.isEmpty else { return nil }
        return RsyncCommand.isRemote(path) || RsyncCommand.isDirectory(path) ? path : nil
    }

    // MARK: - Zobrazenie

    /// Ukáže okno. Ak prišli položky z Findera, otvorí ich priečinok v ľavom paneli a označí ich.
    func show(sources: [String], mode: JobMode?) {
        if let first = sources.first {
            let parent = (first as NSString).deletingLastPathComponent
            let names = Set(sources.filter { ($0 as NSString).deletingLastPathComponent == parent }
                .map { ($0 as NSString).lastPathComponent })
            left.showHidden = left.showHidden || names.contains { $0.hasPrefix(".") }
            left.navigate(to: parent, select: names)
            setActive(left: true)
        } else {
            left.reload()
            right.reload()
        }
        highlight(mode)
        // Kým je okno otvorené, appka má ikonu v Docku a je v ⌘Tab – inak by sa okno po
        // systémovom dialógu (napr. povolenie prístupu k priečinku) stratilo za ostatnými.
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        active.focus()
        DispatchQueue.main.async { RsyncInstaller.promptIfNeeded() }
    }

    private func highlight(_ mode: JobMode?) {
        highlighted = mode
        for (key, button) in buttons {
            button.bezelColor = key == mode ? .controlAccentColor : nil
        }
    }

    private func setActive(left isLeft: Bool) {
        activeIsLeft = isLeft
        left.setActive(isLeft)
        right.setActive(!isLeft)
        for (mode, button) in buttons {
            let key = mode == .copy ? "  F5" : mode == .move ? "  F6" : ""
            button.title = isLeft ? "\(mode.title) →\(key)" : "← \(mode.title)\(key)"
        }
        syncDraft()
    }

    /// Premietne aktuálny výber do náhľadu príkazu.
    private func syncDraft() {
        let selection = active.isRemote ? [] : active.selectedPaths
        if draft.options.sources != selection { draft.options.sources = selection }
        if draft.options.destination != passive.path { draft.options.destination = passive.path }
        if draft.options.contentsOnly { draft.options.contentsOnly = false }
    }

    private func savePaths() {
        UserDefaults.standard.set(left.path, forKey: "leftPath")
        UserDefaults.standard.set(right.path, forKey: "rightPath")
    }

    func jobChanged(_ job: RsyncJob) {
        statusLabel.stringValue = "\(job.options.shortTitle)   —   \(job.statusText)"
        if !job.state.isActive {
            left.reload()
            right.reload()
        }
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    /// Vráti okno dopredu, ak ho medzitým prekryl systémový dialóg.
    private func bringBack() {
        guard window.isVisible, !NSApp.isActive || !window.isKeyWindow else { return }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // Po doinštalovaní rsyncu si ho všimneme pri návrate do okna.
        if !RsyncTool.current.isModern {
            RsyncTool.refresh()
            draft.objectWillChange.send()
        }
        left.reload()
        right.reload()
    }

    // MARK: - Akcie

    @objc private func copyAction() { run(.copy) }
    @objc private func moveAction() { run(.move) }
    @objc private func mirrorAction() { run(.mirror) }
    @objc private func verifyAction() { run(.verify) }

    @objc private func openHelp() {
        NSWorkspace.shared.open(Help.url)
    }

    @objc private func swapPanes() {
        let (l, r) = (left.path, right.path)
        left.navigate(to: r)
        right.navigate(to: l)
    }

    @objc private func samePath() {
        passive.navigate(to: active.path)
    }

    @objc private func refreshPanes() {
        left.reload()
        right.reload()
    }

    @objc private func toggleHidden() {
        let show = hiddenToggle.state == .on
        left.showHidden = show
        right.showHidden = show
    }

    private func run(_ mode: JobMode) {
        let source = active
        let target = passive

        guard !source.isRemote else {
            warn(L("Zdroj musí byť lokálny priečinok"), L("Vzdialené umiestnenie sa dá použiť iba ako cieľ. Prepnite sa do panela s lokálnymi súbormi."))
            return
        }
        guard !target.path.isEmpty else { return }

        var options = draft.options
        options.mode = mode
        options.destination = target.path

        let selection = source.selectedPaths
        if selection.isEmpty {
            // Bez označenia má zmysel len porovnať alebo zrkadliť celé priečinky proti sebe.
            guard mode == .mirror || mode == .verify else {
                warn(L("Nie je nič označené"), L("Označte v aktívnom paneli súbory alebo priečinky, ktoré chcete \(mode == .copy ? L("skopírovať") : L("presunúť"))."))
                return
            }
            options.sources = [source.path]
            options.contentsOnly = true
        } else {
            options.sources = selection
            options.contentsOnly = false
        }

        if !target.isRemote {
            let dest = URL(fileURLWithPath: target.path).standardizedFileURL.path
            if options.contentsOnly && dest == source.path {
                warn(L("Oba panely ukazujú ten istý priečinok"), L("V druhom paneli otvorte cieľový priečinok."))
                return
            }
            if !options.contentsOnly && dest == source.path {
                warn(L("Zdroj a cieľ sú rovnaké"), L("Označené položky už v cieľovom priečinku sú. V druhom paneli otvorte iný priečinok."))
                return
            }
            if selection.contains(where: { dest == $0 || dest.hasPrefix($0 + "/") }) {
                warn(L("Cieľ je vnútri zdroja"), L("Cieľový priečinok leží v jednej z označených položiek."))
                return
            }
        }

        if onStart?(options) == true {
            draft.options.dryRun = false
            highlight(nil)
        }
    }

    // MARK: - Nový priečinok a mazanie

    @objc private func newFolder() {
        let pane = active
        guard !pane.isRemote else {
            warn(L("Tu sa priečinok vytvoriť nedá"), L("Vo vzdialenom umiestnení sa priečinky vytvárať nedajú. Pri kopírovaní si rsync cieľový priečinok vytvorí sám."))
            return
        }
        let alert = NSAlert()
        alert.messageText = L("Nový priečinok")
        alert.informativeText = L("Vytvorí sa v: \(pane.path)")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
        field.stringValue = L("Nový priečinok")
        alert.accessoryView = field
        alert.addButton(withTitle: L("Vytvoriť"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { return }
            // Lomky v názve vytvoria vnorené priečinky (napr. „2026/december“).
            let target = URL(fileURLWithPath: pane.path).appendingPathComponent(name)
            do {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                let first = name.split(separator: "/").first.map(String.init) ?? name
                pane.reload()
                pane.navigate(to: pane.path, select: [first])
                self.passive.reload()
                pane.focus()
            } catch {
                DispatchQueue.main.async { self.warn(L("Priečinok sa nepodarilo vytvoriť"), error.localizedDescription) }
            }
        }
    }

    @objc private func renameSelection() {
        let pane = active
        let paths = pane.isRemote ? [] : pane.selectedPaths
        guard paths.count == 1 else {
            warn(paths.isEmpty ? L("Nie je nič označené") : L("Označených je viac položiek"),
                 L("Na premenovanie označte v aktívnom paneli práve jednu položku."))
            return
        }
        let source = URL(fileURLWithPath: paths[0])
        let oldName = source.lastPathComponent

        let alert = NSAlert()
        alert.messageText = L("Premenovať „\(oldName)“")
        alert.informativeText = L("V priečinku: \(pane.path)")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 24))
        field.stringValue = oldName
        alert.accessoryView = field
        alert.addButton(withTitle: L("Premenovať"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let name = field.stringValue.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty, name != oldName else { return }
            guard !name.contains("/"), name != ".", name != ".." else {
                DispatchQueue.main.async { self.warn(L("Neplatný názov"), L("Názov nesmie obsahovať lomku.")) }
                return
            }
            let target = source.deletingLastPathComponent().appendingPathComponent(name)
            // Zmena iba veľkosti písmen je na bežnom (case-insensitive) disku ten istý súbor – tú povolíme.
            let caseOnly = name.lowercased() == oldName.lowercased()
            if FileManager.default.fileExists(atPath: target.path) && !caseOnly {
                DispatchQueue.main.async { self.warn(L("Názov je už použitý"), L("V tomto priečinku už existuje položka „\(name)“.")) }
                return
            }
            do {
                try FileManager.default.moveItem(at: source, to: target)
                pane.navigate(to: pane.path, select: [name])
                self.passive.reload()
                pane.focus()
            } catch {
                DispatchQueue.main.async { self.warn(L("Premenovanie zlyhalo"), error.localizedDescription) }
            }
        }
        // Predvyberieme názov bez prípony, aby sa dal hneď prepísať.
        DispatchQueue.main.async {
            let stem = (oldName as NSString).deletingPathExtension
            if !stem.isEmpty, stem != oldName, let editor = field.currentEditor() {
                editor.selectedRange = NSRange(location: 0, length: (stem as NSString).length)
            }
        }
    }

    @objc private func deleteSelection() {
        let pane = active
        let paths = pane.isRemote ? [] : pane.selectedPaths
        guard !paths.isEmpty else {
            warn(L("Nie je nič označené"), L("Označte v aktívnom paneli položky, ktoré chcete zmazať."))
            return
        }
        let names = paths.map { ($0 as NSString).lastPathComponent }
        let folders = paths.filter { RsyncCommand.isDirectory($0) }.count
        var list = names.prefix(8).map { "• \($0)" }.joined(separator: "\n")
        if names.count > 8 { list += L("\n… a ďalších \(names.count - 8)") }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = paths.count == 1 ? L("Zmazať „\(names[0])“?") : L("Zmazať \(paths.count) položiek?")
        alert.informativeText = L("Z priečinka \(pane.path):\n\n\(list)")
            + (folders > 0 ? L("\n\nPriečinky sa zmažú aj s celým obsahom.") : "")
            + L("\n\nZ Koša sa dajú položky obnoviť, zmazanie natrvalo sa vrátiť nedá.")
        alert.addButton(withTitle: L("Presunúť do Koša"))
        alert.addButton(withTitle: L("Zmazať natrvalo"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.buttons[1].hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            let permanent: Bool
            switch response {
            case .alertFirstButtonReturn: permanent = false
            case .alertSecondButtonReturn: permanent = true
            default: return
            }
            self.statusLabel.stringValue = L("Mažem \(paths.count == 1 ? names[0] : L("\(paths.count) položiek"))…")
            DispatchQueue.global(qos: .userInitiated).async {
                var errors: [String] = []
                for path in paths {
                    let url = URL(fileURLWithPath: path)
                    do {
                        if permanent {
                            try FileManager.default.removeItem(at: url)
                        } else {
                            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                        }
                    } catch {
                        errors.append("\(url.lastPathComponent): \(error.localizedDescription)")
                    }
                }
                DispatchQueue.main.async {
                    self.left.reload()
                    self.right.reload()
                    let done = paths.count - errors.count
                    self.statusLabel.stringValue = permanent ? L("Zmazané natrvalo: \(done)") : L("Presunuté do Koša: \(done)")
                    if !errors.isEmpty {
                        self.warn(L("Niektoré položky sa nepodarilo zmazať"),
                                  errors.prefix(8).joined(separator: "\n")
                                    + (permanent ? "" : L("\n\nNa niektorých diskoch Kôš nie je – skúste Zmazať natrvalo.")))
                    }
                    pane.focus()
                }
            }
        }
    }

    private func warn(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window)
    }
}
