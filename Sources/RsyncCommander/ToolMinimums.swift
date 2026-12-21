// Len macOS (CryptoKit, okná).
#if canImport(AppKit)
import AppKit
import CryptoKit
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Najnižšie bezpečné verzie nástrojov z podpísaného manifestu vydania (rsync-commander-update.json, Ed25519).
/// Zabudované minimá (`ToolUpdates.Spec.minimum`) ostávajú dolnou hranicou; manifest ich môže len ZVÝŠIŤ (platí väčšie z oboch).
/// Čítajú sa len z manifestu s platným podpisom a prísne overené: neznáme id nástroja, zlé číslo verzie či dlhý alebo
/// nečistý dôvod = záznam sa zahodí. Zákaz práce (block) smie byť len pri nástrojoch, čo otvárajú cudzie súbory.
/// Staré appky pole `tool_minimums` nepoznajú a ignorujú ho.
enum ToolMinimums {
    static let publicKeyHex = "9bbca8eb2b5735f6ece3b524115ad201f64504799a8eaeca9372c02846c87d52"   // rovnaký ako SelfUpdate.PUBLIC_KEY (Python)
    static let manifestBase = "https://github.com/Lacike007/rsync-commander/releases"
    static let manifestName = "rsync-commander-update.json"
    static let manifestLimit = 64 * 1024

    struct Entry: Equatable {
        var version: [Int]
        var reasonSk = "", reasonEn = ""
        var block = false
    }

    /// id v manifeste → názov nástroja v `ToolUpdates.specs`
    static let ids: [String: String] = ["ghostscript": "Ghostscript", "qpdf": "qpdf", "ffmpeg": "ffmpeg", "7zip": "7-Zip", "mkvtoolnix": "MKVToolNix",
                                        "libreoffice": "LibreOffice", "tesseract": "tesseract", "rsync": "rsync", "rclone": "rclone"]
    static let blockable: Set<String> = ["ghostscript", "qpdf", "ffmpeg", "7zip", "mkvtoolnix", "libreoffice", "tesseract"]
    static func id(forTool name: String) -> String? { ids.first { $0.value == name }?.key }

    // MARK: Rozbor

    /// Dôvod: obyčajný text do 160 znakov bez riadiacich znakov a značiek (<, >, &); inak prázdny.
    static func plainReason(_ value: Any?) -> String {
        guard let text = value as? String, text.count <= 160, !text.contains(where: { $0 == "<" || $0 == ">" || $0 == "&" }),
              !text.unicodeScalars.contains(where: { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format
                                                      || $0.properties.generalCategory == .lineSeparator || $0.properties.generalCategory == .paragraphSeparator }) else { return "" }
        return text.trimmingCharacters(in: .whitespaces)
    }

    static func parseVersion(_ text: String) -> [Int]? {
        guard text.range(of: #"\A[0-9]{1,4}(\.[0-9]{1,4}){0,3}\z"#, options: .regularExpression) != nil else { return nil }
        return text.split(separator: ".").compactMap { Int($0) }
    }

    /// Prísne prečíta pole "tool_minimums" z už overeného manifestu.
    static func parse(_ object: Any?) -> [String: Entry] {
        guard let dictionary = object as? [String: Any] else { return [:] }
        var result: [String: Entry] = [:]
        for (tool, value) in dictionary.sorted(by: { $0.key < $1.key }).prefix(32) {
            guard ids[tool] != nil, let entry = value as? [String: Any], let text = entry["min"] as? String, let version = parseVersion(text) else { continue }
            let block = (entry["block"] as? Bool) == true && blockable.contains(tool)
            result[tool] = Entry(version: version, reasonSk: plainReason(entry["reason_sk"]), reasonEn: plainReason(entry["reason_en"]), block: block)
        }
        return result
    }

    /// Účinné minimum a záznam, ktorý ho zvýšil (nil = platí zabudované). Manifest len zvyšuje: nižšie alebo rovné sa ignoruje.
    static func merge(id: String, builtin: [Int]?, extra: [String: Entry]) -> (minimum: [Int]?, entry: Entry?) {
        guard let entry = extra[id] else { return (builtin, nil) }
        if let builtin, !PDFTools.versionLess(builtin, entry.version) { return (builtin, nil) }
        return (entry.version, entry)
    }

    static func reason(_ entry: Entry, language: String = Lang.current) -> String {
        language == "sk" ? (entry.reasonSk.isEmpty ? entry.reasonEn : entry.reasonSk) : (entry.reasonEn.isEmpty ? entry.reasonSk : entry.reasonEn)
    }

    // MARK: Podpis

    /// Ed25519 podpis (base64) na bajty manifestu, verejným kľúčom v hex.
    static func verify(manifest: Data, signature: Data, keyHex: String = publicKeyHex) -> Bool {
        guard let raw = Data(base64Encoded: String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)), raw.count == 64,
              keyHex.count == 64, let keyData = hexData(keyHex), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else { return false }
        return key.isValidSignature(raw, for: manifest)
    }

