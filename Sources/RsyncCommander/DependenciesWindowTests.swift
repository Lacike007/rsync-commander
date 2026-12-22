// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Okno Pomocné nástroje: self-test (--toolswindow-selftest) a obrázky kariet (--toolswindow-snapshot <priečinok> [--real]).
/// Okno sa pri tom nikdy neukáže na obrazovke.
enum ToolsWindowTests {
    /// Všetky riadky tabuľky s vymyslenými stavmi (dlhé cesty, chýbajúce a zastarané nástroje).
    static func sample(finished: Bool) -> [Dependencies.Tool] {
        Dependencies.baseTools().enumerated().map { index, real in
            var tool = Dependencies.Tool(name: real.name, purpose: real.purpose, found: "/opt/homebrew/bin/" + real.name, warning: nil,
                                         hint: real.hint.isEmpty ? "ollama pull translategemma:12b" : real.hint,
                                         path: "/opt/homebrew/bin/" + real.name, key: real.key)
            tool.toolID = real.toolID
            switch index % 5 {
            case 1:
                tool = Dependencies.Tool(name: tool.name, purpose: tool.purpose, found: nil, warning: nil, hint: tool.hint, key: tool.key)
                tool.toolID = real.toolID
            case 2:
                tool.custom = (nil, L("súbor neexistuje"))
                tool.toolID = real.toolID ?? "qpdf"
            case 3:
                let long = "/Users/anna/Documents/nástroje s veľmi dlhým názvom priečinka/ešte jeden dlhý priečinok/bin/" + real.name
                tool = Dependencies.Tool(name: tool.name, purpose: tool.purpose, found: long, warning: L("príliš stará verzia \("1.0") (treba \("2.0") alebo novšiu)"),
                                         hint: tool.hint, path: long, key: tool.key)
                tool.toolID = real.toolID
                tool.custom = (long, nil)
            default: break
            }
            if finished, tool.found != nil, ToolUpdates.spec(named: tool.name) != nil { tool.version = [3, 5, 2] }
            return tool
        }
    }

    private static func layout(_ controller: ToolsWindowController) {
        controller.window.contentView?.layoutSubtreeIfNeeded()
        controller.window.contentView?.layoutSubtreeIfNeeded()
    }

    private static func rows(_ controller: ToolsWindowController, _ tab: String) -> [ToolRowView] {
        controller.lists[tab]?.arrangedSubviews.compactMap { $0 as? ToolRowView } ?? []
    }

    private static func descendants(_ view: NSView) -> [NSView] { view.subviews + view.subviews.flatMap { descendants($0) } }

