import Foundation

public struct OwnDepartment: Hashable, Sendable {
    public static let idPrefix = "dep-"

    /// „dep-“ und der SHA-256 des ersten Namens, zugleich der Name des Records.
    public let id: String
    public fileprivate(set) var name = "Eigene Abteilung"
    /// Feste Abteilung, deren Farbe sie trägt.
    public fileprivate(set) var color = Department.other
    /// Feste Abteilung, hinter der sie im Laden kommt.
    public fileprivate(set) var after = Department.pet

    init(id: String) { self.id = id }

    static func isID(_ text: String) -> Bool {
        text.hasPrefix(idPrefix) && text.utf8.count == idPrefix.utf8.count + 64
            && text.utf8.dropFirst(idPrefix.utf8.count).allSatisfy { (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }
    }
}

/// Gespeicherter Stand einer eigenen Abteilung. Kommt auch von anderen Geräten: Gelesen wird er nur über `ListDepartments`.
public struct DepartmentDefinition: Codable, Hashable, Sendable {
    public var name: String
    /// Rohwerte fester Abteilungen.
    public var color: String
    public var after: String
    /// Reihenfolge des Anlegens. Haben zwei Geräte zugleich angelegt, entscheidet danach die Kennung.
    public var rank: Int
    /// Aufgelöst. Der Eintrag bleibt stehen, damit niemand dieselbe Abteilung noch einmal anlegt.
    public var isRemoved: Bool?
    /// Rohwert der Abteilung, in der sie aufging.
    public var into: String?

    public init(name: String, color: Department, after: Department, rank: Int) {
        self.name = name
        self.color = color.rawValue
        self.after = after.rawValue
        self.rank = rank
    }
}

/// Vergleichsschlüssel: „Schreib-Waren“ und „schreibwaren“ sind dieselbe Abteilung.
public func departmentKey(for name: String) -> String { articleKey(for: name).filter { $0 != " " } }

/// Name eines Ladenregals, wie er gespeichert und gezeigt werden darf, sonst `nil`. Er kommt von Claude, vom Nutzer oder aus iCloud.
public func departmentName(_ text: String) -> String? {
    guard text.utf8.count <= 200 else { return nil }
    let name = text.precomposedStringWithCanonicalMapping.split(separator: " ").joined(separator: " ")
    // Einzelne Unicode-Zeichen: Ein sichtbares Zeichen kann beliebig viele Akzente tragen.
    let scalars = name.unicodeScalars
    let isLatin = { (scalar: Unicode.Scalar) in scalar.properties.isAlphabetic && scalar.value < 0x250 }
    guard (2...30).contains(scalars.count), let first = scalars.first, isLatin(first), scalars.count(where: isLatin) >= 2,
          scalars.allSatisfy({ isLatin($0) || ("0"..."9").contains($0) || " &-/,.".unicodeScalars.contains($0) })
    else { return nil }
    return name
}

/// Alle Abteilungen einer Liste. Jedes Gerät kommt aus denselben Einträgen auf dasselbe Ergebnis.
public struct ListDepartments: Hashable, Sendable {
    public static let maxOwn = 8

    /// In Ladenreihenfolge, „Sonstiges“ zuletzt.
    public private(set) var all = Department.allCases
    /// Wohin jede bekannte Kennung zeigt. Aufgelöste ohne Ziel fehlen.
    private var targets: [String: Department] = [:]

    public init() {}

    /// - Parameter definitions: nach Kennung. Unbrauchbare und überzählige zählen nicht.
    public init(_ definitions: [String: DepartmentDefinition]) {
        let sorted = definitions.sorted { ($0.value.rank, $0.key) < ($1.value.rank, $1.key) }
        var own: [OwnDepartment] = []
        var byKey = Dictionary(uniqueKeysWithValues: Department.allCases.map { (departmentKey(for: $0.title), $0) })
        for (id, definition) in sorted where definition.isRemoved != true {
            guard OwnDepartment.isID(id), let name = departmentName(definition.name) else { continue }
            // Umbenannt und gleichzeitig angelegt: Zwei gleiche Namen sind eine Abteilung.
            if let same = byKey[departmentKey(for: name)] {
                targets[id] = same
                continue
            }
            guard own.count < Self.maxOwn else { continue }
            var department = OwnDepartment(id: id)
            department.name = name
            department.color = Self.fixed(definition.color) ?? .other
            department.after = Self.fixed(definition.after).flatMap { $0 == .other ? nil : $0 } ?? department.after
            own.append(department)
            targets[id] = .own(department)
            byKey[departmentKey(for: name)] = .own(department)
        }
        for (id, definition) in sorted where definition.isRemoved == true {
            // Zwei Geräte können gleichzeitig A in B und B in A legen.
            var seen: Set<String> = [id]
            var next = definition.into
            while seen.count < 20, let target = next, seen.insert(target).inserted, let hop = definitions[target], hop.isRemoved == true { next = hop.into }
            if let next { targets[id] = Self.fixed(next) ?? targets[next] }
        }
        all = Department.allCases.flatMap { fixed in [fixed] + own.filter { $0.after == fixed }.map(Department.own) }
    }

    /// `nil` auch für die Kennung einer eigenen.
    private static func fixed(_ rawValue: String) -> Department? {
        Department(rawValue: rawValue).flatMap { $0.isOwn ? nil : $0 }
    }

    public var own: [Department] { all.filter(\.isOwn) }

    /// Ergänzt Name, Farbe und Platz. `nil`: hier unbekannt oder gelöscht, dann gilt die nächste Quelle.
    public func resolve(_ department: Department?) -> Department? {
        guard case .own(let own) = department else { return department }
        return targets[own.id]
    }

    public func named(_ name: String) -> Department? {
        let key = departmentKey(for: name)
        return all.first { departmentKey(for: $0.title) == key }
    }

    /// Unterscheidbar von den Nachbarn im Laden und von den anderen eigenen. „Sonstiges“ behält sein Grau für sich.
    public func color(preferring wanted: Department?, after: Department) -> Department {
        let fixed = Department.allCases
        let next = fixed.firstIndex(of: after).map { fixed[min($0 + 1, fixed.count - 1)] }
        let taken = own.compactMap { if case .own(let own) = $0 { own.color } else { nil } } + [after, next, .other].compactMap(\.self)
        return ([wanted].compactMap(\.self) + fixed).first { !$0.isOwn && !taken.contains($0) } ?? .household
    }
}
