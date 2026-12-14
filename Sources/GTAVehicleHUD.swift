import SwiftUI

enum VehicleRadioStatus: String {
    case playing = "PLAYING", tuning = "TUNING", buffering = "BUFFERING"
    case paused = "PAUSED", off = "OFF", noSignal = "NO SIGNAL"

    var color: Color {
        switch self {
        case .playing: Color(rgb: 0x8CFAE2)
        case .tuning, .buffering: Color(rgb: 0xF3D36B)
        case .paused: Color(rgb: 0xEEEEEE)
        case .off: Color(rgb: 0xBBBBBB)
        case .noSignal: Color(rgb: 0xF16B6B)
        }
    }

    var symbol: String {
        switch self {
        case .playing: "antenna.radiowaves.left.and.right"
        case .tuning, .buffering: "radio"
        case .paused: "pause.fill"
        case .off: "power"
        case .noSignal: "antenna.radiowaves.left.and.right.slash"
        }
    }
}

enum VIRadioPanelColor {
    static let header = Color(rgb: 0x4B4B60).opacity(0.90)
    static let subtitle = Color(rgb: 0xCCCCD2)
}

struct VIRadioPanelGlass: View {
    var tint = Color(rgb: 0x827F77)

    var body: some View {
        HUDGlass()
            .overlay(tint.opacity(0.28))
            .accessibilityHidden(true)
    }
}

private struct HUDGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct GTAVehicleHUD: View {
    @ObservedObject var dial: DialState
    @ObservedObject var onDemand: GTARadioPlaybackManager
    @ObservedObject var vehicleControls: VehicleControlManager
    let position: Int
    let wPressed: Bool
    let advance: () -> Void
    let select: (Int) -> Void
    let width: CGFloat
    var outputRoutingChanged: () -> Void = {}
    @Environment(\.displayScale) private var displayScale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var monitor = VehicleHUDMonitor()
    @State private var didWarmDiagnostics = false
    @State private var fuel = VehicleHUDMonitor.Fuel.unavailable
    @State private var cpu: Double?
    @State private var graphicsLoad: Double?
    @State private var memory: Double?
    @State private var outputObserver = VehicleHUDOutputObserver()
    @State private var output = VehicleHUDMonitor.Output()
    @State private var clock = ProcessInfo.processInfo.systemUptime


    private var scale: CGFloat { width / 390 }
    private var page: Int { ((position % 3) + 3) % 3 }
    private var caffeineActive: Bool { vehicleControls.states[.caffeine] == .on }
    private let headerHeight: CGFloat = 54
    private let contentInset: CGFloat = 12
    private let informationRowHeight: CGFloat = 29
    private let soundRowHeight: CGFloat = 34
    private let meterLabelHeight: CGFloat = 23
    private let meterSpacing: CGFloat = 12
    private let tickHeight: CGFloat = 12
    private var informationBodyHeight: CGFloat {
        caffeineActive ? 3 * informationRowHeight + 34 : 2 * informationRowHeight + 25
    }
    private var diagnosticsBodyHeight: CGFloat {
        4 * (meterLabelHeight + 4 + tickHeight) + 3 * meterSpacing + 22
    }
    private var soundBodyHeight: CGFloat { 4 * soundRowHeight + 16 }
    private var panelHeight: CGFloat {
        (headerHeight + [informationBodyHeight, diagnosticsBodyHeight, soundBodyHeight][page]) * scale
    }
    private let labels = ["Vehicle Information", "Vehicle Condition", "Sound System"]
    private let white = Color(rgb: 0xEEEEEE)
    private let red = Color(rgb: 0xF16B6B)
    private let mint = Color(rgb: 0x8CFAE2)
    private var animation: Animation? { reduceMotion ? nil : .easeInOut(duration: 0.30) }

