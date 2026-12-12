import AppKit
import Combine
import SwiftUI
import WebKit

@MainActor
final class GTARadioYouTubePlayer: NSObject, ObservableObject, GTARadioPlaybackAdapter, WKScriptMessageHandler, WKUIDelegate {
    struct Timeline {
        let position: Double
        let duration: Double
    }

    enum Command: String { case play, pause, seek }

    @Published private(set) var currentTrack: GTARadioTrack?
    @Published private(set) var view: GTARadioYouTubeWebView?
    private(set) var timeline: Timeline?
    private(set) var programStart: Int?
    let timelineChanged = PassthroughSubject<Void, Never>()
    @Published private(set) var tracks: GTARadioTrackList?
    private var trackLists: [String: GTARadioTrackList] = [:]
    private var recentPositions: [String: (position: Double, leftAt: ContinuousClock.Instant)] = [:]
    private struct DailyProgress: Codable {
        let videoID: String
        let day: Date
        var position: Double?
    }

    private static let progressKey = "onDemandDailyProgress"
    private lazy var dailyProgress: [String: DailyProgress] = {
        guard let data = AppData.data(forKey: Self.progressKey) else { return [:] }
        return (try? JSONDecoder().decode([String: DailyProgress].self, from: data)) ?? [:]
    }()
    private var progressStationID: String?

    private func storeDailyProgress() {
        if let data = try? JSONEncoder().encode(dailyProgress) {
            AppData.set(data, forKey: Self.progressKey)
        }
    }

    private func dailySession(for stationID: String, videoID: String) -> DailyProgress? {
        guard let progress = dailyProgress[stationID], progress.videoID == videoID,
              Calendar.current.isDateInToday(progress.day) else { return nil }
        return progress
    }

    func prepareDailyProgress(for stationID: String, enable: Bool) {
        progressStationID = stationID
        enablesDailyProgress = enable
    }

    func enableDailyProgressForCurrentVideo() -> Double? {
        guard let stationID = progressStationID, let id = view?.videoID else { return nil }
        enableDailyProgress(for: stationID, videoID: id)
        return dailySession(for: stationID, videoID: id)?.position
    }

    private var enablesDailyProgress = false

    private func enableDailyProgress(for stationID: String, videoID: String) {
        guard dailySession(for: stationID, videoID: videoID) == nil else { return }
        dailyProgress[stationID] = DailyProgress(videoID: videoID, day: Date(), position: nil)
        storeDailyProgress()
    }

    private func saveDailyPosition(_ position: Double?) {
        guard let stationID = progressStationID, let id = view?.videoID,
              var progress = dailySession(for: stationID, videoID: id),
              let position, position.isFinite, position >= 0, progress.position != position else { return }
        progress.position = position
        dailyProgress[stationID] = progress
        storeDailyProgress()
    }

    private var preparedView: GTARadioYouTubeWebView?
    private var preparation: Task<Void, Never>?
    private lazy var dataStore = WKWebsiteDataStore.nonPersistent()
    private lazy var html = Bundle.main.url(forResource: "youtube-player", withExtension: "html", subdirectory: "GTARadio")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
    private var startResult: CheckedContinuation<Void, Error>?
    private var timeout: Task<Void, Never>?
    private var connectionCheck: Task<Void, Never>?
    private var connectionFailed = false
    private var playerReady = false
    private static let connectionMessage = "Unable to connect to YouTube"
    @Published private(set) var isBuffering = false

