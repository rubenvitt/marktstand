import Foundation
import MarktstandDesign
import MarktstandStore
import WidgetKit

let appGroup = "group.dev.rubeen.marktstand"

/// Was App und Widget außer der Datenbank teilen.
enum SharedState {
    static let currentListKey = "currentList"
    static let lookKey = "look"
    // `UserDefaults` ist selbst threadsicher.
    #if os(macOS)
    /// Ohne Widgets braucht der Mac keine App Group, und schon der Zugriff darauf löste eine Rückfrage des Systems aus.
    nonisolated(unsafe) static let defaults = UserDefaults.standard
    #else
    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: appGroup) ?? .standard
    #endif

    /// Zuletzt geöffnete Liste.
    static var currentList: String? { defaults.string(forKey: currentListKey) }

    /// `nil`, solange niemand gewählt hat. Gilt nur für dieses Gerät.
    static var look: MarketLook? {
        get {
            #if DEBUG
            // Tests sehen „Bunt“, `-look plain` oder mit `-look ask` die Frage vom ersten Start.
            if UserDefaults.standard.string(forKey: "testStore") != nil {
                return MarketLook(rawValue: UserDefaults.standard.string(forKey: lookKey) ?? MarketLook.colorful.rawValue)
            }
            #endif
            return defaults.string(forKey: lookKey).flatMap(MarketLook.init)
        }
        set { defaults.set(newValue?.rawValue, forKey: lookKey) }
    }

    static func url(forList id: String) -> URL? { URL(string: "marktstand://list/\(id)") }

    static func listID(from url: URL) -> String? {
        url.scheme == "marktstand" && url.host() == "list" ? url.lastPathComponent : nil
    }
}

func reloadWidgets() { WidgetCenter.shared.reloadAllTimelines() }

/// Der laufende Einkauf übersteht das Beenden der App.
enum StoredTrip {
    private static func key(_ listID: String) -> String { "trip-\(listID)" }

    static func load(for listID: String) -> ShoppingTrip? {
        SharedState.defaults.data(forKey: key(listID)).flatMap { try? JSONDecoder().decode(ShoppingTrip.self, from: $0) }
    }

    static func active(for listID: String) -> ShoppingTrip? {
        load(for: listID).flatMap { $0.isActive && $0.isRecent ? $0 : nil }
    }

    static func save(_ trip: ShoppingTrip) { save(trip, for: trip.listID) }

    static func save(_ trip: ShoppingTrip?, for listID: String) {
        SharedState.defaults.set(trip.flatMap { try? JSONEncoder().encode($0) }, forKey: key(listID))
        reloadWidgets()
    }
}

extension ShoppingTrip {
    /// Nach vier Stunden ist es ein neuer Einkauf.
    var expiry: Date { startedAt.addingTimeInterval(4 * 3600) }
    var isRecent: Bool { expiry > .now }
}
