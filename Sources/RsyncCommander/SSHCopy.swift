import Foundation

/// Prenos na server alebo zo servera, ktorý nemá rsync: `tar` na jednej strane, ssh a `tar` na druhej.
/// Stačí ssh, sh a tar na serveri (aj BusyBox). Neprenáša len zmeny a neoveruje – súbory v cieli prepíše.
/// Archív sa vždy rozbalí do skrytého priečinka v cieli a do cieľa sa presúva až po úplnom úspechu.
enum SSHCopy {
    /// Program ssh; test ho nahradí skriptom, ktorý príkaz spustí lokálne.
    static var sshTool: String {
        ProcessInfo.processInfo.environment["RSC_SSH_TOOL"] ?? Platform.ssh
    }

    struct Command {
        var tool: String
        var arguments: [String]
        var environment: [String: String]
    }

    struct Plan {
        /// Proces, ktorý posiela archív; nil = archív zostaví appka sama (`TarWriter`, pri nahrávaní).
        var producer: Command?
        var tarRoots: [(path: String, name: String)] = []
        var rules = SSHRules()
        /// Posledná položka archívu pri nahrávaní: bez nej server nič nepresunie (prerušené spojenie).
        var marker: String?
        /// Pri nahrávaní: čo server pre pravidlá o existujúcich súboroch nechal tak.
        var report: KeptReport?
        /// Pri nahrávaní: miestne položky, ktoré sa nedali prečítať.
        var unread: UnreadList?
        var consumer: Command
        /// Celková veľkosť pri nahrávaní (z lokálneho disku); pri sťahovaní nie je známa.
        var total: Int64?
        var display: String
        /// Zmazanie zdroja po presune; parameter hovorí, či používateľ medzitým zrušil úlohu.
        var removal: ((@escaping () -> Bool) -> String?)?
        /// Pred spustením (napr. dočasný priečinok pre sťahovanie); vráti chybu alebo nil.
        var prepare: (() -> String?)?
        /// Po skončení tar-u (true = prešiel); vráti chybu alebo nil. Volá sa vždy, aj po chybe a zrušení.
        var complete: ((Bool, @escaping () -> Bool) -> String?)?
        /// Pri sťahovaní: sleduje, či archív prišiel celý.
        var scan: TarScan?
        /// Po skončení oboch strán: správa, keď sa dá (alebo dalo) na miesto dať len časť položiek; nil = nie.
        var partial: ((_ producer: Int32, _ consumer: Int32, _ producerErrors: String, _ consumerErrors: String) -> String?)?
        /// Čo `TarWriter` skutočne zapísal do archívu (pre mazanie zdroja po presune).
        var archiveLog: ArchiveLog?
    }

    static func q(_ text: String) -> String { SSH.quote(text) }

    /// Cesta na serveri pre shell: prázdna = domovský priečinok, „~/x“ = „x“ (ssh začína v domovskom priečinku).
    /// „~//etc“ je tiež v domovskom priečinku, preto sa zahodia všetky lomky – nesmie z toho byť „/etc“.
    static func remotePath(_ path: String) -> String {
        if path.isEmpty || path == "~" { return "." }
        if path.hasPrefix("~/") {
            let rest = path.dropFirst(2).drop { $0 == "/" }
            return rest.isEmpty ? "." : String(rest)
        }
        return path
    }

    private static func ssh(_ host: String, _ command: String) -> Command {
        Command(tool: sshTool, arguments: SSH.options(for: host) + ["--", host, command],
                environment: SSH.environment(host: host))
    }

    private static func localTar(_ arguments: [String]) -> Command {
        var env = ProcessInfo.processInfo.environment
        // Bez súborov ._* a rozšírených atribútov z macOS, ktoré by tar na serveri nepoznal.
        env["COPYFILE_DISABLE"] = "1"
        #if os(macOS)
        let extra = ["--no-mac-metadata", "--no-xattrs"]
        #else
        let extra: [String] = []
        // Názvy z archívu sú v UTF-8; pribalený bsdtar ich tak vezme len s týmto nastavením.
        if Platform.isWindows { env["LC_ALL"] = "C.UTF-8" }
        #endif
        // Hlásenia sa vyhodnocujú, preto po anglicky (rovnako ako na serveri, pozri `englishMessages`).
        if !Platform.isWindows {
            if let all = env.removeValue(forKey: "LC_ALL"), !all.isEmpty { env["LC_CTYPE"] = all }
            env["LC_MESSAGES"] = "C"
        }
        return Command(tool: Platform.tar, arguments: extra + arguments, environment: env)
    }

    /// Pre sh na serveri: hlásenia po anglicky, lebo sa vyhodnocujú. LC_ALL by LC_MESSAGES prebil; znaky v názvoch
    /// ostávajú podľa neho (LC_CTYPE).
    private static let englishMessages = "if [ -n \"$LC_ALL\" ]; then LC_CTYPE=$LC_ALL; export LC_CTYPE; unset LC_ALL; fi; "
        + "LC_MESSAGES=C; export LC_MESSAGES; "

