#if DEBUG
import AppKit
import SwiftUI

/// Bedient die App von innen, für Bildschirmfotos und zum Ausprobieren ohne Berechtigung für Bedienungshilfen.
/// `-appearance dark|light`, `-inspector YES`, `-windowSize 900x600`, `-script "type tom; key down; key return; wait 300; dump"`.
/// Nur zusammen mit `-testStore`.
@MainActor enum DebugScript {
    static weak var window: ListWindow?
    static var openSettings: (() -> Void)?

    static func run() {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: "testStore") != nil else { return }
        if let appearance = defaults.string(forKey: "appearance") { NSApp.appearance = NSAppearance(named: appearance == "dark" ? .darkAqua : .aqua) }
        guard let script = defaults.string(forKey: "script") else { return }
        Task {
            try? await Task.sleep(for: .seconds(2))
            // Zeit für `mac-photos.sh`, das Fenster aus der Kachelung zu lösen.
            await perform("windows", "")
            try? await Task.sleep(for: .milliseconds(700))
            if let size = defaults.string(forKey: "windowSize")?.split(separator: "x").compactMap({ Double($0) }), size.count == 2 {
                main?.setContentSize(NSSize(width: size[0], height: size[1]))
                main?.center()
            }
            for step in script.split(separator: ";") {
                let parts = step.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 1).map(String.init)
                guard let command = parts.first else { continue }
                await perform(command, parts.count > 1 ? parts[1] : "")
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }

    private static var main: NSWindow? { NSApp.windows.first { $0.isVisible && $0.styleMask.contains(.resizable) } }

    private static func perform(_ command: String, _ value: String) async {
        switch command {
        case "wait": try? await Task.sleep(for: .milliseconds(Int(value) ?? 500))
        case "type": 
            for character in value {
                key(String(character), 0)
                try? await Task.sleep(for: .milliseconds(60))
            }
        case "key":
            var parts = value.split(separator: "+").map(String.init)
            let (characters, code) = keys[parts.removeLast()] ?? (String(value.last!), 0)
            var flags: NSEvent.ModifierFlags = []
            for part in parts { flags.insert(part == "cmd" ? .command : part == "shift" ? .shift : part == "alt" ? .option : .control) }
            key(characters, code, flags)
        case "focus": window?.focusRequest = value == "entry" ? .entry : value == "search" ? .search : .list
        case "select": window?.select(window?.entries.first { $0.name == value }?.id)
        case "undo": window?.undoManager?.undo()
        case "redo": window?.undoManager?.redo()
        case "inspector": window?.isInspectorShown = true
        case "drop": _ = window?.drop([.text(value.replacing("|", with: "\n"))], on: .other)
        case "settings":
            openSettings?()
            guard let tab = Int(value) else { return }
            try? await Task.sleep(for: .milliseconds(500))
            let toolbar = NSApp.windows.compactMap(\.toolbar).first { $0.items.count == 3 && $0.selectedItemIdentifier != nil }
            if let item = toolbar?.items[tab] { NSApp.sendAction(item.action!, to: item.target, from: item) }
        case "quick": QuickPanel.toggle()
        case "menubar": NSApp.windows.lazy.compactMap { statusButton(in: $0.contentView) }.first?.performClick(nil)
        // Inhalt der Menüleiste in einem gewöhnlichen Fenster.
        case "menubarContent":
            guard case .success(let model) = AppDelegate.model, let lists = AppDelegate.lists else { return }
            let window = NSWindow(contentViewController: NSHostingController(rootView: QuickAdd(model: model, lists: lists, showsList: true).marketLook(model, asks: false)))
            window.isReleasedWhenClosed = false
            window.title = "Menüleiste"
            window.makeKeyAndOrderFront(nil)
        case "windows": for window in NSApp.windows where window.isVisible { print("WINDOW", window.windowNumber, type(of: window), window.title, window.frame.size, "min", window.contentMinSize, "Fokus", window.firstResponder.map { "\(type(of: $0))" } ?? "-", window.isKeyWindow) }
        // Über die Ausgabe statt in eine Datei: Den Container der App darf das Terminal nicht ohne Rückfrage lesen.
        case "shot":
            for window in NSApp.windows where window.isVisible && window.frame.width > 200 {
                guard let view = window.contentView?.superview ?? window.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: image)
                print("SHOT", window.windowNumber, image.representation(using: .png, properties: [:])?.base64EncodedString() ?? "")
            }
        case "dump":
            let names = window?.entries.map { "\($0.department.rawValue):\($0.name)=\($0.detail)" }.joined(separator: " | ") ?? "-"
            print("DUMP", names, "· Inspector", window?.isInspectorShown ?? false, "· Auswahl", window?.selected.map(\.name) ?? [], "· Text", window?.entry.text ?? "", "· Undo", window?.undoManager?.undoActionName ?? "-", "· Fokus", NSApp.keyWindow?.firstResponder.map { "\(type(of: $0))" } ?? "kein Fenster")
        case "quit": NSApp.terminate(nil)
        default: print("Unbekannt:", command)
        }
        fflush(stdout)
    }

    private static let keys: [String: (String, UInt16)] = [
        "return": ("\r", 36), "tab": ("\t", 48), "space": (" ", 49), "escape": ("\u{1B}", 53), "delete": ("\u{7F}", 51),
        "left": ("\u{F702}", 123), "right": ("\u{F703}", 124), "down": ("\u{F701}", 125), "up": ("\u{F700}", 126),
    ]

    private static func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) {
        guard let window = NSApp.keyWindow ?? NSApp.windows.first(where: { ($0 is QuickPanel || $0.title == "Menüleiste") && $0.isVisible }) ?? main else { return }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            guard let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
            else { continue }
            // Ohne aktives Fenster, etwa bei gesperrtem Bildschirm, erreichen Kürzel das Menü sonst nicht.
            if type == .keyDown, flags.contains(.command), NSApp.mainMenu?.performKeyEquivalent(with: event) == true { return }
            NSApp.sendEvent(event)
        }
    }

    private static func statusButton(in view: NSView?) -> NSStatusBarButton? {
        guard let view else { return nil }
        return view as? NSStatusBarButton ?? view.subviews.lazy.compactMap { statusButton(in: $0) }.first
    }
}

struct DebugHooks: ViewModifier {
    let window: ListWindow
    @Environment(\.openSettings) private var openSettings

    func body(content: Content) -> some View {
        content.onAppear {
            DebugScript.window = window
            DebugScript.openSettings = { openSettings() }
        }
    }
}
#endif
