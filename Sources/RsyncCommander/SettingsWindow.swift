import AppKit
import UniformTypeIdentifiers

final class SettingsWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let iconToggle = NSButton(checkboxWithTitle: L("Zobrazovať ikonu v menu lište"), target: nil, action: nil)
    private let language = NSPopUpButton()
    private let codes = ["system", "sk", "en"]
    private let editor = NSPopUpButton()
    private let appearance = NSPopUpButton()
    private let overwriteToggle = NSButton(checkboxWithTitle: L("Pred prepísaním súborov v cieli sa opýtať"), target: nil, action: nil)
    private let confirmToggle = NSButton(checkboxWithTitle: L("Pred použitím uloženého hesla žiadať Touch ID alebo heslo k Macu"), target: nil, action: nil)
    private let queueToggle = NSButton(checkboxWithTitle: L("Prenosy spúšťať po jednom (fronta)"), target: nil, action: nil)
    private let appearances = ["system", "light", "dark"]
    private let themePopup = NSPopUpButton()
    private var themeIDs: [String] = []
    private var wells: [NSColorWell] = []
    private let monospaced = NSButton(checkboxWithTitle: L("Neproporcionálne písmo (ako v DOS-e)"), target: nil, action: nil)
    private let customBox = NSStackView()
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

        // Téma panelov: klasické farby alebo vlastné.
        themeIDs = ["system"] + Themes.presets.map { $0.id } + ["custom"]
        themePopup.addItems(withTitles: [L("Bežný vzhľad macOS")] + Themes.presets.map { $0.title } + [L("Vlastné farby")])
        themePopup.selectItem(at: themeIDs.firstIndex(of: Themes.currentID) ?? 0)
        themePopup.target = self
        themePopup.action = #selector(themeChosen)
        let themeRow = NSStackView(views: [NSTextField(labelWithString: L("Téma okna:")), themePopup])
        themeRow.orientation = .horizontal
        themeRow.spacing = 8

        func well(_ title: String) -> [NSView] {
            let control = NSColorWell()
            control.target = self
            control.action = #selector(customChanged)
            control.widthAnchor.constraint(equalToConstant: 40).isActive = true
            control.heightAnchor.constraint(equalToConstant: 22).isActive = true
            wells.append(control)
            return [NSTextField(labelWithString: title), control]
        }
        let wellGrid = NSGridView(views: [
            well(L("Pozadie:")) + well(L("Súbory:")) + well(L("Priečinky:")),
            well(L("Kurzor:")) + well(L("Text v kurzore:")) + well(L("Veľkosť a dátum:")),
        ])
        wellGrid.rowSpacing = 6
        wellGrid.columnSpacing = 6
        for index in [0, 2, 4] { wellGrid.column(at: index).xPlacement = .trailing }
        monospaced.target = self
        monospaced.action = #selector(customChanged)
        customBox.orientation = .vertical
        customBox.alignment = .leading
        customBox.spacing = 8
        customBox.addArrangedSubview(wellGrid)
        customBox.addArrangedSubview(monospaced)
        loadCustom()

        overwriteToggle.target = self
        overwriteToggle.action = #selector(overwriteToggled)
        overwriteToggle.state = Preferences.askBeforeOverwrite ? .on : .off
        overwriteToggle.toolTip = L("Pred kopírovaním a presunom appka zistí, ktoré súbory v cieli už sú a líšia sa, a spýta sa, čo s nimi. Pri veľkých priečinkoch na serveri to chvíľu trvá.")

        confirmToggle.target = self
        confirmToggle.action = #selector(confirmToggled)
        confirmToggle.state = Preferences.confirmPasswordUse ? .on : .off
        confirmToggle.toolTip = L("Heslo k serveru uložené v Kľúčenke appka použije až po potvrdení odtlačkom alebo heslom k Macu – pri každom novom spojení so serverom. Chráni pred tým, kto si sadne k odomknutému Macu.")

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

        let column = NSStackView(views: [iconToggle, note, languageRow, appearanceRow, themeRow, customBox, editorRow, overwriteToggle, queueToggle, confirmToggle])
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

    /// Farby vlastnej témy do ovládacích prvkov; upravovať sa dajú, len keď je zvolená.
    private func loadCustom() {
        let theme = Themes.custom
        let colors = [theme.backgroundColor, theme.textColor, theme.folderColor,
                      theme.selectionColor, theme.selectionTextColor, theme.secondaryColor]
        for (well, color) in zip(wells, colors) { well.color = color }
        monospaced.state = theme.monospaced ? .on : .off
        let enabled = Themes.currentID == "custom"
        wells.forEach { $0.isEnabled = enabled }
        monospaced.isEnabled = enabled
    }

    @objc private func themeChosen() {
        let id = themeIDs[max(0, themePopup.indexOfSelectedItem)]
        // Vlastné farby začínajú z témy, ktorá bola zvolená doteraz.
        if id == "custom", UserDefaults.standard.data(forKey: "themeCustom") == nil, let current = Themes.current {
            Themes.custom = current
        }
        Themes.currentID = id
        loadCustom()
    }

    @objc private func customChanged() {
        guard wells.count == 6 else { return }
        // Hlavičky a klasický vzhľad (rámik, čiary) sa dedia z témy, z ktorej vlastné farby vyšli.
        let base = Themes.custom
        Themes.custom = PaneTheme(background: wells[0].color.hexString, text: wells[1].color.hexString,
                                  folder: wells[2].color.hexString, secondary: wells[5].color.hexString,
                                  selection: wells[3].color.hexString, selectionText: wells[4].color.hexString,
                                  monospaced: monospaced.state == .on, header: base.header, classic: base.classic)
    }

    @objc private func overwriteToggled() {
        Preferences.askBeforeOverwrite = overwriteToggle.state == .on
    }

    @objc private func confirmToggled() {
        Preferences.confirmPasswordUse = confirmToggle.state == .on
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
