import CloudKit
import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Listen anlegen, wechseln, umbenennen, löschen oder verlassen.
struct ListsSheet: View {
    let model: AppModel
    let lists: [ShoppingList]
    let currentID: String
    let select: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var counts: [String: Int] = [:]
    @State private var isCreating = false
    @State private var renaming: ShoppingList?
    @State private var leaving: ShoppingList?
    @State private var sorting: ShoppingList?
    @State private var name = ""
    @State private var showsSettings = false

    /// Farben nur zur Unterscheidung, ohne Bedeutung.
    static let colors: [Department] = [.bakery, .chilled, .pantry, .drinks, .drugstore, .frozen, .sweets, .household]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                DepartmentBand(.produce, edge: .flat) {
                    ScreenHeader("Listen", detail: lists.count == 1 ? "1 Liste" : "\(lists.count) Listen") {
                        GlassIconButton("Schließen", systemImage: "xmark") { dismiss() }
                    }
                    .padding(.top, 28)
                    if let notice = model.cloudNotice { NoticeLine(notice).padding(.vertical, 8) }
                }
                ForEach(Array(lists.enumerated()), id: \.element.id) { index, list in
                    DepartmentBand(Self.colors[index % Self.colors.count], edge: .at(index + 1)) { row(list).padding(.top, 14) }
                }
                DepartmentBand(.other, edge: .at(lists.count + 1), isLast: true) {
                    VStack(alignment: .leading, spacing: 4) {
                        EditorButton("Neue Liste", systemImage: "plus") {
                            name = ""
                            isCreating = true
                        }
                        EditorButton("Einstellungen", systemImage: "gearshape") { showsSettings = true }
                    }
                    .padding(.top, 20)
                }
            }
        }
        .scrollEdgeEffectHidden()
        .presentationDragIndicator(.visible)
        .presentationBackground(Department.other.surface)
        .task {
            do {
                for try await new in model.store.openCounts() { counts = new }
            } catch { model.store.addLog("Zahlen nicht lesbar", error: error) }
        }
        .alert("Neue Liste", isPresented: $isCreating) {
            TextField("Name", text: $name)
            Button("Anlegen", action: create)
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
        .confirmationDialog(
            leaving.map { $0.scope == .shared ? "„\($0.state.name)“ verlassen?" : "„\($0.state.name)“ löschen?" } ?? "",
            isPresented: Binding { leaving != nil } set: { if !$0 { leaving = nil } }, titleVisibility: .visible, presenting: leaving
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
        .messageAlert(model, isCovered: showsSettings || sorting != nil)
        .sheet(isPresented: $showsSettings) { SettingsEntry(model: model) }
        .sheet(item: $sorting) { DepartmentsSheet(model: model, list: $0) }
    }

    private func row(_ list: ShoppingList) -> some View {
        HStack(spacing: 8) {
            Button {
                select(list.id)
                dismiss()
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Text(list.state.name).typeRole(.name)
                        if list.id == currentID { Image(systemName: "checkmark").fontWeight(.bold) }
                    }
                    Text("\(countText(counts[list.id] ?? 0)) · \(list.summary)").typeRole(.quantity)
                }
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(list.id == currentID ? .isSelected : [])
            Menu {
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
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 20, weight: .bold)).frame(width: 60, height: 60).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("„\(list.state.name)“ verwalten")
        }
        .padding(.leading, Metrics.margin)
        .padding(.trailing, 6)
    }

    private var trimmedName: String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private func create() {
        guard let name = trimmedName else { return }
        model.perform {
            select(try model.store.createList(name: name).id)
            dismiss()
        }
    }

    private func leave(_ list: ShoppingList, keepingCopy: Bool) {
        model.perform {
            if keepingCopy { try model.store.copyAsOwnList(list.id) }
            try model.store.leaveList(list.id)
        }
    }
}

/// Einstieg für die Einstellungen, der Inhalt entsteht unter App/Settings.
struct SettingsEntry: View {
    let model: AppModel
    #if DEBUG
    @State private var showsSyncTest = false
    @State private var showsGallery = false
    #endif

    var body: some View {
        NavigationStack {
            List {
                NavigationLink("Bilder und Abteilungen") { SmartSettingsView(store: model.store, queue: model.smart) }
                LookSettings(model: model)
                PriceSettings(model: model)
                #if DEBUG
                Section("Nur in Testversionen") {
                    Button("Abgleich testen") { showsSyncTest = true }
                    Button("Galerie") { showsGallery = true }
                }
                #endif
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
        }
        #if DEBUG
        .sheet(isPresented: $showsSyncTest) { SyncTestView(model: model) }
        .sheet(isPresented: $showsGallery) { GalleryView() }
        #endif
    }
}
