import CloudKit
import MarktstandDesign
import MarktstandStore
import SwiftUI

@MainActor @Observable
final class AppModel {
    let store: ListStore
    /// `nil` ohne iCloud-Berechtigung, dann bleibt alles lokal.
    let cloud: (transport: CloudKitTransport, coordinator: SyncCoordinator)?
    /// Bilder und Abteilungen für unbekannte Artikel, siehe docs/schluessel.md.
    let smart: SmartQueue
    var message: String?

    init() throws {
        store = try ListStore.open(appGroup: "group.dev.rubeen.marktstand")
        #if targetEnvironment(simulator)
        // shortcut: Unsignierte Builds stürzen bei `CKContainer` ab. Für iCloud im Simulator einen signierten Build unterscheiden.
        cloud = nil
        #else
        let transport = CloudKitTransport(containerIdentifier: "iCloud.dev.rubeen.marktstand")
        let coordinator = SyncCoordinator(store: store, transport: transport)
        cloud = (transport, coordinator)
        Task { await coordinator.start() }
        #endif
        smart = SmartQueue(store: store, coordinator: cloud?.coordinator, icon: { Artwork.seedTexts[$0] })
    }

    /// Führt eine lokale Änderung aus und zeigt Fehler an, statt sie zu verschlucken.
    func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch StoreError.notWritable {
            message = "Diese Liste ist schreibgeschützt."
        } catch {
            message = "Die Änderung wurde nicht gespeichert."
        }
    }

    func sync() {
        guard let cloud else { return }
        Task {
            await cloud.coordinator.syncNow()
            // Inzwischen kann die App im Hintergrund sein, dann soll kein bezahlter Aufruf mehr beginnen.
            if UIApplication.shared.applicationState != .background { await smart.start() }
        }
    }

    /// Der letzte Haken vor dem Einstecken des iPhones soll noch hinausgehen.
    func syncInBackground() {
        guard let cloud else { return }
        let application = UIApplication.shared
        var identifier = UIBackgroundTaskIdentifier.invalid
        func end() {
            application.endBackgroundTask(identifier)
            identifier = .invalid
        }
        identifier = application.beginBackgroundTask { end() }
        Task {
            async let stopped: Void = smart.suspend()
            await cloud.coordinator.syncNow()
            await stopped
            end()
        }
    }

    func accept(_ metadata: CKShare.Metadata) {
        guard let cloud else { return }
        Task {
            do {
                try await cloud.transport.accept(metadata, coordinator: cloud.coordinator)
            } catch {
                store.addLog("Einladung nicht angenommen", error: error)
                message = "Die Einladung ließ sich nicht annehmen. Öffne den Link noch einmal, sobald du online bist."
            }
        }
    }

    func share(for list: ShoppingList) async -> CKShare? {
        guard let cloud else { return nil }
        do {
            return try await cloud.transport.share(listID: list.id, coordinator: cloud.coordinator)
        } catch {
            store.addLog("Teilen fehlgeschlagen", error: error)
            message = "Teilen ist gerade nicht möglich. Prüfe Internet und iCloud-Anmeldung."
            return nil
        }
    }

    func discardEngineState() {
        guard let cloud else { return }
        Task { await cloud.coordinator.discardEngineState() }
    }

    /// Attrappe statt eines bezahlten Modells, langsam genug für zwei gleichzeitige Versuche.
    func testClaim(article: String, in list: ShoppingList) {
        guard let cloud else { return }
        Task {
            do {
                let outcome = try await cloud.coordinator.enrich(.image, article: article, listID: list.id) {
                    try await Task.sleep(for: .seconds(5))
                    return "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"
                }
                message = switch outcome {
                case .done: "Ergebnis liegt vor. Das Protokoll zeigt, wer den Claim gewonnen hat."
                case .waiting: "Ein anderes Gerät erzeugt gerade. Kein eigener Aufruf."
                case .unavailable: "Die Liste ist noch nicht in iCloud oder schreibgeschützt."
                }
            } catch {
                store.addLog("Claim fehlgeschlagen", error: error)
                message = "Claim fehlgeschlagen."
            }
        }
    }
}
