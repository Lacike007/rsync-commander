#if canImport(AppKit)
import AppKit
#else
import Foundation
#endif

/// Kontrola pred kopírovaním alebo presunom: ktoré súbory v cieli už sú a líšia sa.
/// Robí sa skúšobným behom rsyncu, nič sa pri nej neprenáša.
enum OverwriteCheck {
    struct Conflict {
        /// Cesta tak, ako ju vypíše rsync (vzhľadom na cieľ).
        let path: String
        /// Čo sa líši: veľkosť, čas, obsah.
        let reason: String
    }

    struct Result {
        var conflicts: [Conflict] = []
        var newFiles = 0
        /// Nové priečinky, odkazy a podobne – čokoľvek ďalšie, čo by prenos v cieli vytvoril.
        var otherChanges = 0

        /// Kontrola nevidela všetko (napr. nečitateľný priečinok) – konfliktov môže byť viac.
        var incomplete = false

        /// V cieli už je všetko a zhoduje sa – prenos by nič neurobil.
        var nothingToDo: Bool { conflicts.isEmpty && newFiles == 0 && otherChanges == 0 && !incomplete }
    }

    enum Decision {
        case overwrite, skipExisting, onlyOlder, cancel
    }

    private static let lineRegex = try! NSRegularExpression(pattern: #"^([<>ch.])([fdLDS])(\S{7,14}) (.+)$"#,
        options: .dotMatchesLineSeparators)   // „.“ inak nezachytí U+2028/U+0085 v názve súboru

    /// Má zmysel len pri bežnom kopírovaní a presune; zrkadlenie má vlastné varovanie.
    static func applies(to options: JobOptions) -> Bool {
        Preferences.askBeforeOverwrite && (options.mode == .copy || options.mode == .move)
            && !options.dryRun && options.filesFromPath == nil && options.viaSSH != true   // tar prepíše, ponuka to povie
            && options.ignoreExisting != true && options.updateOnly != true && options.skipListPath == nil
    }

    /// `pair`: rsync beží na serveri A (server → server).
    static func arguments(_ options: JobOptions, tool: RsyncTool, pair: RemotePair.Plan? = nil) -> [String] {
        // %n bez „ -> cieľ odkazu“, ktorý by sa nedal odlíšiť od názvu.
        var args = [options.archive ? "-a" : "-rlt", "--dry-run", "--out-format=%i %n"]
        if options.checksumCompare { args.append("--checksum") }
        if tool.isModern { args.append("-8") }
        for pattern in options.excludePatterns { args.append("--exclude=\(pattern)") }
        if pair == nil, let host = (options.sources + [options.destination]).compactMap({ RemoteLocation($0)?.host }).first {
            args += SSH.shellArguments(for: host) + RsyncCommand.protectionArguments(tool: tool)
        }
        // Z výpisu sa číta, čo sa prepíše: nič ho nesmie zmeniť ani potlačiť.
        args += RsyncCommand.removing(long: RsyncCommand.outputOptions, short: ["q"], from: RsyncCommand.splitArguments(options.extraArgs))
        if options.safeLinks == true { args.append("--safe-links") }
        if let pair {
            args += ["-e", pair.remoteShell] + RsyncCommand.protectionArguments(tool: tool)
            return args + ["--"] + pair.sourceArguments(options) + [pair.destinationArgument(options)]
        }
        return args + ["--"] + RsyncCommand.sourceArguments(options) + [RsyncCommand.destinationArgument(options.destination)]
    }

    /// `kept`: výpis toho istého behu s --ignore-existing. Čo sa v `output` tvári ako nové, ale tam chýba, v cieli
    /// už je (súbor, ktorý nahradí odkaz či priečinok, a opačne) a prenosom sa stratí.
    static func parse(_ output: String, kept: String? = nil) -> Result {
        var result = Result()
        let others = kept.map { Set($0.split(separator: "\n").map(String.init)) }
        var replacedFolders: [String] = []
        for raw in output.split(separator: "\n") {
            let line = String(raw)
            let ns = line as NSString
            guard let m = lineRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let action = ns.substring(with: m.range(at: 1))
            let kind = ns.substring(with: m.range(at: 2))
            let flags = ns.substring(with: m.range(at: 3))
            var path = ns.substring(with: m.range(at: 4))
            // Obsah priečinka, ktorý nahradí súbor, je naozaj nový.
            if let others, action != ".", flags.allSatisfy({ $0 == "+" }), !others.contains(line),
               !replacedFolders.contains(where: { path.hasPrefix($0) }) {
                if kind == "d" { replacedFolders.append(path.hasSuffix("/") ? path : path + "/") }
                while path.hasSuffix("/") { path.removeLast() }
                result.conflicts.append(Conflict(path: path, reason: L("nahradí položku iného druhu")))
                continue
            }
            guard action == "<" || action == ">", kind == "f" else {
                if action != "." { result.otherChanges += 1 }
                continue
            }
            if flags.hasPrefix("+") {
                result.newFiles += 1
                continue
            }
            var reasons: [String] = []
            if flags.contains("s") { reasons.append(L("iná veľkosť")) }
            if flags.contains("t") || flags.contains("T") { reasons.append(L("iný čas zmeny")) }
            if flags.hasPrefix("c") { reasons.append(L("iný obsah")) }
            result.conflicts.append(Conflict(path: path, reason: reasons.isEmpty ? L("líši sa") : reasons.joined(separator: ", ")))
        }
        return result
    }

