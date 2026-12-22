import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// Tipy na začiatok a „Čo je nové“: obsah je v spoločnom súbore tips.json (číta ho aj okno Qt na Linuxe a Windowse),
/// všetky jazyky sú priamo v ňom. Rozhodovanie o tom, čo ukázať, je čistá funkcia (skúša ju --tips-selftest).
enum Tips {
    struct Card {
        let id: String, symbol: String, emoji: String
        /// „features“ = posledná karta ponúka otvoriť okno Funkcie a doplnky.
        var action: String = ""
        let title: [String: String], text: [String: String]
    }
    struct Content {
        var tour: [Card] = []
        var whatsNew: [String: [Card]] = [:]
    }
    enum Decision: Equatable { case tour, whatsNew, none }

    static let languages = ["sk", "en", "fr", "es", "cs", "pl"]
    static let lastVersionKey = "tipsLastVersion"
    static let pendingKey = "tipsPending"   // „tour“: úplne prvý štart prebehol bez tipov (so súbormi), ukážu sa pri ďalšom

    /// Súbor tips.json: v appke v Resources, pri behu zo zdrojákov (swift build) hľadá linux/tips.json nad programom.
    static func fileURL() -> URL? {
        let fm = FileManager.default
        if let bundled = Bundle.main.resourcePath.map({ URL(fileURLWithPath: $0).appendingPathComponent("tips.json") }),
           fm.fileExists(atPath: bundled.path) { return bundled }
        var folder = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<6 {
            let candidate = folder.appendingPathComponent("linux/tips.json")
            if fm.fileExists(atPath: candidate.path) { return candidate }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    static func parse(_ data: Data) -> Content? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func strings(_ value: Any?) -> [String: String] { (value as? [String: String]) ?? [:] }
        func card(_ raw: Any) -> Card? {
            guard let dict = raw as? [String: Any] else { return nil }
            return Card(id: dict["id"] as? String ?? "", symbol: dict["symbol"] as? String ?? "", emoji: dict["emoji"] as? String ?? "", action: dict["action"] as? String ?? "",
                        title: strings(dict["title"]), text: strings(dict["text"]))
        }
        var content = Content()
        content.tour = (root["tour"] as? [Any] ?? []).compactMap(card)
        for (version, list) in root["whatsNew"] as? [String: Any] ?? [:] {
            content.whatsNew[version] = (list as? [Any] ?? []).compactMap(card)
        }
        return content
    }

    static func load(from url: URL? = nil) -> Content {
        guard let url = url ?? fileURL(), let data = try? Data(contentsOf: url), let content = parse(data) else { return Content() }
        return content
    }

    /// Text v jazyku; chýbajúci jazyk padne na angličtinu, potom slovenčinu.
    static func text(_ table: [String: String], _ lang: String) -> String {
        for code in [lang, "en", "sk"] {
            if let value = table[code], !value.trimmingCharacters(in: .whitespaces).isEmpty { return value }
        }
        return ""
    }

    static func majorMinor(_ version: String) -> String {
        UpdateCheck.parts(version).prefix(2).map(String.init).joined(separator: ".")
    }

    static func whatsNew(_ content: Content, version: String) -> [Card] {
        let key = majorMinor(version)
        return content.whatsNew.filter { majorMinor($0.key) == key }.sorted { $0.key < $1.key }.flatMap { $0.value }
    }

    static func minorTuple(_ version: String) -> [Int] {
        let parts = Array(UpdateCheck.parts(version).prefix(2))
        return parts + Array(repeating: 0, count: 2 - parts.count)
    }

    /// Čo ukázať pri štarte. `lastSeen` = uložená verzia (nil = nikdy), `existingSettings` = appku už niekto používal,
    /// `pendingTour` = prvý štart prebehol bez tipov. Záplata a návrat na staršiu verziu nič neukážu.
    static func decide(lastSeen: String?, current: String, existingSettings: Bool, content: Content, pendingTour: Bool = false) -> Decision {
        guard let last = lastSeen, !last.isEmpty else {
            if pendingTour { return content.tour.isEmpty ? .none : .tour }
            if existingSettings { return whatsNew(content, version: current).isEmpty ? .none : .whatsNew }
            return content.tour.isEmpty ? .none : .tour
        }
        let newer = minorTuple(last).lexicographicallyPrecedes(minorTuple(current))
        if newer, !whatsNew(content, version: current).isEmpty { return .whatsNew }
        return .none
    }

    /// Má sa pri preskočenom štarte (so súbormi) zapísať „tour čaká“? Len na úplne prvom spustení vôbec.
    static func shouldMarkPending(lastSeen: String?, existingSettings: Bool, pendingTour: Bool) -> Bool {
        (lastSeen ?? "").isEmpty && !existingSettings && !pendingTour
    }

    /// Chyby v obsahu: každá karta a položka musí mať neprázdny názov aj text vo všetkých šiestich jazykoch.
    static func validate(_ content: Content) -> [String] {
        var errors: [String] = []
        let groups: [(String, [Card])] = [("tour", content.tour)] + content.whatsNew.sorted { $0.key < $1.key }.map { ("whatsNew \($0.key)", $0.value) }
        for (name, cards) in groups {
            for (index, card) in cards.enumerated() {
                for lang in languages {
                    if (card.title[lang] ?? "").trimmingCharacters(in: .whitespaces).isEmpty { errors.append("\(name)[\(index)].title.\(lang)") }
                    if (card.text[lang] ?? "").trimmingCharacters(in: .whitespaces).isEmpty { errors.append("\(name)[\(index)].text.\(lang)") }
                }
            }
        }
        return errors
    }
}

#if canImport(AppKit)
extension Tips {
    /// Appku už niekto používal pred touto verziou (kľúče z prvého spustenia verzií bez tipov).
    static var hadEarlierSettings: Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: "backgroundAsked") != nil || defaults.object(forKey: "dependenciesShown") != nil
    }

    /// Pri štarte: ukáže tipy (prvé spustenie) alebo „Čo je nové“ (po aktualizácii) a hneď si zapíše verziu.
    static func showAtStartup() {
        let defaults = UserDefaults.standard
        let version = UpdateCheck.currentVersion
        let content = load()
        let last = defaults.string(forKey: lastVersionKey)
        let pending = defaults.string(forKey: pendingKey) == "tour"
        let decision = decide(lastSeen: last, current: version, existingSettings: hadEarlierSettings, content: content, pendingTour: pending)
        if last != version { defaults.set(version, forKey: lastVersionKey) }
        if pending { defaults.removeObject(forKey: pendingKey) }
        switch decision {
        case .tour: showTour(deferFeatures: true)
        case .whatsNew: showWhatsNew()
        case .none: break
        }
    }

    /// Úplne prvý štart so súbormi (tipy sa nezobrazili): poznačí si, že tour má prísť pri ďalšom bežnom štarte.
    static func noteSkippedStart() {
        let defaults = UserDefaults.standard
        if shouldMarkPending(lastSeen: defaults.string(forKey: lastVersionKey), existingSettings: hadEarlierSettings,
                             pendingTour: defaults.string(forKey: pendingKey) == "tour") {
            defaults.set("tour", forKey: pendingKey)
        }
    }

    /// Okno Funkcie z poslednej karty tipov na štarte čaká, kým skončia ostatné úvodné okná (jedno okno naraz).
    static var deferredFeatures = false

    static func openDeferredFeatures() {
        guard deferredFeatures else { return }
        deferredFeatures = false
        Features.show()
    }

    static func showTour(deferFeatures: Bool = false) {
        let cards = load().tour
        guard !cards.isEmpty else { return }
        TipsWindow.openFeaturesRequested = false
        TipsWindow.run(cards: cards, title: L("Tipy na začiatok"))
        // Posledná karta: „Vybrať funkcie…“ otvorí okno Funkcie a doplnky (po zavretí tipov, nikdy cez ne).
        if TipsWindow.openFeaturesRequested {
            TipsWindow.openFeaturesRequested = false
            if deferFeatures { deferredFeatures = true } else { Features.show() }
        }
    }

    static func showWhatsNew() {
        let version = UpdateCheck.currentVersion
        let cards = whatsNew(load(), version: version)
        if !cards.isEmpty { TipsWindow.run(cards: cards, title: L("Čo je nové vo verzii \(majorMinor(version))")) }
    }
}

