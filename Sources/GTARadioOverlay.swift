import AppKit
import Carbon
import Combine
import SwiftUI


enum VIKeyTarget { case previous, next, hud }

private final class VIRadioPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func resignKey() {
        super.resignKey()
        VIRadioController.shared.clearKeyFeedback()
    }
}

private enum VIRadioGuideStep: Int, CaseIterable {
    case browse = 1, confirm, vehicle, controls, onDemand, schedule, hud, close

    var copy: (title: String, instruction: String) {
        if InterfaceLanguage.isChinese {
            switch self {
            case .browse: return ("浏览电台", "按 ← 或 →、左右滑动，或点亮起的箭头。")
            case .confirm: return ("选择电台", "按空格或回车，也可以直接点选电台。")
            case .vehicle: return ("找到载具控制", "按 ↑ 或点击左上角的「载具」，查看系统控制项。")
            case .controls: return ("浏览载具功能", "按 ← 或 → 查看亮度、夜览等功能。平时按空格即可操作，练习中不会更改设置。")
            case .onDemand: return ("切到点播", "从载具页再按一次 ↑，或点击左上角的「点播」。")
            case .schedule: return ("打开节目表", "点左下角的「节目表」查看曲目。平时点选曲目就能跳到对应时间。")
            case .hud: return ("切换右下角的 HUD", "按 W 或点右下角的分页圆点，切换设备信息、运行状态和声音系统。")
            case .close: return ("关闭 VI Radio", "点击「关闭」完成练习。平时这样也会暂停播放。")
            }
        }
        switch self {
        case .browse: return ("Browse stations", "Press ← or →, swipe sideways, or click a highlighted arrow.")
        case .confirm: return ("Confirm a station", "Press Space or Return, or click the station you want to play.")
        case .vehicle: return ("Find Vehicle", "Press ↑ or click Vehicle at the top left to find system controls.")
        case .controls: return ("Explore vehicle controls", "Press ← or → to browse controls like brightness and Night Shift. Space activates a control outside practice.")
        case .onDemand: return ("Find On Demand", "From Vehicle, press ↑ again or click On Demand at the top left.")
        case .schedule: return ("Open the schedule", "Click On-Air Schedule at the bottom left. Outside practice, choosing a track jumps to its start.")
        case .hud: return ("Switch HUD pages", "Press W or click the dots at the bottom right to browse device information, diagnostics and sound.")
        case .close: return ("Close VI Radio", "Click Turn Off. In normal use, this also pauses playback.")
        }
    }
}

@MainActor final class VIRadioController: ObservableObject {
    static let shared = VIRadioController()
    @Published private(set) var stations: [Source] = []
    @Published private(set) var navigation = VIRadioNavigation()
    @Published private(set) var hudPosition = 0
    let vehicleControls = VehicleControlManager()
    @Published fileprivate private(set) var feedbackKeys: [UInt16: VIKeyTarget] = [:]
    @Published fileprivate private(set) var stopFeedback = false
    private var stopFeedbackTask: Task<Void, Never>?

    fileprivate func clearKeyFeedback() {
        feedbackKeys.removeAll()
        stopFeedbackTask?.cancel()
        stopFeedback = false
    }

