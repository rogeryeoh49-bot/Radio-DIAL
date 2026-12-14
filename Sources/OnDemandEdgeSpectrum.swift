import Accelerate
import CoreGraphics
import CoreMedia
import ScreenCaptureKit
import os

struct OnDemandEdgeLevels: Equatable, Sendable {
    var bass: Float = 0
    var mid: Float = 0
    var treble: Float = 0
}

/// Each call belongs to the same serial sample queue. All FFT storage is allocated up front.
final class OnDemandEdgeSpectrum {
    private static let size = 2048
    private let setup = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
    private let window: [Float] = (0..<size).map { 0.5 - 0.5 * cos(2 * .pi * Float($0) / Float(size - 1)) }
    private var real = [Float](repeating: 0, count: size)
    private var imaginary = [Float](repeating: 0, count: size)
    private var samples = [Float](repeating: 0, count: size)
    private var rightSamples = [Float](repeating: 0, count: size)
    private var cursor = 0
    private var frames = 0
    private var rate = 0.0
    private var interval = 0
    private var bins = SIMD4<Int>(repeating: 0)
    private var bass = Band(attack: 0.045, release: 0.3)
    private var mid = Band(attack: 0.05, release: 0.2)
    private var treble = Band(attack: 0.026, release: 0.15)

    deinit { vDSP_destroy_fftsetup(setup) }

    func consume(_ buffers: UnsafeMutableAudioBufferListPointer, sampleRate: Double) -> OnDemandEdgeLevels? {
        guard sampleRate.isFinite, sampleRate >= 8_000, sampleRate <= 384_000,
              let first = buffers.first, first.mNumberChannels > 0 else { return nil }
        if rate != sampleRate {
            rate = sampleRate
            interval = Int(rate / 30)
            let hz = SIMD4<Double>(20, 250, 2_000, 16_000)
            for band in 0..<4 { bins[band] = min(Self.size / 2, Int(ceil(hz[band] / rate * Double(Self.size)))) }
            for index in 0..<Self.size { samples[index] = 0; rightSamples[index] = 0 }
            cursor = 0
            frames = 0
            bass.reset()
            mid.reset()
            treble.reset()
        }
        let planar = buffers.count > 1 && first.mNumberChannels == 1
        let stride = Int(first.mNumberChannels)
        let second = planar ? buffers[1] : first
        guard let left = first.mData?.assumingMemoryBound(to: Float.self),
              let right = second.mData?.assumingMemoryBound(to: Float.self) else { return nil }
        let frameCount = Int(min(first.mDataByteSize, second.mDataByteSize)) / (stride * MemoryLayout<Float>.size)
        let rightOffset = !planar && stride > 1 ? 1 : 0
        var latest: OnDemandEdgeLevels?
        var offset = 0
        while offset < frameCount {
            let count = min(frameCount - offset, Self.size - cursor, interval - frames)
            let input = offset * stride
            samples.withUnsafeMutableBufferPointer { buffer in
                vDSP_mmov(left + input, buffer.baseAddress! + cursor, 1, vDSP_Length(count), vDSP_Length(stride), 1)
            }
            rightSamples.withUnsafeMutableBufferPointer { buffer in
                vDSP_mmov(right + input + rightOffset, buffer.baseAddress! + cursor, 1, vDSP_Length(count), vDSP_Length(stride), 1)
            }
            cursor = (cursor + count) & (Self.size - 1)
            offset += count
            frames += count
            if frames == interval {
                frames = 0
                latest = analyze(delta: Double(interval) / rate)
            }
        }
        return latest
    }

