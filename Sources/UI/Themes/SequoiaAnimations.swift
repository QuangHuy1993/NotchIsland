import SwiftUI

/// Centralized spring animations and hover hysteresis timings tuned for 120Hz ProMotion.
enum SequoiaAnimations {
    /// Primary spring for morphing between compact and expanded notch states.
    static let notchSpring: Animation = .spring(response: 0.36, dampingFraction: 0.78)

    /// Snappier spring for direct gestures and scrolling.
    static let interactiveSpring: Animation = .interactiveSpring(response: 0.25, dampingFraction: 0.82)

    /// Delay before expanding on hover to avoid accidental triggers while crossing the Menu Bar.
    static let hoverEnterDelay: Duration = .milliseconds(150)

    /// Delay before collapsing when the cursor leaves the notch area.
    static let hoverExitDelay: Duration = .milliseconds(300)
}
