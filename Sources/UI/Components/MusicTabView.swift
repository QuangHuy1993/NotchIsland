import SwiftUI

/// Expanded notch widget displaying active media metadata, artwork, visualizer, and playback controls.
struct MusicTabView: View {
    // MARK: - Properties

    let mediaManager: NowPlayingManager
    var palette: NotchThemePalette = DefaultTheme().palette

    // MARK: - Body

    var body: some View {
        if let track = mediaManager.currentTrack {
            activeTrackView(track)
        } else {
            emptyStateView
        }
    }

    // MARK: - Subviews

    private func activeTrackView(_ track: MediaTrack) -> some View {
        HStack(spacing: 10) {
            artworkView(for: track)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(track.title)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(palette.primaryTextColor)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    AudioVisualizerView(
                        isPlaying: track.isPlaying,
                        primaryColor: palette.accentColor,
                        secondaryColor: palette.secondaryAccent,
                        barCount: 6
                    )
                    .frame(width: 22, height: 14)
                }

                HStack(spacing: 5) {
                    Text(track.artist)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.secondaryTextColor)
                        .lineLimit(1)

                    if track.artist != track.source.rawValue {
                        Text("· \(track.source.rawValue)")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(palette.secondaryAccent)
                            .lineLimit(1)
                    }
                }

                if track.duration > 0 {
                    timelineProgressBar(
                        elapsed: mediaManager.displayElapsedTime,
                        duration: track.duration
                    )
                    .padding(.top, 2)
                }
            }

            HStack(spacing: 8) {
                controlButton(symbol: "backward.fill") {
                    await mediaManager.sendCommand(.previousTrack)
                }
                controlButton(symbol: track.isPlaying ? "pause.fill" : "play.fill") {
                    await mediaManager.sendCommand(.togglePlayPause)
                }
                .symbolEffect(.bounce, value: track.isPlaying)
                controlButton(symbol: "forward.fill") {
                    await mediaManager.sendCommand(.nextTrack)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.cardFillColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var emptyStateView: some View {
        HStack(spacing: 8) {
            Image(systemName: "play.tv.fill")
                .font(.system(size: 14))
                .foregroundStyle(palette.secondaryTextColor)
            Text("Chưa có nhạc · Mở YouTube / YouTube Music trên trình duyệt")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.secondaryTextColor)
                .lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.cardFillColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func artworkView(for track: MediaTrack) -> some View {
        Group {
            if let image = mediaManager.artworkImage {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    palette.accentColor.opacity(0.18)
                    Image(systemName: track.source == .youtubeMusic ? "music.note" : "play.rectangle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(palette.accentColor)
                }
            }
        }
        .frame(width: 34, height: 34)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func timelineProgressBar(elapsed: TimeInterval, duration: TimeInterval) -> some View {
        let ratio = duration > 0 ? min(max(elapsed / duration, 0), 1) : 0
        return GeometryReader { proxy in
            let fillWidth = max(ratio > 0 ? 4 : 0, proxy.size.width * ratio)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(palette.primaryTextColor.opacity(0.16))
                    .overlay(
                        Capsule()
                            .strokeBorder(palette.primaryTextColor.opacity(0.10), lineWidth: 0.5)
                    )

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [palette.accentColor, palette.secondaryAccent],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: fillWidth)
                    .shadow(color: palette.accentColor.opacity(0.35), radius: 2, y: 0)
            }
        }
        .frame(height: 4.5)
        .animation(.linear(duration: 0.25), value: ratio)
    }

    private func controlButton(symbol: String, action: @escaping () async -> Void) -> some View {
        Button {
            Task {
                await action()
            }
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.primaryTextColor.opacity(0.92))
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
