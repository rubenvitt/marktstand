import MarktstandStore
import SwiftUI

/// Einstellungen für Jev und Claude. Für einen NavigationStack gedacht.
struct SmartSettingsView: View {
    let store: ListStore
    let queue: SmartQueue
    @State private var status: SmartStatus?
    @State private var problem: String?

    var body: some View {
        Form {
            if let status {
                ForEach(SmartService.allCases, id: \.self) { service in
                    ServiceSection(service: service, status: status.services[service] ?? .init(), store: store, queue: queue, problem: $problem)
                }
                limit(status)
                usage(status)
            }
            #if DEBUG && os(iOS)
            Section("Entwicklung") {
                NavigationLink("Modelle vergleichen") { ComparisonView(queue: queue) }
            }
            #endif
        }
        .navigationTitle("Bilder und Abteilungen")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            do {
                for try await status in store.smartStatus() { self.status = status }
            } catch { problem = "Die Einstellungen sind nicht lesbar." }
        }
        .alert("Hinweis", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
        } message: { Text(problem ?? "") }
    }

    private func limit(_ status: SmartStatus) -> some View {
        Section {
            Stepper(value: change(status.limit.calls) { SmartLimit(calls: $0, cost: status.limit.cost) }, in: 0...1_000, step: 10) {
                LabeledContent("Aufrufe", value: status.limit.calls.formatted())
            }
            Stepper(value: change(status.limit.cost) { SmartLimit(calls: status.limit.calls, cost: $0) }, in: 0...5_000_000_000, step: 50_000_000) {
                LabeledContent("Kosten", value: dollars(status.limit.cost))
            }
        } header: {
            Text("Höchstens pro Tag")
        } footer: {
            Text("Eine geteilte Liste bekommt höchstens ein Drittel davon. So können andere dein Limit nicht aufbrauchen.")
        }
    }

    private func usage(_ status: SmartStatus) -> some View {
        Section {
            ForEach(SmartService.allCases, id: \.self) { service in
                let usage = status.services[service] ?? .init()
                LabeledContent(service.task) {
                    Text("\(usage.calls) \(usage.calls == 1 ? "Aufruf" : "Aufrufe"), ca. \(dollars(usage.cost))")
                }
            }
            if status.isLimitReached {
                Label("Tageslimit erreicht. Morgen geht es weiter.", systemImage: "pause.circle")
            }
            ForEach(status.exhaustedLists, id: \.self) { name in
                Label("„\(name)“ hat ihren Anteil für heute aufgebraucht.", systemImage: "pause.circle")
            }
        } header: {
            Text("Heute")
        } footer: {
            Text("Geschätzt aus den Listenpreisen. Laufende und abgebrochene Aufrufe zählen mit dem Höchstpreis. Es gilt die Abrechnung des Anbieters.")
        }
    }

    private func change(_ value: Int, _ limit: @escaping (Int) -> SmartLimit) -> Binding<Int> {
        Binding { value } set: { newValue in
            do { try store.setSmartLimit(limit(newValue)) } catch { problem = "Das Limit wurde nicht gespeichert." }
        }
    }
}

private struct ServiceSection: View {
    let service: SmartService
    let status: SmartStatus.Service
    let store: ListStore
    let queue: SmartQueue
    @Binding var problem: String?

    @State private var hasKey = false
    @State private var input = ""
    @State private var isChecking = false
    @State private var result: String?
    @State private var asksToRemove = false

