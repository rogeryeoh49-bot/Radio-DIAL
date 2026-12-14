import AppKit
import Sparkle

@MainActor final class UpdateController {
    static let shared = UpdateController()
    #if RADIO_DIAL_ISOLATED_TEST
    func start() {}
    func check() {}
    #else
    private let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)

    func start() {
        let updater = controller.updater
        if !updater.automaticallyChecksForUpdates { updater.automaticallyChecksForUpdates = true }
        if !updater.automaticallyDownloadsUpdates { updater.automaticallyDownloadsUpdates = true }
        controller.startUpdater()
    }
    func check() { controller.checkForUpdates(nil) }
    #endif
}
