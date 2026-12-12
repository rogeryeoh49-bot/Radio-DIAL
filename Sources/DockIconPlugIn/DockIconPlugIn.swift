import AppKit
import OSLog

@MainActor
@objc(RadioDialDockIconPlugIn)
final class DockIconPlugIn: NSObject, @preconcurrency NSDockTilePlugIn {
    private let notifications = DistributedNotificationCenter.default()
    private let bundle: Bundle? = {
        let url = Bundle(for: DockIconPlugIn.self).bundleURL
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return Bundle(url: url)
    }()
    private weak var tile: NSDockTile?
    private var applied: AppIconAsset?

    func setDockTile(_ dockTile: NSDockTile?) {
        notifications.removeObserver(self)
        tile = dockTile
        applied = nil
        guard let bundle, dockTile != nil else { return }
        notifications.addObserver(self, selector: #selector(iconDidChange(_:)),
                                  name: AppIconAsset.changedNotification,
                                  object: bundle.bundleURL.path, suspensionBehavior: .deliverImmediately)
        if let icon = savedIcon(in: bundle) { apply(icon) }
    }

    private func savedIcon(in bundle: Bundle) -> AppIconAsset? {
        #if RADIO_DIAL_ISOLATED_TEST
        let file = bundle.bundleURL.deletingLastPathComponent()
            .appendingPathComponent("isolated-data/defaults.plist")
        guard let data = try? Data(contentsOf: file),
              let values = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let value = values[AppIconAsset.appliedKey] as? String else { return nil }
        #else
        guard let identifier = bundle.bundleIdentifier,
              let value = UserDefaults(suiteName: identifier)?.string(forKey: AppIconAsset.appliedKey) else { return nil }
        #endif
        return AppIconAsset(rawValue: value)
    }

    @objc private func iconDidChange(_ notification: Notification) {
        guard let value = notification.userInfo?[AppIconAsset.appliedKey] as? String,
              let icon = AppIconAsset(rawValue: value) else { return }
        apply(icon)
    }

    private func apply(_ icon: AppIconAsset) {
        guard icon != applied, let tile, let bundle, let image = icon.image(in: bundle) else { return }
        let view = NSImageView(frame: NSRect(origin: .zero, size: tile.size))
        view.autoresizingMask = [.width, .height]
        view.imageScaling = .scaleProportionallyUpOrDown
        view.image = image
        tile.contentView = view
        tile.display()
        applied = icon
        #if DEBUG && RADIO_DIAL_ISOLATED_TEST
        Logger(subsystem: "org.radiodial.macos", category: "DockIcon").notice("Dock icon drawn: \(icon.rawValue, privacy: .public)")
        #endif
    }
}