    /// Kontrola mimo hlavného vlákna. nil = nedá sa zistiť nič; `incomplete` = rsync skončil 23 (niečo nevidel).
    private static func check(_ options: JobOptions, tool client: RsyncTool) -> Result? {
        var tool = client
        if options.viaMac != true, case .none = RemotePair.layout(options) {
            let paths = options.sources + [options.destination]
            tool = ServerRsync.tool(client, paths: paths, extraArgs: options.extraArgs)
            if RsyncCommand.unsafeRemotePath(in: paths, tool: tool) != nil { return nil }
        }
        // openrsync a iné než obyčajné kopírovanie: prenos sa nespustí (povie to jadro), nie je sa na čo pýtať.
        let refused = Result(otherChanges: 1)
        if TransferGuard.refusedOption(options) != nil { return refused }
        let plain = ServerRsync.isPlainCopy(options)
        if !plain, tool.server?.isOpenrsync == true || (options.viaMac != true && tool.version.hasPrefix("openrsync")) { return refused }
        var execute: ([String]) -> (Int32, String)
        if options.viaMac != true, case .pair(let sources, let destination) = RemotePair.layout(options) {
            // Server → server: rsync skúšobne beží na serveri A tým istým spojením ako prenos.
            var prepared = RemotePair.prepare(a: sources[0], b: destination)
            prepared.plan?.tool.server = ServerRsync.probe(host: destination.host, extraArgs: options.extraArgs)
            if !plain, let plan = prepared.plan,
               plan.tool.version.hasPrefix("openrsync") || plan.tool.server?.isOpenrsync == true { return refused }
            guard prepared.check.result == .ok, let plan = prepared.plan,
                  RsyncCommand.unsafeRemotePath(in: [destination.full], tool: plan.tool) == nil,
                  // Čo by sa so starým rsyncom nespustilo (pozri `startPair`), sa ani neskúša.
                  ServerRsync.pairProblem(options, source: plan.tool,
                                          destinationKnown: ServerRsync.isKnown(host: destination.host, extraArgs: options.extraArgs)) == nil
            else { return nil }
            tool.server = plan.tool.server
            execute = { extra in
                let args = extra + arguments(options, tool: plan.tool, pair: plan)
                let output = RemotePair.runOnServer(plan.sourceHost, script: plan.script(arguments: args, options: options, control: false),
                                                    timeout: 1800)
                return (output.status, RsyncCommand.decodeOutput(Data(output.out.utf8)))
            }
        } else {
            let host = (options.sources + [options.destination]).compactMap { RemoteLocation($0)?.host }.first
            execute = { extra in
                let (status, output, _) = FolderCompare.rsync(extra + arguments(options, tool: tool), host: host, tool: tool,
                                                              run: FolderCompare.Run())
                return (status, output)
            }
        }
        // openrsync na serveri pri neexistujúcom cieľovom priečinku neoznačí nové súbory „+++“, len `<f.........`
        // (rovnaký súbor bez -I neprenáša, takže to nie je existujúci).
        let extra = RsyncCommand.extraOptions(options.extraArgs)
        if tool.server?.isOpenrsync == true, !extra.contains(where: { $0.flags.contains("I") || $0.long == "--ignore-times" }) {
            let run = execute
            execute = { added in
                let (status, output) = run(added)
                return (status, output.replacingOccurrences(of: #"(?m)^([<>])f\.{9} "#, with: "$1f+++++++++ ", options: .regularExpression))
            }
        }
        let (status, output) = execute([])
        guard status == 0 || status == 23 || status == 24 else { return nil }
        var result = parse(output)
        if result.newFiles > 0 || result.otherChanges > 0 {
            let (second, kept) = execute(["--ignore-existing"])
            // 23 tu býva aj preto, že pod súborom v cieli sa nedá nič vypísať.
            if second == 0 || second == 23 || second == 24 {
                result = parse(output, kept: kept)
            } else {
                result.incomplete = true
            }
        }
        if status == 23 { result.incomplete = true }
        // openrsync na serveri ukáže priečinok na mieste súboru či odkazu ako nový aj s --ignore-existing,
        // a pri prenose ten súbor zmaže: na nové priečinky sa treba opýtať servera samého.
        if tool.server?.isOpenrsync == true, let remote = RemoteLocation(options.destination) {
            addReplacedByFolder(&result, output: output, remote: remote)
        }
        return result
    }

    /// Nové priečinky z výpisu `output`, na ktorých mieste na serveri je niečo iné než priečinok.
    private static func addReplacedByFolder(_ result: inout Result, output: String, remote: RemoteLocation) {
        var folders: [String] = []
        for raw in output.split(separator: "\n") {
            let line = String(raw)
            let ns = line as NSString
            guard let m = lineRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  ns.substring(with: m.range(at: 2)) == "d", ns.substring(with: m.range(at: 3)).allSatisfy({ $0 == "+" })
            else { continue }
            var path = ns.substring(with: m.range(at: 4))
            while path.hasSuffix("/") { path.removeLast() }
            // Názov s únikovým kódom alebo s neplatným UTF-8 sa na serveri nenájde – radšej „nevidel všetko“.
            if has(path, "\\#") || path.unicodeScalars.contains("\u{FFFD}") { result.incomplete = true }
            if !path.isEmpty, path != "." { folders.append(path) }
        }
        let target = SSHCopy.remotePath(remote.path)
        // `~meno` rsync na serveri rozvinie, v úvodzovkách nie: hľadalo by sa inde.
        if target.utf8.first == UInt8(ascii: "~") { result.incomplete = true; return }
        // „Nič tam nie je“ smie povedať len o cieli, ktorý naozaj neexistuje.
        let enter = remote.path.isEmpty ? "" : "cd -- \(SSH.quote(target)) 2>/dev/null || "
            + "{ if [ -e \(SSH.quote(target)) ] || [ -L \(SSH.quote(target)) ]; then exit 1; fi; echo end; exit 0; }; "
        for start in stride(from: 0, to: folders.count, by: 500) {
            let part = Array(folders[start..<min(start + 500, folders.count)])
            let script = enter + "i=0; for d in " + part.map { SSH.quote($0) }.joined(separator: " ")
                + "; do if [ -L \"$d\" ] || { [ -e \"$d\" ] && [ ! -d \"$d\" ]; }; then echo $i; fi; i=$((i+1)); done; echo end"
            let done = DispatchSemaphore(value: 0)
            var answer: (status: Int32, output: String) = (-1, "")
            let task = SSH.run(host: remote.host, command: script) { status, output in
                answer = (status, output)
                done.signal()
            }
            // `run` odpovedá na hlavnom vlákne – kontrola beží mimo neho.
            guard done.wait(timeout: .now() + 120) == .success else {
                task.cancel()
                result.incomplete = true
                return
            }
            let lines = answer.output.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            guard answer.status == 0, lines.last == "end" else {
                result.incomplete = true
                return
            }
            for i in lines.dropLast().compactMap({ Int($0) }) where part.indices.contains(i) {
                if !result.conflicts.contains(where: { $0.path.utf8.elementsEqual(part[i].utf8) }) {
                    result.conflicts.append(Conflict(path: part[i], reason: L("nahradí položku iného druhu")))
                }
            }
        }
    }

    /// `completion(výsledok)` na hlavnom vlákne; nil, ak sa kontrola nepodarila – vtedy sa treba opýtať.
    static func run(_ options: JobOptions, tool: RsyncTool = .current, completion: @escaping (Result?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result = check(options, tool: tool)
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static let sizeFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        return f
    }()
    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    /// Veľkosť a čas zmeny jedného súboru.
    struct Info {
        let size: Int64
        let date: Date?

        /// rsync s --partial dá neúplnému súboru po prerušenom prenose zámerne čas 0 (1.1.1970),
        /// aby ho ďalší prenos nepovažoval za hotový – namiesto toho dátumu sa to povie slovami.
        var isUnfinished: Bool { (date?.timeIntervalSince1970).map { $0 >= 0 && $0 < 1 } ?? false }

        var text: String {
            let size = OverwriteCheck.sizeFormatter.string(fromByteCount: self.size)
            if isUnfinished { return "\(size) – " + L("neúplný (prerušený prenos), Prepísať ho dokončí") }
            return date.map { "\(size), \(OverwriteCheck.dateFormatter.string(from: $0))" } ?? size
        }
    }

    /// Najviac toľkoto súborov sa v otázke vypíše aj s veľkosťami.
    static let listed = 300

    /// Veľkosti súborov `paths` (vzhľadom na `root`) – lokálne priamo, na serveri jedným príkazom cez SSH.
    /// `completion` sa volá na hlavnom vlákne; nil znamená, že sa údaj nepodarilo zistiť.
    static func infos(root: String, paths: [String], completion: @escaping ([Info?]) -> Void) {
        guard !paths.isEmpty else {
            completion([])
            return
        }
        if let remote = RemoteLocation(root) {
            // GNU stat aj BSD stat; pre každý súbor jeden riadok „veľkosť čas“, pri chybe „-“.
            let loop = "for f in " + paths.map { SSH.quote($0) }.joined(separator: " ")
                + "; do stat -c '%s %Y' -- \"$f\" 2>/dev/null || stat -f '%z %m' -- \"$f\" 2>/dev/null || echo -; done"
            let command = remote.path.isEmpty ? loop : "cd -- \(SSH.quote(SSHCopy.remotePath(remote.path))) && \(loop)"
            SSH.run(host: remote.host, command: command) { _, output in
                let lines = output.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
                guard lines.count == paths.count else {
                    completion(paths.map { _ in nil })
                    return
                }
                completion(lines.map { line in
                    let parts = line.split(separator: " ")
                    guard parts.count == 2, let size = Int64(parts[0]), let stamp = TimeInterval(parts[1]) else { return nil }
                    return Info(size: size, date: Date(timeIntervalSince1970: stamp))
                })
            }
            return
        }
        guard !RsyncCommand.isRemote(root) else {
            completion(paths.map { _ in nil })
            return
        }
        let base = (root as NSString).expandingTildeInPath
        completion(paths.map { path in
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: (base as NSString).appendingPathComponent(path)),
                  let size = attributes[.size] as? NSNumber else { return nil }
            return Info(size: size.int64Value, date: attributes[.modificationDate] as? Date)
        })
    }

    /// Zistí veľkosti prepisovaných súborov v cieli a ich náprotivkov v zdroji.
    static func details(_ result: Result, options: JobOptions,
                        completion: @escaping (_ target: [Info?], _ source: [Info?]) -> Void) {
        let paths = result.conflicts.prefix(listed).map { $0.path }
        // Cesty z rsyncu sú vzhľadom na cieľ; v zdroji ležia vedľa označených položiek.
        var sourceRoot: String?
        if let first = options.sources.first {
            if options.contentsOnly {
                sourceRoot = first
            } else if RsyncCommand.isRemote(first) {
                sourceRoot = RemoteLocation(first)?.parent
            } else {
                sourceRoot = (first as NSString).deletingLastPathComponent
            }
        }
        infos(root: options.destination, paths: paths) { target in
            guard let sourceRoot else {
                completion(target, paths.map { _ in nil })
                return
            }
            infos(root: sourceRoot, paths: paths) { source in completion(target, source) }
        }
    }

    /// Hľadá bajty: `contains` porovnáva celé znaky a diakritika hneď za hľadaným textom by ho skryla.
    private static func has(_ text: String, _ bytes: String) -> Bool {
        Data(text.utf8).range(of: Data(bytes.utf8)) != nil
    }

    /// Vzor pre --exclude-from, ktorý vynechá presne tento jeden súbor (cesta od koreňa prenosu).
    ///
    /// rsync berie spätnú lomku ako „zruš význam nasledujúceho znaku“ len vtedy, keď vzor obsahuje
    /// zástupný znak (* ? [). Bez neho ju berie doslova. Preto sa znaky rušia iba v názvoch, ktoré
    /// zástupný znak naozaj obsahujú – inak by vzor na súbor nesedel a ten by sa napriek voľbe
    /// „Preskočiť“ prepísal.
    static func excludePattern(_ path: String) -> String {
        guard path.contains(where: { "*?[".contains($0) }) else { return "/" + path }
        var pattern = "/"
        for ch in path {
            if "*?[]\\".contains(ch) { pattern.append("\\") }
            pattern.append(ch)
        }
        return pattern
    }

    /// Názov so znakom nového riadka (rsync ho vypíše ako \#012) alebo s neplatným UTF-8 sa v zozname
    /// pre --exclude-from zapísať nedá; taký súbor by sa napriek „Preskočiť“ prepísal.
    static func canExclude(_ paths: [String]) -> Bool {
        // Po kódových bodoch: znak spojený s diakritikou (či "\r\n") by hľadanie po celých znakoch minulo.
        !paths.contains { path in
            has(path, "\\#012") || has(path, "\\#015")
                || path.unicodeScalars.contains { $0 == "\u{FFFD}" || $0 == "\n" || $0 == "\r" }
        }
    }

    /// Zapíše vzory vynechaných súborov do dočasného súboru pre --exclude-from.
    /// `after`: existujúci zoznam, za ktorý sa pridajú (nový súbor, pôvodný sa nemení).
    static func writeExcludes(_ paths: [String], after list: String? = nil) -> String? {
        var before = ""
        if let list {
            guard let data = FileManager.default.contents(atPath: list), let text = String(data: data, encoding: .utf8) else { return nil }
            before = text.isEmpty || text.hasSuffix("\n") ? text : text + "\n"
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("rsc-skip-\(UUID().uuidString).txt")
        let text = before + paths.map(excludePattern).joined(separator: "\n") + "\n"
        return FileManager.default.createFile(atPath: url.path, contents: Data(text.utf8),
                                              attributes: [.posixPermissions: 0o600]) ? url.path : nil
    }

    #if canImport(AppKit)
    /// Pri každom súbore, ktorý v cieli už je a líši sa, sa opýta, či ho prepísať.
    /// „Použiť pre všetky ostatné“ odpoveď zopakuje pre zvyšok tohto prenosu.
    /// Vráti súbory, ktoré sa majú preskočiť; nil znamená zrušiť celý prenos.
    static func askEach(_ result: Result, options: JobOptions, target: [Info?] = [], source: [Info?] = [], transfer: String? = nil) -> [String]? {
        NSApp.activate(ignoringOtherApps: true)
        let conflicts = result.conflicts

        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 620, height: 170),
                            styleMask: [.titled], backing: .buffered, defer: false)
        // Pri prenose z fronty sa otázka objaví neskôr – nadpis povie, ktorého sa týka.
        panel.title = L("Súbor v cieli už je") + (transfer.map { " – " + $0 } ?? "")

        let title = NSTextField(labelWithString: "")
        title.font = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        title.lineBreakMode = .byTruncatingMiddle
        func detail() -> NSTextField {
            let label = NSTextField(labelWithString: "")
            label.font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
            label.lineBreakMode = .byTruncatingMiddle
            return label
        }
        let folder = NSTextField(labelWithString: "")
        folder.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        folder.textColor = .secondaryLabelColor
        folder.lineBreakMode = .byTruncatingMiddle
        let targetLine = detail()
        let sourceLine = detail()
        for label in [title, folder, targetLine, sourceLine] {
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let applyAll = NSButton(checkboxWithTitle: "", target: nil, action: nil)

        var answer = 0
        let handler = ButtonHandler { tag in
            answer = tag
            ModalStop.stop(panel)
        }
        func button(_ title: String, _ tag: Int) -> NSButton {
            let b = NSButton(title: title, target: handler, action: #selector(ButtonHandler.tapped(_:)))
            b.bezelStyle = .rounded
            b.tag = tag
            return b
        }
        let cancel = button(L("Zrušiť"), 0)
        cancel.toolTip = L("Zruší celý prenos, nič sa neprenesie")
        let skip = button(L("Preskočiť"), 1)
        let overwrite = button(L("Prepísať"), 2)
        let spacer = NSView()
        spacer.setContentHuggingPriority(.init(1), for: .horizontal)
        let bottom = NSStackView(views: [applyAll, spacer, cancel, skip, overwrite])
        bottom.orientation = .horizontal
        bottom.spacing = 8

        let content = NSView()
        let views: [NSView] = [title, folder, targetLine, sourceLine, bottom]
        let m: CGFloat = 16
        var constraints: [NSLayoutConstraint] = []
        for view in views {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
            constraints.append(view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: m))
            constraints.append(view.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -m))
        }
        constraints += [
            content.widthAnchor.constraint(equalToConstant: 620),
            title.topAnchor.constraint(equalTo: content.topAnchor, constant: m),
            folder.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 3),
            targetLine.topAnchor.constraint(equalTo: folder.bottomAnchor, constant: 10),
            sourceLine.topAnchor.constraint(equalTo: targetLine.bottomAnchor, constant: 4),
            bottom.topAnchor.constraint(equalTo: sourceLine.bottomAnchor, constant: 14),
            bottom.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -m),
        ]
        NSLayoutConstraint.activate(constraints)
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        panel.center()

