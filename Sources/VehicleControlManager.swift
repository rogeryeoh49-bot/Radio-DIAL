import AppKit
import CoreAudio
import IOKit.pwr_mgt
import SwiftUI

enum VehicleControl: Int, CaseIterable {
    case headlights, nightShift, interiorLights, caffeine, vehicleLock, audioOutput

    var title: String {
        switch self {
        case .headlights: "HEADLIGHTS"
        case .nightShift: "NIGHT SHIFT"
        case .interiorLights: "INTERIOR LIGHTS"
        case .caffeine: "CAFFEINE"
        case .vehicleLock: "VEHICLE LOCK"
        case .audioOutput: "AUDIO OUTPUT"
        }
    }

    func symbols(for state: VehicleControlState) -> [String] {
        return switch self {
        case .headlights:
            switch state {
            case .automatic: ["automatic.headlight.low.beam.fill", "headlight.low.beam.fill", "sun.min.fill"]
            case .max: ["headlight.high.beam.fill", "sun.max.fill"]
            default: ["headlight.low.beam.fill", "sun.min.fill"]
            }
        case .nightShift:
            state == .on ? ["sun.horizon.fill", "sun.max.fill"] : ["sun.horizon", "sun.max"]
        case .interiorLights: state == .off ? ["lightbulb.slash.fill", "lightbulb.fill"] : ["lightbulb.fill"]
        case .caffeine: state == .on ? ["cup.and.saucer.fill", "cup.and.saucer"] : ["cup.and.saucer"]
        case .vehicleLock: state == .locked ? ["lock.fill"] : ["lock.open.fill", "lock.fill"]
        case .audioOutput:
            if case .output(let device) = state { device.vehicleSymbols }
            else { ["speaker.wave.2.fill"] }
        }
    }
}

enum VehicleControlState: Equatable {
    case automatic, max, off, manual, on, unlocked, locked, unavailable, error
    case output(VehicleHUDMonitor.OutputDevice)

    var title: String {
        switch self {
        case .automatic: "AUTOMATIC"
        case .max: "MAX"
        case .off: "OFF"
        case .manual: "MANUAL"
        case .on: "ON"
        case .unlocked: "UNLOCKED"
        case .locked: "LOCKED"
        case .unavailable: "UNAVAILABLE"
        case .error: "ERROR"
        case .output(let device): device.name.uppercased()
        }
    }

    var color: Color {
        switch self {
        case .automatic: Color(rgb: 0xE4DB73)
        case .max, .on, .locked: Color(rgb: 0xB8DB91)
        case .output: Color(rgb: 0xEEEEEE)
        case .error: Color(rgb: 0xEF8585)
        case .unavailable: Color(rgb: 0xB4B4BD).opacity(0.48)
        default: Color(rgb: 0xB4B4BD)
        }
    }
}

private extension VehicleHUDMonitor.OutputDevice {
    var vehicleSymbols: [String] {
        let name = name.lowercased()
        // Built-in headphone jack can share the same HAL device as the speakers.
        if source == 0x6864706E || name.contains("headphone") { return ["headphones", "speaker.wave.2.fill"] }
        if transport == kAudioDeviceTransportTypeBuiltIn, name.contains("macbook") {
            return ["laptopcomputer", "speaker.wave.2.fill"]
        }
        if name.contains("airpods max") { return ["airpodsmax", "headphones", "speaker.wave.2.fill"] }
        if name.contains("airpods pro") { return ["airpodspro", "headphones", "speaker.wave.2.fill"] }
        if name.contains("airpods") { return ["airpods", "headphones", "speaker.wave.2.fill"] }
        if transport == kAudioDeviceTransportTypeBluetooth || transport == kAudioDeviceTransportTypeBluetoothLE {
            return [name.contains("speaker") ? "speaker.wave.2.fill" : "headphones", "speaker.wave.2.fill"]
        }
        return ["speaker.wave.2.fill"]
    }
}

@MainActor
final class VehicleControlManager: ObservableObject {
    @Published private(set) var states: [VehicleControl: VehicleControlState] = [.caffeine: .off]
    @Published private(set) var pending: VehicleControl?
    @Published private(set) var error: VehicleControl?
    private let hardware = VehicleControlHardware()
    private var assertion: IOPMAssertionID = 0
    private var errorTask: Task<Void, Never>?
    private var revision = 0
    private var refreshing = false
    private var audioRefreshing = false
    private var audioRefreshRequested = false

    func refresh() async {
        guard pending == nil, !refreshing else { return }
        refreshing = true
        let revision = revision
        let readings = await hardware.readings()
        refreshing = false
        guard !Task.isCancelled, revision == self.revision else { return }
        apply(readings)
    }

