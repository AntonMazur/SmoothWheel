import AppKit

/// Keep a visible scroll cue on long notes while AppKit handles tracking.
private final class NotesScroller: NSScroller {
    override func draw(_ dirtyRect: NSRect) {
        let knob = rect(for: .knob)
        let thumb = NSRect(x: bounds.midX - 3, y: knob.minY, width: 6, height: knob.height)
        let opacity: CGFloat = isHighlighted || NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast ? 1 : 0.55
        DesignTokens.textMuted.withAlphaComponent(opacity).setFill()
        NSBezierPath(roundedRect: thumb, xRadius: 3, yRadius: 3).fill()
    }
}

@MainActor final class ReleaseNotesPanel: NSPanel {
    private typealias Space = DesignTokens.Space
    let scroll = NSScrollView()
    let notes = NSTextView(frame: .zero)
    let github = DesignButton("View on GitHub")
    let dismiss: DesignButton
    private let card = PresetCard(frame: .zero)

    override var canBecomeKey: Bool { true }

    init(release: ReleaseCheck, screenSize: NSSize? = nil) {
        let available = screenSize ?? NSScreen.main?.visibleFrame.size ?? NSSize(width: 528, height: 600)
        let width = min(528, available.width - Space.xl)
        dismiss = DesignButton(release.isNewer ? "Later" : "Done")
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        title = release.isNewer ? "SmoothWheel \(release.version) is available" : "SmoothWheel is up to date"
        card.setAccessibilityLabel(title)
        contentView = card

        let inset = Space.lg
        let boxWidth = width - 2 * inset
        let box = DesignSurface()
        box.radius = DesignTokens.Radius.control
        card.contentView.addSubview(box)
        let top = addHeader(release, width: width) + Space.md
        let heading = label("Release notes", size: DesignTokens.Font.control, weight: .semibold,
                            x: inset + 18, y: top + Space.md, width: boxWidth - 36)
        let bodyY = heading.maxY + Space.md
        let stackActions = boxWidth < 2 * github.intrinsicContentSize.width + Space.xxl
        let actionHeight = DesignTokens.Control.height
        let footerHeight = inset + Space.md + actionHeight + (stackActions ? actionHeight + Space.sm : 0)
        let bottomPadding: CGFloat = 20
        let limit = min(280, available.height - Space.xl - bodyY - bottomPadding - footerHeight)
        let bodyFrame = NSRect(x: inset + 20, y: bodyY, width: boxWidth - 24, height: max(44, limit))
        addNotes(release.notes, frame: bodyFrame)
        let bottom = scroll.frame.maxY + bottomPadding
        box.frame = NSRect(x: inset, y: top, width: boxWidth, height: bottom - top)
        addActions(release.isNewer, y: bottom + Space.md, width: boxWidth, stacked: stackActions)
        setContentSize(NSSize(width: width, height: bottom + footerHeight))
        initialFirstResponder = notes
    }

    private func addHeader(_ release: ReleaseCheck, width: CGFloat) -> CGFloat {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.frame = NSRect(x: 20, y: 20, width: 64, height: 64)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.setAccessibilityElement(false)
        card.contentView.addSubview(icon)
        let textX: CGFloat = 94
        let textWidth = width - textX - Space.lg
        let heading = label(title, size: 20, weight: .semibold, x: textX, y: 27, width: textWidth)
        let versions = "Installed \(release.installedVersion)   ·   Latest release \(release.version)"
        let detail = label(versions, size: 14, color: DesignTokens.textMuted,
                           x: textX, y: heading.maxY + Space.xs, width: textWidth)
        return max(icon.frame.maxY, detail.maxY)
    }

    private func label(_ text: String, size: CGFloat, weight: NSFont.Weight = .regular,
                       color: NSColor = DesignTokens.text, x: CGFloat, y: CGFloat, width: CGFloat) -> NSRect {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = color
        field.frame = NSRect(x: x, y: y, width: width, height: DesignAlertPanel.textHeight(field, width: width))
        card.contentView.addSubview(field)
        return field.frame
    }

