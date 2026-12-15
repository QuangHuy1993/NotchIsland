import SwiftUI

/// Compact EQ controls on the Music / overview tab: profile chip, blind A/B, and system-tap toggle.
struct HeadphoneEQBar: View {
    let eqManager: HeadphoneEQManager
    var palette: NotchThemePalette = DefaultTheme().palette

    var body: some View {
        if eqManager.isEnabled {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: "headphones")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(eqManager.isEQActive ? palette.accentColor : palette.secondaryTextColor)

                    Text(statusLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(palette.primaryTextColor)
                        .lineLimit(1)

                    Circle()
                        .fill(eqManager.isEQActive ? Color.green : Color.white.opacity(0.25))
                        .frame(width: 6, height: 6)

                    Spacer(minLength: 4)

                    if eqManager.match.shouldApplyEQ {
                        chip(eqManager.isABRunning ? "Dừng A/B" : "Nghe thử A/B") {
                            eqManager.toggleAB()
                        }
                        .help("Chuyển đổi qua lại giữa âm thanh gốc (A) và âm thanh đã chỉnh EQ (B) để nghe thử sự khác biệt")
                    }
                }

                if let error = eqManager.lastError, !error.isEmpty {
                    Text(error)
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(palette.cardFillColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var statusLabel: String {
        if eqManager.isSleepSuspended {
            return "EQ tạm dừng (sleep)"
        }
        if eqManager.isABRunning {
            return "A/B trên \(eqManager.activeProfile.displayName)"
        }
        switch eqManager.match {
        case .bypassSpeakers:
            return "Loa máy — EQ tắt"
        case .t3Pro:
            return eqManager.isEQActive ? "EQ T3 Pro" : "T3 Pro · EQ sẵn"
        case .wiredJack:
            return eqManager.isEQActive ? "EQ tai dây" : "Tai dây · EQ sẵn"
        case .unknownHeadphones:
            return eqManager.activeProfile.displayName
        }
    }

    private func chip(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(palette.primaryTextColor)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(palette.primaryTextColor.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
