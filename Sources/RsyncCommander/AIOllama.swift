#if canImport(AppKit)
import Foundation

/// Požiadavka AI, ktorú sa dá zrušiť aj počas spúšťania Ollamy (vtedy ešte žiadna sieťová úloha nebeží).
final class AITask {
    var task: URLSessionDataTask?
    var onCancel: (() -> Void)?
    private(set) var cancelled = false

    func cancel() {
        cancelled = true
        task?.cancel()
        let pending = onCancel
        onCancel = nil
        pending?()
    }
}

/// Vlastný server na tomto počítači: keď je to Ollama na predvolenej adrese a nebeží, spustí sa rovnako ako pri preklade
/// (`OllamaKeeper` → jadro prekladu), a po odpovedi sa uvoľní – zastaví sa len tá, ktorú spustila appka.
/// Spúšťa sa výhradne pri požiadavke (Načítať zoznam, Vyskúšať, odoslanie), nikdy len otvorením okna.
extension AIAPI {
    /// Len pre testy: iný port a iná odpoveď na „je Ollama nainštalovaná?“.
    static var ollamaPort = 11434
    static var ollamaInstalled: () -> Bool = { OllamaInstall.isInstalled }

    static func isDefaultOllama(_ url: URL?) -> Bool {
        guard let url, url.scheme?.lowercased() == "http", url.port == ollamaPort, let host = url.host?.lowercased() else { return false }
        return ["localhost", "127.0.0.1", "::1"].contains(host)
    }

    static func emptyModelsText(_ provider: Provider) -> String {
        guard provider == .custom else { return L("Služba nevrátila žiadne modely.") }
        return isDefaultOllama(URL(string: customBase))
            ? L("Ollama nemá stiahnutý žiadny model. Stiahnite ho v Termináli príkazom ollama pull gemma3 alebo v Nastaveniach → Preklad a dajte znova Načítať zoznam.")
            : L("Server nevrátil žiadny model. Stiahnite alebo zapnite v ňom model a dajte znova Načítať zoznam.")
    }

    /// Ako `fetch`, ale pre vlastný server: nedostupný server dostane zrozumiteľnú správu a predvolená Ollama sa spustí.
    /// Volá sa na hlavnom vlákne; `completion` môže prísť na ktoromkoľvek. `starting(true/false)` chodí na hlavnom.
    static func deliver(_ request: URLRequest, provider: Provider, handle: AITask, starting: ((Bool) -> Void)?,
                        completion: @escaping (Data?, URLResponse?, Error?) -> Void) {
        guard provider == .custom else {
            handle.task = fetch(request, completion: completion)
            return
        }
        let local = isDefaultOllama(request.url)
        // Ollama spustená appkou po uvoľnení o chvíľu skončí: kým beží táto požiadavka, treba ju držať.
        if local, Translate.autoOllama, OllamaKeeper.shared.state != .idle {
            withOllama(request, handle: handle, starting: starting, completion: completion)
            return
        }
        handle.task = fetch(request) { data, response, error in
            let code = (error as? URLError)?.code
            guard code == .cannotConnectToHost || code == .cannotFindHost else { return completion(data, response, error) }
            DispatchQueue.main.async {
                if handle.cancelled { return completion(nil, nil, URLError(.cancelled)) }
                if local { return withOllama(request, handle: handle, starting: starting, completion: completion) }
                let address = request.url.map { "\($0.host ?? "")\($0.port.map { ":\($0)" } ?? "")" } ?? customBase
                completion(nil, nil, Failure(message: L("Na adrese \(address) nikto neodpovedá. Spustite server na tejto adrese (napr. v LM Studio „Local Server“) a skúste znova.")))
            }
        }
    }

    private static func withOllama(_ request: URLRequest, handle: AITask, starting: ((Bool) -> Void)?,
                                   completion: @escaping (Data?, URLResponse?, Error?) -> Void) {
        guard ollamaInstalled() else {
            return completion(nil, nil, Failure(message: L("Ollama nie je na tomto počítači nainštalovaná. Stiahnete ju zo stránky \(OllamaInstall.page) a potom to skúste znova.")))
        }
        guard Translate.autoOllama else {
            return completion(nil, nil, Failure(message: L("Ollama nebeží a jej automatické spúšťanie je vypnuté (Nastavenia → Preklad). Spustite ju a skúste znova.")))
        }
        let keeper = OllamaKeeper.shared
        let shows = keeper.state != .ours && keeper.state != .external
        if shows { starting?(true) }
        var stopped = false
        handle.onCancel = {
            stopped = true
            completion(nil, nil, URLError(.cancelled))
        }
        keeper.acquire { ok, message in
            if stopped {
                if ok { keeper.release() }
                return
            }
            handle.onCancel = nil
            if shows { starting?(false) }
            guard ok else { return completion(nil, nil, Failure(message: message)) }
            var again = request
            // Appka spúšťa Ollamu na 127.0.0.1 (adresa [::1] by ju nenašla).
            if let url = request.url, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                parts.host = "127.0.0.1"
                again.url = parts.url ?? url
            }
            handle.task = fetch(again) { data, response, error in
                DispatchQueue.main.async { keeper.release() }
                completion(data, response, error)
            }
        }
    }
}
#endif