    static func run() -> Int32 {
        _ = NSApplication.shared
        var failed = 0
        func check(_ ok: Bool, _ what: String) {
            if !ok { failed += 1 }
            print(ok ? "ok  " : "FAIL", what)
        }
        let table = Features.content.helperTabs
        // Esc v dialógoch stlačí tlačidlo, ktoré nič nespustí, nie jednoducho posledné.
        let escape: [([String], Int?)] = [
            (["OK", L("Skontrolovať znova"), L("Funkcie a doplnky…")], 0), (["OK", L("Otvoriť stránku vydaní")], 0),
            ([L("Skúsiť znova"), L("Zavrieť"), L("Pomocné nástroje…")], 1), ([L("Otvoriť stránku vydania"), L("Neskôr"), L("Preskočiť túto verziu")], 1),
            ([L("Zrušiť"), L("Odstrániť")], 0), ([L("Zmeniť heslo"), L("Použiť aj tak")], 0), ([L("Ukončiť"), L("Nechať bežať")], 1),
            ([L("Počkať"), L("Zrušiť a ukončiť")], 0), ([L("Počkať"), L("Ukončiť aj tak")], 0), ([L("Vysunúť"), L("Nechať pripojený")], 1),
            ([L("Zrušiť prístup"), L("Nechať")], 1), ([L("Spustiť teraz"), L("Preskočiť")], nil), ([L("Hotovo")], 0)]
        for (titles, expected) in escape { check(AlertKeys.cancelIndex(titles) == expected, "Esc: \(titles.joined(separator: " / "))") }
        check(Dependencies.tab(of: "rsync") == "base" && Dependencies.tab(of: "tar") == "base" && Dependencies.tab(of: "7-Zip") == "base", "Základ: rsync, tar, 7-Zip")
        check(["LibreOffice", "Ghostscript", "qpdf", "tesseract"].allSatisfy { Dependencies.tab(of: $0) == "docs" }, "Dokumenty")
        check(["whisper.cpp", "ffmpeg", "MKVToolNix"].allSatisfy { Dependencies.tab(of: $0) == "media" }, "Zvuk a video")
        check(["Ollama", "model:translate", "rclone"].allSatisfy { Dependencies.tab(of: $0) == "net" }, "Preklad a cloud")
        check(Dependencies.tab(of: "nový-nástroj") == "base" && Dependencies.tab(of: "ffmpeg", table: [:]) == "base", "neznámy nástroj a chýbajúca tabuľka → prvá karta")
        check(!table.isEmpty && table.keys.allSatisfy { Dependencies.tabIDs.contains($0) }, "features.json pozná len existujúce karty")

        let unknown = Dependencies.Tool(name: "nový-nástroj", purpose: "x", found: nil, warning: nil, hint: "h")
        let pendingList = sample(finished: false) + [unknown]
        let finishedList = sample(finished: true) + [unknown]
        let all = finishedList.map { $0.id }

        for screen in [NSRect(x: 0, y: 0, width: 1280, height: 800), NSRect(x: 0, y: 0, width: 800, height: 560)] {
            let size = "\(Int(screen.width))×\(Int(screen.height))"
            let controller = ToolsWindowController(visible: screen)
            let first = controller.begin(pendingList)
            layout(controller)
            check(controller.finish(finishedList, generation: first), "\(size): výsledok poslednej obnovy sa prijme")
            layout(controller)
            check(screen.contains(controller.window.frame), "\(size): okno sa zmestí na obrazovku \(controller.window.frame)")
            var shown: [String] = []
            for tab in Dependencies.tabIDs {
                controller.select(tab)
                layout(controller)
                let list = controller.lists[tab]!
                let tabRows = rows(controller, tab)
                let expected = finishedList.filter { Dependencies.tab(of: $0.id) == tab }.map { $0.id }
                shown += tabRows.map { $0.toolID }
                check(tabRows.map { $0.toolID } == expected, "\(size) \(tab): po dvoch naplneniach práve jeden riadok na nástroj (\(tabRows.count)/\(expected.count))")
                check(list.subviews.count == list.arrangedSubviews.count && list.arrangedSubviews.count == max(0, expected.count * 2 - 1),
                      "\(size) \(tab): v zozname nezostali staré riadky")
                let frames = list.arrangedSubviews.map { $0.frame }.sorted { $0.minY < $1.minY }
                check(zip(frames, frames.dropFirst()).allSatisfy { $0.maxY <= $1.minY + 0.5 } && tabRows.allSatisfy { $0.frame.height > 20 },
                      "\(size) \(tab): riadky sa neprekrývajú")
                let wide = descendants(list).filter { $0 is NSTextField || $0 is NSButton }.filter {
                    let frame = $0.convert($0.bounds, to: list)
                    return frame.minX < 0 || frame.maxX > list.bounds.width + 0.5
                }
                check(wide.isEmpty, "\(size) \(tab): texty a tlačidlá sa zmestia na šírku")
                check(controller.scrolls[tab]!.contentView.bounds.origin.y == 0, "\(size) \(tab): otvorí sa na začiatku zoznamu")
                let problems = Dependencies.problems(finishedList.filter { Dependencies.tab(of: $0.id) == tab })
                let title = controller.tabView.tabViewItem(at: controller.tabView.indexOfTabViewItem(withIdentifier: tab)).label
                check(title == Dependencies.tabTitle(tab) + (problems > 0 ? " (\(problems))" : ""), "\(size) \(tab): počet v názve karty – \(title)")
            }
            check(shown.sorted() == all.sorted(), "\(size): všetky nástroje sú na niektorej karte, každý raz")
            let content = controller.window.contentView!
            for button in [controller.closeButton] {
                check(content.bounds.contains(button.frame) && button.frame.height > 0, "\(size): spodné tlačidlá sú viditeľné \(button.frame)")
            }
            check(controller.tabView.minimumSize.width <= controller.tabView.frame.width, "\(size): názvy kariet sa zmestia (\(Int(controller.tabView.minimumSize.width)))")
            check(controller.tabView.frame.height > 150, "\(size): zoznam má dosť miesta (\(Int(controller.tabView.frame.height)))")

            // Vybraná karta a posunutie prežijú obnovu.
            controller.select("base")
            layout(controller)
            let scroll = controller.scrolls["base"]!
            scroll.contentView.scroll(to: NSPoint(x: 0, y: 120))
            let second = controller.begin(pendingList)
            controller.finish(finishedList, generation: second)
            layout(controller)
            check(controller.selectedTab == "base" && abs(scroll.contentView.bounds.origin.y - 120) < 1, "\(size): karta a posunutie ostali (\(scroll.contentView.bounds.origin.y))")

            // Oneskorené výsledky.
            let older = controller.begin(pendingList)
            let newer = controller.begin(pendingList)
            check(!controller.finish([unknown], generation: older) && rows(controller, "base").count > 1, "\(size): výsledok staršej obnovy sa zahodí")
            let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: controller.window.windowNumber,
                                          context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
            _ = controller.window.performKeyEquivalent(with: escape)
            check(controller.closed, "\(size): Esc okno zavrie")
            check(!controller.finish(finishedList, generation: newer), "\(size): po zavretí sa výsledok ignoruje")
        }
        // Kláves Tab: tlačidlá riadkov vytvorených neskorším naplnením sú v slučke, na každej karte.
        let keys = ToolsWindowController(visible: NSRect(x: 0, y: 0, width: 1280, height: 800))
        func rowButtons(_ tab: String) -> [NSButton] { descendants(keys.lists[tab]!).compactMap { $0 as? NSButton } }
        func chain() -> Set<ObjectIdentifier> {
            var seen = Set<ObjectIdentifier>()
            var view: NSView? = keys.closeButton
            while let current = view, seen.insert(ObjectIdentifier(current)).inserted { view = current.nextKeyView }
            return seen
        }
        keys.finish(finishedList, generation: keys.begin(pendingList))
        keys.finish(finishedList, generation: keys.begin(pendingList))
        for tab in Dependencies.tabIDs {
            keys.select(tab)
            layout(keys)
            let loop = chain(), buttons = rowButtons(tab)
            check(!buttons.isEmpty && buttons.allSatisfy { loop.contains(ObjectIdentifier($0)) },
                  "Tab \(tab): všetky tlačidlá riadkov sú v slučke po obnove (\(buttons.filter { loop.contains(ObjectIdentifier($0)) }.count)/\(buttons.count))")
        }
        keys.select("base")
        layout(keys)
        if let target = rowButtons("base").last(where: { $0.identifier?.rawValue == "pick" }) {
            let row = sequence(first: target.superview, next: { $0?.superview }).compactMap { $0 as? ToolRowView }.first!.toolID
            check(keys.window.makeFirstResponder(target), "zameranie na tlačidle riadku")
            keys.finish(finishedList, generation: keys.begin(pendingList))
            let now = keys.window.firstResponder as? NSButton
            let nowRow = sequence(first: now?.superview, next: { $0?.superview }).compactMap { $0 as? ToolRowView }.first?.toolID
            check(now != nil && now !== target && now?.identifier?.rawValue == "pick" && nowRow == row,
                  "po obnove ostane zameranie na tlačidle toho istého nástroja")
        } else {
            check(false, "karta Základ má tlačidlo Vybrať cestu…")
        }

        // Otvorený výber súboru alebo otázka: nič iné sa nedá stlačiť a okno sa nezavrie, ani po obnove zoznamu.
        var done: (() -> Void)?
        keys.whileAsking { done = $0 }
        var second = false
        keys.whileAsking { _ in second = true }
        check(keys.asking && !second, "druhý výber súboru sa neotvorí")
        keys.finish(finishedList, generation: keys.begin(pendingList))
        check(!rowButtons("base").isEmpty && rowButtons("base").allSatisfy { !$0.isEnabled } && !keys.closeButton.isEnabled,
              "počas výberu sú tlačidlá vypnuté (aj po obnove)")
        keys.window.performClose(nil)
        _ = keys.window.performKeyEquivalent(with: NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: keys.window.windowNumber, context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!)
        check(!keys.closed && keys.windowShouldClose(keys.window) == false, "počas výberu sa okno nezavrie")
        done?()
        check(!keys.asking && keys.closeButton.isEnabled && rowButtons("base").allSatisfy { $0.isEnabled } && keys.windowShouldClose(keys.window),
              "po výbere sa tlačidlá zapnú")
        keys.window.close()

        let close = ToolsWindowController(visible: NSRect(x: 0, y: 0, width: 1280, height: 800))
        let commandW = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: close.window.windowNumber,
                                        context: nil, characters: "w", charactersIgnoringModifiers: "w", isARepeat: false, keyCode: 13)!
        _ = close.window.performKeyEquivalent(with: commandW)
        check(close.closed, "⌘W okno zavrie")
        check((close.window as? NSPanel)?.worksWhenModal == true && close.window.styleMask.contains(.resizable), "okno sa dá meniť a funguje popri modálnom")

