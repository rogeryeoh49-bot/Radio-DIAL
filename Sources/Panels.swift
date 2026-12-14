import AppKit
import ServiceManagement
import SwiftUI

struct PanelBody: View {
    @ObservedObject var dial: DialState
    let pane: DialState.Pane
    var advanceTutorial: (() -> Void)?
    var endTutorial: (() -> Void)?
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 30
    @State private var title = ""
    @State private var address = ""
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text(uiText(heading)).font(.title2.bold())
                Spacer()
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title3) }
                    .buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(uiText("Close"))
            }
            switch pane {
            case .capture: capture
            case .scheduled: ScheduleEditor(dial: dial, mode: .recording)
            case .alarms: ScheduleEditor(dial: dial, mode: .alarm)
            case .sleep: sleep
            case .lyrics: LyricsView(dial: dial)
            case .info: sourceInfo
            case .theme: themes
            case .playlist: playlists
            case .presets: presets
            case .stream: stream
            case .custom: custom
            }
        }
    }

    private var heading: String {
        switch pane {
        case .capture: return "Recording settings"
        case .scheduled: return "Scheduled recordings"
        case .alarms: return "Radio alarms"
        case .sleep: return "Sleep timer"
        case .lyrics: return "Song & Lyrics"
        case .info: return "Source information"
        case .theme: return "Themes"
        case .playlist: return "Playlists"
        case .presets: return "Equalizer presets"
        case .stream: return "Stream monitor"
        case .custom: return "Open a stream"
        }
    }

    private var capture: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(dial.source?.interfaceTitle ?? "").foregroundStyle(.secondary)
            RecordingFields(dial: dial)
            HStack {
                Spacer()
                Button(uiText("Start Recording")) { dial.startRecording(); dismiss() }.buttonStyle(.borderedProminent)
            }
        }
    }

    private var sleep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(uiText("Stop playback after a set time.")).foregroundStyle(.secondary)
            HStack {
                ForEach([15, 30, 45, 60, 90, 120], id: \.self) { value in
                    Button("\(value) min") { minutes = value }
                }
            }
            Stepper("\(minutes) minutes", value: $minutes, in: 1...360)
            if let end = dial.sleepEnd {
                Text("Stops at \(end.formatted(date: .omitted, time: .shortened)) · \(dial.sleepRemaining) remaining")
                    .foregroundStyle(.secondary)
                Button(uiText("Cancel Active Timer")) { dial.sleep(minutes: 0) }
            }
            Button(uiText("Start Timer")) { dial.sleep(minutes: minutes); dismiss() }.buttonStyle(.borderedProminent)
        }
    }

    private var sourceInfo: some View {
        Group {
            if let source = dial.source {
                HStack(alignment: .top, spacing: 14) {
                    Artwork(url: dial.art, icon: "radio", palette: DialPalette(dial.prefs.theme)).frame(width: 78, height: 78)
                    VStack(alignment: .leading, spacing: 7) {
                        Text(source.interfaceTitle).font(.headline)
                        Text([source.country, source.codec, source.bitrate > 0 ? "\(source.bitrate) kbps" : "", source.tags].filter { !$0.isEmpty }.joined(separator: "  •  "))
                            .foregroundStyle(.secondary).textSelection(.enabled)
                        Text(source.url.absoluteString).font(.caption.monospaced()).textSelection(.enabled)
                        if source.isRadio, UUID(uuidString: source.id) != nil { Text("\(source.votes) directory votes").font(.caption) }
                        HStack {
                            if let website = source.website { Link("Website", destination: website) }
                            if !source.url.isFileURL && !source.isSelfRadio { Button(uiText("Test Stream")) { dial.test(source) } }
                            if source.isRadio, UUID(uuidString: source.id) != nil { Button(uiText("Vote")) { dial.vote(source) } }
                        }
                    }
                }
            } else { Text(uiText("Choose a station or episode first.")).foregroundStyle(.secondary) }
            Text(dial.status).foregroundStyle(.secondary).font(.caption)
        }
    }

    private var themePalette: DialPalette { DialPalette(dial.prefs.theme) }

    @ViewBuilder
    var themeWindowBackground: some View {
        if dial.prefs.theme == RadioReceiverStyle.name {
            ReceiverMetal()
        } else if dial.prefs.theme == "Cover Flow" {
            LinearGradient(colors: [Color(rgb: 0x292A2C), Color(rgb: 0x161719)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            themePalette.panel
        }
    }

    private var themes: some View {
        VStack(alignment: .leading, spacing: 12) {
            if dial.gettingStartedStep == .themes, let advanceTutorial {
                GettingStartedHint(step: .themes, text: "Choose a theme, or keep the one you have.",
                                   advance: advanceTutorial, skip: endTutorial)
            }
            ThemePicker(dial: dial, onFeaturedSelection: {
                if dial.gettingStartedStep != .themes { dismiss() }
            }, openVIRadio: {
                if dial.gettingStartedStep == .themes, let advanceTutorial {
                    advanceTutorial()
                } else {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { VIRadioController.shared.show() }
                }
            })
        }
    }

    private var playlists: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(uiText("Import radio streams into Favorites, or export your radio favorites as a playlist.")).foregroundStyle(.secondary)
            HStack {
                Button(uiText("Import M3U / PLS…")) { dial.importList() }
                Button(uiText("Export M3U…")) { dial.exportList("m3u") }
                Button(uiText("Export PLS…")) { dial.exportList("pls") }
            }
            Text(dial.status).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var presets: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker(uiText("Load preset"), selection: Binding(get: { dial.prefs.preset }, set: { dial.applyPreset($0) })) {
                ForEach(dial.eqPresetNames, id: \.self) { Text($0).tag($0) }
            }
            HStack {
                TextField(uiText("New preset name"), text: $title)
                Button(uiText("Save Current EQ")) {
                    let label = title.trimmingCharacters(in: .whitespacesAndNewlines)
                    dial.prefs.customEQ[label] = dial.prefs.eq
                    dial.prefs.preset = label
                    title = ""
                }.disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title == "Custom" || DialState.presets[title] != nil)
                if dial.prefs.customEQ[dial.prefs.preset] != nil {
                    Button(uiText("Delete")) {
                        dial.prefs.customEQ.removeValue(forKey: dial.prefs.preset)
                        dial.prefs.preset = "Custom"
                    }
                }
            }
            Text(uiText("Turn on EQ, then drag the Low, Mid, or High knob to adjust the sound. Double-click a knob to reset it.")).font(.caption).foregroundStyle(.secondary)
        }
    }

    private var stream: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(dial.source?.interfaceTitle ?? "No stream selected").font(.headline)
            LabeledContent(uiText("Status"), value: uiText(dial.status))
            LabeledContent(uiText("Codec"), value: dial.source?.codec.nonempty ?? "Unknown")
            LabeledContent(uiText("Advertised bitrate"), value: dial.source.map { $0.bitrate > 0 ? "\($0.bitrate) kbps" : "Unknown" } ?? "Unknown")
            LabeledContent(uiText("Time to first audio"), value: dial.streamLatency.map { String(format: "%.2fs", $0) } ?? "—")
            LabeledContent(uiText("Playback position"), value: timeLabel(dial.elapsed))
            LabeledContent(uiText("Buffer profile"), value: dial.prefs.profile)
            if let source = dial.source, !source.url.isFileURL { Button(uiText("Test Stream")) { dial.test(source) } }
        }
    }

    private var custom: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField(uiText("Stream URL"), text: $address)
            TextField(uiText("Name (optional)"), text: $title)
            Button(uiText("Play Stream")) { dial.openStream(address, name: title); dismiss() }
                .buttonStyle(.borderedProminent).disabled(Catalog.webURL(address) == nil)
        }
    }

}

