import AppKit
import ServiceManagement
import Testing
@testable import SmoothWheelAppCore

@Test @MainActor func trustedLaunchStartsQuietlyWithSavedSettingsAndRespectsPause() throws {
    _ = NSApplication.shared
    let (suite, defaults) = try presetDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    defaults.set(1.75, forKey: "speed")
    defaults.set(0.8, forKey: "smoothing")
    defaults.set(true, forKey: "reversed")
    defaults.set(["excluded.chat"], forKey: "excluded")
    defaults.set(false, forKey: "globalShortcut")
    let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
    var starts = 0
    var granted = true
    var status = SMAppService.Status.notRegistered
    var actions: [String] = []
    let login = LoginItem(status: { status }, register: {
        actions.append("register")
        status = .requiresApproval
    }, unregister: {
        actions.append("unregister")
        status = .notRegistered
    }, openSettings: { actions.append("settings") })
    let delegate = AppDelegate(engine: engine, defaults: defaults, hasAccessibilityPermission: { granted },
                               loginItem: login, engineRunning: { _ in true }, startEngine: { engine in
        starts += 1
        #expect(engine.speed == 1.75 && engine.smoothing == 0.8)
        #expect(engine.reversed && engine.excluded == ["excluded.chat"])
        return true
    })
    delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    defer {
        delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        NSStatusBar.system.removeStatusItem(delegate.item)
        delegate.settings.window?.close()
    }
    #expect(engine.enabled && starts == 1)
    #expect(delegate.settings.window?.isVisible == false)
    #expect(delegate.toggleItem.title == "Pause Smoothing")
    delegate.toggle()
    delegate.refresh()
    delegate.refresh()
    delegate.settings.refresh()
    #expect(!engine.enabled && starts == 1)
    #expect(delegate.toggleItem.title == "Enable Smoothing")
    #expect(delegate.beginSession())
    #expect(starts == 2)
    granted = false
    delegate.refresh()
    #expect(!engine.enabled && starts == 2)

    let menu = try #require(delegate.item.menu)
    delegate.menuWillOpen(menu)
    let item = try #require(menu.item(withTitle: "Launch at Login"))
    #expect(item.state == .off && actions.isEmpty)
    menu.performActionForItem(at: menu.index(of: item))
    #expect(actions == ["register", "settings"])
    #expect(item.title == "Approve Launch at Login…" && item.state == .off)
    delegate.toggleLogin()
    #expect(actions == ["register", "settings", "settings"])
    status = .enabled
    delegate.menuWillOpen(menu)
    #expect(item.state == .on && item.title == "Launch at Login")
    delegate.toggleLogin()
    #expect(item.state == .off && actions.last == "unregister")
}

@Test @MainActor func launchFailureLeavesSmoothingPausedUntilManualRetry() throws {
    _ = NSApplication.shared
    let (suite, defaults) = try presetDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    let engine = ScrollEngine(targets: ReplayTarget(), uptime: { 1 }, postEvent: { _ in })
    defer { engine.stop() }
    var granted = false
    var running = false
    var starts = 0
    let delegate = AppDelegate(engine: engine, defaults: defaults, hasAccessibilityPermission: { granted },
                               engineRunning: { _ in running }, startEngine: { _ in
        starts += 1
        return starts > 1
    })
    #expect(!delegate.beginSession())
    #expect(starts == 0)
    granted = true
    #expect(!delegate.beginSession())
    delegate.refresh()
    delegate.refresh()
    #expect(starts == 1 && !engine.enabled)
    delegate.toggle()
    #expect(starts == 2 && !engine.enabled)
    running = true
    delegate.toggle()
    #expect(starts == 3 && engine.enabled)
}
