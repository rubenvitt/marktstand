import SwiftUI

extension IconColor {
    /// Im SVG stehen nur Hellwerte, den Dunkelwert setzt erst das Zeichnen ein.
    public var palette: AdaptiveColor {
        switch self {
        case .red: .init(0xE8432E, 0xFA5A42)
        case .redD: .init(0xB92A22, 0xCC463B)
        case .leaf: .init(0x2E8B4F, 0x4DB36F)
        case .leafD: .init(0x1B5E38, 0x30824D)
        case .yel: .init(0xFFD23F, 0xFFD84F)
        case .yelD: .init(0xF0A81E, 0xEFA521)
        case .crust: .init(0xA8581F, 0xCF7E40)
        case .crustD: .init(0x6E3413, 0xAC5E2D)
        case .crumb: .init(0xF9E3B8, 0xF9E3B8)
        case .egg: .init(0xEFC394, 0xEBBB88)
        case .eggD: .init(0xD2935C, 0xC98A54)
        case .white: AdaptiveColor(0xFFFFFF, 0xF4F6F8).plain(0xE1E8F0, 0xF4F6F8)
        case .shade: .init(0xCBDAE8, 0xB7C8D9)
        case .blue: .init(0x2C62C4, 0x6091EA)
        case .blueD: .init(0x1B4391, 0x4070CC)
        case .plum: .init(0x8E4FA8, 0xBD84D6)
        }
    }
}

extension IconColor {
    /// Deckkraft in Weiß, wo das System alles einfarbig zeichnet (getönte Widgets, Sperrbildschirm). Helles bleibt am deutlichsten.
    var monochromeOpacity: Double {
        let hex = palette.light
        let luminance = 0.299 * Double(hex >> 16 & 0xFF) + 0.587 * Double(hex >> 8 & 0xFF) + 0.114 * Double(hex & 0xFF)
        return 0.3 + 0.7 * luminance / 255
    }
}

extension EnvironmentValues {
    /// Bilder in Abstufungen von Weiß statt in Farbe.
    @Entry public var isMonochrome = false
}

/// Fertig umgerechnetes Bild. Unveränderlich und zwischengespeichert, beim Scrollen wird nichts neu geparst.
public final class Artwork: Equatable, Sendable {
    static let viewBox: CGFloat = 96

    let layers: [(path: Path, color: IconColor, opacity: Double)]
    /// Sichtbare Ware. Danach wird ausgerichtet, nicht nach der Zeichenfläche.
    let bounds: CGRect

    public init(_ icon: VectorIcon) {
        layers = icon.shapes.map { (Path($0.commands), $0.color, $0.opacity) }
        bounds = layers.reduce(CGRect.null) { $0.union($1.path.boundingRect) }
    }

    /// Nur was nicht verdeckt ist: Durchscheinende Flächen dürfen sich nicht überlagern, sonst verschwände Dunkles auf Hellem.
    /// Mischmodi wie `.copy` löschen beim Zeichnen von Widgets auch neben der Form.
    var visibleLayers: [(path: Path, color: IconColor)] {
        layers.indices.map { index in
            (layers[(index + 1)...].reduce(layers[index].path) { $0.subtracting($1.path) }, layers[index].color)
        }
    }

    // NSCache ist selbst threadsicher.
    nonisolated(unsafe) private static let cache = NSCache<NSString, Artwork>()

    /// Bild aus SVG-Text, `nil` wenn der Parser es ablehnt. Dann `placeholder` zeigen.
    public static func svg(_ text: String) -> Artwork? {
        if let cached = cache.object(forKey: text as NSString) { return cached }
        guard let icon = try? VectorIcon(svg: text) else { return nil }
        let artwork = Artwork(icon)
        cache.setObject(artwork, forKey: text as NSString)
        return artwork
    }

    nonisolated(unsafe) private static let seedCache = NSCache<NSString, Artwork>()

    /// Mitgeliefertes Bild nach Katalog-ID, etwa „milch“. Erst bei Bedarf gelesen: Alle 800 zusammen bremsen den Start.
    public static func seed(_ name: String) -> Artwork? {
        if let cached = seedCache.object(forKey: name as NSString) { return cached }
        guard let url = Bundle.module.url(forResource: name, withExtension: "svg", subdirectory: "Icons") else { return nil }
        guard let text = try? String(contentsOf: url, encoding: .utf8), let icon = try? VectorIcon(svg: text) else {
            assertionFailure("Mitgeliefertes Bild ungültig: \(name)")
            return nil
        }
        let artwork = Artwork(icon)
        seedCache.setObject(artwork, forKey: name as NSString)
        return artwork
    }

