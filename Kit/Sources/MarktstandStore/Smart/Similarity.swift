import MarktstandCore

/// Gemeinsame Dreiergruppen von Buchstaben, 0 heißt: nichts gemeinsam. Findet „Mandeljoghurt“ zu „Joghurt“.
private func trigrams(_ name: String) -> Set<String> {
    let key = Array(" " + articleKey(for: name) + " ")
    guard key.count >= 3 else { return [] }
    return Set((0...(key.count - 3)).map { String(key[$0..<($0 + 3)]) })
}

/// Ähnlichste zuerst, bei Gleichstand in der Reihenfolge der Eingabe.
func ranked<Value>(_ values: [Value], by name: String, _ title: (Value) -> String) -> [(value: Value, score: Double)] {
    let wanted = trigrams(name)
    return values.enumerated().map { index, value in
        let other = trigrams(title(value))
        return (index, value, Double(wanted.intersection(other).count) / Double(max(wanted.union(other).count, 1)))
    }
    .sorted { ($1.2, $0.0) < ($0.2, $1.0) }
    .map { ($0.1, $0.2) }
}
