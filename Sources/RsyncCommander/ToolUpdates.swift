// Len macOS: tento súbor potrebuje AppKit. Na Linuxe sa zostavuje iba jadro bez okien.
#if canImport(AppKit)
import AppKit

/// Verzie pomocných nástrojov, ich minimá a aktualizácia správcom balíkov, ktorým boli nainštalované (Homebrew).
/// Nič sa neaktualizuje samo: príkaz sa najprv ukáže a spustí sa až po potvrdení, viditeľne v Termináli.
/// Tabuľka `specs` je rozšíriteľná: nový nástroj = jeden záznam.
enum ToolUpdates {
    struct Spec {
        let name: String
        /// Argumenty, ktorými nástroj vypíše verziu (prázdne = verzia sa číta z Info.plist balíka .app alebo sa nezisťuje).
        let versionArgs: [String]
        /// Regulárny výraz s jednou skupinou: číslo verzie v `versionArgs` výstupe.
        let pattern: String
        /// Najnižšia verzia, ktorú appka berie; nil = žiadne minimum.
        let minimum: [Int]?
        /// Prečo je minimum také (ukáže sa používateľovi).
        let reason: String?
        /// Stránka na stiahnutie pre ručne nainštalovaný nástroj (len https).
        let downloadURL: String
        /// Názov vzorca/cask-u v Homebrew, ak sa nedá zistiť z cesty (napr. aplikácia v /Applications).
        let caskName: String?
        /// Výstup zodpovedajúci výrazu nie je tento nástroj (openrsync z macOS sa predstavuje ako „rsync version 2.6.9 compatible“).
        var rejectPattern: String? = nil
    }

    static let specs: [Spec] = [
        Spec(name: "rsync", versionArgs: ["--version"], pattern: #"(?m)^rsync\s+version\s+v?(\d+(?:\.\d+)+)"#,
             minimum: nil, reason: nil, downloadURL: "https://rsync.samba.org/download.html", caskName: nil,
             rejectPattern: #"(?mi)^openrsync\b"#),
        Spec(name: "Ghostscript", versionArgs: ["--version"], pattern: #"^\s*(\d+(?:\.\d+)+)"#,
             minimum: PDFTools.ghostscriptMinimum, reason: "staré verzie majú známe diery v -dSAFER (appka s nimi nepracuje)",
             downloadURL: "https://ghostscript.com/releases/gsdnld.html", caskName: nil),
        Spec(name: "qpdf", versionArgs: ["--version"], pattern: #"qpdf version (\d+(?:\.\d+)+)"#,
             minimum: nil, reason: nil, downloadURL: "https://github.com/qpdf/qpdf/releases", caskName: nil),
        Spec(name: "ffmpeg", versionArgs: ["-version"], pattern: #"ffmpeg version n?(\d+(?:\.\d+)+)"#,
             minimum: nil, reason: nil, downloadURL: "https://ffmpeg.org/download.html", caskName: nil),
        Spec(name: "7-Zip", versionArgs: ["i"], pattern: #"7-Zip[^\n]*?(\d+(?:\.\d+)+)"#,
             minimum: nil, reason: nil, downloadURL: "https://www.7-zip.org/download.html", caskName: nil),
        Spec(name: "LibreOffice", versionArgs: [], pattern: #"(\d+(?:\.\d+)+)"#,
             minimum: nil, reason: nil, downloadURL: "https://www.libreoffice.org/download/download-libreoffice/", caskName: "libreoffice"),
        Spec(name: "rclone", versionArgs: ["version"], pattern: #"(?m)^rclone\s+v?(\d+(?:\.\d+)+)"#,
             minimum: [1, 65], reason: nil, downloadURL: "https://rclone.org/downloads/", caskName: nil),
        Spec(name: "MKVToolNix", versionArgs: ["--version"], pattern: #"\bv(\d+(?:\.\d+)+)"#,
             minimum: nil, reason: nil, downloadURL: "https://mkvtoolnix.download/downloads.html", caskName: nil),
    ]

    static func spec(named name: String) -> Spec? { specs.first { $0.name == name } }

    // MARK: Verzia

    /// Číslo verzie z výstupu nástroja podľa regulárneho výrazu; [] keď sa nedá vyčítať.
    static func parseVersion(_ output: String, pattern: String, reject: String? = nil) -> [Int] {
        if let reject, output.range(of: reject, options: .regularExpression) != nil { return [] }
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: output, range: NSRange(output.startIndex..., in: output)),
              match.numberOfRanges > 1, let range = Range(match.range(at: 1), in: output) else { return [] }
        return PDFTools.versionNumbers(String(output[range]))
    }

