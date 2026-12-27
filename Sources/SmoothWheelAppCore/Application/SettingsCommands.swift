import Foundation
import ScrollCore

struct PresetEdit {
    let name: String
    let validate: (String) throws -> Void
    let commit: (String) throws -> SavedScrollPreset?
}

// Synchronous operations on the session’s main run loop, like ScrollEngine.
@MainActor final class SettingsCommands {
    private let engine: ScrollEngine
    private let defaults: UserDefaults
    let assignments: AppPresetAssignments
    let presetStore: SavedPresetStore
    let previousPreset: PreviousPresetMigration

    init(engine: ScrollEngine, defaults: UserDefaults) {
        self.engine = engine
        self.defaults = defaults
        assignments = AppPresetAssignments(defaults: defaults)
        presetStore = SavedPresetStore(defaults: defaults)
        previousPreset = PreviousPresetMigration(defaults: defaults)
        presetStore.onSelectionChange = { [weak self] in self?.validateNotice() }
    }

    private func validateNotice() {
        previousPreset.invalidateIfNeeded(presetSelection)
    }

    var configuration: ScrollConfiguration {
        ScrollConfiguration(speed: engine.speed, smoothing: engine.smoothing, reversed: engine.reversed)
    }

    var presetSelection: PresetSelection {
        PresetSelection(presets: presetStore.presets, activeID: presetStore.activeID,
                        loadIssue: presetStore.loadIssue, configuration: configuration)
    }

    func loadSettings() {
        // Apply defaults locally so a missing value cannot look like a persisted preset.
        let balanced = ScrollPreset.balanced
        let speed = defaults.object(forKey: "speed") == nil ? balanced.speed : defaults.double(forKey: "speed")
        let smoothing = defaults.object(forKey: "smoothing") == nil ? balanced.smoothing : defaults.double(forKey: "smoothing")
        engine.speed = min(3, max(0.3, speed))
        engine.smoothing = min(1, max(0, smoothing))
        engine.reversed = defaults.bool(forKey: "reversed")
        engine.excluded = Set(defaults.stringArray(forKey: "excluded") ?? [])
        previousPreset.load(selection: presetSelection, store: presetStore)
        resolveAssignments()
    }

    func saveSettings() {
        validateNotice()
        engine.cancel()
        resolveAssignments()
        defaults.set(engine.speed, forKey: "speed"); defaults.set(engine.smoothing, forKey: "smoothing")
        defaults.set(engine.reversed, forKey: "reversed")
        defaults.set(Array(engine.excluded).sorted(), forKey: "excluded")
    }

    func changeSettings(_ value: ScrollConfiguration) {
        engine.speed = value.speed
        engine.smoothing = value.smoothing
        engine.reversed = value.reversed
        saveSettings()
    }

    var appChoices: [String: AppScrollChoice] {
        var choices = assignments.references
        for id in engine.excluded { choices[id] = .native }
        return choices
    }

    private func resolveAssignments() {
        let presets = presetStore.presets
        engine.appConfigurations = assignments.references.compactMapValues {
            $0.configuration(in: presets, reversed: engine.reversed)
        }
    }

    func setAppChoice(_ choice: AppScrollChoice, for id: String) throws {
        if case .saved(let uuid) = choice, !presetStore.presets.contains(where: { $0.id == uuid }) {
            throw SavedPresetError.notFound
        }
        try assignments.set(choice, for: id)
        var excluded = engine.excluded
        if choice == .native { excluded.insert(id) } else { excluded.remove(id) }
        if excluded != engine.excluded {
            defaults.set(excluded.sorted(), forKey: "excluded")
            engine.excluded = excluded
        }
        resolveAssignments()
    }

    func savePreset(name: String) throws -> SavedScrollPreset {
        try presetStore.save(name: name, configuration: configuration)
    }

    // Keep the opening values and store alive without retaining the window or delegate.
    func editPreset(renaming id: UUID?) -> PresetEdit {
        let store = presetStore
        let captured = configuration
        return PresetEdit(name: store.presets.first { $0.id == id }?.name ?? "",
                          validate: { try store.validateName($0, excluding: id) },
                          commit: { value in
            if let id {
                try store.rename(id, to: value)
                return nil
            }
            return try store.save(name: value, configuration: captured)
        })
    }

    func deletePreset(_ id: UUID) throws {
        try presetStore.delete(id)
        try assignments.removeReferences(to: id)
        resolveAssignments()
    }
    func resetPresets() throws { try presetStore.resetCollection() }

    func resetScrolling() throws -> Bool {
        if presetStore.loadIssue == nil { try presetStore.select(nil) }
        return applyConfiguration(ScrollConfiguration(speed: ScrollPreset.balanced.speed,
                                                       smoothing: ScrollPreset.balanced.smoothing, reversed: false))
    }

    // The result tells the delegate whether a write requires an interface refresh.
    func applySavedPreset(_ id: UUID) throws -> Bool {
        guard let preset = presetStore.presets.first(where: { $0.id == id }) else { throw SavedPresetError.notFound }
        try presetStore.select(id)
        return applyConfiguration(preset.configuration)
    }
    func applyBuiltInPreset(_ preset: ScrollPreset) throws -> Bool {
        if presetStore.loadIssue == nil { try presetStore.select(nil) }
        return applyConfiguration(ScrollConfiguration(speed: preset.speed, smoothing: preset.smoothing, reversed: engine.reversed))
    }
    private func applyConfiguration(_ value: ScrollConfiguration) -> Bool {
        if configuration != value {
            changeSettings(value)
            return true
        } else {
            // Reapplying a preset retains the existing interruption contract,
            // even when its values already match, without redundant writes.
            engine.cancel()
            return false
        }
    }
}
