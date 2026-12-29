import Foundation

/// rsync na druhej strane spojenia. Náš rsync mu posiela časť volieb (`-s`, `--info=NAME`, `-X`), ktoré openrsync
/// (každý Mac bez Homebrew) a staré verzie nepoznajú a prenos by skončil na „invalid option“. Preto sa server raz
/// opýta na verziu. Drží sa len zistený starší server; čo sa nedá zistiť, sa berie ako bežný – neznámemu `-s` sa
/// nikdy neuberie, takže v najhoršom prípade server voľbu odmietne a nič sa nevykoná.
struct ServerRsync: Equatable {
    let version: String

    var isOpenrsync: Bool { version.hasPrefix("openrsync") }

    private func atLeast(_ minimum: String) -> Bool {
        !isOpenrsync && version.compare(minimum, options: .numeric) != .orderedAscending
    }
    var protectsNames: Bool { atLeast("3.0") }
    var takesInfo: Bool { atLeast("3.1") }
    var takesXattrs: Bool { atLeast("3.0") }

    static var moveXattrsMessage: String {
        L("Server neprijíma rozšírené atribúty, takže presunom (so zmazaním zdroja) by sa stratili. Prenos sa nespustil – vypnite rozšírené atribúty alebo súbory najprv skopírujte.")
    }

    static var versionsMessage: String {
        L("Na serveri beží openrsync (napríklad iný Mac): pri uchovávaní starších verzií by súbory zmazal bez uloženia. Prenos sa nespustil. Vypnite verzie alebo na serveri použite GNU rsync.")
    }

    static var deleteExcludedMessage: String {
        L("Voľba „\("--delete-excluded")“ sa s openrsync na serveri nedá použiť.")
    }

    /// Server → server, keď je rsync na zdrojovom serveri starý alebo openrsync. `destinationKnown`: cieľový server
    /// na otázku o verzii odpovedal; bez odpovede môže byť aj na ňom openrsync, ktorý verzie neuloží a skončí úspechom.
    static func pairProblem(_ options: JobOptions, source: RsyncTool, destinationKnown: Bool) -> String? {
        guard !source.isModern, options.mode != .verify else { return nil }
        // Atribúty rsync na A nevie, alebo (openrsync) sa nedá zaručiť, že ich cieľ prijme.
        if options.xattrs, options.mode == .move, !options.dryRun, source.xattrOption != "-X" { return moveXattrsMessage }
        guard !destinationKnown else { return nil }
        if options.backupDir.map(JobOptions.isSafeBackupDir) == true || RsyncCommand.usesBackup(options.extraArgs) {
            return versionsMessage
        }
        if RsyncCommand.extraOptions(options.extraArgs).contains(where: { $0.long == "--delete-excluded" }) { return deleteExcludedMessage }
        return nil
    }

    // MARK: - Zisťovanie

    private static let lock = NSLock()
    /// `value == nil`: server je dosť nový.
    private static var cache: [String: (date: Date, value: ServerRsync?)] = [:]

    /// Príkaz pre verziu: ten istý rsync, aký použije prenos (`--rsync-path`). nil = pripojenie si určil používateľ
    /// (`-e`, `--port`), naše ssh by sa pýtalo niekoho iného.
    private static func command(_ extraArgs: String) -> String? {
        let words = TransferGuard.connectionArguments(extraArgs)
        var program = "rsync", index = 0
        while index < words.count {
            let word = words[index]
            if word == "--rsync-path", index + 1 < words.count { program = words[index + 1]; index += 2; continue }
            if word.hasPrefix("--rsync-path=") { program = String(word.dropFirst(13)); index += 1; continue }
            return nil
        }
        return program + " --version"
    }

    private static func key(_ host: String, _ command: String) -> String {
        "\(host)\u{0}\(SSH.port(for: host) ?? 22)\u{0}\(command)"
    }

    private static func cached(_ key: String) -> (date: Date, value: ServerRsync?)? {
        lock.lock(); defer { lock.unlock() }
        return cache[key].flatMap { Date().timeIntervalSince($0.date) < 600 ? $0 : nil }
    }

    /// Server z ciest (bez démonov rsync); nil = nič vzdialené cez ssh.
    private static func host(of paths: [String]) -> String? {
        paths.compactMap { RemoteLocation($0)?.host }.first
    }

    /// Treba sa servera ešte opýtať (spojenie, ktoré nesmie bežať na hlavnom vlákne)?
    static func needsProbe(_ client: RsyncTool, paths: [String], extraArgs: String) -> Bool {
        guard client.isModern, let host = host(of: paths), let command = command(extraArgs) else { return false }
        return cached(key(host, command)) == nil
    }

    /// Dá sa servera vôbec opýtať (pripojenie si neurčil používateľ)?
    static func canAsk(extraArgs: String) -> Bool { command(extraArgs) != nil }

    /// Server na otázku o verzii odpovedal (`probe` vracia nil aj pre nový server, aj keď sa nič nezistilo).
    static func isKnown(host: String, extraArgs: String) -> Bool {
        command(extraArgs).map { cached(key(host, $0)) != nil } ?? false
    }

    /// Nástroj doplnený o to, čo vie server z `paths`. Môže sa pripájať: nevolať na hlavnom vlákne, kým `needsProbe`.
    static func tool(_ client: RsyncTool, paths: [String], extraArgs: String) -> RsyncTool {
        var tool = client
        if client.isModern, let host = host(of: paths) { tool.server = probe(host: host, extraArgs: extraArgs) }
        return tool
    }

    /// Verzia rsyncu na serveri, len keď je starší než bežný.
    static func probe(host: String, extraArgs: String) -> ServerRsync? {
        guard SSH.isValidHost(host), let command = command(extraArgs) else { return nil }
        let key = key(host, command)
        if let known = cached(key) { return known.value }
        let output = RemotePair.execute(tool: SSHCopy.sshTool, arguments: SSH.options(for: host) + ["-T", "--", host, command],
                                        environment: SSH.environment(host: host), timeout: 300)
        guard output.status == 0 else { return nil }
        let parsed = RsyncTool.parseVersion(output.out)
        guard parsed.version != "?" else { return nil }
        let server = ServerRsync(version: parsed.version)
        let value = server.takesInfo ? nil : server
        lock.lock(); cache[key] = (Date(), value); lock.unlock()
        return value
    }
}
