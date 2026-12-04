import AppKit

/// Ponúkne inštaláciu moderného rsyncu (cez Homebrew), ak je v systéme len vstavaný openrsync.
enum RsyncInstaller {
    static let guideURL = URL(string: "https://github.com/Lacike007/rsync-commander#in%C5%A1tal%C3%A1cia-rsyncu")!
    private static let suppressKey = "skipRsyncInstallPrompt"
    private static var askedThisLaunch = false

    static var brewPath: String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Automatická ponuka pri otvorení okna – najviac raz za spustenie a dá sa vypnúť.
    static func promptIfNeeded() {
        guard !RsyncTool.current.isModern, !askedThisLaunch,
              !UserDefaults.standard.bool(forKey: suppressKey) else { return }
        askedThisLaunch = true
        prompt(allowSuppress: true)
    }

    static func prompt(allowSuppress: Bool = false) {
        let hasBrew = brewPath != nil
        let alert = NSAlert()
        alert.messageText = "Odporúčame nainštalovať novší rsync"
        alert.informativeText = """
        Našiel sa len rsync vstavaný v macOS (\(RsyncTool.current.version)). Appka s ním funguje, \
        ale nevie ukázať celkové percentá ani zostávajúci čas – priebeh je len orientačný.

        \(hasBrew
            ? "Tlačidlo Nainštalovať otvorí Terminál a spustí „brew install rsync“."
            : "Tlačidlo Nainštalovať otvorí Terminál, ktorý najprv nainštaluje Homebrew (správca balíkov z brew.sh, vypýta si heslo k Macu) a potom rsync.")
        """
        alert.addButton(withTitle: "Nainštalovať")
        alert.addButton(withTitle: "Zobraziť návod")
        alert.addButton(withTitle: "Neskôr")
        alert.showsSuppressionButton = allowSuppress
        alert.suppressionButton?.title = "Nabudúce sa nepýtať"

        NSApp.activate(ignoringOtherApps: true)
        let answer = alert.runModal()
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
        let script = """
        #!/bin/zsh
        clear
        echo "Rsync Commander – inštalácia rsyncu"
        echo
        BREW=""
        for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
          [ -x "$candidate" ] && BREW="$candidate" && break
        done
        if [ -z "$BREW" ]; then
          echo "Homebrew nie je nainštalovaný. Spúšťam oficiálny inštalátor z https://brew.sh"
          echo "(vypýta si heslo k Macu; inštalácia môže trvať niekoľko minút)"
          echo
          /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || {
            echo; echo "Inštalácia Homebrew zlyhala alebo bola prerušená."; exit 1; }
          for candidate in /opt/homebrew/bin/brew /usr/local/bin/brew; do
            [ -x "$candidate" ] && BREW="$candidate" && break
          done
        fi
        if [ -z "$BREW" ]; then
          echo "Homebrew sa nepodarilo nájsť."; exit 1
        fi
        echo "Spúšťam: $BREW install rsync"
        echo
        if "$BREW" install rsync; then
          echo
          echo "Hotovo. Vráťte sa do Rsync Commandera – nový rsync si nájde sám."
        else
          echo
          echo "Inštalácia rsyncu zlyhala. Návod: https://github.com/Lacike007/rsync-commander"
        fi
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsync-commander-install.command")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        } catch {
            NSWorkspace.shared.open(guideURL)
            return
        }
        let terminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")
        NSWorkspace.shared.open([url], withApplicationAt: terminal, configuration: NSWorkspace.OpenConfiguration())
    }
}
