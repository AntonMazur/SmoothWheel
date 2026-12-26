import AppKit
import ScrollCore

/// Each action carries the application captured when the menu was constructed.
struct AppScrollSelection {
    let bundleID: String
    let choice: AppScrollChoice
}

extension AppScrollChoice {
    func title(in presets: [SavedScrollPreset]) -> String {
        switch self {
        case .global: return "Use Global Settings"
        case .native: return "Native scrolling"
        case .builtIn(let preset): return preset.rawValue
        case .saved(let id):
            guard let name = presets.first(where: { $0.id == id })?.name else { return "Global settings" }
            // Older libraries allow saved names that coincide with app actions.
            let reserved = ["native scrolling", "use global settings", "global settings"]
            return reserved.contains(name.lowercased()) ? "\(name) (saved)" : name
        }
    }

    func unavailable(in presets: [SavedScrollPreset]) -> Bool {
        guard case .saved(let id) = self else { return false }
        return !presets.contains { $0.id == id }
    }
}

@MainActor enum AppScrollMenu {
    static func make(for id: String, selected: AppScrollChoice, presets: [SavedScrollPreset],
                     includeGlobal: Bool, target: AnyObject, action: Selector) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func append(_ choice: AppScrollChoice) {
            let title = choice == .native && includeGlobal ? "Native Scrolling" : choice.title(in: presets)
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = target
            item.representedObject = AppScrollSelection(bundleID: id, choice: choice)
            item.state = selected == choice ? .on : .off
        }
        if selected.unavailable(in: presets) {
            let item = menu.addItem(withTitle: "Preset unavailable · Using global settings", action: nil, keyEquivalent: "")
            item.isEnabled = false
            item.state = .on
        }
        if includeGlobal { append(.global) }
        append(.native)
        menu.addItem(.separator())
        for preset in ScrollPreset.allCases { append(.builtIn(preset)) }
        if !presets.isEmpty { menu.addItem(.separator()) }
        for preset in presets { append(.saved(preset.id)) }
        return menu
    }
}
