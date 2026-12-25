import Foundation
import CoreGraphics

struct BlockPlacement: Identifiable {
    let block: Block
    let frame: CGRect
    var id: UUID { block.id }
}

/// Pure layout rules for the tile board.
///
/// Coordinates inside a block are "canvas cells": column 0 is the block's left edge and
/// row 0 its top edge. Tiles are allowed to sit anywhere on that canvas as long as they
/// never overlap; empty cells inside the canvas are preserved (the board is a free-form
/// mosaic, not a flow layout). All committed blocks are normalised so their top-left-most
/// tile is at (0, 0).
enum BoardLayout {
    struct Bounds: Equatable {
        let minCol: Int
        let minRow: Int
        let maxCol: Int
        let maxRow: Int
    }

    // MARK: Geometry

    static func bounds(_ tiles: [Tile]) -> Bounds {
        guard let first = tiles.first else { return Bounds(minCol: 0, minRow: 0, maxCol: 0, maxRow: 0) }
        var minC = first.col, minR = first.row
        var maxC = first.col + first.size.w, maxR = first.row + first.size.h
        for t in tiles.dropFirst() {
            minC = min(minC, t.col)
            minR = min(minR, t.row)
            maxC = max(maxC, t.col + t.size.w)
            maxR = max(maxR, t.row + t.size.h)
        }
        return Bounds(minCol: minC, minRow: minR, maxCol: maxC, maxRow: maxR)
    }

    static func bounds(_ block: Block) -> Bounds { bounds(block.tiles) }

    static func tileSize(_ size: TileSize) -> CGSize {
        CGSize(width: CGFloat(size.w) * Grid.stride - Grid.gap,
               height: CGFloat(size.h) * Grid.stride - Grid.gap)
    }

    static func canvasSize(_ block: Block) -> CGSize {
        let b = bounds(block)
        return CGSize(width: max(CGFloat(b.maxCol - b.minCol) * Grid.stride - Grid.gap, Grid.cell),
                      height: max(CGFloat(b.maxRow - b.minRow) * Grid.stride - Grid.gap, Grid.cell))
    }

    static func outerSize(_ block: Block) -> CGSize {
        let s = canvasSize(block)
        return CGSize(width: s.width + Grid.blockPadding,
                      height: s.height + blockHeaderH + 4 + Grid.blockPadding)
    }

