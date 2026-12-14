import AppKit
import Combine
import WebKit
import SwiftUI

enum VIVideoSource: String, Codable {
    case youtube = "YouTube", bilibili = "Bilibili"
}

@MainActor
final class BilibiliPlaybackEngine: NSObject, ObservableObject, GTARadioPlaybackAdapter,
                                    WKScriptMessageHandler, WKNavigationDelegate {
    static let videos = ["flash-fm": "BV1vBCjzYEpu", "kaleidoscope-fm": "BV1MDyFz5EuG", "emotion-98-3": "BV1aTyizJEP5"]
    static func source(_ id: String) -> GTARadioSource? {
        if videos[id] == nil { return BilibiliPartCatalog.bundled?.entries[id]?.source }
        guard let bv = videos[id], let url = URL(string: "https://www.bilibili.com/video/\(bv)/") else { return nil }
        return GTARadioSource(type: .bilibili, url: url, trackList: bv)
    }

    private static let lists = videos.values.reduce(into: [String: GTARadioTrackList]()) { result, bv in
        if let url = Bundle.main.url(forResource: bv, withExtension: "json", subdirectory: "Bilibili") {
            result[bv] = try? GTARadioTrackList(url: url)
        }
    }
    static func list(_ id: String) -> GTARadioTrackList? {
        if let bv = videos[id] { return lists[bv] }
        return BilibiliPartCatalog.bundled?.entries[id]?.list
    }

    private var activePart: BilibiliPartCatalog.Entry?

    weak var manager: GTARadioPlaybackManager?
    private lazy var dataStore = WKWebsiteDataStore.nonPersistent()
    private let world = WKContentWorld.world(name: BilibiliBridge.world)
    var showsMiniPlayer = false
    private(set) var miniPlayer: GTARadioMiniPlayer?
    private var expanded = false
    private var station: (String, URL?)?
    var localRadioAudible = false { didSet { updateEdge() } }
    var opacity = GTARadioMiniPlayer.defaultOpacity {
        didSet { miniPlayer?.setOpacity(expanded: opacity, stowed: GTARadioMiniPlayer.defaultStowedOpacity) }
    }
    @Published private(set) var web: WKWebView?
    private var videoID: String?
    private var recent: [String: (Double, ContinuousClock.Instant)] = [:]
    private var startup: CheckedContinuation<Void, Error>?
    private var timeout: Task<Void, Never>?
    private var commandID = 0
    private struct DailyProgress: Codable {
        let day: Date
        var time: Double?
    }
    private var daily: DailyProgress?
    private var useDailyStart = false

    private func saveProgress() {
        guard let videoID, var daily, Calendar.current.isDateInToday(daily.day) else { return }
        daily.time = timeline?.position ?? daily.time
        self.daily = daily
        if let data = try? JSONEncoder().encode(daily) {
            AppData.set(data, forKey: "bilibiliProgress." + videoID)
        }
    }

    func enableDailyProgress() -> Double? {
        if let daily, Calendar.current.isDateInToday(daily.day) { return daily.time }
        daily = DailyProgress(day: Date())
        return nil
    }
    private(set) var timeline: GTARadioYouTubePlayer.Timeline?
    let timelineChanged = PassthroughSubject<Void, Never>()
    @Published private(set) var tracks: GTARadioTrackList?
    @Published private(set) var currentTrack: GTARadioTrack?
    @Published private(set) var edgeStatus: OnDemandEdgeStatus = .stopped { didSet { updateEdge() } }

    struct Failure: LocalizedError {
        var errorDescription: String? { "Bilibili playback failed" }
    }

    func start(_ source: GTARadioSource, at position: Double?, acquireAudioFocus: @MainActor () -> Void) async throws {
        let bv = source.url.lastPathComponent
        guard source.type == .bilibili, let key = source.trackList else { throw Failure() }
        if bv == BilibiliPartCatalog.bvid {
            guard let station, let entry = BilibiliPartCatalog.bundled?.entries[station.0],
                  source.url == entry.source.url, key == entry.source.trackList else { throw Failure() }
            activePart = entry
        } else {
            activePart = nil
        }
        guard let list = activePart?.list ?? Self.lists[bv] else { throw Failure() }
        let saved = recent[key].flatMap { $0.1.duration(to: .now) < .seconds(240) ? $0.0 : nil }
        if let data = AppData.data(forKey: "bilibiliProgress." + key),
           let value = try? JSONDecoder().decode(DailyProgress.self, from: data),
           Calendar.current.isDateInToday(value.day) { daily = value }
        let requested = useDailyStart ? (enableDailyProgress() ?? position)
            : (position ?? daily?.time ?? (daily == nil ? saved : nil))
        let start = requested ?? 0
        guard start.isFinite, start >= 0, start < Double(Int.max),
              let url = activePart?.playerURL ?? URL(string: "https://player.bilibili.com/player.html?bvid=\(bv)&p=1&autoplay=1&muted=1")
        else { throw Failure() }
        videoID = key
        tracks = list
        edgeStatus = .loading
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        config.mediaTypesRequiringUserActionForPlayback = []
        config.userContentController.add(self, contentWorld: world, name: "biliMedia")
        config.userContentController.addUserScript(WKUserScript(source: BilibiliBridge.script(position: requested),
            injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world))
        let page = WKWebView(frame: .zero, configuration: config)
        web = page
        page.navigationDelegate = self
        if let panel = miniPlayer, panel.isVisible { move(page, to: panel.videoHost) }
        acquireAudioFocus()
        try await withCheckedThrowingContinuation { continuation in
            startup = continuation
            timeout = Task { [weak self, weak page] in
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                if let page, self?.web === page { self?.fail() }
            }
            page.load(URLRequest(url: url))
        }
        try Task.checkCancellation()
        // A muted cold start needs a visible host. Retire only the desktop UI once ready.
        if page === web, !showsMiniPlayer, miniPlayer?.isVisible == true {
            showMiniPlayer(on: nil)
        }
    }

    func selectStation(_ id: String, logo: URL?, dailyStart: Bool) {
        useDailyStart = dailyStart
        station = (id, logo)
        miniPlayer?.edgeHandle.selectStation(id, logo: logo)
        edgeStatus = .loading
    }

    private func updateEdge() {
        guard let panel = miniPlayer else { return }
        panel.playing = edgeStatus == .playing || edgeStatus == .loading || edgeStatus == .buffering
        panel.edgeHandle.setPlayback(edgeStatus, captureAllowed: showsMiniPlayer && !localRadioAudible && edgeStatus == .playing)
    }

    func showMiniPlayer(on screen: NSScreen?) {
        let panel = miniPlayer ?? GTARadioMiniPlayer()
        miniPlayer = panel
        if !showsMiniPlayer && edgeStatus != .loading && startup == nil {
            if panel.isVisible {
                expanded = !panel.isArtworkCrop
                panel.dismiss()
            }
            if let web { move(web, to: panel.videoHost) }
            return
        }
        if let station { panel.edgeHandle.selectStation(station.0, logo: station.1) }
        panel.onToggle = { [weak self] in
            guard let self else { return }
            if manager?.wantsToPlay == true { manager?.pause() } else { send(.play) }
        }
        updateEdge()
        panel.setOpacity(expanded: opacity, stowed: GTARadioMiniPlayer.defaultStowedOpacity)
        panel.present(on: screen, compact: !panel.isVisible && !expanded)
        if let web { move(web, to: panel.videoHost) }
    }

    func attachToOverlay(_ host: NSView, web: WKWebView) {
        guard web === self.web, showsMiniPlayer || startup != nil else { return }
        move(web, to: host)
        if let panel = miniPlayer, panel.isVisible {
            expanded = !panel.isArtworkCrop
            panel.dismiss()
        }
    }

    private func move(_ page: WKWebView, to host: NSView) {
        guard page.superview !== host else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        page.removeFromSuperview()
        page.frame = host.bounds
        page.autoresizingMask = [.width, .height]
        host.addSubview(page)
        page.layoutSubtreeIfNeeded()
        CATransaction.commit()
    }

    func pause() { send(.pause) }

    func send(_ command: GTARadioYouTubePlayer.Command, position: Double? = nil) {
        guard let web else { return }
        if command == .play { manager?.requestResume() }
        if command == .pause { saveProgress() }
        guard let timeline else { return }
        let target = min(max(0, position ?? 0), max(0, timeline.duration - 0.05))
        commandID += 1
        let token = commandID
        web.callAsyncJavaScript("return await globalThis.biliMedia.command(action, time);",
            arguments: ["action": command.rawValue, "time": target], in: nil, in: world) { [weak self, weak web] result in
            guard let self, let web, self.web === web, commandID == token else { return }
            if case .failure = result {
                manager?.reportFailure(command == .seek ? "Bilibili seek failed" : "Bilibili playback failed")
            }
        }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let web, message.webView === web, message.frameInfo.isMainFrame,
              message.frameInfo.securityOrigin.host == "player.bilibili.com",
              let data = message.body as? [String: Any], let event = data["event"] as? String else { return }
        if event == "error" || (event == "detached" && startup == nil) { fail(); return }
        guard let time = data["time"] as? Double, time.isFinite, time >= 0,
              let duration = data["duration"] as? Double, duration.isFinite, duration > 0 else {
            if activePart != nil {
                currentTrack = nil
                timeline = nil
                timelineChanged.send(())
            }
            if event == "playing" { fail() }
            return
        }
        let paused = data["paused"] as? Bool == true
        timeline = .init(position: time, duration: duration)
        let validClock = activePart.map {
            $0.accepts(player: web.url, duration: duration) && data["seeking"] as? Bool != true
                && event != "emptied" && event != "detached"
        } ?? true
        let track = validClock ? tracks?.track(at: time) : nil
        if currentTrack != track { currentTrack = track }
        timelineChanged.send(())
        if startup != nil {
            if manager?.wantsToPlay == false {
                if !paused { pause(); return }
                guard event == "pause" else { return }
            } else if event != "playing" { return }
            timeout?.cancel()
            startup?.resume()
            startup = nil
        }
        if event == "playing" || event == "pause" || event == "ended" || event == "seeked" {
            if paused { saveProgress() }
            edgeStatus = paused ? .paused : .playing
            manager?.reportPlayback(!paused)
        } else if event == "waiting", !paused { edgeStatus = .buffering }
    }

    private func fail() { manager?.reportFailure("Bilibili playback failed") }
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { if webView === web { fail() } }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if webView === web { fail() }
    }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if webView === web { fail() }
    }

    func stop() {
        timeout?.cancel()
        timeout = nil
        startup?.resume(throwing: CancellationError())
        startup = nil
        saveProgress()
        daily = nil
        useDailyStart = false
        if let videoID, let timeline {
            recent[videoID] = timeline.position < timeline.duration - 1 ? (timeline.position, .now) : nil
        }
        let page = web
        web = nil
        page?.navigationDelegate = nil
        page?.configuration.userContentController.removeScriptMessageHandler(forName: "biliMedia", contentWorld: world)
        page?.setAllMediaPlaybackSuspended(true, completionHandler: nil)
        page?.stopLoading()
        page?.removeFromSuperview()
        miniPlayer?.dismiss()
        expanded = false
        station = nil
        activePart = nil
        videoID = nil
        tracks = nil
        currentTrack = nil
        edgeStatus = .stopped
        timeline = nil
        timelineChanged.send(())
    }
}

struct BilibiliOverlayView: View {
    @ObservedObject var player: BilibiliPlaybackEngine
    let size: CGSize

    var body: some View {
        Group {
            if let web = player.web {
                PlayerView(player: player, web: web, size: size)
                    .id(ObjectIdentifier(web))
                    .accessibilityIdentifier("bilibili-player")
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private struct PlayerView: NSViewRepresentable {
        let player: BilibiliPlaybackEngine
        let web: WKWebView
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