    /// Veľkosť lokálnych súborov (pre percentá).
    static func localSize(_ paths: [String]) -> Int64 {
        var total: Int64 = 0
        let fm = FileManager.default
        // Riedke súbory môžu mať obrovskú udanú veľkosť; súčet je len pre percentá, nesmie pretiecť.
        func add(_ size: Int64) {
            let (sum, overflow) = total.addingReportingOverflow(size)
            total = overflow ? .max : sum
        }
        for path in paths {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir) else { continue }
            if !isDir.boolValue {
                add((try? fm.attributesOfItem(atPath: path)[.size] as? Int64) ?? 0)
                continue
            }
            let walker = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.fileSizeKey])
            while let url = walker?.nextObject() as? URL {
                add(Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
            }
        }
        return total
    }

    static func plan(_ options: JobOptions) -> Result<Plan, SSHCopyError> {
        let remoteSources = options.sources.compactMap { RemoteLocation($0) }
        let destination = RemoteLocation(options.destination)
        // Zrkadlenie a overenie by sa tu zmenili na obyčajné kopírovanie.
        guard options.mode == .copy || options.mode == .move else { return .failure(.needsRsync) }
        let rules: SSHRules
        switch SSHRules.make(options) {
        case .success(let value): rules = value
        case .failure(let e): return .failure(e)
        }

        if let destination, remoteSources.isEmpty {
            // Nahrávanie: archív zostaví appka → ssh → tar na serveri.
            let sources = options.sources
            let contentsOnly = options.contentsOnly
            if let bad = TarWriter.unreadable(sources, contentsOnly: contentsOnly) { return .failure(.unreadable(bad)) }
            let id = UUID().uuidString
            let marker = ".rsc-complete-" + id
            let script = uploadScript(destination: remotePath(destination.path), id: id, marker: marker, rules: rules)
            let consumer = ssh(destination.host, "exec sh -c " + q(script))
            let roots = TarWriter.roots(sources, contentsOnly: contentsOnly)
            let archiveLog = ArchiveLog()
            let report = KeptReport()
            let dropJunk = options.excludeDSStore
            let unread = UnreadList()
            return .success(Plan(
                producer: nil, tarRoots: roots, rules: rules, marker: marker, report: report, unread: unread,
                consumer: consumer, total: localSize(roots.map { $0.path }),
                display: "(archív tar: " + roots.map { q($0.name) }.joined(separator: " ") + ") | ssh \(destination.host) "
                    + q("tar -x → " + remotePath(destination.path)),
                removal: options.mode == .move
                    ? { removeLocal(sources, contentsOnly: contentsOnly, log: archiveLog, dropJunk: dropJunk,
                                    notDelivered: report.paths, stop: $0) } : nil,
                partial: { _, consumer, _, errors in
                    // 76 = server dal na miesto všetko, čo vedel rozbaliť.
                    guard consumer == 76 || (consumer == 0 && !unread.paths.isEmpty) else { return nil }
                    return partialMessage(unread.paths.map { ($0 as NSString).lastPathComponent } + problemLines(errors))
                },
                archiveLog: archiveLog))
        }

        if destination == nil, !remoteSources.isEmpty, remoteSources.count == options.sources.count {
            // Sťahovanie: tar na serveri → ssh → lokálny tar.
            let host = remoteSources[0].host
            guard remoteSources.allSatisfy({ $0.host == host }) else { return .failure(.mixedHosts) }
            // Presun zmaže zdroj na serveri: koreň, domovský priečinok ani prázdna cesta sa tak nikdy nesmú zmazať.
            if options.mode == .move, remoteSources.contains(where: { isUnsafeRemoteRoot($0.path) }) {
                return .failure(.unsafeRemoteRoot)
            }
            var parts: [String] = []
            var names: [String] = []
            for source in remoteSources {
                let path = remotePath(source.path)
                if options.contentsOnly {
                    parts.append("-C \(q(path)) .")
                } else {
                    let parent = (path as NSString).deletingLastPathComponent
                    // „./meno“: názov začínajúci pomlčkou si tar nesmie vyložiť ako prepínač.
                    parts.append("-C \(q(parent.isEmpty ? "." : parent)) \(q("./" + (path as NSString).lastPathComponent))")
                    names.append((path as NSString).lastPathComponent)
                }
            }
            // Cez sh, lebo prihlasovací shell servera môže byť hocijaký.
            let script = englishMessages + "exec tar -cf - " + parts.joined(separator: " ")
            let producer = ssh(host, "exec sh -c " + q(script))
            let destination = RsyncCommand.normalizedDestination(options.destination)
            // Tar rozbalí do skrytého priečinka v cieli; do cieľa sa presunú až po úspechu (pozri `Staging`).
            let staging = Staging(destination: destination, names: options.contentsOnly ? nil : names, rules: rules)
            // Overené (2026-12): archív so symbolickým odkazom „x“ (absolútny aj „../victim“) a súborom „x/owned.txt“
            // sa ani v GNU tar 1.35 (Linux), ani v bsdtar (macOS) nezapíše mimo cieľa – tar odmietne ísť cez odkaz.
            let consumer = localTar(["-x", "-f", "-", "-C", Platform.path(staging.folder, for: Platform.tar)]
                                    + Platform.tarExtractGuard(for: Platform.tar)
                                    + (Platform.isGNUTar ? ["--no-overwrite-dir"] : []))
            let paths = remoteSources.map { remotePath($0.path) }
            let contentsOnly = options.contentsOnly
            let dropJunk = options.excludeDSStore
            let scan = TarScan()
            return .success(Plan(
                producer: producer, rules: rules, consumer: consumer, total: nil,
                display: "ssh \(host) " + q("tar -cf - " + parts.joined(separator: " ")) + " | tar "
                    + consumer.arguments.map(q).joined(separator: " "),
                removal: options.mode == .move
                    ? { removeRemote(host: host, paths, contentsOnly: contentsOnly, delivered: staging.log.items,
                                     destination: destination, sent: scan.times, dropJunk: dropJunk, stop: $0) } : nil,
                prepare: { staging.create() },
                complete: { staging.finish($0, stop: $1) },
                scan: scan,
                partial: { producer, consumer, producerErrors, consumerErrors in
                    // tar na serveri končí 1 alebo 2, keď vynechal jednotlivé položky; ssh pri spadnutom spojení 255.
                    guard scan.complete, producer != 0 || consumer != 0, (0...2).contains(producer),
                          consumer == 0 || onlyCreationErrors(consumerErrors),
                          staging.discardChanged(producerErrors) else { return nil }
                    return partialMessage(problemLines(producerErrors + "\n" + consumerErrors))
                }))
        }
        return .failure(.unsupported)
    }

    /// Hlásenia tar-u o položkách, ktoré nevedel vytvoriť – tie potom v dočasnom priečinku jednoducho nie sú.
    /// Iná chyba (plný disk, zlyhaný zápis) mohla nechať súbor neúplný, vtedy sa na miesto nedáva nič.
    private static let creationErrors = "Can't create |Cannot create symlink to |Cannot create symbolic link|Cannot hard link to "
        + "|Error exit delayed from previous errors|Exiting with failure status due to previous errors"

    private static func onlyCreationErrors(_ errors: String) -> Bool {
        errors.split(separator: "\n").allSatisfy { $0.range(of: creationErrors, options: .regularExpression) != nil }
    }

    private static func problemLines(_ errors: String) -> [String] {
        errors.split(separator: "\n").map(String.init).filter {
            !$0.contains("Error exit delayed") && !$0.contains("Exiting with failure status")
        }
    }

    private static func partialMessage(_ items: [String]) -> String {
        let sample = items.prefix(3).joined(separator: "; ")
        return L("Prenos nie je úplný: \(sample). Čo prišlo celé, je na mieste; zo zdroja sa nič nezmazalo.")
    }

    /// Skript pre server pri nahrávaní: rozbalí do skrytého priečinka v cieli, overí, že prišiel celý archív,
    /// a presunie súbory na miesto (každý jedným premenovaním – cieľ sa nikdy nemaže dopredu).
    private static func uploadScript(destination: String, id: String, marker: String, rules: SSHRules) -> String {
        // Priečinok a súbor s rovnakým názvom: pri „preskočiť existujúce“ ostane cieľ tak, inak je to chyba.
        let clash = rules.skipExisting
            ? "printf '\\0K%s\\0' \"$r\""
            : "printf '%s%s\\n' \(q(L("Priečinok a súbor s rovnakým názvom: \("")"))) \"$n\" >&2; return 1"
        var keep = "false"
        if rules.skipExisting {
            keep = "true"
        } else if rules.onlyOlder {
            keep = "[ -f \"$d\" ] && [ ! -L \"$d\" ] && [ -f \"$s\" ] && [ ! -L \"$s\" ] && [ \"$(mt \"$d\")\" -gt \"$(mt \"$s\")\" ]"
        }
        var lines = [
            "mkdir -p -- \(q(destination)) && cd -- \(q(destination)) || exit 1",
            "t=./.rsc-upload-\(id)",
            "mkdir -- \"$t\" && chmod 700 \"$t\" || exit 1",
            "trap 'chmod -R u+rwx \"$t\" 2>/dev/null; rm -rf -- \"$t\" \"$t.err\"' EXIT",
            "trap 'exit 1' HUP INT TERM PIPE",
        ]
        if rules.onlyOlder {
            lines.append("mt() { stat -c %Y \"$1\" 2>/dev/null || stat -f %m \"$1\"; }")
            lines.append("[ -n \"$(mt \"$t\")\" ] || exit 1")
        }
        lines += [
            "( \(englishMessages)exec tar -xf - -C \"$t\" ) 2>\"$t.err\"; x=$?",
            "cat \"$t.err\" >&2",
            "[ -f \"$t/\(marker)\" ] || { [ \"$x\" = 0 ] && exit 75; exit 1; }",
            // Len položky, ktoré sa nedali vytvoriť: ostatné sa dajú na miesto a skript skončí 76.
            "if [ \"$x\" != 0 ] && grep -Ev \(q(creationErrors)) \"$t.err\" >/dev/null; then exit 1; fi",
            "rm -f -- \"$t/\(marker)\"",
            "m() {",
            "for s in \"$1\"/* \"$1\"/.[!.]* \"$1\"/..?*; do",
            "[ -e \"$s\" ] || [ -L \"$s\" ] || continue",
            "n=${s##*/}; d=$2/$n; r=$3$n",
            "if [ -d \"$s\" ] && [ ! -L \"$s\" ]; then",
            "  if [ -d \"$d\" ] && [ ! -L \"$d\" ]; then chmod u+rwx \"$s\" || return 1; ( m \"$s\" \"$d\" \"$r/\" ) || return 1",
            "  elif [ -e \"$d\" ] || [ -L \"$d\" ]; then \(clash)",
            "  else w=; [ -w \"$s\" ] || { chmod u+w \"$s\"; w=1; }; mv -- \"$s\" \"$d\" || return 1; [ -z \"$w\" ] || chmod u-w \"$d\"",
            "  fi",
            // Odkaz na mieste odkazu sa vymení, aj keď ukazuje na priečinok; iné sa naň (ani cezeň) nezapíše.
            "elif [ -d \"$d\" ] && { [ ! -L \"$s\" ] || [ ! -L \"$d\" ]; }; then \(clash)",
            "elif { [ -e \"$d\" ] || [ -L \"$d\" ]; } && \(keep); then printf '\\0K%s\\0' \"$r\"",
            // Najprv vedľa cieľa (aj z iného disku), potom jedno premenovanie.
            // Iné meno než `x`: v ňom je výsledok taru a na najvyššej úrovni funkcia beží v tom istom shelli.
            // Obyčajné `mv` by na odkaz na priečinok presunulo DO toho priečinka: -T (GNU), -h (BSD, macOS),
            // a kde nie je ani jedno, najprv sa zmaže samotný odkaz.
            "else y=$2/.rsc-mv-\(id); mv -f -- \"$s\" \"$y\" &&",
            "  if [ -L \"$d\" ] && [ -d \"$d\" ]; then mv -fT -- \"$y\" \"$d\" 2>/dev/null || mv -fh -- \"$y\" \"$d\" 2>/dev/null || { rm -f -- \"$d\" && mv -f -- \"$y\" \"$d\"; }",
            "  else mv -f -- \"$y\" \"$d\"",
            "  fi || { rm -f -- \"$y\"; return 1; }",
            "fi",
            "done",
            "}",
            "m \"$t\" . '' || exit 1",
            "[ \"$x\" = 0 ] || exit 76",
        ]
        return lines.joined(separator: "\n")
    }

    /// Cesta na serveri, ktorú pri presune nikdy nezmažeme: prázdna, `.`, `..`, `/`, `~` alebo s „..“.
    static func isUnsafeRemoteRoot(_ raw: String) -> Bool {
        let parts = raw.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard let last = parts.last else { return true }
        return last == "." || last == ".." || last == "~" || parts.contains("..")
    }

    /// Zmaže po presune len to, čo sa naozaj dostalo do archívu a odvtedy sa nezmenilo (veľkosť, čas zmeny).
    /// Súbor, ktorý sa menil počas čítania, nové súbory, vylúčené položky, rúry a zariadenia ostanú.
    /// Priečinok sa zmaže len vtedy, keď je po tom prázdny. Vráti chybu (aj keď niečo ostalo) alebo nil.
    /// `notDelivered` sú názvy v archíve, ktoré server pre pravidlá o existujúcich súboroch nezapísal.
    static func removeLocal(_ paths: [String], contentsOnly: Bool, log: ArchiveLog, dropJunk: Bool,
                            notDelivered: Set<String> = [], stop: () -> Bool = { false }) -> String? {
        let fm = FileManager.default
        var kept: [String] = []
        // Každý nadradený priečinok ponechanej položky: „ostal v ňom súbor?“ je potom jedno hľadanie v množine.
        var keptAncestors = Set<String>()
        var errors: [String] = []
        func keep(_ path: String) {
            kept.append(path)
            var parent = (path as NSString).deletingLastPathComponent
            while !parent.isEmpty, parent != "/", keptAncestors.insert(parent).inserted {
                parent = (parent as NSString).deletingLastPathComponent
            }
        }
        func isKept(under dir: String) -> Bool { keptAncestors.contains(dir) }
        func dropDSStore(in dir: String) {
            guard dropJunk else { return }
            let junk = (dir as NSString).appendingPathComponent(".DS_Store")
            if (try? fm.attributesOfItem(atPath: junk))?[.type] as? FileAttributeType == .typeRegular { try? fm.removeItem(atPath: junk) }
        }
        // Dve položky, ktoré sa líšia len veľkosťou písmen či zložením (alebo z dvoch zdrojov), mohli v cieli splynúť.
        var seen: [String: Int] = [:]
        for e in log.entries where e.kind != .directory { seen[foldedName(e.name), default: 0] += 1 }
        func leftOut(_ name: String) -> Bool {
            var path = name
            while !path.isEmpty {
                if notDelivered.contains(path) { return true }
                path = (path as NSString).deletingLastPathComponent
            }
            return false
        }
        for e in log.entries {
            if stop() { return nil }
            if e.kind != .directory, leftOut(e.name) || seen[foldedName(e.name), default: 0] > 1 { keep(e.path); continue }
            let attrs = try? fm.attributesOfItem(atPath: e.path)
            guard let attrs else { continue }   // zmizlo samo
            let type = attrs[.type] as? FileAttributeType
            switch e.kind {
            case .file:
                let same = e.stable && type == .typeRegular
                    && (attrs[.size] as? NSNumber)?.int64Value == e.size
                    && (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 == e.mtime
                if same {
                    do { try fm.removeItem(atPath: e.path) } catch { keep(e.path); errors.append(error.localizedDescription) }
                } else {
                    keep(e.path)
                }
            case .link:
                if type == .typeSymbolicLink, (try? fm.destinationOfSymbolicLink(atPath: e.path)) == e.link {
                    do { try fm.removeItem(atPath: e.path) } catch { keep(e.path); errors.append(error.localizedDescription) }
                } else {
                    keep(e.path)
                }
            case .directory:
                guard type == .typeDirectory else { keep(e.path); continue }
                dropDSStore(in: e.path)
                if !isKept(under: e.path) {
                    if ((try? fm.contentsOfDirectory(atPath: e.path)) ?? ["?"]).isEmpty, removeEmptyDirectory(e.path) { continue }
                    keep(e.path)
                }
            }
        }
        if contentsOnly {
            for path in paths where RsyncCommand.isDirectory(path) { dropDSStore(in: path) }
        }
        guard !kept.isEmpty else { return nil }
        return keptMessage(kept) + (errors.first.map { " " + $0 } ?? "")
    }

    /// Meno, ako ho porovnáva disk bez ohľadu na veľkosť písmen (aj σ/ς je tam jedno meno) a zloženie znakov.
    static func foldedName(_ name: String) -> String {
        name.folding(options: .caseInsensitive, locale: nil).precomposedStringWithCanonicalMapping
    }

    private static func keptMessage(_ kept: [String]) -> String {
        let sample = kept.prefix(3).map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
        return L("Zdroj sa nezmazal celý – ostalo \(kept.count) položiek, ktoré sa počas prenosu zmenili alebo sa neprenášali (napr. \(sample)). Skopírujte ich znova.")
    }

    /// Zmaže prázdny priečinok; nikdy nie priečinok s obsahom.
    private static func removeEmptyDirectory(_ path: String) -> Bool {
        #if os(Windows)
        return WindowsFiles.removeEmptyDirectory(path)
        #else
        return rmdir(path) == 0
        #endif
    }

    /// Spustí skript na serveri; text ide cez štandardný vstup, takže dĺžka zoznamu nie je obmedzená.
    private static func runScript(_ host: String, _ script: String) -> RemotePair.Output {
        let c = ssh(host, "sh")
        return RemotePair.execute(tool: c.tool, arguments: c.arguments, environment: c.environment,
                                  input: Data(script.utf8), timeout: 3600)
    }

    private static func failure(_ output: RemotePair.Output) -> String {
        output.err.split(separator: "\n").last.map(String.init) ?? "ssh \(output.status)"
    }

    /// Má súbor na serveri („veľkosť čas“) stále to, čo sa uložilo? FAT/exFAT zaokrúhľuje časy na 2 s (na každom
    /// systéme, aj cez sieť): keď sa uložený čas líši od času v archíve najviac o toľko, musí server mať presne ten,
    /// ktorý poslal.
    static func unchanged(_ meta: String, size: Int64, stored: Int64, sent: Int64?) -> Bool {
        if meta == "\(size) \(stored)" { return true }
        guard let sent else { return false }
        // Časy zo servera môžu byť akékoľvek: pretečenie nesmie appku zhodiť, znamená len „neoverené“.
        let (difference, overflow) = sent.subtractingReportingOverflow(stored)
        guard !overflow, difference.magnitude <= 2 else { return false }
        return meta == "\(size) \(sent)"
    }

    /// Presun zo servera: zmaže len to, čo sa naozaj dostalo do cieľa (`delivered`) a má na serveri stále rovnakú
    /// veľkosť a čas, potom prázdne priečinky. Odkazy sa nenasledujú. Vráti chybu (aj keď niečo ostalo) alebo nil.
    private static func removeRemote(host: String, _ paths: [String], contentsOnly: Bool,
                                     delivered: [String: Staging.Delivered], destination: String,
                                     sent: [String: Int64], dropJunk: Bool, stop: () -> Bool) -> String? {
        let refused = q(L("Zdroj je domovský priečinok alebo koreň servera – nezmazané."))
        let bases = paths.map { path -> (base: String, start: String) in
            if contentsOnly { return (path, ".") }
            let parent = (path as NSString).deletingLastPathComponent
            return (parent.isEmpty ? "." : parent, "./" + (path as NSString).lastPathComponent)
        }
        func enter(_ index: Int) -> String {
            // Poistka aj na serveri: cesta, ktorá sa preloží na domovský priečinok alebo „/“, sa nemaže (ani cez odkaz).
            "r=$(cd -P -- \(q(paths[index])) 2>/dev/null && pwd -P); h=$(cd 2>/dev/null && pwd -P); "
                + "if [ \"$r\" = / ] || { [ -n \"$r\" ] && [ \"$r\" = \"$h\" ]; }; then echo \(refused) >&2; exit 1; fi; "
                + "cd -- \(q(bases[index].base)) || exit 1"
        }
        // 1. Výpis zdroja: druh, veľkosť a čas, cesta – oddelené znakom NUL (názov môže mať aj nový riadok).
        let each = "for f do m=; if [ -L \"$f\" ]; then k=l; elif [ -d \"$f\" ]; then k=d; elif [ -f \"$f\" ]; then k=f; "
            + "m=$(stat -c \"%s %Y\" \"$f\" 2>/dev/null || stat -f \"%z %m\" \"$f\"); else k=o; fi; "
            + "printf \"\\0R\\0%s\\0%s\\0%s\\0%s\" \"$RSC\" \"$k\" \"$m\" \"$f\"; done"
        var list = ""
        for index in paths.indices {
            list += "( \(enter(index)); RSC=\(index) find \(q(bases[index].start)) \(contentsOnly ? "! -name . " : "")-exec sh -c \(q(each)) sh {} + ) || exit 1\n"
        }
        list += "printf '\\0E\\0'\n"
        let listing = runScript(host, list)
        var fields = listing.out.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
        guard listing.status == 0, fields.count >= 2, fields[fields.count - 2] == "E" else { return failure(listing) }
        fields.removeLast(2)
        var entries: [(index: Int, kind: String, meta: String, path: String)] = []
        var i = 0
        while i < fields.count {
            if fields[i] == "R", i + 4 < fields.count, let index = Int(fields[i + 1]), paths.indices.contains(index) {
                entries.append((index, fields[i + 2], fields[i + 3], fields[i + 4]))
                i += 5
            } else {
                i += 1
            }
        }
        func relative(_ path: String) -> String { path.hasPrefix("./") ? String(path.dropFirst(2)) : path }
        var seen: [String: Int] = [:]
        for e in entries where e.kind != "d" { seen[foldedName(relative(e.path)), default: 0] += 1 }

        // Dve položky, ktoré v cieli ukazujú na ten istý súbor, splynuli (disk porovnáva mená po svojom).
        func identity(_ name: String) -> String? {
            let path = (destination as NSString).appendingPathComponent(name)
            guard let a = try? FileManager.default.attributesOfItem(atPath: path),
                  let file = (a[.systemFileNumber] as? NSNumber)?.uint64Value else { return nil }
            // Viac pevných odkazov = naozaj rôzne mená; prázdne súbory majú na FAT spoločné číslo.
            if ((a[.referenceCount] as? NSNumber)?.intValue ?? 1) > 1 || (a[.size] as? NSNumber)?.int64Value == 0 { return "" }
            return "\((a[.systemNumber] as? NSNumber)?.uint64Value ?? 0):\(file)"
        }
        var identities: [String: String] = [:]
        var sameItem: [String: Int] = [:]
        for e in entries where e.kind != "d" {
            let name = relative(e.path)
            guard delivered[name] != nil, let id = identity(name) else { continue }
            identities[name] = id
            if !id.isEmpty { sameItem[id, default: 0] += 1 }
        }
        func alone(_ name: String) -> Bool {
            guard seen[foldedName(name)] == 1, let id = identities[name] else { return false }
            return id.isEmpty || sameItem[id] == 1
        }
        // 2. Zmazanie: len položky, ktoré sú overene v cieli. Server si veľkosť a čas skontroluje ešte raz.
        var kept: [String] = []
        var calls = [[(line: String, path: String)]](repeating: [], count: paths.count)
        var folders = [[String]](repeating: [], count: paths.count)
        for e in entries {
            let name = relative(e.path)
            let junk = dropJunk && (name as NSString).lastPathComponent == ".DS_Store"
            guard let d = delivered[name], !e.path.contains("\u{FFFD}"), !e.path.split(separator: "/").contains("..") else {
                if !junk { kept.append(e.path) }
                continue
            }
            switch (e.kind, d.kind) {
            case ("d", .directory):
                folders[e.index].append(e.path)
            case ("f", .file) where alone(name)
                && SSHCopy.unchanged(e.meta, size: d.size, stored: d.mtime, sent: sent[name.precomposedStringWithCanonicalMapping]):
                calls[e.index].append(("f \(q(e.path)) \(q(e.meta))", e.path))
            case ("l", .link) where alone(name):
                calls[e.index].append(("l \(q(e.path)) \(q(d.link))", e.path))
            default:
                if !junk { kept.append(e.path) }
            }
        }
        let functions = [
            // Žiadny z nadradených priečinkov nesmie byť (medzičasom podstrčený) odkaz.
            "par() { p=$1; while :; do case $p in */*) p=${p%/*};; *) return 0;; esac; if [ -L \"$p\" ]; then return 1; fi; done; }",
            "no() { printf '\\0K\\0%s' \"$1\"; }",
            "f() { par \"$1\" && [ -f \"$1\" ] && [ ! -L \"$1\" ] && [ \"$(stat -c '%s %Y' \"$1\" 2>/dev/null || stat -f '%z %m' \"$1\")\" = \"$2\" ] && rm -f -- \"$1\" || no \"$1\"; }",
            "l() { par \"$1\" && [ -L \"$1\" ] && [ \"$(readlink \"$1\")\" = \"$2\" ] && rm -f -- \"$1\" || no \"$1\"; }",
            "junk() { \(dropJunk ? "if [ -f \"$1/.DS_Store\" ] && [ ! -L \"$1/.DS_Store\" ]; then rm -f -- \"$1/.DS_Store\"; fi" : ":"); }",
            "d() { par \"$1\" && [ ! -L \"$1\" ] && { junk \"$1\"; rmdir -- \"$1\" 2>/dev/null; } || no \"$1\"; }",
        ]
        // Po dávkach: jeden zátvorkový blok s desaťtisícmi riadkov shell (dash) zhodí.
        let limit = 1000
        var batches: [(script: [String], paths: [String])] = []
        var count = limit
        for index in paths.indices {
            // Najprv súbory, potom priečinky od najhlbších.
            var lines = calls[index] + folders[index].sorted { $0.utf8.count > $1.utf8.count }.map { ("d \(q($0))", $0) }
            if contentsOnly { lines.append(("junk .", "")) }
            var start = 0
            while start < lines.count {
                if count >= limit { batches.append((functions, [])); count = 0 }
                let part = lines[start..<min(lines.count, start + limit - count)]
                batches[batches.count - 1].script.append("( \(enter(index))")
                batches[batches.count - 1].script += part.map { $0.line }
                batches[batches.count - 1].script.append(") || exit 1")
                batches[batches.count - 1].paths += part.map { $0.path }.filter { !$0.isEmpty }
                count += part.count
                start += part.count
            }
        }
        for (number, batch) in batches.enumerated() {
            if stop() { return nil }
            let removed = runScript(host, (batch.script + ["printf '\\0E'"]).joined(separator: "\n") + "\n")
            let answer = removed.out.split(separator: "\0", omittingEmptySubsequences: false).map(String.init)
            guard removed.status == 0, answer.last == "E" else {
                let left = kept + batches[number...].flatMap { $0.paths }
                let sample = left.prefix(3).map { ($0 as NSString).lastPathComponent }.joined(separator: ", ")
                let reason = failure(removed)
                return L("Mazanie zdroja na serveri sa nedokončilo (\(reason)) – nezmazaných alebo neoverených ostalo \(left.count) položiek (napr. \(sample)).")
            }
            for (n, field) in answer.enumerated() where field == "K" && n + 1 < answer.count { kept.append(answer[n + 1]) }
        }
        return kept.isEmpty ? nil : keptMessage(kept)
    }
}

