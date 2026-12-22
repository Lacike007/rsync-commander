#if canImport(AppKit)
import AppKit

/// Disky (a ikony obľúbených mimo systémového disku) pre ponuku priečinkov a diskov. Zisťujú sa mimo hlavného vlákna:
/// ponuka čaká najviac chvíľu a inak ukáže posledný známy údaj, mŕtvy disk ju tak nezastaví.
/// To isté robí DiskList v linux/rsync_commander.py.
final class VolumeList {
    struct Volume {
        var path: String
        var name: String
        /// Dá sa vysunúť (všetko okrem systémového a vstavaných diskov).
        var external: Bool
        var icon: NSImage?
    }

    static let shared = VolumeList()

    // Pre testy sa dajú nahradiť (napodobnenie pomalého disku).
    var list: () -> [URL] = {
        FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
    }
    var query: (URL) -> Volume = VolumeList.read
    var mounted: () -> [String] = { NetworkVolumes.mounts().map(\.point) }
    /// Zariadenie na mieste prípojného bodu (tabuľka systému): iný disk na tej istej ceste nezdedí cudzie údaje.
    var device: (String) -> String = { point in NetworkVolumes.mounts().last { $0.point == point }?.source ?? "" }

    /// Ako dlho čaká ponuka a ako dlho zisťovanie na všetky disky spolu.
    var wait = 0.4
    var answer = 0.25

    private let lock = NSLock()
    private var volumes: [Volume]?
    private var scanning: DispatchGroup?
    /// Otázky, ktoré ešte bežia (najviac jedna na disk či cestu), a posledné odpovede.
    private var asking: [String: DispatchGroup] = [:]
    private var known: [String: Any] = [:]

    private static func read(_ url: URL) -> Volume {
        let keys: Set<URLResourceKey> = [.volumeNameKey, .volumeIsEjectableKey, .volumeIsRemovableKey,
                                         .volumeIsLocalKey, .volumeIsInternalKey]
        let values = try? url.resourceValues(forKeys: keys)
        let external = values?.volumeIsEjectable == true || values?.volumeIsRemovable == true
            || values?.volumeIsLocal == false || values?.volumeIsInternal == false
        return Volume(path: url.path, name: values?.volumeName ?? url.lastPathComponent, external: external,
                      icon: NSWorkspace.shared.icon(forFile: url.path))
    }

    private func ask(_ key: String, _ work: @escaping () -> Any?) -> DispatchGroup {
        lock.lock()
        defer { lock.unlock() }
        if let running = asking[key] { return running }
        let group = DispatchGroup()
        asking[key] = group
        group.enter()
        // Vlastné vlákno: zaseknuté otázky nesmú vyčerpať spoločnú frontu.
        Thread.detachNewThread { [self] in
            let value = work()
            lock.withLock {
                if let value { known[key] = value }
                asking[key] = nil
            }
            group.leave()
        }
        return group
    }

    /// (posledný známy zoznam alebo nil, ak ešte žiadne zisťovanie nedobehlo).
    func forMenu() -> [Volume]? {
        lock.lock()
        let done: DispatchGroup
        if let running = scanning {
            done = running
        } else {
            done = DispatchGroup()
            scanning = done
            done.enter()
            Thread.detachNewThread { [self] in
                let asked = list().map { url -> (URL, String, DispatchGroup) in
                    let key = "v:" + url.path + "\n" + device(url.path)
                    return (url, key, ask(key) { self.query(url) })
                }
                let deadline = DispatchTime.now() + answer
                asked.forEach { _ = $0.2.wait(timeout: deadline) }
                lock.withLock {
                    // Kým disk neodpovedal, nevie sa, či sa dá vysunúť: bez ⏏.
                    volumes = asked.map { url, key, _ in
                        known[key] as? Volume ?? Volume(path: url.path, name: url.lastPathComponent, external: false, icon: nil)
                    }
                    scanning = nil
                }
                done.leave()
            }
        }
        lock.unlock()
        _ = done.wait(timeout: .now() + wait)
        return lock.withLock { volumes }
    }

    /// Ikona položky mimo systémového disku; disk, ktorý neodpovie do `limit`, dá poslednú známu alebo nič.
    func icon(_ path: String, limit: Double = 0.15) -> NSImage? {
        let group = ask("i:" + path) { () -> Any? in
            guard FileManager.default.fileExists(atPath: path) else { return NSNull() }
            return NSWorkspace.shared.icon(forFile: path)
        }
        _ = group.wait(timeout: .now() + limit)
        return lock.withLock { known["i:" + path] as? NSImage }
    }

    /// Je disk z ponuky ešte pripojený? Tabuľka systému, na disk sa nesiaha.
    func isPresent(_ path: String) -> Bool { mounted().contains(path) }

    func forget() {
        lock.withLock {
            volumes = nil
            known = [:]
        }
    }
}
#endif
