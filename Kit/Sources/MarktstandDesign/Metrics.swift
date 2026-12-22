import SwiftUI

/// Maße des Entwurfs bei 402 pt Breite.
public enum Metrics {
    public static let margin: CGFloat = 20
    /// So weit läuft eine Fläche unter die nächste.
    static let underlap: CGFloat = 30
    static let overscroll: CGFloat = 1000
    static let denseImage: CGFloat = 60
    static let accessibilityImage: CGFloat = 104
    public static let barHeight: CGFloat = 54
    public static let barHorizontalMargin: CGFloat = 16
    /// Abstand der Leiste vom unteren Bildschirmrand.
    public static let barBottomMargin: CGFloat = 30
    /// Kleinstes Ziel im Einkaufsmodus.
    public static let shoppingTarget: CGFloat = 60
    static let currentCheck: CGFloat = 88

    /// 214 bei 402 pt Breite.
    static func secondColumn(in width: CGFloat) -> CGFloat { width / 2 + 13 }
}