/// Pravidlá úlohy, ktoré sa cez tar a ssh dajú dodržať presne; iné sa odmietnu ešte pred spustením.
struct SSHRules {
    var patterns: [String] = []
    /// Cesty zo zoznamu preskočených (od koreňa prenosu).
    var skipped: Set<String> = []
    var skipExisting = false
    var onlyOlder = false

    func excludes(_ relative: String, isDirectory: Bool) -> Bool {
        let name = relative.precomposedStringWithCanonicalMapping
        if skipped.contains(name) { return true }
        let last = (name as NSString).lastPathComponent
        return patterns.contains {
            TransferGuard.matchesSimpleExclude($0, name: last, isDir: isDirectory, anchoredOK: !name.contains("/"))
        }
    }

    static func make(_ options: JobOptions) -> Result<SSHRules, SSHCopyError> {
        // Voľby, ktoré menia len výpis, výsledok neovplyvnia.
        let harmless: Set<String> = ["-v", "--verbose", "-h", "--human-readable", "--progress", "--stats"]
        if let arg = RsyncCommand.splitArguments(options.extraArgs).first(where: { !harmless.contains($0) }) {
            return .failure(.option(arg))
        }
        for (on, name) in [(options.filesFromPath != nil, "--files-from"), (options.backupDir != nil, "--backup-dir"),
                           (options.linkDest != nil, "--link-dest"), (options.noLinks == true, "--no-links"),
                           (options.safeLinks == true, "--safe-links"), (options.xattrs, "--xattrs")] where on {
            return .failure(.option(name))
        }
        var rules = SSHRules()
        rules.skipExisting = options.ignoreExisting == true
        rules.onlyOlder = options.updateOnly == true
        rules.patterns = options.excludePatterns
        if let bad = rules.patterns.first(where: { !TransferGuard.isSimpleExclude($0) }) { return .failure(.option("--exclude=" + bad)) }
        if let path = options.skipListPath {
            guard let data = FileManager.default.contents(atPath: path) else { return .failure(.option("--exclude-from")) }
            for line in String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init) {
                guard line.hasPrefix("/") else { return .failure(.option("--exclude=" + line)) }
                var text = String(line.dropFirst())
                // Ako `OverwriteCheck.excludePattern`: lomky sa rušia len v názve so zástupným znakom.
                if text.contains(where: { "*?[".contains($0) }) {
                    var plain = "", escaped = false
                    for ch in text {
                        if escaped { plain.append(ch); escaped = false }
                        else if ch == "\\" { escaped = true }
                        else if "*?[".contains(ch) { return .failure(.option("--exclude=" + line)) }
                        else { plain.append(ch) }
                    }
                    text = plain
                }
                rules.skipped.insert(text.precomposedStringWithCanonicalMapping)
            }
        }
        return .success(rules)
    }
}

