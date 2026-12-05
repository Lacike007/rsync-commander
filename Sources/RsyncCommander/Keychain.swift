import AppKit
import Security

/// Heslá k serverom v Kľúčenke macOS. Účet je `user@server`.
enum Keychain {
    private static let service = "Rsync Commander"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func get(_ account: String) -> String? {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Či je heslo uložené – bez toho, aby sa prečítalo.
    static func exists(_ account: String) -> Bool {
        var request = query(account)
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        request[kSecReturnAttributes as String] = true
        return SecItemCopyMatching(request as CFDictionary, nil) == errSecSuccess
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

    @discardableResult
    static func delete(_ account: String) -> Bool {
        SecItemDelete(query(account) as CFDictionary) == errSecSuccess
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
        let field = NSSecureTextField(frame: NSRect(x: 0, y: account != nil ? 28 : 0, width: 300, height: 24))
        let save = NSButton(checkboxWithTitle: L("Uložiť do Kľúčenky"), target: nil, action: nil)
        save.frame = NSRect(x: 0, y: 0, width: 300, height: 20)
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: account != nil ? 54 : 24))
        box.addSubview(field)
        if let account {
            // Uloženie ponúkame len pri bežnom hesle k serveru.
            save.state = Keychain.exists(account) ? .on : .off
            box.addSubview(save)
        }
        alert.accessoryView = box
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        guard alert.runKeyed() == .alertFirstButtonReturn else { exit(1) }

        let password = field.stringValue
        if let account, save.state == .on {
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
