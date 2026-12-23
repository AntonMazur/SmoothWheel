import AppKit
import ScrollCore

extension AppDelegate {
    func configureShortcut(enabled: Bool) {
        let active: Bool
        if enabled {
            active = shortcut.register { [weak self] in self?.toggle() }
        } else {
            shortcut.unregister()
            active = false
        }
        shortcutItem.state = active ? .on : .off
        shortcutItem.title = enabled && !active ? "Retry Global Shortcut  ⌃⌥⌘S" : "Global Shortcut  ⌃⌥⌘S"
        shortcutItem.toolTip = enabled && !active
            ? "Shortcut unavailable. Check for a conflict with another app."
            : "Toggle smoothing with Control–Option–Command–S"
    }

    @objc func toggleShortcut() {
        configureShortcut(enabled: shortcutItem.state != .on)
        defaults.set(shortcutItem.state == .on, forKey: "globalShortcut")
    }

    func rebuildPresetMenu() {
        presetMenu.removeAllItems()
        let selected = presetStore.activePreset
        let builtIn = ScrollPreset.matching(speed: engine.speed, smoothing: engine.smoothing)
        for preset in ScrollPreset.allCases {
            addPreset(title: preset.rawValue, value: preset, selected: selected == nil && preset == builtIn)
        }
        if !presetStore.presets.isEmpty { presetMenu.addItem(.separator()) }
        for preset in presetStore.presets {
            let active = selected?.id == preset.id
            let modified = active && configuration != preset.configuration
            addPreset(title: preset.name + (modified ? " — Modified" : ""), value: preset.id, selected: active)
        }
    }

    private func addPreset(title: String, value: Any, selected: Bool) {
        let option = NSMenuItem(title: title, action: #selector(choosePreset(_:)), keyEquivalent: "")
        option.target = self
        option.representedObject = value
        option.state = selected ? .on : .off
        presetMenu.addItem(option)
    }

    @objc private func choosePreset(_ sender: NSMenuItem) {
        do {
            if let preset = sender.representedObject as? ScrollPreset {
                try applyBuiltInPreset(preset)
            } else if let id = sender.representedObject as? UUID {
                try applySavedPreset(id)
            }
        } catch {
            showSettings()
            settings.showPresetError(error)
        }
    }
}
