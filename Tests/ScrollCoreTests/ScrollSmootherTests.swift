import Foundation
import Testing
@testable import ScrollCore

@Test(arguments: [60.0, 120.0, 144.0])
func distanceIsConserved(refreshRate: Double) {
    var smoother = ScrollSmoother()
    smoother.add(120)
    var total = 0
    for _ in 0..<Int(refreshRate * 3) {
        total += Int(smoother.step(seconds: 1 / refreshRate, smoothing: 0.5))
    }
    #expect(abs(total - 120) <= 1)
    #expect(smoother.remaining == 0)
}

@Test func reversalImmediatelyChangesDirection() {
    var smoother = ScrollSmoother()
    smoother.add(200)
    _ = smoother.step(seconds: 1 / 120, smoothing: 0.8)
    smoother.add(-40)
    #expect(smoother.step(seconds: 1 / 120, smoothing: 0.8) < 0)
}

@Test func resetCancelsPendingScroll() {
    var smoother = ScrollSmoother()
    smoother.add(100)
    smoother.reset()
    #expect(smoother.step(seconds: 1 / 60, smoothing: 0.5) == 0)
}

@Test func backlogAndInvalidInputAreBounded() {
    var smoother = ScrollSmoother()
    smoother.add(.infinity)
    #expect(smoother.remaining == 0)
    smoother.add(1_000_000)
    #expect(smoother.remaining == 2400)
    #expect(smoother.step(seconds: 0, smoothing: 0.5) == 0)
}

@Test(arguments: [0.15, 0.45, 0.8])
func subpixelTailFinishesPromptlyWithoutLosingDistance(smoothing: Double) {
    var smoother = ScrollSmoother()
    smoother.add(90)
    var ticks = 0, pixels = 0
    while smoother.remaining != 0 && ticks < 240 {
        pixels += Int(smoother.step(seconds: 1 / 120, smoothing: smoothing))
        ticks += 1
    }
    #expect(pixels == 90)
    // Less than one second even at the softest preset; the old tail took 1.63s.
    #expect(ticks < 120)
    #expect(smoother.remaining == 0)
    #expect(smoother.step(seconds: 1 / 120, smoothing: smoothing) == 0)
}

@Test(arguments: [0.4, 0.6, 1.0, -0.4, -0.6, -1.0, 90.4, -90.4])
func finishingTailRoundsFractionalDistanceOnlyOnce(distance: Double) {
    var smoother = ScrollSmoother()
    smoother.add(distance)
    var pixels = 0
    for _ in 0..<240 { pixels += Int(smoother.step(seconds: 1 / 120, smoothing: 0.45)) }
    #expect(pixels == Int(distance.rounded()))
    #expect(smoother.remaining == 0)
}

@Test func repeatedNotchesDoNotCreateAbruptVelocitySteps() {
    var smoother = ScrollSmoother()
    smoother.add(100)
    var previous = 0, total = 0
    for _ in 0..<12 {
        previous = Int(smoother.step(seconds: 1 / 120, smoothing: 0.45))
        total += previous
    }
    smoother.add(100)
    let next = Int(smoother.step(seconds: 1 / 120, smoothing: 0.45))
    // The old exponential impulse jumped by ~7 px/frame here.
    #expect(next >= 0)
    #expect(next - previous <= 2)
    total += next
    while smoother.remaining != 0 { total += Int(smoother.step(seconds: 1 / 120, smoothing: 0.45)) }
    #expect(total == 200)
}

@Test func delayedFramesDoNotDumpAllPendingDistanceAtOnce() {
    var regular = ScrollSmoother()
    regular.add(500)
    var delayed = regular
    let normalStep = regular.step(seconds: 1 / 30, smoothing: 0.45)
    let lateStep = delayed.step(seconds: 0.2, smoothing: 0.45)
    #expect(lateStep == normalStep)
    #expect(lateStep < 100)
    #expect(delayed.remaining > 400)
}

