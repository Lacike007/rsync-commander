// Len macOS: šifrovanie cez CryptoKit a CommonCrypto, heslá z Kľúčenky, okná AppKitu.
#if canImport(AppKit)
import AppKit
import CommonCrypto
import CryptoKit

/// Export a import obľúbených položiek do jedného zašifrovaného súboru (`.rscfav`).
///
/// Súbor je JSON obálka s náhodnou soľou a zašifrovaným obsahom: kľúč sa z hesla odvodí cez scrypt
/// (N = 2^17, r = 8, p = 1, 128 MB pamäte; staršie súbory verzie 1 cez PBKDF2-HMAC-SHA256),
/// obsah šifruje AES-256-GCM (overuje aj, že súbor nikto nezmenil).
/// Bez hesla sa zo súboru nedá prečítať nič okrem toho, že je to export z Rsync Commandera.
enum FavoritesTransfer {
    static let fileExtension = "rscfav"
    private static let format = "rscommander-favorites"
    private static let iterations = 600_000
    private static let scryptN = 1 << 17, scryptR = 8, scryptP = 1
    /// Najkratšie heslo; s uloženými heslami k serverom vnútri dlhšie.
    static let minimumPassword = 6
    static let minimumPasswordWithSecrets = 8

    struct Item: Codable, Equatable {
        var path: String
        var name: String?
        var color: Int?
        var icon: String?
        /// Port a súbor s kľúčom patria k serveru (`user@server`).
        var port: Int?
        var key: String?
        /// Heslo k serveru z Kľúčenky – len ak si to používateľ pri exporte vyžiadal.
        var password: String?
    }

    struct Payload: Codable, Equatable {
        var items: [Item]
    }

    private struct Envelope: Codable {
        var format: String
        var version: Int
        var kdf: String
        var iterations: Int?
        var n: Int?
        var r: Int?
        var p: Int?
        var salt: String
        var data: String
    }

    enum Failure: Error {
        case notOurFile, wrongPassword, unsupported
    }

    // MARK: - Šifrovanie

