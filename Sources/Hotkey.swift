import AppKit

enum HoldKey: String, CaseIterable {
    case rightOption, rightCommand, rightControl, rightShift, fn, leftOption, leftControl
    case f13, f14, f15, f16, f17, f18, f19

    var title: String {
        switch self {
        case .rightOption: "Right Option"
        case .rightCommand: "Right Command"
        case .rightControl: "Right Control"
        case .rightShift: "Right Shift"
        case .fn: "Fn (Globe)"
        case .leftOption: "Left Option"
        case .leftControl: "Left Control"
        default: rawValue.uppercased()
        }
    }

    var keyCode: Int64 {
        switch self {
        case .rightOption: 61
        case .rightCommand: 54
        case .rightControl: 62
        case .rightShift: 60
        case .fn: 63
        case .leftOption: 58
        case .leftControl: 59
        case .f13: 105
        case .f14: 107
        case .f15: 113
        case .f16: 106
        case .f17: 64
        case .f18: 79
        case .f19: 80
        }
    }

    /// Device-specific bits (IOLLEvent.h) tell the right key from the left one. Nil: a normal key, with key-down events.
    var flag: UInt64? {
        switch self {
        case .rightOption: 0x40
        case .rightCommand: 0x10
        case .rightControl: 0x2000
        case .rightShift: 0x4
        case .fn: CGEventFlags.maskSecondaryFn.rawValue
        case .leftOption: 0x20
        case .leftControl: 0x1
        default: nil
        }
    }

    static var current: HoldKey {
        get { UserDefaults.standard.string(forKey: "holdKey").flatMap(HoldKey.init) ?? .rightOption }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "holdKey") }
    }
}

/// Watches the keyboard through an event tap. Needs the Accessibility permission.
final class Hotkey {
    /// Control+Command with a letter. The values are key codes.
    enum Shortcut: Int64 { case pasteLast = 9, correctLast = 14 } // V, E

    var key = HoldKey.current { didSet { HoldKey.current = key; detector.reset() } }
    var isActive: Bool { detector.isActive }
    private let onAction: (HoldDetector.Action) -> Void
    private var detector = HoldDetector()
    private var tap: CFMachPort?
    private var taken: Shortcut?

    private let onShortcut: (Shortcut) -> Void

    init(onAction: @escaping (HoldDetector.Action) -> Void, onShortcut: @escaping (Shortcut) -> Void) {
        self.onAction = onAction
        self.onShortcut = onShortcut
    }

    func install() -> Bool {
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue | 1 << CGEventType.keyDown.rawValue | 1 << CGEventType.keyUp.rawValue)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
            callback: { _, type, event, user in
                let swallow = Unmanaged<Hotkey>.fromOpaque(user!).takeUnretainedValue().handle(type, event)
                return swallow ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        if let old = self.tap { CFMachPortInvalidate(old) }
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        return true
    }

    func reset() { detector.reset() }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        let now = ProcessInfo.processInfo.systemUptime
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        var action = HoldDetector.Action.none
        var swallow = false
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // A release can be lost while the tap is off, so do not leave the microphone on.
            action = detector.escape()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        case .flagsChanged where code == key.keyCode:
            guard let flag = key.flag else { break }
            action = event.flags.rawValue & flag != 0 ? detector.press(at: now) : detector.release(at: now)
        case .keyDown where key.flag == nil && code == key.keyCode:
            swallow = true
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 { action = detector.press(at: now) }
        case .keyUp:
            swallow = key.flag == nil && code == key.keyCode
            if swallow { action = detector.release(at: now) }
        case .keyDown where code == 53:
            swallow = detector.isActive
            action = detector.escape()
        case .keyDown:
            action = detector.otherKey()
            let modifiers = event.flags.intersection([.maskControl, .maskCommand, .maskShift, .maskAlternate])
            if event.getIntegerValueField(.keyboardEventAutorepeat) != 0 {
                swallow = taken?.rawValue == code // also when Control goes up first: the repeats would be Command+V
            } else {
                taken = modifiers == [.maskControl, .maskCommand] ? Shortcut(rawValue: code) : nil
                swallow = taken != nil
                if let taken { DispatchQueue.main.async { [self] in onShortcut(taken) } }
            }
        default: break
        }
        if action != .none { onAction(action) }
        return swallow
    }
}