private struct RecordingFields: View {
    @ObservedObject var dial: DialState
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Picker(uiText("Format"), selection: $dial.prefs.capture.format) {
                    ForEach(["mp3", "wav", "flac", "ogg"], id: \.self) { Text($0.uppercased()) }
                }
                if ["mp3", "ogg"].contains(dial.prefs.capture.format) {
                    Picker(uiText("Bitrate"), selection: $dial.prefs.capture.bitrate) {
                        ForEach([96, 128, 160, 192, 256, 320], id: \.self) { Text("\($0) kbps").tag($0) }
                    }
                }
            }
            Toggle(uiText("Split into files when the song title changes"), isOn: $dial.prefs.capture.split)
            HStack {
                TextField(uiText("Filename prefix"), text: $dial.prefs.capture.prefix)
                TextField(uiText("Artist tag"), text: $dial.prefs.capture.artist)
                TextField(uiText("Album tag"), text: $dial.prefs.capture.album)
            }
            HStack {
                Text(dial.prefs.capture.folder.path).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                Spacer()
                Button(uiText("Choose Folder…")) { dial.chooseFolder() }
            }
        }
    }
}

private struct ScheduleEditor: View {
    @ObservedObject var dial: DialState
    let mode: TimedAction.Mode
    @State private var name = ""
    @State private var station = ""
    @State private var date = Date().addingTimeInterval(120)
    @State private var rule = TimedAction.Repeat.once
    @State private var duration = 30
    @State private var days: Set<Int> = []
    @State private var editing: UUID?

