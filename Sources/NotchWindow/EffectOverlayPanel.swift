import AppKit
import SwiftUI

/// Separate transparent `NSPanel` positioned immediately below the Notch for Level 2 overflow particles.
/// Always enforces `ignoresMouseEvents = true` so clicks pass straight through falling snow/petals.
@MainActor
final class EffectOverlayPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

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
        level = .mainMenu + 2
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .stationary,
            .ignoresCycle
        ]
        isMovableByWindowBackground = false
        hidesOnDeactivate = false
        // Crucial: clicks must ALWAYS pass through falling snow/blossom particles to apps underneath.
        ignoresMouseEvents = true
    }
}

/// SwiftUI view hosted inside `EffectOverlayPanel` rendering overflow particles below the Notch.
struct EffectOverlayView: View {
    let themeManager: ThemeManager
    let appState: AppState

    var body: some View {
        let isAnimating = themeManager.shouldAnimateEffects(isExpanded: appState.isNotchExpanded)
        if let config = themeManager.activeTheme.particleConfig {
            ParticleEffectView(config: config, isAnimating: isAnimating)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Color.clear
                .allowsHitTesting(false)
        }
    }
}
