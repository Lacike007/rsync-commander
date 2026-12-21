import Foundation

/// Adresa cloudového úložiska v paneli: `cloud://MENO/cesta`. Rovnaké pravidlá ako linux/rsc_cloud.py (parse_address, clean_path,
/// valid_name): nič sa nedekóduje, `..`, riadiace znaky a znaky meniace smer písma sa odmietnu, meno úložiska je 2 až 32 znakov.
/// Bez AppKit, aby ju poznali aj jadrové funkcie (`RsyncCommand.isRemote`), ktoré cloud adresu nikdy nesmú vziať za server.
enum CloudAddress {
    static let scheme = "cloud://"
    static let maxLength = 4200
    static let maxPath = 4096

    /// Schéma bez ohľadu na veľkosť písmen. Platí aj pre nepoužiteľnú adresu (`cloud://` bez mena): nikdy to nie je ani server, ani miestna cesta.
    static func isCloud(_ text: String) -> Bool { text.prefix(scheme.count).lowercased() == scheme }

    private static let bidi: Set<UInt32> = [0x202A, 0x202B, 0x202C, 0x202D, 0x202E, 0x2066, 0x2067, 0x2068, 0x2069, 0x200E, 0x200F, 0x061C, 0x2028, 0x2029]

    /// Riadiace (aj C1), oddeľovače riadkov a znaky meniace smer písma – v mene ani ceste nemajú čo robiť.
    static func hasControl(_ text: String) -> Bool {
        text.unicodeScalars.contains { $0.value < 32 || $0.value == 127 || ($0.value >= 0x80 && $0.value <= 0x9F) || bidi.contains($0.value) }
    }

    /// 2 až 32 znakov: písmeno ASCII, číslica alebo `_`, ďalej aj `-`.
    static func validName(_ name: String) -> Bool {
        let scalars = Array(name.unicodeScalars)
        guard scalars.count >= 2, scalars.count <= 32 else { return false }
        func alnum(_ s: Unicode.Scalar) -> Bool { (s >= "a" && s <= "z") || (s >= "A" && s <= "Z") || (s >= "0" && s <= "9") || s == "_" }
        return alnum(scalars[0]) && scalars.dropFirst().allSatisfy { alnum($0) || $0 == "-" }
    }

    /// Cesta vo zdroji bez úvodnej lomky, bez „.“ a „..“; prázdna = koreň. nil = neplatná.
    static func cleanPath(_ path: String) -> String? {
        // „\\“ sa neprekladá na „/“: adresa by potom pomenovala iný objekt, než bol vypísaný (rovnako ako clean_path v jadre).
        // Všetko po bodoch Unicode, nie po „znakoch“: „/“ so spojeným diakritickým znakom je jeden Character, no pre rclone stále lomka.
        let scalars = path.unicodeScalars
        guard scalars.count <= maxPath, !hasControl(path), !scalars.contains("\\") else { return nil }
        let parts = scalars.split(separator: "/", omittingEmptySubsequences: true)
            .map { String(String.UnicodeScalarView($0)) }.filter { $0 != "." }
        guard !parts.contains("..") else { return nil }
        return parts.joined(separator: "/")
    }

    /// `cloud://MENO/cesta` → (MENO, cesta). Nepriateľský vstup (prázdne meno, `..`, riadiace znaky, meno s dvojbodkou) → nil.
    static func parse(_ text: String) -> (name: String, path: String)? {
        guard isCloud(text), text.unicodeScalars.count <= maxLength else { return nil }
        let rest = Array(text.unicodeScalars.dropFirst(scheme.unicodeScalars.count))
        let cut = rest.firstIndex(of: "/") ?? rest.count
        let name = String(String.UnicodeScalarView(rest[..<cut]))
        let tail = String(String.UnicodeScalarView(rest.dropFirst(cut + 1)))
        guard validName(name), let path = cleanPath(tail) else { return nil }
        return (name, path)
    }

    /// (MENO, cesta) → `cloud://MENO/cesta` (koreň: `cloud://MENO/`). nil, ak je meno alebo cesta neplatná.
    static func format(_ name: String, _ path: String = "") -> String? {
        guard validName(name), let clean = cleanPath(path) else { return nil }
        return scheme + name + "/" + clean
    }

    /// Meno položky z cloudu, ktoré sa smie zobraziť a použiť v ceste.
    static func badEntryName(_ name: String) -> Bool {
        name.isEmpty || name == "." || name == ".." || name.unicodeScalars.count > 1024 || name.unicodeScalars.contains("/") || name.unicodeScalars.contains("\\") || hasControl(name)
    }

    /// Nadradený priečinok; koreň úložiska nemá nadradený (nil).
    static func parent(_ address: String) -> String? {
        guard let (name, path) = parse(address), !path.isEmpty else { return nil }
        return format(name, (path as NSString).deletingLastPathComponent)
    }

    static func child(_ address: String, _ entry: String) -> String? {
        guard let (name, path) = parse(address), !badEntryName(entry) else { return nil }
        return format(name, path.isEmpty ? entry : path + "/" + entry)
    }

    /// Posledná časť cesty (názov položky), alebo meno úložiska pre koreň.
    static func leaf(_ address: String) -> String {
        guard let (name, path) = parse(address) else { return "" }
        return path.isEmpty ? name : (path as NSString).lastPathComponent
    }

    /// Text z cloudu na zobrazenie: riadiace znaky a znaky meniace smer písma sa vynechajú, dlhý sa v strede skráti. Vždy len čistý text.
    static func display(_ text: String, limit: Int = 120) -> String {
        let hidden: Set<UInt32> = bidi.union([0x200B, 0xFEFF])
        let kept = String(String.UnicodeScalarView(text.unicodeScalars.filter {
            !($0.value < 32 || $0.value == 127 || ($0.value >= 0x80 && $0.value <= 0x9F) || hidden.contains($0.value))
        }))
        guard kept.count > limit, limit > 2 else { return kept }
        let head = (limit - 1) / 2
        return String(kept.prefix(head)) + "…" + String(kept.suffix(limit - 1 - head))
    }
}

/// Vety pre to, čo cloud zatiaľ nevie (rovnaké ako `Refusals` v linux/rsc_cloudui.py). Nič sa nerobí potichu.
enum CloudRefusal {
    static var move: String { L("Presun do cloudu ani z cloudu zatiaľ nejde – skopírujte položky (F5) a pôvodné potom zmažte sami.") }
    static var mirror: String { L("Zrkadlenie a overenie priečinkov cloudu zatiaľ nejde. Skopírovanie sa samo overí kontrolným súčtom.") }
    static var between: String { L("Medzi dvoma cloudovými úložiskami ani medzi cloudom a serverom sa zatiaľ prenášať nedá. Skopírujte položky najprv do tohto počítača.") }
    static var scheduled: String { L("Naplánované a uložené prenosy s cloudom zatiaľ nejdú.") }
    static var feature: String { L("Táto funkcia pre súbory v cloude zatiaľ nejde (archívy, rýchle akcie, náhľad, úpravy, preklad). Skopírujte ich najprv do tohto počítača.") }
    static var openFile: String { L("Súbory v cloude sa neotvárajú priamo. Skopírujte ich do druhého panela (F5) a otvorte tam.") }
    static var title: String { L("Cloud") }
}