    /// Top-left of a block's tile canvas in the board's "flow" coordinate space.
    static func canvasOrigin(forFlowOrigin origin: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + Grid.blockPadding / 2,
                y: origin.y + Grid.blockPadding / 2 + blockHeaderH + 4)
    }

    /// Two-column masonry: each board column stacks its blocks top to bottom.
    /// Returns the live frames for every block plus the total flow height.
    static func placements(_ blocks: [Block], columnWidth1: Int, columnWidth2: Int) -> (placements: [BlockPlacement], height: CGFloat) {
        let leftMaxOuter = (CGFloat(columnWidth1) * Grid.stride - Grid.gap) + Grid.blockPadding
        let rightX = leftMaxOuter + Grid.blockHGap
        var h0: CGFloat = 0, h1: CGFloat = 0
        var result: [BlockPlacement] = []
        for b in blocks {
            let outer = outerSize(b)
            if b.column == 0 {
                result.append(BlockPlacement(block: b, frame: CGRect(x: 0, y: h0, width: outer.width, height: outer.height)))
                h0 += outer.height + Grid.blockVGap
            } else {
                result.append(BlockPlacement(block: b, frame: CGRect(x: rightX, y: h1, width: outer.width, height: outer.height)))
                h1 += outer.height + Grid.blockVGap
            }
        }
        let h = max(h0, h1) - (result.isEmpty ? 0 : Grid.blockVGap)
        return (result, max(h, 0))
    }

    // MARK: Tile placement primitives

    private struct Occupancy {
        private var cells = Set<Int64>()

        private static func key(row: Int, col: Int) -> Int64 { Int64(row) * 100_000 + Int64(col) }

        func overlaps(size: TileSize, col: Int, row: Int) -> Bool {
            guard size.w > 0, size.h > 0 else { return false }
            for r in row..<(row + size.h) {
                for c in col..<(col + size.w) where cells.contains(Self.key(row: r, col: c)) {
                    return true
                }
            }
            return false
        }

        mutating func mark(_ tile: Tile) {
            for r in tile.row..<(tile.row + tile.size.h) {
                for c in tile.col..<(tile.col + tile.size.w) {
                    cells.insert(Self.key(row: r, col: c))
                }
            }
        }
    }

    static func readingOrder(_ a: Tile, _ b: Tile) -> Bool {
        if a.row != b.row { return a.row < b.row }
        if a.col != b.col { return a.col < b.col }
        return a.id.uuidString < b.id.uuidString
    }

    /// First free slot scanning from `(fromCol, fromRow)` towards the right, then downwards.
    /// The scan stays inside the block's column budget and may grow downwards without limit.
    private static func firstFree(_ occ: Occupancy, size: TileSize, fromCol: Int, fromRow: Int, width: Int) -> (col: Int, row: Int) {
        let maxCol = max(0, width - size.w)
        let startCol = min(max(0, fromCol), maxCol)
        let startRow = max(0, fromRow)
        for row in startRow...(startRow + 300) {
            let firstCol = row == startRow ? startCol : 0
            if firstCol <= maxCol {
                for col in firstCol...maxCol where !occ.overlaps(size: size, col: col, row: row) {
                    return (col, row)
                }
            }
        }
        return (startCol, startRow + 300)
    }

    /// Shifts a block so its top-left-most tile is at (0, 0). This never changes how the
    /// block looks: the canvas origin is derived from the same minimum.
    static func normalized(_ tiles: [Tile]) -> [Tile] {
        guard !tiles.isEmpty else { return [] }
        let b = bounds(tiles)
        guard b.minCol != 0 || b.minRow != 0 else { return tiles }
        return tiles.map { tile in
            var t = tile
            t.col -= b.minCol
            t.row -= b.minRow
            return t
        }
    }

    /// Removes overlaps in a committed block: tiles keep their cells when possible, and
    /// overlapping tiles move to the next free cell to the right / below.
    static func resolved(_ tiles: [Tile], width: Int) -> [Tile] {
        guard !tiles.isEmpty else { return [] }
        var occ = Occupancy()
        var out: [Tile] = []
        for var t in normalized(tiles).sorted(by: readingOrder) {
            t.col = min(max(0, t.col), max(0, width - t.size.w))
            if occ.overlaps(size: t.size, col: t.col, row: t.row) {
                let p = firstFree(occ, size: t.size, fromCol: t.col, fromRow: t.row, width: width)
                t.col = p.col
                t.row = p.row
            }
            occ.mark(t)
            out.append(t)
        }
        return normalized(out)
    }

    /// Places `dragged` at its target cell, then lets any tile it lands on flow to the next
    /// free cell to the right / below. Never produces overlapping tiles.
    ///
    /// `vacated` is the dragged tile's old top-left cell (in the same coordinate system as
    /// `rest`). The first displaced tile that fits there takes it, which turns a drop onto
    /// a same-sized neighbour into a predictable swap instead of a long cascade.
    private static func reflow(rest: [Tile], dragged: Tile, width: Int,
                               vacated: (col: Int, row: Int)? = nil) -> [Tile] {
        var occ = Occupancy()
        occ.mark(dragged)
        var placed: [Tile] = [dragged]
        var usedVacated = false
        for var t in rest.sorted(by: readingOrder) {
            t.col = min(max(0, t.col), max(0, width - t.size.w))
            if occ.overlaps(size: t.size, col: t.col, row: t.row) {
                if !usedVacated, let v = vacated, v.col >= 0, v.row >= 0,
                   v.col + t.size.w <= width,
                   !occ.overlaps(size: t.size, col: v.col, row: v.row) {
                    t.col = v.col
                    t.row = v.row
                    usedVacated = true
                } else {
                    let p = firstFree(occ, size: t.size, fromCol: t.col, fromRow: t.row, width: width)
                    t.col = p.col
                    t.row = p.row
                }
            }
            occ.mark(t)
            placed.append(t)
        }
        return normalized(placed)
    }

    /// Preview of dragging a tile inside its own block.
    ///
    /// `translation` is the pointer translation since the drag began. The ghost's top-left
    /// is measured from the block's canvas origin, so the tile lands exactly where the
    /// user sees the ghost. Other tiles that are in the way move right / down; if the
    /// group needs more room it grows downwards. Tiles are normalised against the
    /// remaining tiles, so the group shrinks when the dragged tile was its top/left edge.
    static func previewDrag(_ block: Block, draggedID: UUID, translation: CGSize, width: Int) -> [Tile] {
        guard let dragged = block.tiles.first(where: { $0.id == draggedID }) else { return block.tiles }
        let restRaw = block.tiles.filter { $0.id != draggedID }
        let restMinCol = restRaw.map { $0.col }.min() ?? 0
        let restMinRow = restRaw.map { $0.row }.min() ?? 0
        let rest = normalized(restRaw)
        guard !rest.isEmpty else {
            var t = dragged
            t.col = 0
            t.row = 0
            return [t]
        }
        let ghostX = CGFloat(dragged.col) * Grid.stride + translation.width
        let ghostY = CGFloat(dragged.row) * Grid.stride + translation.height
        let targetCol = min(max(Int((ghostX / Grid.stride).rounded()), 0), max(0, width - dragged.size.w))
        let targetRow = max(0, Int((ghostY / Grid.stride).rounded()))
        var d = dragged
        d.col = targetCol
        d.row = targetRow
        // The old spot expressed in the re-based coordinate system of `rest`.
        let vacated = (col: dragged.col - restMinCol, row: dragged.row - restMinRow)
        return reflow(rest: rest, dragged: d, width: width, vacated: vacated)
    }

    /// Cell whose tile would be visually centred on `point` (canvas coordinates).
    static func targetCell(centeredAt point: CGPoint, size: TileSize, width: Int) -> (col: Int, row: Int) {
        let ts = tileSize(size)
        let c = Int(((point.x - ts.width / 2) / Grid.stride).rounded())
        let r = Int(((point.y - ts.height / 2) / Grid.stride).rounded())
        return (min(max(c, 0), max(0, width - size.w)), max(0, r))
    }

    /// Drops a new tile into a block at an explicit target cell. Existing tiles that are
    /// in the way flow right / down. An empty block always starts at (0, 0).
    static func inserting(_ tile: Tile, into block: Block, col: Int, row: Int, width: Int) -> [Tile] {
        let rest = normalized(block.tiles)
        var d = tile
        d.col = min(max(0, col), max(0, width - tile.size.w))
        d.row = max(0, row)
        guard !rest.isEmpty else {
            d.col = 0
            d.row = 0
            return [d]
        }
        return reflow(rest: rest, dragged: d, width: width)
    }

    /// Drops a new tile (from the sidebar) into a block at a canvas point, centring the
    /// tile on the pointer. Existing tiles that are in the way flow right / down.
    static func inserting(_ tile: Tile, into block: Block, canvasPoint: CGPoint, width: Int) -> [Tile] {
        let cell = targetCell(centeredAt: canvasPoint, size: tile.size, width: width)
        return inserting(tile, into: block, col: cell.col, row: cell.row, width: width)
    }

    /// Appends a tile below the current bottom-most row (used by “固定到磁贴”).
    static func appending(_ tile: Tile, to block: Block, width: Int) -> [Tile] {
        let rest = normalized(block.tiles)
        guard !rest.isEmpty else {
            var t = tile
            t.col = 0
            t.row = 0
            return [t]
        }
        let bottom = rest.map { $0.row + $0.size.h }.max() ?? 0
        var d = tile
        d.col = 0
        d.row = bottom
        return reflow(rest: rest, dragged: d, width: width)
    }

    /// Removes a tile, keeping the rest of the layout untouched apart from trimming any
    /// empty leading rows / columns.
    static func removing(_ tileID: UUID, from block: Block) -> [Tile] {
        normalized(block.tiles.filter { $0.id != tileID })
    }

    /// Grows / shrinks a tile in place; neighbours that are now in the way flow right / down.
    static func resizing(_ tileID: UUID, to size: TileSize, in block: Block, width: Int) -> [Tile] {
        guard let tile = block.tiles.first(where: { $0.id == tileID }) else { return block.tiles }
        let rest = normalized(block.tiles.filter { $0.id != tileID })
        var d = tile
        d.size = size
        d.col = min(max(0, d.col), max(0, width - size.w))
        d.row = max(0, d.row)
        guard !rest.isEmpty else {
            d.col = 0
            d.row = 0
            return [d]
        }
        return reflow(rest: rest, dragged: d, width: width)
    }

    // MARK: Dragging a tile between groups

    /// Which block would receive the dragged tile? The source block keeps the tile unless
    /// the ghost's centre is over another block (hit-tested against the persisted layout,
    /// so the target doesn't flicker while the preview pushes groups around).
    static func tileDragTarget(_ blocks: [Block], sourceBlockID: UUID, ghostCenter: CGPoint,
                               columnWidth1: Int, columnWidth2: Int) -> UUID {
        let (places, _) = placements(blocks, columnWidth1: columnWidth1, columnWidth2: columnWidth2)
        if let hit = places.first(where: { $0.block.id != sourceBlockID && $0.frame.contains(ghostCenter) }) {
            return hit.block.id
        }
        return sourceBlockID
    }

    /// Full live preview for a tile drag, including cross-group moves.
    ///
    /// - Same block: the tile snaps to the ghost's top-left and other tiles make room
    ///   (swap-first, then push right/down; the block grows downwards as needed).
    /// - Other block: the source block is left untouched (the dragged tile's view must
    ///   keep its identity so the active drag gesture survives — it is rendered as an
    ///   invisible anchor by the board). The tile's landing slot is inserted into the
    ///   target block as a placeholder (`Tile.previewPlaceholderID` at the ghost's
    ///   top-left cell), pushing that group's tiles right/down. Every group is
    ///   re-placed from the result, so groups below follow immediately.
    ///
    /// Deterministic: `commitTileDrag` performs the final move with the final ghost centre.
    static func previewTileDrag(_ blocks: [Block], tileID: UUID, placeholderID: UUID,
                                from sourceBlockID: UUID, translation: CGSize, ghostCenter: CGPoint,
                                columnWidth1: Int, columnWidth2: Int) -> [Block] {
        guard let si = blocks.firstIndex(where: { $0.id == sourceBlockID }),
              let tile = blocks[si].tiles.first(where: { $0.id == tileID }) else { return blocks }
        let targetID = tileDragTarget(blocks, sourceBlockID: sourceBlockID, ghostCenter: ghostCenter,
                                      columnWidth1: columnWidth1, columnWidth2: columnWidth2)
        if targetID == sourceBlockID {
            var out = blocks
            let width = out[si].column == 0 ? columnWidth1 : columnWidth2
            out[si].tiles = previewDrag(out[si], draggedID: tileID, translation: translation, width: width)
            return out
        }

        // Cross-group: keep the source block exactly as-is (the dragged tile stays in
        // its ForEach so the gesture keeps running), and insert a placeholder into the
        // target block at the ghost's top-left cell.
        guard let ti = blocks.firstIndex(where: { $0.id == targetID }) else { return blocks }
        let size = tileSize(tile.size)
        let ghostTop = CGPoint(x: ghostCenter.x - size.width / 2, y: ghostCenter.y - size.height / 2)
        let targetWidth = blocks[ti].column == 0 ? columnWidth1 : columnWidth2
        let placeholder = Tile(id: placeholderID, name: tile.name, path: tile.path,
                               bundleID: tile.bundleID, size: tile.size)
        // Target block's frame in the persisted layout (source is unchanged in preview).
        let (places, _) = placements(blocks, columnWidth1: columnWidth1, columnWidth2: columnWidth2)
        guard let targetPlacement = places.first(where: { $0.block.id == targetID }) else { return blocks }
        let origin = canvasOrigin(forFlowOrigin: targetPlacement.frame.origin)
        let relCol = Int(((ghostTop.x - origin.x) / Grid.stride).rounded())
        let relRow = Int(((ghostTop.y - origin.y) / Grid.stride).rounded())
        var out = blocks
        out[ti].tiles = inserting(placeholder, into: out[ti], col: relCol, row: relRow, width: targetWidth)
        return out
    }

    /// Final move for a tile drag. Same-block: identical to the preview. Cross-group:
    /// the tile actually leaves the source block (which shrinks / reflows) and is inserted
    /// into the target block at the cell nearest the ghost's top-left.
    static func commitTileDrag(_ blocks: [Block], tileID: UUID, from sourceBlockID: UUID,
                               translation: CGSize, ghostCenter: CGPoint,
                               columnWidth1: Int, columnWidth2: Int) -> [Block] {
        guard let si = blocks.firstIndex(where: { $0.id == sourceBlockID }),
              let tile = blocks[si].tiles.first(where: { $0.id == tileID }) else { return blocks }
        let targetID = tileDragTarget(blocks, sourceBlockID: sourceBlockID, ghostCenter: ghostCenter,
                                      columnWidth1: columnWidth1, columnWidth2: columnWidth2)
        if targetID == sourceBlockID {
            var out = blocks
            let width = out[si].column == 0 ? columnWidth1 : columnWidth2
            out[si].tiles = previewDrag(out[si], draggedID: tileID, translation: translation, width: width)
            return out
        }

        var out = blocks
        let remainder = removing(tileID, from: out[si])
        if remainder.isEmpty {
            out.remove(at: si)
        } else {
            out[si].tiles = remainder
        }
        guard let ti = out.firstIndex(where: { $0.id == targetID }) else { return out }
        let size = tileSize(tile.size)
        let ghostTop = CGPoint(x: ghostCenter.x - size.width / 2, y: ghostCenter.y - size.height / 2)
        // Use the post-removal placements so the tile lands near the ghost even if the
        // source block above the target became shorter.
        let (places, _) = placements(out, columnWidth1: columnWidth1, columnWidth2: columnWidth2)
        guard let targetPlacement = places.first(where: { $0.block.id == targetID }) else { return out }
        let origin = canvasOrigin(forFlowOrigin: targetPlacement.frame.origin)
        let relCol = Int(((ghostTop.x - origin.x) / Grid.stride).rounded())
        let relRow = Int(((ghostTop.y - origin.y) / Grid.stride).rounded())
        let targetWidth = out[ti].column == 0 ? columnWidth1 : columnWidth2
        out[ti].tiles = inserting(tile, into: out[ti], col: relCol, row: relRow, width: targetWidth)
        return out
    }

}