    /// `name`: 7-Zip píše druhé číslo na dve miesta (23.01, nie 23.1).
    static func format(_ version: [Int], _ name: String = "") -> String {
        version.enumerated().map { name == "7-Zip" && $0 == 1 && $1 < 10 ? "0\($1)" : String($1) }.joined(separator: ".")
    }

    /// Je verzia pod minimom? Neznáma verzia sa za starú nepovažuje (len ju nevieme ukázať).
    static func isTooOld(_ version: [Int], minimum: [Int]?) -> Bool {
        guard let minimum, !version.isEmpty else { return false }
        return PDFTools.versionLess(version, minimum)
    }

    /// Nainštalovaná verzia nástroja na `path`: z Info.plist balíka .app, inak spustením s časovým limitom (bez shellu).
    static func installedVersion(_ spec: Spec, path: String, timeout: TimeInterval = 8) -> [Int] {
        if let range = path.range(of: ".app/Contents/") {
            let plist = String(path[..<range.lowerBound]) + ".app/Contents/Info.plist"
            if let info = NSDictionary(contentsOfFile: plist), let text = info["CFBundleShortVersionString"] as? String {
                return parseVersion(text, pattern: spec.pattern)
            }
        }
        guard !spec.versionArgs.isEmpty else { return [] }
        guard let result = BoundedProcess.run(path: path, arguments: spec.versionArgs, environment: safeEnvironment(),
                                              timeout: timeout, cap: outputCap) else { return [] }
        let text = String(decoding: result.out + result.err, as: UTF8.self)
        return parseVersion(String(text.prefix(4000)), pattern: spec.pattern, reject: spec.rejectPattern)
    }

    /// Najviac toľko výstupu sa z `--version` prečíta; viac = nástroj sa zabije a verzia je neznáma.
    static let outputCap = 64 * 1024

    /// Najmenšie prostredie pre `--version`: bez GS_* (rovnako ako v Pythone), DYLD_* a podobných premenných z prostredia appky.
    static func safeEnvironment(_ source: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        let keep: Set<String> = ["PATH", "LANG", "LC_ALL", "TMPDIR", "HOME"]
        return source.filter { keep.contains($0.key) }
    }

    // MARK: Správca balíkov

    enum Manager: Equatable {
        case homebrewFormula(String)
        case homebrewCask(String)
        case manual
    }

