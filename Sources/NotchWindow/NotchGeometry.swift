import AppKit
import CoreGraphics
import Observation

/// Observable layout container so `NotchContainerView` receives geometry updates without recreating its root view.
@MainActor
@Observable
final class NotchLayoutState {
    var geometry: NotchGeometry

    init(geometry: NotchGeometry) {
        self.geometry = geometry
    }
}

/// Placement mode for the Dynamic Island pill when running on external/notchless displays.
enum ExternalDisplayPlacement: String, CaseIterable, Sendable {
    case belowMenuBar = "Dưới Menu Bar"
    case onMenuBar = "Trên Menu Bar"
}

/// Pure value description of an `NSScreen`'s notch-relevant metrics for deterministic layout & testing.
struct NotchScreenDescriptor: Sendable, Equatable {
    let frame: CGRect
    let visibleFrame: CGRect
    let safeAreaTop: CGFloat
    let auxiliaryTopLeftWidth: CGFloat?
    let auxiliaryTopRightWidth: CGFloat?

    init(
        frame: CGRect,
        visibleFrame: CGRect? = nil,
        safeAreaTop: CGFloat,
        auxiliaryTopLeftWidth: CGFloat?,
        auxiliaryTopRightWidth: CGFloat?
    ) {
        self.frame = frame
        self.visibleFrame = visibleFrame ?? frame
        self.safeAreaTop = safeAreaTop
        self.auxiliaryTopLeftWidth = auxiliaryTopLeftWidth
        self.auxiliaryTopRightWidth = auxiliaryTopRightWidth
    }

    /// Height of the macOS Menu Bar on this display (typically ~24–25pt on external displays).
    var menuBarHeight: CGFloat {
        let diff = frame.maxY - visibleFrame.maxY
        return diff > 0 && diff < 60 ? diff : 25
    }
}

/// Computed layout geometry for positioning and sizing the notch overlay on a given screen.
struct NotchGeometry: Sendable, Equatable {
    // MARK: - Properties

    let hasPhysicalNotch: Bool
    let notchSize: CGSize
    let compactSize: CGSize
    let expandedSize: CGSize
    let panelMaxSize: CGSize
    let topOffset: CGFloat

    // MARK: - Constants

    private static let fallbackNotchSize = CGSize(width: 176, height: 24)
    private static let compactSidePadding: CGFloat = 188
    private static let idealExpandedWidth: CGFloat = 440
    private static let panelHorizontalMargin: CGFloat = 64
    private static let panelBottomMargin: CGFloat = 40

    // MARK: - Factory

    /// Computes safe notch geometry from a screen descriptor, clamping degenerate or narrow displays.
    /// - Parameters:
    ///   - screen: Descriptor of the target display.
    ///   - externalPlacement: Where to anchor the floating pill on notchless/external monitors.
    /// - Returns: A validated `NotchGeometry` with non-negative, non-NaN dimensions.
    static func from(
        screen: NotchScreenDescriptor,
        externalPlacement: ExternalDisplayPlacement = .belowMenuBar,
        compactPillScale: Double = 1.0,
        compactPillHeightScale: Double = 1.0
    ) -> NotchGeometry {
        let safeScreenWidth = max(screen.frame.width, 320)
        let safeScreenHeight = max(screen.frame.height, 240)
        let scale = CGFloat(min(max(compactPillScale, 0.75), 1.65))
        let hScale = CGFloat(min(max(compactPillHeightScale, 0.85), 1.80))

        let computedNotchWidth: CGFloat? = {
            guard screen.safeAreaTop > 0,
                  let left = screen.auxiliaryTopLeftWidth,
                  let right = screen.auxiliaryTopRightWidth
            else { return nil }
            let width = safeScreenWidth - (max(0, left) + max(0, right))
            return width > 40 ? width : nil
        }()

        let hasNotch = computedNotchWidth != nil
        let notchSize = CGSize(
            width: computedNotchWidth ?? fallbackNotchSize.width,
            height: hasNotch ? screen.safeAreaTop : fallbackNotchSize.height
        )

        let compactWidth = hasNotch
            ? min(max(176, notchSize.width * min(max(scale, 0.85), 1.35)), safeScreenWidth - 32)
            : min(244 * scale, safeScreenWidth - 32)
        let compactHeight: CGFloat = hasNotch
            ? min(max(20, 22 * hScale), 34)
            : min(max(20, notchSize.height * hScale), 46)
        let compactSize = CGSize(width: max(164, compactWidth), height: compactHeight)

        let idealHeight: CGFloat = 224
        let expandedWidth = min(idealExpandedWidth, safeScreenWidth - 32)
        let expandedHeight = min(idealHeight, safeScreenHeight * 0.45)
        let expandedSize = CGSize(
            width: max(compactSize.width, expandedWidth),
            height: max(compactSize.height + 40, expandedHeight)
        )

        let panelMaxSize = CGSize(
            width: expandedSize.width + panelHorizontalMargin,
            height: expandedSize.height + panelBottomMargin
        )

        let topOffset: CGFloat
        if hasNotch {
            // Sit snugly right below the MacBook's physical notch so the hardware notch never covers content.
            topOffset = notchSize.height + 2
        } else {
            switch externalPlacement {
            case .belowMenuBar:
                topOffset = screen.menuBarHeight + 6
            case .onMenuBar:
                topOffset = 4
            }
        }

        return NotchGeometry(
            hasPhysicalNotch: hasNotch,
            notchSize: notchSize,
            compactSize: compactSize,
            expandedSize: expandedSize,
            panelMaxSize: panelMaxSize,
            topOffset: topOffset
        )
    }

    // MARK: - Coordinate Helpers

    /// Returns the AppKit window origin (bottom-left) so the panel is centered at the top edge of `screenFrame`.
    func panelOrigin(in screenFrame: CGRect) -> CGPoint {
        CGPoint(
            x: round(screenFrame.midX - panelMaxSize.width / 2),
            y: round(screenFrame.maxY - panelMaxSize.height - topOffset)
        )
    }

    /// Returns the interactive hit-test rectangle inside the panel's local coordinate space (AppKit bottom-left origin).
    func interactiveRect(isExpanded: Bool) -> CGRect {
        let activeSize = isExpanded ? expandedSize : compactSize
        let x = (panelMaxSize.width - activeSize.width) / 2
        let y = panelMaxSize.height - activeSize.height
        return CGRect(x: x, y: y, width: activeSize.width, height: activeSize.height)
    }

    /// Returns the interactive rectangle in global AppKit screen coordinates for dynamic `ignoresMouseEvents`.
    func screenInteractiveRect(in screenFrame: CGRect, isExpanded: Bool) -> CGRect {
        let origin = panelOrigin(in: screenFrame)
        let local = interactiveRect(isExpanded: isExpanded)
        return CGRect(
            x: origin.x + local.origin.x,
            y: origin.y + local.origin.y,
            width: local.width,
            height: local.height
        )
    }
}

extension NSScreen {
    /// Extracts a `NotchScreenDescriptor` from this `NSScreen`.
    var notchDescriptor: NotchScreenDescriptor {
        NotchScreenDescriptor(
            frame: frame,
            visibleFrame: visibleFrame,
            safeAreaTop: safeAreaInsets.top,
            auxiliaryTopLeftWidth: auxiliaryTopLeftArea?.width,
            auxiliaryTopRightWidth: auxiliaryTopRightArea?.width
        )
    }
}
