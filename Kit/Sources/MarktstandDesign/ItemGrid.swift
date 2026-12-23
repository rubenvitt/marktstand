import SwiftUI

/// Zwei Spalten ohne Rahmen. Was bei 85 % nicht in seine Spalte passt oder `spansGridRow()` trägt,
/// bekommt die ganze Reihe. Ab AX1 eine Ware je Reihe.
public struct ItemGrid: Layout {
    static let minimumScale: CGFloat = 0.85
    static let trailing: CGFloat = 14

    /// Für zwei Einzelwaren verschiedener Abteilungen: Spalten halten, auch wenn ein Name umbrechen muss.
    var keepsColumns = false

    public init() {}

    init(keepsColumns: Bool) { self.keepsColumns = keepsColumns }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 402, height: 0)).width
        return CGSize(width: width, height: frames(in: width, subviews).map(\.maxY).max() ?? 0)
    }

    public func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        for (subview, frame) in zip(subviews, frames(in: bounds.width, subviews)) {
            let isOnTop = subview[HasImageOnTop.self]
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + (isOnTop ? frame.minY : frame.maxY)),
                anchor: isOnTop ? .topLeading : .bottomLeading,
                proposal: ProposedViewSize(width: frame.width, height: nil))
        }
    }

    /// Alle Rahmen einer Reihe sind gleich hoch, damit die Waren auf einer Standlinie stehen.
    private func frames(in width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        let second = Metrics.secondColumn(in: width)
        let columns = [
            (x: Metrics.margin, width: second - Metrics.margin - 12),
            (x: second, width: width - second - Self.trailing),
        ]
        func fits(_ subview: LayoutSubview, _ column: Int) -> Bool {
            if keepsColumns { return true }
            if subview[SpansGridRow.self] { return false }
            let ideal = subview.sizeThatFits(.unspecified).width
            let available = columns[column].width
            return ideal <= Metrics.denseImage + (available - Metrics.denseImage) / Self.minimumScale
        }

        var frames: [CGRect] = []
        var y: CGFloat = 0
        var index = 0
        while index < subviews.count {
            let isPair = fits(subviews[index], 0) && index + 1 < subviews.count && fits(subviews[index + 1], 1)
            let row: [(x: CGFloat, width: CGFloat)]
            if isPair {
                row = columns
            } else if fits(subviews[index], 0) {
                row = [columns[0]]
            } else {
                row = [(Metrics.margin, width - Metrics.margin - Self.trailing)]
            }
            let height = zip(row, subviews.dropFirst(index).map(\.self))
                .map { $1.sizeThatFits(ProposedViewSize(width: $0.width, height: nil)).height }
                .max() ?? 0
            frames += row.map { CGRect(x: $0.x, y: y, width: $0.width, height: height) }
            y += height
            index += row.count
        }
        return frames
    }
}

private struct SpansGridRow: LayoutValueKey {
    static let defaultValue = false
}

/// Steht das Bild über dem Text, hält oben die Standlinie, auch wenn der Nachbar eine Zeile mehr hat.
struct HasImageOnTop: LayoutValueKey {
    static let defaultValue = false
}

extension View {
    public func spansGridRow(_ spans: Bool = true) -> some View {
        layoutValue(key: SpansGridRow.self, value: spans)
    }
}
