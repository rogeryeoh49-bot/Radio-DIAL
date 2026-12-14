import Accelerate
import AVFoundation
import Foundation
import ShazamKit

enum AudioTools {
    static var ffmpeg: URL? {
        let portable = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Radio Dial/Tools/ffmpeg").path
        let paths = [ProcessInfo.processInfo.environment["FFMPEG_PATH"], "/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", portable]
        return paths.compactMap { $0 }.first { FileManager.default.isExecutableFile(atPath: $0) }.map { URL(fileURLWithPath: $0) }
    }

    static func temporary(_ suffix: String) -> URL {
        AppData.temporaryDirectory.appendingPathComponent("RadioDial-\(UUID()).\(suffix)")
    }

    static let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!

    static func safeName(_ name: String) -> String {
        let separators = CharacterSet(charactersIn: "/:\\").union(.newlines).union(.controlCharacters)
        let cleaned = name.components(separatedBy: separators).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Recording" : String(cleaned.prefix(100))
    }
}

struct MeterFrame {
    var bars = Array(repeating: Float.zero, count: 32)
    var waveform = Array(repeating: Float.zero, count: 128)
    var left: Float = 0
    var right: Float = 0
}

private final class Analyzer {
    private static let fftSize = 2048
    private let setup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
    private let window: [Float] = (0..<fftSize).map { 0.5 - 0.5 * cos(2 * .pi * Float($0) / Float(fftSize - 1)) }
    private let edges: [Double] = (0...32).map {
        let hz = 45 * pow(16_000.0 / 45, Double($0) / 32)
        return hz * Double(fftSize) / AudioTools.format.sampleRate
    }
    deinit { vDSP_destroy_fftsetup(setup) }

    func frame(_ buffer: AVAudioPCMBuffer) -> MeterFrame {
        guard let channels = buffer.floatChannelData else { return MeterFrame() }
        let left = channels[0], right = channels[1]
        let count = Int(buffer.frameLength)
        var frame = MeterFrame()
        vDSP_rmsqv(left, 1, &frame.left, vDSP_Length(count))
        vDSP_rmsqv(right, 1, &frame.right, vDSP_Length(count))
        guard count == Self.fftSize else { return frame }

        let mono = (0..<count).map { (left[$0] + right[$0]) * 0.5 }
        // Trigger on a rising zero crossing so adjacent scope traces line up.
        let trigger = (8..<512).first {
            mono[$0 - 1] <= 0 && mono[$0] > 0 && mono[$0 + 8] - mono[$0 - 8] > 0.035
        } ?? 0
        let previous = mono[max(0, trigger - 1)]
        let fraction = trigger == 0 ? Float.zero : -previous / (mono[trigger] - previous)
        for index in frame.waveform.indices {
            let sample = max(0, trigger - 1) + index * 8
            frame.waveform[index] = mono[sample] + (mono[sample + 1] - mono[sample]) * fraction
        }

        var real = zip(mono, window).map { $0.0 * $0.1 }
        var imaginary = Array(repeating: Float.zero, count: count)
        real.withUnsafeMutableBufferPointer { re in
            imaginary.withUnsafeMutableBufferPointer { im in
                var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                vDSP_fft_zip(setup, &split, 1, 11, FFTDirection(FFT_FORWARD))
            }
        }
        func magnitude(_ bin: Int) -> Float { hypotf(real[bin], imaginary[bin]) }

        for band in frame.bars.indices {
            let midpoint = sqrt(edges[band] * edges[band + 1])
            let bin = Int(midpoint)
            let left = magnitude(bin)
            let estimate = left + (magnitude(bin + 1) - left) * Float(midpoint - Double(bin))
            let first = Int(ceil(edges[band]))
            let last = Int(edges[band + 1])
            var peak = estimate
            if first <= last {
                for bin in first...last { peak = max(peak, magnitude(bin)) }
            }
            let db = 20 * log10(max(0.0001, peak / (Float(count) / 4)))
            frame.bars[band] = min(1, max(0, (db + 62) / 55))
        }
        return frame
    }
}