        var skipped: [String] = []
        var cancelled = false
        withExtendedLifetime(handler) {
            for (index, conflict) in conflicts.enumerated() {
                let name = (conflict.path as NSString).lastPathComponent
                let parent = (conflict.path as NSString).deletingLastPathComponent
                title.stringValue = conflicts.count > 1
                    ? L("„\(name)“ v cieli už je  (\(index + 1) z \(conflicts.count))")
                    : L("„\(name)“ v cieli už je")
                folder.stringValue = (options.destination as NSString).appendingPathComponent(parent)
                let old = index < target.count ? target[index]?.text : nil
                let new = index < source.count ? source[index]?.text : nil
                targetLine.stringValue = L("V cieli:   \(old ?? conflict.reason)")
                sourceLine.stringValue = L("Zdroj:     \(new ?? "?")")
                let remaining = conflicts.count - index - 1
                applyAll.isHidden = remaining == 0
                applyAll.title = L("Použiť pre všetky ostatné (\(remaining))")
                applyAll.state = .off
                // Otázka k prenosu z fronty sa objaví sama: Enter stlačený pre niečo iné nesmie prepisovať.
                for b in [cancel, skip, overwrite] { b.keyEquivalent = "" }
                (transfer == nil ? overwrite : skip).keyEquivalent = "\r"
                AlertKeys.attach(window: panel, buttons: [overwrite, skip, cancel])
                answer = 0
                _ = NSApp.runModal(for: panel)
                panel.orderOut(nil)
                if answer == 0 {
                    cancelled = true
                    return
                }
                let rest = applyAll.state == .on ? conflicts[index...] : conflicts[index...index]
                if answer == 1 { skipped += rest.map { $0.path } }
                if applyAll.state == .on { return }
            }
        }
        return cancelled ? nil : skipped
    }
    #endif
}

