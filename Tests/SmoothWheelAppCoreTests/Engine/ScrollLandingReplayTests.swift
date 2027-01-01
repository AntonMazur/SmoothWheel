import AppKit
import ScrollCore
import Testing
@testable import SmoothWheelAppCore

private struct LandingFrame: Codable {
    let timeMs: Double
    let x: Int
    let y: Int
}

private struct WheelInput: Codable {
    let timeMs: Double
    let y: Int32
    var x: Int32 = 0
}

private struct LandingTrial: Codable {
    let name: String
    let hz: Int
    let phaseMs: Double
    let speed: Double
    let smoothing: Double
    let inputs: [WheelInput]
    let frames: [LandingFrame]
    var totalY: Int { frames.reduce(0) { $0 + $1.y } }
    var totalX: Int { frames.reduce(0) { $0 + $1.x } }
}

@MainActor private func replay(_ name: String, inputs: [WheelInput], hz: Int,
                               phase: Double = 0, speed: Double = 1, smoothing: Double = 0.45,
                               skipTicks: Set<Int> = [], stagger: Bool = false) throws -> LandingTrial {
    var now = 0.0
    var frames: [LandingFrame] = []
    let engine = ScrollEngine(targets: ReplayTarget(), uptime: { now }, postEvent: { event in
        frames.append(LandingFrame(timeMs: now * 1000,
            x: Int(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)),
            y: Int(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))))
    }, recipientOwner: { _ in "document" })
    defer { engine.stop() }
    engine.enabled = true
    engine.speed = speed
    engine.smoothing = smoothing
    var next = 0
    let timeout = Int((inputs.last?.timeMs ?? 0) * Double(hz) / 1000) + 2 * hz
    for tick in 0..<timeout where !skipTicks.contains(tick) {
        let timeMs = (Double(tick) + phase + (stagger && tick % 2 == 1 ? 0.4 : 0)) * 1000 / Double(hz)
        while next < inputs.count && inputs[next].timeMs <= timeMs {
            let input = inputs[next]
            now = input.timeMs / 1000
            let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line,
                wheelCount: 2, wheel1: input.y.signum(), wheel2: input.x.signum(), wheel3: 0))
            event.flags = []
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(input.y))
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(input.x))
            event.setIntegerValueField(.eventTargetUnixProcessID, value: 42)
            try #require(engine.handle(type: .scrollWheel, event: event) == nil)
            next += 1
        }
        now = timeMs / 1000
        if engine.isAnimating { engine.tick() }
        if next == inputs.count && !engine.isAnimating { break }
    }
    #expect(next == inputs.count)
    #expect(!engine.isAnimating)
    #expect(Set(frames.map(\.timeMs)).count == frames.count)
    return LandingTrial(name: name, hz: hz, phaseMs: phase * 1000 / Double(hz),
        speed: speed, smoothing: smoothing, inputs: inputs, frames: frames)
}

