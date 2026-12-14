import SwiftUI

struct VIKeyPressStyle: ButtonStyle {
    var preservesFocus = false
    @Environment(\.controlActiveState) private var activeState
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .environment(\.viMousePressed, configuration.isPressed && activeState != .inactive)
        if preservesFocus {
            label.opacity(isEnabled ? 1 : 0.5)
        } else {
            label.focusable(false).focusEffectDisabled()
        }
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
    var restingInk = Color.black
    var pressedInk = Color(rgb: 0xE5E5E5)
    var pressedScale: CGFloat = 0.88
    @ViewBuilder var content: (Color) -> Content
    @Environment(\.viMousePressed) private var mousePressed
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pressed = keyboardPressed || mousePressed
        content(pressed ? pressedInk : restingInk)
            .scaleEffect(pressed ? pressedScale : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: pressed ? 0.06 : 0.10), value: pressed)
    }
}
