// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit
import Security

/// Heslá k serverom v Kľúčenke macOS. Účet je `user@server`.
enum Keychain {
    private static let service = "Rsync Commander"
    /// Vo verziách 2.5 a 2.6 sa appka volala RS Commander; heslo uložené pod tým menom sa pri prvom
    /// použití presunie pod súčasné. Má prednosť pred heslom pod súčasným menom, lebo to môže byť
    /// zvyšok z verzie 2.4 (vtedy sa appka volala rovnako ako dnes).
    private static let legacyService = "RS Commander"
    /// Heslo ku konfigurácii cloudu (Python strana, účet `cloud-rclone-config`) nie je heslo k serveru: nikde sa neukazuje
    /// a „Zmazať všetky uložené heslá“ ho nezmaže (inak by sa cloudové úložiská stali nečitateľnými).
    static let cloudConfigAccount = "cloud-rclone-config"

    private static func query(_ account: String, service: String = service) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    private static func read(_ account: String, service: String) -> String? {
        var request = query(account, service: service)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func get(_ account: String) -> String? {
        if let moved = read(account, service: legacyService) {
            if set(moved, for: account) { SecItemDelete(query(account, service: legacyService) as CFDictionary) }
            return moved
        }
        return read(account, service: service)
    }

    /// Či je heslo uložené – bez toho, aby sa prečítalo.
    static func exists(_ account: String) -> Bool {
        [service, legacyService].contains { name in
            var request = query(account, service: name)
            request[kSecMatchLimit as String] = kSecMatchLimitOne
            request[kSecReturnAttributes as String] = true
            return SecItemCopyMatching(request as CFDictionary, nil) == errSecSuccess
        }
    }

    @discardableResult
    static func set(_ password: String, for account: String) -> Bool {
        let data = Data(password.utf8)
        let update = SecItemUpdate(query(account) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        var item = query(account)
        item[kSecValueData as String] = data
        item[kSecAttrLabel as String] = "Rsync Commander: \(account)"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    /// Zmaže všetky uložené heslá k serverom z Kľúčenky tohto používateľa (aj pod starým menom appky).
    /// API kľúče k AI (účet „ai-api:…“) a heslo ku konfigurácii cloudu ostanú. Vráti počet zmazaných.
    @discardableResult
    static func deleteServerPasswords() -> Int {
        var removed = 0
        for name in [service, legacyService] {
            var request: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                          kSecAttrService as String: name,
                                          kSecMatchLimit as String: kSecMatchLimitAll,
                                          kSecReturnAttributes as String: true]
            var found: CFTypeRef?
            guard SecItemCopyMatching(request as CFDictionary, &found) == errSecSuccess,
                  let items = found as? [[String: Any]] else { continue }
            for item in items {
                guard let account = item[kSecAttrAccount as String] as? String, isServerAccount(account) else { continue }
                request = query(account, service: name)
                if SecItemDelete(request as CFDictionary) == errSecSuccess { removed += 1 }
            }
        }
        return removed
    }

    /// Účet je heslo k serveru (nie kľúč AI ani heslo ku konfigurácii cloudu).
    static func isServerAccount(_ account: String) -> Bool {
        !account.hasPrefix("ai-api:") && account != cloudConfigAccount
    }

    @discardableResult
    static func delete(_ account: String) -> Bool {
        let new = SecItemDelete(query(account) as CFDictionary) == errSecSuccess
        let old = SecItemDelete(query(account, service: legacyService) as CFDictionary) == errSecSuccess
        return new || old
    }
}

/// Režim `--askpass`: ssh túto appku zavolá, keď potrebuje heslo, heslo ku kľúču alebo
/// potvrdenie kľúča servera. Odpoveď sa vypíše na štandardný výstup.
enum Askpass {
    static func run(prompt: String) -> Never {
        let host = ProcessInfo.processInfo.environment["RSC_HOST"]

        // Potvrdenie neznámeho servera.
        if prompt.contains("(yes/no") {
            let alert = makeAlert()
            alert.messageText = L("Dôverovať tomuto serveru?")
            alert.informativeText = prompt
            alert.addButton(withTitle: L("Áno, pripojiť"))
            alert.addButton(withTitle: L("Zrušiť"))
            print(alert.runKeyed() == .alertFirstButtonReturn ? "yes" : "no")
            exit(0)
        }

        // Text výzvy môže pri niektorých spôsoboch prihlásenia určiť server. Uložené heslo preto
        // vydáme iba na presnú výzvu, ktorú ssh samo skladá pre tento server ("user@server's password:").
        // Na čokoľvek iné (heslo ku kľúču, vlastné otázky servera) sa vždy pýtame používateľa
        // a nič neukladáme – heslá ku kľúčom si ssh v macOS ukladá samo (UseKeychain).
        let trimmed = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        var account: String?
        if let host, !host.isEmpty {
            let expected = host.contains("@") ? "\(host)'s password:" : "@\(host)'s password:"
            let matches = host.contains("@") ? trimmed == expected
                : (trimmed.hasSuffix(expected) && !trimmed.dropLast(expected.count).contains(" "))
            if matches { account = host }
        }
        let isPassphrase = account == nil && trimmed.lowercased().hasPrefix("enter passphrase for key")

        // Uložené heslo si tento proces z Kľúčenky neberie sám – inak by ho vydal každému, kto appku
        // spustí s --askpass. Vypýta si ho od procesu, ktorý ssh spustil (AskpassBroker). Ak sa ssh
        // pýta s tým istým kľúčom znova, uložené heslo bolo zlé – vtedy sa opýtame používateľa.
        var askedRecently = false
        if account != nil {
            switch AskpassBroker.ask() {
            case .password(let stored):
                print(stored)
                exit(0)
            case .rejected:
                askedRecently = true
            case .none:
                break
            }
        }

        let alert = makeAlert()
        if account != nil {
            alert.messageText = L("Heslo pre \(host ?? "server")")
        } else if isPassphrase {
            alert.messageText = L("Heslo ku kľúču")
        } else {
            alert.messageText = L("Server \(host ?? "") sa pýta")
        }
        alert.informativeText = askedRecently ? L("Uložené heslo server neprijal.") + "\n" + prompt : prompt
        // Uloženie do Kľúčenky sa ponúka len pri bežnom hesle k serveru a keď ho správca nezakázal.
        let offerSave = account != nil && PasswordPolicy.savedPasswordsAllowed
        let field = { let field = NSSecureTextField(string: ""); field.frame = NSRect(x: 0, y: offerSave ? 28 : 0, width: 300, height: 24); return field }()
        let save = NSButton(checkboxWithTitle: L("Uložiť do Kľúčenky"), target: nil, action: nil)
        save.frame = NSRect(x: 0, y: 0, width: 300, height: 20)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: offerSave ? 54 : 24))
        box.addSubview(field)
        if let account, offerSave {
            save.state = Keychain.exists(account) ? .on : .off
            box.addSubview(save)
        }
        alert.accessoryView = box
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        guard alert.runKeyed() == .alertFirstButtonReturn else { exit(1) }

        let password = field.stringValue
        if let account, save.state == .on, PasswordPolicy.savedPasswordsAllowed {
            Keychain.set(password, for: account)
        }
        print(password)
        exit(0)
    }

    private static func makeAlert() -> NSAlert {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.window.level = .floating
        return alert
    }
}
#endif