@Test @MainActor func productionScrollLandingReplay() throws {
    var trials: [LandingTrial] = []
    for hz in [60, 120] {
        let tickMs = 1000.0 / Double(hz)
        // November 23 reference times from input arrival to first moving packet.
        let starts = hz == 60 ? [15.667, 3.167, 7.333, 11.500] : [7.333, 9.417, 3.167, 5.250]
        let reversals = hz == 60 ? starts : [7.333, 1.083, 3.167, 5.250]
        for offset in 0..<4 {
            for direction: Int32 in [-1, 1] {
                let input = WheelInput(timeMs: 1, y: 30 * direction)
                let phase = Double(offset) / 4
                let single = try replay("single", inputs: [input], hz: hz, phase: phase)
                let reversal = try replay("reversal", inputs: [input, WheelInput(timeMs: 51, y: -input.y)],
                                          hz: hz, phase: phase)
                trials += [single, reversal]
                #expect(single.totalY == 90 * Int(direction))
                #expect(single.totalX == 0)
                let first = try #require(single.frames.first)
                #expect(abs(first.timeMs - 1 - starts[offset]) <= tickMs + 0.001)
                var position = 0
                var previous = first.timeMs
                for frame in single.frames {
                    #expect(frame.y * Int(direction) > 0)
                    if position >= 81 {
                        #expect(frame.timeMs - previous <= 1000.0 / 60 + 0.1)
                        #expect(abs(frame.y) <= 2)
                    }
                    position += abs(frame.y)
                    previous = frame.timeMs
                }
                let after = reversal.frames.filter { $0.timeMs >= 51 }
                let opposite = try #require(after.first)
                #expect(after.allSatisfy { $0.y * Int(direction) < 0 })
                #expect(after.reduce(0) { $0 + $1.y } == -90 * Int(direction))
                #expect(abs(opposite.timeMs - 51 - reversals[offset]) <= tickMs + 0.001)
            }
        }
    }
    let single = [WheelInput(timeMs: 1, y: 30)]
    let irregular = try replay("irregular", inputs: single, hz: 120, stagger: true)
    trials.append(irregular)
    let slow = try #require(trials.first { $0.name == "single" && $0.totalY == 90 && $0.hz == 60 && $0.phaseMs == 0 })
    let fast = try #require(trials.first { $0.name == "single" && $0.totalY == 90 && $0.hz == 120 && $0.phaseMs == 0 })
    for other in [fast, irregular] {
        for tick in 1...30 {
            let timeMs = Double(tick) * 1000 / 60 + 0.000001
            let a = slow.frames.prefix { $0.timeMs <= timeMs }.reduce(0) { $0 + $1.y }
            let b = other.frames.prefix { $0.timeMs <= timeMs }.reduce(0) { $0 + $1.y }
            #expect(abs(a - b) <= 1)
        }
        let last = try #require(other.frames.last)
        let reference = try #require(slow.frames.last)
        #expect(abs(last.timeMs - reference.timeMs) <= 16.77)
    }
    let burst = try replay("burst", inputs: (0..<6).map { WheelInput(timeMs: Double(1 + 50 * $0), y: 30) }, hz: 120)
    let stall = try replay("two missed ticks", inputs: [single[0], WheelInput(timeMs: 51, y: 30)],
                           hz: 120, skipTicks: [13, 14])
    trials += [burst, stall]
    #expect(burst.totalY == 540)
    #expect(stall.totalY == 180)
    for speed in [0.3, 1, 3] {
        for smoothing in [0.0, 0.45, 1.0] {
            let small = try replay("small diagonal", inputs: [WheelInput(timeMs: 1, y: -1, x: 3)],
                                   hz: 120, speed: speed, smoothing: smoothing)
            trials.append(small)
            if speed <= 1 {
                let firstVertical = try #require(small.frames.first { $0.y != 0 })
                let reference = speed == 1 ? 24.0 : 65.667
                #expect(abs(firstVertical.timeMs - 1 - reference) <= 0.01)
            }
            #expect(small.totalY == Int((-3 * speed).rounded()))
            #expect(small.totalX == Int((9 * speed).rounded()))
            #expect(small.frames.allSatisfy { $0.y <= 0 && $0.x >= 0 })
        }
    }
    let directory = repositoryRoot.appendingPathComponent("artifacts/performance")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    try encoder.encode(trials).write(to: directory.appendingPathComponent("scroll-landing.json"))
}

@Test @MainActor func relaxedSmallNotchPacing() throws {
    for hz in [60, 120] {
        for direction: Int32 in [-1, 1] {
            let trial = try replay("relaxed small notch", inputs: [WheelInput(timeMs: 1, y: direction)],
                                   hz: hz, speed: 1.2, smoothing: 0.8)
            #expect(trial.totalY == 4 * Int(direction))
            let last = try #require(trial.frames.last)
            #expect(last.timeMs - 1 <= 120)
            for (a, b) in zip(trial.frames, trial.frames.dropFirst()) {
                #expect(b.timeMs - a.timeMs <= 50.001)
            }
        }
    }
}

@Test @MainActor func slowFractionalNotchesKeepDistanceAcrossClockPauses() throws {
    let inputs = (0..<10).map { WheelInput(timeMs: 1 + Double($0) * 100, y: 1) }
    for hz in [60, 120] {
        for speed in [1.2, 1.5, 1.7] {
            let trial = try replay("fractional burst", inputs: inputs, hz: hz, speed: speed, smoothing: 0.8)
            #expect(trial.totalY == Int((30 * speed).rounded()))
        }
    }
}

@Test @MainActor func lateTickDoesNotApplyPreReversalTime() throws {
    // At 120 Hz, ticks 6...10 are missing. Tick 11 lands 1 ms after reversal.
    let reversalTime = 11.0 * 1000 / 120 - 1
    let reverse = WheelInput(timeMs: reversalTime, y: -30)
    let fresh = try replay("fresh", inputs: [reverse], hz: 120)
    let late = try replay("late reversal", inputs: [WheelInput(timeMs: 1, y: 30), reverse],
                          hz: 120, skipTicks: Set(6...10))
    let reversed = late.frames.filter { $0.timeMs >= reversalTime }
    #expect(reversed.map(\.y) == fresh.frames.map(\.y))
    #expect(reversed.map(\.timeMs) == fresh.frames.map(\.timeMs))
}

