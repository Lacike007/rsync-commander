// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Ponúkne inštaláciu rsyncu cez Homebrew: keď chýba pribalený (poškodená inštalácia), alebo na požiadanie
/// z Pomocných nástrojov (rsync z Homebrew sa aktualizuje nezávisle od appky). Nič sa nespustí bez potvrdenia.
enum RsyncInstaller {
    static var guideURL: URL {
        ["sk", "cs"].contains(Lang.current)
            ? URL(string: "https://github.com/Lacike007/rsync-commander/blob/main/docs/INSTALL.sk.md#in%C5%A1tal%C3%A1cia-rsyncu")!
            : URL(string: "https://github.com/Lacike007/rsync-commander#installing-rsync")!
    }
    private static let suppressKey = "skipRsyncInstallPrompt"
    private static var askedThisLaunch = false

    static var brewPath: String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static var brewRsyncPresent: Bool {
        ["/opt/homebrew/opt/rsync/bin/rsync", "/usr/local/opt/rsync/bin/rsync"].contains { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Automatická ponuka pri otvorení okna – najviac raz za spustenie a dá sa vypnúť.
    static func promptIfNeeded() {
        guard !RsyncTool.current.isModern, !askedThisLaunch,
              !UserDefaults.standard.bool(forKey: suppressKey) else { return }
        askedThisLaunch = true
        prompt(allowSuppress: true)
    }

    static func prompt(allowSuppress: Bool = false) {
        let alert = NSAlert()
        let current = RsyncTool.current
        alert.messageText = current.isModern ? L("Nainštalovať rsync z Homebrew?") : L("Odporúčame nainštalovať novší rsync")
        let intro = current.isModern
            ? L("Appka teraz používa rsync \(current.version). Rsync z Homebrew sa dá aktualizovať aj bez novej verzie appky; použije sa, keď je aspoň taký nový ako pribalený.")
            : L("Nenašiel sa rsync, ktorým sa dá bezpečne prenášať. Rsync od Applu (openrsync) appka na prenosy nepoužíva.")
        let how = brewPath != nil
            ? L("Tlačidlo Nainštalovať otvorí Terminál a spustí „brew install rsync“.")
            : L("Tlačidlo Nainštalovať otvorí Terminál, ktorý najprv nainštaluje Homebrew (správca balíkov z brew.sh, vypýta si heslo k Macu) a potom rsync.")
        alert.informativeText = intro + "\n\n" + how
        alert.addButton(withTitle: L("Nainštalovať"))
        alert.addButton(withTitle: L("Zobraziť návod"))
        alert.addButton(withTitle: L("Neskôr"))
        alert.showsSuppressionButton = allowSuppress
        alert.suppressionButton?.title = L("Nabudúce sa nepýtať")

        NSApp.activate(ignoringOtherApps: true)
        let answer = alert.runKeyed()
        if allowSuppress, alert.suppressionButton?.state == .on {
            UserDefaults.standard.set(true, forKey: suppressKey)
        }
        switch answer {
        case .alertFirstButtonReturn: runInstall()
        case .alertSecondButtonReturn: NSWorkspace.shared.open(guideURL)
        default: break
        }
    }

    /// Inštalácia beží viditeľne v Termináli – používateľ vidí, čo sa deje, a môže zadať heslo.
    private static func runInstall() {
        func q(_ text: String) -> String { RsyncCommand.shellQuote(text) }
        let script = """
        #!/bin/zsh
        rm -f -- "$0"
        clear
        echo \(q(L("Rsync Commander – inštalácia rsyncu")))
        echo
        BREW=""
        for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
          [ -x "$candidate" ] && BREW="$candidate" && break
        done
        if [ -z "$BREW" ]; then
          echo \(q(L("Homebrew nie je nainštalovaný. Spúšťam oficiálny inštalátor z https://brew.sh")))
          echo \(q(L("(vypýta si heslo k Macu; inštalácia môže trvať niekoľko minút)")))
          echo
          /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || {
            echo; echo \(q(L("Inštalácia Homebrew zlyhala alebo bola prerušená."))); exit 1; }
          for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
            [ -x "$candidate" ] && BREW="$candidate" && break
          done
        fi
        if [ -z "$BREW" ]; then
          echo \(q(L("Homebrew sa nepodarilo nájsť."))); exit 1
        fi
        echo "$BREW install rsync"
        echo
        if "$BREW" install rsync; then
          echo
          echo \(q(L("Hotovo. Vráťte sa do Rsync Commandera – nový rsync si nájde sám.")))
        else
          echo
          echo \(q(L("Inštalácia rsyncu zlyhala. Návod: https://github.com/Lacike007/rsync-commander")))
        fi
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsync-commander-install.command")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        } catch {
            NSWorkspace.shared.open(guideURL)
            return
        }
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([url], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}
#endif
