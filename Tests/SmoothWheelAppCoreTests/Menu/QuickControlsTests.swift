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
    #expect(engine.speed == 1.0 && engine.reversed && !engine.enabled)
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

@Test @MainActor func activeAppMenuAndSettingsShareOneAssignment() throws {
    _ = NSApplication.shared
    let (suite, defaults) = try presetDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
    let app = AppDelegate(engine: engine, defaults: defaults)
    app.loadSettings()
    let saved = try app.savePreset(name: "Reading")
    engine.speed = 2
    let global = app.configuration
    let settings = SettingsWindowController(coordinator: app, permissionGranted: { true }, reduceMotion: { true })
    app.settings = settings
    let window = try #require(settings.window)
    defer { window.close(); engine.stop() }
    settings.select(1)
    let root = try #require(window.contentView)
    func buttons(_ view: NSView) -> [NSButton] {
        if let button = view as? NSButton { return [button] }
        return view.subviews.flatMap(buttons)
    }
    app.rebuildAppMenu(id: nil, name: nil)
    #expect(!app.appMenuItem.isEnabled && app.appMenuItem.submenu == nil)
    app.rebuildAppMenu(id: "test.reader", name: "Reader")
    let menu = try #require(app.appMenuItem.submenu)
    #expect(app.appMenuItem.title == "Reader")
    #expect(menu.items.filter { !$0.isSeparatorItem }.map(\.title) ==
            ["Use Global Settings", "Native Scrolling", "Precise", "Balanced", "Relaxed", "Reading"])
    #expect(menu.items.filter { $0.state == .on }.map(\.title) == ["Use Global Settings"])
    menu.performActionForItem(at: menu.indexOfItem(withTitle: "Reading"))
    #expect(app.appChoices == ["test.reader": .saved(saved.id)])
    let picker = try #require(buttons(root).compactMap { $0 as? AppChoiceButton }.first)
    #expect(picker.title == "Reading")
    app.rebuildAppMenu(id: "test.sheet", name: "Sheet")
    menu.performActionForItem(at: menu.indexOfItem(withTitle: "Native Scrolling"))
    #expect(app.appChoices == ["test.reader": .saved(saved.id)])
    let rowMenu = AppScrollMenu.make(for: "test.reader", selected: .saved(saved.id), presets: [saved],
                                     includeGlobal: false, target: picker, action: #selector(AppChoiceButton.selectChoice(_:)))
    rowMenu.performActionForItem(at: rowMenu.indexOfItem(withTitle: "Relaxed"))
    #expect(picker.title == "Relaxed")
    app.rebuildAppMenu(id: "test.reader", name: "Reader")
    let updated = try #require(app.appMenuItem.submenu)
    #expect(updated.items.filter { $0.state == .on }.map(\.title) == ["Relaxed"])
    updated.performActionForItem(at: updated.indexOfItem(withTitle: "Native Scrolling"))
    #expect(picker.title == "Native scrolling" && engine.excluded == ["test.reader"])
    updated.performActionForItem(at: updated.indexOfItem(withTitle: "Use Global Settings"))
    #expect(engine.excluded.isEmpty && app.appChoices.isEmpty)
    #expect(app.configuration == global && app.presetStore.activeID == saved.id && !engine.enabled)
    let collision = try app.savePreset(name: "Native scrolling")
    #expect(AppScrollChoice.saved(collision.id).title(in: [collision]) == "Native scrolling (saved)")

    settings.showAppChoice(id: "test.reader", name: "Reader")
    let edit = try #require(settings.presetPresentation as? AppChoiceController)
    edit.picker.onSelect?(.saved(saved.id))
    edit.cancelOperation(nil)
    edit.confirm.performClick(nil)
    #expect(app.appChoices.isEmpty)
    settings.showAppChoice(id: "test.reader", name: "Reader")
    let add = try #require(settings.presetPresentation as? AppChoiceController)
    add.picker.onSelect?(.saved(saved.id))
    add.confirm.performClick(nil)
    #expect(app.appChoices == ["test.reader": .saved(saved.id)])
    settings.showAppChoice(id: "test.reader", name: "Reader")
    let duplicate = try #require(settings.presetPresentation as? AppChoiceController)
    #expect(duplicate.confirm.title == "Update" && duplicate.picker.title == "Reading")
    duplicate.picker.onSelect?(.builtIn(.precise))
    duplicate.confirm.performClick(nil)
    #expect(app.appChoices == ["test.reader": .builtIn(.precise)])
    let remove = try #require(buttons(root).first { $0.title == "Remove" && $0.identifier?.rawValue == "test.reader" })
    remove.performClick(nil)
    #expect(app.appChoices.isEmpty)
    #expect(window.firstResponder === buttons(root).first { $0.title == "Add an application…" })

    let longName = String(repeating: "W", count: 40)
    let longID = "test." + longName
    let long = try app.savePreset(name: longName)
    try app.setAppChoice(.saved(long.id), for: longID)
    root.layoutSubtreeIfNeeded()
    let longPicker = try #require(buttons(root).compactMap { $0 as? AppChoiceButton }.first)
    #expect(longPicker.toolTip == longName)
    // Auto Layout constrains the alignment rectangle. A Retina button frame includes a half-point inset.
    #expect(longPicker.alignmentRect(forFrame: longPicker.frame).width == 168)
    #expect(!longPicker.isHiddenOrHasHiddenAncestor)
    let longRemove = try #require(buttons(root).first { $0.title == "Remove" && $0.identifier?.rawValue == longID })
    #expect(longPicker.frame.maxX < longRemove.frame.minX)
    let confirmation = PresetDeleteController(name: longName, affectedApps: 1)
    #expect(confirmation.question.contains("1 app will use global settings."))
    #expect(confirmation.view.bounds.contains(confirmation.delete.frame))
}