@Test @MainActor func slowWheelCadence() throws {
    // Max gap and mean coefficient of variation across four display phases.
    // CV ceilings are 80% of the pre-fix production replay at 60 and 120 Hz.
    // Preserve the original settings for upgrades and tighten the gap
    // limits for the faster defaults against the previous measured maxima.
    let limits: [(ScrollPreset, Int, Double, Double, Double, Double)] = [
        // preset, Hz, previous speed, previous gap limit, new gap limit, CV limit
        (.precise, 60, 0.8, 66.67, 66.67, 0.4459), (.precise, 120, 0.8, 58.34, 50.01, 0.4330),
        (.balanced, 60, 1.0, 50.01, 33.34, 0.5154), (.balanced, 120, 1.0, 50.01, 33.34, 0.4718),
        (.relaxed, 60, 1.2, 50.01, 50.01, 0.3876), (.relaxed, 120, 1.2, 50.01, 41.68, 0.3946)
    ]
    for (preset, hz, previous, oldGap, newGap, maxVariation) in limits {
        try checkCadence(preset, speed: previous, hz: hz, maxGap: oldGap, maxVariation: maxVariation)
        try checkCadence(preset, speed: preset.speed, hz: hz, maxGap: newGap, maxVariation: maxVariation)
    }
}

@MainActor private func checkCadence(_ preset: ScrollPreset, speed: Double, hz: Int,
                                     maxGap: Double, maxVariation: Double) throws {
    for sign: Int32 in [-1, 1] {
        let inputs = (0..<8).map { WheelInput(timeMs: Double(1 + 100 * $0), y: sign) }
        var variations = [Double]()
        var worstGap = 0.0
        for phase in [0.0, 0.25, 0.5, 0.75] {
            let trial = try replay(preset.rawValue, inputs: inputs, hz: hz, phase: phase,
                                   speed: speed, smoothing: preset.smoothing)
            let single = try replay("isolated", inputs: [inputs[0]], hz: hz, phase: phase,
                                    speed: speed, smoothing: preset.smoothing)
            #expect(trial.frames.first?.timeMs == single.frames.first?.timeMs)
            #expect(trial.totalY == Int((24 * speed).rounded()) * Int(sign))
            #expect(trial.frames.allSatisfy { $0.y == Int(sign) && $0.x == 0 })
            let last = try #require(trial.frames.last)
            #expect(last.timeMs - 701 <= 120)
            let times = trial.frames.map(\.timeMs)
            let gaps = zip(times.dropFirst(), times).map { $0 - $1 }
            let longest = try #require(gaps.max())
            worstGap = max(worstGap, longest)
            variations.append(variation(gaps))
        }
        #expect(worstGap <= maxGap, "\(preset) at \(hz) Hz")
        #expect(variations.reduce(0, +) / 4 <= maxVariation, "\(preset) at \(hz) Hz")
    }
}

@Test @MainActor func slowWheelCadenceSpreadsLargerRelaxedSteps() throws {
    // A 3-point notch at 1.2x carries 10.8 points. Compressing that much
    // travel into 100 ms creates a recurring pause at 150 ms spacing.
    for speed in [1.2, ScrollPreset.relaxed.speed] {
        try checkSparseSteps(speed: speed)
    }
}

@MainActor private func checkSparseSteps(speed: Double) throws {
    for hz in [60, 120] {
        for phase in [0.0, 0.25, 0.5, 0.75] {
            let inputs = (0..<8).map { WheelInput(timeMs: Double(1 + 150 * $0), y: 3) }
            let trial = try replay("sparse", inputs: inputs, hz: hz, phase: phase,
                                   speed: speed, smoothing: ScrollPreset.relaxed.smoothing)
            #expect(trial.totalY == Int((72 * speed).rounded()))
            let last = try #require(trial.frames.last)
            #expect(last.timeMs - 1051 <= 150 + 1000 / Double(hz))
            for (a, b) in zip(trial.frames, trial.frames.dropFirst()) {
                #expect(b.timeMs - a.timeMs <= 50.01)
            }
        }
    }
}

@Test @MainActor func builtInTravel() throws {
    for (preset, speed, points) in [(ScrollPreset.precise, 1.0, 90), (.balanced, 1.3, 117), (.relaxed, 1.6, 144)] {
        #expect(preset.speed == speed)
        for hz in [60, 120] {
            for sign: Int32 in [-1, 1] {
                let trial = try replay(preset.rawValue, inputs: [WheelInput(timeMs: 1, y: 30 * sign)],
                                       hz: hz, speed: preset.speed, smoothing: preset.smoothing)
                #expect(trial.totalY == points * Int(sign))
            }
        }
    }
}

