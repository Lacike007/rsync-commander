import AppKit

/// Farby a písmo panelov. Bez témy (nil) vyzerá appka ako bežná aplikácia macOS.
struct PaneTheme: Codable, Equatable {
    var background: String
    var text: String
    var folder: String
    var secondary: String
    var selection: String
    var selectionText: String
    var monospaced = true
    /// Farba hlavičiek stĺpcov; bez nej farba priečinkov.
    var header: String?
    /// Vzhľad správcov z DOS-u: dvojitý rámik, zvislé čiary medzi stĺpcami, ▶SUB-DIR◀ pri priečinkoch.
    var classic: Bool?

    var isClassic: Bool { classic == true }
    var headerColor: NSColor { header.map { NSColor(hex: $0) } ?? folderColor }
    var backgroundColor: NSColor { NSColor(hex: background) }
    var textColor: NSColor { NSColor(hex: text) }
    var folderColor: NSColor { NSColor(hex: folder) }
    var secondaryColor: NSColor { NSColor(hex: secondary) }
    var selectionColor: NSColor { NSColor(hex: selection) }
    var selectionTextColor: NSColor { NSColor(hex: selectionText) }

    /// Tmavé pozadie potrebuje svetlé ovládacie prvky okolo (hlavičky, posuvníky, tlačidlá).
    var isDark: Bool {
        let c = backgroundColor.usingColorSpace(.sRGB) ?? .black
        return 0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent < 0.5
    }

    func font(bold: Bool = false) -> NSFont {
        let size = NSFont.systemFontSize
        if monospaced { return NSFont.monospacedSystemFont(ofSize: size - 1, weight: bold ? .bold : .regular) }
        return bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size)
    }
}

enum Themes {
    static let changed = Notification.Name("RsyncCommanderThemeChanged")

    /// Farby klasických správcov súborov z čias DOS-u (16-farebná paleta).
    static let presets: [(id: String, title: String, theme: PaneTheme)] = [
        ("norton", L("Norton / Volkov Commander"),
         PaneTheme(background: "0000AA", text: "55FFFF", folder: "FFFFFF", secondary: "55FFFF",
                   selection: "00AAAA", selectionText: "000000", header: "FFFF55", classic: true)),
        ("mono", L("Zelený terminál"),
         PaneTheme(background: "000000", text: "33FF66", folder: "AAFFBB", secondary: "22AA44",
                   selection: "33FF66", selectionText: "000000")),
        ("amber", L("Jantárový terminál"),
         PaneTheme(background: "1A1000", text: "FFB000", folder: "FFD060", secondary: "B37B00",
                   selection: "FFB000", selectionText: "1A1000")),
        ("paper", L("Papier"),
         PaneTheme(background: "FBF7EC", text: "2B2B2B", folder: "1F4E8C", secondary: "8A8272",
                   selection: "D9C9A3", selectionText: "000000", monospaced: false)),
    ]

    /// "system", id predvoľby, alebo "custom".
    static var currentID: String {
        get {
            let id = UserDefaults.standard.string(forKey: "themeID") ?? "system"
            // Norton a Volkov boli do verzie 2.3 dve témy; teraz je jedna.
            return id == "volkov" ? "norton" : id
        }
        set {
            UserDefaults.standard.set(newValue, forKey: "themeID")
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    static var custom: PaneTheme {
        get {
            if let data = UserDefaults.standard.data(forKey: "themeCustom"),
               let theme = try? JSONDecoder().decode(PaneTheme.self, from: data) {
                return theme
            }
            return presets[0].theme
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: "themeCustom") }
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    static var current: PaneTheme? {
        let id = currentID
        if id == "custom" { return custom }
        return presets.first { $0.id == id }?.theme
    }
}

extension NSColor {
    convenience init(hex: String) {
        var value: UInt64 = 0
        Scanner(string: hex.trimmingCharacters(in: CharacterSet(charactersIn: "# "))).scanHexInt64(&value)
        self.init(srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                  blue: CGFloat(value & 0xFF) / 255, alpha: 1)
    }

    var hexString: String {
        let c = usingColorSpace(.sRGB) ?? .black
        return String(format: "%02X%02X%02X", Int((c.redComponent * 255).rounded()),
                      Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
}

/// Riadok tabuľky, ktorý si kurzor (označenie) kreslí farbou témy.
final class ThemedRowView: NSTableRowView {
    var theme: PaneTheme?

    override func drawSelection(in dirtyRect: NSRect) {
        guard let theme else {
            super.drawSelection(in: dirtyRect)
            return
        }
        theme.selectionColor.setFill()
        bounds.fill()
    }

    /// S témou si farbu textu v označenom riadku určuje panel sám.
    override var interiorBackgroundStyle: NSView.BackgroundStyle {
        theme == nil ? super.interiorBackgroundStyle : .normal
    }
}

/// Hlavička stĺpca vo farbách témy: text v strede, šípka pri stĺpci, podľa ktorého sa triedi.
final class ThemedHeaderCell: NSTableHeaderCell {
    var theme: PaneTheme?
    var sortKey: String?

    override func draw(withFrame cellFrame: NSRect, in controlView: NSView) {
        guard let theme else {
            super.draw(withFrame: cellFrame, in: controlView)
            return
        }
        theme.backgroundColor.setFill()
        cellFrame.fill()
        var title = stringValue
        if let sort = (controlView as? NSTableHeaderView)?.tableView?.sortDescriptors.first, sort.key == sortKey {
            title += sort.ascending ? " ↑" : " ↓"
        }
        let attributes: [NSAttributedString.Key: Any] = [.font: theme.font(bold: true),
                                                         .foregroundColor: theme.headerColor]
        let size = (title as NSString).size(withAttributes: attributes)
        let x = max(cellFrame.minX + 2, cellFrame.midX - size.width / 2)
        NSGraphicsContext.saveGraphicsState()
        cellFrame.clip()
        (title as NSString).draw(at: NSPoint(x: x, y: cellFrame.midY - size.height / 2), withAttributes: attributes)
        if theme.isClassic {
            // Zvislé čiary medzi stĺpcami pokračujú aj cez hlavičku.
            theme.textColor.setFill()
            NSRect(x: cellFrame.maxX - 1, y: cellFrame.minY, width: 1, height: cellFrame.height).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    override func highlight(_ flag: Bool, withFrame cellFrame: NSRect, in controlView: NSView) {
        guard theme != nil else {
            super.highlight(flag, withFrame: cellFrame, in: controlView)
            return
        }
        draw(withFrame: cellFrame, in: controlView)
    }
}