    private static let connectionSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 6
        config.httpShouldSetCookies = false
        return URLSession(configuration: config)
    }()
    #if DEBUG
    private var startupBegan: TimeInterval?
    #endif
    private var embedOrigin: URL? {
        Bundle.main.bundleIdentifier.flatMap { URL(string: "https://\($0.lowercased())/") }
    }
    var onPlaybackChanged: ((Bool) -> Void)?
    var onPauseRequested: (() -> Void)?
    var onResumeRequested: (() -> Void)?
    private var userPaused = false
    private enum PlayerState: Int { case ended = 0, playing, paused, buffering, cued }
    private var playerState: PlayerState?
    @Published private(set) var edgeStatus: OnDemandEdgeStatus = .stopped {
        didSet { updateEdgePlayback() }
    }
    private var edgeSoundEnabled = false
    private var localRadioAudible = false
    private var edgeStation: (id: String, logo: URL?)?

    func selectEdgeStation(_ id: String, logo: URL?) {
        edgeStation = (id, logo)
        miniPlayer?.edgeHandle.selectStation(id, logo: logo)
        edgeStatus = .loading
    }

    func setLocalRadioAudible(_ value: Bool) {
        guard localRadioAudible != value else { return }
        localRadioAudible = value
        updateEdgePlayback()
    }

    private func updateEdgePlayback() {
        miniPlayer?.edgeHandle.setPlayback(edgeStatus, captureAllowed: edgeSoundEnabled && !localRadioAudible)
    }
    private var canPauseFromMiniPlayer: Bool {
        !userPaused && (playerState == .playing || playerState == .buffering || startResult != nil || view == nil)
    }
    private var miniPlayer: GTARadioMiniPlayer?
    private var prefersExpandedMiniPlayer = false

    var overlayVideoSize: NSSize { miniPlayer?.expandedVideoSize ?? GTARadioMiniPlayer.preferredVideoSize }
    var miniPlayerVisible: Bool { miniPlayer?.isVisible == true }

    static let defaultOverlayOpacity = 0.001
    private var overlayOpacity = GTARadioYouTubePlayer.defaultOverlayOpacity

    func setOverlayOpacity(_ opacity: Double) {
        guard overlayOpacity != opacity else { return }
        overlayOpacity = opacity
        view?.overlayOpacity = opacity
    }

    private var miniPlayerOpacity = GTARadioMiniPlayer.defaultOpacity
    private var miniPlayerStowedOpacity = GTARadioMiniPlayer.defaultStowedOpacity

    func setMiniPlayerOpacity(expanded: Double, stowed: Double) {
        guard miniPlayerOpacity != expanded || miniPlayerStowedOpacity != stowed else { return }
        miniPlayerOpacity = expanded
        miniPlayerStowedOpacity = stowed
        miniPlayer?.setOpacity(expanded: expanded, stowed: stowed)
    }

    func showMiniPlayer(on screen: NSScreen?) {
        let panel = miniPlayer ?? GTARadioMiniPlayer()
        miniPlayer = panel
        if let edgeStation { panel.edgeHandle.selectStation(edgeStation.id, logo: edgeStation.logo) }
        updateEdgePlayback()
        panel.onVideoVisibilityChange = { [weak self] in self?.view?.updateVisibility() }
        panel.onToggle = { [weak self] in
            guard let self else { return }
            if canPauseFromMiniPlayer { onPauseRequested?() }
            else { send(.play) }
        }
        panel.playing = canPauseFromMiniPlayer
        panel.setOpacity(expanded: miniPlayerOpacity, stowed: miniPlayerStowedOpacity)
        panel.present(on: screen, compact: !panel.isVisible && !prefersExpandedMiniPlayer)
        if let view, view.superview !== panel.videoHost {
            view.move(to: panel.videoHost, resumeIfInterrupted: !userPaused)
        }
    }

    func attachToOverlay(_ host: NSView, web: GTARadioYouTubeWebView) {
        guard view === web, let window = host.window, window.isVisible, !window.ignoresMouseEvents, web.superview !== host else { return }
        web.move(to: host, resumeIfInterrupted: miniPlayerVisible && !userPaused)
        #if DEBUG
        NSLog("VI RADIO video attached at %.0f × %.0f pt", web.bounds.width, web.bounds.height)
        #endif
        if let miniPlayer, miniPlayer.isVisible {
            prefersExpandedMiniPlayer = !miniPlayer.isArtworkCrop
            miniPlayer.dismiss()
        }
    }

    var onPlaybackFailed: ((String) -> Void)?

    func prepareWhenIdle() {
        guard view == nil, preparedView == nil, preparation == nil else { return }
        preparation = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(220)) } catch { return }
            guard let self else { return }
            preparation = nil
            guard view == nil, preparedView == nil else { return }
            let web = makeWebView()
            // Warm WebKit and give it a chance to open the embed connection without loading a player.
            web.loadHTMLString("""
                <!doctype html><title></title>
                <link rel="preconnect" href="https://www.youtube.com">
                """, baseURL: embedOrigin)
            preparedView = web
        }
    }

    func cancelPreparation() {
        preparation?.cancel()
        preparation = nil
        preparedView = nil
    }

    private func makeWebView() -> GTARadioYouTubeWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = dataStore
        configuration.mediaTypesRequiringUserActionForPlayback = []
        return GTARadioYouTubeWebView(frame: .zero, configuration: configuration)
    }

    func trackList(named name: String?) -> GTARadioTrackList? {
        guard let name else { return nil }
        if trackLists[name] == nil,
           let url = Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "GTARadio") {
            trackLists[name] = try? GTARadioTrackList(url: url)
        }
        return trackLists[name]
    }

    func start(_ source: GTARadioSource, at position: Double?, acquireAudioFocus: @MainActor () -> Void) async throws {
        preparation?.cancel()
        preparation = nil
        try Task.checkCancellation()
        checkConnection()
        #if DEBUG
        startupBegan = ProcessInfo.processInfo.systemUptime
        #endif
        let components = URLComponents(url: source.url, resolvingAgainstBaseURL: false)
        guard components?.scheme == "https", components?.host == "www.youtube.com",
              components?.path == "/watch",
              let id = components?.queryItems?.first(where: { $0.name == "v" })?.value,
              id.range(of: #"^[A-Za-z0-9_-]{11}$"#, options: .regularExpression) != nil,
              let origin = embedOrigin,
              let html else {
            throw Failure("YouTube player could not be loaded.")
        }

        tracks = trackList(named: source.trackList)
        let now = ContinuousClock.now
        recentPositions = recentPositions.filter { $0.value.leftAt.duration(to: now) < .seconds(240) }
        let stationID = progressStationID
        if let stationID {
            if let progress = dailyProgress[stationID], progress.videoID != id {
                dailyProgress.removeValue(forKey: stationID)
                storeDailyProgress()
            }
            if enablesDailyProgress { enableDailyProgress(for: stationID, videoID: id) }
        }
        let saved = stationID.flatMap { dailySession(for: $0, videoID: id)?.position }
        let usesDailyProgress = stationID.flatMap { dailyProgress[$0] } != nil
        let requestedPosition = enablesDailyProgress ? saved ?? position : position ?? saved
        let resumePosition = (requestedPosition ?? (usesDailyProgress ? nil : recentPositions[id]?.position))
            .map { String($0) } ?? "null"

        let web = preparedView ?? makeWebView()
        preparedView = nil
        let configuration = web.configuration
        configuration.userContentController.add(self, name: "radioPlayer")
        configuration.userContentController.addUserScript(WKUserScript(
            source: "window.stationVideoID = '\(id)'; window.stationInitiallyPaused = \(userPaused); window.stationResumePosition = \(resumePosition);",
            injectionTime: .atDocumentStart, forMainFrameOnly: true))
        web.videoID = id
        web.uiDelegate = self
        web.requiresAgeVerification = source.requiresAgeVerification == true
        web.overlayOpacity = overlayOpacity

        try await withCheckedThrowingContinuation { continuation in
            startResult = continuation
            view = web
            if let panel = miniPlayer, panel.isVisible {
                web.move(to: panel.videoHost, resumeIfInterrupted: false)
            }
            web.loadHTMLString(html, baseURL: origin)
            timeout = Task { [weak self] in
                let clock = ContinuousClock()
                let connectionStarted = clock.now
                var visiblePlaybackSeconds = 0
                while true {
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    guard let self else { return }
                    if !playerReady {
                        let elapsed = connectionStarted.duration(to: clock.now)
                        if elapsed >= .seconds(connectionFailed ? 12 : 40) { break }
                        continue
                    }
                    guard !userPaused, view?.isPlaybackVisible == true else { continue }
                    visiblePlaybackSeconds += 1
                    if visiblePlaybackSeconds >= 40 { break }
                }
                guard let self else { return }
                edgeStatus = .error
                finishStart(.failure(Failure(playerReady ? "YouTube took too long to start." : Self.connectionMessage)))
            }
        }
        try Task.checkCancellation()
        acquireAudioFocus()
        edgeSoundEnabled = true
        updateEdgePlayback()
        web.callAsyncJavaScript("window.enableStationSound();", arguments: [:], in: nil, in: .page, completionHandler: nil)
    }

    func pause() { send(.pause) }

    func send(_ command: Command, position: Double? = nil) {
        switch command {
        case .pause:
            saveDailyPosition(timeline?.position)
            userPaused = true
            edgeStatus = .paused
            isBuffering = false
        case .play:
            userPaused = false
            edgeStatus = switch playerState {
            case .playing: .playing
            case .buffering: .buffering
            default: .loading
            }
            onResumeRequested?()
        case .seek: break
        }
        miniPlayer?.playing = canPauseFromMiniPlayer
        guard let view else { return }
        view.callAsyncJavaScript("window.stationPlaybackCommand?.(command, position);",
            arguments: ["command": command.rawValue, "position": position as Any? ?? NSNull()],
            in: nil, in: .page, completionHandler: nil)
    }

    func stop() {
        saveDailyPosition(timeline?.position)
        progressStationID = nil
        enablesDailyProgress = false
        if let id = view?.videoID, let timeline {
            recentPositions[id] = (timeline.position, .now)
        }
        prefersExpandedMiniPlayer = false
        let showsError = edgeStatus == .error && miniPlayer?.showEdgeErrorIfDocked() == true
        if !showsError { miniPlayer?.dismiss() }
        edgeSoundEnabled = false
        if !showsError { edgeStatus = .stopped }
        edgeStation = nil
        userPaused = false
        playerState = nil
        playerReady = false
        connectionFailed = false
        isBuffering = false
        finishStart(.failure(CancellationError()))
        tracks = nil
        timeline = nil
        programStart = nil
        timelineChanged.send(())
        if currentTrack != nil { currentTrack = nil }
        guard let web = view else { return }
        web.configuration.userContentController.removeScriptMessageHandler(forName: "radioPlayer")
        web.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        web.removeFromSuperview()
        web.stopLoading()
        web.loadHTMLString("", baseURL: nil)
        view = nil
    }

    var hasKeyboardFocus: Bool {
        guard let web = view, let responder = web.window?.firstResponder as? NSView else { return false }
        return responder.isDescendant(of: web)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let web = view, message.webView === web,
              let body = message.body as? [String: Any], let event = body["event"] as? String else { return }
        #if DEBUG
        if ["initialized", "ready", "firstPlaying", "started"].contains(event), let startupBegan {
            let elapsed = ProcessInfo.processInfo.systemUptime - startupBegan
            NSLog("ON DEMAND startup: %@ after %.2f s", event, elapsed)
        }
        if event != "position" {
            if let time = body["time"] as? Double {
                NSLog("Vice City FM YouTube: %@ at %.3f s", event, time)
            } else {
                NSLog("Vice City FM YouTube: %@", event)
            }
        }
        #endif
        if event == "started" || event == "position",
           let time = body["time"] as? Double, time.isFinite, time >= 0,
           let duration = body["duration"] as? Double, duration.isFinite, duration > 0 {
            let position = min(time, duration)
            timeline = Timeline(position: position, duration: duration)
            let program = tracks?.program(at: position)
            if programStart != program?.start {
                programStart = program?.start
                let track = program?.displayTrack
                if track != currentTrack { currentTrack = track }
            }
            timelineChanged.send(())
        }
        switch event {
        case "ready":
            playerReady = true
            connectionCheck?.cancel()
            connectionCheck = nil
            web.updateVisibility()
        case "initialized":
            if userPaused { send(.pause) }
        case "playerState":
            let state = (body["state"] as? Int).flatMap(PlayerState.init(rawValue:))
            if playerState != state { playerState = state }
            let buffering = state == .buffering && !userPaused
            if isBuffering != buffering { isBuffering = buffering }
            edgeStatus = switch state {
            case .playing: userPaused ? .paused : .playing
            case .buffering: userPaused ? .paused : .buffering
            case .paused: .paused
            case .ended: .stopped
            case .cued, nil: userPaused ? .paused : .loading
            }
            miniPlayer?.playing = canPauseFromMiniPlayer
        case "started":
            finishStart(.success(()))
        case "paused", "resumed":
            if body["temporary"] as? Bool != true {
                if event == "paused", let time = body["time"] as? Double, time.isFinite, time >= 0 {
                    if let timeline { self.timeline = Timeline(position: min(time, timeline.duration), duration: timeline.duration) }
                    saveDailyPosition(time)
                }
                userPaused = event == "paused"
                edgeStatus = userPaused ? .paused : .playing
                miniPlayer?.playing = canPauseFromMiniPlayer
                onPlaybackChanged?(event == "resumed")
            }
        case "connectionError", "error":
            edgeStatus = .error
            let error = switch (event, body["code"] as? Int) {
            case ("connectionError", _): Self.connectionMessage
            case (_, let code?) where code == 101 || code == 150:
                web.requiresAgeVerification
                    ? "YouTube requires age verification for this video and blocks embedded playback."
                    : "YouTube blocks embedded playback for this video (error \(code))."
            case (_, 153): "YouTube could not verify this player."
            default: "This YouTube video is unavailable."
            }
            if startResult != nil {
                finishStart(.failure(Failure(error)))
            } else {
                onPlaybackFailed?(error)
            }
        default:
            break
        }
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if navigationAction.targetFrame == nil, navigationAction.navigationType == .linkActivated,
           let url = navigationAction.request.url, url.scheme == "https" {
            NSWorkspace.shared.open(url)
        }
        return nil
    }

    private func checkConnection() {
        connectionCheck?.cancel()
        connectionFailed = false
        connectionCheck = Task { [weak self] in
            var request = URLRequest(url: URL(string: "https://www.youtube.com/iframe_api")!)
            request.httpMethod = "HEAD"
            do {
                _ = try await Self.connectionSession.data(for: request)
            } catch let error as URLError {
                guard !Task.isCancelled else { return }
                switch error.code {
                case .notConnectedToInternet, .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost:
                    self?.connectionFailed = true
                default:
                    break
                }
            } catch {
                // WebKit still determines whether playback can start.
            }
        }
    }

    private func finishStart(_ result: Result<Void, Error>) {
        let continuation = startResult
        startResult = nil
        timeout?.cancel()
        timeout = nil
        connectionCheck?.cancel()
        connectionCheck = nil
        continuation?.resume(with: result)
    }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ description: String) { errorDescription = description }
    }
}

