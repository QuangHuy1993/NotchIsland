import CoreGraphics
import SwiftUI
import Testing
@testable import NotchIsland

@Suite("Phase 1 — NotchGeometry, NotchShape & HoverDebouncer")
struct Phase1Tests {
    // MARK: - NotchGeometry Tests

    @Test("Computes exact physical notch dimensions for MacBook Pro M1 Pro")
    func physicalNotchScreen() {
        let descriptor = NotchScreenDescriptor(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 32,
            auxiliaryTopLeftWidth: 650,
            auxiliaryTopRightWidth: 650
        )

        let geometry = NotchGeometry.from(screen: descriptor)
        #expect(geometry.hasPhysicalNotch == true)
        #expect(geometry.notchSize == CGSize(width: 212, height: 32))
        #expect(geometry.topOffset == 34)
        #expect(geometry.compactSize.width == geometry.notchSize.width)
        #expect(geometry.expandedSize.width == 440)

        let origin = geometry.panelOrigin(in: descriptor.frame)
        #expect(origin.x == round(descriptor.frame.midX - geometry.panelMaxSize.width / 2))
        #expect(origin.y == round(descriptor.frame.maxY - geometry.panelMaxSize.height - geometry.topOffset))
    }

    @Test("Falls back to floating pill on notchless external display")
    func notchlessExternalDisplay() {
        let descriptor = NotchScreenDescriptor(
            frame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            visibleFrame: CGRect(x: 0, y: 0, width: 1920, height: 1055),
            safeAreaTop: 0,
            auxiliaryTopLeftWidth: nil,
            auxiliaryTopRightWidth: nil
        )

        let below = NotchGeometry.from(screen: descriptor, externalPlacement: .belowMenuBar)
        #expect(below.hasPhysicalNotch == false)
        #expect(below.topOffset == 31) // 25pt menu bar + 6pt gap

        let onMenu = NotchGeometry.from(screen: descriptor, externalPlacement: .onMenuBar)
        #expect(onMenu.hasPhysicalNotch == false)
        #expect(onMenu.topOffset == 4)

        #expect(DisplaySelectionMode.from(storageValue: "named:DELL U2422H") == .named("DELL U2422H"))
        #expect(DisplaySelectionMode.from(storageValue: nil) == .followMouse)

        let small = NotchGeometry.from(screen: descriptor, compactPillScale: 0.75, compactPillHeightScale: 0.85)
        let large = NotchGeometry.from(screen: descriptor, compactPillScale: 1.50, compactPillHeightScale: 1.70)
        #expect(large.compactSize.width > small.compactSize.width)
        #expect(large.compactSize.height > small.compactSize.height)
        #expect(NotchContainerView.shouldShowCompactStatsBesideMedia(pillWidth: 260, hasPhysicalNotch: false) == false)
        #expect(NotchContainerView.compactStatsTierBesideMedia(pillWidth: 340, hasPhysicalNotch: false) == .cpuAndGPU)
        #expect(NotchContainerView.compactStatsTierBesideMedia(pillWidth: 400, hasPhysicalNotch: false) == .cpuGPUAndRAM)
        #expect(NotchContainerView.shouldShowCompactStatsBesideMedia(pillWidth: 380, hasPhysicalNotch: true) == false)
    }

    @Test("Handles degenerate and narrow screen dimensions without NaN or negative sizes")
    func degenerateScreenDimensions() {
        let zeroScreen = NotchScreenDescriptor(
            frame: .zero,
            safeAreaTop: -10,
            auxiliaryTopLeftWidth: 200,
            auxiliaryTopRightWidth: 200
        )
        let zeroGeo = NotchGeometry.from(screen: zeroScreen)
        #expect(zeroGeo.hasPhysicalNotch == false)
        #expect(zeroGeo.compactSize.width >= 180)
        #expect(zeroGeo.expandedSize.height > zeroGeo.compactSize.height)

        let invalidAuxScreen = NotchScreenDescriptor(
            frame: CGRect(x: 0, y: 0, width: 1000, height: 700),
            safeAreaTop: 32,
            auxiliaryTopLeftWidth: 600,
            auxiliaryTopRightWidth: 600
        )
        let invalidAuxGeo = NotchGeometry.from(screen: invalidAuxScreen)
        #expect(invalidAuxGeo.hasPhysicalNotch == false)
    }