    func flashStopFeedback() {
        guard visible else { return }
        stopFeedbackTask?.cancel()
        stopFeedback = true
        stopFeedbackTask = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            self?.stopFeedback = false
        }
    }

    private func showKeyFeedback(_ target: VIKeyTarget, for event: NSEvent) {
        if !event.isARepeat { feedbackKeys[event.keyCode] = target }
    }

    fileprivate static let hudPageKey = UInt16(kVK_ANSI_W)
    fileprivate static let categoryTransitionDuration: TimeInterval = 0.16

    private var isAudioOutputSelected: Bool {
        guard category == .vehicle,
              let index = navigation[.vehicle].index(count: VehicleControl.allCases.count) else { return false }
        return VehicleControl.allCases[index] == .audioOutput
    }

    fileprivate var displayedHUDPosition: Int {
        isAudioOutputSelected ? hudPosition(for: 2) : hudPosition
    }

    func advanceHUD() {
        guard !isAudioOutputSelected else { return }
        hudPosition += 1
        if guideStep == .hud { guideStep = .close }
        sound(.radio)
    }

    func selectHUDPage(_ index: Int) {
        guard !isAudioOutputSelected else { return }
        let next = hudPosition(for: index)
        if guideStep == .hud, next != hudPosition { guideStep = .close }
        hudPosition = next
    }

    private func hudPosition(for index: Int) -> Int {
        let current = ((hudPosition % 3) + 3) % 3
        let distance = (index - current + 3) % 3
        return hudPosition + (distance == 0 ? 0 : distance == 1 ? 1 : -1)
    }
    @Published private(set) var hintsVisible = false
    @Published var foregroundVisible = false
    @Published private var allowsOverlayVideoHandoff = true
    @Published fileprivate private(set) var categoryMediaSettling = false
    @Published fileprivate private(set) var guideStep: VIRadioGuideStep?
    @Published fileprivate private(set) var awaitingGuideShortcut = false
    private var guideCompletion: (() -> Void)?
    var onTutorialShortcut: (() -> Void)?
    private var isClosing = false
    private var hintTimer: Timer?
    private var capsState = false
    let artwork = CoverFlowArtwork()
    let onDemandArtwork = CoverFlowArtwork()
    let youtube = GTARadioYouTubePlayer()
    lazy var video = OnDemandPlayer(youtube)
    let onDemandSelected = PassthroughSubject<Void, Never>()
    lazy var onDemandPlayback: GTARadioPlaybackManager = {
        let playback = GTARadioPlaybackManager(adapters: [.youtube: youtube, .bilibili: video.bili])
        video.bili.manager = playback
        playback.onPlaybackStarted = { AppIconManager.shared.playbackStarted(.viceCity) }
        youtube.onPlaybackChanged = { [weak playback] in playback?.reportPlayback($0) }
        youtube.onPauseRequested = { [weak playback] in playback?.pause() }
        youtube.onResumeRequested = { [weak playback] in playback?.requestResume() }
        youtube.onPlaybackFailed = { [weak playback] in playback?.reportFailure($0) }
        return playback
    }()
    private let onDemandCatalog = GTARadioCatalog.bundled
    private(set) lazy var onDemandStations = onDemandCatalog?.stations ?? []
    private(set) lazy var onDemandLogos = onDemandStations.map { onDemandCatalog?.logoURL(for: $0) }
    private var libraryObserver: AnyCancellable?
    private var edgePlaybackObserver: AnyCancellable?
    private var onDemandPlaybackObserver: AnyCancellable?
    @Published var shortcutStatus = ""
    @Published var shortcutUnavailable = false
    @Published private(set) var volumeTapFailure: VIOptionVolumeTap.Failure?
    private let optionVolumeTap = VIOptionVolumeTap()
    private let soundEffects = VISoundEffects()
    private var soundedStation: String?

    private func sound(_ cue: VISoundEffects.Cue) {
        soundEffects.play(cue, volume: dial?.viSoundVolume ?? 0)
    }

    private func soundPlaybackIntent(stationID: String? = nil) {
        guard visible, !isClosing, guideStep == nil else { return }
        if let stationID, stationID == soundedStation {
            soundedStation = nil
            return
        }
        sound(.playback)
    }
    weak var dial: DialState?
    private var panel: NSPanel?
    private var cachedPanel: NSPanel?
    private(set) var presentationID = 0
    private(set) var showsWithoutOpeningAnimation = false
    private var monitor: Any?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var configured: String?
    var programListHovered = false
    private var lastSelectorClose: TimeInterval?
    private var holdSession = false
    private var hotKeyDown = false
    private var heldKeyReleaseTimer: Timer?
    private var scrollNavigation = VIRadioScrollNavigation()
    private var redirectedArrowKey: UInt16?
    @Published private var pendingStationSelection: Task<Void, Never>?
    fileprivate var isSwitchingStation: Bool { pendingStationSelection != nil }
    private var categoryMediaTask: Task<Void, Never>?
    private var pendingStationCommitsOnClose = true
    private var waitsForRadioScrollEnd = false
    var visible: Bool { panel?.isVisible == true }
    var category: VIRadioCategory { navigation.category }
    var reservesOnDemandPlayback: Bool {
        onDemandPlayback.activeStationID != nil || (visible && category == .onDemand)
    }

    var selectedOnDemandStation: GTARadioStation? {
        guard category == .onDemand,
              let index = navigation[.onDemand].index(count: onDemandStations.count) else { return nil }
        return onDemandStations[index]
    }

    var onDemandArtworkDimmed: Bool {
        !onDemandPlayback.wantsToPlay
    }

    var showsVideoPlayer: Bool {
        if video.isBili && !video.bili.showsMiniPlayer,
           video.bili.edgeStatus != .loading, video.bili.web?.window !== panel { return false }
        guard foregroundVisible, allowsOverlayVideoHandoff, guideStep == nil else { return false }
        if categoryMediaSettling {
            // Keep the existing host mounted during the transition if it already owns the video.
            return panel != nil && (video.isBili ? video.bili.web?.window : youtube.view?.window) === panel
        }
        guard let station = selectedOnDemandStation else { return false }
        guard let activeID = onDemandPlayback.activeStationID else { return false }
        return activeID == station.id || pendingStationSelection != nil
    }

    func itemCount(in category: VIRadioCategory) -> Int {
        switch category {
        case .vehicle: VehicleControl.allCases.count
        case .radio: stations.count
        case .onDemand: onDemandStations.count
        }
    }

    private func switchVideoSource(_ source: VIVideoSource) {
        guard video.source != source else { return }
        let selection = activeOnDemandStation
        let resume = onDemandPlayback.wantsToPlay
        cancelPendingStationSelection()
        onDemandPlayback.stop()
        youtube.cancelPreparation()
        video.source = source
        objectWillChange.send()
        guard let selection else { return }
        if resume { startOnDemand(selection) }
        else { onDemandPlayback.selectionOnly = selection.id }
    }

    func configure(_ dial: DialState) {
        let showMini = dial.prefs.viBilibiliShowsMiniPlayer ?? false
        if video.bili.showsMiniPlayer != showMini {
            video.bili.showsMiniPlayer = showMini
            if video.isBili, onDemandPlayback.activeStationID != nil {
                if !visible || category != .onDemand || (!showMini && video.miniPlayerVisible) {
                    video.bili.showMiniPlayer(on: panel?.screen ?? NSScreen.main)
                }
                objectWillChange.send()
            }
        }
        switchVideoSource(dial.prefs.viVideoSource ?? .youtube)
        if self.dial !== dial {
            self.dial = dial
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self, weak dial] in
                guard let self, let dial, self.dial === dial, self.panel == nil,
                      self.cachedPanel == nil, let screen = NSScreen.main else { return }
                let window = self.makePanel(for: dial, on: screen)
                window.contentView?.layoutSubtreeIfNeeded()
                self.cachedPanel = window
            }
            edgePlaybackObserver = dial.$playback.sink { [weak youtube, weak bili = video.bili] playback in
                bili?.localRadioAudible = playback == .playing || playback == .connecting
                youtube?.setLocalRadioAudible(playback == .playing || playback == .connecting)
            }
            onDemandPlaybackObserver = onDemandPlayback.$state.sink { [weak dial] state in
                switch state {
                case .playing(let id), .paused(let id):
                    dial?.rememberVIStation(.onDemand(id))
                case .idle, .starting:
                    break
                }
            }
            libraryObserver = dial.$stations.combineLatest(
                dial.$source.removeDuplicates(),
                dial.$prefs.map(\.favorites).removeDuplicates()
            ).sink { [weak self] _, _, _ in
                DispatchQueue.main.async {
                    guard let self, !self.visible else { return }
                    self.warmArtwork()
                }
            }
        }
        youtube.setOverlayOpacity(GTARadioYouTubePlayer.defaultOverlayOpacity)
        video.bili.opacity = dial.prefs.viMiniPlayerOpacity ?? GTARadioMiniPlayer.defaultOpacity
        youtube.setMiniPlayerOpacity(expanded: dial.prefs.viMiniPlayerOpacity ?? GTARadioMiniPlayer.defaultOpacity,
                                     stowed: GTARadioMiniPlayer.defaultStowedOpacity)
        (panel?.contentView as? VIRadioBackdrop)?.update(
            strength: dial.prefs.viBackgroundStrength ?? VIRadioBackdrop.defaultStrength,
            darkness: dial.prefs.viBackgroundDarkness ?? VIRadioBackdrop.defaultDarkness)
        if let panel, panel.acceptsMouseMovedEvents != (dial.prefs.viShowIdleHints == true) {
            panel.acceptsMouseMovedEvents = dial.prefs.viShowIdleHints == true
            if panel.acceptsMouseMovedEvents { activity() } else { clearIdleHints() }
        }
        let shortcut = dial.prefs.viShortcut ?? VIShortcut()
        let enabled = dial.prefs.viEnabled ?? true
        #if !RADIO_DIAL_ISOLATED_TEST
        if enabled { optionVolumeTap.requestPermissionIfNeeded() }
        #endif
        let signature = "\(enabled):\(shortcut.keyCode):\(shortcut.modifiers)"
        guard signature != configured else { return }
        configured = signature
        dismiss(commit: false, animated: false)
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        #if RADIO_DIAL_ISOLATED_TEST
        if ProcessInfo.processInfo.environment["RADIO_DIAL_TEST_DISABLE_GLOBAL_SHORTCUT"] == "1" { return }
        #endif
        if handler == nil {
            var events = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                          EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
            InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                guard let event, let context else { return OSStatus(eventNotHandledErr) }
                return MainActor.assumeIsolated {
                    let controller = Unmanaged<VIRadioController>.fromOpaque(context).takeUnretainedValue()
                    if GetEventKind(event) == UInt32(kEventHotKeyPressed) {
                        if !controller.hotKeyDown {
                            controller.hotKeyDown = true
                            #if DEBUG
                            NSLog("VI RADIO shortcut dispatch %.1f ms", max(0, GetCurrentEventTime() - GetEventTime(event)) * 1000)
                            #endif
                            controller.invoke()
                        }
                    } else {
                        controller.hotKeyReleased()
                    }
                    return noErr
                }
            }, 2, &events, Unmanaged.passUnretained(self).toOpaque(), &handler)
        }
        shortcutUnavailable = false
        guard enabled else { shortcutStatus = "Global shortcut is off. Open VI radio from View or Themes."; return }
        let result = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers, EventHotKeyID(signature: 0x56495244, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        shortcutUnavailable = result != noErr
        shortcutStatus = result == noErr ? "No Accessibility or Input Monitoring permission needed." : "This shortcut is unavailable. Choose another, or open VI radio from View or Themes."
    }

    func suspendShortcut() {
        stopWaitingForHeldKeyRelease()
        optionVolumeTap.stop()
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        hotKeyDown = false
        configured = nil
    }
    func restoreShortcut() { if let dial { configure(dial) } }

    func keepOpenForProgramSchedule() {
        if guideStep == .schedule { guideStep = .hud; return }
        if category == .onDemand { cancelPendingStationSelection() }
        holdSession = false
        stopWaitingForHeldKeyRelease()
    }

    private func hotKeyReleased() {
        guard holdSession else {
            hotKeyDown = false
            return
        }

        let shortcut = dial?.prefs.viShortcut ?? VIShortcut()
        if !shortcutStillHeld(shortcut) {
            hotKeyDown = false
            dismissAfterShortcutRelease()
        }
    }

    private func watchHeldShortcut() {
        let shortcut = dial?.prefs.viShortcut ?? VIShortcut()
        // Start with the hold session so release does not depend on Carbon first
        // delivering a chord-release event while the video has focus.
        let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.holdSession, !self.shortcutStillHeld(shortcut) else { return }
                self.dismissAfterShortcutRelease()
            }
        }
        heldKeyReleaseTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func dismissAfterShortcutRelease() {
        guard panel != nil else { return }
        dismiss(commit: false, afterShortcutRelease: true)
    }

    private func shortcutStillHeld(_ shortcut: VIShortcut) -> Bool {
        if CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(shortcut.keyCode)) { return true }
        let required = CGEventFlags(rawValue: UInt64(shortcut.eventModifiers.rawValue))
        return !required.isEmpty && CGEventSource.flagsState(.combinedSessionState).contains(required)
    }

    private func stopWaitingForHeldKeyRelease() {
        guard let heldKeyReleaseTimer else { return }
        heldKeyReleaseTimer.invalidate()
        self.heldKeyReleaseTimer = nil
        hotKeyDown = false
    }

    private func invoke() {
        if dial?.gettingStartedStep == .viRadio, let onTutorialShortcut {
            onTutorialShortcut()
            return
        }
        if visible && !isClosing { dismiss(commit: false); return }
        #if DEBUG
        NSLog("VI RADIO shortcut received")
        #endif
        show(holding: !(dial?.prefs.viToggleMode ?? false), immediate: true, openedByShortcut: true)
    }

    func show(holding: Bool = false, waitForShortcut: Bool = false, immediate: Bool = false,
              openedByShortcut: Bool = false, guideCompletion: (() -> Void)? = nil) {
        guard let dial else { return }
        if isClosing, let old = panel { finishClosing(old) }
        if visible { dismiss(commit: false); return }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        if guideCompletion != nil, video.miniPlayerVisible { onDemandPlayback.stop() }
        self.guideCompletion = guideCompletion
        guideStep = guideCompletion == nil ? nil : .browse
        awaitingGuideShortcut = guideCompletion != nil && waitForShortcut
        var stationToReopen = onDemandPlayback.displayedID
        var radioToReopen = dial.source?.id
        if guideCompletion == nil {
            switch dial.prefs.viLastPlayedStation {
            case .onDemand(let id): stationToReopen = stationToReopen ?? id
            case .radio(let id): radioToReopen = id
            case nil: break
            }
        }
        showsWithoutOpeningAnimation = true
        // Keep the live player in its current host while the selector opens.
        allowsOverlayVideoHandoff = !(video.miniPlayerVisible && onDemandPlayback.wantsToPlay)
        stations = dial.carouselStations
        hudPosition = 0
        var onDemandIndex = guideCompletion == nil
            ? onDemandStations.firstIndex { $0.id == stationToReopen } : nil
        let preserveHighlight = guideCompletion == nil && (lastSelectorClose.map {
            ProcessInfo.processInfo.systemUptime - $0 < 30
        } ?? false)
        var radioIndex = stations.firstIndex { $0.id == radioToReopen }
            ?? stations.firstIndex { $0.id == dial.source?.id } ?? 0
        let followsSelfRadio = dial.source?.isSelfRadio == true && externalSelfRadioIsPlaying
        let playing = (openedByShortcut || followsSelfRadio) && guideCompletion == nil ? playingStationSelection() : nil
        if let playing {
            if playing.category == .onDemand { onDemandIndex = playing.index }
            else { radioIndex = playing.index }
        }
        navigation.open(radioIndex: radioIndex, onDemandIndex: onDemandIndex,
                        preserveOnDemandHighlight: preserveHighlight, restoreCategory: guideCompletion == nil,
                        openedByShortcut: openedByShortcut && guideCompletion == nil,
                        playingCategory: playing?.category)
        redirectedArrowKey = nil
        holdSession = holding
        scrollNavigation = VIRadioScrollNavigation()
        presentationID += 1
        foregroundVisible = true
        let window = cachedPanel ?? makePanel(for: dial, on: screen)
        cachedPanel = nil
        if window.frame != screen.frame { window.setFrame(screen.frame, display: false) }
        (window.contentView as? VIRadioBackdrop)?.update(
            strength: dial.prefs.viBackgroundStrength ?? VIRadioBackdrop.defaultStrength,
            darkness: dial.prefs.viBackgroundDarkness ?? VIRadioBackdrop.defaultDarkness)
        window.acceptsMouseMovedEvents = dial.prefs.viShowIdleHints == true
        window.ignoresMouseEvents = false
        window.alphaValue = 0
        panel = window
        capsState = NSEvent.modifierFlags.contains(.capsLock)
        let activityEvents: NSEvent.EventTypeMask = [
            .keyDown, .keyUp, .flagsChanged, .scrollWheel, .mouseMoved,
            .leftMouseDown, .rightMouseDown, .otherMouseDown,
            .leftMouseDragged, .rightMouseDragged, .otherMouseDragged
        ]
        monitor = NSEvent.addLocalMonitorForEvents(matching: activityEvents) { [weak self] event in
            if event.type == .keyUp {
                if let self, self.feedbackKeys[event.keyCode] != nil {
                    self.feedbackKeys.removeValue(forKey: event.keyCode)
                }
                return event
            }
            guard let self, self.visible,
                  event.window === self.panel || (event.type == .flagsChanged && self.panel?.isKeyWindow == true) else { return event }
            if self.isClosing { return nil }
            if self.awaitingGuideShortcut {
                if event.type == .keyDown {
                    if event.keyCode == 53 { self.dismiss(commit: false) }
                    let binding = self.dial?.prefs.viShortcut ?? VIShortcut()
                    if self.dial?.prefs.viEnabled != false, self.matches(binding, event: event) {
                        self.beginTutorialPractice()
                    }
                    return nil
                }
                return event
            }
            self.activity()
            if event.type == .flagsChanged {
                if event.keyCode == 57 {
                    let state = event.modifierFlags.contains(.capsLock)
                    if state != self.capsState {
                        self.capsState = state
                        guard self.category != .vehicle else { return event }
                        if self.matches(self.dial?.prefs.viPreviousKey ?? .previous, event: event) { self.move(-1) }
                        else if self.matches(self.dial?.prefs.viNextKey ?? .next, event: event) { self.move(1) }
                    }
                }
                return event
            }
            if event.type == .scrollWheel {
                if self.programListHovered { return event }
                guard event.momentumPhase.isEmpty else { return nil }
                if event.phase.contains(.began) { self.scrollNavigation = VIRadioScrollNavigation() }
                if !event.phase.intersection([.ended, .cancelled]).isEmpty {
                    self.scrollNavigation = VIRadioScrollNavigation()
                    if self.waitsForRadioScrollEnd {
                        self.waitsForRadioScrollEnd = false
                        if event.phase.contains(.ended) { self.scheduleRadioAfterDwell() }
                    }
                    return nil
                }
                let step = self.scrollNavigation.step(horizontal: event.scrollingDeltaX,
                    vertical: event.scrollingDeltaY, precise: event.hasPreciseScrollingDeltas,
                    inGesture: !event.phase.isEmpty, at: event.timestamp)
                switch step {
                case .category(let offset):
                    self.selectCategory(self.category.neighbor(offset), duringScrollGesture: !event.phase.isEmpty)
                case .station(let offset): self.move(offset)
                case nil:
                    if !self.pendingStationCommitsOnClose,
                       abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) {
                        if event.phase.isEmpty {
                            self.scheduleRadioAfterDwell()
                        } else {
                            self.cancelPendingStationSelection()
                            self.waitsForRadioScrollEnd = true
                        }
                    }
                }
                return nil
            }
            guard event.type == .keyDown else { return event }
            if event.modifierFlags.contains(.command) { return event }
            if self.category != .vehicle, event.keyCode != 53, self.youtube.hasKeyboardFocus || event.window?.firstResponder is NSTextView { return event }
            let modifiers = VIShortcut.modifiers(from: event)
            let invocationModifiers = self.holdSession ? (self.dial?.prefs.viShortcut ?? VIShortcut()).modifiers : 0
            if event.keyCode == self.redirectedArrowKey {
                if event.isARepeat { return nil }
                self.redirectedArrowKey = nil
            }
            if !event.isARepeat, modifiers & ~invocationModifiers == 0, !VIShortcutRecorder.isRecording,
               self.navigation.takeFirstVehicleArrow(keyCode: event.keyCode), self.focusPlayingCategory() {
                self.redirectedArrowKey = event.keyCode
                return nil
            }
            if event.keyCode == Self.hudPageKey, event.window?.firstResponder is NSTextView { return event }
            if event.keyCode == Self.hudPageKey, modifiers & ~(invocationModifiers | UInt32(shiftKey)) == 0,
               !VIShortcutRecorder.isRecording {
                self.showKeyFeedback(.hud, for: event)
                if !event.isARepeat { self.advanceHUD() }
                return nil
            }
            if self.category == .vehicle, !VIShortcutRecorder.isRecording,
               let action = VehicleKeyAction(keyCode: event.keyCode) {
                let vehicleModifiers = self.holdSession || self.dial?.prefs.viToggleMode == true
                    ? (self.dial?.prefs.viShortcut ?? VIShortcut()).modifiers : 0
                guard modifiers & ~vehicleModifiers == 0 else { return event }
                switch action {
                case .select(let offset):
                    self.showKeyFeedback(offset < 0 ? .previous : .next, for: event)
                    self.move(offset)
                case .trigger: if !event.isARepeat { self.confirmSelection() }
                }
                return nil
            }
            switch event.keyCode {
            case 126: self.switchCategory(-1); return nil
            case 125: self.switchCategory(1); return nil
            case 123 where self.category != .vehicle:
                self.showKeyFeedback(.previous, for: event)
                self.move(-1)
                return nil
            case 124 where self.category != .vehicle:
                self.showKeyFeedback(.next, for: event)
                self.move(1)
                return nil
            default: break
            }
            if self.category == .vehicle {
                if event.keyCode == 53 { self.dismiss(commit: false); return nil }
                return event
            }
            if self.matches(self.dial?.prefs.viPreviousKey ?? .previous, event: event) {
                self.showKeyFeedback(.previous, for: event)
                self.move(-1)
                return nil
            }
            if self.matches(self.dial?.prefs.viNextKey ?? .next, event: event) {
                self.showKeyFeedback(.next, for: event)
                self.move(1)
                return nil
            }
            switch event.keyCode {
            case 53: self.dismiss(commit: false)
            case 48 where event.modifierFlags.contains(.shift):
                self.showKeyFeedback(.next, for: event)
                self.move(-1)
            case 36, 76: self.confirmSelection()
            case 49:
                if !event.isARepeat {
                    if self.focusedPlaybackIsActive { self.flashStopFeedback() }
                    self.toggleFocusedPlayback()
                }
            default: break
            }
            return nil
        }
        window.orderFrontRegardless()
        let openingPresentation = presentationID
        window.makeKey()
        sound(.interface)
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, self.panel === window, !self.isClosing,
                  self.presentationID == openingPresentation else { return }
            if !window.isKeyWindow { window.makeKey() }
            window.contentView?.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                window.animator().alphaValue = 1
            } completionHandler: { [weak self, weak window] in
                Task { @MainActor in
                    guard let self, let window, self.panel === window, !self.isClosing,
                          self.presentationID == openingPresentation else { return }
                    self.showsWithoutOpeningAnimation = false
                    if !holding && !self.allowsOverlayVideoHandoff {
                        self.allowsOverlayVideoHandoff = true
                    }
                    self.youtube.view?.updateVisibility()
                    self.warmArtwork()
                    self.warmOnDemandArtwork()
                }
            }
        }
        if holdSession { watchHeldShortcut() }
        if holding && !allowsOverlayVideoHandoff {
            // A brief peek can leave the playing WebView in the mini-player.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, weak window] in
                guard let self, let window, self.panel === window, self.presentationID == openingPresentation,
                      !self.isClosing, window.alphaValue > 0 else { return }
                self.allowsOverlayVideoHandoff = true
            }
        }
        startOptionVolumeTap()
        #if DEBUG
        NSLog("VI RADIO window ordered")
        #endif
        activity()
        if !video.isBili, onDemandIndex == nil, guideStep == nil {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.panel === window, !self.isClosing,
                      self.presentationID == openingPresentation, !self.video.isBili else { return }
                self.youtube.prepareWhenIdle()
            }
        }
    }

    private func makePanel(for dial: DialState, on screen: NSScreen) -> NSPanel {
        let window = VIRadioPanel(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.title = "VI radio"
        window.identifier = NSUserInterfaceItemIdentifier("vi-radio-overlay")
        window.level = .popUpMenu
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        window.backgroundColor = .clear
        window.isOpaque = false
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        let hosting = NSHostingView(rootView: VIRadioView(controller: self, dial: dial, artwork: artwork,
            onDemandArtwork: onDemandArtwork, onDemandPlayback: onDemandPlayback, youtube: youtube))
        hosting.focusRingType = .none
        window.contentView = VIRadioBackdrop(foreground: hosting, frame: NSRect(origin: .zero, size: screen.frame.size),
            strength: dial.prefs.viBackgroundStrength ?? VIRadioBackdrop.defaultStrength,
            darkness: dial.prefs.viBackgroundDarkness ?? VIRadioBackdrop.defaultDarkness)
        return window
    }

    private func matches(_ binding: VIShortcut, event: NSEvent) -> Bool {
        guard UInt32(event.keyCode) == binding.keyCode else { return false }
        let modifiers = VIShortcut.modifiers(from: event)
        if modifiers == binding.modifiers { return true }
        // Allow local navigation while the global invocation modifiers remain held.
        let invocation = (dial?.prefs.viShortcut ?? VIShortcut()).modifiers
        return holdSession && (modifiers & ~invocation) == (binding.modifiers & ~invocation)
    }
    func activity() {
        guard dial?.prefs.viShowIdleHints == true, visible, guideStep == nil else { return }
        let idleDelay: TimeInterval = 5
        if hintsVisible { hintsVisible = false }
        if let hintTimer {
            hintTimer.fireDate = Date().addingTimeInterval(idleDelay)
            return
        }
        let timer = Timer(timeInterval: idleDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.hintTimer = nil
                if self.visible, self.dial?.prefs.viShowIdleHints == true { self.hintsVisible = true }
            }
        }
        hintTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func clearIdleHints() {
        hintTimer?.invalidate()
        hintTimer = nil
        if hintsVisible { hintsVisible = false }
    }

    func beginTutorialPractice() {
        awaitingGuideShortcut = false
        startOptionVolumeTap()
    }

    private func startOptionVolumeTap() {
        guard visible, foregroundVisible, !isClosing, !awaitingGuideShortcut,
              dial?.prefs.viEnabled != false else { return }
        volumeTapFailure = nil
        optionVolumeTap.start(consumesOptionSpace: { [weak self] in
            guard let self, self.visible, !self.isClosing, self.category != .vehicle else { return false }
            let shortcut = self.dial?.prefs.viShortcut ?? VIShortcut()
            guard shortcut.eventModifiers.contains(.option),
                  self.holdSession || CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(shortcut.keyCode))
            else { return false }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.visible, !self.isClosing else { return }
                if self.focusedPlaybackIsActive { self.flashStopFeedback() }
                self.toggleFocusedPlayback()
            }
            return true
        }, onVolumeKey: { [weak self] in
            guard let self, visible, !isClosing else { return }
            sound(.volume)
        }, onFailure: { [weak self] failure in self?.volumeTapFailure = failure })
    }
    var keyHints: String {
        let previous = dial?.prefs.viPreviousKey ?? .previous
        let next = dial?.prefs.viNextKey ?? .next
        if category == .vehicle {
            return "↑ ↓  CATEGORY     •     ← / `  PREVIOUS     •     → / TAB  NEXT     •     S / SPACE / RETURN  ACTIVATE     •     ESC  CLOSE"
        }
        let confirm = "SPACE  PLAY / PAUSE     •     RETURN  PLAY     •     "
        return "↑ ↓  CATEGORY     •     ← / \(previous.label.uppercased())  PREVIOUS     •     → / \(next.label.uppercased())  NEXT     •     \(confirm)ESC  CLOSE"
    }
    func switchCategory(_ offset: Int) {
        selectCategory(category.neighbor(offset))
    }

    var externalSelfRadioIsPlaying: Bool {
        guard let dial, dial.selfRadio.active else { return false }
        if case .playing = onDemandPlayback.state, onDemandPlayback.wantsToPlay { return false }
        return dial.source?.isSelfRadio == true || dial.playback != .playing
    }

    private func playingStationSelection() -> (category: VIRadioCategory, index: Int)? {
        if case .playing(let id) = onDemandPlayback.state, onDemandPlayback.wantsToPlay,
           let index = onDemandStations.firstIndex(where: { $0.id == id }) {
            return (.onDemand, index)
        }
        if externalSelfRadioIsPlaying, let index = stations.firstIndex(where: \.isSelfRadio) {
            return (.radio, index)
        }
        guard let dial, let source = dial.source, !source.isSelfRadio, dial.playback == .playing,
              let index = stations.firstIndex(where: { $0.id == source.id }) else { return nil }
        return (.radio, index)
    }

    private func focusPlayingCategory() -> Bool {
        guard let playing = playingStationSelection() else { return false }
        if playing.category == .radio { navigation[.radio] = VIRadioCursor(position: playing.index) }
        selectCategory(playing.category, schedulePlayback: false)
        return true
    }

    func selectCategory(_ category: VIRadioCategory, schedulePlayback: Bool = true,
                        duringScrollGesture: Bool = false) {
        guard !isClosing, category != self.category else { return }
        if let step = guideStep {
            switch (step, category) {
            case (.vehicle, .vehicle): guideStep = .controls
            case (.onDemand, .onDemand): guideStep = .schedule
            default: return
            }
        }
        let previousCategory = self.category
        soundedStation = nil
        cancelPendingStationSelection()
        let playsImmediately = guideStep == nil && (dial?.prefs.viImmediatePlayback ?? true)
        activity()
        if previousCategory == .onDemand || category == .onDemand || categoryMediaSettling {
            settleCategoryMedia()
        }
        if category == .onDemand {
            let active = onDemandPlayback.displayedID.flatMap { id in
                onDemandStations.firstIndex { $0.id == id }
            }
            let playable = onDemandStations.indices.filter { index in
                onDemandStations[index].sources.contains { $0.type == .youtube }
            }
            navigation.enterOnDemand(activeIndex: active, playableIndices: playable, stationCount: onDemandStations.count)
        } else {
            navigation.category = category
        }
        if guideStep == nil { sound(.onDemand) }
        if schedulePlayback, playsImmediately, category != .vehicle {
            if category == .radio {
                if duringScrollGesture { waitsForRadioScrollEnd = true }
                else { scheduleRadioAfterDwell() }
            } else {
                let delay: Duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                    ? .milliseconds(140) : .milliseconds(250)
                scheduleStationSelection(after: delay)
            }
        }
    }

    private func settleCategoryMedia() {
        categoryMediaTask?.cancel()
        categoryMediaSettling = true
        categoryMediaTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(Self.categoryTransitionDuration)) } catch { return }
            guard let self, self.visible, !self.isClosing else { return }
            if self.category == .onDemand {
                self.warmOnDemandArtwork()
            } else if self.onDemandPlayback.wantsToPlay,
                      self.onDemandPlayback.activeStationID != nil, !self.video.miniPlayerVisible {
                self.video.showMiniPlayer(on: self.panel?.screen)
            }
            self.categoryMediaSettling = false
        }
    }

    func move(_ amount: Int, schedulePlayback: Bool = true) {
        let category = category
        let count = itemCount(in: category)
        guard let previousIndex = navigation[category].index(count: count) else { return }
        activity()
        navigation[category].move(amount, at: ProcessInfo.processInfo.systemUptime)
        let index = navigation[category].index(count: count) ?? previousIndex
        if index != previousIndex {
            if category == .radio { warmArtwork() }
            else if category == .onDemand { warmOnDemandArtwork() }
        }
        if let guideStep {
            if category == .radio, guideStep == .browse, amount != 0 { self.guideStep = .confirm }
            if category == .vehicle, guideStep == .controls, index != previousIndex { self.guideStep = .onDemand }
            return
        }
        if index != previousIndex {
            if category != .vehicle, schedulePlayback, dial?.prefs.viImmediatePlayback ?? true {
                scheduleStationSelection()
            }
            StationHaptics.selection(favorite: false)
            switch category {
            case .radio:
                soundedStation = stations[index].id
                sound(.radio)
            case .onDemand:
                soundedStation = onDemandStations[index].id
                sound(.onDemand)
            case .vehicle:
                sound(.onDemand)
            }
        }
    }
    private func warmArtwork() {
        guard let dial else { return }
        let items = visible ? stations : dial.carouselStations
        let center = visible ? navigation[.radio].index(count: items.count) ?? 0
            : items.firstIndex { $0.id == dial.source?.id } ?? 0
        artwork.prefetch(priorityArtwork(count: items.count, center: center) { items[$0].stationArtwork })
    }
    private func warmOnDemandArtwork() {
        let count = onDemandLogos.count
        let center = navigation[.onDemand].index(count: count) ?? 0
        onDemandArtwork.prefetch(priorityArtwork(count: count, center: center) { onDemandLogos[$0] })
    }
    private func priorityArtwork(count: Int, center: Int, url: (Int) -> URL?) -> [URL] {
        guard count > 0 else { return [] }
        var urls: [URL] = []
        var seen = Set<URL>()
        for distance in 0...count / 2 {
            for offset in distance == 0 ? [0] : [-distance, distance] {
                let index = (center + offset + count) % count
                if let url = url(index), seen.insert(url).inserted {
                    urls.append(url)
                    if urls.count == 16 { return urls }
                }
            }
        }
        return urls
    }
    func click(_ index: Int, in category: VIRadioCategory) {
        guard category == self.category,
              let distance = navigation[category].distance(to: index, count: itemCount(in: category)) else { return }
        let step = guideStep
        move(distance, schedulePlayback: false)
        if category == .vehicle, VehicleControl.allCases[index] != .nightShift { return }
        if category == .radio, step == .browse { return }
        confirmSelection()
    }
    private func confirmSelection() {
        switch category {
        case .vehicle:
            guard guideStep == nil, let index = navigation[.vehicle].index(count: VehicleControl.allCases.count) else { return }
            vehicleControls.trigger(VehicleControl.allCases[index])
        case .radio:
            if let dial, let index = navigation[.radio].index(count: stations.count),
               dial.source?.id != stations[index].id || dial.playback == .paused || dial.playback == .stopped {
                soundPlaybackIntent(stationID: stations[index].id)
            }
            dismiss(commit: true)
        case .onDemand:
            playFocusedOnDemand(userInitiated: true)
        }
    }

    private var focusedPlaybackIsActive: Bool {
        switch category {
        case .vehicle: false
        case .radio:
            navigation[.radio].index(count: stations.count).map {
                stations[$0].id == dial?.source?.id && dial?.playback == .playing
            } ?? false
        case .onDemand:
            onDemandPlayback.activeStationID == selectedOnDemandStation?.id && onDemandPlayback.wantsToPlay
        }
    }

    private func toggleFocusedPlayback() {
        cancelPendingStationSelection()
        if guideStep != nil {
            confirmSelection()
            return
        }

        switch category {
        case .vehicle:
            break
        case .radio:
            guard let dial, let index = navigation[.radio].index(count: stations.count) else { return }
            let station = stations[index]
            if dial.source?.id == station.id, dial.playback == .playing {
                soundPlaybackIntent()
                dial.toggleLocalPlayback()
            } else {
                if dial.source?.id != station.id || dial.playback != .connecting {
                    soundPlaybackIntent(stationID: station.id)
                }
                play(station)
            }
        case .onDemand:
            if let station = selectedOnDemandStation,
               onDemandPlayback.activeStationID == station.id, onDemandPlayback.wantsToPlay {
                soundPlaybackIntent()
                onDemandPlayback.pause()
            } else {
                playFocusedOnDemand(userInitiated: true)
            }
        }
    }

    private func playFocusedOnDemand(userInitiated: Bool = false) {
        cancelPendingStationSelection()
        guard guideStep == nil, let station = selectedOnDemandStation else { return }
        if userInitiated, station.sources.contains(where: { $0.type == .youtube }),
           onDemandPlayback.activeStationID != station.id || !onDemandPlayback.wantsToPlay {
            soundPlaybackIntent(stationID: station.id)
        }
        if onDemandPlayback.activeStationID == station.id, !onDemandPlayback.wantsToPlay {
            onDemandSelected.send(())
            video.send(.play)
        } else {
            startOnDemand(station)
        }
    }

    private func scheduleRadioAfterDwell() {
        scheduleStationSelection(after: .milliseconds(550), commitOnClose: false)
    }

    private func scheduleStationSelection(after delay: Duration = .milliseconds(140), commitOnClose: Bool = true) {
        cancelPendingStationSelection()
        pendingStationCommitsOnClose = commitOnClose
        pendingStationSelection = Task { [weak self] in
            // Let the selector settle before starting a decoder or opening a video.
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled, let self else { return }
            applyPendingStationSelection()
        }
    }

    private func cancelPendingStationSelection() {
        pendingStationSelection?.cancel()
        pendingStationSelection = nil
        pendingStationCommitsOnClose = true
        waitsForRadioScrollEnd = false
    }

    private func applyPendingStationSelection() {
        guard pendingStationSelection != nil else { return }
        cancelPendingStationSelection()
        switch category {
        case .radio:
            if let index = navigation[.radio].index(count: stations.count) { play(stations[index]) }
        case .onDemand:
            playFocusedOnDemand()
        case .vehicle:
            break
        }
        soundedStation = nil
    }

    var activeOnDemandStation: GTARadioStation? {
        guard let id = onDemandPlayback.displayedID else { return nil }
        return onDemandStations.first { $0.id == id }
    }

    func onDemandArtworkURL(for station: GTARadioStation) -> URL? {
        onDemandCatalog?.logoURL(for: station)
    }

    func stepOnDemand(_ offset: Int) {
        let stations = onDemandStations
        guard let id = onDemandPlayback.displayedID,
              let current = stations.firstIndex(where: { $0.id == id }) else { return }
        var cursor = VIRadioCursor(position: current)
        for _ in stations {
            cursor.move(offset)
            guard let index = cursor.index(count: stations.count), index != current else { return }
            let station = stations[index]
            guard video.isBili || station.sources.contains(where: { $0.type == .youtube }) else { continue }
            if let distance = navigation[.onDemand].distance(to: index, count: stations.count) {
                navigation[.onDemand].move(distance, at: ProcessInfo.processInfo.systemUptime)
            }
            if visible, !isClosing { sound(.onDemand) }
            startOnDemand(station)
            return
        }
    }

    func toggleOnDemandPlayback() {
        if onDemandPlayback.selectionOnly != nil, let station = activeOnDemandStation {
            if !video.unavailable(station) { startOnDemand(station) }
            return
        }
        if onDemandPlayback.activeStationID != nil { soundPlaybackIntent() }
        if onDemandPlayback.wantsToPlay { onDemandPlayback.pause() }
        else { video.send(.play) }
    }

    fileprivate func retryOnDemand(_ station: GTARadioStation) {
        guard selectedOnDemandStation?.id == station.id, onDemandPlayback.failure?.stationID == station.id else { return }
        startOnDemand(station)
    }

    func playProgram(_ track: GTARadioTrack, on station: GTARadioStation, fromMainWindow: Bool = false) {
        guard guideStep == nil || fromMainWindow else { return }
        let selection = fromMainWindow ? activeOnDemandStation : selectedOnDemandStation
        guard selection?.id == station.id else { return }
        if let part = track.bilibiliPart {
            guard video.isBili, BilibiliPartCatalog.parts[station.id] == part else { return }
        } else if video.isBili, BilibiliPartCatalog.parts[station.id] != nil { return }
        cancelPendingStationSelection()
        if station.sources.contains(where: { $0.type == .youtube }),
           onDemandPlayback.activeStationID != station.id || !onDemandPlayback.wantsToPlay {
            soundPlaybackIntent()
        }
        soundedStation = nil
        let firstSong = video.list(station)?
            .tracks.first { $0.displayTrack != nil && ($0.start > 0 || !$0.artist.isEmpty) }
        let enablesDailyProgress = track.start == firstSong?.start
        if onDemandPlayback.activeStationID == station.id, video.timeline != nil {
            let resume = enablesDailyProgress ? (video.isBili ? video.bili.enableDailyProgress() : youtube.enableDailyProgressForCurrentVideo()) : nil
            video.send(.seek, position: resume ?? Double(track.start))
            if !onDemandPlayback.wantsToPlay { video.send(.play) }
        } else {
            startOnDemand(station, at: Double(track.start), enablesDailyProgress: enablesDailyProgress)
        }
    }

    private func startOnDemand(_ station: GTARadioStation, at position: Double? = nil,
                               enablesDailyProgress: Bool = false) {
        guard guideStep == nil else { return }
        dial?.rememberVIStation(.onDemand(station.id))
        cancelPendingStationSelection()
        if video.isBili || station.sources.contains(where: { $0.type == .youtube }) { onDemandSelected.send(()) }
        if video.unavailable(station) {
            onDemandPlayback.stop()
            onDemandPlayback.selectionOnly = station.id
            return
        }
        switch onDemandPlayback.state {
        case .starting(let id) where id == station.id && position == nil,
             .playing(let id) where id == station.id && position == nil:
            return
        default:
            break
        }
        let playbackScreen = panel?.screen ?? NSScreen.main
        onDemandPlayback.requestPlayback(for: station, at: position,
            selectedSource: video.isBili ? BilibiliPlaybackEngine.source(station.id) : nil) { [weak self] in
            self?.dial?.relinquishLocalPlaybackForOnDemand()
        }
        guard onDemandPlayback.activeStationID == station.id else { return }
        if video.isBili {
            dial?.cancelPendingLocalPlaybackForOnDemand()
            video.bili.selectStation(station.id, logo: onDemandArtworkURL(for: station), dailyStart: enablesDailyProgress)
        } else {
            youtube.prepareDailyProgress(for: station.id, enable: enablesDailyProgress)
            dial?.cancelPendingLocalPlaybackForOnDemand()
            youtube.selectEdgeStation(station.id, logo: onDemandArtworkURL(for: station))
        }
        if !visible || category != .onDemand {
            video.showMiniPlayer(on: playbackScreen)
        }
    }

    func turnOff() {
        cancelPendingStationSelection()
        if guideStep == nil {
            if onDemandPlayback.wantsToPlay || dial?.playback == .playing || dial?.playback == .connecting {
                soundPlaybackIntent()
            }
            onDemandPlayback.stop()
            if let dial, dial.playback == .playing || dial.playback == .connecting { dial.toggleLocalPlayback() }
            dial?.markVehicleRadioTurnedOff()
        }
        dismiss(commit: false)
    }

    func dismiss(commit: Bool, animated: Bool = true, afterShortcutRelease: Bool = false) {
        guard !isClosing else {
            if !animated, let window = panel { finishClosing(window) }
            return
        }
        if commit, let guideStep {
            if guideStep == .confirm { self.guideStep = .vehicle }
            return
        }
        // Commit the settled focus even if the shortcut is released during the delay.
        if !commit, (animated || afterShortcutRelease), panel != nil, pendingStationCommitsOnClose {
            applyPendingStationSelection()
        }
        else { cancelPendingStationSelection() }
        stopWaitingForHeldKeyRelease()
        optionVolumeTap.stop()
        let selected = navigation[.radio].index(count: stations.count).map { stations[$0] }
        holdSession = false
        clearIdleHints()
        if !commit, panel != nil, guideStep == nil, onDemandPlayback.wantsToPlay {
            let screen = panel?.screen
            if afterShortcutRelease {
                let closingPresentation = presentationID
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.presentationID == closingPresentation,
                          self.isClosing || self.panel == nil,
                          self.onDemandPlayback.wantsToPlay else { return }
                    self.video.showMiniPlayer(on: screen)
                }
            } else {
                video.showMiniPlayer(on: screen)
            }
        } else if commit {
            onDemandPlayback.stop()
        } else if !video.miniPlayerVisible {
            onDemandPlayback.pause()
        }
        foregroundVisible = false
        categoryMediaTask?.cancel()
        categoryMediaSettling = false
        youtube.cancelPreparation()
        if let window = panel {
            sound(.interface)
            soundedStation = nil
            if guideStep == nil {
                navigation.rememberCategoryOnClose()
                lastSelectorClose = ProcessInfo.processInfo.systemUptime
            }
            isClosing = true
            // Release mouse input immediately; keyboard events are swallowed only during the fade.
            window.ignoresMouseEvents = true
            if animated {
                let closingPresentation = presentationID
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.22
                    context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                    window.animator().alphaValue = 0
                } completionHandler: { [weak self, weak window] in
                    Task { @MainActor in
                        guard let self, let window, self.panel === window, self.isClosing,
                              self.presentationID == closingPresentation else { return }
                        self.finishClosing(window)
                    }
                }
            } else { finishClosing(window) }
        }
        if commit, let selected { play(selected) }
    }

    private func finishClosing(_ window: NSPanel) {
        clearKeyFeedback()
        guard panel === window else { return }
        stopWaitingForHeldKeyRelease()
        optionVolumeTap.stop()
        if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
        window.orderOut(nil)
        cachedPanel = window
        panel = nil
        isClosing = false
        guideStep = nil
        awaitingGuideShortcut = false
        let onGuideClose = guideCompletion
        guideCompletion = nil
        onGuideClose?()
    }
    private func play(_ selected: Source) {
        guard let dial else { return }
        dial.rememberVIStation(.radio(selected.id))
        let resumesSelfRadioFromOnDemand = selected.isSelfRadio && onDemandPlayback.activeStationID != nil
        onDemandPlayback.stop()
        if resumesSelfRadioFromOnDemand {
            dial.playSelfRadioFromVI(afterOnDemand: true)
            return
        }
        if selected.id != dial.source?.id {
            if selected.isSelfRadio { dial.playSelfRadioFromVI() }
            else { dial.tune(selected, tuningEffect: false) }
        }
        else if dial.playback == .paused || dial.playback == .stopped { dial.toggleLocalPlayback() }
    }
    func stopOnDemand() {
        cancelPendingStationSelection()
        onDemandPlayback.stop()
    }

    func shutdown() {
        stopOnDemand()
        guideCompletion = nil
        dismiss(commit: false, animated: false)
        cachedPanel?.close()
        cachedPanel = nil
        if let hotKey { UnregisterEventHotKey(hotKey); self.hotKey = nil }
        if let handler { RemoveEventHandler(handler); self.handler = nil }
        configured = nil
        libraryObserver?.cancel()
        libraryObserver = nil
        edgePlaybackObserver?.cancel()
        edgePlaybackObserver = nil
        dial = nil
    }
}