enum TuningStatic {
    static func makeBuffer() -> AVAudioPCMBuffer? {
        let format = AudioTools.format
        let count = Int(format.sampleRate * 2)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(count)

        var generator: UInt32 = 0x6e49_2531
        var upper: Float = 0
        var lower: Float = 0
        for index in 0..<count {
            generator = 1_664_525 &* generator &+ 1_013_904_223
            let noise = Float(generator >> 8) / 8_388_608 - 1
            let time = Float(index) / Float(count - 1)
            // Vary the filter and level gently over the loop.
            upper += (0.32 + 0.10 * sin(4 * .pi * time)) * (noise - upper)
            lower += 0.036 * (noise - lower)
            let edgeFade = min(1, min(time, 1 - time) / 0.004)
            let flutter = 0.82 + 0.18 * cos(14 * .pi * time)
            let sample = 0.15 * (upper - lower) * edgeFade * flutter
            channels[0][index] = sample
            channels[1][index] = sample
        }
        return buffer
    }
}

final class StreamAudio {
    private let engine = AVAudioEngine()
    private let node = AVAudioPlayerNode()
    private let tuningNode = AVAudioPlayerNode()
    private let selectionNode = AVAudioPlayerNode()
    private var selectionGain: Float = 1
    private lazy var selectionTone = VISelectionTone.bundledBuffer()
    private lazy var tuningSound = TuningStatic.makeBuffer()
    private let equalizer = AVAudioUnitEQ(numberOfBands: 5)
    private var reader: Decoder?
    private var configurationObserver: NSObjectProtocol?
    private let capture = Capture()
    var onFailure: (String) -> Void = { _ in }
    var onStarted: (TimeInterval) -> Void = { _ in }
    var onAudiblePlayback: () -> Void = {}
    var onMetadata: (PlaylistMetadata) -> Void = { _ in }
    var onEnded: () -> Void = {}
    var onRecordingInterrupted: (String) -> Void = { _ in }
    var lastAudioOutput: TimeInterval? { reader?.lastAudioOutput }
    var onSaved: (Result<URL, Error>) -> Void = { _ in }
    private var icy: ICY?
    private var playlistMetadata: Task<Void, Never>?
    var frame: MeterFrame { reader?.latest ?? MeterFrame() }
    var duration: Double { reader?.duration ?? 0 }

