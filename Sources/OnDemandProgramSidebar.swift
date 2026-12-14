import AppKit
import SwiftUI

struct OnDemandProgramSidebar: View {
    let station: GTARadioStation
    let isActiveStation: Bool
    let player: OnDemandPlayer
    let width: CGFloat
    let height: CGFloat
    let onOpen: () -> Void
    let onPlayTrack: (GTARadioTrack) -> Void
    let onListHover: (Bool) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded = false
    @State private var hoverClickDeadline: ContinuousClock.Instant?

    private var panelAnimation: Animation {
        if reduceMotion { return .easeInOut(duration: 0.15) }
        return expanded
            ? .timingCurve(0.18, 0.82, 0.28, 1, duration: 0.34)
            : .easeIn(duration: 0.24)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if expanded {
                OnDemandProgramList(station: station, isActiveStation: isActiveStation, player: player, onPlayTrack: onPlayTrack)
                    .id(station.id)
                    .frame(width: width, height: height)
                    .onHover(perform: onListHover)
                    .onDisappear { onListHover(false) }
                    .transition(reduceMotion ? .opacity : .modifier(
                        active: ProgramGuideSlide(offset: height),
                        identity: ProgramGuideSlide(offset: 0)
                    ))
            }

            Button {
                let keepOpen = expanded && hoverClickDeadline.map { ContinuousClock.now < $0 } == true
                hoverClickDeadline = nil
                guard !keepOpen else { return }
                expanded.toggle()
                if expanded { onOpen() }
            } label: {
                Text(uiText("ON-AIR SCHEDULE"))
                    .font(.custom("BarlowCondensed-SemiBold", size: 15))
                    .viOutlined(width: 0.9, foreground: expanded ? VehicleRadioStatus.playing.color : .white)
                    .padding(.horizontal, 11)
                    .frame(height: 30)
                    .background(VIRadioPanelColor.header, in: Rectangle())
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                guard hovering, !expanded else { return }
                hoverClickDeadline = ContinuousClock.now.advanced(by: .milliseconds(350))
                expanded = true
                onOpen()
            }
            .help(expanded ? "Hide on-air schedule" : "Show on-air schedule")
            .accessibilityLabel(expanded ? "Hide on-air schedule" : "Show on-air schedule")
            .accessibilityIdentifier("on-demand-program-button")
        }
        .onExitCommand {
            hoverClickDeadline = nil
            expanded = false
        }
        .animation(panelAnimation, value: expanded)
    }
}

private struct ProgramGuideSlide: ViewModifier, Animatable {
    var offset: CGFloat

    var animatableData: CGFloat {
        get { offset }
        set { offset = newValue }
    }

    func body(content: Content) -> some View {
        content
            .offset(y: offset)
            .clipped()
    }
}

struct OnDemandProgramList: View {
    let station: GTARadioStation
    let isActiveStation: Bool
    @ObservedObject var player: OnDemandPlayer
    let onPlayTrack: (GTARadioTrack) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var currentStart: Int?
    @State private var didCenterOnPlayback = false
    @State private var query = ""
    @State private var requestedStart: Int?
    @State private var searchFocused = false

    private var highlightStart: Int? { requestedStart ?? currentStart }

    private let rowHeight: CGFloat = 48
    var mainWindow = false
    private var headerColor: Color { mainWindow ? Color(rgb: 0x402840) : VIRadioPanelColor.header }
    private var activeColor: Color { mainWindow ? Color(rgb: 0xFFABD5) : Color(rgb: 0x8CFAE2) }

