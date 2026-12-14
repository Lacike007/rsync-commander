// Len macOS: tento súbor potrebuje AppKit. Na Linuxe a vo Windowse sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Pomocník → Terminálová verzia…: príkaz `rscc` (aj `rsync-commander-cli`) z balíka appky prepojí
/// do ~/.local/bin, aby sa dal spúšťať v Termináli. Skript leží v Contents/Resources/rscc.py a jadro si
/// nájde v Contents/MacOS. Python 3 appka nepribaľuje – keď chýba, okno povie, ako ho nainštalovať.
enum TerminalCommand {
    static let names = ["rscc", "rsync-commander-cli"]

    /// Predvoľba príkazu rscc: samotné `rscc` otvorí dva panely (súbor rscc-tui.json, ten istý, ktorý číta a píše rscc).
    static var settingsFile: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/RsyncCommander/rscc-tui.json")
    }

    static var panesByDefault: Bool {
        get { sharedFlag("default", fallback: false) }
        set { setSharedFlag("default", newValue) }
    }

    /// Voľba zdieľaná s rscc a rscc ui (rscc-tui.json).
    static func sharedFlag(_ key: String, fallback: Bool) -> Bool {
        guard let data = try? Data(contentsOf: settingsFile),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return fallback }
        return json[key] as? Bool ?? fallback
    }

    static func setSharedFlag(_ key: String, _ value: Bool) {
        var json: [String: Any] = [:]
        if FileManager.default.fileExists(atPath: settingsFile.path) {
            // Súbor, ktorý sa nedá prečítať, sa neprepisuje súborom s jedným kľúčom (stratili by sa ostatné voľby rscc).
            guard let data = try? Data(contentsOf: settingsFile),
                  let existing = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
            json = existing
        }
        json[key] = value
        try? FileManager.default.createDirectory(at: settingsFile.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONSerialization.data(withJSONObject: json) {
            try? data.write(to: settingsFile, options: .atomic)
        }
    }

    static var binFolder: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin") }
    static var manFolder: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share/man/man1") }
    static var script: URL? { Bundle.main.url(forResource: "rscc", withExtension: "py") }
    static var manPage: URL? { Bundle.main.url(forResource: "rscc", withExtension: "1") }

    /// Python 3, ktorý naozaj existuje. /usr/bin/python3 je na Macu bez Command Line Tools len zástupca,
    /// ktorý namiesto spustenia ponúkne inštaláciu – preto sa ráta, len keď sú Command Line Tools alebo Xcode.
    static func python() -> String? {
        for path in ["/opt/homebrew/bin/python3", "/usr/local/bin/python3"]
        where FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        let developer = ["/Library/Developer/CommandLineTools/usr/bin/python3",
                         "/Applications/Xcode.app/Contents/Developer/usr/bin/python3"]
        return developer.contains { FileManager.default.isExecutableFile(atPath: $0) } ? "/usr/bin/python3" : nil
    }

    /// Kam dnes ukazuje ~/.local/bin/rscc (nil = nie je tam).
    static func currentTarget() -> String? {
        let link = binFolder.appendingPathComponent("rscc").path
        if let target = try? FileManager.default.destinationOfSymbolicLink(atPath: link) { return target }
        return FileManager.default.fileExists(atPath: link) ? link : nil
    }

    static var isLinkedToThisApp: Bool {
        guard let script, let target = currentTarget() else { return false }
        return URL(fileURLWithPath: target).standardizedFileURL.path == script.standardizedFileURL.path
    }

    /// ~/.local/bin je v PATH prihlasovacieho shellu (to, čo uvidí nové okno Terminálu).
    static func folderInShellPath() -> Bool {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        // Značky okolo PATH: interaktívny shell môže vypísať aj svoje veci (napr. riadiace znaky integrácie
        // iTermu priamo pred výstupom), tie sa nesmú prilepiť k prvej položke.
        process.arguments = ["-l", "-i", "-c", "printf '\\n<rscc-path>%s</rscc-path>\\n' \"$PATH\""]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return false }
        // Pomalý alebo zaseknutý profil shellu nesmie zablokovať appku.
        let deadline = Date().addingTimeInterval(5)
        while process.isRunning && Date() < deadline { usleep(50_000) }
        if process.isRunning { process.terminate(); return false }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard let start = text.range(of: "<rscc-path>"),
              let end = text.range(of: "</rscc-path>", range: start.upperBound..<text.endIndex) else { return false }
        let path = text[start.upperBound..<end.lowerBound]
        return path.split(separator: ":").contains { $0 == binFolder.path || $0 == binFolder.path + "/" }
    }

    /// Prepojí rscc a rsync-commander-cli (a man stránky) na túto appku. Cudzí obyčajný súbor s tým istým menom
    /// neprepíše – vráti chybu.
    static func link() throws {
        guard let script else { throw TerminalCommandError(message: L("V balíku appky chýba rscc.py.")) }
        // Appka z obrazu disku alebo z dočasného miesta macOS (App Translocation): odkaz by po odpojení ukazoval
        // do prázdna a neskôr možno na iný disk s rovnakým menom.
        let bundle = Bundle.main.bundlePath
        if bundle.hasPrefix("/Volumes/") || bundle.contains("/AppTranslocation/") {
            throw TerminalCommandError(message: L("Appka beží z obrazu disku alebo z dočasného miesta. Presuňte ju najprv do priečinka Aplikácie a potom príkaz pridajte znova."))
        }
        let files = FileManager.default
        try files.createDirectory(at: binFolder, withIntermediateDirectories: true)
        var pairs = names.map { (binFolder.appendingPathComponent($0), script) }
        if let manPage {
            try files.createDirectory(at: manFolder, withIntermediateDirectories: true)
            pairs += names.map { (manFolder.appendingPathComponent($0 + ".1"), manPage) }
        }
        for (link, target) in pairs {
            if (try? files.destinationOfSymbolicLink(atPath: link.path)) != nil {
                try files.removeItem(at: link)
            } else if files.fileExists(atPath: link.path) {
                throw TerminalCommandError(message: L("\(link.path) už existuje a nie je to odkaz – appka ho neprepíše."))
            }
            try files.createSymbolicLink(at: link, withDestinationURL: target)
        }
    }

    static func show() {
        let alert = NSAlert()
        alert.messageText = L("Terminálová verzia (rscc)")
        var text = L("V Termináli môžete kopírovať, presúvať, zrkadliť a overovať aj bez okna – s tými istými obľúbenými a servermi, napríklad:")
            + "\n\n    rscc copy ~/Documents +backup\n    rscc verify ~/Pictures server:/backup/Pictures\n\n"
            + L("Dva panely ako v mc (F5 kopírovať, F10 koniec):") + "\n\n    rscc ui\n\n"
            + L("Príkaz má dve mená: rscc a rsync-commander-cli. Celý návod: man rscc alebo rscc --help.")
        let python = python()
        if python == nil {
            text += "\n\n" + L("Chýba Python 3 – rscc ho potrebuje. Nainštalujte ho v Termináli jedným z príkazov:")
                + "\n    brew install python\n    xcode-select --install"
        }
        if isLinkedToThisApp {
            text += "\n\n✓ " + L("Príkaz je pripravený: \(binFolder.appendingPathComponent("rscc").path)")
        } else if let target = currentTarget() {
            text += "\n\n" + L("~/.local/bin/rscc dnes ukazuje inam: \(target)")
        }
        alert.informativeText = text
        alert.addButton(withTitle: isLinkedToThisApp ? L("Hotovo") : L("Pridať príkaz rscc"))
        if !isLinkedToThisApp { alert.addButton(withTitle: L("Zrušiť")) }
        alert.addButton(withTitle: L("Návod…"))
        let answer = alert.runModal()
        let guideButton: NSApplication.ModalResponse = isLinkedToThisApp ? .alertSecondButtonReturn : .alertThirdButtonReturn
        if answer == guideButton {
            NSWorkspace.shared.open(Help.terminalURL)
            return
        }
        guard answer == .alertFirstButtonReturn, !isLinkedToThisApp else { return }
        do {
            try link()
        } catch {
            let failure = NSAlert()
            failure.alertStyle = .warning
            failure.messageText = L("Príkaz rscc sa nepodarilo pridať")
            failure.informativeText = (error as? TerminalCommandError)?.message ?? error.localizedDescription
            failure.runModal()
            return
        }
        let done = NSAlert()
        done.messageText = L("Príkaz rscc je pridaný")
        var info = L("Otvorte nové okno Terminálu a skúste: rscc --help")
        if !folderInShellPath() {
            info = L("Priečinok ~/.local/bin ešte nie je v PATH. Pridajte do ~/.zprofile tento riadok a otvorte nové okno Terminálu:")
                + "\n\n    export PATH=\"$HOME/.local/bin:$PATH\""
        }
        if python == nil {
            info += "\n\n" + L("Nezabudnite ešte nainštalovať Python 3 (brew install python alebo xcode-select --install).")
        }
        done.informativeText = info
        done.runModal()
    }
}

struct TerminalCommandError: Error {
    let message: String
}
#endif
