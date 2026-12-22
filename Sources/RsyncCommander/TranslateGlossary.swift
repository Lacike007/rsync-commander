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
    static func new(_ code: String, assigns: Bool = false) -> URL? {
        func fresh() -> URL? {
            let editor = GlossaryEditor(code: code)
            editor.assigns = assigns
            return editor.run()
        }
        if let assigned = self.path(for: code) {   // najprv sa ponúkne slovník, ktorý jazyk už má
            switch askAssigned(assigned) {
            case .edit: return edit(assigned, code: code, assigns: assigns)
            case .new: return fresh()
            case .cancel: return nil
            }
        }
        let path = folder + "/" + fileName(code)
        return FileManager.default.fileExists(atPath: path) ? edit(path, code: code, assigns: assigns) : fresh()
    }

    enum AssignedChoice { case edit, new, cancel }
    static var askAssigned: (String) -> AssignedChoice = { path in
        let alert = NSAlert()
        alert.messageText = L("Tento jazyk už má slovník „\(String(AIAPI.visibleOnly((path as NSString).lastPathComponent).prefix(60)))“.")
        alert.informativeText = L("Nový slovník nahradí priradenie; doterajší súbor ostane.")
        alert.addButton(withTitle: L("Upraviť ho"))
        alert.addButton(withTitle: L("Vytvoriť nový"))
        alert.addButton(withTitle: L("Zrušiť"))
        switch alert.runKeyed() {
        case .alertFirstButtonReturn: return .edit
        case .alertSecondButtonReturn: return .new
        default: return .cancel
        }
    }

    struct Content {
        var message = "", invalid = "", digest = ""
        var missing = false, table = false
        var lines: [String] = []
        var rows: [GlossaryEditor.Row] = []
    }

    /// Súbor prečítaný jadrom (nil = jadro neodpovedalo včas).
    static func read(_ path: String) -> Content? {
        guard let answer = GlossaryCore.ask(["cmd": "glossary_read", "path": path]) else { return nil }
        var content = Content()
        content.message = (answer["message"] as? String) ?? L("Slovník sa nepodarilo prečítať.")
        content.invalid = (answer["invalid"] as? String) ?? ""
        content.digest = (answer["hash"] as? String) ?? ""
        content.missing = (answer["missing"] as? Bool) ?? false
        content.table = (answer["table"] as? Bool) ?? false
        content.lines = (answer["lines"] as? [String]) ?? []
        content.rows = ((answer["rows"] as? [[Any]]) ?? []).compactMap { row in
            guard row.count == 3, let line = row[0] as? Int, let source = row[1] as? String, let target = row[2] as? String else { return nil }
            return GlossaryEditor.Row(line: line, source: source, target: target)
        }
        return content
    }

    /// Slovník sa nedá použiť: povie prečo; „Otvoriť ako text“ sa ponúkne len pre súbor, ktorý existuje.
    static func broken(_ path: String, _ message: String, missing: Bool) {
        if missing { showMissing(message) }
        else if GlossaryEditor.askBroken(message) { openEditor(URL(fileURLWithPath: path)) }
    }

    static var showMissing: (String) -> Void = { message in
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: L("Zavrieť"))
        _ = alert.runKeyed()
    }

    /// „Upraviť“: tabuľka nad súborom. Súbor, ktorý sa nedá prečítať, sa neprepisuje – ponúkne sa textový editor.
    static func edit(_ path: String, code: String, assigns: Bool = false) -> URL? {
        let content = read(path)
        guard let content, content.message.isEmpty else {
            broken(path, content?.message ?? L("Slovník sa nepodarilo prečítať."), missing: content?.missing ?? false)
            return nil
        }
        let editor = GlossaryEditor(code: code, path: path, lines: content.lines, rows: content.rows, table: content.table, digest: content.digest)
        editor.assigns = assigns
        return editor.run()
    }
}
#endif
