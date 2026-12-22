import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Rahmen der breiten Liste: Symbolleiste, Inspector, Menü. Sitzt außen an `ListScreen`, damit der Inhalt seine Identität behält.
struct WideChrome: ViewModifier {
    let screen: ListScreen
    @State private var sidebarBefore: NavigationSplitViewVisibility?

    private var isInspecting: Bool { screen.isWide && screen.editing != nil && screen.trip == nil }

    func body(content: Content) -> some View {
        if hasSidebar {
            content
                .background { sizeReader }
                .toolbar { toolbar }
                // Die Symbolleiste bleibt immer stehen: Sie hält Platz für die Fensterknöpfe, und einmal ausgeblendet
                // käme sie nach dem Verbreitern in der Seitenleiste nicht wieder.
                .toolbar(removing: screen.trip == nil ? nil : .sidebarToggle)
                .toolbarBackgroundVisibility(.hidden, for: .automatic)
                .inspector(isPresented: Binding { isInspecting } set: { if !$0, screen.isWide { screen.editing = nil } }) { inspector }
                .focusedSceneValue(\.listMenu, screen.menu)
                // Mit dem Inspector bliebe vom Marktstand zu wenig übrig, beim Einkaufen lenkt sie ab.
                .onChange(of: screen.isWide && (screen.trip != nil || screen.editing != nil), initial: true) { _, needsRoom in
                    if needsRoom {
                        sidebarBefore = screen.columns.wrappedValue
                        screen.columns.wrappedValue = .detailOnly
                    } else if let sidebarBefore {
                        screen.columns.wrappedValue = sidebarBefore
                        self.sidebarBefore = nil
                    }
                }
                .onAppear { screen.inspectorLink = InspectorLink { screen.editing = nil } }
        } else {
            content
        }
    }

    /// Die Tastatur verdeckt den Marktstand, baut ihn aber nicht um.
    private var sizeReader: some View {
        ZStack {
            Color.clear.onGeometryChange(for: CGFloat.self, of: \.size.height) { screen.visibleHeight = $0 }
            Color.clear.ignoresSafeArea(.keyboard).onGeometryChange(for: CGSize.self, of: \.size) { screen.boardSize = $0 }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if screen.isWide, screen.trip == nil {
                if screen.dynamicTypeSize > .xLarge, screen.list.isWritable {
                    Button("Zuletzt gekauft", systemImage: "clock", action: screen.openRecents)
                }
                if screen.list.status == .active {
                    Button("Liste teilen", systemImage: "person.2", action: screen.openSharing).disabled(screen.isPreparingShare)
                }
            }
        }
    }

    @ViewBuilder private var inspector: some View {
        if screen.isWide, let entry = screen.editing {
            ItemEditor(model: screen.model, library: screen.library, entry: entry) { screen.delete($0) }
                .id(entry.id)
                .environment(\.inspectorLink, screen.inspectorLink)
                .inspectorColumnWidth(min: 300, ideal: 360, max: 440)
        }
    }
}

/// Die Leiste schwebt schmal in der Mitte, Vorschläge öffnen sich nach oben.
struct WideBar: ViewModifier {
    let screen: ListScreen

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) {
                // Über einen Punkt ohne Höhe. Eine eigene Ausrichtung verschöbe auch die Leiste.
                Color.clear.frame(height: 0).overlay(alignment: .bottom) {
                    if screen.isWide { screen.widePanel.padding(.bottom, 10) }
                }
            }
            .frame(maxWidth: screen.isWide ? (screen.dynamicTypeSize.isAccessibilitySize ? 900 : 640) : nil)
            .padding(.bottom, screen.isWide ? 12 : 0)
            .background {
                // Nicht im Menü: Dort belegt das System ⌘F für „Suchen“, und bei einem Konflikt fallen die eigenen Menüs weg.
                if screen.isWide, screen.list.isWritable {
                    Button { screen.isTyping = true } label: { Color.clear.frame(width: 1, height: 1) }
                        .keyboardShortcut("f").accessibilityHidden(true)
                }
            }
    }
}
