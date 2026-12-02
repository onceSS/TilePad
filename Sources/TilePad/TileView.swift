import SwiftUI

// MARK: - 单个磁贴
struct TileView: View {
    let tile: Tile
    let size: CGSize
    var cornerRadius: CGFloat = 6
    var pressed = false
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
            .fill(TilePalette.surface))
        .overlay {
            if hovering || pressed {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(TilePalette.highlight, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        .onHover { hovering = $0 }
    }
}

