import SwiftUI

/// Entry point for the NotchIsland macOS agent application.
@main
struct NotchIslandApp: App {
    // MARK: - Properties

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    // MARK: - Body

    var body: some Scene {
        // Provide an empty Settings scene so SwiftUI does not open a blank default window at launch.
        Settings {
            EmptyView()
        }
    }
}