    func observe() async {
        defer {
            Task { await hardware.releaseLightingOverrides(leavingVehicle: true) }
        }
        refreshAudio()
        while !Task.isCancelled {
            await refresh()
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
        }
    }

    func releaseLightingOverrides() async {
        await hardware.releaseLightingOverrides()
    }

    func refreshAudio() {
        audioRefreshRequested = true
        guard !audioRefreshing else { return }
        audioRefreshing = true
        Task {
            while audioRefreshRequested {
                audioRefreshRequested = false
                let revision = revision
                let state = await hardware.audioState()
                if pending != .audioOutput, revision == self.revision { states[.audioOutput] = state }
            }
            audioRefreshing = false
        }
    }

    func trigger(_ control: VehicleControl) {
        guard pending == nil else { return }
        errorTask?.cancel()
        error = nil
        revision += 1
        pending = control
        Task {
            let success: Bool
            if control == .caffeine {
                success = toggleCaffeine()
            } else {
                success = await hardware.trigger(control)
            }
            apply(await hardware.readings())
            if control == .audioOutput { states[.audioOutput] = await hardware.audioState() }
            pending = nil
            if !success, states[control] != nil, states[control] != .unavailable {
                error = control
                errorTask = Task {
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                    error = nil
                }
            }
        }
    }

    func releaseCaffeine() {
        guard assertion != 0, IOPMAssertionRelease(assertion) == kIOReturnSuccess else { return }
        assertion = 0
        states[.caffeine] = .off
    }

    private func toggleCaffeine() -> Bool {
        if assertion != 0 {
            releaseCaffeine()
            return assertion == 0
        }
        var id: IOPMAssertionID = 0
        guard IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                                           IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                           "Radio-DIAL Caffeine" as CFString, &id) == kIOReturnSuccess,
              id != 0 else { return false }
        assertion = id
        states[.caffeine] = .on
        return true
    }

    private func apply(_ readings: [VehicleControl: VehicleControlState]) {
        for (control, state) in readings where states[control] != state { states[control] = state }
    }
}

