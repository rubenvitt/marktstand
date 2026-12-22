#if DEBUG
import FoundationModels
import MarktstandCore
import MarktstandDesign
import MarktstandStore
import SwiftUI

/// Zeichnet dieselben 20 Artikel mit Haiku und dem Modell auf dem Gerät und wertet Jev aus. Kostet Geld, startet nur auf Knopfdruck.
struct ComparisonView: View {
    let queue: SmartQueue
    @State private var rows = ComparisonArticle.all.map { ComparisonRow(name: $0.name, department: $0.department) }
    @State private var samples: [JevSample] = []
    @State private var work: Task<Void, Never>?
    @State private var problem: String?
    @State private var export: Image?

    private var entries: [JevSample.Entry] {
        guard let url = Bundle.main.url(forResource: "testliste-unbekannt", withExtension: "json"), let data = try? Data(contentsOf: url)
        else { return [] }
        return (try? JSONDecoder().decode([JevSample.Entry].self, from: data)) ?? []
    }

    var body: some View {
        List {
            Section {
                Button("Mit Haiku zeichnen") { start(drawWithHaiku) }
                Button("Auf dem Gerät zeichnen") { start(drawOnDevice) }.disabled(deviceProblem != nil)
                if let deviceProblem { Text(deviceProblem).foregroundStyle(.secondary) }
            } header: {
                Text("Bilder")
            } footer: {
                Text("""
                    \(rows.count) Bilder mit Haiku kosten etwa \(dollars(rows.count * SmartService.claude.typicalCost)), \
                    höchstens \(dollars(rows.count * 2 * SmartService.claude.reserve)). Auf dem Gerät kostet es nichts. \
                    Der Vergleich zählt nicht zum Tageslimit.
                    """)
            }
            if work != nil {
                Section { Button("Abbrechen", role: .destructive) { work?.cancel() } }
            }
            if rows.contains(where: { $0.haiku != nil || $0.device != nil }) {
                Section {
                    ComparisonSheet(rows: rows)
                    if let export {
                        ShareLink("Als Bild teilen", item: export, preview: SharePreview("Bildvergleich", image: export))
                    }
                }
            }
            jev
        }
        .navigationTitle("Modellvergleich")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear { work?.cancel() }
        .alert("Abgebrochen", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
        } message: { Text(problem ?? "") }
    }

    private var jev: some View {
        Section {
            Button("Jev auswerten") { start(evaluateJev) }
            if !samples.isEmpty {
                Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 6) {
                    GridRow { Text("Schwelle"); Text("Treffer"); Text("Falsch"); Text("Unklar") }.font(.caption).foregroundStyle(.secondary)
                    ForEach(JevSample.rows(samples)) { row in
                        GridRow {
                            Text(row.threshold, format: .number.precision(.fractionLength(2)))
                            Text(row.hits, format: .number)
                            Text(row.wrong, format: .number)
                            Text(row.unclear, format: .number)
                        }
                    }
                }
                .monospacedDigit()
                Text("\(samples.count) Artikel ausgewertet").foregroundStyle(.secondary)
            }
        } header: {
            Text("Abteilungen")
        } footer: {
            Text("""
                \(entries.count) Artikel kosten etwa \(dollars(entries.count * SmartService.jev.typicalCost)), \
                höchstens \(dollars(entries.count * SmartService.jev.reserve)). Jev bekommt hier alle Artikel, auch die, \
                die sonst lokale Regeln einordnen. Zu Recht unklar zählt als Treffer.
                """)
        }
    }

    private var deviceProblem: String? {
        switch SystemLanguageModel.default.availability {
        case .available: nil
        case .unavailable(.deviceNotEligible): "Dieses Gerät hat kein eigenes Modell."
        case .unavailable(.appleIntelligenceNotEnabled): "Apple Intelligence ist ausgeschaltet."
        case .unavailable(.modelNotReady): "Das Modell auf dem Gerät wird noch geladen."
        case .unavailable: "Das Modell auf dem Gerät ist nicht verfügbar."
        }
    }

    // MARK: - Ablauf

    private func start(_ action: @escaping () async throws -> Void) {
        guard work == nil else { return }
        work = Task {
            do {
                try await action()
            } catch is CancellationError {
            } catch {
                // Ohne Text des Anbieters, der könnte Teile der Anfrage enthalten.
                problem = "Der Dienst hat nicht geantwortet oder der Schlüssel fehlt. Einzelheiten stehen in den Einstellungen und im Protokoll."
            }
            work = nil
            let renderer = ImageRenderer(content: ComparisonSheet(rows: rows).padding().frame(width: 480).background(.white))
            renderer.scale = 2
            export = renderer.uiImage.map(Image.init(uiImage:))
        }
    }

    private func drawWithHaiku() async throws {
        // Nach einem Abbruch geht es beim ersten fehlenden Bild weiter, Bezahltes bleibt.
        if rows.allSatisfy({ $0.haiku != nil }) { for index in rows.indices { rows[index].haiku = nil } }
        for index in rows.indices where rows[index].haiku == nil {
            try Task.checkCancellation()
            let start = ContinuousClock.now
            let (icon, cost) = try await queue.compare(rows[index].name, rows[index].department)
            rows[index].haiku = .init(icon: icon, duration: .now - start, cost: cost)
        }
    }

    private func drawOnDevice() async throws {
        for index in rows.indices {
            try Task.checkCancellation()
            let row = rows[index]
            let examples = try await queue.examples(for: row.name, row.department)
            let start = ContinuousClock.now
            let icon: DrawnIcon
            do {
                icon = try await drawIcon(article: row.name, department: row.department, examples: examples) { prompt in
                    // Je Versuch eine neue Sitzung, wie bei Haiku ohne Verlauf.
                    let session = LanguageModelSession(instructions: prompt.system)
                    // Ohne Obergrenze zeichnet das kleine Modell minutenlang weiter. Ein Bild braucht rund 600 Token.
                    let options = GenerationOptions(maximumResponseTokens: 1_500)
                    return .svg(try await session.respond(to: prompt.user, options: options).content)
                }
            } catch let error as CancellationError {
                throw error
            } catch {
                // Mit Grund: Ein zu langer Kontext sagt nichts über die Bilder des Modells.
                icon = DrawnIcon(rejections: ["Abbruch, \(error.localizedDescription)"])
            }
            rows[index].device = .init(icon: icon, duration: .now - start, cost: 0)
        }
    }

    private func evaluateJev() async throws {
        let entries = entries
        if samples.count == entries.count { samples = [] }
        for entry in entries.dropFirst(samples.count) {
            try Task.checkCancellation()
            samples.append(try await queue.sample(entry))
        }
    }
}

