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

    static func ollamaURL(_ base: URL, _ path: String) -> URL {
        var parts = URLComponents(url: base, resolvingAgainstBaseURL: false) ?? URLComponents()
        parts.path = path
        parts.query = nil
        return parts.url ?? base
    }

    // Rovnaké pravidlá ako `assert_local` v jadre prekladu (rsc_translate.py): cloudové meno, vzdialený server, „stub“.
    static func isCloudName(_ name: String) -> Bool {
        name.lowercased().split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) }).contains("cloud")
    }

    private static func isRemoteEntry(_ entry: [String: Any]) -> Bool {
        let details = entry["details"] as? [String: Any] ?? [:]
        return ["remote_host", "remote_model"].contains { key in
            [entry[key], details[key]].contains { value in
                if let text = value as? String { return !text.isEmpty }
                if let number = value as? NSNumber { return number != 0 }
                return value != nil && !(value is NSNull)
            }
        }
    }

    /// Cloudový „model“ sa v zozname vedie ako samotný manifest: pár stoviek bajtov namiesto gigabajtov váh.
    private static func isRemoteTag(_ entry: [String: Any]) -> Bool {
        if isRemoteEntry(entry) { return true }
        guard let size = entry["size"] as? NSNumber, CFGetTypeID(size) != CFBooleanGetTypeID() else { return false }
        return size.int64Value > 0 && size.int64Value < 1_000_000
    }

    private static func tagEntries(_ data: Data?, _ response: URLResponse?) -> [[String: Any]]? {
        guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let models = json["models"] as? [Any] else { return nil }
        return models.compactMap { $0 as? [String: Any] }.filter { $0["name"] is String }
    }

    /// Mená z /api/tags, ktoré smie ponúknuť lokálne AI.
    static func localModelNames(_ data: Data) -> [String] {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        return ((json["models"] as? [Any]) ?? []).compactMap { $0 as? [String: Any] }.compactMap { entry in
            guard let name = entry["name"] as? String, !name.isEmpty, name.count <= 200, FileInfo.clean(name, limit: 200) == name,
                  !isCloudName(name), !isRemoteTag(entry) else { return nil }
            return name
        }.sorted()
    }

    /// Tesne pred odoslaním (lokálne AI): model musí bežať na tomto počítači. Čo sa nedá overiť, sa neodošle.
    /// Nedostupný server vráti pôvodnú chybu spojenia, aby ho `deliver` mohol spustiť. `completion` na hlavnom vlákne.
    private static func assertLocal(_ model: String, at base: URL, handle: AITask, completion: @escaping (Error?) -> Void) {
        let remote = Failure(message: L("Model \(model) beží mimo tohto počítača (cloud). Lokálne AI ho nepoužije a nič sa neodoslalo. Vyberte iný model v Nastaveniach → AI → AI v appke."))
        let unknown = Failure(message: L("Pri modeli \(model) sa nedá overiť, že beží na tomto počítači, preto sa nič neodoslalo. Skontrolujte v Nastaveniach → AI → AI v appke, či je stiahnutý."))
        if isCloudName(model) { return completion(remote) }
        func ask(_ request: URLRequest, _ done: @escaping (Data?, URLResponse?) -> Void) {
            handle.task = fetch(request) { data, response, error in
                DispatchQueue.main.async {
                    if handle.cancelled { return completion(URLError(.cancelled)) }
                    guard let error else { return done(data, response) }
                    let code = (error as? URLError)?.code
                    completion(code == .cannotConnectToHost || code == .cannotFindHost || code == .cancelled ? error : unknown)
                }
            }
        }
        var tags = URLRequest(url: ollamaURL(base, "/api/tags"))
        tags.timeoutInterval = 30
        ask(tags) { data, response in
            guard let entries = tagEntries(data, response) else { return completion(unknown) }
            // Ollama na veľkosti písmen v mene nehľadí. Model, ktorý v zozname nie je, sa nedá overiť.
            let wanted = fullModelName(model).lowercased()
            let matching = entries.filter { fullModelName($0["name"] as? String ?? "").lowercased() == wanted }
            if matching.isEmpty { return completion(unknown) }
            if matching.contains(where: isRemoteTag) { return completion(remote) }
            var show = URLRequest(url: ollamaURL(base, "/api/show"))
            show.httpMethod = "POST"
            show.timeoutInterval = 30
            show.setValue("application/json", forHTTPHeaderField: "Content-Type")
            show.httpBody = try? JSONSerialization.data(withJSONObject: ["model": model])
            ask(show) { data, response in
                guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                      let entry = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return completion(unknown) }
                completion(isRemoteEntry(entry) ? remote : nil)
            }
        }
    }

    /// `fetch`, pred ktorým sa pri lokálnom AI overí model.
    private static func perform(_ request: URLRequest, handle: AITask, verify: String?,
                                completion: @escaping (Data?, URLResponse?, Error?) -> Void) {
        guard let model = verify, let url = request.url else {
            handle.task = fetch(request, completion: completion)
            return
        }
        assertLocal(model, at: url, handle: handle) { error in
            if let error { return completion(nil, nil, error) }
            handle.task = fetch(request, completion: completion)
        }
    }

    static func emptyModelsText(_ provider: Provider) -> String {
        guard provider == .custom else { return L("Služba nevrátila žiadne modely.") }
        return isDefaultOllama(URL(string: customBase))
            ? L("Ollama nemá stiahnutý žiadny model. Stiahnite ho v Nastaveniach → AI → AI v appke (alebo v Termináli príkazom ollama pull gemma4:12b) a dajte znova Načítať zoznam.")
            : L("Server nevrátil žiadny model. Stiahnite alebo zapnite v ňom model a dajte znova Načítať zoznam.")
    }

    /// Ako `fetch`, ale pre vlastný server: nedostupný server dostane zrozumiteľnú správu a predvolená Ollama sa spustí.
    /// Volá sa na hlavnom vlákne; `completion` môže prísť na ktoromkoľvek. `starting(true/false)` chodí na hlavnom.
    static func deliver(_ request: URLRequest, provider: Provider, handle: AITask, starting: ((Bool) -> Void)?,
                        verify: String? = nil, completion: @escaping (Data?, URLResponse?, Error?) -> Void) {
        guard provider == .custom else {
            handle.task = fetch(request, completion: completion)
            return
        }
        let local = isDefaultOllama(request.url)
        // Ollama spustená appkou po uvoľnení o chvíľu skončí: kým beží táto požiadavka, treba ju držať.
        if local, Translate.autoOllama, OllamaKeeper.shared.state != .idle {
            withOllama(request, handle: handle, starting: starting, verify: verify, completion: completion)
            return
        }
        perform(request, handle: handle, verify: verify) { data, response, error in
            let code = (error as? URLError)?.code
            guard code == .cannotConnectToHost || code == .cannotFindHost else { return completion(data, response, error) }
            DispatchQueue.main.async {
                if handle.cancelled { return completion(nil, nil, URLError(.cancelled)) }
                if local { return withOllama(request, handle: handle, starting: starting, verify: verify, completion: completion) }
                let address = request.url.map { "\($0.host ?? "")\($0.port.map { ":\($0)" } ?? "")" } ?? customBase
                completion(nil, nil, Failure(message: L("Na adrese \(address) nikto neodpovedá. Spustite server na tejto adrese (napr. v LM Studio „Local Server“) a skúste znova.")))
            }
        }
    }

    private static func withOllama(_ request: URLRequest, handle: AITask, starting: ((Bool) -> Void)?, verify: String?,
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
            perform(again, handle: handle, verify: verify) { data, response, error in
                DispatchQueue.main.async { keeper.release() }
                completion(data, response, error)
            }
        }
    }
}
#endif
