import Combine
import AppKit
import SwiftUI

struct OnDemandTheme: View {
    let controller: VIRadioController
    @ObservedObject var playback: GTARadioPlaybackManager
    @ObservedObject var player: OnDemandPlayer
    let station: GTARadioStation
    let playPauseRequested: PassthroughSubject<Void, Never>
    @State private var spacePress: UUID?
    let isFullScreen: Bool
    @State private var showsSchedule = false
    let openSettings: () -> Void
    let returnToRadio: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var logo: NSImage?
    @State private var songDetails: SongDetails?
    @State private var previewPosition: Double?

    private struct SongKey: Equatable {
        let stationID: String
        let isBili: Bool
        let track: GTARadioTrack
    }

    private struct SongDetails {
        let key: SongKey
        let link: URL?
        var cover: CGImage?
    }

    private var songKey: SongKey? { player.currentTrack.map { SongKey(stationID: station.id, isBili: player.isBili, track: $0) } }
    private var displayedTrack: GTARadioTrack? {
        guard let previewPosition else { return player.currentTrack }
        return player.tracks?.track(at: previewPosition)
    }

    private var activeSongDetails: SongDetails? {
        guard displayedTrack == player.currentTrack, songDetails?.key == songKey else { return nil }
        return songDetails
    }

    private let pink = Color(red: 0.99, green: 0.62, blue: 0.80)
    private let muted = Color(red: 0.76, green: 0.68, blue: 0.78)

    var body: some View {
        GeometryReader { geometry in
            let compact = geometry.size.height < 410 || geometry.size.width < 650
            VStack(spacing: compact ? 6 : (isFullScreen ? 14 : 24)) {
                header
                feature(compact: compact, width: geometry.size.width)
                OnDemandTimeline(player: player, accent: pink, muted: muted, preview: $previewPosition)
                    .id(station.id + player.source.rawValue)
                    .opacity(player.unavailable(station) ? 0 : 1)
                    .accessibilityHidden(player.unavailable(station))
                    .allowsHitTesting(!player.unavailable(station))
                    .scaleEffect(isFullScreen ? 0.9 : 1)
                transport(compact: compact)
                    .scaleEffect(isFullScreen ? 0.86 : 1)
                    .frame(height: isFullScreen && !compact ? 44 : nil)
                    .frame(maxWidth: .infinity)
                    .overlay(alignment: .trailing) {
                        Button { showsSchedule.toggle() } label: {
                            HStack(spacing: 6) {
                                Image(systemName: showsSchedule ? "xmark" : "list.bullet")
                                    .contentTransition(.symbolEffect(.replace))
                                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: showsSchedule)
                                    .frame(width: 16)
                                if geometry.size.width >= 720 { Text(uiText("ON-AIR SCHEDULE")) }
                            }
                            .font(.system(size: 12, weight: .bold))
                            .padding(.horizontal, 12)
                            .frame(height: 32)
                            .background(pink, in: Capsule())
                        }
                        .buttonStyle(OnDemandBottomStyle(ink: Color(rgb: 0x291329), schedule: true))
                        .accessibilityLabel(uiText("ON-AIR SCHEDULE"))
                        .overlay(alignment: .bottomTrailing) {
                            if showsSchedule {
                                OnDemandProgramList(station: station,
                                    isActiveStation: playback.activeStationID == station.id, player: player,
                                    onPlayTrack: { controller.playProgram($0, on: station, fromMainWindow: true) },
                                    mainWindow: true)
                                    .id(station.id + player.source.rawValue)
                                    .frame(width: min(310, geometry.size.width * 0.48),
                                           height: max(0, geometry.size.height - (compact ? 96 : 144)))
                                    .background(Color(rgb: 0x211524))
                                    .clipShape(RoundedRectangle(cornerRadius: 15))
                                    .overlay(RoundedRectangle(cornerRadius: 15).stroke(pink.opacity(0.32)))
                                    .shadow(color: .black.opacity(0.4), radius: 14, y: 5)
                                    .offset(y: -46)
                                    .transition(reduceMotion ? .opacity : .asymmetric(
                                        insertion: .scale(scale: 0.94, anchor: .bottomTrailing)
                                            .combined(with: .offset(y: 12)).combined(with: .opacity),
                                        removal: .scale(scale: 0.97, anchor: .bottomTrailing)
                                            .combined(with: .offset(y: 8)).combined(with: .opacity)))
                                    .onExitCommand { showsSchedule = false }
                            }
                        }
                        .animation(reduceMotion ? .easeOut(duration: 0.12)
                                   : showsSchedule ? .easeOut(duration: 0.24) : .easeIn(duration: 0.16),
                                   value: showsSchedule)
                    }
            }
            .padding(.horizontal, compact ? 18 : 34)
            .padding(.vertical, compact ? 8 : 23)
            .frame(maxWidth: 1320)
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        }
        .foregroundStyle(.white)
        .background {
            LinearGradient(colors: [Color(red: 0.065, green: 0.034, blue: 0.09),
                                    Color(red: 0.12, green: 0.054, blue: 0.14)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .continueBackgroundIntoTitlebar()
        }
        .onChange(of: player.source) { _, _ in previewPosition = nil }
        .onChange(of: station.id) { _, _ in previewPosition = nil }
        .task(id: station.id) {
            logo = controller.onDemandArtworkURL(for: station).flatMap(NSImage.init(contentsOf:))
        }
        .task(id: songKey) { await loadSongDetails(for: songKey) }
        .accessibilityIdentifier("on-demand-theme")
    }

    private var header: some View {
        HStack(spacing: 15) {
            Text("RADIO-DIAL")
                .font(.custom("Punctum-Regular", size: 19))
                .tracking(1.4)
            Spacer()
            if player.isBili, let part = BilibiliPartCatalog.parts[station.id] {
                let talk = part == 24 || part == 25
                Text(InterfaceLanguage.isChinese
                     ? (talk ? "仅谈话片段" : "仅音乐")
                     : (talk ? "Talk segments only" : "Music only"))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(muted)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)
                Spacer()
            }
            Button(action: returnToRadio) {
                Label(uiText("Radio"), systemImage: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.white.opacity(0.08), in: Capsule())
            }
            .buttonStyle(OnDemandControlStyle())
            Button(action: openSettings) {
                Image(systemName: "gearshape")
                    .font(.system(size: 15))
                    .frame(width: 29, height: 29)
            }
            .buttonStyle(OnDemandControlStyle())
            .accessibilityLabel(uiText("Settings"))
            .help(uiText("Settings"))
        }
    }

