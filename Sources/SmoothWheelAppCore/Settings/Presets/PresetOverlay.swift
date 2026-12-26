import AppKit

/// Blocks interaction behind the presentation and dismisses on an outside click.
final class PresetOverlay: SettingsSurface {
    override var acceptsBackgroundHits: Bool { true }
    weak var panel: NSView?
    var onClose: (() -> Void)?
    var dimOpacity: CGFloat = 0.06 { didSet { needsDisplay = true } }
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