    private static func hexData(_ hex: String) -> Data? {
        var data = Data(), index = hex.startIndex
        while index < hex.endIndex {
            let next = hex.index(index, offsetBy: 2)
            guard let byte = UInt8(hex[index..<next], radix: 16) else { return nil }
            data.append(byte)
            index = next
        }
        return data
    }

    /// (verzia vydania, minimá) z manifestu, ak podpis sedí a je to manifest tejto appky; inak nil.
    static func fromManifest(_ manifest: Data, signature: Data, keyHex: String = publicKeyHex) -> (version: String, minimums: [String: Entry])? {
        guard manifest.count <= manifestLimit, verify(manifest: manifest, signature: signature, keyHex: keyHex),
              let object = (try? JSONSerialization.jsonObject(with: manifest)) as? [String: Any],
              object["app"] as? String == "rsync-commander", let version = object["version"] as? String,
              version.range(of: #"\A[0-9]{1,4}(\.[0-9]{1,4}){1,3}\z"#, options: .regularExpression) != nil else { return nil }
        return (version, parse(object["tool_minimums"]))
    }

    static func pack(manifest: Data, signature: Data) -> String {
        let object: [String: String] = ["m": manifest.base64EncodedString(), "s": String(decoding: signature, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)]
        return String(decoding: (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data(), as: UTF8.self)
    }

    /// Uložený text späť na minimá; podpis sa pri KAŽDOM načítaní overí znova, takže upravené nastavenia nič nezmenia.
    static func unpack(_ text: String?, keyHex: String = publicKeyHex) -> (version: String, minimums: [String: Entry])? {
        guard let text, text.utf8.count <= 200 * 1024, let data = text.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: String],
              let m = object["m"], let s = object["s"], let manifest = Data(base64Encoded: m) else { return nil }
        return fromManifest(manifest, signature: Data(s.utf8), keyHex: keyHex)
    }

    /// Číslo verzie vydania ako pole čísel (na porovnanie, aby starší manifest minimá nezmazal).
    private static func numbers(_ version: String) -> [Int] { version.split(separator: ".").compactMap { Int($0) } }

    /// Nový uložený text, ak je `fresh` (manifest, podpis) platný a nie starší než uložený; inak nil.
    static func accept(manifest: Data, signature: Data, stored: String?, keyHex: String = publicKeyHex) -> String? {
        guard let fresh = fromManifest(manifest, signature: signature, keyHex: keyHex) else { return nil }
        if let old = unpack(stored, keyHex: keyHex), PDFTools.versionLess(numbers(fresh.version), numbers(old.version)) { return nil }
        return pack(manifest: manifest, signature: signature)
    }

    // MARK: Stav v appke

    private static let lock = NSLock()
    nonisolated(unsafe) private static var current: [String: Entry] = [:]
    nonisolated(unsafe) private static var warned: Set<String> = []
    private static let storedKey = "toolMinimumsManifest", checkedKey = "lastMinimumsCheck", attemptKey = "lastMinimumsAttempt"

    static var active: [String: Entry] { lock.lock(); defer { lock.unlock() }; return current }
    static func setActive(_ minimums: [String: Entry]) { lock.lock(); current = minimums; lock.unlock() }

    /// Pri štarte: minimá z uloženého (znova overeného) manifestu.
    static func load() {
        setActive(unpack(UserDefaults.standard.string(forKey: storedKey))?.minimums ?? [:])
    }

    /// Minimum pre nástroj: zabudované, zvýšené manifestom (len raz zvýšiť, nikdy znížiť).
    static func effective(toolName: String, builtin: [Int]?) -> (minimum: [Int]?, entry: Entry?) {
        guard let id = id(forTool: toolName) else { return (builtin, nil) }
        return merge(id: id, builtin: builtin, extra: active)
    }

    /// Minimum, pod ktorým sa pri práci s cudzími súbormi nepracuje: zabudované, alebo vyššie z manifestu, ak má block.
    static func blockingMinimum(toolName: String, builtin: [Int]) -> [Int] {
        let merged = effective(toolName: toolName, builtin: builtin)
        if let entry = merged.entry, entry.block, let minimum = merged.minimum { return minimum }
        return builtin
    }

    /// Pri použití funkcie: záznam z manifestu, ak je verzia pod zvýšeným minimom – ale len raz za beh appky pre nástroj.
    static func sessionWarning(toolName: String, installed: [Int], builtin: [Int]?) -> Entry? {
        let merged = effective(toolName: toolName, builtin: builtin)
        lock.lock(); defer { lock.unlock() }
        guard let entry = merged.entry, !installed.isEmpty, ToolUpdates.isTooOld(installed, minimum: merged.minimum), !warned.contains(toolName) else { return nil }
        warned.insert(toolName)
        return entry
    }

    // MARK: Stiahnutie

    /// Zbiera odpoveď, zastaví sa po prekročení limitu a nepustí inú ako https odpoveď so stavom 200.
    private final class Collector: NSObject, URLSessionDataDelegate {
        var data = Data(), failed = false
        let limit: Int
        let done = DispatchSemaphore(value: 0)
        init(limit: Int) { self.limit = limit }
        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            if let http = response as? HTTPURLResponse, http.statusCode == 200, response.url?.scheme == "https",
               response.expectedContentLength <= Int64(limit) { completionHandler(.allow) } else { failed = true; completionHandler(.cancel) }
        }
        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive chunk: Data) {
            data.append(chunk)
            if data.count > limit { failed = true; dataTask.cancel() }
        }
        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            if error != nil { failed = true }
            done.signal()
        }
    }

    /// Stiahne najviac `limit` bajtov z https adresy (aj po presmerovaní len https); nil = chyba, veľa dát alebo nie https.
    /// Blokuje: volať z vlákna na pozadí.
    static func fetch(_ url: URL, limit: Int, timeout: TimeInterval = 20) -> Data? {
        guard url.scheme == "https" else { return nil }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("RsyncCommander", forHTTPHeaderField: "User-Agent")
        let collector = Collector(limit: limit)
        let session = URLSession(configuration: .ephemeral, delegate: collector, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let task = session.dataTask(with: request)
        task.resume()
        if collector.done.wait(timeout: .now() + timeout + 5) == .timedOut { task.cancel(); return nil }
        return collector.failed ? nil : collector.data
    }

    /// Stiahne a overí manifest posledného vydania (na pozadí) a uloží ho. `force`: aj keď dnes už bolo; `allowed`: súhlas používateľa
    /// (kontrola novej verzie alebo týždenná kontrola nástrojov zapnutá). Výsledok (zmenili sa minimá?) príde na hlavnom vlákne.
    static func refreshIfNeeded(force: Bool, allowed: Bool, completion: @escaping (Bool) -> Void) {
        let defaults = UserDefaults.standard
        guard allowed || force else { return }
        if !force {
            guard ToolLatest.weeklyDue(last: defaults.object(forKey: checkedKey) as? Date, now: Date(), interval: 24 * 3600),
                  ToolLatest.weeklyDue(last: defaults.object(forKey: attemptKey) as? Date, now: Date(), interval: 6 * 3600) else { return }   // po neúspechu aspoň 6 h pokoj
        }
        defaults.set(Date(), forKey: attemptKey)
        let stored = defaults.string(forKey: storedKey)
        DispatchQueue.global(qos: .utility).async {
            let base = manifestBase + "/latest/download/" + manifestName
            guard let manifestURL = URL(string: base), let signatureURL = URL(string: base + ".sig"),
                  let manifest = fetch(manifestURL, limit: manifestLimit, timeout: 20),
                  let signature = fetch(signatureURL, limit: 4 * 1024, timeout: 20) else { DispatchQueue.main.async { completion(false) }; return }
            let packed = accept(manifest: manifest, signature: signature, stored: stored)
            DispatchQueue.main.async {
                defaults.set(Date(), forKey: checkedKey)
                if let packed, packed != stored { defaults.set(packed, forKey: storedKey); load(); completion(true) } else { completion(false) }
            }
        }
    }
}
#endif
