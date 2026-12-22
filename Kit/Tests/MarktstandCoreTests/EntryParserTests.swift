import Foundation
import MarktstandCore
import Testing

private func decimal(_ text: String) -> Decimal { Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))! }

struct EntryParserTests {
    @Test(arguments: [
        ("2 l Milch", "Milch", "2", "l"), ("Milch 2l", "Milch", "2", "l"), ("500g Hack", "Hack", "500", "g"),
        ("1,5 kg Kartoffeln", "Kartoffeln", "1.5", "kg"), ("Cola Zero 1,5 l", "Cola Zero", "1.5", "l"),
        ("0.75 L Wein", "Wein", "0.75", "l"), ("2 Pck. Backpulver", "Backpulver", "2", "Packung"),
        ("Tomaten 3 Dosen", "Tomaten", "3", "Dose"), ("1 l Milch 3,5 %", "Milch 3,5 %", "1", "l"),
        ("2 l 3,5 % Milch", "3,5 % Milch", "2", "l"), ("7 Up 1,5 l", "7 Up", "1.5", "l"),
        ("1 kg Mehl 405", "Mehl 405", "1", "kg"), ("2 STÜCK Butter", "Butter", "2", "Stück"),
        ("0,125 l Sahne", "Sahne", "0.125", "l"),
        ("1/2 l Sahne", "Sahne", "0.5", "l"), ("½ l Sahne", "Sahne", "0.5", "l"), ("Sahne ¼l", "Sahne", "0.25", "l"),
    ])
    func amountWithUnit(text: String, name: String, amount: String, unit: String) {
        #expect(parseEntries(text) == [ParsedEntry(name: name, quantity: Quantity(decimal(amount), unit))])
    }

    @Test(arguments: [
        ("3x Joghurt", "Joghurt", 3), ("3 x Joghurt", "Joghurt", 3), ("Joghurt 3x", "Joghurt", 3), ("2 × Käse", "Käse", 2),
        ("6 Eier", "Eier", 6), ("2 7 Up", "7 Up", 2), ("2 Becher", "Becher", 2), ("2 L-Carnitin", "L-Carnitin", 2),
    ])
    func count(text: String, name: String, amount: Int) {
        #expect(parseEntries(text) == [ParsedEntry(name: name, quantity: Quantity(Decimal(amount)))])
    }

    @Test(arguments: [
        "Milch", "7 Up", "7 up zero", "Mehl 405", "2 l", "500g", "500 g", "42", "3,5 % Milch", "100% Saft", "8x4 Deo", "WD-40",
        "Windeln Größe 4", "1.000 g Mehl", "0 Cola", "0 l Cola", "1000 Blatt Papier", "6 Cola 1,5 l",
        "Salz und Pfeffer Chips", "Milch und Butter", "Ei(er)", "(laktosefrei)", "1/0 l Sahne", "1 1/2 l Sahne", "1½ l Sahne", "2 x 6 x 1,5 l Wasser", "8x4 Deo Spray", "٣ Eier", "٣ l Milch", "🥛",
    ])
    func doubtfulTextStaysWhole(text: String) {
        #expect(parseEntries(text) == [ParsedEntry(name: text)])
    }

    @Test func separators() {
        func names(_ text: String) -> [String] { parseEntries(text).map(\.name) }
        #expect(names("Milch, Eier, Brot") == ["Milch", "Eier", "Brot"])
        #expect(names("Milch,Eier;Brot") == ["Milch", "Eier", "Brot"])
        #expect(names("- Milch\r\n• Eier\n\n  * Brot \n") == ["Milch", "Eier", "Brot"])
        #expect(names("Joghurt (Kirsche, Erdbeere), Brot") == ["Joghurt", "Brot"])
        #expect(names("Joghurt (Kirsche, Brot") == ["Joghurt (Kirsche", "Brot"])
        #expect(names(" , \n ; -") == [])
        #expect(parseEntries("1,5 kg Kartoffeln, 2 l Milch").map(\.quantity) == [Quantity(decimal("1.5"), "kg"), Quantity(2, "l")])
    }

    @Test func notes() {
        #expect(parseEntries("2 l Milch (laktosefrei)") == [ParsedEntry(name: "Milch", quantity: Quantity(2, "l"), note: "laktosefrei")])
        #expect(parseEntries("Käse (jung) 200 g (am Stück)")
            == [ParsedEntry(name: "Käse", quantity: Quantity(200, "g"), note: "jung, am Stück")])
    }

    @Test(arguments: ["6 x 1,5 l Wasser", "6x1,5l Wasser", "6 × 1.5 L Wasser"])
    func multipack(text: String) {
        #expect(parseEntries(text) == [ParsedEntry(name: "Wasser", quantity: Quantity(6), note: "je 1,5 l")])
        #expect(parseEntries(text + " (still)")[0].note == "je 1,5 l, still")
    }

    @Test func andSplitsOnlyKnownArticles() {
        let known: Set = ["milch", "butter", "salz", "pfeffer", "eier", "erbsen", "moehren", "erbsen und moehren", "9 kraeuter"]
        func parse(_ text: String) -> [ParsedEntry] { parseEntries(text) { known.contains(articleKey(for: $0)) } }
        #expect(parse("Milch und Butter").map(\.name) == ["Milch", "Butter"])
        #expect(parse("Eier, 2 l Milch und Butter")
            == [ParsedEntry(name: "Eier"), ParsedEntry(name: "Milch", quantity: Quantity(2, "l")), ParsedEntry(name: "Butter")])
        #expect(parse("Salz und Pfeffer Chips").map(\.name) == ["Salz und Pfeffer Chips"])
        #expect(parse("500 g Erbsen und Möhren") == [ParsedEntry(name: "Erbsen und Möhren", quantity: Quantity(500, "g"))])
        #expect(parse("9 Kräuter") == [ParsedEntry(name: "9 Kräuter")])
    }

    @Test func longPasteStaysResponsive() {
        let text = String(repeating: "9 a ", count: 50_000)
        #expect(parseEntries(text).count == 1)
    }
}
