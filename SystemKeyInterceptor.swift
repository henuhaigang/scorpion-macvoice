import Foundation
import CoreGraphics
import ApplicationServices
import IOKit.hid

enum KeyAction {
    case volumeUp
    case volumeDown
    case mute
}

final class SystemKeyInterceptor {
    private static let callback: CGEventTapCallBack = { _, type, event, userInfo in
        guard type == .keyDown, let userInfo else {
            return Unmanaged.passUnretained(event)
        }
        let interceptor = Unmanaged<SystemKeyInterceptor>.fromOpaque(userInfo).takeUnretainedValue()
        let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
        let fnPressed = event.flags.rawValue & 0x800000 != 0
        let action: KeyAction?
        switch keyCode {
        case 72, 111: action = .volumeUp
        case 73: action = .volumeDown
        case 74: action = .mute
        case 103: action = fnPressed ? .volumeUp : .volumeDown
        case 109: action = fnPressed ? .volumeDown : .mute
        case 101: action = fnPressed ? .mute : nil
        default: action = nil
        }
        if let action {
            interceptor.handler(action)
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    private static let hidCallback: @convention(c) (
        UnsafeMutableRawPointer?, Int32, UnsafeMutableRawPointer?, IOHIDValue
    ) -> Void = { context, result, _, value in
        guard result == kIOReturnSuccess, let context else { return }
        let element = IOHIDValueGetElement(value)
        guard IOHIDElementGetUsagePage(element) == 0x0C,
              IOHIDValueGetIntegerValue(value) != 0 else { return }
        let interceptor = Unmanaged<SystemKeyInterceptor>.fromOpaque(context).takeUnretainedValue()
        let action: KeyAction?
        switch IOHIDElementGetUsage(element) {
        case 0xE9: action = .volumeUp
        case 0xEA: action = .volumeDown
        case 0xE2: action = .mute
        default: action = nil
        }
        if let action { interceptor.handler(action) }
    }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var hidManager: IOHIDManager?
    private let handler: (KeyAction) -> Void

    init(handler: @escaping (KeyAction) -> Void) {
        self.handler = handler
    }

    @discardableResult
    func startHID() -> Bool {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matching = [kIOHIDDeviceUsagePageKey as String: 0x0C] as CFDictionary
        IOHIDManagerSetDeviceMatching(manager, matching)
        IOHIDManagerRegisterInputValueCallback(
            manager,
            Self.hidCallback,
            Unmanaged.passUnretained(self).toOpaque()
        )
        IOHIDManagerScheduleWithRunLoop(
            manager,
            CFRunLoopGetMain(),
            unsafeBitCast(CFRunLoopMode.defaultMode, to: CFString.self)
        )
        if IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeSeizeDevice)) != kIOReturnSuccess
            && IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone)) != kIOReturnSuccess {
            return false
        }
        hidManager = manager
        return true
    }

    @discardableResult
    func start() -> Bool {
        let mask: CGEventMask = 1 << CGEventType.keyDown.rawValue
        let userInfo = Unmanaged.passUnretained(self).toOpaque()
        guard let port = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: Self.callback,
            userInfo: userInfo
        ) else { return false }

        tap = port
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0)
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode) }
        CGEvent.tapEnable(tap: port, enable: true)
        return true
    }
}
