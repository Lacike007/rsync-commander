import AppKit
import UniformTypeIdentifiers

final class SettingsWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let iconToggle = NSButton(checkboxWithTitle: L("Zobrazovať ikonu v menu lište"), target: nil, action: nil)
    private let language = NSPopUpButton()
    private let codes = ["system", "sk", "en"]
    private let editor = NSPopUpButton()
    private let appearance = NSPopUpButton()
    private let queueToggle = NSButton(checkboxWithTitle: L("Prenosy spúšťať po jednom (fronta)"), target: nil, action: nil)
    private let appearances = ["system", "light", "dark"]
    private var editorChoices: [URL] = []

    var onMenuBarIconChange: (() -> Void)?
    var onLanguageChange: ((String) -> Void)?
    var onClose: (() -> Void)?

    override init() {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 200),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        window.title = L("Nastavenia")
        window.isReleasedWhenClosed = false
        window.delegate = self

        iconToggle.target = self
        iconToggle.action = #selector(iconToggled)
        iconToggle.state = Preferences.showMenuBarIcon ? .on : .off

        let note = NSTextField(wrappingLabelWithString: L("Zapnuté: po zatvorení okna ostane appka v menu lište, kde vidno aj priebeh prenosov. Vypnuté: appka ostane v Docku ako bežná aplikácia a priebeh ukazuje okno Prenosy a odznak na ikone v Docku."))
        note.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = 410

        language.addItems(withTitles: [L("Podľa systému"), "Slovenčina", "English"])
        language.selectItem(at: codes.firstIndex(of: Lang.setting) ?? 0)
        language.target = self
        language.action = #selector(languageChosen)
        let languageRow = NSStackView(views: [NSTextField(labelWithString: "Jazyk / Language:"), language])
        languageRow.orientation = .horizontal
        languageRow.spacing = 8

        appearance.addItems(withTitles: [L("Podľa systému"), L("Svetlý"), L("Tmavý")])
        appearance.selectItem(at: appearances.firstIndex(of: Preferences.appearance) ?? 0)
        appearance.target = self
        appearance.action = #selector(appearanceChosen)
        let appearanceRow = NSStackView(views: [NSTextField(labelWithString: L("Vzhľad:")), appearance])
        appearanceRow.orientation = .horizontal
        appearanceRow.spacing = 8

        queueToggle.target = self
        queueToggle.action = #selector(queueToggled)
        queueToggle.state = Preferences.queueTransfers ? .on : .off
        queueToggle.toolTip = L("Nový prenos počká, kým dobehne ten, čo práve beží. Čakajúci sa dá spustiť hneď z okna Prenosy.")

        rebuildEditors()
        editor.target = self
        editor.action = #selector(editorChosen)
        let editorRow = NSStackView(views: [NSTextField(labelWithString: "Editor (F4):"), editor])
        editorRow.orientation = .horizontal
        editorRow.spacing = 8

        let column = NSStackView(views: [iconToggle, note, languageRow, appearanceRow, editorRow, queueToggle])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 10
        column.setCustomSpacing(18, after: note)
        column.translatesAutoresizingMaskIntoConstraints = false

        let content = NSView()
        content.addSubview(column)
        NSLayoutConstraint.activate([
            column.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -20),
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            column.widthAnchor.constraint(equalToConstant: 412),
        ])
        window.contentView = content
        window.center()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func iconToggled() {
        Preferences.showMenuBarIcon = iconToggle.state == .on
        onMenuBarIconChange?()
    }

    /// Zoznam nájdených editorov, zvolený (aj vlastný) a možnosť vybrať inú aplikáciu.
    private func rebuildEditors() {
        editorChoices = Editors.installed
        if let current = Editors.current, !editorChoices.contains(current) {
            editorChoices.insert(current, at: 0)
        }
        editor.removeAllItems()
        for url in editorChoices {
            editor.addItem(withTitle: Editors.name(url))
            let icon = NSWorkspace.shared.icon(forFile: url.path)
            icon.size = NSSize(width: 16, height: 16)
            editor.lastItem?.image = icon
        }
        editor.menu?.addItem(.separator())
        editor.addItem(withTitle: L("Iná aplikácia…"))
        if let current = Editors.current, let index = editorChoices.firstIndex(of: current) {
            editor.selectItem(at: index)
        }
    }

    @objc private func editorChosen() {
        let index = editor.indexOfSelectedItem
        if index >= 0, index < editorChoices.count {
            Editors.current = editorChoices[index]
            return
        }
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.canChooseFiles = true
        panel.message = L("Vyberte aplikáciu, v ktorej sa majú súbory upravovať")
        panel.prompt = L("Vybrať")
        if panel.runModal() == .OK, let url = panel.url {
            Editors.current = url
        }
        rebuildEditors()
    }

    @objc private func queueToggled() {
        Preferences.queueTransfers = queueToggle.state == .on
    }

    @objc private func appearanceChosen() {
        Preferences.appearance = appearances[max(0, appearance.indexOfSelectedItem)]
        Preferences.applyAppearance()
    }

    @objc private func languageChosen() {
        let code = codes[max(0, language.indexOfSelectedItem)]
        // Okno sa pri zmene jazyka postaví nanovo, preto až po dokončení tejto akcie.
        DispatchQueue.main.async { [onLanguageChange] in onLanguageChange?(code) }
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}