    init() {
        engine.attach(node)
        engine.attach(tuningNode)
        engine.connect(tuningNode, to: engine.mainMixerNode, format: AudioTools.format)
        engine.attach(selectionNode)
        engine.connect(selectionNode, to: engine.mainMixerNode, format: AudioTools.format)
        engine.attach(equalizer)
        engine.connect(node, to: equalizer, format: AudioTools.format)
        engine.connect(equalizer, to: engine.mainMixerNode, format: AudioTools.format)
        for (index, hz) in [Float(60), 250, 1_000, 4_000, 16_000].enumerated() {
            let band = equalizer.bands[index]
            band.filterType = .parametric
            band.frequency = hz
            band.bandwidth = 1.65
            band.bypass = false
        }
        capture.onInterrupted = { [weak self] in self?.onRecordingInterrupted($0) }
        capture.onSaved = { [weak self] in self?.onSaved($0) }
        configurationObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            // Restart the engine only after Core Audio leaves its configuration callback.
            DispatchQueue.main.async { [weak self] in
                guard let self, let reader = self.reader else { return }
                self.recoverOutput(for: reader, retries: 3)
            }
        }
    }

    deinit {
        if let configurationObserver { NotificationCenter.default.removeObserver(configurationObserver) }
    }

    private func recoverOutput(for decoder: Decoder, retries: Int) {
        guard reader === decoder else { return }
        do {
            if !engine.isRunning { try engine.start() }
            if !decoder.isPaused, !node.isPlaying { node.play() }
        } catch {
            guard retries > 0 else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self, weak decoder] in
                guard let self, let decoder else { return }
                self.recoverOutput(for: decoder, retries: retries - 1)
            }
        }
    }

    func prepareSystemAudioMonitoring() throws {
        // Register our silent output process so Core Audio can exclude it from Self Radio.
        if !engine.isRunning { try engine.start() }
    }

    func play(_ source: Source, seek: Double = 0, profile: String = "Balanced", proxy: String = "", tuningEffect: Bool = false) throws {
        halt()
        guard let executable = AudioTools.ffmpeg else { throw DialError.missingDecoder }
        if !engine.isRunning { try engine.start() }
        let decoder = Decoder(node: node, capture: capture, audible: node.volume > 0)
        let isPlaylist = source.isRadio && ["m3u", "m3u8"].contains(source.url.pathExtension.lowercased())
        if isPlaylist {
            decoder.onPlaylist = { [weak self, weak decoder] url in
                guard let self, self.reader === decoder else { return }
                self.watchPlaylist(url, proxy: proxy)
            }
        }
        reader = decoder
        decoder.onStarted = { [weak self, weak decoder] outputTime in
            guard let self, self.reader === decoder else { return }
            self.tuningNode.stop()
            if isPlaylist && self.playlistMetadata == nil { self.watchPlaylist(source.url, proxy: proxy) }
            self.onStarted(outputTime)
        }
        decoder.onAudiblePlayback = { [weak self, weak decoder] in
            guard let self, self.reader === decoder else { return }
            self.onAudiblePlayback()
        }
        decoder.onExit = { [weak self, weak decoder] decoded, error in
            guard let self, self.reader === decoder else { return }
            if decoded && !source.isRadio { self.onEnded() }
            else { self.onFailure(error ?? DialError.noAudio.localizedDescription) }
        }
        try decoder.start(executable: executable, source: source, seek: seek, profile: profile, proxy: proxy)
        node.play()
        if tuningEffect, let tuningSound {
            tuningNode.scheduleBuffer(tuningSound, at: nil, options: .loops)
            tuningNode.play()
        }
        if source.isRadio && !isPlaylist {
            let monitor = ICY()
            icy = monitor
            monitor.start(source.url, proxy: proxy) { [weak self, weak monitor] title in
                guard let self, self.icy === monitor else { return }
                self.onMetadata(PlaylistMetadata.icyTrack(title) ?? PlaylistMetadata(name: title, artwork: nil))
            }
        }
    }

    private func watchPlaylist(_ url: URL, proxy: String) {
        playlistMetadata?.cancel()
        playlistMetadata = Task { @MainActor [weak self] in
            await PlaylistMetadata.watch(url, proxy: proxy) { [weak self] track in
                self?.onMetadata(track)
            }
        }
    }

    func halt() {
        playlistMetadata?.cancel()
        playlistMetadata = nil
        icy?.stop()
        icy = nil
        reader?.stop()
        reader = nil
        node.stop()
        tuningNode.stop()
    }

    func playStatic() throws {
        halt()
        guard let tuningSound else { return }
        if !engine.isRunning { try engine.start() }
        tuningNode.scheduleBuffer(tuningSound, at: nil, options: .loops)
        tuningNode.play()
    }

    func playSelectionTone(favorite: Bool) {
        guard node.volume > 0, let selectionTone else { return }
        do {
            if !engine.isRunning { try engine.start() }
        } catch { return }
        selectionNode.stop()
        selectionGain = favorite ? 1 : 0.82
        selectionNode.volume = node.volume * selectionGain
        selectionNode.scheduleBuffer(selectionTone)
        selectionNode.play()
    }

    func pause(_ paused: Bool) {
        reader?.setPaused(paused)
        if paused { node.pause() } else { node.play() }
    }
    func setVolume(_ value: Float) {
        node.volume = value
        reader?.setAudible(value > 0)
        tuningNode.volume = value
        selectionNode.volume = value * selectionGain
    }
    func setBalance(_ value: Float) { node.pan = value }
    func setEQ(_ values: [Double]) {
        for (band, gain) in zip(equalizer.bands, values) { band.gain = Float(gain) }
    }
    func setEQEnabled(_ enabled: Bool) { equalizer.bypass = !enabled }
    func elapsed() -> Double {
        guard let render = node.lastRenderTime, let time = node.playerTime(forNodeTime: render) else { return 0 }
        return max(0, Double(time.sampleTime) / time.sampleRate)
    }

    func record(_ source: Source, options: CaptureOptions, title: String) throws {
        try capture.start(source, options: options, title: title)
    }
    func stopRecording() { capture.finish() }
    func afterRecordingsSaved(_ handler: @escaping () -> Void) { capture.afterSaved(handler) }
    func splitRecording(_ title: String) { capture.split(title) }
    func resetRecognitionSample() { reader?.resetRecognitionSample() }

    func recognitionSample(minimumPackets: Int = 61) throws -> URL {
        guard let reader else { throw DialError.noAudio }
        return try reader.sample(minimumPackets: minimumPackets)
    }
}