    private var candidates: [Source] {
        var ids: Set<String> = []
        let candidates = [dial.source].compactMap { $0 } + dial.prefs.favorites + dial.prefs.actions.map(\.source) + dial.stations
        return candidates.filter { $0.isRadio && ids.insert($0.id).inserted }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(uiText("Radio Dial needs to be running when a task is due.")).font(.caption).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(dial.prefs.actions.filter { $0.mode == mode }) { item in
                        HStack {
                            Toggle("", isOn: Binding(get: {
                                dial.prefs.actions.first { $0.id == item.id }?.enabled ?? false
                            }, set: { enabled in
                                if let index = dial.prefs.actions.firstIndex(where: { $0.id == item.id }) { dial.prefs.actions[index].enabled = enabled }
                            })).labelsHidden().accessibilityLabel("Enable \(item.name)")
                            VStack(alignment: .leading) {
                                Text(item.name).font(.headline)
                                Text("\(item.source.title)  ·  \(item.repeatRule.rawValue)  ·  \(item.date.formatted(date: item.repeatRule == .once ? .abbreviated : .omitted, time: .shortened))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(uiText("Edit")) { edit(item) }
                            Button(role: .destructive) {
                                dial.prefs.actions.removeAll { $0.id == item.id }
                                if editing == item.id { reset() }
                            } label: { Image(systemName: "trash") }.help(uiText("Delete scheduled task"))
                        }
                        .padding(6)
                    }
                    if !dial.prefs.actions.contains(where: { $0.mode == mode }) {
                        Text(uiText("No scheduled tasks.")).foregroundStyle(.secondary).padding(9)
                    }
                }
            }.frame(maxHeight: 145)
            Divider()
            TextField(uiText("Name"), text: $name)
            Picker(uiText("Station"), selection: $station) {
                Text(uiText("Select a station")).tag("")
                ForEach(candidates) { Text($0.interfaceTitle).tag($0.id) }
            }
            HStack {
                DatePicker("Starts", selection: $date, displayedComponents: [.date, .hourAndMinute])
                Picker(uiText("Repeat"), selection: $rule) {
                    ForEach(TimedAction.Repeat.allCases, id: \.self) { Text(uiText($0.rawValue)) }
                }
            }
            if rule == .custom {
                HStack {
                    ForEach(1...7, id: \.self) { day in
                        Toggle(Calendar.current.shortWeekdaySymbols[day - 1], isOn: Binding(get: { days.contains(day) }, set: { selected in
                            if selected { days.insert(day) } else { days.remove(day) }
                        })).toggleStyle(.button)
                    }
                }
            }
            if mode == .recording {
                Stepper("Duration: \(duration) min", value: $duration, in: 1...1440)
                DisclosureGroup("Recording format and folder") { RecordingFields(dial: dial).padding(.top, 8) }
            }
            HStack {
                if editing != nil { Button(uiText("Cancel Edit")) { reset() } }
                Spacer()
                Button(editing == nil ? "Add" : "Save Changes") { save() }
                    .buttonStyle(.borderedProminent).disabled(station.isEmpty || (rule == .custom && days.isEmpty))
            }
        }
        .onAppear { station = dial.source?.isRadio == true ? dial.source?.id ?? "" : "" }
    }

    private func edit(_ item: TimedAction) {
        name = item.name
        station = item.source.id
        date = item.date
        rule = item.repeatRule
        duration = item.duration
        days = item.days
        editing = item.id
    }

    private func reset() {
        name = ""; rule = .once; date = Date().addingTimeInterval(120); duration = 30; days = []; editing = nil
    }

    private func save() {
        guard let selected = candidates.first(where: { $0.id == station }) else { return }
        let rounded = Calendar.current.dateInterval(of: .minute, for: date)?.start ?? date
        let item = TimedAction(id: editing ?? UUID(), mode: mode, name: name.nonempty ?? selected.title,
                               source: selected, date: rounded, repeatRule: rule, duration: duration, days: days)
        if let index = dial.prefs.actions.firstIndex(where: { $0.id == editing }) { dial.prefs.actions[index] = item }
        else { dial.prefs.actions.append(item) }
        reset()
    }
}

