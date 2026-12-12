import AppKit
import ApplicationServices
import IOKit.hidsystem
import OSLog

@MainActor
final class VIOptionVolumeTap {
    enum Failure: Equatable {
        case permission, creation, disabled

        var message: String {
            switch self {
            case .permission: "Allow Radio Dial in Accessibility to handle Option + volume and Option + Space in VI Radio."
            case .creation: "macOS did not create the VI Radio keyboard event tap."
            case .disabled: "macOS disabled the VI Radio keyboard event tap."
            }
        }
    }

    private let logger = Logger(subsystem: "org.radiodial.macos", category: "VIOptionVolumeTap")
    private var tap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var mediaSource: CGEventSource?
    private var onVolumeKey: (() -> Void)?
    private var consumesOptionSpace: (() -> Bool)?
    private var optionSpacePressed = false
    private var didRequestPermission = false
    private var onFailure: ((Failure) -> Void)?
    private static let mediaType = CGEventType(rawValue: 14)!
    private static let modifiers: CGEventFlags = [.maskAlternate, .maskControl, .maskCommand, .maskShift]

    func requestPermissionIfNeeded() {
        guard !didRequestPermission, !AXIsProcessTrusted() || !CGPreflightPostEventAccess() else { return }
        guard NSApp.mainWindow != nil || NSApp.keyWindow != nil else { return }
        didRequestPermission = true
        if !AXIsProcessTrusted() {
            SystemAccessibilityPermission.requestNativePromptIfNeeded()
        } else {
            _ = CGRequestPostEventAccess()
        }
    }

    func start(consumesOptionSpace: @escaping () -> Bool, onVolumeKey: @escaping () -> Void,
               onFailure: @escaping (Failure) -> Void) {
        guard tap == nil else { return }
        let trusted = AXIsProcessTrusted()
        let canPost = CGPreflightPostEventAccess()
        guard trusted, canPost else {
            logger.notice("Permission unavailable: AX trusted=\(trusted), event posting=\(canPost)")
            onFailure(.permission)
            return
        }
        guard let mediaSource = CGEventSource(stateID: .privateState),
              let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                  eventsOfInterest: (CGEventMask(1) << Self.mediaType.rawValue)
                    | (CGEventMask(1) << CGEventType.keyDown.rawValue)
                    | (CGEventMask(1) << CGEventType.keyUp.rawValue),
                  callback: { proxy, type, event, context in
                      guard let context else { return Unmanaged.passUnretained(event) }
                      return MainActor.assumeIsolated {
                          Unmanaged<VIOptionVolumeTap>.fromOpaque(context).takeUnretainedValue()
                              .receive(proxy: proxy, type: type, event: event)
                      }
                  }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            logger.error("CGEvent.tapCreate returned nil for session event type 14")
            onFailure(.creation)
            return
        }
        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            CFMachPortInvalidate(tap)
            logger.error("Failed to create a run-loop source for the session event tap")
            onFailure(.creation)
            return
        }
        self.tap = tap
        self.mediaSource = mediaSource
        self.runLoopSource = source
        self.consumesOptionSpace = consumesOptionSpace
        self.onVolumeKey = onVolumeKey
        self.onFailure = onFailure
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        if !CGEvent.tapIsEnabled(tap: tap) {
            stop()
            logger.error("The newly created session event tap is disabled")
            onFailure(.disabled)
        }
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        runLoopSource = nil
        mediaSource = nil
        consumesOptionSpace = nil
        onVolumeKey = nil
        optionSpacePressed = false
        onFailure = nil
    }

    private func receive(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            recover(reason: type)
            return Unmanaged.passUnretained(event)
        }
        if (type == .keyDown || type == .keyUp), event.getIntegerValueField(.keyboardEventKeycode) == 49 {
            if type == .keyUp, optionSpacePressed {
                optionSpacePressed = false
                return nil
            }
            if type == .keyDown, event.flags.intersection(Self.modifiers) == .maskAlternate {
                if optionSpacePressed { return nil }
                if consumesOptionSpace?() == true {
                    optionSpacePressed = true
                    return nil
                }
            }
        }
        guard type == Self.mediaType,
              let original = NSEvent(cgEvent: event), original.subtype.rawValue == 8 else {
            return Unmanaged.passUnretained(event)
        }
        let key = Int32((original.data1 >> 16) & 0xFFFF)
        let state = (original.data1 >> 8) & 0xFF
        if state == 0x0A, key == NX_KEYTYPE_SOUND_UP || key == NX_KEYTYPE_SOUND_DOWN {
            let callback = onVolumeKey
            DispatchQueue.main.async { callback?() }
        }
        guard event.flags.intersection(Self.modifiers) == .maskAlternate,
              [NX_KEYTYPE_SOUND_UP, NX_KEYTYPE_SOUND_DOWN, NX_KEYTYPE_MUTE].contains(key),
              state == 0x0A || state == 0x0B,
              let mediaSource,
              let replacement = NSEvent.otherEvent(with: .systemDefined, location: original.locationInWindow,
                  modifierFlags: [], timestamp: original.timestamp, windowNumber: 0, context: nil,
                  subtype: 8, data1: original.data1, data2: original.data2)?.cgEvent else {
            return Unmanaged.passUnretained(event)
        }

        // Preserve the original press, release and repeat payload. Post downstream of this tap.
        replacement.setSource(mediaSource)
        replacement.flags = []
        replacement.tapPostEvent(proxy)
        return nil
    }

    private func recover(reason: CGEventType) {
        guard let tap else { return }
        logger.notice("Volume tap disabled by macOS (event type \(reason.rawValue))")
        if AXIsProcessTrusted(), CGPreflightPostEventAccess(), CFMachPortIsValid(tap) {
            CGEvent.tapEnable(tap: tap, enable: true)
            if CGEvent.tapIsEnabled(tap: tap) { return }
        }
        let report = onFailure
        stop()
        report?(.disabled)
    }
}
