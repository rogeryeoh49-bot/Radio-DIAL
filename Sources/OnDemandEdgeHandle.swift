import AppKit
import ImageIO
import SwiftUI

enum OnDemandEdgeStatus: String {
    case loading, buffering, playing, paused, stopped, error

    var symbol: String? {
        switch self {
        case .playing: "pause.fill"
        case .paused: "play.fill"
        case .stopped: "stop.fill"
        case .error: "exclamationmark"
        case .loading, .buffering: nil
        }
    }
}

struct OnDemandEdgePalette: Sendable {
    private struct Tint: Sendable {
        let hue: Double
        let saturation: Double
    }

    let top: Color
    let middle: Color
    let bottom: Color
    let treble: Color
    let bass: Color

    static let fallback = OnDemandEdgePalette(
        top: Color(white: 0.37), middle: Color(white: 0.20), bottom: Color(white: 0.10),
        treble: Color(white: 0.88), bass: Color(white: 0.64))

    static func extract(from url: URL, preparedImage: CGImage?) -> Self {
        let size = 40
        let image = preparedImage ?? CGImageSourceCreateWithURL(url as CFURL, nil).flatMap {
            CGImageSourceCreateThumbnailAtIndex($0, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: size * 2
            ] as CFDictionary)
        }
        guard let image, let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue |
                                        CGBitmapInfo.byteOrder32Big.rawValue),
              let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return .fallback }
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        var weights = [Double](repeating: 0, count: 36)
        var saturations = weights
        for offset in stride(from: 0, to: size * size * 4, by: 4) {
            let alpha = Double(pixels[offset + 3])
            guard alpha >= 128 else { continue }
            let red = Double(pixels[offset]) / alpha
            let green = Double(pixels[offset + 1]) / alpha
            let blue = Double(pixels[offset + 2]) / alpha
            let high = max(red, green, blue)
            let delta = high - min(red, green, blue)
            guard high > 0.12, delta > 0.065 else { continue }
            let numerator = high == red ? green - blue : high == green ? blue - red + 2 * delta : red - green + 4 * delta
            let hue = (numerator / delta / 6 + 1).truncatingRemainder(dividingBy: 1)
            let bucket = Int((hue * 36).rounded()) % 36
            let saturation = delta / high
            let weight = saturation * delta * (alpha / 255)
            weights[bucket] += weight
            saturations[bucket] += saturation * weight
        }
        // Neighbouring bins vote together, including both sides of the red hue wrap.
        func support(_ index: Int) -> Double {
            weights[index] + 0.6 * (weights[(index + 35) % 36] + weights[(index + 1) % 36])
        }
        func tint(_ index: Int) -> Tint {
            var weightedOffset = 0.0, weightedSaturation = 0.0, total = 0.0
            for offset in -1...1 {
                let neighbour = (index + offset + 36) % 36
                weightedOffset += Double(offset) * weights[neighbour]
                weightedSaturation += saturations[neighbour]
                total += weights[neighbour]
            }
            return Tint(hue: ((Double(index) + weightedOffset / total) / 36 + 1).truncatingRemainder(dividingBy: 1),
                        saturation: weightedSaturation / total)
        }
        guard let primaryIndex = weights.indices.max(by: { support($0) < support($1) }), support(primaryIndex) > 0 else {
            return .fallback
        }
        let primary = tint(primaryIndex)
        let secondaryIndex = weights.indices.filter {
            let distance = abs($0 - primaryIndex)
            return min(distance, 36 - distance) >= 5
        }.max { support($0) < support($1) }
        let secondary = secondaryIndex.flatMap { support($0) >= support(primaryIndex) * 0.16 ? tint($0) : nil } ?? primary
        return Self(
            top: Color(hue: secondary.hue, saturation: 0.12 + 0.28 * secondary.saturation, brightness: 0.69),
            middle: Color(hue: primary.hue, saturation: 0.25 + 0.38 * primary.saturation, brightness: 0.36),
            bottom: Color(hue: primary.hue, saturation: 0.40 + 0.47 * primary.saturation, brightness: 0.20),
            treble: Color(hue: secondary.hue, saturation: 0.10 + 0.36 * secondary.saturation, brightness: 0.98),
            bass: Color(hue: primary.hue, saturation: 0.40 + 0.54 * primary.saturation, brightness: 0.78))
    }
}

