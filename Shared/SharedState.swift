import Foundation
import MarktstandDesign
import MarktstandStore
import WidgetKit

let appGroup = "group.dev.rubeen.marktstand"

/// Was App und Widget außer der Datenbank teilen.
enum SharedState {
    static let currentListKey = "currentList"
    // `UserDefaults` ist selbst threadsicher.
    nonisolated(unsafe) static let defaults = UserDefaults(suiteName: appGroup) ?? .standard

    /// Zuletzt geöffnete Liste.
    static var currentList: String? { defaults.string(forKey: currentListKey) }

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

extension Artwork {
    static func of(_ source: ArtworkSource?) -> Artwork {
        switch source {
        case .catalog(let id): .seed(id) ?? .placeholder
        case .drawn(let svg): .svg(svg) ?? .placeholder
        case nil: .placeholder
        }
    }
}
