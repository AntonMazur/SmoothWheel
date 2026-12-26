import AppKit
import Testing
@testable import SmoothWheelAppCore

@MainActor
func verifyPresetNoticeDismissal() throws {
    _ = NSApplication.shared
    for action in ["click", "escape", "return", "outside", "close", "menu"] {
        let (suite, defaults) = try presetDefaults()
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(1.0, forKey: "speed")
        defaults.set(0.45, forKey: "smoothing")
        let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
        let app = AppDelegate(engine: engine, defaults: defaults)
        app.loadSettings()
        let original = app.configuration
        var active = false
        let controller = SettingsWindowController(coordinator: app, permissionGranted: { true },
                                                   canPresentNotice: { _ in active }, reduceMotion: { true })
        app.settings = controller
        let window = try #require(controller.window)
        defer { window.close(); engine.stop() }
        // AppKit's window close animation stops Swift Testing's main run loop.
        window.animationBehavior = .none
        if action == "click" { window.appearance = NSAppearance(named: .aqua) }
        window.setFrameOrigin(NSPoint(x: -10000, y: -10000))
        controller.refresh()
        let key = Notification(name: NSWindow.didBecomeKeyNotification, object: window)
        controller.windowDidBecomeKey(key)
        #expect(controller.presetPresentation == nil && app.pendingPresetNotice != nil)
        window.orderBack(nil)
        controller.windowDidBecomeKey(key)
        #expect(controller.presetPresentation == nil)
        if action == "click" {
            controller.showPresetLibrary()
            active = true
            controller.windowDidBecomeKey(key)
            #expect(controller.presetPresentation is PresetLibraryController)
            #expect(app.pendingPresetNotice != nil)
            controller.dismissPresetPresentation()
        } else {
            controller.select(1)
            active = true
            controller.windowDidBecomeKey(key)
            #expect(controller.presetPresentation == nil)
            controller.select(0)
        }
        let alert = try #require(controller.presetPresentation as? PresetNoticeController)
        #expect(window.firstResponder === alert.confirm)
        #expect(app.pendingPresetNotice == nil)
        let root = try #require(window.contentView)
        #expect(root.accessibilityChildren()?.count == 1)
        #expect(root.accessibilityChildren()?.first as? NSView === alert.view)
        controller.refresh()
        #expect(controller.presetPresentation === alert)
        if action == "click" {
            let overlay = try #require(root.hitTest(NSPoint(x: 490, y: 158)) as? PresetOverlay)
            #expect(overlay.dimOpacity == 0.18)
            for (appearance, opacity) in [(NSAppearance.Name.darkAqua, CGFloat(0.36)), (.aqua, 0.18)] {
                window.appearance = NSAppearance(named: appearance)
                window.displayIfNeeded()
                #expect(overlay.effectiveAppearance.name == appearance)
                #expect(overlay.dimOpacity == opacity)
                #expect(controller.presetPresentation === alert)
                #expect(window.firstResponder === alert.confirm)
            }
        }
        switch action {
        case "escape", "return":
            let escape = action == "escape"
            let text = escape ? "\u{1b}" : "\r"
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: text,
                charactersIgnoringModifiers: text, isARepeat: false, keyCode: escape ? 53 : 36))
            window.sendEvent(event)
        case "outside":
            let point = NSPoint(x: 490, y: 158)
            let overlay = try #require(root.hitTest(point) as? PresetOverlay)
            let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point,
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            overlay.mouseDown(with: event)
        case "close": window.close()
        case "menu": try app.applyBuiltInPreset(.balanced)
        default: alert.confirm.performClick(nil)
        }
        try #require(controller.presetPresentation == nil, "Dismissal via \(action)")
        if action != "close" {
            #expect((window.firstResponder as? PresetFocusButton)?.title == app.presetTitle)
        }
        if action != "menu" { #expect(app.configuration == original) }
        window.close()
        window.orderBack(nil)
        controller.windowDidBecomeKey(key)
        #expect(controller.presetPresentation == nil)
        let next = SettingsCommands(engine: engine, defaults: defaults)
        next.loadSettings()
        #expect(next.previousPreset.pending == nil)
        #expect(next.presetStore.presets.count == 1)
    }
}
