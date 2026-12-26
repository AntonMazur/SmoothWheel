import Foundation
import AppKit
import ScrollTiming
import Testing
@testable import ScrollEvents

private let chatTarget = ScrollTarget(owner: "chat", bounds: CGRect(x: 0, y: 0, width: 500, height: 500))
private let otherTarget = ScrollTarget(owner: "messenger", bounds: CGRect(x: 600, y: 0, width: 300, height: 500))

// A buffered signal also covers callbacks that arrive before the test suspends.
// The deadline bounds failure only. No polling or run-loop sleeps.
private final class Signal: Sendable {
    private let pair = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))

    func fire() { pair.continuation.yield(()) }

    func received() async -> Bool {
        let end = DispatchWorkItem { [pair] in pair.continuation.finish() }
        DispatchQueue.global().asyncAfter(deadline: .now() + 2, execute: end)
        defer { end.cancel() }
        var iterator = pair.stream.makeAsyncIterator()
        return await iterator.next() != nil
    }
}

@Test @MainActor func displayFramesContinueWhileTargetProcessIsUnresponsive() async throws {
    _ = NSApplication.shared
    let gate = DispatchSemaphore(value: 0)
    let started = Signal(), thirdFrame = Signal()
    let resolver = ScrollTargetResolver { _ in
        started.fire()
        #expect(gate.wait(timeout: .now() + 2) == .success)
        return chatTarget
    }
    let clock = ScrollFrameClock()
    defer { clock.stop(); resolver.stop(); gate.signal() }
    var frames = 0
    resolver.start(at: CGPoint(x: 10, y: 10))
    try #require(await started.received())
    clock.start(at: .zero) {
        frames += 1
        if frames == 3 { thirdFrame.fire() }
    }
    try #require(await thirdFrame.received())
    #expect(frames >= 3)
}

@Test func inactiveExcludedWindowIsNativeAndOtherWindowIsSmooth() {
    var routing = ScrollRoutingState()
    #expect(routing.decide(target: chatTarget, excluded: ["chat"], time: 0).mode == .native)
    #expect(routing.decide(target: otherTarget, excluded: ["chat"], time: 1).mode == .smooth)
}
@Test func lateResolutionCannotMixRawAndSmoothEventsInOneBurst() {
    var routing = ScrollRoutingState()
    #expect(routing.decide(target: nil, excluded: ["chat"], time: 0).mode == .native)
    for time in [0.02, 0.04, 0.08, 0.12] {
        #expect(routing.decide(target: otherTarget, excluded: ["chat"], time: time).mode == .native)
    }
    #expect(routing.decide(target: otherTarget, excluded: ["chat"], time: 0.4).mode == .smooth)
}
@Test func enteringExcludedWindowCancelsPreviousMotionImmediately() {
    var routing = ScrollRoutingState()
    #expect(routing.decide(target: otherTarget, excluded: ["chat"], time: 0).mode == .smooth)
    let boundary = routing.decide(target: chatTarget, excluded: ["chat"], time: 0.01)
    #expect(boundary.mode == .native)
    #expect(boundary.resetMotion)
    #expect(routing.decide(target: otherTarget, excluded: ["chat"], time: 0.02).mode == .native)
}
@Test func allocationFailureKeepsRestOfBurstNative() {
    var routing = ScrollRoutingState()
    #expect(routing.decide(target: otherTarget, excluded: ["chat"], time: 0).mode == .smooth)
    routing.useNativeForBurst()
    #expect(routing.decide(target: otherTarget, excluded: ["chat"], time: 0.02).mode == .native)
    #expect(routing.decide(target: otherTarget, excluded: ["chat"], time: 1).mode == .smooth)
}
@Test func noExclusionsNeedNoTargetLookupAndRepeatedInputKeepsMotion() {
    var routing = ScrollRoutingState()
    #expect(routing.decide(target: nil, excluded: [], time: 0).mode == .smooth)
    #expect(!routing.decide(target: nil, excluded: [], time: 0.01).resetMotion)
    routing.reset()
    #expect(routing.decide(target: chatTarget, excluded: ["chat"], time: 0.02).mode == .native)
}

@Test(arguments: [false, true])
@MainActor func slowLookupDoesNotBlockInputAndStaleResultsCannotWin(restart: Bool) async throws {
    let gate = DispatchSemaphore(value: 0)
    let started = Signal(), published = Signal()
    let resolver = ScrollTargetResolver { point in
        #expect(!Thread.isMainThread)
        if point.x < 500 {
            started.fire()
            #expect(gate.wait(timeout: .now() + 1) == .success)
            // Both targets cover the new pointer. Only generation rejection can protect it.
            return ScrollTarget(owner: "old", bounds: CGRect(x: 0, y: 0, width: 900, height: 500))
        }
        return otherTarget
    }
    defer { gate.signal(); resolver.stop() }
    var owners: [String] = []
    resolver.onChange = { target in
        MainActor.preconditionIsolated()
        guard let owner = target?.owner else { return }
        owners.append(owner)
        if owner == otherTarget.owner { published.fire() }
    }
    let first = CGPoint(x: 10, y: 10), next = CGPoint(x: 600, y: 10)
    resolver.start(at: first)
    try #require(await started.received())
    if restart {
        resolver.stop()
        resolver.start(at: next)
    } else {
        resolver.invalidate(at: next)
    }
    #expect(resolver.target(at: first) == nil)
    gate.signal()
    try #require(await published.received())
    #expect(resolver.target(at: next) == otherTarget)
    #expect(owners == [otherTarget.owner])
    resolver.stop()
    #expect(resolver.target(at: next) == nil)
}

@Test @MainActor func resolverKeepsValidSnapshotAcrossTransientFailuresAndStopsCleanly() async throws {
    let initial = Signal(), failed = Signal()
    let resolver = ScrollTargetResolver { point in point.x == 10 ? chatTarget : nil }
    defer { resolver.stop() }
    resolver.onChange = { if $0 == chatTarget { initial.fire() } }
    // Wait for main-thread delivery, not just the background lookup returning nil.
    resolver.onProbe = { _, success in if !success { failed.fire() } }
    let first = CGPoint(x: 10, y: 10)
    resolver.start(at: first)
    try #require(await initial.received())
    resolver.request(at: CGPoint(x: 11, y: 10))
    try #require(await failed.received())
    #expect(resolver.target(at: first) == chatTarget)
    for x in 10..<400 { resolver.request(at: CGPoint(x: x, y: 10)) }
    #expect(resolver.target(at: CGPoint(x: 100, y: 10)) == chatTarget)
    resolver.request(at: CGPoint(x: 700, y: 10))
    #expect(resolver.target(at: CGPoint(x: 700, y: 10)) == nil)
    resolver.stop()
    #expect(resolver.target(at: first) == nil)
}
