import AppKit
import Combine
import ImageIO

@MainActor final class SelfRadioState: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var muted = false
    @Published private(set) var audioAccessVerified = false
    @Published private(set) var status = "Detection is off."
    @Published private(set) var metadataStatus = ""
    @Published private(set) var track: ExternalMediaTrack?
    @Published private(set) var artwork: URL?
    var onChange: (() -> Void)?
    private var enabled = false
    private var readMetadata = false
    private var detectedAudio = false
    private var confirmedPlayer: String?
    private var defaultPlayer: SelfRadioMusicApp = .music
    private var candidates: [String] = []
    private var metadataTask: Task<Void, Never>?
    private let metadata = ExternalMediaMetadata()
    private var artworkFiles: [String: URL] = [:]
    private var artworkDirectory: URL?
    private lazy var detector = SystemAudioDetector(activityStartDelay: 0.05, activityStopDelay: 0.30) { [weak self] event in
        Task { @MainActor in self?.receive(event) }
    }

    private var resumeBundle: String?
    private(set) var applicationName: String?
    var displayStatus: String { muted ? "Muted" : active ? "Now Playing" : "Not Playing" }
    var displayDetail: String {
        if let track { return track.display }
        return active ? applicationName.map { String(format: uiText("%@ Playing"), $0) } ?? "" : ""
    }
    private func appName(_ bundle: String) -> String? {
        // This bundle identifier is shared by WebKit helpers from unrelated apps.
        guard bundle != "com.apple.WebKit.GPU" else { return nil }
        let names = ["com.apple.Music": "Apple Music", "com.spotify.client": "Spotify", "com.apple.Safari": "Safari", "com.google.Chrome": "Chrome", "org.mozilla.firefox": "Firefox", "com.microsoft.edgemac": "Microsoft Edge"]
        if let name = names[bundle] { return name }
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first { return app.localizedName }
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            return Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? url.deletingPathExtension().lastPathComponent
        }
        return nil
    }

    func configure(enabled: Bool, metadata: Bool, defaultPlayer: SelfRadioMusicApp) {
        let changed = self.enabled != enabled || readMetadata != metadata || self.defaultPlayer != defaultPlayer
        self.enabled = enabled; readMetadata = metadata; self.defaultPlayer = defaultPlayer
        detector.setEnabled(enabled)
        guard changed else { return }
        if !enabled || !metadata { confirmedPlayer = nil }
        if !enabled { active = false; detectedAudio = false; muted = false; audioAccessVerified = false; status = "Detection is off."; candidates = []; applicationName = nil }
        restartMetadata()
        updateActivity()
        onChange?()
    }
    func verifyAudioAccess() async -> Bool { await detector.verifyAccess() }

    func checkPlayerAtLaunch() async {
        guard enabled, readMetadata, !active else { return }
        let players = [defaultPlayer] + SelfRadioMusicApp.allCases.filter { $0 != defaultPlayer }
        for player in players {
            let bundle = player.rawValue
            guard !NSRunningApplication.runningApplications(withBundleIdentifier: bundle).isEmpty else { continue }
            let (current, _) = await metadata.read(bundle: bundle, includePaused: false)
            guard !Task.isCancelled, enabled, readMetadata, !active else { return }
            guard current?.isPlaying == true else { continue }
            confirmedPlayer = bundle
            restartMetadata()
            updateActivity()
            onChange?()
            return
        }
    }

    func retry() { metadata.retryPermissions(); detector.retry(); restartMetadata() }
    func pauseExternalAudio() async -> String? {
        if audioAccessVerified, !active { return nil }
        let previousPlayer = track?.player
        let result = await metadata.pauseSupportedPlayers()
        guard !Task.isCancelled else { return "Playback request cancelled." }
        if let previousPlayer, result.paused.contains(previousPlayer) { resumeBundle = previousPlayer }
        else if let first = result.paused.first { resumeBundle = first }
        if !result.paused.isEmpty {
            if let confirmedPlayer, result.paused.contains(confirmedPlayer) { self.confirmedPlayer = nil }
            restartMetadata()
            updateActivity()
            onChange?()
            // Avoid sending a second pause if the known player already stopped the sound.
            for _ in 0..<5 where active {
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return "Playback request cancelled." }
            }
            if !active { return nil }
        }
        _ = await SystemMediaControl.pauseExternalPlayer()
        for _ in 0..<30 {
            if Task.isCancelled { return "Playback request cancelled." }
            if !active { return nil }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return "Playback request cancelled." }
        }
        return result.error ?? "External audio is still playing. Pause it in its app to start this station."
    }
    func resumeExternalAudio(defaultPlayer: SelfRadioMusicApp) async -> String? {
        guard !Task.isCancelled, !active else { return nil }
        let bundle = resumeBundle ?? defaultPlayer.rawValue
        if await metadata.resumePlayer(bundle: bundle) {
            guard !Task.isCancelled else { return nil }
            if enabled, readMetadata, !detectedAudio { confirmedPlayer = bundle }
            restartMetadata()
            updateActivity()
            onChange?()
            return nil
        }
        guard !Task.isCancelled else { return nil }
        let error = await metadata.startDefaultPlayer(defaultPlayer)
        if error == nil, !Task.isCancelled { restartMetadata() }
        return error
    }
    private func receive(_ event: SystemAudioDetector.Event) {
        guard enabled else { return }
        switch event {
        case .muted(let value): muted = value
        case .audioAccessVerified(let value): audioAccessVerified = value
        case .activity(let value):
            if value != detectedAudio {
                detectedAudio = value
                if value { confirmedPlayer = nil }
                restartMetadata()
            }
        case .status(let message): status = message
        case .candidates(let items):
            if items != candidates {
                candidates = items
                applicationName = items.compactMap { appName($0) }.first
                restartMetadata()
            }
        }
        updateActivity()
        onChange?()
    }

    private func updateActivity() {
        let playing = enabled && (detectedAudio || confirmedPlayer != nil || (!audioAccessVerified && track?.isPlaying == true))
        if active != playing { active = playing }
    }

    private func clearTrack() { track = nil; artwork = nil; metadataStatus = "" }
    private func restartMetadata() {
        metadataTask?.cancel(); metadataTask = nil
        guard readMetadata else { clearTrack(); return }
        metadataTask = Task { [weak self] in
            var firstRead = true
            while !Task.isCancelled, let self {
                let available = SelfRadioMusicApp.allCases.map(\.rawValue).filter {
                    !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty
                }
                let audible = detectedAudio ? candidates.filter { available.contains($0) } : []
                let preferred = [resumeBundle, defaultPlayer.rawValue].compactMap { $0 } + available
                var seen = Set<String>()
                let queued = preferred.filter { available.contains($0) && seen.insert($0).inserted }
                let requests = confirmedPlayer.map { [($0, true)] }
                    ?? (detectedAudio ? audible.map { ($0, false) } : queued.map { ($0, true) })
                var selected: ExternalMediaTrack?
                var messages = Set<String>()
                for (bundle, includePaused) in requests {
                    let (value, message) = await metadata.read(bundle: bundle, includePaused: includePaused)
                    guard !Task.isCancelled, readMetadata else { return }
                    if let value {
                        if value.isPlaying { selected = value; break }
                        if selected == nil { selected = value }
                        if audioAccessVerified { break }
                    }
                    if let message { messages.insert(message) }
                }
                // Audio can resume before the detector identifies which player is audible.
                let awaitingPlayer = firstRead && detectedAudio && candidates.isEmpty
                firstRead = false
                var changed = false
                if selected != track || (selected == nil && artwork != nil && !awaitingPlayer) {
                    let preparedArtwork = if let selected { await cacheArtwork(selected) } else { nil as URL? }
                    guard !Task.isCancelled, readMetadata else { return }
                    track = selected
                    if !awaitingPlayer { artwork = preparedArtwork }
                    changed = true
                }
                let nextStatus = selected == nil ? messages.sorted().joined(separator: " ") : ""
                if metadataStatus != nextStatus { metadataStatus = nextStatus; changed = true }
                if confirmedPlayer != nil, selected?.isPlaying != true {
                    confirmedPlayer = nil
                    changed = true
                }
                updateActivity()
                if changed { onChange?() }
                do { try await Task.sleep(for: .milliseconds(active ? 850 : (audioAccessVerified ? 2000 : 1000))) } catch { return }
            }
        }
    }
    private func cacheArtwork(_ value: ExternalMediaTrack) async -> URL? {
        if let url = value.artworkURL { return url }
        guard let data = value.artworkData else { return nil }
        let key = value.player + ":" + value.id
        if let file = artworkFiles[key] {
            _ = await CoverFlowArtwork.load(file)
            return file
        }
        do {
            if artworkDirectory == nil {
                let directory = AppData.temporaryDirectory.appendingPathComponent("RadioDial-SelfRadio-Art-\(UUID())", isDirectory: true)
                artworkDirectory = directory
            }
            if artworkFiles.count >= 20 {
                let obsolete = Array(artworkFiles.values)
                Task.detached(priority: .utility) { for file in obsolete { try? FileManager.default.removeItem(at: file) } }
                artworkFiles.removeAll()
            }
            let file = artworkDirectory!.appendingPathComponent(UUID().uuidString + ".image")
            try await Task.detached(priority: .utility) {
                guard CGImageSourceCreateWithData(data as CFData, nil) != nil else { throw CocoaError(.fileReadCorruptFile) }
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: file, options: .atomic)
            }.value
            guard !Task.isCancelled else { try? FileManager.default.removeItem(at: file); return nil }
            artworkFiles[key] = file
            // Decode before publishing this URL so the new cover is already in the shared UI cache.
            _ = await CoverFlowArtwork.load(file)
            return file
        } catch { return nil }
    }
    func shutdown() {
        detector.setEnabled(false)
        metadataTask?.cancel(); metadataTask = nil
        if let directory = artworkDirectory { try? FileManager.default.removeItem(at: directory) }
        artworkDirectory = nil; artworkFiles.removeAll()
    }
}
