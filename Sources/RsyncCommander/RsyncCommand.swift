import Foundation

struct RsyncTool {
    let path: String
    let version: String
    /// rsync 3.1+ (vie --info=progress2). Systémový openrsync / 2.6.9 to nevie.
    let isModern: Bool
    /// rsync na druhej strane, keď sa zistilo, že je starší alebo openrsync (pozri `ServerRsync`); nil = bežný.
    var server: ServerRsync? = nil
    /// Vlastný rsync (rsyncPath), ktorý sa nepoužil, lebo je starší alebo nepoužiteľný.
    var ignoredCustom: String? = nil

    /// Názvy na serveri idú mimo príkazového riadka (-s): musí to vedieť tento aj serverový rsync.
    var protectsNames: Bool { isModern && server?.protectsNames != false }
    /// `--info=…,name1` sa posiela aj serveru.
    var sendsInfo: Bool { isModern && server?.takesInfo != false }
    /// Voľba pre rozšírené atribúty, alebo nil, keď ich server prijať nevie.
    /// `-E` sú atribúty len v openrsync; v GNU rsync znamená práva na spúšťanie, `-X` pozná od 3.0.
    var xattrOption: String? {
        if server?.takesXattrs == false { return nil }
        if isModern { return "-X" }
        if version.hasPrefix("openrsync") { return "-E" }
        return ServerRsync(version: version).takesXattrs ? "-X" : nil
    }

    /// Cesta, keď sa na Macu nenašiel žiadny použiteľný rsync (openrsync sa nikdy nepoužije): prenos sa odmietne.
    static let missingPath = "/nonexistent/rsync-commander-nema-rsync"
    var isMissing: Bool { path == Self.missingPath }

    /// Odkiaľ rsync je (ukazuje sa v Pomocných nástrojoch).
    enum Source { case bundled, homebrew, other }
    var source: Source {
        #if os(macOS)
        if path == Self.bundledPath { return .bundled }
        let real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        if ["/opt/homebrew/", "/usr/local/Cellar/"].contains(where: { real.hasPrefix($0) }) { return .homebrew }
        #endif
        return .other
    }

    /// Aktuálne používaný rsync. Po doinštalovaní sa dá obnoviť cez `refresh()`.
    static var current: RsyncTool {
        get {
            // Odinštalovaný (brew uninstall) alebo presunutý: nájde sa znova, aby prenosy nezlyhávali na starej ceste.
            if let tool = stored, tool.isMissing || FileManager.default.isExecutableFile(atPath: tool.path) { return tool }
            // Zisťuje sa mimo zámku (spúšťa programy); zámok chráni len samotnú premennú.
            let tool = detect()
            stored = tool
            return tool
        }
        set { stored = newValue }
    }
    private static let cacheLock = NSLock()
    private static var cached: RsyncTool?
    private static var stored: RsyncTool? {
        get { cacheLock.lock(); defer { cacheLock.unlock() }; return cached }
        set { cacheLock.lock(); defer { cacheLock.unlock() }; cached = newValue }
    }

    static func refresh() {
        stored = detect()
    }

    #if os(macOS)
    /// GNU rsync pribalený v appke (Contents/Helpers/rsync, zostavuje ho scripts/mac-rsync.sh). Mimo balíka .app
    /// (testy z .build) sa vezme z premennej RSC_BUNDLED_RSYNC alebo z build/mac-rsync toho istého zdrojového stromu.
    /// V balíku sa premenná ani iné miesto neberie: inak by sa dal appke s jej právami podstrčiť cudzí program.
    static let bundledPath: String? = locateBundled(
        executable: (Bundle.main.executableURL ?? URL(fileURLWithPath: CommandLine.arguments[0])).resolvingSymlinksInPath().path,
        environment: ProcessInfo.processInfo.environment)

    static func locateBundled(executable: String, environment: [String: String],
                              exists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> String? {
        if let app = executable.range(of: ".app/Contents/MacOS/", options: .backwards) {
            let path = String(executable[..<app.lowerBound]) + ".app/Contents/Helpers/rsync"
            return exists(path) ? path : nil
        }
        if let custom = environment["RSC_BUNDLED_RSYNC"], custom.hasPrefix("/"), exists(custom) { return custom }
        if let build = executable.range(of: "/.build/", options: .backwards) {
            let path = String(executable[..<build.lowerBound]) + "/build/mac-rsync/rsync"
            if exists(path) { return path }
        }
        return nil
    }
    #endif

    /// Cieľ na FAT32: pribalený rsync namiesto rsyncu z Homebrew, aj keby ten bol novší. Náš má záplatu, bez ktorej
    /// FAT32 v macOS 15 pri premenovaní stratí čas súboru (každý beh by všetko kopíroval znova). Vlastnú cestu
    /// z nastavení nemení, ani rsync, od ktorého používateľ chce algoritmus, ktorý náš nemá (zstd, lz4, xxhash).
    func forDestination(_ destination: String, extraArgs: String) -> RsyncTool {
        #if os(macOS)
        guard source == .homebrew, path != UserDefaults.standard.string(forKey: "rsyncPath"),
              RemoteLocation(destination) == nil, !RsyncCommand.isRemote(destination),
              !RsyncCommand.splitArguments(extraArgs).contains(where: { argument in
                  ["--compress-choice", "--zc", "--checksum-choice", "--cc"].contains { argument == $0 || argument.hasPrefix($0 + "=") }
              }),
              Self.destinationType(RsyncCommand.normalizedDestination(destination)) == "msdos",
              let own = Self.bundled, own.isModern else { return self }
        var chosen = own
        chosen.server = server
        chosen.ignoredCustom = ignoredCustom
        return chosen
        #else
        return self
        #endif
    }

    #if os(macOS)
    private static let bundled: RsyncTool? = bundledPath.flatMap { probe($0) }

    /// Typ disku cieľa. Sieťový disk povie už tabuľka (nečaká sa naň); len pri miestnom disku sa ešte rozvinie
    /// odkaz, ktorý môže viesť na kľúč.
    private static func destinationType(_ path: String) -> String? {
        let typed = mountedType(path)
        guard typed == "apfs" || typed == "hfs" else { return typed }
        var existing = path
        while existing != "/", !FileManager.default.fileExists(atPath: existing) {
            existing = (existing as NSString).deletingLastPathComponent
            if existing.isEmpty { existing = "/" }
        }
        guard let real = realpath(existing, nil) else { return typed }
        defer { free(real) }
        return mountedType(String(cString: real))
    }

    /// Typ súborového systému disku, na ktorom cesta leží (podľa najdlhšieho bodu pripojenia, bez ohľadu na veľkosť písmen).
    private static func mountedType(_ path: String) -> String? {
        var list: UnsafeMutablePointer<statfs>?
        let count = getmntinfo_r_np(&list, MNT_NOWAIT)
        defer { free(list) }
        guard count > 0, let list else { return nil }
        func text<T>(_ value: T) -> String {
            withUnsafeBytes(of: value) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
        var best: (length: Int, type: String)?
        for i in 0..<Int(count) {
            let point = text(list[i].f_mntonname).lowercased()
            let path = path.lowercased()
            guard path == point || path.hasPrefix(point.hasSuffix("/") ? point : point + "/"),
                  point.utf8.count > best?.length ?? 0 else { continue }
            best = (point.utf8.count, text(list[i].f_fstypename).lowercased())
        }
        return best?.type
    }
    #endif

    static func detect() -> RsyncTool {
        var candidates: [String] = []
        let custom = UserDefaults.standard.string(forKey: "rsyncPath").flatMap { $0.isEmpty ? nil : $0 }
        if let custom { candidates.append(custom) }
        #if os(macOS)
        // Na Macu: novší z vlastného / Homebrew a pribaleného. openrsync od Applu sa nikdy nepoužije (presun sa s ním
        // vie navždy zaseknúť a --delete --backup zmaže bez uloženia a skončí s kódom 0).
        candidates += ["/opt/homebrew/bin/rsync", "/usr/local/bin/rsync"]
        if let bundled = bundledPath { candidates.append(bundled) }
        // Len na testy: -forceBundledRsync YES (Mac bez Homebrew), -forceSystemRsync YES (openrsync od Applu; v balíku .app
        // sa neberie).
        if UserDefaults.standard.bool(forKey: "forceBundledRsync") { candidates = bundledPath.map { [$0] } ?? [] }
        let inApp = (Bundle.main.executableURL?.resolvingSymlinksInPath().path ?? "").contains(".app/Contents/MacOS/")
        let system = !inApp && UserDefaults.standard.bool(forKey: "forceSystemRsync")
        if system { candidates = ["/usr/bin/rsync"] }

        var best: RsyncTool?
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            guard let tool = probe(path), system || tool.isModern else { continue }
            // Pri rovnakej verzii ostáva skorší (vlastný / Homebrew – aktualizuje sa sám, bez novej appky).
            if let found = best, found.version.compare(tool.version, options: .numeric) != .orderedAscending { continue }
            best = tool
        }
        var chosen = best ?? RsyncTool(path: missingPath, version: "?", isModern: false)
        if let custom, chosen.path != custom { chosen.ignoredCustom = custom }
        return chosen
        #else
        #if os(Windows)
        // Windows: rsync z MSYS2 pribalený vedľa programu (Platform.bundledToolsDir).
        candidates.append(Platform.tool("rsync", unix: "/usr/bin/rsync"))
        #else
        // /app/bin: rsync zostavený v balíku Flatpak (mimo Flatpaku tá cesta neexistuje).
        candidates += ["/app/bin/rsync", "/usr/local/bin/rsync", "/usr/bin/rsync"]
        #endif
        var fallback: RsyncTool?
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            guard let tool = probe(path) else { continue }
            if tool.isModern { return tool }
            if fallback == nil { fallback = tool }
        }
        return fallback ?? RsyncTool(path: Platform.tool("rsync", unix: "/usr/bin/rsync"), version: "?", isModern: false)
        #endif
    }

