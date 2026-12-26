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

    /// Jazyky rozhrania a ich názvy v ponuke (v ich vlastnom jazyku).
    static let codes = ["sk", "en", "fr", "es", "cs", "pl"]
    static let titles = ["sk": "Slovenčina", "en": "English", "fr": "Français", "es": "Español", "cs": "Čeština", "pl": "Polski"]

    /// Skutočne použitý jazyk: zvolený, inak prvý jazyk systému, ktorý appka pozná, inak angličtina.
    static var current: String {
        if codes.contains(setting) { return setting }
        let preferred = String((Locale.preferredLanguages.first ?? "en").lowercased().prefix(2))
        return codes.contains(preferred) ? preferred : "en"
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

/// Text v úvodzovkách podľa jazyka okna (francúzske s pevnou medzerou); pre mená mimo prekladaných viet.
/// Rovnaké úvodzovky má quoted() v linux/rsync_commander.py a linux/rscc.py.
func quoted(_ text: String, language: String = Lang.current) -> String {
    switch language {
    case "en": return "\u{201C}" + text + "\u{201D}"
    case "fr": return "«\u{A0}" + text + "\u{A0}»"
    case "es": return "«" + text + "»"
    case "pl": return "\u{201E}" + text + "\u{201D}"
    default: return "\u{201E}" + text + "\u{201C}"
    }
}

/// Preloží text do aktuálneho jazyka. Chýbajúci preklad vráti pôvodný slovenský text.
func L(_ text: LocalizableText) -> String {
    let language = Lang.current
    guard language != "sk",
          let template = Translations.table(language)[text.key] ?? Translations.en[text.key] else { return text.plain }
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
            + (["sk", "cs"].contains(Lang.current) ? "HOWTO.sk.md" : "HOWTO.md"))!
    }

    /// Kapitola o príkaze rscc (Terminál a skripty).
    static var terminalURL: URL {
        URL(string: url.absoluteString + (["sk", "cs"].contains(Lang.current)
            ? "#termin%C3%A1l-a-skripty-rscc" : "#terminal-and-scripts-rscc"))!
    }
}