    var body: some View {
        Section {
            Toggle(service.task, isOn: Binding { status.isEnabled } set: { isOn in
                do { try store.setSmartService(service, enabled: isOn) } catch { problem = "Die Einstellung wurde nicht gespeichert." }
            })
            if hasKey {
                LabeledContent("Schlüssel", value: "Gespeichert")
                Button(isChecking ? "Wird geprüft …" : "Schlüssel prüfen", action: check).disabled(isChecking)
                Button("Schlüssel entfernen", role: .destructive) { asksToRemove = true }
                    .confirmationDialog("Schlüssel entfernen?", isPresented: $asksToRemove, titleVisibility: .visible) {
                        Button("Entfernen", role: .destructive) { save(nil) }
                    } message: {
                        Text("Fertige Bilder und Abteilungen bleiben erhalten.")
                    }
            } else {
                SecureField("Schlüssel von \(service.provider)", text: $input)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit(saveInput)
                Button("Speichern und prüfen", action: saveInput).disabled(input.isEmpty)
            }
            if let result { Text(result).foregroundStyle(.secondary) }
            if let pause = status.pause { Label(text(pause), systemImage: "exclamationmark.triangle") }
        } header: {
            Text("\(service.product) von \(service.provider)")
        } footer: {
            Text(service.privacy)
        }
        .task { readKey() }
    }

    private func text(_ pause: SmartPause) -> String {
        let until = status.pausedUntil?.formatted(date: .omitted, time: .shortened) ?? "später"
        return switch pause {
        case .keyRejected: "\(service.provider) lehnt den Schlüssel ab. Prüfe ihn oder trage einen neuen ein."
        case .rateLimited: "Zu viele Anfragen. Weiter um \(until)."
        case .spendCap: "Guthaben oder Ausgabenlimit bei \(service.provider) ist aufgebraucht."
        case .unavailable: "\(service.provider) antwortet gerade nicht richtig. Nächster Versuch um \(until)."
        }
    }

    private func readKey() {
        do { hasKey = try queue.hasKey(for: service) } catch { result = "Der Schlüsselbund ist gerade nicht lesbar." }
    }

    private func saveInput() {
        guard let key = APIKey(input) else {
            result = "Das sieht nicht nach einem Schlüssel aus."
            return
        }
        input = ""
        save(key)
    }

    private func save(_ key: APIKey?) {
        result = nil
        Task {
            do { try await queue.setKey(key, for: service) } catch { problem = "Der Schlüsselbund hat die Änderung nicht angenommen." }
            readKey()
            if key != nil, hasKey { check() }
        }
    }

    private func check() {
        isChecking = true
        Task {
            result = switch await queue.checkKey(for: service) {
            case .accepted: "Der Schlüssel funktioniert."
            case .rejected: "\(service.provider) lehnt den Schlüssel ab."
            case .unreachable: "\(service.provider) ist gerade nicht erreichbar. Der Schlüssel bleibt gespeichert."
            case .missing: "Es ist kein Schlüssel gespeichert."
            }
            isChecking = false
        }
    }
}

/// Beträge in US-Dollar wie auf der Rechnung, bei Kleinstbeträgen mit mehr Stellen.
func dollars(_ nano: Int) -> String {
    (Double(nano) / 1e9).formatted(.currency(code: "USD").precision(.fractionLength(2...4)))
}

private extension SmartService {
    var product: String {
        switch self {
        case .jev: "Jev"
        case .claude: "Claude"
        }
    }

    var provider: String {
        switch self {
        case .jev: "TypeSafe"
        case .claude: "Anthropic"
        }
    }

    var task: String {
        switch self {
        case .jev: "Abteilungen zuordnen"
        case .claude: "Bilder zeichnen, neue Abteilungen"
        }
    }

    @MainActor var privacy: String {
        switch self {
        case .jev: "Für Artikel, die die App nicht kennt, gehen der Name und bis zu fünf ähnliche eigene Zuordnungen an TypeSafe, sonst nichts. Der Schlüssel bleibt auf diesem \(Platform.device)."
        case .claude: "Für Artikel ohne Bild gehen Name und Abteilung an Anthropic. Passt keine Abteilung, gehen der Name und die Namen aller Abteilungen dieser Liste dorthin, und Claude legt bei Bedarf eine neue an. Sonst nichts. Bild und Abteilung sehen alle, die die Liste teilen. Der Schlüssel bleibt auf diesem \(Platform.device)."
        }
    }
}
