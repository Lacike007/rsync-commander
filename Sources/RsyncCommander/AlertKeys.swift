// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Ovládanie dialógov klávesnicou bez toho, aby musel byť v systéme zapnutý „Pohyb klávesnicou“:
/// šípky a Tab presúvajú zvýraznené (predvolené) tlačidlo, Enter ho stlačí, Esc zruší.
final class AlertKeys {
    private var monitor: Any?
    private weak var window: NSWindow?
    private let current: () -> [NSButton]
    private var buttons: [NSButton] { current() }

    private init(window: NSWindow, buttons: @escaping () -> [NSButton]) {
        self.window = window
        current = buttons
    }

    static func attach(to alert: NSAlert) {
        attach(window: alert.window, buttons: alert.buttons)
    }

    /// Aj pre vlastné okná s radom tlačidiel.
    static func attach(window: NSWindow, buttons: [NSButton]) {
        guard !buttons.isEmpty else { return }
        attach(window: window) { buttons }
    }

    /// Okno s kartami: tlačidlá sa berú vždy z práve zobrazenej karty.
    static func attach(window: NSWindow, current: @escaping () -> [NSButton]) {
        let keys = AlertKeys(window: window, buttons: current)
        // Sledovanie drží samo seba, kým dialóg nezmizne.
        keys.monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            keys.handle(event) ? nil : event
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }

    private var cancelButton: NSButton? {
        let all = buttons
        return Self.cancelIndex(all.map(\.title)).map { all[$0] }
    }

    /// Ktoré tlačidlo znamená Esc: vždy to, ktoré nič nespustí ani nepreruší (Zrušiť, Počkať, Zavrieť, OK, Nechať bežať…). Keď také
    /// medzi viacerými nie je, Esc neurobí nič: nikdy sa nehádže podľa poradia („Počkať / Zrušiť a ukončiť“ by zrušilo prácu).
    static func cancelIndex(_ titles: [String]) -> Int? {
        for safe in [L("Zrušiť"), "Cancel", L("Zavrieť"), "OK", L("Neskôr"), L("Zmeniť heslo"), L("Počkať"), L("Nechať bežať"),
                     L("Nechať"), L("Nechať pripojený"), L("Nechať bežať na pozadí")] {
            if let index = titles.firstIndex(of: safe) { return index }
        }
        return titles.count == 1 ? 0 : nil
    }

    private func handle(_ event: NSEvent) -> Bool {
        guard let window, window.isVisible else {
            stop()
            return false
        }
        guard event.window === window else { return false }
        let typing = window.firstResponder is NSText
        let inTable = window.firstResponder is NSTableView   // v zozname patria šípky zoznamu
        switch event.keyCode {
        case 53: // Esc
            guard let cancelButton else { return false }
            cancelButton.performClick(nil)
            return true
        case 48: // Tab – v dialógu s textovým poľom ostáva na prechod medzi poľami
            guard !typing else { return false }
            move(event.modifierFlags.contains(.shift) ? -1 : 1, vertical: nil)
            return true
        case 123, 124: // ← →
            guard !typing, !inTable else { return false }
            move(event.keyCode == 124 ? 1 : -1, vertical: false)
            return true
        case 125, 126: // ↓ ↑
            guard !typing, !inTable else { return false }
            move(event.keyCode == 125 ? 1 : -1, vertical: true)
            return true
        default:
            return false
        }
    }

    /// Presunie predvolené tlačidlo o jedno v smere, ako sú tlačidlá na obrazovke.
    private func move(_ step: Int, vertical: Bool?) {
        guard buttons.count > 1 else { return }
        let frames = buttons.map { $0.convert($0.bounds, to: nil) }
        let stacked = Set(frames.map { Int($0.midY / 4) }).count > 1
        // Poradie na obrazovke: vedľa seba zľava doprava, pod sebou zhora nadol.
        let order = buttons.indices.sorted {
            stacked ? frames[$0].midY > frames[$1].midY : frames[$0].midX < frames[$1].midX
        }
        _ = vertical // šípky v „nesprávnej“ osi sa správajú rovnako ako v správnej
        let current = order.firstIndex { buttons[$0].keyEquivalent == "\r" } ?? 0
        let next = order[(current + step + order.count) % order.count]
        for (index, button) in buttons.enumerated() {
            button.keyEquivalent = index == next ? "\r" : ""
        }
    }
}

/// Okno otvorené priamo z bloku `DispatchQueue.main` drží celý hlavný rad: kým je otvorené, nepríde doň žiadna ďalšia odpoveď
/// jadra ani časovač z toho radu. Blok sa preto spustí až z hlavnej slučky, keď sa rad uvoľní.
enum ModalLater {
    static func run(_ block: @escaping () -> Void) {
        RunLoop.main.perform(inModes: [.common], block: block)
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }
}