    private func feature(compact: Bool, width: CGFloat) -> some View {
        let artworkSize = compact ? min(74, width * 0.16) : min(190, width * 0.20)
        return HStack(spacing: compact ? 15 : 30) {
            Group {
                if let cover = activeSongDetails?.cover {
                    Image(decorative: cover, scale: 1)
                        .resizable()
                        .scaledToFit()
                        .accessibilityLabel(uiText("Album artwork"))
                } else if let logo {
                    Image(nsImage: logo)
                        .resizable()
                        .scaledToFit()
                        .accessibilityLabel(uiText(station.name))
                } else {
                    Text(uiText(station.name))
                        .font(.custom("BarlowCondensed-SemiBold", size: compact ? 19 : 31))
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.55)
                        .padding(8)
                }
            }
            .frame(width: artworkSize, height: artworkSize)
            .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 9))
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: station.id)
            trackInformation(compact: compact)
                .frame(maxWidth: width * (compact ? 0.58 : 0.46), alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(compact ? 7 : 25)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            OnDemandSunset()
                .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: compact ? 12 : 18))
        .overlay {
            RoundedRectangle(cornerRadius: compact ? 12 : 18)
                .strokeBorder(.white.opacity(0.09))
                .allowsHitTesting(false)
        }
    }

    private func trackInformation(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 2 : 8) {
            if let track = displayedTrack {
                HStack(spacing: 7) {
                    if activeSongDetails?.cover != nil, let logo {
                        Image(nsImage: logo)
                            .resizable()
                            .scaledToFit()
                            .frame(width: compact ? 18 : 28, height: compact ? 18 : 28)
                            .accessibilityHidden(true)
                    }
                    Text(uiText(station.name))
                        .font(.custom("BarlowCondensed-SemiBold", size: compact ? 15 : 22))
                        .foregroundStyle(pink)
                        .lineLimit(1)
                }

                Text(track.title)
                    .font(.custom("BarlowCondensed-SemiBold", size: compact ? 22 : 47))
                    .lineLimit(compact ? 1 : 2)
                    .minimumScaleFactor(0.65)

                if !track.artist.isEmpty {
                    Text(track.artist)
                        .font(.custom("BarlowCondensed-Regular", size: compact ? 13 : 21))
                        .foregroundStyle(muted)
                        .lineLimit(1)
                }

                if let link = track.appleMusicURL ?? activeSongDetails?.link {
                    CoverFlowAppleMusicButton(url: link)
                        .padding(.top, compact ? 0 : 6)
                } else if let search = track.appleMusicSearchURL {
                    CoverFlowAppleMusicButton(url: search, isSearch: true)
                        .padding(.top, compact ? 0 : 6)
                }
            } else {
                Text(uiText(station.name))
                    .font(.custom("BarlowCondensed-SemiBold", size: compact ? 24 : 52))
                    .lineLimit(2)
                    .minimumScaleFactor(0.65)
                if player.unavailable(station) {
                    Text(uiText("Not Yet Available"))
                        .font(.custom("BarlowCondensed-SemiBold", size: compact ? 16 : 24))
                        .foregroundStyle(muted)
                }
            }
        }
        .contentTransition(.opacity)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: songKey)
    }

    private func loadSongDetails(for key: SongKey?) async {
        guard let key else {
            songDetails = nil
            return
        }
        if songDetails?.key == key, songDetails?.cover != nil { return }
        let track = key.track
        let title = key.isBili ? track.titleZH ?? track.title : track.title
        let credit = key.isBili ? track.artistZH ?? track.artist : track.artist
        let artist = track.bilibiliPart == nil ? (credit.components(separatedBy: " / ").first ?? credit) : credit
        guard !track.title.isEmpty, !artist.isEmpty,
              let song = try? await Catalog.songMatch(title: title, artist: artist, bilibili: key.isBili),
              !Task.isCancelled else { return }
        songDetails = SongDetails(key: key, link: track.appleMusicURL ?? song.appleMusicURL, cover: nil)
        if let artwork = song.originalArtwork ?? song.artwork,
           let cover = await CoverFlowArtwork.load(artwork), !Task.isCancelled, songDetails?.key == key {
            songDetails?.cover = cover
        }
    }

    private func transport(compact: Bool) -> some View {
        HStack(spacing: compact ? 19 : 30) {
            transportButton("backward.end.fill", label: "Previous station") { controller.stepOnDemand(-1) }
            transportButton("gobackward.15", label: "Back 15 seconds") { skip(-15) }
                .disabled(player.timeline == nil)
            Button { controller.toggleOnDemandPlayback() } label: {
                Image(systemName: playback.wantsToPlay ? "pause.fill" : "play.fill")
                    .font(.system(size: compact ? 15 : 21, weight: .semibold))
                    .frame(width: compact ? 36 : 51, height: compact ? 36 : 51)
                    .background(Color(red: 1, green: 0.89, blue: 0.95), in: Circle())
            }
            .buttonStyle(OnDemandBottomStyle(ink: Color(red: 0.19, green: 0.08, blue: 0.17),
                                             keyboardPressed: spacePress != nil))
            .onReceive(playPauseRequested) {
                guard let event = NSApp.currentEvent, event.type == .keyDown, event.keyCode == 49 else { return }
                spacePress = UUID()
            }
            .task(id: spacePress) {
                guard spacePress != nil else { return }
                do {
                    try await Task.sleep(for: .milliseconds(110))
                    while NSApp.isActive && CGEventSource.keyState(.combinedSessionState, key: 49) {
                        try await Task.sleep(for: .milliseconds(20))
                    }
                    spacePress = nil
                } catch { return }
            }
            .disabled(player.unavailable(station))
            .accessibilityLabel(playback.wantsToPlay ? "Pause" : "Play")
            .help(playback.wantsToPlay ? "Pause" : "Play")
            transportButton("goforward.15", label: "Forward 15 seconds") { skip(15) }
                .disabled(player.timeline == nil)
            transportButton("forward.end.fill", label: "Next station") { controller.stepOnDemand(1) }
        }
    }

    private func transportButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .medium))
                .frame(width: 32, height: 32)
        }
        .buttonStyle(OnDemandBottomStyle(ink: .white, pressedInk: .white.opacity(0.45)))
        .accessibilityLabel(label)
        .help(label)
    }

    private func skip(_ seconds: Double) {
        guard let timeline = player.timeline else { return }
        player.send(.seek, position: min(max(timeline.position + seconds, 0), timeline.duration))
    }
}

