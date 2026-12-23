import MarktstandStore
import SwiftUI

enum ListCommand {
    case focusEntry, openRecents, selectNext, selectPrevious, check, delete, toggleShopping, closeEntry
}

/// Was das vorderste Fenster gerade kann. Vergleichbar, weil sich sonst die Menüleiste mit jedem getippten Buchstaben
/// neu aufbaut und dabei Tastenkürzel verschluckt.
struct ListMenu: Equatable {
    /// Führt mit dem Stand von jetzt aus, nicht mit dem beim Aufbau des Menüs.
    @MainActor final class Target {
        var perform: (ListCommand) -> Void = { _ in }
    }

    var enabled: Set<ListCommand>
    var isShopping: Bool
    let target: Target

    static func == (lhs: ListMenu, rhs: ListMenu) -> Bool {
        lhs.enabled == rhs.enabled && lhs.isShopping == rhs.isShopping && lhs.target === rhs.target
    }
}

struct WindowMenu: Equatable {
    /// Je Fenster eine andere, sonst gälten zwei Fenster mit denselben Listen als gleich und ⌘1 träfe das falsche.
    let windowID: UUID
    var lists: [ShoppingList]
    let select: (String) -> Void
    let createList: () -> Void

    static func == (lhs: WindowMenu, rhs: WindowMenu) -> Bool { lhs.windowID == rhs.windowID && lhs.lists == rhs.lists }
}

extension FocusedValues {
    @Entry var listMenu: ListMenu?
    @Entry var windowMenu: WindowMenu?
}

/// Menüleiste und Tastaturkürzel für iPad und Mac.
struct MarketCommands: Commands {
    @FocusedValue(\.listMenu) private var list
    @FocusedValue(\.windowMenu) private var window
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            item("Neuer Artikel", "plus", action(.focusEntry)).keyboardShortcut("n")
            item("Neue Liste …", "list.bullet", window?.createList).keyboardShortcut("n", modifiers: [.command, .shift])
            Button("Neues Fenster", systemImage: "macwindow.badge.plus") { openWindow(id: "list") }
                .keyboardShortcut("n", modifiers: [.command, .option])
        }
        CommandMenu("Einkauf") {
            // Nicht ⌘E: Das gehört auf dem iPad dem System („Auswahl suchen“).
            item(list?.isShopping == true ? "Einkauf beenden" : "Einkaufen", "cart", action(.toggleShopping)).keyboardShortcut("e", modifiers: [.command, .shift])
            item("Zuletzt gekauft", "clock", action(.openRecents)).keyboardShortcut("y")
            item("Eingabe schließen", "xmark", action(.closeEntry)).keyboardShortcut(Self.close)
            Divider()
            // Buchstaben statt ⌘↩ und ⌘⌫: Die gehören in Textfeldern dem System.
            item("Abhaken", "checkmark", action(.check)).keyboardShortcut("k")
            item("Von der Liste nehmen", "trash", action(.delete)).keyboardShortcut("k", modifiers: [.command, .shift])
            Divider()
            item("Nächster Artikel", "chevron.down", action(.selectNext)).keyboardShortcut(.downArrow, modifiers: [.command, .option])
            item("Voriger Artikel", "chevron.up", action(.selectPrevious)).keyboardShortcut(.upArrow, modifiers: [.command, .option])
        }
        CommandMenu("Listen") {
            let lists = window?.lists ?? []
            ForEach(Array(lists.enumerated()), id: \.element.id) { index, entry in
                let button = Button(entry.state.name) { window?.select(entry.id) }
                if index < 9 {
                    button.keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                } else {
                    button
                }
            }
        }
    }

    /// Auf dem iPad schluckt das Textfeld Esc, und viele Tastaturen haben keins. ⌘. ist dort üblich.
    private static var close: KeyboardShortcut {
        #if os(macOS)
        .cancelAction
        #else
        KeyboardShortcut(".")
        #endif
    }

    private func action(_ command: ListCommand) -> (() -> Void)? {
        guard let list, list.enabled.contains(command) else { return nil }
        return { list.target.perform(command) }
    }

    private func item(_ title: String, _ systemImage: String, _ action: (() -> Void)?) -> some View {
        Button(title, systemImage: systemImage) { action?() }.disabled(action == nil)
    }
}
