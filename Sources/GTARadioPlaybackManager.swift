import Combine
import Foundation

@MainActor
protocol GTARadioPlaybackAdapter: AnyObject {
    // Acquire audio focus once the source is ready. Return after playback has started.
    func start(_ source: GTARadioSource, at position: Double?, acquireAudioFocus: @MainActor () -> Void) async throws
    func pause()
    func stop()
}

@MainActor
final class GTARadioPlaybackManager: ObservableObject {
    enum State: Equatable {
        case idle, starting(stationID: String), playing(stationID: String), paused(stationID: String)
    }

    struct Failure: Equatable {
        let stationID: String
        let message: String
    }

    @Published private(set) var state = State.idle
    @Published private(set) var failure: Failure?
    // Retain a selection without pretending a media session exists.
    @Published var selectionOnly: String?
    var displayedID: String? { activeStationID ?? selectionOnly }
    private let adapters: [GTARadioSource.Kind: any GTARadioPlaybackAdapter]
    private var activeAdapter: (any GTARadioPlaybackAdapter)?
    @Published private(set) var wantsToPlay = false
    private var generation = 0
    private var startTask: Task<Void, Never>?
    private var reportedStart = false
    var onPlaybackStarted: (() -> Void)?

    init(adapters: [GTARadioSource.Kind: any GTARadioPlaybackAdapter] = [:]) {
        self.adapters = adapters
    }

    func requestPlayback(for station: GTARadioStation, at position: Double? = nil, selectedSource: GTARadioSource? = nil, acquireAudioFocus: @escaping @MainActor () -> Void) {
        guard let source = selectedSource ?? station.sources.first(where: { adapters[$0.type] != nil }),
              let adapter = adapters[source.type] else {
            failure = Failure(stationID: station.id,
                message: station.sources.isEmpty ? "No playback source configured" : "This playback source isn’t supported yet")
            return
        }

        stop()
        let session = generation
        wantsToPlay = true
        activeAdapter = adapter
        state = .starting(stationID: station.id)
        startTask = Task { [weak self] in
            do {
                try Task.checkCancellation()
                try await adapter.start(source, at: position) {
                    if !Task.isCancelled { acquireAudioFocus() }
                }
                guard !Task.isCancelled, let self, generation == session else { return }
                state = wantsToPlay ? .playing(stationID: station.id) : .paused(stationID: station.id)
                startTask = nil
                reportStartIfPlaying()
            } catch {
                guard !Task.isCancelled, let self, generation == session else { return }
                stop()
                failure = Failure(stationID: station.id, message: error.localizedDescription)
            }
        }
    }

    func reportPlayback(_ playing: Bool) {
        guard activeAdapter != nil else { return }
        wantsToPlay = playing
        switch state {
        case .playing(let id) where !playing: state = .paused(stationID: id)
        case .paused(let id) where playing: state = .playing(stationID: id)
        default: break
        }
        reportStartIfPlaying()
    }

    private func reportStartIfPlaying() {
        guard !reportedStart, case .playing = state else { return }
        reportedStart = true
        onPlaybackStarted?()
    }

    var activeStationID: String? {
        switch state {
        case .starting(let id), .playing(let id), .paused(let id): id
        case .idle: nil
        }
    }

    func reportFailure(_ message: String) {
        guard let id = activeStationID else { return }
        stop()
        failure = Failure(stationID: id, message: message)
    }

    func requestResume() {
        if activeAdapter != nil { wantsToPlay = true }
    }

    func pause() {
        wantsToPlay = false
        switch state {
        case .starting:
            activeAdapter?.pause()
        case .playing(let stationID):
            activeAdapter?.pause()
            state = .paused(stationID: stationID)
        case .idle, .paused:
            break
        }
    }

    func stop() {
        selectionOnly = nil
        generation += 1
        reportedStart = false
        wantsToPlay = false
        startTask?.cancel()
        startTask = nil
        activeAdapter?.stop()
        activeAdapter = nil
        state = .idle
        failure = nil
    }
}
