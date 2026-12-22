import MarktstandCore
import MarktstandDesign
import MarktstandStore

extension Artwork {
    static func of(_ source: ArtworkSource?) -> Artwork {
        switch source {
        case .catalog(let id): .seed(id) ?? .placeholder
        case .drawn(let svg): .svg(svg) ?? .placeholder
        case nil: .placeholder
        }
    }
}
