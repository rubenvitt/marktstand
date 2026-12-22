import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Eigene Abteilungen einer Liste umbenennen, zusammenlegen und löschen. Angelegt werden sie von Claude.
struct DepartmentsSheet: View {
    let model: AppModel
    let list: ShoppingList

    private struct Removal {
        var department: Department
        /// `nil` löscht.
        var target: Department?
    }

    @Environment(\.dismiss) private var dismiss
    @State private var departments = ListDepartments()
    @State private var renaming: Department?
    @State private var removal: Removal?
    @State private var name = ""

    var body: some View {
        let own = departments.own
        ScrollView {
            VStack(spacing: 0) {
                DepartmentBand(.produce, edge: .flat) {
                    ScreenHeader("Abteilungen", detail: "\(list.state.name) · \(own.count) von \(ListDepartments.maxOwn) eigenen") {
                        GlassIconButton("Schließen", systemImage: "xmark") { dismiss() }
                    }
                    .padding(.top, 28)
                }
                ForEach(Array(own.enumerated()), id: \.element.rawValue) { index, department in
                    DepartmentBand(department, edge: .at(index + 1)) { row(department).padding(.top, 14) }
                }
                DepartmentBand(.other, edge: .at(own.count + 1), isLast: true) {
                    Text(own.isEmpty
                        ? "Noch keine eigenen. Passt ein Artikel in keine Abteilung, legt Claude eine neue an, sobald ein Schlüssel gespeichert ist."
                        : "Claude legt neue an, wenn ein Artikel sonst nirgends passt. Änderungen gelten für alle, die diese Liste teilen.")
                        .typeRole(.quantity)
                        .padding(.horizontal, Metrics.margin)
                        .padding(.top, 24)
                }
            }
        }
        .scrollEdgeEffectHidden()
        .presentationDragIndicator(.visible)
        .presentationBackground(Department.other.surface)
        .task {
            do {
                for try await results in model.store.smartResults(in: list.id) { departments = results.departments }
            } catch { model.store.addLog("Abteilungen nicht lesbar", error: error) }
        }
        .alert("Abteilung umbenennen", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }, presenting: renaming) { department in
            TextField("Name", text: $name)
            Button("Sichern") { change { try model.store.renameDepartment(department, to: name, in: list.id) } }
            Button("Abbrechen", role: .cancel) {}
        }
        .confirmationDialog(
            removal.map { removal in
                removal.target.map { "„\(removal.department.title)“ mit „\($0.title)“ zusammenlegen?" } ?? "„\(removal.department.title)“ löschen?"
            } ?? "",
            isPresented: Binding { removal != nil } set: { if !$0 { removal = nil } }, titleVisibility: .visible, presenting: removal
        ) { removal in
            Button(removal.target == nil ? "Löschen" : "Zusammenlegen", role: .destructive) {
                change { try model.store.removeDepartment(removal.department, into: removal.target, in: list.id) }
            }
        } message: { removal in
            Text(removal.target.map { "Alle Artikel stehen danach unter „\($0.title)“." }
                ?? "Alle Artikel bleiben auf der Liste, in ihrer üblichen Abteilung oder unter „Sonstiges“.")
        }
        .messageAlert(model)
    }

    private func row(_ department: Department) -> some View {
        HStack(spacing: 8) {
            Text(department.title).typeRole(.name)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
            Menu {
                Button("Umbenennen", systemImage: "pencil") {
                    name = department.title
                    renaming = department
                }
                Menu("Zusammenlegen mit", systemImage: "arrow.triangle.merge") {
                    ForEach(departments.all.filter { $0 != department }, id: \.rawValue) { target in
                        Button(target.title) { removal = Removal(department: department, target: target) }
                    }
                }
                Button("Löschen", systemImage: "trash", role: .destructive) { removal = Removal(department: department) }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 20, weight: .bold)).frame(width: 60, height: 60).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("„\(department.title)“ verwalten")
        }
        .padding(.leading, Metrics.margin)
        .padding(.trailing, 6)
    }

    private func change(_ action: () throws -> Void) {
        do {
            try action()
            // Sofort statt erst über die Beobachtung: Deren Wert ging beim Schließen des Dialogs manchmal unter (iOS 27.0, Simulator).
            departments = try model.store.departments(in: list.id)
            model.sync()
        } catch DepartmentError.nameTaken {
            model.message = "Diese Abteilung gibt es schon. Lege die beiden stattdessen zusammen."
        } catch DepartmentError.invalidName {
            model.message = "Der Name braucht 2 bis 30 Zeichen, nur Buchstaben, Ziffern und einfache Satzzeichen."
        } catch StoreError.notWritable {
            model.message = "Diese Liste ist schreibgeschützt."
        } catch {
            model.message = "Die Änderung wurde nicht gespeichert."
        }
    }
}
