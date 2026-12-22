import CloudKit
import MarktstandStore
import SwiftUI

@main
struct MarktstandApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            switch delegate.model {
            case .success(let model): RootView(model: model)
            case .failure:
                ContentUnavailableView(
                    "Datenbank nicht lesbar", systemImage: "exclamationmark.triangle",
                    description: Text("Deine Listen wurden nicht verändert. Starte die App neu oder aktualisiere sie."))
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard case .success(let model) = delegate.model else { return }
            switch phase {
            case .active:
                model.sync()
                model.checkAccount()
            case .background: model.syncInBackground()
            default: break
            }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Hier statt in einer Ansicht: Eine stille Mitteilung startet die App auch ohne Oberfläche.
    let model = Result { try AppModel() }

    /// `UIApplication.shared.delegate` ist SwiftUIs eigenes Objekt, nicht dieses.
    private(set) static var shared: AppDelegate?

    override init() {
        super.init()
        Self.shared = self
    }

    func application(
        _ application: UIApplication, configurationForConnecting session: UISceneSession, options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: session.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

/// Nimmt nur Einladungen entgegen, das Fenster verwaltet SwiftUI.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        // Kaltstart über den Link.
        if let metadata = options.cloudKitShareMetadata { accept(metadata) }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        accept(metadata)
    }

    private func accept(_ metadata: CKShare.Metadata) {
        guard case .success(let model) = AppDelegate.shared?.model else { return }
        model.accept(metadata)
    }
}
