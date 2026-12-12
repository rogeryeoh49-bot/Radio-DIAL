import AppKit
import Combine

@MainActor
final class AppIconManager: ObservableObject {
    enum Theme: String { case classic, viceCity }

    static let shared = AppIconManager()
    @Published private(set) var image: NSImage?
    private var theme = AppData.string(forKey: "appIconTheme").flatMap(Theme.init(rawValue:)) ?? .classic
    private var applied: AppIconAsset?
    private var cache: [AppIconAsset: NSImage] = [:]
    private var observation: NSKeyValueObservation?
    private var dockImageView: NSImageView?

    func start() {
        apply()
        observation = NSApp.observe(\.effectiveAppearance, options: [.new]) { _, _ in
            Task { @MainActor in Self.shared.apply() }
        }
    }

    func connectDockTile() {
        let tile = NSApp.dockTile
        let imageView = NSImageView(frame: NSRect(origin: .zero, size: tile.size))
        imageView.autoresizingMask = [.width, .height]
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.image = image
        dockImageView = imageView
        tile.contentView = imageView
        tile.display()
    }

    func playbackStarted(_ theme: Theme) {
        guard self.theme != theme else { return }
        self.theme = theme
        apply()
    }

    private func apply() {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let icon: AppIconAsset = theme == .classic ? (dark ? .classicDark : .classicLight) : (dark ? .midnight : .sunset)
        guard icon != applied else { return }
        guard let image = cache[icon] ?? icon.image(in: .main) else { return }

        cache[icon] = image
        NSApp.applicationIconImage = image
        self.image = image
        if let dockImageView {
            dockImageView.image = image
            NSApp.dockTile.display()
        }
        applied = icon
        if AppData.string(forKey: "appIconTheme") != theme.rawValue {
            AppData.set(theme.rawValue, forKey: "appIconTheme")
        }
        AppData.set(icon.rawValue, forKey: AppIconAsset.appliedKey)
        DistributedNotificationCenter.default().postNotificationName(
            AppIconAsset.changedNotification, object: Bundle.main.bundleURL.path,
            userInfo: [AppIconAsset.appliedKey: icon.rawValue], deliverImmediately: true)
        #if DEBUG && RADIO_DIAL_ISOLATED_TEST
        NSLog("Radio Dial App Icon: %@", icon.rawValue)
        #endif
    }
}