@Test(arguments: ScrollPreset.allCases)
func presetSettingsRoundTrip(preset: ScrollPreset) {
    #expect(ScrollPreset.matching(speed: preset.speed, smoothing: preset.smoothing) == preset)
    #expect(ScrollPreset.matching(speed: preset.speed, smoothing: 0.6514) == nil)
}

@Test(arguments: [90.0, -90.0, 360.0, -360.0])
func landingHasNoReversePacketsOrLongSinglePixelGaps(distance: Double) {
    var smoother = ScrollSmoother()
    smoother.add(distance)
    var total = 0, silentFrames = 0, landingStarted = false
    for _ in 0..<500 {
        if smoother.remaining == 0 { break }
        if abs(smoother.remaining) <= 3 { landingStarted = true }
        let pixel = smoother.step(seconds: 1 / 120, smoothing: 0.65)
        #expect(Double(pixel) * distance >= 0)
        total += Int(pixel)
        if landingStarted {
            silentFrames = pixel == 0 ? silentFrames + 1 : 0
            #expect(silentFrames <= 3)
        }
    }
    #expect(total == Int(distance))
    #expect(smoother.remaining == 0)
}

@Test func newWheelInputInterruptsLandingWithoutLosingDistance() {
    var smoother = ScrollSmoother()
    smoother.add(90)
    var total = 0
    while abs(smoother.remaining) > 3 { total += Int(smoother.step(seconds: 1 / 120, smoothing: 0.65)) }
    total += Int(smoother.step(seconds: 1 / 120, smoothing: 0.65))
    smoother.add(90)
    for _ in 0..<500 { total += Int(smoother.step(seconds: 1 / 120, smoothing: 0.65)) }
    #expect(total == 180)
    #expect(smoother.remaining == 0)
}

@Test func zeroAxisInputDoesNotRestartLanding() {
    var baseline = ScrollSmoother()
    baseline.add(90)
    while abs(baseline.remaining) > 3 { _ = baseline.step(seconds: 1 / 120, smoothing: 0.65) }
    _ = baseline.step(seconds: 1 / 120, smoothing: 0.65)
    var withZeroInput = baseline
    for _ in 0..<30 {
        withZeroInput.add(0)
        #expect(withZeroInput.step(seconds: 1 / 120, smoothing: 0.65) == baseline.step(seconds: 1 / 120, smoothing: 0.65))
    }
    #expect(withZeroInput.remaining == 0)
}

@Test(arguments: [90.5, -90.5])
func brakingJoinsAtCoastVelocityAndDeceleratesToRest(distance: Double) {
    var smoother = ScrollSmoother()
    smoother.add(distance)
    // Balanced joins at 203 ms. Sample one microsecond on either side.
    for _ in 0..<20 { _ = smoother.step(seconds: 0.01, smoothing: 0.45) }
    _ = smoother.step(seconds: 0.002999, smoothing: 0.45)
    let before = smoother.velocity
    _ = smoother.step(seconds: 0.000002, smoothing: 0.45)
    #expect(abs(smoother.velocity - before) < 0.01)
    #expect(abs(abs(smoother.velocity) - 137.5855) < 0.01)
    var elapsed = 0.203001
    while smoother.remaining != 0 && elapsed < 0.4 {
        let previous = abs(smoother.velocity)
        _ = smoother.step(seconds: 0.0001, smoothing: 0.45)
        #expect(abs(smoother.velocity) <= previous)
        #expect(smoother.velocity * distance >= 0)
        elapsed += 0.0001
    }
    #expect(abs(elapsed - 0.312882) < 0.00011)
    #expect(smoother.remaining == 0)
}

