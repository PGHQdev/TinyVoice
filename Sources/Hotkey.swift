import AppKit

enum HoldKey: String, CaseIterable {
    case rightOption, rightCommand, fn

    var title: String {
        switch self {
        case .rightOption: "Right Option"
        case .rightCommand: "Right Command"
        case .fn: "Fn (Globe)"
        }
    }

    var keyCode: Int64 {
        switch self {
        case .rightOption: 61
        case .rightCommand: 54
        case .fn: 63
        }
    }

    /// Device-specific bits (IOLLEvent.h) tell the right key from the left one.
    var flag: UInt64 {
        switch self {
        case .rightOption: 0x40
        case .rightCommand: 0x10
        case .fn: CGEventFlags.maskSecondaryFn.rawValue
        }
    }

    static var current: HoldKey {
        get { UserDefaults.standard.string(forKey: "holdKey").flatMap(HoldKey.init) ?? .rightOption }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "holdKey") }
    }
}

/// Watches the keyboard through an event tap. Needs the Accessibility permission.
final class Hotkey {
    var key = HoldKey.current { didSet { HoldKey.current = key; detector.reset() } }
    var isActive: Bool { detector.isActive }
    private let onAction: (HoldDetector.Action) -> Void
    private var detector = HoldDetector()
    private var tap: CFMachPort?
    private var pastesLast = false

    private let onPasteLast: () -> Void

    init(onAction: @escaping (HoldDetector.Action) -> Void, onPasteLast: @escaping () -> Void) {
        self.onAction = onAction
        self.onPasteLast = onPasteLast
    }

    func install() -> Bool {
        let mask = CGEventMask(1 << CGEventType.flagsChanged.rawValue | 1 << CGEventType.keyDown.rawValue)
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
            action = event.flags.rawValue & key.flag != 0 ? detector.press(at: now) : detector.release(at: now)
        case .keyDown where code == 53:
            swallow = detector.isActive
            action = detector.escape()
        case .keyDown:
            action = detector.otherKey()
            let modifiers = event.flags.intersection([.maskControl, .maskCommand, .maskShift, .maskAlternate])
            let repeats = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if code == 9, repeats {
                swallow = pastesLast // also when Control goes up first: the repeats would be Command+V
            } else {
                pastesLast = code == 9 && modifiers == [.maskControl, .maskCommand] // Control+Command+V
                swallow = pastesLast
                if pastesLast { DispatchQueue.main.async(execute: onPasteLast) }
            }
        default: break
        }
        if action != .none { onAction(action) }
        return swallow
    }
}
