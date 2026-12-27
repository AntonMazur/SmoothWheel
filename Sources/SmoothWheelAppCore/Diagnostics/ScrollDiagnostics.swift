import CoreGraphics
import Foundation

/// Opt-in local diagnostics for development runs. No file is written in normal use.
@MainActor final class ScrollDiagnostics {
    static func fromEnvironment() -> ScrollDiagnostics? {
        guard let path = ProcessInfo.processInfo.environment["SMOOTHWHEEL_DIAGNOSTICS"] ?? UserDefaults.standard.string(forKey: "diagnosticsPath"), !path.isEmpty else { return nil }
        return ScrollDiagnostics(path: path)
    }
    private let path: String
    private let writer = DispatchQueue(label: "local.smoothwheel.diagnostics", qos: .utility)
    private var flushPending = false
    private var routing: [String: Int] = [:]
    private var annotatedDestinations = 0
    private var unknownDestinations = 0
    private var fallbackDestinations = 0
    private var unresolvedRecipients: [String: Int] = [:]
    func destination(processID: Int64, ownerResolved: Bool) {
        if !ownerResolved {
            let key = String(processID)
            if unresolvedRecipients[key] != nil || unresolvedRecipients.count < 32 { unresolvedRecipients[key, default: 0] += 1 }
        }
        if processID <= 0 { fallbackDestinations += 1 }
        else if ownerResolved { annotatedDestinations += 1 }
        else { unknownDestinations += 1 }
    }
    func route(owner: String, bypass: Bool) {
        let key = "\(bypass ? "native" : "smooth"):\(owner)"
        if routing[key] != nil || routing.count < 32 { routing[key, default: 0] += 1 }
    }
    private var accepted = 0
    private var continuous = 0
    private var frames = 0
    private var maximumPointerMismatch = 0.0
    private var outputPixels = 0
    private var firstLocation: CGPoint?
    private var outputLocationsChanged = false
    private var currentClockMode = "stopped"
    private var frameIntervals: [Double] = []
    private var awaitingFirstTick = false
    private var lastPacketTime: Double?
    private var firstTickIntervals: [Double] = []
    private var activeIntervals: [Double] = []
    private var packetIntervals: [Double] = []
    private var interruptedGlides = 0

    private var glideStart: Double?
    private var firstOutputIntervals: [Double] = []

    func glideStarted(at time: Double) {
        glideStart = time
        awaitingFirstTick = true
        lastPacketTime = nil
    }
    func glideInterrupted() { interruptedGlides += 1 }

    private var largestFramePixels: Int64 = 0
    private var inputIntervals: [Double] = []
    private var probeMaximumMs = 0.0
    private var failedProbes = 0
    func inputDuration(_ seconds: Double) {
        if inputIntervals.count < 20000 { inputIntervals.append(seconds * 1000) }
    }
    func targetProbe(seconds: Double, succeeded: Bool) {
        probeMaximumMs = max(probeMaximumMs, seconds * 1000)
        if !succeeded { failedProbes += 1 }
    }
    private var displayLinkStarts = 0
    private var missedFrames = 0
    private var jitter: [Double] = []
    private var reversals: [Double] = []
    private var maximumDistanceError = 0.0

    func completed(error: Double) { maximumDistanceError = max(maximumDistanceError, error) }
    func clockMode(_ mode: String, starts: Int = 0) {
        currentClockMode = mode
        displayLinkStarts = starts
    }
    func frameInterval(_ interval: Double, nominal: Double? = nil) {
        if awaitingFirstTick {
            if firstTickIntervals.count < 20000 { firstTickIntervals.append(interval * 1000) }
            awaitingFirstTick = false
        } else if activeIntervals.count < 20000 {
            activeIntervals.append(interval * 1000)
            if let nominal, nominal > 0 {
                jitter.append(abs(interval - nominal) * 1000)
                missedFrames += max(0, Int((interval / nominal).rounded()) - 1)
            }
        }
        if frameIntervals.count < 20000 { frameIntervals.append(interval * 1000) }
    }

