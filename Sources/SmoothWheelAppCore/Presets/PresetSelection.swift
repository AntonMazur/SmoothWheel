import Foundation
import ScrollCore

/// Immutable values for one refresh of the library or menu.
struct PresetSelection {
    let presets: [SavedScrollPreset]
    let activeID: UUID?
    let loadIssue: SavedPresetError?
    let configuration: ScrollConfiguration

    var builtIn: ScrollPreset? {
        guard activeID == nil else { return nil }
        return ScrollPreset.matching(speed: configuration.speed, smoothing: configuration.smoothing)
    }

    func title(for preset: SavedScrollPreset) -> String {
        let modified = activeID == preset.id && configuration != preset.configuration
        return preset.name + (modified ? " — Modified" : "")
    }

    var title: String {
        if let active = presets.first(where: { $0.id == activeID }) { return title(for: active) }
        return builtIn?.rawValue ?? "Custom"
    }
}
