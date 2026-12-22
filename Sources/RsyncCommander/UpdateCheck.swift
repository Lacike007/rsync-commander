#if canImport(AppKit)
import AppKit
#else
import Foundation
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Kontrola novej verzie. Jediné spojenie appky mimo vašich serverov: jedna anonymná otázka
/// na verejné API GitHubu (číslo posledného vydania). Nič sa nesťahuje ani neinštaluje –
/// appka len ponúkne otvoriť stránku vydania v prehliadači. Dá sa vypnúť v Nastaveniach.
enum UpdateCheck {
    static let releasesPage = URL(string: "https://github.com/Lacike007/rsync-commander/releases/latest")!
    private static let api = URL(string: "https://api.github.com/repos/Lacike007/rsync-commander/releases/latest")!
    private static let lastKey = "lastUpdateCheck", skippedKey = "skippedUpdateVersion"

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Čísla verzie: "v2.10.1" → [2, 10, 1]; čokoľvek za číslami (napr. "-beta") sa nepočíta.
    static func parts(_ version: String) -> [Int] {
        var text = Substring(version.trimmingCharacters(in: .whitespaces))
        if text.hasPrefix("v") || text.hasPrefix("V") { text = text.dropFirst() }
        return text.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        let a = parts(candidate), b = parts(current)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0, y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Zistí číslo posledného vydania; `nil` = nepodarilo sa. Odpoveď príde na hlavnom vlákne.
    static func fetchLatest(completion: @escaping (String?) -> Void) {
        var request = URLRequest(url: api, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("RsyncCommander", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: request) { data, response, _ in
            var version: String?
            if (response as? HTTPURLResponse)?.statusCode == 200, let data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tag = json["tag_name"] as? String,
               tag.count <= 20, tag.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "." || $0 == "-" }), !parts(tag).isEmpty {
                version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
            }
            session.finishTasksAndInvalidate()
            DispatchQueue.main.async { completion(version) }
        }.resume()
    }

    #if canImport(AppKit)
    /// Pri štarte: najviac raz za deň a potichu, ozve sa len pri novšej verzii, ktorú ste nepreskočili.
    static func checkAtLaunch() {
        guard Preferences.checkForUpdates else { return }
        let defaults = UserDefaults.standard
        if let last = defaults.object(forKey: lastKey) as? Date, Date().timeIntervalSince(last) < 24 * 3600 { return }
        fetchLatest { version in
            guard let version else { return }
            defaults.set(Date(), forKey: lastKey)
            guard isNewer(version, than: currentVersion), defaults.string(forKey: skippedKey) != version else { return }
            ModalQueue.run { offer(version, canSkip: true) }
        }
    }

    /// Z menu: výsledok sa ukáže vždy.
    static func checkNow() {
        fetchLatest { version in ModalQueue.run {
            guard let version else {
                let alert = NSAlert()
                alert.messageText = L("Aktualizácie sa nepodarilo skontrolovať")
                alert.informativeText = L("GitHub neodpovedal. Skúste to neskôr alebo si pozrite stránku vydaní.")
                alert.addButton(withTitle: "OK")
                alert.addButton(withTitle: L("Otvoriť stránku vydaní"))
                NSApp.activate(ignoringOtherApps: true)
                if alert.runKeyed() == .alertSecondButtonReturn { NSWorkspace.shared.open(releasesPage) }
                return
            }
            UserDefaults.standard.set(Date(), forKey: lastKey)
            if isNewer(version, than: currentVersion) {
                offer(version, canSkip: false)
            } else {
                let alert = NSAlert()
                alert.messageText = L("Máte najnovšiu verziu")
                alert.informativeText = String(format: L("Rsync Commander %@ je aktuálny."), currentVersion)
                alert.addButton(withTitle: "OK")
                NSApp.activate(ignoringOtherApps: true)
                _ = alert.runKeyed()
            }
        } }
    }

    private static func offer(_ version: String, canSkip: Bool) {
        let alert = NSAlert()
        alert.messageText = String(format: L("Je dostupná verzia %@"), version)
        alert.informativeText = String(format: L("Máte verziu %@. Appka nič nesťahuje sama – otvorí stránku vydania v prehliadači, kde nájdete zip aj jeho kontrolný súčet."), currentVersion)
        alert.addButton(withTitle: L("Otvoriť stránku vydania"))
        alert.addButton(withTitle: L("Neskôr"))
        if canSkip { alert.addButton(withTitle: L("Preskočiť túto verziu")) }
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runKeyed() {
        case .alertFirstButtonReturn: NSWorkspace.shared.open(releasesPage)
        case .alertThirdButtonReturn: UserDefaults.standard.set(version, forKey: skippedKey)
        default: break
        }
    }
    #endif
}
