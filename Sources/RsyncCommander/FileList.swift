// Panel → Otvoriť zoznam súborov…: textový súbor s cestami (jedna na riadok, aj zoznam kontrolných súčtov
// SHA256SUMS / .md5) sa ukáže ako virtuálny panel. Len existujúce položky na tomto počítači.
#if canImport(AppKit)
import Foundation

enum FileList {
    static let limit = 20_000

    /// Cesty zo zoznamu: absolútne, s ~ alebo relatívne k priečinku zoznamu; prázdne riadky a # komentáre sa vynechajú.
    /// Zoznam kontrolných súčtov sa rozpozná a vezmú sa z neho mená súborov. Vráti existujúce cesty bez opakovania.
    static func paths(fromText text: String, base: String, exists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) })
        -> (paths: [String], missing: Int) {
        var result: [String] = []
        var seen = Set<String>()
        var missing = 0
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
        let listed = Checksum.parseList(text, defaultName: nil)
        let names: [String] = listed.count >= max(1, lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count / 2)
            ? listed.map(\.name) : lines
        for raw in names {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#"), !line.contains("\0") else { continue }
            // Cesty na serveri (server:/…) zoznam nepreberá – panel ukazuje len tento počítač.
            if RemoteLocation(line) != nil { missing += 1; continue }
            var path = (line as NSString).expandingTildeInPath
            if !path.hasPrefix("/") { path = (base as NSString).appendingPathComponent(path) }
            path = (path as NSString).standardizingPath
            guard seen.insert(path).inserted else { continue }
            if exists(path) { result.append(path) } else { missing += 1 }
            if result.count >= limit { break }
        }
        return (result, missing)
    }

    static func selfTest() -> [String] {
        var failures: [String] = []
        func expect(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }
        let present: Set<String> = ["/data/a.txt", "/data/sub/b.jpg", "/abs/c.pdf", "/data/d e.txt"]
        let plain = FileList.paths(fromText: "# zoznam\na.txt\nsub/b.jpg\n\n/abs/c.pdf\nchyba.txt\na.txt\nsrv:/x\n../data/d e.txt\r\n",
                                   base: "/data", exists: { present.contains($0) })
        expect(plain.paths == ["/data/a.txt", "/data/sub/b.jpg", "/abs/c.pdf", "/data/d e.txt"] && plain.missing == 2,
               "zoznam ciest: relatívne, absolútne, komentáre, opakovanie, server")
        let sums = FileList.paths(fromText: "\(String(repeating: "a", count: 64))  a.txt\n\(String(repeating: "b", count: 64)) *sub/b.jpg\n",
                                  base: "/data", exists: { present.contains($0) })
        expect(sums.paths == ["/data/a.txt", "/data/sub/b.jpg"], "zoznam kontrolných súčtov")
        return failures
    }
}
#endif