        var rsync = Dependencies.Tool(name: "rsync", purpose: "", found: "3.5.2 – /opt/homebrew/bin/rsync", warning: nil, hint: "", path: "/opt/homebrew/bin/rsync")
        rsync.version = [3, 5, 2]
        check(Dependencies.detailLine(rsync, pending: false) == L("Verzia") + " 3.5.2 · /opt/homebrew/bin/rsync", "rsync: verzia len raz, s cestou na jednom riadku")
        var rclone = Dependencies.Tool(name: "rclone", purpose: "", found: "/opt/homebrew/bin/rclone · 1.68.2", warning: nil, hint: "", path: "/opt/homebrew/bin/rclone")
        rclone.version = [1, 68, 2]
        check(Dependencies.detailLine(rclone, pending: false) == L("Verzia") + " 1.68.2 · /opt/homebrew/bin/rclone", "rclone: verzia len raz")
        return failed == 0 ? 0 : 1
    }

    /// Obrázky okna: každá karta svetlo a tma, v bežnej veľkosti aj vysoká (celý zoznam).
    static func snapshots(to folder: String, real: Bool) {
        _ = NSApplication.shared
        let out = URL(fileURLWithPath: folder)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var list = sample(finished: true)
        if real {
            // Skutočný stav tohto počítača (len sa čítajú verzie).
            var done = false
            func wait() { while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }; done = false }
            TranslateController.shared.refresh(force: true) { _ in done = true }
            wait()
            CloudController.shared.refresh(force: true) { _ in done = true }
            wait()
            list = Dependencies.tools()
        }
        for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let controller = ToolsWindowController(visible: NSRect(x: 0, y: 0, width: 1440, height: 900))
            controller.window.appearance = NSAppearance(named: appearance)
            controller.render(list, pending: false)
            for (size, height) in [("window", CGFloat(640)), ("full", CGFloat(1500)), ("min", CGFloat(400))] {
                controller.window.setContentSize(NSSize(width: size == "min" ? 560 : 660, height: height))
                for tab in Dependencies.tabIDs {
                    controller.select(tab)
                    layout(controller)
                    guard let view = controller.window.contentView?.superview,
                          let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?
                        .write(to: out.appendingPathComponent("tools-\(Lang.current)-\(mode)-\(tab)-\(size).png"))
                }
            }
            controller.window.close()
        }
    }
}
#endif
