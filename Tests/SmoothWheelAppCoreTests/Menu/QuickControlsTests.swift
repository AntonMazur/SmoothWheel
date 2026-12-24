import AppKit
import Testing
@testable import SmoothWheelAppCore

private final class TestShortcut: SmoothingShortcut {
    var action: (() -> Void)?
    var available = true
    func register(action: @escaping () -> Void) -> Bool {
        self.action = available ? action : nil
        return available
    }
    func unregister() { action = nil }
}

@Test @MainActor func quickControlsAndWakeRecoveryRespectManualPause() throws {
    _ = NSApplication.shared
    let (suite, defaults) = try presetDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
    let shortcut = TestShortcut()
    var starts = 0
    var running = false
    var available = true
    let app = AppDelegate(engine: engine, defaults: defaults, hasAccessibilityPermission: { true },
                          loginItem: LoginItem(status: { .notRegistered }), shortcut: shortcut,
                          engineRunning: { _ in running }, startEngine: { _ in
        starts += 1
        running = available
        return running
    })
    app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    defer {
        NSStatusBar.system.removeStatusItem(app.item)
        app.settings.window?.close()
        app.healthTimer?.invalidate()
        engine.stop()
    }
    let menu = try #require(app.item.menu)
    let button = try #require(app.item.button)
    let active = try #require(button.image)
    #expect(button.toolTip == "SmoothWheel — Active")
    #expect(menu.item(withTitle: "Check for Updates…") != nil && app.updateTask == nil)
    let center = NSWorkspace.shared.notificationCenter
    running = false
    center.post(name: NSWorkspace.didWakeNotification, object: nil)
    #expect(starts == 2 && engine.enabled)
    center.post(name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
    #expect(starts == 2)
    shortcut.action?()
    center.post(name: NSWorkspace.didWakeNotification, object: nil)
    app.refresh()
    #expect(!engine.enabled && starts == 2)
    #expect(button.image != nil && button.image !== active)
    #expect(button.toolTip == "SmoothWheel — Paused")

    engine.reversed = true
    let saved = try app.savePreset(name: "Reading")
    app.menuWillOpen(menu)
    let choices = try #require(menu.item(withTitle: "Presets")?.submenu)
    #expect(choices.item(withTitle: "Reading")?.state == .on)
    choices.performActionForItem(at: choices.indexOfItem(withTitle: "Precise"))
    #expect(engine.speed == 0.8 && engine.reversed && !engine.enabled)
    app.menuWillOpen(menu)
    #expect(choices.item(withTitle: "Precise")?.state == .on)
    choices.performActionForItem(at: choices.indexOfItem(withTitle: "Reading"))
    #expect(app.configuration == saved.configuration)
    #expect(SavedPresetStore(defaults: defaults).activeID == saved.id)
    engine.speed = 1.5
    app.menuWillOpen(menu)
    #expect(choices.item(withTitle: "Reading — Modified")?.state == .on)
    #expect(!engine.enabled && app.settings.window?.isVisible == false)

    app.toggleShortcut()
    #expect(shortcut.action == nil && !defaults.bool(forKey: "globalShortcut"))
    shortcut.available = false
    app.toggleShortcut()
    #expect(app.shortcutItem.state == .off && app.shortcutItem.title.contains("Retry"))
    shortcut.available = true
    app.toggleShortcut()
    #expect(app.shortcutItem.state == .on && defaults.bool(forKey: "globalShortcut"))
    shortcut.action?()
    #expect(engine.enabled && starts == 3)
    running = false
    available = false
    for _ in 0..<8 { app.refresh() }
    #expect(!engine.enabled && starts == 6)
    app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
    #expect(shortcut.action == nil)
}

@Test func releaseCheckComparesStableNumericTagsAndRestrictsLinks() throws {
    func check(_ tag: String, draft: Bool = false, prerelease: Bool = false) throws -> ReleaseCheck {
        let data = try JSONSerialization.data(withJSONObject: [
            "tag_name": tag, "draft": draft, "prerelease": prerelease, "body": "  Changes  ",
            "html_url": "https://example.invalid"
        ])
        return try ReleaseCheck(data: data, installed: "0.5.0")
    }
    let newer = try check("v0.10.0")
    #expect(newer.isNewer && newer.notes == "Changes")
    #expect(newer.releaseURL.absoluteString == "https://github.com/AntonMazur/SmoothWheel/releases/tag/v0.10.0")
    #expect(try !check("v0.5.0").isNewer)
    #expect(try !check("v0.4.99").isNewer)
    #expect(try check("v0.5.1").isNewer)
    for tag in ["v1", "v1.0.0-beta", "v../", "v1.0.-2", "v1.0.0/other"] {
        #expect(throws: Error.self) { try check(tag) }
    }
    #expect(throws: Error.self) { try check("v1.0.0", draft: true) }
    #expect(throws: Error.self) { try check("v1.0.0", prerelease: true) }
}
