import CoreGraphics
import MarktstandCore

/// Aufteilung des breiten Layouts: Reihen aus Ständen in Ladenreihenfolge, dazu die größte Ware, mit der alles ins Fenster passt.
public struct MarketPlan: Equatable, Sendable {
    public struct Stand: Equatable, Sendable {
        public var department: Department
        public var columns: Int
    }

    public var rows: [[Stand]] = []
    public var columns = 1
    /// `nil`: dichte Stufe, Ware links neben dem Namen.
    public var imageHeight: CGFloat?
    /// Wuchs der Namen, in der dichten Stufe auch der Ware.
    var scale: CGFloat = 1

    /// Mindesthöhe je Reihe, damit die Stände das Fenster füllen.
    var rowHeights: [CGFloat] = []

    private static func nameScale(_ height: CGFloat) -> CGFloat { min(max(height / 105, 1), 1.7) }

    static let titleHeight: CGFloat = 74
    private static let imageHeights = Array(stride(from: CGFloat(264), through: 72, by: -8))

    public init() {}

    /// - Parameters:
    ///   - textScale: Wuchs der Schrift gegenüber der Standardgröße.
    ///   - denseWidth: Schmalste Spalte der dichten Stufe. Beim Einkaufen breiter, weil vor der Menge noch der Kreis steht.
    ///   - isPlain: Schlichte Ansicht, einzeilige Artikel in breiten Spalten ohne gestreckte Reihen.
    ///   - isAccessibilitySize: Ab AX1 bekommt jede Abteilung ihre eigene Reihe.
    public init(_ counts: [(department: Department, count: Int)], in size: CGSize, textScale: CGFloat = 1, isPlain: Bool = false, isAccessibilitySize: Bool = false, denseWidth: CGFloat = 205) {
        guard !counts.isEmpty, size.width > 0 else { return }
        if isAccessibilitySize {
            columns = max(1, Int(size.width / 460))
            rows = counts.map { [Stand(department: $0.department, columns: columns)] }
            return
        }
        func columnRange(narrowest: CGFloat) -> ClosedRange<Int> { 1...max(1, Int(size.width / (narrowest * textScale))) }
        if isPlain {
            columns = columnRange(narrowest: 300).upperBound
            rows = Self.rows(counts, columns: columns, line: 56 * textScale).rows
            return
        }
        for image in Self.imageHeights {
            let scale = Self.nameScale(image)
            let line = image + (30 * scale + 22) * textScale + 24
            // Breite Waren brauchen mehr als ihre Höhe, lange Namen auch.
            for columns in columnRange(narrowest: max(168, image * 1.2 + 44)).reversed() {
                let best = Self.rows(counts, columns: columns, line: line)
                if fill(best, columns: columns, scale: scale, height: size.height) {
                    imageHeight = image
                    return
                }
            }
        }
        for scale in stride(from: CGFloat(1.5), through: 1, by: -0.1) {
            let columns = columnRange(narrowest: denseWidth * scale).upperBound
            if fill(Self.rows(counts, columns: columns, line: 66 * scale * textScale), columns: columns, scale: scale, height: size.height) { return }
        }
        // Passt nicht ins Fenster: Dann wird gescrollt.
        columns = columnRange(narrowest: denseWidth).upperBound
        rows = Self.rows(counts, columns: columns, line: 66 * textScale).rows
    }

    /// Nimmt die Aufteilung, wenn sie passt, und verteilt den übrigen Platz auf die Reihen.
    private mutating func fill(
        _ result: (rows: [[Stand]], heights: [CGFloat], height: CGFloat), columns: Int, scale: CGFloat, height: CGFloat
    ) -> Bool {
        guard result.height <= height else { return false }
        (rows, self.columns, self.scale) = (result.rows, columns, scale)
        let extra = (height - result.height) / CGFloat(result.rows.count)
        rowHeights = result.heights.map { $0 + extra }
        return true
    }

    /// Zusammenhängende Reihen mit kleinster Gesamthöhe. Leere Plätze kosten ein wenig, damit keine Einzelware eine Reihe allein füllt.
    private static func rows(_ counts: [(department: Department, count: Int)], columns: Int, line: CGFloat) -> (rows: [[Stand]], heights: [CGFloat], height: CGFloat) {
        var best: [(cost: CGFloat, heights: [CGFloat], rows: [[Stand]])] = [(0, [], [])]
        for end in 1...counts.count {
            var choice: (cost: CGFloat, heights: [CGFloat], rows: [[Stand]])?
            for start in max(0, end - columns)..<end {
                let part = counts[start..<end]
                let widths = widths(part.map(\.count), columns: columns)
                let lines = zip(part, widths).map { lineCount($0.count, $1) }.max() ?? 1
                let height = titleHeight + CGFloat(lines) * line
                let empty = lines * columns - part.reduce(0) { $0 + $1.count }
                let cost = best[start].cost + height + CGFloat(empty) * line * 0.12
                if choice.map({ cost < $0.cost }) ?? true {
                    let row = zip(part, widths).map { Stand(department: $0.department, columns: $1) }
                    choice = (cost, best[start].heights + [height], best[start].rows + [row])
                }
            }
            if let choice { best.append(choice) }
        }
        let result = best[counts.count]
        return (result.rows, result.heights, result.heights.reduce(0, +))
    }

    /// Jede weitere Spalte geht an den Stand, der gerade am vollsten ist.
    private static func widths(_ counts: [Int], columns: Int) -> [Int] {
        var widths = counts.map { _ in 1 }
        for _ in counts.count..<max(columns, counts.count) {
            let fullest = counts.indices.max { Double(counts[$0]) / Double(widths[$0]) < Double(counts[$1]) / Double(widths[$1]) }
            if let fullest { widths[fullest] += 1 }
        }
        return widths
    }

    private static func lineCount(_ count: Int, _ columns: Int) -> Int { max(1, (count + columns - 1) / columns) }
}
