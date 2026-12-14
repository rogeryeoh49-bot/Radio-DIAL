import Foundation
import ObjectiveC

/// Uses CoreBrightness's native manual Night Shift switch.
struct VehicleNightShift {
    private typealias ReadStatus = @convention(c) (AnyObject, Selector, UnsafeMutableRawPointer) -> Bool
    private typealias WriteActive = @convention(c) (AnyObject, Selector, Bool) -> Bool
    private static let framework = dlopen(
        "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY | RTLD_LOCAL)
    private static let statusSelector = NSSelectorFromString("getBlueLightStatus:")
    private static let enabledSelector = NSSelectorFromString("setEnabled:")
    private static let activeSelector = NSSelectorFromString("setActive:")
    private let client: NSObject
    private let readStatus: ReadStatus
    private let writeEnabled: WriteActive
    private let writeActive: WriteActive

    init?() {
        guard Self.framework != nil,
              let type = NSClassFromString("CBBlueLightClient") as? NSObject.Type,
              let status = Self.implementation(type, Self.statusSelector, argument: "^{?=BBBi{?={?=ii}{?=ii}}QB}"),
              let enabled = Self.implementation(type, Self.enabledSelector, argument: "B"),
              let active = Self.implementation(type, Self.activeSelector, argument: "B") else { return nil }
        client = type.init()
        readStatus = unsafeBitCast(status, to: ReadStatus.self)
        writeEnabled = unsafeBitCast(enabled, to: WriteActive.self)
        writeActive = unsafeBitCast(active, to: WriteActive.self)
    }

    func isActive() -> Bool? { status()?.active }

    private func status() -> (active: Bool, enabled: Bool)? {
        // StatusData contains three BOOLs, a mode, two hour/minute pairs,
        // a UInt64 and an availability BOOL, in that order.
        withUnsafeTemporaryAllocation(of: UInt64.self, capacity: 5) { buffer -> (Bool, Bool)? in
            buffer.initialize(repeating: 0)
            let bytes = UnsafeMutableRawBufferPointer(buffer)
            guard let address = bytes.baseAddress,
                  readStatus(client, Self.statusSelector, address),
                  bytes[32] == 1, bytes[0] <= 1, bytes[1] <= 1 else { return nil }
            return (bytes[0] == 1, bytes[1] == 1)
        }
    }

    func setActive(_ active: Bool) -> Bool {
        guard let previous = status(),
              writeEnabled(client, Self.enabledSelector, active) else { return false }
        if isActive() == active || writeActive(client, Self.activeSelector, active) { return true }
        _ = writeEnabled(client, Self.enabledSelector, previous.enabled)
        return false
    }

    private static func implementation(_ type: NSObject.Type, _ selector: Selector, argument: String) -> IMP? {
        guard let method = class_getInstanceMethod(type, selector),
              method_getNumberOfArguments(method) == 3 else { return nil }
        let result = method_copyReturnType(method)
        defer { free(result) }
        guard String(cString: result) == "B", let parameter = method_copyArgumentType(method, 2) else { return nil }
        defer { free(parameter) }
        guard String(cString: parameter) == argument else { return nil }
        return method_getImplementation(method)
    }
}
