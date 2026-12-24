import AppKit
import Testing
@testable import SmoothWheelAppCore

@Test @MainActor func replaySeparatesPlainNotchesFromShortcutBypass() throws {
    let target = ReplayTarget()
    target.set("document")
    let engine = ScrollEngine(targets: target, uptime: { 1 }, postEvent: { _ in })
    engine.enabled = true
    defer { engine.stop() }
    let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line,
                                     wheelCount: 2, wheel1: 3, wheel2: 0, wheel3: 0))
    // Explicit flags keep the fixture independent of the user's keyboard state.
    for modifier: CGEventFlags in [.maskAlternate, .maskControl, .maskCommand] {
        wheel.flags = []
        #expect(engine.handle(type: .scrollWheel, event: wheel) == nil)
        #expect(engine.isAnimating)
        wheel.flags = modifier
        #expect(engine.handle(type: .scrollWheel, event: wheel)?.takeUnretainedValue() === wheel)
        #expect(!engine.isAnimating)
    }
}
