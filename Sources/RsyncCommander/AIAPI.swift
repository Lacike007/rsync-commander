#if canImport(AppKit)
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// AI priamo v appke cez vlastný API kľúč (Claude, OpenAI, Gemini alebo vlastný server s rozhraním ako OpenAI,
/// napr. Ollama či LM Studio na tomto počítači). Predvolene vypnuté; kľúč je v Kľúčenke. Appka pred odoslaním
/// vždy ukáže, čo a kam sa odošle. To isté robí okno pre Linux a Windows (AIAPI v linux/rsync_commander.py).
enum AIAPI {
    enum Provider: String, CaseIterable {
        case anthropic, openai, gemini, custom

        var title: String {
            switch self {
            case .anthropic: return "Claude (Anthropic)"
            case .openai: return "OpenAI"
            case .gemini: return "Gemini (Google)"
            case .custom: return (AIAPI.ownServer ? Entry.own : Entry.local).title
            }
        }

        /// Krátky názov do okien („Odoslať do …“).
        var short: String {
            switch self {
            case .anthropic: return "Claude"
            case .openai: return "OpenAI"
            case .gemini: return "Gemini"
            case .custom: return AIAPI.customHost ?? L("vlastný server")
            }
        }

        var defaultModel: String {
            switch self {
            case .anthropic: return "claude-opus-5-5"
            default: return ""
            }
        }

        /// Kde sa kľúč získa.
        var keyPage: String {
            switch self {
            case .anthropic: return "https://platform.claude.com/settings/keys"
            case .openai: return "https://platform.openai.com/api-keys"
            case .gemini: return "https://aistudio.google.com/apikey"
            case .custom: return "https://ollama.com/download"
            }
        }

        /// Vlastný server kľúč nepotrebuje (Ollama), ostatné áno.
        var needsKey: Bool { self != .custom }
        var readsPDF: Bool { self != .custom }
    }

