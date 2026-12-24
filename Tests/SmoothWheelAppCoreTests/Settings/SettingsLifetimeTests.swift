import AppKit
import Testing
@testable import SmoothWheelAppCore

struct SettingsLifetimeTests {
    @Test @MainActor func closedWindowLivesOnlyAsLongAsItsSession() throws {
        _ = NSApplication.shared
        let (suite, defaults) = try presetDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
        defer { engine.stop() }
        weak var controller: SettingsWindowController?
        weak var owner: AppDelegate?
        autoreleasepool {
            let app = AppDelegate(engine: engine, defaults: defaults)
            owner = app
            app.settings = SettingsWindowController(coordinator: app, permissionGranted: { true }, reduceMotion: { true })
            controller = app.settings
            app.settings.showPresetLibrary()
            app.settings.window?.close()
            #expect(app.settings.presetPresentation == nil)
            #expect(controller === app.settings)
        }
        #expect(owner == nil)
        #expect(controller == nil)
    }
}
