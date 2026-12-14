import AppKit
import ObjectiveC

/// CoreBrightness is private. Resolve methods and check their ABI before calling them.
final class VehicleKeyboardBacklight: VehicleBacklight {
    private typealias ReadFlag = @convention(c) (AnyObject, Selector, UInt64) -> Bool
    private typealias ReadLevel = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias WriteLevel = @convention(c) (AnyObject, Selector, Float, Int32, Bool, UInt64) -> Bool
    private typealias WriteFlag = @convention(c) (AnyObject, Selector, Bool, UInt64) -> Bool

    private static let framework = dlopen(
        "/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_LAZY | RTLD_LOCAL)
    private let client: NSObject
    private let keyboard: UInt64
    private let readAuto = NSSelectorFromString("isAutoBrightnessEnabledForKeyboard:")
    private let writeAuto = NSSelectorFromString("enableAutoBrightness:forKeyboard:")
    private let readLevel = NSSelectorFromString("brightnessForKeyboard:")
    private let setLevel = NSSelectorFromString("setBrightness:fadeSpeed:commit:forKeyboard:")

    init?() {
        guard Self.framework != nil,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        let client = type.init()
        let list = NSSelectorFromString("copyKeyboardBacklightIDs")
        let builtIn = NSSelectorFromString("isKeyboardBuiltIn:")
        let ambient = NSSelectorFromString("isAmbientFeatureAvailableOnKeyboard:")
        guard Self.method(client, list, types: ["@", "@", ":"]) != nil,
              let ids = client.perform(list)?.takeRetainedValue() as? [NSNumber],
              let builtInIMP = Self.method(client, builtIn, types: ["B", "@", ":", "Q"]),
              let ambientIMP = Self.method(client, ambient, types: ["B", "@", ":", "Q"]),
              let keyboard = ids.map(\.uint64Value).first(where: {
                  unsafeBitCast(builtInIMP, to: ReadFlag.self)(client, builtIn, $0)
                      && unsafeBitCast(ambientIMP, to: ReadFlag.self)(client, ambient, $0)
              }) else { return nil }
        self.client = client
        self.keyboard = keyboard
        guard Self.method(client, readAuto, types: ["B", "@", ":", "Q"]) != nil,
              Self.method(client, writeAuto, types: ["B", "@", ":", "B", "Q"]) != nil,
              Self.method(client, readLevel, types: ["f", "@", ":", "Q"]) != nil,
              Self.method(client, setLevel, types: ["B", "@", ":", "f", "i", "B", "Q"]) != nil else { return nil }
    }

    func setAutomatic(_ enabled: Bool) -> Bool {
        guard let implementation = Self.method(client, writeAuto, types: ["B", "@", ":", "B", "Q"]) else {
            return false
        }
        return unsafeBitCast(implementation, to: WriteFlag.self)(client, writeAuto, enabled, keyboard)
    }

    func read() -> VehicleLightReading? {
        guard let auto = Self.method(client, readAuto, types: ["B", "@", ":", "Q"]),
              let level = Self.method(client, readLevel, types: ["f", "@", ":", "Q"]) else { return nil }
        let value = unsafeBitCast(level, to: ReadLevel.self)(client, readLevel, keyboard)
        guard (0...1).contains(value) else { return nil }
        return VehicleLightReading(level: value, automatic: unsafeBitCast(auto, to: ReadFlag.self)(client, readAuto, keyboard))
    }

    func setTemporaryLevel(_ level: Float) -> Bool {
        guard let brightness = Self.method(client, setLevel, types: ["B", "@", ":", "f", "i", "B", "Q"]) else {
            return false
        }
        return unsafeBitCast(brightness, to: WriteLevel.self)(client, setLevel, level, 0, false, keyboard)
    }

    private static func method(_ object: NSObject, _ selector: Selector, types: [String]) -> IMP? {
        guard let method = class_getInstanceMethod(type(of: object), selector),
              Int(method_getNumberOfArguments(method)) == types.count - 1 else { return nil }
        for (index, expected) in types.enumerated() {
            guard let encoding = index == 0 ? method_copyReturnType(method)
                : method_copyArgumentType(method, UInt32(index - 1)) else { return nil }
            defer { free(encoding) }
            guard String(cString: encoding) == expected else { return nil }
        }
        return method_getImplementation(method)
    }
}