    @Test("Interactive hit-test rect leaves outer pixels click-through when compact")
    func interactiveHitTestRect() {
        let descriptor = NotchScreenDescriptor(
            frame: CGRect(x: 0, y: 0, width: 1512, height: 982),
            safeAreaTop: 32,
            auxiliaryTopLeftWidth: 650,
            auxiliaryTopRightWidth: 650
        )
        let geometry = NotchGeometry.from(screen: descriptor)

        let compactRect = geometry.interactiveRect(isExpanded: false)
        let expandedRect = geometry.interactiveRect(isExpanded: true)

        // Points outside compactRect (e.g., bottom-left corner of panel) must NOT be hit-tested.
        #expect(compactRect.contains(CGPoint(x: 4, y: 4)) == false)
        // Center-top of compactRect must be hit-tested.
        #expect(compactRect.contains(CGPoint(x: geometry.panelMaxSize.width / 2, y: geometry.panelMaxSize.height - 10)) == true)
        #expect(expandedRect.width > compactRect.width)
        #expect(expandedRect.height > compactRect.height)

        // Screen-space interactive rect for WindowServer ignoresMouseEvents must match compact pill only.
        let screenCompact = geometry.screenInteractiveRect(in: descriptor.frame, isExpanded: false)
        #expect(screenCompact.width == geometry.compactSize.width)
        #expect(screenCompact.height == geometry.compactSize.height)
        // A click 40pt below the compact pill (e.g. browser traffic lights / URL bar) must pass through.
        #expect(screenCompact.contains(CGPoint(x: descriptor.frame.midX, y: screenCompact.minY - 40)) == false)
    }

    // MARK: - NotchShape Tests

    @Test("NotchShape generates valid paths and supports AnimatablePair round-trip")
    func notchShapePathAndAnimation() {
        var notched = NotchShape(topCornerRadius: 10, bottomCornerRadius: 16, topInset: 8)
        let notchedPath = notched.path(in: CGRect(x: 0, y: 0, width: 300, height: 40))
        #expect(!notchedPath.isEmpty)

        let pill = NotchShape(topCornerRadius: 18, bottomCornerRadius: 18, topInset: 0)
        let pillPath = pill.path(in: CGRect(x: 0, y: 0, width: 220, height: 34))
        #expect(!pillPath.isEmpty)

        // Zero/tiny rect must return an empty path safely.
        #expect(notched.path(in: .zero).isEmpty)
        #expect(notched.path(in: CGRect(x: 0, y: 0, width: 1, height: 1)).isEmpty)

        // AnimatableData round-trip.
        notched.animatableData = AnimatablePair(14, AnimatablePair(24, 12))
        #expect(notched.topCornerRadius == 14)
        #expect(notched.bottomCornerRadius == 24)
        #expect(notched.topInset == 12)
    }

    // MARK: - HoverDebouncer Tests

    @Test("HoverDebouncer cancels pending trigger when canceled early and fires after delay")
    @MainActor
    func hoverDebouncerBehavior() async throws {
        let debouncer = HoverDebouncer()
        var fireCount = 0

        debouncer.schedule(delay: .milliseconds(80)) {
            fireCount += 1
        }
        try await Task.sleep(for: .milliseconds(25))
        debouncer.cancel()
        try await Task.sleep(for: .milliseconds(80))
        #expect(fireCount == 0)

        debouncer.schedule(delay: .milliseconds(40)) {
            fireCount += 1
        }
        try await Task.sleep(for: .milliseconds(80))
        #expect(fireCount == 1)
    }
}
