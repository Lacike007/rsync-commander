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

    /// Voľné bajty z výstupu `df -Pk` (GNU, BusyBox, macOS/BSD). Pozerá sa od konca, aby nevadil úvodný text servera;
    /// stĺpce sa hľadajú ako tri čísla a percentá, takže názov zariadenia ani pripojný bod nemusia byť bez medzier.
    static func parse(_ output: String) -> Int64? {
        for raw in output.split(whereSeparator: { $0 == "\n" || $0 == "\r" }).reversed() {
            let line = String(raw)
            let range = NSRange(line.startIndex..., in: line)
            guard let match = lineRegex.firstMatch(in: line, range: range),
                  let available = Range(match.range(at: 4), in: line), let kb = Int64(line[available]) else { continue }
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
        state.task = SSH.run(host: location.host, command: command(for: location.path)) { status, output in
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
        guard options.mode == .copy || options.mode == .move, !options.dryRun,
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
                total += ((try? fm.attributesOfItem(atPath: path)[.size]) as? NSNumber)?.int64Value ?? 0
                continue
            }
            let walker = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: [.fileSizeKey])
            while let url = walker?.nextObject() as? URL {
                if Date() > deadline { return nil }
                total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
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
