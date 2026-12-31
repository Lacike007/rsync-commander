// Rozšírené atribúty zo zdroja na FAT32 alebo exFAT (len macOS).
//
// Na týchto diskoch ležia atribúty súboru „x“ (značky, komentáre, resource fork) v súbore „._x“, ktorý spravuje systém.
// rsync ho berie ako obyčajný súbor: skopíruje „._x“ a potom „x“, čím systém cieľové „._x“ prepíše prázdnym (mená, ktoré
// sa radia za „._“, teda väčšina). Atribúty sa tak potichu stratia. S -X zas rsync skončí chybou na súboroch „._“.
// Preto ich po prenose doplní appka priamo cez systém a overenie pri „._x“ porovná atribúty, nie bajty.
#if os(macOS)
import Foundation

enum FATAttributes {
    /// Zdroj aj cieľ sú na tomto počítači, zdroj na FAT/exFAT, a atribúty sa majú (-X) alebo samy musia (cieľ na FAT) preniesť.
    static func applies(_ o: JobOptions) -> Bool {
        guard o.viaSSH != true, o.viaMac != true, RemoteLocation(o.destination) == nil, !RsyncCommand.isRemote(o.destination),
              !o.sources.isEmpty,
              o.sources.allSatisfy({ RemoteLocation($0) == nil && !RsyncCommand.isRemote($0) && FATMirror.isOnFAT($0) })
        else { return false }
        return o.xattrs || FATMirror.isOnFAT(RsyncCommand.normalizedDestination(o.destination))
    }

    /// Meno položky z riadku overenia (`>f.st...... priečinok/súbor`).
    static func name(ofItemized line: String) -> String {
        guard let space = line.firstIndex(of: " ") else { return line }
        return String(line[space...].drop { $0 == " " })
    }

    static func isCompanion(_ name: String) -> Bool { split(name).last.hasPrefix("._") }

    private static func split(_ name: String) -> (folder: String, last: String) {
        var name = name
        while name.utf8.count > 1, name.hasSuffix("/") { name.removeLast() }
        guard let slash = name.lastIndex(of: "/") else { return ("", name) }
        return (String(name[...slash]), String(name[name.index(after: slash)...]))
    }

    // Cesty idú do systému bajt po bajte: Foundation by diakritiku rozložil a FAT by položku nenašiel.
    private static func exists(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0
    }

    /// Cesta položky v zdroji a v cieli podľa mena, ako ho vypisuje rsync. nil = v niektorom z nich nie je.
    private static func paths(_ name: String, _ o: JobOptions) -> (source: String, destination: String)? {
        // Meno je z riadku výstupu (pri odkaze aj s cieľom „ -> …“): nesmie viesť mimo zdroja a cieľa.
        guard !name.hasPrefix("/"), !name.split(separator: "/").contains("..") else { return nil }
        let destination = RsyncCommand.normalizedDestination(o.destination)
        let target = RsyncCommand.isDirectory(destination)
            ? (destination.hasSuffix("/") ? destination + name : destination + "/" + name) : destination
        guard exists(target) else { return nil }
        for raw in o.sources {
            var source = raw
            while source.utf8.count > 1, source.hasSuffix("/") { source.removeLast() }
            let parent = (source as NSString).deletingLastPathComponent
            let candidate: String
            if o.filesFromPath != nil {
                candidate = source + "/" + name
            } else if RsyncCommand.usesRelative(o.extraArgs) {
                // S „/./“ sa mená počítajú od miesta pred ním.
                candidate = (source.range(of: "/./").map { String(source[..<$0.lowerBound]) } ?? "") + "/" + name
            } else if o.contentsOnly, RsyncCommand.isDirectory(source) {
                candidate = source + "/" + name
            } else {
                let last = (source as NSString).lastPathComponent
                let first = String(name.prefix { $0 != "/" })
                // Aj „._zdroj“ vedľa priamo označenej položky.
                guard first == last || first == "._" + last else { continue }
                candidate = parent + "/" + name
            }
            if exists(candidate) { return (candidate, target) }
        }
        return nil
    }

    /// Zrušenie úlohy, kým sa atribúty dopĺňajú na pozadí.
    final class Stop {
        private let lock = NSLock()
        private var on = false
        func set() { lock.lock(); on = true; lock.unlock() }
        var isSet: Bool { lock.lock(); defer { lock.unlock() }; return on }
    }

