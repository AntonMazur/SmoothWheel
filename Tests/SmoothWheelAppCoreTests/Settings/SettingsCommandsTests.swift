import Foundation
import ScrollCore
import Testing
@testable import SmoothWheelAppCore

struct SettingsCommandsTests {
    @Test @MainActor func editUsesOpeningConfigurationAndCurrentValidation() throws {
        let (suite, defaults) = try presetDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
        defer { engine.stop() }
        let app = AppDelegate(engine: engine, defaults: defaults)
        app.loadSettings()
        let opening = app.configuration
        let edit = app.editPreset(renaming: nil)
        let changed = ScrollConfiguration(speed: 2, smoothing: 0.7, reversed: true)
        app.changeSettings(changed)
        let saved = try #require(try edit.commit("Reading"))
        #expect(saved.configuration == opening)
        #expect(app.configuration == changed)
        #expect(app.presetTitle == "Reading — Modified")
        #expect(throws: SavedPresetError.duplicateName) { try edit.validate("Reading") }
        let rename = app.editPreset(renaming: saved.id)
        #expect(rename.name == "Reading")
        let result = try rename.commit("Work")
        #expect(result == nil)
        #expect(app.presetSelection.presets.first?.configuration == opening)
        #expect(app.presetTitle == "Work — Modified")
    }

    @Test @MainActor func nativeAndGlobalChoicesKeepLegacyExclusionsSorted() throws {
        let (suite, defaults) = try presetDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
        defer { engine.stop() }
        let commands = SettingsCommands(engine: engine, defaults: defaults)
        try commands.setAppChoice(.native, for: "z")
        try commands.setAppChoice(.native, for: "z")
        try commands.setAppChoice(.global, for: "a")
        #expect(engine.excluded == ["z"])
        try commands.setAppChoice(.native, for: "a")
        #expect(defaults.stringArray(forKey: "excluded") == ["a", "z"])
        try commands.setAppChoice(.global, for: "z")
        #expect(engine.excluded == ["a"])
        try commands.setAppChoice(.global, for: "a")
        #expect(defaults.stringArray(forKey: "excluded") == [])
    }
}
