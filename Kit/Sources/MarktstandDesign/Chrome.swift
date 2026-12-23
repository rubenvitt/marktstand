import SwiftUI

extension View {
    /// Liquid Glass mit der Tönung des Entwurfs. Echtes Glas hellt selbst auf, darum hell weniger als die 80 % dort.
    fileprivate func marketGlass(_ shape: some Shape = .capsule) -> some View {
        modifier(MarketGlass(shape: shape))
    }
}

private struct MarketGlass<S: Shape>: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme
    let shape: S

    func body(content: Content) -> some View {
        let tint = AdaptiveColor.glassTint.color(for: colorScheme).opacity(colorScheme == .dark ? 0.86 : 0.4)
        content
            .foregroundStyle(AdaptiveColor.control)
            .glassEffect(.regular.tint(tint).interactive(), in: shape)
    }
}

/// Runde Glastaste oben rechts, 60 pt, ab AX1 72 pt.
public struct GlassIconButton: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    let systemImage: String
    let action: () -> Void

    public init(_ title: String, systemImage: String, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.action = action
    }

    public var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: isLarge ? 30 : 20, weight: .medium))
                .frame(width: isLarge ? 72 : 60, height: isLarge ? 72 : 60)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .marketGlass(.circle)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: systemImage) }
    }
}

/// Kopf einer Liste: Titel, darunter Zahl und Summe. Mit `isInline` steht die Summe neben dem Titel („8 von 25“).
public struct ScreenHeader<Trailing: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let title: String
    let detail: String?
    let sum: String?
    let isInline: Bool
    private var onTitle: (() -> Void)?
    let trailing: Trailing

    public init(
        _ title: String, detail: String? = nil, sum: String? = nil, isInline: Bool = false,
        @ViewBuilder trailing: () -> Trailing = { EmptyView() }
    ) {
        self.title = title
        self.detail = detail
        self.sum = sum
        self.isInline = isInline
        self.trailing = trailing()
    }

    /// Macht den Titel zur Taste mit Pfeil, etwa zum Wechseln der Liste.
    public func onTitle(_ action: @escaping () -> Void) -> Self {
        var copy = self
        copy.onTitle = action
        return copy
    }

    public var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: isLarge ? 0 : 3) {
                let inline = isInline && !isLarge
                ViewThatFits(in: .horizontal) {
                    if inline {
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            Text(title).typeRole(.title)
                            details
                        }
                        .fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 0) {
                        if let onTitle {
                            Button(action: onTitle) {
                                HStack(spacing: 8) {
                                    FittingName(name: title, role: .title)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: isLarge ? 28 : 17, weight: .bold))
                                        .padding(.top, 6)
                                }
                                .contentShape(.rect)
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Listen wechseln und verwalten")
                        } else {
                            FittingName(name: title, role: .title)
                        }
                        if isInline { details }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                if !isInline {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { details }.fixedSize()
                        VStack(alignment: .leading, spacing: 0) { details }
                    }
                }
            }
            .padding(.top, 5)
            Spacer(minLength: 0)
            trailing
        }
        .padding(.leading, Metrics.margin)
        .padding(.trailing, isLarge ? 16 : 12)
        .frame(minHeight: 60, alignment: .top)
        .padding(.top, -4)
    }

    @ViewBuilder private var details: some View {
        if let detail { Text(detail).typeRole(.quantity) }
        if let sum { Text(sum).typeRole(.quantity, weight: .regular).accessibilityLabel(sum.spokenPrice) }
    }
}

