import Foundation

/// Odhad zostávajúceho času prenosu z bajtov a percent, ktoré rsync píše (`--info=progress2`).
/// Čas z riadku rsyncu nepoužívame: pri riadku na konci súboru (`(xfr#4, to-chk=36/41)`) je to čas, ktorý
/// ubehol od začiatku, nie čas, ktorý zostáva, a v strede súboru sa počíta z veľmi krátkej histórie a skáče.
/// Čistá štruktúra bez hodín: čas dostáva ako parameter (sekundy), aby sa dala testovať.
/// Rýchlosť z posledných sekúnd (posuvné okno) pre prenos, ktorý nehlási priebeh po riadkoch (SSH + tar).
struct RateWindow {
    private var samples: [(t: Double, bytes: Double)] = []
    mutating func reset() { samples.removeAll() }
    /// Zapíše stav a vráti bajty za sekundu z okna `TransferEstimate.window`, alebo nil, keď je okno kratšie ako sekunda.
    mutating func add(bytes: Double, now: Double) -> Double? {
        if let last = samples.last, bytes < last.bytes { samples.removeAll() }
        samples.append((now, bytes))
        while samples.count > 2, samples[1].t < now - TransferEstimate.window { samples.removeFirst() }
        guard let first = samples.first, now - first.t >= 1 else { return nil }
        return (bytes - first.bytes) / (now - first.t)
    }
}

struct TransferEstimate {
    /// Čas pre odhad v sekundách: hodiny, ktoré stoja, kým je počítač uspatý (a nie sú závislé od zmeny systémového času). Prenos
    /// počas spánku nepokračuje, takže po prebudení nesmie odhad vidieť desiatky minút „bez pokroku“ ani skok hodín.
    /// `DispatchTime` na macOS = `mach_absolute_time` (nerátá spánok), inde monotónne hodiny.
    static func clock() -> Double { Double(DispatchTime.now().uptimeNanoseconds) / 1_000_000_000 }

    /// Okno, z ktorého sa rátá rýchlosť (sekundy).
    static let window = 30.0
    /// Najkratšie okno, z ktorého ešte rýchlosti veríme; kratšie sa nahrádza priemerom od prvej vzorky.
    static let minWindow = 5.0
    static let minAverage = 2.0

    private var samples: [(t: Double, bytes: Double)] = []
    /// Posledný riadok priebehu; vzorka do `samples` ide najviac raz za `sampleGap`, ale rýchlosť sa rátá až po tento bod.
    private var latest: (t: Double, bytes: Double)?
    static let sampleGap = 0.5
    var sampleCount: Int { samples.count }
    private var lo = 0.0
    private var hi = Double.infinity

    /// Zabudne vzorky rýchlosti (po pozastavení), hranice celkovej veľkosti nechá.
    mutating func resetSamples() { samples.removeAll(); latest = nil }
    /// Zabudne všetko (nový proces rsyncu, nová fáza).
    mutating func reset() { samples.removeAll(); latest = nil; lo = 0; hi = .infinity }

    /// Bajty z čísla, ktoré píše rsync s `-h` (jednotky po 1000): `126MB`, `1,01GB`, `126.00M`, `512`.
    static func parseBytes(_ text: String) -> Double? {
        var number = ""
        var suffix = ""
        for ch in text {
            if ch.isNumber || ((ch == "." || ch == ",") && suffix.isEmpty) { number.append(ch == "," ? "." : ch) }
            else if ch.isLetter { suffix.append(ch) }
            else { return nil }
        }
        guard let value = Double(number), value.isFinite else { return nil }
        var rest = suffix.uppercased()
        if rest.hasSuffix("B") { rest.removeLast() }
        let power: Double
        switch rest {
        case "": power = 0
        case "K": power = 1
        case "M": power = 2
        case "G": power = 3
        case "T": power = 4
        case "P": power = 5
        default: return nil
        }
        return value * pow(1000, power)
    }

