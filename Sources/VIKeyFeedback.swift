import SwiftUI

struct VIKeyPressStyle: ButtonStyle {
    @Environment(\.controlActiveState) private var activeState

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .environment(\.viMousePressed, configuration.isPressed && activeState != .inactive)
            .focusable(false)
            .focusEffectDisabled()
    }
}

private struct VIMousePressedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    fileprivate var viMousePressed: Bool {
        get { self[VIMousePressedKey.self] }
        set { self[VIMousePressedKey.self] = newValue }
    }
}

struct VIKeyFeedback<Content: View>: View {
    var keyboardPressed = false
    @ViewBuilder var content: (Color) -> Content
    @Environment(\.viMousePressed) private var mousePressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pressed = keyboardPressed || mousePressed
        content(pressed ? Color(rgb: 0xE5E5E5) : .black)
            .scaleEffect(pressed ? 0.88 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: pressed ? 0.06 : 0.10), value: pressed)
    }
}
