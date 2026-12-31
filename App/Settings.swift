import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var key: String

    var label: String {
        [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
            .filter { modifiers & UInt32($0.0) != 0 }
            .map(\.1)
            .joined() + key
    }
}

final class Settings: ObservableObject {
    static let shared = Settings()
    let store = UserDefaults(suiteName: "TG73Q3A26K.tabswitch")!
    var changed: () -> Void = {}

    @Published var showsMenuIcon: Bool { didSet { store.set(showsMenuIcon, forKey: "showsMenuIcon"); changed() } }
    @Published var maximumTabs: Int { didSet { store.set(maximumTabs, forKey: "maximumTabs"); changed() } }
    @Published var delay: Double { didSet { store.set(delay, forKey: "delay"); changed() } }
    @Published var shortcuts: [String: Shortcut] {
        didSet {
            store.set(try? JSONEncoder().encode(shortcuts), forKey: "shortcuts")
            changed()
        }
    }

    private init() {
        store.register(defaults: ["showsMenuIcon": true, "maximumTabs": 8, "delay": 150.0])
        showsMenuIcon = store.bool(forKey: "showsMenuIcon")
        maximumTabs = min(12, max(2, store.integer(forKey: "maximumTabs")))
        delay = min(500, max(0, store.double(forKey: "delay")))
        shortcuts = store.data(forKey: "shortcuts").flatMap { try? JSONDecoder().decode([String: Shortcut].self, from: $0) } ?? [
            "forward": Shortcut(keyCode: UInt32(kVK_Tab), modifiers: UInt32(controlKey), key: "⇥"),
            "reverse": Shortcut(keyCode: UInt32(kVK_Tab), modifiers: UInt32(controlKey | shiftKey), key: "⇥")
        ]
    }
}