private actor VehicleControlHardware {
    private lazy var keyboard = VehicleKeyboardBacklight()
    private lazy var display = VehicleDisplayBacklight()
    private lazy var nightShift = VehicleNightShift()
    private struct LightOverride {
        let previous: VehicleLightReading
        let level: Float
    }
    private var lightOverrides: [VehicleControl: LightOverride] = [:]
    private var keyboardOverride: LightOverride?
    private var verifyingKeyboard = false
    func readings() -> [VehicleControl: VehicleControlState] {
        [
            .headlights: lightState(.headlights),
            .nightShift: nightShiftState(),
            .interiorLights: keyboardState(),
            .vehicleLock: lockState()
        ]
    }

    func audioState() -> VehicleControlState {
        guard let device = VehicleHUDMonitor.outputDevice(VehicleHUDMonitor.defaultOutputDevice()) else {
            return .unavailable
        }
        return .output(device)
    }

    func trigger(_ control: VehicleControl) async -> Bool {
        switch control {
        case .headlights: return await changeLight(control)
        case .interiorLights: return await changeKeyboardLight()
        case .nightShift: return await changeNightShift()
        case .vehicleLock: return await lockScreen()
        case .audioOutput: return await cycleAudioOutput()
        case .caffeine: return false
        }
    }

    private func nightShiftState() -> VehicleControlState {
        guard let active = nightShift?.isActive() else { return .unavailable }
        return active ? .on : .off
    }

    private func changeNightShift() async -> Bool {
        guard let nightShift, let active = nightShift.isActive(),
              nightShift.setActive(!active) else { return false }
        return await confirm { nightShift.isActive() == !active }
    }

    func releaseLightingOverrides(leavingVehicle: Bool = false) {
        if !leavingVehicle { releaseKeyboardOverride() }
        for control in Array(lightOverrides.keys) {
            if leavingVehicle, control == .headlights, lightOverrides[control]?.level == 1 { continue }
            guard let device = backlight(control), let reading = device.read() else {
                lightOverrides[control] = nil
                continue
            }
            _ = releaseLight(control, device: device, reading: reading)
        }
    }

    private func backlight(_ control: VehicleControl) -> (any VehicleBacklight)? {
        switch control {
        case .headlights: display
        default: nil
        }
    }

    private func keyboardState() -> VehicleControlState {
        guard let reading = keyboard?.read() else { return .unavailable }
        if reading.automatic { return .automatic }
        if reading.matches(level: 0) { return .off }
        return reading.matches(level: 1) ? .max : .manual
    }

    private func changeKeyboardLight() async -> Bool {
        guard let keyboard, let current = keyboard.read() else { return false }
        if !current.automatic, !current.matches(level: 0) {
            guard keyboard.setAutomatic(true),
                  await confirm({ keyboard.read()?.automatic == true }) else { return false }
            keyboardOverride = nil
            return true
        }

        let level: Float = current.automatic ? 0 : 1
        let previous = ownedKeyboardOverride(current)?.previous ?? current
        if current.automatic, !keyboard.setAutomatic(false) { return false }
        keyboardOverride = LightOverride(previous: previous, level: level)
        verifyingKeyboard = true
        defer { verifyingKeyboard = false }
        if keyboard.setTemporaryLevel(level),
           await confirm({
               guard let reading = keyboard.read() else { return false }
               return !reading.automatic && reading.matches(level: level)
           }) { return keyboardOverride != nil }
        releaseKeyboardOverride()
        return false
    }

    private func ownedKeyboardOverride(_ reading: VehicleLightReading) -> LightOverride? {
        guard let override = keyboardOverride else { return nil }
        guard !reading.automatic, verifyingKeyboard || reading.matches(level: override.level) else {
            keyboardOverride = nil
            return nil
        }
        return override
    }

    private func releaseKeyboardOverride() {
        guard let keyboard, let reading = keyboard.read(), let override = ownedKeyboardOverride(reading) else { return }
        if override.previous.automatic {
            guard keyboard.setAutomatic(true) else { return }
        } else if !reading.matches(level: override.previous.level) {
            guard keyboard.setTemporaryLevel(override.previous.level) else { return }
        }
        keyboardOverride = nil
    }

    private func lightState(_ control: VehicleControl) -> VehicleControlState {
        guard let reading = backlight(control)?.read() else { return .unavailable }
        if let override = ownedOverride(control, reading: reading) {
            return override.level == 0 ? .off : .max
        }
        if reading.automatic { return .automatic }
        if reading.matches(level: 0) { return .off }
        return .manual
    }

    private func ownedOverride(_ control: VehicleControl, reading: VehicleLightReading) -> LightOverride? {
        guard let override = lightOverrides[control] else { return nil }
        guard reading.automatic == override.previous.automatic, reading.matches(level: override.level) else {
            // The native automatic adjustment or a user action already took over.
            lightOverrides[control] = nil
            return nil
        }
        return override
    }

    private func releaseLight(_ control: VehicleControl, device: any VehicleBacklight,
                              reading: VehicleLightReading) -> Bool {
        guard let override = ownedOverride(control, reading: reading) else { return true }
        if !reading.matches(level: override.previous.level),
           !device.setTemporaryLevel(override.previous.level) { return false }
        lightOverrides[control] = nil
        return true
    }

    private func changeLight(_ control: VehicleControl) async -> Bool {
        guard let device = backlight(control), let current = device.read() else { return false }
        let override = ownedOverride(control, reading: current)
        if override != nil {
            return releaseLight(control, device: device, reading: current)
        }
        let level: Float = 1
        guard device.setTemporaryLevel(level) else { return false }
        lightOverrides[control] = LightOverride(previous: current, level: level)
        return await confirm {
            guard let reading = device.read() else { return false }
            return reading.automatic == current.automatic && reading.matches(level: level)
        }
    }

    private func lockState() -> VehicleControlState {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return .unavailable }
        if session["CGSSessionScreenIsLocked"] as? Bool == true { return .locked }
        guard session[kCGSessionOnConsoleKey as String] as? Bool == true,
              session[kCGSessionLoginDoneKey as String] as? Bool == true else { return .unavailable }
        return VehicleSessionLock.isSupported ? .unlocked : .unavailable
    }

    private func lockScreen() async -> Bool {
        switch lockState() {
        case .locked: return true
        case .unlocked: break
        default: return false
        }
        guard VehicleSessionLock.request() else { return false }
        return await confirm { self.lockState() == .locked }
    }

    private func cycleAudioOutput() async -> Bool {
        let devices = VehicleHUDMonitor.outputDevices()
        guard devices.count > 1 else { return true }
        let current = VehicleHUDMonitor.defaultOutputDevice()
        let next = devices.firstIndex(where: { $0.id == current }).map { ($0 + 1) % devices.count } ?? 0
        let target = devices[next].id
        guard VehicleHUDMonitor.setDefaultOutputDevice(target) else { return false }
        return await confirm { VehicleHUDMonitor.defaultOutputDevice() == target }
    }

    private func confirm(_ matches: () -> Bool) async -> Bool {
        for _ in 0..<12 {
            if matches() { return true }
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return false }
        }
        return matches()
    }
}
