import SwiftUI

/// Live position of a tile being dragged, in root (window content) coordinates.
struct TileDragOverlay: Equatable {
    let tile: Tile
    /// Centre of the floating tile in root coordinates (origin top-left).
    let center: CGPoint
    let cornerRadius: CGFloat
}

/// Live position of a group being dragged, in root coordinates.
struct BlockDragOverlay: Equatable {
    let block: Block
    /// Top-left of the group's outer frame in root coordinates (origin top-left).
    let origin: CGPoint
    let tileCornerRadius: CGFloat
}

/// Shared between `BoardPane` (writer) and the floating ghost layer (observer). The root
/// view itself does not subscribe, so pointer movement only re-renders the ghost layer.
final class BoardDragOverlayModel: ObservableObject {
    @Published var tile: TileDragOverlay?
    @Published var block: BlockDragOverlay?
}

/// Tile / group ghosts rendered above the whole window (including the sidebar), so a
/// dragged tile or group is never clipped behind the left menu.
struct BoardDragGhosts: View {
    @ObservedObject var model: BoardDragOverlayModel

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let b = model.block {
                BlockGhostView(block: b.block, tileCornerRadius: b.tileCornerRadius)
                    .frame(width: BoardLayout.outerSize(b.block).width,
                           height: BoardLayout.outerSize(b.block).height,
                           alignment: .topLeading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(TilePalette.canvas))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(TilePalette.highlight, lineWidth: 1.5))
                    .shadow(color: Color.black.opacity(0.28), radius: 24, x: 0, y: 12)
                    .offset(x: b.origin.x, y: b.origin.y)
                    .allowsHitTesting(false)
            }
            if let t = model.tile {
                let size = BoardLayout.tileSize(t.tile.size)
                TileView(tile: t.tile, size: size, cornerRadius: t.cornerRadius)
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(1.04)
                    .shadow(color: Color.black.opacity(0.28), radius: 16, x: 0, y: 9)
                    .offset(x: t.center.x - size.width / 2, y: t.center.y - size.height / 2)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

/// Pure visual copy of a group for the floating ghost (no gestures, no hover state).
private struct BlockGhostView: View {
    let block: Block
    let tileCornerRadius: CGFloat

    var body: some View {
        let b = BoardLayout.bounds(block)
        let canvasW = max(CGFloat(b.maxCol - b.minCol) * Grid.stride - Grid.gap, Grid.cell)
        let canvasH = max(CGFloat(b.maxRow - b.minRow) * Grid.stride - Grid.gap, Grid.cell)
        VStack(alignment: .leading, spacing: 4) {
            Color.clear.frame(height: blockHeaderH)
            ZStack(alignment: .topLeading) {
                ForEach(block.tiles.sorted(by: BoardLayout.readingOrder), id: \.id) { tile in
                    let size = BoardLayout.tileSize(tile.size)
                    TileView(tile: tile, size: size, cornerRadius: tileCornerRadius)
                        .frame(width: size.width, height: size.height)
                        .offset(x: CGFloat(tile.col - b.minCol) * Grid.stride,
                                y: CGFloat(tile.row - b.minRow) * Grid.stride)
                }
            }
            .frame(width: canvasW, height: canvasH, alignment: .topLeading)
        }
        .padding(Grid.blockPadding / 2)
    }
}
