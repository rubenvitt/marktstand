import SwiftUI

/// Farbe mit eigenem Wert für hell und dunkel, ohne UIKit (Kit baut auch für macOS und watchOS).
public struct AdaptiveColor: ShapeStyle, Hashable {
    let light: UInt32
    let dark: UInt32
    /// Werte der schlichten Ansicht, wo sie abweichen.
    private var plainLight: UInt32?
    private var plainDark: UInt32?

    init(_ light: UInt32, _ dark: UInt32) {
        self.light = light
        self.dark = dark
    }

    func plain(_ light: UInt32, _ dark: UInt32) -> AdaptiveColor {
        var copy = self
        (copy.plainLight, copy.plainDark) = (light, dark)
        return copy
    }

    public func color(for scheme: ColorScheme, isPlain: Bool = false) -> Color {
        let hex = scheme == .dark ? (isPlain ? plainDark : nil) ?? dark : (isPlain ? plainLight : nil) ?? light
        return Color(
            .sRGB,
            red: Double(hex >> 16 & 0xFF) / 255,
            green: Double(hex >> 8 & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    public func resolve(in environment: EnvironmentValues) -> Color {
        color(for: environment.colorScheme, isPlain: environment.isPlain)
    }
}

extension AdaptiveColor {
    /// Schrift und Zeichen auf Glas, zugleich Fläche der gefüllten Taste.
    public static let control = AdaptiveColor(0x1A2230, 0xFFFFFF)
    /// Schrift auf der gefüllten Taste.
    public static let onControl = AdaptiveColor(0xFFFFFF, 0x1A2230)
    /// Tönung unter dem Glas, damit Schrift auf jeder Abteilungsfarbe lesbar bleibt.
    static let glassTint = AdaptiveColor(0xFFFFFF, 0x1E222C)
}

extension Department {
    public var surface: AdaptiveColor { colors.surface.plain(0xFFFFFF, 0x141518) }
    public var ink: AdaptiveColor { colors.ink.plain(0x1A2230, 0xF2F3F5) }
    /// Kleine Marke statt einer Fläche. In der schlichten Ansicht hell etwas dunkler als die Fläche, damit sie auf Weiß trägt.
    public var accent: AdaptiveColor {
        let surface = colors.surface
        return surface.plain(surface.light.mapChannels { $0 * 78 / 100 }, surface.light)
    }
    /// Zarte Unterlage kleiner Bilder in der schlichten Ansicht. Ohne sie verschwände weiße Ware auf Weiß.
    var tile: AdaptiveColor {
        let surface = colors.surface
        return surface.plain(surface.light.mapChannels { 255 - (255 - $0) * 45 / 100 }, surface.dark.mapChannels { min(255, $0 + 14) })
    }

    private var colors: (surface: AdaptiveColor, ink: AdaptiveColor) {
        switch self {
        case .produce: (.init(0xA5D073, 0x12291A), .init(0x15301B, 0xE4F5DA))
        case .bakery: (.init(0xF3BC66, 0x2E1909), .init(0x3A1E05, 0xFFE9C7))
        case .meat: (.init(0xF28F7A, 0x41120C), .init(0x340C05, 0xFFE1D8))
        case .chilled: (.init(0xA4D2EF, 0x10283F), .init(0x0B2A42, 0xDDF0FC))
        case .frozen: (.init(0xCEEFF3, 0x0A2C33), .init(0x0C3038, 0xDDF5F9))
        case .pantry: (.init(0xCDBBEE, 0x261C44), .init(0x241646, 0xE9E0FF))
        case .sweets: (.init(0xEE96D6, 0x3A1036), .init(0x3A0A30, 0xFFDFF6))
        case .drinks: (.init(0x7CCFBC, 0x002D26), .init(0x06302A, 0xD3F6EC))
        case .drugstore: (.init(0xF6B0B5, 0x3B1826), .init(0x451423, 0xFFE0E4))
        case .household: (.init(0x90A9EB, 0x17234F), .init(0x0A1433, 0xE3E9F8))
        case .pet: (.init(0xBDB98C, 0x1F210C), .init(0x26240A, 0xF3EFCB))
        case .other: (.init(0xC9C7CD, 0x28272B), .init(0x26242B, 0xEEECF2))
        case .own(let own): own.color.colors
        }
    }
}

extension UInt32 {
    fileprivate func mapChannels(_ transform: (UInt32) -> UInt32) -> UInt32 {
        [16, 8, 0].reduce(0) { $0 | transform(self >> $1 & 0xFF) << $1 }
    }
}

extension EnvironmentValues {
    /// Abteilung, auf deren Fläche ein Baustein steht. `DepartmentBand` setzt sie.
    @Entry public var department: Department = .other
}

extension View {
    /// Setzt Abteilung und Textfarbe für alles darunter.
    public func department(_ department: Department) -> some View {
        environment(\.department, department).foregroundStyle(department.ink)
    }
}