@MainActor
final class OnDemandEdgeHandle: ObservableObject {
    static let size = NSSize(width: 37, height: 58)
    @Published var leftEdge = false
    @Published private(set) var hovered = false
    @Published private(set) var status: OnDemandEdgeStatus = .stopped
    @Published private(set) var palette = OnDemandEdgePalette.fallback
    @Published private(set) var previousPalette: OnDemandEdgePalette?
    @Published private(set) var paletteOpacity = 1.0
    @Published private(set) var levels = OnDemandEdgeLevels()

    private var stationID: String?
    private var palettes: [String: OnDemandEdgePalette] = [:]
    private var paletteTask: Task<Void, Never>?
    private var paletteTransition: Task<Void, Never>?
    private var captureTask: Task<Void, Never>?
    private var stoppingCapture: Task<Void, Never>?
    private var renderTask: Task<Void, Never>?
    private var releaseTask: Task<Void, Never>?
    private var captureID = UUID()
    @Published private(set) var visible = false
    private var displayID: CGDirectDisplayID?
    private var captureAllowed = false
    private var failed = false

    func selectStation(_ id: String, logo: URL?) {
        guard stationID != id else { return }
        stationID = id
        paletteTask?.cancel()
        if let cached = palettes[id] {
            setPalette(cached)
            return
        }
        guard let logo else { setPalette(.fallback); return }
        let preparedImage = CoverFlowArtwork.preparedImage(for: logo)
        paletteTask = Task { [weak self] in
            let result = await Task.detached(priority: .utility) {
                OnDemandEdgePalette.extract(from: logo, preparedImage: preparedImage)
            }.value
            guard !Task.isCancelled, let self, stationID == id else { return }
            palettes[id] = result
            setPalette(result)
        }
    }

    private func setPalette(_ value: OnDemandEdgePalette) {
        paletteTransition?.cancel()
        guard visible, !reduceMotion else {
            previousPalette = nil
            paletteOpacity = 1
            palette = value
            return
        }
        previousPalette = palette
        paletteOpacity = 0
        palette = value
        paletteTransition = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            guard let self else { return }
            withAnimation(.easeInOut(duration: 0.4)) { self.paletteOpacity = 1 }
            do { try await Task.sleep(for: .milliseconds(400)) } catch { return }
            previousPalette = nil
        }
    }

    func setHovered(_ value: Bool) {
        guard hovered != value else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { hovered = value }
    }

    func setPlayback(_ state: OnDemandEdgeStatus, captureAllowed: Bool) {
        guard status != state || self.captureAllowed != captureAllowed else { return }
        self.captureAllowed = captureAllowed
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { status = state }
        updateCapture()
    }

    func setVisible(_ value: Bool, displayID: CGDirectDisplayID? = nil) {
        guard visible != value || self.displayID != displayID else { return }
        visible = value
        if !value { setHovered(false) }
        self.displayID = displayID
        failed = false
        stopCapture()
        updateCapture()
    }

    func motionSettingsChanged() { updateCapture() }

    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func updateCapture() {
        guard visible, status == .playing, captureAllowed, !reduceMotion, !failed else {
            stopCapture()
            return
        }
        guard captureTask == nil else { return }
        let id = UUID()
        captureID = id
        let capture = OnDemandEdgeAudio { [weak self] in
            Task { @MainActor in self?.captureFailed(id) }
        }
        releaseTask?.cancel()
        let previous = stoppingCapture
        captureTask = Task { [weak self, displayID] in
            await previous?.value
            guard !Task.isCancelled else { return }
            self?.stoppingCapture = nil
            do {
                try await capture.run(displayID: displayID) { [weak self] in
                    guard let self, self.captureID == id else { return }
                    self.startRendering(capture)
                }
            }
            catch {
                guard !Task.isCancelled else { return }
                #if DEBUG
                NSLog("ON DEMAND edge audio unavailable: %@", error.localizedDescription)
                #endif
                self?.captureFailed(id)
            }
        }
    }

    private func startRendering(_ capture: OnDemandEdgeAudio) {
        renderTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let value = capture.readLevels()
                if levels != value { levels = value }
                let interval = value == OnDemandEdgeLevels() ? 66 : 33
                do { try await Task.sleep(for: .milliseconds(interval)) } catch { return }
            }
        }
    }

    private func captureFailed(_ id: UUID) {
        guard captureID == id else { return }
        failed = true
        stopCapture()
    }

    private func stopCapture() {
        captureID = UUID()
        if let captureTask {
            captureTask.cancel()
            stoppingCapture = captureTask
            self.captureTask = nil
        }
        renderTask?.cancel()
        renderTask = nil
        releaseTask?.cancel()
        guard visible, !reduceMotion, levels != OnDemandEdgeLevels() else {
            levels = OnDemandEdgeLevels()
            return
        }
        releaseTask = Task { [weak self] in
            while let self, levels != OnDemandEdgeLevels() {
                do { try await Task.sleep(for: .milliseconds(33)) } catch { return }
                func fade(_ value: Float, by factor: Float) -> Float { value < 0.012 ? 0 : value * factor }
                levels = OnDemandEdgeLevels(bass: fade(levels.bass, by: 0.892),
                                            mid: fade(levels.mid, by: 0.848),
                                            treble: fade(levels.treble, by: 0.803))
            }
        }
    }
}