/// Čo je práve na obrazovke (v teste sa nahradí).
enum ModalState {
    static var modalWindow: () -> NSWindow? = { NSApp.modalWindow }
    static var sheetOpen: () -> Bool = { NSApp.windows.contains { $0.isVisible && $0.attachedSheet != nil } }
    static var visible: (NSWindow) -> Bool = { $0.isVisible }
    static var stopModal: (NSApplication.ModalResponse) -> Void = { NSApp.stopModal(withCode: $0) }
    /// Je otvorené modálne okno alebo list, ktorý čaká na odpoveď.
    static var blocked: Bool { modalWindow() != nil || sheetOpen() }
}

/// Skúša svoje čakajúce veci pred každým zaspaním hlavnej slučky (aj v modálnom režime), kým sa nepodaria.
/// Žiadny časovač: po zatvorení okna sa slučka aj tak prebudí. Keď nič nečaká, pozorovateľ sa odstráni.
enum WhenFree {
    private static var waiting: [() -> Bool] = []
    private static var observer: CFRunLoopObserver?

    /// `attempt` vráti true, keď je hotovo. Volá sa z hlavného vlákna.
    static func add(_ attempt: @escaping () -> Bool) {
        waiting.append(attempt)
        guard observer == nil else { return }
        observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, 0) { _, _ in
            let current = waiting
            waiting = []
            waiting = current.filter { !$0() } + waiting
            if waiting.isEmpty, let active = observer {
                CFRunLoopObserverInvalidate(active)
                observer = nil
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
}

/// `stopModal` zo zvneska (odpoveď na pozadí, ukončenie appky) zavrie vždy len to okno, ktorému patrí. Holé
/// `NSApp.stopModal` by ukončilo najvrchnejšie okno – napríklad otázku prenosu otvorenú nad ním, ktorú by tým
/// „zodpovedalo“ prvým tlačidlom. Kým je navrchu iné okno, počká sa; keď okno medzitým zaniklo, nič sa nestane.
enum ModalStop {
    static func stop(_ window: NSWindow, code: NSApplication.ModalResponse = .stop) {
        let attempt: () -> Bool = {
            if ModalState.modalWindow() === window {
                ModalState.stopModal(code)
                return true
            }
            return !ModalState.visible(window)
        }
        if !attempt() { WhenFree.add(attempt) }
    }
}

/// Otázky a hlásenia, ktoré prichádzajú samy (výsledok prenosu, prepísanie, nová verzia).
/// Okno otvorené priamo z bloku hlavnej fronty by ju celú zastavilo – ostatné prenosy by neukazovali priebeh a
/// nespustili by ďalšiu fázu, kým ho niekto nezavrie. Preto idú cez `ModalLater` (slučka udalostí) a po jednom:
/// ďalšie sa otvorí až po zatvorení predošlého, v poradí, v akom prišli, a žiadne sa nestratí. Nad cudzím
/// modálnym oknom alebo listom sa neotvoria – počkajú, kým sa zavrie.
/// Volá sa z hlavného vlákna.
enum ModalQueue {
    private static var waiting: [(block: () -> Void, onWait: (() -> Void)?)] = []
    private static var busy = false

    /// `onWait`: zavolá sa (najviac raz), keď sa otázka nedá ukázať hneď.
    static func run(onWait: (() -> Void)? = nil, _ block: @escaping () -> Void) {
        var note = onWait
        if busy || ModalState.blocked {
            note?()
            note = nil
        }
        waiting.append((block, note))
        next()
    }

    private static func next() {
        guard !busy, !waiting.isEmpty else { return }
        busy = true
        ModalLater.run(present)
    }

    private static func present() {
        if ModalState.blocked {
            waiting[0].onWait?()
            waiting[0].onWait = nil
            WhenFree.add {
                if ModalState.blocked { return false }
                ModalLater.run(present)
                return true
            }
            return
        }
        waiting.removeFirst().block()
        busy = false
        next()
    }
}

extension NSAlert {
    /// Poistka: prvok vložený do okna bez rozmeru (len s obmedzeniami) by NSAlert vykreslil s nulovou výškou, teda neviditeľný.
    func sizeAccessory() {
        guard let view = accessoryView, view.frame.width < 1 || view.frame.height < 1 else { return }
        view.setFrameSize(view.fittingSize)
    }

    /// `runModal()` s ovládaním klávesnicou.
    func runKeyed() -> NSApplication.ModalResponse {
        sizeAccessory()
        AlertKeys.attach(to: self)
        return runModal()
    }

    /// `beginSheetModal(for:)` s ovládaním klávesnicou.
    func beginKeyedSheet(for window: NSWindow, completionHandler: ((NSApplication.ModalResponse) -> Void)? = nil) {
        sizeAccessory()
        AlertKeys.attach(to: self)
        beginSheetModal(for: window, completionHandler: completionHandler)
    }
}
#endif