    /// Papiertüte für alles ohne eigenes Bild.
    public static let placeholder: Artwork = {
        guard let bag = seed("platzhalter") else { preconditionFailure("platzhalter.svg fehlt im Paket") }
        return bag
    }()

    public static func == (lhs: Artwork, rhs: Artwork) -> Bool { lhs === rhs }
}

extension IconPoint {
    fileprivate var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}

extension Path {
    fileprivate init(_ commands: [PathCommand]) {
        self.init { path in
            for command in commands {
                switch command {
                case .move(let end): path.move(to: end.cgPoint)
                case .line(let end): path.addLine(to: end.cgPoint)
                case .quad(let end, let control): path.addQuadCurve(to: end.cgPoint, control: control.cgPoint)
                case .cubic(let end, let control1, let control2):
                    path.addCurve(to: end.cgPoint, control1: control1.cgPoint, control2: control2.cgPoint)
                case .close: path.closeSubpath()
                }
            }
        }
    }
}

/// Ware eines Artikels. Der Rahmen ist die sichtbare Ware, nicht die Zeichenfläche.
/// Abgehakt oder draufgelegt bleibt ein Loch in Textfarbe stehen.
public struct ItemImage: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.department) private var department
    @Environment(\.isMonochrome) private var isMonochrome
    @Environment(\.isPlain) private var isPlain
    let artwork: Artwork
    let scale: CGFloat
    let state: ItemContent.State

    /// - Parameter size: Kantenlänge der ganzen Zeichenfläche.
    public init(_ artwork: Artwork, size: CGFloat, state: ItemContent.State = .listed) {
        self.artwork = artwork
        self.state = state
        scale = size / Artwork.viewBox
    }

    init(_ item: ItemContent, size: CGFloat) {
        self.init(item.artwork, size: size, state: item.state)
    }

    /// Sichtbare Ware so groß, wie sie in `box` passt.
    init(_ item: ItemContent, fitting box: CGSize) {
        self.init(item.artwork, fitting: box, state: item.state)
    }

    public init(_ artwork: Artwork, fitting box: CGSize, state: ItemContent.State = .listed) {
        let bounds = artwork.bounds
        self.artwork = artwork
        self.state = state
        scale = min(box.width / max(bounds.width, 1), box.height / max(bounds.height, 1))
    }

    private var isHole: Bool { state == .inCart || state == .added }

    public var body: some View {
        ZStack {
            if isHole {
                drawing(fill: department.ink)
                    .opacity(colorScheme == .dark ? 0.34 : 0.3)
                    .transition(.opacity)
            } else {
                drawing(fill: nil).transition(leaving)
            }
        }
        .animation(reduceMotion ? Motion.fade : Motion.leave, value: isHole)
        .frame(width: artwork.bounds.width * scale, height: artwork.bounds.height * scale)
        .accessibilityHidden(true)
    }

    /// In den Korb fällt die Ware nach unten, auf die Liste springt sie nach oben.
    private var leaving: AnyTransition {
        reduceMotion ? .opacity : .offset(y: state == .available || state == .added ? -24 : 24).combined(with: .opacity)
    }

    private func drawing(fill: AdaptiveColor?) -> some View {
        Canvas { context, _ in
            context.translateBy(x: 1, y: 1)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -artwork.bounds.minX, y: -artwork.bounds.minY)
            if isMonochrome, fill == nil {
                for layer in artwork.visibleLayers {
                    context.fill(layer.path, with: .color(.white.opacity(layer.color.monochromeOpacity)))
                }
                return
            }
            for layer in artwork.layers {
                context.opacity = fill == nil ? layer.opacity : 1
                context.fill(layer.path, with: .color((fill ?? layer.color.palette).color(for: colorScheme, isPlain: isPlain)))
            }
        }
        // 1 pt Luft, damit geglättete Kanten nicht abgeschnitten werden.
        .padding(-1)
    }
}
