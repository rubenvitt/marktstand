import SwiftUI

@main
struct MarktstandMacApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @AppStorage(Preferences.menuBarKey) private var showsMenuBarExtra = true

    var body: some Scene {
        // Je Liste ein Fenster. macOS stellt Fenster samt Liste nach einem Neustart wieder her.
        WindowGroup(id: MainWindow.id, for: String.self) { $listID in
            withModel { MainWindow(model: $0, lists: $1, listID: $listID).marketLook($0) }
        }
        .defaultSize(width: 1120, height: 780)
        .windowToolbarStyle(.unified)
        .windowResizability(.contentMinSize)
        .commands { MenuCommands() }

        Settings { withModel { model, _ in SettingsWindow(model: model) } }

        MenuBarExtra("Einkaufsliste", systemImage: "basket", isInserted: $showsMenuBarExtra) {
            withModel { QuickAdd(model: $0, lists: $1, showsList: true).marketLook($0, asks: false) }
        }
        .menuBarExtraStyle(.window)
    }

    @ViewBuilder private func withModel(@ViewBuilder _ content: (AppModel, Lists) -> some View) -> some View {
        if case .success(let model) = AppDelegate.model, let lists = AppDelegate.lists {
            content(model, lists)
        } else {
            ContentUnavailableView(
                "Datenbank nicht lesbar", systemImage: "exclamationmark.triangle",
                description: Text("Deine Listen wurden nicht verändert. Starte die App neu oder aktualisiere sie."))
        }
    }
}