/// Malé okno s kartami: ikona, názov, text, bodky strán, Preskočiť / Naspäť / Ďalej (na poslednej Hotovo).
final class TipsWindow: NSObject {
    private let cards: [Tips.Card]
    private var index = 0
    private let panel: NSPanel
    private let icon = NSImageView()
    private let heading = NSTextField(wrappingLabelWithString: "")
    private let body = NSTextField(wrappingLabelWithString: "")
    private let dots = NSTextField(labelWithString: "")
    private let skip = NSButton(), back = NSButton(), next = NSButton()
    private static var current: TipsWindow?
    /// Posledná karta s akciou „features“: človek klikol na „Vybrať funkcie…“.
    static var openFeaturesRequested = false

    static func run(cards: [Tips.Card], title: String) {
        let window = TipsWindow(cards: cards, title: title)
        current = window
        NSApp.activate(ignoringOtherApps: true)
        NSApp.runModal(for: window.panel)
        window.panel.orderOut(nil)
        current = nil
    }

    /// Pre test: obrázok okna s danou kartou (bez zobrazenia na obrazovke).
    static func snapshot(cards: [Tips.Card], index: Int) -> NSBitmapImageRep? {
        let window = TipsWindow(cards: cards, title: "t")
        window.index = index
        window.panel.appearance = NSAppearance(named: .aqua)
        window.show()
        guard let view = window.panel.contentView else { return nil }
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep
    }

