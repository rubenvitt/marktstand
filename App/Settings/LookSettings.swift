import MarktstandCore
import MarktstandDesign
import SwiftUI

/// Beide Ansichten nebeneinander als kleine Bilder, ein Tipp wählt.
struct LookPicker: View {
    let library: ArticleLibrary?
    @Binding var look: MarketLook
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 20)) : AnyLayout(HStackLayout(spacing: 16))
        layout {
            ForEach(MarketLook.allCases, id: \.self) { option in
                Button { look = option } label: {
                    VStack(spacing: 10) {
                        LookPreview(option, items: samples)
                            .overlay {
                                RoundedRectangle(cornerRadius: 18)
                                    .strokeBorder(look == option ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.15)), lineWidth: look == option ? 3 : 1)
                            }
                        Label(option.title, systemImage: look == option ? "checkmark.circle.fill" : "circle")
                            .font(.headline)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(option.title)
                .accessibilityHint(option == .plain ? "Weißer Hintergrund, gerade Linien, eine Zeile je Artikel" : "Farbige, schräg geschnittene Flächen")
                .accessibilityAddTraits(look == option ? [.isButton, .isSelected] : .isButton)
                .accessibilityAction { look = option }
                .accessibilityIdentifier("look-\(option.rawValue)")
            }
        }
        .frame(maxWidth: .infinity)
        .sensoryFeedback(.selection, trigger: look)
    }

    private var samples: [(department: Department, items: [ItemContent])] {
        func item(_ name: String, _ quantity: String) -> ItemContent {
            ItemContent(id: name, name: name, quantity: quantity, artwork: .of(library?.artwork(for: name)))
        }
        return [
            (.produce, [item("Tomaten", "500 g"), item("Bananen", "6 Stück")]),
            (.chilled, [item("Milch", "2 l"), item("Eier", "10 Stück")]),
            (.pantry, [item("Spaghetti", "500 g"), item("Kaffee", "500 g")]),
        ]
    }
}

/// Abschnitt „Ansicht“ der Einstellungen.
struct LookSettings: View {
    @Bindable var model: AppModel

    var body: some View {
        Section("Ansicht") {
            LookPicker(library: model.library, look: Binding { model.look ?? .colorful } set: { model.look = $0 }).padding(.vertical, 8)
        }
    }
}

/// Beim ersten Start: Wie soll die Liste aussehen?
struct LookWelcome: View {
    let model: AppModel
    @State private var look = MarketLook.colorful

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                VStack(spacing: 8) {
                    Text("Wie soll deine Liste aussehen?").font(.title.bold()).accessibilityAddTraits(.isHeader)
                    Text("Du kannst das jederzeit in den Einstellungen ändern.").foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                LookPicker(library: model.library, look: $look)
            }
            .padding(.horizontal, 24)
            .padding(.top, 44)
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom) {
            Button { model.look = look } label: {
                Text("Los geht’s").font(.headline).frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        #if os(macOS)
        .frame(width: 460, height: 460)
        #endif
        // Wegwischen heißt: So ist es gut.
        .onDisappear { if model.look == nil { model.look = look } }
    }
}

extension View {
    /// Setzt die Ansicht für ein ganzes Fenster und fragt beim ersten Start danach.
    func marketLook(_ model: AppModel, asks: Bool = true) -> some View {
        environment(\.isPlain, model.look == .plain)
            .sheet(isPresented: Binding { asks && model.look == nil && model.library != nil } set: { _ in }) { LookWelcome(model: model) }
    }
}
