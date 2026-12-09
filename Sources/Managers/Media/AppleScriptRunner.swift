import AppKit
import Foundation

/// Abstraction over AppleScript execution so providers can be unit-tested without launching apps.
protocol ScriptExecuting: Sendable {
    func execute(source: String) async -> String?
}

/// Serial actor that executes `NSAppleScript` off the main thread without blocking Swift's cooperative pool.
actor AppleScriptRunner: ScriptExecuting {
    static let shared = AppleScriptRunner()

    func execute(source: String) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                var errorInfo: NSDictionary?
                guard let script = NSAppleScript(source: source) else {
                    continuation.resume(returning: nil)
                    return
                }
                let result = script.executeAndReturnError(&errorInfo)
                if errorInfo != nil {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: result.stringValue)
            }
        }
    }
}

/// Abstraction over running application bundle IDs (`NSWorkspace.shared.runningApplications`).
protocol RunningAppsProviding: Sendable {
    func runningBundleIdentifiers() async -> Set<String>
}

/// Production implementation querying `NSWorkspace.shared.runningApplications`.
struct WorkspaceRunningAppsProvider: RunningAppsProviding {
    func runningBundleIdentifiers() async -> Set<String> {
        await MainActor.run {
            Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        }
    }
}
