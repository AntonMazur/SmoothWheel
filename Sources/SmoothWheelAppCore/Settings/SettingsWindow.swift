import AppKit

/// Track keyboard navigation separately from edits in the shared AppKit field editor.
final class SettingsWindow: NSWindow {
    private(set) var showsPresetKeyboardFocus = false
    var onFirstShow: (() -> Void)?

    override func order(_ place: NSWindow.OrderingMode, relativeTo otherWin: Int) {
        super.order(place, relativeTo: otherWin)
        guard place != .out, let prepare = onFirstShow else { return }
        onFirstShow = nil
        prepare()
    }

    var onTab: ((NSView, Bool) -> Bool)?

    private var isEditingTextField: Bool {
        (firstResponder as? NSTextView)?.isFieldEditor == true
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .keyDown:
            // Tab moves out of the field; Escape restores focus to the invoking control.
            let leavesEditor = event.keyCode == 48 || event.keyCode == 53
            setPresetKeyboardFocus(!isEditingTextField || leavesEditor)
            if event.keyCode == 48, event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
               let view = firstResponder as? NSView,
               onTab?(view, event.modifierFlags.contains(.shift)) == true { return }
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            setPresetKeyboardFocus(false)
        default:
            break
        }
        super.sendEvent(event)
    }

    private func setPresetKeyboardFocus(_ visible: Bool) {
        guard showsPresetKeyboardFocus != visible else { return }
        showsPresetKeyboardFocus = visible
        (firstResponder as? PresetFocusButton)?.needsDisplay = true
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        if let view = responder as? NSView, !view.acceptsSettingsInput { return false }
        let previous = firstResponder as? PresetFocusButton
        let changed = super.makeFirstResponder(responder)
        if isEditingTextField { showsPresetKeyboardFocus = false }
        previous?.needsDisplay = true
        (firstResponder as? PresetFocusButton)?.needsDisplay = true
        return changed
    }
}
