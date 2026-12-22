import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// iPad und Mac: Seitenleiste, Inspector und mehrere Fenster. Steht beim Start fest und wechselt nie mit der Fensterbreite,
/// sonst verlöre die Liste beim Verkleinern ihre Eingabe.
@MainActor let hasSidebar: Bool = {
    #if os(iOS)
    UIDevice.current.userInterfaceIdiom == .pad
    #else
    true
    #endif
}()

/// Für Sätze wie „nur auf diesem iPad“.
@MainActor let deviceName: String = {
    #if os(iOS)
    UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    #else
    "Mac"
    #endif
}()

/// Verbindet die Liste mit dem Artikel im Inspector. Als Blatt fehlt sie, dort speichert das Schließen.
@MainActor
final class InspectorLink {
    let close: () -> Void
    /// Schreibt offene Eingaben sofort. Vor dem Löschen nötig: Später gespeichert, holten sie den Artikel zurück.
    var commit: () -> Void = {}

    init(close: @escaping () -> Void) { self.close = close }
}

extension EnvironmentValues {
    @Entry var inspectorLink: InspectorLink?
}