#if canImport(AppKit)
/// Cieľ tlačidiel vo vlastnom modálnom okne.
private final class ButtonHandler: NSObject {
    private let action: (Int) -> Void

    init(_ action: @escaping (Int) -> Void) {
        self.action = action
    }

    @objc func tapped(_ sender: NSButton) {
        action(sender.tag)
    }
}
#endif

/// Skutočná cesta miestneho cieľa (odkazy rozložené, aj keď cieľ ešte neexistuje) pre porovnávanie z hlavného vlákna. Disk,
/// ktorý neodpovedá, okno nezastaví: čaká sa najviac 0,4 s a kým odpoveď nepríde, na tú istú cestu sa už znova nepýta.
/// Dovtedy platí posledná známa odpoveď, inak cesta podľa textu.
enum RealPlace {
    private final class Entry {
        var known: String?
        var at = Date.distantPast
        var asking = false
    }
    static var wait: TimeInterval = 0.4
    /// Ako dlho sa odpoveď pamätá (jedno porovnanie sa pýta na tie isté ciele viackrát).
    static var keep: TimeInterval = 3
    static var resolve: (String) -> String = { TransferGuard.physical($0).path }
    private static let lock = NSLock()
    private static var entries: [String: Entry] = [:]

    /// Cesta len podľa reťazca. URL sa tu použiť nesmie: pri tvorbe aj úprave sa pýta disku a na nemom disku by okno zastavila.
    static func text(_ path: String) -> String {
        var full = (path as NSString).expandingTildeInPath
        if !(full as NSString).isAbsolutePath { full = FileManager.default.currentDirectoryPath + "/" + full }
        var parts: [Substring] = []
        for part in full.split(separator: "/") where part != "." {
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        return "/" + parts.joined(separator: "/")
    }

    static func of(_ path: String) -> String {
        let text = text(path)
        lock.lock()
        if entries.count > 2000 { entries = entries.filter { $0.value.asking } }
        let entry = entries[path] ?? Entry()
        entries[path] = entry
        if entry.asking || Date().timeIntervalSince(entry.at) < keep {
            defer { lock.unlock() }
            return entry.known ?? text
        }
        entry.asking = true
        lock.unlock()
        let done = DispatchSemaphore(value: 0)
        let work = resolve
        Thread.detachNewThread {
            let real = work(path)
            lock.lock()
            entry.known = real
            entry.at = Date()
            entry.asking = false
            lock.unlock()
            done.signal()
        }
        _ = done.wait(timeout: .now() + wait)
        lock.lock()
        defer { lock.unlock() }
        return entry.known ?? text
    }
}

/// Ktoré prenosy písali do cieľov. Výsledok kontroly prepísania zostarne, keď do toho istého miesta (alebo nad či
/// pod ním) medzitým zapísal iný prenos – fronta beží aj počas otázky.
struct DestinationWrites {
    private var finished: [(destination: String, at: Date)] = []

