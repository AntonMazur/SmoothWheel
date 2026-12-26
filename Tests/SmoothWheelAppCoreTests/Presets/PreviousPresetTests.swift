import AppKit
import ScrollCore
import Testing
@testable import SmoothWheelAppCore

@MainActor
struct PreviousPresetTests {
    private func app(_ defaults: UserDefaults) -> AppDelegate {
        let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
        let app = AppDelegate(engine: engine, defaults: defaults)
        app.loadSettings()
        return app
    }

    private func seed(_ defaults: UserDefaults, speed: Double = 1, smoothing: Double = 0.45, reversed: Bool = false) {
        defaults.set(speed, forKey: "speed")
        defaults.set(smoothing, forKey: "smoothing")
        defaults.set(reversed, forKey: "reversed")
    }

    @Test func previousPresetRoundTrip() throws {
        for (speed, smoothing, name) in [(0.8, 0.15, "Previous Precise"), (1.0, 0.45, "Previous Balanced"), (1.2, 0.8, "Previous Relaxed")] {
            for reversed in [true, false] {
                let (suite, defaults) = try presetDefaults()
                defer { defaults.removePersistentDomain(forName: suite) }
                seed(defaults, speed: speed, smoothing: smoothing, reversed: reversed)
                let first = app(defaults)
                defer { first.engine.stop() }
                let original = ScrollConfiguration(speed: speed, smoothing: smoothing, reversed: reversed)
                #expect(first.configuration == original)
                #expect(first.presetTitle == name)
                #expect(first.presetStore.presets.count == 1)
                let saved = try #require(first.presetStore.activePreset)
                #expect(saved.configuration == original)
                let next = app(defaults)
                defer { next.engine.stop() }
                #expect(next.presetStore.presets == [saved])
                #expect(next.presetStore.activeID == saved.id)
                try next.applyBuiltInPreset(.balanced)
                #expect(next.configuration.speed == 1.3)
                try next.applySavedPreset(saved.id)
                #expect(next.configuration == original)
                next.rebuildPresetMenu()
                #expect(next.presetMenu.items.filter { $0.state == .on }.map(\.title) == [name])
            }
        }
    }
    @Test func exactPersistedPairsOnly() throws {
        for (speed, amount) in [(nil, nil), (1.0, nil), (nil, 0.45), (1.005, 0.45), (1.0, 0.451),
                                (1.3, 0.45), (1.0, 0.15), (1.6, 0.8), (1.1, 0.45)] as [(Double?, Double?)] {
            let (suite, defaults) = try presetDefaults()
            defer { defaults.removePersistentDomain(forName: suite) }
            defaults.set(speed, forKey: "speed")
            defaults.set(amount, forKey: "smoothing")
            let first = app(defaults)
            defer { first.engine.stop() }
            #expect(first.presetStore.presets.isEmpty && first.pendingPresetNotice == nil)
            seed(defaults)
            let later = app(defaults)
            defer { later.engine.stop() }
            #expect(later.presetTitle == "Custom" && later.pendingPresetNotice == nil)
        }
    }

    @Test func invalidAndExistingPreferencesArePreserved() throws {
        for scenario in ["string", "boolean", "direction", "library", "marker", "named", "modified"] {
            let (suite, defaults) = try presetDefaults()
            defer { defaults.removePersistentDomain(forName: suite) }
            seed(defaults)
            switch scenario {
            case "string": defaults.set("1.0", forKey: "speed")
            case "boolean":
                defaults.removeObject(forKey: "speed")
                defaults.set(true, forKey: "speed")
                let speed = try #require(defaults.object(forKey: "speed") as? NSNumber)
                try #require(CFGetTypeID(speed) == CFBooleanGetTypeID())
            case "direction": defaults.set("yes", forKey: "reversed")
            case "library": defaults.set(Data([1]), forKey: SavedPresetStore.key)
            case "marker": defaults.set(Data([1]), forKey: PreviousPresetMigration.key)
            default:
                try SavedPresetStore(defaults: defaults).save(name: "Personal",
                    configuration: .init(speed: scenario == "named" ? 1 : 2, smoothing: 0.45, reversed: false))
            }
            let before = defaults.data(forKey: SavedPresetStore.key)
            let first = app(defaults)
            defer { first.engine.stop() }
            #expect(first.pendingPresetNotice == nil, "Case \(scenario)")
            #expect(defaults.data(forKey: SavedPresetStore.key) == before)
        }
    }

    @Test func namingCapacityAndDirection() throws {
        for (count, reuse) in [(1, true), (49, false), (50, true), (50, false)] {
            let (suite, defaults) = try presetDefaults()
            defer { defaults.removePersistentDomain(forName: suite) }
            seed(defaults)
            let store = SavedPresetStore(defaults: defaults)
            let configuration = ScrollConfiguration(speed: 1, smoothing: 0.45, reversed: !reuse)
            let existing = try store.save(name: "previous BALANCED", configuration: configuration)
            for i in 1..<count { try store.save(name: "Reading \(i)", configuration: configuration) }
            try store.select(nil)
            let assignments = AppPresetAssignments(defaults: defaults)
            try assignments.set(.saved(existing.id), for: "test.reader")
            let first = app(defaults)
            defer { first.engine.stop() }
            let notice = try #require(first.pendingPresetNotice).get()
            #expect(first.presetStore.presets.starts(with: store.presets))
            #expect(first.appChoices["test.reader"] == .saved(existing.id))
            #expect(first.presetStore.presets.count == min(50, count + (reuse ? 0 : 1)))
            if reuse {
                #expect(notice == .saved(existing, reused: true))
                #expect(first.presetStore.activeID == existing.id)
            } else if count == 50 {
                #expect(notice == .full(first.configuration))
                #expect(first.presetTitle == "Custom")
            } else {
                #expect(first.presetTitle == "Previous Balanced 2")
                #expect(first.presetStore.activePreset?.configuration.reversed == false)
            }
        }
    }

