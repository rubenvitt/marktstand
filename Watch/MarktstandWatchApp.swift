import MarktstandStore
import SwiftUI
import WatchKit

@main
struct MarktstandWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: WatchDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            switch delegate.model {
            case .success(let model):
                #if DEBUG
                // `-alwaysOn YES` zeigt die abgedunkelte Ansicht, `simctl` kann sie nicht einschalten.
                if UserDefaults.standard.bool(forKey: "alwaysOn") {
                    WatchRootView(model: model).environment(\.isLuminanceReduced, true)
                } else {
                    WatchRootView(model: model)
                }
                #else
                WatchRootView(model: model)
                #endif
            case .failure:
                ContentUnavailableView(
                    "Datenbank nicht lesbar", systemImage: "exclamationmark.triangle",
                    description: Text("Deine Listen wurden nicht verändert. Starte die App neu oder aktualisiere sie."))
            }
        }
        .onChange(of: scenePhase) { old, phase in
            guard case .success(let model) = delegate.model else { return }
            switch phase {
            // Auch beim Senken des Handgelenks: Der letzte Haken soll hinaus, solange die App noch vorn ist.
            case .active: model.sync()
            case .inactive where old == .active: model.sync()
            case .background: model.syncInBackground()
            default: break
            }
        }
    }
}

final class WatchDelegate: NSObject, WKApplicationDelegate {
    /// Hier statt in einer Ansicht: Eine stille Mitteilung startet die App auch ohne Oberfläche.
    let model = Result { try WatchModel() }
}
