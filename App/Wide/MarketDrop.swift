import CoreTransferable
import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let marketEntry = UTType(exportedAs: "dev.rubeen.marktstand.entry")
}

/// Ein gezogener Artikel oder Text aus einer anderen App. Beides in einem Typ: Sonst käme ein eigener Artikel,
/// der ja auch Text ist, ein zweites Mal auf die Liste.
enum MarketDrop: Codable, Transferable {
    /// - Parameter text: „2 l Milch“, für andere Listen und Apps.
    case entry(id: String, listID: String, text: String)
    case text(String)

    init(_ entry: ListEntry) {
        let parts = [entry.items.count == 1 ? entry.items[0].state.quantity?.text : nil, entry.name]
        self = .entry(id: entry.id, listID: entry.items[0].listID, text: parts.compactMap(\.self).joined(separator: " "))
    }

    var text: String {
        switch self {
        case .entry(_, _, let text), .text(let text): text
        }
    }

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .marketEntry)
        ProxyRepresentation { (drop: MarketDrop) in drop.text } importing: { MarketDrop.text($0) }
    }
}

/// Macht einen Stand zum Ziel und zeigt das beim Ziehen mit einem Rahmen in der Textfarbe.
struct StandDropTarget: ViewModifier {
    @State private var isTargeted = false
    let department: Department
    let isEnabled: Bool
    let drop: ([MarketDrop], Department) -> Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .overlay {
                    RoundedRectangle(cornerRadius: 26)
                        .strokeBorder(department.ink, style: StrokeStyle(lineWidth: 3, dash: [10, 7]))
                        .padding(EdgeInsets(top: 30, leading: 26, bottom: 6, trailing: 6))
                        .opacity(isTargeted ? 1 : 0)
                        .allowsHitTesting(false)
                }
                .dropDestination(for: MarketDrop.self) { items, _ in drop(items, department) } isTargeted: { isTargeted = $0 }
        } else {
            content
        }
    }
}