    /// Zapíše riadok priebehu a vráti zostávajúce sekundy, alebo nil, keď ešte nie je z čoho odhadovať.
    mutating func update(bytes: Double, percent: Int, now: Double) -> Int? {
        // Pri tisíckach malých súborov ide riadok za riadkom: vzorka najviac raz za pol sekundy (inak by
        // `removeFirst` a pamäť rástli s počtom súborov).
        if samples.last.map({ now - $0.t >= Self.sampleGap }) ?? true { samples.append((now, bytes)) }
        latest = (now, bytes)
        while samples.count > 2, samples[1].t < now - Self.window { samples.removeFirst() }

        if percent >= 1 {
            let p = Double(min(percent, 100))
            let newLo = bytes * 100 / (p + 1)
            let newHi = bytes * 100 / p
            lo = max(lo, newLo)
            hi = min(hi, newHi)
            // Zaokrúhlenie ľudského čísla môže intervaly rozdeliť – začneme z tohto riadku.
            if lo > hi { lo = newLo; hi = newHi }
        }
        guard percent >= 1, hi.isFinite, lo > 0, let rate = rate(now: now), rate > 0 else { return nil }
        let total = (lo + hi) / 2
        return Self.clampSeconds((total - bytes) / rate)
    }

    /// Najviac 99:59:59; nekonečno, NaN a záporné hodnoty (nepriateľský server píše hocijaké čísla) bez pádu na Int.
    static let maxSeconds = 359_999
    static func clampSeconds(_ value: Double) -> Int {
        guard value.isFinite else { return value > 0 ? maxSeconds : 0 }
        return Int(min(Double(maxSeconds), max(0, value.rounded())))
    }

    private func rate(now: Double) -> Double? {
        guard let first = samples.first, let last = latest else { return nil }
        let span = last.t - first.t
        guard span >= Self.minAverage else { return nil }
        // Okno dlhé aspoň minWindow, inak priemer od prvej vzorky (to je to isté, len kratšie – berieme obe cesty rovnako).
        let r = (last.bytes - first.bytes) / span
        return span >= Self.minWindow ? r : (r > 0 ? r : nil)
    }

    static func format(_ seconds: Int) -> String {
        let seconds = min(maxSeconds, max(0, seconds))
        return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }

    /// Starý rsync (`--progress` za súbor, openrsync): čas v riadku je za súbor, preto z uplynutého času a
    /// percent počtu súborov. Pod 2 % nič.
    static func legacy(elapsed: Double, percent: Int) -> Int? {
        guard percent >= 2, percent < 100, elapsed > 0 else { return nil }
        return clampSeconds(elapsed * Double(100 - percent) / Double(percent))
    }

    // MARK: - Test

