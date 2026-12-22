// Slovníky prekladu: pre každý cieľový jazyk najviac jeden súbor. Ukladá sa len cesta; odobratie slovníka súbor nemaže.
// „Nový…“ a „Upraviť“ (editor v GlossaryEditor.swift) sú spoločné pre okno Preložiť… a Nastavenia → AI → Preklad.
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

    /// Priečinok slovníkov vytvorených v appke (vedľa ostatných údajov prekladu; práva len pre používateľa).
    static var folder = Translate.stateBase + "/glossaries"
    /// Otvorenie v textovom editore (v teste sa nahradí).
    static var openEditor: (URL) -> Void = { Editors.open([$0]) }

    /// „Nový…“: miesto vyberá appka. Keď už slovník toho jazyka v jej priečinku je, upraví sa ten – nič sa neprepíše.
    /// Vráti uložený súbor, nil = zrušené (vtedy nič nevznikne).
    static func new(_ code: String) -> URL? {
        let path = folder + "/" + fileName(code)
        return FileManager.default.fileExists(atPath: path) ? edit(path, code: code) : GlossaryEditor(code: code).run()
    }

    /// „Upraviť“: tabuľka nad súborom. Súbor, ktorý sa nedá prečítať, sa neprepisuje – ponúkne sa textový editor.
    static func edit(_ path: String, code: String) -> URL? {
        let answer = GlossaryCore.ask(["cmd": "glossary_read", "path": path])
        let message = (answer?["message"] as? String) ?? L("Slovník sa nepodarilo prečítať.")
        guard message.isEmpty, let lines = answer?["lines"] as? [String], let rows = answer?["rows"] as? [[Any]] else {
            if GlossaryEditor.askBroken(message) { openEditor(URL(fileURLWithPath: path)) }
            return nil
        }
        let read = rows.compactMap { row -> GlossaryEditor.Row? in
            guard row.count == 3, let line = row[0] as? Int, let source = row[1] as? String, let target = row[2] as? String else { return nil }
            return GlossaryEditor.Row(line: line, source: source, target: target)
        }
        return GlossaryEditor(code: code, path: path, lines: lines, rows: read, table: (answer?["table"] as? Bool) ?? false).run()
    }
}
#endif