    private func analyze(delta: Double) -> OnDemandEdgeLevels {
        let cursor = self.cursor
        let tail = Self.size - cursor
        func applyWindow(_ source: [Float], to output: UnsafeMutablePointer<Float>) {
            source.withUnsafeBufferPointer { input in
                window.withUnsafeBufferPointer { weights in
                    vDSP_vmul(input.baseAddress! + cursor, 1, weights.baseAddress!, 1, output, 1, vDSP_Length(tail))
                    if cursor > 0 {
                        vDSP_vmul(input.baseAddress!, 1, weights.baseAddress! + tail, 1, output + tail, 1, vDSP_Length(cursor))
                    }
                }
            }
        }
        real.withUnsafeMutableBufferPointer { re in
            imaginary.withUnsafeMutableBufferPointer { im in
                applyWindow(samples, to: re.baseAddress!)
                applyWindow(rightSamples, to: im.baseAddress!)
                var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                vDSP_fft_zip(setup, &split, 1, 11, FFTDirection(FFT_FORWARD))
            }
        }

        func decibels(_ band: Int) -> Float {
            var energy: Float = 0
            for bin in bins[band]..<bins[band + 1] {
                // Conjugate bins recover the two real-channel powers without cancelling stereo.
                let mirror = Self.size - bin
                energy += real[bin] * real[bin] + imaginary[bin] * imaginary[bin]
                        + real[mirror] * real[mirror] + imaginary[mirror] * imaginary[mirror]
            }
            let size = Float(Self.size)
            guard energy.isFinite else { return -120 }
            return 10 * log10f(max(1e-12, energy / (2 * size * size * 0.375)))
        }
        return OnDemandEdgeLevels(bass: bass.update(decibels(0), delta: delta),
                                  mid: mid.update(decibels(1), delta: delta),
                                  treble: treble.update(decibels(2), delta: delta))
    }

    private struct Band {
        let attack: Double
        let release: Double
        var reference: Float = -23
        var level: Float = 0

        mutating func reset() {
            reference = -23
            level = 0
        }

        mutating func update(_ db: Float, delta: Double) -> Float {
            let floor: Float = -63
            if db > floor {
                reference = max(-35, db, reference - Float(delta * 2.5))
            }
            let gate = min(1, max(0, (db - floor) / 12))
            let target = gate * min(1, max(0, (db - (reference - 30)) / 30))
            let time = target > level ? attack : release
            level += (target - level) * Float(1 - exp(-delta / time))
            if level < 0.001 { level = 0 }
            return level
        }
    }
}

/// ScreenCaptureKit resolves the application's WebKit helper audio. The stream installs
/// only an audio output and filters by the Radio Dial PID, never by a generic WebKit ID.
final class OnDemandEdgeAudio: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.radiodial.edge-spectrum", qos: .userInitiated)
    private let analyzer = OnDemandEdgeSpectrum()
    private struct Sample: Sendable {
        var levels = OnDemandEdgeLevels()
        var time: UInt64 = 0
    }
    private let latest = OSAllocatedUnfairLock(initialState: Sample())
    private let onFailure: @Sendable () -> Void

    init(onFailure: @escaping @Sendable () -> Void) {
        self.onFailure = onFailure
    }

    func readLevels() -> OnDemandEdgeLevels {
        let sample = latest.withLock { $0 }
        let age = Double(DispatchTime.now().uptimeNanoseconds - sample.time) / 1e9
        let delay = max(0, age - 0.12)
        func decay(_ level: Float, time: Double) -> Float {
            let value = level * Float(exp(-delay / time))
            return value < 0.002 ? 0 : value
        }
        return OnDemandEdgeLevels(bass: decay(sample.levels.bass, time: 0.30),
                                  mid: decay(sample.levels.mid, time: 0.20),
                                  treble: decay(sample.levels.treble, time: 0.15))
    }

    @MainActor
    func run(displayID: CGDirectDisplayID?, onStarted: @MainActor () -> Void) async throws {
        // The edge spectrum is optional. Starting or restoring the mini-player
        // may use existing permission, but must not trigger a consent prompt.
        guard CGPreflightScreenCaptureAccess() else {
            throw CocoaError(.userCancelled)
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        try Task.checkCancellation()
        guard let app = content.applications.first(where: { $0.processID == getpid() }),
              let display = content.displays.first(where: { $0.displayID == displayID }) ?? content.displays.first else {
            throw CocoaError(.featureUnsupported)
        }
        let filter = SCContentFilter(display: display, including: [app], exceptingWindows: [])
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = false
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        defer {
            try? stream.removeStreamOutput(self, type: .audio)
        }
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try await stream.startCapture()
        if !Task.isCancelled { onStarted() }
        do { try await Task.sleep(for: .seconds(86400 * 365)) } catch {
            try? await stream.stopCapture()
            throw error
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: any Error) { onFailure() }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, let format = buffer.formatDescription?.audioStreamBasicDescription,
              format.mFormatID == kAudioFormatLinearPCM, format.mBitsPerChannel == 32,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0 else { return }
        try? buffer.withAudioBufferList { buffers, _ in
            guard let levels = analyzer.consume(buffers, sampleRate: format.mSampleRate) else { return }
            let now = DispatchTime.now().uptimeNanoseconds
            _ = latest.withLockIfAvailable { $0 = Sample(levels: levels, time: now) }
        }
    }
}
