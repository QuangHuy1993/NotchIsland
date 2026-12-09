import SwiftUI
import UniformTypeIdentifiers

/// Drag-and-drop temporary File Shelf view with AirDrop sharing and drag-out support.
struct FileShelfView: View {
    // MARK: - Properties

    let shelfManager: FileShelfManager
    var palette: NotchThemePalette = DefaultTheme().palette
    @State private var isDropTargeted = false

    private var accentTextColor: Color {
        palette.accentColor == ChristmasTheme().palette.accentColor
            || palette.accentColor == DefaultTheme().palette.accentColor
            ? .white : .black
    }

    // MARK: - Body

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            headerRow

            if shelfManager.items.isEmpty {
                dropZonePlaceholder
            } else {
                shelfItemsList
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: handleDrop(providers:))
    }

    // MARK: - Subviews

    private var headerRow: some View {
        HStack {
            Label("File Shelf (\(shelfManager.items.count))", systemImage: "tray.and.arrow.down.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(palette.primaryTextColor)

            Spacer()

            if !shelfManager.items.isEmpty {
                Button {
                    let urls = shelfManager.items.map { shelfManager.fileURL(for: $0) }
                    _ = AirDropService.send(urls: urls)
                } label: {
                    Label("AirDrop", systemImage: "airplayaudio")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(accentTextColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(palette.accentColor, in: Capsule())
                }
                .buttonStyle(.plain)

                Button {
                    shelfManager.clearAll()
                } label: {
                    Text("Xoá hết")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(palette.secondaryTextColor)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var dropZonePlaceholder: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(
                isDropTargeted ? palette.accentColor : palette.primaryTextColor.opacity(0.22),
                style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])
            )
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isDropTargeted ? palette.accentColor.opacity(0.14) : palette.cardFillColor)
            )
            .overlay {
                VStack(spacing: 4) {
                    Image(systemName: "arrow.down.doc.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(palette.secondaryTextColor)
                    Text("Kéo thả file hoặc ảnh vào đây để giữ tạm / gửi AirDrop")
                        .font(.system(size: 10.5))
                        .foregroundStyle(palette.secondaryTextColor)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 82)
    }

    private var shelfItemsList: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(shelfManager.items) { item in
                    shelfItemCard(item)
                }
            }
        }
        .frame(height: 82)
    }

    private func shelfItemCard(_ item: ShelfItem) -> some View {
        let url = shelfManager.fileURL(for: item)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "doc.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.accentColor)
                Spacer()
                Button {
                    shelfManager.removeItem(id: item.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.secondaryTextColor)
                }
                .buttonStyle(.plain)
            }

            Text(item.originalName)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(palette.primaryTextColor)
                .lineLimit(1)

            Text(item.formattedSize)
                .font(.system(size: 9.5))
                .foregroundStyle(palette.secondaryTextColor)
        }
        .padding(8)
        .frame(width: 112, height: 74)
        .background(palette.cardFillColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onDrag {
            NSItemProvider(object: url as NSURL)
        }
    }

    // MARK: - Drop Handling

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { data, _ in
                guard let urlData = data as? Data,
                      let url = URL(dataRepresentation: urlData, relativeTo: nil)
                else { return }
                Task { @MainActor in
                    shelfManager.addFiles(urls: [url])
                }
            }
        }
        return accepted
    }
}
