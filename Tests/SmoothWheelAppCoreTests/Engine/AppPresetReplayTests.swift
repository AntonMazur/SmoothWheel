import AppKit
import ScrollCore
import ScrollEvents
import Testing
@testable import SmoothWheelAppCore

@MainActor private func appWheel(pid: Int64) throws -> CGEvent {
    let source = try #require(CGEventSource(stateID: .privateState))
    source.pixelsPerLine = 10
    let event = try #require(CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 2,
                                    wheel1: 1, wheel2: 1, wheel3: 0))
    event.location = CGPoint(x: 200, y: 200)
    event.flags = []
    event.setIntegerValueField(.eventTargetUnixProcessID, value: pid)
    return event
}

@Test @MainActor func appPresetsMatchGlobalFramesWithoutChangingGlobalSettings() throws {
    _ = NSApplication.shared
    let (suite, defaults) = try presetDefaults()
    defer { defaults.removePersistentDomain(forName: suite) }
    var now = 10.0
    var packets: [[Int64]] = []
    let registry = ScrollRecipientRegistry(owners: [101: "browser", 202: "sheet", 303: "overlay", 909: "renderer"])
    let target = ReplayTarget()
    target.set("sheet")
    let engine = ScrollEngine(targets: target, uptime: { now }, postEvent: {
        packets.append([$0.getIntegerValueField(.scrollWheelEventPointDeltaAxis1),
                        $0.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)])
    }, recipientOwner: registry.owner(for:))
    defer { engine.stop() }
    let app = AppDelegate(engine: engine, defaults: defaults)
    app.loadSettings()
    let reading = ScrollConfiguration(speed: 1.2, smoothing: 0.65, reversed: true)
    app.changeSettings(reading)
    let saved = try app.savePreset(name: "Reading")
    try app.applyBuiltInPreset(.balanced)
    let global = ScrollConfiguration(speed: 1.3, smoothing: 0.45, reversed: false)
    app.changeSettings(global)
    engine.enabled = true
    func replay(pid: Int64, hz: Int) throws -> [[Int64]] {
        engine.cancel()
        now = 10
        packets.removeAll()
        let wheel = try appWheel(pid: pid)
        try #require(engine.handle(type: .scrollWheel, event: wheel) == nil)
        for _ in 0..<1000 where engine.isAnimating { now += 1 / Double(hz); engine.tick() }
        #expect(!engine.isAnimating)
        return packets
    }

    let scenarios: [(Int64, ScrollConfiguration, Int64)] = [
        (101, .init(speed: 1.6, smoothing: 0.8, reversed: false), 48),
        (202, .init(speed: 1, smoothing: 0.15, reversed: false), 30),
        (303, global, 39), (909, reading, -36)
    ]
    var baseline: [String: [[Int64]]] = [:]
    for hz in [60, 120] {
        for (pid, config, _) in scenarios {
            app.changeSettings(config)
            baseline["\(pid)-\(hz)"] = try replay(pid: pid, hz: hz)
        }
    }
    app.changeSettings(global)
    try app.setAppChoice(.builtIn(.relaxed), for: "browser")
    try app.setAppChoice(.builtIn(.precise), for: "sheet")
    try app.setAppChoice(.saved(saved.id), for: "renderer")
    let original = defaults.persistentDomain(forName: suite) as NSDictionary?
    var results: [String: [String: Any]] = [:]
    for hz in [60, 120] {
        for (pid, _, expected) in scenarios {
            let key = "\(pid)-\(hz)"
            let frames = try replay(pid: pid, hz: hz)
            let totals = [0, 1].map { axis in frames.reduce(Int64(0)) { $0 + $1[axis] } }
            #expect(frames == baseline[key])
            #expect(totals == [expected, expected])
            #expect(app.configuration == global && app.presetTitle == "Balanced")
            results[key] = ["totals": totals, "frames": frames.count, "matchesGlobal": frames == baseline[key]]
        }
    }
    #expect(original == defaults.persistentDomain(forName: suite) as NSDictionary?)
    try FileManager.default.createDirectory(at: artifactsRoot, withIntermediateDirectories: true)
    try JSONSerialization.data(withJSONObject: results, options: [.prettyPrinted, .sortedKeys])
        .write(to: artifactsRoot.appendingPathComponent("per-app-replay.json"))
}

@Test @MainActor func presetOnlyRoutingKeepsNativeBurstsAndCancelsGlides() throws {
    let target = ReplayTarget()
    var now = 1.0
    var total: Int64 = 0
    let engine = ScrollEngine(targets: target, uptime: { now }, postEvent: {
        total += $0.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
    }, recipientOwner: { $0 == 1 ? "reader" : nil })
    defer { engine.stop() }
    engine.appConfigurations = ["reader": .init(speed: 1.2, smoothing: 0.6, reversed: true)]
    engine.enabled = true
    #expect(target.started)
    let wheel = try appWheel(pid: 0)
    func native() -> Bool { engine.handle(type: .scrollWheel, event: wheel)?.takeUnretainedValue() === wheel }
    #expect(native())
    target.set("reader")
    now += 0.01
    #expect(native())
    now += 0.2
    #expect(!native())
    now += 0.01
    engine.tick()
    #expect(total < 0)
    wheel.setIntegerValueField(.eventTargetUnixProcessID, value: 999)
    #expect(native() && !engine.isAnimating)
    wheel.setIntegerValueField(.eventTargetUnixProcessID, value: 1)
    #expect(!native())
    for flags: CGEventFlags in [.maskAlternate, .maskControl, .maskCommand] {
        wheel.flags = flags
        #expect(native() && !engine.isAnimating)
    }
    wheel.flags = []
    #expect(!native())
    engine.appConfigurations = [:]
    #expect(!engine.isAnimating && !target.started)
    target.set(nil)
    wheel.setIntegerValueField(.eventTargetUnixProcessID, value: 0)
    #expect(!native())
}

@Test @MainActor func switchingAssignedRecipientsDropsPendingDistanceImmediately() throws {
    let target = ReplayTarget()
    target.set("previous")
    var now = 1.0
    var packets: [Int64] = []
    let engine = ScrollEngine(targets: target, uptime: { now }, postEvent: {
        packets.append($0.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
    }, recipientOwner: { $0 == 1 ? "previous" : "next" })
    defer { engine.stop() }
    engine.appConfigurations = ["previous": .init(speed: 1.6, smoothing: 0.8, reversed: false),
                                "next": .init(speed: 1.2, smoothing: 0.65, reversed: true)]
    engine.enabled = true
    let first = try appWheel(pid: 1)
    let second = try appWheel(pid: 2)
    #expect(engine.handle(type: .scrollWheel, event: first) == nil)
    now += 0.01
    engine.tick()
    #expect(!packets.isEmpty && engine.isAnimating)
    packets.removeAll()
    #expect(engine.handle(type: .scrollWheel, event: second) == nil)
    for _ in 0..<1000 where engine.isAnimating { now += 1.0 / 120; engine.tick() }
    #expect(packets.allSatisfy { $0 < 0 } && packets.reduce(0, +) == -36)
}
