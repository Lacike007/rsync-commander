// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import Foundation

/// Prenos uložených miest z FileZilly (Site Manager) do obľúbených.
enum FileZillaImport {
    struct Site {
        var name = ""
        var host = ""
        var port = 22
        var protocolCode = 0
        var user = ""
        var password: String?
        var keyFile: String?
        var remoteDir: String?
    }

    struct Outcome {
        /// Názvy prenesených miest.
        var imported: [String] = []
        /// Miesta, ktoré už v obľúbených boli (nastavenia sa im aktualizovali).
        var updated: [String] = []
        /// (názov, dôvod)
        var skipped: [(String, String)] = []
        var warnings: [String] = []
        var passwords = 0
    }

    static var siteManagerURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/filezilla/sitemanager.xml")
    }

    static var isAvailable: Bool {
        FileManager.default.fileExists(atPath: siteManagerURL.path)
    }

    static func load() throws -> [Site] {
        let document = try XMLDocument(contentsOf: siteManagerURL, options: [.nodeLoadExternalEntitiesNever])
        let nodes = try document.nodes(forXPath: "//Server")
        return nodes.compactMap { node -> Site? in
            guard let element = node as? XMLElement else { return nil }
            func text(_ name: String) -> String {
                element.elements(forName: name).first?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            }
            var site = Site()
            site.name = text("Name")
            site.host = text("Host")
            // Port mimo 1…65535 nahradí predvolený.
            site.port = Int(text("Port")).flatMap { (1...65535).contains($0) ? $0 : nil } ?? 22
            site.protocolCode = Int(text("Protocol")) ?? 0
            site.user = text("User")
            if let pass = element.elements(forName: "Pass").first, let raw = pass.stringValue, !raw.isEmpty {
                if pass.attribute(forName: "encoding")?.stringValue == "base64" {
                    site.password = Data(base64Encoded: raw.trimmingCharacters(in: .whitespacesAndNewlines))
                        .flatMap { String(data: $0, encoding: .utf8) }
                } else {
                    site.password = raw
                }
            }
            let key = text("Keyfile")
            site.keyFile = key.isEmpty ? nil : key
            site.remoteDir = decodeRemoteDir(text("RemoteDir"))
            // Cesta s novým riadkom či riadiacim znakom by sa do príkazov nemala dostať: server sa preskočí.
            if let dir = site.remoteDir, dir.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
                return nil
            }
            return site.host.isEmpty ? nil : site
        }
    }

    /// FileZilla ukladá cestu ako "1 0 4 home 3 web": typ, dĺžka prefixu, potom dvojice dĺžka + časť.
    static func decodeRemoteDir(_ raw: String) -> String? {
        let chars = Array(raw)
        var index = 0
        func readInt() -> Int? {
            var digits = ""
            while index < chars.count, chars[index].isNumber { digits.append(chars[index]); index += 1 }
            if index < chars.count, chars[index] == " " { index += 1 }
            return Int(digits)
        }
        func readText(_ length: Int) -> String? {
            guard length >= 0, length <= chars.count - index else { return nil }   // index + length by mohlo pretiecť
            let text = String(chars[index..<(index + length)])
            index += length
            if index < chars.count, chars[index] == " " { index += 1 }
            return text
        }
        guard !raw.isEmpty, readInt() != nil, let prefixLength = readInt() else { return nil }
        if prefixLength > 0 { _ = readText(prefixLength) }
        var parts: [String] = []
        while index < chars.count {
            guard let length = readInt(), let part = readText(length) else { return nil }
            parts.append(part)
        }
        return "/" + parts.joined(separator: "/")
    }

    static func run(includePasswords: Bool) -> Outcome {
        var outcome = Outcome()
        let sites: [Site]
        do {
            sites = try load()
        } catch {
            outcome.warnings.append(error.localizedDescription)
            return outcome
        }

        var favorites = Preferences.favorites
        var names = Preferences.favoriteNames
        for site in sites {
            let label = site.name.isEmpty ? site.host : site.name
            guard site.protocolCode == 1 else {
                // 0 = FTP, 3/4 = FTPS, ostatné sú cloudové úložiská.
                let kind = [0: "FTP", 3: "FTPS", 4: "FTPS", 6: "FTP"][site.protocolCode] ?? "protocol \(site.protocolCode)"
                outcome.skipped.append((label, L("\(kind) – rsync vie len SSH/SFTP")))
                continue
            }
            let hostKey = site.user.isEmpty ? site.host : "\(site.user)@\(site.host)"
            guard SSH.isValidHost(hostKey), !site.user.contains("@") else {
                outcome.skipped.append((label, L("neplatný názov servera alebo používateľa")))
                continue
            }
            SSH.setPort(site.port, for: hostKey)

            if let key = site.keyFile {
                if !FileManager.default.fileExists(atPath: (key as NSString).expandingTildeInPath) {
                    outcome.warnings.append(L("\(label): kľúčový súbor sa nenašiel (\(key))"))
                } else if SSH.isPuTTYKey(key) {
                    outcome.warnings.append(L("\(label): kľúč je vo formáte PuTTY (.ppk), ktorý ssh nevie čítať – treba ho previesť"))
                } else {
                    SSH.setKeyFile(key, for: hostKey)
                }
            }

            let raw = "\(hostKey):\(site.remoteDir ?? "")"
            let location = RemoteLocation(raw)?.full ?? raw
            if favorites.contains(location) {
                outcome.updated.append(label)
            } else {
                favorites.append(location)
                outcome.imported.append(label)
            }
            if !site.name.isEmpty { names[location] = site.name }

            if includePasswords, PasswordPolicy.savedPasswordsAllowed, let password = site.password, !password.isEmpty {
                if Keychain.set(password, for: hostKey) { outcome.passwords += 1 }
            }
        }
        Preferences.favorites = favorites
        Preferences.favoriteNames = names
        return outcome
    }
}
#endif
