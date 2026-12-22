import MarktstandDesign
import MarktstandStore
import SwiftUI

struct WatchRootView: View {
    @Bindable var model: WatchModel

    var body: some View {
        NavigationStack {
            if let list = model.current, let library = model.library {
                WatchListView(model: model, list: list, baseLibrary: library).id(list.id)
            } else if model.overview?.lists.isEmpty == true {
                WatchSetupView(model: model)
            } else {
                ProgressView()
            }
        }
        .alert("Hinweis", isPresented: Binding { model.message != nil } set: { if !$0 { model.message = nil } }) {
        } message: { Text(model.message ?? "") }
    }
}

/// Noch keine Liste auf der Uhr. Angelegt wird erst, wenn feststeht, dass iCloud keine hat.
private struct WatchSetupView: View {
    let model: WatchModel

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                if model.canCreateList {
                    ItemImage(.placeholder, size: 72)
                    Text(model.isSignedOut
                        ? "Ohne iCloud bleibt deine Liste nur auf dieser Uhr." : "In iCloud ist noch keine Liste.")
                    Button("Liste anlegen") { model.perform { try model.store.ensureList(named: "Einkauf") } }
                } else if model.isUnreachable {
                    Text("iCloud ist gerade nicht erreichbar. Deine Listen erscheinen, sobald die Uhr online ist.")
                    Button("Erneut versuchen", action: model.sync)
                } else {
                    ProgressView()
                    Text("Deine Listen kommen aus iCloud.")
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }
}

/// Liste wechseln. Anlegen, Umbenennen und Teilen bleiben auf dem iPhone.
struct WatchListPicker: View {
    let model: WatchModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(model.lists) { list in
            Button {
                model.currentID = list.id
                dismiss()
            } label: {
                HStack {
                    VStack(alignment: .leading) {
                        Text(list.state.name).font(.headline)
                        Text(countText(model.openCounts?[list.id] ?? 0)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if list.id == model.current?.id { Image(systemName: "checkmark") }
                }
            }
            .accessibilityAddTraits(list.id == model.current?.id ? .isSelected : [])
        }
        .navigationTitle("Listen")
    }
}
