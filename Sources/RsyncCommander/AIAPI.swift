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
            case .custom: return L("Vlastný server (Ollama, LM Studio …)")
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

    static func keyAccount(_ provider: Provider) -> String { "ai-api:\(provider.rawValue)" }
    static func key(_ provider: Provider) -> String? { Keychain.get(keyAccount(provider)) }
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

    /// Presmerovania sa nenasledujú: kľúč v hlavičke by inak mohol odísť na inú adresu.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            completionHandler(nil)
        }
    }

    static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 600
        configuration.timeoutIntervalForResource = 900
        return URLSession(configuration: configuration, delegate: NoRedirects(), delegateQueue: nil)
    }()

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
            guard let base = URL(string: provider == .openai ? "https://api.openai.com/v1" : customBase),
                  provider == .openai || baseAllowed(customBase) else {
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
            case 401, 403: throw Failure(message: L("Kľúč nebol prijatý (\(status)). Skontrolujte ho v Nastaveniach → AI s kľúčom.") + "\n\n" + message)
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
                     provider: Provider = AIAPI.provider, model: String? = nil,
                     completion: @escaping (Result<String, Error>) -> Void) -> URLSessionDataTask? {
        let request: URLRequest
        do {
            request = try self.request(provider: provider, model: model ?? self.model(provider), key: key(provider),
                                       system: system, prompt: prompt, attachments: attachments, schema: schema)
        } catch {
            completion(.failure(error))
            return nil
        }
        let task = session.dataTask(with: request) { data, response, error in
            let result: Result<String, Error>
            if let error {
                result = (error as NSError).code == NSURLErrorCancelled ? .failure(CancellationError()) : .failure(error)
            } else {
                result = Result { try parse(provider: provider, status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data ?? Data()) }
            }
            DispatchQueue.main.async { completion(result) }
        }
        task.resume()
        return task
    }

    /// Zoznam modelov, ktoré služba ponúka (na výber v Nastaveniach).
    static func listModels(provider: Provider, completion: @escaping (Result<[String], Error>) -> Void) {
        var request: URLRequest
        switch provider {
        case .anthropic:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models?limit=100")!)
            request.setValue(key(provider) ?? "", forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .openai, .custom:
            guard let base = URL(string: provider == .openai ? "https://api.openai.com/v1" : customBase),
                  provider == .openai || baseAllowed(customBase) else {
                completion(.failure(Failure(message: L("Adresa servera musí začínať https:// (http:// len pre tento počítač alebo miestnu sieť)."))))
                return
            }
            request = URLRequest(url: base.appendingPathComponent("models"))
            if let key = key(provider), !key.isEmpty { request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        case .gemini:
            request = URLRequest(url: URL(string: "https://generativelanguage.googleapis.com/v1beta/models?pageSize=200")!)
            request.setValue(key(provider) ?? "", forHTTPHeaderField: "x-goog-api-key")
        }
        request.timeoutInterval = 30
        session.dataTask(with: request) { data, response, error in
            let result: Result<[String], Error> = Result {
                if let error { throw error }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                if status != 200 { _ = try parse(provider: provider, status: status, data: data ?? Data()) }
                return modelNames(provider: provider, data: data ?? Data())
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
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
                  names.indices.contains(index), var stem = item["name"] as? String else { continue }
            let original = names[index]
            let ext = (original as NSString).pathExtension
            if !ext.isEmpty, stem.lowercased().hasSuffix("." + ext.lowercased()) { stem = String(stem.dropLast(ext.count + 1)) }
            stem = stem.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|\0\n\r\t")).joined(separator: " ")
                .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ".")))
            stem = String(stem.prefix(120))
            guard !stem.isEmpty else { continue }
            let name = ext.isEmpty || (original as NSString).deletingPathExtension.isEmpty ? stem : "\(stem).\(ext)"
            if name != original { result[index] = name }
        }
        return result
    }
}

// MARK: - Okno s odpoveďou AI