    // MARK: Nastavenia (rovnaké kľúče ako v okne pre Linux a Windows)

    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "aiApiEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "aiApiEnabled") }
    }

    static var provider: Provider {
        get { Provider(rawValue: UserDefaults.standard.string(forKey: "aiApiProvider") ?? "") ?? .anthropic }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "aiApiProvider") }
    }

    static func model(_ provider: Provider) -> String {
        let saved = UserDefaults.standard.string(forKey: "aiApiModel.\(provider.rawValue)")?.trimmingCharacters(in: .whitespaces) ?? ""
        return saved.isEmpty ? provider.defaultModel : saved
    }

    static func setModel(_ model: String, for provider: Provider) {
        UserDefaults.standard.set(model.trimmingCharacters(in: .whitespaces), forKey: "aiApiModel.\(provider.rawValue)")
    }

    /// Adresa vlastného servera s rozhraním ako OpenAI, napr. http://localhost:11434/v1 (Ollama).
    static var customBase: String {
        get {
            // Vymazané pole znamená predvolenú adresu (tú ukazuje aj nápoveď v poli).
            let stored = UserDefaults.standard.string(forKey: "aiApiBaseURL") ?? ""
            return stored.isEmpty ? "http://localhost:11434/v1" : stored
        }
        set { UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "aiApiBaseURL") }
    }

    static var customHost: String? { URL(string: customBase)?.host }

    /// Adresa, na ktorú idú požiadavky „custom“. Lokálne AI má vždy túto pevnú (pole adresy je skryté, takže uložená
    /// adresa bez /v1 by sa nedala opraviť).
    static var requestBase: String { ownServer ? customBase : "http://127.0.0.1:\(ollamaPort)/v1" }

    /// Kam by sa práve teraz odosielalo (služba, voľba, adresa) – na porovnanie s tým, čo používateľ potvrdil.
    static var destination: String {
        let p = provider
        return p == .custom ? "\(entry.rawValue)|\(requestBase)" : p.rawValue
    }

    // MARK: Položky zoznamu „Služba“: lokálne AI a vlastný server sú obe `custom` (uložené voľby a požiadavky sa nemenia)

    enum Entry: String, CaseIterable {
        case anthropic, openai, gemini, local, own

        var provider: Provider { Provider(rawValue: rawValue) ?? .custom }

        var title: String {
            switch self {
            case .local: return L("Lokálne AI na tomto počítači (Ollama)")
            case .own: return L("Vlastný server (LM Studio a iné)")
            default: return provider.title
            }
        }
    }

    /// Vlastný server, nie lokálne AI: vybraný výslovne (aj s predvolenou adresou), alebo adresa nie je predvolená Ollama.
    static var ownServer: Bool {
        UserDefaults.standard.bool(forKey: "aiApiOwnServer") || !isDefaultOllama(URL(string: customBase))
    }

    static var entry: Entry {
        let p = provider
        return p != .custom ? Entry(rawValue: p.rawValue) ?? .anthropic : ownServer ? .own : .local
    }

    /// Prepnutie služby. Adresa a model vlastného servera aj lokálny model sa pri prepnutí odložia a pri návrate obnovia.
    static func select(_ entry: Entry) {
        let defaults = UserDefaults.standard, wasOwn = ownServer
        provider = entry.provider
        guard entry.provider == .custom else { return }
        let saved = { (key: String) in defaults.string(forKey: key) ?? "" }
        if entry == .local, wasOwn {
            defaults.set(saved("aiApiBaseURL"), forKey: "aiApiOwnBaseURL")
            defaults.set(model(.custom), forKey: "aiApiOwnModel")
            if !isDefaultOllama(URL(string: customBase)) { customBase = "" }
            setModel(saved("aiApiLocalModel"), for: .custom)
        } else if entry == .own, !wasOwn {
            defaults.set(model(.custom), forKey: "aiApiLocalModel")
            if !saved("aiApiOwnBaseURL").isEmpty { customBase = saved("aiApiOwnBaseURL") }
            setModel(saved("aiApiOwnModel"), for: .custom)   // aj prázdny: lokálny model sa vlastnému serveru nepodstrčí
        }
        defaults.set(entry == .own, forKey: "aiApiOwnServer")
    }

    /// Ollama model bez značky vedie ako „:latest“ – tak je aj v zozname nainštalovaných.
    static func fullModelName(_ typed: String) -> String {
        let name = ModelDownloads.stripLibrary(typed)
        return (name.split(separator: "/", omittingEmptySubsequences: false).last?.contains(":") ?? false) ? name : name + ":latest"
    }

    /// Stiahnutý model sa stane lokálnym modelom, ak žiadny vybraný nie je alebo vybraný už nainštalovaný nie je
    /// (`installed` = zoznam zo stavu po stiahnutí). Vráti true, keď sa vybral.
    @discardableResult
    static func adoptLocalModel(_ name: String, installed: [String] = []) -> Bool {
        // Ollama veľkosť písmen v menách nerozlišuje; ukladá sa zápis zo zoznamu nainštalovaných.
        let key = { (value: String) in fullModelName(value).lowercased() }
        let own = ownServer, wanted = key(name)
        let current = own ? UserDefaults.standard.string(forKey: "aiApiLocalModel") ?? "" : model(.custom)
        let names = Dictionary(installed.map { (key($0), $0) }, uniquingKeysWith: { first, _ in first })
        // Zoznamu sa verí, len keď v ňom stiahnutý model je.
        guard current.isEmpty || key(current) == wanted || (names[wanted] != nil && names[key(current)] == nil) else { return false }
        let full = names[wanted] ?? fullModelName(name)
        if own { UserDefaults.standard.set(full, forKey: "aiApiLocalModel") } else { setModel(full, for: .custom) }
        return true
    }

    /// Po zmazaní: model, ktorý už v počítači nie je, neostane vybraný pre lokálne AI.
    static func forgetLocalModel(_ name: String) {
        let key = { (value: String) in fullModelName(value).lowercased() }
        let full = key(name)
        if let saved = UserDefaults.standard.string(forKey: "aiApiLocalModel"), !saved.isEmpty, key(saved) == full {
            UserDefaults.standard.removeObject(forKey: "aiApiLocalModel")
        }
        if !ownServer, !model(.custom).isEmpty, key(model(.custom)) == full { setModel("", for: .custom) }
    }

    /// Doterajší používateľ s vlastnou adresou (ešte bez príznaku): vymazaním či prepísaním adresy sa nesmie stať „lokálnym AI“.
    static func rememberOwnServer() {
        if !isDefaultOllama(URL(string: customBase)) { UserDefaults.standard.set(true, forKey: "aiApiOwnServer") }
    }

    static func keyAccount(_ provider: Provider) -> String { "ai-api:\(provider.rawValue)" }
    /// Lokálne AI kľúč vlastného servera nečíta ani neposiela.
    static func key(_ provider: Provider) -> String? { provider == .custom && !ownServer ? nil : Keychain.get(keyAccount(provider)) }
    static func hasKey(_ provider: Provider) -> Bool { Keychain.exists(keyAccount(provider)) }

    /// Je AI cez API pripravená (zapnutá, s kľúčom a modelom)?
    static var ready: Bool {
        let p = provider
        return enabled && !model(p).isEmpty && (!p.needsKey || hasKey(p))
    }

    /// Adresa vlastného servera je v poriadku: https kamkoľvek, http len na tento počítač alebo do miestnej siete.
    static func baseAllowed(_ text: String) -> Bool {
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), let host = url.host?.lowercased() else { return false }
        if scheme == "https" { return true }
        guard scheme == "http" else { return false }
        // Meno počítača v miestnej sieti (jedno slovo + .local) alebo IP adresa zapísaná číslami – nie meno,
        // ktoré sa len začína ako IP (127.evil.com, 10.0.0.1.nip.io).
        if host == "localhost" || host == "::1" { return true }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        if labels.count == 2, labels[1] == "local", !labels[0].isEmpty { return true }
        var address = in_addr()
        guard labels.count == 4, labels.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              inet_pton(AF_INET, host, &address) == 1 else { return false }
        let parts = labels.compactMap { Int($0) }
        return parts[0] == 127 || parts[0] == 10 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1]))
    }

    /// Kam sa odosiela (len server, do okien).
    static func endpointHost(_ provider: Provider) -> String {
        switch provider {
        case .anthropic: return "api.anthropic.com"
        case .openai: return "api.openai.com"
        case .gemini: return "generativelanguage.googleapis.com"
        case .custom: return customHost ?? customBase
        }
    }

    // MARK: Prílohy

    enum Content {
        case text(String)
        case image(Data)      // JPEG, zmenšený
        case pdf(Data)
        case skipped(String)  // dôvod
    }

    struct Attachment {
        let path: String
        let content: Content
        var name: String { (path as NSString).lastPathComponent }
        var sent: Bool { if case .skipped = content { return false } else { return true } }
        var bytes: Int {
            switch content {
            case .text(let text): return text.utf8.count
            case .image(let data), .pdf(let data): return data.count
            case .skipped: return 0
            }
        }
    }

    static let textLimit = 200_000
    static let pdfLimit = 20_000_000
    static let totalLimit = 30_000_000
    static let imageSide: CGFloat = 1568

    /// Obrázok zmenšený na najviac 1568 px (väčší AI aj tak zmenší) ako JPEG; HEIC a iné formáty tiež.
    static func imageData(_ path: String) -> Data? {
        let url = URL(fileURLWithPath: path) as CFURL
        guard let source = CGImageSourceCreateWithURL(url, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: imageSide,
              ] as CFDictionary) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    static func attachments(_ paths: [String], provider: Provider) -> [Attachment] {
        var total = 0
        return paths.map { path in
            let type = UTType(filenameExtension: (path as NSString).pathExtension.lowercased())
            let content: Content
            var isDirectory: ObjCBool = false
            // Odkaz sa nenasleduje: v cudzom priečinku by „poznámka.txt“ mohla mieriť na kľúč či heslá.
            if (try? FileManager.default.attributesOfItem(atPath: path)[.type] as? FileAttributeType) == .typeSymbolicLink {
                content = .skipped(L("odkaz na iný súbor"))
            } else if !FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) || isDirectory.boolValue
                        || !Checksum.isRegular(path) {
                content = .skipped(L("nie je súbor"))
            } else if let type, type.conforms(to: .image) {
                content = imageData(path).map { .image($0) } ?? .skipped(L("obrázok sa nedá prečítať"))
            } else if let type, type.conforms(to: .pdf) {
                let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
                if !provider.readsPDF { content = .skipped(L("PDF tento server nečíta")) }
                else if size > pdfLimit { content = .skipped(L("PDF je väčšie ako 20 MB")) }
                else { content = FileManager.default.contents(atPath: path).map { .pdf($0) } ?? .skipped(L("nedá sa prečítať")) }
            } else if let text = AI.text(of: path) {
                content = .text(text)
            } else {
                let size = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
                content = .skipped(size > textLimit && type?.conforms(to: .text) == true ? L("text je väčší ako 200 kB")
                                                                                          : L("tento typ súboru AI neprečíta"))
            }
            let attachment = Attachment(path: path, content: content)
            total += attachment.bytes
            if total > totalLimit, attachment.sent {
                total -= attachment.bytes
                return Attachment(path: path, content: .skipped(L("spolu viac ako 30 MB")))
            }
            return attachment
        }
    }

    /// Čo sa odošle a čo nie – jedna-dve vety do okna.
    static func summary(_ attachments: [Attachment], provider: Provider) -> String {
        let sent = attachments.filter(\.sent)
        let bytes = sent.reduce(0) { $0 + $1.bytes }
        let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        var text = sent.isEmpty
            ? L("Odošle sa len otázka do \(endpointHost(provider)).")
            : L("Odošle sa otázka a \(sent.count) súb. (\(size)) do \(endpointHost(provider)).")
        let skipped = attachments.compactMap { a -> String? in
            if case .skipped(let why) = a.content { return "\(a.name) (\(why))" }
            return nil
        }
        if !skipped.isEmpty {
            text += " " + L("Neodošle sa: \(skipped.prefix(3).joined(separator: ", "))\(skipped.count > 3 ? " …" : "")")
        }
        return text
    }

    // MARK: Požiadavka

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Modely Claude, ktoré vedia vrátiť odpoveď presne podľa schémy JSON a presmerovať odmietnutú otázku.
    static func claudeStructured(_ model: String) -> Bool {
        ["claude-opus-5", "claude-sonnet-5", "claude-haiku-5", "claude-fable-5", "claude-opus-4-8", "claude-haiku-4-5"]
            .contains { model.hasPrefix($0) }
    }

    static func claudeFallbacks(_ model: String) -> Bool {
        ["claude-opus-5", "claude-sonnet-5-5", "claude-fable-5"].contains { model.hasPrefix($0) }
    }

    static func base64(_ data: Data) -> String { data.base64EncodedString() }

    /// Najväčšia prijatá odpoveď (najdlhšia legitímna je rádovo stovky kB); väčšia sa preruší.
    static let maxResponseBytes = 4 * 1024 * 1024

    /// Zbiera telo odpovede s horným limitom a bez presmerovaní.
    private final class Collector: NSObject, URLSessionDataDelegate {
        private var buffer = Data()
        private var response: URLResponse?
        private var tooBig = false
        private let completion: (Data?, URLResponse?, Error?) -> Void
        init(completion: @escaping (Data?, URLResponse?, Error?) -> Void) { self.completion = completion }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            self.response = response
            if response.expectedContentLength > Int64(AIAPI.maxResponseBytes) {
                tooBig = true
                completionHandler(.cancel)
            } else {
                completionHandler(.allow)
            }
        }
        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !tooBig else { return }
            buffer.append(data)
            if buffer.count > AIAPI.maxResponseBytes {
                tooBig = true
                buffer = Data()
                dataTask.cancel()
            }
        }
        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            session.finishTasksAndInvalidate()
            if tooBig {
                completion(nil, response, Failure(message: L("Odpoveď servera je príliš veľká.")))
            } else {
                completion(buffer, response ?? task.response, error)
            }
        }
    }

    /// Len pre testy: proxy, ktoré by inak prišlo zo systému.
    static var testProxy: [AnyHashable: Any]?

    /// Tento počítač a nešifrované adresy (len miestna sieť, pozri `baseAllowed`) idú vždy priamo: cez proxy zo
    /// systému by odišli súbory aj kľúč mimo počítača. Rovnako `_direct` v okne pre Linux a Windows.
    static func direct(_ url: URL?) -> Bool {
        url?.scheme?.lowercased() == "http" || ["localhost", "127.0.0.1", "::1"].contains(url?.host?.lowercased() ?? "")
    }

    /// Odošle požiadavku s vlastnou reláciou (limit veľkosti odpovede, bez presmerovaní). Úlohu sa dá zrušiť.
    static func fetch(_ request: URLRequest, completion: @escaping (Data?, URLResponse?, Error?) -> Void) -> URLSessionDataTask {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 600
        configuration.timeoutIntervalForResource = 900
        if let testProxy { configuration.connectionProxyDictionary = testProxy }
        if direct(request.url) { configuration.connectionProxyDictionary = [:] }
        let session = URLSession(configuration: configuration, delegate: Collector(completion: completion), delegateQueue: nil)
        let task = session.dataTask(with: request)
        task.resume()
        return task
    }

    /// Telo a adresa požiadavky (bez odosielania – kvôli testom). `schema` = odpoveď ako JSON podľa schémy.
    static func request(provider: Provider, model: String, key: String?, system: String, prompt: String,
                        attachments: [Attachment], schema: [String: Any]? = nil) throws -> URLRequest {
        let sent = attachments.filter(\.sent)
        var body: [String: Any]
        var url: URL
        var headers: [String: String] = ["Content-Type": "application/json"]
        switch provider {
        case .anthropic:
            url = URL(string: "https://api.anthropic.com/v1/messages")!
            headers["x-api-key"] = key ?? ""
            headers["anthropic-version"] = "2023-06-01"
            var content: [[String: Any]] = []
            for a in sent {
                switch a.content {
                case .text(let text):
                    content.append(["type": "text", "text": "--- \(a.name) ---\n\(text)"])
                case .image(let data):
                    content.append(["type": "text", "text": "--- \(a.name) ---"])
                    content.append(["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": base64(data)]])
                case .pdf(let data):
                    content.append(["type": "document", "title": a.name,
                                    "source": ["type": "base64", "media_type": "application/pdf", "data": base64(data)]])
                case .skipped: break
                }
            }
            content.append(["type": "text", "text": prompt])
            body = ["model": model, "max_tokens": 16000, "system": system,
                    "messages": [["role": "user", "content": content]]]
            if let schema, claudeStructured(model) {
                body["output_config"] = ["format": ["type": "json_schema", "schema": schema]]
            }
            if claudeFallbacks(model) {
                body["fallbacks"] = "default"
                headers["anthropic-beta"] = "server-side-fallback-2026-07-01"
            }
        case .openai, .custom:
            guard let base = URL(string: provider == .openai ? "https://api.openai.com/v1" : requestBase),
                  provider == .openai || baseAllowed(requestBase) else {
                throw Failure(message: L("Adresa servera musí začínať https:// (http:// len pre tento počítač alebo miestnu sieť)."))
            }
            url = base.appendingPathComponent("chat/completions")
            if let key, !key.isEmpty { headers["Authorization"] = "Bearer \(key)" }
            var content: [[String: Any]] = []
            for a in sent {
                switch a.content {
                case .text(let text):
                    content.append(["type": "text", "text": "--- \(a.name) ---\n\(text)"])
                case .image(let data):
                    content.append(["type": "text", "text": "--- \(a.name) ---"])
                    content.append(["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(base64(data))"]])
                case .pdf(let data):
                    content.append(["type": "file", "file": ["filename": a.name, "file_data": "data:application/pdf;base64,\(base64(data))"]])
                case .skipped: break
                }
            }
            content.append(["type": "text", "text": prompt])
            body = ["model": model, "messages": [["role": "system", "content": system], ["role": "user", "content": content]]]
            if let schema, provider == .openai {
                body["response_format"] = ["type": "json_schema", "json_schema": ["name": "answer", "strict": true, "schema": schema]]
            }
        case .gemini:
            var allowed = CharacterSet.urlPathAllowed
            allowed.remove(charactersIn: "/?#")
            let name = model.addingPercentEncoding(withAllowedCharacters: allowed) ?? model
            url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/\(name):generateContent")!
            headers["x-goog-api-key"] = key ?? ""
            var parts: [[String: Any]] = []
            for a in sent {
                switch a.content {
                case .text(let text):
                    parts.append(["text": "--- \(a.name) ---\n\(text)"])
                case .image(let data):
                    parts.append(["text": "--- \(a.name) ---"])
                    parts.append(["inline_data": ["mime_type": "image/jpeg", "data": base64(data)]])
                case .pdf(let data):
                    parts.append(["text": "--- \(a.name) ---"])
                    parts.append(["inline_data": ["mime_type": "application/pdf", "data": base64(data)]])
                case .skipped: break
                }
            }
            parts.append(["text": prompt])
            body = ["systemInstruction": ["parts": [["text": system]]], "contents": [["role": "user", "parts": parts]]]
            if schema != nil { body["generationConfig"] = ["responseMimeType": "application/json"] }
        }
        var request = URLRequest(url: url, timeoutInterval: 600)
        request.httpMethod = "POST"
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Text odpovede; pri chybe zrozumiteľná správa.
    static func parse(provider: Provider, status: Int, data: Data) throws -> String {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        guard status == 200 else {
            let error = json?["error"] as? [String: Any]
            let message = (error?["message"] as? String) ?? (json?["error"] as? String)
                ?? String(decoding: data.prefix(300), as: UTF8.self)
            switch status {
            case 401, 403: throw Failure(message: L("Kľúč nebol prijatý (\(status)). Skontrolujte ho v Nastaveniach → AI v appke.") + "\n\n" + message)
            case 404: throw Failure(message: L("Model alebo adresa sa nenašli (404). Skontrolujte model v Nastaveniach.") + "\n\n" + message)
            case 429: throw Failure(message: L("Služba odmietla pre limit alebo minutý kredit (429). Skúste neskôr alebo skontrolujte účet.") + "\n\n" + message)
            default: throw Failure(message: "HTTP \(status): \(message)")
            }
        }
        guard let json else { throw Failure(message: L("Odpoveď servera sa nedá prečítať.")) }
        var text = ""
        var truncated = false
        switch provider {
        case .anthropic:
            if json["stop_reason"] as? String == "refusal" { throw Failure(message: L("AI odmietla na túto otázku odpovedať.")) }
            truncated = json["stop_reason"] as? String == "max_tokens"
            text = ((json["content"] as? [[String: Any]]) ?? []).filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }.joined()
        case .openai, .custom:
            let choice = (json["choices"] as? [[String: Any]])?.first
            let message = choice?["message"] as? [String: Any]
            if let refusal = message?["refusal"] as? String, !refusal.isEmpty { throw Failure(message: refusal) }
            truncated = choice?["finish_reason"] as? String == "length"
            text = message?["content"] as? String ?? ""
        case .gemini:
            let candidate = (json["candidates"] as? [[String: Any]])?.first
            if candidate == nil, let feedback = json["promptFeedback"] as? [String: Any], let reason = feedback["blockReason"] as? String {
                throw Failure(message: L("AI odmietla na túto otázku odpovedať.") + " (\(reason))")
            }
            truncated = candidate?["finishReason"] as? String == "MAX_TOKENS"
            let parts = (candidate?["content"] as? [String: Any])?["parts"] as? [[String: Any]] ?? []
            text = parts.filter { $0["thought"] as? Bool != true }.compactMap { $0["text"] as? String }.joined()
        }
        if text.isEmpty { throw Failure(message: L("AI vrátila prázdnu odpoveď.")) }
        return truncated ? text + "\n\n" + L("(Odpoveď je skrátená – dosiahla najväčšiu dĺžku.)") : text
    }

    /// Odošle otázku; completion na hlavnom vlákne. Vráti úlohu, ktorú sa dá zrušiť.
    @discardableResult
    static func send(system: String, prompt: String, attachments: [Attachment], schema: [String: Any]? = nil,
                     provider: Provider = AIAPI.provider, model: String? = nil, starting: ((Bool) -> Void)? = nil,
                     completion: @escaping (Result<String, Error>) -> Void) -> AITask? {
        let request: URLRequest
        do {
            request = try self.request(provider: provider, model: model ?? self.model(provider), key: key(provider),
                                       system: system, prompt: prompt, attachments: attachments, schema: schema)
        } catch {
            completion(.failure(error))
            return nil
        }
        let handle = AITask()
        // Lokálne AI: tesne pred každým odoslaním sa overí, že model beží na tomto počítači.
        let verify = provider == .custom && !ownServer ? model ?? self.model(provider) : nil
        deliver(request, provider: provider, handle: handle, starting: starting, verify: verify) { data, response, error in
            let result: Result<String, Error>
            if let error {
                result = (error as NSError).code == NSURLErrorCancelled ? .failure(CancellationError()) : .failure(error)
            } else {
                result = Result { try parse(provider: provider, status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data ?? Data()) }
            }
            DispatchQueue.main.async { completion(result) }
        }
        return handle
    }

    /// Zoznam modelov, ktoré služba ponúka (na výber v Nastaveniach).
    static func listModels(provider: Provider, starting: ((Bool) -> Void)? = nil,
                           completion: @escaping (Result<[String], Error>) -> Void) {
        // Lokálne AI: len modely, ktoré naozaj bežia na tomto počítači (/api/tags bez cloudových a vzdialených).
        let local = provider == .custom && !ownServer
        var request: URLRequest
        switch provider {
        case .anthropic:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=100")!)
            request.setValue(key(provider) ?? "", forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .openai, .custom:
            guard let base = URL(string: provider == .openai ? "https://api.openai.com/v1" : requestBase),
                  provider == .openai || baseAllowed(requestBase) else {
                completion(.failure(Failure(message: L("Adresa servera musí začínať https:// (http:// len pre tento počítač alebo miestnu sieť)."))))
                return
            }
            request = URLRequest(url: local ? ollamaURL(base, "/api/tags") : base.appendingPathComponent("models"))
            if let key = key(provider), !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        case .gemini:
            request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=200")!)
            request.setValue(key(provider) ?? "", forHTTPHeaderField: "x-goog-api-key")
        }
        request.timeoutInterval = 30
        deliver(request, provider: provider, handle: AITask(), starting: starting) { data, response, error in
            let result: Result<[String], Error> = Result {
                if let error { throw error }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status != 200 { _ = try parse(provider: provider, status: status, data: data ?? Data()) }
                return local ? localModelNames(data ?? Data()) : modelNames(provider: provider, data: data ?? Data())
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    static func modelNames(provider: Provider, data: Data) -> [String] {
        let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        if provider == .gemini {
            return ((json["models"] as? [[String: Any]]) ?? [])
                .filter { (($0["supportedGenerationMethods"] as? [String]) ?? []).contains("generateContent") }
                .compactMap { ($0["name"] as? String)?.replacingOccurrences(of: "models/", with: "") }
        }
        let names = ((json["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
        return provider == .anthropic ? names : names.sorted()
    }

    /// JSON z odpovede, aj keď ho model obalil do ```json … ``` alebo textu.
    static func jsonObject(_ text: String) -> [String: Any]? {
        if let data = text.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let data = String(text[start...end]).data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    // MARK: Premenovanie podľa obsahu

    static let renameSchema: [String: Any] = [
        "type": "object", "additionalProperties": false, "required": ["names"],
        "properties": ["names": ["type": "array", "items": [
            "type": "object", "additionalProperties": false, "required": ["index", "name"],
            "properties": ["index": ["type": "integer"], "name": ["type": "string"]],
        ]]],
    ]

    static func renamePrompt(names: [String], hint: String) -> String {
        let list = names.enumerated().map { "\($0.offset): \($0.element)" }.joined(separator: "\n")
        return """
        Navrhni nový, výstižný názov každého súboru podľa jeho obsahu. Súbory (index: súčasný názov):
        \(list)

        Pravidlá: názov bez prípony, najviac 80 znakov, bez znakov / \\ : * ? " < > |, v jazyku obsahu súboru. \
        Súbory, ktorých obsah nevidíš, vynechaj. \(hint.isEmpty ? "" : L("Pokyny používateľa: \(hint)"))
        Odpovedz len JSON v tvare {"names": [{"index": 0, "name": "nový názov"}]}.
        """
    }

    /// Nové názvy z odpovede: pôvodná prípona sa zachová, zakázané znaky sa nahradia, prázdne a nezmenené vynechá.
    static func renameResults(_ text: String, names: [String]) -> [Int: String] {
        guard let items = jsonObject(text)?["names"] as? [[String: Any]] else { return [:] }
        var result: [Int: String] = [:]
        for item in items {
            guard let index = (item["index"] as? Int) ?? (item["index"] as? String).flatMap(Int.init),
                  names.indices.contains(index), var stem = (item["name"] as? String).map(visibleOnly) else { continue }
            let original = names[index]
            let ext = (original as NSString).pathExtension
            if !ext.isEmpty, stem.lowercased().hasSuffix("." + ext.lowercased()) { stem = String(stem.dropLast(ext.count + 1)) }
            stem = stem.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|\0\n\r\t")).joined(separator: " ")
                .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)   // série medzier na jednu
                .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".")))
            stem = String(stem.prefix(120))
            guard !stem.isEmpty else { continue }
            let name = ext.isEmpty || (original as NSString).deletingPathExtension.isEmpty ? stem : "\(stem).\(ext)"
            if name != original { result[index] = name }
        }
        return result
    }

    // MARK: Vyplnenie formulára z vety (hľadanie, výnimky, plán, roztriedenie)

    /// Pošle vetu používateľa (a nič iné, čo nie je v prompte) a vráti JSON objekt podľa schémy.
    @discardableResult
    static func fill(system: String, prompt: String, schema: [String: Any], starting: ((Bool) -> Void)? = nil,
                     completion: @escaping (Result<[String: Any], Error>) -> Void) -> AITask? {
        send(system: system, prompt: prompt, attachments: [], schema: schema, starting: starting) { result in
            completion(result.flatMap { text in
                if let object = jsonObject(text) { return .success(object) }
                return .failure(Failure(message: L("AI neodpovedala v očakávanom tvare – skúste to opísať inak.")))
            })
        }
    }

    static var today: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd EEEE"
        return formatter.string(from: Date())
    }

    static let searchSchema: [String: Any] = [
        "type": "object", "additionalProperties": false,
        "required": ["masks", "text", "min_mb", "max_mb", "after", "before"],
        "properties": ["masks": ["type": "array", "items": ["type": "string"]], "text": ["type": "string"],
                       "min_mb": ["type": "number"], "max_mb": ["type": "number"],
                       "after": ["type": "string"], "before": ["type": "string"]],
    ]

    static func searchPrompt(_ sentence: String) -> String {
        """
        Today is \(today). Turn the user's description of files they are looking for into search criteria for a file manager.
        masks: file name patterns with * and ? (e.g. "*.jpg"); for a category list its usual extensions \
        (photos: *.jpg *.jpeg *.heic *.png *.raw *.dng; documents: *.pdf *.doc *.docx *.odt *.txt; videos: *.mp4 *.mov *.mkv *.avi); \
        a word that must be in the name becomes "*word*"; ["*"] when the name does not matter.
        text: words that must appear inside the files – only when the user asks about content, otherwise "".
        min_mb, max_mb: size limits in megabytes, 0 = no limit.
        after, before: modification date range as YYYY-MM-DD (inclusive), "" = no limit.
        Description: \(sentence)
        Reply only with JSON.
        """
    }

    /// Kritériá hľadania z odpovede (masky bez lomiek, dátumy len v tvare RRRR-MM-DD).
    struct SearchCriteria: Equatable {
        var masks: [String] = ["*"]
        var text = ""
        var minBytes: Int64 = 0
        var maxBytes: Int64 = 0
        var after: Date?
        var before: Date?

        var isFiltered: Bool { minBytes > 0 || maxBytes > 0 || after != nil || before != nil }

        static func day(_ text: String, endOfDay: Bool) -> Date? {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            guard text.count == 10, let date = formatter.date(from: text) else { return nil }
            return endOfDay ? Calendar.current.date(byAdding: DateComponents(day: 1, second: -1), to: date) : date
        }

        init() {}

        init(_ object: [String: Any]) {
            let masks = (object["masks"] as? [String] ?? []).map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.contains("/") && !$0.contains("\\") && $0.count <= 80 }
            self.masks = masks.isEmpty ? ["*"] : Array(masks.prefix(20))
            text = String((object["text"] as? String ?? "").prefix(200))
            func bytes(_ key: String) -> Int64 {
                let mb = (object[key] as? Double) ?? Double(object[key] as? Int ?? 0)
                return mb > 0 && mb < 10_000_000 ? Int64(mb * 1024 * 1024) : 0
            }
            minBytes = bytes("min_mb")
            maxBytes = bytes("max_mb")
            after = Self.day(object["after"] as? String ?? "", endOfDay: false)
            before = Self.day(object["before"] as? String ?? "", endOfDay: true)
        }

        func accepts(size: Int64?, modified: Date?) -> Bool {
            if minBytes > 0 || maxBytes > 0 {
                guard let size else { return false }
                if minBytes > 0 && size < minBytes { return false }
                if maxBytes > 0 && size > maxBytes { return false }
            }
            if after != nil || before != nil {
                guard let modified else { return false }
                if let after, modified < after { return false }
                if let before, modified > before { return false }
            }
            return true
        }

        /// „> 5 MB · 1. 6. 2024 – 31. 8. 2024“
        var summary: String {
            var parts: [String] = []
            let size = ByteCountFormatter()
            if minBytes > 0 { parts.append("≥ " + size.string(fromByteCount: minBytes)) }
            if maxBytes > 0 { parts.append("≤ " + size.string(fromByteCount: maxBytes)) }
            let date = DateFormatter()
            date.locale = Locale(identifier: Lang.current)
            date.dateStyle = .medium
            date.timeStyle = .none
            if after != nil || before != nil {
                parts.append((after.map { date.string(from: $0) } ?? "…") + " – " + (before.map { date.string(from: $0) } ?? "…"))
            }
            return parts.joined(separator: " · ")
        }
    }

    static let excludeSchema: [String: Any] = [
        "type": "object", "additionalProperties": false, "required": ["patterns"],
        "properties": ["patterns": ["type": "array", "items": ["type": "string"]]],
    ]

    static func excludePrompt(_ sentence: String) -> String {
        """
        Turn the user's description of what to leave out of a copy into rsync exclude patterns (as used with --exclude): \
        a folder name with a trailing slash (e.g. "node_modules/"), file patterns with * and ? (e.g. "*.tmp"). \
        Include the usual names for a category (temporary files: *.tmp *~ .DS_Store Thumbs.db; videos: *.mp4 *.mov *.mkv *.avi). \
        No include rules, no leading "+" or "-", no absolute paths.
        Description: \(sentence)
        Reply only with JSON.
        """
    }

    /// Masky z odpovede: bez pravidiel rsyncu (+ - ! :), bez nových riadkov, najviac 40.
    static func excludePatterns(_ object: [String: Any]) -> [String] {
        var seen = Set<String>()
        return (object["patterns"] as? [String] ?? []).compactMap { raw -> String? in
            let pattern = raw.trimmingCharacters(in: .whitespaces)
            guard !pattern.isEmpty, pattern.count <= 100, !pattern.contains(","), !pattern.contains("\n"), !pattern.contains("\r"),
                  !["+", "-", "!", ":"].contains(where: { pattern.hasPrefix($0) }), !pattern.hasPrefix("/"),
                  seen.insert(pattern).inserted else { return nil }
            return pattern
        }.prefix(40).map { $0 }
    }

    static let scheduleSchema: [String: Any] = [
        "type": "object", "additionalProperties": false,
        "required": ["when", "minutes", "date", "time", "weekdays", "hours", "style", "keep"],
        "properties": ["when": ["type": "string", "enum": ["soon", "once", "daily", "weekdays", "interval"]],
                       "minutes": ["type": "integer"], "date": ["type": "string"], "time": ["type": "string"],
                       "weekdays": ["type": "array", "items": ["type": "integer"]], "hours": ["type": "integer"],
                       "style": ["type": "string", "enum": ["update", "versions", "snapshots", ""]], "keep": ["type": "integer"]],
    ]

    static func schedulePrompt(_ sentence: String) -> String {
        """
        Today is \(today). Turn the user's description of when to run a file transfer or backup into a schedule.
        when: "soon" (in N minutes), "once" (one date and time), "daily", "weekdays" (selected days every week), \
        "interval" (every N hours).
        minutes: for "soon". date: YYYY-MM-DD for "once" (else ""). time: HH:MM (24 h) for once, daily, weekdays and \
        the first run of interval. weekdays: ISO numbers 1 = Monday … 7 = Sunday for "weekdays" (working days = 1-5).
        hours: for "interval".
        style: "update" = one current copy, "versions" = keep old versions of changed files aside, \
        "snapshots" = every run into a new dated folder; "" when not mentioned. keep: number of snapshots to keep, 0 = not mentioned.
        Description: \(sentence)
        Reply only with JSON.
        """
    }

    static let tidySchema: [String: Any] = [
        "type": "object", "additionalProperties": false, "required": ["moves"],
        "properties": ["moves": ["type": "array", "items": [
            "type": "object", "additionalProperties": false, "required": ["index", "folder"],
            "properties": ["index": ["type": "integer"], "folder": ["type": "string"]],
        ]]],
    ]

    static func tidyPrompt(names: [String], hint: String) -> String {
        let list = names.enumerated().map { "\($0.offset): \($0.element)" }.joined(separator: "\n")
        let language = Lang.titles[Lang.current] ?? "English"
        return """
        Sort the files of one folder into subfolders by their names and types. Files (index: name):
        \(list)

        Rules: folder names in \(language), short and clear (e.g. Invoices, Photos/2024, Installers); at most two levels \
        separated by "/"; reuse the same folder for similar files; leave out files that fit nowhere. \
        \(hint.isEmpty ? "" : "User's wishes: \(hint)")
        Reply only with JSON like {"moves": [{"index": 0, "folder": "Photos/2024"}]}.
        """
    }

    /// Bez riadiacich znakov, všetkých neviditeľných formátovacích znakov (smer textu: U+202E otočí smer a „faktúra‮cod.exe“
    /// by vyzerala ako .doc; mäkký spojovník, medzera nulovej šírky, BOM, značky U+E0000…, oddeľovače riadkov) a „prázdnych“
    /// výplní (Hangul U+115F/U+1160/U+3164/U+FFA0, Braille U+2800, U+180E). Spojovače U+200C/U+200D ostanú – potrebuje ich
    /// perzské a arabské písmo, indické písma aj emoji zložené z viacerých častí.
    static func visibleOnly(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { scalar in
            let v = scalar.value
            if v == 0x200C || v == 0x200D { return true }
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator: return false
            default: break
            }
            return !(v == 0x00AD || v == 0x061C || v == 0x180E || v == 0x115F || v == 0x1160 || v == 0x3164 || v == 0xFFA0
                     || v == 0x2800 || v == 0x200B || v == 0x200E || v == 0x200F || (0x2028...0x202E).contains(v)
                     || (0x2060...0x2069).contains(v) || v == 0xFEFF || (0xE0000...0xE007F).contains(v))
        }))
    }

    /// Bezpečný cieľový podpriečinok: najviac 2 úrovne, žiadne „..“, „.“ na začiatku, zakázané znaky ani absolútna cesta.
    static func tidyFolder(_ raw: String) -> String? {
        let parts = visibleOnly(raw).replacingOccurrences(of: "\\", with: "/").split(separator: "/").map {
            $0.components(separatedBy: CharacterSet(charactersIn: ":*?\"<>|\0\n\r\t")).joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        guard !parts.isEmpty, parts.count <= 2,
              parts.allSatisfy({ !$0.hasPrefix(".") && $0.count <= 60 }) else { return nil }
        return parts.joined(separator: "/")
    }

    static func tidyResults(_ object: [String: Any], names: [String]) -> [Int: String] {
        var result: [Int: String] = [:]
        for item in object["moves"] as? [[String: Any]] ?? [] {
            guard let index = (item["index"] as? Int) ?? (item["index"] as? String).flatMap(Int.init),
                  names.indices.contains(index), let folder = tidyFolder(item["folder"] as? String ?? "") else { continue }
            // Do priečinka s menom niektorého zo súborov sa nepresúva (napr. súbor „Fotky“ a priečinok „Fotky/“).
            if names.contains(where: { $0.caseInsensitiveCompare(folder.split(separator: "/")[0].description) == .orderedSame }) { continue }
            result[index] = folder
        }
        return result
    }

    static func comparePrompt(left: String, right: String, items: [CompareItem]) -> String {
        let kinds: [CompareItem.Kind: String] = [.onlyLeft: "only left", .onlyRight: "only right", .newerLeft: "newer left",
                                                 .newerRight: "newer right", .differs: "different content"]
        var counts: [String: Int] = [:]
        for item in items { counts[kinds[item.kind] ?? "?", default: 0] += 1 }
        let lines = items.prefix(300).map { "\(kinds[$0.kind] ?? "?"): \($0.path)" }.joined(separator: "\n")
        return """
        Two folders were compared. Left: \(left)  Right: \(right)
        Counts: \(counts.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", "))
        Differences\(items.count > 300 ? " (first 300 of \(items.count))" : ""):
        \(lines)

        Summarize in a few short sentences what differs (group by folders and file types, mention dates or numbers when visible) \
        and what the user most likely wants to synchronize and in which direction. Do not invent files.
        """
    }
}

