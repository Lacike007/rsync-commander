import AppKit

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
    }

    enum Decision {
        case overwrite, skipExisting, onlyOlder, cancel
    }

    private static let lineRegex = try! NSRegularExpression(pattern: #"^([<>ch.])([fdLDS])(\S{7,14}) (.+)$"#)

    /// Má zmysel len pri bežnom kopírovaní a presune; zrkadlenie má vlastné varovanie.
    static func applies(to options: JobOptions) -> Bool {
        Preferences.askBeforeOverwrite && (options.mode == .copy || options.mode == .move)
            && !options.dryRun && options.filesFromPath == nil
            && options.ignoreExisting != true && options.updateOnly != true
    }

    static func arguments(_ options: JobOptions, tool: RsyncTool) -> [String] {
        var args = [options.archive ? "-a" : "-rlt", "--dry-run", "--itemize-changes"]
        if options.checksumCompare { args.append("--checksum") }
        if tool.isModern { args.append("-8") }
        for pattern in options.excludePatterns { args.append("--exclude=\(pattern)") }
        if let host = (options.sources + [options.destination]).compactMap({ RemoteLocation($0)?.host }).first {
            args += ["-e", SSH.remoteShell(for: host)] + RsyncCommand.protectionArguments(tool: tool)
        }
        args += RsyncCommand.splitArguments(options.extraArgs)
        return args + ["--"] + RsyncCommand.sourceArguments(options) + [RsyncCommand.normalizedDestination(options.destination)]
    }

    static func parse(_ output: String) -> Result {
        var result = Result()
        for raw in output.split(separator: "\n") {
            let line = String(raw)
            let ns = line as NSString
            guard let m = lineRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let action = ns.substring(with: m.range(at: 1))
            guard action == "<" || action == ">", ns.substring(with: m.range(at: 2)) == "f" else { continue }
            let flags = ns.substring(with: m.range(at: 3))
            if flags.hasPrefix("+") {
                result.newFiles += 1
                continue
            }
            var reasons: [String] = []
            if flags.contains("s") { reasons.append(L("iná veľkosť")) }
            if flags.contains("t") || flags.contains("T") { reasons.append(L("iný čas zmeny")) }
            if flags.hasPrefix("c") { reasons.append(L("iný obsah")) }
            result.conflicts.append(Conflict(path: ns.substring(with: m.range(at: 4)),
                                             reason: reasons.isEmpty ? L("líši sa") : reasons.joined(separator: ", ")))
        }
        return result
    }

    /// `completion(výsledok)` na hlavnom vlákne; nil, ak sa kontrola nepodarila (prenos to potom ohlási sám).
    static func run(_ options: JobOptions, tool: RsyncTool = .current, completion: @escaping (Result?) -> Void) {
        let host = (options.sources + [options.destination]).compactMap { RemoteLocation($0)?.host }.first
        let args = arguments(options, tool: tool)
        DispatchQueue.global(qos: .userInitiated).async {
            let (status, output, _) = FolderCompare.rsync(args, host: host, tool: tool, run: FolderCompare.Run())
            let result = status == 0 || status == 24 ? parse(output) : nil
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

        var text: String {
            let size = OverwriteCheck.sizeFormatter.string(fromByteCount: self.size)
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
            let command = remote.path.isEmpty ? loop : "cd -- \(SSH.quote(remote.path)) && \(loop)"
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

    /// Opýta sa, čo so súbormi, ktoré v cieli už sú a líšia sa.
    static func ask(_ result: Result, options: JobOptions, target: [Info?] = [], source: [Info?] = []) -> Decision {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        let count = result.conflicts.count
        alert.messageText = count == 1 ? L("V cieli už je súbor, ktorý sa líši") : L("V cieli už je \(count) súborov, ktoré sa líšia")
        alert.informativeText = L("Cieľ: \(options.destination)\n\nSúbory s rovnakou veľkosťou aj časom sa preskakujú vždy. Nových súborov sa prenesie: \(result.newFiles).")

        var lines: [String] = []
        for (index, conflict) in result.conflicts.prefix(listed).enumerated() {
            let old = index < target.count ? target[index]?.text : nil
            let new = index < source.count ? source[index]?.text : nil
            var line = conflict.path
            if old != nil || new != nil {
                line += "\n    " + L("v cieli: \(old ?? "?")   →   zdroj: \(new ?? "?")")
            }
            line += "\n    \(conflict.reason)"
            lines.append(line)
        }
        if count > listed { lines.append(L("… a ďalších \(count - listed)")) }
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 520, height: 200))
        text.isEditable = false
        text.font = NSFont.systemFont(ofSize: NSFont.smallSystemFontSize)
        text.textContainerInset = NSSize(width: 4, height: 4)
        text.string = lines.joined(separator: "\n")
        text.autoresizingMask = [.width]
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 520, height: 200))
        scroll.documentView = text
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder
        alert.accessoryView = scroll

        alert.addButton(withTitle: L("Prepísať"))
        alert.addButton(withTitle: L("Preskočiť existujúce"))
        alert.addButton(withTitle: L("Prepísať len staršie"))
        alert.addButton(withTitle: L("Zrušiť"))
        switch alert.runKeyed() {
        case .alertFirstButtonReturn: return .overwrite
        case .alertSecondButtonReturn: return .skipExisting
        case .alertThirdButtonReturn: return .onlyOlder
        default: return .cancel
        }
    }
}
