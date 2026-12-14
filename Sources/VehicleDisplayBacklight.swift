import CoreGraphics
import Darwin

/// DisplayServices is private, including its ambient-light compensation API.
struct VehicleLightReading {
    let level: Float
    let automatic: Bool

    func matches(level target: Float) -> Bool { abs(level - target) <= 0.01 }
}

protocol VehicleBacklight {
    func read() -> VehicleLightReading?
    func setTemporaryLevel(_ level: Float) -> Bool
}

struct VehicleDisplayBacklight: VehicleBacklight {

    private typealias Check = @convention(c) (CGDirectDisplayID) -> Bool
    private typealias ReadLevel = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias ReadAutomatic = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Bool>) -> Int32
    private typealias WriteLevel = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let framework = dlopen(
        "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY | RTLD_LOCAL)

    private let canChange: Check
    private let hasAmbient: Check
    private let getLevel: ReadLevel
    private let getAutomatic: ReadAutomatic
    private let setLevel: WriteLevel

    init?() {
        guard let module = Self.framework,
              let canChange = dlsym(module, "DisplayServicesCanChangeBrightness"),
              let hasAmbient = dlsym(module, "DisplayServicesHasAmbientLightCompensation"),
              let getLevel = dlsym(module, "DisplayServicesGetBrightness"),
              let getAutomatic = dlsym(module, "DisplayServicesAmbientLightCompensationEnabled"),
              let setLevel = dlsym(module, "DisplayServicesSetBrightness") else { return nil }
        self.canChange = unsafeBitCast(canChange, to: Check.self)
        self.hasAmbient = unsafeBitCast(hasAmbient, to: Check.self)
        self.getLevel = unsafeBitCast(getLevel, to: ReadLevel.self)
        self.getAutomatic = unsafeBitCast(getAutomatic, to: ReadAutomatic.self)
        self.setLevel = unsafeBitCast(setLevel, to: WriteLevel.self)
    }

    func read() -> VehicleLightReading? {
        guard let display = builtInDisplay() else { return nil }
        return read(display)
    }

    func setTemporaryLevel(_ level: Float) -> Bool {
        guard let display = builtInDisplay() else { return false }
        return setLevel(display, level) == 0
    }

    private func read(_ display: CGDirectDisplayID) -> VehicleLightReading? {
        var level: Float = 0
        var automatic = false
        guard getLevel(display, &level) == 0, (0...1).contains(level),
              getAutomatic(display, &automatic) == 0 else { return nil }
        return VehicleLightReading(level: level, automatic: automatic)
    }

    private func builtInDisplay() -> CGDirectDisplayID? {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return nil }
        var displays = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &displays, &count) == .success else { return nil }
        return displays.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 && canChange($0) && hasAmbient($0) }
    }
}
