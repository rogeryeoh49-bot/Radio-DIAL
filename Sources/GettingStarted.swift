import AppKit
import CoreServices
import SwiftUI

enum GettingStartedStep {
    case stations, themes, coverFlow, viRadio, selfRadio

    var number: Int {
        switch self {
        case .stations: 1
        case .themes, .coverFlow: 2
        case .viRadio: 3
        case .selfRadio: 4
        }
    }
}

struct GettingStarted: View {
    @ObservedObject var dial: DialState
    @ObservedObject var selfRadio: SelfRadioState
    let musicApp: SelfRadioMusicApp
    let prepareAudio: () -> Void
    let start: () -> Void
    let skip: () -> Void
    @State private var audioCheck: Task<Void, Never>?
    @State private var audioCheckPassed = false
    @State private var automationAllowed = false
    @State private var automationCheck: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(uiText("Welcome to Radio Dial"))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .accessibilityAddTraits(.isHeader)
                    Text(uiText("Take a quick tour of the app in four steps."))
                        .foregroundStyle(VIRadioPanelColor.subtitle)
                }
                Spacer()
                Image(systemName: "waveform")
                    .font(.system(size: 42, weight: .medium))
                    .foregroundStyle(tutorialAccent)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 26)
            .frame(height: 99)
            .background(LinearGradient(colors: [VIRadioPanelColor.header, Color(rgb: 0x303046)],
                                       startPoint: .leading, endPoint: .trailing))

            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(uiText("VI RADIO Video Source")).font(.headline)
                    HStack(spacing: 10) {
                        sourceButton(.youtube, name: "YouTube", icon: "play.rectangle.fill")
                        sourceButton(.bilibili, name: "Bilibili", icon: "tv")
                    }
                    Text(VIVideoSourcePicker.sourceNote)
                        .font(.caption)
                        .foregroundStyle(VIRadioPanelColor.subtitle)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    Label(InterfaceLanguage.isChinese ? "在线电台国家或地区" : "Online radio country or region",
                          systemImage: "globe")
                        .font(.headline)
                    Spacer()
                    Picker(uiText("Default station country"), selection: Binding(
                        get: { dial.prefs.defaultRadioCountry ?? "" },
                        set: { dial.prefs.defaultRadioCountry = $0.isEmpty ? nil : $0 }
                    )) {
                        Text(uiText("All Countries")).tag("")
                        Divider()
                        ForEach(radioCountries) { country in
                            Text(interfaceCountryName(country.name, code: country.id)).tag(country.id)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 204)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text(uiText("Optional permissions for Self Radio")).font(.headline)
                    VStack(spacing: 11) {
                        permission("System Audio Recording", detail: "Detect audio from other apps.", pane: "Privacy_AudioCapture",
                                   verified: selfRadio.audioAccessVerified || audioCheckPassed, checking: audioCheck != nil, check: nil)
                        Divider()
                        permission("Automation", detail: "Control \(musicApp.name) and read song info.", pane: "Privacy_Automation",
                                   verified: automationAllowed, checking: automationCheck != nil, check: checkAutomation)
                    }
                    .padding(14)
                    .background(tutorialSurface, in: .rect(cornerRadius: 10))
                    Text(uiText("Allow access when macOS asks as you use Self Radio."))
                        .font(.caption)
                        .foregroundStyle(VIRadioPanelColor.subtitle)
                }
                Spacer(minLength: 0)
                HStack {
                    Button(uiText("Skip"), action: skip)
                        .buttonStyle(.plain)
                        .foregroundStyle(VIRadioPanelColor.subtitle)
                        .keyboardShortcut(.cancelAction)
                    Spacer()
                    Button(action: start) {
                        HStack(spacing: 10) {
                            Text(uiText("Start Tour"))
                            Image(systemName: "arrow.right")
                        }
                        .font(.headline)
                        .foregroundStyle(Color(rgb: 0x142721))
                        .padding(.horizontal, 20)
                        .frame(height: 35)
                        .background(tutorialAccent, in: .rect(cornerRadius: 9))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(.horizontal, 26)
            .padding(.vertical, 22)
        }
        .foregroundStyle(.white)
        .background(Color(rgb: 0x1B1B26))
        .tint(tutorialAccent)
        .focusEffectDisabled()
        .environment(\.colorScheme, .dark)
        .task {
            checkAudio()
            await refreshAutomation()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            guard (notification.object as? NSWindow)?.identifier?.rawValue == "radio-dial-getting-started" else { return }
            checkAudio()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task { await refreshAutomation() }
        }
        .onDisappear {
            audioCheck?.cancel()
            audioCheck = nil
            automationCheck?.cancel()
        }
    }

    private var radioCountries: [Catalog.Country] {
        let pinned = [Catalog.Country(name: "US", iso_3166_1: "US"),
                      Catalog.Country(name: "UK", iso_3166_1: "GB"),
                      Catalog.Country(name: "France", iso_3166_1: "FR")]
        let codes = Set(pinned.map(\.id))
        var others = dial.countries.filter { !codes.contains($0.id) }
        if let saved = dial.prefs.defaultRadioCountry, !saved.isEmpty,
           !codes.contains(saved), !others.contains(where: { $0.id == saved }) {
            others.append(Catalog.Country(name: saved, iso_3166_1: saved))
        }
        return pinned + others.sorted(by: interfaceCountryOrder)
    }

    private func sourceButton(_ source: VIVideoSource, name: String, icon: String) -> some View {
        let selected = (dial.prefs.viVideoSource ?? .youtube) == source
        return Button {
            if !selected { dial.prefs.viVideoSource = source }
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon)
                Text(name).font(.headline)
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? tutorialAccent : .white.opacity(0.36))
            }
            .foregroundStyle(selected ? tutorialAccent : .white)
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(selected ? tutorialAccent.opacity(0.12) : tutorialSurface, in: .rect(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? tutorialAccent : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func permission(_ title: String, detail: String, pane: String, verified: Bool,
                            checking: Bool, check: (() -> Void)?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(uiText(title)).font(.subheadline.weight(.medium))
                Text(uiText(detail)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if verified {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(tutorialAccent)
                    .accessibilityLabel("\(title) verified")
            } else {
                if let check {
                    Button(checking ? "Checking…" : "Check", action: check)
                        .disabled(checking)
                        .accessibilityLabel("Check \(title) access")
                } else if checking {
                    ProgressView().controlSize(.small)
                }
                Link(uiText("Open Settings"), destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
                    .accessibilityLabel("Open \(title) settings")
            }
        }
    }

    private func checkAudio() {
        guard audioCheck == nil, !selfRadio.audioAccessVerified else { return }
        audioCheckPassed = false
        prepareAudio()
        audioCheck = Task {
            let verified = await selfRadio.verifyAudioAccess()
            if !Task.isCancelled { audioCheckPassed = verified; audioCheck = nil }
        }
    }

    private func refreshAutomation() async {
        guard let application = NSRunningApplication.runningApplications(withBundleIdentifier: musicApp.rawValue).first else {
            return
        }
        automationAllowed = await automationPermission(for: application.processIdentifier)
    }

    private func checkAutomation() {
        automationCheck = Task {
            defer { automationCheck = nil }
            let bundle = musicApp.rawValue
            var running = NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first
            if running == nil, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
                let configuration = NSWorkspace.OpenConfiguration()
                configuration.activates = false
                running = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
            }
            guard let running else { return }
            let deadline = ContinuousClock.now + .seconds(5)
            while !running.isFinishedLaunching, !running.isTerminated, ContinuousClock.now < deadline {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            }
            guard !Task.isCancelled, !running.isTerminated else { return }
            automationAllowed = await automationPermission(for: running.processIdentifier)
        }
    }

    private func automationPermission(for pid: pid_t) async -> Bool {
        await Task.detached(priority: .utility) {
            let target = NSAppleEventDescriptor(processIdentifier: pid)
            guard let descriptor = target.aeDesc else { return false }
            return AEDeterminePermissionToAutomateTarget(descriptor, kAECoreSuite, kAEGetData, false) == noErr
        }.value
    }
}

struct GettingStartedHint: View {
    let step: GettingStartedStep
    let text: String
    let advance: () -> Void
    var skip: (() -> Void)?

    var body: some View {
        HStack(spacing: 10) {
            Text("\(step.number)/4")
                .monospacedDigit()
                .foregroundStyle(tutorialAccent)
                .accessibilityLabel("Step \(step.number) of 4")
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(step == .selfRadio ? "Done" : "Next", action: advance)
                .buttonStyle(.borderedProminent)
                .tint(tutorialAccent)
                .foregroundStyle(.black)
            if let skip {
                Button(action: skip) { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(uiText("End tutorial"))
                    .accessibilityLabel(uiText("End tutorial"))
            }
        }
        .font(.subheadline.weight(.medium))
        .padding(9)
        .foregroundStyle(.white)
        .background(tutorialSurface, in: .rect(cornerRadius: 8))
        .environment(\.colorScheme, .dark)
        .gettingStartedHighlight(true)
    }
}

extension View {
    func gettingStartedHighlight(_ active: Bool) -> some View {
        overlay {
            if active {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(tutorialAccent, lineWidth: 1.5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

private let tutorialAccent = Color(rgb: 0x8CFAE2)
private let tutorialSurface = Color(rgb: 0x303040)
