#if canImport(AppKit)
import Foundation

/// Otázky na cesty mimo systémového disku (USB, sieťové a iné pripojené disky) mimo hlavného vlákna: zaseknutý disk
/// tak pri otvorení priečinka nezastaví okno.
enum PathProbe {
    /// Ako dlho sa na odpoveď čaká v hlavnom vlákne (bežný disk odpovie hneď a všetko je ako doteraz).
    static var wait: TimeInterval = 0.4
    // Pre testy sa dajú nahradiť.
    static var mounts: () -> [NetworkVolumes.Mount] = { NetworkVolumes.mounts() }
    static var beforeAnswer: ((String) -> Void)?

    /// Cesta bez „.“, „..“ a zdvojených lomiek, len podľa reťazca.
    static func clean(_ path: String) -> String {
        var parts: [Substring] = []
        for part in path.split(separator: "/") where part != "." {
            if part == ".." { _ = parts.popLast() } else { parts.append(part) }
        }
        return "/" + parts.joined(separator: "/")
    }

    /// Leží cesta (aj cez odkazy) inde než na systémovom disku? Na taký disk sa pritom nesiaha: odkazy sa čítajú
    /// len na systémovom disku.
    static func isOutside(_ path: String, mounts list: [NetworkVolumes.Mount]? = nil) -> Bool {
        outsideRoot(path, mounts: list) != nil
    }

    /// Prípojný bod disku mimo systémového, na ktorom cesta (aj cez odkazy) leží; nil = systémový disk.
    /// `parentInside`: o priečinku položky sa už vie, že je na systémovom disku – skúma sa len ona sama.
    static func outsideRoot(_ path: String, mounts list: [NetworkVolumes.Mount]? = nil, parentInside: Bool = false) -> String? {
        let list = list ?? mounts()
        func outside(_ item: String) -> String? {
            var best: NetworkVolumes.Mount?
            for mount in list where NetworkVolumes.contains(mount.point.lowercased(), item.lowercased()) {
                if best == nil || mount.point.count >= best!.point.count { best = mount }
            }
            guard let best, best.point != "/", best.point != "/System/Volumes/Data" else { return nil }
            return best.point
        }
        if parentInside, (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) == nil { return outside(path) }
        var parts = path.split(separator: "/").map(String.init)
        var current = ""
        var hops = 0
        while !parts.isEmpty {
            let part = parts.removeFirst()
            if part == "." { continue }
            if part == ".." { current = (current as NSString).deletingLastPathComponent; if current == "/" { current = "" }; continue }
            let next = current + "/" + part
            if let root = outside(next) { return root }
            if hops < 40, let target = try? FileManager.default.destinationOfSymbolicLink(atPath: next) {
                hops += 1
                let targetParts = target.split(separator: "/").map(String.init)
                if target.hasPrefix("/") { current = "" }
                parts.insert(contentsOf: targetParts, at: 0)
                continue
            }
            current = next
        }
        return nil
    }

    private final class Question {
        let done = DispatchSemaphore(value: 0)
        let lock = NSLock()
        var answer: Any?
        var late: ((Any) -> Void)?
    }

    /// Spýta sa vo vlastnom vlákne a počká najviac `wait`. Keď odpoveď nestihne, vráti nil a `late` ju dostane
    /// neskôr v hlavnom vlákne.
    static func ask<T>(_ path: String, _ work: @escaping () -> T, late: ((T) -> Void)? = nil) -> T? {
        let question = Question()
        Thread.detachNewThread {
            beforeAnswer?(path)
            let value = work()
            question.lock.lock()
            question.answer = value
            let handler = question.late
            question.lock.unlock()
            question.done.signal()
            if let handler { DispatchQueue.main.async { handler(value) } }
        }
        _ = question.done.wait(timeout: .now() + wait)
        question.lock.lock()
        defer { question.lock.unlock() }
        if let answer = question.answer as? T { return answer }
        if let late { question.late = { if let value = $0 as? T { late(value) } } }
        return nil
    }
}
#endif