private final class DecoderBuffers {
    private let condition = NSCondition()
    private let capacity = 9
    private var outstanding = 0
    private var cancelled = false

    func reserve() -> Bool {
        condition.lock()
        defer { condition.unlock() }
        while outstanding >= capacity && !cancelled { condition.wait() }
        guard !cancelled else { return false }
        outstanding += 1
        return true
    }

    func finish() {
        condition.lock()
        outstanding -= 1
        condition.signal()
        condition.unlock()
    }

    func cancel() {
        condition.lock()
        cancelled = true
        condition.broadcast()
        condition.unlock()
    }

    func waitUntilDrained() {
        condition.lock()
        defer { condition.unlock() }
        while outstanding > 0 && !cancelled {
            let count = outstanding
            let deadline = Date().addingTimeInterval(0.65)
            while outstanding == count && !cancelled {
                if !condition.wait(until: deadline) { return }
            }
        }
    }
}

private final class Decoder {
    private let node: AVAudioPlayerNode
    private let capture: Capture
    private let process = Process()
    private let output = Pipe()
    private let errors = Pipe()
    private let buffers = DecoderBuffers()
    private let analyzer = Analyzer()
    private let lock = NSLock()
    private var stopped = false
    private let meterLock = NSLock()
    private var last = MeterFrame()
    private var outputTime: TimeInterval?
    private var audible: Bool
    private var paused = false
    private var playbackAttempt = 0
    private var pendingAudiblePlayback = false
    private var reportedAudiblePlayback = false
    private var snippets: [Data] = []
    private var details = ""
    private var reportedPlaylist = false
    private var length: Double = 0
    var onStarted: (TimeInterval) -> Void = { _ in }
    var onAudiblePlayback: () -> Void = {}
    var onPlaylist: (URL) -> Void = { _ in }
    var onExit: (Bool, String?) -> Void = { _, _ in }
    var lastAudioOutput: TimeInterval? { meterLock.withLock { outputTime } }
    var latest: MeterFrame { meterLock.withLock { last } }
    var isPaused: Bool { meterLock.withLock { paused } }
    var duration: Double { lock.withLock { length } }

    init(node: AVAudioPlayerNode, capture: Capture, audible: Bool) {
        self.node = node
        self.capture = capture
        self.audible = audible
    }

    func setPaused(_ value: Bool) {
        meterLock.withLock {
            paused = value
            playbackAttempt += 1
            reportedAudiblePlayback = false
            pendingAudiblePlayback = false
        }
    }

    func setAudible(_ value: Bool) {
        meterLock.withLock { audible = value }
    }

