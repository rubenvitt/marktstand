import SwiftUI

/// Bewegung nach Entwurf. Mit „Bewegung reduzieren“ bleibt nur das Überblenden.
public enum Motion {
    /// Ware fällt aus der Reihe oder springt in die Liste.
    static let leave = Animation.easeIn(duration: 0.25)
    static let fade = Animation.easeInOut(duration: 0.25)
    /// So lange nach dem letzten Tipp warten Wachsen und Zuklappen.
    public static let settleDelay = Duration.milliseconds(800)

    /// Für `withAnimation` und `animation(_:value:)`, wenn sich Plätze oder Größen ändern.
    /// `nil` bei reduzierter Bewegung: Dann springt das Layout, und nur `itemGrowth` blendet.
    public static func layout(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(duration: 0.35)
    }

    /// Übergang für den Artikel, der zum aktuellen wird.
    public static func itemGrowth(reduceMotion: Bool) -> AnyTransition {
        reduceMotion
            ? .opacity.animation(fade)
            : .scale(scale: 0.6, anchor: .leading).combined(with: .opacity)
    }
}

/// Haptik je Handlung. Die Artikel lösen ihre selbst aus, und nur beim Antippen, nie durch iCloud.
public enum Haptics {
    public static let check = SensoryFeedback.impact(weight: .medium)
    public static let add = SensoryFeedback.impact(flexibility: .soft)
    public static let takeBack = SensoryFeedback.impact(weight: .light, intensity: 0.6)
    /// Für den Bildschirm: letzter Artikel einer Abteilung oder des Einkaufs.
    public static let departmentDone = SensoryFeedback.success
}
