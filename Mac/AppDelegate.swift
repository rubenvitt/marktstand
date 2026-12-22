import AppKit
import CloudKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Eine je Prozess, auch wenn ein Intent vor der Oberfläche kommt.
    static let model = Result { try AppModel() }
    static let lists = (try? model.get()).map { Lists($0) }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard case .success(let model) = Self.model else { return }
        // Der Abgleich holt Änderungen anderer nach einer stillen Mitteilung. Ohne Berechtigung meldet das nur einen Fehler.
        if model.cloud != nil { NSApp.registerForRemoteNotifications() }
        HotKey.shared.update()
        #if DEBUG
        DebugScript.run()
        #endif
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard case .success(let model) = Self.model else { return }
        model.sync()
        model.checkAccount()
    }

    /// Der letzte Eintrag soll noch hinausgehen, aber niemand wartet deshalb lange auf das Beenden. Gespeichert ist er längst.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard case .success(let model) = Self.model, let cloud = model.cloud else { return .terminateNow }
        Task {
            await withTaskGroup { group in
                group.addTask { await cloud.coordinator.syncNow() }
                group.addTask { try? await Task.sleep(for: .seconds(2)) }
                await group.next()
                group.cancelAll()
                // Nicht auf den Rest der Gruppe warten.
                await MainActor.run { sender.reply(toApplicationShouldTerminate: true) }
            }
        }
        return .terminateLater
    }

    func application(_ application: NSApplication, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        guard case .success(let model) = Self.model else { return }
        model.accept(metadata)
    }
}

/// Einstellungen, die es nur am Mac gibt.
enum Preferences {
    static let menuBarKey = "showsMenuBarExtra"
    static let hotKeyKey = "usesHotKey"
    static let zoomKey = "zoom"
    static let zooms = [0.8, 0.9, 1, 1.15, 1.3, 1.5, 1.75, 2]
}