    private static func probe(_ path: String) -> RsyncTool? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = ["--version"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        guard (try? p.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        // Nie waitUntilExit(): to by na hlavnom vlákne roztočilo slučku udalostí a spustilo
        // iný kód, ktorý môže siahnuť na RsyncTool.current uprostred jeho inicializácie.
        while p.isRunning { Thread.sleep(forTimeInterval: 0.002) }
        let out = String(decoding: data, as: UTF8.self)
        let parsed = parseVersion(out)
        return RsyncTool(path: path, version: parsed.version, isModern: parsed.modern)
    }

    /// Verzia a „moderný“ príznak z výpisu `rsync --version` (aj zo servera, kde rsync nespúšťa tento program).
    static func parseVersion(_ out: String) -> (version: String, modern: Bool) {
        var version = "?"
        var modern = false
        if let re = try? NSRegularExpression(pattern: #"rsync\s+version\s+(\d+)\.(\d+)(\.\d+)?"#),
           let m = re.firstMatch(in: out, range: NSRange(out.startIndex..., in: out)) {
            let ns = out as NSString
            let major = Int(ns.substring(with: m.range(at: 1))) ?? 0
            let minor = Int(ns.substring(with: m.range(at: 2))) ?? 0
            let patch = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : ""
            version = "\(major).\(minor)\(patch)"
            modern = (major > 3 || (major == 3 && minor >= 1)) && !out.contains("openrsync")
        }
        if out.contains("openrsync") { version = "openrsync (\(version))" }
        return (version, modern)
    }
}

extension Process {
    /// Nastaví program a argumenty tak, aby k nemu dorazili presne v tom tvare, v akom sú.
    ///
    /// `Process` prevádza argumenty s diakritikou do rozloženého tvaru Unicode (ě → e + mäkčeň).
    /// Lokálnemu disku je to jedno, ale server s Linuxom má názvy v zloženom tvare a súbor by
    /// nenašiel. Argumenty mimo ASCII preto ideme cez krátky skript, do ktorého sa zapíšu bajt po bajte.
    func setExact(tool: String, arguments: [String]) {
        func plain() {
            executableURL = URL(fileURLWithPath: tool)
            self.arguments = arguments
        }
        func quote(_ text: String) -> String { "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        #if os(Windows)
        // Programy z MSYS2 (rsync, ssh, sh) čítajú úvodzovky a apostrofy v príkazovom riadku inak, než ich
        // Windows odovzdá: argument `a"b` sa rozpadne, apostrof zmizne. Príkaz preto ide cez skript pre
        // pribalený sh, kde sú argumenty zapísané presne. Skript má meno bez medzier a spúšťa sa
        // z dočasného priečinka, takže jediný argument pre sh je bezpečný.
        guard let tools = Platform.bundledToolsDir, tool.lowercased().hasPrefix(tools.lowercased()),
              FileManager.default.fileExists(atPath: Platform.sh) else {
            plain()
            return
        }
        let name = "rsc-run-\(UUID().uuidString).sh"
        let folder = FileManager.default.temporaryDirectory
        let line = ([Platform.msysPath(tool)] + arguments).map(quote).joined(separator: " ")
        // rm plnou cestou: sh spustený z Windowsu nemá /usr/bin v PATH a skript by po sebe ostal.
        let body = "/usr/bin/rm -f -- \"$0\"\nexec " + line + "\n"
        guard FileManager.default.createFile(atPath: folder.appendingPathComponent(name).path, contents: Data(body.utf8)) else {
            plain()
            return
        }
        executableURL = URL(fileURLWithPath: Platform.sh)
        self.arguments = [name]
        currentDirectoryURL = folder
        return
        #else
        guard arguments.contains(where: { !$0.unicodeScalars.allSatisfy { $0.isASCII } }) else {
            plain()
            return
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-run-\(UUID().uuidString).sh")
        // Skript sa pred spustením programu sám zmaže.
        let script = "#!/bin/sh\nrm -f -- \"$0\"\nexec " + ([tool] + arguments).map(quote).joined(separator: " ") + "\n"
        guard FileManager.default.createFile(atPath: url.path, contents: Data(script.utf8),
                                             attributes: [.posixPermissions: 0o700]) else {
            plain()
            return
        }
        executableURL = URL(fileURLWithPath: "/bin/sh")
        self.arguments = [url.path]
        #endif
    }
}

enum RsyncCommand {
    /// Rovnaké pravidlo ako v rsyncu: vzdialená je cesta, ktorá má dvojbodku skôr než prvú lomku
    /// (alebo začína na rsync://). Všetko ostatné je lokálny súbor, aj keby obsahovalo "::".
    /// rsync:// bez ohľadu na veľkosť písmen – rsync schému porovnáva tak, „RSYNC://“ je tiež démon.
    static func hasDaemonScheme(_ path: String) -> Bool {
        path.prefix(8).lowercased() == "rsync://"
    }

    static func isRemote(_ path: String) -> Bool {
        // „cloud://meno/cesta“ je cloudové úložisko (rclone), nikdy server pre ssh: inak by sa „cloud“ pokladal za meno servera.
        if CloudAddress.isCloud(path) { return false }
        if hasDaemonScheme(path) { return true }
        if path.hasPrefix("/") || path.hasPrefix("~") || path.hasPrefix(".") { return false }
        if Platform.isLocalDrivePath(path) { return false }
        guard let colon = path.firstIndex(of: ":") else { return false }
        return !path[..<colon].contains("/")
    }

    /// Rsync démon (rsync:// alebo server::modul) – dvojitá dvojbodka musí nasledovať hneď za serverom.
    static func isDaemon(_ path: String) -> Bool {
        if hasDaemonScheme(path) { return true }
        guard isRemote(path), let colon = path.firstIndex(of: ":") else { return false }
        return path[path.index(after: colon)...].hasPrefix(":")
    }

    /// Cesta, ktorá prišla zvonku (schránka, ťahanie myšou), sa smie použiť len vtedy, keď je to
    /// absolútna lokálna cesta alebo `user@server:cesta` s bežným názvom servera. Inak by si ju
    /// rsync či ssh mohli vyložiť ako prepínač.
    static func isSafeExternalPath(_ path: String) -> Bool {
        guard !path.isEmpty, !path.contains("\n"), !path.contains("\0") else { return false }
        if CloudAddress.isCloud(path) { return CloudAddress.parse(path) != nil }   // adresa cloudu z ťahania medzi panelmi (len riadna)
        if !isRemote(path) { return Platform.isAbsoluteLocal(path) }
        // RemoteLocation prijme len bežný názov servera (SSH.isValidHost).
        return RemoteLocation(path) != nil
    }

    /// Vzdialená adresa, ktorej server nie je bežný názov – napr. začína pomlčkou, takže by si ho
    /// ssh vyložilo ako prepínač. Platí pre každý rsync vrátane adries démona (server::modul).
    static func invalidRemoteHost(in paths: [String]) -> String? {
        paths.first { path in
            guard isRemote(path), !hasDaemonScheme(path), let colon = path.firstIndex(of: ":") else { return false }
            return !SSH.isValidHost(String(path[..<colon]))
        }
    }

    /// Dôvod, pre ktorý sa s týmito cestami nesmie spustiť rsync ani ssh (nadpis a text pre okno), alebo nil.
    static func remoteProblem(in paths: [String], tool: RsyncTool = .current) -> (title: String, message: String)? {
        // Cloudové úložisko nejde cez rsync ani ssh: adresa „cloud://…“ sa do žiadneho prenosu cez rsync nikdy nedostane.
        if paths.contains(where: { CloudAddress.isCloud($0) }) { return (CloudRefusal.title, CloudRefusal.feature) }
        if let bad = invalidRemoteHost(in: paths) {
            return (L("Neplatná adresa servera"),
                    L("„\(bad)“ nie je platná adresa. Server zadajte ako user@server:/cesta – názov smie obsahovať písmená, číslice, bodky a pomlčky a nesmie pomlčkou začínať."))
        }
        if unsafeRemotePath(in: paths, tool: tool) != nil {
            return (L("Názov so špeciálnymi znakmi"), tool.isModern && tool.server != nil ? oldServerMessage : unsafeRemoteMessage)
        }
        return nil
    }

    static func normalizedDestination(_ raw: String) -> String {
        var dest = raw.trimmingCharacters(in: .whitespaces)
        if let remote = RemoteLocation(dest) {
            // Prázdna cesta je domovský priečinok – "server:/" by bol koreň disku.
            return remote.contentsArgument
        }
        if !isRemote(dest) {
            dest = (dest as NSString).expandingTildeInPath
        }
        if !dest.hasSuffix("/") { dest += "/" }
        return dest
    }

    /// Cieľ ako argument pre rsync: normalizovaný a na Windowse v tvare MSYS2 (`/c/…`), aby
    /// si rsync nevyložil `C:` ako názov servera.
    static func destinationArgument(_ raw: String) -> String {
        let destination = normalizedDestination(raw)
        return isRemote(destination) ? destination : Platform.toolPath(destination)
    }

    /// Prenos preskakuje existujúce súbory v cieli (`--ignore-existing`, `--update`)? Vtedy rozdiel nájdený overením
    /// v existujúcom súbore nie je chyba prenosu (súbor sa zámerne nechal), ale prenos sa neoznačí za overený.
    /// Zoznam preskočených sem nepatrí: tie súbory sa neprenášajú ani neoverujú (používa ho aj rscc mcp).
    static func verifyCoversEverything(_ options: JobOptions) -> Bool {
        options.ignoreExisting != true && options.updateOnly != true
    }

    /// Riadok overenia hlási súbor, ktorý v cieli chýba (`>f+++++++++ názov`), nie iba odlišný obsah.
    static func isMissingInDestination(_ itemized: String) -> Bool {
        (itemized.split(separator: " ").first ?? "").contains("+++")
    }

    /// Rozdiel pri preskakovaní existujúcich, ktorý nie je chyba: len riadok o existujúcom súbore alebo odkaze s iným obsahom
    /// alebo atribútmi (`>f.st......`, `cLc........`). Chýbajúca položka (`+++`), mazanie (`*deleting`), priečinok a všetko, čo nevieme
    /// vyhodnotiť, je skutočný rozdiel.
    static func isToleratedSkipDifference(_ itemized: String) -> Bool {
        let flags = String(itemized.split(separator: " ", maxSplits: 1).first ?? "")
        guard flags.count >= 9, flags.count <= 15, let first = flags.first, !flags.contains("+++") else { return false }
        let kind = flags.dropFirst().first
        // openrsync na serveri pri neexistujúcom cieli hlási chýbajúci súbor bez „+++“ aj bez rozdielu (`<f.........`).
        if kind == "f", flags.dropFirst(2).allSatisfy({ $0 == "." }) { return false }
        // Súbor s iným obsahom/atribútmi (`>f.st...`), alebo už existujúci iný odkaz (`cL.......`, `>L`).
        return (kind == "f" && (first == ">" || first == "<")) || (kind == "L" && (first == ">" || first == "<" || first == "c"))
    }

    static func isDirectory(_ path: String) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
    }

    static func sourceArguments(_ options: JobOptions) -> [String] {
        options.sources.map { src in
            if let remote = RemoteLocation(src) {
                return options.contentsOnly ? remote.contentsArgument : remote.full
            }
            var s = src
            while s.count > 1 && s.hasSuffix("/") { s.removeLast() }
            if options.contentsOnly && isDirectory(s) { s += "/" }
            return Platform.toolPath(s)
        }
    }

    /// `pair`: prenos server → server, rsync beží na serveri A (cesty, `-e` a zoznamy riešia `RemotePair`).
    static func arguments(phase: Phase, options: JobOptions, tool: RsyncTool, pair: RemotePair.Plan? = nil) -> [String] {
        let (options, nothingLeft) = withoutSkippedSources(options)
        let extra = phase == .verify ? verifyExtraArguments(options)
                                     : removing(long: stderrOptions, short: [], from: splitArguments(options.extraArgs))
        // Bez odkazov: -a bez -l (funguje aj starý openrsync, ktorý --no-links nepozná) a bez -D (FIFO zo servera
        // by neskoršie čítanie zaseklo).
        var args: [String] = options.noLinks == true ? [options.archive ? "-rptgo" : "-rt"] : [options.archive ? "-a" : "-rlt"]

        switch phase {
        case .verify:
            args += ["--checksum", "--dry-run", "--itemize-changes"]
        case .transfer(let removeSources):
            if tool.sendsInfo {
                args += ["-h", "--info=progress2,name1", "--no-inc-recursive", "--stats"]
            } else if tool.isModern {
                // Starší server: --info=NAME nepozná. progress2 ostáva len u nás, názvy dá -v.
                args += ["-h", "--info=progress2", "-v", "--no-inc-recursive", "--stats"]
            } else {
                args += ["-v", "--progress", "--stats"]
            }
            // S „preskočiť existujúce“ nie: rozrobený súbor by po prerušení ostal v cieli pod svojím menom a pokračovanie
            // by ho ako existujúci preskočilo – ostal by odseknutý. Bez --partial ho rsync pri prerušení zmaže.
            // (Platí aj pre prepínač dopísaný medzi vlastné argumenty.)
            // S verziami tiež nie: rsync prerušený hneď po dokončení súboru ho s --partial „dokončí“ druhý raz a novým
            // obsahom prepíše práve uloženú staršiu verziu (Apple rsync so vzdialenou stranou z Homebrew na exFAT bežne).
            if options.partial, options.ignoreExisting != true, options.ownTempDir != true,
               options.backupDir.map(JobOptions.isSafeBackupDir) != true,
               !splitArguments(options.extraArgs).contains("--ignore-existing") { args.append("--partial") }
            if options.compress { args.append("-z") }
            if options.checksumCompare { args.append("--checksum") }
            if options.dryRun { args.append("--dry-run") }
            if options.bwlimitMB > 0 {
                // Obmedzené na 100 GB/s: obrovská alebo nekonečná hodnota by pri prevode na Int zhodila jadro.
                let limit = options.bwlimitMB.isFinite ? min(options.bwlimitMB, 100_000) : 100_000
                args.append("--bwlimit=\(max(1, Int((limit * 1024).rounded())))")
            }
            if removeSources { args.append("--remove-source-files") }
            if let dir = options.backupDir, JobOptions.isSafeBackupDir(dir) {
                args += ["--backup", "--backup-dir=\(dir)"]
            }
            if options.ownTempDir == true, !Self.isRemote(options.destination) {
                // FAT ukladá čas s presnosťou na 2 s: bez tolerancie by sa nezmenené súbory kopírovali pri každej zálohe.
                args += ["--temp-dir=" + DiskBackup.tempFolder, "--modify-window=1"]
                #if os(Windows)
                // Zväzok sa tu bez správcu naraz vyprázdniť nedá, preto rsync čaká na zápis každého súboru.
                args.append("--fsync")
                #endif
            }
            #if os(macOS)
            // To isté pri obyčajnom kopírovaní a zrkadlení. Pri presune nie (zdroj sa maže) a pri „neprepisovať
            // novšie“ tiež nie (súbor s rovnakým časom a inou veľkosťou by sa preskočil): porovnáva sa presne.
            if options.ownTempDir != true, options.mode == .copy || options.mode == .mirror, options.updateOnly != true,
               !Self.isRemote(options.destination), FATMirror.isOnFAT(normalizedDestination(options.destination)) {
                args.append("--modify-window=1")
            }
            #endif
            if let link = options.linkDest, JobOptions.isSafeLinkDest(link) {
                args.append("--link-dest=\(link)")
            }
        case .cleanup:
            return []
        }

        if options.xattrs, let option = tool.xattrOption { args.append(option) }
        // Overenie ich nedostane: s nimi by rsync existujúce súbory vôbec neporovnal a „overené“ by nič neznamenalo.
        // Rozdiely v preskočených súboroch potom RsyncJob neberie ako chybu, len neoznačí prenos za overený.
        if phase != .verify {
            if options.ignoreExisting == true { args.append("--ignore-existing") }
            if options.updateOnly == true { args.append("--update") }
        }
        if let list = options.skipListPath {
            args.append("--exclude-from=" + (pair != nil ? RemotePair.skipListToken : Platform.toolPath(list)))
        }
        if nothingLeft { args.append("--exclude=*") }
        if options.mode == .mirror { args.append("--delete") }
        // Pred vylúčeniami aj voľbami navyše: rsync berie prvé pravidlo, ktoré sedí.
        if let list = options.protectListPath {
            args.append("--filter=merge " + (pair != nil ? RemotePair.protectListToken : Platform.toolPath(list)))
        }
        args += excludeArguments(options)
        if let list = options.filesFromPath {
            args.append("--files-from=" + (pair != nil ? RemotePair.filesFromToken : Platform.toolPath(list)))
        }
        if let pair {
            // Server → server: rsync na A posiela priamo na B; ssh ku B a pripnuté kľúče hostiteľa dá `RemotePair`.
            // Voľby navyše pred `-e`: rsync berie posledné `-e`, takže pripnuté ssh ku B nič neprepíše.
            args += extra
            if options.safeLinks == true { args.append("--safe-links") }
            args += ["-e", pair.remoteShell]
            args += protectionArguments(tool: tool)
            args.append("--")
            args += pair.sourceArguments(options)
            args.append(pair.destinationArgument(options))
            return args
        }
        // SSH so zdieľaným spojením, aby sa heslo pýtalo raz a nie pri každej fáze.
        if let host = (options.sources + [options.destination]).compactMap({ RemoteLocation($0)?.host }).first {
            args += SSH.shellArguments(for: host)
            args += protectionArguments(tool: tool)
        }
        args += openrsyncArguments(options: options, tool: tool)
        args += extra
        if options.safeLinks == true { args.append("--safe-links") }
        // Za "--" už rsync nič neberie ako prepínač, ani cestu začínajúcu pomlčkou.
        args.append("--")
        args += sourceArguments(options)
        args.append(destinationArgument(options.destination))
        return args
    }

    /// openrsync (Apple) si pri miestnom prenose spustí druhú polovicu ako „rsync“ z PATH. Keď je tam rsync z Homebrew,
    /// presun sa pri súboroch, ktoré sa nedajú otvoriť (na FAT aj miznúce „._“), navždy zasekne – preto tá istá cesta.
    /// Pri presune na server sa dvojici nedá zabrániť: zaseknutie tam zachytí StallGuard (--timeout rsyncu by zhodil aj
    /// pozastavený presun alebo server, ktorý dlho potichu ráta).
    static func openrsyncArguments(options: JobOptions, tool: RsyncTool) -> [String] {
        guard tool.version.hasPrefix("openrsync") else { return [] }
        let remote = (options.sources + [options.destination]).contains { RemoteLocation($0) != nil || isRemote($0) }
        return remote ? [] : ["--rsync-path=" + tool.path]
    }

    /// Dlhé voľby, ktorých hodnota smie stáť v ďalšom argumente (rsync 3.5 a openrsync).
    private static let longWithValue: Set<String> = [
        "--address", "--backup-dir", "--block-size", "--bwlimit", "--checksum-choice", "--cc", "--checksum-seed", "--chmod", "--chown",
        "--compare-dest", "--compress-choice", "--zc", "--compress-level", "--zl", "--compress-threads", "--zt", "--confine-root",
        "--contimeout", "--copy-as", "--copy-dest", "--debug", "--early-input", "--exclude", "--exclude-from", "--files-from", "--filter",
        "--groupmap", "--iconv", "--include", "--include-from", "--info", "--link-dest", "--log-file", "--log-file-format", "--log-format",
        "--max-alloc", "--max-delete", "--max-size", "--min-size", "--modify-window", "--nice", "--only-write-batch", "--out-format", "--outbuf",
        "--partial-dir", "--password-file", "--port", "--protocol", "--read-batch", "--remote-option", "--rsh", "--rsync-path",
        "--skip-compress", "--sockopts", "--stderr", "--stop-after", "--stop-at", "--suffix", "--temp-dir", "--timeout", "--time-limit",
        "--usermap", "--write-batch",
    ]
    private static let shortWithValue: Set<Character> = ["e", "f", "B", "T", "M", "@"]

    /// Dlhé voľby bez hodnoty (rsync 3.5 a openrsync).
    private static let longFlags: Set<String> = Set("""
        8-bit-output acls append append-verify archive atimes backup blocking-io checksum compress copy-devices copy-dirlinks copy-links
        copy-unsafe-links crtimes cvs-exclude del delay-symlinks delay-updates delete delete-after delete-before delete-delay delete-during
        delete-excluded delete-missing-args devices dirs dry-run executability existing extended-attributes fake-super force from0 fsync
        fuzzy group hard-links human-readable i-d i-r ignore-errors ignore-existing ignore-missing-args ignore-non-existing ignore-times
        inc-recursive inplace insecure-links ipv4 ipv6 itemize-changes keep-dirlinks links list-only mkpath msgs2stderr munge-links
        numeric-ids old-args old-compress old-dirs omit-dir-times omit-link-times one-file-system open-noatime owner partial perms
        preallocate progress protect-args prune-empty-dirs quiet recursive relative remove-sent-files remove-source-files safe-links
        secluded-args size-only sparse specials stats super times trust-sender update verbose whole-file write-devices xattrs
        no-D no-W no-acls no-append no-atimes no-backup no-blocking-io no-bwlimit no-c no-checksum no-compress no-contimeout no-crtimes no-d
        no-delay-updates no-devices no-dirs no-force no-from0 no-fuzzy no-g no-group no-h no-hard-links no-human-readable no-i no-i-d
        no-i-r no-iconv no-ignore-errors no-implied-dirs no-inc-recursive no-inplace no-itemize-changes no-l no-links no-m no-mkpath no-motd
        no-msgs2stderr no-munge-links no-numeric-ids no-o no-old-args no-omit-dir-times no-omit-link-times no-one-file-system no-open-noatime
        no-owner no-p no-partial no-perms no-progress no-protect-args no-prune-empty-dirs no-relative no-s no-secluded-args no-sparse
        no-specials no-super no-t no-timeout no-times no-v no-verbose no-whole-file no-write-devices no-x no-xattrs no-z
        """.split(whereSeparator: \.isWhitespace).map { "--" + $0 })

    /// Voľba, ktorú poznáme celým menom. openrsync prijme aj skratku („--delet“), takú by naše kontroly prehliadli.
    static func isKnown(_ option: ExtraOption) -> Bool {
        option.long.isEmpty || longWithValue.contains(option.long) || longFlags.contains(option.long)
    }

    /// Jedna voľba z volieb navyše aj so svojou hodnotou, takže hodnota („-f '- build'“) sa nikdy nečíta ako prepínač.
    struct ExtraOption {
        /// Pôvodné argumenty (dva, keď je hodnota zvlášť).
        var words: [String]
        /// Dlhá voľba bez „=hodnota“; inak prázdne.
        var long = ""
        /// Prepínače spojené v jednom argumente („-aI“ → a, I); ten s hodnotou je posledný.
        var flags: [Character] = []
        var value: String?
    }

    static func options(_ words: [String]) -> [ExtraOption] {
        var out: [ExtraOption] = [], i = 0
        while i < words.count {
            let word = words[i]
            i += 1
            var option = ExtraOption(words: [word])
            if word == "--" {
                // Za „--“ už voľby nie sú.
                option.long = word
                out.append(option)
                out += words[i...].map { ExtraOption(words: [$0]) }
                break
            }
            var wantsValue = false
            if word.hasPrefix("--") {
                let parts = word.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                option.long = String(parts[0])
                if parts.count == 2 { option.value = String(parts[1]) } else { wantsValue = longWithValue.contains(option.long) }
            } else if word.hasPrefix("-") {
                option.flags = shortFlags(word)
                if let last = option.flags.last, shortWithValue.contains(last) {
                    let attached = String(word.dropFirst(1 + option.flags.count))
                    if attached.isEmpty { wantsValue = true } else { option.value = attached }
                }
            }
            if wantsValue, i < words.count {
                option.value = words[i]
                option.words.append(words[i])
                i += 1
            }
            out.append(option)
        }
        return out
    }

    static func extraOptions(_ extraArgs: String) -> [ExtraOption] { options(splitArguments(extraArgs)) }

    /// Prepínače spojené v jednom argumente („-aI“ → a, I). Za prepínačom s hodnotou („-essh“, „-B1024“) už nie sú.
    static func shortFlags(_ argument: String) -> [Character] {
        guard argument.hasPrefix("-"), !argument.hasPrefix("--") else { return [] }
        var flags: [Character] = []
        for flag in argument.dropFirst() {
            flags.append(flag)
            if shortWithValue.contains(flag) { break }
        }
        return flags
    }

    /// Argumenty bez daných volieb (aj keď sú v zhluku); ostatné ostanú, ako boli.
    static func removing(long: Set<String>, short: Set<Character>, from words: [String]) -> [String] {
        options(words).flatMap { option -> [String] in
            if long.contains(option.long) { return [] }
            guard option.flags.contains(where: { short.contains($0) }) else { return option.words }
            let kept = option.flags.filter { !short.contains($0) }
            if kept.isEmpty { return [] }
            let attached = String(option.words[0].dropFirst(1 + option.flags.count))
            return ["-" + String(kept) + attached] + option.words.dropFirst()
        }
    }

    /// Opak `splitArguments` (tá pozná len úvodzovky a apostrofy, nie spätnú lomku).
    static func joinArguments(_ words: [String]) -> String {
        words.map { word in
            if !word.isEmpty, !word.contains(where: { "\"' \t\n".contains($0) }) { return word }
            return word.split(separator: "'", omittingEmptySubsequences: false).map { "'" + $0 + "'" }.joined(separator: "\"'\"")
        }.joined(separator: " ")
    }

    /// `-u`, `--update` a `--ignore-existing` z vlastných parametrov ako voľby úlohy: overenie ich potom nedostane a presun
    /// vie, že preskočený súbor do cieľa neprišiel (inak by sa zdroj zmazal alebo by sa ohlásilo „overené“).
    static func adoptSkipping(_ options: JobOptions) -> JobOptions {
        let extra = extraOptions(options.extraArgs)
        let update = extra.contains { $0.long == "--update" || $0.flags.contains("u") }
        let existing = extra.contains { $0.long == "--ignore-existing" }
        guard update || existing else { return options }
        var out = options
        if update { out.updateOnly = true }
        if existing { out.ignoreExisting = true }
        out.extraArgs = joinArguments(removing(long: ["--update", "--ignore-existing"], short: ["u"], from: splitArguments(options.extraArgs)))
        return out
    }

    /// Voľby, ktoré menia alebo potlačia výpis zmien, z ktorého sa číta, čo je iné.
    static let outputOptions: Set<String> = stderrOptions.union(["--quiet", "--out-format", "--log-format", "--info", "--no-itemize-changes", "--no-i"])

    /// Presmerujú výpis na chybový výstup, kde ho nečítame.
    static let stderrOptions: Set<String> = ["--stderr", "--msgs2stderr", "--no-msgs2stderr"]

    /// Vlastné parametre pre overenie: bez volieb, s ktorými by rsync rozdiel zamlčal (preskočil by ho alebo nevypísal).
    static func verifyExtraArguments(_ options: JobOptions) -> [String] {
        var long = outputOptions.union(["--update", "--ignore-existing", "--append", "--append-verify", "--no-checksum", "--no-c", "--no-dry-run", "--no-n"])
        // Presun: čo sa v cieli nevytvorilo, do cieľa neprišlo.
        if options.mode == .move { long.formUnion(["--existing", "--ignore-non-existing"]) }
        return removing(long: long, short: ["q", "u"], from: splitArguments(options.extraArgs))
    }

    /// Medzi vlastnými parametrami je uchovávanie starších verzií (`-b`, `--backup`, `--backup-dir`).
    static func usesBackup(_ extraArgs: String) -> Bool {
        extraOptions(extraArgs).contains { ["--backup", "--backup-dir"].contains($0.long) || $0.flags.contains("b") }
    }

    /// Je medzi voľbami navyše `-R` / `--relative`?
    static func usesRelative(_ extraArgs: String) -> Bool {
        extraOptions(extraArgs).contains { $0.long == "--relative" || $0.flags.contains("R") }
    }

    /// Priamo označené súbory, ktoré sa majú preskočiť, sa medzi zdroje vôbec nedajú: rsync v macOS (openrsync) na súbor
    /// uvedený v príkaze vzor „/názov“ nepoužije a prepísal by ho napriek „Preskočiť“. Keď sú preskočené všetky, jeden zdroj
    /// ostane (bez zdroja by rsync cieľ len vypísal) a `nothingLeft` povie, že sa má vylúčiť vzorom `*`, ktorý platí aj naň.
    static func withoutSkippedSources(_ options: JobOptions) -> (options: JobOptions, nothingLeft: Bool) {
        guard !options.contentsOnly, options.filesFromPath == nil, let list = options.skipListPath,
              let data = FileManager.default.contents(atPath: list) else { return (options, false) }
        let skipped = Set(String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init))
        // S -R (--relative) sa súbor v cieli volá celou cestou zdroja, inak len svojím názvom. Porovnáva sa práve jedno: cesta
        // zdroja sa môže zhodovať s preskočeným súborom v inom označenom priečinku a tento by sa potom ticho neskopíroval.
        let relative = usesRelative(options.extraArgs)
        let kept = options.sources.filter { source in
            let remote = RemoteLocation(source)
            let name = relative ? String((remote?.path ?? source).drop { $0 == "/" }) : remote?.lastComponent ?? (source as NSString).lastPathComponent
            return !skipped.contains(OverwriteCheck.excludePattern(name))
        }
        guard kept.count < options.sources.count else { return (options, false) }
        var out = options
        out.sources = kept.isEmpty ? Array(options.sources.prefix(1)) : kept
        return (out, kept.isEmpty)
    }

    /// Vylúčenia úlohy (priečinok verzií a vlastné vzory); rovnaké pre prenos, overenie aj skúšobný výpis poistky.
    static func excludeArguments(_ options: JobOptions) -> [String] {
        var args: [String] = []
        // Priečinok verzií leží v cieli: zrkadlenie ho nesmie zmazať a overenie ho nesmie hlásiť ako rozdiel.
        if let dir = options.backupDir, JobOptions.isSafeBackupDir(dir), let top = dir.split(separator: "/").first {
            args.append("--exclude=/\(top)/")
        }
        for pattern in options.excludePatterns { args.append("--exclude=\(pattern)") }
        return args
    }

    /// Z voľby navyše len filtrovacie voľby (nič, čo by mohlo zapisovať alebo mazať): `--exclude`, `--include`,
    /// `--filter`, `-f`, `--exclude-from`, `--include-from`, `-C`; hodnota v nasledujúcom argumente ide s nimi.
    static func filterArguments(fromExtra extra: String) -> [String] {
        let long: Set<String> = ["--exclude", "--include", "--filter", "--exclude-from", "--include-from"]
        return extraOptions(extra).flatMap { option -> [String] in
            if long.contains(option.long) || option.long == "--cvs-exclude" { return option.words }
            var out = option.flags.filter { $0 == "C" || $0 == "F" }.map { "-" + String($0) }
            if option.flags.last == "f", let value = option.value { out += ["-f", value] }
            return out
        }
    }

    /// Ochrana názvov na serveri pred shellom: moderný rsync ich pošle mimo príkazového riadka (-s).
    static func protectionArguments(tool: RsyncTool) -> [String] {
        tool.protectsNames ? ["-s"] : []
    }

    /// Starý rsync cestu na serveri odovzdá shellu, takže názov so špeciálnymi znakmi by sa mohol
    /// vykonať ako príkaz. Vráti prvú takú cestu; s moderným rsyncom vždy nil.
    static func unsafeRemotePath(in paths: [String], tool: RsyncTool) -> String? {
        guard !tool.protectsNames else { return nil }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "._-/@+,%=~"))
        return paths.first { path in
            guard isRemote(path) else { return false }
            // Démon (host::modul/cesta, rsync://host/modul/cesta): modul ani žiadna časť cesty nesmie začínať pomlčkou.
            if isDaemon(path) {
                let rest: Substring
                if hasDaemonScheme(path) {
                    rest = path.dropFirst(8).drop { $0 != "/" }
                } else if let range = path.range(of: "::") {
                    rest = path[range.upperBound...]
                } else {
                    rest = Substring(path)
                }
                if rest.split(separator: "/", omittingEmptySubsequences: true).contains(where: { $0.hasPrefix("-") }) { return true }
            }
            // Pri pochybnosti odmietame: čo sa nedá rozobrať ako server:cesta, kontrolujeme celé.
            let checked = RemoteLocation(path)?.path ?? path.replacingOccurrences(of: ":", with: "")
            // Cesta začínajúca pomlčkou by bola pre rsync na serveri prepínač (napr. --log-file=…).
            return checked.hasPrefix("-") || !checked.unicodeScalars.allSatisfy { allowed.contains($0) }
        }
    }

