import SwiftUI

/// Abschnitt „Preise“ der Einstellungen.
struct PriceSettings: View {
    @Bindable var model: AppModel
    @State private var asksToDelete = false

    var body: some View {
        Section {
            Toggle("Preise anzeigen", isOn: $model.showsPrices)
            Button("Alle Preise löschen", role: .destructive) { asksToDelete = true }
                .disabled(model.prices.isEmpty)
                .confirmationDialog("Alle Preise löschen?", isPresented: $asksToDelete, titleVisibility: .visible) {
                    Button("Löschen", role: .destructive) { model.perform { try model.store.deleteAllPrices() } }
                } message: {
                    Text("Das lässt sich nicht rückgängig machen. Deine Listen bleiben.")
                }
                .messageAlert(model)
        } header: {
            Text("Preise")
        } footer: {
            Text("Preise trägst du selbst am Artikel ein. Sie bleiben auf diesem \(Platform.device), auch wenn du die Anzeige ausschaltest.")
        }
    }
}