    private func didPlay(_ frame: MeterFrame) {
        let outputTime = ProcessInfo.processInfo.systemUptime
        let (first, attempt) = meterLock.withLock { () -> (Bool, Int?) in
            let first = self.outputTime == nil
            self.outputTime = outputTime
            last = frame
            guard audible, !paused, !pendingAudiblePlayback, !reportedAudiblePlayback,
                  frame.left > 0 || frame.right > 0 else { return (first, nil) }
            pendingAudiblePlayback = true
            return (first, playbackAttempt)
        }
        guard first || attempt != nil else { return }
        DispatchQueue.main.async {
            if first { self.onStarted(outputTime) }
            guard let attempt else { return }
            let completed = self.meterLock.withLock {
                guard self.playbackAttempt == attempt else { return false }
                self.pendingAudiblePlayback = false
                self.reportedAudiblePlayback = self.audible && !self.paused
                return self.reportedAudiblePlayback
            }
            if completed { self.onAudiblePlayback() }
        }
    }

    func start(executable: URL, source: Source, seek: Double, profile: String, proxy: String) throws {
        process.executableURL = executable
        var args = ["-hide_banner", "-nostdin", "-loglevel", "info"]
        if !source.url.isFileURL {
            args += ["-rw_timeout", "12000000", "-reconnect", "1", "-reconnect_streamed", "1", "-reconnect_delay_max", "3"]
            if profile == "Low latency" { args += ["-analyzeduration", "1000000", "-probesize", "32768"] }
            if profile == "Stable" { args += ["-analyzeduration", "6000000", "-probesize", "1500000"] }
            if !proxy.isEmpty { args += ["-http_proxy", proxy] }
        }
        if seek > 0 { args += ["-ss", String(seek)] }
        args += ["-i", source.url.isFileURL ? source.url.path : source.url.absoluteString, "-vn", "-sn", "-dn",
                 "-ac", "2", "-ar", "44100", "-c:a", "pcm_f32le", "-f", "f32le", "pipe:1"]
        process.arguments = args
        process.standardOutput = output
        process.standardError = errors
        errors.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil; return }
            guard let self, let text = String(data: data, encoding: .utf8) else { return }
            self.lock.withLock {
                self.details = String((self.details + text).suffix(4000))
                if !self.reportedPlaylist,
                   let opening = self.details.range(of: #"(?m)^\[hls @ [^\]]+\] Opening 'https?://[^'\r\n]+\.m3u8(?:\?[^'\r\n]*)?' for reading"#, options: .regularExpression),
                   let address = self.details[opening].split(separator: "'").dropFirst().first,
                   let playlist = Catalog.webURL(String(address)) {
                    self.reportedPlaylist = true
                    DispatchQueue.main.async { self.onPlaylist(playlist) }
                }
                if let range = self.details.range(of: #"Duration: [0-9]+:[0-9]+:[0-9]+(?:\.[0-9]+)?"#, options: .regularExpression) {
                    let pieces = self.details[range].dropFirst(10).split(separator: ":").compactMap { Double($0) }
                    if pieces.count == 3 { self.length = pieces[0] * 3600 + pieces[1] * 60 + pieces[2] }
                }
            }
        }
        do { try process.run() }
        catch { errors.fileHandleForReading.readabilityHandler = nil; throw error }
        DispatchQueue.global(qos: .userInitiated).async { self.consume() }
    }

    func stop() {
        lock.withLock { stopped = true }
        buffers.cancel()
        if process.isRunning { process.terminate() }
    }

    private func consume() {
        let handle = output.fileHandleForReading
        var started = false
        var pending = Data()
        let batch = 2048 * 2 * MemoryLayout<Float>.size
        while !lock.withLock({ stopped }) {
            let bytes = (try? handle.read(upToCount: batch - pending.count)) ?? Data()
            pending.append(bytes)
            if pending.count < batch && !bytes.isEmpty { continue }
            let count = pending.count / 8
            if count == 0 { break }
            guard let buffer = AVAudioPCMBuffer(pcmFormat: AudioTools.format, frameCapacity: AVAudioFrameCount(count)),
                  let channels = buffer.floatChannelData else { break }
            buffer.frameLength = AVAudioFrameCount(count)
            pending.withUnsafeBytes { raw in
                for i in 0..<count {
                    channels[0][i] = raw.loadUnaligned(fromByteOffset: i * 8, as: Float.self)
                    channels[1][i] = raw.loadUnaligned(fromByteOffset: i * 8 + 4, as: Float.self)
                }
            }
            guard buffers.reserve() else { break }
            let frame = analyzer.frame(buffer)
            let queued = lock.withLock {
                guard !stopped else { return false }
                snippets.append(pending)
                if snippets.count > 300 { snippets.removeFirst() }
                capture.append(buffer)
                node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self, buffers] _ in
                    // Display the buffer just heard, rather than audio still in the queue.
                    self?.didPlay(frame)
                    buffers.finish()
                }
                return true
            }
            if !queued {
                buffers.finish()
                break
            }
            started = true
            pending.removeAll(keepingCapacity: true)
            if bytes.isEmpty { break }
        }
        // Closing the pipe on its reader thread releases FFmpeg if cancellation
        // left it blocked writing PCM while the playback queue was full.
        try? handle.close()
        buffers.waitUntilDrained()
        if lock.withLock({ stopped }) { return }
        let wasStarted = started
        let message = lock.withLock {
            details.components(separatedBy: .newlines).reversed().first {
                $0.contains("Error") || $0.contains("failed") || $0.contains("Forbidden")
            }?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        DispatchQueue.main.async { self.onExit(wasStarted, message) }
    }

    func resetRecognitionSample() { lock.withLock { snippets.removeAll(keepingCapacity: true) } }

    func sample(minimumPackets: Int) throws -> URL {
        let packets = lock.withLock { snippets }
        guard packets.count >= minimumPackets else { throw DialError.noAudio }
        let url = AudioTools.temporary("wav")
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16
        ])
        for packet in packets {
            let count = packet.count / 8
            guard let buffer = AVAudioPCMBuffer(pcmFormat: AudioTools.format, frameCapacity: AVAudioFrameCount(count)),
                  let channels = buffer.floatChannelData else { continue }
            buffer.frameLength = AVAudioFrameCount(count)
            packet.withUnsafeBytes { raw in
                for i in 0..<count {
                    channels[0][i] = raw.loadUnaligned(fromByteOffset: i * 8, as: Float.self)
                    channels[1][i] = raw.loadUnaligned(fromByteOffset: i * 8 + 4, as: Float.self)
                }
            }
            try file.write(from: buffer)
        }
        return url
    }
}

