import CloudKit
import MarktstandCore
import MarktstandStore
import SwiftUI
import WidgetKit

/// Eigene Datenbank und eigener Abgleich der Uhr. Erzeugt nichts mit Modellen und kennt keine Schlüssel.
@MainActor @Observable
final class WatchModel {
    let store: ListStore
    private let cloud: (transport: CloudKitTransport, coordinator: SyncCoordinator)?
    private(set) var library: ArticleLibrary?
    /// `nil` nur in den ersten Millisekunden.
    private(set) var overview: ListOverview?
    /// `nil`, bis die Datenbank geantwortet hat.
    private(set) var openCounts: [String: Int]?
    private(set) var isSignedOut = false
    /// Der erste Abgleich endete ohne Antwort von iCloud.
    private(set) var isUnreachable = false
    var message: String?
    var currentID = UserDefaults.standard.string(forKey: "currentList") ?? "" {
        didSet {
            UserDefaults.standard.set(currentID, forKey: "currentList")
            publishOpenCount()
        }
    }

    var lists: [ShoppingList] { overview?.lists ?? [] }
    var current: ShoppingList? { lists.first { $0.id == currentID } ?? lists.first }
    /// Vorher könnte iCloud noch Listen haben, dann entstünde eine zweite.
    var canCreateList: Bool { isSignedOut || overview?.isFetched == true }

    init() throws {
        #if DEBUG
        store = try SampleData.openTestStore() ?? ListStore.open(appGroup: "group.dev.rubeen.marktstand")
        #else
        store = try ListStore.open(appGroup: "group.dev.rubeen.marktstand")
        #endif
        #if targetEnvironment(simulator)
        // shortcut: Unsignierte Builds stürzen bei `CKContainer` ab. Für iCloud im Simulator einen signierten Build unterscheiden.
        cloud = nil
        // `-waiting YES` zeigt den Ladezustand.
        isSignedOut = !UserDefaults.standard.bool(forKey: "waiting")
        #else
        let transport = CloudKitTransport(containerIdentifier: "iCloud.dev.rubeen.marktstand")
        let coordinator = SyncCoordinator(store: store, transport: transport)
        cloud = (transport, coordinator)
        Task {
            await coordinator.start()
            await updateReachability()
        }
        Task {
            await updateAccount()
            // Hängt der erste Abgleich, soll die Uhr das sagen, statt endlos zu drehen.
            try? await Task.sleep(for: .seconds(10))
            isUnreachable = overview?.isFetched != true
        }
        #endif
        Task { await observeLists() }
        Task { await observeOpenCounts() }
        Task { for await new in store.libraries() { library = new } }
    }

    // MARK: - Beobachten

    private func observeLists() async {
        do {
            for try await new in store.overview() {
                overview = new
                publishOpenCount()
            }
        } catch {
            store.addLog("Listen nicht lesbar", error: error)
            message = "Deine Listen lassen sich gerade nicht lesen. Starte die App neu."
        }
    }

    private func observeOpenCounts() async {
        do {
            for try await new in store.openCounts() {
                openCounts = new
                publishOpenCount()
            }
        } catch { store.addLog("Zahlen nicht lesbar", error: error) }
    }

    /// Für die Komplikation. Läuft auch, wenn eine stille Mitteilung die App im Hintergrund weckt.
    private func publishOpenCount() {
        // Erst wenn beides da ist, sonst zeigte das Zifferblatt bei jedem Start kurz „Nichts zu holen“.
        guard overview != nil, let openCounts, let defaults = OpenCount.defaults else { return }
        let count = current.flatMap { openCounts[$0.id] } ?? 0
        guard defaults.object(forKey: OpenCount.key) as? Int != count else { return }
        defaults.set(count, forKey: OpenCount.key)
        WidgetCenter.shared.reloadTimelines(ofKind: OpenCount.kind)
    }

    // MARK: - Abgleich

    func sync() {
        guard let cloud else { return }
        Task {
            await cloud.coordinator.syncNow()
            await updateReachability()
        }
    }

    private func updateAccount() async {
        guard let cloud else { return }
        isSignedOut = (try? await cloud.transport.container.accountStatus()) == .noAccount
    }

    private func updateReachability() async {
        await updateAccount()
        // Eine Anmeldung mitten im ersten Abgleich löst gleich noch einen aus.
        if overview?.isFetched != true { try? await Task.sleep(for: .seconds(3)) }
        isUnreachable = overview?.isFetched != true
    }

    /// watchOS kennt kein `beginBackgroundTask`. Der Block hält die App wach, bis er zurückkehrt.
    func syncInBackground() {
        guard let coordinator = cloud?.coordinator else { return }
        let finished = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "Einkaufsliste abgleichen") { isExpired in
            guard !isExpired else {
                finished.signal()
                return
            }
            Task {
                await coordinator.syncNow()
                finished.signal()
            }
            finished.wait()
        }
    }

    // MARK: - Handlungen

    /// Führt eine lokale Änderung aus und zeigt Fehler an, statt sie zu verschlucken.
    @discardableResult
    func perform(_ action: () throws -> Void) -> Bool {
        do {
            try action()
            return true
        } catch StoreError.notWritable {
            message = "Diese Liste ist schreibgeschützt."
        } catch {
            message = "Die Änderung wurde nicht gespeichert."
        }
        return false
    }
}
