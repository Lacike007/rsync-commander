// Len macOS (ako FileInfoWindow.swift): oddiel „Git“ v okne Informácie. Zrkadlo git_info v linux/rsc_info.py.
#if canImport(AppKit)
import Foundation

/// Údaje o git pracovnom strome v priečinku. Priečinok môže byť z USB kľúča či zo stiahnutého archívu, takže repozitár je
/// nedôveryhodný: jeho .git/config môže definovať core.fsmonitor či filtre (filter.<x>.clean / .process), ktoré `git status`
/// SPUSTÍ. Preto: git beží bez shellu (zoznam argumentov), `-C priečinok`, bez hookov, s core.fsmonitor=false, bez zámkov a
/// bez siete (nikdy fetch – predstih a zaostávanie je podľa posledného fetch); pred `status` sa prečíta účinná konfigurácia
/// (čítanie nič nespúšťa) a keď definuje filter s clean/process alebo core.fsmonitor s príkazom, `status` sa nespustí;
/// safe.directory sa rešpektuje (git cudzieho vlastníka odmietne a ukáže sa jeho hláška); každý príkaz má limit 3 s.
enum GitInfo {
    enum Status: Equatable {
        case pending, skipped, elsewhere, timeout
        case counts(changed: Int, staged: Int, untracked: Int)
    }

    struct Result {
        var branch: String?
        var detached: String?
        var unborn = false
        var upstream: String?
        var ahead: Int?
        var behind: Int?
        var commit: (hash: String, date: String, subject: String)?
        var status: Status = .pending
        var error: String?
    }

    static let timeout: TimeInterval = 3

    // MARK: Hľadanie gitu

    private static let located: String? = {
        let fm = FileManager.default
        // /usr/bin/git je na macOS len zástupca, ktorý bez Command Line Tools vyskakuje s ponukou inštalácie: nepoužije sa.
        // Keď `xcode-select -p` uspeje, použije sa git priamo z toho priečinka (nie cez zástupcu).
        for path in ["/opt/homebrew/bin/git", "/usr/local/bin/git"] where fm.isExecutableFile(atPath: path) { return path }
        let select = Process()
        select.executableURL = URL(fileURLWithPath: "/usr/bin/xcode-select")
        select.arguments = ["-p"]
        let out = Pipe()
        select.standardOutput = out
        select.standardError = FileHandle.nullDevice
        select.standardInput = FileHandle.nullDevice
        guard (try? select.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        select.waitUntilExit()
        guard select.terminationStatus == 0,
              let dir = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines), dir.hasPrefix("/") else { return nil }
        let path = dir + "/usr/bin/git"
        return fm.isExecutableFile(atPath: path) ? path : nil
    }()

    /// Cesta ku gitu alebo nil (vtedy sa oddiel potichu vynechá).
    static func findGit() -> String? { ToolPaths.custom("git") ?? located }   // vlastná cesta z Pomocných nástrojov, inak ako doteraz

