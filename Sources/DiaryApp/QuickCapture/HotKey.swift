import Carbon.HIToolbox

/// Global hotkey via Carbon `RegisterEventHotKey`; no accessibility permission needed.
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    /// False when the shortcut could not be registered (e.g. another app owns it).
    private(set) var isRegistered = false

    /// Default: option + command + N.
    static let defaultKeyCode = UInt32(kVK_ANSI_N)
    static let defaultModifiers = UInt32(optionKey | cmdKey)

    init(keyCode: UInt32, modifiers: UInt32, action: @escaping () -> Void) {
        self.action = action
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let handlerStatus = InstallEventHandler(GetApplicationEventTarget(), { _, _, userData in
            guard let userData else { return noErr }
            Unmanaged<HotKey>.fromOpaque(userData).takeUnretainedValue().action()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
        let id = EventHotKeyID(signature: OSType(0x44495259), id: 1) // 'DIRY'
        let status = RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref)
        isRegistered = handlerStatus == noErr && status == noErr && ref != nil
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}