/// Výstup servera pri nahrávaní: záznamy „\0K<cesta>\0“ o položkách, ktoré nechal tak.
final class KeptReport {
    var data = Data()
    var paths: Set<String> {
        Set(data.split(separator: 0).compactMap { part in
            let text = String(decoding: part, as: UTF8.self)
            return text.hasPrefix("K") ? String(text.dropFirst()).precomposedStringWithCanonicalMapping : nil
        })
    }
}

/// Miestne položky, ktoré sa pri nahrávaní nedali prečítať.
final class UnreadList {
    var paths: [String] = []
}

/// Sleduje preposielaný archív: či za poslednou celou položkou prišiel koncový blok, a časy súborov z hlavičiek.
final class TarScan {
    private(set) var complete = false
    /// Meno od koreňa prenosu → čas zmeny v celých sekundách.
    private(set) var times: [String: Int64] = [:]
    private var broken = false
    private var buffer: [UInt8] = []
    private var wanted = 512
    private var skip: Int64 = 0
    /// Druh rozšírenej hlavičky, ktorej telo sa práve zbiera (pax „x“ alebo dlhé meno GNU „L“).
    private var extended: UInt8 = 0
    private var bodySize = 0
    private var name: String?
    private var size: Int64?
    private var time: Int64?
    private var badTime = false