    var body: some View {
        VStack(alignment: .trailing, spacing: 6 * scale) {
            HStack(spacing: 5 * scale) {
                ForEach(0..<3) { index in
                    Button { select(index) } label: {
                        Circle().fill(.white)
                            .overlay { Circle().strokeBorder(.black.opacity(0.75), lineWidth: scale) }
                            .frame(width: 13 * scale, height: 13 * scale)
                            .scaleEffect(page == index ? 1 : 0.70)
                            .frame(width: 14 * scale, height: 25 * scale)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(uiText(labels[index]))
                    .accessibilityAddTraits(page == index ? .isSelected : [])
                }
                Button(action: advance) {
                    VIKeyFeedback(keyboardPressed: wPressed) { ink in
                        VStack(spacing: 0) {
                            Image(systemName: "triangle.fill")
                                .font(.system(size: 6 * scale, weight: .bold))
                                .rotationEffect(.degrees(180))
                                .viOutlined(width: scale)
                            Text("W").font(.system(size: 13 * scale, weight: .black))
                                .foregroundStyle(ink)
                                .frame(width: 27 * scale, height: 20 * scale)
                                .background { HUDKeyShape().fill(.white) }
                                .overlay { HUDKeyShape().stroke(.black, lineWidth: 1.3 * scale) }
                        }
                    }
                }
                .buttonStyle(VIKeyPressStyle())
                .padding(.leading, 5 * scale)
                .accessibilityLabel(uiText("Next vehicle HUD page"))
            }
            HUDPageLayout(position: CGFloat(position), height: panelHeight) {
                information.accessibilityHidden(page != 0)
                diagnostics.accessibilityHidden(page != 1)
                sound.accessibilityHidden(page != 2)
            }
            .frame(width: width)
            .clipped()
            .allowsHitTesting(false)
        }
        .animation(animation, value: position)
        .animation(animation, value: caffeineActive)
        .onChange(of: caffeineActive) { _, active in
            if active { select(0) }
        }
        .task {
            for await update in outputObserver.updates() {
                output = update.output
                if update.volumeChanged { select(2) }
                if update.routingChanged { outputRoutingChanged() }
            }
        }
        .onAppear { graphicsLoad = VehicleHUDMonitor.graphicsLoad() }
        .onDisappear { outputObserver.stop() }
        .task(id: page) {
            if !didWarmDiagnostics {
                monitor.resetCPUBaseline()
                _ = monitor.cpu()
                memory = monitor.memory()
                fuel = VehicleHUDMonitor.fuel()
                do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
                cpu = monitor.cpu()
                didWarmDiagnostics = true
            }
            if page == 1 {
                // Keep displaying the cached reading while opening a fresh sampling interval.
                monitor.resetCPUBaseline()
                _ = monitor.cpu()
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
            }
            while !Task.isCancelled {
                if page == 1 {
                    fuel = VehicleHUDMonitor.fuel()
                    cpu = monitor.cpu()
                    graphicsLoad = VehicleHUDMonitor.graphicsLoad()
                    memory = monitor.memory()
                } else if page == 2 {
                    clock = ProcessInfo.processInfo.systemUptime
                } else { return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func font(_ size: CGFloat) -> Font { .custom("BarlowCondensed-SemiBold", size: size * scale) }

    private func chineseFont(_ size: CGFloat, for text: String) -> Font? {
        guard InterfaceLanguage.isChinese,
              text.unicodeScalars.contains(where: { (0x3400...0x9FFF).contains($0.value) }) else { return nil }
        return font(size)
    }

    private func panel(_ subtitle: String, _ title: String, icon: String, height: CGFloat,
                       @ViewBuilder rows: () -> some View) -> some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: -2 * scale) {
                Text(subtitle).font(chineseFont(19.5, for: subtitle) ?? font(20)).foregroundStyle(VIRadioPanelColor.subtitle)
                Text(title.uppercased()).font((chineseFont(24.5, for: title) ?? font(25.5)).weight(.bold)).foregroundStyle(.white)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.65)
            .padding(.leading, contentInset * scale)
            .padding(.trailing, 86 * scale)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: headerHeight * scale)
            .background(VIRadioPanelColor.header)
            .overlay {
                Image(systemName: icon)
                    .font(.system(size: 45 * scale, weight: .medium))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(Color(rgb: 0x858596).opacity(0.36))
                    .scaleEffect(1.6)
                    .frame(width: 74 * scale, height: headerHeight * scale)
                    .clipped()
                    .padding(.trailing, contentInset * scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .clipped()
                    .accessibilityHidden(true)
            }
            rows()
                .padding(.horizontal, contentInset * scale)
                .frame(height: height * scale)
                .background {
                    VIRadioPanelGlass()
                        .environment(\.colorScheme, .dark)
                }
        }
        .frame(width: width)
    }

    private let informationIconSize: CGFloat = 29

    private var information: some View {
        let model = VehicleHUDMonitor.macName
        let family = ["MacBook Neo", "MacBook Air", "MacBook Pro", "MacBook"].first {
            model == $0 || model.hasPrefix($0 + " ")
        }
        let title = family.map { uiText($0) + model.dropFirst($0.count) } ?? model
        return panel(uiText("iFruit"), title, icon: "apple.logo", height: informationBodyHeight) {
            VStack(spacing: 9 * scale) {
                row("Ownership", "REGISTERED", icon: "car.fill", iconColor: mint,
                    iconColumnWidth: informationIconSize, localizeStatusSize: true)
                    .frame(height: informationRowHeight * scale)
                row(GTARadioStation.usesChinese ? "追踪器" : "Tracker",
                    GTARadioStation.usesChinese ? "高级" : "ADVANCED",
                    trackerIcon: Self.trackerIcon, localizeStatusSize: true)
                    .frame(height: informationRowHeight * scale)
                    .overlay(alignment: .top) { informationDivider }
                if caffeineActive {
                    row("Caffeine", "ACTIVE", color: mint, icon: "cup.and.saucer.fill", iconColor: mint,
                        localizeStatusSize: true)
                        .frame(height: informationRowHeight * scale)
                        .overlay(alignment: .top) { informationDivider }
                        .transition(.opacity)
                }
            }
        }
    }

    private var informationDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.22))
            .frame(height: scale)
            .offset(y: -5 * scale)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private static let trackerIcon = Bundle.main.url(forResource: "Tracker", withExtension: "svg")
        .flatMap(NSImage.init(contentsOf:))