@MainActor
final class GTARadioYouTubeWebView: WKWebView {
    fileprivate var videoID: String?
    fileprivate var requiresAgeVerification = false
    private var changingHost = false
    var overlayOpacity = GTARadioYouTubePlayer.defaultOverlayOpacity {
        didSet {
            guard (oldValue > 0) != (overlayOpacity > 0), let window,
                  !(window is GTARadioMiniPlayer) else { return }
            updateVisibility()
        }
    }

    func move(to host: NSView, resumeIfInterrupted: Bool) {
        if resumeIfInterrupted {
            callAsyncJavaScript("window.stationWillTransfer?.();", arguments: [:],
                in: nil, in: .page, completionHandler: nil)
        }
        changingHost = true
        removeFromSuperview()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frame = host.bounds
        autoresizingMask = [.width, .height]
        host.addSubview(self)
        layoutSubtreeIfNeeded()
        CATransaction.commit()
        changingHost = false
        updateVisibility()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        NSWorkspace.shared.notificationCenter.removeObserver(self, name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(updateVisibility),
                name: NSWindow.didChangeOcclusionStateNotification, object: window)
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(updateVisibility),
                name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        }
        updateVisibility()
        // The radio overlay can attach its views before the first frame is visible.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.updateVisibility()
        }
    }

    var isPlaybackVisible: Bool {
        guard let window, window.isVisible, window.isOnActiveSpace, !window.isMiniaturized,
              window.occlusionState.contains(.visible) else { return false }
        return window is GTARadioMiniPlayer ? window.alphaValue > 0 : window.alphaValue >= 0.99 && overlayOpacity > 0
    }

    @objc func updateVisibility() {
        guard !changingHost else { return }
        let visible = isPlaybackVisible
        callAsyncJavaScript("window.stationVisibilityChanged?.(visible);", arguments: ["visible": visible],
            in: nil, in: .page, completionHandler: nil)
    }
}

