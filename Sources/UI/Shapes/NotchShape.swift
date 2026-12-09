import SwiftUI

/// Single morphing shape representing both the physical notch silhouette and the expanded card.
struct NotchShape: Shape, Animatable {
    // MARK: - Properties

    var topCornerRadius: CGFloat
    var bottomCornerRadius: CGFloat
    /// Width of the concave ear curve on each top side (0 for floating pill on notchless displays).
    var topInset: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(topCornerRadius, AnimatablePair(bottomCornerRadius, topInset))
        }
        set {
            topCornerRadius = newValue.first
            bottomCornerRadius = newValue.second.first
            topInset = newValue.second.second
        }
    }

    // MARK: - Shape

    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard rect.width > 2, rect.height > 2 else { return path }

        let inset = max(0, min(topInset, rect.width / 4))
        let maxRadiusX = max(0, (rect.width - inset * 2) / 2)
        let maxRadiusY = rect.height / 2
        let topR = max(0, min(topCornerRadius, maxRadiusX, maxRadiusY))
        let bottomR = max(0, min(bottomCornerRadius, maxRadiusX, maxRadiusY))

        if inset > 0 {
            // Concave top-left shoulder transitioning smoothly from the display bezel.
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addQuadCurve(
                to: CGPoint(x: rect.minX + inset, y: rect.minY + topR),
                control: CGPoint(x: rect.minX + inset, y: rect.minY)
            )
        } else {
            // Start below the top-left corner; the top-left curve closes at the end of the path.
            path.move(to: CGPoint(x: rect.minX, y: rect.minY + topR))
        }

        // Left edge -> Bottom-left corner
        path.addLine(to: CGPoint(x: rect.minX + inset, y: rect.maxY - bottomR))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + inset + bottomR, y: rect.maxY),
            control: CGPoint(x: rect.minX + inset, y: rect.maxY)
        )

        // Bottom edge -> Bottom-right corner
        path.addLine(to: CGPoint(x: rect.maxX - inset - bottomR, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX - inset, y: rect.maxY - bottomR),
            control: CGPoint(x: rect.maxX - inset, y: rect.maxY)
        )

        if inset > 0 {
            // Right edge -> Concave top-right shoulder
            path.addLine(to: CGPoint(x: rect.maxX - inset, y: rect.minY + topR))
            path.addQuadCurve(
                to: CGPoint(x: rect.maxX, y: rect.minY),
                control: CGPoint(x: rect.maxX - inset, y: rect.minY)
            )
        } else {
            // Right edge -> Convex top-right corner -> Top-left corner
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + topR))
            path.addQuadCurve(
                to: CGPoint(x: rect.maxX - topR, y: rect.minY),
                control: CGPoint(x: rect.maxX, y: rect.minY)
            )
            path.addLine(to: CGPoint(x: rect.minX + topR, y: rect.minY))
            path.addQuadCurve(
                to: CGPoint(x: rect.minX, y: rect.minY + topR),
                control: CGPoint(x: rect.minX, y: rect.minY)
            )
        }

        path.closeSubpath()
        return path
    }
}
