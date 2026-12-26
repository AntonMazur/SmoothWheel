import Foundation
import ScrollCore
import Testing
@testable import SmoothWheelAppCore

private final class RecordingDefaults: UserDefaults {
    var writes: [String] = []
    override func set(_ value: Any?, forKey key: String) {
        writes.append(key)
        super.set(value, forKey: key)
    }
    override func set(_ value: Double, forKey key: String) {
        set(value as Any, forKey: key)
    }
    override func set(_ value: Bool, forKey key: String) {
        set(value as Any, forKey: key)
    }
}

struct SettingsContractTests {
    @Test @MainActor func storedSpeedsSurviveNewDefaults() throws {
        let suite = "local.smoothwheel.settings.tests.\(UUID())"
        let defaults = try #require(RecordingDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
        defer { engine.stop() }
        let settings = SettingsCommands(engine: engine, defaults: defaults)
        settings.loadSettings()
        #expect(engine.speed == 1.3 && settings.presetSelection.builtIn == .balanced)
        for (speed, smoothing) in [(0.8, 0.15), (1.0, 0.45), (1.2, 0.8), (1.72, 0.5)] {
            defaults.set(speed, forKey: "speed")
            defaults.set(smoothing, forKey: "smoothing")
            defaults.writes = []
            settings.loadSettings()
            #expect(defaults.writes.isEmpty)
            #expect(engine.speed == speed && engine.smoothing == smoothing)
            #expect(settings.presetSelection.builtIn == nil)
        }
    }

    @Test @MainActor func scalarWritesAndPresetReapplication() throws {
        let suite = "local.smoothwheel.settings.tests.\(UUID())"
        let defaults = try #require(RecordingDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(9.0, forKey: "speed")
        defaults.set(-1.0, forKey: "smoothing")
        defaults.set(true, forKey: "reversed")
        defaults.set(["z", "a", "z"], forKey: "excluded")
        let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
        defer { engine.stop() }
        let app = AppDelegate(engine: engine, defaults: defaults)
        defaults.writes = []
        app.loadSettings()
        #expect(defaults.writes == [PreviousPresetMigration.key])
        #expect(engine.speed == 3 && engine.smoothing == 0 && engine.reversed)
        #expect(engine.excluded == ["a", "z"])
        let keys = ["speed", "smoothing", "reversed", "excluded"]
        try app.applyBuiltInPreset(.balanced)
        #expect(defaults.writes.filter(keys.contains) == keys)
        #expect(defaults.stringArray(forKey: "excluded") == ["a", "z"])
        #expect(defaults.bool(forKey: "reversed"))
        defaults.writes = []
        try app.applyBuiltInPreset(.balanced)
        #expect(defaults.writes.filter(keys.contains).isEmpty)
        #expect(throws: SavedPresetError.notFound) { try app.applySavedPreset(UUID()) }
        #expect(defaults.writes.filter(keys.contains).isEmpty)
    }
}
