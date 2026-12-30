import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Hinzufügen von überall: in der Menüleiste mit der offenen Liste, im Schnellfenster nur das Feld.
struct QuickAdd: View {
    let model: AppModel
    let lists: Lists
    let showsList: Bool
    var close: () -> Void = {}
    @State private var window: ListWindow
    @State private var listID: String?
    /// Panel und Menüleiste haben keinen eigenen.
    @State private var undoManager = UndoManager()
    @FocusState private var focus: ListWindow.Focus?
    @Environment(\.openWindow) private var openWindow

    init(model: AppModel, lists: Lists, showsList: Bool, close: @escaping () -> Void = {}) {
        self.model = model
        self.lists = lists
        self.showsList = showsList
        self.close = close
        // Gleich mit Liste: In ein gesperrtes Feld ginge der Fokus nicht.
        let window = ListWindow(model)
        window.show(lists.list(nil))
        _window = State(initialValue: window)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("Liste", selection: Binding { window.list?.id } set: { listID = $0 }) {
                    ForEach(lists.all) { Text($0.state.name).tag(String?.some($0.id)) }
                }
                .labelsHidden()
                .fixedSize()
                Spacer()
                if window.canUndo {
                    Button("Rückgängig", systemImage: "arrow.uturn.backward") { undoManager.undo() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .keyboardShortcut("z")
                        .help("Rückgängig")
                }
                Text(countText(window.openCount)).font(.callout).foregroundStyle(.secondary)
                if showsList {
                    Button("Einkaufsliste öffnen", systemImage: "macwindow") {
                        openWindow(id: MainWindow.id, value: window.list?.id ?? "")
                        NSApp.activate()
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Einkaufsliste öffnen")
                }
            }
            .padding([.horizontal, .top], 14)
            EntryField(window: window, focus: $focus, onEscape: close)
                .padding(12)
                .background(.primary.opacity(0.07), in: .rect(cornerRadius: 14))
                .padding(14)
                .disabled(!window.isWritable)
            if !window.entry.text.isEmpty {
                SuggestionList(window: window).clipped()
            } else if showsList {
                openItems
            }
        }
        .frame(width: showsList ? 340 : 540)
        .onAppear {
            window.undoManager = undoManager
            // Im Schnellfenster erscheint die Ansicht, bevor sie im Fenster steckt. Sofort gesetzt, ginge der Fokus verloren.
            DispatchQueue.main.async { focus = .entry }
        }
        .onChange(of: lists.list(listID), initial: true) { window.show(lists.list(listID)) }
        .onChange(of: model.library?.version, initial: true) { window.updateLibrary() }
        .task(id: window.list?.id) {
            guard let id = window.list?.id else { return }
            window.updateLibrary()
            await window.observe(id)
        }
    }

    private var openItems: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(Array(window.sections.enumerated()), id: \.element.id) { index, section in
                    VStack(spacing: 0) {
                        ForEach(section.entries) { QuickRow(window: window, entry: $0) }
                    }
                    .padding(.top, index == 0 ? 6 : 12)
                    .padding(.bottom, 4)
                    .background { SlantedSurface(edge: Slant.edge(at: index), height: 9, color: section.department.surface).padding(.bottom, -10) }
                    .department(section.department)
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxHeight: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}

private struct QuickRow: View {
    let window: ListWindow
    let entry: ListEntry
    @State private var isHovered = false

    var body: some View {
        Button { window.check([entry]) } label: {
            HStack(spacing: 10) {
                ItemImage(.of(entry.artwork), fitting: CGSize(width: 32, height: 28)).frame(width: 36, height: 30)
                Text(entry.name).font(.system(size: 17, weight: .bold)).marketWidth().lineLimit(1)
                Text(entry.detail).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Spacer(minLength: 4)
                Image(systemName: isHovered ? "checkmark.circle" : "circle").font(.system(size: 16))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 34)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!window.isWritable)
        .onHover { isHovered = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.name)
        .accessibilityValue(entry.detail)
        .accessibilityHint("Abhaken")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { window.check([entry]) }
    }
}

/// Schwebt über allem, nimmt die Tastatur, ohne die App nach vorn zu holen.
final class QuickPanel: NSPanel {
    private static var panel: QuickPanel?

    static func toggle() {
        if let panel, panel.isVisible { return panel.orderOut(nil) }
        guard case .success(let model) = AppDelegate.model, let lists = AppDelegate.lists else { return }
        // Immer neu: Das Feld ist leer und hat den Fokus.
        let new = QuickPanel(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 460), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        new.isReleasedWhenClosed = false
        new.isOpaque = false
        new.backgroundColor = .clear
        new.level = .floating
        new.hidesOnDeactivate = false
        new.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        new.title = "Schnell hinzufügen"
        new.contentView = NSHostingView(rootView: QuickAdd(model: model, lists: lists, showsList: false) { new.orderOut(nil) }.marketLook(model, asks: false)
            .clipShape(.rect(cornerRadius: 26))
            .glassEffect(.regular, in: .rect(cornerRadius: 26))
            .padding(24)
            .frame(maxHeight: .infinity, alignment: .top))
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        if let area = screen?.visibleFrame {
            new.setFrameOrigin(NSPoint(x: area.midX - new.frame.width / 2, y: area.minY + area.height * 0.72 - new.frame.height / 2))
        }
        panel = new
        new.makeKeyAndOrderFront(nil)
    }

    override var canBecomeKey: Bool { true }

    override func resignKey() {
        super.resignKey()
        orderOut(nil)
    }
}
