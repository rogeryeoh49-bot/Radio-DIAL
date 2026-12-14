import Combine
import AppKit

// Only the presentation state and transport commands cross the engine boundary.
@MainActor
final class OnDemandPlayer: ObservableObject {
    let youtube: GTARadioYouTubePlayer
    let bili = BilibiliPlaybackEngine()
    @Published var source: VIVideoSource = .youtube
    private var changes: AnyCancellable?

    init(_ youtube: GTARadioYouTubePlayer) {
        self.youtube = youtube
        changes = youtube.objectWillChange.merge(with: bili.objectWillChange)
            .sink { [weak self] in self?.objectWillChange.send() }
    }

    var isBili: Bool { source == .bilibili }
    var miniPlayerVisible: Bool { isBili ? bili.miniPlayer?.isVisible == true : youtube.miniPlayerVisible }
    func showMiniPlayer(on screen: NSScreen?) {
        if isBili { bili.showMiniPlayer(on: screen) } else { youtube.showMiniPlayer(on: screen) }
    }
    var timelineChanged: some Publisher<Void, Never> { youtube.timelineChanged.merge(with: bili.timelineChanged) }
    var timeline: GTARadioYouTubePlayer.Timeline? { isBili ? bili.timeline : youtube.timeline }
    var tracks: GTARadioTrackList? { isBili ? bili.tracks : youtube.tracks }
    var currentTrack: GTARadioTrack? { isBili ? bili.currentTrack : youtube.currentTrack }
    var programStart: Int? { isBili ? bili.currentTrack?.start : youtube.programStart }
    var edgeStatus: OnDemandEdgeStatus { isBili ? bili.edgeStatus : youtube.edgeStatus }
    var isBuffering: Bool { isBili ? bili.edgeStatus == .buffering : youtube.isBuffering }
    func unavailable(_ station: GTARadioStation) -> Bool {
        isBili && BilibiliPlaybackEngine.source(station.id) == nil
    }
    func list(_ station: GTARadioStation) -> GTARadioTrackList? {
        isBili ? BilibiliPlaybackEngine.list(station.id)
            : youtube.trackList(named: station.sources.first { $0.type == .youtube }?.trackList)
    }
    func send(_ command: GTARadioYouTubePlayer.Command, position: Double? = nil) {
        if isBili { bili.send(command, position: position) }
        else { youtube.send(command, position: position) }
    }
}
