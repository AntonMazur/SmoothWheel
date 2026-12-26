import Carbon

protocol SmoothingShortcut: AnyObject {
    func register(action: @escaping () -> Void) -> Bool
    func unregister()
}

/// Register just the toggle combination. A release fires once even with key repeat.
final class GlobalShortcut: SmoothingShortcut {
    private static let identifier = EventHotKeyID(signature: 0x5357484C, id: 1)
    private var handler: EventHandlerRef?
    private var hotKey: EventHotKeyRef?
    private var action: (() -> Void)?

    func register(action: @escaping () -> Void) -> Bool {
        unregister()
        let target = GetApplicationEventTarget()
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyReleased))
        let result = InstallEventHandler(target, { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr, key.signature == GlobalShortcut.identifier.signature,
                  key.id == GlobalShortcut.identifier.id else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
            shortcut.action?()
            return noErr
        }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr else { return false }
        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        guard RegisterEventHotKey(UInt32(kVK_ANSI_S), modifiers, Self.identifier, target,
                                  OptionBits(kEventHotKeyExclusive), &hotKey) == noErr else {
            unregister()
            return false
        }
        self.action = action
        return true
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
        action = nil
    }

    deinit { unregister() }
}
