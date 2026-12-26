import AppKit

/// Preset panels share an opaque surface whose content can be retired independently.
class PresetCard: NSView {
    let contentView = PresetCanvas()
    override var isFlipped: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        let surface = DesignSurface(frame: bounds)
        surface.fill = DesignTokens.surfaceRaised
        surface.autoresizingMask = [.width, .height]
        addSubview(surface)
        contentView.frame = bounds
        addSubview(contentView)
    }

    required init?(coder: NSCoder) { fatalError("Use init(frame:)") }

    override func resizeSubviews(withOldSize oldSize: NSSize) {
        super.resizeSubviews(withOldSize: oldSize)
        contentView.frame = bounds
    }
}

/// Shared Soft Form alert surface, heading and actions.
final class DesignAlertPanel: PresetCard {
    static let panelWidth: CGFloat = 320
    static let inset = DesignTokens.Space.lg
    static let contentWidth = panelWidth - 2 * inset
    let title: NSTextField
    let symbolTile = DesignSurface()

    enum Style { case form, destructive, informational }

    init(title text: String, symbol name: String, style: Style = .form) {
        let informational = style == .informational
        let centered = style != .form
        title = NSTextField(wrappingLabelWithString: text)
        super.init(frame: NSRect(x: 0, y: 0, width: Self.panelWidth, height: 0))
        setAccessibilityLabel(text)

        let inset = Self.inset
        let tileSize = informational ? DesignTokens.Space.xl + inset : DesignTokens.Space.xl
        symbolTile.frame = NSRect(x: centered ? (Self.panelWidth - tileSize) / 2 : inset,
                                  y: inset, width: tileSize, height: tileSize)
        symbolTile.fill = centered ? DesignTokens.accentWash : DesignTokens.mint
        symbolTile.radius = informational ? tileSize / 2 : DesignTokens.Radius.small
        symbolTile.outlined = false
        if let image = NSImage(systemSymbolName: name, accessibilityDescription: nil) {
            let icon = NSImageView(image: image)
            icon.frame = symbolTile.bounds
            icon.imageScaling = .scaleNone
            icon.symbolConfiguration = .init(pointSize: informational ? 27 : DesignTokens.Font.body, weight: .medium)
            icon.contentTintColor = style == .destructive ? DesignTokens.accentText : DesignTokens.text
            icon.setAccessibilityElement(false)
            symbolTile.addSubview(icon)
        }
        contentView.addSubview(symbolTile)
        if informational {
            let badge = DesignSurface(frame: NSRect(x: symbolTile.frame.maxX - 22, y: symbolTile.frame.maxY - 21,
                                                     width: 24, height: 24))
            badge.radius = 12
            badge.fill = DesignTokens.surfaceRaised
            badge.outlined = false
            let disc = DesignSurface(frame: badge.bounds.insetBy(dx: 2, dy: 2))
            disc.radius = 10
            disc.fill = DesignTokens.mint
            disc.outlined = false
            let check = NSImageView(frame: disc.bounds)
            check.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)
            check.symbolConfiguration = .init(pointSize: 11, weight: .medium)
            check.contentTintColor = DesignTokens.text
            check.setAccessibilityElement(false)
            disc.addSubview(check)
            badge.addSubview(disc)
            contentView.addSubview(badge)
        }