    @Test func interruptedSaveRecoversOnlyThePlannedIdentity() throws {
        for committed in [false, true] {
            let (suite, defaults) = try presetDefaults()
            defer { defaults.removePersistentDomain(forName: suite) }
            seed(defaults)
            let configuration = ScrollConfiguration(speed: 1, smoothing: 0.45, reversed: false)
            let record = SavedScrollPreset(id: UUID(), name: "Previous Balanced", configuration: configuration)
            defaults.set(try JSONEncoder().encode(PreviousPresetMigration.State.saving(record, reused: false)),
                         forKey: PreviousPresetMigration.key)
            if committed { try SavedPresetStore(defaults: defaults).activatePrevious(record, reused: false) }
            let first = app(defaults)
            defer { first.engine.stop() }
            #expect(first.presetStore.presets == [record])
            #expect(try first.pendingPresetNotice?.get() == .saved(record, reused: false))
            _ = try first.editPreset(renaming: record.id).commit("My preset")
            #expect(first.pendingPresetNotice == nil)
            let second = app(defaults)
            defer { second.engine.stop() }
            #expect(second.presetTitle == "My preset")
            try second.deletePreset(record.id)
            let third = app(defaults)
            defer { third.engine.stop() }
            #expect(third.presetStore.presets.isEmpty && third.pendingPresetNotice == nil)
        }
    }

    @Test func selectionChangesCancelThePendingNotice() throws {
        for action in ["apply", "edit", "delete", "reset", "save"] {
            let (suite, defaults) = try presetDefaults()
            defer { defaults.removePersistentDomain(forName: suite) }
            seed(defaults)
            let first = app(defaults)
            defer { first.engine.stop() }
            let saved = try #require(first.presetStore.activePreset)
            switch action {
            case "apply":
                try first.applyBuiltInPreset(.precise)
                try first.applySavedPreset(saved.id)
            case "edit":
                first.changeSettings(.init(speed: 1, smoothing: 0.45, reversed: true))
            case "delete": try first.deletePreset(saved.id)
            case "reset": first.resetScrolling()
            default: try first.savePreset(name: "Other")
            }
            #expect(first.pendingPresetNotice == nil)
            let next = app(defaults)
            defer { next.engine.stop() }
            #expect(next.pendingPresetNotice == nil)
            #expect(next.presetStore.presets == first.presetStore.presets)
        }
    }

    @Test func rejectedNoticeWriteKeepsTheCommittedPresetAndRecovers() throws {
        final class DroppedNotice: UserDefaults {
            override func set(_ value: Any?, forKey key: String) {
                if key == PreviousPresetMigration.key, let data = value as? Data,
                   case .pending = try? JSONDecoder().decode(PreviousPresetMigration.State.self, from: data) { return }
                super.set(value, forKey: key)
            }
        }
        for invalidate in [false, true] {
            let suite = "local.smoothwheel.tests.\(UUID())"
            let defaults = try #require(DroppedNotice(suiteName: suite))
            defer { defaults.removePersistentDomain(forName: suite) }
            seed(defaults, reversed: true)
            let first = app(defaults)
            defer { first.engine.stop() }
            let record = try #require(first.presetStore.activePreset)
            #expect(record.configuration == first.configuration)
            let expected = PreviousPresetNotice.saved(record, reused: false)
            #expect(try first.pendingPresetNotice?.get() == expected)

            let resumed = app(defaults)
            defer { resumed.engine.stop() }
            #expect(resumed.presetStore.activePreset == record)
            #expect(resumed.presetStore.presets == [record])
            #expect(try resumed.pendingPresetNotice?.get() == expected)
            if invalidate {
                try resumed.applyBuiltInPreset(.balanced)
                try resumed.applySavedPreset(record.id)
            } else {
                resumed.acknowledgePresetNotice()
            }
            let next = app(defaults)
            defer { next.engine.stop() }
            #expect(next.presetStore.presets == [record])
            #expect(next.presetStore.activePreset == record)
            #expect(next.pendingPresetNotice == nil)
        }
    }

    @Test func failedCollectionWriteDoesNotPublishSuccess() throws {
        final class DroppedWrite: UserDefaults {
            override func set(_ value: Any?, forKey key: String) {
                if key != SavedPresetStore.key { super.set(value, forKey: key) }
            }
        }
        let suite = "local.smoothwheel.tests.\(UUID())"
        let defaults = try #require(DroppedWrite(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        seed(defaults)
        let first = app(defaults)
        defer { first.engine.stop() }
        #expect(first.presetTitle == "Custom" && first.presetStore.presets.isEmpty)
        let result = try #require(first.pendingPresetNotice)
        #expect(throws: SavedPresetError.writeFailed) { try result.get() }
    }
}
