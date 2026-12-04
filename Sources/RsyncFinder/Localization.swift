import Foundation

/// Jazyk rozhrania. Zdrojové texty sú po slovensky; angličtina sa dohľadáva v `Translations.en`.
enum Lang {
    private static let key = "language"

    /// "system", "sk" alebo "en".
    static var setting: String {
        get { UserDefaults.standard.string(forKey: key) ?? "system" }
        set {
            if newValue == "system" {
                UserDefaults.standard.removeObject(forKey: key)
            } else {
                UserDefaults.standard.set(newValue, forKey: key)
            }
        }
    }

    /// Skutočne použitý jazyk: "sk" alebo "en".
    static var current: String {
        switch setting {
        case "sk", "en":
            return setting
        default:
            // Slovenčina aj pre češtinu, inak angličtina.
            let preferred = Locale.preferredLanguages.first?.lowercased() ?? "en"
            return preferred.hasPrefix("sk") || preferred.hasPrefix("cs") ? "sk" : "en"
        }
    }
}

/// Text s interpoláciou, ktorý si pamätá aj formátovací kľúč ("Zmazať %@ položiek?") a argumenty,
/// takže `L("Zmazať \(n) položiek?")` sa dá preložiť bez ručného písania formátov.
struct LocalizableText: ExpressibleByStringInterpolation {
    let plain: String
    let key: String
    let arguments: [String]

    init(stringLiteral value: String) {
        plain = value
        key = value
        arguments = []
    }

    init(stringInterpolation: StringInterpolation) {
        plain = stringInterpolation.plain
        key = stringInterpolation.key
        arguments = stringInterpolation.arguments
    }

    struct StringInterpolation: StringInterpolationProtocol {
        var plain = ""
        var key = ""
        var arguments: [String] = []

        init(literalCapacity: Int, interpolationCount: Int) {}

        mutating func appendLiteral(_ literal: String) {
            plain += literal
            key += literal
        }

        mutating func appendInterpolation<T>(_ value: T) {
            let text = "\(value)"
            plain += text
            key += "%@"
            arguments.append(text)
        }
    }
}

/// Preloží text do aktuálneho jazyka. Chýbajúci preklad vráti pôvodný slovenský text.
func L(_ text: LocalizableText) -> String {
    guard Lang.current == "en", let template = Translations.en[text.key] else { return text.plain }
    guard !text.arguments.isEmpty else { return template }
    // Šablóna používa %@ v poradí argumentov, alebo %1$@, %2$@ pri zmenenom poradí.
    var result = ""
    var next = 0
    var index = template.startIndex
    while index < template.endIndex {
        let rest = template[index...]
        if rest.hasPrefix("%@") {
            if next < text.arguments.count { result += text.arguments[next] }
            next += 1
            index = template.index(index, offsetBy: 2)
        } else if rest.hasPrefix("%"), rest.count >= 4,
                  let digit = rest.dropFirst().first?.wholeNumberValue, rest.dropFirst(2).hasPrefix("$@") {
            if digit >= 1, digit <= text.arguments.count { result += text.arguments[digit - 1] }
            index = template.index(index, offsetBy: 4)
        } else {
            result.append(template[index])
            index = template.index(after: index)
        }
    }
    return result
}

/// Návod na GitHube v jazyku rozhrania.
enum Help {
    static var url: URL {
        URL(string: "https://github.com/Lacike007/rsync-commander/blob/main/docs/"
            + (Lang.current == "sk" ? "HOWTO.sk.md" : "HOWTO.md"))!
    }
}
