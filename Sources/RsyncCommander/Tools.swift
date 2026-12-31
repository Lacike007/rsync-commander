import Foundation

// MARK: - Hromadné premenovanie

enum RenameRule {
    /// Nové názvy podľa masky ([N] pôvodný názov bez prípony, [C] počítadlo), nahradenia a veľkosti písmen.
    static func apply(_ names: [String], mask: String, find: String, replace: String, regex: Bool,
                      counterStart: Int, digits: Int, letterCase: Int) -> [String] {
        let pattern = regex && !find.isEmpty ? try? NSRegularExpression(pattern: find) : nil
        return names.enumerated().map { index, name in
            let ext = (name as NSString).pathExtension
            let original = ext.isEmpty ? name : (name as NSString).deletingPathExtension
            // Skrytý súbor ako ".zshrc" nemá príponu, celý je názov.
            let hidden = original.isEmpty
            let base = hidden ? name : original
            let counter = String(counterStart + index)
            let padded = String(repeating: "0", count: max(0, digits - counter.count)) + counter
            var stem = (mask.isEmpty ? "[N]" : mask)
                .replacingOccurrences(of: "[N]", with: base)
                .replacingOccurrences(of: "[C]", with: padded)
            if !find.isEmpty {
                if regex {
                    if let pattern {
                        stem = pattern.stringByReplacingMatches(in: stem, range: NSRange(stem.startIndex..., in: stem),
                                                                withTemplate: replace)
                    }
                } else {
                    stem = stem.replacingOccurrences(of: find, with: replace)
                }
            }
            var result = hidden || ext.isEmpty ? stem : "\(stem).\(ext)"
            switch letterCase {
            case 1: result = result.lowercased()
            case 2: result = result.uppercased()
            default: break
            }
            return result
        }
    }
}

// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Okno na premenovanie viacerých položiek naraz so živým náhľadom.
final class MultiRenameController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    let panel: NSWindow   // aj pre --dialog-snapshots
    private let table = NSTableView()
    private let mask = NSTextField(string: "[N]")
    private let find = NSTextField(string: "")
    private let replace = NSTextField(string: "")
    private let regex = NSButton(checkboxWithTitle: L("Regulárny výraz"), target: nil, action: nil)
    private let counterStart = NSTextField(string: "1")
    private let digits = NSTextField(string: "2")
    private let letterCase = NSPopUpButton()
    private let presets = NSPopUpButton(frame: .zero, pullsDown: true)
    private let status = NSTextField(labelWithString: "")
    private let renameButton = NSButton()
    private weak var parent: NSWindow?

    private let folder: String
    private let names: [String]
    private let others: Set<String>
    private var results: [String] = []
    private var problems: [String?] = []
    /// Názvy navrhnuté AI podľa obsahu (index → nový názov); pravidlá okna sa použijú na ne.
    private var aiNames: [Int: String] = [:]
    private let aiHint = NSTextField(string: "")
    private let aiButton = NSButton()
    private let aiSpinner = NSProgressIndicator()
    private var aiTask: AITask?
    private var aiCancelled = false
    private var aiConfirmed: String?   // kam používateľ odoslanie potvrdil (AIAPI.destination)

    /// Volá sa po premenovaní s novými názvami (na označenie v paneli) a prípadnou chybou.
    var onDone: ((Set<String>, String?) -> Void)?

    /// - Parameter existing: všetky názvy v priečinku, aby sa dali odhaliť kolízie.
    init(folder: String, names: [String], existing: [String]) {
        self.folder = folder
        self.names = names
        // Presné názvy: položka, ktorá sa od vybranej líši len veľkosťou písmen, je iná položka a nesmie sa prepísať.
        let chosen = Set(names)
        others = Set(existing.filter { !chosen.contains($0) }.map { $0.lowercased() })
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 520),
                         styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.minSize = NSSize(width: 600, height: 400)

        let title = NSTextField(labelWithString: L("Hromadné premenovanie (\(names.count))"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)

        func label(_ text: String) -> NSTextField {
            let field = NSTextField(labelWithString: text)
            field.alignment = .right
            return field
        }
        mask.toolTip = L("[N] = pôvodný názov bez prípony, [C] = počítadlo. Napr. „Dovolenka [C]“ alebo „[N]_kópia“. Prípona sa zachová.")
        find.placeholderString = L("text, ktorý sa má v názve nahradiť")
        replace.placeholderString = L("čím (prázdne = odstrániť)")
        letterCase.addItems(withTitles: [L("Bez zmeny"), L("malé písmená"), L("VEĽKÉ PÍSMENÁ")])
        for field in [mask, find, replace, counterStart, digits] { field.delegate = self }
        for control in [regex, letterCase] as [NSControl] {
            control.target = self
            control.action = #selector(changed)
        }
        counterStart.widthAnchor.constraint(equalToConstant: 60).isActive = true
        digits.widthAnchor.constraint(equalToConstant: 40).isActive = true
        let counterRow = NSStackView(views: [counterStart, NSTextField(labelWithString: L("číslic:")), digits,
                                             NSTextField(labelWithString: L("Písmená:")), letterCase])
        counterRow.orientation = .horizontal
        counterRow.spacing = 8
        let findRow = NSStackView(views: [find, regex])
        findRow.orientation = .horizontal
        findRow.spacing = 8
        // Hotové príklady: výber vyplní polia, náhľad hneď ukáže výsledok.
        presets.addItem(withTitle: L("Vybrať príklad…"))
        for (index, preset) in Self.presetList.enumerated() {
            presets.addItem(withTitle: preset.title)
            presets.lastItem?.tag = index
            // Pod názvom príkladu je menším písmom ukážka, čo z čoho vznikne.
            let text = NSMutableAttributedString(string: preset.title,
                                                 attributes: [.font: NSFont.menuFont(ofSize: 0)])
            text.append(NSAttributedString(string: "\n" + preset.example, attributes: [
                .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
                .foregroundColor: NSColor.secondaryLabelColor,
            ]))
            presets.lastItem?.attributedTitle = text
        }
        presets.menu?.addItem(.separator())
        presets.addItem(withTitle: L("Vlastné príklady… (otvorí súbor v editore)"))
        presets.lastItem?.tag = -2
        presets.lastItem?.toolTip = L("Príklady, ktoré si napíšete sami, sa pridajú do tejto ponuky. Zmeny sa prejavia pri ďalšom otvorení tohto okna.")
        presets.target = self
        presets.action = #selector(presetChosen)

        let hint = NSTextField(wrappingLabelWithString: L("[N] = pôvodný názov bez prípony, [C] = počítadlo. Pri regulárnom výraze znamená $1 v poli Nahradiť text z prvej zátvorky. Prípona súboru sa nemení. Výsledok vidíte v tabuľke skôr, než čokoľvek potvrdíte."))
        hint.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor
        hint.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        aiHint.placeholderString = L("pokyny pre AI, napr. dátum na začiatok (nepovinné)")
        aiButton.bezelStyle = .rounded
        aiButton.target = self
        aiButton.action = #selector(aiTapped)
        aiSpinner.style = .spinning
        aiSpinner.controlSize = .small
        aiSpinner.isHidden = true
        if RemoteLocation(folder) != nil {
            aiButton.title = L("Navrhnúť názvy cez AI")
            aiButton.isEnabled = false
            aiButton.toolTip = L("AI číta len súbory na tomto počítači.")
            aiHint.isEnabled = false
        } else if AIAPI.ready {
            aiButton.title = L("Navrhnúť názvy cez AI")
            aiButton.toolTip = L("Obsah označených súborov sa odošle do \(AIAPI.endpointHost(AIAPI.provider)); AI navrhne názvy a vy ich v tabuľke skontrolujete.")
        } else {
            aiButton.title = L("Navrhnúť názvy cez AI…")
            aiButton.toolTip = L("Najprv nastavte AI v appke: Nastavenia → AI → AI v appke.")
        }
        let aiRow = NSStackView(views: [aiHint, aiButton, aiSpinner])
        aiRow.orientation = .horizontal
        aiRow.spacing = 8

        let grid = NSGridView(views: [
            [label(L("Príklady:")), presets],
            [label(L("AI:")), aiRow],
            [label(L("Maska názvu:")), mask],
            [label(L("Hľadať:")), findRow],
            [label(L("Nahradiť:")), replace],
            [label(L("Počítadlo od:")), counterRow],
            [NSGridCell.emptyContentView, hint],
        ])
        grid.rowSpacing = 8
        grid.columnSpacing = 8
        grid.column(at: 0).xPlacement = .trailing
        grid.cell(for: counterRow)?.xPlacement = .leading
        grid.cell(for: presets)?.xPlacement = .leading

        for (id, heading) in [("old", L("Pôvodný názov")), ("new", L("Nový názov"))] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(id))
            column.title = heading
            column.width = 320
            table.addTableColumn(column)
        }
        table.dataSource = self
        table.delegate = self
        table.rowHeight = 20
        table.usesAlternatingRowBackgroundColors = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.selectionHighlightStyle = .none
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.init(1), for: .horizontal)
        let cancel = NSButton(title: L("Zrušiť"), target: self, action: #selector(cancelTapped))
        cancel.bezelStyle = .rounded
        cancel.keyEquivalent = "\u{1b}"
        renameButton.title = L("Premenovať")
        renameButton.bezelStyle = .rounded
        renameButton.target = self
        renameButton.action = #selector(renameTapped)
        renameButton.keyEquivalent = "\r"
        let bottom = NSStackView(views: [status, cancel, renameButton])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        let views: [NSView] = [title, grid, scroll, bottom]
        let m: CGFloat = 18
        var constraints: [NSLayoutConstraint] = []
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            constraints.append(view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m))
            constraints.append(view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m))
        }
        constraints += [
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            grid.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 12),
            scroll.topAnchor.constraint(equalTo: grid.bottomAnchor, constant: 12),
            bottom.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ]
        NSLayoutConstraint.activate(constraints)
        panel.contentView = content
        panel.initialFirstResponder = mask
        recompute()
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    private struct Preset: Decodable {
        var title: String
        /// Ukážka v bubline: čo z čoho vznikne.
        var example: String
        var mask = "[N]"
        var find = ""
        var replace = ""
        var regex = false
        var digits = "2"
        var letterCase = 0
        /// Pole, ktoré má používateľ prepísať: 0 žiadne, 1 maska, 2 hľadať, 3 nahradiť.
        var focus = 0

        init(title: String, example: String, mask: String = "[N]", find: String = "", replace: String = "",
             regex: Bool = false, digits: String = "2", letterCase: Int = 0, focus: Int = 0) {
            self.title = title
            self.example = example
            self.mask = mask
            self.find = find
            self.replace = replace
            self.regex = regex
            self.digits = digits
            self.letterCase = letterCase
            self.focus = focus
        }

        private enum Keys: String, CodingKey { case title, example, mask, find, replace, regex, digits, letterCase }

        /// V súbore s vlastnými príkladmi je povinný len názov.
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: Keys.self)
            self.init(title: try values.decode(String.self, forKey: .title),
                      example: try values.decodeIfPresent(String.self, forKey: .example) ?? "",
                      mask: try values.decodeIfPresent(String.self, forKey: .mask) ?? "[N]",
                      find: try values.decodeIfPresent(String.self, forKey: .find) ?? "",
                      replace: try values.decodeIfPresent(String.self, forKey: .replace) ?? "",
                      regex: try values.decodeIfPresent(Bool.self, forKey: .regex) ?? false,
                      digits: try values.decodeIfPresent(String.self, forKey: .digits) ?? "2",
                      letterCase: min(2, max(0, try values.decodeIfPresent(Int.self, forKey: .letterCase) ?? 0)))
        }
    }

    private static var presetList: [Preset] {
        [
            Preset(title: L("Očíslovať podľa poradia"),
                   example: L("IMG_4821.jpg → Dovolenka 01.jpg"),
                   mask: L("Názov [C]"), focus: 1),
            Preset(title: L("Pridať text pred názov"),
                   example: L("správa.pdf → 2026 správa.pdf"),
                   mask: L("Text [N]"), focus: 1),
            Preset(title: L("Pridať text za názov"),
                   example: L("správa.pdf → správa kópia.pdf"),
                   mask: L("[N] text"), focus: 1),
            Preset(title: L("Odstrániť alebo nahradiť časť názvu"),
                   example: L("IMG_4821.jpg → Foto 4821.jpg"),
                   find: "IMG_", replace: "Foto ", focus: 2),
            Preset(title: L("Podčiarkovníky a bodky na medzery"),
                   example: L("Moj.novy_subor.txt → Moj novy subor.txt"),
                   find: "[._]+", replace: " ", regex: true),
            Preset(title: L("Nechať z názvu len číslo"),
                   example: L("scan_0042_final.pdf → 0042.pdf"),
                   find: "^.*?(\\d+).*$", replace: "$1", regex: true),
            Preset(title: L("Doplniť nulu pred jednociferné číslo"),
                   example: L("kapitola 3.txt → kapitola 03.txt"),
                   find: "(?<!\\d)(\\d)(?!\\d)", replace: "0$1", regex: true),
            Preset(title: L("Všetko malými písmenami"),
                   example: L("FOTKA.JPG → fotka.jpg"),
                   letterCase: 1),
        ] + userPresets + [
            Preset(title: L("Vrátiť pôvodné nastavenie"),
                   example: L("Vyprázdni všetky polia")),
        ]
    }

    /// Vlastné príklady používateľa: súbor JSON v priečinku appky, ktorý si každý píše sám.
    static var userPresetsURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RsyncCommander/rename-presets.json")
    }

    private static var userPresets: [Preset] {
        guard let data = try? Data(contentsOf: userPresetsURL) else { return [] }
        return (try? JSONDecoder().decode([Preset].self, from: data)) ?? []
    }

    /// Otvorí súbor s vlastnými príkladmi v editore; ak ešte nie je, založí ho so vzorom.
    private func openUserPresets() {
        let url = Self.userPresetsURL
        if !FileManager.default.fileExists(atPath: url.path) {
            let sample = """
            [
              {
                "title": "\(L("Môj príklad: dátum na začiatok"))",
                "example": "faktura_2026-03.pdf → 2026-03 faktura.pdf",
                "find": "^(.*)_(\\\\d{4}-\\\\d{2})$",
                "replace": "$2 $1",
                "regex": true
              }
            ]

            """
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? sample.write(to: url, atomically: true, encoding: .utf8)
        }
        Editors.open([url])
    }

    @objc private func presetChosen() {
        let index = presets.selectedItem?.tag ?? -1
        if index == -2 {
            presets.selectItem(at: 0)
            openUserPresets()
            return
        }
        guard presets.indexOfSelectedItem > 0, Self.presetList.indices.contains(index) else { return }
        let preset = Self.presetList[index]
        if index == Self.presetList.count - 1 { aiNames = [:] }
        mask.stringValue = preset.mask
        find.stringValue = preset.find
        replace.stringValue = preset.replace
        regex.state = preset.regex ? .on : .off
        counterStart.stringValue = "1"
        digits.stringValue = preset.digits
        letterCase.selectItem(at: preset.letterCase)
        recompute()
        // Kurzor do poľa, kde treba prepísať vzorový text vlastným.
        let editable: NSTextField? = [nil, mask, find, replace][preset.focus]
        if let editable { panel.makeFirstResponder(editable) }
    }

    func controlTextDidChange(_ obj: Notification) { recompute() }
    @objc private func changed() { recompute() }

    private func recompute() {
        let base = names.indices.map { aiNames[$0] ?? names[$0] }
        results = RenameRule.apply(base, mask: mask.stringValue, find: find.stringValue, replace: replace.stringValue,
                                   regex: regex.state == .on,
                                   // V medziach ako v okne na Linuxe: obrovské číslo by pri sčítaní spadlo, milióny číslic by zabrali pamäť.
                                   counterStart: min(1_000_000_000, max(-1_000_000_000, Int(counterStart.stringValue.trimmingCharacters(in: .whitespaces)) ?? 1)),
                                   digits: min(12, max(1, Int(digits.stringValue.trimmingCharacters(in: .whitespaces)) ?? 1)),
                                   letterCase: letterCase.indexOfSelectedItem)
        var counts: [String: Int] = [:]
        results.forEach { counts[$0.lowercased(), default: 0] += 1 }
        problems = results.map { name in
            if name.isEmpty || name == "." || name == ".." { return L("prázdny názov") }
            if name.contains("/") { return L("lomka v názve") }
            if counts[name.lowercased(), default: 0] > 1 { return L("rovnaký názov viackrát") }
            if others.contains(name.lowercased()) { return L("už existuje") }
            return nil
        }
        table.reloadData()
        let changed = zip(names, results).filter { $0 != $1 }.count
        let bad = problems.compactMap { $0 }.count
        if regex.state == .on, !find.stringValue.isEmpty, (try? NSRegularExpression(pattern: find.stringValue)) == nil {
            status.stringValue = L("Regulárny výraz nie je platný.")
            renameButton.isEnabled = false
            return
        }
        status.stringValue = bad > 0 ? L("Názvy s problémom: \(bad) – upravte pravidlá.") : L("Zmenených názvov: \(changed) z \(names.count).")
        renameButton.isEnabled = bad == 0 && changed > 0
    }

    @objc private func cancelTapped() {
        aiCancelled = true
        aiTask?.cancel()
        parent?.endSheet(panel)
    }

    /// Názvy podľa obsahu od AI, po dávkach po 15 súboroch; výsledok ide do tabuľky, nič sa ešte nepremenuje.
    @objc private func aiTapped() {
        guard AIAPI.ready else {
            parent?.endSheet(panel)
            NotificationCenter.default.post(name: AI.showSettings, object: "api")
            return
        }
        if !aiSpinner.isHidden {
            aiCancelled = true
            aiTask?.cancel()
            return
        }
        // Pred prvým odoslaním v tomto okne povedať, čo a kam pôjde.
        let destination = AIAPI.destination
        if aiConfirmed != destination {
            let alert = NSAlert()
            alert.messageText = L("Odoslať obsah položiek (\(names.count)) do \(AIAPI.endpointHost(AIAPI.provider))?")
            alert.informativeText = L("AI prečíta textové súbory (do 200 kB), obrázky (zmenšené) a PDF a navrhne názvy. Priečinky, odkazy a iné súbory sa neodošlú. Nič sa nepremenuje, kým to nepotvrdíte.")
            alert.addButton(withTitle: L("Odoslať"))
            alert.addButton(withTitle: L("Zrušiť"))
            alert.beginSheetModal(for: panel) { [weak self] response in
                guard let self, response == .alertFirstButtonReturn else { return }
                self.aiConfirmed = destination
                self.aiTapped()
            }
            return
        }
        aiCancelled = false
        let provider = AIAPI.provider
        let hint = aiHint.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let indices = Array(names.indices)
        let batches = stride(from: 0, to: indices.count, by: 15).map { Array(indices[$0..<min($0 + 15, indices.count)]) }
        aiSpinner.isHidden = false
        aiSpinner.startAnimation(nil)
        aiButton.title = L("Zastaviť")
        var found = 0
        var failure: String?
        var moved = false
        let total = names.count
        func finish() {
            aiTask = nil
            aiSpinner.stopAnimation(nil)
            aiSpinner.isHidden = true
            aiButton.title = L("Navrhnúť názvy cez AI")
            recompute()
            if let failure {
                status.stringValue = failure
            } else if !moved {
                status.stringValue = L("AI navrhla názvy (\(found)) – skontrolujte ich v tabuľke a potom Premenovať.") + " " + status.stringValue
            }
            // Nenastavená nová služba: ostane len náhľad – klik na tlačidlo otvorí Nastavenia, okno sa nezavrie samo.
            if moved, AIAPI.ready { aiTapped() }
        }
        func run(_ next: Int) {
            guard next < batches.count, !aiCancelled else {
                if aiCancelled { failure = L("Zastavené.") }
                return finish()
            }
            let batch = batches[next]
            let batchNames = batch.map { names[$0] }
            let paths = batchNames.map { (folder as NSString).appendingPathComponent($0) }
            status.stringValue = L("AI číta súbory \(batch[0] + 1)–\(batch[batch.count - 1] + 1) z \(names.count)…")
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                let attachments = AIAPI.attachments(paths, provider: provider)
                DispatchQueue.main.async {
                    guard let self else { return }
                    // Zastavené počas čítania súborov: táto dávka sa už neodošle.
                    guard !self.aiCancelled, attachments.contains(where: \.sent) else { return run(next + 1) }
                    // Služba alebo adresa sa medzitým zmenila: nič sa neodošle a appka sa opýta znova.
                    guard AIAPI.destination == destination else {
                        moved = true
                        return finish()
                    }
                    self.aiTask = AIAPI.send(system: "You name files by their content for a file manager.",
                                             prompt: AIAPI.renamePrompt(names: batchNames, hint: hint),
                                             attachments: attachments, schema: AIAPI.renameSchema, provider: provider, starting: { [weak self] on in
                                                 self?.status.stringValue = on ? L("Spúšťam Ollamu…")
                                                     : L("AI číta súbory \(batch[0] + 1)–\(batch[batch.count - 1] + 1) z \(total)…")
                                             }) { [weak self] result in
                        guard let self else { return }
                        switch result {
                        case .success(let text):
                            for (offset, name) in AIAPI.renameResults(text, names: batchNames) {
                                self.aiNames[batch[offset]] = name
                                found += 1
                            }
                            self.recompute()
                            run(next + 1)
                        case .failure(let error):
                            failure = error is CancellationError ? L("Zastavené.") : error.localizedDescription
                            finish()
                        }
                    }
                }
            }
        }
        run(0)
    }

    @objc private func renameTapped() {
        let pairs = zip(names, results).filter { $0 != $1 }.map { (old: $0, new: $1) }
        guard !pairs.isEmpty else { return }
        // Návrhy od AI sa už ďalej neposielajú ani nečakajú.
        aiCancelled = true
        aiTask?.cancel()
        // Keď nový názov jednej položky patrí inej (napr. výmena názvov), ide sa cez dočasné názvy.
        let olds = Set(pairs.map { $0.old.lowercased() })
        let viaTemp = pairs.contains { pair in olds.contains(pair.new.lowercased()) && pair.new.lowercased() != pair.old.lowercased() }
        let token = UUID().uuidString.prefix(8)
        var steps: [(from: String, to: String)] = []
        if viaTemp {
            for (i, pair) in pairs.enumerated() { steps.append((pair.old, ".rsc-rename-\(token)-\(i)")) }
            for (i, pair) in pairs.enumerated() { steps.append((".rsc-rename-\(token)-\(i)", pair.new)) }
        } else {
            steps = pairs.map { ($0.old, $0.new) }
        }
        let selection = Set(results)
        renameButton.isEnabled = false
        status.stringValue = L("Premenúvam…")

        let finish: (String?) -> Void = { [weak self] failure in
            guard let self else { return }
            self.parent?.endSheet(self.panel)
            self.onDone?(selection, failure)
        }
        if let remote = RemoteLocation(folder) {
            func path(_ name: String) -> String { RemoteLocation(remote.child(name)).map { SSHCopy.remotePath($0.path) } ?? name }
            // mv by existujúcu položku prepísal (aj skrytú, ktorá v zozname nie je) alebo by premenúvanú
            // presunul do priečinka s tým názvom – preto pred každým krokom kontrola. Zmena len veľkosti
            // písmen sa nekontroluje: na serveri, ktorý veľkosť písmen nerozlišuje, by „existovala“.
            // Keď krok cez dočasné názvy zlyhá, vrátia sa položky, ktoré ostali pod dočasným názvom, späť.
            let undo = !viaTemp ? "" : pairs.enumerated().map { i, pair -> String in
                let temp = SSH.quote(path(".rsc-rename-\(token)-\(i)")), old = SSH.quote(path(pair.old))
                return "if [ -e \(temp) ] || [ -L \(temp) ]; then [ -e \(old) ] || [ -L \(old) ] || mv -- \(temp) \(old); fi;"
            }.joined(separator: " ")
            let script = "undo() { \(undo.isEmpty ? ":;" : undo) }; " + steps.map { step -> String in
                let from = SSH.quote(path(step.from)), to = SSH.quote(path(step.to))
                let check = step.from.lowercased() == step.to.lowercased() ? "" : "if [ -e \(to) ] || [ -L \(to) ]; then undo; exit 17; fi; "
                return check + "mv -- \(from) \(to) || { undo; exit 1; };"
            }.joined(separator: " ")
            SSH.run(host: remote.host, command: script) { status, output in
                finish(status == 0 ? nil : status == 17 ? L("Niektorý z nových názvov už v priečinku existuje.") : output)
            }
            return
        }
        let base = URL(fileURLWithPath: folder, isDirectory: true)
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: String?
            for step in steps {
                do {
                    try FileManager.default.moveItem(at: base.appendingPathComponent(step.from),
                                                     to: base.appendingPathComponent(step.to))
                } catch {
                    failure = "\(step.from): \(error.localizedDescription)"
                    break
                }
            }
            if failure != nil, viaTemp {
                // Čo ostalo pod dočasným (skrytým) názvom, dostane späť pôvodný názov.
                for (i, pair) in pairs.enumerated() {
                    let temp = base.appendingPathComponent(".rsc-rename-\(token)-\(i)"), old = base.appendingPathComponent(pair.old)
                    if (try? temp.checkResourceIsReachable()) == true || (try? FileManager.default.destinationOfSymbolicLink(atPath: temp.path)) != nil {
                        try? FileManager.default.moveItem(at: temp, to: old)
                    }
                }
            }
            DispatchQueue.main.async { finish(failure) }
        }
    }

    func numberOfRows(in tableView: NSTableView) -> Int { names.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let column = tableColumn, row < names.count, row < results.count else { return nil }
        let isNew = column.identifier.rawValue == "new"
        var text = isNew ? results[row] : names[row]
        let label = NSTextField(labelWithString: "")
        label.lineBreakMode = .byTruncatingMiddle
        if isNew, let problem = problems[row] {
            text += "  – \(problem)"
            label.textColor = .systemRed
        } else if isNew, results[row] == names[row] {
            label.textColor = .tertiaryLabelColor
        } else if !isNew {
            label.textColor = .secondaryLabelColor
        }
        label.stringValue = text
        let cell = NSTableCellView()
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}

