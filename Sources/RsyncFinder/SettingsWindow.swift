import AppKit

final class SettingsWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let iconToggle = NSButton(checkboxWithTitle: L("Zobrazovať ikonu v menu lište"), target: nil, action: nil)
    private let language = NSPopUpButton()
    private let codes = ["system", "sk", "en"]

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

        let column = NSStackView(views: [iconToggle, note, languageRow])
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

    @objc private func languageChosen() {
        let code = codes[max(0, language.indexOfSelectedItem)]
        // Okno sa pri zmene jazyka postaví nanovo, preto až po dokončení tejto akcie.
        DispatchQueue.main.async { [onLanguageChange] in onLanguageChange?(code) }
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}
