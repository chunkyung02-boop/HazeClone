import Carbon
import Cocoa

/// Registers the global hotkeys (⌃⌥⌘H, ⌃⌥⌘D) using the Carbon Hot Key API.
/// This path does NOT require Accessibility permission.
final class HotKeyManager {

    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var handlerRef: EventHandlerRef?

    /// Called on the main thread when a hotkey is pressed.
    var onTrigger: (() -> Void)?      // ⌃⌥⌘H: dimming on/off
    var onShowDesktop: (() -> Void)?  // ⌃⌥⌘D: hide / restore all windows

    init() {
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        // C function pointer: must be non-capturing; context arrives via userData.
        InstallEventHandler(GetApplicationEventTarget(),
            { (_, event, userData) -> OSStatus in
                guard let userData = userData else { return noErr }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                var pressed = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                  EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &pressed)
                let id = pressed.id
                DispatchQueue.main.async {
                    if id == 2 { manager.onShowDesktop?() } else { manager.onTrigger?() }
                }
                return noErr
            },
            1, &eventType, selfPtr, &handlerRef)

        // Signature 'HAZE'; id 1 = dimming, id 2 = show desktop.
        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        for (id, key) in [(UInt32(1), kVK_ANSI_H), (UInt32(2), kVK_ANSI_D)] {
            var ref: EventHotKeyRef?
            RegisterEventHotKey(UInt32(key), modifiers,
                                EventHotKeyID(signature: OSType(0x48415A45), id: id),
                                GetApplicationEventTarget(), 0, &ref)
            hotKeyRefs.append(ref)
        }
    }

    deinit {
        hotKeyRefs.compactMap { $0 }.forEach { UnregisterEventHotKey($0) }
        if let ref = handlerRef { RemoveEventHandler(ref) }
    }
}