    init(path: String) { self.path = path; flush() }
    func acceptedWheel() { accepted += 1 }
    func bypassed(_ event: CGEvent) {
        if event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0 { continuous += 1 }
    }
    func output(_ event: CGEvent, at time: Double, reversal: Double? = nil) {
        if let reversal, reversals.count < 20000 { reversals.append(reversal * 1000) }
        if let glideStart, firstOutputIntervals.count < 20000 {
            firstOutputIntervals.append((time - glideStart) * 1000)
            self.glideStart = nil
        }
        if let lastPacketTime, packetIntervals.count < 20000 { packetIntervals.append((time - lastPacketTime) * 1000) }
        lastPacketTime = time
        frames += 1
        largestFramePixels = max(largestFramePixels, abs(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)))
        outputPixels += abs(Int(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)))
        if let firstLocation { outputLocationsChanged = outputLocationsChanged || firstLocation != event.location }
        else { firstLocation = event.location }
        if let current = CGEvent(source: nil)?.location {
            maximumPointerMismatch = max(maximumPointerMismatch, hypot(current.x - event.location.x, current.y - event.location.y))
        }
    }
    /// Coalesce requests on the main loop, then sort/encode/write off the input path.
    /// Mutable counters stay on the main thread; the writer receives a value snapshot.
    func flush() {
        precondition(Thread.isMainThread)
        guard !flushPending else { return }
        flushPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self else { return }
            self.flushPending = false
            let snapshot = Snapshot(path: self.path, accepted: self.accepted, continuous: self.continuous,
                frames: self.frames, maximumPointerMismatch: self.maximumPointerMismatch,
                outputPixels: self.outputPixels, outputLocationsChanged: self.outputLocationsChanged,
                clockMode: self.currentClockMode, intervals: self.frameIntervals,
                firstTicks: self.firstTickIntervals, firstOutputs: self.firstOutputIntervals,
                activeTicks: self.activeIntervals,
                starts: self.displayLinkStarts, missed: self.missedFrames, jitter: self.jitter,
                reversals: self.reversals, distanceError: self.maximumDistanceError,
                packets: self.packetIntervals, interrupted: self.interruptedGlides,
                largestFramePixels: self.largestFramePixels, routing: self.routing,
                inputIntervals: self.inputIntervals, annotatedDestinations: self.annotatedDestinations,
                unknownDestinations: self.unknownDestinations, fallbackDestinations: self.fallbackDestinations,
                unresolvedRecipients: self.unresolvedRecipients, probeMaximumMs: self.probeMaximumMs, failedProbes: self.failedProbes)
            self.writer.async { snapshot.write() }
        }
    }

    private struct Snapshot: Sendable {
        let path: String
        let accepted: Int
        let continuous: Int
        let frames: Int
        let maximumPointerMismatch: Double
        let outputPixels: Int
        let outputLocationsChanged: Bool
        let clockMode: String
        let intervals: [Double]
        let firstTicks: [Double]
        let firstOutputs: [Double]
        let activeTicks: [Double]
        let starts: Int
        let missed: Int
        let jitter: [Double]
        let reversals: [Double]
        let distanceError: Double
        let packets: [Double]
        let interrupted: Int
        let largestFramePixels: Int64
        let routing: [String: Int]
        let inputIntervals: [Double]
        let annotatedDestinations: Int
        let unknownDestinations: Int
        let fallbackDestinations: Int
        let unresolvedRecipients: [String: Int]
        let probeMaximumMs: Double
        let failedProbes: Int

        func write() {
            func distribution(_ samples: [Double]) -> [String: Double] {
                let sorted = samples.sorted()
                return ["count": Double(sorted.count), "p95Ms": sorted.isEmpty ? 0 : sorted[Int(Double(sorted.count - 1) * 0.95)],
                        "p99Ms": sorted.isEmpty ? 0 : sorted[Int(ceil(Double(sorted.count) * 0.99)) - 1],
                        "maximumMs": sorted.last ?? 0]
            }
            let sorted = intervals.sorted()
            let p95 = sorted.isEmpty ? 0 : sorted[Int(Double(sorted.count - 1) * 0.95)]
            let inputs = inputIntervals.sorted()
            let inputP95 = inputs.isEmpty ? 0 : inputs[Int(Double(inputs.count - 1) * 0.95)]
            let maximumInterval: Double = sorted.last ?? 0
            let maximumInput: Double = inputs.last ?? 0
            let report: [String: Any] = ["acceptedDiscreteEvents": accepted, "bypassedContinuousEvents": continuous,
                "postedFrames": frames, "absoluteVerticalPixels": outputPixels,
                "maximumPointerMismatchPixels": maximumPointerMismatch, "outputLocationsChanged": outputLocationsChanged,
                "firstOutput": distribution(firstOutputs),
                "displayLinkStarts": starts, "estimatedMissedFrames": missed,
                "frameJitter": distribution(jitter), "reversalLatency": distribution(reversals),
                "maximumDistanceErrorPoints": distanceError,
                "firstTick": distribution(firstTicks), "activeTicks": distribution(activeTicks),
                "postedPacketIntervals": distribution(packets), "interruptedGlides": interrupted,
                "clockMode": clockMode, "frameIntervalsRecorded": sorted.count,
                "frameIntervalP95Ms": p95, "frameIntervalMaximumMs": maximumInterval,
                "largestVerticalFramePixels": largestFramePixels, "wheelRouting": routing,
                "unresolvedRecipientPIDs": unresolvedRecipients,
                "annotatedDestinationEvents": annotatedDestinations, "unknownDestinationEvents": unknownDestinations,
                "fallbackDestinationEvents": fallbackDestinations, "inputCallbackP95Ms": inputP95, "inputCallbackMaximumMs": maximumInput,
                "targetProbeMaximumMs": probeMaximumMs, "failedTargetProbes": failedProbes]
            if let data = try? JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
            }
        }
    }
}
