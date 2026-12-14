import AVFoundation

enum VISelectionTone {
    static func bundledBuffer() -> AVAudioPCMBuffer? {
        guard let url = Bundle.main.url(forResource: "VI-radio-selection", withExtension: "mov"),
              let buffer = loadBuffer(from: url),
              let channels = buffer.floatChannelData else { return nil }
        let gain: Float = 1.413 // +3 dB on the cue only.
        for channel in 0..<Int(buffer.format.channelCount) {
            for frame in 0..<Int(buffer.frameLength) {
                channels[channel][frame] *= gain
            }
        }
        return buffer
    }

    static func loadBuffer(from url: URL) -> AVAudioPCMBuffer? {
        guard let file = try? AVAudioFile(forReading: url),
              file.processingFormat.sampleRate == 44_100,
              file.processingFormat.channelCount == 2,
              (1...44_100).contains(file.length),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: AVAudioFrameCount(file.length)) else { return nil }
        do {
            try file.read(into: buffer)
            return buffer.frameLength > 0 ? buffer : nil
        } catch {
            return nil
        }
    }
}

@MainActor
final class VISoundEffects {
    enum Cue: String, CaseIterable {
        case volume = "收音机音量调节"
        case radio = "电台点播切换"
        case onDemand = "电台切换"
        case playback = "电台开启关闭"
        case interface = "电台界面开关"
    }

    // AVAudioPlayer.play() can wait for the audio device. Only this queue touches
    // the interface cue after preparation, keeping open and close sounds ordered.
    private let interfaceQueue = DispatchQueue(label: "VI.interfaceCue", qos: .userInitiated)
    private let players: [Cue: AVAudioPlayer]

    init() {
        players = Cue.allCases.reduce(into: [:]) { players, cue in
            guard let url = Bundle.main.url(forResource: cue.rawValue, withExtension: "wav",
                                            subdirectory: "VISounds"),
                  let player = try? AVAudioPlayer(contentsOf: url) else { return }
            player.prepareToPlay()
            players[cue] = player
        }
    }

    func play(_ cue: Cue, volume: Float) {
        guard volume > 0, let player = players[cue] else { return }
        if cue == .interface {
            nonisolated(unsafe) let cuePlayer = player
            interfaceQueue.async {
                cuePlayer.currentTime = 0
                cuePlayer.volume = volume
                cuePlayer.play()
            }
            return
        }
        if cue == .radio || cue == .onDemand { players[cue == .radio ? .onDemand : .radio]?.stop() }
        player.currentTime = 0
        player.volume = volume
        let started = player.play()
        #if DEBUG && RADIO_DIAL_ISOLATED_TEST
        if started { NSLog("VI cue: %@", cue.rawValue) }
        #else
        _ = started
        #endif
    }
}
