import AppKit

/// The list commits immediately. The add panel keeps the choice local until confirmation.
final class AppChoiceButton: PresetFocusButton {
    var onSelect: ((AppScrollChoice) -> Void)?
    private var choice = AppScrollChoice.native
    private var presets: [SavedScrollPreset] = []

    init(id: String, name: String) {
        super.init("")
        identifier = NSUserInterfaceItemIdentifier(id)
        setAccessibilityLabel("Scrolling for \(name)")
        setAccessibilityRole(.popUpButton)
        image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))
        imageScaling = .scaleProportionallyUpOrDown
        imagePosition = .imageRight
        target = self
        action = #selector(openMenu)
    }

    required init?(coder: NSCoder) { fatalError("Use init(id:name:)") }

    func configure(_ value: AppScrollChoice, presets: [SavedScrollPreset]) {
        choice = value
        self.presets = presets
        title = value.title(in: presets)
        toolTip = value.unavailable(in: presets) ? "Preset unavailable. Using global settings." : title
        setAccessibilityValue(toolTip)
    }

    @objc private func openMenu() {
        guard acceptsSettingsInput, let id = identifier?.rawValue else { return }
        let menu = AppScrollMenu.make(for: id, selected: choice, presets: presets, includeGlobal: false,
                                      target: self, action: #selector(selectChoice(_:)))
        menu.popUp(positioning: menu.items.first { $0.state == .on }, at: .zero, in: self)
    }

    @objc func selectChoice(_ sender: NSMenuItem) {
        guard isEnabled, acceptsSettingsInput, window != nil,
              let selection = sender.representedObject as? AppScrollSelection,
              selection.bundleID == identifier?.rawValue else { return }
        onSelect?(selection.choice)
    }
}