    func feed(_ chunk: Data) {
        var i = chunk.startIndex
        while i < chunk.endIndex, !complete, !broken {
            if skip > 0 {
                let n = Int(min(skip, Int64(chunk.endIndex - i)))
                i += n
                skip -= Int64(n)
                continue
            }
            let n = min(wanted - buffer.count, chunk.endIndex - i)
            buffer += chunk[i..<i + n]
            i += n
            if buffer.count == wanted { take() }
        }
    }

    /// nil = číslo sa nezmestí do Int64.
    private static func number(_ field: ArraySlice<UInt8>) -> Int64? {
        func add(_ value: Int64, _ base: Int64, _ digit: UInt8) -> Int64? {
            let (product, o1) = value.multipliedReportingOverflow(by: base)
            let (sum, o2) = product.addingReportingOverflow(Int64(digit))
            return o1 || o2 ? nil : sum
        }
        // Veľké čísla GNU zapisuje binárne (najvyšší bit prvého bajtu).
        if let first = field.first, first & 0x80 != 0 {
            // Druhý najvyšší bit = záporné číslo (čas pred rokom 1970 alebo nezmysel): neoveruje sa.
            if first & 0x40 != 0 { return nil }
            var value = Int64(first & 0x7F)
            for byte in field.dropFirst() {
                guard let next = add(value, 256, byte) else { return nil }
                value = next
            }
            return value
        }
        let digits = field.drop { $0 == 0x20 }.prefix { $0 >= 0x30 && $0 <= 0x37 }
        var value: Int64 = 0
        for digit in digits {
            guard let next = add(value, 8, digit - 0x30) else { return nil }
            value = next
        }
        return value
    }

    private static func text(_ field: ArraySlice<UInt8>) -> String { String(decoding: field.prefix { $0 != 0 }, as: UTF8.self) }

    private func take() {
        let block = buffer
        buffer = []
        if extended != 0 {
            if extended == 0x4C {
                name = Self.text(block[0..<bodySize])
            } else {
                // Záznamy pax „dĺžka kľúč=hodnota\n“.
                var at = 0
                while at < bodySize, let space = block[at..<bodySize].firstIndex(of: 0x20),
                      let length = Int(String(decoding: block[at..<space], as: UTF8.self)), length > space - at + 1, length <= bodySize - at {
                    let pair = String(decoding: block[(space + 1)..<(at + length - 1)], as: UTF8.self)
                    if pair.hasPrefix("path=") { name = String(pair.dropFirst(5)) }
                    // Nečitateľná veľkosť = ďalej sa archívu nedá veriť; nezmyselný čas sa len neoverí.
                    if pair.hasPrefix("size=") {
                        guard let value = Int64(pair.dropFirst(5)) else { broken = true; return }
                        size = value
                    }
                    if pair.hasPrefix("mtime=") {
                        time = Double(pair.dropFirst(6)).flatMap { Int64(exactly: $0.rounded(.down)) }
                        badTime = time == nil
                    }
                    at += length
                }
            }
            extended = 0
            wanted = 512
            return
        }
        if block.allSatisfy({ $0 == 0 }) { complete = true; return }
        let sum = block.reduce(0) { $0 + Int($1) } - block[148..<156].reduce(0) { $0 + Int($1) } + 8 * 32
        let type = block[156]
        guard let length = size ?? Self.number(block[124..<136]),
              Int64(sum) == Self.number(block[148..<156]), length >= 0, length < 1 << 50,
              type != 0x53 else { broken = true; return }
        let padded = (length + 511) / 512 * 512
        if type == 0x78 || type == 0x4C {
            guard length > 0, length <= 1 << 20 else { broken = true; return }
            extended = type
            bodySize = Int(length)
            wanted = Int(padded)
            size = nil
            return
        }
        skip = padded
        if type == 0x67 || type == 0x4B { return }
        if type == 0x30 || type == 0 {
            var full = name ?? Self.text(block[0..<100])
            if name == nil, Array(block[257..<263]) == Array("ustar\0".utf8), block[345] != 0 {
                full = Self.text(block[345..<500]) + "/" + full
            }
            while full.hasPrefix("./") { full.removeFirst(2) }
            times[full.precomposedStringWithCanonicalMapping] = badTime ? nil : time ?? Self.number(block[136..<148])
        }
        name = nil
        size = nil
        time = nil
        badTime = false
    }
}

