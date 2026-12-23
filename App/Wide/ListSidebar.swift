import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Alle Listen in der Seitenleiste. Anlegen steht auch im Menü, deshalb liegt `isCreating` außerhalb.
struct ListSidebar: View {
    let model: AppModel
    let lists: [ShoppingList]
    let currentID: String?
    @Binding var isCreating: Bool
    let select: (String) -> Void

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.isPlain) private var isPlain
    @State private var counts: [String: Int] = [:]
    @State private var renaming: ShoppingList?
    @State private var leaving: ShoppingList?
    @State private var sorting: ShoppingList?
    @State private var name = ""
    @State private var showsSettings = false

    var body: some View {
        List(selection: Binding { currentID } set: { if let id = $0 { select(id) } }) {
            Section {
                ForEach(Array(lists.enumerated()), id: \.element.id) { index, list in
                    row(list, color: ListsSheet.colors[index % ListsSheet.colors.count]).tag(list.id)
                }
            } footer: {
                if let notice = model.cloudNotice { Text(notice).padding(.top, 8) }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("Listen")
        // Neben Fensterknöpfen und Tasten bliebe von „Listen“ nur „L“.
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Neue Liste", systemImage: "plus") { isCreating = true }
                Button("Einstellungen", systemImage: "gearshape") { showsSettings = true }
            }
        }
        .task {
            do {
                for try await new in model.store.openCounts() { counts = new }
            } catch { model.store.addLog("Zahlen nicht lesbar", error: error) }
        }
        .onChange(of: isCreating) { if isCreating { name = "" } }
        .alert("Neue Liste", isPresented: $isCreating) {
            TextField("Name", text: $name)
            Button("Anlegen") {
                guard let name = trimmedName else { return }
                model.perform { select(try model.store.createList(name: name).id) }
            }
            Button("Abbrechen", role: .cancel) {}
        }
        .alert("Liste umbenennen", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }, presenting: renaming) { list in
            TextField("Name", text: $name)
            Button("Sichern") {
                guard let name = trimmedName else { return }
                model.perform { try model.store.renameList(list.id, to: name) }
            }
            Button("Abbrechen", role: .cancel) {}
        }
        // Wie im Blatt des iPhones, siehe `ListsSheet`.
        .alert(
            leaving.map { $0.scope == .shared ? "„\($0.state.name)“ verlassen?" : "„\($0.state.name)“ löschen?" } ?? "",
            isPresented: Binding { leaving != nil } set: { if !$0 { leaving = nil } }, presenting: leaving
        ) { list in
            if list.scope == .shared || list.status == .removed {
                Button("Kopie behalten") { leave(list, keepingCopy: true) }
                Button("Ohne Kopie", role: .destructive) { leave(list, keepingCopy: false) }
            } else {
                Button("Löschen", role: .destructive) { leave(list, keepingCopy: false) }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: { list in
            Text(list.status == .removed ? "Du hast keinen Zugriff mehr auf diese Liste."
                : list.scope == .shared ? "Die anderen behalten die Liste."
                : list.isShared ? "Die Liste verschwindet bei allen Beteiligten." : "Das lässt sich nicht rückgängig machen.")
        }
        .sheet(item: $sorting) { DepartmentsSheet(model: model, list: $0) }
        .sheet(isPresented: $showsSettings) { SettingsEntry(model: model) }
    }

    private func row(_ list: ShoppingList, color: Department) -> some View {
        HStack(spacing: 12) {
            // Ein Stück Marktstand: Farbe wie im Blatt des iPhones, nur zur Unterscheidung.
            if !typeSize.isAccessibilitySize { ListTag(slant: isPlain ? 0 : 5).fill(color.accent).frame(width: isPlain ? 5 : 14, height: 38) }
            VStack(alignment: .leading, spacing: 1) {
                Text(list.state.name).typeRole(.nameDense).lineLimit(2)
                Text(list.summary).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if let count = counts[list.id] { Text(count, format: .number).monospacedDigit().foregroundStyle(.secondary) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(list.state.name)
        .accessibilityValue("\(countText(counts[list.id] ?? 0)), \(list.summary)")
        .accessibilityIdentifier("sidebar-list")
        .contextMenu { actions(list) }
        .accessibilityActions { actions(list) }
    }

    @ViewBuilder private func actions(_ list: ShoppingList) -> some View {
        Button("In neuem Fenster öffnen", systemImage: "macwindow.badge.plus") { openWindow(id: "list", value: list.id) }
        if list.isWritable {
            Button("Umbenennen", systemImage: "pencil") {
                name = list.state.name
                renaming = list
            }
            Button("Abteilungen", systemImage: "square.stack.3d.up") { sorting = list }
        }
        Button(
            list.scope == .shared ? "Verlassen" : "Löschen",
            systemImage: list.scope == .shared ? "rectangle.portrait.and.arrow.right" : "trash", role: .destructive
        ) { leaving = list }
    }

    private var trimmedName: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func leave(_ list: ShoppingList, keepingCopy: Bool) {
        model.perform {
            if keepingCopy { try model.store.copyAsOwnList(list.id) }
            try model.store.leaveList(list.id)
        }
    }
}

/// Schräg geschnitten wie die Abteilungen.
private struct ListTag: Shape {
    let slant: CGFloat

    nonisolated func path(in rect: CGRect) -> Path {
        Path {
            $0.addLines([
                CGPoint(x: rect.minX + slant, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY),
                CGPoint(x: rect.maxX - slant, y: rect.maxY), CGPoint(x: rect.minX, y: rect.maxY),
            ])
            $0.closeSubpath()
        }
    }
}