/// Samostatné okno: otázka, súbory, odpoveď AI. Počas čakania sa dá zrušiť; odpoveď sa dá skopírovať či uložiť.
final class AIAnswerController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let answer = NSTextView()
    private let status = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()
    private let copyButton = NSButton()
    private let saveButton = NSButton()
    private let stopButton = NSButton()
    private var task: URLSessionDataTask?
    private let folder: String
    private static var open: [AIAnswerController] = []

    /// Chyba prenosu či pripojenia vysvetlená po ľudsky (len keď je AI cez API zapnutá). Odošle sa iba text chyby.
    static func explain(title: String, details: String) {
        let language = Lang.titles[Lang.current] ?? "English"
        let system = "You help users of Rsync Commander, a file manager that copies files with rsync and ssh, understand an error. "
            + "Explain briefly and in plain words what went wrong and what the user can do about it. Answer in \(language). "
            + "Never ask for passwords or private keys."
        let controller = AIAnswerController(question: L("Vysvetliť chybu: \(title)"), attachments: [], folder: NSHomeDirectory(),
                                            sent: details)
        controller.start(system: system, prompt: "\(title)\n\n\(details)", attachments: [])
    }

    init(question: String, attachments: [AIAPI.Attachment], folder: String, sent: String? = nil) {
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
            + (sent == nil ? AIAPI.summary(attachments, provider: provider) : L("Odošle sa len text chyby do \(AIAPI.endpointHost(provider)).")))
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
                                        (stopButton, L("Zastaviť"), #selector(stopTapped))] {
            button.title = title
            button.bezelStyle = .rounded
            button.target = self
            button.action = action
        }
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [spinner, status, spacer, stopButton, copyButton, saveButton])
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
            answer.string = L("Odoslané:") + "\n\n" + sent
            answer.textColor = .secondaryLabelColor
        }
    }

    func start(system: String, prompt: String, attachments: [AIAPI.Attachment]) {
        Self.open.append(self)
        window.makeKeyAndOrderFront(nil)
        busy(true)
        status.stringValue = L("Čakám na odpoveď…")
        task = AIAPI.send(system: system, prompt: prompt, attachments: attachments) { [weak self] result in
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

// MARK: - Karta „AI s kľúčom“ v Nastaveniach

final class AIAPISettingsPane: NSObject, NSTextFieldDelegate, NSComboBoxDelegate {
    let view = NSStackView()
    private let enableToggle = NSButton(checkboxWithTitle: L("Zapnúť AI priamo v appke (cez API)"), target: nil, action: nil)
    private let providerPopup = NSPopUpButton()
    private let baseField = NSTextField(string: "")
    private let baseRow = NSStackView()
    private let keyField = NSSecureTextField(string: "")
    private let keyRow = NSStackView()
    private let keyStatus = NSTextField(labelWithString: "")
    private let keyLink = NSButton()
    private let modelBox = NSComboBox()
    private let status = NSTextField(wrappingLabelWithString: "")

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

        let intro = CollapsibleNote(L("S vlastným API kľúčom odpovedá AI priamo v appke: zhrnie či preloží označené súbory, popíše obrázky a navrhne názvy súborov podľa obsahu (Hromadné premenovanie → Navrhnúť názvy cez AI). Platíte službe podľa spotreby; kľúč je uložený v Kľúčenke. Pred každým odoslaním appka ukáže, ktoré súbory a kam pôjdu."))
        enableToggle.state = AIAPI.enabled ? .on : .off
        enableToggle.target = self
        enableToggle.action = #selector(enableToggled)

        for provider in AIAPI.Provider.allCases { providerPopup.addItem(withTitle: provider.title) }
        providerPopup.selectItem(at: AIAPI.Provider.allCases.firstIndex(of: AIAPI.provider) ?? 0)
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

        let privacy = CollapsibleNote(L("Súbory sa posielajú len vtedy, keď kliknete na Odoslať, a len na adresu zvolenej služby. Vlastný server (napr. Ollama na tomto počítači) nechá súbory doma. Citlivé a firemné súbory posielajte len tam, kde to smiete."))

        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 10
        for item in [heading(L("AI s vlastným kľúčom")), intro, enableToggle,
                     row([NSTextField(labelWithString: L("Služba:")), providerPopup]), baseRow, keyRow,
                     row([keyStatus, keyLink]),
                     row([NSTextField(labelWithString: L("Model:")), modelBox, button(L("Načítať zoznam"), #selector(loadModels))]),
                     row([button(L("Vyskúšať"), #selector(test))]), status, privacy] as [NSView] {
            view.addArrangedSubview(item)
        }
        refresh()
    }

    private var provider: AIAPI.Provider { AIAPI.Provider.allCases[max(0, providerPopup.indexOfSelectedItem)] }

    private func refresh() {
        let p = provider
        baseRow.isHidden = p != .custom
        baseField.stringValue = AIAPI.customBase
        modelBox.stringValue = AIAPI.model(p)
        modelBox.removeAllItems()
        if !p.defaultModel.isEmpty { modelBox.addItem(withObjectValue: p.defaultModel) }
        keyField.stringValue = ""
        if AIAPI.hasKey(p) {
            keyStatus.stringValue = L("✓ Kľúč je uložený v Kľúčenke.")
            keyStatus.textColor = .systemGreen
        } else {
            keyStatus.stringValue = p.needsKey ? L("Kľúč zatiaľ nie je uložený.") : L("Kľúč netreba (len ak ho server vyžaduje).")
            keyStatus.textColor = p.needsKey ? .systemOrange : .secondaryLabelColor
        }
        keyLink.title = p == .custom ? L("Stiahnuť Ollama") : L("Kde získať kľúč")
        status.stringValue = p == .custom
            ? L("Ollama: nainštalujte ju, stiahnite model (napr. ollama pull gemma3) a kliknite Načítať zoznam. Obrázky čítajú len modely, ktoré vedia pozerať (vision).")
            : ""
        status.textColor = .secondaryLabelColor
    }

    @objc private func enableToggled() { AIAPI.enabled = enableToggle.state == .on }

    @objc private func providerChosen() {
        AIAPI.provider = provider
        refresh()
    }

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === baseField { AIAPI.customBase = baseField.stringValue }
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

    @objc private func loadModels() {
        let p = provider
        status.stringValue = L("Načítavam…")
        status.textColor = .secondaryLabelColor
        AIAPI.listModels(provider: p) { [weak self] result in
            guard let self, self.provider == p else { return }
            switch result {
            case .success(let names):
                self.modelBox.removeAllItems()
                self.modelBox.addItems(withObjectValues: names)
                self.status.stringValue = names.isEmpty ? L("Služba nevrátila žiadne modely.") : L("Modelov: \(names.count). Vyberte jeden zo zoznamu.")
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
        AIAPI.send(system: "You are a connection test.", prompt: "Reply with the single word OK.", attachments: [], provider: p) { [weak self] result in
            guard let self else { return }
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
