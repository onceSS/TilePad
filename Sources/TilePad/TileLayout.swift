import Foundation

extension AppState {
    // MARK: 工具（自由定位）

    func isFree(_ block: Block, size: TileSize, col: Int, row: Int, excluding: Set<UUID>) -> Bool {
        for t in block.tiles where !excluding.contains(t.id) {
            if col < t.col + t.size.w && col + size.w > t.col &&
               row < t.row + t.size.h && row + size.h > t.row { return false }
        }
        return true
    }

    func nearestFree(_ block: Block, size: TileSize, col: Int, row: Int, excluding: Set<UUID>) -> (Int, Int) {
        let mc = maxCol(for: size, block: block)
        let baseCol = min(max(0, col), mc)
        if isFree(block, size: size, col: baseCol, row: row, excluding: excluding) { return (baseCol, row) }
        for radius in 1...40 {
            for dr in -radius...radius {
                for dc in -radius...radius where max(abs(dr), abs(dc)) == radius {
                    let c = baseCol + dc
                    if c >= 0 && c <= mc && isFree(block, size: size, col: c, row: row + dr, excluding: excluding) {
                        return (c, row + dr)
                    }
                }
            }
        }
        return (baseCol, block.tiles.map { $0.row + $0.size.h }.max() ?? row)
    }

    /// 消除完全空的行和列（向左上收拢，保留相对顺序）。
    func compact(_ tiles: [Tile]) -> [Tile] {
        var t = tiles
        var changed = true
        while changed {
            changed = false
            let minR = t.map { $0.row }.min() ?? 0
            let maxR = t.map { $0.row + $0.size.h }.max() ?? 0
            for r in minR..<maxR {
                let empty = t.allSatisfy { r < $0.row || r >= $0.row + $0.size.h }
                if empty {
                    for i in t.indices where t[i].row > r { t[i].row -= 1 }
                    changed = true
                    break
                }
            }
            if changed { continue }
            let minC = t.map { $0.col }.min() ?? 0
            let maxC = t.map { $0.col + $0.size.w }.max() ?? 0
            for c in minC..<maxC {
                let empty = t.allSatisfy { c < $0.col || c >= $0.col + $0.size.w }
                if empty {
                    for i in t.indices where t[i].col > c { t[i].col -= 1 }
                    changed = true
                    break
                }
            }
        }
        return t
    }

    /// 预览布局：把被拖磁贴放到 (targetCol,targetRow)，其余重叠磁贴就近让位。
    func previewLayout(_ block: Block, draggedID: UUID, targetCol: Int, targetRow: Int) -> [(Tile, Int, Int)] {
        var result: [(Tile, Int, Int)] = []
        var occupied = Set<Int>()

        func mark(_ t: Tile, _ c: Int, _ r: Int) {
            for rr in r..<(r + t.size.h) { for cc in c..<(c + t.size.w) { occupied.insert(rr * 10_000 + cc) } }
        }
        func overlaps(_ t: Tile, _ c: Int, _ r: Int) -> Bool {
            for rr in r..<(r + t.size.h) { for cc in c..<(c + t.size.w) { if occupied.contains(rr * 10_000 + cc) { return true } } }
            return false
        }
        func free(_ size: TileSize, _ c: Int, _ r: Int) -> Bool {
            for rr in r..<(r + size.h) { for cc in c..<(c + size.w) { if occupied.contains(rr * 10_000 + cc) { return false } } }
            return true
        }
        func nearestFreeCell(_ size: TileSize, _ c: Int, _ r: Int) -> (Int, Int) {
            let mc = max(0, columnWidth(for: block) - size.w)
            let baseC = min(max(0, c), mc)
            if free(size, baseC, r) { return (baseC, r) }
            for radius in 1...40 {
                for dr in -radius...radius {
                    for dc in -radius...radius where max(abs(dr), abs(dc)) == radius {
                        let cc = baseC + dc
                        if cc >= 0 && cc <= mc && free(size, cc, r + dr) { return (cc, r + dr) }
                    }
                }
            }
            return (baseC, result.map { $0.2 + $0.0.size.h }.max() ?? r)
        }

        if let dragged = block.tiles.first(where: { $0.id == draggedID }) {
            let mc = max(0, columnWidth(for: block) - dragged.size.w)
            let tc = min(max(0, targetCol), mc)
            result.append((dragged, tc, targetRow))
            mark(dragged, tc, targetRow)
        }
        for t in block.tiles where t.id != draggedID {
            var c = t.col, r = t.row
            if overlaps(t, c, r) {
                let (nc, nr) = nearestFreeCell(t.size, c, r)
                c = nc; r = nr
            }
            result.append((t, c, r))
            mark(t, c, r)
        }
        return result
    }

}