struct GTARadioYouTubeView: View {
    @ObservedObject var player: GTARadioYouTubePlayer
    let size: CGSize

    var body: some View {
        Group {
            if let web = player.view {
                PlayerView(player: player, web: web, size: size)
                    .id(ObjectIdentifier(web))
                    .accessibilityIdentifier("vice-city-fm-player")
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private struct PlayerView: NSViewRepresentable {
        let player: GTARadioYouTubePlayer
        let web: GTARadioYouTubeWebView
        let size: CGSize

        func makeNSView(context: Context) -> Host {
            let host = Host(frame: NSRect(origin: .zero, size: size))
            host.attach = { [weak player, weak web] host in
                guard let web else { return }
                player?.attachToOverlay(host, web: web)
            }
            return host
        }

        func updateNSView(_ host: Host, context: Context) {}

        func sizeThatFits(_ proposal: ProposedViewSize, nsView: Host, context: Context) -> CGSize? { size }
    }

    private final class Host: NSView {
        var attach: ((NSView) -> Void)?
        private var handedOff = false
        private var handoffScheduled = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            attachIfSized()
        }

        override func layout() {
            super.layout()
            attachIfSized()
        }

        private func attachIfSized() {
            guard !handedOff, !handoffScheduled, window != nil, bounds.width > 0, bounds.height > 0 else { return }
            handoffScheduled = true
            // Let AppKit order the selector and commit its layout before moving WebKit between windows.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                handoffScheduled = false
                guard !handedOff, let window, window.isVisible, !window.ignoresMouseEvents else { return }
                handedOff = true
                attach?(self)
            }
        }
    }
}
