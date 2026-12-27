import AppKit

/// The controls can leave their reusable cell for a short, noninteractive exit.
final class ExclusionRow: NSView {
    static let height: CGFloat = 38
    static let spacing: CGFloat = 14
    var id: String { subtitle.stringValue }
    let picker = AppChoiceButton(id: "", name: "")
    let remove = DesignButton("Remove")
    private let title = SettingsLayout.text("", weight: .semibold)
    private let subtitle = SettingsLayout.text("", size: 11, secondary: true)

    init() {
        super.init(frame: .zero)
        for field in [title, subtitle] {
            field.maximumNumberOfLines = 1
            field.lineBreakMode = .byTruncatingTail
            addSubview(field)
        }
        addSubview(picker)
        addSubview(remove)
        autoresizingMask = [.width, .minYMargin]
    }

    required init?(coder: NSCoder) { fatalError("Use init()") }

    func bind(id: String, name: String) {
        if picker.identifier?.rawValue != id {
            SettingsMotion.clearEffects(self)
            picker.clearPointerHover()
            remove.clearPointerHover()
        }
        title.stringValue = name
        subtitle.stringValue = id
        title.toolTip = name
        subtitle.toolTip = id
        picker.identifier = NSUserInterfaceItemIdentifier(id)
        picker.setAccessibilityLabel("Scrolling for \(name)")
        remove.identifier = picker.identifier
        remove.setAccessibilityLabel("Remove scrolling rule for \(name)")
    }

    override func layout() {
        super.layout()
        let width = remove.intrinsicContentSize.width.rounded()
        let removeRect = NSRect(x: bounds.width - width, y: 0, width: width, height: Self.height)
        remove.frame = remove.frame(forAlignmentRect: removeRect)
        let pickerRect = NSRect(x: removeRect.minX - 10 - 168, y: 0, width: 168, height: Self.height)
        picker.frame = picker.frame(forAlignmentRect: pickerRect)
        // NSTextField's alignment rectangle excludes its two-point side margins.
        let labelWidth = max(0, pickerRect.minX - 10)
        title.frame = title.frame(forAlignmentRect: NSRect(x: 0, y: 19, width: labelWidth, height: 19))
        subtitle.frame = subtitle.frame(forAlignmentRect: NSRect(x: 0, y: 1, width: labelWidth, height: 14))
    }
}
