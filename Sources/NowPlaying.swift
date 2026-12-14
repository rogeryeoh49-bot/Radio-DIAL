import AppKit
import Combine
import Foundation
import MediaPlayer

@MainActor
final class NowPlaying {
    private let info = MPNowPlayingInfoCenter.default()
    private let commands = MPRemoteCommandCenter.shared()
    private weak var dial: DialState?
    private var observation: AnyCancellable?
    private var onDemandObservation: AnyCancellable?
    private var onDemandPreferenceObservation: AnyCancellable?
    private let vi = VIRadioController.shared
    private var artworkURL: URL?
    private var artwork: MPMediaItemArtwork?
    private var artworkLoad: Task<Void, Never>?
    private struct VideoArtworkKey: Equatable {
        let stationID: String
        let isBili: Bool
        let track: GTARadioTrack
    }
    private var videoArtworkKey: VideoArtworkKey?
    private var videoArtwork: MPMediaItemArtwork?
    private var videoArtworkLoad: Task<Void, Never>?
    private var targets: [(MPRemoteCommand, Any)] = []

    init(dial: DialState) {
        self.dial = dial
        register(commands.playCommand, video: { vi, _ in vi.video.send(.play) }) { dial, _ in
            if dial.playback == .paused || (dial.playback == .stopped && dial.source != nil) {
                dial.togglePlayback()
            }
        }
        register(commands.pauseCommand, video: { vi, _ in vi.onDemandPlayback.pause() }) { dial, _ in
            if dial.playback == .playing || dial.playback == .connecting { dial.togglePlayback() }
        }
        register(commands.togglePlayPauseCommand, video: { vi, _ in
            if !vi.onDemandPlayback.wantsToPlay { vi.video.send(.play) }
            else { vi.onDemandPlayback.pause() }
        }) { dial, _ in
            if dial.playback != .stopped || dial.source != nil { dial.togglePlayback() }
        }
        register(commands.stopCommand, video: { vi, _ in vi.flashStopFeedback(); vi.turnOff() }) { dial, _ in
            VIRadioController.shared.flashStopFeedback()
            dial.stop()
        }
        register(commands.changePlaybackPositionCommand, video: { vi, position in
            if let position, vi.dial?.prefs.viOnDemandShowsSystemProgress == true {
                vi.video.send(.seek, position: position)
            }
        }) { dial, position in
            if let position, dial.playback == .playing || dial.playback == .paused { dial.seek(position) }
        }

        commands.nextTrackCommand.isEnabled = false
        commands.previousTrackCommand.isEnabled = false
        // Deliver after @Published has stored values, including the other fields changed by a tune.
        observation = Publishers.CombineLatest4(dial.$playback, dial.$source, dial.$track, dial.$length)
            .combineLatest(dial.$art)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
        onDemandObservation = vi.onDemandPlayback.$state.map { _ in () }
            .merge(with: vi.video.timelineChanged)
            .merge(with: vi.youtube.$currentTrack.map { _ in () })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
        onDemandPreferenceObservation = dial.$prefs
            .map { $0.viOnDemandShowsSystemProgress ?? false }
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
        refresh()
    }

    private func register(_ command: MPRemoteCommand,
                          video: @escaping @MainActor (VIRadioController, Double?) -> Void,
                          action: @escaping @MainActor (DialState, Double?) -> Void) {
        let target = command.addTarget { [weak self] event in
            let position = (event as? MPChangePlaybackPositionCommandEvent)?.positionTime
            guard position?.isFinite != false else { return .commandFailed }
            Task { @MainActor in
                guard let self else { return }
                if self.vi.onDemandPlayback.activeStationID != nil { video(self.vi, position) }
                else if let dial = self.dial { action(dial, position) }
            }
            return .success
        }
        targets.append((command, target))
    }

    private func refresh() {
        guard let dial else { return }
        if let id = vi.onDemandPlayback.activeStationID,
           let index = vi.onDemandStations.firstIndex(where: { $0.id == id }) {
            refreshVideo(at: index, showsProgress: dial.prefs.viOnDemandShowsSystemProgress ?? false)
            return
        }
        loadVideoArtwork(nil)
        let active = dial.playback != .stopped && dial.source != nil && dial.source?.isSelfRadio != true && !dial.waitingForExternalAudio
        let canSeek = active && dial.source?.isRadio == false && dial.length.isFinite && dial.length > 0
        updateCommands(active: active, canSeek: canSeek)

        loadArtwork(active ? dial.art : nil)
        guard active, let source = dial.source else {
            info.playbackState = .stopped
            info.nowPlayingInfo = nil
            return
        }
        var metadata: [String: Any] = [
            MPMediaItemPropertyTitle: dial.track.isEmpty ? source.title : dial.track,
            MPNowPlayingInfoPropertyIsLiveStream: source.isRadio,
            MPNowPlayingInfoPropertyPlaybackRate: dial.playback == .playing ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue
        ]
        if !dial.track.isEmpty { metadata[MPMediaItemPropertyArtist] = source.title }
        if let artwork { metadata[MPMediaItemPropertyArtwork] = artwork }
        if canSeek {
            metadata[MPMediaItemPropertyPlaybackDuration] = dial.length
            metadata[MPNowPlayingInfoPropertyElapsedPlaybackTime] = dial.playback == .connecting ? dial.elapsed : dial.currentPlaybackTime
        }
        info.nowPlayingInfo = metadata
        switch dial.playback {
        case .playing: info.playbackState = .playing
        case .paused: info.playbackState = .paused
        case .connecting: info.playbackState = .interrupted
        case .stopped: info.playbackState = .stopped
        }
    }