private struct VIRadioView: View {
    @ObservedObject var controller: VIRadioController
    @ObservedObject var dial: DialState
    @ObservedObject var artwork: CoverFlowArtwork
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var lastSelfRadioTrack: ExternalMediaTrack?
    private let guideAccent = Color(rgb: 0xF5BD76)
    @ObservedObject var onDemandArtwork: CoverFlowArtwork
    @ObservedObject var onDemandPlayback: GTARadioPlaybackManager
    let youtube: GTARadioYouTubePlayer
    private var categoryAnimation: Animation? { reduceMotion ? nil : .easeOut(duration: VIRadioController.categoryTransitionDuration) }
    private var stationAnimation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.27) }

    private var canHoldSelfRadioStatus: Bool {
        dial.source?.isSelfRadio == true && dial.prefs.selfRadioEnabled == true
            && onDemandPlayback.activeStationID == nil && dial.selfRadio.track?.isPlaying != false
    }

    var body: some View {
        GeometryReader { geometry in
            let sideWidth: CGFloat = 180
            let sideSpacing: CGFloat = 13
            let cardSpacing: CGFloat = 15
            let availableCardWidth = geometry.size.width - 2 * (sideWidth + sideSpacing) - 4 * cardSpacing
            let size = min(140, max(42, availableCardWidth / 5))
            let rowHeight = max(32, size * 0.35)
            let topHeight = max(size + 10, rowHeight * 3)
            let topInset = max(38, geometry.size.height * 0.055)
            let carouselWidth = 5 * size + 4 * cardSpacing

            ZStack(alignment: .top) {
                Color.clear.ignoresSafeArea().contentShape(Rectangle())
                    .onTapGesture { controller.dismiss(commit: false) }
                if controller.awaitingGuideShortcut {
                    shortcutPrompt
                        .opacity(controller.foregroundVisible ? 1 : 0)
                } else {
                    VStack(spacing: 18) {
                        VICategoryPages(selection: CGFloat(controller.category.rawValue)) {
                            ForEach(VIRadioCategory.allCases) { category in
                                categoryPage(category, size: size, cardSpacing: cardSpacing,
                                             width: carouselWidth, topHeight: topHeight)
                                    .allowsHitTesting(controller.category == category)
                                    .accessibilityHidden(controller.category != category)
                            }
                        }
                        .clipped()
                        .animation(controller.showsWithoutOpeningAnimation ? nil : categoryAnimation,
                                   value: controller.category)
                        .overlay(alignment: .top) {
                            categoryControls(sideWidth: sideWidth, sideSpacing: sideSpacing,
                                             carouselWidth: carouselWidth, rowHeight: rowHeight)
                                .frame(height: topHeight)
                        }

                        if let guideStep = controller.guideStep {
                            guide(guideStep)
                        } else {
                            Text(localizedVIKeyHints(controller.keyHints))
                                .font(.custom("BarlowCondensed-SemiBold", size: 14))
                                .foregroundStyle(.white.opacity(0.55))
                                .multilineTextAlignment(.center).padding(.horizontal, 30)
                                .opacity(controller.hintsVisible ? 1 : 0)
                                .accessibilityHidden(!controller.hintsVisible)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: controller.hintsVisible)
                        }
                    }
                    .padding(.top, topInset)
                    .frame(maxWidth: .infinity)
                    .opacity(controller.foregroundVisible ? 1 : 0)
                    .scaleEffect(reduceMotion || controller.foregroundVisible ? 1 : 0.985, anchor: .top)
                    .animation(reduceMotion || controller.showsWithoutOpeningAnimation ? nil : .easeOut(duration: 0.22),
                               value: controller.foregroundVisible)
                }
            }
            .overlay(alignment: .center) {
                if controller.showsVideoPlayer, controller.video.isBili {
                    BilibiliOverlayView(player: controller.video.bili,
                        size: controller.video.bili.miniPlayer?.expandedVideoSize ?? GTARadioMiniPlayer.preferredVideoSize)
                        .id(controller.presentationID)
                        .clipShape(.rect(cornerRadius: 26, style: .continuous))
                        .opacity(GTARadioYouTubePlayer.defaultOverlayOpacity)
                        .allowsHitTesting(false)
                } else if controller.showsVideoPlayer {
                    GTARadioYouTubeView(player: youtube, size: youtube.overlayVideoSize)
                        .id(controller.presentationID)
                        .clipShape(.rect(cornerRadius: 26, style: .continuous))
                        .opacity(GTARadioYouTubePlayer.defaultOverlayOpacity)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if controller.foregroundVisible, !controller.awaitingGuideShortcut {
                    GTAVehicleHUD(dial: dial, onDemand: onDemandPlayback, vehicleControls: controller.vehicleControls,
                                  position: controller.displayedHUDPosition,
                                  wPressed: controller.feedbackKeys.values.contains(.hud),
                                  advance: controller.advanceHUD, select: controller.selectHUDPage,
                                  width: geometry.size.width * 0.225, outputRoutingChanged: {
                            if controller.category == .vehicle { controller.vehicleControls.refreshAudio() }
                        })
                        .overlay(alignment: .topTrailing) {
                            if controller.guideStep == .hud {
                                Capsule().strokeBorder(guideAccent, lineWidth: 2)
                                    .frame(width: geometry.size.width * 0.062, height: geometry.size.width * 0.02)
                                    .allowsHitTesting(false)
                            }
                        }
                        .padding(.trailing, geometry.size.width * 0.017)
                        .padding(.bottom, geometry.size.height * 0.027)
                }
            }
            .overlay(alignment: .bottomLeading) {
                let showsProgramGuide = controller.foregroundVisible
                    && (controller.guideStep == nil || controller.guideStep == .schedule || controller.guideStep == .hud)
                    && !controller.categoryMediaSettling
                    && controller.selectedOnDemandStation != nil
                ZStack(alignment: .bottomLeading) {
                    if showsProgramGuide, let station = controller.selectedOnDemandStation {
                        OnDemandProgramSidebar(station: station,
                                               isActiveStation: onDemandPlayback.activeStationID == station.id, player: controller.video,
                                               width: min(310, geometry.size.width * 0.45),
                                               height: max(0, geometry.size.height - 2 * (topInset + topHeight)),
                                               onOpen: controller.keepOpenForProgramSchedule,
                                               onPlayTrack: { controller.playProgram($0, on: station) },
                                               onListHover: { controller.programListHovered = $0 })
                            .overlay { guideHighlight(.schedule) }
                            .padding(.leading, geometry.size.width * 0.017)
                            .padding(.bottom, geometry.size.height * 0.027)
                            .transition(.opacity)
                    }
                }
                .animation(controller.showsWithoutOpeningAnimation ? nil : .easeInOut(duration: 0.18),
                           value: showsProgramGuide)
                .id(controller.presentationID)
            }
            .foregroundStyle(.white).buttonStyle(VIPlainButtonStyle())
            .focusEffectDisabled()
        }
        .onChange(of: dial.selfRadio.track, initial: true) { _, track in
            if let track, track.isPlaying { lastSelfRadioTrack = track }
        }
        .task(id: controller.externalSelfRadioIsPlaying) {
            guard !controller.externalSelfRadioIsPlaying else { return }
            do { try await Task.sleep(for: .seconds(8)) } catch { return }
            lastSelfRadioTrack = nil
        }
        .onChange(of: canHoldSelfRadioStatus) { _, canHold in
            if !canHold { lastSelfRadioTrack = nil }
        }
    }

    private func categoryControls(sideWidth: CGFloat, sideSpacing: CGFloat,
                                  carouselWidth: CGFloat, rowHeight: CGFloat) -> some View {
        HStack(spacing: sideSpacing) {
            HStack(spacing: 12) {
                categoryRail(rowHeight: rowHeight)
                stationArrow(-1)
            }
            .frame(width: sideWidth, alignment: .trailing)

            Color.clear.frame(width: carouselWidth).allowsHitTesting(false)

            HStack(spacing: 12) {
                stationArrow(1)
                turnOffButton
            }
            .frame(width: sideWidth, alignment: .leading)
        }
        .frame(maxWidth: .infinity)
    }

    private func stationArrow(_ direction: Int) -> some View {
        let isPrevious = direction < 0
        return Button { controller.move(direction) } label: {
            Image(systemName: isPrevious ? "chevron.left" : "chevron.right")
                .font(.system(size: 16, weight: .semibold))
                .viOutlined(width: 0.85)
        }
        .focusable(false).focusEffectDisabled()
        .accessibilityLabel(uiText(isPrevious ? "Previous station" : "Next station"))
        .disabled(controller.itemCount(in: controller.category) == 0)
        .overlay { guideHighlight(controller.category == .vehicle ? .controls : .browse) }
    }

    private var turnOffButton: some View {
        Button { controller.turnOff() } label: {
            HStack(spacing: 6) {
                VIKeyFeedback(keyboardPressed: controller.stopFeedback) { ink in
                    Circle()
                        .fill(.white)
                        .overlay { Circle().strokeBorder(.black, lineWidth: 1.75) }
                        .overlay {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .black))
                                .foregroundStyle(ink)
                        }
                        .frame(width: 25, height: 25)
                }
                    .accessibilityHidden(true)
                Text(uiText("TURN OFF")).viOutlined()
            }.fixedSize()
        }
        .buttonStyle(VIKeyPressStyle())
        .font(.custom("BarlowCondensed-SemiBold", size: 19))
        .focusable(false).focusEffectDisabled()
        .overlay { guideHighlight(.close) }
    }

    private func categoryPage(_ category: VIRadioCategory, size: CGFloat, cardSpacing: CGFloat,
                              width: CGFloat, topHeight: CGFloat) -> some View {
        let cursor = controller.navigation[category]
        let count = controller.itemCount(in: category)
        return VStack(spacing: 18) {
            carousel(category, cursor: cursor, count: count, size: size, spacing: cardSpacing)
                .frame(width: width, height: size + 10)
                .clipped()
                .contentShape(Rectangle())
                .frame(height: topHeight)

            if let index = cursor.index(count: count) {
                stationPosition(index: index, count: count, category: category)
                if category == .vehicle {
                    vehicleDetails(VehicleControl.allCases[index])
                } else if category == .radio {
                    radioStationDetails(controller.stations[index])
                } else if category == .onDemand {
                    let station = controller.onDemandStations[index]
                    VIRadioOnDemandDetails(station: station, failure: onDemandPlayback.failure,
                        playing: isOnDemandPlaying(station.id),
                        starting: (controller.category == .onDemand && controller.isSwitchingStation
                            && onDemandPlayback.activeStationID != station.id)
                            || (onDemandPlayback.state == .starting(stationID: station.id) && onDemandPlayback.wantsToPlay),
                        active: onDemandPlayback.activeStationID == station.id,
                        video: controller.video, retry: { controller.retryOnDemand(station) })
                }
            } else {
                Text(uiText(emptyMessage(in: category)))
                    .font(.custom("BarlowCondensed-SemiBold", size: 26))
                    .viOutlined()
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: category == .vehicle && controller.category == .vehicle && controller.foregroundVisible) {
            if category == .vehicle && controller.category == .vehicle && controller.foregroundVisible {
                await controller.vehicleControls.observe()
            }
        }
        .onReceive(DistributedNotificationCenter.default().publisher(
            for: Notification.Name("com.apple.screenIsLocked"))) { _ in
            refreshVehicleAfterSessionChange(category)
        }
        .onReceive(DistributedNotificationCenter.default().publisher(
            for: Notification.Name("com.apple.screenIsUnlocked"))) { _ in
            refreshVehicleAfterSessionChange(category)
        }
    }

    private func refreshVehicleAfterSessionChange(_ category: VIRadioCategory) {
        guard category == .vehicle, controller.category == .vehicle, controller.foregroundVisible else { return }
        Task { await controller.vehicleControls.refresh() }
    }

    private func emptyMessage(in category: VIRadioCategory) -> String {
        switch category {
        case .vehicle: "UNAVAILABLE"
        case .radio: "ADD A STATION TO GET STARTED"
        case .onDemand: "STATION CATALOG UNAVAILABLE"
        }
    }

    private func isRadioPlaying(_ stationID: String) -> Bool {
        if stationID == Source.selfRadio.id { return controller.externalSelfRadioIsPlaying }
        return dial.source?.id == stationID && dial.playback == .playing
    }

    private func isOnDemandPlaying(_ stationID: String) -> Bool {
        onDemandPlayback.state == .playing(stationID: stationID) && onDemandPlayback.wantsToPlay
    }

    private func carousel(_ category: VIRadioCategory, cursor: VIRadioCursor,
                      count: Int, size: CGFloat, spacing: CGFloat) -> some View {
        let step = size + spacing
        let dimArtwork: Bool
        switch category {
        case .radio:
            let showingSelfRadio = cursor.index(count: count).map { controller.stations[$0].isSelfRadio } == true
            let holdingSelfRadioArtwork = canHoldSelfRadioStatus && lastSelfRadioTrack != nil
            let playing = showingSelfRadio && controller.externalSelfRadioIsPlaying
                || (dial.source?.isSelfRadio == true
                    ? dial.selfRadio.active || holdingSelfRadioArtwork
                    : dial.playback == .playing)
            let handingOffToSelfRadio = dial.source?.isSelfRadio == true
                && cursor.index(count: count).map { controller.stations[$0].isSelfRadio } == true
                && dial.waitingForVISelfRadioAudio
            dimArtwork = !handingOffToSelfRadio && dial.playback != .connecting
                && !playing
        case .onDemand:
            dimArtwork = controller.onDemandArtworkDimmed
        case .vehicle:
            dimArtwork = false
        }
        return VIRadioStationStrip(cursor: cursor, count: count, cardSize: size, step: step) { index, position in
            if category == .vehicle {
                vehicleCard(VehicleControl.allCases[index], selected: position == cursor.position, size: size)
                    .accessibilityHidden(abs(position - cursor.position) > 2)
            } else {
                stationTile(category, index: index, selected: position == cursor.position, size: size, dimArtwork: dimArtwork)
            }
        }
        .animation(stationAnimation, value: cursor.position)
        .id(cursor.placementID)
        .transition(.identity)
        .id(controller.presentationID)
    }

    private func stationTile(_ category: VIRadioCategory, index: Int, selected: Bool,
                             size: CGFloat, dimArtwork: Bool) -> some View {
        let card = stationCard(in: category, at: index)
        return VILogo(id: card.id, title: card.title, image: card.image, usesLiveStyle: category == .radio)
            .equatable()
            .frame(width: size, height: size)
            .overlay {
                if dimArtwork {
                    Rectangle()
                        .fill(Color(rgb: 0x262626).opacity(0.42))
                        .allowsHitTesting(false)
                }
            }
            .overlay {
                Rectangle().stroke(.white.opacity(selected ? 1 : 0.12), lineWidth: selected ? 3 : 1)
            }
            .overlay {
                if selected, category == .radio, controller.guideStep == .confirm {
                    Rectangle().strokeBorder(guideAccent, lineWidth: 4).allowsHitTesting(false)
                }
            }
            .scaleEffect(selected ? 1.055 : 0.97)
            .onTapGesture { controller.click(index, in: category) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(card.title)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { controller.click(index, in: category) }
    }

    private func vehicleCard(_ control: VehicleControl, selected: Bool, size: CGFloat) -> some View {
        VehicleCard(control: control, manager: controller.vehicleControls, selected: selected, size: size) {
            controller.click(control.rawValue, in: .vehicle)
        }
    }

    private func vehicleDetails(_ control: VehicleControl) -> some View {
        VStack(spacing: 3) {
            stationTitle(uiText(control.title))
            VehicleStatusLabel(control: control, manager: controller.vehicleControls)
        }
        .lineLimit(1)
        .frame(maxWidth: 650)
    }

    private func stationCard(in category: VIRadioCategory, at index: Int) ->
        (id: String, title: String, image: CGImage?) {
        if category == .radio {
            let station = controller.stations[index]
            let logo = station.isSelfRadio ? Source.selfRadio.stationArtwork : station.stationArtwork
            return (station.id, station.interfaceTitle, artwork.image(for: logo))
        }
        let station = controller.onDemandStations[index]
        return (station.id, uiText(station.name), onDemandArtwork.image(for: controller.onDemandLogos[index]))
    }

    private func stationPosition(index: Int, count: Int, category: VIRadioCategory) -> some View {
        HStack(spacing: 8) {
            Button { controller.move(-1) } label: {
                keycap(category == .vehicle ? .previous : dial.prefs.viPreviousKey ?? .previous, target: .previous)
            }
            .buttonStyle(VIKeyPressStyle())
            .accessibilityLabel(uiText("Previous station"))
                .frame(maxWidth: .infinity, alignment: .trailing)
            GeometryReader { bar in
                Rectangle().fill(.white.opacity(0.24))
                Rectangle().fill(.white).frame(width: 12)
                    .overlay {
                        Rectangle().stroke(.black, lineWidth: 1.4)
                            .padding(-0.7)
                    }
                    .offset(x: (bar.size.width - 12) * CGFloat(index) / CGFloat(max(1, count - 1)))
                    .animation(stationAnimation, value: index)
                    .id(controller.navigation[category].placementID)
                    .transition(.identity)
            }
            .frame(width: 220, height: 4)
            Button { controller.move(1) } label: {
                keycap(category == .vehicle ? .next : dial.prefs.viNextKey ?? .next, target: .next)
            }
            .buttonStyle(VIKeyPressStyle())
            .accessibilityLabel(uiText("Next station"))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityLabel(category == .vehicle
            ? String(format: uiText("Vehicle slot %lld of %lld"), index + 1, count)
            : "Station \(index + 1) of \(count)")
    }

    private func stationTitle(_ title: String) -> some View {
        Text(title).font(.custom("BarlowCondensed-SemiBold", size: 30).weight(.bold))
            .viOutlined(width: 1.8)
    }

    private func radioStationDetails(_ selected: Source) -> some View {
        let playing = isRadioPlaying(selected.id)
        let retainedTrack = selected.isSelfRadio && canHoldSelfRadioStatus ? lastSelfRadioTrack : nil
        let selfRadioTrack = dial.selfRadio.track ?? retainedTrack
        let loading = (selected.id == dial.source?.id && dial.playback == .connecting)
            || (controller.category == .radio && controller.isSwitchingStation && !isRadioPlaying(selected.id))
        return VStack(spacing: 3) {
            stationTitle(selected.interfaceTitle.uppercased())
                .overlay(alignment: .leading) {
                    if dial.prefs.favorites.contains(where: { $0.id == selected.id }) {
                        Image(systemName: "star.fill")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(Color(rgb: 0xF7C76A))
                            .frame(width: 18)
                            .offset(x: -28)
                            .accessibilityLabel(uiText("Favorite station"))
                    }
                }
                .overlay(alignment: .trailing) {
                    if loading {
                        VIStationLoadingIndicator()
                    }
                }
            if playing || retainedTrack != nil {
                let detail = selected.isSelfRadio ? selfRadioTrack?.display ?? dial.selfRadio.displayDetail
                    : selected.id == dial.source?.id ? dial.track : ""
                if !detail.isEmpty {
                    let song = TrackDisplayInfo.parse(detail,
                        matchedTitle: selected.isSelfRadio ? selfRadioTrack?.title : dial.matchedSong?.title,
                        matchedArtist: selected.isSelfRadio ? selfRadioTrack?.artist : dial.matchedSong?.artist)
                    trackDetails(title: song.title, artist: song.artist)
                } else if !selected.isSelfRadio {
                    Text(uiText("LIVE RADIO"))
                        .font(.custom("BarlowCondensed-SemiBold", size: 21))
                        .viOutlined(foreground: .white.opacity(0.85))
                }
                if selected.isSelfRadio, playing, dial.selfRadio.muted || detail.isEmpty {
                    let status = dial.selfRadio.displayStatus
                    Text(uiText(status.uppercased()))
                        .font(.custom("BarlowCondensed-SemiBold", size: detail.isEmpty ? 21 : 14))
                        .viOutlined(foreground: .white.opacity(0.85))
                }
            } else if !loading {
                stationOffStatus()
            }
        }.lineLimit(2).multilineTextAlignment(.center).frame(maxWidth: 650)
    }

    private func categoryRail(rowHeight: CGFloat) -> some View {
        let markerWidth: CGFloat = 36
        let borderWidth: CGFloat = 2.25
        let endpoint = Circle()
            .fill(.white)
            .overlay { Circle().strokeBorder(.black, lineWidth: borderWidth - 0.5) }
            .frame(width: 18, height: 18)
        let arrow = Image(systemName: "triangle.fill")
            .font(.system(size: 6, weight: .semibold))

        return VStack(alignment: .trailing, spacing: 0) {
            ForEach(VIRadioCategory.allCases) { category in
                Button { controller.selectCategory(category) } label: {
                    Text(uiText(category.title))
                        .font(.custom("BarlowCondensed-SemiBold", size: 25))
                        .viOutlined(width: viTitleOutlineWidth)
                        .scaleEffect(controller.category == category ? 1.10 : 1, anchor: .trailing)
                        .animation(categoryAnimation, value: controller.category)
                        .frame(height: rowHeight)
                        .contentShape(Rectangle())
                }
                .overlay {
                    if category == .vehicle { guideHighlight(.vehicle) }
                    if category == .onDemand { guideHighlight(.onDemand) }
                }
                .accessibilityAddTraits(controller.category == category ? .isSelected : [])
            }
        }
        .padding(.trailing, markerWidth + 10)
        .background(alignment: .trailing) {
            ZStack {
                Capsule()
                    .fill(.white.opacity(0.65))
                    .frame(width: 4, height: rowHeight * 2)
                VStack(spacing: 0) {
                    ForEach(VIRadioCategory.allCases) { _ in
                        endpoint.frame(height: rowHeight)
                    }
                }
                Circle()
                    .fill(.white)
                    .overlay { Circle().strokeBorder(.black, lineWidth: borderWidth) }
                    .overlay {
                        VStack(spacing: -2.5) {
                            arrow
                            Text("R").font(.system(size: 17, weight: .heavy))
                            arrow.rotationEffect(.degrees(180))
                        }
                        .foregroundStyle(.black)
                    }
                    .frame(width: markerWidth, height: markerWidth)
                    .offset(y: CGFloat(controller.category.rawValue - VIRadioCategory.radio.rawValue) * rowHeight)
                    .animation(categoryAnimation, value: controller.category)
            }
            .frame(width: markerWidth)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .fixedSize()
    }

    private var shortcutPrompt: some View {
        let binding = dial.prefs.viShortcut ?? VIShortcut()
        let hasShortcut = dial.prefs.viEnabled != false
        let key = binding.sameKey(as: VIShortcut()) ? "⌥ Q" : binding.label
        return VStack(spacing: 14) {
            Text(hasShortcut ? key : "VI Radio")
                .font(.system(size: 78, weight: .semibold, design: .rounded))
                .accessibilityLabel(hasShortcut && binding.sameKey(as: VIShortcut()) ? "Option Q" : key)
            Text(uiText(hasShortcut ? "Press to open VI Radio" : "Open VI Radio to continue"))
                .font(.system(size: 23, weight: .medium))
            HStack(spacing: 18) {
                Button(uiText("Skip practice")) { controller.dismiss(commit: false) }
                    .foregroundStyle(.white.opacity(0.72))
                Button(uiText("Open VI Radio")) { controller.beginTutorialPractice() }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.white.opacity(0.14), in: Capsule())
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.64))
    }

    @ViewBuilder private func guideHighlight(_ step: VIRadioGuideStep) -> some View {
        if controller.guideStep == step {
            Capsule().strokeBorder(guideAccent, lineWidth: 1.5)
                .padding(-6)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func guide(_ step: VIRadioGuideStep) -> some View {
        VStack(spacing: 6) {
            Text("3/4 · VI Radio · \(InterfaceLanguage.isChinese ? "练习" : "Practice") \(step.rawValue)/\(VIRadioGuideStep.allCases.count)")
                .font(.caption.weight(.semibold))
                .foregroundStyle(guideAccent)
            Text(step.copy.title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(step.copy.instruction)
                .frame(maxWidth: 360)
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.84))
                .multilineTextAlignment(.center)
            if step == .browse {
                let shortcut = (dial.prefs.viShortcut ?? VIShortcut()).label
                Text(dial.prefs.viEnabled == false
                     ? "Open it again from the View menu."
                     : "\(dial.prefs.viToggleMode == true ? "Press" : "Hold") \(shortcut) to open VI Radio anytime.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.76))
            }
            Button(uiText("Exit Practice")) { controller.dismiss(commit: false) }
                .font(.caption)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(.white.opacity(0.12), in: Capsule())
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.black.opacity(0.88), in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(guideAccent.opacity(0.55)) }
    }

    private func keycap(_ shortcut: VIShortcut, target: VIKeyTarget) -> some View {
        VIKeyFeedback(keyboardPressed: controller.feedbackKeys.values.contains(target)) { ink in
            Group {
                if shortcut.sameKey(as: .next) {
                    Path { path in
                        path.move(to: CGPoint(x: 1, y: 5))
                        path.addLine(to: CGPoint(x: 11, y: 5))
                        path.move(to: CGPoint(x: 7, y: 1))
                        path.addLine(to: CGPoint(x: 11, y: 5))
                        path.addLine(to: CGPoint(x: 7, y: 9))
                        path.move(to: CGPoint(x: 12, y: 1))
                        path.addLine(to: CGPoint(x: 12, y: 9))
                    }
                    .stroke(ink, style: StrokeStyle(lineWidth: 1.55, lineCap: .round, lineJoin: .round))
                    .frame(width: 13, height: 10)
                } else {
                    Text(shortcut.label)
                        .font(.system(size: 10, weight: .bold))
                }
            }
                .foregroundStyle(ink)
                .padding(.horizontal, 6)
                .frame(minWidth: 22, minHeight: 16)
                .background(.white, in: Capsule())
                .overlay { Capsule().strokeBorder(.black, lineWidth: 1.5) }
                .contentShape(Rectangle())
        }
            .accessibilityHidden(true)
    }
}

// Keep all three pages mounted so a rapid reversal can continue from the current offset.
private struct VICategoryPages: Layout {
    var selection: CGFloat

    var animatableData: CGFloat {
        get { selection }
        set { selection = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let pageProposal = ProposedViewSize(width: proposal.width, height: nil)
        let sizes = subviews.map { $0.sizeThatFits(pageProposal) }
        return CGSize(width: proposal.width ?? sizes.map(\.width).max() ?? 0,
                      height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let pageProposal = ProposedViewSize(width: bounds.width, height: nil)
        for (index, subview) in subviews.enumerated() {
            let offset = (CGFloat(index) - selection) * bounds.height
            subview.place(at: CGPoint(x: bounds.minX, y: bounds.minY + offset), anchor: .topLeading,
                          proposal: pageProposal)
        }
    }
}

private let viTitleOutlineWidth: CGFloat = 1.25

extension View {
    func viOutlined(width: CGFloat = 1.55, foreground: Color = .white) -> some View {
        self.foregroundStyle(foreground)
            .background {
                ZStack {
                    ForEach(0..<8) { direction in
                        let angle = CGFloat(direction) * .pi / 4
                        self.foregroundStyle(.black)
                            .offset(x: width * cos(angle), y: width * sin(angle))
                    }
                }
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            }
    }
}

private struct VehicleCard: View {
    let control: VehicleControl
    @ObservedObject var manager: VehicleControlManager
    let selected: Bool
    let size: CGFloat
    let select: () -> Void

    var body: some View {
        let state = manager.states[control] ?? .unavailable
        let symbols = control.symbols(for: state)
        let symbol = VehicleSymbol.resolve(symbols)
        Rectangle()
            .fill(VIRadioPanelColor.header)
            .overlay {
                Image(systemName: symbol)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: size * 0.35, weight: .medium))
                    .foregroundStyle(manager.error == control ? VehicleControlState.error.color : state.color)
            }
            .overlay { Rectangle().strokeBorder(.white.opacity(selected ? 1 : 0.12), lineWidth: selected ? 3 : 1) }
            .frame(width: size, height: size)
            .contentShape(Rectangle())
            .onTapGesture(perform: select)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(uiText(control.title))
            .accessibilityValue(uiText(state.title))
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { select() }
    }
}

private struct VehicleStatusLabel: View {
    let control: VehicleControl
    @ObservedObject var manager: VehicleControlManager

    var body: some View {
        let state = manager.error == control ? .error : manager.states[control] ?? .unavailable
        Text(uiText(manager.pending == control ? "WORKING…" : state.title))
            .font(.custom("BarlowCondensed-SemiBold", size: 21))
            .viOutlined(foreground: state.color)
            .frame(height: 26)
            .help(uiText(help(for: state)))
    }

    private func help(for state: VehicleControlState) -> String {
        switch control {
        case .headlights: "Automatic uses the macOS Displays setting “Automatically adjust brightness”."
        case .interiorLights: "Automatic uses the macOS Keyboard setting “Adjust keyboard brightness in low light”."
        case .vehicleLock where state == .unavailable: "Screen locking requires an active local macOS session."
        default: state.title
        }
    }
}

@MainActor
private enum VehicleSymbol {
    private static var resolved: [[String]: String] = [:]

    static func resolve(_ candidates: [String]) -> String {
        if let name = resolved[candidates] { return name }
        let name = candidates.first { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil } ?? "circle"
        resolved[candidates] = name
        return name
    }
}

private struct VIRadioStationStrip<Card: View>: View {
    let cursor: VIRadioCursor
    let count: Int
    let cardSize: CGFloat
    let step: CGFloat
    @ViewBuilder let card: (Int, Int) -> Card
    @State private var settledPosition: Int?

    var body: some View {
        let slots = settledPosition == cursor.position
            ? (cursor.position - 4)...(cursor.position + 4) : cursor.retainedSlots
        VIRadioStationStripLayout(position: CGFloat(cursor.position), cardSize: cardSize, step: step) {
            if count > 0 {
                ForEach(slots, id: \.self) { slot in
                    if let index = cursor.index(count: count, offset: slot - cursor.position) {
                        card(index, slot)
                            .layoutValue(key: VIRadioStationSlot.self, value: slot)
                            .transition(.identity)
                    }
                }
            }
        }
        .task(id: cursor.position) {
            settledPosition = nil
            do { try await Task.sleep(for: .milliseconds(450)) } catch { return }
            settledPosition = cursor.position
        }
    }
}

private struct VIRadioStationSlot: LayoutValueKey {
    static let defaultValue = 0
}

private struct VIRadioStationStripLayout: Layout {
    var position: CGFloat
    let cardSize: CGFloat
    let step: CGFloat

    var animatableData: CGFloat {
        get { position }
        set { position = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: cardSize, height: cardSize)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let cardProposal = ProposedViewSize(width: cardSize, height: cardSize)
        for subview in subviews {
            let offset = (CGFloat(subview[VIRadioStationSlot.self]) - position) * step
            subview.place(at: CGPoint(x: bounds.midX + offset, y: bounds.midY),
                          anchor: .center, proposal: cardProposal)
        }
    }
}

private struct VILogo: View, Equatable {
    let id: String
    let title: String
    let image: CGImage?
    let usesLiveStyle: Bool
    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.title == rhs.title && lhs.image === rhs.image && lhs.usesLiveStyle == rhs.usesLiveStyle
    }

    private var placeholderColor: Color {
        let hash = id.utf8.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1) }
        return Color(hue: Double(hash % 360) / 360, saturation: 0.28, brightness: 0.23)
    }
    var body: some View {
        ZStack {
            if let image {
                if usesLiveStyle {
                    StationArtworkBacking(edges: StationArtworkEdgeColors.forLandscapeImage(image))
                }
                Image(decorative: image, scale: 1)
                    .allowedDynamicRange(.standard)
                    .resizable()
                    .scaledToFit()
            } else {
                placeholderColor
                Text(usesLiveStyle ? title.uppercased() : title)
                    .font(.custom("BarlowCondensed-SemiBold", size: 23))
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(usesLiveStyle ? 1 : 0.55)
                    .padding(10)
            }
        }
        .clipped()
    }
}

struct VIShortcutRecorder: NSViewRepresentable {
    @Binding var shortcut: VIShortcut
    var navigation = false
    var applicationShortcut = false
    @MainActor static var isRecording = false
    func makeNSView(context: Context) -> Recorder {
        let view = Recorder(); view.navigation = navigation; view.applicationShortcut = applicationShortcut; view.value = shortcut
        view.change = { shortcut = $0 }; return view
    }
    func updateNSView(_ view: Recorder, context: Context) {
        view.value = shortcut
        if !view.recording { view.title = shortcut.label }
        view.navigation = navigation
        view.applicationShortcut = applicationShortcut
        view.change = { shortcut = $0 }
    }
    final class Recorder: NSButton {
        var change: ((VIShortcut) -> Void)?
        var navigation = false
        var applicationShortcut = false
        var value = VIShortcut()
        var recording = false
        private var capsState = false
        override var acceptsFirstResponder: Bool { true }
        override init(frame: NSRect) { super.init(frame: frame); bezelStyle = .rounded; target = self; action = #selector(begin) }
        required init?(coder: NSCoder) { fatalError() }
        @objc private func begin() {
            VIRadioController.shared.suspendShortcut()
            recording = true; VIShortcutRecorder.isRecording = true
            capsState = NSEvent.modifierFlags.contains(.capsLock)
            title = navigation ? "Press a key…" : "Press a shortcut…"; window?.makeFirstResponder(self)
        }
        private func finish(_ key: VIShortcut? = nil) {
            recording = false; VIShortcutRecorder.isRecording = false
            if let key { change?(key) }
            title = (key ?? value).label
            VIRadioController.shared.restoreShortcut()
        }
        override func resignFirstResponder() -> Bool {
            if recording { finish() }
            return super.resignFirstResponder()
        }
        override func flagsChanged(with event: NSEvent) {
            guard recording, navigation, event.keyCode == 57 else { super.flagsChanged(with: event); return }
            let state = event.modifierFlags.contains(.capsLock)
            if state != capsState { finish(.capsLock) }
        }
        override func keyDown(with event: NSEvent) {
            guard recording else { super.keyDown(with: event); return }
            if event.keyCode == 53 { finish(); return }
            let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
            let modifiers = VIShortcut.modifiers(from: event)
            let chars = event.charactersIgnoringModifiers ?? ""
            let isCharacter = chars.count == 1 && chars.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) }
            if applicationShortcut {
                guard isCharacter || [36, 48, 49, 50, 47, 123, 124, 125, 126].contains(event.keyCode) else { NSSound.beep(); return }
            } else if navigation {
                // Fixed confirmation, cancellation and arrow keys remain available.
                guard isCharacter || [48, 50].contains(event.keyCode),
                      ![36, 49, 76].contains(event.keyCode) else { NSSound.beep(); return }
            } else {
                guard !flags.intersection([.command, .option, .control]).isEmpty, isCharacter,
                      !(flags.contains(.command) && flags.intersection([.option, .control]).isEmpty) else { NSSound.beep(); return }
            }
            let names: [UInt16: String] = [36: "Return", 48: "Tab", 49: "Space", 50: "`", 47: ".", 123: "←", 124: "→", 125: "↓", 126: "↑"]
            let key = names[event.keyCode] ?? chars.uppercased()
            let label = (flags.contains(.control) ? "⌃" : "") + (flags.contains(.option) ? "⌥" : "") + (flags.contains(.shift) ? "⇧" : "") + (flags.contains(.command) ? "⌘" : "") + key
            finish(VIShortcut(keyCode: UInt32(event.keyCode), modifiers: modifiers, label: label))
        }
        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if recording { keyDown(with: event); return true }
            return super.performKeyEquivalent(with: event)
        }
    }
}

