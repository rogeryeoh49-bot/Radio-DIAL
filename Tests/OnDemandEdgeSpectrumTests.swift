import Accelerate
import AVFoundation

@main
struct OnDemandEdgeSpectrumTests {
    static func main() {
        for rate in [44_100.0, 48_000.0] {
            let bass = measure([60], rate: rate)
            let mid = measure([500], rate: rate)
            let treble = measure([8_000], rate: rate)
            let mixed = measure([60, 8_000], rate: rate)
            let silent = measure([], rate: rate)
            precondition(bass.bass > 0.9 && bass.mid < 0.04 && bass.treble < 0.04)
            precondition(mid.mid > 0.9 && mid.bass < 0.06 && mid.treble < 0.04)
            precondition(treble.treble > 0.9 && treble.bass < 0.04 && treble.mid < 0.04)
            precondition(mixed.bass > 0.9 && mixed.treble > 0.9 && mixed.mid < 0.04)
            precondition(silent == OnDemandEdgeLevels())

            let analyzer = OnDemandEdgeSpectrum()
            _ = measure([60, 8_000], rate: rate, using: analyzer)
            let decay = measure([], rate: rate, using: analyzer, seconds: 0.2)
            precondition(decay.bass > decay.treble && decay.treble < 0.5 && decay.bass < 0.7)
            precondition(measure([], rate: rate, using: analyzer, seconds: 3) == OnDemandEdgeLevels())
            print("\(Int(rate)) Hz: 60 Hz \(bass), 500 Hz \(mid), 8 kHz \(treble), mixed \(mixed), silence \(silent)")
        }
    }

    private static func measure(_ frequencies: [Double], rate: Double, using analyzer: OnDemandEdgeSpectrum = OnDemandEdgeSpectrum(),
                                seconds: Double = 0.5) -> OnDemandEdgeLevels {
        let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 256)!
        buffer.frameLength = buffer.frameCapacity
        let channels = buffer.floatChannelData!
        let list = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
        var levels = OnDemandEdgeLevels()
        for block in 0..<Int(seconds * rate / 256) {
            for frame in 0..<256 {
                let position = Double(block * 256 + frame) / rate
                let value = frequencies.reduce(0.0) { $0 + sin(2 * .pi * $1 * position) * 0.2 }
                channels[0][frame] = Float(value)
                channels[1][frame] = -Float(value)
            }
            if let next = analyzer.consume(list, sampleRate: rate) { levels = next }
        }
        return levels
    }
}