    private func refreshVideo(at index: Int, showsProgress: Bool) {
        let station = vi.onDemandStations[index]
        let track = vi.video.currentTrack
        let timeline = showsProgress ? vi.video.timeline : nil
        let state: MPNowPlayingPlaybackState = switch vi.onDemandPlayback.state {
        case .playing: .playing
        case .paused: .paused
        default: .interrupted
        }
        updateCommands(active: true, canSeek: timeline != nil)
        loadArtwork(vi.onDemandLogos[index])
        loadVideoArtwork(track.map { VideoArtworkKey(stationID: station.id, isBili: vi.video.isBili, track: $0) })
        var metadata: [String: Any] = [
            MPMediaItemPropertyTitle: track?.title ?? uiText(station.name),
            MPMediaItemPropertyAlbumTitle: uiText(station.name),
            MPNowPlayingInfoPropertyIsLiveStream: !showsProgress,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.video.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate: state == .playing ? 1.0 : 0.0
        ]
        if let track { metadata[MPMediaItemPropertyArtist] = track.artist }
        if let cover = videoArtwork ?? artwork { metadata[MPMediaItemPropertyArtwork] = cover }
        if let timeline {
            metadata[MPNowPlayingInfoPropertyElapsedPlaybackTime] = timeline.position
            metadata[MPMediaItemPropertyPlaybackDuration] = timeline.duration
        }
        info.nowPlayingInfo = metadata
        info.playbackState = state
        #if DEBUG
        let key = "\(state.rawValue):\(track?.title ?? station.name)"
        if key != lastVideoLog {
            lastVideoLog = key
            NSLog("Radio DIAL Now Playing: %@, %@, seek=%@", track?.title ?? station.name,
                  track?.artist ?? "", timeline == nil ? "off" : "on")
        }
        #endif
    }

    #if DEBUG
    private var lastVideoLog: String?
    #endif

    private func updateCommands(active: Bool, canSeek: Bool) {
        commands.playCommand.isEnabled = active
        commands.pauseCommand.isEnabled = active
        commands.togglePlayPauseCommand.isEnabled = active
        commands.stopCommand.isEnabled = active
        commands.changePlaybackPositionCommand.isEnabled = canSeek
    }

    private func loadArtwork(_ url: URL?) {
        guard artworkURL != url else { return }
        artworkLoad?.cancel()
        artworkLoad = nil
        artworkURL = url
        artwork = nil
        guard let url else { return }

        artworkLoad = Task { [weak self] in
            guard let image = await CoverFlowArtwork.load(url),
                  !Task.isCancelled, let self, self.artworkURL == url else { return }
            self.artwork = Self.mediaArtwork(image)
            self.refresh()
        }
    }

    private func loadVideoArtwork(_ key: VideoArtworkKey?) {
        guard videoArtworkKey != key else { return }
        videoArtworkLoad?.cancel()
        videoArtworkLoad = nil
        videoArtworkKey = key
        videoArtwork = nil
        guard let key else { return }
        let track = key.track
        // Use the same main artist and artwork as the ON DEMAND theme.
        let title = key.isBili ? track.titleZH ?? track.title : track.title
        let credit = key.isBili ? track.artistZH ?? track.artist : track.artist
        let artist = track.bilibiliPart == nil ? (credit.components(separatedBy: " / ").first ?? credit) : credit
        guard !track.title.isEmpty, !artist.isEmpty else { return }
        videoArtworkLoad = Task { [weak self] in
            guard let match = try? await Catalog.songMatch(title: title, artist: artist, bilibili: key.isBili),
                  let url = match.originalArtwork ?? match.artwork,
                  !Task.isCancelled, let image = await CoverFlowArtwork.load(url),
                  !Task.isCancelled, let self, self.videoArtworkKey == key else { return }
            self.videoArtwork = Self.mediaArtwork(image)
            self.refresh()
        }
    }

    private static func mediaArtwork(_ image: CGImage) -> MPMediaItemArtwork {
        let size = NSSize(width: image.width, height: image.height)
        let cover = NSImage(cgImage: image, size: size)
        return MPMediaItemArtwork(boundsSize: size) { _ in cover }
    }

    func tearDown() {
        loadArtwork(nil)
        loadVideoArtwork(nil)
        observation?.cancel()
        observation = nil
        onDemandObservation?.cancel()
        onDemandObservation = nil
        onDemandPreferenceObservation?.cancel()
        onDemandPreferenceObservation = nil
        for (command, target) in targets {
            command.isEnabled = false
            command.removeTarget(target)
        }
        targets.removeAll()
        info.playbackState = .stopped
        info.nowPlayingInfo = nil
    }
}