    static func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.uppercased().hasPrefix("GIT_") }
        env["GIT_OPTIONAL_LOCKS"] = "0"
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_CONFIG_NOSYSTEM"] = "1"
        env["LC_ALL"] = "C"
        return env
    }

    /// (kód, stdout, stderr) alebo nil pri časovom limite, prekročení výstupu (8 MB na prúd), zrušení či chybe spustenia.
    /// Git beží vo vlastnej skupine procesov, pri neúspechu sa zabije celá (aj fsmonitor a iní vnuci).
    static func run(git: String, folder: String, args: [String], cancel: SizeRun, limit: TimeInterval = timeout) -> (code: Int32, out: String, err: String)? {
        let arguments = ["--no-optional-locks", "-C", folder, "-c", "core.fsmonitor=false", "-c", "core.hooksPath=/dev/null",
                         "-c", "core.pager=cat", "-c", "status.submoduleSummary=false"] + args
        guard let got = BoundedProcess.run(path: git, arguments: arguments, environment: environment(), timeout: limit,
                                           cancelled: { cancel.isCancelled }) else { return nil }
        return (got.code, String(decoding: got.out, as: UTF8.self), String(decoding: got.err, as: UTF8.self))
    }

    // MARK: Čisté funkcie

    /// Texty z repozitára (vetva, predmet commitu) sú nedôveryhodné: bez všetkých znakov kategórie C* (riadiace, formátovacie
    /// vrátane ZWJ/ZWNJ, súkromné, nepriradené) a oddeľovačov riadkov (ako clean_text v rsc_info.py), najviac `scalars`
    /// znakov Unicode a z nich `limit` viditeľných znakov.
    static func clean(_ text: String, limit: Int = 80, scalars: Int = 200) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in text.unicodeScalars.prefix(4096) {
            switch scalar.properties.generalCategory {
            case .control, .format, .surrogate, .privateUse, .unassigned, .lineSeparator, .paragraphSeparator: continue
            default: kept.append(scalar)
            }
            if kept.count >= scalars { break }
        }
        let visible = String(kept).trimmingCharacters(in: .whitespaces)
        return visible.count > limit ? String(visible.prefix(limit)) + "…" : visible
    }

    /// Ide o ten istý priečinok? (skutočné cesty, bez ohľadu na veľkosť písmen ako na bežnom macOS)
    static func sameFolder(_ a: String, _ b: String) -> Bool {
        func norm(_ path: String) -> String {
            var buffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
            let resolved = realpath(path, &buffer) != nil ? String(cString: buffer) : path
            return resolved.precomposedStringWithCanonicalMapping.lowercased()
        }
        return norm(a) == norm(b)
    }

    /// True, keď účinná konfigurácia definuje filter s clean/process alebo core.fsmonitor s iným než logickým obsahom (príkaz).
    /// Vstup je výstup `git config -z --get-regexp` (záznamy „kľúč\nhodnota“ oddelené NUL), pri `scoped` s `--show-scope`
    /// (každému záznamu predchádza „rozsah“ + NUL). Berú sa len rozsahy, ktoré ovláda repozitár (všetko okrem global a
    /// system): vlastné filtre používateľa (git-lfs) sú povolené; include z .git/config hlási git tiež ako local.
    /// Zlyháva bezpečne: nerozoznateľný záznam či hodnota s novým riadkom (dá sa v nej sfalšovať iný záznam) = nebezpečné.
    static func configUnsafe(_ text: String, scoped: Bool = false) -> Bool {
        let logical: Set<String> = ["true", "false", "yes", "no", "on", "off", "0", "1", ""]
        var tokens = text.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
        if tokens.last == "" { tokens.removeLast() }
        let step = scoped ? 2 : 1
        if tokens.count % step != 0 { return true }
        var i = 0
        while i < tokens.count {
            let scope = scoped ? tokens[i].trimmingCharacters(in: .whitespaces) : ""
            let record = tokens[i + step - 1]
            i += step
            let trusted = scope == "global" || scope == "system"
            let pieces = record.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
            let key = String(pieces.first ?? "")
            let value = pieces.count > 1 ? String(pieces[1]) : ""
            if value.contains("\n") || value.contains("\r") || key.contains("\r") {
                if !trusted { return true }
                continue
            }
            if trusted { continue }
            let lowKey = key.trimmingCharacters(in: .whitespaces).lowercased()
            let lowValue = value.trimmingCharacters(in: .whitespaces).lowercased()
            if lowKey.hasPrefix("filter."), let last = lowKey.split(separator: ".").last, last == "clean" || last == "process" { return true }
            if lowKey == "core.fsmonitor", !logical.contains(lowValue) { return true }
            if lowKey.hasPrefix("hook.") { return true }   // hooky z konfigurácie repozitára (core.worktree rieši kontrola --show-toplevel)
        }
        return false
    }

    /// Počty z `status --porcelain=v1 -z --no-renames`: zmenené (v pracovnom strome), pripravené (staged), nesledované.
    static func parseStatus(_ text: String) -> (changed: Int, staged: Int, untracked: Int) {
        var changed = 0, staged = 0, untracked = 0
        for entry in text.split(separator: "\0", omittingEmptySubsequences: true) {
            let chars = Array(entry.unicodeScalars)
            guard chars.count >= 4 else { continue }
            let x = chars[0], y = chars[1]
            if x == "?" && y == "?" { untracked += 1; continue }
            if x == "!" && y == "!" { continue }
            if !" ?!".unicodeScalars.contains(x) { staged += 1 }
            if !" ?!".unicodeScalars.contains(y) { changed += 1 }
        }
        return (changed, staged, untracked)
    }

    // MARK: Zbieranie

    /// Beží na pozadí. Nil, keď to nie je git pracovný strom (alebo git zlyhal); `partial` dostane výsledok so stavom
    /// „pending“ skôr, než sa spustí pomalý `status`.
    static func gather(path: String, git: String, cancel: SizeRun, partial: ((Result) -> Void)? = nil) -> Result? {
        var dotGit = stat()
        guard lstat(path + "/.git", &dotGit) == 0 else { return nil }
        func go(_ args: [String]) -> (code: Int32, out: String, err: String)? { run(git: git, folder: path, args: args, cancel: cancel) }

        guard let first = go(["rev-parse", "--is-inside-work-tree"]) else {
            return cancel.isCancelled ? nil : Result(status: .timeout)
        }
        if first.code != 0 {
            if let line = first.err.split(separator: "\n").first(where: { $0.contains("dubious ownership") }) {
                var result = Result()
                result.error = clean(String(line), limit: 200)
                return result
            }
            return nil
        }
        guard first.out.trimmingCharacters(in: .whitespacesAndNewlines) == "true" else { return nil }
        var result = Result()
        if let head = go(["symbolic-ref", "-q", "--short", "HEAD"]), head.code == 0, !head.out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.branch = head.out.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let short = go(["rev-parse", "--short", "HEAD"]), short.code == 0 {
            result.detached = short.out.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let log = go(["log", "-1", "--no-show-signature", "--no-ext-diff", "--format=%h%x00%ci%x00%s"]), log.code == 0 {
            let parts = log.out.split(separator: "\0", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
            if parts.count == 3 {
                let subject = parts[2].split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
                result.commit = (parts[0], String(parts[1].prefix(16)), subject)
            }
        } else if result.branch != nil {
            result.unborn = true
        }
        if result.branch != nil {
            if let up = go(["rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{upstream}"]), up.code == 0,
               !up.out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                result.upstream = up.out.trimmingCharacters(in: .whitespacesAndNewlines)
                if let counts = go(["rev-list", "--left-right", "--count", "HEAD...@{upstream}"]), counts.code == 0 {
                    let numbers = counts.out.split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" }).compactMap { Int($0) }
                    if numbers.count == 2 { result.ahead = numbers[0]; result.behind = numbers[1] }
                }
            }
        }
        if cancel.isCancelled { return nil }
        let pattern = "^(filter\\.|core\\.fsmonitor|hook\\.)"
        var scoped = true
        var configRun = go(["config", "-z", "--show-scope", "--get-regexp", pattern])
        if let c = configRun, c.code != 0 && c.code != 1 {
            // starý git bez --show-scope: bez rozlíšenia rozsahov, každý filter sa berie ako nebezpečný
            scoped = false
            configRun = go(["config", "-z", "--get-regexp", pattern])
        }
        guard let config = configRun, config.code == 0 || config.code == 1 else {
            result.status = .timeout
            return result
        }
        if configUnsafe(config.out, scoped: scoped) {
            result.status = .skipped
            return result
        }
        // core.worktree (aj z include, ktorý git hlási ako global) môže nasmerovať `status` na iný strom: koreň musí byť tento priečinok.
        guard let top = go(["rev-parse", "--show-toplevel"]) else { result.status = .timeout; return result }
        let toplevel = top.out.trimmingCharacters(in: CharacterSet(charactersIn: "\r\n"))
        if top.code != 0 || !sameFolder(toplevel, path) {
            result.status = .elsewhere
            return result
        }
        partial?(result)
        if let status = go(["status", "--porcelain=v1", "-z", "--no-renames", "--untracked-files=normal", "--ignore-submodules=all"]), status.code == 0 {
            let counts = parseStatus(status.out)
            result.status = .counts(changed: counts.changed, staged: counts.staged, untracked: counts.untracked)
        } else {
            result.status = .timeout
        }
        return result
    }

    // MARK: Riadky okna

    static let sep = " · "

    static func rows(_ result: Result?) -> [InfoRow] {
        guard let r = result else { return [] }
        if let error = r.error { return [InfoRow(label: "Git", value: error, key: "git")] }
        var rows: [InfoRow] = []
        func add(_ label: String, _ value: String) { rows.append(InfoRow(label: label, value: value, key: "git")) }
        if let branch = r.branch {
            add("Git", r.unborn ? L("\(clean(branch)) (bez commitov)") : clean(branch))
        } else if let detached = r.detached {
            add("Git", L("odpojený HEAD (\(clean(detached)))"))
        } else if r.status == .timeout {
            add("Git", L("nezistené (trvá príliš dlho)"))
        }
        if r.branch != nil {
            if let upstream = r.upstream {
                let name = clean(upstream)
                if let ahead = r.ahead, let behind = r.behind {
                    let note = L("podľa posledného fetch")
                    add(L("Upstream"), (ahead > 0 || behind > 0) ? "\(name)\(sep)↑\(ahead) ↓\(behind) (\(note))" : "\(name)\(sep)\(L("zhodné")) (\(note))")
                } else {
                    add(L("Upstream"), "\(name)\(sep)\(L("nenájdený"))")
                }
            } else {
                add(L("Upstream"), L("žiadny"))
            }
        }
        switch r.status {
        case .pending: add(L("Zmeny"), L("počítam…"))
        case .skipped: add(L("Zmeny"), L("nekontrolované (repozitár má vlastné filtre)"))
        case .elsewhere: add(L("Zmeny"), L("nekontrolované (pracovný strom je inde)"))
        case .timeout: add(L("Zmeny"), L("nezistené (trvá príliš dlho)"))
        case let .counts(changed, staged, untracked):
            if changed == 0 && staged == 0 && untracked == 0 {
                add(L("Zmeny"), L("čisté"))
            } else {
                add(L("Zmeny"), L("\(FileInfo.grouped(Int64(changed))) zmenených, \(FileInfo.grouped(Int64(staged))) pripravených, \(FileInfo.grouped(Int64(untracked))) nesledovaných"))
            }
        }
        if let commit = r.commit {
            add(L("Posledný commit"), [clean(commit.hash), clean(commit.date), clean(commit.subject)].filter { !$0.isEmpty }.joined(separator: sep))
        }
        return rows
    }
}
#endif
