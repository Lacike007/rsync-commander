import Foundation

/// Voľné miesto na serveri (`df -Pk` cez ssh): pätička panela so serverom a upozornenie pred nahrávaním, keď sa
/// prenášané položky na server nezmestia. `df` je len približné (kvóty, zdieľané disky), preto sa ním prenos nikdy nezakáže.
enum RemoteFree {
    /// Najdlhšie, ako dlho sa na odpoveď servera čaká; potom sa voľné miesto jednoducho neukáže.
    static let timeout: TimeInterval = 5
    /// Ako dlho platí zistená hodnota pre ten istý server a priečinok.
    static let cacheSeconds: TimeInterval = 30

    /// Príkaz pre shell na serveri. Cesta ide ako jediný argument v úvodzovkách (aj s medzerami, `$()` či novým riadkom).
    static func command(for path: String) -> String {
        "df -Pk -- " + SSH.quote(SSHCopy.remotePath(path)) + " 2>/dev/null"
    }

    /// Súčet veľkostí zo servera, z archívu či z riedkych a poškodených súborov: namiesto pretečenia (a pádu appky)
    /// ostane na hranici Int64.
    static func addSizes(_ a: Int64, _ b: Int64) -> Int64 {
        let (sum, overflow) = a.addingReportingOverflow(b)
        if !overflow { return sum }
        return b > 0 ? Int64.max : Int64.min
    }

    /// Kilobajty z `du` servera na bajty; záporné a nezmyselne veľké číslo = neznáme.
    static func bytes(kilobytes: Int64) -> Int64? {
        let (bytes, overflow) = kilobytes.multipliedReportingOverflow(by: 1024)
        return overflow || kilobytes < 0 ? nil : bytes
    }

