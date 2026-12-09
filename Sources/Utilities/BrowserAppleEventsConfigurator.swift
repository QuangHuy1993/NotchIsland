import AppKit
import Foundation

/// Automatically enables `AllowJavascriptFromAppleEvents` for the user's default
/// and installed Chromium-based browsers on startup so YouTube/YouTube Music
/// playback state and controls stay synchronized out-of-the-box on new Macs.
enum BrowserAppleEventsConfigurator {
    /// Chromium-based browsers that support the `AllowJavascriptFromAppleEvents` user default.
    static let chromiumBundleIDs: [String] = [
        "com.coccoc.Coccoc",
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "com.brave.Browser",
        "com.microsoft.edgemac",
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
        "org.chromium.Chromium"
    ]

    /// Detects the default browser and installed Chromium browsers, then enables
    /// `AllowJavascriptFromAppleEvents` in the background if not already enabled.
    static func enableForDefaultAndInstalledBrowsersIfNeeded() {
        let targets = resolveTargetBundleIDs()
        guard !targets.isEmpty else { return }

        Task.detached(priority: .utility) {
            for bundleID in targets {
                enableIfNeeded(bundleID: bundleID)
            }
        }
    }

    /// Resolves unique Chromium bundle IDs starting with the system default browser (if Chromium),
    /// followed by any installed supported Chromium browsers.
    static func resolveTargetBundleIDs(
        defaultBrowserBundleID: String? = detectDefaultBrowserBundleID(),
        installedCheck: (String) -> Bool = isBrowserInstalled
    ) -> [String] {
        var ordered: [String] = []
        if let def = defaultBrowserBundleID,
           def != "com.apple.Safari",
           isChromiumLikeBundleID(def) {
            ordered.append(def)
        }
        for id in chromiumBundleIDs where !ordered.contains(id) && installedCheck(id) {
            ordered.append(id)
        }
        return ordered
    }

    static func detectDefaultBrowserBundleID() -> String? {
        guard let probeURL = URL(string: "https://www.youtube.com"),
              let appURL = NSWorkspace.shared.urlForApplication(toOpen: probeURL),
              let bundle = Bundle(url: appURL)
        else {
            return nil
        }
        return bundle.bundleIdentifier
    }

    static func isBrowserInstalled(_ bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }

    private static func isChromiumLikeBundleID(_ bundleID: String) -> Bool {
        chromiumBundleIDs.contains(bundleID)
            || bundleID.lowercased().contains("chrome")
            || bundleID.lowercased().contains("coccoc")
            || bundleID.lowercased().contains("chromium")
    }

    private static func enableIfNeeded(bundleID: String) {
        let currentValue = CFPreferencesCopyAppValue(
            "AllowJavascriptFromAppleEvents" as CFString,
            bundleID as CFString
        ) as? Bool
        if currentValue == true {
            return
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = ["write", bundleID, "AllowJavascriptFromAppleEvents", "-bool", "true"]
        process.standardOutput = Pipe()
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            if process.terminationStatus == 0 {
                AppLogger.media.info("Auto-enabled AllowJavascriptFromAppleEvents for \(bundleID)")
            } else {
                AppLogger.media.warning("defaults write exited with \(process.terminationStatus) for \(bundleID)")
            }
        } catch {
            AppLogger.media.warning("Failed to enable AllowJavascriptFromAppleEvents for \(bundleID): \(error.localizedDescription)")
        }
    }
}
