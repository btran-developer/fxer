import AppKit
import Sparkle
import SwiftUI

/// Keeps FXer up to date with Sparkle, which most Mac apps outside the App Store use. This is the only file that may reach it, and the only thing in FXer that uses the internet.
/// Once a week it reads one file on the download page, and tells nothing about the Mac or the person. An update must carry the signature of FXer's own key, or it is thrown away.
enum Updates {
    private static var controller: SPUStandardUpdaterController?

    /// Only a version made to be shared knows where to look. One that somebody built is never replaced.
    static var isPossible: Bool { controller != nil || pretended != nil }

    /// For checks: as if this were a version made to be shared, which is switched on or off here and looks nowhere.
    static var pretended: Bool?

    static func begin() {
        guard controller == nil, !Settings.isEphemeral, Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return }
        // It asks AppDelegate before it quits, so a copy that is still running is never cut off.
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    }

    /// Looking for one, and putting it in when FXer quits.
    static var isOn: Bool {
        get { pretended ?? controller?.updater.automaticallyChecksForUpdates ?? false }
        set {
            if pretended != nil { return pretended = newValue }
            controller?.updater.automaticallyChecksForUpdates = newValue
            controller?.updater.automaticallyDownloadsUpdates = newValue
        }
    }

    static func check() { controller?.checkForUpdates(nil) }

    static var obstacle: String? {
        guard let controller else { return "This copy was built on a Mac, and doesn’t update itself" }
        return controller.updater.canCheckForUpdates ? nil : "Already looking for an update"
    }
}

struct UpdateToggle: View {
    @State private var isOn = Updates.isOn

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Toggle("Keep FXer up to date", isOn: Binding(get: { isOn }, set: { Updates.isOn = $0; isOn = Updates.isOn }))
                .disabled(!Updates.isPossible)
            Text(Updates.isPossible ? "Looks once a week on FXer’s download page, and puts a new version in when you quit." : "This copy was built on a Mac, and doesn’t update itself.")
                .font(.callout).foregroundStyle(Theme.quiet).fixedSize(horizontal: false, vertical: true)
        }
    }
}
