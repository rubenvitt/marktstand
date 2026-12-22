import MarktstandStore

/// Immer der Store der laufenden App: An einer zweiten Verbindung gingen Oberfläche und Abgleich vorbei.
enum IntentHost {
    @MainActor static func read<T: Sendable>(_ action: @Sendable (ListStore) throws -> T) async throws -> T {
        try action(AppDelegate.model.get().store)
    }

    @MainActor static func write<T: Sendable>(_ action: @Sendable (ListStore) throws -> T) async throws -> T {
        try AppDelegate.model.get().performIntent(action)
    }
}
