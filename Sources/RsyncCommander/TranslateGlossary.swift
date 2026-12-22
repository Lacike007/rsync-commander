// Slovníky prekladu: pre každý cieľový jazyk najviac jeden súbor. Ukladá sa len cesta; odobratie slovníka súbor nemaže.
// Šablóna nového slovníka a „Upraviť“ sú spoločné pre okno Preložiť… a Nastavenia → AI → Preklad.
// Len macOS: okno pre Linux a Windows má to isté v linux/rsync_commander.py.
#if canImport(AppKit)
import AppKit

enum TranslateGlossary {
    private static let key = "translateGlossaries"

    /// Kód jazyka → cesta. Čítajú sa len známe jazyky a absolútne cesty; všetko ostatné sa ignoruje.
    static var all: [String: String] {
        let stored = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        var result: [String: String] = [:]
        for (code, value) in stored {
            guard Translate.languageName(code) != nil, let path = value as? String, path.hasPrefix("/"), !path.contains("\0") else { continue }
            result[code] = path
        }
        return result
    }

    static func path(for code: String) -> String? { all[code] }

    /// nil = jazyk už nemá slovník (súbor ostane).
    static func set(_ code: String, _ path: String?) {
        var map = all
        map[code] = path
        UserDefaults.standard.set(map, forKey: key)
    }

    /// Meno nového slovníka, napr. „slovnik-fr.txt“.
    static func fileName(_ code: String) -> String {
        let base = L("slovnik.txt") as NSString
        return "\(base.deletingPathExtension)-\(code).\(base.pathExtension)"
    }

    /// Obsah nového slovníka: samé komentáre, takže kým sa v ňom nič neupraví, je to to isté ako bez slovníka.
    static func template(_ code: String) -> String {
        let language = Translate.languageLabel(code, ui: Lang.current)
        return L("# Slovník pre preklad do jazyka: \(language)\n#\n# Na čo je: mená, odborné výrazy a slová, ktoré sa majú vždy preložiť rovnako.\n# Väčšinou ho netreba.\n#\n# Ako sa píše: na každý riadok jedna dvojica\n#     zdroj = cieľ\n# Najviac 200 položiek, každá strana najviac 100 znakov.\n# Riadky začínajúce # sú poznámky a nepoužijú sa.\n#\n# Príklady, ukazujú len zápis (ak chcete riadok použiť, zmažte na jeho začiatku #):\n# printer = tlačiareň\n# Mr. Smith = pán Smith\n# Green Valley = Green Valley\n#\n# Svoje riadky napíšte pod tento text, súbor uložte a potom spustite preklad.\n")
    }

    /// Kam uložiť nový slovník (v teste sa nahradí; na prepísanie sa pýta samotné okno uloženia).
    static var askNewPath: (String) -> URL? = { name in
        let panel = NSSavePanel()
        panel.message = L("Nový slovník")
        panel.nameFieldStringValue = name
        panel.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        return panel.runModal() == .OK ? panel.url : nil
    }
    /// Otvorenie v textovom editore (v teste sa nahradí).
    static var openEditor: (URL) -> Void = { Editors.open([$0]) }

    /// Vytvorí šablónu a otvorí ju v editore; nil = zrušené. Zapisuje sa atomicky, takže pri chybe ostane pôvodný súbor celý.
    static func create(_ code: String) throws -> URL? {
        guard let url = askNewPath(fileName(code))?.resolvingSymlinksInPath() else { return nil }   // odkaz ostane odkazom
        try template(code).write(to: url, atomically: true, encoding: .utf8)
        openEditor(url)
        return url
    }
}
#endif