@Test(arguments: [0.0, 0.45, 1.0])
func fractionalMotionSurvivesBrakeRefillAndReversal(smoothing: Double) {
    for direction in [-1.0, 1.0] {
        for distance in [0.25, 0.5, 0.75, 1.5, 2.5, 90.5, 2399.5] {
            var smoother = ScrollSmoother()
            smoother.add(direction * distance)
            var total = 0
            func advance(_ seconds: Double) {
                let delta = smoother.step(seconds: seconds, smoothing: smoothing)
                #expect(Double(delta) * direction >= 0)
                total += Int(delta)
            }
            let tau = 0.035 + smoothing * 0.18
            let refillTime = distance <= 3 ? 0.045 : 1.9 * tau
            for _ in 0..<20 { advance(refillTime / 20) }
            #expect(smoother.remaining != 0)
            var reversed = smoother
            reversed.add(-0.5 * direction)
            var reverseTotal = 0
            for _ in 0..<180 {
                let delta = reversed.step(seconds: 1 / 144, smoothing: smoothing)
                #expect(Double(delta) * direction <= 0)
                reverseTotal += Int(delta)
            }
            #expect(reverseTotal == -Int(direction))
            smoother.add(0.25 * direction)
            for _ in 0..<180 { advance(1 / 144) }
            #expect(total == Int(((distance + 0.25) * direction).rounded()))
            #expect(smoother.remaining == 0)
        }
    }
}

@Test(arguments: [60.0, 120.0])
func smallImpulsePacing(hz: Double) {
    for distance in [3.0, 3.01, 3.3, 3.6, 4.5, 6.0] {
        var smoother = ScrollSmoother()
        smoother.add(distance)
        var frames: [Int] = []
        var total = 0
        for tick in 1...Int(hz) {
            let points = smoother.step(seconds: 1 / hz, smoothing: 0.8)
            if points != 0 { frames.append(tick) }
            total += Int(points)
        }
        #expect(total == Int(distance.rounded()))
        #expect((frames.first ?? 999) <= Int(ceil(0.020 * hz)) + 1)
        #expect((frames.last ?? 999) <= Int(0.120 * hz))
        for (a, b) in zip(frames, frames.dropFirst()) {
            #expect(Double(b - a) / hz <= 0.050)
        }
    }
}

@Test func delayedFrameRecoversTimeGradually() {
    var delayed = ScrollSmoother()
    delayed.add(500)
    var reference = delayed
    _ = delayed.step(seconds: 0.050, smoothing: 0.45)
    for _ in 0..<6 { _ = reference.step(seconds: 1 / 120, smoothing: 0.45) }
    #expect(delayed.remaining > reference.remaining)
    for _ in 0..<8 {
        _ = delayed.step(seconds: 1 / 120, smoothing: 0.45)
        _ = reference.step(seconds: 1 / 120, smoothing: 0.45)
        #expect(delayed.remaining >= reference.remaining - 0.000001)
    }
    #expect(abs(delayed.remaining - reference.remaining) < 0.000001)
}

@Test(arguments: [-3.6, 3.6, -90.4, 90.4])
func idleRefillMatchesContinuousIntegration(distance: Double) {
    var idle = ScrollSmoother()
    idle.add(distance)
    var last: Int32 = 0
    for _ in 0..<120 where idle.needsFrame {
        last = idle.step(seconds: 1 / 120, smoothing: 0.8)
    }
    #expect(last != 0)
    #expect(!idle.needsFrame)
    #expect(idle.remaining != 0)
    for ticks in [1, 120] {
        var sleeping = idle
        var running = idle
        sleeping.advanceIdle(seconds: Double(ticks) / 120, smoothing: 0.8)
        for _ in 0..<ticks {
            #expect(running.step(seconds: 1 / 120, smoothing: 0.8) == 0)
        }
        #expect(abs(sleeping.remaining - running.remaining) < 0.000001)
        sleeping.add(distance)
        running.add(distance)
        for _ in 0..<120 {
            let expected = running.step(seconds: 1 / 120, smoothing: 0.8)
            #expect(sleeping.step(seconds: 1 / 120, smoothing: 0.8) == expected)
        }
    }
}

