import Foundation

/// Číta výstup programu po kúskoch a odovzdáva ho hlavnému vláknu v poradí. Po návrate z `finish()` je vo fronte hlavného
/// vlákna celý výstup: čo sa tam zaradí potom (vyhodnotenie výsledku), vidí všetko.
///
/// Prečo zámok: čítanie a koniec programu oznamujú rôzne vlákna. Bez neho mohol byť posledný kúsok už prečítaný z rúry, ale
/// ešte nezaradený, keď sa výsledok vyhodnotil – rozdiel nájdený overením by sa stratil a ohlásila by sa zhoda.
final class OrderedPipe: @unchecked Sendable {
    /// Len samotest: pauza medzi prečítaním a zaradením, aby sa poradie vláken dalo vyskúšať spoľahlivo.
    nonisolated(unsafe) static var testDelay: TimeInterval = 0

    private let handle: FileHandle
    private let deliver: (Data) -> Void
    private let lock = NSLock()

    init(_ handle: FileHandle, deliver: @escaping (Data) -> Void) {
        self.handle = handle
        self.deliver = deliver
    }

    func start() {
        handle.readabilityHandler = { [self] handle in
            lock.lock()
            defer { lock.unlock() }
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            if Self.testDelay > 0 { Thread.sleep(forTimeInterval: Self.testDelay) }
            pass(data)
        }
    }

    /// Po skončení programu: počká na rozčítaný kúsok, dočíta zvyšok a zaradí ho.
    func finish() {
        handle.readabilityHandler = nil
        lock.lock()
        defer { lock.unlock() }
        if let rest = try? handle.readToEnd(), !rest.isEmpty { pass(rest) }
    }

    private func pass(_ data: Data) {
        DispatchQueue.main.async { [deliver] in deliver(data) }
    }
}
