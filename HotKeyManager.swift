import Foundation
import Carbon.HIToolbox

enum HotKeyModifier {
    static func flags(_ names: [String]) -> UInt32 {
        var result: UInt32 = 0
        for name in names {
            switch name.lowercased() {
            case "control", "ctrl": result |= UInt32(controlKey)
            case "option", "alt": result |= UInt32(optionKey)
            case "command", "cmd": result |= UInt32(cmdKey)
            case "shift": result |= UInt32(shiftKey)
            default: break
            }
        }
        return result
    }

    static func names(_ flags: UInt32) -> String {
        var parts: [String] = []
        if flags & UInt32(controlKey) != 0 { parts.append("Control") }
        if flags & UInt32(optionKey) != 0 { parts.append("Option") }
        if flags & UInt32(cmdKey) != 0 { parts.append("Command") }
        if flags & UInt32(shiftKey) != 0 { parts.append("Shift") }
        return parts.joined(separator: "+")
    }
}

final class HotKeyManager {
    private static let signature: OSType = 0x4D56534B

    private static let eventHandler: EventHandlerProcPtr = { _, event, userData in
        guard let event, let userData else { return noErr }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
            event,
            EventParamName(kEventParamDirectObject),
            EventParamType(typeEventHotKeyID),
            nil,
            MemoryLayout<EventHotKeyID>.size,
            nil,
            &hotKeyID
        )
        guard status == noErr else { return status }
        let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
        manager.handlers[hotKeyID.id]?()
        return noErr
    }

    private var handlers: [UInt32: () -> Void] = [:]
    private var hotKeyRefs: [EventHotKeyRef?] = []
    private var eventHandlerRef: EventHandlerRef?
    private var nextID: UInt32 = 1

    @discardableResult
    func register(keyCode: UInt32, modifiers: UInt32, handler: @escaping () -> Void) -> Bool {
        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        if eventHandlerRef == nil {
            let status = InstallEventHandler(
                GetApplicationEventTarget(),
                Self.eventHandler,
                1,
                &eventType,
                Unmanaged.passUnretained(self).toOpaque(),
                &eventHandlerRef
            )
            guard status == noErr else { return false }
        }

        let id = nextID
        nextID += 1
        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref
        )
        guard status == noErr else { return false }

        handlers[id] = handler
        hotKeyRefs.append(ref)
        return true
    }

    deinit {
        for ref in hotKeyRefs where ref != nil { UnregisterEventHotKey(ref!) }
        if let eventHandlerRef { RemoveEventHandler(eventHandlerRef) }
    }
}
