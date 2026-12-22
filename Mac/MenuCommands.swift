import MarktstandCore
import SwiftUI

struct MenuCommands: Commands {
    @FocusedValue(\.listWindow) private var window
    @FocusedValue(\.listSelection) private var listID
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Preferences.zoomKey) private var zoom = 1.0

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Neuer Artikel") { window?.focusRequest = .entry }.keyboardShortcut("n").disabled(window?.isWritable != true)
            Button("Neue Liste") { window?.isCreatingList = true }.keyboardShortcut("n", modifiers: [.command, .shift]).disabled(window == nil)
            Button("Neues Fenster") { openWindow(id: MainWindow.id) }.keyboardShortcut("n", modifiers: [.command, .option])
            Divider()
            Button("Schnell hinzufügen") { QuickPanel.toggle() }
        }
        CommandGroup(after: .saveItem) {
            Button("Liste umbenennen") { window?.renaming = window?.list?.id }.disabled(window?.isWritable != true)
            Button("Liste teilen …") {
                guard let window, let list = window.list else { return }
                Task { await CloudSharing.share(list, window.model) }
            }
            .disabled(window?.list?.status != .active)
        }
        CommandGroup(after: .textEditing) {
            Button("Suchen") { window?.focusRequest = .search }.keyboardShortcut("f").disabled(window == nil)
        }
        CommandGroup(before: .sidebar) {
            Button("Größer") { zoom = Preferences.zooms.first { $0 > zoom } ?? zoom }.keyboardShortcut("+").disabled(zoom >= Preferences.zooms.last!)
            Button("Kleiner") { zoom = Preferences.zooms.last { $0 < zoom } ?? zoom }.keyboardShortcut("-").disabled(zoom <= Preferences.zooms[0])
            Button("Originalgröße") { zoom = 1 }.keyboardShortcut("0").disabled(zoom == 1)
            Divider()
        }
        SidebarCommands()
        InspectorCommands()
        CommandMenu("Artikel") {
            if let window {
                EntryActions(window: window, entries: window.selected, hasShortcuts: true)
            } else {
                Button("Abhaken") {}.disabled(true)
            }
        }
        CommandMenu("Listen") {
            Button("Vorherige Liste") { step(-1) }.keyboardShortcut("[").disabled(listID == nil)
            Button("Nächste Liste") { step(1) }.keyboardShortcut("]").disabled(listID == nil)
            Divider()
            ForEach(Array((AppDelegate.lists?.all ?? []).enumerated()), id: \.element.id) { index, list in
                Toggle(list.state.name, isOn: Binding { window?.list?.id == list.id } set: { _ in open(list.id) })
                    .keyboardShortcut(index < 9 ? KeyboardShortcut(KeyEquivalent(Character("\(index + 1)"))) : nil)
            }
        }
    }

    /// Ohne Fenster öffnet die Liste eines.
    private func open(_ id: String) {
        if let listID { listID.wrappedValue = id } else { openWindow(id: MainWindow.id, value: id) }
    }

    private func step(_ offset: Int) {
        let all = AppDelegate.lists?.all ?? []
        guard let index = all.firstIndex(where: { $0.id == window?.list?.id }) else { return }
        open(all[(index + offset + all.count) % all.count].id)
    }
}