enum SSHCopyError: Error {
    case mixedHosts, unsupported, unsafeRemoteRoot, needsRsync
    case option(String)
    case unreadable(String)

    var message: String {
        switch self {
        case .mixedHosts: return L("Cez SSH sa dá naraz kopírovať len z jedného servera.")
        case .unsupported: return L("Cez SSH sa dá kopírovať len medzi týmto počítačom a serverom.")
        case .unsafeRemoteRoot: return L("Presun zo servera: cesta zdroja je prázdna, domovský priečinok alebo koreň – nič sa neprenieslo ani nezmazalo.")
        case .needsRsync: return L("Zrkadlenie a overenie sa cez SSH bez rsyncu nedajú spraviť – nič sa neprenieslo.")
        case .option(let name): return L("Prenos cez SSH bez rsyncu nevie dodržať voľbu „\(name)“ – nič sa neprenieslo. Vypnite ju, alebo nainštalujte na server rsync.")
        case .unreadable(let path): return L("Priečinok sa nedá prečítať: \(path) – nič sa neprenieslo.")
        }
    }
}

/// Vlastný zápis archívu tar (ustar, dlhé mená cez pax). Systémový tar v macOS ukladá názvy
/// s diakritikou rozložené (NFD) a na Linuxe by vznikli súbory s inými menami; tu idú vždy v NFC.
/// Záznam o tom, čo `TarWriter` zapísal do archívu: po presune sa zmaže len toto a len ak je to stále nezmenené.
final class ArchiveLog {
    enum Kind { case file, link, directory }
    struct Entry {
        var path: String
        /// Meno, pod ktorým je položka v archíve.
        var name = ""
        var kind: Kind
        var size: Int64 = 0
        var mtime: Double = 0
        var link = ""
        /// Súbor sa počas čítania nezmenil (veľkosť ani čas) a do archívu prišiel celý.
        var stable = true
    }
    var entries: [Entry] = []
}

struct TarWriter {
    let excludes: [String]
    let write: (Data) throws -> Void
    var log: ArchiveLog?
    /// Čo sa podľa pravidiel úlohy nemá poslať (meno v archíve, je priečinok).
    var skip: ((String, Bool) -> Bool)?
    /// Prázdny súbor na konci archívu – dôkaz, že prišiel celý.
    var marker: String?
    /// Keď je nastavené, nečitateľná položka sa vynechá a ohlási; inak je to chyba celého archívu.
    var onUnreadable: ((String) -> Void)?

    /// Prvý priečinok zdroja, ktorý sa nedá vypísať – pri „len obsahu“ by sa inak neposlalo nič a prenos by „prešiel“.
    static func unreadable(_ sources: [String], contentsOnly: Bool) -> String? {
        guard contentsOnly else { return nil }
        return sources.first { RsyncCommand.isDirectory($0) && (try? FileManager.default.contentsOfDirectory(atPath: $0)) == nil }
    }

    /// Koreň archívu: lokálna cesta a meno, pod ktorým sa uloží.
    static func roots(_ sources: [String], contentsOnly: Bool) -> [(path: String, name: String)] {
        var result: [(String, String)] = []
        for source in sources {
            let clean = source.count > 1 && source.hasSuffix("/") ? String(source.dropLast()) : source
            if contentsOnly && RsyncCommand.isDirectory(clean) {
                let names = (try? FileManager.default.contentsOfDirectory(atPath: clean)) ?? []
                for name in names.sorted() { result.append(((clean as NSString).appendingPathComponent(name), name)) }
            } else {
                result.append((clean, (clean as NSString).lastPathComponent))
            }
        }
        return result
    }

    func archive(_ roots: [(path: String, name: String)]) throws {
        for root in roots { try add(root.path, as: root.name.precomposedStringWithCanonicalMapping) }
        if let marker { try header(marker, type: "0", mode: 0o600, size: 0, mtime: 0) }
        try write(Data(count: 1024))
    }

    private func excluded(_ name: String) -> Bool {
        excludes.contains { Platform.glob($0, name) }
    }

    private func add(_ path: String, as name: String) throws {
        guard !excluded((name as NSString).lastPathComponent) else { return }
        let fm = FileManager.default
        func readable<T>(_ read: () throws -> T) throws -> T? {
            do { return try read() } catch {
                guard let onUnreadable else { throw error }
                onUnreadable(path)
                return nil
            }
        }
        guard let attrs = try readable({ try fm.attributesOfItem(atPath: path) }) else { return }
        let type = attrs[.type] as? FileAttributeType
        let mode = (attrs[.posixPermissions] as? Int) ?? 0o644
        let mtimeExact = (attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        // Do hlavičky len to, čo sa do nej zmestí; `Int(_:)` by pri nezmyselnom čase appku zhodil.
        let mtime = Int(exactly: mtimeExact.rounded(.towardZero)).map { min($0, 0o77777777777) } ?? 0
        if skip?(name, type == .typeDirectory) == true { return }
        switch type {
        case .typeDirectory?:
            guard let children = try readable({ try fm.contentsOfDirectory(atPath: path) }) else { return }
            try header(name + "/", type: "5", mode: mode, size: 0, mtime: mtime)
            for child in children.sorted() {
                try add((path as NSString).appendingPathComponent(child),
                        as: name + "/" + child.precomposedStringWithCanonicalMapping)
            }
            log?.entries.append(.init(path: path, name: name, kind: .directory))
        case .typeSymbolicLink?:
            let target = try fm.destinationOfSymbolicLink(atPath: path)
            try header(name, type: "2", mode: mode, size: 0, mtime: mtime, link: target.precomposedStringWithCanonicalMapping)
            log?.entries.append(.init(path: path, name: name, kind: .link, link: target))
        case .typeRegular?:
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
            // Otvorenie pred hlavičkou: čo sa nedá otvoriť, do archívu vôbec nepríde.
            guard let handle = try readable({ try FileHandle(forReadingFrom: URL(fileURLWithPath: path)) }) else { return }
            defer { try? handle.close() }
            try header(name, type: "0", mode: mode, size: size, mtime: mtime)
            var written: Int64 = 0
            while written < size, let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
                let part = chunk.prefix(Int(min(Int64(chunk.count), size - written)))
                try write(part)
                written += Int64(part.count)
            }
            // Súbor sa počas čítania skrátil: do cieľa by prišiel doplnený nulami – radšej chyba.
            if written < size {
                throw NSError(domain: "RsyncCommander", code: 2, userInfo: [NSLocalizedDescriptionKey:
                    L("Súbor sa počas čítania skrátil: \(path)")])
            }
            let pad = Int((512 - size % 512) % 512)
            if pad > 0 { try write(Data(count: pad)) }
            // Zmenil sa počas čítania (narástol, skrátil sa, prepísal)? Potom ho po presune nemažeme.
            let after = try? fm.attributesOfItem(atPath: path)
            let stable = written == size && (after?[.size] as? NSNumber)?.int64Value == size
                && (after?[.modificationDate] as? Date)?.timeIntervalSince1970 == mtimeExact
            log?.entries.append(.init(path: path, name: name, kind: .file, size: size, mtime: mtimeExact, stable: stable))
        default:
            return // zariadenia, rúry a sokety sa neprenášajú
        }
    }

    private static func octal(_ value: Int64, _ width: Int) -> [UInt8] {
        let text = String(value, radix: 8)
        let padded = String(repeating: "0", count: max(0, width - 1 - text.count)) + text
        return Array(padded.utf8.suffix(width - 1)) + [0]
    }

