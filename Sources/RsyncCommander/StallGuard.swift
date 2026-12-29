import Foundation

/// Stráž zaseknutého prenosu. Mazací prechod presunu (`--remove-source-files`) zo servera s openrsyncom od Applu sa vie
/// navzájom zablokovať a `--timeout` rsyncu vtedy nepomôže. Rozhodovanie je čisté (dá sa skúšať bez procesov);
/// meranie procesov je nižšie, len pre macOS (inde sa stráž nespúšťa).
struct StallGuard {
    /// Ako dlho musí byť ticho bez prerušenia.
    let limit: TimeInterval
    /// Ako často sa meria.
    let interval: TimeInterval
    private(set) var quiet: TimeInterval = 0

    /// Čas CPU na sekundu, pod ktorým je to len „nič“: nečinný rsync a ssh so správami keepalive (raz za desiatky
    /// sekúnd, zlomok milisekundy) sú hlboko pod 1 ms/s; šifrovanie už pri stovkách kB/s je nad tým.
    static let idleCPUPerSecond = 0.001

    init(limit: TimeInterval) {
        self.limit = limit
        interval = max(0.5, min(30, limit / 10))
    }

    /// Jedno meranie za posledných `elapsed` sekúnd; vráti true, keď je prenos zaseknutý.
    /// - waiting: pozastavený prenos alebo otázka na heslo – to sa nepočíta.
    /// Príliš dlhá medzera medzi meraniami znamená spánok Macu (alebo zastavenú appku): počíta sa odznova.
    mutating func add(elapsed: TimeInterval, output: Bool, cpu: Double, written: UInt64, waiting: Bool) -> Bool {
        if waiting || output || written > 0 || elapsed > max(3 * interval, interval + 5)
            || cpu > elapsed * Self.idleCPUPerSecond {
            quiet = 0
        } else {
            quiet += max(0, elapsed)
        }
        return quiet >= limit
    }

    /// Limit v sekundách: 10 minút; skryté nastavenie `stallLimit` (napr. `-stallLimit 5`) je len na skúšanie.
    static var configuredLimit: TimeInterval {
        let own = UserDefaults.standard.double(forKey: "stallLimit")
        return own > 0 ? own : 600
    }

    /// Po akom tichu sa beh bez obsluhy sám zastaví. Server, ktorý dlho potichu ráta kontrolné súčty, vyzerá odtiaľto
    /// rovnako ako zaseknutý, preto oveľa neskôr než upozornenie v okne.
    static var configuredKillLimit: TimeInterval {
        let own = UserDefaults.standard.double(forKey: "stallLimit")
        return own > 0 ? own : 7200
    }
}

#if os(macOS)
import Darwin

/// Procesy prenosu: čo spotrebovali a či niektorý z nich čaká na heslo.
enum StallSample {
    struct Usage { var cpu: Double; var written: UInt64 }

    private static let secondsPerTick: Double = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(base.numer) / Double(base.denom) / 1_000_000_000
    }()

    /// `pid` a všetci potomkovia (bez spúšťania pgrep).
    static func tree(_ pid: pid_t, depth: Int = 0) -> [pid_t] {
        var children = [pid_t](repeating: 0, count: 256)
        guard depth < 6, proc_listchildpids(pid, &children, Int32(children.count * MemoryLayout<pid_t>.size)) > 0 else { return [pid] }
        return [pid] + children.filter { $0 > 0 }.flatMap { tree($0, depth: depth + 1) }
    }

    static func usage(_ pid: pid_t) -> Usage? {
        var info = rusage_info_v4()
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) }
        }
        guard result == 0 else { return nil }
        // Zápisy: na disk aj logické (sieťový disk v cieli sa do fyzických nezaráta).
        return Usage(cpu: Double(info.ri_user_time &+ info.ri_system_time) * secondsPerTick,
                     written: info.ri_diskio_byteswritten &+ info.ri_logical_writes)
    }

    /// ssh so zdieľaným spojením (ControlMaster) odovzdá svoje vstupy hlavnému procesu, ktorý nie je naším potomkom
    /// a šifruje za neho: bez neho by prenos vyzeral ako nečinný. Číslo procesu povie `ssh -O check`.
    /// Ten istý proces môže slúžiť aj iným prenosom na ten istý server – vtedy stráž radšej mlčí.
    static func master(host: String) -> pid_t? {
        let arguments = SSH.options(for: host) + ["-O", "check", "--", host]
        guard let result = BoundedProcess.run(path: SSHCopy.sshTool, arguments: arguments, timeout: 5) else { return nil }
        let text = String(decoding: result.err + result.out, as: UTF8.self)
        guard let start = text.range(of: "(pid=") else { return nil }
        return pid_t(text[start.upperBound...].prefix { $0.isNumber })
    }

    /// Beží pre ssh otázka na heslo či potvrdenie (appka s `--askpass` alebo vlastný program rscc)?
    static func isAskingPassword(_ pid: pid_t) -> Bool {
        let arguments = arguments(of: pid).prefix(3)
        if arguments.dropFirst().first == "--askpass" { return true }
        guard let own = ProcessInfo.processInfo.environment["RSCC_ASKPASS"], !own.isEmpty else { return false }
        return arguments.prefix(2).contains(own)
    }

    private static func arguments(of pid: pid_t) -> [String] {
        var name: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&name, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&name, 3, &bytes, &size, nil, 0) == 0, size > 4 else { return [] }
        let count = bytes.withUnsafeBytes { Int($0.loadUnaligned(as: Int32.self)) }
        // Za počtom je cesta programu a výplň nulami, potom argumenty (a prostredie, ktoré sa neberie).
        var rest = bytes[4..<size].drop { $0 != 0 }.drop { $0 == 0 }
        var result: [String] = []
        while result.count < min(count, 8), !rest.isEmpty {
            result.append(String(decoding: rest.prefix { $0 != 0 }, as: UTF8.self))
            rest = rest.drop { $0 != 0 }.dropFirst()
        }
        return result
    }
}

