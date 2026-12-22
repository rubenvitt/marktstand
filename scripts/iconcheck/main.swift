import Foundation

// Prüft SVG-Dateien mit genau dem Leser der App: iconcheck <Datei>…
var failures = 0
for path in CommandLine.arguments.dropFirst() {
    do {
        let icon = try VectorIcon(svg: String(contentsOfFile: path, encoding: .utf8))
        let colors = Set(icon.shapes.map(\.color)).count
        if colors > 6 { failures += 1; print("\(path): \(colors) Farben, erlaubt sind 6") }
    } catch {
        failures += 1
        print("\(path): \(error)")
    }
}
print("\(CommandLine.arguments.count - 1) geprüft, \(failures) abgewiesen")
exit(failures == 0 ? 0 : 1)
