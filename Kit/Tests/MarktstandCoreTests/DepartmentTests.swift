import MarktstandCore
import Testing

/// Rohwerte liegen in der Datenbank und in iCloud, eine Änderung verlöre Zuordnungen.
@Test func rawValuesAreStable() {
    #expect(Department.allCases.map(\.rawValue) == [
        "produce", "bakery", "meat", "chilled", "frozen", "pantry",
        "sweets", "drinks", "drugstore", "household", "pet", "other",
    ])
}
