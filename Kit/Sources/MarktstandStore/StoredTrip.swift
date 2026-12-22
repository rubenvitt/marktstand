import Foundation

/// Der laufende Einkauf übersteht das Beenden der App.
public enum StoredTrip {
    private static func key(_ listID: String) -> String { "trip-\(listID)" }

    public static func load(for listID: String) -> ShoppingTrip? {
        UserDefaults.standard.data(forKey: key(listID)).flatMap { try? JSONDecoder().decode(ShoppingTrip.self, from: $0) }
    }

    public static func save(_ trip: ShoppingTrip) { save(trip, for: trip.listID) }

    public static func save(_ trip: ShoppingTrip?, for listID: String) {
        UserDefaults.standard.set(trip.flatMap { try? JSONEncoder().encode($0) }, forKey: key(listID))
    }
}

extension ShoppingTrip {
    /// Nach vier Stunden ist es ein neuer Einkauf.
    public var isRecent: Bool { startedAt.timeIntervalSinceNow > -4 * 3600 }
}
