import ApplicationServices

@MainActor
enum SystemAccessibilityPermission {
    private static var requested = false

    /// Returns true when we handed the first request to macOS.
    @discardableResult
    static func requestNativePromptIfNeeded() -> Bool {
        guard !AXIsProcessTrusted(), !requested else { return false }
        requested = true
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        return true
    }
}