    private static func validName(_ name: String) -> Bool {
        name.range(of: #"^[A-Za-z0-9][A-Za-z0-9@._+-]*$"#, options: .regularExpression) != nil
    }

    /// Čím bol nástroj nainštalovaný, podľa skutočnej cesty (po rozlíšení odkazov): `…/Cellar/<vzorec>/…` = Homebrew vzorec,
    /// `…/Caskroom/<názov>/…` = cask; aplikácia v /Applications sa porovná s Caskroom podľa `caskName`.
    /// `exists` je vložené kvôli testom.
    static func detectManager(resolvedPath: String, caskName: String? = nil, exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> Manager {
        let brewPrefixes = ["/opt/homebrew/", "/usr/local/", "/home/linuxbrew/.linuxbrew/"]
        let parts = brewPrefixes.contains(where: { resolvedPath.hasPrefix($0) }) ? resolvedPath.split(separator: "/").map(String.init) : []
        for (marker, make) in [("Cellar", { Manager.homebrewFormula($0) }), ("Caskroom", { Manager.homebrewCask($0) })] {
            if let i = parts.firstIndex(of: marker), i + 1 < parts.count, validName(parts[i + 1]) { return make(parts[i + 1]) }
        }
        if let caskName, validName(caskName), resolvedPath.contains(".app/"),
           ["/opt/homebrew/Caskroom/", "/usr/local/Caskroom/"].contains(where: { exists($0 + caskName) }) {
            return .homebrewCask(caskName)
        }
        return .manual
    }

    static func detectManager(path: String, spec: Spec) -> Manager {
        detectManager(resolvedPath: URL(fileURLWithPath: path).resolvingSymlinksInPath().path, caskName: spec.caskName)
    }

    /// Presný príkaz aktualizácie (argumenty bez shellu); nil = ručne nainštalovaný alebo nie je brew.
    static func updateCommand(_ manager: Manager, brew: String?) -> [String]? {
        guard let brew, brew.hasPrefix("/") else { return nil }
        switch manager {
        case .homebrewFormula(let name) where validName(name): return [brew, "upgrade", name]
        case .homebrewCask(let name) where validName(name): return [brew, "upgrade", "--cask", name]
        default: return nil
        }
    }

    // MARK: Aktualizácia po potvrdení

    /// Ukáže presný príkaz a až po potvrdení ho spustí v Termináli. Nič nebeží samo.
    static func confirmAndUpdate(tool name: String, manager: Manager) {
        guard let command = updateCommand(manager, brew: RsyncInstaller.brewPath) else { return }
        let shown = command.map { RsyncCommand.shellQuote($0) }.joined(separator: " ")
        let alert = NSAlert()
        alert.messageText = L("Aktualizovať \(name)?")
        alert.informativeText = L("Spustí sa tento príkaz v Termináli (Homebrew, ktorým bol nástroj nainštalovaný):") + "\n\n" + shown
            + "\n\n" + L("Nič sa nezmení, kým to nepotvrdíte.")
        alert.addButton(withTitle: L("Aktualizovať"))
        alert.addButton(withTitle: L("Zrušiť"))
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runKeyed() == .alertFirstButtonReturn else { return }
        runInTerminal(command, title: name)
    }

    private static func runInTerminal(_ command: [String], title: String) {
        runInTerminal([command], title: title, install: false)
    }

    /// Viditeľne v Termináli: každý príkaz sa vypíše a spustí po druhom; zlyhanie prvého zastaví ostatné. `install`: iné hlásenia.
    static func runInTerminal(_ commands: [[String]], title: String, install: Bool) {
        let quoted = commands.map { $0.map { RsyncCommand.shellQuote($0) }.joined(separator: " ") }
        let head = install ? L("Rsync Commander – inštalácia") : L("Rsync Commander – aktualizácia")
        let done = install ? L("Hotovo. Vráťte sa do Rsync Commandera a dajte Obnoviť.") : L("Hotovo. Vráťte sa do Rsync Commandera a dajte Skontrolovať znova.")
        let failed = install ? L("Inštalácia zlyhala.") : L("Aktualizácia zlyhala.")
        let shown = quoted.map { "echo " + RsyncCommand.shellQuote($0) }.joined(separator: "\n")
        let script = """
        #!/bin/zsh
        rm -f -- "$0"
        clear
        echo \(RsyncCommand.shellQuote(head + ": " + title))
        echo
        \(shown)
        echo
        if \(quoted.joined(separator: " && ")); then
          echo
          echo \(RsyncCommand.shellQuote(done))
        else
          echo
          echo \(RsyncCommand.shellQuote(failed))
        fi
        """
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsync-commander-update-\(UUID().uuidString).command")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        } catch { return }
        NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }

    /// Stránka na stiahnutie pre ručne nainštalovaný nástroj (len https).
    static func openDownloadPage(_ spec: Spec) {
        if let url = URL(string: spec.downloadURL), url.scheme == "https" { NSWorkspace.shared.open(url) }
    }

    // MARK: Test

    static func selfTest() -> Bool {
        var failed = 0
        func check(_ name: String, _ ok: Bool) { if !ok { failed += 1 }; print(ok ? "ok  " : "FAIL", name) }

        check("gs --version", parseVersion("10.04.0\n", pattern: spec(named: "Ghostscript")!.pattern) == [10, 4, 0])
        check("rsync 3.4.1", parseVersion("rsync  version 3.4.1  protocol version 32\nCopyright", pattern: spec(named: "rsync")!.pattern) == [3, 4, 1])
        let open = "openrsync: protocol version 29\nrsync version 2.6.9 compatible"
        let rs = spec(named: "rsync")!
        check("openrsync is not reported as rsync 2.6.9", parseVersion(open, pattern: rs.pattern, reject: rs.rejectPattern).isEmpty
              && parseVersion("rsync  version 3.4.1  protocol version 32", pattern: rs.pattern, reject: rs.rejectPattern) == [3, 4, 1])
        check("qpdf", parseVersion("qpdf version 11.9.0\nRun qpdf --copyright", pattern: spec(named: "qpdf")!.pattern) == [11, 9, 0])
        check("ffmpeg", parseVersion("ffmpeg version 7.1.1 Copyright (c)", pattern: spec(named: "ffmpeg")!.pattern) == [7, 1, 1])
        check("ffmpeg git build", parseVersion("ffmpeg version n6.0 Copyright", pattern: spec(named: "ffmpeg")!.pattern) == [6, 0])
        check("7zz", parseVersion("\n7-Zip (z) 24.08 (arm64) : Copyright (c) 1999-2024", pattern: spec(named: "7-Zip")!.pattern) == [24, 8])
        check("rclone", parseVersion("rclone v1.68.2\n- os/version: darwin 15.2", pattern: spec(named: "rclone")!.pattern) == [1, 68, 2] && spec(named: "rclone")!.minimum == [1, 65])
        check("mkvmerge", parseVersion("mkvmerge v85.0 ('Shame For You') 64-bit", pattern: spec(named: "MKVToolNix")!.pattern) == [85, 0])
        check("plist version", parseVersion("24.8.2.1", pattern: spec(named: "LibreOffice")!.pattern) == [24, 8, 2, 1])
        check("garbage gives empty", parseVersion("nothing here", pattern: spec(named: "qpdf")!.pattern).isEmpty)
        check("bad regex gives empty", parseVersion("1.2", pattern: "(").isEmpty)
        check("too old gs", isTooOld([9, 56, 1], minimum: PDFTools.ghostscriptMinimum))
        check("minimum itself is fine", !isTooOld([10, 3, 1], minimum: PDFTools.ghostscriptMinimum))
        check("newer is fine", !isTooOld([10, 4, 0], minimum: PDFTools.ghostscriptMinimum))
        check("unknown version is not 'too old'", !isTooOld([], minimum: PDFTools.ghostscriptMinimum))
        check("no minimum", !isTooOld([1], minimum: nil))

        check("brew formula", detectManager(resolvedPath: "/opt/homebrew/Cellar/ghostscript/10.4.0/bin/gs") == .homebrewFormula("ghostscript"))
        check("brew formula intel", detectManager(resolvedPath: "/usr/local/Cellar/whisper-cpp/1.7.5/bin/whisper-cli") == .homebrewFormula("whisper-cpp"))
        check("brew cask", detectManager(resolvedPath: "/opt/homebrew/Caskroom/libreoffice/24.8/LibreOffice.app/Contents/MacOS/soffice") == .homebrewCask("libreoffice"))
        check("app with cask dir", detectManager(resolvedPath: "/Applications/LibreOffice.app/Contents/MacOS/soffice", caskName: "libreoffice",
                                                 exists: { $0 == "/opt/homebrew/Caskroom/libreoffice" }) == .homebrewCask("libreoffice"))
        check("app without cask dir is manual", detectManager(resolvedPath: "/Applications/LibreOffice.app/Contents/MacOS/soffice", caskName: "libreoffice",
                                                              exists: { _ in false }) == .manual)
        check("manual /usr/local/bin", detectManager(resolvedPath: "/usr/local/bin/qpdf") == .manual)
        check("system tool", detectManager(resolvedPath: "/usr/bin/gs") == .manual)
        check("bad formula name rejected", detectManager(resolvedPath: "/opt/homebrew/Cellar/-evil/1/bin/x") == .manual)
        check("command formula", updateCommand(.homebrewFormula("ghostscript"), brew: "/opt/homebrew/bin/brew") == ["/opt/homebrew/bin/brew", "upgrade", "ghostscript"])
        check("command cask", updateCommand(.homebrewCask("libreoffice"), brew: "/opt/homebrew/bin/brew") == ["/opt/homebrew/bin/brew", "upgrade", "--cask", "libreoffice"])
        check("no command for manual", updateCommand(.manual, brew: "/opt/homebrew/bin/brew") == nil)
        check("no command without brew", updateCommand(.homebrewFormula("qpdf"), brew: nil) == nil)
        check("no command for relative brew", updateCommand(.homebrewFormula("qpdf"), brew: "brew") == nil)
        check("no command for odd name", updateCommand(.homebrewFormula("a b; rm"), brew: "/opt/homebrew/bin/brew") == nil)

        for spec in specs {
            check("spec \(spec.name): regex compiles, https page", (try? NSRegularExpression(pattern: spec.pattern)) != nil && spec.downloadURL.hasPrefix("https://"))
        }
        // Skutočné spustenie vymysleného nástroja: verzia sa vyčíta, pomalý/neexistujúci nástroj nezablokuje.
        let dir = NSTemporaryDirectory() + "rsc-toolupdates-\(getpid())"
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: dir) }
        let fake = dir + "/gs"
        try? "#!/bin/sh\necho 9.50.1\n".write(toFile: fake, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: fake)
        let gs = spec(named: "Ghostscript")!
        let got = installedVersion(gs, path: fake)
        check("fake gs version", got == [9, 50, 1] && isTooOld(got, minimum: gs.minimum))
        check("missing tool", installedVersion(gs, path: dir + "/nope").isEmpty)
        let slow = dir + "/slow"
        try? "#!/bin/sh\nexec sleep 30\n".write(toFile: slow, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: slow)
        let started = Date()
        check("hung tool times out", installedVersion(gs, path: slow).isEmpty && Date().timeIntervalSince(started) < 20)
        // Nástroj, ktorý ignoruje SIGTERM a nechá potomka držať rúru, nezablokuje čítanie verzie.
        let stubborn = dir + "/stubborn"
        try? "#!/bin/sh\ntrap '' TERM\n(trap '' TERM; sleep 30) &\nsleep 30\n".write(toFile: stubborn, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stubborn)
        let stubbornStart = Date()
        check("tool ignoring SIGTERM is killed", installedVersion(gs, path: stubborn, timeout: 1).isEmpty && Date().timeIntervalSince(stubbornStart) < 8)
        // Nekonečný výstup sa zastaví na limite a verzia je neznáma.
        let endless = dir + "/endless"
        try? "#!/bin/sh\nwhile :; do echo 10.1.0 aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa; done\n".write(toFile: endless, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: endless)
        let endlessStart = Date()
        check("endless output is capped", installedVersion(gs, path: endless, timeout: 5).isEmpty && Date().timeIntervalSince(endlessStart) < 4)
        // GS_* a ďalšie premenné prostredia appky sa nástroju nepodávajú.
        let env = safeEnvironment(["PATH": "/usr/bin", "GS_OPTIONS": "-dSAFER", "DYLD_INSERT_LIBRARIES": "/x", "HOME": "/h"])
        check("environment is minimal (no GS_*, DYLD_*)", env == ["PATH": "/usr/bin", "HOME": "/h"])
        let envTool = dir + "/gsenv"
        try? "#!/bin/sh\necho \"${GS_OPTIONS:-10.5.0}\"\n".write(toFile: envTool, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: envTool)
        setenv("GS_OPTIONS", "-dSAFER", 1)
        check("GS_OPTIONS is not passed to gs", installedVersion(gs, path: envTool) == [10, 5, 0])
        unsetenv("GS_OPTIONS")
        selfTestNewer(check)
        print(failed == 0 ? "all passed" : "\(failed) failed")
        return failed == 0
    }
}
#endif
