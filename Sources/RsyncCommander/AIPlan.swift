// „Čo s označenými súbormi? (AI)“ – jadro: AI dostane len mená, druhy a veľkosti označených položiek (nie obsah)
// a navrhne kroky z PEVNÉHO zoznamu akcií appky. Nič z návrhu nemaže ani neprepisuje; každý krok sa overí
// a vykoná sa až po odsúhlasení v okne (AIPlanUI.swift).
#if canImport(AppKit)
import Foundation

enum AIPlan {
    static let limit = 100

    enum Action: String, CaseIterable {
        case zip, pdf, jpeg, png, ocr, checksum, folder, rename, copyOther = "copy_other"
    }

    struct Item: Equatable {
        var name: String
        var isFolder: Bool
        var size: Int64
    }

    struct Step: Equatable {
        var action: Action
        /// Indexy do zoznamu označených položiek.
        var items: [Int]
        /// Meno nového priečinka (folder) alebo nové meno (rename); inak prázdne.
        var name: String
        var why: String
    }

    static let schema: [String: Any] = [
        "type": "object", "additionalProperties": false, "required": ["summary", "steps"],
        "properties": [
            "summary": ["type": "string"],
            "steps": ["type": "array", "items": [
                "type": "object", "additionalProperties": false, "required": ["action", "items", "name", "why"],
                "properties": ["action": ["type": "string", "enum": Action.allCases.map(\.rawValue)],
                               "items": ["type": "array", "items": ["type": "integer"]],
                               "name": ["type": "string"], "why": ["type": "string"]],
            ]],
        ],
    ]

    static func prompt(items: [Item], hint: String, otherPane: String?) -> String {
        let list = items.enumerated().map { index, item in
            "\(index): \(AIAPI.visibleOnly(item.name))" + (item.isFolder ? " (folder)" : " (\(ByteCountFormatter.string(fromByteCount: item.size, countStyle: .file)))")
        }.joined(separator: "\n")
        let language = Lang.titles[Lang.current] ?? "English"
        return """
        A user selected these items in a file manager (index: name). You see only names, types and sizes, not contents.
        \(list)

        Propose a short plan (at most 6 steps) of what to do with them, using ONLY these actions:
        - zip: pack the given items into one ZIP archive next to them
        - pdf: make one PDF from the given images/PDFs/office documents
        - jpeg / png: convert the given images to JPEG / PNG (new files, originals stay)
        - ocr: recognize text in the given images/PDFs into .txt files
        - checksum: write a SHA-256 checksum list for the given files
        - folder: move the given items into a NEW subfolder "name" in the same folder
        - rename: rename exactly one item to "name" (keep its extension)
        - copy_other: copy the given items to the folder open in the other pane\(otherPane == nil ? " (NOT available now)" : "")
        Nothing may be deleted. Use only indexes from the list. "why" = one short sentence in \(language) for the user; \
        "name" only for folder/rename, otherwise "". "summary" = one sentence in \(language). If nothing sensible fits, \
        return no steps and explain in the summary.
        \(hint.isEmpty ? "" : "The user's wish: \(hint)")
        Reply only with JSON like {"summary": "...", "steps": [{"action": "zip", "items": [0, 2], "name": "", "why": "..."}]}.
        """
    }

    /// Meno pre nový priečinok alebo premenovanie: jedna časť cesty, bez skrytých mien a zvláštnych znakov.
    static func safeName(_ raw: String) -> String? {
        let text = AIAPI.visibleOnly(raw).components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|\0\n\r\t")).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, text.count <= 80, text.utf8.count <= 255, !text.hasPrefix("."), !text.hasPrefix("-"),
              !text.hasSuffix(".") else { return nil }
        // Rezervované mená Windows (aj s príponou) – nech sa návrh správa rovnako na všetkých systémoch.
        let stem = text.split(separator: ".", maxSplits: 1).first.map { $0.trimmingCharacters(in: .whitespaces).uppercased() } ?? ""
        let reserved = ["CON", "PRN", "AUX", "NUL"] + (1...9).flatMap { ["COM\($0)", "LPT\($0)"] } + ["COM¹", "COM²", "COM³", "LPT¹", "LPT²", "LPT³"]
        if reserved.contains(stem) { return nil }
        return text
    }