    /// Meno bez koncového lomítka (priečinok).
    private static func trimmed(_ name: String) -> String {
        var name = name
        while name.utf8.count > 1, name.hasSuffix("/") { name.removeLast() }
        return name
    }

    /// Vlastník atribútov: pre „._x“ je to „x“.
    private static func owner(_ name: String) -> String {
        let parts = split(name)
        return parts.last.hasPrefix("._") ? parts.folder + String(parts.last.dropFirst(2)) : trimmed(name)
    }

    /// Položky aj s ich priečinkami (nezmenený priečinok rsync po prenose sám nevypíše).
    private static func withFolders(_ names: Set<String>) -> Set<String> {
        var all = Set<String>()
        for name in names {
            var item = owner(name)
            while !item.isEmpty, all.insert(item).inserted { item = trimmed(split(item).folder) }
        }
        return all
    }

    /// Má položka v zdroji „._“ a v cieli iné atribúty?
    private static func differs(_ name: String, _ o: JobOptions) -> Bool? {
        guard let (source, destination) = paths(name, o) else { return nil }
        let parts = split(source)
        guard exists(parts.folder + "._" + parts.last) else { return nil }
        return !sameAttributes(source, destination)
    }

    /// Doplní atribúty po prenose. `sent` sú prenášané mená, `listed` aj nezmenené. Vracia mená, pri ktorých sa to
    /// nepodarilo. `skipping`: úloha necháva existujúce súbory na pokoji – mení sa len to, čo sa naozaj prenášalo.
    static func copy(sent: Set<String>, listed: Set<String>, options: JobOptions, skipping: Bool, stop: Stop) -> [String] {
        var targets: Set<String>
        if skipping {
            targets = Set(sent.map(trimmed).filter { !split($0).last.hasPrefix("._") })
            // Samotné „._x“ nesmie zmeniť preskočené „x“: to sa doplní, len keď sa prenášalo (už je medzi cieľmi).
        } else {
            targets = withFolders(sent.union(listed))
        }
        var failed: [String] = []
        for name in targets.sorted() {
            if stop.isSet { break }
            guard differs(name, options) == true, let (source, destination) = paths(name, options) else { continue }
            if copyfile(source, destination, nil, copyfile_flags_t(COPYFILE_XATTR | COPYFILE_NOFOLLOW)) != 0
                || !sameAttributes(source, destination) {
                failed.append(name)
            }
        }
        return failed
    }

    /// Po overení: riadky o položkách, ktorých atribúty v cieli nesedia, a o súboroch „._“, ktoré sa líšia inak než
    /// len zápisom systému. `tolerated`: položka, ktorú úloha zámerne nechala.
    static func check(listed: Set<String>, companions: [String], options: JobOptions, tolerated: (String) -> Bool, stop: Stop) -> [String] {
        var different = companions.filter { line in
            let file = name(ofItemized: line)
            guard isCompanion(file), let (source, destination) = paths(owner(file), options) else { return true }
            return !sameAttributes(source, destination)
        }
        let reported = Set(different.map { owner(name(ofItemized: $0)) })
        for item in withFolders(listed).sorted() where !reported.contains(item) && !tolerated(item) {
            if stop.isSet { break }
            if differs(item, options) == true { different.append(".f........x " + item) }
        }
        return different
    }

    /// Má cieľ všetky atribúty zdroja s rovnakým obsahom? (`com.apple.provenance` si systém píše sám.)
    private static func sameAttributes(_ source: String, _ destination: String) -> Bool {
        let size = listxattr(source, nil, 0, XATTR_NOFOLLOW)
        guard size >= 0 else { return false }
        if size == 0 { return true }
        var list = [CChar](repeating: 0, count: size)
        let got = listxattr(source, &list, size, XATTR_NOFOLLOW)
        guard got >= 0 else { return false }
        return list.prefix(got).split(separator: 0).allSatisfy { bytes in
            let name = String(decoding: bytes.map { UInt8(bitPattern: $0) }, as: UTF8.self)
            if name == "com.apple.provenance" { return true }
            guard let wanted = value(source, name) else { return false }
            return value(destination, name) == wanted
        }
    }

    private static func value(_ path: String, _ name: String) -> Data? {
        let size = getxattr(path, name, nil, 0, 0, XATTR_NOFOLLOW)
        guard size >= 0 else { return nil }
        var data = Data(count: size)
        let got = data.withUnsafeMutableBytes { getxattr(path, name, $0.baseAddress, size, 0, XATTR_NOFOLLOW) }
        return got == size ? data : nil
    }
}
#endif
