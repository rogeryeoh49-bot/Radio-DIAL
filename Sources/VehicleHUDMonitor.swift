import AudioToolbox
import CoreAudio
import Darwin
import Foundation
import IOKit
import IOKit.ps

struct VehicleHUDMonitor {
    enum Fuel { case battery(Double, isCharging: Bool), acPower, unavailable }
    struct Output {
        var name: String?
        var volume: Double?
        var rate: Double?
        var muted: Bool?
    }

    static let macName: String = {
        var length = 0
        guard sysctlbyname("hw.model", nil, &length, nil, 0) == 0, length > 1 else { return "Mac" }
        var buffer = [CChar](repeating: 0, count: length)
        guard sysctlbyname("hw.model", &buffer, &length, nil, 0) == 0 else { return "Mac" }
        let model = String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
        switch model {
        case "Mac15,12", "Mac15,13": return "MacBook Air '24"
        case "Mac14,2": return "MacBook Air '22"
        case "Mac14,15": return "MacBook Air '23"
        case "Mac16,12", "Mac16,13": return "MacBook Air '25"
        default:
            if model.hasPrefix("MacBookAir") { return "MacBook Air" }
            if model.hasPrefix("MacBookPro") { return "MacBook Pro" }
            if model.hasPrefix("Macmini") { return "Mac mini" }
            return systemModelName() ?? "Mac"
        }
    }()

