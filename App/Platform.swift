#if os(macOS)
import AppKit
import Security
#else
import UIKit
#endif
import MarktstandStore

/// Was iPhone, iPad und Mac verschieden machen, damit `AppModel` für alle gilt.
@MainActor enum Platform {
    #if os(macOS)
    static let device = "Mac"
    static let systemSettings = "Systemeinstellungen"
    /// Ein Mac hält Apps nicht an.
    static let isInBackground = false

    /// `CKContainer` beendet die App ohne Berechtigung, also in jedem lokal signierten Build. Erfundene Einkäufe gehen nie in ein echtes Konto.
    static var canUseCloud: Bool {
        guard UserDefaults.standard.string(forKey: "testStore") == nil, let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-services" as CFString, nil) != nil
    }

    /// Im Container der App: Ohne Widgets braucht es keine App Group (docs/mac.md).
    static func openStore() throws -> ListStore { try ListStore(directory: .applicationSupportDirectory.appending(path: "Database")) }

    /// Verhindert App Nap, bis das Ergebnis aufgerufen wird.
    static func beginBackgroundTime() -> @MainActor () -> Void {
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Einkaufsliste abgleichen")
        return { ProcessInfo.processInfo.endActivity(activity) }
    }
    #else
    static let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    static let systemSettings = device == "iPad" ? "iPad-Einstellungen" : "iOS-Einstellungen"
    static var isInBackground: Bool { UIApplication.shared.applicationState == .background }

    #if targetEnvironment(simulator)
    // shortcut: Unsignierte Builds stürzen bei `CKContainer` ab. Für iCloud im Simulator einen signierten Build unterscheiden.
    static let canUseCloud = false
    #else
    static let canUseCloud = true
    #endif

    static func openStore() throws -> ListStore { try ListStore.open(appGroup: appGroup) }

    /// Bittet iOS um Laufzeit, bis das Ergebnis aufgerufen wird oder die Zeit abläuft.
    static func beginBackgroundTime() -> @MainActor () -> Void {
        let application = UIApplication.shared
        var identifier = UIBackgroundTaskIdentifier.invalid
        func end() {
            application.endBackgroundTask(identifier)
            identifier = .invalid
        }
        identifier = application.beginBackgroundTask { end() }
        return end
    }
    #endif
}