    private init(cards: [Tips.Card], title: String) {
        self.cards = cards
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 460, height: 330), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        super.init()
        panel.title = title
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.contentTintColor = .controlAccentColor
        icon.widthAnchor.constraint(equalToConstant: 56).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 56).isActive = true
        heading.font = .boldSystemFont(ofSize: 17)
        heading.alignment = .center
        body.font = .systemFont(ofSize: 13)
        body.alignment = .center
        dots.alignment = .center
        dots.textColor = .secondaryLabelColor
        for (button, title, action) in [(skip, L("Preskočiť"), #selector(skipTapped)), (back, L("Naspäť"), #selector(backTapped)), (next, L("Ďalej"), #selector(nextTapped))] {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
        }
        next.keyEquivalent = "\r"
        skip.keyEquivalent = "\u{1b}"
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let buttons = NSStackView(views: [skip, spacer, back, next])
        buttons.orientation = .horizontal
        let stack = NSStackView(views: [icon, heading, body, dots, buttons])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 24, left: 28, bottom: 18, right: 28)
        stack.setCustomSpacing(18, after: dots)
        buttons.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -56).isActive = true
        heading.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -56).isActive = true
        body.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -56).isActive = true
        body.heightAnchor.constraint(greaterThanOrEqualToConstant: 90).isActive = true
        panel.contentView = stack
        stack.widthAnchor.constraint(equalToConstant: 460).isActive = true
        show()
        panel.layoutIfNeeded()
        panel.center()
    }

    private func show() {
        let card = cards[index]
        let lang = Lang.current
        heading.stringValue = Tips.text(card.title, lang)
        body.stringValue = Tips.text(card.text, lang)
        let image = card.symbol.isEmpty ? nil : NSImage(systemSymbolName: card.symbol, accessibilityDescription: nil)
        icon.image = image
        icon.isHidden = image == nil
        dots.stringValue = cards.count > 1 ? (0..<cards.count).map { $0 == index ? "●" : "○" }.joined(separator: " ") : ""
        let last = index == cards.count - 1
        back.isEnabled = index > 0
        let offersFeatures = last && card.action == "features"
        // Posledná karta s ponukou funkcií: „Vybrať funkcie…“ (hlavné tlačidlo) a „Hotovo“ namiesto Preskočiť.
        next.title = offersFeatures ? L("Vybrať funkcie…") : (last ? L("Hotovo") : L("Ďalej"))
        skip.title = offersFeatures ? L("Hotovo") : L("Preskočiť")
        skip.isHidden = last && !offersFeatures
    }

    @objc private func skipTapped() { ModalStop.stop(panel) }
    @objc private func backTapped() { index = max(0, index - 1); show() }
    @objc private func nextTapped() {
        if index >= cards.count - 1 {
            if cards[index].action == "features" { TipsWindow.openFeaturesRequested = true }
            ModalStop.stop(panel)
        } else { index += 1; show() }
    }
}

extension TipsWindow: NSWindowDelegate {
    func windowWillClose(_ notification: Notification) { ModalStop.stop(panel) }
}
#endif