    static func writes(_ options: JobOptions) -> Bool { options.mode != .verify && !options.dryRun }

    mutating func finished(_ options: JobOptions, at: Date = Date()) {
        if Self.writes(options) { finished.append((options.destination, at)) }
    }

    /// Písal od `since` (alebo ešte píše, `running`) niekto tam, kde sa stretáva s cieľom `destination`?
    func touched(_ destination: String, since: Date, running: [JobOptions]) -> Bool {
        running.contains { Self.writes($0) && Self.overlap($0.destination, destination) }
            || ended(destination, since: since)
    }

    /// Skončil od `since` nejaký zápis, ktorý sa s cieľom stretáva?
    func ended(_ destination: String, since: Date) -> Bool {
        finished.contains { $0.at >= since && Self.overlap($0.destination, destination) }
    }

    /// Ten istý priečinok, alebo jeden leží v druhom. Pri pochybnosti áno (veľkosť písmen, relatívna cesta na
    /// serveri): zbytočná je len ďalšia kontrola.
    static func overlap(_ a: String, _ b: String) -> Bool { overlap(parts(a), parts(b)) }

    private typealias Parts = (host: String, absolute: Bool, names: [String])

    private static func overlap(_ x: Parts, _ y: Parts) -> Bool {
        guard x.host == y.host else { return false }
        if x.absolute != y.absolute { return true }
        return zip(x.names, y.names).allSatisfy { $0 == $1 }
    }