    private func header(_ name: String, type: Character, mode: Int, size: Int64, mtime: Int, link: String = "") throws {
        var nameField = Array(name.utf8)
        var prefixField: [UInt8] = []
        var pax: [String: String] = [:]
        if nameField.count > 100 {
            // ustar: prefix (155) + "/" + meno (100); inak pax.
            let bytes = nameField
            if let split = bytes.indices.reversed().first(where: { bytes[$0] == 0x2F && $0 <= 155 && bytes.count - $0 - 1 <= 100 && $0 > 0 }) {
                prefixField = Array(bytes[..<split])
                nameField = Array(bytes[(split + 1)...])
            } else {
                pax["path"] = name
                nameField = Array(nameField.prefix(100))
            }
        }
        var linkField = Array(link.utf8)
        if linkField.count > 100 { pax["linkpath"] = link; linkField = Array(linkField.prefix(100)) }
        if size > 0o77777777777 { pax["size"] = String(size) }
        if !pax.isEmpty {
            var body = ""
            for (key, value) in pax.sorted(by: { $0.key < $1.key }) {
                let rest = " \(key)=\(value)\n"
                var length = rest.utf8.count + 1
                while String(length).count + rest.utf8.count != length { length += 1 }
                body += "\(length)\(rest)"
            }
            let data = Data(body.utf8)
            try block(name: Array("PaxHeader".utf8), prefix: [], type: "x", mode: 0o644,
                      size: Int64(data.count), mtime: mtime, link: [])
            try write(data + Data(count: (512 - data.count % 512) % 512))
        }
        try block(name: nameField, prefix: prefixField, type: type, mode: mode,
                  size: size > 0o77777777777 ? 0 : size, mtime: mtime, link: linkField)
    }

    private func block(name: [UInt8], prefix: [UInt8], type: Character, mode: Int, size: Int64, mtime: Int,
                       link: [UInt8]) throws {
        var h = [UInt8](repeating: 0, count: 512)
        func put(_ bytes: [UInt8], _ at: Int, _ max: Int) {
            for (i, b) in bytes.prefix(max).enumerated() { h[at + i] = b }
        }
        put(name, 0, 100)
        put(Self.octal(Int64(mode & 0o7777), 8), 100, 8)
        put(Self.octal(0, 8), 108, 8)
        put(Self.octal(0, 8), 116, 8)
        put(Self.octal(size, 12), 124, 12)
        put(Self.octal(Int64(mtime), 12), 136, 12)
        put(Array(repeating: 0x20, count: 8), 148, 8)
        h[156] = type.asciiValue ?? 0x30
        put(link, 157, 100)
        put(Array("ustar\u{0}00".utf8), 257, 8)
        put(prefix, 345, 155)
        let sum = h.reduce(0) { $0 + Int($1) }
        put(Array(String(format: "%06o", sum).utf8) + [0, 0x20], 148, 8)
        try write(Data(h))
    }
}

/// Sťahovanie cez ssh+tar: tar rozbalí všetko do skrytého priečinka v cieli a do cieľa sa presúva až po úplnom
/// úspechu, každý súbor jedným premenovaním – zrušenie ani spadnuté spojenie tak nenechá useknutý súbor.
///
/// Server (napadnutý alebo cudzí) môže do archívu pridať aj položky, o ktoré sa nežiadalo, napr. `./.zshrc` pri
/// sťahovaní do domovského priečinka, alebo `./` s inými právami. Rsync také nepýtané názvy sám odmietne, tar nie –
/// a vzory pre tar nespoľahlivo porovnávajú diakritiku (tar na macOS ukladá názvy rozložené, NFD). Preto sa do cieľa
/// presunú len položky s požadovaným názvom (porovnanie v Swifte nehľadí na tvar Unicode); ostatné sa zahodia.
struct Staging {
    /// Čo sa naozaj dostalo do cieľa (cesta od koreňa prenosu) – len toto smie presun zmazať na serveri.
    struct Delivered {
        var kind: ArchiveLog.Kind
        var size: Int64
        var mtime: Int64
        var link: String
    }
    final class Log {
        var items: [String: Delivered] = [:]
        /// Priečinky v dočasnom priečinku, ktorým sa dočasne pridali práva → pôvodné práva.
        var modes: [String: Int] = [:]
    }
    private struct Stopped: Error {}

    let destination: String
    /// Vyžiadané položky; nil = obsah priečinka (patrí do cieľa všetko).
    let names: [String]?
    let rules: SSHRules
    let folder: String
    let log = Log()

    init(destination: String, names: [String]?, rules: SSHRules = SSHRules()) {
        self.destination = destination
        self.names = names
        self.rules = rules
        folder = (destination as NSString).appendingPathComponent(".rsc-download-" + UUID().uuidString)
    }

