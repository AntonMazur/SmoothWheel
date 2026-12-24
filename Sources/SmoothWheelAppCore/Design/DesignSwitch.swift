import AppKit
import QuartzCore

/// NSButton retains native Space/Tab activation, target/action and checkbox accessibility.
final class DesignSwitch: NSButton {
    private var confirmed: NSControl.StateValue?
    private var transition: SwitchTransition?
    var isAnimating: Bool { transition != nil }
    var visualProgress: CGFloat { transition?.progress ?? (confirmed == .on ? 1 : 0) }
    override var intrinsicContentSize: NSSize { NSSize(width: DesignTokens.Control.switchWidth, height: DesignTokens.Control.switchHeight) }
    init(label: String, target: AnyObject?, action: Selector?) {
        super.init(frame: .zero)
        setButtonType(.switch); title = ""; isBordered = false; focusRingType = .exterior
        self.target = target; self.action = action; setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError("Use init(label:target:action:)") }

    func setConfirmedState(_ value: NSControl.StateValue, animated: Bool) {
        if state != value { state = value }
        let previous = confirmed
        let previousProgress = visualProgress
        confirmed = value
        guard animated, previous != nil else { finishTransition(); return }
        guard value != previous else { return }
        stopTransition()
        let target: CGFloat = value == .on ? 1 : 0
        needsDisplay = true
        guard previousProgress != target else { return }
        wantsLayer = true
        guard let layer else { return }
        let area = bounds.insetBy(dx: 1, dy: 1)
        let visual = SwitchTransition(area: area, from: previousProgress, target: target)
        transition = visual
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self, weak visual] in
            guard let self, let visual, transition === visual else { return }
            finishTransition()
        }
        layer.addSublayer(visual.track)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            visual.start(fromColor: fill(at: previousProgress).cgColor, toColor: fill(at: target).cgColor)
        }
        CATransaction.commit()
    }

    func finishTransition() {
        stopTransition()
        needsDisplay = true
    }

    private func stopTransition() {
        let old = transition
        transition = nil
        old?.track.removeFromSuperlayer()
        old?.track.removeAllAnimations()
        old?.knob.removeAllAnimations()
    }

    private func fill(at progress: CGFloat) -> NSColor {
        let track = DesignTokens.track
        return progress == 0 ? track : progress == 1 ? DesignTokens.accent
            : track.blended(withFraction: progress, of: DesignTokens.accent) ?? track
    }

    override func draw(_ dirtyRect: NSRect) {
        let area = bounds.insetBy(dx: 1, dy: 1)
        let progress: CGFloat = confirmed == .on ? 1 : 0
        fill(at: progress).setFill()
        NSBezierPath(roundedRect: area, xRadius: area.height / 2, yRadius: area.height / 2).fill()
        let diameter = area.height - 5
        let x = area.minX + 2.5 + (area.width - diameter - 5) * progress
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSRect(x: x, y: area.midY - diameter / 2, width: diameter, height: diameter)).fill()
    }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { NSBezierPath(roundedRect: bounds, xRadius: 15, yRadius: 15).fill() }
    override func viewDidChangeEffectiveAppearance() { finishTransition(); needsDisplay = true }
    override func viewDidHide() { super.viewDidHide(); finishTransition() }
}

private final class SwitchTransition {
    let track = CALayer()
    let knob = CALayer()
    private let from: CGFloat
    private let target: CGFloat
    private let offX: CGFloat
    private let travel: CGFloat

    init(area: NSRect, from: CGFloat, target: CGFloat) {
        self.from = from
        self.target = target
        let diameter = area.height - 5
        offX = 2.5 + diameter / 2
        travel = area.width - diameter - 5
        track.frame = area
        track.cornerRadius = area.height / 2
        knob.bounds = CGRect(x: 0, y: 0, width: diameter, height: diameter)
        knob.position = CGPoint(x: offX + travel * target, y: area.height / 2)
        knob.cornerRadius = diameter / 2
        knob.backgroundColor = NSColor.white.cgColor
        track.addSublayer(knob)
    }

    var progress: CGFloat {
        guard let position = knob.presentation()?.position, travel > 0 else { return from }
        return min(1, max(0, (position.x - offX) / travel))
    }

    func start(fromColor: CGColor, toColor: CGColor) {
        track.backgroundColor = toColor
        addAnimation(to: track, keyPath: "backgroundColor", from: fromColor, to: toColor)
        addAnimation(to: knob, keyPath: "position.x", from: offX + travel * from, to: offX + travel * target)
    }

    private func addAnimation(to layer: CALayer, keyPath: String, from: Any, to: Any) {
        let effect = CABasicAnimation(keyPath: keyPath)
        effect.duration = DesignTokens.Motion.normal
        effect.timingFunction = CAMediaTimingFunction(name: .easeOut)
        effect.fromValue = from
        effect.toValue = to
        layer.add(effect, forKey: keyPath)
    }
}