/// Meria bežiaci prenos a hlási začiatok a koniec zaseknutia na hlavnom vlákne.
final class StallMonitor {
    private var guardState: StallGuard
    private let root: pid_t
    private let host: String?
    private var timer: DispatchSourceTimer?
    private var last = StallMonitor.now()
    private var previous: [pid_t: StallSample.Usage] = [:]
    private var output = false
    private var sampling = false
    private var stopped = false
    private let waiting: () -> Bool
    private let changed: (Bool) -> Void
    private let expired: () -> Void
    private var stalled = false

    /// Hodiny, ktoré idú aj počas spánku: medzera po zobudení sa tak rozpozná.
    private static func now() -> TimeInterval { Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1_000_000_000 }

    init(root: pid_t, host: String?, waiting: @escaping () -> Bool, changed: @escaping (Bool) -> Void,
         expired: @escaping () -> Void) {
        self.root = root
        self.host = host
        self.waiting = waiting
        self.changed = changed
        self.expired = expired
        guardState = StallGuard(limit: StallGuard.configuredLimit)
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + guardState.interval, repeating: guardState.interval)
        timer.setEventHandler { [weak self] in self?.tick() }
        timer.resume()
        self.timer = timer
    }

    deinit { timer?.cancel() }

    func stop() {
        stopped = true
        timer?.cancel()
        timer = nil
    }

    /// Prišiel výstup rsyncu: počíta sa odznova.
    func noteOutput() {
        output = true
        report(false)
    }

    private func report(_ value: Bool) {
        guard value != stalled, !stopped else { return }
        stalled = value
        changed(value)
    }

    private func tick() {
        guard !sampling, !stopped else { return }
        sampling = true
        let root = root, host = host
        DispatchQueue.global(qos: .utility).async { [weak self] in
            var pids = StallSample.tree(root)
            let asking = pids.dropFirst().contains(where: StallSample.isAskingPassword)
            if let host, let master = StallSample.master(host: host), !pids.contains(master) { pids.append(master) }
            var current: [pid_t: StallSample.Usage] = [:]
            for pid in pids { current[pid] = StallSample.usage(pid) }
            DispatchQueue.main.async { self?.evaluate(current, asking: asking) }
        }
    }

    private func evaluate(_ current: [pid_t: StallSample.Usage], asking: Bool) {
        sampling = false
        guard !stopped else { return }
        var cpu = 0.0, written: UInt64 = 0
        for (pid, usage) in current {
            let before = previous[pid]
            cpu += max(0, usage.cpu - (before?.cpu ?? 0))
            written &+= usage.written >= (before?.written ?? 0) ? usage.written - (before?.written ?? 0) : 0
        }
        // Proces, ktorý v tomto meraní chýba (krátko neodpovedal master), si základ ponechá.
        previous.merge(current) { _, new in new }
        let time = Self.now()
        let stuck = guardState.add(elapsed: time - last, output: output, cpu: cpu, written: written, waiting: asking || waiting())
        last = time
        output = false
        report(stuck)
        if stuck, !stopped, guardState.quiet >= StallGuard.configuredKillLimit { expired() }
    }
}
#endif
