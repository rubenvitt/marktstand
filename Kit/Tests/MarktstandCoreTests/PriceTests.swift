import Foundation
import MarktstandCore
import Testing

private func price(_ cents: Int, _ amount: Decimal, _ unit: String?) -> Price {
    Price(cents: cents, pack: Quantity(amount, unit), date: .now)
}

private func decimal(_ text: String) -> Decimal { Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))! }

@Test func quantityIsConvertedAndRoundedUp() {
    let pack = price(199, 500, "g")
    #expect(pack.packs(for: [Quantity(1, "kg")]) == 2)
    #expect(pack.packs(for: [Quantity(decimal("1.001"), "kg")]) == 3)
    #expect(pack.packs(for: [Quantity(1, "g")]) == 1)
    #expect(pack.cost(of: [Quantity(1, "kg")]) == 398)
    #expect(price(135, 1, "l").packs(for: [Quantity(750, "ml")]) == 1)
    #expect(price(135, decimal("0.3"), "l").packs(for: [Quantity(decimal("0.9"), "l")]) == 3)
    #expect(price(135, 3, "Stück").packs(for: [Quantity(10, "Stück")]) == 4)
    #expect(price(135, 3, nil).packs(for: [Quantity(3, "Stück")]) == 1)
    // Ohne Menge gilt eine Packung.
    #expect(pack.packs(for: [nil]) == 1)
}

@Test func severalEntriesShareOnePack() {
    #expect(price(199, 500, "g").packs(for: [Quantity(250, "g"), Quantity(250, "g")]) == 1)
    #expect(price(199, 500, "g").packs(for: [Quantity(250, "g"), Quantity(1, "Dose")]) == nil)
}

@Test func incompatibleUnitsHaveNoCost() {
    #expect(price(199, 500, "g").cost(of: [Quantity(2, "Flasche")]) == nil)
    #expect(price(199, 500, "g").cost(of: [Quantity(500, "ml")]) == nil)
    #expect(price(199, 500, "g").cost(of: [Quantity(2)]) == nil)
    #expect(price(199, 0, "g").cost(of: [Quantity(2, "g")]) == nil)
}

@Test func hugeNumbersStayExact() {
    let pack = price(9_999_999, decimal("0.001"), "g")
    #expect(pack.cost(of: [Quantity(1_000_000, "kg")]) == decimal("9999999000000000000"))
    #expect(priceText(cents: decimal("123456789")) == "ca.\u{A0}1.234.567,89\u{A0}€")
}

@Test func sumSaysHowManyItemsItCovers() {
    #expect(PriceSum([199, nil, 238]).text == "ca.\u{A0}4,37\u{A0}€ für\u{A0}2\u{A0}von\u{A0}3")
    #expect(PriceSum([10, 20]).text == "ca.\u{A0}0,30\u{A0}€")
    #expect(PriceSum([nil, nil]).text == nil)
    #expect(PriceSum([]).text == nil)
}

@Test func centsAreReadExactly() {
    let inputs = ["1,19": 119, "1.9": 190, "1,": 100, ",99": 99, "0,07": 7, "19,99": 1999, "99999,99": 9_999_999]
    for (text, cents) in inputs { #expect(Price.cents(from: text) == cents, "\(text)") }
    for text in ["", ",", "0", "0,00", "1,199", "-1", "1 €", "100000", "1.234,50"] { #expect(Price.cents(from: text) == nil, "\(text)") }
    #expect(price(190, 1, nil).input == "1,90")
}

@Test func ageShowsAfterSixtyDays() {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func age(_ days: Double) -> String? {
        Price(cents: 1, pack: Quantity(1), date: now.addingTimeInterval(-days * 86_400)).age(at: now)
    }
    #expect(age(-1) == nil)
    #expect(age(60) == nil)
    #expect(age(61) == "2 Monate alt")
    #expect(age(100) == "3 Monate alt")
    #expect(age(800) == "2 Jahre alt")
}
