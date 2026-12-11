import Foundation
import GlanceCore
import Sparkle

enum Updater {
    /// Sparkle's standard updater, started. Nil when `bundle` names no feed (`swift run`, the
    /// tests), so a build outside `glance.app` never checks a feed it doesn't have.
    static func make(bundle: Bundle = .main) -> SPUStandardUpdaterController? {
        guard bundle.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return nil }
        return SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: logger, userDriverDelegate: nil)
    }

    /// Records an update that stopped on an error; Sparkle holds its delegate weakly.
    private static let logger = UpdateLogger()
}

private final class UpdateLogger: NSObject, SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        Log.links.error("update stopped: \(String(describing: error), privacy: .public)")
    }
}
