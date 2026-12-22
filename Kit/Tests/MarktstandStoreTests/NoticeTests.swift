import Foundation
import MarktstandCore
@testable import MarktstandStore
import Testing

@Test func noticesAreSentencesWithGermanNumbers() {
    let other = Quantity(Decimal(string: "1.5")!, "l")
    #expect(MergeNotice.checkedDespiteNewQuantity(other).text == "Schon abgehakt, aber jemand wollte noch 1,5 l.")
    let all: [MergeNotice] = [
        .quantity(other: other), .quantity(other: nil), .checkedDespiteNewQuantity(nil), .name(other: "Hafermilch"),
        .category(other: .drinks), .category(other: nil), .note(other: "frisch"), .keptDespiteDeletion,
    ]
    #expect(all.allSatisfy { $0.text.hasSuffix(".") && !$0.text.contains("\n") })
}
