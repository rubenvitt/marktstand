import AppKit
import Carbon.HIToolbox

/// Systemweites Tastenkürzel ⌃⌥⌘E. `RegisterEventHotKey` hört nur dieses eine Kürzel und braucht deshalb keine Berechtigung.
@MainActor @Observable
final class HotKey {
    static let shared = HotKey()
    static let title = "⌃⌥⌘E"

    /// Eine andere App hat das Kürzel schon.
    private(set) var isTaken = false
    @ObservationIgnored private var reference: EventHotKeyRef?
    @ObservationIgnored private var hasHandler = false

    /// Nach dem Start und nach jeder Änderung der Einstellung.
    func update() {
        if let reference { UnregisterEventHotKey(reference) }
        (reference, isTaken) = (nil, false)
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: Preferences.hotKeyKey) as? Bool ?? true, defaults.string(forKey: "testStore") == nil else { return }
        installHandler()
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_E), UInt32(controlKey | optionKey | cmdKey), EventHotKeyID(signature: 0x4D4B_5354, id: 1),
            GetApplicationEventTarget(), 0, &reference)
        isTaken = status != noErr
    }

    private func installHandler() {
        guard !hasHandler else { return }
        hasHandler = true
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { QuickPanel.toggle() }
            return noErr
        }, 1, &type, nil, nil)
    }
}