    private static func systemModelName() -> String? {
        let task = Process()
        let pipe = Pipe()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        task.arguments = ["SPHardwareDataType", "-detailLevel", "mini", "-json"]
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        guard (try? task.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus == 0,
              let report = (try? JSONSerialization.jsonObject(with: data)) as? [String: [[String: Any]]] else {
            return nil
        }
        return report["SPHardwareDataType"]?.first?["machine_name"] as? String
    }

    private var previousCPU: [UInt32]?
    private var smoothedCPU: Double?
    private var smoothedMemory: Double?

    mutating func resetCPUBaseline() { previousCPU = nil }

    mutating func cpu() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let port = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, port) }
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(port, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let ticks = [info.cpu_ticks.0, info.cpu_ticks.1, info.cpu_ticks.2, info.cpu_ticks.3]
        defer { previousCPU = ticks }
        guard let previousCPU else { return nil }
        let deltas = zip(ticks, previousCPU).map { Double($0 &- $1) }
        let total = deltas.reduce(0, +)
        guard total > 0 else { return smoothedCPU }
        let value = 100 * (1 - deltas[Int(CPU_STATE_IDLE)] / total)
        let smoothed = smoothedCPU.map { $0 + 0.25 * (value - $0) } ?? value
        smoothedCPU = smoothed
        return smoothed
    }

    mutating func memory() -> Double? {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let port = mach_host_self()
        defer { mach_port_deallocate(mach_task_self_, port) }
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(port, HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let used = Double(info.internal_page_count) + Double(info.wire_count)
            + Double(info.compressor_page_count) - Double(info.purgeable_count)
        let value = min(100, max(0, used * Double(vm_kernel_page_size) / Double(ProcessInfo.processInfo.physicalMemory) * 100))
        let smoothed = smoothedMemory.map { $0 + 0.25 * (value - $0) } ?? value
        smoothedMemory = smoothed
        return smoothed
    }

    static func graphicsLoad() -> Double? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iterator)
                == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var busiest: Double?
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            let stats = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString,
                                                        kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any]
            guard let value = stats?["Device Utilization %"] as? Double,
                  value.isFinite, (0...100).contains(value) else { continue }
            busiest = max(busiest ?? value, value)
        }
        return busiest
    }

    static func fuel() -> Fuel {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] else { return .unavailable }
        for source in sources {
            guard let info = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                  info[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            guard let current = info[kIOPSCurrentCapacityKey] as? Int,
                  let max = info[kIOPSMaxCapacityKey] as? Int, max > 0 else { return .unavailable }
            let percentage = min(100, Swift.max(0, Double(current) * 100 / Double(max)))
            return .battery(percentage, isCharging: info[kIOPSIsChargingKey] as? Bool == true)
        }
        return .acPower
    }

    static func defaultOutputDevice() -> AudioDeviceID {
        var device = AudioDeviceID(kAudioObjectUnknown)
        _ = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, into: &device)
        return device
    }

    struct OutputDevice: Equatable {
        let id: AudioDeviceID
        let name: String
        let transport: UInt32
        let source: UInt32
    }

    static func outputDevice(_ device: AudioDeviceID) -> OutputDevice? {
        guard device != kAudioObjectUnknown else { return nil }
        var name: Unmanaged<CFString>?
        guard read(device, kAudioObjectPropertyName, into: &name),
              let name = name?.takeRetainedValue() as String?, !name.isEmpty else { return nil }
        var transport: UInt32 = 0
        var source: UInt32 = 0
        _ = read(device, kAudioDevicePropertyTransportType, into: &transport)
        _ = read(device, kAudioDevicePropertyDataSource, scope: kAudioDevicePropertyScopeOutput, into: &source)
        return OutputDevice(id: device, name: name, transport: transport, source: source)
    }

    static func outputDevices() -> [OutputDevice] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = outputAddress(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr,
              size > 0, size % UInt32(MemoryLayout<AudioDeviceID>.stride) == 0 else { return [] }
        var devices = Array(repeating: AudioDeviceID(kAudioObjectUnknown),
                            count: Int(size) / MemoryLayout<AudioDeviceID>.stride)
        let result = devices.withUnsafeMutableBytes {
            AudioObjectGetPropertyData(system, &address, 0, nil, &size, $0.baseAddress!)
        }
        guard result == noErr else { return [] }
        return devices.prefix(Int(size) / MemoryLayout<AudioDeviceID>.stride).compactMap { device in
            var alive: UInt32 = 0
            var canDefault: UInt32 = 0
            var streams = outputAddress(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
            var streamBytes: UInt32 = 0
            guard read(device, kAudioDevicePropertyDeviceIsAlive, into: &alive), alive != 0,
                  read(device, kAudioDevicePropertyDeviceCanBeDefaultDevice,
                       scope: kAudioDevicePropertyScopeOutput, into: &canDefault), canDefault != 0,
                  AudioObjectGetPropertyDataSize(device, &streams, 0, nil, &streamBytes) == noErr,
                  streamBytes > 0 else { return nil }
            return outputDevice(device)
        }.sorted { $0.id < $1.id }
    }

    static func setDefaultOutputDevice(_ device: AudioDeviceID) -> Bool {
        var target = device
        var address = outputAddress(kAudioHardwarePropertyDefaultOutputDevice)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                          0, nil, UInt32(MemoryLayout<AudioDeviceID>.size), &target) == noErr
    }

    private static func outputAddress(_ selector: AudioObjectPropertySelector,
                                      scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    static func output(device: AudioDeviceID) -> Output {
        guard device != kAudioObjectUnknown else { return Output() }
        var name: Unmanaged<CFString>?
        let named = read(device, kAudioObjectPropertyName, into: &name)
        var rate = Float64.zero
        let hasRate = read(device, kAudioDevicePropertyNominalSampleRate, into: &rate) && rate.isFinite && rate > 0
        var volume = Float32.zero
        let scope = kAudioDevicePropertyScopeOutput
        var hasVolume = read(device, kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: scope, into: &volume)
            || read(device, kAudioDevicePropertyVolumeScalar, scope: scope, into: &volume)
        if !hasVolume {
            var left = Float32.zero
            var right = Float32.zero
            if read(device, kAudioDevicePropertyVolumeScalar, scope: scope, element: 1, into: &left),
               read(device, kAudioDevicePropertyVolumeScalar, scope: scope, element: 2, into: &right) {
                volume = (left + right) / 2
                hasVolume = true
            }
        }
        var mute: UInt32 = 0
        let hasMute = read(device, kAudioDevicePropertyMute, scope: scope, into: &mute)
        return Output(name: named ? name?.takeRetainedValue() as String? : nil,
                      volume: hasVolume && volume.isFinite ? min(100, max(0, Double(volume) * 100)) : nil,
                      rate: hasRate ? rate : nil, muted: hasMute ? mute != 0 : nil)
    }

    private static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain, into value: inout T) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
        var size = UInt32(MemoryLayout<T>.size)
        return withUnsafeMutableBytes(of: &value) {
            AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0.baseAddress!) == noErr
        }
    }
}
