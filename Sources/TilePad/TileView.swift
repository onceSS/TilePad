import SwiftUI

// MARK: - 单个磁贴
struct TileView: View {
    let tile: Tile
    let size: CGSize
    var cornerRadius: CGFloat = 6
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 4) {
            Image(nsImage: IconCache.icon(for: tile.path))
                .resizable().interpolation(.high).scaledToFit()
                .frame(maxHeight: max(24, size.height * 0.62))
            if size.height >= 64 {
                Text(tile.name).font(.system(size: min(13, max(10, size.width * 0.12))))
                    .lineLimit(2).multilineTextAlignment(.center).foregroundStyle(.primary)
            }
        }
        .padding(6).frame(width: size.width, height: size.height)
        .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor).opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(hovering ? Color.white.opacity(0.9) : Color(nsColor: .separatorColor).opacity(0.6),
                          lineWidth: hovering ? 2 : 1))
        .shadow(color: hovering ? Color.white.opacity(0.6) : Color.black.opacity(0.10),
                radius: hovering ? 9 : 2, y: 1)
        .onHover { hovering = $0 }
    }
}