@Test(arguments: [60, 120])
func slowBurstKeepsFractionalCredit(hz: Int) {
    for speed in [1.2, 1.5, 1.7] {
        for sign in [-1.0, 1.0] {
            var smoother = ScrollSmoother()
            var total = 0
            for _ in 0..<100 {
                smoother.add(sign * speed * 3)
                var ticks = 0
                while smoother.needsFrame && ticks < hz / 10 {
                    total += Int(smoother.step(seconds: 1 / Double(hz), smoothing: 0.8))
                    ticks += 1
                }
                smoother.advanceIdle(seconds: Double(hz / 10 - ticks) / Double(hz), smoothing: 0.8)
            }
            for _ in 0..<hz { total += Int(smoother.step(seconds: 1 / Double(hz), smoothing: 0.8)) }
            #expect(total == Int((sign * speed * 300).rounded()))
        }
    }
}

@Test func creditExpiresOnPauseCancellationAndReversal() {
    var initial = ScrollSmoother()
    initial.add(3.6)
    for _ in 0..<12 { _ = initial.step(seconds: 1 / 120, smoothing: 0.8) }
    #expect(abs(initial.distanceError - 0.4) < 0.000001)
    for action in ["pause", "cancel", "reverse", "continue"] {
        var smoother = initial
        if action == "pause" { smoother.advanceIdle(seconds: 0.2, smoothing: 0.8) }
        if action == "cancel" { smoother.reset() }
        smoother.add(action == "reverse" ? -3.6 : 3.6)
        var total = 0
        for _ in 0..<24 { total += Int(smoother.step(seconds: 1 / 120, smoothing: 0.8)) }
        let expected = action == "reverse" ? -4 : (action == "continue" ? 3 : 4)
        #expect(total == expected)
    }
}

@Test func maximumSmoothingKeepsMediumPacketsMoving() {
    var smoother = ScrollSmoother()
    smoother.add(30)
    var previous = 0, total = 0
    for tick in 1...120 {
        let points = smoother.step(seconds: 1 / 120, smoothing: 1)
        if points != 0 {
            #expect(tick - previous <= 6)
            previous = tick
            total += Int(points)
        }
    }
    #expect(total == 30)
}

@Test func shortStepSmoothingPreservesOnsetAndChangesLanding() {
    func ticks(_ distance: Double, _ smoothing: Double) -> [Int] {
        var smoother = ScrollSmoother()
        smoother.add(distance)
        return (1...20).filter { _ in smoother.step(seconds: 1 / 120, smoothing: smoothing) != 0 }
    }
    for distance in [3.0, 6.0] {
        let low = ticks(distance, 0.15)
        let high = ticks(distance, 0.8)
        #expect(low.count == Int(distance) && high.count == Int(distance))
        #expect((high.last ?? 0) > (low.last ?? 0))
        #expect((high.first ?? 100) <= 3)
        #expect((high.last ?? 100) <= 14)
    }
}

@Test func shortStepSmoothingResetsCadenceAtBurstBoundaries() {
    func packets(at time: Double, reverse: Bool = false, cancel: Bool = false) -> [Int32] {
        var axis = ScrollSmoother()
        axis.add(3, at: 0)
        for _ in 0..<12 { _ = axis.step(seconds: 1 / 120, smoothing: 0.45) }
        if cancel { axis.reset() }
        axis.add(0, at: 0.090)
        axis.add(reverse ? -3 : 3, at: time)
        return (0..<15).map { _ in axis.step(seconds: 1 / 120, smoothing: 0.45) }
    }
    let fresh = packets(at: 0.100, cancel: true)
    #expect(packets(at: 0.100) != fresh)
    #expect(packets(at: 0.179) != fresh)
    #expect(packets(at: ScrollSmoother.burstGap) == fresh)
    #expect(packets(at: 0.100, reverse: true) == fresh.map { -$0 })
    #expect(packets(at: 0) == fresh)
}

