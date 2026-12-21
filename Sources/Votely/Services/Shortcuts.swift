import Carbon
import Foundation

/// Register only our two key combinations. No keyboard monitoring or
/// Accessibility permission is needed.
@MainActor
final class Shortcuts {
    enum Key: UInt32, CaseIterable {
        case type = 1, voice = 2
        var code: UInt16 { UInt16(self == .type ? kVK_ANSI_N : kVK_ANSI_V) }
        var label: String { self == .type ? "⌃⌥N" : "⌃⌥V" }
    }
    private var handler: EventHandlerRef?
    private var bindings: [EventHotKeyRef] = []
    private static let signature: OSType = 0x566F746C // Votl
    var action: ((Key, Bool) -> Void)?

    func register() -> [String] {
        var events = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        ]
        let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, data in
            guard let event, let data else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard status == noErr, id.signature == 0x566F746C, let key = Key(rawValue: id.id) else {
                return OSStatus(eventNotHandledErr)
            }
            let down = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            let instance = Unmanaged<Shortcuts>.fromOpaque(data).takeUnretainedValue()
            MainActor.assumeIsolated { instance.action?(key, down) }
            return noErr
        }, events.count, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard result == noErr else { return Key.allCases.map(\.label) }
        var failed: [String] = []
        for key in Key.allCases {
            var reference: EventHotKeyRef?
            let identifier = EventHotKeyID(signature: Self.signature, id: key.rawValue)
            let result = RegisterEventHotKey(UInt32(key.code), UInt32(controlKey | optionKey), identifier,
                                              GetApplicationEventTarget(), 0, &reference)
            if result == noErr, let reference { bindings.append(reference) }
            else { failed.append(key.label) }
        }
        return failed
    }

    func unregister() {
        for binding in bindings { UnregisterEventHotKey(binding) }
        bindings.removeAll()
        if let handler { RemoveEventHandler(handler) }
        handler = nil
    }
}