    /// Voľné bajty z výstupu `df -Pk` (GNU, BusyBox, macOS/BSD). Pozerá sa od konca, aby nevadil úvodný text servera;
    /// stĺpce sa hľadajú ako tri čísla a percentá, takže názov zariadenia ani pripojný bod nemusia byť bez medzier.
    static func parse(_ output: String) -> Int64? {
        for raw in output.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).reversed() {
            let line = String(raw)
            let range = NSRange(line.startIndex..., in: line)
            guard let match = lineRegex.firstMatch(in: line, range: range),
                  let total = Range(match.range(at: 2), in: line), let totalKB = Int64(line[total]),
                  let available = Range(match.range(at: 4), in: line), let kb = Int64(line[available]) else { continue }
            // Pseudo-zväzok (autofs `map auto_home 0 0 0 100%`) nemá veľkosť: voľné miesto je neznáme, nie 0.
            if totalKB == 0 { return nil }
            let bytes = kb.multipliedReportingOverflow(by: 1024)
            return bytes.overflow ? nil : bytes.partialValue
        }
        return nil
    }

    private static let lineRegex = try! NSRegularExpression(
        pattern: #"^\s*(\S.*?)\s+(\d+)\s+(\d+)\s+(\d+)\s+(?:\d+%|-)\s+\S.*$"#)

    /// Rozhodnutie pre upozornenie: len keď je voľné miesto známe a prenášané položky sú väčšie.
    static func isShort(needed: Int64, free: Int64?) -> Bool {
        guard let free, needed > 0 else { return false }
        return needed > free
    }

    /// Voľné miesto lokálneho zväzku z viacerých zdrojov: „dôležité použitie“ vracia na externých a sieťových
    /// zväzkoch (exFAT, FAT, SMB, AFP) často nil alebo 0, preto sa berie prvá kladná hodnota v poradí
    /// important → available → statfs. 0 sa ukáže len keď ho potvrdí statfs (zväzok je naozaj plný); inak nil.
    static func pickLocal(important: Int64?, available: Int64?, statfs: Int64?) -> Int64? {
        for value in [important, available, statfs] { if let value, value > 0 { return value } }
        return statfs == 0 ? 0 : nil
    }

    /// Voľné bajty podľa `statfs`: nil pre zväzok bez veľkosti (`blocks == 0`, napr. autofs či sieťový zväzok bez hlásenia),
    /// pri nezmyselných hodnotách (voľných blokov viac než všetkých) a pri pretečení. Skutočne plný zväzok (blocks > 0) dá 0.
    static func statfsBytes(blocks: UInt64, available: UInt64, blockSize: UInt64) -> Int64? {
        guard blocks > 0, available <= blocks else { return nil }
        let (bytes, overflow) = available.multipliedReportingOverflow(by: blockSize)
        guard !overflow, bytes <= UInt64(Int64.max) else { return nil }
        return Int64(bytes)
    }

    /// Najväčšie z `statfs` a „dôležitého použitia“ (APFS uvoľní purgovateľné miesto – snímky, cache iCloudu – na požiadanie,
    /// `f_bavail` ho nepočíta): pre tvrdé odmietnutia. Neznáme ostáva nil, skutočne plný zväzok (statfs 0 pri známej veľkosti) 0.
    static func largestFree(important: Int64?, statfs: Int64?) -> Int64? {
        let best = [important, statfs].compactMap { $0 }.filter { $0 > 0 }.max()
        return best ?? (statfs == 0 ? 0 : nil)
    }

    #if canImport(Darwin)
    /// Voľné miesto pre rozhodnutia o odmietnutí (blokuje – mimo hlavného vlákna).
    static func usableFree(at path: String) -> Int64? {
        let important = (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
        return largestFree(important: important, statfs: localFree(at: path))
    }

    /// Voľné miesto zväzku, na ktorom leží `path` (blokuje – volať mimo hlavného vlákna); nil = neznáme.
    static func localFree(at path: String) -> Int64? {
        var info = statfs()
        guard statfs(path, &info) == 0 else { return nil }
        return statfsBytes(blocks: UInt64(info.f_blocks), available: UInt64(info.f_bavail), blockSize: UInt64(info.f_bsize))
    }
    #endif

    // MARK: - Zisťovanie (hlavné vlákno)

    private static var cache: [String: (when: Date, bytes: Int64?)] = [:]

    private static func key(_ location: RemoteLocation) -> String { location.host + "\n" + location.path }

    /// Po prenose alebo obnovení sa údaj zistí znova.
    static func invalidate(_ location: RemoteLocation) { cache[key(location)] = nil }

    /// Zistí voľné miesto na pozadí; `completion` príde na hlavnom vlákne, s nil pri chybe, čase či neznámom výstupe.
    static func fetch(_ location: RemoteLocation, force: Bool = false, completion: @escaping (Int64?) -> Void) {
        let id = key(location)
        if !force, let hit = cache[id], Date().timeIntervalSince(hit.when) < cacheSeconds {
            completion(hit.bytes)
            return
        }
        final class State { var done = false; var task: SSH.Task? }
        let state = State()
        func finish(_ bytes: Int64?) {
            guard !state.done else { return }
            state.done = true
            cache[id] = (Date(), bytes)
            completion(bytes)
        }
        state.task = SSH.run(host: location.host, command: command(for: location.path), noPrompt: true) { status, output in
            finish(status == 0 ? parse(output) : nil)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) {
            guard !state.done else { return }
            state.task?.cancel()
            finish(nil)
        }
    }

    // MARK: - Upozornenie pred nahrávaním

    /// Cieľ na serveri, ak ide o nahrávanie z tohto počítača (kopírovanie alebo presun, nie skúška nanečisto).
    static func uploadTarget(_ options: JobOptions) -> RemoteLocation? {
        // Odhad (veľkosť celého zdroja) nedáva zmysel, keď sa prenáša len časť: zoznam súborov, preskakovanie existujúcich.
        guard options.mode == .copy || options.mode == .move, !options.dryRun,
              options.filesFromPath == nil, options.ignoreExisting != true, options.updateOnly != true,
              let target = RemoteLocation(options.destination), !options.sources.isEmpty,
              options.sources.allSatisfy({ !RsyncCommand.isRemote($0) }) else { return nil }
        return target
    }

    /// Veľkosť lokálnych položiek, alebo nil, keď sa ich spočítanie nestihlo v limite.
    static func localSize(_ paths: [String], limit: TimeInterval = 10) -> Int64? {
        let deadline = Date().addingTimeInterval(limit)
        let fm = FileManager.default
        var total: Int64 = 0
        for path in paths {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: path, isDirectory: &isDir) else { continue }
            if !isDir.boolValue {
                total = addSizes(total, ((try? fm.attributesOfItem(atPath: path)[.size]) as? NSNumber)?.int64Value ?? 0)
                continue
            }
            let walker = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.fileSizeKey])
            while let url = walker?.nextObject() as? URL {
                if Date() > deadline { return nil }
                total = addSizes(total, Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0))
            }
        }
        return total
    }

    /// Zistí veľkosť položiek a voľné miesto na serveri; `completion(potrebné, voľné)` príde na hlavnom vlákne
    /// len keď sa miesto zdá nedostatočné, inak sa nevolá.
    static func checkUpload(_ options: JobOptions, short: @escaping (_ needed: Int64, _ free: Int64) -> Void,
                            otherwise: @escaping () -> Void) {
        guard let target = uploadTarget(options) else { otherwise(); return }
        let sources = options.sources
        DispatchQueue.global(qos: .userInitiated).async {
            let size = localSize(sources)
            DispatchQueue.main.async {
                guard let size, size > 0 else { otherwise(); return }
                fetch(target, force: true) { free in
                    if let free, isShort(needed: size, free: free) { short(size, free) } else { otherwise() }
                }
            }
        }
    }
}
