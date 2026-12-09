import SwiftUI

/// Compact horizontal bar inside the expanded notch for 1-click audio output switching and draggable volume control.
struct AudioSwitcherBar: View {
    // MARK: - Properties

    let audioManager: AudioDeviceManager
    var palette: NotchThemePalette = DefaultTheme().palette

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(audioManager.outputDevices) { device in
                            deviceButton(for: device)
                        }
                    }
                }
            }

            volumeSliderRow
        }
    }

    // MARK: - Subviews

    private var volumeSliderRow: some View {
        HStack(spacing: 8) {
            Button {
                let targetDelta: Float = audioManager.currentVolume > 0.01 ? -1.0 : 0.4
                _ = audioManager.adjustVolume(delta: targetDelta)
            } label: {
                Image(systemName: audioManager.currentVolume <= 0.01 ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.primaryTextColor.opacity(0.85))
                    .frame(width: 16)
            }
            .buttonStyle(.plain)

            Slider(
                value: Binding(
                    get: { Double(audioManager.currentVolume) },
                    set: { newVal in
                        let delta = Float(newVal) - audioManager.currentVolume
                        _ = audioManager.adjustVolume(delta: delta)
                    }
                ),
                in: 0...1
            )
            .controlSize(.mini)
            .tint(palette.accentColor)

            Text("\(Int((audioManager.currentVolume * 100).rounded()))%")
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle(palette.secondaryTextColor)
                .contentTransition(.numericText())
                .frame(width: 30, alignment: .trailing)
        }
    }

    private func deviceButton(for device: AudioDevice) -> some View {
        let isSelected = device.isDefaultOutput
        return Button {
            withAnimation(SequoiaAnimations.interactiveSpring) {
                _ = audioManager.selectDevice(uid: device.uid)
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: device.symbolName)
                    .font(.system(size: 11, weight: .semibold))
                    .symbolEffect(.bounce, value: isSelected)

                Text(device.name)
                    .font(.system(size: 10.5, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(isSelected ? contrastTextColorForAccent : palette.primaryTextColor.opacity(0.88))
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isSelected ? palette.accentColor : palette.cardFillColor)
            )
        }
        .buttonStyle(.plain)
        .help(device.name)
    }

    private var contrastTextColorForAccent: Color {
        // Light accents (White / Gold) use dark text; deep accents (Christmas Sapphire Blue) use white text.
        palette.accentColor == ChristmasTheme().palette.accentColor ? .white : .black
    }
}