// MARK: - Okno s odpoveďou AI

/// Samostatné okno: otázka, súbory, odpoveď AI. Počas čakania sa dá zrušiť; odpoveď sa dá skopírovať či uložiť.
final class AIAnswerController: NSObject, NSWindowDelegate {
    let window: NSWindow   // aj pre --dialog-snapshots
    private let answer = NSTextView()
    private let status = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()
    private let copyButton = NSButton()
    private let saveButton = NSButton()
    private let stopButton = NSButton()
    private let sendButton = NSButton()
    private var pending: (system: String, prompt: String)?
    private var task: AITask?
    private let folder: String
    private static var open: [AIAnswerController] = []

    /// Chyba prenosu či pripojenia vysvetlená po ľudsky (len keď je AI cez API zapnutá). Odošle sa iba text chyby.
    static func explain(title: String, details: String) {
        let language = Lang.titles[Lang.current] ?? "English"
        let system = "You help users of Rsync Commander, a file manager that copies files with rsync and ssh, understand an error. "
            + "Explain briefly and in plain words what went wrong and what the user can do about it. Answer in \(language). "
            + "Never ask for passwords or private keys."
        // V texte chyby môžu byť cesty a názvy súborov: najprv sa ukáže, odošle sa až po kliknutí na Odoslať.
        let prompt = "\(title)\n\n\(details)"
        review(title: L("Vysvetliť chybu: \(title)"), system: system, prompt: prompt, shown: prompt,
               note: L("Odošle sa len text chyby do \(AIAPI.endpointHost(AIAPI.provider))."), folder: NSHomeDirectory())
    }