private struct LyricsView: View {
    @ObservedObject var dial: DialState
    @State private var query = ""
    @State private var shift = 0.0
    private var lines: [LyricLine] {
        guard let value = dial.lyrics?.syncedLyrics else { return [] }
        return value.components(separatedBy: .newlines).compactMap { line in
            guard let end = line.firstIndex(of: "]"), line.first == "[" else { return nil }
            let time = line[line.index(after: line.startIndex)..<end].split(separator: ":").compactMap { Double($0) }
            guard time.count == 2 else { return nil }
            return LyricLine(time: time[0] * 60 + time[1], text: line[line.index(after: end)...].trimmingCharacters(in: .whitespaces))
        }.sorted { $0.time < $1.time }
    }
    private var active: Int? { lines.lastIndex { $0.time <= dial.currentLyricTime + shift } }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                TextField(uiText("Artist and song title"), text: $query).onSubmit { dial.findLyrics(query) }
                Button(uiText("Find Lyrics")) { dial.findLyrics(query) }.buttonStyle(.borderedProminent)
                Button(dial.finding ? "Identifying…" : "Identify") { dial.identify() }.disabled(dial.finding)
                    .help(uiText("Send a short sample of the playing stream for song identification."))
            }
            if let result = dial.lyrics { Text("\(result.trackName)  ·  \(result.artistName)").font(.headline) }
            if !dial.lyricStatus.isEmpty { Text(dial.lyricStatus).foregroundStyle(.secondary) }
            if dial.lyrics == nil && dial.lyricStatus.isEmpty {
                Text(uiText("Search by title, or identify the song playing on the current station.")).foregroundStyle(.secondary)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    if !lines.isEmpty {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                                if !line.text.isEmpty {
                                    Text(line.text)
                                        .font(index == active ? .body.bold() : .body)
                                        .foregroundStyle(index == active ? Color.accentColor : .secondary)
                                        .id(index)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    } else if let lyrics = dial.lyrics?.plainLyrics {
                        Text(lyrics).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.textSelection(.enabled).frame(height: 285)
                    .onChange(of: active) { _, index in
                        if let index { withAnimation { proxy.scrollTo(index, anchor: .center) } }
                    }
            }
            HStack {
                if !lines.isEmpty { Stepper("Lyric offset: \(Int(shift))s", value: $shift, in: -120...120) }
                Spacer()
                if let text = dial.lyrics?.plainLyrics ?? dial.lyrics?.syncedLyrics {
                    Button(uiText("Copy Lyrics")) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
                }
            }
        }
        .onAppear {
            query = dial.track
            if !query.isEmpty, dial.lyrics == nil { dial.findLyrics(query) }
        }
        .onChange(of: dial.track) { _, title in query = title; shift = 0 }
    }
}

private struct LyricLine {
    var time: Double
    var text: String
}

private struct ThemePicker: View {
    @ObservedObject var dial: DialState
    var onFeaturedSelection: () -> Void = {}
    let openVIRadio: () -> Void
    @Environment(\.colorScheme) private var colorScheme

