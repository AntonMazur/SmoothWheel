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
    var pendingPresetNotice: Result<PreviousPresetNotice, Error>? { get }
    func acknowledgePresetNotice()
    var smoothingEnabled: Bool { get }
    var configuration: ScrollConfiguration { get }
    var presetTitle: String { get }
    var appChoices: [String: AppScrollChoice] { get }
    var assignmentsUnreadable: Bool { get }
    func changeSettings(_ value: ScrollConfiguration)
    func setAppChoice(_ choice: AppScrollChoice, for id: String) throws
    func editPreset(renaming id: UUID?) -> PresetEdit
    func deletePreset(_ id: UUID) throws
    func resetPresets() throws
}