    private static func parts(_ path: String) -> Parts {
        if let remote = RemoteLocation(path) {
            // Bez mena používateľa: „srv:/data“ a „me@srv:/data“ sú to isté miesto (radšej kontrola navyše).
            let host = remote.host.split(separator: "@").last.map(String.init) ?? remote.host
            return (host.lowercased(), remote.path.hasPrefix("/"),
                    remote.path.split(separator: "/").map { $0.lowercased() }.filter { $0 != "." && $0 != "~" })
        }
        return ("", true, RealPlace.of(path).split(separator: "/").map { $0.lowercased() })
    }

    /// Mohli by dva prenosy písať do toho istého súboru, keby bežali naraz? Každý si cieľ kontroluje pred štartom, takže súbor,
    /// ktorý druhý vytvorí až potom, by prepísal bez opýtania. Rôzne položky v jednom priečinku si neprekážajú.
    static func collide(_ a: JobOptions, _ b: JobOptions) -> Bool {
        guard writes(a), writes(b) else { return false }
        let x = parts(a.destination), y = parts(b.destination)
        guard overlap(x, y) else { return false }
        if x.absolute != y.absolute { return true }
        let first = places(a, in: x.names), second = places(b, in: y.names)
        return !beginnings(first).isDisjoint(with: second) || !beginnings(second).isDisjoint(with: first)
    }