private final class Capture {
    private struct Part {
        let temporary: URL
        let output: URL
        let title: String
        var file: AVAudioFile?
        var frames = 0
    }
    private let lock = NSLock()
    private let writer = DispatchQueue(label: "RadioDial.recording-write")
    private let conversion = DispatchQueue(label: "RadioDial.recording-encode")
    private var generation = 0
    private var accepting = false
    private var queuedBuffers = 0

    // The writer queue exclusively owns the open recording.
    private var part: Part?
    private var source: Source?
    private var options = CaptureOptions()
    var onSaved: (Result<URL, Error>) -> Void = { _ in }
    var onInterrupted: (String) -> Void = { _ in }

    func start(_ source: Source, options: CaptureOptions, title: String) throws {
        try writer.sync {
            try FileManager.default.createDirectory(at: options.folder, withIntermediateDirectories: true)
            self.options = options
            self.source = source
            part = try makePart(title: title)
            lock.withLock {
                generation += 1
                accepting = true
            }
        }
    }

    private func makePart(title: String) throws -> Part {
        let label = options.prefix.isEmpty ? source?.title ?? "Radio" : options.prefix
        let safe = AudioTools.safeName(options.split && !title.isEmpty ? "\(label) – \(title)" : label)
        let date = DateFormatter()
        date.dateFormat = "yyyy-MM-dd HH-mm-ss"
        let name = "\(safe) • \(date.string(from: Date())) • \(UUID().uuidString.prefix(5))"
        let output = options.folder.appendingPathComponent(name).appendingPathExtension(options.format)
        let temporary = options.folder.appendingPathComponent(".RadioDial-\(UUID()).wav")
        let file = try AVAudioFile(forWriting: temporary, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 2, AVLinearPCMBitDepthKey: 16
        ])
        return Part(temporary: temporary, output: output, title: title, file: file)
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard accepting else { return }
            let recording = generation
            guard queuedBuffers < 64 else {
                accepting = false
                writer.async {
                    self.finishPart()
                    self.reportInterrupted("Disk writes fell behind. Recording stopped.", recording: recording)
                }
                return
            }
            queuedBuffers += 1
            writer.async {
                defer { self.lock.withLock { self.queuedBuffers -= 1 } }
                guard let file = self.part?.file else { return }
                do {
                    try file.write(from: buffer)
                    self.part?.frames += Int(buffer.frameLength)
                } catch {
                    self.interrupt(error, recording: recording)
                }
            }
        }
    }

    func split(_ title: String) {
        lock.withLock {
            guard accepting, !title.isEmpty else { return }
            let recording = generation
            writer.async {
                guard self.options.split, let part = self.part, part.title != title else { return }
                self.finishPart()
                do { self.part = try self.makePart(title: title) }
                catch { self.interrupt(error, recording: recording) }
            }
        }
    }

    func finish() {
        lock.withLock {
            accepting = false
            generation += 1
            writer.async { self.finishPart() }
        }
    }

    func afterSaved(_ handler: @escaping () -> Void) {
        writer.async { self.conversion.async { DispatchQueue.main.async(execute: handler) } }
    }

    private func interrupt(_ error: Error, recording: Int) {
        lock.withLock { if generation == recording { accepting = false } }
        finishPart()
        reportInterrupted(error.localizedDescription, recording: recording)
    }

    private func reportInterrupted(_ message: String, recording: Int) {
        DispatchQueue.main.async {
            guard self.lock.withLock({ self.generation == recording }) else { return }
            self.onInterrupted(message)
        }
    }

    private func finishPart() {
        guard var saved = part else { return }
        part = nil
        saved.file = nil
        let options = self.options
        let fallbackTitle = source?.title ?? "Radio"
        conversion.async {
            do {
                if saved.frames == 0 {
                    try? FileManager.default.removeItem(at: saved.temporary)
                    throw DialError.noAudio
                }
                guard let executable = AudioTools.ffmpeg else { throw DialError.missingDecoder }
                let result = saved.output.deletingLastPathComponent().appendingPathComponent(".RadioDial-\(UUID()).\(options.format)")
                defer { try? FileManager.default.removeItem(at: result) }
                let process = Process()
                process.executableURL = executable
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
                var arguments = ["-nostdin", "-v", "error", "-i", saved.temporary.path, "-metadata", "title=\(saved.title.isEmpty ? fallbackTitle : saved.title)"]
                if !options.artist.isEmpty { arguments += ["-metadata", "artist=\(options.artist)"] }
                if !options.album.isEmpty { arguments += ["-metadata", "album=\(options.album)"] }
                if ["mp3", "ogg"].contains(options.format) { arguments += ["-b:a", "\(options.bitrate)k"] }
                process.arguments = arguments + [result.path]
                try process.run()
                process.waitUntilExit()
                guard process.terminationStatus == 0 else { throw DialError.invalidResponse }
                try FileManager.default.moveItem(at: result, to: saved.output)
                try? FileManager.default.removeItem(at: saved.temporary)
                DispatchQueue.main.async { self.onSaved(.success(saved.output)) }
            } catch {
                if FileManager.default.fileExists(atPath: saved.temporary.path) {
                    let recovery = saved.output.deletingPathExtension().appendingPathExtension("wav")
                    try? FileManager.default.moveItem(at: saved.temporary, to: recovery)
                }
                DispatchQueue.main.async { self.onSaved(.failure(error)) }
            }
        }
    }
}

