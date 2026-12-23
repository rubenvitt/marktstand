import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Listen anlegen, wechseln, umbenennen, teilen, löschen oder verlassen.
struct Sidebar: View {
    let window: ListWindow
    let lists: Lists
    @Binding var listID: String?
    @Environment(\.isPlain) private var isPlain
    @Environment(\.openWindow) private var openWindow
    @State private var leaving: ShoppingList?
    @State private var sorting: ShoppingList?
    @State private var newName = ""
    @FocusState private var isNaming: Bool

    /// Farben nur zur Unterscheidung, ohne Bedeutung, wie auf dem iPhone.
    private static let colors: [Department] = [.produce, .bakery, .chilled, .pantry, .drinks, .drugstore, .frozen, .sweets, .household]

    var body: some View {
        List(selection: Binding { window.list?.id } set: { if let id = $0 { listID = id } }) {
            Section("Listen") {
                ForEach(Array(lists.all.enumerated()), id: \.element.id) { index, list in
                    row(list, color: Self.colors[index % Self.colors.count])
                        .tag(list.id)
                        .contextMenu { actions(list) }
                        // Text wird zu neuen Artikeln. Gezogene Artikel kommen dazu und bleiben auch auf ihrer Liste.
                        .dropDestination(for: String.self) { texts, _ in _ = add(texts.joined(separator: "\n"), to: list) }
                }
                if window.isCreatingList {
                    TextField("Neue Liste", text: $newName)
                        .focused($isNaming)
                        .onSubmit(create)
                        .onExitCommand { window.isCreatingList = false }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { footer }
        .onChange(of: window.isCreatingList, initial: true) { _, isCreating in
            newName = ""
            isNaming = isCreating
        }
        .onChange(of: isNaming) { if !isNaming, window.isCreatingList { create() } }
        .sheet(item: $sorting) { DepartmentsSheet(model: window.model, list: $0).frame(width: 420, height: 480) }
        .confirmationDialog(
            leaving.map { $0.scope == .shared ? "„\($0.state.name)“ verlassen?" : "„\($0.state.name)“ löschen?" } ?? "",
            isPresented: Binding { leaving != nil } set: { if !$0 { leaving = nil } }, presenting: leaving
        ) { list in
            if list.scope == .shared || list.status == .removed {
                Button("Kopie behalten") { leave(list, keepingCopy: true) }
                Button("Ohne Kopie", role: .destructive) { leave(list, keepingCopy: false) }
            } else {
                Button("Löschen", role: .destructive) { leave(list, keepingCopy: false) }
            }
        } message: { list in
            Text(list.status == .removed ? "Du hast keinen Zugriff mehr auf diese Liste."
                : list.scope == .shared ? "Die anderen behalten die Liste."
                : list.isShared ? "Die Liste verschwindet bei allen Beteiligten." : "Das lässt sich nicht rückgängig machen.")
        }
    }

    private func row(_ list: ShoppingList, color: Department) -> some View {
        Label {
            if window.renaming == list.id {
                RenameField(name: list.state.name) { name in
                    window.renaming = nil
                    if let name, name != list.state.name { window.model.perform { try window.model.store.renameList(list.id, to: name) } }
                }
            } else {
                Text(list.state.name).fontWeight(.medium).lineLimit(1)
            }
        } icon: {
            Image(systemName: list.isShared || list.scope == .shared ? "person.2.fill" : "basket.fill")
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 24, height: 24)
                .department(color)
                .background { if !isPlain { Slant(edge: .rising, height: 5).fill(color.surface).clipShape(.rect(cornerRadius: 6)) } }
        }
        .badge(lists.counts[list.id] ?? 0)
        .help(list.summary)
        .accessibilityHint(list.summary)
    }

    @ViewBuilder private func actions(_ list: ShoppingList) -> some View {
        Button("In neuem Fenster öffnen", systemImage: "macwindow.badge.plus") { openWindow(id: MainWindow.id, value: list.id) }
        Divider()
        if list.isWritable { Button("Umbenennen", systemImage: "pencil") { window.renaming = list.id } }
        if list.isWritable { Button("Abteilungen …", systemImage: "square.stack.3d.up") { sorting = list } }
        if list.status == .active {
            Button("Teilen …", systemImage: "person.2") { Task { await CloudSharing.share(list, window.model) } }
        }
        Divider()
        Button(
            list.scope == .shared ? "Verlassen …" : "Löschen …",
            systemImage: list.scope == .shared ? "rectangle.portrait.and.arrow.right" : "trash", role: .destructive
        ) { leaving = list }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let notice = window.model.cloudNotice {
                Label(notice, systemImage: "icloud.slash").font(.caption).foregroundStyle(.secondary)
            }
            Button("Neue Liste", systemImage: "plus") { window.isCreatingList = true }.buttonStyle(.plain)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func create() {
        guard window.isCreatingList else { return }
        window.isCreatingList = false
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        window.model.perform { listID = try window.model.store.createList(name: name).id }
    }

    private func add(_ text: String, to list: ShoppingList) -> Bool {
        guard list.isWritable, let requests = window.library?.requests(for: text), !requests.isEmpty else { return false }
        window.model.perform { try window.model.store.add(requests, to: list.id) }
        return true
    }

    private func leave(_ list: ShoppingList, keepingCopy: Bool) {
        window.model.perform {
            if keepingCopy { try window.model.store.copyAsOwnList(list.id) }
            try window.model.store.leaveList(list.id)
        }
    }
}

private struct RenameField: View {
    @State var name: String
    let finish: (String?) -> Void
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Name", text: $name)
            .focused($isFocused)
            .onAppear { isFocused = true }
            .onSubmit { save() }
            .onExitCommand { finish(nil) }
            .onChange(of: isFocused) { if !isFocused { save() } }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        finish(trimmed.isEmpty ? nil : trimmed)
    }
}
