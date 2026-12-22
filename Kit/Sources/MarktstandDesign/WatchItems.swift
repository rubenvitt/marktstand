import SwiftUI
#if os(watchOS)
import WatchKit
#endif

/// Maße auf der Uhr, eine Spalte über die ganze Breite.
public enum WatchMetrics {
    public static let margin: CGFloat = 10
    static let rowHeight: CGFloat = 64
    @MainActor static var rowImage: CGFloat { isSmall ? 38 : 46 }
    static let check: CGFloat = 64
    /// 40 bis 42 mm: Der Haken soll ohne Scrollen ganz zu sehen sein.
    @MainActor static var isSmall: Bool {
        #if os(watchOS)
        WKInterfaceDevice.current().screenBounds.width < 190
        #else
        false
        #endif
    }
}

/// Der nächste Artikel auf der Uhr: Name, Ware und großer Haken. Die ganze Fläche ist das Ziel.
public struct WatchCurrentItem: View {
    @Environment(\.department) private var department
    let item: ItemContent
    let isDimmed: Bool
    let action: () -> Void

    /// - Parameter isDimmed: Always-On. Dann nur der Umriss des Hakens: Große helle Flächen dunkelt watchOS samt Schrift ab.
    public init(_ item: ItemContent, isDimmed: Bool, action: @escaping () -> Void) {
        self.item = item
        self.isDimmed = isDimmed
        self.action = action
    }

    public var body: some View {
        ItemButton(item: item, action: action) {
            VStack(alignment: .leading, spacing: 2) {
                FittingName(name: item.name, role: .current, scales: [0.62, 0.54, 0.46], isStruck: item.isHole)
                if !WatchMetrics.isSmall { detail }
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        if WatchMetrics.isSmall { detail }
                        ItemImage(item, fitting: WatchMetrics.isSmall ? CGSize(width: 70, height: 54) : CGSize(width: 100, height: 76))
                    }
                    Spacer(minLength: 8)
                    check
                }
                .padding(.top, WatchMetrics.isSmall ? 0 : 6)
            }
            .padding(.horizontal, WatchMetrics.margin)
            .padding(.bottom, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder private var detail: some View {
        if !item.secondLine.isEmpty { Text(item.secondLine).typeRole(.quantity) }
    }

    private var check: some View {
        Image(systemName: "checkmark")
            .font(.system(size: 28, weight: .semibold))
            .foregroundStyle(isDimmed ? department.ink : department.surface)
            .frame(width: WatchMetrics.check, height: WatchMetrics.check)
            .background {
                if isDimmed {
                    Circle().strokeBorder(department.ink, lineWidth: 2)
                } else {
                    Circle().fill(department.ink)
                }
            }
    }
}

/// Weiterer Artikel auf der Uhr: Ware, Name und Menge in einer Reihe.
public struct WatchItemRow: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let item: ItemContent
    let action: () -> Void

    public init(_ item: ItemContent, action: @escaping () -> Void) {
        self.item = item
        self.action = action
    }

    public var body: some View {
        ItemButton(item: item, action: action) {
            HStack(spacing: 8) {
                // Große Schrift braucht die ganze Breite für den Namen.
                if !dynamicTypeSize.isAccessibilitySize {
                    ItemImage(item, fitting: CGSize(width: WatchMetrics.rowImage, height: WatchMetrics.rowImage))
                        .frame(width: WatchMetrics.rowImage)
                }
                VStack(alignment: .leading, spacing: 0) {
                    FittingName(name: item.name, role: .nameDense, isStruck: item.isHole)
                    SecondLine(item: item, role: .quantityDense)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, WatchMetrics.margin)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: WatchMetrics.rowHeight)
        }
    }
}