    private var tracks: [GTARadioTrack] {
        player.list(station)?.tracks ?? []
    }
    private var searchText: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var visibleTracks: [GTARadioTrack] {
        let term = searchText
        guard !term.isEmpty else { return tracks }
        let compactTerm = term.filter { !$0.isWhitespace }
        func matches(_ field: String) -> Bool {
            field.localizedStandardContains(term) ||
                field.filter { !$0.isWhitespace }.localizedStandardContains(compactTerm)
        }
        return tracks.filter { matches($0.title) || matches($0.artist) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(uiText(uiText(station.name)))
                    .font(.custom("BarlowCondensed-SemiBold", size: 14))
                    .foregroundStyle(VIRadioPanelColor.subtitle)
                    .lineLimit(1)
                Text(uiText("ON-AIR SCHEDULE"))
                    .font(.custom("BarlowCondensed-SemiBold", size: 21).weight(.bold))
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(headerColor)

            VStack(spacing: 10) {
                if tracks.isEmpty {
                    Text(uiText("No on-air schedule available"))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    searchField
                    programScrollView
                }
            }
            .padding(.vertical, 10)
            .background { if !mainWindow { VIRadioPanelGlass() } }
        }
        .font(.custom("BarlowCondensed-SemiBold", size: 14))
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .padding(.vertical, mainWindow ? 0 : 12)
        .accessibilityIdentifier("on-demand-program-schedule")
        .onAppear { updatePlayback() }
        .onChange(of: isActiveStation) { _, _ in updatePlayback() }
        .onReceive(player.timelineChanged) { updatePlayback() }
        .task(id: requestedStart) {
            guard let target = requestedStart else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            if requestedStart == target { requestedStart = nil }
        }
    }