    private var shortcut: String {
        let binding = dial.prefs.viShortcut ?? VIShortcut()
        return binding.sameKey(as: VIShortcut()) ? "Option+Q" : binding.label
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                dial.prefs.theme = RadioReceiverStyle.name
                onFeaturedSelection()
            } label: {
                HStack(spacing: 14) {
                    ReceiverThemePreview().frame(width: 176, height: 82)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(RadioReceiverStyle.name).font(.headline)
                        Text(uiText("Now featuring US AM & FM stations"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if dial.prefs.theme == RadioReceiverStyle.name {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    }
                }
                .padding(10)
                .background { themeCard(dial.prefs.theme == RadioReceiverStyle.name) }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(RadioReceiverStyle.name)

            Button {
                dial.prefs.theme = "Cover Flow"
                onFeaturedSelection()
            } label: {
                HStack(spacing: 14) {
                    CoverFlowThemePreview().frame(width: 176, height: 82)
                    VStack(alignment: .leading, spacing: 5) {
                        Text("Cover Flow").font(.headline)
                        Text(uiText("A tribute to iPod")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if dial.prefs.theme == "Cover Flow" {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                    }
                }
                .padding(10)
                .background { themeCard(dial.prefs.theme == "Cover Flow") }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(uiText("Cover Flow, A tribute to iPod"))

            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 2), spacing: 9) {
                ForEach(DialPalette.themes, id: \.self) { name in
                    let palette = DialPalette(name)
                    Button { dial.prefs.theme = name } label: {
                        HStack(spacing: 10) {
                            PaletteThemePreview(palette: palette).frame(width: 90, height: 56)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(uiText(name)).font(.subheadline.weight(.semibold))
                                Text(palette.light ? "Light" : "Dark").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            if name == dial.prefs.theme {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                            }
                        }
                        .padding(8)
                        .background { themeCard(name == dial.prefs.theme) }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name)
                }
            }

            Button(action: openVIRadio) {
                HStack(spacing: 14) {
                    HStack(spacing: 5) {
                        ForEach(0..<5) { index in
                            Rectangle().fill(.white.opacity(index == 2 ? 0.8 : 0.25))
                                .frame(width: 24, height: 32)
                                .overlay { if index == 2 { Rectangle().stroke(.white, lineWidth: 2) } }
                        }
                    }.frame(width: 176, height: 55).background(.black.opacity(0.8))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(uiText("VI Radio")).font(.headline)
                        Text("Open with \(shortcut)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "arrow.up.right")
                }
                .padding(10)
                .background { themeCard(false) }
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
    }

    private func themeCard(_ selected: Bool) -> some View {
        let light = colorScheme == .light
        return RoundedRectangle(cornerRadius: 10)
            .fill(light ? Color.white.opacity(selected ? 0.62 : 0.38) :
                    Color.white.opacity(selected ? 0.09 : 0.045))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(selected ? Color.accentColor.opacity(0.85) :
                                    (light ? Color.black.opacity(0.11) : Color.white.opacity(0.10)),
                                  lineWidth: selected ? 1.5 : 1)
            }
    }
}

private struct PlayerAppearancePicker: View {
    @ObservedObject var dial: DialState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(uiText("Appearance"))
                .font(.headline)
                .accessibilityAddTraits(.isHeader)

            themeOption("Cover Flow") {
                GeometryReader { geometry in
                    HStack(spacing: 16) {
                        CoverFlowThemePreview()
                            .frame(width: geometry.size.width * 0.43, height: 94)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Cover Flow").font(.title3.weight(.semibold))
                            Text(uiText("A tribute to iPod"))
                                .font(.caption).foregroundStyle(.secondary)
                            Text(uiText("Recommended"))
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(.quaternary, in: Capsule())
                                .foregroundStyle(.secondary)
                                .padding(.top, 2)
                        }
                        Spacer(minLength: 0)
                        selectionMark("Cover Flow")
                    }
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(height: 116)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 10) {
                ForEach(DialPalette.themes, id: \.self) { name in
                    let palette = DialPalette(name)
                    themeOption(name) {
                        HStack(spacing: 10) {
                            PaletteThemePreview(palette: palette)
                                .frame(width: 90, height: 50)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(uiText(name))
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Text(uiText(palette.light ? "Light" : "Dark"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                            selectionMark(name)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 70)
                    }
                }
            }

            themeOption(RadioReceiverStyle.name) {
                HStack(spacing: 14) {
                    ReceiverThemePreview()
                        .frame(width: 152, height: 64)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(RadioReceiverStyle.name).font(.headline)
                        Text(uiText("Now featuring US AM & FM stations"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    selectionMark(RadioReceiverStyle.name)
                }
                .padding(.horizontal, 12)
                .frame(height: 86)
            }
        }
    }

    private func themeOption(_ name: String, @ViewBuilder label: () -> some View) -> some View {
        let selected = dial.prefs.theme == name
        return Button {
            dial.prefs.theme = name
        } label: {
            label()
                .frame(maxWidth: .infinity)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(selected ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.45),
                                      lineWidth: 1)
                        .allowsHitTesting(false)
                }
                .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func selectionMark(_ name: String) -> some View {
        Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(Color.accentColor)
            .frame(width: 16)
            .opacity(dial.prefs.theme == name ? 1 : 0)
            .accessibilityHidden(true)
    }
}

private struct CoverFlowThemePreview: View {
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(white: 0.19), .black], startPoint: .top, endPoint: .bottom)
            HStack(spacing: -4) {
                cover(0x846B71).rotation3DEffect(.degrees(48), axis: (x: 0, y: 1, z: 0))
                cover(0x8795A4).rotation3DEffect(.degrees(40), axis: (x: 0, y: 1, z: 0))
                cover(0xD5A778).frame(width: 45, height: 45).zIndex(1)
                cover(0x747F6B).rotation3DEffect(.degrees(-40), axis: (x: 0, y: 1, z: 0))
                cover(0x756A85).rotation3DEffect(.degrees(-48), axis: (x: 0, y: 1, z: 0))
            }
            .offset(y: -4)
            Capsule().fill(.white.opacity(0.30)).frame(width: 45, height: 2).offset(y: 30)
        }
        .clipShape(.rect(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(.white.opacity(0.12)) }
        .accessibilityHidden(true)
    }

    private func cover(_ color: UInt32) -> some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(LinearGradient(colors: [Color(rgb: color), Color(rgb: color).opacity(0.45)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 29, height: 38)
            .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(.white.opacity(0.18)) }
    }
}

private struct PaletteThemePreview: View {
    let palette: DialPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                RoundedRectangle(cornerRadius: 1).fill(palette.text.opacity(0.75)).frame(width: 24, height: 3)
                Spacer()
                Circle().fill(palette.accent).frame(width: 3, height: 3)
            }
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 3).fill(palette.inset)
                    .overlay {
                        HStack(alignment: .center, spacing: 2) {
                            ForEach(0..<7) { i in
                                RoundedRectangle(cornerRadius: 1)
                                    .fill(palette.accent.opacity(0.8))
                                    .frame(width: 2, height: CGFloat([4, 8, 12, 6, 14, 9, 5][i]))
                            }
                        }
                    }
                VStack(spacing: 4) {
                    ForEach(0..<3) { _ in
                        RoundedRectangle(cornerRadius: 1).fill(palette.text.opacity(0.18)).frame(height: 3)
                    }
                }.frame(width: 20)
            }
            HStack(spacing: 4) {
                Circle().fill(palette.signal).frame(width: 7, height: 7)
                Capsule().fill(palette.text.opacity(0.2)).frame(width: 35, height: 3)
                Spacer()
                Circle().strokeBorder(palette.accent.opacity(0.6)).frame(width: 7, height: 7)
            }
        }
        .padding(6)
        .background(palette.panel)
        .clipShape(.rect(cornerRadius: 6))
        .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(palette.accent.opacity(0.25)) }
        .accessibilityHidden(true)
    }
}