    /// Najprv ukáže, čo presne sa odošle (cesty, názvy), a odošle až po kliknutí na Odoslať.
    static func review(title: String, system: String, prompt: String, shown: String, note: String, folder: String) {
        let controller = AIAnswerController(question: title, attachments: [], folder: folder, sent: shown, note: note,
                                            heading: L("Odošle sa:"))
        controller.pending = (system, prompt)
        Self.open.append(controller)
        controller.window.makeKeyAndOrderFront(nil)
        controller.busy(false)
        controller.sendButton.isHidden = false
        controller.status.stringValue = L("Skontrolujte, čo sa odošle, a kliknite na Odoslať.")
    }

    init(question: String, attachments: [AIAPI.Attachment], folder: String, sent: String? = nil, note: String? = nil,
         heading sentHeading: String? = nil) {
        self.folder = folder
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 520),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = L("Odpoveď AI")
        window.minSize = NSSize(width: 420, height: 300)
        window.isReleasedWhenClosed = false
        window.delegate = self

        let provider = AIAPI.provider
        let heading = NSTextField(wrappingLabelWithString: question.isEmpty ? L("(bez otázky)") : question)
        heading.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        heading.maximumNumberOfLines = 4
        heading.lineBreakMode = .byTruncatingTail
        let info = NSTextField(wrappingLabelWithString: "\(provider.short) · \(AIAPI.model(provider)) · "
            + (note ?? (sent == nil ? AIAPI.summary(attachments, provider: provider) : L("Odošle sa len text chyby do \(AIAPI.endpointHost(provider))."))))
        info.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        info.textColor = .secondaryLabelColor

