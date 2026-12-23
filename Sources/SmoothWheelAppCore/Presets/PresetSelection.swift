import Foundation

/// Immutable values for one refresh of the library or menu.
struct PresetSelection {
    let presets: [SavedScrollPreset]
    let activeID: UUID?
    let loadIssue: SavedPresetError?
    let configuration: ScrollConfiguration
}