struct RadioDialSettings: View {
    @ObservedObject var dial: DialState
    let startTutorial: () -> Void
    let finishTutorial: () -> Void
    let languageChanged: () -> Void
    @State private var interfaceLanguage = InterfaceLanguage.shared.selection
    @State private var category: Category? = .general
    @State private var detail: DialState.Pane?
    @State private var loginMessage = ""
    @State private var launching = SMAppService.mainApp.status == .enabled

    private enum Category: String, CaseIterable {
        case general = "General"
        case player = "Player"
        case selfRadio = "Self Radio"
        case viRadio = "VI Radio"
        case network = "Network"
        case shortcuts = "Shortcuts"
        case privacy = "Privacy"

        var tint: Color {
            switch self {
            case .general: .gray
            case .player: .pink
            case .selfRadio: .purple
            case .network: .blue
            case .privacy: .teal
            case .shortcuts: .orange
            case .viRadio: .purple
            }
        }

        var sidebarTint: Color {
            switch self {
            case .general: .blue
            case .player: .red
            case .selfRadio: .pink
            case .viRadio: .indigo
            case .network: .cyan
            case .shortcuts: .orange
            case .privacy: .green
            }
        }

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .player: "play.rectangle"
            case .selfRadio: "speaker.wave.2"
            case .network: "network"
            case .privacy: "hand.raised"
            case .shortcuts: "keyboard"
            case .viRadio: "radio"
            }
        }
    }

    var body: some View {
        let selected = category ?? .general
        HStack(spacing: 0) {
            List(selection: $category) {
                ForEach(Category.allCases, id: \.self) { item in
                    Label {
                        Text(uiText(item.rawValue))
                    } icon: {
                        categoryIcon(item, size: 22, background: item.sidebarTint.gradient)
                    }
                    .padding(.vertical, 3)
                    .tag(item)
                }
            }
            .listStyle(.sidebar)
            .accessibilityLabel(uiText("Settings categories"))
            .frame(width: 202)
            .background {
                Rectangle().fill(.regularMaterial)
                    .ignoresSafeArea(.container, edges: .top)
            }
            Divider()
                .ignoresSafeArea(.container, edges: .top)
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    categoryIcon(selected, size: 26, background: selected.tint.gradient)
                    Text(uiText(selected.rawValue))
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 12)
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch selected {
                        case .general: general
                        case .player: player
                        case .selfRadio: selfRadio
                        case .network: network
                        case .privacy: privacy
                        case .shortcuts:
                            settingsGroup(uiText("Application Shortcuts")) { ShortcutSettings(dial: dial) }
                        case .viRadio: VIRadioSettings(dial: dial)
                        }
                    }
                    .frame(maxWidth: 720, alignment: .leading)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 20)
                    .frame(maxWidth: .infinity)
                }
                .id(selected)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                Color(nsColor: .underPageBackgroundColor)
                    .ignoresSafeArea(.container, edges: .top)
            }
        }
        .sheet(item: $detail) { pane in
            PanelBody(dial: dial, pane: pane)
                .padding(24)
                .frame(width: 460)
        }
        .background { SettingsInitialFocus() }
        .onChange(of: interfaceLanguage) { _, selection in
            InterfaceLanguage.shared.selection = selection
            languageChanged()
        }
        .onChange(of: dial.gettingStartedStep, initial: true) { _, step in
            if step == .selfRadio { category = .selfRadio }
        }
    }

    private func categoryIcon(_ item: Category, size: CGFloat, background: some ShapeStyle) -> some View {
        RoundedRectangle(cornerRadius: size * 0.27)
            .fill(background)
            .overlay {
                Image(systemName: item.symbol)
                    .font(.system(size: size * 0.53, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private var settingsCountries: [Catalog.Country] {
        let pinned = [Catalog.Country(name: "US", iso_3166_1: "US"),
                      Catalog.Country(name: "UK", iso_3166_1: "GB"),
                      Catalog.Country(name: "France", iso_3166_1: "FR")]
        let codes = Set(pinned.map(\.id))
        var countries = pinned + dial.countries.filter { !codes.contains($0.id) }.sorted(by: interfaceCountryOrder)
        if let saved = dial.prefs.defaultRadioCountry, !saved.isEmpty,
           !countries.contains(where: { $0.id == saved }) {
            countries.append(Catalog.Country(name: saved, iso_3166_1: saved))
        }
        if InterfaceLanguage.isChinese {
            return pinned + countries.dropFirst(pinned.count).sorted(by: interfaceCountryOrder)
        }
        return countries
    }

    private func settingsGroup<Content: View>(_ title: String, @ViewBuilder content: @escaping () -> Content) -> some View {
        RadioDialSettingsGroup(title, content: content)
    }

    private var general: some View {
        Group {
            settingsGroup(uiText("Startup")) {
                RadioDialSettingsToggle(uiText("Resume last source on launch"), isOn: $dial.prefs.resumeOnLaunch)
                RadioDialSettingsToggle(uiText("Open at login"), isOn: $launching)
                    .onChange(of: launching) { _, enabled in
                        do {
                            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch { loginMessage = error.localizedDescription }
                    }
                if !loginMessage.isEmpty {
                    Text(loginMessage).font(.caption).foregroundStyle(.secondary)
                }
            }
            settingsGroup(uiText("App")) {
                RadioDialSettingsRow(uiText("Language")) {
                    Picker(uiText("Language"), selection: $interfaceLanguage) {
                        Text(uiText("System Language")).tag("")
                        Text("简体中文").tag("zh-Hans")
                        Text("English").tag("en")
                    }
                    .labelsHidden()
                }
                VIVideoSourcePicker(dial: dial)
                RadioDialSettingsToggle(uiText("Show player in the menu bar"), isOn: $dial.prefs.keepInMenuBar)
                RadioDialSettingsToggle(uiText("Automatically download and install updates"), isOn: .constant(true))
                    .disabled(true)
                RadioDialSettingsRow(uiText("Getting Started")) {
                    Button(uiText("Open…"), action: startTutorial)
                        .accessibilityLabel(uiText("Open Getting Started"))
                        .disabled(dial.gettingStartedStep != nil)
                }
            }
        }
    }

    private var selfRadio: some View {
        settingsGroup(uiText("Music apps and detection")) {
            if dial.gettingStartedStep == .selfRadio {
                GettingStartedHint(step: .selfRadio, text: uiText("Choose a music app for Self Radio. Automatic switching is optional."),
                                   advance: finishTutorial)
            }
            RadioDialSettingsPicker(uiText("Default music app"), selection: Binding(
                get: { dial.prefs.selfRadioMusicApp ?? .music },
                set: { dial.prefs.selfRadioMusicApp = $0 })) {
                ForEach(SelfRadioMusicApp.allCases, id: \.self) { app in
                    Text(app.name).tag(app)
                }
            }
            .gettingStartedHighlight(dial.gettingStartedStep == .selfRadio)
            RadioDialSettingsToggle(uiText("Automatically switch to Self Radio"),
                                    detail: uiText("Uses System Audio Recording permission."), isOn: Binding(
                get: { dial.prefs.selfRadioEnabled ?? false },
                set: { dial.prefs.selfRadioEnabled = $0; dial.configureSelfRadio() }))
            RadioDialSettingsToggle(uiText("Read song information"),
                                    detail: uiText("Reads playing and paused tracks from Music and Spotify using Automation access."), isOn: Binding(
                get: { dial.prefs.selfRadioMetadata ?? false },
                set: { dial.prefs.selfRadioMetadata = $0; dial.configureSelfRadio() }))
            Text(uiText(dial.selfRadio.active ? dial.selfRadio.displayStatus : dial.selfRadio.status)).font(.caption).foregroundStyle(.secondary)
            if !dial.selfRadio.metadataStatus.isEmpty {
                Text(uiText(dial.selfRadio.metadataStatus)).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button(uiText("Retry detection")) { dial.selfRadio.retry() }.disabled(dial.prefs.selfRadioEnabled != true)
                Button(uiText("Privacy Settings")) {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture")!)
                }
            }
        }
    }

    private var privacy: some View {
        Group {
            settingsGroup(uiText("Usage Statistics")) {
                usageStatistics
            }
            settingsGroup(uiText("Music Recognition")) {
                RadioDialSettingsToggle(uiText("Identify music automatically"),
                                        detail: uiText("Sends a short audio sample to identify tracks when details or artwork are missing."),
                                        isOn: .constant(true))
                    .disabled(true)
            }
        }
    }

    private var usageStatistics: some View {
        let chinese = InterfaceLanguage.isChinese
        return RadioDialSettingsToggle(
            chinese ? "分享使用统计" : "Share Usage Statistics",
            detail: chinese
                ? "使用随机安装标识和 App 版本统计启动、在线状态和首次成功播放。"
                : "Shares a random installation ID and app version to count launches, online activity and first successful playback.",
            isOn: .constant(true))
            .disabled(true)
    }

    private var player: some View {
        Group {
            playerVIRadioEntry
            settingsGroup(uiText("Radio and Podcasts")) {
                RadioDialSettingsPicker(uiText("Default station country"), selection: Binding(
                    get: { dial.prefs.defaultRadioCountry ?? "" },
                    set: { dial.prefs.defaultRadioCountry = $0.isEmpty ? nil : $0 }
                )) {
                    if !InterfaceLanguage.isChinese { Text(uiText("All Countries")).tag("") }
                    ForEach(settingsCountries) { country in
                        Text(interfaceCountryName(country.name, code: country.id)).tag(country.id)
                    }
                    if InterfaceLanguage.isChinese { Text(uiText("All Countries")).tag("") }
                }
                RadioDialSettingsRow(uiText("Podcast store"), detail: uiText("Two-letter country code")) {
                    TextField("US", text: $dial.prefs.podcastCountry)
                        .accessibilityLabel(uiText("Podcast store country code"))
                        .frame(width: 64)
                }
            }
            PlayerAppearancePicker(dial: dial)
        }
    }

    private var playerVIRadioEntry: some View {
        let binding = dial.prefs.viShortcut ?? VIShortcut()
        let shortcut = binding.sameKey(as: VIShortcut()) ? "⌥ Q" : binding.label
        return Button {
            VIRadioController.shared.show()
        } label: {
            HStack(spacing: 10) {
                Text(uiText("open VI Radio")).font(.subheadline.weight(.semibold))
                Spacer()
                Text(shortcut).font(.system(.subheadline, design: .monospaced))
                    .foregroundStyle(.secondary)
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .frame(height: 42)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private var network: some View {
        Group {
            settingsGroup(uiText("Stream Connection")) {
                RadioDialSettingsPicker(uiText("Stream buffer"), selection: $dial.prefs.profile) {
                    ForEach(["Low latency", "Balanced", "Stable"], id: \.self) { Text($0) }
                }
                RadioDialSettingsRow(uiText("HTTP proxy")) {
                    TextField("http://127.0.0.1:8080", text: $dial.prefs.proxy)
                        .accessibilityLabel(uiText("HTTP proxy"))
                        .frame(maxWidth: 220)
                }
                Text(uiText("Applies to new stream connections. Directory and podcast search use macOS network settings."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            settingsGroup(uiText("Diagnostics")) {
                RadioDialSettingsRow(uiText("Stream Monitor")) {
                    Button(uiText("Open…")) { detail = .stream }
                        .accessibilityLabel(uiText("Open Stream Monitor"))
                }
            }
        }
    }

}

struct RadioDialSettingsGroup<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) {
                if #available(macOS 15, *) {
                    Group(subviews: content()) { rows in
                        ForEach(rows) { row in
                            if row.id != rows.first?.id { Divider().padding(.horizontal, 14) }
                            row
                                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 12, content: content)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(14)
                }
            }
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45))
                        .allowsHitTesting(false)
                }
        }
    }
}

struct RadioDialSettingsRow<Control: View>: View {
    let title: String
    let detail: String?
    @ViewBuilder let control: () -> Control

    init(_ title: String, detail: String? = nil, @ViewBuilder control: @escaping () -> Control) {
        self.title = title
        self.detail = detail
        self.control = control
    }

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            control()
        }
    }
}

struct RadioDialSettingsToggle: View {
    let title: String
    let detail: String?
    @Binding var isOn: Bool

    init(_ title: String, detail: String? = nil, isOn: Binding<Bool>) {
        self.title = title
        self.detail = detail
        self._isOn = isOn
    }

    var body: some View {
        RadioDialSettingsRow(title, detail: detail) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
        }
    }
}

struct RadioDialSettingsPicker<Selection: Hashable, Options: View>: View {
    let title: String
    @Binding var selection: Selection
    @ViewBuilder let options: () -> Options

    init(_ title: String, selection: Binding<Selection>, @ViewBuilder options: @escaping () -> Options) {
        self.title = title
        self._selection = selection
        self.options = options
    }

    var body: some View {
        RadioDialSettingsRow(title) {
            Picker(title, selection: $selection, content: options)
                .labelsHidden()
                .fixedSize(horizontal: true, vertical: false)
        }
    }
}

private struct SettingsInitialFocus: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { InitialFocusView() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class InitialFocusView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                guard let self, let window = self.window else { return }
                window.makeFirstResponder(nil)
            }
        }
    }
}