        title.font = .systemFont(ofSize: 20, weight: .semibold)
        title.textColor = DesignTokens.text
        title.alignment = centered ? .center : .left
        let titleX = centered ? inset : symbolTile.frame.maxX + DesignTokens.Space.sm
        let titleWidth = Self.panelWidth - inset - titleX
        let titleHeight = max(24, Self.textHeight(title, width: titleWidth))
        let titleY = informational ? symbolTile.frame.maxY + DesignTokens.Space.md
            : style == .destructive ? symbolTile.frame.maxY + DesignTokens.Radius.control
            : symbolTile.frame.midY - titleHeight / 2
        title.frame = NSRect(x: titleX, y: titleY, width: titleWidth, height: titleHeight)
        contentView.addSubview(title)
    }

    required init?(coder: NSCoder) { fatalError("Use init(title:symbol:style:)") }

    var headingBottom: CGFloat { max(title.frame.maxY, symbolTile.frame.maxY) }

    static func textHeight(_ field: NSTextField, width: CGFloat) -> CGFloat {
        ceil(field.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width, height: .greatestFiniteMagnitude)).height ?? 0)
    }

    func addMessage(_ message: NSTextField, action: DesignButton) {
        let width = Self.contentWidth
        let inset = Self.inset
        message.alignment = .center
        message.frame = NSRect(x: inset, y: headingBottom + DesignTokens.Space.sm, width: width,
                               height: max(40, Self.textHeight(message, width: width)))
        contentView.addSubview(message)
        action.usesAlertShape = true
        action.primary = true
        action.font = .systemFont(ofSize: 14, weight: .semibold)
        action.frame = NSRect(x: inset, y: message.frame.maxY + inset + DesignTokens.Space.xs,
                              width: width, height: DesignTokens.Control.height)
        contentView.addSubview(action)
        frame.size.height = action.frame.maxY + inset
    }

    func addActions(cancel: DesignButton, confirm: DesignButton) {
        cancel.usesAlertShape = true
        confirm.usesAlertShape = true
        confirm.font = .systemFont(ofSize: 14, weight: .semibold)
        contentView.addSubview(cancel)
        contentView.addSubview(confirm)
    }

    func placeActions(cancel: DesignButton, confirm: DesignButton, below contentBottom: CGFloat) {
        let gap = DesignTokens.Space.sm
        let width = (Self.contentWidth - gap) / 2
        let y = contentBottom + DesignTokens.Space.md
        let height = DesignTokens.Control.height
        cancel.frame = NSRect(x: Self.inset, y: y, width: width, height: height)
        confirm.frame = NSRect(x: cancel.frame.maxX + gap, y: y, width: width, height: height)
        let panelHeight = y + height + Self.inset
        // Keep the mounted panel centered around the same point as validation wraps or clears.
        let originY = superview == nil ? frame.minY : frame.midY - panelHeight / 2
        frame = NSRect(x: frame.minX, y: originY, width: Self.panelWidth, height: panelHeight)
    }
}

/// Keeps AppKit's field editor and gives the text and caret the same inset.
private final class DesignAlertFieldCell: NSTextFieldCell {
    override func drawingRect(forBounds rect: NSRect) -> NSRect {
        let textHeight = min(rect.height, ceil(font?.boundingRectForFont.height ?? rect.height))
        return super.drawingRect(forBounds: rect.insetBy(dx: DesignTokens.Radius.control,
                                                         dy: (rect.height - textHeight) / 2))
    }

    override func edit(withFrame rect: NSRect, in view: NSView, editor: NSText, delegate: Any?, event: NSEvent?) {
        super.edit(withFrame: drawingRect(forBounds: rect), in: view, editor: editor, delegate: delegate, event: event)
    }

    override func select(withFrame rect: NSRect, in view: NSView, editor: NSText, delegate: Any?, start: Int, length: Int) {
        super.select(withFrame: drawingRect(forBounds: rect), in: view, editor: editor, delegate: delegate,
                     start: start, length: length)
    }
}

final class DesignAlertTextField: NSTextField {
    init() {
        super.init(frame: .zero)
        cell = DesignAlertFieldCell(textCell: "")
        isEditable = true
        isSelectable = true
        isBordered = false
        drawsBackground = false
        usesSingleLineMode = true
        focusRingType = .none
        font = .systemFont(ofSize: DesignTokens.Font.body)
        textColor = DesignTokens.text
    }

    required init?(coder: NSCoder) { fatalError("Use init()") }

    override func draw(_ dirtyRect: NSRect) {
        let focused = currentEditor() != nil
        let highContrast = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        let inset: CGFloat = focused ? 1 : 0.5
        let radius = DesignTokens.Radius.control
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: inset, dy: inset), xRadius: radius, yRadius: radius)
        DesignTokens.surface.setFill()
        path.fill()
        let stroke = focused ? DesignTokens.focus : highContrast ? DesignTokens.textMuted : DesignTokens.line
        stroke.setStroke()
        path.lineWidth = focused ? 2 : 1
        path.stroke()
        super.draw(dirtyRect)
    }

    override func becomeFirstResponder() -> Bool {
        let focused = super.becomeFirstResponder()
        needsDisplay = true
        return focused
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() { needsDisplay = true }
}
