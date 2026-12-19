import Carbon.HIToolbox
import Foundation

/// A system-wide shortcut. Carbon's hot key API is old but needs no Accessibility permission.
final class HotKey {
    static let pressed = Notification.Name("DragHotKeyPressed")
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Control + Option + D
    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            NotificationCenter.default.post(name: HotKey.pressed, object: nil)
            return noErr
        }, 1, &spec, nil, &handler)
        let id = EventHotKeyID(signature: OSType(0x44524147), id: 1) // "DRAG"
        RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &key)
    }

    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }
}
