import AppKit
import Security

/// Heslá k serverom v Kľúčenke macOS. Účet je `user@server`, pri hesle ku kľúču `key:/cesta`.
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
            print(alert.runModal() == .alertFirstButtonReturn ? "yes" : "no")
            exit(0)
        }

        let isPassphrase = prompt.lowercased().contains("passphrase")
        let account: String
        if isPassphrase, let open = prompt.firstIndex(of: "'"), let close = prompt.lastIndex(of: "'"), open < close {
            account = "key:" + prompt[prompt.index(after: open)..<close]
        } else {
            account = host ?? prompt
        }

        // Uložené heslo použijeme, ale ak sa ssh pýta hneď znova, bolo zlé – vtedy sa opýtame.
        let marker = FileManager.default.temporaryDirectory
            .appendingPathComponent("rsc-askpass-\(abs(account.hashValue))")
        let askedRecently: Bool = {
            guard let date = (try? FileManager.default.attributesOfItem(atPath: marker.path))?[.modificationDate] as? Date
            else { return false }
            return Date().timeIntervalSince(date) < 10
        }()
        if !askedRecently, let stored = Keychain.get(account) {
            FileManager.default.createFile(atPath: marker.path, contents: nil)
            print(stored)
            exit(0)
        }

        let alert = makeAlert()
        alert.messageText = isPassphrase ? L("Heslo ku kľúču") : L("Heslo pre \(host ?? "server")")
        alert.informativeText = askedRecently ? L("Uložené heslo server neprijal.") + "\n" + prompt : prompt
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 28, width: 300, height: 24))
        let save = NSButton(checkboxWithTitle: L("Uložiť do Kľúčenky"), target: nil, action: nil)
        save.frame = NSRect(x: 0, y: 0, width: 300, height: 20)
        save.state = Keychain.get(account) != nil ? .on : .off
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 54))
        box.addSubview(field)
        box.addSubview(save)
        alert.accessoryView = box
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: L("Zrušiť"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { exit(1) }

        let password = field.stringValue
        if save.state == .on {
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
