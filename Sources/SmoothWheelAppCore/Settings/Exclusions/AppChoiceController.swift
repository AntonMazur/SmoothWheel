import AppKit

final class AppChoiceController: NSViewController {
    let picker: AppChoiceButton
    let cancel = PresetFocusButton("Cancel")
    let confirm: PresetFocusButton
    var onFinish: ((AppScrollChoice?) -> Void)?
    private let name: String
    private var selection: AppScrollChoice
    private let presets: [SavedScrollPreset]

    init(id: String, name: String, current: AppScrollChoice?, presets: [SavedScrollPreset]) {
        self.name = name
        self.presets = presets
        selection = current ?? .native
        picker = AppChoiceButton(id: id, name: name)
        confirm = PresetFocusButton(current == nil ? "Add" : "Update")
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Use init(id:name:current:presets:)") }

    override func loadView() {
        let panel = DesignAlertPanel(title: "\(confirm.title) application", symbol: "app")
        let inset = DesignAlertPanel.inset
        let width = DesignAlertPanel.contentWidth
        let label = SettingsLayout.text(name, weight: .medium)
        label.maximumNumberOfLines = 1
        label.lineBreakMode = .byTruncatingTail
        label.toolTip = name
        label.frame = NSRect(x: inset, y: panel.headingBottom + DesignTokens.Space.md, width: width, height: 20)
        panel.contentView.addSubview(label)
        picker.frame = NSRect(x: inset, y: label.frame.maxY + DesignTokens.Space.sm, width: width, height: 38)
        panel.contentView.addSubview(picker)
        let detail = SettingsLayout.text("", size: DesignTokens.Font.caption, secondary: true)
        detail.frame = NSRect(x: inset, y: picker.frame.maxY + DesignTokens.Space.sm, width: width, height: 36)
        panel.contentView.addSubview(detail)
        picker.onSelect = { [weak self, weak detail] choice in
            guard let self else { return }
            self.selection = choice
            self.picker.configure(choice, presets: self.presets)
            self.confirm.isEnabled = !choice.unavailable(in: self.presets)
            if let settings = choice.configuration(in: self.presets, reversed: false) {
                let direction: String
                if case .builtIn = choice { direction = "Global direction" }
                else { direction = settings.reversed ? "Reversed" : "Standard direction" }
                detail?.stringValue = String(format: "%.3g× speed · %.0f%% smoothing · %@", settings.speed,
                                             settings.smoothing * 100, direction)
            } else {
                detail?.stringValue = choice == .native ? "Keep this app’s original scrolling." : "Choose a replacement for the unavailable preset."
            }
        }
        picker.onSelect?(selection)
        cancel.target = self
        cancel.action = #selector(cancelOperation(_:))
        cancel.keyEquivalent = "\u{1b}"
        confirm.primary = true
        confirm.target = self
        confirm.action = #selector(commit)
        panel.addActions(cancel: cancel, confirm: confirm)
        panel.placeActions(cancel: cancel, confirm: confirm, below: detail.frame.maxY)
        PresetFocusButton.setKeyLoop([picker, cancel, confirm])
        view = panel
    }

    override func cancelOperation(_ sender: Any?) { onFinish?(nil) }
    @objc private func commit() { if confirm.isEnabled { onFinish?(selection) } }
}
