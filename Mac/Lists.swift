import MarktstandStore
import SwiftUI

/// Alle Listen, einmal je App. Welche davon zu sehen ist, entscheidet jedes Fenster selbst.
@MainActor @Observable
final class Lists {
    private let model: AppModel
    private(set) var all: [ShoppingList] = []
    private(set) var counts: [String: Int] = [:]
    /// Wer gerade eine Einladung angenommen hat, will diese Liste sehen.
    private(set) var joined: String?
    /// Noch keine Liste da, iCloud antwortet aber noch.
    private(set) var isWaiting = false

    init(_ model: AppModel) {
        self.model = model
        Task { await observeLists() }
        Task { await observeCounts() }
    }

    /// Die gewünschte oder, ohne sie, die zuletzt gezeigte.
    func list(_ id: String?) -> ShoppingList? {
        all.first { $0.id == id } ?? all.first { $0.id == SharedState.currentList } ?? all.first
    }

    private func observeLists() async {
        do {
            for try await overview in model.store.overview() {
                let new = overview.lists
                isWaiting = new.isEmpty
                if new.isEmpty {
                    Task { await ensureList(isFetched: overview.isFetched) }
                    // Die alten bleiben stehen, bis die neue Standardliste da ist.
                    continue
                }
                if !all.isEmpty { joined = new.first { list in list.scope == .shared && !all.contains { $0.id == list.id } }?.id ?? joined }
                all = new
            }
        } catch {
            model.store.addLog("Listen nicht lesbar", error: error)
            model.message = "Deine Listen lassen sich gerade nicht lesen. Starte die App neu."
        }
    }

    private func ensureList(isFetched: Bool) async {
        if !isFetched {
            for await isReady in Observations({ [model] in model.canStartWithoutCloud }) where isReady { break }
        }
        // Tut nichts, falls inzwischen Listen eingetroffen sind.
        model.perform { try model.store.ensureList(named: "Einkauf") }
    }

    private func observeCounts() async {
        do {
            for try await new in model.store.openCounts() { counts = new }
        } catch { model.store.addLog("Zahlen nicht lesbar", error: error) }
    }
}
