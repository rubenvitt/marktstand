/// Groß bei höchstens 8 offenen Artikeln, dicht ab 9, zurück zu groß erst ab 6. Nur beim Öffnen der Liste fragen.
public func isDense(openCount: Int, before: Bool) -> Bool { openCount >= (before ? 7 : 9) }

/// Der große Artikel im Einkaufsmodus: der nächste offene der Abteilung, in der zuletzt abgehakt wurde,
/// sonst der nächste in Ladenreihenfolge. `open` ist nach Laden sortiert.
public func currentItem<ID>(in open: [(department: Department, ids: [ID])], after last: Department?) -> ID? {
    (open.first { $0.department == last && !$0.ids.isEmpty } ?? open.first { !$0.ids.isEmpty })?.ids.first
}
