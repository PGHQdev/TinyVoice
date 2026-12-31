import AppKit

/// Finds out if the front app has a text field ready.
enum Focus {
    /// Roles that never take text. Other roles stay unknown, because many apps describe their editors badly.
    private static let noText: Set<String> = [
        "AXList", "AXOutline", "AXBrowser", "AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXSlider", "AXImage",
    ]

    /// True only if the text has nowhere to go.
    static func hasNoTextField() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, app != .current else { return false }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.2) // a busy app must not hold up the paste
        var focused: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, kAXFocusedUIElementAttribute as CFString, &focused)
        let isFinder = app.bundleIdentifier == "com.apple.finder"
        guard result == .success, let focused else { return isFinder && result == .noValue }
        AXUIElementSetMessagingTimeout(focused as! AXUIElement, 0.2) // the limit holds for one element only
        var role: CFTypeRef?
        AXUIElementCopyAttributeValue(focused as! AXUIElement, kAXRoleAttribute as CFString, &role)
        guard let role = role as? String else { return false }
        return noText.contains(role) || (isFinder && !["AXTextField", "AXTextArea", "AXComboBox"].contains(role))
    }
}