    /// Prísne overenie odpovede AI: len známe akcie, len indexy z označených položiek, akcie len na vhodné druhy
    /// súborov, mená bez lomiek a skrytých mien, premenovanie zachová príponu. Čo nesedí, vypadne.
    static func steps(_ object: [String: Any], items: [Item], otherPane: String?) -> [Step] {
        var result: [Step] = []
        var moved = Set<Int>()
        for raw in (object["steps"] as? [[String: Any]] ?? []).prefix(6) {
            guard let action = Action(rawValue: raw["action"] as? String ?? "") else { continue }
            var indexes: [Int] = []
            for value in raw["items"] as? [Any] ?? [] {
                guard let index = (value as? Int) ?? (value as? String).flatMap(Int.init), items.indices.contains(index),
                      !indexes.contains(index) else { continue }
                indexes.append(index)
            }
            let files = indexes.filter { !items[$0].isFolder }
            let why = String(AIAPI.visibleOnly(raw["why"] as? String ?? "").prefix(200))
            var name = ""
            switch action {
            case .zip:
                guard !indexes.isEmpty else { continue }
            case .pdf:
                indexes = files.filter { let n = items[$0].name; return QuickActionsKinds.isImage(n) || QuickActionsKinds.isPDF(n) || QuickActionsKinds.isOffice(n) }
                guard !indexes.isEmpty, !(indexes.count == 1 && QuickActionsKinds.isPDF(items[indexes[0]].name)) else { continue }
            case .jpeg, .png:
                indexes = files.filter { QuickActionsKinds.isImage(items[$0].name) && !QuickActionsKinds.isPDF(items[$0].name) }
                guard !indexes.isEmpty else { continue }
            case .ocr:
                indexes = files.filter { QuickActionsKinds.isImage(items[$0].name) || QuickActionsKinds.isPDF(items[$0].name) }
                guard !indexes.isEmpty else { continue }
            case .checksum:
                indexes = files
                guard !indexes.isEmpty else { continue }
            case .folder:
                guard !indexes.isEmpty, let safe = safeName(raw["name"] as? String ?? "") else { continue }
                // Nie do priečinka, ktorý je sám medzi presúvanými položkami.
                // Aj do mena ktorejkoľvek označenej položky (rovnako ako pri premenovaní).
                if items.contains(where: { $0.name.caseInsensitiveCompare(safe) == .orderedSame }) { continue }
                name = safe
            case .rename:
                guard indexes.count == 1, var safe = safeName(raw["name"] as? String ?? "") else { continue }
                let old = items[indexes[0]].name
                let ext = (old as NSString).pathExtension
                if !items[indexes[0]].isFolder, !ext.isEmpty, (safe as NSString).pathExtension.lowercased() != ext.lowercased() {
                    safe += "." + ext
                }
                // Položka bez prípony (alebo priečinok) nesmie dostať žiadnu novú príponu (.command, .sh, .app …).
                if (items[indexes[0]].isFolder || ext.isEmpty), !(safe as NSString).pathExtension.isEmpty { continue }
                // Po pridaní prípony znova dĺžka v bajtoch.
                guard safe.utf8.count <= 255 else { continue }
                guard safe != old, items.allSatisfy({ $0.name.caseInsensitiveCompare(safe) != .orderedSame }) else { continue }
                name = safe
            case .copyOther:
                guard otherPane != nil, !indexes.isEmpty else { continue }
            }
            // Položka sa presúva alebo premenúva najviac raz – druhý krok by pracoval so starou cestou.
            if action == .folder || action == .rename {
                if indexes.contains(where: { moved.contains($0) }) { continue }
                moved.formUnion(indexes)
            }
            result.append(Step(action: action, items: indexes, name: name, why: why))
        }
        return result
    }

    /// Text kroku pre používateľa.
    static func describe(_ step: Step, items: [Item]) -> String {
        let names = step.items.prefix(3).map { quoted(AIAPI.visibleOnly(items[$0].name).replacingOccurrences(of: "\n", with: " ")) }.joined(separator: ", ")
            + (step.items.count > 3 ? " " + L("a ďalšie (\(step.items.count - 3))") : "")
        switch step.action {
        case .zip: return L("Zbaliť do ZIP: \(names)")
        case .pdf: return L("Vytvoriť PDF z: \(names)")
        case .jpeg: return L("Konvertovať na JPEG: \(names)")
        case .png: return L("Konvertovať na PNG: \(names)")
        case .ocr: return L("Rozpoznať text: \(names)")
        case .checksum: return L("Zapísať kontrolné súčty SHA-256: \(names)")
        case .folder: return L("Presunúť do nového priečinka „\(step.name)“: \(names)")
        case .rename: return L("Premenovať \(names) na „\(step.name)“")
        case .copyOther: return L("Skopírovať do druhého panela: \(names)")
        }
    }