/// Eingabeleiste. Welche Tasten erscheinen, bestimmen die übergebenen Handlungen:
/// Liste `onRecent` und `onShop`, Eingabe und „Zuletzt gekauft“ `onClose`, leere Liste keine.
/// Einbauen mit `safeAreaInset(edge: .bottom)`.
public struct EntryBar: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var scaledFont: CGFloat = 18
    @State private var width: CGFloat = 402
    @Binding var text: String
    let focus: FocusState<Bool>.Binding
    let onSubmit: () -> Void
    let onRecent: (() -> Void)?
    let onShop: (() -> Void)?
    let onClose: (() -> Void)?

    public init(
        text: Binding<String>, focus: FocusState<Bool>.Binding, onSubmit: @escaping () -> Void,
        onRecent: (() -> Void)? = nil, onShop: (() -> Void)? = nil, onClose: (() -> Void)? = nil
    ) {
        _text = text
        self.focus = focus
        self.onSubmit = onSubmit
        self.onRecent = onRecent
        self.onShop = onShop
        self.onClose = onClose
    }

    private var isLarge: Bool { dynamicTypeSize.isAccessibilitySize }
    /// Drei Tasten passen nur bis xLarge nebeneinander. Danach liegt die Eingabe hinter „＋“ bei „Zuletzt gekauft“.
    private var isCompact: Bool { dynamicTypeSize > .xLarge && onRecent != nil && onShop != nil }
    /// Mit drei Tasten bleibt auf dem iPhone wenig Platz für die Frage im Feld.
    private var isTight: Bool { width < 480 && onRecent != nil && onShop != nil }
    private var fontSize: CGFloat { min(scaledFont, 44) }
    private var height: CGFloat { isLarge ? 72 : Metrics.barHeight }

    public var body: some View {
        // Abstand 0: Die Gläser sollen nebeneinander stehen, nicht verschmelzen.
        GlassEffectContainer(spacing: 0) {
            HStack(spacing: 8) {
                if isCompact, let onRecent {
                    roundButton("Hinzufügen", systemImage: "plus", action: onRecent)
                } else {
                    if let onRecent {
                        if isTight, width < 390 || fontSize > 18 {
                            roundButton("Zuletzt gekauft", systemImage: "clock", action: onRecent)
                        } else {
                            recentButton(onRecent)
                        }
                    }
                    field
                }
                if let onShop { shopButton(onShop) }
                if let onClose { roundButton("Schließen", systemImage: "xmark", action: onClose) }
            }
        }
        .fontWidth(isLarge ? .condensed : .standard)
        .padding(.horizontal, Metrics.barHorizontalMargin)
        .padding(.bottom, focus.wrappedValue ? 8 : 0)
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    }

    private var field: some View {
        HStack(spacing: 9) {
            if !focus.wrappedValue, !isTight {
                Image(systemName: "plus").fontWeight(.medium).accessibilityHidden(true)
            }
            TextField(
                "Was brauchen wir?", text: $text,
                prompt: Text("Was brauchen wir?").foregroundStyle(AdaptiveColor.control)
            )
            .textFieldStyle(.plain)
            .fontWeight(text.isEmpty ? .regular : .medium)
            .tint(IconColor.blue.palette)
            .focused(focus)
            .submitLabel(.done)
            // Korrekturen machten aus Produktnamen beim Bestätigen andere Wörter.
            .autocorrectionDisabled()
            .onSubmit(onSubmit)
        }
        .font(.system(size: isTight ? fontSize * 14 / 18 : fontSize))
        .padding(.horizontal, isTight ? 12 : 14)
        .frame(maxWidth: .infinity, minHeight: height)
        .contentShape(.capsule)
        .onTapGesture { focus.wrappedValue = true }
        .marketGlass()
        .accessibilityShowsLargeContentViewer { Label("Was brauchen wir?", systemImage: "plus") }
    }

    private func recentButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Zuletzt\ngekauft")
                .font(.system(size: fontSize * 15 / 18, weight: .semibold))
                .lineHeight(.multiple(factor: 1.08))
                .fixedSize()
                .padding(.horizontal, 13)
                .frame(minHeight: height)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .marketGlass()
        .accessibilityLabel("Zuletzt gekauft")
        .accessibilityShowsLargeContentViewer { Label("Zuletzt gekauft", systemImage: "clock") }
    }

    private func shopButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Einkaufen")
                .font(.system(size: fontSize, weight: .semibold))
                .lineLimit(1)
                .fixedSize(horizontal: !isCompact, vertical: false)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 18)
                .frame(maxWidth: isCompact ? .infinity : nil, minHeight: height)
                .foregroundStyle(AdaptiveColor.onControl)
                .background(AdaptiveColor.control, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityShowsLargeContentViewer { Label("Einkaufen", systemImage: "cart") }
    }

    private func roundButton(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: isLarge ? 34 : 20, weight: .medium))
                .frame(width: height, height: height)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .marketGlass(.circle)
        .accessibilityLabel(title)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: systemImage) }
    }
}

/// Hinweis mit „Rückgängig“ über der Leiste. Wie lange er steht, bestimmt der Bildschirm.
public struct UndoNotice: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var undone = 0
    let message: String
    let undo: () -> Void

    public init(_ message: String, undo: @escaping () -> Void) {
        self.message = message
        self.undo = undo
    }

    public var body: some View {
        let isLarge = dynamicTypeSize.isAccessibilitySize
        let layout = isLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Text(message)
                .typeRole(.quantity)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                undone += 1
                undo()
            } label: {
                Text("Rückgängig")
                    .typeRole(.quantity, weight: .bold)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(minHeight: Metrics.shoppingTarget)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(Haptics.takeBack, trigger: undone)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, isLarge ? 12 : 0)
        .marketGlass(.rect(cornerRadius: 30))
        .padding(.horizontal, Metrics.barHorizontalMargin)
        .accessibilityElement(children: .contain)
        .onChange(of: message, initial: true) {
            AccessibilityNotification.Announcement("\(message). Rückgängig möglich.").post()
        }
    }
}

/// Hinweis in einem Satz auf der Abteilungsfläche, mit einer Handlung.
public struct NoticeLine: View {
    let message: String
    let actionTitle: String?
    let action: () -> Void

    public init(_ message: String, actionTitle: String? = nil, action: @escaping () -> Void = {}) {
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                text.frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)
                button
            }
            VStack(alignment: .leading, spacing: 0) {
                text
                button
            }
        }
        .padding(.horizontal, Metrics.margin)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private var text: some View {
        Text(message).typeRole(.quantity).fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var button: some View {
        if let actionTitle {
            Button(action: action) {
                Text(actionTitle)
                    .typeRole(.quantity, weight: .bold)
                    .underline()
                    .frame(minHeight: 44)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
    }
}

/// Leere Liste: Papiertüte und Einladung zum Tippen.
public struct EmptyListPrompt: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isPlain) private var isPlain
    let isFirstLaunch: Bool

    /// - Parameter isFirstLaunch: Ohne „Zuletzt gekauft“ darunter ist die Tüte größer.
    public init(isFirstLaunch: Bool) { self.isFirstLaunch = isFirstLaunch }

    public var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ItemImage(.placeholder, size: isPlain || dynamicTypeSize.isAccessibilitySize ? 104 : isFirstLaunch ? 216 : 190)
                .frame(maxWidth: .infinity)
                .padding(.bottom, 14)
            Text("Was soll mit?").typeRole(.name)
            Text("Tipp unten ein, was ihr braucht. „Milch, Eier, Brot“ geht auch auf einmal.").typeRole(.quantity)
        }
        .padding(.horizontal, Metrics.margin)
        .accessibilityElement(children: .combine)
    }
}