private func variation(_ samples: [Double]) -> Double {
    let mean = samples.reduce(0, +) / Double(samples.count)
    let variance = samples.reduce(0.0) { $0 + ($1 - mean) * ($1 - mean) } / Double(samples.count)
    return variance.squareRoot() / mean
}

@Test @MainActor func sparseWheelContinuity() throws {
    for preset in ScrollPreset.allCases {
        for hz in [60, 120] {
            for sign: Int32 in [-1, 1] {
                for offset in 0..<4 {
                    let phase = Double(offset) / 4
                    let inputs = (0..<8).map { WheelInput(timeMs: Double(1 + 150 * $0), y: sign) }
                    let trial = try replay("slow", inputs: inputs, hz: hz, phase: phase,
                                           speed: preset.speed, smoothing: preset.smoothing)
                    let times = trial.frames.filter { $0.timeMs >= 151 }.map(\.timeMs)
                    let gaps = zip(times.dropFirst(), times).map { $0 - $1 }
                    #expect(trial.totalY == Int((24 * preset.speed).rounded()) * Int(sign))
                    #expect(trial.frames.allSatisfy { $0.y == Int(sign) && $0.x == 0 })
                    #expect((times.last ?? .infinity) - 1051 <= 120)
                    #expect((gaps.max() ?? .infinity) <= 50.01)
                    #expect(variation(gaps) <= 0.3793)
                }
            }
        }
    }
}

@Test @MainActor func sustainedWheelContinuity() throws {
    // Eight complete intervals at 117 points each. Include silent ticks.
    // At fixed total travel the minimum variance uses adjacent integers.
    func checkPacing(_ samples: [Int]) {
        let total = 8 * 117
        let low = total / samples.count
        let high = (total + samples.count - 1) / samples.count
        var position = 0
        for (index, sample) in samples.enumerated() {
            #expect((low...high).contains(sample))
            position += sample
            #expect(abs(position * samples.count - total * (index + 1)) <= samples.count)
        }
        #expect(position == total)
    }
    for (hz, period) in [(60, 50), (60, 100), (60, 150), (120, 50), (120, 100), (120, 150)] {
        for sign: Int32 in [-1, 1] {
            for offset in 0..<4 {
                let inputs = (0..<24).map { WheelInput(timeMs: Double(1 + period * $0), y: 30 * sign) }
                let trial = try replay("steady", inputs: inputs, hz: hz, phase: Double(offset) / 4,
                                       speed: ScrollPreset.balanced.speed)
                let start = inputs[15].timeMs
                var ticks = [Int](repeating: 0, count: 8 * period * hz / 1000)
                var windows = [Int](repeating: 0, count: 8 * period / 50)
                for frame in trial.frames where frame.timeMs >= start && frame.timeMs < inputs[23].timeMs {
                    let elapsed = frame.timeMs - start
                    ticks[Int(elapsed * Double(hz) / 1000)] += abs(frame.y)
                    windows[Int(elapsed / 50)] += abs(frame.y)
                }
                #expect(trial.totalY == 2808 * Int(sign))
                #expect(trial.frames.allSatisfy { $0.y * Int(sign) > 0 && $0.x == 0 })
                checkPacing(ticks)
                checkPacing(windows)
                #expect((trial.frames.last?.timeMs ?? .infinity) - inputs[23].timeMs <= 310)
            }
        }
    }
}

@Test @MainActor func cadenceChangesAndReversals() throws {
    for hz in [60, 120] {
        for intervals in [[75, 150], [100, 110, 90]] {
            var inputs = [WheelInput]()
            var time = 1.0
            for index in 0..<12 {
                inputs.append(WheelInput(timeMs: time, y: -30, x: 20))
                time += index < 4 ? 100 : Double(intervals[index % intervals.count])
            }
            let trial = try replay("uneven diagonal", inputs: inputs, hz: hz, speed: 1.3,
                                   skipTicks: [hz / 2, hz / 2 + 1], stagger: true)
            #expect(trial.totalX == 12 * 78)
            #expect(trial.totalY == -12 * 117)
            #expect(trial.frames.allSatisfy { $0.y <= 0 && $0.x >= 0 })
        }
        let steady = (0..<6).map { WheelInput(timeMs: Double(1 + 100 * $0), y: 30) }
        let opposite = WheelInput(timeMs: 551, y: -30)
        let trial = try replay("reverse during pacing", inputs: steady + [opposite], hz: hz, speed: 1.3)
        let fresh = try replay("fresh", inputs: [opposite], hz: hz, speed: 1.3)
        let after = trial.frames.filter { $0.timeMs >= opposite.timeMs }
        #expect(after.map(\.timeMs) == fresh.frames.map(\.timeMs))
        #expect(after.map(\.y) == fresh.frames.map(\.y))
    }
}
