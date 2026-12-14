import AVFoundation

@main struct Test {
    static func main() {
        let url = URL(fileURLWithPath: "Resources/VI-radio-selection.mov")
        let buffer = VISelectionTone.loadBuffer(from: url)!
        precondition(buffer.format.sampleRate == 44_100 && buffer.format.channelCount == 2)
        precondition((2200...4500).contains(Int(buffer.frameLength)))
        let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        precondition(samples.allSatisfy(\.isFinite))
        precondition(samples.contains { abs($0) > 0.01 })
        print("Original station cue decoded successfully")
    }
}