    /// Kam prenos zapisuje: každá položka výberu pod svojím názvom, alebo celý cieľ (obsah priečinka, zoznam súborov, `-R` a
    /// zdroj, z ktorého sa názov v cieli nedá povedať).
    private static func places(_ options: JobOptions, in destination: [String]) -> Set<[String]> {
        let relative = RsyncCommand.usesRelative(options.extraArgs)
            || RsyncCommand.splitArguments(options.extraArgs).contains { $0 == "--files-from" || $0.hasPrefix("--files-from=") }
        guard !options.contentsOnly, options.filesFromPath == nil, !relative else { return [destination] }
        var out = Set<[String]>()
        for source in options.sources {
            let remote = RsyncCommand.isRemote(source)
            let name = RemoteLocation(source)?.lastComponent ?? (source as NSString).lastPathComponent
            // Démon (celý modul) a zástupné znaky, ktoré by rozvinul server, názov v cieli nepovedia.
            if ["", "/", ".", "..", "~"].contains(name) || (remote && (RsyncCommand.isDaemon(source) || name.contains { "*?[".contains($0) })) {
                return [destination]
            }
            out.insert(destination + [name.lowercased()])
        }
        return out
    }

    /// Každé miesto aj so všetkými priečinkami nad ním.
    private static func beginnings(_ places: Set<[String]>) -> Set<[String]> {
        var out = Set<[String]>()
        for place in places {
            var path = place
            while out.insert(path).inserted, !path.isEmpty { path.removeLast() }
        }
        return out
    }
}

/// Po odpovedi na otázku o prepísaní: ak medzitým do cieľa písal iný prenos, kontrola sa zopakuje a opýta sa len na
/// to, čo používateľ ešte nevidel. Nikdy sa neprepíše nič, čo mu nebolo ukázané.
enum OverwriteRecheck {
    struct Snapshot {
        var result: OverwriteCheck.Result
        var target: [OverwriteCheck.Info?] = []
        var source: [OverwriteCheck.Info?] = []
        /// Miestny cieľ: presný stav súborov (veľkosť a časy) v chvíli, keď sa ukazovali.
        var stamps: [String: String] = [:]

        /// Zapamätá stav súborov v miestnom cieli; volá sa pred otázkou.
        func stamped(_ destination: String) -> Snapshot {
            var copy = self
            guard !RsyncCommand.isRemote(destination) else { return copy }
            let root = (destination as NSString).expandingTildeInPath
            for conflict in result.conflicts {
                copy.stamps[conflict.path] = Self.stamp((root as NSString).appendingPathComponent(conflict.path))
            }
            return copy
        }

