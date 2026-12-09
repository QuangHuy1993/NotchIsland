import AppKit
import SwiftUI

/// `NSHostingView` subclass that restricts mouse hit-testing to `interactiveRect`
/// so surrounding transparent pixels pass clicks through to the Menu Bar and windows below.
@MainActor
final class HitTestingHostingView<Content: View>: NSHostingView<Content> {
    // MARK: - Properties

    /// Interactive region in the view's coordinate space (AppKit bottom-left origin).
    var interactiveRect: CGRect = .zero

    /// Optional callback invoked when the user scrolls over the interactive notch area.
    var onScrollWheel: ((_ deltaY: CGFloat, _ isOptionPressed: Bool) -> Void)?

    // MARK: - Hit Testing

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard interactiveRect.contains(point) else {
            return nil
        }
        return super.hitTest(point)
    }

    override func scrollWheel(with event: NSEvent) {
        let deltaY = event.scrollingDeltaY
        if abs(deltaY) > 0.5 {
            let isOption = event.modifierFlags.contains(.option)
            onScrollWheel?(deltaY, isOption)
        }
        super.scrollWheel(with: event)
    }
}

/// Non-activating borderless floating `NSPanel` that overlays the MacBook notch.
@MainActor
final class NotchPanel: NSPanel {
    // MARK: - Properties

    /// Temporarily enabled only while typing in the Quick Scratchpad `TextField`.
    var allowKeyFocus = false
    override var canBecomeKey: Bool { allowKeyFocus }
    override var canBecomeMain: Bool { false }

    // MARK: - Lifecycle

    /// Creates a transparent, non-activating panel positioned at `contentRect`.
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .mainMenu + 3
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        // Start click-through by default; NotchWindowController enables mouse events only when cursor enters the pill.
        ignoresMouseEvents = true
    }
}
