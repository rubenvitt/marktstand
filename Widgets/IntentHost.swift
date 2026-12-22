import MarktstandStore

/// Kurzer Zugriff aus dem Widget-Prozess, ohne Migration und ohne Abgleich.
enum IntentHost {
    static func read<T: Sendable>(_ action: @escaping @Sendable (ListStore) throws -> T) async throws -> T {
        try await ListStore.withExisting(appGroup: appGroup, action)
    }

    static func write(_ action: @escaping @Sendable (ListStore) throws -> Void) async throws {
        try await read(action)
        ListStore.announceExternalChange()
        // Von selbst lädt WidgetKit nur das angetippte Widget neu.
        reloadWidgets()
    }
}
