import Foundation
import ScrollCore
import Testing
@testable import SmoothWheelAppCore

@MainActor struct AppPresetAssignmentTests {
    @Test func referencesSurviveReloadsAndFollowRenameAndDeletion() throws {
        let (suite, defaults) = try presetDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["old.app"], forKey: "excluded")
        let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
        defer { engine.stop() }
        let app = AppDelegate(engine: engine, defaults: defaults)
        app.loadSettings()
        for index in 1..<50 { try app.savePreset(name: "Preset \(index)") }
        let saved = try app.savePreset(name: "Reading")
        try app.setAppChoice(.saved(saved.id), for: "reader")
        try app.setAppChoice(.builtIn(.precise), for: "sheet")
        try app.setAppChoice(.builtIn(.relaxed), for: "sheet")
        _ = try app.editPreset(renaming: saved.id).commit("Evening")
        for _ in 0..<5 {
            let reloaded = AppDelegate(engine: engine, defaults: defaults)
            reloaded.loadSettings()
            #expect(reloaded.appChoices == ["old.app": .native, "sheet": .builtIn(.relaxed), "reader": .saved(saved.id)])
            #expect(reloaded.appChoices["reader"]?.title(in: reloaded.presetStore.presets) == "Evening")
            #expect(engine.appConfigurations["reader"] == saved.configuration)
        }
        app.changeSettings(.init(speed: 1, smoothing: 0.2, reversed: true))
        #expect(engine.appConfigurations["sheet"]?.reversed == true)
        #expect(engine.appConfigurations["reader"]?.reversed == false)
        app.resetScrolling()
        #expect(engine.appConfigurations["sheet"]?.reversed == false)
        try app.deletePreset(saved.id)
        #expect(engine.appConfigurations["reader"] == nil)
        #expect(AppPresetAssignments(defaults: defaults).references == ["sheet": .builtIn(.relaxed)])
        #expect(throws: SavedPresetError.notFound) { try app.setAppChoice(.saved(saved.id), for: "sheet") }
        #expect(throws: AppAssignmentError.self) { try app.setAppChoice(.native, for: " ") }
        #expect(app.appChoices == ["old.app": .native, "sheet": .builtIn(.relaxed)])
    }

    @Test func unreadableAssignmentsNeverOverwritePayloadOrLegacyExclusions() throws {
        let (suite, defaults) = try presetDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["legacy"], forKey: "excluded")
        for json in ["{", #"{"schemaVersion":2,"assignments":{}}"#,
                     #"{"schemaVersion":1,"assignments":{"":{"native":{}}}}"#] {
            let bytes = Data(json.utf8)
            defaults.set(bytes, forKey: AppPresetAssignments.key)
            let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
            defer { engine.stop() }
            let app = AppDelegate(engine: engine, defaults: defaults)
            app.loadSettings()
            #expect(app.assignmentsUnreadable)
            #expect(throws: AppAssignmentError.self) { try app.setAppChoice(.global, for: "legacy") }
            #expect(app.appChoices == ["legacy": .native])
            #expect(defaults.data(forKey: AppPresetAssignments.key) == bytes)
        }
    }

    @Test func missingReferenceFallsBackAndLegacyExclusionsWin() throws {
        let (suite, defaults) = try presetDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let assignments = AppPresetAssignments(defaults: defaults)
        try assignments.set(.saved(UUID()), for: "missing")
        try assignments.set(.builtIn(.precise), for: "legacy")
        defaults.set(["legacy"], forKey: "excluded")
        let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
        defer { engine.stop() }
        let app = AppDelegate(engine: engine, defaults: defaults)
        app.loadSettings()
        #expect(app.appChoices["missing"]?.unavailable(in: []) == true)
        #expect(engine.appConfigurations["missing"] == nil)
        #expect(app.appChoices["legacy"] == .native)
        try app.setAppChoice(.global, for: "legacy")
        try app.setAppChoice(.builtIn(.balanced), for: "missing")
        #expect(engine.excluded.isEmpty && engine.appConfigurations == ["missing": app.configuration])
    }
}