    private var diagnostics: some View {
        panel(uiText("Diagnostics").uppercased(), uiText("Vehicle Condition"),
              icon: "gauge.with.dots.needle.50percent", height: diagnosticsBodyHeight) {
            VStack(spacing: meterSpacing * scale) {
                switch fuel {
                case .battery(let value, let isCharging):
                    meter("Fuel Level", value, color: isCharging ? mint : white)
                case .acPower: meter("Fuel Level", 100, color: white, override: "AC POWER")
                case .unavailable: meter("Fuel Level", nil, color: white)
                }
                processorMeter("Engine Load", cpu)
                processorMeter("Graphics Load", graphicsLoad)
                meter("ECU Memory", memory, color: loadColor(memory))
            }
        }
    }

    private var sound: some View {
        panel(uiText("Infotainment").uppercased(), uiText("Sound System"), icon: "hifispeaker", height: soundBodyHeight) {
            VStack(spacing: 0) {
                row("Output", output.name ?? "N/A")
                    .frame(height: soundRowHeight * scale)
                row("Volume", percentage(output.muted == true ? 0 : output.volume))
                    .frame(height: soundRowHeight * scale)
                    .overlay(alignment: .top) { soundDivider }
                row("Sample Rate", output.rate.map { $0.formatted(.number.locale(Locale(identifier: "en_US")).precision(.fractionLength(0))) + " Hz" } ?? "N/A")
                    .frame(height: soundRowHeight * scale)
                    .overlay(alignment: .top) { soundDivider }
                let status = radioStatus
                row("Radio Status", status.rawValue, color: status.color, icon: status.symbol, iconColor: status.color,
                    symbolSize: 13.5, localizeStatusSize: true)
                    .frame(height: soundRowHeight * scale)
                    .overlay(alignment: .top) { soundDivider }
                    .animation(animation, value: status)
            }
        }
    }

