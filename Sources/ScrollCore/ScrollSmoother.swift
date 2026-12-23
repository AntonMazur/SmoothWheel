import Foundation

/// Conserves wheel distance, cancels old momentum on reversal, and uses elapsed time.
public struct ScrollSmoother {
    public private(set) var remaining = 0.0
    private(set) var velocity = 0.0
    package static let burstGap = 0.18
    private var inputAge = 0.0
    private var lastDirection: FloatingPointSign?
    // Input budget less integer points emitted, including fractional credit.
    private var owed = 0.0
    package var distanceError: Double { abs(owed) }
    private var deferredTime = 0.0
    private var impulseSize = 0.0
    private var coastTime = 0.0
    private var awaitingFirstPoint = true
    private var segment: Segment?

    private struct Segment {
        enum Curve { case shortInput, braking }
        let curve: Curve
        let distance: Double
        let speed: Double
        let duration: Double
        var elapsed = 0.0
    }

    public init() {}

    public mutating func reset() { self = ScrollSmoother() }

    public mutating func add(_ distance: Double) {
        guard distance.isFinite, distance != 0 else { return }
        if let lastDirection, lastDirection != distance.sign { reset() }
        lastDirection = distance.sign
        inputAge = 0
        let starting = remaining == 0
        let next = remaining + distance
        let capped = min(2400, max(-2400, next))
        owed += capped == next ? distance : capped - remaining
        remaining = capped
        coastTime = 0
        segment = nil
        impulseSize = abs(remaining)
        if starting {
            // Match the 3-point ramp's 50 pt/s onset until the regular
            // initial velocity catches up. Refills keep their current speed.
            let speed = max(50, impulseSize * 4)
            velocity = remaining.sign == .minus ? -speed : speed
        }
    }

    public mutating func step(seconds: Double, smoothing: Double) -> Int32 {
        guard seconds > 0, seconds.isFinite else { return 0 }
        ageInput(seconds)
        guard remaining != 0 else { return 0 }
        // Keep the single-frame cap. Recover at most one extra quarter
        // interval per tick and never carry more than one capped step.
        let limit = 1.0 / 30
        let dt = min(limit, seconds + min(deferredTime, seconds / 4))
        deferredTime = min(limit, max(0, deferredTime + (seconds - dt)))
        return integrate(dt, smoothing: smoothing)
    }

    // After rounding the last point, monotone motion cannot emit another
    // packet. Keep the fractional budget available for a prompt refill.
    package var needsFrame: Bool {
        remaining != 0 && (awaitingFirstPoint || abs(owed) >= 0.5)
    }

    package mutating func advanceIdle(seconds: Double, smoothing: Double) {
        guard !needsFrame, seconds > 0 else { return }
        ageInput(seconds)
        guard remaining != 0 else { return }
        deferredTime = 0
        _ = integrate(seconds, smoothing: smoothing)
    }

    private mutating func ageInput(_ seconds: Double) {
        guard lastDirection != nil else { return }
        inputAge += seconds
        if !needsFrame && inputAge >= Self.burstGap { reset() }
    }

    private mutating func integrate(_ dt: Double, smoothing: Double) -> Int32 {
        let direction = remaining.sign
        // The original onset for a short wheel impulse crossed its first pixel
        // on a 60 ms linear ramp. Preserve that response before the first point.
        // An established glide always uses elapsed-time braking to land.
        if segment == nil && awaitingFirstPoint && impulseSize <= 3 {
            segment = Segment(curve: .shortInput, distance: remaining,
                              speed: remaining / 0.06, duration: 0.06)
        }
        var segmentStep = dt
        if segment == nil {
            // Scale by the size at input, never by the decaying remainder.
            // Limit sparse final packets at high smoothing. The cap reaches
            // the longest preset time constant at 51 points.
            let weight = min(1, max(0, (impulseSize - 6) / 45))
            let tau = 0.035 + min(1, max(0, smoothing)) * 0.18 * weight
            let untilJoin = max(0, 1.75 * tau - coastTime)
            let coastStep = min(dt, untilJoin)
            advanceCoast(seconds: coastStep, omega: 2 / tau)
            coastTime += coastStep
            segmentStep -= coastStep
            if remaining.sign != direction || abs(remaining) < Double.leastNormalMagnitude {
                remaining = 0
            } else if dt >= untilJoin {
                segment = Segment(curve: .braking, distance: remaining, speed: velocity,
                                  duration: 1.5 * remaining / velocity)
            }
        }
        advanceSegment(seconds: segmentStep)

        let nearest = segment?.curve == .braking || remaining == 0
        let rounding: FloatingPointRoundingRule = nearest ? .toNearestOrAwayFromZero : .towardZero
        let points = (owed - remaining).rounded(rounding)
        // Rounding ahead at the end of a segment can leave fractional credit.
        // Neither a refill nor a half-point tie should emit a backward packet.
        let emitted = direction == .minus ? min(0, points) : max(0, points)
        if emitted != 0 { awaitingFirstPoint = false }
        owed -= emitted
        // A completed curve can still owe a signed fraction to the next
        // notch. Keep only that credit, never its velocity or time debt.
        if remaining == 0 || owed == 0 {
            let credit = owed
            let age = inputAge
            reset()
            if credit != 0 && age < Self.burstGap {
                owed = credit
                inputAge = age
                lastDirection = direction
            }
        }
        return Int32(emitted)
    }

    private mutating func advanceSegment(seconds dt: Double) {
        guard var active = segment else { return }
        active.elapsed += dt
        let u = min(1, active.elapsed / active.duration)
        switch active.curve {
        case .shortInput:
            remaining = active.distance * (1 - u)
            velocity = active.speed
        case .braking:
            // Integrated v(1-u²), factored to retain precision near the endpoint.
            remaining = active.distance * (1 - u) * (1 - u) * (1 + u / 2)
            velocity = active.speed * (1 - u * u)
        }
        segment = active
    }

    private mutating func advanceCoast(seconds dt: Double, omega: Double) {
        let decay = exp(-omega * dt)
        let accelerationTerm = omega * remaining - velocity
        remaining = (remaining + accelerationTerm * dt) * decay
        velocity = (velocity + omega * accelerationTerm * dt) * decay
    }
}