    // MARK: - Self-test

    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }
        let items = [Item(name: "IMG_1.jpg", isFolder: false, size: 1000), Item(name: "faktura.pdf", isFolder: false, size: 2000),
                     Item(name: "Fotky", isFolder: true, size: 0), Item(name: "zmluva.docx", isFolder: false, size: 500)]
        let object: [String: Any] = ["steps": [
            ["action": "zip", "items": [0, 1, 99, -1, 1], "name": "", "why": "spolu"],
            ["action": "delete", "items": [0], "name": "", "why": "x"],
            ["action": "png", "items": [1, 2, 0], "name": "", "why": "x"],
            ["action": "folder", "items": [0], "name": "../../etc", "why": "x"],
            ["action": "folder", "items": [0, 2], "name": "Fotky", "why": "x"],
            ["action": "folder", "items": [0], "name": "Dovolenka 2026", "why": "x"],
            ["action": "rename", "items": [1], "name": "Faktúra marec", "why": "x"],
            ["action": "copy_other", "items": [0], "name": "", "why": "x"],
        ]]
        let steps = Self.steps(object, items: items, otherPane: nil)
        expect(steps.first == Step(action: .zip, items: [0, 1], name: "", why: "spolu"), "zip: len platné indexy, bez opakovania")
        expect(!steps.contains { $0.action.rawValue == "delete" }, "neznáma akcia (mazanie) vypadne")
        expect(steps.contains { $0.action == .png && $0.items == [0] }, "konverzia len na obrázky")
        expect(!steps.contains { $0.action == .folder && $0.name.contains("..") } && !steps.contains { $0.action == .folder && $0.name == "Fotky" },
               "priečinok s lomkami alebo rovnaký ako presúvaná položka vypadne")
        expect(steps.contains { $0.action == .folder && $0.name == "Dovolenka 2026" }, "nový priečinok")
        let more = Self.steps(["steps": [
            ["action": "rename", "items": [1], "name": "Faktúra marec", "why": "x"],
            ["action": "rename", "items": [0, 1], "name": "spolu", "why": "x"],
            ["action": "copy_other", "items": [0], "name": "", "why": "x"]]], items: items, otherPane: nil)
        expect(more.contains { $0.action == .rename && $0.name == "Faktúra marec.pdf" } && more.filter { $0.action == .rename }.count == 1,
               "premenovanie zachová príponu, len jedna položka")
        let bare = [Item(name: "README", isFolder: false, size: 1), Item(name: "Zlozka", isFolder: true, size: 0)]
        let noExt = Self.steps(["steps": [["action": "rename", "items": [0], "name": "x.command", "why": ""],
                                          ["action": "rename", "items": [1], "name": "Foo.app", "why": ""],
                                          ["action": "folder", "items": [0], "name": "zlozka", "why": ""]]], items: bare, otherPane: nil)
        expect(noExt.isEmpty, "premenovanie bez prípony na meno s príponou a priečinok s menom označenej položky vypadnú")
        expect(Self.steps(["steps": [["action": "rename", "items": [0], "name": "Citaj", "why": ""]]], items: bare, otherPane: nil).count == 1,
               "premenovanie bez prípony na meno bez prípony prejde")
        expect(!more.contains { $0.action == .copyOther }, "kopírovanie do druhého panela len keď je k dispozícii")
        expect(Self.steps(["steps": Array(repeating: ["action": "zip", "items": [0], "name": "", "why": ""], count: 9)], items: items, otherPane: nil).count == 6,
               "najviac 6 krokov")
        expect(safeName("con.txt") == nil && safeName("Faktúry.") == nil && safeName("LPT1") == nil && safeName("Konzola") == "Konzola",
               "rezervované mená a bodka na konci")
        let twice = Self.steps(["steps": [["action": "folder", "items": [0], "name": "A", "why": ""],
                                          ["action": "rename", "items": [0], "name": "B", "why": ""]]], items: items, otherPane: nil)
        expect(twice.count == 1, "položka sa presúva najviac raz")
        expect(safeName(".skryty") == nil && safeName("-x") == nil && safeName("a/b") == "a b" && safeName("\u{202E}cod.exe") == "cod.exe",
               "mená bez skrytých a otočených znakov")
        return failures
    }
}

/// Druhy súborov podľa mena (bez AppKit – použiteľné aj v jadre a teste).
enum QuickActionsKinds {
    static func ext(_ name: String) -> String { (name as NSString).pathExtension.lowercased() }
    static func isImage(_ name: String) -> Bool { ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "gif", "bmp", "webp"].contains(ext(name)) }
    static func isPDF(_ name: String) -> Bool { ext(name) == "pdf" }
    static func isOffice(_ name: String) -> Bool { ["doc", "docx", "odt", "rtf", "xls", "xlsx", "ods", "ppt", "pptx", "odp"].contains(ext(name)) }
}
#endif
