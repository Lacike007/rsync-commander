// FAT32 neuloží súbor nad 4 GB. rsync to zistí až po zapísaní 4 GB: skončí chybou, v cieli nechá odseknutý súbor pod
// jeho menom a ďalšie súbory už neprenesie. Preto sa také súbory zistia pred prenosom skúšobným behom (s filtrami úlohy,
// aj zo zdroja na serveri) a buď sa nič nespustí, alebo sa prenesie všetko ostatné.
import Foundation

enum FAT32Limit {
    static let largest: Int64 = 4_294_967_295
    static let skipOption = "--max-size=\(largest)"
    private static let mark = "RSCBIG "

    /// Netýka sa overenia, prenosu cez tar a cieľa na serveri.
    static func applies(_ o: JobOptions) -> Bool {
        o.mode != .verify && o.viaSSH != true && o.viaMac != true && RemoteLocation(o.destination) == nil
            && !RsyncCommand.isRemote(o.destination) && DiskBackup.isFAT32(RsyncCommand.normalizedDestination(o.destination))
    }

    /// Argumenty overenia tej istej úlohy upravené na výpis súborov, ktoré by sa preniesli a sú priveľké.
    static func listingArguments(_ verify: [String]) -> [String] {
        let end = verify.firstIndex(of: "--") ?? verify.endIndex
        let out = verify[..<end].filter { !["--checksum", "-c", "--itemize-changes", "--progress", "--stats", "--delete"].contains($0) }
        return out + ["--min-size=\(largest + 1)", "--out-format=\(mark)%i %n"] + verify[end...]
    }

    /// Overenie tieto voľby nedostáva, ale súbor, ktorý sa kvôli nim neprenáša, neprekáža.
    static func skipping(_ o: JobOptions) -> [String] {
        let extra = RsyncCommand.splitArguments(o.extraArgs)
        var list: [String] = []
        if o.ignoreExisting == true || extra.contains("--ignore-existing") { list.append("--ignore-existing") }
        // „-u“ aj v zhluku krátkych volieb („-au“): presne to, čo overenie z voľby navyše vypustí.
        if o.updateOnly == true || extra.contains("--update")
            || extra.contains(where: { $0.hasPrefix("-") && !$0.hasPrefix("--") && RsyncCommand.removing(long: [], short: ["u"], from: [$0]) != [$0] }) {
            list.append("--update")
        }
        return list
    }

    static func names(fromListing output: String) -> [String] {
        output.split(separator: "\n").compactMap { line in
            guard line.hasPrefix(mark) else { return nil }
            let parts = line.dropFirst(mark.count).split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            // Druhý znak %i je druh položky: len súbory (priečinky --min-size neobmedzuje).
            guard parts.count == 2, parts[0].dropFirst().first == "f" else { return nil }
            return RsyncCommand.decodeOutput(Data(parts[1].utf8))
        }
    }

    /// Priveľké súbory, ktoré by úloha prenášala. Volá sa mimo hlavného vlákna.
    static func tooBig(_ o: JobOptions, tool: RsyncTool, run: FolderCompare.Run) -> [String] {
        guard applies(o) else { return [] }
        var args = listingArguments(RsyncCommand.arguments(phase: .verify, options: o, tool: tool))
        args.insert(contentsOf: skipping(o), at: args.firstIndex(of: "--") ?? args.endIndex)
        let host = o.sources.compactMap { RemoteLocation($0)?.host }.first
        // Pri chybe (nečitateľný priečinok) platí to, čo sa vypísať dalo; samotný prenos chybu ohlási.
        return names(fromListing: FolderCompare.rsync(args, host: host, tool: tool, run: run).1)
    }

    static func sample(_ names: [String], _ limit: Int = 3) -> String {
        names.prefix(limit).joined(separator: ", ") + (names.count > limit ? " (+\(names.count - limit))" : "")
    }

    static func refusedMessage(_ names: [String]) -> String {
        L("FAT32 neuloží súbory nad 4 GB: \(sample(names)) – nič sa neprenieslo. Vynechajte ich, alebo použite disk exFAT.")
    }

    static func skippedMessage(_ names: [String]) -> String {
        L("Ostatné je prenesené, ale FAT32 neuloží súbory nad 4 GB, preto chýbajú: \(sample(names))")
    }

    /// Súbor narástol počas prenosu alebo ho kontrola nezachytila.
    static var failedMessage: String {
        L("Súbor je väčší ako 4 GB a FAT32 ho neuloží. V cieli mohol ostať neúplný súbor. Použite disk exFAT.")
    }

    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } }
        expect(listingArguments(["-a", "--checksum", "--dry-run", "--itemize-changes", "--delete", "--", "--delete", "d/"])
               == ["-a", "--dry-run", "--min-size=4294967296", "--out-format=RSCBIG %i %n", "--", "--delete", "d/"], "argumenty")
        expect(names(fromListing: "RSCBIG >f+++++++++ a b.bin\nRSCBIG cd+++++++++ d/\nsent 1 bytes\nRSCBIG >f+++++++++ \\#304\\#215.mkv\n")
               == ["a b.bin", "č.mkv"], "výpis")
        expect(sample(["a", "b", "c", "d"]) == "a, b, c (+1)", "ukážka mien")
        let mounts = "22 1 8:1 / / rw - ext4 /dev/sda1 rw\n30 22 8:17 / /media/u/MOJ\\040KLUC rw - vfat /dev/sdb1 rw\n31 22 8:33 / /media/u/x rw - exfat /dev/sdc1 rw\n"
        expect(DiskBackup.isVFAT("/media/u/MOJ KLUC/a", mountinfo: mounts) && !DiskBackup.isVFAT("/media/u/x", mountinfo: mounts)
               && !DiskBackup.isVFAT("/media/u/MOJ KLUC2", mountinfo: mounts), "mountinfo")
        return failures
    }
}