    private var searchField: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.white.opacity(0.58))
                .accessibilityHidden(true)
            OnAirScheduleSearchField(placeholder: uiText("Find a track"), text: $query, isEditing: $searchFocused)
                .frame(maxWidth: .infinity)

            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .accessibilityLabel(uiText("Clear track search"))
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(headerColor, in: Rectangle())
        .padding(.horizontal, 15)
    }

    @ViewBuilder
    private var programScrollView: some View {
        let results = visibleTracks
        ScrollViewReader { scroll in
            Group {
                if results.isEmpty {
                    Text(uiText("No matching tracks"))
                        .font(.custom("BarlowCondensed-SemiBold", size: 14))
                        .foregroundStyle(.white.opacity(0.65))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView(showsIndicators: false) {
                        LazyVStack(spacing: 0) {
                            ForEach(results, id: \.start) { track in
                                programRow(track) { seek(to: track) }
                                    .id(track.start)
                            }
                        }
                        .background(alignment: .top) {
                            if let index = results.firstIndex(where: { $0.start == highlightStart }) {
                                Rectangle()
                                    .fill(headerColor)
                                    .frame(height: rowHeight)
                                    .offset(y: CGFloat(index) * rowHeight)
                                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: highlightStart)
                                    .allowsHitTesting(false)
                                    .accessibilityHidden(true)
                            }
                        }
                        .padding(.horizontal, 8)
                        .background(ProgramScrollBounds().allowsHitTesting(false))
                    }
                }
            }
            .task(id: currentStart) {
                guard !didCenterOnPlayback, searchText.isEmpty, let currentStart else { return }
                scroll.scrollTo(currentStart, anchor: .center)
                didCenterOnPlayback = true
            }
            .onChange(of: searchText) { _, term in
                guard !term.isEmpty || requestedStart == nil else { return }
                if let start = term.isEmpty ? currentStart ?? results.first?.start : results.first?.start {
                    scroll.scrollTo(start, anchor: term.isEmpty && currentStart != nil ? .center : .top)
                }
            }
            .onChange(of: currentStart) { _, start in
                guard let start, start == requestedStart else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                    scroll.scrollTo(start, anchor: .center)
                }
                requestedStart = nil
            }
        }
    }

    private func seek(to track: GTARadioTrack) {
        requestedStart = track.start == currentStart ? nil : track.start
        onPlayTrack(track)
        query = ""
        searchFocused = false
    }

    private func programRow(_ track: GTARadioTrack, seek: @escaping () -> Void) -> some View {
        let current = currentStart == track.start
        let past = currentStart.map { track.start < $0 } ?? false
        let tone: Color = past ? .white.opacity(0.78) : .white

        return Button(action: seek) {
            HStack(spacing: 8) {
                Group {
                    switch player.edgeStatus {
                    case .loading where current, .buffering where current:
                        VIRadioLoadingRing()
                            .frame(width: 14, height: 14)
                    default:
                        Image(systemName: player.edgeStatus == .playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 11))
                            .opacity(current && (player.edgeStatus == .playing || player.edgeStatus == .paused) ? 1 : 0)
                    }
                }
                .foregroundStyle(activeColor)
                .frame(width: 8, height: 8)
                .offset(x: 5)
                .accessibilityHidden(true)
                Text(timestamp(track.start))
                    .font(.custom("BarlowCondensed-SemiBold", size: 13).monospacedDigit())
                    .foregroundStyle(current ? .white.opacity(0.84) : tone)
                    .frame(width: 46, alignment: .trailing)
                VStack(alignment: .leading, spacing: 3) {
                    if current {
                        Text(track.title).foregroundStyle(activeColor)
                    } else {
                        Text(track.title).foregroundStyle(tone)
                    }
                    if !track.artist.isEmpty {
                        Text(track.artist)
                            .font(.custom("BarlowCondensed-SemiBold", size: 13))
                            .foregroundStyle(tone.opacity(0.75))
                    }
                }
                .font(.custom("BarlowCondensed-SemiBold", size: 16).weight(current ? .bold : .semibold))
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(height: rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            if let url = track.appleMusicURL {
                Link(uiText("Open in Apple Music"), destination: url)
            } else if let url = track.appleMusicSearchURL {
                Link(uiText("Search Apple Music"), destination: url)
            }
        }
        .accessibilityValue(current ? currentProgramAccessibilityValue : past ? "Earlier program" : "Upcoming program")
    }

    private var currentProgramAccessibilityValue: String {
        switch player.edgeStatus {
        case .playing: "Current program, playing"
        case .paused: "Current program, paused"
        case .loading, .buffering: "Current program, loading"
        case .stopped, .error: "Current program"
        }
    }

    private func updatePlayback() {
        let start = isActiveStation ? player.programStart : nil
        if currentStart != start { currentStart = start }

    }

    private func timestamp(_ seconds: Int) -> String {
        if seconds >= 3600 { return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60) }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

private struct OnAirScheduleSearchField: NSViewRepresentable {
    let placeholder: String
    @Binding var text: String
    @Binding var isEditing: Bool

    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField(string: text)
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.font = NSFont(name: "BarlowCondensed-SemiBold", size: 14) ?? .systemFont(ofSize: 14)
        field.textColor = .white
        field.usesSingleLineMode = true
        (field.cell as? NSTextFieldCell)?.allowedInputSourceLocales = [NSAllRomanInputSourcesLocaleIdentifier]
        field.setAccessibilityIdentifier("on-demand-program-search")
        field.delegate = context.coordinator
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.field = self
        field.placeholderAttributedString = NSAttributedString(
            string: placeholder, attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.5)])
        field.setAccessibilityLabel(placeholder)
        if field.stringValue != text { field.stringValue = text }
        if !isEditing, field.currentEditor() != nil {
            field.window?.makeFirstResponder(nil)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(field: self) }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var field: OnAirScheduleSearchField

        init(field: OnAirScheduleSearchField) { self.field = field }

        func controlTextDidBeginEditing(_ notification: Notification) {
            field.isEditing = true
        }

        func controlTextDidChange(_ notification: Notification) {
            guard let control = notification.object as? NSTextField else { return }
            field.text = control.stringValue
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            if field.isEditing { field.isEditing = false }
        }
    }
}

private struct ProgramScrollBounds: NSViewRepresentable {
    func makeNSView(context: Context) -> BoundsView { BoundsView() }
    func updateNSView(_ view: BoundsView, context: Context) {}

    final class BoundsView: NSView {
        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            enclosingScrollView?.verticalScrollElasticity = .none
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            enclosingScrollView?.verticalScrollElasticity = .none
        }
    }
}