struct OnDemandEdgeHandleView: View {
    @ObservedObject var handle: OnDemandEdgeHandle
    let restore: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: restore) {
            glass
                .frame(width: 30, height: OnDemandEdgeHandle.size.height)
                .contentShape(Capsule())
                .offset(x: handle.hovered && !reduceMotion ? (handle.leftEdge ? 7 : -7) : 0)
        }
        .buttonStyle(.plain)
        .frame(width: OnDemandEdgeHandle.size.width, height: OnDemandEdgeHandle.size.height,
               alignment: handle.leftEdge ? .leading : .trailing)
        .contentShape(Rectangle())
        .accessibilityLabel(uiText("Expand Mini Player"))
        .accessibilityValue(handle.status.rawValue.capitalized)
    }

    private var glass: some View {
        ZStack {
            Capsule().fill(.thickMaterial).environment(\.colorScheme, .dark)
            if let previous = handle.previousPalette { coloredGlass(previous) }
            coloredGlass(handle.palette).opacity(handle.paletteOpacity)
            if handle.visible && handle.status == .buffering && !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
                    let wave = (1 + cos(context.date.timeIntervalSinceReferenceDate * 2.7)) / 2
                    Color.white.opacity(0.022 + 0.036 * wave)
                }
            }
        }
        .clipShape(Capsule())
        .overlay {
            Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(handle.hovered ? 0.63 : 0.39),
                                                              .white.opacity(0.18), .white.opacity(0.08)],
                                                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .overlay {
            VStack(spacing: 0) {
                Image(systemName: handle.leftEdge ? "chevron.right" : "chevron.left")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.55), radius: 2, y: 1)
                    .frame(maxHeight: .infinity)
                statusIcon
                    .id(handle.status)
                    .transition(.opacity)
                    .frame(maxHeight: .infinity)
            }
            .padding(.vertical, 5)
        }
    }

    private func coloredGlass(_ palette: OnDemandEdgePalette) -> some View {
        let referenceHeight: CGFloat = 88
        let height = OnDemandEdgeHandle.size.height
        let bass = Double(handle.levels.bass)
        let mid = Double(handle.levels.mid)
        let treble = Double(handle.levels.treble)
        return ZStack {
            LinearGradient(stops: [
                .init(color: palette.top.opacity(0.75), location: 0),
                .init(color: palette.middle.opacity(0.78), location: 0.47),
                .init(color: palette.bottom.opacity(0.90), location: 1)
            ], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [palette.bass.opacity(0.10 + 0.51 * bass), .clear],
                           center: .bottom, startRadius: 0, endRadius: 33 + 23 * bass)
            RadialGradient(colors: [palette.treble.opacity(0.09 + 0.55 * treble), .clear],
                           center: .top, startRadius: 0, endRadius: 33 + 12 * treble)
            RadialGradient(colors: [.white.opacity(0.095 * mid), .clear],
                           center: .center, startRadius: 0, endRadius: 32)
        }
        .frame(height: referenceHeight)
        .scaleEffect(x: 1, y: height / referenceHeight)
        .frame(height: height)
    }

    @ViewBuilder private var statusIcon: some View {
        if let symbol = handle.status.symbol {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(handle.status == .error ? Color(red: 1, green: 0.48, blue: 0.49) : .white.opacity(0.79))
        } else if reduceMotion || !handle.visible {
            Image(systemName: "ellipsis")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(0.79))
        } else {
            VIRadioLoadingRing()
                .frame(width: 10, height: 10)
        }
    }
}

struct VIRadioLoadingRing: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.8) / 0.8
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .padding(1)
                .rotationEffect(.degrees(reduceMotion ? 0 : phase * 360))
        }
    }
}