// MARK: - Hľadanie súborov

/// Okno na hľadanie súborov podľa názvu v priečinku panela a jeho podpriečinkoch.
final class SearchController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    static let limit = 2000

    let panel: NSWindow   // aj pre --dialog-snapshots
    private let table = NSTableView()
    private let field = NSSearchField()
    private let contentField = NSSearchField()
    private let status = NSTextField(labelWithString: "")
    private let spinner = StackSpinner()
    private let goButton = NSButton()
    private weak var parent: NSWindow?

    private let folder: String
    private let showHidden: Bool
    private var results: [String] = []
    private var run = SizeRun()

    /// (priečinok, názov položky) – panel doň prejde a položku označí.
    var onGo: ((String, String) -> Void)?
    /// (názov, priečinok hľadania, celé cesty) – výsledky sa ukážu v paneli ako zoznam (virtuálny panel).
    var onPanel: ((String, String, [String]) -> Void)?
    private let panelButton = NSButton()
    private var lastQuery = ""
    /// Veľkosť a dátum z vety (AI) – platia, kým sa pole „Opíšte, čo hľadáte“ nevymaže.
    private var criteria = AIAPI.SearchCriteria()
    private lazy var aiRow: AIFillRow = {
        let row = AIFillRow(placeholder: L("Opíšte, čo hľadáte – napr. fotky z leta 2024 väčšie ako 5 MB"),
                            system: "You turn descriptions of files into search criteria for a file manager.",
                            schema: AIAPI.searchSchema, width: 520, prompt: AIAPI.searchPrompt)
        row.apply = { [weak self] object in
            guard let self else { return nil }
            let found = AIAPI.SearchCriteria(object)
            self.criteria = found
            self.field.stringValue = found.masks == ["*"] ? "" : found.masks.joined(separator: " ")
            self.contentField.stringValue = found.text
            self.search()
            return [self.field.stringValue, found.text.isEmpty ? "" : quoted(found.text), found.summary]
                .filter { !$0.isEmpty }.joined(separator: " · ")
        }
        row.field.delegate = self
        return row
    }()

    init(folder: String, showHidden: Bool) {
        self.folder = folder
        self.showHidden = showHidden
        panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 480),
                         styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        super.init()
        panel.minSize = NSSize(width: 520, height: 320)

        let title = NSTextField(labelWithString: L("Hľadať súbory"))
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        let place = NSTextField(labelWithString: L("V priečinku \(folder) a jeho podpriečinkoch"))
        place.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        place.textColor = .secondaryLabelColor
        place.lineBreakMode = .byTruncatingMiddle
        place.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        field.placeholderString = L("časť názvu, alebo maska s * a ? (napr. *.jpg)")
        field.delegate = self
        field.sendsWholeSearchString = true
        field.target = self
        field.action = #selector(search)

        contentField.placeholderString = L("text vnútri súborov (nepovinné) – veľkosť písmen nerozhoduje")
        contentField.delegate = self
        contentField.sendsWholeSearchString = true
        contentField.target = self
        contentField.action = #selector(search)
        (contentField.cell as? NSSearchFieldCell)?.searchButtonCell?.image =
            NSImage(systemSymbolName: "doc.text.magnifyingglass", accessibilityDescription: nil)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("path"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = 20
        table.dataSource = self
        table.delegate = self
        table.usesAlternatingRowBackgroundColors = true
        table.target = self
        table.doubleAction = #selector(goTapped)
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        status.setContentHuggingPriority(.init(1), for: .horizontal)
        status.stringValue = L("Napíšte, čo hľadáte, a stlačte Enter.")
        let close = NSButton(title: L("Zavrieť"), target: self, action: #selector(closeTapped))
        close.bezelStyle = .rounded
        close.keyEquivalent = "\u{1b}"
        goButton.title = L("Prejsť na súbor")
        goButton.bezelStyle = .rounded
        goButton.target = self
        goButton.action = #selector(goTapped)
        goButton.isEnabled = false
        panelButton.title = L("Zobraziť v paneli")
        panelButton.bezelStyle = .rounded
        panelButton.target = self
        panelButton.action = #selector(panelTapped)
        panelButton.isEnabled = false
        panelButton.toolTip = L("Všetky nájdené položky sa ukážu v paneli ako zoznam – dajú sa kopírovať, presúvať, mazať či premenovať ako v priečinku. ⌫ sa vráti do priečinka.")
        // Virtuálny panel len pre priečinky na tomto počítači.
        panelButton.isHidden = RemoteLocation(folder) != nil
        let bottom = NSStackView(views: [spinner, status, close, panelButton, goButton])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        let views: [NSView] = [title, place, aiRow, field, contentField, scroll, bottom]
        let m: CGFloat = 18
        var constraints: [NSLayoutConstraint] = []
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            constraints.append(view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m))
            constraints.append(view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m))
        }
        constraints += [
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            place.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 4),
            aiRow.topAnchor.constraint(equalTo: place.bottomAnchor, constant: aiRow.isHidden ? 0 : 10),
            field.topAnchor.constraint(equalTo: aiRow.isHidden ? place.bottomAnchor : aiRow.bottomAnchor, constant: 10),
            contentField.topAnchor.constraint(equalTo: field.bottomAnchor, constant: 8),
            scroll.topAnchor.constraint(equalTo: contentField.bottomAnchor, constant: 10),
            bottom.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 12),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ]
        NSLayoutConstraint.activate(constraints)
        panel.contentView = content
        panel.initialFirstResponder = field
        field.nextKeyView = contentField
        contentField.nextKeyView = table
    }

    func begin(on window: NSWindow) {
        parent = window
        window.beginSheet(panel, completionHandler: nil)
    }

    /// Názov vyhovuje, ak obsahuje hľadaný text; s * alebo ? sa berie ako maska na celý názov.
    static func matcher(_ query: String) -> (String) -> Bool {
        let fold: (String) -> String = { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        let needle = fold(query)
        if needle.contains("*") || needle.contains("?") {
            // Viac masiek oddelených medzerou (napr. „*.jpg *.png“ od AI): stačí jedna.
            let masks = needle.split(separator: " ").map(String.init)
            if masks.count > 1 {
                return { name in
                    let folded = fold(name)
                    return masks.contains { $0.contains("*") || $0.contains("?") ? Platform.glob($0, folded) : folded.contains($0) }
                }
            }
            return { name in Platform.glob(needle, fold(name)) }
        }
        return { name in fold(name).contains(needle) }
    }

    /// Najväčší súbor, ktorého obsah sa lokálne prehľadáva.
    static let contentSizeLimit = 50 * 1024 * 1024

    /// Obsahuje textový súbor hľadaný text? Binárne súbory (s nulovým bajtom na začiatku), priveľké
    /// súbory a priečinky sa preskakujú. Veľkosť písmen ani diakritika nerozhodujú.
    static func fileContains(_ url: URL, text: String) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize, size > 0, size <= contentSizeLimit,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe),
              !data.prefix(8192).contains(0) else { return false }
        let content = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return content.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    @objc private func search() {
        var query = field.stringValue.trimmingCharacters(in: .whitespaces)
        let content = contentField.stringValue.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty || !content.isEmpty else { return }
        // Len text v obsahu: prehľadajú sa všetky súbory.
        if query.isEmpty { query = "*" }
        run.cancel()
        run = SizeRun()
        let run = self.run
        results = []
        table.reloadData()
        goButton.isEnabled = false
        panelButton.isEnabled = false
        lastQuery = [query == "*" ? "" : query, content.isEmpty ? "" : quoted(content)].filter { !$0.isEmpty }.joined(separator: " ")
        spinner.startAnimation(nil)
        status.stringValue = content.isEmpty ? L("Hľadám…") : L("Hľadám v obsahu súborov…")
        let criteria = self.criteria
        if criteria.isFiltered { lastQuery += (lastQuery.isEmpty ? "" : " · ") + criteria.summary }

        let done: ([String]) -> Void = { [weak self] found in
            guard let self, !run.isCancelled else { return }
            self.spinner.stopAnimation(nil)
            self.results = found.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            self.table.reloadData()
            self.panelButton.isEnabled = !found.isEmpty
            if found.isEmpty {
                self.status.stringValue = L("Nič sa nenašlo.")
            } else if found.count >= Self.limit {
                self.status.stringValue = L("Prvých \(Self.limit) výsledkov – spresnite hľadanie.")
            } else {
                self.status.stringValue = L("Nájdené: \(found.count)")
            }
        }

        if let remote = RemoteLocation(folder) {
            let wild = query.contains("*") || query.contains("?")
            let patterns = wild ? query.split(separator: " ").map { $0.contains("*") || $0.contains("?") ? String($0) : "*\($0)*" }
                : ["*\(query)*"]
            // Relatívna cesta (domovský priečinok) dostane „./“, aby ju find nikdy nevzal ako prepínač.
            let folderPath = SSHCopy.remotePath(remote.path)
            let root = folderPath == "." || folderPath.hasPrefix("/") ? folderPath : "./" + folderPath
            // Hľadá sa z priečinka („find .“), aby sa pravidlo o skrytých položkách netýkalo cesty k nemu
            // (priečinok pod „.config“ by inak nenašiel nič).
            var command = "cd -- \(SSH.quote(root)) && find . -mindepth 1"
            if !showHidden { command += " -not -path '*/.*'" }
            command += " \\( " + patterns.map { "-iname \(SSH.quote($0))" }.joined(separator: " -o ") + " \\)"
            // Veľkosť a dátum (z vety cez AI) – POSIX find: -size v bajtoch (c), -mtime v dňoch.
            if criteria.minBytes > 0 { command += " -type f -size +\(criteria.minBytes - 1)c" }
            if criteria.maxBytes > 0 { command += " -type f -size -\(criteria.maxBytes + 1)c" }
            if let after = criteria.after {
                command += " -mtime -\(max(1, Int(ceil(Date().timeIntervalSince(after) / 86400))))"
            }
            if let before = criteria.before, before < Date() {
                command += " -mtime +\(max(0, Int(floor(Date().timeIntervalSince(before) / 86400)) - 1))"
            }
            // Obsah hľadá grep na serveri: -I preskočí binárne súbory, -F berie text doslova.
            // Výsledky oddelené znakom NUL: meno súboru na serveri môže obsahovať nový riadok a podstrčiť tak
            // falošnú položku (napr. „x⏎./../../etc“). Limit v bajtoch (head -c je v POSIXe, head -z nie).
            if !content.isEmpty { command += " -type f -exec grep -IqiF -e \(SSH.quote(content)) -- {} \\; -print0" }
            else { command += " -print0" }
            command += " 2>/dev/null | head -c 4000000"
            SSH.run(host: remote.host, command: command) { _, output in
                let prefix = "./"
                var items = output.components(separatedBy: "\0")
                if !output.hasSuffix("\0") { items.removeLast() }   // posledná položka orezaná limitom
                let found = items
                    .filter { $0.hasPrefix(prefix) && !$0.contains("\n") && !$0.split(separator: "/").contains("..") }
                    .map { String($0.dropFirst(prefix.count)) }
                done(Array(found.prefix(Self.limit)))
            }
            return
        }

        let base = URL(fileURLWithPath: folder, isDirectory: true).standardizedFileURL
        let matches = Self.matcher(query)
        let hidden = showHidden
        DispatchQueue.global(qos: .userInitiated).async {
            var found: [String] = []
            let prefix = base.path.hasSuffix("/") ? base.path : base.path + "/"
            let keys: [URLResourceKey] = criteria.isFiltered ? [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey] : []
            if let walker = FileManager.default.enumerator(at: base, includingPropertiesForKeys: keys,
                                                           options: hidden ? [] : [.skipsHiddenFiles]) {
                for case let url as URL in walker {
                    if run.isCancelled { return }
                    guard matches(url.lastPathComponent) else { continue }
                    if criteria.isFiltered {
                        let values = try? url.resourceValues(forKeys: Set(keys))
                        guard values?.isRegularFile == true,
                              criteria.accepts(size: values?.fileSize.map(Int64.init), modified: values?.contentModificationDate) else { continue }
                    }
                    if !content.isEmpty, !Self.fileContains(url, text: content) { continue }
                    let path = url.path
                    found.append(path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : path)
                    if found.count >= Self.limit { break }
                }
            }
            DispatchQueue.main.async { done(found) }
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === aiRow.field, aiRow.field.stringValue.isEmpty { criteria = AIAPI.SearchCriteria() }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        // Šípka dole z poľa prejde do výsledkov.
        guard selector == #selector(NSResponder.moveDown(_:)), !results.isEmpty else { return false }
        panel.makeFirstResponder(table)
        if table.selectedRow < 0 { table.selectRowIndexes([0], byExtendingSelection: false) }
        return true
    }

    @objc private func closeTapped() {
        run.cancel()
        parent?.endSheet(panel)
    }

    @objc private func panelTapped() {
        guard !results.isEmpty else { return }
        let paths = results.map { (folder as NSString).appendingPathComponent($0) }
        run.cancel()
        parent?.endSheet(panel)
        onPanel?(L("Hľadanie: \(lastQuery)"), folder, paths)
    }

    @objc private func goTapped() {
        let row = table.selectedRow >= 0 ? table.selectedRow : table.clickedRow
        guard row >= 0, row < results.count else { return }
        let relative = results[row]
        let name = (relative as NSString).lastPathComponent
        let subfolder = (relative as NSString).deletingLastPathComponent
        var target = folder
        if !subfolder.isEmpty {
            target = RemoteLocation(folder)?.child(subfolder) ?? (folder as NSString).appendingPathComponent(subfolder)
        }
        run.cancel()
        parent?.endSheet(panel)
        onGo?(target, name)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { results.count }

    func tableViewSelectionDidChange(_ notification: Notification) {
        goButton.isEnabled = table.selectedRow >= 0
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < results.count else { return nil }
        let label = NSTextField(labelWithString: results[row])
        label.lineBreakMode = .byTruncatingMiddle
        label.toolTip = results[row]
        let cell = NSTableCellView()
        label.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
#endif