private struct OnDemandTimeline: View {
    let player: OnDemandPlayer
    let accent: Color
    let muted: Color
    @Binding var preview: Double?
    @State private var timeline: GTARadioYouTubePlayer.Timeline?
    @GestureState private var dragging = false

    private var position: Double { preview ?? timeline?.position ?? 0 }
    private var progress: Double { timeline.map { position / $0.duration } ?? 0 }

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                Text(uiText("PLAYBACK TIMELINE")).tracking(2)
                Spacer()
                Text(timeline == nil ? "—%" : "\(Int((progress * 100).rounded()))%")
            }
            .foregroundStyle(muted)
            GeometryReader { geometry in
                Canvas { context, size in
                    let count = max(2, Int(size.width / 6))
                    let pointer = size.width * progress
                    var played = Path()
                    var remaining = Path()
                    for index in 0...count {
                        let x = size.width * CGFloat(index) / CGFloat(count)
                        let height: CGFloat = index.isMultiple(of: 5) ? 16 : index.isMultiple(of: 2) ? 10 : 6
                        if timeline != nil && x <= pointer {
                            played.move(to: CGPoint(x: x, y: size.height - height))
                            played.addLine(to: CGPoint(x: x, y: size.height))
                        } else {
                            remaining.move(to: CGPoint(x: x, y: size.height - height))
                            remaining.addLine(to: CGPoint(x: x, y: size.height))
                        }
                    }
                    context.stroke(remaining, with: .color(muted.opacity(0.38)), lineWidth: 1)
                    context.stroke(played, with: .color(accent), lineWidth: 1)
                    if timeline != nil {
                        let x = min(max(pointer, 1), size.width - 1)
                        context.fill(Path(CGRect(x: x - 0.75, y: 0, width: 1.5, height: size.height)), with: .color(.white))
                    }
                }
                .frame(width: geometry.size.width, height: geometry.size.height)
                .padding(12)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($dragging) { _, dragging, _ in dragging = true }
                    .onChanged {
                        let target = seekPosition($0.location.x - 12, width: geometry.size.width)
                        if let target, let track = player.tracks?.track(at: target),
                           track != player.tracks?.track(at: position) {
                            StationHaptics.selection(favorite: false)
                        }
                        preview = target
                    }
                    .onEnded {
                        if let target = seekPosition($0.location.x - 12, width: geometry.size.width) {
                            player.send(.seek, position: target)
                        }
                        preview = nil
                    })
                .offset(x: -12, y: -12)
            }
            .frame(height: 20)
            .zIndex(1)
            .accessibilityElement()
            .accessibilityLabel(uiText("Playback timeline"))
            .accessibilityValue(timeText(timeline == nil ? nil : position))
            .accessibilityAdjustableAction { direction in
                guard let timeline else { return }
                switch direction {
                case .increment: player.send(.seek, position: min(position + 15, timeline.duration))
                case .decrement: player.send(.seek, position: max(position - 15, 0))
                @unknown default: break
                }
            }
            HStack {
                Text(timeText(timeline == nil ? nil : position))
                Spacer()
                Text(timeline.map { "−" + timeText($0.duration - position) } ?? "−—:—")
                    .foregroundStyle(muted)
                    .accessibilityLabel(uiText("Remaining time"))
                Spacer()
                Text(timeText(timeline?.duration))
                    .accessibilityLabel(uiText("Total duration"))
            }
            .monospacedDigit()
        }
        .font(.custom("BarlowCondensed-SemiBold", size: 13))
        .onChange(of: dragging) { _, dragging in
            if !dragging { preview = nil }
        }
        .onAppear { timeline = player.timeline }
        .onReceive(player.timelineChanged) { timeline = player.timeline }
    }

    private func seekPosition(_ x: CGFloat, width: CGFloat) -> Double? {
        guard let timeline, width > 0 else { return nil }
        return min(max(x / width, 0), 1) * timeline.duration
    }

    private func timeText(_ time: Double?) -> String {
        guard let time else { return "—:—" }
        let seconds = Int(max(time, 0))
        if seconds >= 3600 { return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

private struct OnDemandSunset: View {
    var body: some View {
        Canvas { context, size in
            let diameter = min(size.width * 0.54, size.height * 1.18)
            let sun = CGRect(x: size.width - diameter * 0.96, y: (size.height - diameter) * 0.38,
                             width: diameter, height: diameter)
            let center = CGPoint(x: sun.midX, y: sun.midY)
            let glow = Gradient(colors: [Color(red: 0.91, green: 0.33, blue: 0.43).opacity(0.41), .clear])
            context.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .radialGradient(glow, center: center, startRadius: diameter * 0.24, endRadius: diameter * 0.87))
            var stripes = Path()
            var y = sun.minY + diameter * 0.51
            stripes.addRect(CGRect(x: sun.minX, y: sun.minY, width: diameter, height: y - sun.minY))
            for index in 0..<9 {
                y += diameter * (0.013 + CGFloat(index) * 0.005)
                let band = diameter * 0.040
                stripes.addRect(CGRect(x: sun.minX, y: y, width: diameter, height: band))
                y += band
            }
            context.clip(to: Path(ellipseIn: sun))
            context.fill(stripes, with: .linearGradient(
                Gradient(colors: [Color(red: 1, green: 0.62, blue: 0.31),
                                  Color(red: 0.96, green: 0.32, blue: 0.44),
                                  Color(red: 0.66, green: 0.11, blue: 0.48)]),
                startPoint: CGPoint(x: sun.midX, y: sun.minY), endPoint: CGPoint(x: sun.midX, y: sun.maxY)))
        }
        .background(Color(red: 0.09, green: 0.04, blue: 0.12))
        .overlay {
            LinearGradient(stops: [.init(color: Color(red: 0.086, green: 0.035, blue: 0.115), location: 0),
                                   .init(color: Color(red: 0.086, green: 0.035, blue: 0.115).opacity(0.92), location: 0.46),
                                   .init(color: .clear, location: 0.78)],
                           startPoint: .leading, endPoint: .trailing)
        }
    }
}

private struct OnDemandBottomStyle: ButtonStyle {
    let ink: Color
    var pressedInk = Color(rgb: 0xE5E5E5)
    var schedule = false
    var keyboardPressed = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        VIKeyFeedback(keyboardPressed: keyboardPressed || configuration.isPressed, restingInk: ink,
                      pressedInk: pressedInk, pressedScale: schedule ? 0.92 : 0.88) { color in
            configuration.label.foregroundStyle(color)
                .opacity(enabled ? (schedule || hovered ? 1 : 0.86) : 0.33)
                .scaleEffect(!schedule && !reduceMotion && hovered ? 1.04 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
        }
        .onHover { hovered = $0 }
    }
}

private struct OnDemandControlStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(enabled ? (configuration.isPressed ? 0.70 : hovered ? 1 : 0.86) : 0.33)
            .scaleEffect(reduceMotion ? 1 : configuration.isPressed ? 0.95 : hovered ? 1.04 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
            .onHover { hovered = $0 }
    }
}