private struct ComparisonRow: Identifiable {
    struct Result {
        var icon: DrawnIcon
        var duration: Duration
        var cost: Int
    }

    var name: String
    var department: Department
    var haiku: Result?
    var device: Result?
    var id: String { name }
}

/// Bildschirm und Export zeigen dieselbe Tabelle.
private struct ComparisonSheet: View {
    let rows: [ComparisonRow]

    var body: some View {
        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 12) {
            GridRow {
                Text("Artikel")
                Text(SmartService.claude.model)
                Text("Auf dem Gerät")
            }
            .font(.caption.bold())
            ForEach(rows) { row in
                GridRow {
                    Text(row.name)
                    cell(row.haiku, row.department)
                    cell(row.device, row.department)
                }
                .environment(\.department, row.department)
            }
            GridRow {
                Text("Summe")
                Text(summary(rows.compactMap(\.haiku)))
                Text(summary(rows.compactMap(\.device)))
            }
            .font(.caption.bold())
        }
        .font(.caption)
        // In einer Listenzeile kürzte SwiftUI sonst mehrzeilige Zellen.
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private func cell(_ result: ComparisonRow.Result?, _ department: Department) -> some View {
        if let result {
            VStack(alignment: .leading, spacing: 4) {
                if let artwork = result.icon.svg.flatMap(Artwork.svg) {
                    ItemImage(artwork, size: 72).background(department.surface, in: .rect(cornerRadius: 8))
                } else {
                    Text("Kein Bild").frame(height: 72)
                }
                Text("\(seconds(result.duration)), \(dollars(result.cost))")
                ForEach(result.icon.rejections, id: \.self) { Text("Abgelehnt: \($0)") }
            }
        } else {
            Text("–").accessibilityLabel("Noch nicht gezeichnet")
        }
    }

    private func summary(_ results: [ComparisonRow.Result]) -> String {
        guard !results.isEmpty else { return "–" }
        let accepted = results.count { $0.icon.svg != nil }
        let average = results.map(\.duration).reduce(.zero, +) / results.count
        return """
            \(accepted) von \(results.count) angenommen (\((Double(accepted) / Double(results.count)).formatted(.percent.precision(.fractionLength(0)))))
            im Schnitt \(seconds(average))
            \(dollars(results.map(\.cost).reduce(0, +)))
            """
    }

    private func seconds(_ duration: Duration) -> String {
        duration.formatted(.units(allowed: [.seconds], width: .narrow, fractionalPart: .show(length: 1)))
    }
}
#endif
