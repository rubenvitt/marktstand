import Foundation

/// Vergleichsschlüssel eines Artikelnamens: klein, ä→ae, ß→ss, ohne Akzente, Satzzeichen als ein Leerzeichen.
/// Er wird abgeglichen und steckt gehasht in Record-Namen: Änderungen hier lassen alte Zuordnungen ins Leere laufen.
public func articleKey(for name: String) -> String {
    var expanded = ""
    for character in name.precomposedStringWithCanonicalMapping.lowercased() {
        switch character {
        case "ä": expanded += "ae"
        case "ö": expanded += "oe"
        case "ü": expanded += "ue"
        case "ß": expanded += "ss"
        default: expanded.append(character)
        }
    }
    let key = expanded.folding(options: .diacriticInsensitive, locale: nil)
        .split { !$0.isLetter && !$0.isNumber }
        .joined(separator: " ")
    // Reine Emoji-Namen hätten sonst alle denselben leeren Schlüssel.
    return key.isEmpty ? name.trimmingCharacters(in: .whitespacesAndNewlines) : key
}