    static var unsafeRemoteMessage: String {
        L("Vstavaný rsync v macOS nevie bezpečne pracovať s názvami na serveri, ktoré obsahujú medzery alebo špeciálne znaky. Nainštalujte novší rsync: ikona v menu lište → Nainštalovať novší rsync…")
    }

    static var oldServerMessage: String {
        L("Rsync na serveri je starý (napríklad openrsync na inom Macu) a nevie bezpečne pracovať s názvami, ktoré obsahujú medzery alebo špeciálne znaky. Nainštalujte na serveri GNU rsync 3.1 alebo novší; na Macu ho potom treba aj určiť voľbou navyše --rsync-path=/opt/homebrew/bin/rsync.")
    }

    /// rsync vo výpisoch nahrádza „netlačiteľné“ bajty zápisom \#ooo (osmičkovo) – v prostredí
    /// LC_ALL=C aj časti písmen s diakritikou. Vráti pôvodný text.
    /// Nový riadok a návrat vozíka (\#012, \#015) ostanú zapísané: výpisy sa potom delia na riadky
    /// a názov s novým riadkom (napr. podstrčený na serveri) by inak vyrobil ďalšiu, falošnú položku.
    /// `oneName`: `data` je už jedno oddelené meno, takže sa smie dekódovať aj nový riadok (inak by rozdelil riadok).
    static func decodeOutput(_ data: Data, oneName: Bool = false, keepControls: Bool = false) -> String {
        let bytes = [UInt8](data)
        var out: [UInt8] = []
        out.reserveCapacity(bytes.count)
        var i = 0
        func octal(_ b: UInt8) -> UInt8? { (48...55).contains(b) ? b - 48 : nil }
        while i < bytes.count {
            if bytes[i] == 92, i + 4 <= bytes.count - 1, bytes[i + 1] == 35,
               let a = octal(bytes[i + 2]), a < 4, let b = octal(bytes[i + 3]), let c = octal(bytes[i + 4]),
               oneName || (a << 6 | b << 3 | c != 10 && a << 6 | b << 3 | c != 13),
               !keepControls || (a << 6 | b << 3 | c >= 32 && a << 6 | b << 3 | c != 127) {
                out.append(a << 6 | b << 3 | c)
                i += 5
            } else {
                out.append(bytes[i])
                i += 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    static func display(phase: Phase, options: JobOptions, tool: RsyncTool) -> String {
        ([tool.path] + arguments(phase: phase, options: options, tool: tool))
            .map(shellQuote)
            .joined(separator: " ")
    }

    static func shellQuote(_ s: String) -> String {
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_=./:,@+~%")
        if !s.isEmpty && s.unicodeScalars.allSatisfy({ safe.contains($0) }) { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Jednoduché delenie na argumenty s podporou úvodzoviek.
    static func splitArguments(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        var quote: Character?
        var hasToken = false
        for ch in text {
            if let q = quote {
                if ch == q { quote = nil } else { current.append(ch) }
            } else if ch == "\"" || ch == "'" {
                quote = ch
                hasToken = true
            } else if ch == " " || ch == "\t" || ch == "\n" {
                if hasToken || !current.isEmpty { result.append(current) }
                current = ""
                hasToken = false
            } else {
                current.append(ch)
            }
        }
        if hasToken || !current.isEmpty { result.append(current) }
        return result
    }
}


/// Poistky pred lokálnym prenosom, ktoré nesmú závisieť od okna (platia aj pre príkazový riadok, rscc a plánovanie).
enum TransferGuard {
    struct FileID: Hashable { let dev: Int64; let ino: Int64 }

    /// Identita položky (zariadenie + inode) bez nasledovania odkazu; nil, keď ju systém nevie povedať.
    static func id(_ path: String) -> FileID? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: path),
              let dev = (a[.systemNumber] as? NSNumber)?.int64Value,
              let ino = (a[.systemFileNumber] as? NSNumber)?.int64Value, ino != 0 else { return nil }
        return FileID(dev: dev, ino: ino)
    }

    /// Cesta tak, ako ju rozloží operačný systém: po zložkách od koreňa, odkaz sa nasleduje v mieste, kde stojí, takže „..“
    /// za odkazom ide do rodiča CIEĽA odkazu (nie lexikálne, ako `URL.standardized`). `tail` je počet posledných
    /// zložiek, ktoré ešte neexistujú (visiaci odkaz sa rozloží cez svoj cieľ). „..“ za neexistujúcou zložkou ju zruší
    /// (vytvorila by sa tak). Nasledovanie odkazov je obmedzené na 40 rozbalení spolu.
    static func physical(_ raw: String) -> (path: String, tail: Int) {
        physicalLimited(raw) ?? (URL(fileURLWithPath: (raw as NSString).expandingTildeInPath).standardized.path, 0)
    }

    /// Ako `physical`, ale s jedným rozpočtom na celé rozloženie (najviac 40 rozbalení odkazov spolu, ako jadro): odkaz,
    /// ktorého cieľ spomína sám seba dvakrát, by sa pri limite na jednu vetvu rozrástol exponenciálne. nil = cesta sa
    /// nedá rozložiť (zacyklené odkazy, jadro by vrátilo ELOOP).
    static func physicalLimited(_ raw: String) -> (path: String, tail: Int)? {
        var budget = 40
        return resolvePhysical(raw, budget: &budget)
    }

    /// Chyba pre cestu, ktorú sa nedá rozložiť; pri mazacích režimoch sa prenos nespustí.
    static var unresolvableMessage: String {
        L("rsync sa nepodarilo spustiť: \(String(cString: strerror(ELOOP)))")
    }

    private static func resolvePhysical(_ raw: String, budget: inout Int) -> (path: String, tail: Int)? {
        let expanded = (raw as NSString).expandingTildeInPath
        #if os(Windows)
        return (URL(fileURLWithPath: expanded).standardized.path, 0)
        #else
        let fm = FileManager.default
        let full = expanded.hasPrefix("/") ? expanded : fm.currentDirectoryPath + "/" + expanded
        var stack: [String] = []
        var tail = 0
        func rebuild(_ path: String) { stack = path.split(separator: "/").map(String.init) }
        for comp in full.split(separator: "/", omittingEmptySubsequences: true).map(String.init) {
            if comp == "." { continue }
            if comp == ".." {
                if !stack.isEmpty { stack.removeLast() }
                if tail > 0 { tail -= 1 }
                continue
            }
            let candidate = "/" + (stack + [comp]).joined(separator: "/")
            if tail > 0 { stack.append(comp); tail += 1; continue }
            guard let attrs = try? fm.attributesOfItem(atPath: candidate) else {
                stack.append(comp); tail = 1; continue
            }
            if (attrs[.type] as? FileAttributeType) == .typeSymbolicLink,
               let target = try? fm.destinationOfSymbolicLink(atPath: candidate) {
                budget -= 1
                if budget < 0 { return nil }
                guard let resolved = resolvePhysical(target.hasPrefix("/") || target.hasPrefix("~") ? target
                                                     : "/" + stack.joined(separator: "/") + "/" + target, budget: &budget) else { return nil }
                rebuild(resolved.path)
                tail = resolved.tail
            } else {
                stack.append(comp)
            }
        }
        return ("/" + stack.joined(separator: "/"), tail)
        #endif
    }

    /// Cieľový priečinok: skutočná cesta (aj keď ešte neexistuje – potom z najbližšieho existujúceho predka),
    /// jeho identita a identity všetkých predkov.
    struct Destination {
        var real: String
        var id: FileID?
        var isNew: Bool
        var ancestors: Set<FileID>
    }

    static func destination(_ raw: String) -> Destination? {
        guard let (path, tail) = physicalLimited(RsyncCommand.normalizedDestination(raw)) else { return nil }
        let parts = path.split(separator: "/").map(String.init)
        let base = "/" + parts.dropLast(tail).joined(separator: "/")
        var ancestors = Set<FileID>()
        var walk = base
        for _ in 0..<64 {
            if let id = id(walk) { ancestors.insert(id) }
            let parent = (walk as NSString).deletingLastPathComponent
            if parent == walk || parent.isEmpty { break }
            walk = parent
        }
        return Destination(real: path, id: tail == 0 ? id(base) : nil, isNew: tail > 0, ancestors: ancestors)
    }

    /// Bez identity (sieťové disky, FUSE, Windows) sa porovnáva text; pri mazaní bez ohľadu na veľkosť písmen
    /// (zbytočné odmietnutie je lacnejšie ako stratené dáta).
    private static func sameText(_ a: String, _ b: String, deleting: Bool) -> Bool {
        deleting ? a.lowercased() == b.lowercased() : a == b
    }

    private static func isSame(_ d: Destination, path: String, id: FileID?, deleting: Bool) -> Bool {
        guard !d.isNew else { return sameText(d.real, path, deleting: deleting) }
        if let id, let did = d.id { return id == did }
        return sameText(d.real, path, deleting: deleting)
    }

    private static func isInside(_ d: Destination, path: String, id: FileID?, deleting: Bool) -> Bool {
        if let id, d.ancestors.contains(id) { return true }
        let prefix = path == "/" ? "/" : path + "/"
        return sameText(d.real, path, deleting: deleting)
            || (deleting ? d.real.lowercased().hasPrefix(prefix.lowercased()) : d.real.hasPrefix(prefix))
    }

    /// Zdroj bez koncových lomiek (ako ho dostane rsync).
    private static func stripped(_ source: String) -> String {
        var s = (source as NSString).expandingTildeInPath
        while s.count > 1 && s.hasSuffix("/") { s.removeLast() }
        return s
    }

    /// Lokálny prenos, pri ktorom by cieľ bol samotný zdroj (rovnaký priečinok cez odkaz, inú veľkosť písmen alebo
    /// alias), alebo pri ktorom by sa presúvaný/zrkadlený priečinok kopíroval sám do seba. openrsync v takom
    /// prípade s `--remove-source-files` zdroj zmaže. Vráti text chyby, alebo nil, keď je všetko v poriadku.
    static func selfProblem(_ o: JobOptions) -> String? {
        guard o.mode != .verify, RemoteLocation(o.destination) == nil, !RsyncCommand.isRemote(o.destination),
              !o.sources.contains(where: { RemoteLocation($0) != nil || RsyncCommand.isRemote($0) }) else { return nil }
        let deleting = o.mode == .move || o.mode == .mirror
        // Cesta, ktorú sa nedá rozložiť (zacyklené odkazy): pri mazaní sa nespustí, pri kopírovaní to rsync zvládne sám (ELOOP).
        guard let dest = destination(o.destination) else { return deleting ? unresolvableMessage : nil }
        func same(_ name: String) -> String {
            L("Zdroj „\(name)“ a cieľ sú tá istá položka (aj cez odkaz alebo iný zápis cesty) – prenos sa nespustil, aby sa nič nezmazalo ani neprepísalo.")
        }
        func inside(_ name: String) -> String {
            L("Cieľ leží vnútri zdroja „\(name)“, ktorý sa presúva alebo zrkadlí – prenos sa nespustil, aby sa nič nezmazalo.")
        }
        for source in o.sources {
            let raw = stripped(source)
            let last = (raw as NSString).lastPathComponent
            let dotLike = last == "." || last == ".." || raw == "/"
            guard let r = physicalLimited(raw)?.path else { if deleting { return unresolvableMessage }; continue }   // aj s odkazom na konci
            let name = dotLike ? (r as NSString).lastPathComponent : last
            let contents = (o.contentsOnly || o.filesFromPath != nil || dotLike) && RsyncCommand.isDirectory(r)
            if contents {
                if isSame(dest, path: r, id: id(r), deleting: deleting) { return same(name) }
                if deleting && isInside(dest, path: r, id: id(r), deleting: deleting) { return inside(name) }
                if !dotLike { continue }
            }
            // Samotná položka leží v rodičovi, ktorý sa rozloží fyzicky (odkaz v ceste, „..“ za odkazom).
            let rawParent = (raw as NSString).deletingLastPathComponent
            guard let parent = dotLike ? (r as NSString).deletingLastPathComponent
                                       : physicalLimited(rawParent.isEmpty ? "." : rawParent)?.path else { if deleting { return unresolvableMessage }; continue }
            let item = dotLike ? r : (parent == "/" ? "/" + last : parent + "/" + last)
            if isSame(dest, path: parent, id: id(parent), deleting: deleting) { return same(name) }
            if !dest.isNew, let own = id(item), let target = id((dest.real as NSString).appendingPathComponent(name)), own == target {
                return same(name)
            }
            let type = (try? FileManager.default.attributesOfItem(atPath: item))?[.type] as? FileAttributeType
            if deleting, type == .typeDirectory {
                if isInside(dest, path: item, id: id(item), deleting: deleting) { return inside(name) }
            }
        }
        return nil
    }

    // MARK: - Rovnaké názvy zdrojov

    /// Názov, ktorý majú dva zdroje z rôznych priečinkov – v cieli by z nich ostal len jeden (a presun by zmazal oba).
    /// Obsah priečinkov sa zlučuje, ten sem nepatrí; s `-R` ostávajú celé cesty.
    static func duplicateName(_ o: JobOptions) -> String? {
        guard o.mode != .verify, o.filesFromPath == nil, o.sources.count > 1, !RsyncCommand.usesRelative(o.extraArgs) else { return nil }
        var seen: [String: String] = [:]
        for source in o.sources {
            let remote = RsyncCommand.isRemote(source)
            if remote && (o.contentsOnly || source.hasSuffix("/")) { continue }
            if !remote && o.contentsOnly && RsyncCommand.isDirectory(source) { continue }
            let path = remote ? source : stripped(source)
            let name = remote ? RemoteLocation(path)?.lastComponent ?? (path as NSString).lastPathComponent
                              : (path as NSString).lastPathComponent
            let key = SSHCopy.foldedName(name)
            if let other = seen[key], other != path { return name }
            seen[key] = path
        }
        return nil
    }

    // MARK: - Zrkadlenie z (efektívne) prázdneho zdroja

    /// Z volieb navyše len tie, ktoré menia spôsob pripojenia (výpis bez nich by na server nedosiahol).
    static func connectionArguments(_ extra: String) -> [String] {
        let long: Set<String> = ["--rsh", "--rsync-path", "--port", "--password-file"]
        return RsyncCommand.extraOptions(extra).flatMap { option -> [String] in
            if long.contains(option.long) { return option.value == nil ? [] : option.words }
            if option.flags.last == "e", let value = option.value { return ["-e", value] }
            return []
        }
    }

    /// Zrkadlenie zo servera: zdroj sa vypíše s filtrami úlohy. Prázdny, chýbajúci alebo nevypísateľný = text chyby.
    /// Volá sa mimo hlavného vlákna.
    static func remoteSourceProblem(_ o: JobOptions, tool: RsyncTool, run: FolderCompare.Run = FolderCompare.Run()) -> String? {
        for source in o.sources where RsyncCommand.isRemote(source) {
            // Aj pri prenose server → server: výpis ide z tohto počítača, so starým rsyncom nie s každým názvom.
            if let problem = RsyncCommand.remoteProblem(in: [source], tool: tool) { return problem.message }
            let host = RemoteLocation(source)?.host
            func list(_ path: String) -> [String]? {
                var args = ["-d", "--list-only"]
                if let skip = o.skipListPath { args.append("--exclude-from=" + Platform.toolPath(skip)) }
                args += RsyncCommand.excludeArguments(o) + RsyncCommand.filterArguments(fromExtra: o.extraArgs)
                args += connectionArguments(o.extraArgs)
                if let host { args += SSH.shellArguments(for: host) + RsyncCommand.protectionArguments(tool: tool) }
                let killer = DispatchWorkItem { run.cancel() }
                DispatchQueue.global().asyncAfter(deadline: .now() + 180, execute: killer)
                let (status, output, _) = FolderCompare.rsync(args + ["--", path], host: host, tool: tool, run: run)
                killer.cancel()
                return status == 0 ? output.split(separator: "\n").map(String.init) : nil
            }
            var path = o.contentsOnly ? RemoteLocation(source)?.contentsArgument ?? source : source
            var lines = list(path)
            // Priečinok ako položka: rozhoduje, čo je v ňom.
            if !path.hasSuffix("/"), lines?.first?.hasPrefix("d") == true {
                path += "/"
                lines = list(path)
            }
            let name = (source as NSString).lastPathComponent
            guard let lines, !lines.isEmpty else {
                return L("Zdroj „\(name)“ sa nedá vypísať (chýba, alebo je server nedostupný) – zrkadlenie sa nespustilo, aby nič nezmazalo v cieli.")
            }
            if path.hasSuffix("/"), lines.count == 1 {
                return L("Zdrojový priečinok „\(name)“ je prázdny – zrkadlenie by zmazalo všetko v cieli. Prenos sa nespustil (odpojený disk alebo nesynchronizovaný cloudový priečinok?).")
            }
        }
        return nil
    }

    // MARK: - Výpis zdroja

    /// Položka z výpisu zdroja; `path` je cesta vzhľadom na cieľ.
    struct SourceItem {
        /// Prvý znak práv: `d` priečinok, `-` súbor, `l` odkaz, `p`, `s`, `b`, `c`.
        let kind: Character
        let path: String
        /// Všetky mená, ktoré by odkaz s nejednoznačným riadkom (viac „ -> “) mohol mať.
        var candidates: [String] = []

        var unclear: Bool { candidates.count > 1 }
    }

    enum SourceList {
        case items([SourceItem])
        /// Výpis sa nepodaril alebo mu nerozumieme; `status` je kód rsyncu (0 = výpis prebehol).
        case failed(status: Int32, errors: String)
        case timedOut
    }

    static let listTimeout: TimeInterval = 1800

    static var listTimeoutMessage: String {
        L("Výpis súborov pred prenosom trval pridlho, preto sa prenos nespustil. Skúste preniesť naraz menej priečinkov.")
    }

    /// Výpis všetkého, čo by prenos preniesol (s filtrami úlohy). Volá sa mimo hlavného vlákna.
    /// `filtered: false`: aj to, čo úloha vynecháva (okrem priečinka verzií).
    static func listSource(_ o: JobOptions, tool: RsyncTool, run: FolderCompare.Run, filtered: Bool = true) -> SourceList {
        let unknown = SourceList.failed(status: 0, errors: "")
        var o = o
        if !filtered {
            o.excludes = ""
            o.excludeDSStore = false
            o.skipListPath = nil
            o.noLinks = nil
        }
        let (options, nothingLeft) = RsyncCommand.withoutSkippedSources(o)
        if nothingLeft { return .items([]) }
        // Výpis sa púšťa pred bežnou kontrolou mien: bez „-s“ by meno zdroja na serveri vykonal jeho shell.
        guard RsyncCommand.remoteProblem(in: options.sources, tool: tool) == nil else { return unknown }
        let extra = RsyncCommand.extraOptions(options.extraArgs)
        var args = [options.archive ? "-a" : "-rlt", "--list-only"]
        if options.noLinks == true { args.append("--no-links") }
        if tool.isModern { args.append("-8") }
        if let skip = options.skipListPath { args.append("--exclude-from=" + Platform.toolPath(skip)) }
        args += RsyncCommand.excludeArguments(options)
        if filtered { args += RsyncCommand.filterArguments(fromExtra: options.extraArgs) }
        for option in extra {
            if ["--copy-links", "--copy-dirlinks", "--copy-unsafe-links", "--relative"].contains(option.long) { args += option.words }
            args += option.flags.filter { "LkR".contains($0) }.map { "-" + String($0) }
        }
        args += connectionArguments(options.extraArgs)
        if let list = options.filesFromPath { args.append("--files-from=" + Platform.toolPath(list)) }
        let host = options.sources.compactMap { RemoteLocation($0)?.host }.first
        if let host { args += SSH.shellArguments(for: host) + RsyncCommand.protectionArguments(tool: tool) }
        // Neexistujúci cieľ: bez neho by rsync posledný z viacerých zdrojov pokladal za cieľ a nevypísal ho. S --list-only
        // sa nič nevytvorí.
        args += ["--"] + RsyncCommand.sourceArguments(options) + ["/nonexistent/rsync-commander-list/"]
        let killer = DispatchWorkItem { run.cancel() }, started = Date()
        DispatchQueue.global().asyncAfter(deadline: .now() + listTimeout, execute: killer)
        let (status, output, errors) = FolderCompare.rsync(args, host: host, tool: tool, run: run)
        killer.cancel()
        if run.isCancelled, Date().timeIntervalSince(started) >= listTimeout { return .timedOut }
        guard !run.isCancelled else { return unknown }
        return listed(status, output, errors)
    }

    private static func listed(_ status: Int32, _ output: String, _ errors: String) -> SourceList {
        // 23 a 24: časť zdroja sa nedá prečítať alebo zmizla. Tú neprečíta ani prenos; vypísané sa skontroluje.
        guard status == 0 || ((status == 23 || status == 24) && onlyReadErrors(errors)),
              let items = parseList(output) else { return .failed(status: status, errors: errors) }
        return .items(items)
    }

    /// Riadky výpisu `--list-only`. nil = riadok, ktorému nerozumieme.
    static func parseList(_ output: String) -> [SourceItem]? {
        let regex = try! NSRegularExpression(pattern: #"^([-dlbcps])\S{9,10}\s+(?:[\d,.]+\s+)?\d{4}/\d\d/\d\d \d\d:\d\d:\d\d (.+)$"#,
                                             options: .dotMatchesLineSeparators)
        var items: [SourceItem] = []
        for part in output.split(separator: "\n") {
            let line = String(part), ns = line as NSString
            guard let m = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else {
                // Vynechaná položka je v poriadku; iný neznámy riadok znamená, že výpisu nerozumieme.
                if line.hasPrefix("skipping ") || line.hasPrefix("ignoring unsafe symlink ") || line.allSatisfy(\.isWhitespace) { continue }
                return nil
            }
            func clean(_ path: String) -> String { path.split(separator: "/").filter { $0 != "." }.joined(separator: "/") }
            let kind = Character(ns.substring(with: m.range(at: 1))), text = ns.substring(with: m.range(at: 2))
            guard kind == "l" else { items.append(SourceItem(kind: kind, path: clean(text))); continue }
            let pieces = text.components(separatedBy: " -> ")
            guard pieces.count > 1 else { return nil }
            let names = (1..<pieces.count).map { clean(pieces[..<$0].joined(separator: " -> ")) }
            items.append(SourceItem(kind: kind, path: names[0], candidates: names))
        }
        return items
    }

    /// Všetky chyby rsyncu vo výpise sú o čítaní zdroja (práva, zmiznutý súbor).
    static func onlyReadErrors(_ errors: String) -> Bool {
        let lines = errors.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).filter { $0.hasPrefix("rsync") || $0.hasPrefix("file has vanished") }
        let known = ["Permission denied", "Operation not permitted", "No such file or directory", "Input/output error", "vanished",
                     "rsync error: some files", "rsync warning: some files", "receiver has empty file list"]
        return !lines.isEmpty && lines.allSatisfy { line in known.contains { line.contains($0) } }
    }

    // MARK: - Mená líšiace sa len zápisom diakritiky alebo veľkosťou písmen

    /// Na takom disku (APFS, FAT) je „é“ zložené aj rozložené, „A“ aj „a“ ten istý súbor, no rsync ich berie ako dve mená:
    /// pri mazaní položiek navyše ho v cieli zmaže a nahrá znova, hoci ho mal preskočiť, alebo ho po prenose zmaže a už
    /// nenahrá. Treba to len tam, kde rsync súbor zmazaný pod starým menom nemusí nahradiť tým istým.
    static func needsAliasCheck(_ o: JobOptions) -> Bool {
        guard o.mode != .verify, o.viaSSH != true, o.viaMac != true, deletes(o) else { return false }
        if o.ignoreExisting == true || o.updateOnly == true || o.noLinks == true || o.safeLinks == true || keepsFiltered(o) { return true }
        let losing: Set<String> = ["--existing", "--ignore-non-existing", "--max-size", "--min-size", "--delete-after", "--delete-delay",
                                   "--append", "--append-verify", "--no-links", "--no-l", "--safe-links", "--no-devices", "--no-specials", "--no-D"]
        return RsyncCommand.extraOptions(o.extraArgs).contains { losing.contains($0.long) }
    }

    /// Úloha niečo zo zdroja vynecháva a v cieli to má ostať (s --delete-excluded sa to maže zámerne). Samotné .DS_Store
    /// sa neráta, je pri každej úlohe.
    static func keepsFiltered(_ o: JobOptions) -> Bool {
        var own = o
        own.excludeDSStore = false
        guard o.skipListPath != nil || !own.excludePatterns.isEmpty || !RsyncCommand.filterArguments(fromExtra: o.extraArgs).isEmpty else { return false }
        return !RsyncCommand.extraOptions(o.extraArgs).contains { $0.long == "--delete-excluded" }
    }

    private static var unsureNames: String {
        L("Nedá sa spoľahlivo zistiť, či sa niektoré mená v zdroji a v cieli nelíšia len zápisom diakritiky alebo veľkosťou písmen. Zrkadlenie by pri tom mohlo v cieli zmazať alebo prepísať súbory, preto sa nespustilo.")
    }

    /// Položky cieľa (cesty vzhľadom naň), ktoré sú pre disk tým istým súborom ako položka zdroja s iným zápisom mena:
    /// rsync ich nesmie zmazať. Keď sa to nedá zistiť spoľahlivo, vráti dôvod, prečo sa prenos nespustí.
    /// Volá sa mimo hlavného vlákna. `pair`: na cieľ sa pýta zdrojový server, tento počítač ho nemusí vidieť.
    static func aliasedNames(_ o: JobOptions, tool: RsyncTool, run: FolderCompare.Run = FolderCompare.Run(), pair: RemotePair.Plan? = nil)
        -> (problem: String?, protect: [String]) {
        guard needsAliasCheck(o) else { return (nil, []) }
        var all = o
        all.noLinks = nil
        switch listSource(all, tool: tool, run: run, filtered: !keepsFiltered(o)) {
        case .items(let items): return aliases(of: items, o, tool: tool, run: run, pair: pair)
        case .timedOut: return (listTimeoutMessage, [])
        case .failed: return (unsureNames, [])
        }
    }

    /// To isté pre známy výpis zdroja.
    static func aliases(of items: [SourceItem], _ o: JobOptions, tool: RsyncTool, run: FolderCompare.Run, pair: RemotePair.Plan? = nil)
        -> (problem: String?, protect: [String]) {
        let unsure = (unsureNames, [String]())
        let existing: [SourceItem]
        switch listDestination(o, tool: tool, run: run, pair: pair) {
        case .items(let found): existing = found
        case .timedOut: return (listTimeoutMessage, [])
        case .failed: return unsure
        }
        // Prázdny výpis (chýba aj samotný priečinok) znamená, že cieľ ešte nie je.
        if existing.isEmpty, !RsyncCommand.isRemote(o.destination), isPresent(RsyncCommand.normalizedDestination(o.destination)) { return unsure }
        // Swift porovnáva reťazce bez ohľadu na zápis diakritiky, preto všade bajty.
        func plain(_ path: String) -> String {
            path.replacingOccurrences(of: "\\#012", with: "\n").replacingOccurrences(of: "\\#015", with: "\r")
        }
        func last(_ path: String) -> Substring { path.split(separator: "/").last ?? "" }
        var exact = Set<[UInt8]>(), folded: [String: [String]] = [:]
        for item in existing {
            for path in (item.unclear ? item.candidates : [item.path]).map(plain) where !path.isEmpty {
                exact.insert(Array(path.utf8))
                folded[SSHCopy.foldedName(path), default: []].append(path)
            }
        }
        let wanted = items.flatMap { $0.unclear ? $0.candidates : [$0.path] }.map(plain).filter { !$0.isEmpty }
        let named = Set(wanted.map { Array($0.utf8) })
        var pairs: [(source: String, keep: String)] = []
        for path in wanted where !exact.contains(Array(path.utf8)) {
            for other in folded[SSHCopy.foldedName(path)] ?? [] where !last(other).utf8.elementsEqual(last(path).utf8) {
                let keep = (path.split(separator: "/").dropLast() + [last(other)]).joined(separator: "/")
                if !named.contains(Array(keep.utf8)) { pairs.append((path, keep)) }
            }
        }
        if pairs.isEmpty { return (nil, []) }
        guard !pairs.contains(where: { $0.keep.contains("\\#") || $0.keep.contains("\u{FFFD}") || $0.source.contains("\\#") }),
              let found = existingPaths(pairs.map(\.source), destination: o, pair: pair) else { return unsure }
        var seen = Set<[UInt8]>()
        let protect = zip(pairs, found).filter { $0.1 && seen.insert(Array($0.0.keep.utf8)).inserted }.map { $0.0.keep }
        return protect.count > 50_000 ? unsure : (nil, protect)
    }

    /// Všetko, čo je v cieli (bez priečinka verzií).
    private static func listDestination(_ o: JobOptions, tool: RsyncTool, run: FolderCompare.Run, pair: RemotePair.Plan?) -> SourceList {
        if let pair {
            guard RsyncCommand.unsafeRemotePath(in: [pair.destination.full], tool: pair.tool) == nil else { return .failed(status: 0, errors: "") }
            var plain = JobOptions()
            plain.excludeDSStore = false
            plain.backupDir = o.backupDir
            let args = [o.archive ? "-a" : "-rlt", "--list-only"] + (pair.tool.isModern ? ["-8"] : []) + RsyncCommand.excludeArguments(plain)
                + ["-e", pair.remoteShell] + RsyncCommand.protectionArguments(tool: pair.tool) + ["--", pair.destinationArgument(o)]
            // Čo server vypíše pri prihlásení, do zoznamu nepatrí.
            let marker = "RSC:list", script = "echo \(marker)\n" + pair.script(arguments: args, options: plain, control: false)
            let output = RemotePair.runOnServer(pair.sourceHost, script: script, timeout: listTimeout, stop: { run.isCancelled })
            if output.status == -2, !run.isCancelled { return .timedOut }
            guard !run.isCancelled, let start = output.out.range(of: marker + "\n") else { return .failed(status: output.status, errors: output.err) }
            return listed(output.status, RsyncCommand.decodeOutput(Data(output.out[start.upperBound...].utf8)), output.err)
        }
        var there = o
        // Vlnovku a medzery okolo rieši prenos tiež takto.
        there.sources = [RsyncCommand.normalizedDestination(o.destination)]
        there.contentsOnly = true
        there.filesFromPath = nil
        there.extraArgs = RsyncCommand.joinArguments(connectionArguments(o.extraArgs))
        return listSource(there, tool: tool, run: run, filtered: false)
    }

    /// Položka na tejto ceste je (odkaz sa nenasleduje). `lstat` dostane meno presne, FileManager by na Macu zmenil zápis diakritiky.
    private static func isPresent(_ path: String) -> Bool {
        #if os(Windows)
        return (try? FileManager.default.attributesOfItem(atPath: path)) != nil
        #else
        var info = stat()
        return lstat(path, &info) == 0
        #endif
    }

    /// Ktoré z ciest (vzhľadom na cieľ) v cieli sú; nil = nedá sa zistiť.
    private static func existingPaths(_ paths: [String], destination o: JobOptions, pair: RemotePair.Plan?) -> [Bool]? {
        guard let remote = RemoteLocation(o.destination) else {
            guard !RsyncCommand.isRemote(o.destination) else { return nil }
            let base = RsyncCommand.normalizedDestination(o.destination)
            return paths.map { isPresent(base + "/" + $0) }
        }
        // Vlastné ssh či port: náš príkaz by mohol pozerať inam než prenos.
        let words = connectionArguments(o.extraArgs)
        guard !words.contains(where: { $0 == "-e" || $0.hasPrefix("--rsh") || $0.hasPrefix("--port") }), SSH.isValidHost(remote.host) else { return nil }
        let path = SSHCopy.remotePath(remote.path)
        guard !path.hasPrefix("~") else { return nil }
        let script = "cd -- \(SSH.quote(path.isEmpty ? "." : path)) || exit 3\n"
            + "xargs -0 sh -c 'for f; do if [ -e \"./$f\" ] || [ -L \"./$f\" ]; then echo RSC:1; else echo RSC:0; fi; done' sh\necho RSC:done\n"
        let input = Data(paths.map { $0 + "\0" }.joined().utf8)
        let output = pair?.runOnDestination(script: script, input: input, timeout: 600)
            ?? RemotePair.runOnServer(remote.host, script: script, input: input, timeout: 600)
        let lines = output.out.split(separator: "\n").filter { $0.hasPrefix("RSC:") }
        guard output.status == 0, lines.last == "RSC:done", lines.count == paths.count + 1 else { return nil }
        return lines.dropLast().map { $0 == "RSC:1" }
    }

    /// Zapíše pravidlá, podľa ktorých rsync tieto cesty v cieli nezmaže (ako argumenty by sa ich veľa nezmestilo).
    static func writeProtectList(_ paths: [String]) -> String? {
        let rules = paths.map { path -> String in
            // Nový riadok by pravidlo rozdelil: nahradí ho zástupný znak, ostatné sa potom musia rušiť lomkou.
            guard path.unicodeScalars.contains(where: { $0 == "\n" || $0 == "\r" }) else { return "P " + OverwriteCheck.excludePattern(path) }
            var rule = "P /"
            for scalar in path.unicodeScalars {
                if "*?[]\\".unicodeScalars.contains(scalar) { rule += "\\" }
                if scalar == "\n" || scalar == "\r" { rule += "?" } else { rule.unicodeScalars.append(scalar) }
            }
            return rule
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-protect-\(UUID().uuidString).txt")
        return FileManager.default.createFile(atPath: url.path, contents: Data((rules.joined(separator: "\n") + "\n").utf8),
                                              attributes: [.posixPermissions: 0o600]) ? url.path : nil
    }

    // MARK: - Vlastné parametre, s ktorými sa nedá bezpečne preniesť

    static func refusedOptionMessage(_ option: String) -> String {
        L("Voľba „\(option)“ sa nedá použiť: prenos by s ňou neurobil to, čo má, alebo by sa jeho výsledok nedal skontrolovať.")
    }

    /// Vlastný parameter, s ktorým by rsync nič nepreniesol, len niečo vypísal, alebo by druhá strana robila niečo, o čom
    /// naše kontroly nevedia (presun by potom zmazal, čo do cieľa neprišlo).
    static func refusedOption(_ o: JobOptions) -> String? {
        guard o.viaSSH != true else { return nil }
        let never: Set<String> = ["--list-only", "--version", "--help", "--no-r", "--no-recursive", "--daemon", "--server", "--sender",
                                  "--read-batch", "--only-write-batch"]
        let harmless: Set<String> = ["--fake-super", "--super", "--log-file", "--log-file-format", "--bwlimit", "--timeout", "--contimeout",
                                     "--sockopts", "--fsync"]
        func isHarmless(_ words: [String]) -> Bool {
            RsyncCommand.options(words).allSatisfy { !$0.words[0].hasPrefix("-") || harmless.contains($0.long) }
        }
        return RsyncCommand.extraOptions(o.extraArgs).first { option in
            if never.contains(option.long) || option.flags.contains("V") { return true }
            if option.long == "--compare-dest" { return o.mode == .move }
            // Preskočené a chránené mená by „--delete-excluded“ v cieli zmazal a nenahradil.
            if option.long == "--delete-excluded" { return o.skipListPath != nil }
            if option.long == "--remote-option" || option.flags.last == "M" {
                return !(option.value.map { $0.hasPrefix("-") && isHarmless([$0]) } ?? false)
            }
            if option.long == "--rsync-path", let value = option.value {
                // „rsync --delete“: voľby za menom programu.
                let words = RsyncCommand.splitArguments(value)
                guard let program = words.lastIndex(where: { $0.hasSuffix("rsync") }) else { return false }
                return !isHarmless(Array(words[(program + 1)...]))
            }
            return false
        }?.words[0]
    }

    // MARK: - Prenos cez tento počítač

    /// Voľba navyše, s ktorou by dočasná kópia nebola celá alebo by sa dostala inam: nahratie na cieľ (a mazanie po ňom)
    /// by vychádzalo z neúplného obsahu.
    static func relayRefusedOption(_ o: JobOptions) -> String? {
        let refused: Set<String> = ["--existing", "--ignore-non-existing", "--append", "--append-verify", "--compare-dest", "--relative",
                                    "--no-checksum", "--no-c", "--remove-source-files", "--remove-sent-files"]
        let extra = RsyncCommand.extraOptions(o.extraArgs)
        if let option = extra.first(where: { refused.contains($0.long) || $0.flags.contains("R") }) { return option.words[0] }
        guard deletes(o) else { return nil }
        if o.filesFromPath != nil { return "--files-from" }
        // -FF vynechá súbory s pravidlami, takže nahrávanie by ich už nepoznalo a zmazalo by, čo chránia.
        return extra.reduce(0) { $0 + $1.flags.filter { $0 == "F" }.count } > 1 ? "-FF" : nil
    }

    /// Prenos v cieli maže položky navyše (zrkadlenie alebo `--delete…` medzi vlastnými parametrami).
    static func deletes(_ o: JobOptions) -> Bool {
        o.mode == .mirror || RsyncCommand.extraOptions(o.extraArgs).contains { $0.long == "--del" || $0.long.hasPrefix("--delete") }
    }

    /// Dve rôzne mená, z ktorých by na disku bez rozlišovania veľkosti písmen ostalo jedno.
    static func caseTwins(_ items: [SourceItem]) -> (String, String)? {
        var seen: [String: String] = [:]
        for item in items {
            let key = SSHCopy.foldedName(item.path)
            if let other = seen[key], !other.utf8.elementsEqual(item.path.utf8) { return (other, item.path) }
            seen[key] = item.path
        }
        return nil
    }

    /// Rozlišuje disk s priečinkom `folder` veľkosť písmen? (zapíše a zmaže skúšobný súbor)
    static func isCaseSensitive(_ folder: String) -> Bool {
        let fm = FileManager.default, probe = folder + "/rsc-pismena"
        defer { try? fm.removeItem(atPath: probe) }
        return fm.createFile(atPath: probe, contents: nil) && !fm.fileExists(atPath: folder + "/RSC-PISMENA")
    }

    /// Čo zo zdroja v dočasnej kópii `data` chýba (odkaz mimo stromu, zariadenie, --max-size…): v cieli sa to nesmie zmazať.
    /// nil = nedá sa presne povedať, čo chýba.
    static func missingInCopy(_ items: [SourceItem], data: String) -> [String]? {
        func exists(_ path: String) -> Bool {
            (try? FileManager.default.attributesOfItem(atPath: (data as NSString).appendingPathComponent(path))) != nil
        }
        var missing: [String] = []
        for item in items where !item.path.isEmpty {
            if (item.unclear ? item.candidates : [item.path]).contains(where: exists) { continue }
            // Nový riadok je vo výpise zapísaný ako \#012.
            if item.path.contains("\\#"), exists(item.path.replacingOccurrences(of: "\\#012", with: "\n").replacingOccurrences(of: "\\#015", with: "\r")) { continue }
            if item.unclear || !OverwriteCheck.canExclude([item.path]) { return nil }
            missing.append(item.path)
        }
        return missing
    }

    // MARK: - Zrkadlenie z prázdneho miestneho zdroja

    /// Názov (priečinok len s `isDir`) zhoduje s jednoduchým vzorom `--exclude`: obyčajné názvy a `*` / `?`. Vzor s
    /// `[…]`, `\`, lomkou vo vnútri alebo čímkoľvek, čo nevieme vyhodnotiť, sa nezhoduje (položka „prežije“).
    static func matchesSimpleExclude(_ pattern: String, name: String, isDir: Bool, anchoredOK: Bool) -> Bool {
        var p = pattern
        if p.isEmpty || p.hasPrefix("+ ") || p.hasPrefix("- ") || p.hasPrefix("!") || p.hasPrefix("#") || p.hasPrefix(";") { return false }
        var dirOnly = false
        if p.hasSuffix("/") { dirOnly = true; p.removeLast() }
        if p.hasPrefix("/") { if !anchoredOK { return false }; p.removeFirst() }
        if p.isEmpty || p.contains("/") || p.contains("[") || p.contains("\\") { return false }
        if dirOnly && !isDir { return false }
        let pat = Array(p.unicodeScalars), str = Array(name.unicodeScalars)
        // klasický glob s `*` (bez lomky v názve, takže „**“ je to isté) a `?`
        var pi = 0, si = 0, star = -1, mark = 0
        while si < str.count {
            if pi < pat.count, pat[pi] == "*" { star = pi; mark = si; pi += 1 }
            else if pi < pat.count, pat[pi] == "?" || pat[pi] == str[si] { pi += 1; si += 1 }
            else if star >= 0 { pi = star + 1; mark += 1; si = mark }
            else { return false }
        }
        while pi < pat.count, pat[pi] == "*" { pi += 1 }
        return pi == pat.count
    }

    /// Vzor, ktorý `matchesSimpleExclude` vie vyhodnotiť (obyčajné názvy, `*`, `?`).
    static func isSimpleExclude(_ pattern: String) -> Bool {
        var p = pattern
        if p.isEmpty || p.hasPrefix("+ ") || p.hasPrefix("- ") || p.hasPrefix("!") || p.hasPrefix("#") || p.hasPrefix(";") { return false }
        if p.hasSuffix("/") { p.removeLast() }
        if p.hasPrefix("/") { p.removeFirst() }
        return !(p.isEmpty || p.contains("/") || p.contains("[") || p.contains("\\"))
    }

    /// Vzory úlohy: `--exclude` (vrátane .DS_Store a vlastných), priečinok verzií a všetky riadky zoznamu preskočených
    /// (`--exclude-from`). Pravidlá, ktoré nevieme vyhodnotiť, ostávajú v zozname (rozhodne `isSimpleExclude`).
    static func effectiveExcludes(_ o: JobOptions) -> [String] {
        var list = o.excludePatterns
        if let dir = o.backupDir, JobOptions.isSafeBackupDir(dir), let top = dir.split(separator: "/").first { list.append("/\(top)/") }
        if let path = o.skipListPath, let data = FileManager.default.contents(atPath: path), data.count <= 8 << 20 {
            let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: { $0 == "\n" || $0 == "\r" }).map(String.init)
            list += lines.filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix(";") }
        }
        return list
    }

    /// Počet položiek prvej úrovne, ktoré rsync pri tomto prenose naozaj vidí (výpis `-d --list-only` s rovnakými
    /// filtrami, nič sa nezapisuje). nil, keď sa výpis nepodarilo získať.
    static func survivingTopLevelCount(_ o: JobOptions, directory src: String, tool: RsyncTool = .current) -> Int? {
        var args = ["-d", "--list-only"]
        if let list = o.skipListPath { args.append("--exclude-from=" + Platform.toolPath(list)) }
        args += RsyncCommand.excludeArguments(o)
        args += RsyncCommand.filterArguments(fromExtra: o.extraArgs)
        args += ["--", Platform.toolPath(src) + "/"]
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool.path)
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 15, execute: killer)
        let data = out.fileHandleForReading.readDataToEndOfFile()
        while p.isRunning { Thread.sleep(forTimeInterval: 0.002) }
        killer.cancel()
        guard p.terminationStatus == 0 else { return nil }
        var lines = String(decoding: data, as: UTF8.self).split(whereSeparator: { $0 == "\n" }).map(String.init)
        // Prvý riadok je vždy samotný priečinok („.“).
        guard let first = lines.first, first.hasPrefix("d"), first.hasSuffix(" .") else { return nil }
        lines.removeFirst()
        return lines.count
    }

    /// Zrkadlenie z prázdneho lokálneho priečinka (odpojený disk, nesynchronizovaný cloudový priečinok) by
    /// zmazalo všetko v cieli. Prázdny je aj priečinok, z ktorého rsync s filtrami úlohy (.DS_Store, vzory,
    /// zoznam preskočených, voľby navyše) nevidí na prvej úrovni nič; to zistíme jeho vlastným výpisom. Keď výpis
    /// zlyhá, rozhodne vlastné porovnanie a čo sa nedá vyhodnotiť, sa berie ako „neprežije“ (zrkadlenie sa odmietne).
    static func emptySourceProblem(_ o: JobOptions, tool: RsyncTool = .current) -> String? {
        guard o.mode == .mirror, o.filesFromPath == nil else { return nil }
        let patterns = effectiveExcludes(o)
        for source in o.sources where RemoteLocation(source) == nil && !RsyncCommand.isRemote(source) {
            let raw = stripped(source)
            guard let src = physicalLimited(raw)?.path else { return unresolvableMessage }
            guard RsyncCommand.isDirectory(src) else { continue }
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: src) else {
                return L("Priečinok sa nedá prečítať: \(src) – nič sa neprenieslo.")
            }
            if !names.isEmpty {
                if let count = survivingTopLevelCount(o, directory: src, tool: tool) {
                    guard count == 0 else { continue }
                } else {
                    let uncertain = patterns.contains { !isSimpleExclude($0) } || !RsyncCommand.filterArguments(fromExtra: o.extraArgs).isEmpty
                    let survivors = names.filter { name in
                        let type = (try? FileManager.default.attributesOfItem(atPath: src + "/" + name))?[.type] as? FileAttributeType
                        return !patterns.contains { matchesSimpleExclude($0, name: name, isDir: type == .typeDirectory, anchoredOK: o.contentsOnly) }
                    }
                    guard survivors.isEmpty || uncertain else { continue }
                }
            }
            return L("Zdrojový priečinok „\((src as NSString).lastPathComponent)“ je prázdny – zrkadlenie by zmazalo všetko v cieli. Prenos sa nespustil (odpojený disk alebo nesynchronizovaný cloudový priečinok?).")
        }
        return nil
    }
}
