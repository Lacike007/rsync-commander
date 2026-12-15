// Len macOS: dialógy pred prenosom server → server.
#if canImport(AppKit)
import AppKit

/// Pred prenosom zo servera A na server B: kontrola dvojice na pozadí, potom podľa výsledku
/// spustenie, ponuka nastaviť prístup A → B, prenos cez tento Mac, alebo odmietnutie s dôvodom.
enum PairFlow {
    /// Prenos zo servera na iný server (všetky zdroje na jednom serveri, cieľ na inom)?
    static func isPair(_ options: JobOptions) -> Bool {
        if case .pair = RemotePair.layout(options) { return true }
        return false
    }

    /// Dôvod, prečo sa prenos medzi servermi spustiť nedá (zdroje z viacerých serverov, pomlčka…), alebo nil.
    static func refusal(_ options: JobOptions) -> String? {
        if case .invalid(let message) = RemotePair.layout(options) { return message }
        return nil
    }

    /// Skontroluje dvojicu a zavolá `start` s voľbami, ktoré sa majú spustiť (prípadne s `viaMac`).
    /// `status` dostáva krátky text pre stavový riadok (prázdny = hotovo).
    static func run(_ options: JobOptions, window: NSWindow, status: @escaping (String) -> Void,
                    start: @escaping (JobOptions) -> Void) {
        if options.viaMac == true { start(options); return }
        if let message = refusal(options) {
            warn(window, L("Prenos medzi servermi sa nedá spustiť"), message)
            return
        }
        guard case .pair(let sources, let destination) = RemotePair.layout(options), let source = sources.first else {
            start(options)
            return
        }
        let a = source.host, b = destination.host
        status(L("Kontrolujem spojenie servera \(a) so serverom \(b)…"))
        DispatchQueue.global(qos: .userInitiated).async {
            let check = RemotePair.check(source, destination)
            DispatchQueue.main.async {
                status("")
                decide(check, options: options, a: source, b: destination, window: window, status: status, start: start)
            }
        }
    }

    private static func decide(_ check: RemotePair.Check, options: JobOptions, a: RemoteLocation, b: RemoteLocation,
                               window: NSWindow, status: @escaping (String) -> Void, start: @escaping (JobOptions) -> Void) {
        var relayed = options
        relayed.viaMac = true
        switch check.result {
        case .ok:
            start(options)
        case .sameHost:
            warn(window, L("Prenos medzi servermi sa nedá spustiť"), check.detail)
        case .auth:
            let name = RemotePair.displayKeyName(a.host, b.host)
            let alert = NSAlert()
            alert.messageText = L("Server \(a.host) sa na server \(b.host) neprihlási")
            alert.informativeText = L("Priamy prenos potrebuje, aby sa server \(a.host) vedel prihlásiť na \(b.host).\n\nNastaviť prístup: na serveri \(a.host) sa vytvorí kľúč ~/.ssh/\(name) bez hesla a jeho verejná časť sa pridá na server \(b.host) do ~/.ssh/authorized_keys. Pozor: kto ovládne server \(a.host) alebo získa tento kľúč, dostane sa ním aj k vášmu účtu na serveri \(b.host). Zrušiť sa to dá v menu Panel → Zrušiť prístup medzi servermi.\n\nPrenos cez tento Mac nič nenastavuje, ale dáta idú dvakrát cez túto sieť.")
                + (check.detail.isEmpty ? "" : "\n\n" + check.detail)
            alert.addButton(withTitle: L("Nastaviť prístup"))
            alert.addButton(withTitle: L("Preniesť cez tento Mac"))
            alert.addButton(withTitle: L("Zrušiť"))
            alert.beginKeyedSheet(for: window) { response in
                switch response {
                case .alertFirstButtonReturn:
                    status(L("Nastavujem prístup zo servera \(a.host) na server \(b.host)…"))
                    DispatchQueue.global(qos: .userInitiated).async {
                        let after = RemotePair.setup(a, b)
                        DispatchQueue.main.async {
                            status("")
                            if after.result == .ok { start(options); return }
                            offerRelay(L("Prístup sa nepodarilo nastaviť"), after.detail, relayed: relayed, window: window, start: start)
                        }
                    }
                case .alertSecondButtonReturn:
                    start(relayed)
                default:
                    break
                }
            }
        case .hostKey:
            offerRelay(L("Kľúč servera \(b.host) nesedí"), check.detail + "\n\n" + L("Priamy prenos sa preto nespustí. Prenos cez tento Mac je bezpečný – tento Mac overí server \(b.host) sám."),
                       relayed: relayed, window: window, start: start)
        case .unreachable, .proxy, .noRsync:
            offerRelay(L("Priamy prenos medzi servermi nejde"), check.detail, relayed: relayed, window: window, start: start)
        }
    }

    private static func offerRelay(_ title: String, _ text: String, relayed: JobOptions, window: NSWindow,
                                   start: @escaping (JobOptions) -> Void) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text + "\n\n" + L("Dá sa preniesť cez tento Mac: najprv sa stiahne do dočasného priečinka, potom sa nahrá na cieľový server a dočasná kópia sa zmaže.")
        alert.addButton(withTitle: L("Preniesť cez tento Mac"))
        alert.addButton(withTitle: L("Zrušiť"))
        alert.beginKeyedSheet(for: window) { response in
            if response == .alertFirstButtonReturn { start(relayed) }
        }
    }

    /// Server → Zrušiť prístup medzi servermi: odstráni kľúč, ktorý nastavil prenos zo servera A na server B.
    static func forget(a: String, b: String, window: NSWindow, status: @escaping (String) -> Void) {
        let name = RemotePair.displayKeyName(a, b)
        let alert = NSAlert()
        alert.messageText = L("Zrušiť prístup zo servera \(a) na server \(b)?")
        alert.informativeText = L("Zo servera \(b) sa odstráni riadok kľúča „rsync-commander“ v ~/.ssh/authorized_keys a na serveri \(a) sa zmaže kľúč ~/.ssh/\(name). Iné kľúče ostanú. Priamy prenos potom bude znova treba nastaviť.")
        alert.addButton(withTitle: L("Zrušiť prístup"))
        alert.addButton(withTitle: L("Nechať"))
        alert.beginKeyedSheet(for: window) { response in
            guard response == .alertFirstButtonReturn else { return }
            status(L("Ruším prístup zo servera \(a) na server \(b)…"))
            DispatchQueue.global(qos: .userInitiated).async {
                let result = RemotePair.forget(a, b)
                let problems = result.problems
                DispatchQueue.main.async {
                    status(problems.isEmpty && !result.nothingFound ? L("Prístup zo servera \(a) na server \(b) je zrušený.") : "")
                    if !problems.isEmpty {
                        warn(window, L("Prístup sa nepodarilo celkom zrušiť"), problems.joined(separator: "\n\n"))
                    } else if result.nothingFound {
                        warn(window, L("Nič sa nenašlo"), L("Pre dvojicu \(a) → \(b) sa nenašiel žiadny kľúč ani riadok v authorized_keys, nič sa neodstránilo. Skontrolujte, či sú servery zadané rovnako ako pri nastavení prístupu (A je zdroj, B cieľ)."))
                    }
                }
            }
        }
    }

    private static func warn(_ window: NSWindow, _ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        alert.beginKeyedSheet(for: window)
    }
}
#endif
