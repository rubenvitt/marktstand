import CoreTransferable
import UniformTypeIdentifiers

extension UTType {
    static let marktstandEntries = UTType(exportedAs: "dev.rubeen.marktstand.entries")
}

/// Gezogene Artikel. In anderen Apps kommen sie als Text an.
struct DraggedEntries: Codable, Hashable, Transferable {
    var listID: String
    var ids: [String]
    var text: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .marktstandEntries)
        ProxyRepresentation(exporting: \.text)
    }
}

/// Was eine Abteilung annimmt: eigene Artikel (dann eine Korrektur) oder Text aus anderen Apps (dann neue Artikel).
enum DropPayload: Transferable {
    case entries(DraggedEntries)
    case text(String)

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation { (entries: DraggedEntries) in DropPayload.entries(entries) }
        ProxyRepresentation { (text: String) in DropPayload.text(text) }
    }
}