    private func addNotes(_ source: String, frame: NSRect) {
        scroll.frame = frame
        scroll.drawsBackground = false
        scroll.verticalScroller = NotesScroller(frame: NSRect(x: 0, y: 0, width: 13, height: frame.height))
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .legacy
        scroll.verticalScroller?.controlSize = .small
        scroll.hasHorizontalScroller = false
        scroll.borderType = .noBorder
        card.contentView.addSubview(scroll)

        notes.isEditable = false
        notes.isSelectable = true
        notes.drawsBackground = false
        notes.setAccessibilityLabel("Release notes")
        notes.isHorizontallyResizable = false
        notes.isVerticallyResizable = true
        notes.minSize = .zero
        notes.maxSize = NSSize(width: frame.width, height: .greatestFiniteMagnitude)
        notes.autoresizingMask = [.width]
        notes.frame = scroll.contentView.bounds
        // Always reserve a gutter so the last character stays clear of the thumb.
        scroll.tile()
        let readingWidth = min(frame.width - Space.md, scroll.contentSize.width - Space.xs)
        let container = notes.textContainer!
        container.widthTracksTextView = false
        container.lineFragmentPadding = 0
        container.containerSize = NSSize(width: readingWidth, height: .greatestFiniteMagnitude)
        notes.textStorage?.setAttributedString(ReleaseNotes.formatted(source))
        let layout = notes.layoutManager!
        layout.ensureLayout(for: container)
        let height = ceil(layout.usedRect(for: container).maxY) + 2
        scroll.frame.size.height = min(frame.height, height)
        scroll.hasVerticalScroller = height > frame.height
        scroll.tile()
        notes.frame = NSRect(origin: .zero, size: NSSize(width: scroll.contentSize.width, height: height))
        scroll.documentView = notes
        notes.setSelectedRange(NSRange(location: 0, length: 0))
        notes.scroll(.zero)
    }

    private func addActions(_ newer: Bool, y: CGFloat, width: CGFloat, stacked: Bool) {
        github.image = NSImage(systemSymbolName: "arrow.up.right", accessibilityDescription: nil)
        github.imagePosition = .imageRight
        github.action = #selector(openRelease)
        dismiss.action = #selector(cancelOperation(_:))
        let buttons = newer ? [dismiss, github] : [github, dismiss]
        let buttonWidth = stacked ? width : (width - Space.sm) / 2
        for (index, button) in buttons.enumerated() {
            button.target = self
            button.usesAlertShape = true
            button.primary = index == 1
            if button.primary { button.font = .systemFont(ofSize: 14, weight: .semibold) }
            let x = Space.lg + (stacked ? 0 : CGFloat(index) * (buttonWidth + Space.sm))
            let top = y + (stacked ? CGFloat(index) * (DesignTokens.Control.height + Space.sm) : 0)
            button.frame = NSRect(x: x, y: top, width: buttonWidth, height: DesignTokens.Control.height)
            card.contentView.addSubview(button)
        }
        notes.nextKeyView = buttons[0]
        buttons[0].nextKeyView = buttons[1]
        buttons[1].nextKeyView = notes
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            switch event.keyCode {
            case 53: cancelOperation(nil); return
            case 36, 76:
                let primary = github.primary ? github : dismiss
                let button = firstResponder as? DesignButton ?? primary
                button.performClick(nil)
                return
            case 48:
                if event.modifierFlags.contains(.shift) { selectPreviousKeyView(nil) }
                else { selectNextKeyView(nil) }
                return
            case 115: notes.scrollToBeginningOfDocument(nil); return
            case 119: notes.scrollToEndOfDocument(nil); return
            case 116: scroll.pageUp(nil); return
            case 121: scroll.pageDown(nil); return
            default: break
            }
        }
        super.sendEvent(event)
    }

    override func cancelOperation(_ sender: Any?) { NSApp.stopModal(withCode: .cancel) }
    @objc private func openRelease() { NSApp.stopModal(withCode: .OK) }
}