    static func selfTest() -> [String] {
        var fails: [String] = []
        func check(_ ok: Bool, _ what: String) { if !ok { fails.append(what) } }
        func near(_ a: Double?, _ b: Double) -> Bool { a.map { abs($0 - b) <= b * 0.001 } ?? false }

        check(near(parseBytes("126MB"), 126e6), "126MB")
        check(near(parseBytes("1,01GB"), 1.01e9), "1,01GB")
        check(near(parseBytes("126.00M"), 126e6), "126.00M")
        check(near(parseBytes("1.01G"), 1.01e9), "1.01G")
        check(near(parseBytes("512"), 512), "512")
        check(near(parseBytes("3,5kB"), 3500), "3,5kB")
        check(near(parseBytes("2T"), 2e12), "2T")
        check(parseBytes("12X") == nil && parseBytes("") == nil, "neplatné číslo")
        check(parseBytes("١٢٣MB") == nil && parseBytes("１２MB") == nil, "číslice iných písiem (nepriateľský server) sa neprijmú")
        let c1 = clock(), c2 = clock()
        check(c1 > 0 && c2 >= c1 && c2 - c1 < 5, "hodiny odhadu: monotónne sekundy")

        // 22 GB, ~5 MB/s, veľa súborov (riadky s xfr#): zostávajúci čas do 10 % skutočného.
        do {
            let total = 22e9, rate = 5e6
            var e = TransferEstimate()
            var worst = 0.0
            var last: Int?
            var t = 0.0
            while t < 3600 {
                t += 1
                let b = min(total, rate * t)
                let pct = Int(b * 100 / total)
                // rsync píše zaokrúhlené číslo (3 platné číslice, jednotky po 1000)
                let shown = parseBytes(String(format: "%.2fG", b / 1e9)) ?? b
                if let s = e.update(bytes: b >= 1e9 ? shown : b, percent: pct, now: t) {
                    last = s
                    if t > 600 {
                        let truth = (total - b) / rate
                        worst = max(worst, abs(Double(s) - truth) / truth)
                    }
                }
            }
            check(last != nil && worst < 0.10, "22 GB: odchýlka \(worst)")
        }

        // Pozastavenie: po resetSamples sa rýchlosť nerieďuje, rátame z nových vzoriek.
        do {
            var e = TransferEstimate()
            for t in 1...60 { _ = e.update(bytes: Double(t) * 10e6, percent: min(99, t / 2), now: Double(t)) }
            e.resetSamples()
            check(e.update(bytes: 600e6, percent: 30, now: 1000) == nil, "po resete nie je rýchlosť")
            let s = e.update(bytes: 610e6, percent: 30, now: 1001)
            check(s == nil, "1 s po resete ešte nie")
            let s2 = e.update(bytes: 630e6, percent: 31, now: 1003)
            check(s2 != nil && s2! > 0 && s2! < 400, "po resete z nových vzoriek: \(s2 ?? -1)")
        }
        // Rozdelené intervaly: odhad sa začne odznova bez pádu.
        do {
            var e = TransferEstimate()
            _ = e.update(bytes: 100e6, percent: 10, now: 0)
            _ = e.update(bytes: 400e6, percent: 50, now: 10)
            check(e.update(bytes: 450e6, percent: 51, now: 20) != nil, "intervaly sa rozišli")
        }
        // Starý rsync.
        check(legacy(elapsed: 100, percent: 1) == nil, "legacy pod 2 %")
        check(legacy(elapsed: 100, percent: 25) == 300, "legacy 25 %")
        check(format(4881) == "1:21:21", "formát")
        // Nepriateľské hodnoty: bez pádu, strop 99:59:59.
        check(clampSeconds(.infinity) == maxSeconds && clampSeconds(.nan) == 0 && clampSeconds(-5) == 0 && clampSeconds(1e300) == maxSeconds, "clamp")
        check(legacy(elapsed: 1e300, percent: 2) == maxSeconds && legacy(elapsed: .infinity, percent: 50) == maxSeconds, "legacy clamp")
        check(format(Int.max) == "99:59:59" && format(Int.min) == "0:00:00", "formát extrémov")
        do {
            var e = TransferEstimate()
            _ = e.update(bytes: 1, percent: 1, now: 0)
            let s = e.update(bytes: 2, percent: 1, now: 3)
            check(s == nil || s! <= maxSeconds, "update strop")
            var e2 = TransferEstimate()
            _ = e2.update(bytes: 1e-300, percent: 1, now: 0)
            let s2 = e2.update(bytes: 1.0000001e-300, percent: 1, now: 3)
            check(s2 == nil || s2! <= maxSeconds, "update strop 2")
        }

        // Tisíce malých súborov: vzoriek je len zopár, odhad ide ďalej z posledných bajtov.
        do {
            var e = TransferEstimate()
            var s: Int?
            for i in 1...20000 {
                let t = Double(i) * 0.005
                s = e.update(bytes: Double(i) * 1e6, percent: min(99, i / 400), now: t)
            }
            check(e.sampleCount <= 210, "vzorky sú riedke: \(e.sampleCount)")
            check(s != nil, "odhad aj pri tisíckach riadkov")
        }
        // Posuvné okno rýchlosti (SSH prenos): po zmene rýchlosti sa rýchlosť vymení, po resete nie je zo starých vzoriek.
        do {
            var w = RateWindow()
            var r: Double?
            for t in 0...40 { r = w.add(bytes: Double(t) * 1e6, now: Double(t)) }
            check(r.map { abs($0 - 1e6) < 1 } ?? false, "okno: stála rýchlosť")
            for t in 41...80 { r = w.add(bytes: 40e6 + Double(t - 40) * 10e6, now: Double(t)) }
            check(r.map { abs($0 - 10e6) < 1 } ?? false, "okno: nová rýchlosť, nie priemer od začiatku")
            w.reset()
            check(w.add(bytes: 500e6, now: 1000) == nil, "okno po resete")
        }
        return fails
    }
}
