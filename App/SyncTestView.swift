import CloudKit
import MarktstandStore
import SwiftUI

/// Ungestalteter Testbildschirm für den Durchstich, siehe docs/durchstich.md. Weicht der echten Oberfläche.
struct SyncTestView: View {
    @Bindable var model: AppModel
    @State private var lists: [ShoppingList] = []
    @State private var newName = ""

    var body: some View {
        NavigationStack {
            List {
                Section("Listen") {
                    ForEach(lists) { list in
                        NavigationLink(value: list.id) {
                            VStack(alignment: .leading) {
                                Text(list.state.name)
                                Text(list.summary).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    HStack {
                        TextField("Neue Liste", text: $newName)
                        Button("Anlegen") {
                            model.perform { try model.store.createList(name: newName) }
                            newName = ""
                        }
                        .disabled(newName.isEmpty)
                    }
                }
                Section("Abgleich") {
                    if model.cloud == nil { Text("Ohne iCloud: Alles bleibt auf diesem Gerät.") }
                    Button("Jetzt abgleichen") { model.sync() }
                    Button("Engine-Zustand verwerfen", role: .destructive) { model.discardEngineState() }
                    NavigationLink("Protokoll") { LogView(store: model.store) }
                }
            }
            .navigationTitle("Durchstich")
            .navigationDestination(for: String.self) { id in
                if let list = lists.first(where: { $0.id == id }) {
                    ListTestView(model: model, list: list)
                } else {
                    ContentUnavailableView("Liste nicht mehr vorhanden", systemImage: "list.bullet")
                }
            }
        }
        .task {
            do {
                for try await lists in model.store.lists() { self.lists = lists }
            } catch { model.message = "Listen nicht lesbar." }
        }
        .alert("Hinweis", isPresented: Binding { model.message != nil } set: { if !$0 { model.message = nil } }) {
        } message: { Text(model.message ?? "") }
    }
}

private struct ListTestView: View {
    let model: AppModel
    let list: ShoppingList
    @Environment(\.dismiss) private var dismiss
    @State private var items: [Item] = []
    @State private var newItem = ""
    @State private var claimArticle = "Testbild 1"
    @State private var share: CKShare?
    @State private var isPreparingShare = false
    @State private var asksToLeave = false

    var body: some View {
        List {
            if list.status == .removed {
                Section {
                    Text("Du hast keinen Zugriff mehr auf diese Liste. Sie ist schreibgeschützt.")
                    Button("Als eigene Liste behalten") { leave(keepingCopy: true) }
                    Button("Entfernen", role: .destructive) { leave(keepingCopy: false) }
                }
            }
            Section("Artikel") {
                ForEach(items) { item in row(item) }
                HStack {
                    TextField("Neuer Artikel", text: $newItem)
                    Button("Hinzufügen") {
                        model.perform { try model.store.addItem(newItem, to: list.id) }
                        newItem = ""
                    }
                    .disabled(newItem.isEmpty)
                }
            }
            .disabled(!list.isWritable)

            if list.status == .active {
                Section("Test") {
                    if list.scope == .private {
                        Button(isPreparingShare ? "Freigabe wird vorbereitet …" : "Teilen") {
                            isPreparingShare = true
                            Task {
                                share = await model.share(for: list)
                                isPreparingShare = false
                            }
                        }
                        .disabled(isPreparingShare)
                    }
                    TextField("Artikel für den Claim", text: $claimArticle)
                    Button("Claim testen") { model.testClaim(article: claimArticle, in: list) }
                }
                .disabled(model.cloud == nil)
                Section {
                    Button(list.scope == .shared ? "Liste verlassen" : "Liste löschen", role: .destructive) { asksToLeave = true }
                }
            }
        }
        .navigationTitle(list.state.name)
        .task {
            do {
                for try await items in model.store.items(in: list.id) { self.items = items }
            } catch { model.message = "Artikel nicht lesbar." }
        }
        .sheet(isPresented: Binding { share != nil } set: { if !$0 { share = nil } }, onDismiss: model.sync) {
            if let share, let cloud = model.cloud { SharingView(share: share, container: cloud.transport.container, store: model.store) }
        }
        .confirmationDialog("Kopie behalten?", isPresented: $asksToLeave, titleVisibility: .visible) {
            Button("Kopie behalten") { leave(keepingCopy: true) }
            Button("Ohne Kopie", role: .destructive) { leave(keepingCopy: false) }
        } message: {
            Text(list.scope == .shared ? "Die anderen behalten die Liste." : "Die Liste verschwindet bei allen Beteiligten.")
        }
    }

    private func row(_ item: Item) -> some View {
        VStack(alignment: .leading) {
            HStack {
                Button(item.state.isOpen ? "Abhaken" : "Zurückholen", systemImage: item.state.isOpen ? "circle" : "checkmark.circle.fill") {
                    model.perform {
                        if item.state.isOpen {
                            try model.store.setChecked(itemID: item.id, round: item.state.round, in: list.id)
                        } else {
                            try model.store.reopen(itemID: item.id, in: list.id)
                        }
                    }
                }
                .labelStyle(.iconOnly)
                Text(item.state.name).strikethrough(!item.state.isOpen)
                Spacer()
                if item.isUnsent { Image(systemName: "icloud.slash").accessibilityLabel("Noch nicht gesendet") }
                Button("Weniger", systemImage: "minus") { changeAmount(item, by: -1) }.labelStyle(.iconOnly)
                Text(item.state.quantity.map { "\($0.amount.formatted()) \($0.unit ?? "")" } ?? "–")
                Button("Mehr", systemImage: "plus") { changeAmount(item, by: 1) }.labelStyle(.iconOnly)
            }
            .buttonStyle(.borderless)
            if item.isBlocked { Text("Nicht abgeglichen").font(.caption) }
            if let notice = item.notice {
                Button(notice) { model.perform { try model.store.dismissNotice(itemID: item.id, in: list.id) } }
                    .font(.caption).buttonStyle(.borderless).accessibilityHint("Blendet den Hinweis aus")
            }
        }
        .swipeActions {
            Button("Löschen", role: .destructive) {
                model.perform { try model.store.deleteItem(itemID: item.id, round: item.state.round, in: list.id) }
            }
        }
    }

    private func changeAmount(_ item: Item, by step: Decimal) {
        let amount = (item.state.quantity?.amount ?? 1) + step
        guard amount >= 1 else { return }
        model.perform { try model.store.setQuantity(Quantity(amount, item.state.quantity?.unit), itemID: item.id, in: list.id) }
    }

    private func leave(keepingCopy: Bool) {
        model.perform {
            if keepingCopy { try model.store.copyAsOwnList(list.id) }
            try model.store.leaveList(list.id)
            dismiss()
        }
    }
}

private struct LogView: View {
    let store: ListStore
    @State private var entries: [LogEntry] = []

    var body: some View {
        List(entries) { entry in
            VStack(alignment: .leading) {
                Text(entry.text)
                Text(entry.at, format: .dateTime.hour().minute().second()).font(.caption).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Protokoll")
        .task {
            do {
                for try await entries in store.log() { self.entries = entries }
            } catch { entries = [] }
        }
    }
}

private struct SharingView: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer
    let store: ListStore

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(title: share[CKShare.SystemFieldKey.title] as? String, store: store) }

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let title: String?
        let store: ListStore
        init(title: String?, store: ListStore) {
            self.title = title
            self.store = store
        }
        func itemTitle(for controller: UICloudSharingController) -> String? { title }
        func cloudSharingController(_ controller: UICloudSharingController, failedToSaveShareWithError error: any Error) {
            store.addLog("Freigabe nicht gespeichert", error: error)
        }
    }
}

private extension ShoppingList {
    var summary: String {
        if status == .removed { return "Kein Zugriff mehr" }
        if accountID == nil { return "Nur auf diesem Gerät" }
        if readOnly { return "Geteilt, nur lesen" }
        return scope == .shared ? "Geteilt von jemand anderem" : isShared ? "Von dir geteilt" : "In iCloud"
    }
}