    private static func key(password: String, salt: Data, iterations: Int) -> SymmetricKey? {
        var derived = [UInt8](repeating: 0, count: 32)
        let bytes = Array(password.utf8)
        let status = salt.withUnsafeBytes { saltBytes in
            bytes.withUnsafeBufferPointer { pass in
                pass.withMemoryRebound(to: CChar.self) { chars in
                    CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), chars.baseAddress, bytes.count,
                                         saltBytes.bindMemory(to: UInt8.self).baseAddress, salt.count,
                                         CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), UInt32(iterations), &derived, derived.count)
                }
            }
        }
        return status == kCCSuccess ? SymmetricKey(data: derived) : nil
    }

    private static func scryptKey(password: String, salt: Data, n: Int, r: Int, p: Int) -> SymmetricKey? {
        Scrypt.derive(password: Array(password.utf8), salt: Array(salt), n: n, r: r, p: p, length: 32).map { SymmetricKey(data: $0) }
    }

    private static func associated(_ version: Int) -> Data { Data("\(format)-v\(version)".utf8) }

    /// `version` 1 (PBKDF2) zostáva len pre test, že staršie súbory sa dajú stále prečítať.
    static func encrypt(_ payload: Payload, password: String, version: Int = 2) throws -> Data {
        var salt = Data(count: 16)
        let status = salt.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 16, $0.baseAddress!) }
        guard status == errSecSuccess,
              let key = version == 1 ? key(password: password, salt: salt, iterations: iterations)
                                     : scryptKey(password: password, salt: salt, n: scryptN, r: scryptR, p: scryptP)
        else { throw Failure.unsupported }
        let sealed = try AES.GCM.seal(try JSONEncoder().encode(payload), using: key, authenticating: associated(version))
        guard let combined = sealed.combined else { throw Failure.unsupported }
        let envelope = version == 1
            ? Envelope(format: format, version: 1, kdf: "pbkdf2-hmac-sha256", iterations: iterations,
                       salt: salt.base64EncodedString(), data: combined.base64EncodedString())
            : Envelope(format: format, version: 2, kdf: "scrypt", n: scryptN, r: scryptR, p: scryptP,
                       salt: salt.base64EncodedString(), data: combined.base64EncodedString())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(envelope)
    }

    static func decrypt(_ data: Data, password: String) throws -> Payload {
        guard data.count <= 8 * 1024 * 1024, let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
              envelope.format == format else { throw Failure.notOurFile }
        guard let salt = Data(base64Encoded: envelope.salt), (8...64).contains(salt.count),
              let combined = Data(base64Encoded: envelope.data) else { throw Failure.unsupported }
        // Parametre berieme zo súboru len v rozumných medziach, aby nás podvrhnutý súbor nezamestnal
        // na hodiny ani nezahltil pamäť (scrypt najviac 1 GB).
        let key: SymmetricKey?
        switch (envelope.version, envelope.kdf) {
        case (1, "pbkdf2-hmac-sha256"):
            guard let rounds = envelope.iterations, (100_000...5_000_000).contains(rounds) else { throw Failure.unsupported }
            key = self.key(password: password, salt: salt, iterations: rounds)
        case (2, "scrypt"):
            guard let n = envelope.n, let r = envelope.r, let p = envelope.p, (1 << 14...1 << 20).contains(n), n & (n - 1) == 0,
                  (1...16).contains(r), (1...4).contains(p), 128 * n * r <= 1 << 30 else { throw Failure.unsupported }
            key = scryptKey(password: password, salt: salt, n: n, r: r, p: p)
        default:
            throw Failure.unsupported
        }
        guard let key, let box = try? AES.GCM.SealedBox(combined: combined),
              let plain = try? AES.GCM.open(box, using: key, authenticating: associated(envelope.version)) else { throw Failure.wrongPassword }
        guard let payload = try? JSONDecoder().decode(Payload.self, from: plain) else { throw Failure.unsupported }
        return payload
    }

    /// Orientačná sila hesla v bitoch: dĺžka × log2 počtu možných znakov podľa toho, aké druhy znakov
    /// heslo obsahuje (číslice, malé, veľké písmená, ostatné, mimo ASCII). Opakovania ju znižujú.
    static func strengthBits(_ password: String) -> Double {
        var pool = 0
        let scalars = password.unicodeScalars
        if scalars.contains(where: { ("0"..."9").contains($0) }) { pool += 10 }
        if scalars.contains(where: { ("a"..."z").contains($0) }) { pool += 26 }
        if scalars.contains(where: { ("A"..."Z").contains($0) }) { pool += 26 }
        if scalars.contains(where: { $0.isASCII && !CharacterSet.alphanumerics.contains($0) }) { pool += 33 }
        if scalars.contains(where: { !$0.isASCII }) { pool += 100 }
        guard pool > 0 else { return 0 }
        // Rovnaké znaky za sebou („aaaa“, „1111“) sa počítajú raz.
        var length = 0
        var previous: Unicode.Scalar?
        for scalar in scalars where scalar != previous { length += 1; previous = scalar }
        return Double(length) * log2(Double(pool))
    }

    /// Pod touto hranicou appka upozorní, že heslo je slabé (zabrániť v tom nebráni).
    static let weakBits = 60.0

    // MARK: - Obsah

    private static func host(of path: String) -> String? { RemoteLocation(path)?.host }

    /// Servery v obľúbených, ktoré majú heslo uložené v Kľúčenke (zisťuje sa bez čítania hesla).
    static var hostsWithPassword: [String] {
        Array(Set(Preferences.favorites.compactMap { host(of: $0) })).filter { Keychain.exists($0) }.sorted()
    }

    static func collect(includePasswords: Bool) -> Payload {
        let names = Preferences.favoriteNames, colors = Preferences.favoriteColors, icons = Preferences.favoriteIcons
        var passwords: [String: String] = [:]
        if includePasswords {
            for host in hostsWithPassword { passwords[host] = Keychain.get(host) }
        }
        return Payload(items: Preferences.favorites.map { path in
            let host = host(of: path)
            return Item(path: path, name: names[path], color: colors[path], icon: icons[path],
                        port: host.flatMap { SSH.port(for: $0) }, key: host.flatMap { SSH.keyFile(for: $0) },
                        password: host.flatMap { passwords[$0] })
        })
    }

    /// Položka zo súboru po kontrole; `nil`, ak sa nedá bezpečne prevziať. Súbor je cudzí vstup:
    /// adresa servera musí byť bežný názov, cesta riadna cesta, ostatné v rozumných medziach.
    /// Cesta v domovskom priečinku na inom počítači (`/Users/meno/…` na macOS, `/home/meno/…` na Linuxe,
    /// `C:\\Users\\meno\\…` na Windowse) preložená na domovský priečinok tu. Iné cesty ostanú tak.
    static func localHomePath(_ path: String, home: String = NSHomeDirectory()) -> String {
        let pattern = #"^(?:/Users/[^/]+|/home/[^/]+|[A-Za-z]:[\\/]Users[\\/][^\\/]+)(?=$|[\\/])(.*)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: path, range: NSRange(path.startIndex..., in: path)),
              let rest = Range(match.range(at: 1), in: path) else { return path }
        return home + path[rest].replacingOccurrences(of: "\\", with: "/")
    }

    static func sanitized(_ original: Item) -> Item? {
        // Export môže byť z iného počítača aj systému: priečinky a kľúče v tamojšom domovskom priečinku
        // sa prekladajú na ten tu.
        var item = original
        guard !CloudAddress.isCloud(item.path) else { return nil }   // cloud:// sa medzi obľúbené nikdy nedostane (ani importom)
        // Cesta z Windowsu („C:\Users\meno\Desktop“) má dvojbodku pred lomkou, takže by inde vyzerala ako
        // server „C“. Preto sa najprv preloží; čo na tomto systéme nemá obdobu (iný disk, sieťová cesta), sa nepridá.
        let windowsLocal = item.path.hasPrefix("\\\\")
            || item.path.range(of: #"^[A-Za-z]:\\"#, options: .regularExpression) != nil
            || localHomePath(item.path) != item.path && Platform.looksLikeWindowsLocal(item.path)
        if windowsLocal && !Platform.isWindows {
            let translated = localHomePath(item.path)
            guard translated != item.path else { return nil }
            item.path = translated
        } else if !RsyncCommand.isRemote(item.path) { item.path = localHomePath(item.path) }
        item.key = item.key.map { localHomePath($0) }
        func plain(_ text: String?, limit: Int) -> String? {
            guard let text, !text.isEmpty, text.count <= limit,
                  !text.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7f }) else { return nil }
            return text
        }
        guard plain(item.path, limit: 2048) != nil, RsyncCommand.isSafeExternalPath(item.path) else { return nil }
        let remote = RsyncCommand.isRemote(item.path)
        var clean = Item(path: remote ? (RemoteLocation(item.path)?.full ?? item.path)
                                      : URL(fileURLWithPath: item.path, isDirectory: true).standardizedFileURL.path)
        // Priečinok, ktorý na tomto počítači nie je (napr. z iného systému), sa nepridá.
        if !remote, !answer(clean.path, { RsyncCommand.isDirectory($0) }) { return nil }
        clean.name = plain(item.name, limit: 200)
        clean.color = item.color.flatMap { (1...FavoriteMark.colors.count).contains($0) ? $0 : nil }
        clean.icon = plain(item.icon, limit: 16).map { FavoriteMark.icon(from: $0) }.flatMap { $0.isEmpty ? nil : $0 }
        if remote {
            clean.port = item.port.flatMap { (1...65535).contains($0) ? $0 : nil }
            // Kľúč je cesta k súboru na tomto Macu; nič, čo by ssh vzalo ako prepínač.
            // Kľúč platí, len ak ten súbor na tomto počítači naozaj je.
            clean.key = plain(item.key, limit: 1024).flatMap {
                ($0.hasPrefix("/") || $0.hasPrefix("~/")) && SSH.isSafeKeyPath($0)
                    && answer(($0 as NSString).expandingTildeInPath, { FileManager.default.fileExists(atPath: $0) }) ? $0 : nil
            }
            clean.password = item.password.flatMap { $0.isEmpty || $0.count > 1024 || $0.contains("\n") || $0.contains("\0") ? nil : $0 }
        }
        return clean
    }

    /// Otázka na disk pri importe. Disk mimo systémového, ktorý neodpovie, sa berie ako „áno“ (položka sa
    /// pridá) a ďalšie cesty na ňom sa už neskúšajú, aby okno nestálo pri každej.
    private static func answer(_ path: String, _ question: @escaping (String) -> Bool) -> Bool {
        #if canImport(AppKit)
        guard let root = PathProbe.outsideRoot(path) else { return question(path) }
        if let asked = silentDisks[root], Date().timeIntervalSince(asked) < 60 { return true }
        if let value = PathProbe.ask(path, { question(path) }) { return value }
        silentDisks[root] = Date()
        return true
        #else
        return question(path)
        #endif
    }

    private static var silentDisks: [String: Date] = [:]

    struct Outcome {
        var added = 0, existing = 0, skipped = 0, passwords = 0
    }

    /// Prevezme položky: nové pridá, existujúce nechá tak, ako sú. Port, kľúč a heslo sa nastavia
    /// len tam, kde server ešte žiadne nemá – import nič existujúce neprepíše.
    static func apply(_ payload: Payload, withPasswords: Bool) -> Outcome {
        var outcome = Outcome()
        var favorites = Preferences.favorites
        var names = Preferences.favoriteNames, colors = Preferences.favoriteColors, icons = Preferences.favoriteIcons
        for raw in payload.items.prefix(2000) {
            guard let item = sanitized(raw) else {
                outcome.skipped += 1
                continue
            }
            if favorites.contains(item.path) {
                outcome.existing += 1
            } else {
                favorites.append(item.path)
                names[item.path] = item.name
                colors[item.path] = item.color
                icons[item.path] = item.icon
                outcome.added += 1
            }
            guard let host = host(of: item.path) else { continue }
            if let port = item.port, SSH.port(for: host) == nil { SSH.setPort(port, for: host) }
            if let key = item.key, SSH.keyFile(for: host) == nil { SSH.setKeyFile(key, for: host) }
            if withPasswords, PasswordPolicy.savedPasswordsAllowed, let password = item.password, !Keychain.exists(host),
               Keychain.set(password, for: host) {
                outcome.passwords += 1
            }
        }
        Preferences.favorites = favorites
        Preferences.favoriteNames = names
        Preferences.favoriteColors = colors
        Preferences.favoriteIcons = icons
        return outcome
    }

    // MARK: - Okná

    private static func message(_ title: String, _ text: String, style: NSAlert.Style = .informational) {
        let alert = NSAlert()
        alert.alertStyle = style
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        _ = alert.runKeyed()
    }

    /// Spýta sa na heslo k súboru a uloží export. Vráti true, ak sa súbor zapísal.
    @discardableResult
    static func runExport() -> Bool {
        let withSecrets = hostsWithPassword
        let password = NSSecureTextField(string: ""), again = NSSecureTextField(string: "")
        password.placeholderString = L("heslo alebo číselný kód")
        again.placeholderString = L("to isté ešte raz")
        let secrets = NSButton(checkboxWithTitle: L("Pribaliť aj heslá k serverom uložené v Kľúčenke (\(withSecrets.count))"), target: nil, action: nil)
        secrets.isHidden = withSecrets.isEmpty
        let note = NSTextField(wrappingLabelWithString: L("Krátky číselný kód sa dá uhádnuť skúšaním. Ak súbor pôjde cez internet alebo budú v ňom heslá k serverom, použite dlhšie heslo."))
        note.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        note.textColor = .secondaryLabelColor
        let column = NSStackView(views: [password, again, secrets, note])
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 8
        // NSAlert dáva doplnok o 4 body vľavo od textu; s týmto okrajom polia začínajú presne pod textom
        // a modrý rámik okolo poľa s kurzorom má miesto.
        column.edgeInsets = NSEdgeInsets(top: 4, left: 4, bottom: 0, right: 4)
        for view in [password, again, note] as [NSView] { view.widthAnchor.constraint(equalToConstant: 332).isActive = true }
        // Výška sa meria až s poznámkou zalomenou na túto šírku. Inak by vyšla na jeden riadok poznámky,
        // okno by bolo nižšie a horné pole s heslom by sa pri prvom zobrazení odrezalo.
        note.preferredMaxLayoutWidth = 332
        column.layoutSubtreeIfNeeded()
        column.setFrameSize(NSSize(width: 340, height: column.fittingSize.height))

        var chosen = ""
        while true {
            let alert = NSAlert()
            alert.messageText = L("Exportovať obľúbené")
            alert.informativeText = L("Do súboru pôjdu obľúbené priečinky a servery s názvami, farbami, ikonami, portmi a cestami ku kľúčom. Súbor sa zašifruje heslom, ktoré si teraz zvolíte – pri importe ho bude treba zadať.")
            alert.accessoryView = column
            alert.addButton(withTitle: L("Exportovať"))
            alert.addButton(withTitle: L("Zrušiť"))
            alert.window.initialFirstResponder = password
            guard alert.runKeyed() == .alertFirstButtonReturn else { return false }
            let minimum = secrets.state == .on ? minimumPasswordWithSecrets : minimumPassword
            if password.stringValue != again.stringValue {
                message(L("Heslá sa nezhodujú"), L("Napíšte to isté heslo do oboch polí."), style: .warning)
            } else if password.stringValue.count < minimum {
                message(L("Heslo je príliš krátke"), secrets.state == .on
                        ? L("S heslami k serverom vnútri musí mať heslo aspoň \(minimumPasswordWithSecrets) znakov.")
                        : L("Heslo alebo kód musí mať aspoň \(minimumPassword) znakov."), style: .warning)
            } else if strengthBits(password.stringValue) < weakBits {
                let warning = NSAlert()
                warning.alertStyle = .warning
                warning.messageText = L("Heslo je slabé")
                warning.informativeText = L("Ak sa súbor dostane do cudzích rúk, také heslo sa dá uhádnuť skúšaním. Bezpečnejšie je aspoň 12 znakov s malými aj veľkými písmenami, číslicami a inými znakmi, alebo niekoľko náhodných slov za sebou.")
                warning.addButton(withTitle: L("Zmeniť heslo"))
                warning.addButton(withTitle: L("Použiť aj tak"))
                if warning.runKeyed() == .alertSecondButtonReturn {
                    chosen = password.stringValue
                    break
                }
            } else {
                chosen = password.stringValue
                break
            }
        }

        let save = NSSavePanel()
        save.nameFieldStringValue = L("Rsync Commander – obľúbené") + "." + fileExtension
        save.canCreateDirectories = true
        guard save.runModal() == .OK, let url = save.url else { return false }
        do {
            // Heslá z Kľúčenky sa čítajú až teraz, keď je isté, že sa súbor naozaj uloží.
            let payload = collect(includePasswords: secrets.state == .on)
            let data = try encrypt(payload, password: chosen)
            try data.write(to: url, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
            let included = payload.items.filter { $0.password != nil }.count
            message(L("Obľúbené sú exportované"),
                    L("Položiek: \(payload.items.count), z toho s heslom k serveru: \(included).\n\(url.path)"))
            return true
        } catch {
            message(L("Export sa nepodaril"), error.localizedDescription, style: .warning)
            return false
        }
    }

    /// Vyberie súbor, vypýta si heslo a prevezme položky. Vráti true, ak sa niečo zmenilo.
    @discardableResult
    static func runImport() -> Bool {
        let open = NSOpenPanel()
        open.canChooseDirectories = false
        open.allowsMultipleSelection = false
        open.prompt = L("Importovať")
        guard open.runModal() == .OK, let url = open.url else { return false }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size > 0, size <= 8 * 1024 * 1024, let data = try? Data(contentsOf: url) else {
            message(L("Súbor sa nedá prečítať"), L("Vyberte súbor s exportom obľúbených (.rscfav)."), style: .warning)
            return false
        }

        var payload: Payload?
        var wrong = false
        while payload == nil {
            // Pole v ráme s okrajom 4 body: začína pod textom a rámik okolo neho sa neodreže (ako pri exporte).
            let field = { let field = NSSecureTextField(string: ""); field.frame = NSRect(x: 4, y: 4, width: 300, height: 24); return field }()
            field.placeholderString = L("heslo alebo číselný kód")
            let frame = NSView(frame: NSRect(x: 0, y: 0, width: 308, height: 32))
            frame.addSubview(field)
            let alert = NSAlert()
            alert.messageText = wrong ? L("Nesprávne heslo") : L("Heslo k súboru")
            alert.informativeText = wrong ? L("S týmto heslom sa súbor nedá otvoriť. Skúste to znova.")
                : L("Zadajte heslo alebo kód, ktorým bol export zašifrovaný.")
            alert.accessoryView = frame
            alert.addButton(withTitle: L("Otvoriť"))
            alert.addButton(withTitle: L("Zrušiť"))
            alert.window.initialFirstResponder = field
            guard alert.runKeyed() == .alertFirstButtonReturn else { return false }
            do {
                payload = try decrypt(data, password: field.stringValue)
            } catch Failure.wrongPassword {
                wrong = true
            } catch Failure.notOurFile {
                message(L("Toto nie je export obľúbených"), L("Vyberte súbor, ktorý vytvoril Rsync Commander cez Exportovať…"), style: .warning)
                return false
            } catch {
                message(L("Súbor sa nedá použiť"), L("Export je poškodený alebo ho vytvorila novšia verzia appky."), style: .warning)
                return false
            }
        }
        guard let payload else { return false }

        let usable = payload.items.compactMap { sanitized($0) }
        let secrets = usable.filter { $0.password != nil }.count
        let confirm = NSAlert()
        confirm.messageText = L("Importovať obľúbené?")
        confirm.informativeText = L("Položiek v súbore: \(usable.count). Pridajú sa tie, ktoré ešte nemáte; existujúce položky, porty, kľúče ani heslá sa neprepíšu.")
        let keep = NSButton(checkboxWithTitle: L("Uložiť do Kľúčenky aj heslá k serverom zo súboru (\(secrets))"), target: nil, action: nil)
        keep.sizeToFit()
        if secrets > 0 { confirm.accessoryView = keep }
        confirm.addButton(withTitle: L("Importovať"))
        confirm.addButton(withTitle: L("Zrušiť"))
        guard confirm.runKeyed() == .alertFirstButtonReturn else { return false }

        let outcome = apply(payload, withPasswords: secrets > 0 && keep.state == .on)
        var lines = [L("Pridané: \(outcome.added)"), L("Už ste mali: \(outcome.existing)")]
        if outcome.passwords > 0 { lines.append(L("Heslá uložené do Kľúčenky: \(outcome.passwords)")) }
        if outcome.skipped > 0 { lines.append(L("Preskočené (neplatná adresa alebo cesta): \(outcome.skipped)")) }
        message(L("Import je hotový"), lines.joined(separator: "\n"))
        return outcome.added > 0
    }
}
#endif