private final class ICY: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private var session: URLSession?
    private var interval = 0
    private var skip = 0
    private var metadataLength: Int?
    private var bytes = Data()
    private var previous = ""
    private var report: (String) -> Void = { _ in }

    func start(_ url: URL, proxy: String, report: @escaping (String) -> Void) {
        self.report = report
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 86_400
        if let proxy = URL(string: proxy), let host = proxy.host, let port = proxy.port {
            config.connectionProxyDictionary = ["HTTPEnable": 1, "HTTPProxy": host, "HTTPPort": port,
                                                "HTTPSEnable": 1, "HTTPSProxy": host, "HTTPSPort": port]
        }
        session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        var request = URLRequest(url: url)
        request.setValue("1", forHTTPHeaderField: "Icy-MetaData")
        request.setValue("RadioDial/1.0", forHTTPHeaderField: "User-Agent")
        session?.dataTask(with: request).resume()
    }

    func stop() { session?.invalidateAndCancel(); session = nil }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        interval = Int((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "icy-metaint") ?? "") ?? 0
        skip = interval
        completionHandler(interval > 0 ? .allow : .cancel)
        if interval <= 0 { session.finishTasksAndInvalidate() }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        bytes.append(data)
        while !bytes.isEmpty {
            if skip > 0 {
                let consumed = min(skip, bytes.count)
                bytes.removeFirst(consumed)
                skip -= consumed
                continue
            }
            if metadataLength == nil { metadataLength = Int(bytes.removeFirst()) * 16 }
            guard let count = metadataLength, bytes.count >= count else { return }
            let block = Data(bytes.prefix(count))
            bytes.removeFirst(count)
            metadataLength = nil
            skip = interval
            guard count > 0, let string = String(data: block, encoding: .utf8) ?? String(data: block, encoding: .isoLatin1),
                  let start = string.range(of: "StreamTitle='"),
                  let end = string.range(of: "';", range: start.upperBound..<string.endIndex) else { continue }
            let title = String(string[start.upperBound..<end.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !title.isEmpty, title != previous {
                previous = title
                DispatchQueue.main.async { self.report(title) }
            }
        }
    }
}

