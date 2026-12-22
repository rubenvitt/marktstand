import SwiftUI

struct SettingsWindow: View {
    let model: AppModel

    var body: some View {
        TabView {
            Tab("Allgemein", systemImage: "gearshape") { GeneralSettings() }
            Tab("Preise", systemImage: "eurosign.circle") { Form { PriceSettings(model: model) }.formStyle(.grouped) }
            Tab("Bilder und Abteilungen", systemImage: "paintbrush") {
                SmartSettingsView(store: model.store, queue: model.smart).formStyle(.grouped)
            }
        }
        .frame(width: 540)
        .frame(minHeight: 260, maxHeight: 620)
    }
}

private struct GeneralSettings: View {
    @AppStorage(Preferences.menuBarKey) private var showsMenuBarExtra = true
    @AppStorage(Preferences.hotKeyKey) private var usesHotKey = true

    var body: some View {
        Form {
            Section {
                Toggle("Liste in der Menüleiste", isOn: $showsMenuBarExtra)
            } footer: {
                Text("Eintragen und abhaken, ohne die App zu öffnen.")
            }
            Section {
                Toggle(isOn: $usesHotKey) { LabeledContent("Tastenkürzel zum Hinzufügen", value: HotKey.title) }
                    .onChange(of: usesHotKey) { HotKey.shared.update() }
            } footer: {
                Text(HotKey.shared.isTaken ? "Eine andere App benutzt dieses Kürzel schon." : "Öffnet das Eingabefeld über jeder App, solange Marktstand läuft.")
            }
        }
        .formStyle(.grouped)
    }
}
