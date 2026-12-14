import SwiftUI

struct ShortcutSettings: View {
    @ObservedObject var dial: DialState
    @State private var error = ""

    private func save(_ key: VIShortcut, for action: AppShortcutAction) {
        if let message = AppShortcutRules.error(for: key, action: action, overrides: dial.prefs.shortcuts, global: dial.prefs.viShortcut ?? VIShortcut()) {
            error = message
            return
        }
        var bindings = dial.prefs.shortcuts ?? [:]
        if key.sameKey(as: action.defaultKey) { bindings.removeValue(forKey: action.rawValue) }
        else { bindings[action.rawValue] = key }
        dial.prefs.shortcuts = bindings.isEmpty ? nil : bindings
        error = ""
    }
    private func localizedShortcutError(_ message: String) -> String {
        let prefix = "Already assigned to "
        if message.hasPrefix(prefix), message.hasSuffix(".") {
            let title = String(message.dropFirst(prefix.count).dropLast())
            return String(format: uiText("Already assigned to %@."), uiText(title))
        }
        return uiText(message)
    }

    var body: some View {
        Group {
            ForEach(AppShortcutAction.allCases) { action in
                RadioDialSettingsRow(uiText(action.title)) {
                    HStack {
                        VIShortcutRecorder(shortcut: Binding(get: { action.binding(in: dial.prefs.shortcuts) }, set: { save($0, for: action) }), applicationShortcut: true)
                            .frame(width: 145, height: 27)
                            .accessibilityLabel(String(format: uiText("Change %@ shortcut"), uiText(action.title)))
                        Button(uiText("Reset")) { save(action.defaultKey, for: action) }
                            .accessibilityLabel(String(format: uiText("Reset %@ shortcut"), uiText(action.title)))
                    }
                }
            }
            if !error.isEmpty { Text(localizedShortcutError(error)).font(.caption).foregroundStyle(.orange) }
            RadioDialSettingsRow(uiText("Reset shortcuts"), detail: uiText("These shortcuts apply while Radio Dial is active.")) {
                Button(uiText("Reset All")) { dial.prefs.shortcuts = nil; error = "" }
            }
        }
    }
}