enum Recognition {
    struct Match: Decodable {
        var artist: String
        var title: String
        var artwork: URL?
        var originalArtwork: URL? = nil
    }
    private struct Failure: Decodable { var error: String }
    static func match(_ sample: URL) async throws -> Match {
        let support = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Radio Dial")
        let python = support.appendingPathComponent("Recognition/bin/python")
        if FileManager.default.isExecutableFile(atPath: python.path),
           let script = Bundle.main.url(forResource: "recognize", withExtension: "py") {
            return try await Task.detached {
                let process = Process()
                let pipe = Pipe()
                process.executableURL = python
                process.arguments = [script.path, sample.path]
                process.standardOutput = pipe
                process.standardError = FileHandle.nullDevice
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                if process.terminationStatus == 0, let match = try? JSONDecoder().decode(Match.self, from: data) { return match }
                if let failure = try? JSONDecoder().decode(Failure.self, from: data) {
                    throw NSError(domain: "RadioDial.Recognition", code: 1, userInfo: [NSLocalizedDescriptionKey: failure.error])
                }
                throw DialError.noTrack
            }.value
        }

        let generator = SHSignatureGenerator()
        let input = try AVAudioFile(forReading: sample)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: AVAudioFrameCount(input.length)) else { throw DialError.noAudio }
        try input.read(into: buffer)
        try generator.append(buffer, at: nil)
        let session = SHSession()
        switch await session.result(from: generator.signature()) {
        case .match(let match):
            guard let item = match.mediaItems.first, let title = item.title else { throw DialError.noTrack }
            return Match(artist: item.artist ?? "", title: title, artwork: item.artworkURL)
        case .noMatch: throw DialError.noTrack
        case .error(let error, _): throw error
        @unknown default: throw DialError.noTrack
        }
    }
}