struct VIRadioSettings: View {
    @ObservedObject var dial: DialState
    @ObservedObject private var controller = VIRadioController.shared
    @State private var keyError = ""
    private func percentageSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double> = 0...1) -> some View {
        RadioDialSettingsRow(title) {
            HStack(spacing: 10) {
                Slider(value: value, in: range)
                .frame(maxWidth: 190)
                .accessibilityLabel(title)
                Text(value.wrappedValue.formatted(.percent.precision(.fractionLength(0))))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 38, alignment: .trailing)
            }
        }
    }

    private func saveNavigation(_ key: VIShortcut, previous: Bool) {
        if key.keyCode == UInt32(VIRadioController.hudPageKey), key.modifiers & ~UInt32(shiftKey) == 0 {
            keyError = "W is reserved for Vehicle HUD pages."
            return
        }
        let other = previous ? (dial.prefs.viNextKey ?? .next) : (dial.prefs.viPreviousKey ?? .previous)
        guard !key.sameKey(as: other), !key.sameKey(as: dial.prefs.viShortcut ?? VIShortcut()),
              !(key.keyCode == 48 && key.modifiers == UInt32(shiftKey)) else {
            keyError = "That key is already in use. Choose another key."
            return
        }
        keyError = ""
        if previous { dial.prefs.viPreviousKey = key } else { dial.prefs.viNextKey = key }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            RadioDialSettingsGroup(uiText("Behavior and Playback")) {
                RadioDialSettingsToggle(uiText("Enable global shortcut"), isOn: Binding(get: { dial.prefs.viEnabled ?? true }, set: { dial.prefs.viEnabled = $0 }))
                RadioDialSettingsRow(uiText("Shortcut")) {
                    HStack {
                        VIShortcutRecorder(shortcut: Binding(get: { dial.prefs.viShortcut ?? VIShortcut() }, set: { key in
                            if key.keyCode == UInt32(VIRadioController.hudPageKey) {
                                keyError = "Choose an opening shortcut that does not use W."
                            } else if key.sameKey(as: dial.prefs.viPreviousKey ?? .previous) || key.sameKey(as: dial.prefs.viNextKey ?? .next) || AppShortcutAction.allCases.contains(where: { key.sameKey(as: $0.binding(in: dial.prefs.shortcuts)) }) {
                                keyError = "That key is already assigned to navigation."
                            } else { keyError = ""; dial.prefs.viShortcut = key }
                        })).frame(width: 145, height: 28)
                        Button(uiText("Reset")) { dial.prefs.viShortcut = nil; keyError = "" }
                            .accessibilityLabel(uiText("Reset opening shortcut"))
                    }
                }
                RadioDialSettingsPicker(uiText("Open the selector"), selection: Binding(get: { dial.prefs.viToggleMode ?? false }, set: { dial.prefs.viToggleMode = $0 })) {
                    Text(uiText("While holding the shortcut")).tag(false)
                    Text(uiText("Toggle with the shortcut")).tag(true)
                }
                RadioDialSettingsPicker(uiText("Station switching"), selection: Binding(get: { dial.prefs.viImmediatePlayback ?? true }, set: { dial.prefs.viImmediatePlayback = $0 })) {
                    Text(uiText("Play immediately")).tag(true)
                    Text(uiText("Wait for confirmation")).tag(false)
                }
                RadioDialSettingsToggle(uiText("Shortcut hints"), detail: uiText("Show after 5 seconds of inactivity."),
                       isOn: Binding(get: { dial.prefs.viShowIdleHints ?? false }, set: { dial.prefs.viShowIdleHints = $0 }))
                VIVideoSourcePicker(dial: dial)
                RadioDialSettingsToggle(uiText("Show progress in Now Playing"), detail: uiText("Includes the current time and duration for On Demand."),
                       isOn: Binding(get: { dial.prefs.viOnDemandShowsSystemProgress ?? false },
                                     set: { dial.prefs.viOnDemandShowsSystemProgress = $0 }))
            }
            RadioDialSettingsGroup(uiText("Video Mini Player")) {
                if dial.prefs.viVideoSource == .bilibili {
                    RadioDialSettingsToggle(uiText("Show Bilibili capsule and mini player"),
                        isOn: Binding(get: { dial.prefs.viBilibiliShowsMiniPlayer ?? false },
                                      set: { dial.prefs.viBilibiliShowsMiniPlayer = $0 }))
                }
                Text(uiText("YouTube’s developer policies require a visible video player, so the side capsule and mini player can’t be disabled for YouTube."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                percentageSlider(uiText("Expanded opacity"),
                    value: Binding(get: { dial.prefs.viMiniPlayerOpacity ?? GTARadioMiniPlayer.defaultOpacity },
                                   set: { dial.prefs.viMiniPlayerOpacity = ($0 * 100).rounded() / 100 }))
            }
            RadioDialSettingsGroup(uiText("Station Navigation")) {
                RadioDialSettingsRow(uiText("Previous station")) {
                    HStack {
                        VIShortcutRecorder(shortcut: Binding(get: { dial.prefs.viPreviousKey ?? .previous }, set: { saveNavigation($0, previous: true) }), navigation: true).frame(width: 145, height: 28)
                        Button(uiText("Reset")) { dial.prefs.viPreviousKey = nil; keyError = "" }
                            .accessibilityLabel(uiText("Reset previous station key"))
                    }
                }
                RadioDialSettingsRow(uiText("Next station")) {
                    HStack {
                        VIShortcutRecorder(shortcut: Binding(get: { dial.prefs.viNextKey ?? .next }, set: { saveNavigation($0, previous: false) }), navigation: true).frame(width: 145, height: 28)
                        Button(uiText("Reset")) { dial.prefs.viNextKey = nil; keyError = "" }
                            .accessibilityLabel(uiText("Reset next station key"))
                    }
                }
                if !keyError.isEmpty { Text(uiText(keyError)).font(.caption).foregroundStyle(.orange) }
            }
            RadioDialSettingsGroup(uiText("Background")) {
                percentageSlider(uiText("Blur strength"),
                    value: Binding(get: { dial.prefs.viBackgroundStrength ?? VIRadioBackdrop.defaultStrength },
                                   set: { dial.prefs.viBackgroundStrength = $0 }))
                percentageSlider(uiText("Darkness"),
                    value: Binding(get: { dial.prefs.viBackgroundDarkness ?? VIRadioBackdrop.defaultDarkness },
                                   set: { dial.prefs.viBackgroundDarkness = $0 }), range: 0...0.8)
                let previewTitle = uiText("VI RADIO · LIVE PREVIEW")
                VIRadioBackdropPreview(strength: dial.prefs.viBackgroundStrength ?? VIRadioBackdrop.defaultStrength,
                                       darkness: dial.prefs.viBackgroundDarkness ?? VIRadioBackdrop.defaultDarkness,
                                       title: previewTitle)
                    .id(previewTitle)
                    .frame(height: 80).clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityLabel(uiText("Live background preview"))
                Button(uiText("Reset background")) {
                    dial.prefs.viBackgroundStrength = nil
                    dial.prefs.viBackgroundDarkness = nil
                }
            }
            RadioDialSettingsGroup(uiText("Help")) {
                Text(uiText("Click a shortcut to change it.\nUp / Down or vertical swipe: category · Left / Right or sideways swipe: stations\nSpace: play or pause · Return: play · Escape: close · Turn Off: pause and close"))
                    .font(.caption).foregroundStyle(.secondary)
                if (dial.prefs.viPreviousKey ?? .previous).keyCode == 57 || (dial.prefs.viNextKey ?? .next).keyCode == 57 {
                    Text(uiText("Caps Lock retains its macOS keyboard behavior.")).font(.caption).foregroundStyle(.secondary)
                }
                if controller.shortcutUnavailable {
                    Text(uiText("Shortcut unavailable. Choose another combination.")).font(.caption).foregroundStyle(.orange)
                }
                if dial.prefs.viEnabled != false, let failure = controller.volumeTapFailure, failure != .permission {
                    Text(uiText(failure.message)).font(.caption).foregroundStyle(.secondary)
                }
                Button(uiText("Open VI radio")) {
                    controller.show()
                }
            }
        }
    }
}