@Test func shortStepSmoothingKeepsTheSameRateAtThePacingLimit() {
    // Six points every 50 ms equals 120 points/s. At a nonzero uptime,
    // the differences between adjacent timestamps can straddle 50 ms.
    var axis = ScrollSmoother()
    var total = 0
    for notch in 0..<12 {
        axis.add(6, at: 10_000 + Double(notch) * 0.05)
        for _ in 0..<6 {
            let emitted = axis.step(seconds: 1 / 120, smoothing: 0.45)
            if notch >= 2 { #expect(emitted == 1) }
            total += Int(emitted)
        }
    }
    for _ in 0..<20 { total += Int(axis.step(seconds: 1 / 120, smoothing: 0.45)) }
    #expect(total == 72)
    #expect(!axis.needsFrame)
}

@Test(arguments: [-3.9, 3.9])
func timedRefillPreservesFractionalMotionAcrossClockPause(distance: Double) {
    var axis = ScrollSmoother()
    axis.add(distance, at: 0)
    var total = 0
    for _ in 0..<10 { total += Int(axis.step(seconds: 1 / 120, smoothing: 0.45)) }
    #expect(axis.needsFrame)
    total += Int(axis.step(seconds: 1 / 120, smoothing: 0.45))
    #expect(!axis.needsFrame && axis.remaining != 0)
    var paused = axis
    paused.advanceIdle(seconds: 1 / 120, smoothing: 0.45)
    #expect(axis.step(seconds: 1 / 120, smoothing: 0.45) == 0)
    axis.add(distance, at: 0.1)
    paused.add(distance, at: 0.1)
    for _ in 0..<16 {
        let points = axis.step(seconds: 1 / 120, smoothing: 0.45)
        #expect(paused.step(seconds: 1 / 120, smoothing: 0.45) == points)
        total += Int(points)
    }
    #expect(total == Int((distance * 2).rounded()))
}

@Test func regularRefillsRequireTwoConsistentIntervals() {
    var axis = ScrollSmoother()
    var reference = ScrollSmoother()
    for time in [0.0, 0.1] {
        axis.add(90, at: time)
        reference.add(90)
        for _ in 0..<12 {
            #expect(axis.step(seconds: 1 / 120, smoothing: 0.45) ==
                    reference.step(seconds: 1 / 120, smoothing: 0.45))
        }
    }
    // With missing, stale, irregular or expired timing, keep the ordinary curve.
    for time: Double? in [nil, .nan, 0.09, 0.16, 0.28] {
        var candidate = axis
        var control = reference
        candidate.add(90, at: time)
        control.add(90)
        for _ in 0..<48 {
            #expect(candidate.step(seconds: 1 / 120, smoothing: 0.45) ==
                    control.step(seconds: 1 / 120, smoothing: 0.45))
        }
    }
    axis.add(90, at: 0.2)
    for _ in 0..<9 { _ = axis.step(seconds: 1 / 120, smoothing: 0.45) }
    #expect(abs(axis.velocity - 900) < 0.000001)
    var split = axis
    _ = axis.step(seconds: 0.03, smoothing: 0.45)
    for _ in 0..<3 { _ = split.step(seconds: 0.01, smoothing: 0.45) }
    #expect(abs(axis.remaining - split.remaining) < 0.000001)
    #expect(axis.velocity > 0 && axis.velocity < 900)
    axis.reset()
    #expect(!axis.needsFrame)
    axis.add(90, at: 0.3)
    var fresh = ScrollSmoother()
    fresh.add(90)
    for _ in 0..<48 {
        #expect(axis.step(seconds: 1 / 120, smoothing: 0.45) ==
                fresh.step(seconds: 1 / 120, smoothing: 0.45))
    }
}

@Test(arguments: [0.0, 10.0, 10_000.0])
func fastRefillsKeepTheOrdinaryCurveAtThirtyHertz(uptime: Double) {
    var axis = ScrollSmoother()
    var control = ScrollSmoother()
    for index in 0..<24 {
        axis.add(90, at: uptime + Double(index) / 30)
        control.add(90)
        for _ in 0..<4 {
            let expected = control.step(seconds: 1 / 120, smoothing: 0.45)
            #expect(axis.step(seconds: 1 / 120, smoothing: 0.45) == expected)
        }
    }
}