        private static func stamp(_ path: String) -> String {
            #if os(Windows)
            // Okno pre Windows má vlastnú kontrolu (Python); tu len aby sa jadro preložilo.
            guard let info = try? FileManager.default.attributesOfItem(atPath: path) else { return "-" }
            let changed = (info[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return "\((info[.size] as? NSNumber)?.int64Value ?? 0) \(changed)"
            #else
            var info = stat()
            guard lstat(path, &info) == 0 else { return "-" }
            #if canImport(Darwin)
            let (m, c) = (info.st_mtimespec, info.st_ctimespec)
            #else
            let (m, c) = (info.st_mtim, info.st_ctim)
            #endif
            return "\(info.st_size) \(m.tv_sec).\(m.tv_nsec) \(c.tv_sec).\(c.tv_nsec)"
            #endif
        }

        /// Čo videl používateľ: cesta → opis súboru v cieli (prázdny, keď sa nezisťoval) a jeho stav.
        var shown: [String: String] {
            var map: [String: String] = [:]
            for (index, conflict) in result.conflicts.enumerated() {
                map[conflict.path] = ((index < target.count ? target[index]?.text : nil) ?? "")
                    + (stamps[conflict.path].map { "\u{2}" + $0 } ?? "")
            }
            return map
        }

        /// Značka v `shown`: na súbor bez údajov (server) sa už pýtalo pri opakovanej kontrole.
        static let answeredUnknown = "\u{1}"

        /// Len konflikty, ktoré nie sú v `shown` (alebo sa odvtedy zmenili) a nie sú už preskočené. Na serveri sa
        /// súbor bez údajov o veľkosti a čase nedá porovnať, preto po cudzom zápise (`ended`: skončil od `since`)
        /// platí za neukázaný.
        func unshown(_ shown: [String: String], skipped: [String], destination: String, ended: Bool = true) -> Snapshot {
            let now = self.shown
            let skip = Set(skipped)
            var fresh = Snapshot(result: result, stamps: stamps)
            fresh.result.conflicts = []
            for (index, conflict) in result.conflicts.enumerated() where !skip.contains(conflict.path) {
                if let seen = shown[conflict.path] {
                    if RsyncCommand.isRemote(destination), now[conflict.path] == "" || seen == "" || seen == Self.answeredUnknown {
                        if seen == Self.answeredUnknown, now[conflict.path] == "", !ended { continue }
                    } else if seen == now[conflict.path] {
                        continue
                    }
                }
                fresh.result.conflicts.append(conflict)
                fresh.target.append(index < target.count ? target[index] : nil)
                fresh.source.append(index < source.count ? source[index] : nil)
            }
            return fresh
        }
    }

    /// `done(preskočené, čas poslednej kontroly, ukázané)`; nil namiesto preskočených = prenos nespustiť (zrušené
    /// alebo sa nová kontrola nepodarila). `since`: kedy sa začala kontrola, na ktorú používateľ odpovedal.
    static func settle(destination: String, since: Date, shown: [String: String], skipped: [String],
                       touched: @escaping (Date) -> Bool,
                       ended: @escaping (Date) -> Bool,
                       endedOnly: Bool = false,
                       check: @escaping (@escaping (Snapshot?) -> Void) -> Void,
                       ask: @escaping (Snapshot, @escaping ([String]?) -> Void) -> Void,
                       done: @escaping ([String]?, Date, [String: String]) -> Void) {
        guard endedOnly ? ended(since) : touched(since) else {
            done(skipped, since, shown)
            return
        }
        let started = Date()
        check { snapshot in
            guard let snapshot else {
                done(nil, started, shown)
                return
            }
            let fresh = snapshot.stamped(destination).unshown(shown, skipped: skipped, destination: destination, ended: ended(since))
            guard !fresh.result.conflicts.isEmpty else {
                // Zápis, ktorý počas tejto kontroly skončil, mohla minúť: ešte raz. Stále bežiace sa tu nerátajú,
                // inak by sa kontrolovalo donekonečna.
                settle(destination: destination, since: started, shown: shown, skipped: skipped, touched: touched,
                       ended: ended, endedOnly: true, check: check, ask: ask, done: done)
                return
            }
            ask(fresh) { answer in
                guard let answer else {
                    done(nil, started, shown)
                    return
                }
                // Kým sa pýtalo, mohlo pribudnúť ďalšie.
                settle(destination: destination, since: started,
                       shown: shown.merging(fresh.shown.mapValues { $0.isEmpty && RsyncCommand.isRemote(destination) ? Snapshot.answeredUnknown : $0 }) { _, new in new },
                       skipped: skipped + answer, touched: touched, ended: ended, check: check, ask: ask, done: done)
            }
        }
    }
}
