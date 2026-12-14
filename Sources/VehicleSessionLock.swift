import AppKit
import Darwin

/// Native loginwindow lock request. Resolve at runtime because login.framework is private.
enum VehicleSessionLock {
    private static let framework = dlopen(
        "/System/Library/PrivateFrameworks/login.framework/Versions/A/login", RTLD_LAZY | RTLD_LOCAL)
    private static let function = framework.flatMap { dlsym($0, "SACLockScreenImmediate") }

    static var isSupported: Bool { function != nil }

    static func request() -> Bool {
        guard let function else { return false }
        typealias Lock = @convention(c) () -> OSStatus
        return unsafeBitCast(function, to: Lock.self)() == noErr
    }
}
