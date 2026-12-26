import AppKit

/// Blocks interaction behind the presentation and dismisses on an outside click.
final class PresetOverlay: SettingsSurface {
    override var acceptsBackgroundHits: Bool { true }
    weak var panel: NSView?
    var onClose: (() -> Void)?
    enum Style { case standard, delete, notice }
    var style: Style = .standard { didSet { needsDisplay = true } }
    var dimOpacity: CGFloat {
        switch style {
        case .standard: return 0.06
        case .delete: return 0.12
        case .notice: return effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 0.36 : 0.18
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(dimOpacity).setFill(); bounds.fill()
    }
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let panel, panel.bounds.contains(panel.convert(point, from: self)) { return }
        onClose?()
    }
    override func cancelOperation(_ sender: Any?) { onClose?() }
}