    private var soundDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.18))
            .frame(height: 1 / displayScale)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var radioStatus: VehicleRadioStatus {
        switch onDemand.state {
        case .playing: return .playing
        case .starting: return .tuning
        case .paused: return .paused
        case .idle: break
        }
        if dial.waitingForExternalAudio { return .tuning }
        if dial.source?.isSelfRadio == true { return dial.selfRadio.active ? .playing : .off }
        if dial.vehicleRadioTurnedOff, dial.playback != .playing, dial.playback != .connecting { return .off }
        switch dial.playback {
        case .playing:
            if let last = dial.audio.lastAudioOutput, clock - last > 1.5 { return .buffering }
            return .playing
        case .connecting: return dial.status.hasPrefix("Stream interrupted.") ? .buffering : .tuning
        case .paused: return .paused
        case .stopped: return dial.playbackFailed ? .noSignal : .off
        }
    }

    private func percentage(_ value: Double?) -> String {
        value.map { "\(Int($0.rounded()))%" } ?? "N/A"
    }

    private func loadColor(_ value: Double?) -> Color {
        guard let value else { return white }
        return value < 60 ? Color(rgb: 0x8CE3A3) : value < 85 ? Color(rgb: 0xF3D36B) : red
    }

    private func processorMeter(_ label: String, _ load: Double?) -> some View {
        let value = load.flatMap { $0.isFinite && (0...100).contains($0) ? $0 : nil }
        return meter(label, value, color: Color(rgb: Self.processorLoadColor(value)), duration: 0.25)
    }

    private static func processorLoadColor(_ value: Double?) -> UInt32 {
        guard let value, value.isFinite, (0...100).contains(value) else { return 0xFFFFFF }
        if value < 60 { return 0x91E4AA }
        if value < 80 { return 0xF6D66D }
        return 0xF16B6B
    }

    private func rowText(_ text: String, adjustChineseSize: Bool = true) -> Text {
        let label = Text(text)
        guard adjustChineseSize, let chinese = chineseFont(18, for: text) else { return label }
        return label.font(chinese.weight(.bold))
    }

    private func row(_ label: String, _ value: String, color: Color = .white,
                     icon: String? = nil, iconColor: Color = .white, trackerIcon: NSImage? = nil,
                     iconColumnWidth: CGFloat? = nil, symbolSize: CGFloat = 15,
                     localizeStatusSize: Bool = false) -> some View {
        let labelText = uiText(label).uppercased()
        let valueText = uiText(value.uppercased())
        return HStack(spacing: 5 * scale) {
            rowText(labelText)
                .viOutlined(width: scale).fixedSize()
            Spacer(minLength: 8 * scale)
            rowText(valueText, adjustChineseSize: localizeStatusSize)
                .monospacedDigit().lineLimit(1).truncationMode(.tail)
                .viOutlined(width: scale, foreground: color)
            if let trackerIcon {
                Image(nsImage: trackerIcon).resizable().scaledToFit()
                    .frame(width: 21 * scale, height: 21 * scale)
                    .frame(width: 27 * scale, height: 27 * scale)
                    .background(.white.opacity(0.12), in: .circle)
                    .frame(width: informationIconSize * scale, height: informationIconSize * scale)
                    .accessibilityHidden(true)
            } else if let icon {
                Image(systemName: icon).font(.system(size: symbolSize * scale, weight: .bold))
                    .viOutlined(width: scale, foreground: iconColor)
                    .frame(width: iconColumnWidth.map { $0 * scale })
                    .accessibilityHidden(true)
            }
        }
        .font(font(19).weight(.bold))
    }

    private func meter(_ label: String, _ value: Double?, color: Color, override: String? = nil,
                       duration: Double = 0.30) -> some View {
        let animation: Animation? = reduceMotion ? nil : .easeInOut(duration: duration)
        let barHeight = 6 * scale
        let meterHeight = tickHeight * scale
        return VStack(spacing: 4 * scale) {
            row(label, override ?? percentage(value), color: color)
                .frame(height: meterLabelHeight * scale)
            GeometryReader { geo in
                let fillWidth = geo.size.width * (value ?? 0) / 100
                let tickWidth = min(2 * scale, geo.size.width)
                let tickCenter = min(max(fillWidth, tickWidth / 2), geo.size.width - tickWidth / 2)

                ZStack(alignment: .leading) {
                    Rectangle().fill(Color(rgb: 0x56544E))
                    Rectangle().fill(color).frame(width: fillWidth)
                }
                .frame(height: barHeight)
                .position(x: geo.size.width / 2, y: meterHeight / 2)

                if value != nil {
                    RoundedRectangle(cornerRadius: 0.5 * scale)
                        .fill(.white)
                        .overlay {
                            RoundedRectangle(cornerRadius: 0.5 * scale)
                                .strokeBorder(.black.opacity(0.7), lineWidth: 0.5 * scale)
                        }
                        .frame(width: tickWidth, height: meterHeight)
                        .position(x: tickCenter, y: meterHeight / 2)
                        .accessibilityHidden(true)
                }
            }
            .frame(height: meterHeight)
            .animation(animation, value: value)
            .animation(animation, value: color)
        }
        .animation(animation, value: color)
    }
}

private struct HUDKeyShape: Shape {
    func path(in rect: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [(0.12,0), (0.88,0), (1,0.14), (0.94,0.32), (0.83,0.34),
                                           (0.80,1), (0.20,1), (0.17,0.34), (0.06,0.32), (0,0.14)]
        var path = Path()
        path.addLines(points.map { CGPoint(x: rect.minX + $0.0 * rect.width, y: rect.minY + $0.1 * rect.height) })
        path.closeSubpath()
        return path
    }
}

// Each page stays mounted. The wrap occurs outside the visible aperture.
private struct HUDPageLayout: Layout {
    var position: CGFloat
    var height: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(position, height) }
        set {
            position = newValue.first
            height = newValue.second
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.replacingUnspecifiedDimensions().width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() {
            let raw = CGFloat(index) - position
            let offset = raw - 3 * floor((raw + 1.5) / 3)
            subview.place(at: CGPoint(x: bounds.midX + offset * bounds.width, y: bounds.maxY),
                          anchor: .bottom, proposal: ProposedViewSize(width: bounds.width, height: nil))
        }
    }
}
