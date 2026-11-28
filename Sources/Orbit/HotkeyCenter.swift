import Carbon.HIToolbox

/// Thin wrapper over Carbon `RegisterEventHotKey`.
/// Delivers both press and release, which the hold-and-release mode needs.
/// All callbacks arrive on the main thread.
final class HotkeyCenter {
    static let shared = HotkeyCenter()

    private struct Entry {
        let ref: EventHotKeyRef
        let onPress: () -> Void
        let onRelease: (() -> Void)?
    }

    private var entries: [UInt32: Entry] = [:]
    private var nextID: UInt32 = 1
    private let signature: OSType = 0x4F52_4254 // 'ORBT'

    private init() {
        var specs = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hkID = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hkID)
            guard status == noErr else { return status }
            let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            HotkeyCenter.shared.dispatch(id: hkID.id, pressed: pressed)
            return noErr
        }, specs.count, &specs, nil, nil)
    }

    /// Returns an id (0 on failure).
    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32,
                  onPress: @escaping () -> Void, onRelease: (() -> Void)? = nil) -> UInt32 {
        let id = nextID
        nextID &+= 1
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: signature, id: id),
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return 0 }
        entries[id] = Entry(ref: ref, onPress: onPress, onRelease: onRelease)
        return id
    }

    func unregister(_ id: UInt32) {
        guard let entry = entries.removeValue(forKey: id) else { return }
        UnregisterEventHotKey(entry.ref)
    }

    private func dispatch(id: UInt32, pressed: Bool) {
        guard let entry = entries[id] else { return }
        if pressed { entry.onPress() } else { entry.onRelease?() }
    }
}