        answer.isEditable = false
        answer.isRichText = false
        answer.font = NSFont.systemFont(ofSize: NSFont.systemFontSize + 1)
        answer.textContainerInset = NSSize(width: 6, height: 8)
        answer.isVerticallyResizable = true
        answer.autoresizingMask = [.width]
        answer.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView()
        scroll.documentView = answer
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        spinner.style = .spinning
        spinner.controlSize = .small
        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.lineBreakMode = .byTruncatingTail
        status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for (button, title, action) in [(copyButton, L("Kopírovať"), #selector(copyTapped)),
                                        (saveButton, L("Uložiť…"), #selector(saveTapped)),
                                        (stopButton, L("Zastaviť"), #selector(stopTapped)),
                                        (sendButton, L("Odoslať"), #selector(sendTapped))] {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        sendButton.isHidden = true
        sendButton.keyEquivalent = "\r"
        let bottom = NSStackView(views: [spinner, status, spacer, stopButton, copyButton, saveButton, sendButton])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        let m: CGFloat = 16
        var constraints: [NSLayoutConstraint] = []
        for view in [heading, info, scroll, bottom] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            constraints.append(view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m))
            constraints.append(view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m))
        }
        constraints += [
            heading.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            info.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 4),
            scroll.topAnchor.constraint(equalTo: info.bottomAnchor, constant: 10),
            bottom.topAnchor.constraint(equalTo: scroll.bottomAnchor, constant: 10),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ]
        NSLayoutConstraint.activate(constraints)
        window.contentView = content
        window.center()
        if let sent {
            answer.string = (sentHeading ?? L("Odoslané:")) + "\n\n" + sent
            answer.textColor = .secondaryLabelColor
        }
    }

