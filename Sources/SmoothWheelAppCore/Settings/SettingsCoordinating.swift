import Foundation
import ScrollCore

@MainActor protocol PresetApplying: AnyObject {
    var presetSelection: PresetSelection { get }
    func applySavedPreset(_ id: UUID) throws
    func applyBuiltInPreset(_ preset: ScrollPreset) throws
}

@MainActor @objc protocol SettingsActions: AnyObject {
    func openPermissions()
    func toggle()
}

@MainActor protocol SettingsCoordinating: SettingsActions, PresetApplying {
    var smoothingEnabled: Bool { get }
    var configuration: ScrollConfiguration { get }
    var presetTitle: String { get }
    var excludedIDs: Set<String> { get }
    func changeSettings(_ value: ScrollConfiguration)
    func insertExclusion(_ id: String)
    func removeExclusion(_ id: String)
    func editPreset(renaming id: UUID?) -> PresetEdit
    func deletePreset(_ id: UUID) throws
    func resetPresets() throws
}
