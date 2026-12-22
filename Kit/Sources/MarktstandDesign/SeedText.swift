import Foundation

extension Artwork {
    /// SVG-Text der mitgelieferten Bilder nach Dateiname, Vorlagen für neu gezeichnete.
    public static let seedTexts: [String: String] = {
        let urls = Bundle.module.urls(forResourcesWithExtension: "svg", subdirectory: "Icons") ?? []
        return urls.reduce(into: [:]) { texts, url in
            let name = url.deletingPathExtension().lastPathComponent
            // Die Papiertüte ist der Ersatz, kein Vorbild.
            if name != "platzhalter" { texts[name] = try? String(contentsOf: url, encoding: .utf8) }
        }
    }()
}