    @objc private func sendTapped() {
        guard let pending else { return }
        self.pending = nil
        sendButton.isHidden = true
        start(system: pending.system, prompt: pending.prompt, attachments: [])
    }

    func start(system: String, prompt: String, attachments: [AIAPI.Attachment]) {
        if !Self.open.contains(where: { $0 === self }) { Self.open.append(self) }
        window.makeKeyAndOrderFront(nil)
        busy(true)
        status.stringValue = L("Čakám na odpoveď…")
        task = AIAPI.send(system: system, prompt: prompt, attachments: attachments, starting: { [weak self] on in
            self?.status.stringValue = on ? L("Spúšťam Ollamu…") : L("Čakám na odpoveď…")
        }) { [weak self] result in
            guard let self else { return }
            self.busy(false)
            switch result {
            case .success(let text):
                self.answer.string = text
                self.answer.textColor = .labelColor
                self.status.stringValue = ""
            case .failure(let error):
                if error is CancellationError {
                    self.status.stringValue = L("Zastavené.")
                } else {
                    self.status.stringValue = L("Nepodarilo sa.")
                    self.answer.string = error.localizedDescription
                    self.answer.textColor = .systemRed
                }
            }
        }
    }

    private func busy(_ on: Bool) {
        if on { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        spinner.isHidden = !on
        stopButton.isHidden = !on
        copyButton.isEnabled = !on
        saveButton.isEnabled = !on
    }

    @objc private func stopTapped() { task?.cancel() }

    @objc private func copyTapped() { AI.copyText(answer.string) }

    @objc private func saveTapped() {
        let panel = NSSavePanel()
        panel.directoryURL = URL(fileURLWithPath: folder, isDirectory: true)
        panel.nameFieldStringValue = L("Odpoveď AI") + ".md"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            do { try self.answer.string.write(to: url, atomically: true, encoding: .utf8) } catch {
                self.status.stringValue = error.localizedDescription
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        task?.cancel()
        Self.open.removeAll { $0 === self }
    }
}

// MARK: - Karta „AI v appke“ v Nastaveniach

final class AIAPISettingsPane: NSObject, NSTextFieldDelegate, NSComboBoxDelegate {
    let view = NSStackView()
    private let enableToggle = NSButton(checkboxWithTitle: L("Zapnúť AI priamo v appke"), target: nil, action: nil)
    private let providerPopup = NSPopUpButton()
    private let baseField = NSTextField(string: "")
    private let baseRow = NSStackView()
    private let keyField = NSSecureTextField(string: "")
    private let keyRow = NSStackView()
    private let keyStatus = NSTextField(labelWithString: "")
    private let keyLink = NSButton()
    private let modelBox = NSComboBox()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let keyStatusRow = NSStackView()
    // Lokálne AI: katalóg, vlastný model, ďalšie nainštalované modely, inštalácia Ollamy.
    private let localBox = NSStackView()
    private let hardware = NSTextField(wrappingLabelWithString: "")
    let install = NSButton(title: OllamaInstall.title, target: nil, action: nil)
    private let catalog = ModelCatalogView()
    private let otherField = NSTextField(string: "")
    private let otherButton = NSButton()
    private let others = ModelCatalogView()
    private let othersTitle = NSTextField(labelWithString: L("Ďalšie modely v Ollame"))
    private let downloadNote = NSTextField(wrappingLabelWithString: "")
    private var installed = true
    private var observers: [NSObjectProtocol] = []
    private(set) var lastStatus: TranslateStatus?

    override init() {
        super.init()
        func note(_ text: String) -> NSTextField {
            let label = NSTextField(wrappingLabelWithString: text)
            label.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
            label.textColor = .secondaryLabelColor
            label.preferredMaxLayoutWidth = 410
            return label
        }
        func heading(_ text: String) -> NSTextField {
            let label = NSTextField(labelWithString: text)
            label.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
            return label
        }
        func row(_ views: [NSView]) -> NSStackView {
            let stack = NSStackView(views: views)
            stack.orientation = .horizontal
            stack.spacing = 8
            return stack
        }
        func button(_ title: String, _ action: Selector) -> NSButton {
            let button = NSButton(title: title, target: self, action: action)
            button.bezelStyle = .rounded
            return button
        }

        let intro = CollapsibleNote(L("AI tu odpovedá priamo v appke: zhrnie či preloží označené súbory, popíše obrázky a navrhne názvy súborov podľa obsahu (Hromadné premenovanie → Navrhnúť názvy cez AI). Lokálne AI na tomto počítači nepotrebuje kľúč; online službám platíte podľa spotreby a kľúč je uložený v Kľúčenke. Pred každým odoslaním appka ukáže, ktoré súbory a kam pôjdu."))
        enableToggle.state = AIAPI.enabled ? .on : .off
        enableToggle.target = self
        enableToggle.action = #selector(enableToggled)

        for entry in AIAPI.Entry.allCases { providerPopup.addItem(withTitle: entry.title) }
        providerPopup.target = self
        providerPopup.action = #selector(providerChosen)

        baseField.placeholderString = "http://localhost:11434/v1"
        baseField.delegate = self
        baseField.widthAnchor.constraint(equalToConstant: 280).isActive = true
        for view in [NSTextField(labelWithString: L("Adresa:")), baseField] as [NSView] { baseRow.addArrangedSubview(view) }
        baseRow.spacing = 8

        keyField.placeholderString = L("vložte kľúč")
        keyField.widthAnchor.constraint(equalToConstant: 220).isActive = true
        for view in [NSTextField(labelWithString: L("Kľúč:")), keyField, button(L("Uložiť"), #selector(saveKey)),
                     button(L("Odstrániť"), #selector(deleteKey))] as [NSView] { keyRow.addArrangedSubview(view) }
        keyRow.spacing = 8
        keyStatus.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        keyLink.isBordered = false
        keyLink.contentTintColor = .linkColor
        keyLink.target = self
        keyLink.action = #selector(openKeyPage)

        modelBox.completes = true
        modelBox.delegate = self
        modelBox.widthAnchor.constraint(equalToConstant: 240).isActive = true
        modelBox.target = self
        modelBox.action = #selector(modelChanged)

        status.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        status.textColor = .secondaryLabelColor
        status.preferredMaxLayoutWidth = 410

        let privacy = CollapsibleNote(L("Súbory sa posielajú len vtedy, keď kliknete na Odoslať, a len na adresu zvolenej služby. Lokálne AI nechá súbory na tomto počítači. Citlivé a firemné súbory posielajte len tam, kde to smiete."))

        keyStatusRow.addArrangedSubview(keyStatus)
        keyStatusRow.addArrangedSubview(keyLink)
        keyStatusRow.spacing = 8
        buildLocalBox(heading: heading, note: note, button: button)

        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 10
        for item in [heading(L("AI priamo v appke")), intro, enableToggle,
                     row([NSTextField(labelWithString: L("Služba:")), providerPopup]), baseRow, keyRow,
                     keyStatusRow,
                     row([NSTextField(labelWithString: L("Model:")), modelBox, button(L("Načítať zoznam"), #selector(loadModels))]),
                     row([button(L("Vyskúšať"), #selector(test))]), status, localBox, privacy] as [NSView] {
            view.addArrangedSubview(item)
        }
        observers.append(NotificationCenter.default.addObserver(forName: ModelDownloads.changed, object: nil, queue: .main) { [weak self] _ in self?.downloadsChanged() })
        // Nainštalovanú Ollamu či model stiahnutý mimo appky ukáže návrat do okna (stav Ollamu nespúšťa).
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
            guard let self, (note.object as? NSWindow) === self.view.window, self.view.window != nil, self.entry == .local else { return }
            self.loadStatus(force: true)
        })
        // Po stiahnutí či zmazaní je známy nový stav Ollamy (katalóg by inak ostal starý).
        observers.append(NotificationCenter.default.addObserver(forName: ModelDownloads.finished, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.entry == .local else { return }
            self.enableToggle.state = AIAPI.enabled ? .on : .off
            self.loadStatus(force: false)
        })
        refresh()
    }

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    private func buildLocalBox(heading: (String) -> NSTextField, note: (String) -> NSTextField, button: (String, Selector) -> NSButton) {
        hardware.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        hardware.textColor = .secondaryLabelColor
        hardware.preferredMaxLayoutWidth = 410
        install.bezelStyle = .rounded
        install.target = self
        install.action = #selector(installClicked)
        install.isHidden = true
        otherField.placeholderString = "qwen3:8b"
        otherField.widthAnchor.constraint(equalToConstant: 200).isActive = true
        otherButton.title = L("Stiahnuť")
        otherButton.bezelStyle = .rounded
        otherButton.target = self
        otherButton.action = #selector(downloadOther)
        let otherRow = NSStackView(views: [NSTextField(labelWithString: L("Iný model:")), otherField, otherButton])
        otherRow.spacing = 8
        let library = NSButton(title: L("Knižnica modelov Ollamy (ollama.com/library)"), target: self, action: #selector(openLibrary))
        library.isBordered = false
        library.contentTintColor = .linkColor
        library.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        othersTitle.font = NSFont.boldSystemFont(ofSize: NSFont.smallSystemFontSize)
        downloadNote.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        downloadNote.preferredMaxLayoutWidth = 410
        downloadNote.isHidden = true
        localBox.orientation = .vertical
        localBox.alignment = .leading
        localBox.spacing = 10
        for item in [heading(L("Modely pre lokálne AI")), hardware, install, catalog, otherRow, library, othersTitle, others, downloadNote] as [NSView] {
            localBox.addArrangedSubview(item)
        }
    }

    private var entry: AIAPI.Entry { AIAPI.Entry.allCases[max(0, providerPopup.indexOfSelectedItem)] }
    private var provider: AIAPI.Provider { entry.provider }

    /// Tlačidlo „Nastaviť lokálne AI…“ na karte Základ.
    func chooseLocal() {
        AIAPI.select(.local)
        refresh()
    }

    private func refresh() {
        // Zoznam podľa uloženej voľby (mohlo ju zmeniť aj tlačidlo na karte Základ alebo dokončené sťahovanie).
        AIAPI.rememberOwnServer()
        providerPopup.selectItem(at: AIAPI.Entry.allCases.firstIndex(of: AIAPI.entry) ?? 0)
        enableToggle.state = AIAPI.enabled ? .on : .off
        let e = entry, p = provider
        baseRow.isHidden = e != .own
        keyRow.isHidden = e == .local
        keyStatusRow.isHidden = e == .local
        keyLink.isHidden = e == .own
        localBox.isHidden = e != .local
        baseField.stringValue = AIAPI.customBase
        modelBox.stringValue = AIAPI.model(p)
        modelBox.removeAllItems()
        if !p.defaultModel.isEmpty { modelBox.addItem(withObjectValue: p.defaultModel) }
        keyField.stringValue = ""
        if e != .local, AIAPI.hasKey(p) {
            keyStatus.stringValue = L("✓ Kľúč je uložený v Kľúčenke.")
            keyStatus.textColor = .systemGreen
        } else {
            keyStatus.stringValue = p.needsKey ? L("Kľúč zatiaľ nie je uložený.") : L("Kľúč netreba (len ak ho server vyžaduje).")
            keyStatus.textColor = p.needsKey ? .systemOrange : .secondaryLabelColor
        }
        keyLink.title = L("Kde získať kľúč")
        status.stringValue = e == .local ? L("Vyberte model alebo ho stiahnite nižšie. Obrázky čítajú len modely, ktoré vedia pozerať (vision).")
            : e == .own ? L("Server musí mať rozhranie ako OpenAI. Spustite ho, zadajte adresu a kliknite Načítať zoznam. Obrázky čítajú len modely, ktoré vedia pozerať (vision).")
            : ""
        status.textColor = .secondaryLabelColor
        if e == .local {
            if let lastStatus { fillLocal(lastStatus) }
            loadStatus(force: false)
        }
        NotificationCenter.default.post(name: CollapsibleNote.changed, object: self)   // karta zmenila výšku
    }

    /// Stav z jadra: zoznam nainštalovaných modelov a katalóg. Ollama sa tým nespúšťa.
    private func loadStatus(force: Bool) {
        TranslateController.shared.refresh(force: force) { [weak self] status in
            DispatchQueue.global(qos: .utility).async {
                let program = OllamaInstall.isInstalled
                DispatchQueue.main.async { self?.fill(status, program: program) }
            }
        }
    }

    func fill(_ status: TranslateStatus, program: Bool) {
        lastStatus = status
        installed = program || status.state != "not_running"
        enableToggle.state = AIAPI.enabled ? .on : .off
        guard entry == .local else { return }
        fillLocal(status)
        NotificationCenter.default.post(name: CollapsibleNote.changed, object: self)
    }

    private func fillLocal(_ status: TranslateStatus) {
        install.isHidden = installed || status.engineProblem != nil
        hardware.stringValue = status.engineProblem != nil ? status.message : status.ram.map { ram in
            status.aiCatalog.first { $0.id == status.aiRecommended }.map { L("Pamäť RAM: \(Translate.size(ram)) · odporúčaný model: \($0.label)") }
                ?? L("Pamäť RAM: \(Translate.size(ram)) · nestačí ani na najmenší model z katalógu")
        } ?? L("Pamäť RAM sa nepodarilo zistiť.")
        // Vo výbere modelu je každý nainštalovaný model (aj stiahnutý mimo appky); zvolený sa nemení.
        let chosen = AIAPI.model(.custom)
        modelBox.removeAllItems()
        modelBox.addItems(withObjectValues: status.installed)
        modelBox.stringValue = chosen
        let downloads = ModelDownloads.shared
        catalog.clear()
        for item in status.aiCatalog {
            var facts = [L("na disku \(Translate.size(item.disk)) · pamäť RAM od \(Translate.size(item.ram))"),
                         L("Číta text aj obrázky · licencia Apache 2.0")]
            if !item.note.isEmpty { facts.append(Translate.localizedNote(item.note)) }
            catalog.add(item, recommended: item.id == status.aiRecommended, facts: facts, status: status, installed: installed)
        }
        catalog.addUnfinished(status)
        others.clear()
        for model in status.aiOther { others.add(other: model, status: status) }
        // Sťahovaný vlastný model ešte nie je v žiadnom zozname – dostane vlastný riadok s priebehom.
        if let current = downloads.current, !(status.aiCatalog + status.catalog).contains(where: { $0.pullName == current.model }) {
            others.addDownloading(current)
        }
        othersTitle.isHidden = others.arrangedSubviews.isEmpty
        otherButton.isEnabled = !downloads.isBusy && installed && status.engineProblem == nil
        downloadNote.isHidden = downloads.message == nil
        downloadNote.stringValue = downloads.message?.text ?? ""
        downloadNote.textColor = downloads.message?.isError == true ? .systemRed : .secondaryLabelColor
        catalog.showProgress()
        others.showProgress()
    }

    private func downloadsChanged() {
        guard entry == .local else { return }
        if ModelCatalogView.busyKey != catalog.shownBusy {
            if let lastStatus { fillLocal(lastStatus) }
            if !ModelDownloads.shared.isBusy { loadStatus(force: false) }   // po skončení je stav už obnovený
            NotificationCenter.default.post(name: CollapsibleNote.changed, object: self)
        } else {
            catalog.showProgress()
            others.showProgress()
            // Chyba mena sa hlási bez zmeny toho, čo beží.
            downloadNote.isHidden = ModelDownloads.shared.message == nil
            downloadNote.stringValue = ModelDownloads.shared.message?.text ?? ""
            downloadNote.textColor = ModelDownloads.shared.message?.isError == true ? .systemRed : .secondaryLabelColor
        }
    }

    @objc private func installClicked() { OllamaInstall.run() }
    @objc private func openLibrary() { NSWorkspace.shared.open(URL(string: ModelDownloads.library)!) }

    @objc private func downloadOther() {
        let name = otherField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        ModelDownloads.shared.downloadCustom(name, free: lastStatus?.free)
    }

    @objc private func enableToggled() { AIAPI.enabled = enableToggle.state == .on }

    @objc private func providerChosen() {
        AIAPI.select(entry)
        refresh()
    }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === baseField {
            AIAPI.rememberOwnServer()
            AIAPI.customBase = baseField.stringValue
        }
        if (obj.object as? NSTextField) === modelBox { AIAPI.setModel(modelBox.stringValue, for: provider) }
    }

    func comboBoxSelectionDidChange(_ notification: Notification) {
        DispatchQueue.main.async { AIAPI.setModel(self.modelBox.stringValue, for: self.provider) }
    }

    @objc private func modelChanged() { AIAPI.setModel(modelBox.stringValue, for: provider) }

    @objc private func saveKey() {
        let key = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !key.contains("\n") else { return }
        if Keychain.set(key, for: AIAPI.keyAccount(provider)) {
            if !AIAPI.enabled {
                AIAPI.enabled = true
                enableToggle.state = .on
            }
            refresh()
        } else {
            keyStatus.stringValue = L("Kľúč sa nepodarilo uložiť do Kľúčenky.")
            keyStatus.textColor = .systemRed
        }
    }

    @objc private func deleteKey() {
        Keychain.delete(AIAPI.keyAccount(provider))
        refresh()
    }

    @objc private func openKeyPage() {
        if let url = URL(string: provider.keyPage) { NSWorkspace.shared.open(url) }
    }

    /// Výsledok „Načítať zoznam“ a „Vyskúšať“ patrí len voľbe, pre ktorú sa pýtalo: lokálne AI aj vlastný server majú
    /// rovnakú službu, preto sa porovnáva voľba v zozname a adresa.
    private func stillShown() -> () -> Bool {
        let asked = entry, base = AIAPI.customBase
        return { [weak self] in self?.entry == asked && AIAPI.customBase == base }
    }

    @objc private func loadModels() {
        let p = provider, current = stillShown()
        status.stringValue = L("Načítavam…")
        status.textColor = .secondaryLabelColor
        AIAPI.listModels(provider: p, starting: { [weak self] on in
            guard let self, current() else { return }
            self.status.stringValue = on ? L("Spúšťam Ollamu…") : L("Načítavam…")
        }) { [weak self] result in
            guard let self, current() else { return }
            switch result {
            case .success(let names):
                self.modelBox.removeAllItems()
                self.modelBox.addItems(withObjectValues: names)
                self.status.stringValue = names.isEmpty ? AIAPI.emptyModelsText(p) : L("Modelov: \(names.count). Vyberte jeden zo zoznamu.")
                if AIAPI.model(p).isEmpty, let first = names.first {
                    self.modelBox.stringValue = first
                    AIAPI.setModel(first, for: p)
                }
            case .failure(let error):
                self.status.stringValue = error.localizedDescription
                self.status.textColor = .systemRed
            }
        }
    }

    @objc private func test() {
        let p = provider
        AIAPI.setModel(modelBox.stringValue, for: p)
        guard !AIAPI.model(p).isEmpty else {
            status.stringValue = L("Najprv vyberte model.")
            return
        }
        status.stringValue = L("Pýtam sa \(p.short)…")
        status.textColor = .secondaryLabelColor
        let current = stillShown()
        AIAPI.send(system: "You are a connection test.", prompt: "Reply with the single word OK.", attachments: [], provider: p, starting: { [weak self] on in
            guard current() else { return }
            self?.status.stringValue = on ? L("Spúšťam Ollamu…") : L("Pýtam sa \(p.short)…")
        }) { [weak self] result in
            guard let self, current() else { return }
            switch result {
            case .success(let text):
                self.status.stringValue = L("✓ Funguje. Odpoveď: \(text.prefix(80))")
                self.status.textColor = .systemGreen
            case .failure(let error):
                self.status.stringValue = error.localizedDescription
                self.status.textColor = .systemRed
            }
        }
    }
}
#endif

#if canImport(AppKit)
// MARK: - Koliesko v rade s textom

/// Koliesko čakania, ktoré sa po zastavení skryje – v NSStackView potom nezaberá miesto a text vedľa neho
/// začína pri okraji (zarovnaný s ostatnými prvkami okna).
final class StackSpinner: NSProgressIndicator {
    override init(frame: NSRect) {
        super.init(frame: frame)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func startAnimation(_ sender: Any?) {
        isHidden = false
        super.startAnimation(sender)
    }

    override func stopAnimation(_ sender: Any?) {
        super.stopAnimation(sender)
        isHidden = true
    }
}

// MARK: - Riadok „Opíš slovami“: AI z vety vyplní formulár

/// Pole na vetu a tlačidlo Vyplniť; AI vráti JSON podľa schémy a `apply` ho zapíše do formulára.
/// Odošle sa len veta (a čo je v prompte) – poznámka pod poľom to hovorí. Bez zapnutej AI cez API sa riadok skryje.
final class AIFillRow: NSStackView, NSTextFieldDelegate {
    let field = NSTextField(string: "")
    private let button = NSButton()
    private let spinner = StackSpinner()
    private let note = NSTextField(wrappingLabelWithString: "")
    private var task: AITask?
    private let system: String
    private let prompt: (String) -> String
    private let schema: [String: Any]
    /// Zapíše výsledok do formulára; vráti text pre poznámku (napr. čo sa vyplnilo) alebo nil.
    var apply: (([String: Any]) -> String?)?

    init(placeholder: String, system: String, schema: [String: Any], sends: String? = nil, width: CGFloat = 400,
         prompt: @escaping (String) -> String) {
        self.system = system
        self.prompt = prompt
        self.schema = schema
        super.init(frame: .zero)
        orientation = .vertical
        alignment = .leading
        spacing = 3
        field.placeholderString = placeholder
        field.bezelStyle = .roundedBezel
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.target = self
        field.action = #selector(go)
        field.widthAnchor.constraint(equalToConstant: width).isActive = true
        button.title = L("Vyplniť (AI)")
        button.bezelStyle = .rounded
        button.target = self
        button.action = #selector(go)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        let row = NSStackView(views: [field, button, spinner])
        row.orientation = .horizontal
        row.spacing = 6
        note.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        note.preferredMaxLayoutWidth = width + 100
        let host = AIAPI.endpointHost(AIAPI.provider)
        note.stringValue = sends ?? L("Odošle sa len táto veta do \(host).")
        addArrangedSubview(row)
        addArrangedSubview(note)
        isHidden = !AIAPI.ready
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @objc private func go() {
        let sentence = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sentence.isEmpty, task == nil else { return }
        button.isEnabled = false
        spinner.startAnimation(nil)
        note.textColor = .secondaryLabelColor
        note.stringValue = L("Čakám na odpoveď…")
        task = AIAPI.fill(system: system, prompt: prompt(String(sentence.prefix(500))), schema: schema, starting: { [weak self] on in
            self?.note.stringValue = on ? L("Spúšťam Ollamu…") : L("Čakám na odpoveď…")
        }) { [weak self] result in
            guard let self else { return }
            self.task = nil
            self.button.isEnabled = true
            self.spinner.stopAnimation(nil)
            switch result {
            case .success(let object):
                self.note.textColor = .systemGreen
                self.note.stringValue = "✓ " + (self.apply?(object) ?? L("Vyplnené – skontrolujte to."))
            case .failure(let error):
                self.note.textColor = .systemRed
                self.note.stringValue = error is CancellationError ? L("Zastavené.") : error.localizedDescription
            }
        }
    }

    func cancel() { task?.cancel() }
}
#endif
