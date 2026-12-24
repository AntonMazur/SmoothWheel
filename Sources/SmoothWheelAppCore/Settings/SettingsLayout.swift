import AppKit

@MainActor enum SettingsLayout {
    static func text(_ value: String, size: CGFloat = DesignTokens.Font.body, weight: NSFont.Weight = .regular, secondary: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: value)
        field.font = .systemFont(ofSize: size, weight: weight)
        field.textColor = secondary ? DesignTokens.textMuted : DesignTokens.text
        return field
    }
    static func stack(_ views: [NSView], spacing: CGFloat = DesignTokens.Space.md, horizontal: Bool = false) -> NSStackView {
        let result = NSStackView(views: views); result.orientation = horizontal ? .horizontal : .vertical
        result.alignment = horizontal ? .centerY : .leading; result.spacing = spacing
        result.distribution = .fill
        return result
    }
    static func pin(_ view: NSView, to parent: NSView, inset: CGFloat = 0) {
        view.translatesAutoresizingMaskIntoConstraints = false; parent.addSubview(view)
        NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            view.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
            view.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset), view.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)])
    }
    static func fullWidth(_ child: NSView, in parent: NSView) { child.widthAnchor.constraint(equalTo: parent.widthAnchor).isActive = true }
}