private func stationOffStatus() -> some View {
    Text(uiText("OFF"))
        .font(.custom("BarlowCondensed-SemiBold", size: 21))
        .viOutlined(foreground: Color(rgb: 0xBBBBBB))
}

private func trackDetails(title: String, artist: String) -> some View {
    VStack(spacing: 0) {
        Text(title.uppercased())
            .font(.custom("BarlowCondensed-SemiBold", size: 21))
            .viOutlined()
        if !artist.isEmpty {
            Text(artist.uppercased())
                .font(.custom("BarlowCondensed-SemiBold", size: 21))
                .viOutlined()
        }
    }
}


private struct VIRadioOnDemandDetails: View {
    let station: GTARadioStation
    let failure: GTARadioPlaybackManager.Failure?
    let playing: Bool
    let starting: Bool
    let active: Bool
    @ObservedObject var video: OnDemandPlayer
    let retry: () -> Void

    private var loading: Bool { !video.unavailable(station) && (starting || (active && video.isBuffering)) }

    var body: some View {
        VStack(spacing: 3) {
            Text(uiText(station.name))
                .font(.custom("BarlowCondensed-SemiBold", size: 30).weight(.bold))
                .viOutlined(width: 1.8)
                .overlay(alignment: .trailing) {
                    if loading { VIStationLoadingIndicator() }
                }
            if let detail = video.unavailable(station) ? "Not Yet Available" : stationFailure?.message {
                Text(uiText(detail))
                    .font(.custom("BarlowCondensed-SemiBold", size: 21))
                    .viOutlined(foreground: .white.opacity(0.85))
            } else if playing {
                if let track = video.currentTrack {
                    trackDetails(title: track.title,
                                 artist: track.artist)
                } else if let detail = station.description {
                    Text(detail)
                        .font(.custom("BarlowCondensed-SemiBold", size: 21))
                        .viOutlined(foreground: .white.opacity(0.85))
                }
            } else if !loading {
                stationOffStatus()
            }
            if stationFailure != nil, let url = video.isBili ? BilibiliPlaybackEngine.source(station.id)?.url : station.sources.first(where: { $0.type == .youtube })?.url {
                HStack(spacing: 16) {
                    Button(action: retry) {
                        Text(uiText("Retry"))
                            .viOutlined()
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(VIPlainButtonStyle())
                    Link(destination: url) { Text(uiText(video.isBili ? "Open on Bilibili" : "Open on YouTube")).viOutlined() }
                }
                .font(.custom("BarlowCondensed-SemiBold", size: 18))
            }
        }
        .lineLimit(2)
        .multilineTextAlignment(.center)
        .frame(maxWidth: 650)
    }

    private var stationFailure: GTARadioPlaybackManager.Failure? {
        failure?.stationID == station.id ? failure : nil
    }
}

private struct VIStationLoadingIndicator: View {
    var body: some View {
        VIRadioLoadingRing()
            .frame(width: 18, height: 18)
            .offset(x: 28)
            .accessibilityLabel(uiText("Loading station"))
    }
}

private struct VIPlainButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.65 : 1)
            .focusable(false)
            .focusEffectDisabled()
    }
}

struct VIVideoSourcePicker: View {
    static var sourceNote: String {
        InterfaceLanguage.isChinese
            ? "哔哩哔哩的电台音源暂不完整，部分电台只有音乐，没有主持人串场。"
            : "Some Bilibili stations only have music because recordings with the host are not yet available."
    }

    @ObservedObject var dial: DialState

    var body: some View {
        RadioDialSettingsRow(uiText("VI RADIO Video Source"), detail: Self.sourceNote) {
            Picker(uiText("VI RADIO Video Source"),
                   selection: Binding(get: { dial.prefs.viVideoSource ?? .youtube }, set: { dial.prefs.viVideoSource = $0 })) {
                Text("YouTube").tag(VIVideoSource.youtube)
                Text("Bilibili").tag(VIVideoSource.bilibili)
            }
            .labelsHidden()
            .fixedSize(horizontal: true, vertical: false)
        }
    }
}
