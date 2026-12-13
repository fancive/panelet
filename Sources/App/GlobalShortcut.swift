import AppKit
import Carbon

/// Only the activation shortcut is registered globally. Single keys stay in the panel.
@MainActor final class GlobalShortcut: ObservableObject {
    @Published private(set) var registeredOK = false
    private var handler: EventHandlerRef?
    private var registered: EventHotKeyRef?
    private var current: Shortcut?
    private var identifier: UInt32 = 0
    private static var sequence: UInt32 = 0
    private static let signature: OSType = 0x504E4C54
    var onPress: (() -> Void)?

    func replace(_ shortcut: Shortcut) throws {
        guard current?.keyCode != shortcut.keyCode || current?.modifiers != shortcut.modifiers else { return }
        if handler == nil {
            var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                var pressed = EventHotKeyID()
                let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &pressed)
                guard status == noErr else { return OSStatus(eventNotHandledErr) }
                return MainActor.assumeIsolated {
                    let owner = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
                    guard pressed.signature == GlobalShortcut.signature, pressed.id == owner.identifier else {
                        return OSStatus(eventNotHandledErr)
                    }
                    owner.onPress?()
                    return noErr
                }
            }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else { throw Notice(localized("shortcut.listener")) }
        }

        var flags: UInt32 = 0
        for (modifier, value) in [(NSEvent.ModifierFlags.command, cmdKey), (.option, optionKey),
                                  (.shift, shiftKey), (.control, controlKey)] where shortcut.modifiers.contains(modifier) {
            flags |= UInt32(value)
        }
        Self.sequence &+= 1
        let next = EventHotKeyID(signature: Self.signature, id: Self.sequence)
        var candidate: EventHotKeyRef?
        let result = RegisterEventHotKey(UInt32(shortcut.keyCode), flags, next,
                                         GetApplicationEventTarget(), 0, &candidate)
        guard result == noErr, let candidate else {
            throw Notice(localized("shortcut.taken"))
        }
        if let registered { UnregisterEventHotKey(registered) }
        registered = candidate
        current = shortcut
        identifier = next.id
        registeredOK = true
    }

    func stop() {
        if let registered { UnregisterEventHotKey(registered) }
        if let handler { RemoveEventHandler(handler) }
        registered = nil
        handler = nil
        current = nil
        identifier = 0
        registeredOK = false
    }

    deinit {
        if let registered { UnregisterEventHotKey(registered) }
        if let handler { RemoveEventHandler(handler) }
    }
}
