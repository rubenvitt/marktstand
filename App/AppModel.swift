import CloudKit
import MarktstandCore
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
    /// Katalog samt eigenen Artikeln, Korrekturen und Käufen. `nil` nur in den ersten Millisekunden.
    private(set) var library: ArticleLibrary?
    /// Nach `articleKey`, auch wenn die Anzeige ausgeschaltet ist.
    private(set) var prices: [String: Price] = [:]
    var showsPrices: Bool { didSet { UserDefaults.standard.set(showsPrices, forKey: Self.showsPricesKey) } }
    nonisolated static let showsPricesKey = "showsPrices"
    /// Für alles, was Preise zeigt.
    var visiblePrices: [String: Price] { showsPrices ? prices : [:] }
    /// Erklärt in einem Satz, warum gerade nichts abgeglichen wird.
    private(set) var cloudNotice: String?

    init() throws {
        #if DEBUG
        store = try SampleData.openTestStore() ?? ListStore.open(appGroup: "group.dev.rubeen.marktstand")
        #else
        store = try ListStore.open(appGroup: "group.dev.rubeen.marktstand")
        #endif
        showsPrices = UserDefaults.standard.object(forKey: Self.showsPricesKey) as? Bool ?? true
        #if targetEnvironment(simulator)
        // shortcut: Unsignierte Builds stürzen bei `CKContainer` ab. Für iCloud im Simulator einen signierten Build unterscheiden.
        cloud = nil
        #else
        let transport = CloudKitTransport(containerIdentifier: "iCloud.dev.rubeen.marktstand")
        let coordinator = SyncCoordinator(store: store, transport: transport)
        cloud = (transport, coordinator)
        Task { await coordinator.start() }
        #endif
        let store = store
        smart = SmartQueue(
            store: store, coordinator: cloud?.coordinator,
            corrections: { (try? store.corrections()) ?? [:] }, icon: { Artwork.seedTexts[$0] })
        Task { await observeArticles() }
        Task { await observePrices() }
        checkAccount()
    }

    private func observeArticles() async {
        let store = store
        let base = await Task.detached(priority: .userInitiated) {
            do {
                return ArticleLibrary(catalog: try Catalog.bundled().items)
            } catch {
                store.addLog("Katalog nicht lesbar", error: error)
                return ArticleLibrary(catalog: [])
            }
        }.value
        do {
            for try await data in store.articleData() {
                library = await Task.detached(priority: .userInitiated) {
                    base.updated(knownNames: data.knownNames, corrections: data.corrections, usage: data.usage)
                }.value
            }
        } catch {
            store.addLog("Artikelwissen nicht lesbar", error: error)
            library = library ?? base
        }
    }

    private func observePrices() async {
        do {
            for try await new in store.prices() { prices = new }
        } catch { store.addLog("Preise nicht lesbar", error: error) }
    }

    func checkAccount() {
        guard let cloud else {
            cloudNotice = Self.signedOutNotice
            return
        }
        Task {
            cloudNotice = switch try? await cloud.transport.container.accountStatus() {
            case .available: nil
            case .noAccount: Self.signedOutNotice
            default: "iCloud ist gerade nicht erreichbar. Alles ist gespeichert und wird später abgeglichen."
            }
        }
    }

    private static let signedOutNotice =
        "Ohne iCloud-Anmeldung bleiben deine Listen nur auf diesem iPhone. Zum Teilen melde dich in den iOS-Einstellungen an."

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
        guard list.scope == .private else {
            message = "Einladen kann nur, wer die Liste angelegt hat."
            return nil
        }
        guard let cloud, cloudNotice == nil else {
            message = cloudNotice
            return nil
        }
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