    func create() -> String? {
        do {
            try FileManager.default.createDirectory(atPath: destination, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// `stop` sa pýta pred každou položkou: zrušenie skončí medzi dvoma celými premenovaniami.
    func finish(_ ok: Bool, stop: () -> Bool = { false }) -> String? {
        let fm = FileManager.default
        defer {
            _ = Staging.unlock(folder)   // priečinok bez práva na zápis by sa nedal zmazať
            try? fm.removeItem(atPath: folder)
        }
        guard ok else { return nil }
        do {
            _ = Staging.unlock(folder, deep: false)
            // Porovnáva sa bez ohľadu na zloženie znakov s dĺžňami (tar aj disk ich môžu zapísať rozložené).
            func key(_ name: String) -> String { name.precomposedStringWithCanonicalMapping }
            let wanted = names.map { Set($0.map(key)) }
            var arrived = Set<String>()
            for name in try fm.contentsOfDirectory(atPath: folder) where wanted?.contains(key(name)) != false && name != "." && name != ".." {
                arrived.insert(key(name))
                try merge((folder as NSString).appendingPathComponent(name),
                          into: (destination as NSString).appendingPathComponent(name), name, stop)
            }
            // Čo neprišlo pod pýtaným názvom (napr. názov, ktorý tento systém nevie zapísať), sa nepovažuje
            // za prenesené – inak by presun zmazal na serveri položku, ktorá v cieli nie je.
            let missing = (names ?? []).filter { !arrived.contains(key($0)) }.sorted()
            return missing.isEmpty ? nil : L("Tieto položky sa nepodarilo uložiť pod ich názvom: \(missing.prefix(5).joined(separator: ", "))")
        } catch is Stopped {
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Súbory, ktoré tar na serveri doplnil nulami alebo sa mu menili pod rukami, sa zo dočasného priečinka zahodia.
    /// Vráti false, keď sa niektorý nedá s istotou určiť – vtedy sa na miesto nedáva nič.
    func discardChanged(_ serverErrors: String) -> Bool {
        let fm = FileManager.default
        guard (try? fm.contentsOfDirectory(atPath: folder))?.isEmpty == false else { return false }
        for line in serverErrors.split(separator: "\n").map(String.init) {
            guard line.range(of: "file changed|File shrank|padding with zeros|Read error|Truncated", options: .regularExpression) != nil
            else { continue }
            guard let end = line.range(of: ": (file changed as we read it|File shrank by |Read error at byte )", options: [.regularExpression, .backwards]),
                  let start = line.range(of: "tar: "), start.upperBound <= end.lowerBound else { return false }
            var parts = Staging.unquote(String(line[start.upperBound..<end.lowerBound])).split(separator: "/").map(String.init)
            while parts.first == "." { parts.removeFirst() }
            guard !parts.isEmpty, !parts.contains("..") else { return false }
            var path = folder
            for (n, part) in parts.enumerated() {
                path = (path as NSString).appendingPathComponent(part)
                guard let type = Staging.type(path), n == parts.count - 1 || type == .typeDirectory else { return false }
            }
            if Staging.type(path) == .typeDirectory { continue }   // zmenil sa len zoznam priečinka
            // Pevný odkaz by ten istý obsah nechal pod iným menom.
            let links = ((try? fm.attributesOfItem(atPath: path))?[.referenceCount] as? NSNumber)?.intValue ?? 1
            guard links == 1, (try? fm.removeItem(atPath: path)) != nil else { return false }
        }
        return true
    }

    /// Meno z hlásenia GNU tar: „\n“, „\\“ a „\ooo“ späť na bajty.
    static func unquote(_ text: String) -> String {
        var out: [UInt8] = []
        let bytes = Array(text.utf8)
        var i = 0
        while i < bytes.count {
            if bytes[i] == 0x5C, i + 1 < bytes.count {
                if i + 3 < bytes.count, let v = UInt8(String(decoding: bytes[(i + 1)...(i + 3)], as: UTF8.self), radix: 8) {
                    out.append(v); i += 4; continue
                }
                let plain: [UInt8: UInt8] = [0x6E: 10, 0x74: 9, 0x72: 13, 0x5C: 0x5C]
                if let v = plain[bytes[i + 1]] { out.append(v); i += 2; continue }
            }
            out.append(bytes[i])
            i += 1
        }
        return String(decoding: out, as: UTF8.self)
    }

    private static func type(_ path: String) -> FileAttributeType? {
        (try? FileManager.default.attributesOfItem(atPath: path))?[.type] as? FileAttributeType
    }

    /// Priečinkom bez práv vlastníka ich dočasne pridá; vráti pôvodné práva (cesty vzhľadom na `path`).
    /// Zároveň im zoberie setuid a sticky (a setgid, ak ho nemá ani cieľ) – tie server určovať nesmie.
    private static func unlock(_ path: String, deep: Bool = true, keepSetgid: Bool = false, _ relative: String = "") -> [(String, Int)] {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: path), attrs[.type] as? FileAttributeType == .typeDirectory else { return [] }
        var changed: [(String, Int)] = []
        if let mode = attrs[.posixPermissions] as? Int {
            let safe = mode & (keepSetgid ? 0o2777 : 0o777)
            if safe | 0o700 != mode { try? fm.setAttributes([.posixPermissions: safe | 0o700], ofItemAtPath: path) }
            if mode & 0o700 != 0o700 { changed.append((relative, safe)) }
        }
        if deep {
            for name in (try? fm.contentsOfDirectory(atPath: path)) ?? [] {
                changed += unlock((path as NSString).appendingPathComponent(name), deep: true, keepSetgid: keepSetgid,
                                  relative + "/" + name)
            }
        }
        return changed
    }

    /// Vráti pôvodné práva priečinkom, ktoré sa práve celé presunuli zo `source` na `target`. Po odkazoch sa nejde.
    /// `folders` sú priečinky presunutého stromu (cesta od `source`), aby sa neprezeral celý zoznam práv.
    private func restoreModes(from source: String, to target: String, folders: [String]) {
        #if !os(Windows)
        // Najhlbšie prvé, kým sa cez nadradené ešte dá prejsť.
        for part in folders.sorted(by: { $0.utf8.count > $1.utf8.count }) {
            guard let mode = log.modes[source + part] else { continue }
            var fd = open(target, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
            for name in part.split(separator: "/") where fd >= 0 {
                let next = openat(fd, String(name), O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
                close(fd)
                fd = next
            }
            guard fd >= 0 else { continue }
            var info = stat()
            if fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFDIR { fchmod(fd, mode_t(mode)) }
            close(fd)
        }
        #endif
    }

    private func note(_ source: String, _ relative: String, into items: inout [String: Delivered]) throws {
        let fm = FileManager.default
        let attrs = try fm.attributesOfItem(atPath: source)
        let size = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        let time = Int64(exactly: ((attrs[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0).rounded(.down))
        let mtime = time ?? 0
        switch attrs[.type] as? FileAttributeType {
        case .typeDirectory?:
            items[relative] = Delivered(kind: .directory, size: 0, mtime: mtime, link: "")
        case .typeRegular?:
            // Bez použiteľného času sa nedá overiť – na serveri ostane.
            guard time != nil else { break }
            items[relative] = Delivered(kind: .file, size: size, mtime: mtime, link: "")
        case .typeSymbolicLink?:
            items[relative] = Delivered(kind: .link, size: 0, mtime: mtime, link: try fm.destinationOfSymbolicLink(atPath: source))
        default:
            break   // rúry a zariadenia sa do „preneseného“ nerátajú, na serveri ostanú
        }
    }

    /// Vyhodí zo stromu vynechané položky a zapíše, čo ostalo.
    private func prepare(_ source: String, _ relative: String) throws -> Bool {
        let fm = FileManager.default
        let directory = Staging.type(source) == .typeDirectory
        if rules.excludes(relative, isDirectory: directory) {
            _ = Staging.unlock(source)
            try fm.removeItem(atPath: source)
            return false
        }
        if directory {
            for name in try fm.contentsOfDirectory(atPath: source) {
                _ = try prepare((source as NSString).appendingPathComponent(name), relative + "/" + name)
            }
        }
        return true
    }

    private func noteTree(_ source: String, _ relative: String, into items: inout [String: Delivered]) throws {
        try note(source, relative, into: &items)
        guard Staging.type(source) == .typeDirectory else { return }
        for name in try FileManager.default.contentsOfDirectory(atPath: source) {
            try noteTree((source as NSString).appendingPathComponent(name), relative + "/" + name, into: &items)
        }
    }

    /// Presun na miesto: priečinok sa zlúči s existujúcim, súbor prepíše existujúci súbor jedným premenovaním.
    /// Existujúci priečinok sa súborom nenahradí (ani naopak) a cez odkaz v cieli sa nezapisuje.
    private func merge(_ source: String, into target: String, _ relative: String, _ stop: () -> Bool) throws {
        let setgid = (((try? FileManager.default.attributesOfItem(atPath: folder))?[.posixPermissions] as? Int) ?? 0) & 0o2000 != 0
        for (part, mode) in Staging.unlock(source, keepSetgid: setgid) { log.modes[source + part] = mode }
        guard try prepare(source, relative) else { return }
        try place(source, into: target, relative, stop)
    }

    private func place(_ source: String, into target: String, _ relative: String, _ stop: () -> Bool) throws {
        let fm = FileManager.default
        if stop() { throw Stopped() }
        let sourceType = try fm.attributesOfItem(atPath: source)[.type] as? FileAttributeType
        guard let targetType = Staging.type(target) else {
            // Zapíše sa až po úspešnom presune.
            var found: [String: Delivered] = [:]
            try noteTree(source, relative, into: &found)
            try Staging.replace(source, target)
            for (key, value) in found { log.items[key] = value }
            let folders = found.filter { $0.value.kind == .directory }.map { String($0.key.dropFirst(relative.count)) }
            restoreModes(from: source, to: target, folders: folders)
            return
        }
        if sourceType == .typeDirectory, targetType == .typeDirectory {
            try note(source, relative, into: &log.items)
            for name in try fm.contentsOfDirectory(atPath: source) {
                try place((source as NSString).appendingPathComponent(name),
                          into: (target as NSString).appendingPathComponent(name), relative + "/" + name, stop)
            }
            return
        }
        // Odkaz na mieste odkazu sa vymení, aj keď ukazuje na priečinok; iné sa naň (ani cezeň) nezapíše.
        let folderLink = targetType == .typeSymbolicLink && RsyncCommand.isDirectory(target)
        if sourceType == .typeDirectory || targetType == .typeDirectory
            || (folderLink && sourceType != .typeSymbolicLink) {
            if rules.skipExisting { return }
            let name = (target as NSString).lastPathComponent
            throw NSError(domain: "RsyncCommander", code: 1, userInfo: [NSLocalizedDescriptionKey:
                L("Priečinok a súbor s rovnakým názvom: \(name)")])
        }
        if rules.skipExisting { return }
        if rules.onlyOlder, sourceType == .typeRegular, targetType == .typeRegular {
            func mtime(_ path: String) -> Double {
                (((try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0).rounded(.down)
            }
            if mtime(target) > mtime(source) { return }
        }
        var found: [String: Delivered] = [:]
        try note(source, relative, into: &found)
        #if os(Windows)
        // MoveFileExW odkaz na priečinok neprepíše; RemoveDirectoryW zmaže len samotný odkaz, nie obsah cieľa.
        if folderLink { _ = WindowsFiles.removeEmptyDirectory(target) }
        #endif
        try Staging.replace(source, target)
        for (key, value) in found { log.items[key] = value }
    }

    /// Premenovanie, ktoré cieľ nahradí naraz. Cez hranicu disku (pripojený priečinok v cieli) sa najprv
    /// skopíruje vedľa cieľa a premenuje až kópia.
    static func replace(_ source: String, _ target: String) throws {
        if moveOver(source, target) { return }
        let temporary = ((target as NSString).deletingLastPathComponent as NSString)
            .appendingPathComponent(".rsc-mv-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(atPath: temporary) }
        try FileManager.default.moveItem(atPath: source, toPath: temporary)
        guard moveOver(temporary, target) else {
            throw NSError(domain: "RsyncCommander", code: 3, userInfo: [NSLocalizedDescriptionKey:
                L("Súbor sa nepodarilo uložiť: \(target)")])
        }
    }

    private static func moveOver(_ source: String, _ target: String) -> Bool {
        #if os(Windows)
        return WindowsFiles.replace(source, with: target)
        #else
        return rename(source, target) == 0
        #endif
    }
}
