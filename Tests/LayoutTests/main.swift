import Foundation

var failures = 0
var checks = 0
func check(_ cond: Bool, _ msg: String, line: Int = #line) {
    checks += 1
    if !cond { failures += 1; print("FAIL line \(line): \(msg)") }
}

func tile(_ name: String, _ size: TileSize, _ col: Int, _ row: Int) -> Tile {
    Tile(name: name, path: name, bundleID: "", size: size, col: col, row: row)
}
func makeBlock(_ tiles: [Tile], column: Int = 0) -> Block { Block(tiles: tiles, column: column) }
func pos(_ tiles: [Tile]) -> [String: String] {
    var d: [String: String] = [:]
    for t in tiles { d[t.name] = "\(t.col),\(t.row)" }
    return d
}
func noOverlap(_ tiles: [Tile]) -> Bool {
    for i in tiles.indices {
        for j in tiles.indices where j > i {
            let a = tiles[i], b = tiles[j]
            if a.col < b.col + b.size.w && a.col + a.size.w > b.col &&
               a.row < b.row + b.size.h && a.row + a.size.h > b.row { return false }
        }
    }
    return true
}
func expect(_ tiles: [Tile], _ expected: [String: String], _ label: String, line: Int = #line) {
    let actual = pos(tiles)
    check(actual == expected, "\(label): expected \(expected) got \(actual)", line: line)
    check(noOverlap(tiles), "\(label): tiles overlap", line: line)
    if let b = tiles.first.map({ BoardLayout.bounds($0.col >= 0 ? tiles : tiles) }) {
        check(b.minCol == 0 && b.minRow == 0, "\(label): not normalized \(b)", line: line)
    }
}

// 1. normalize
let neg = [tile("a", .medium, 0, -14), tile("b", .small, 3, -12)]
let norm = BoardLayout.normalized(neg)
check(pos(norm)["a"] == "0,0" && pos(norm)["b"] == "3,2", "normalize negative")
check(BoardLayout.bounds(norm).maxRow == 3 && BoardLayout.bounds(norm).maxCol == 4, "bounds after normalize")

// 2. resolved overlaps and gaps
let messy = [tile("a", .medium, 0, 0), tile("b", .medium, 0, 0), tile("c", .small, 0, 0)]
let res = BoardLayout.resolved(messy, width: 6)
check(noOverlap(res), "resolved no overlap")
check(res.count == 3, "resolved count")
check(res.allSatisfy { $0.col + $0.size.w <= 6 && $0.col >= 0 && $0.row >= 0 }, "resolved within width: \(pos(res))")
check(BoardLayout.bounds(res).minCol == 0 && BoardLayout.bounds(res).minRow == 0, "resolved normalized")

// 3. preview drag: row of three 2x2 tiles
let row = makeBlock([tile("A", .medium, 0, 0), tile("B", .medium, 2, 0), tile("C", .medium, 4, 0)])
expect(BoardLayout.previewDrag(row, draggedID: row.tiles[0].id, translation: .zero, width: 6),
       ["A": "0,0", "B": "2,0", "C": "4,0"], "drag A no move")
expect(BoardLayout.previewDrag(row, draggedID: row.tiles[0].id, translation: CGSize(width: 140, height: 0), width: 6),
       ["B": "0,0", "A": "2,0", "C": "4,0"], "drag A onto B (swap-like)")
expect(BoardLayout.previewDrag(row, draggedID: row.tiles[0].id, translation: CGSize(width: 280, height: 0), width: 6),
       ["B": "0,0", "C": "2,0", "A": "4,0"], "drag A to end")
expect(BoardLayout.previewDrag(row, draggedID: row.tiles[0].id, translation: CGSize(width: -70, height: 0), width: 6),
       ["A": "0,0", "B": "2,0", "C": "4,0"], "drag A above-left clamps")
expect(BoardLayout.previewDrag(row, draggedID: row.tiles[2].id, translation: CGSize(width: -280, height: 0), width: 6),
       ["C": "0,0", "B": "2,0", "A": "4,0"], "drag C to start (swap)")
expect(BoardLayout.previewDrag(row, draggedID: row.tiles[1].id, translation: CGSize(width: 0, height: 140), width: 6),
       ["A": "0,0", "C": "4,0", "B": "2,2"], "drag B down")
// dragged down: B moves to row 2, no overlap, group extends down
let down = BoardLayout.previewDrag(row, draggedID: row.tiles[1].id, translation: CGSize(width: 0, height: 140), width: 6)
check(BoardLayout.bounds(down).maxRow == 4, "group grows down rows=\(BoardLayout.bounds(down).maxRow)")

// 4. small dragged onto medium
let sm = makeBlock([tile("A", .medium, 0, 0), tile("C", .small, 0, 2), tile("D", .small, 1, 2)])
let smp = BoardLayout.previewDrag(sm, draggedID: sm.tiles[1].id, translation: CGSize(width: 0, height: -140), width: 6)
check(noOverlap(smp), "small onto medium no overlap: \(pos(smp))")
check(pos(smp)["C"] == "0,0", "small lands at ghost: \(pos(smp))")

// 5. insert from sidebar: block 0,0/2,0/4,0 ; drop centred on B's slot
let insBlock = makeBlock([tile("A", .medium, 0, 0), tile("B", .medium, 2, 0), tile("C", .medium, 4, 0)])
let newTile = tile("N", .medium, 0, 0)
let ins = BoardLayout.inserting(newTile, into: insBlock, canvasPoint: CGPoint(x: 2 * 70 + 66, y: 66), width: 6)
check(noOverlap(ins), "insert no overlap \(pos(ins))")
check(ins.first { $0.name == "N" }?.col == 2 && ins.first { $0.name == "N" }?.row == 0, "insert lands near pointer: \(pos(ins))")
// insert centred on empty bottom-left point
let emptyIns = BoardLayout.inserting(newTile, into: makeBlock([tile("A", .medium, 0, 0)]), canvasPoint: CGPoint(x: 10, y: 10), width: 6)
check(noOverlap(emptyIns), "insert at occupied corner no overlap \(pos(emptyIns))")
// insert in empty block
let e = BoardLayout.inserting(newTile, into: makeBlock([]), canvasPoint: CGPoint(x: 500, y: 300), width: 6)
check(e.count == 1 && e[0].col == 0 && e[0].row == 0, "insert into empty block at origin")

// 6. append at bottom without gap
let appBlock = makeBlock([tile("A", .medium, 0, 0), tile("B", .medium, 2, 0), tile("C", .small, 0, 2)])
let appended = BoardLayout.appending(tile("N", .medium, 0, 0), to: appBlock, width: 6)
check(pos(appended)["N"] == "0,3", "append below bottom row: \(pos(appended))")
check(noOverlap(appended), "append no overlap")
let appendedEmpty = BoardLayout.appending(tile("N", .medium, 0, 0), to: makeBlock([]), width: 6)
check(pos(appendedEmpty)["N"] == "0,0", "append into empty")
// legacy negative block: appending must not leave a gap
let legacy = makeBlock([tile("A", .medium, 0, -14), tile("B", .small, 0, -12)])
let legacyAppend = BoardLayout.appending(tile("N", .medium, 0, 0), to: legacy, width: 6)
check(pos(legacyAppend)["N"] == "0,3", "append legacy negative bottom: \(pos(legacyAppend))")

// 7. resizing: grow a tile in place pushes neighbours instead of jumping
let rzBlock = makeBlock([tile("A", .medium, 0, 0), tile("B", .medium, 2, 0), tile("C", .small, 0, 2)])
let rz = BoardLayout.resizing(rzBlock.tiles[0].id, to: .wide, in: rzBlock, width: 6)
check(noOverlap(rz), "resizing no overlap \(pos(rz))")
check(pos(rz)["A"] == "0,0", "resized tile stays: \(pos(rz))")

// 8. removing collapses leading gaps, preserves holes
let rmBlock = makeBlock([tile("A", .medium, 0, 0), tile("B", .medium, 2, 0), tile("C", .small, 0, 2), tile("D", .small, 4, 0)])
let rm = BoardLayout.removing(rmBlock.tiles[0].id, from: rmBlock)
check(noOverlap(rm), "remove no overlap")
check(BoardLayout.bounds(rm).minRow == 0 && BoardLayout.bounds(rm).minCol == 0, "remove normalizes \(pos(rm))")

// 9. fuzz: random blocks, random drags -> invariants hold
var seed: UInt64 = 0x1234567
func rnd(_ n: Int) -> Int { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Int((seed >> 33) % UInt64(max(1, n))) }
let sizes: [TileSize] = [.small, .small, .small, .medium, .medium, .wide]
var fuzzBlocks: [Block] = []
for bi in 0..<20 {
    var ts: [Tile] = []
    for i in 0..<(2 + rnd(9)) {
        let s = sizes[rnd(sizes.count)]
        ts.append(tile("b\(bi)t\(i)", s, rnd(6), rnd(6)))
    }
    let w = 4 + rnd(5)
    let resolved = BoardLayout.resolved(ts, width: w)
    fuzzBlocks.append(makeBlock(resolved))
}
for (bi, b) in fuzzBlocks.enumerated() {
    let w = 4 + (bi % 5)
    // blocks may have been resolved with a different width; only test with current width
    let clamped = BoardLayout.resolved(b.tiles, width: w)
    let base = makeBlock(clamped)
    for t in base.tiles {
        for _ in 0..<6 {
            let dx = CGFloat(rnd(13) - 6) * 35
            let dy = CGFloat(rnd(13) - 6) * 35
            let p = BoardLayout.previewDrag(base, draggedID: t.id, translation: CGSize(width: dx, height: dy), width: w)
            let label = "fuzz b\(bi) drag \(t.name) w\(w) d(\(Int(dx)),\(Int(dy)))"
            check(p.count == base.tiles.count, "\(label): count")
            check(noOverlap(p), "\(label): overlap \(pos(p))")
            check(p.allSatisfy { $0.col >= 0 && $0.col + $0.size.w <= w && $0.row >= 0 }, "\(label): out of width \(pos(p))")
            check(BoardLayout.bounds(p).minCol == 0 && BoardLayout.bounds(p).minRow == 0, "\(label): not normalized")
        }
    }
}
// fuzz insert
for (bi, b) in fuzzBlocks.enumerated() {
    let w = 4 + (bi % 5)
    let base = makeBlock(BoardLayout.resolved(b.tiles, width: w))
    for _ in 0..<10 {
        let pt = CGPoint(x: CGFloat(rnd(40)) * 10, y: CGFloat(rnd(40)) * 10)
        let nt = tile("new", sizes[rnd(sizes.count)], 0, 0)
        let p = BoardLayout.inserting(nt, into: base, canvasPoint: pt, width: w)
        check(p.count == base.tiles.count + 1, "insert count")
        check(noOverlap(p), "insert overlap")
        check(p.allSatisfy { $0.col >= 0 && $0.col + $0.size.w <= w && $0.row >= 0 }, "insert out of width")
    }
}

// 10. cross-group tile drag: target selection, live preview (placeholder) and commit
func noOverlapAll(_ blocks: [Block]) -> Bool { blocks.allSatisfy { noOverlap($0.tiles) } }
func assertBlockInvariants(_ blocks: [Block], _ label: String, line: Int = #line) {
    check(noOverlapAll(blocks), "\(label): tiles overlap", line: line)
    for b in blocks where !b.tiles.isEmpty {
        let bd = BoardLayout.bounds(b)
        check(bd.minCol == 0 && bd.minRow == 0, "\(label): block not normalized \(bd)", line: line)
        check(b.tiles.allSatisfy { $0.col >= 0 && $0.col + $0.size.w <= 6 && $0.row >= 0 }, "\(label): out of width", line: line)
    }
}
let left = makeBlock([tile("A", .medium, 0, 0), tile("B", .small, 0, 2), tile("C", .small, 1, 2)])
let right = makeBlock([tile("D", .medium, 0, 0), tile("E", .small, 2, 0)], column: 1)
let lower = makeBlock([tile("F", .medium, 0, 0), tile("G", .small, 2, 0)])
let trio = [left, right, lower]
let sourceA = left.tiles.first { $0.name == "A" }!
let pid = Tile.previewPlaceholderID
let cw = (6, 6)

// ghost centre over the right-hand group -> target is the right group
let rightGhost = CGPoint(x: 546, y: 96)
check(BoardLayout.tileDragTarget(trio, sourceBlockID: left.id, ghostCenter: rightGhost, columnWidth1: cw.0, columnWidth2: cw.1) == right.id,
      "ghost over right block targets right")
let pRight = BoardLayout.previewTileDrag(trio, tileID: sourceA.id, placeholderID: pid, from: left.id,
                                         translation: .zero, ghostCenter: rightGhost, columnWidth1: cw.0, columnWidth2: cw.1)
assertBlockInvariants(pRight, "cross preview")
check(pos(pRight[0].tiles)["A"] == "0,0", "cross preview keeps source block untouched so the gesture anchor stays: \(pos(pRight[0].tiles))")
check(pRight[1].tiles.contains { $0.id == pid }, "target group shows the landing placeholder")
check(!pRight[1].tiles.contains { $0.id == sourceA.id }, "placeholder uses a distinct id")
check(pRight[2].tiles == lower.tiles, "unrelated lower block unchanged in preview")
let cRight = BoardLayout.commitTileDrag(trio, tileID: sourceA.id, from: left.id,
                                        translation: .zero, ghostCenter: rightGhost, columnWidth1: cw.0, columnWidth2: cw.1)
assertBlockInvariants(cRight, "cross commit")
check(!cRight[0].tiles.contains { $0.id == sourceA.id }, "commit removes the tile from the source block")
check(cRight[1].tiles.contains { $0.id == sourceA.id }, "commit inserts the tile into the target block")
check(pos(cRight[1].tiles)["A"] == "0,0", "cross commit lands near the ghost: \(pos(cRight[1].tiles))")
check(cRight[1].tiles.allSatisfy { $0.id != pid }, "placeholder is not persisted")

// ghost centre over the lower group in the same column -> target is the lower group
let lowerGhost = CGPoint(x: 100, y: 300)
check(BoardLayout.tileDragTarget(trio, sourceBlockID: left.id, ghostCenter: lowerGhost, columnWidth1: cw.0, columnWidth2: cw.1) == lower.id,
      "ghost over lower block targets it")
let pLower = BoardLayout.previewTileDrag(trio, tileID: sourceA.id, placeholderID: pid, from: left.id,
                                         translation: .zero, ghostCenter: lowerGhost, columnWidth1: cw.0, columnWidth2: cw.1)
assertBlockInvariants(pLower, "lower preview")
check(pLower[2].tiles.contains { $0.id == pid }, "lower block shows the landing placeholder")
check(pLower[1].tiles == right.tiles, "other column untouched")
let cLower = BoardLayout.commitTileDrag(trio, tileID: sourceA.id, from: left.id,
                                        translation: .zero, ghostCenter: lowerGhost, columnWidth1: cw.0, columnWidth2: cw.1)
assertBlockInvariants(cLower, "lower commit")
check(!cLower[0].tiles.contains { $0.id == sourceA.id }, "lower commit removes from source")
check(cLower[2].tiles.contains { $0.id == sourceA.id }, "lower commit inserts into lower")

// ghost still over the source block -> same-block previewDrag semantics
let inSource = CGPoint(x: 74, y: 166)   // original centre (74, 96) + 70 down
check(BoardLayout.tileDragTarget(trio, sourceBlockID: left.id, ghostCenter: inSource, columnWidth1: cw.0, columnWidth2: cw.1) == left.id,
      "ghost inside source stays in source")
let pSame = BoardLayout.previewTileDrag(trio, tileID: sourceA.id, placeholderID: pid, from: left.id,
                                        translation: CGSize(width: 0, height: 70), ghostCenter: inSource,
                                        columnWidth1: cw.0, columnWidth2: cw.1)
let pSameExpected = [Block(tiles: BoardLayout.previewDrag(left, draggedID: sourceA.id, translation: CGSize(width: 0, height: 70), width: 6)), right, lower]
check(pos(pSame[0].tiles) == pos(pSameExpected[0].tiles), "same-block preview matches previewDrag: \(pos(pSame[0].tiles))")
check(pSame[1].tiles == right.tiles && pSame[2].tiles == lower.tiles, "same-block preview leaves other blocks alone")

// ghost in empty space below everything -> stays in the source group (can expand it)
let emptyGhost = CGPoint(x: 100, y: 700)
check(BoardLayout.tileDragTarget(trio, sourceBlockID: left.id, ghostCenter: emptyGhost, columnWidth1: cw.0, columnWidth2: cw.1) == left.id,
      "empty space keeps source target")

// 11. 备份配置文件：设置页配置 + 磁贴布局在同一个 JSON 里
let backupCfg = TilePadConfig(appearance: "light", tileCorner: "none", windowStyle: "rounded",
                              columnWidth1: 6, columnWidth2: 6, layout: Layout(blocks: trio))
let enc = JSONEncoder()
enc.outputFormatting = [.prettyPrinted, .sortedKeys]
let backupData = (try? enc.encode(backupCfg)) ?? Data()
check(!backupData.isEmpty, "backup config encodes")
let decodedCfg = try? JSONDecoder().decode(TilePadConfig.self, from: backupData)
check(decodedCfg == backupCfg, "backup config roundtrip")
check(decodedCfg?.layout == backupCfg.layout, "backup config keeps layout")
check(decodedCfg?.appearance == "light" && decodedCfg?.tileCorner == "none"
      && decodedCfg?.windowStyle == "rounded" && decodedCfg?.columnWidth1 == 6
      && decodedCfg?.columnWidth2 == 6, "backup config keeps settings")
check(decodedCfg?.version == 1, "backup config version")
do {
    _ = try JSONDecoder().decode(TilePadConfig.self, from: Data("{\"blocks\":[]}".utf8))
    check(false, "incomplete backup config rejected")
} catch {
    check(true, "incomplete backup config rejected")
}

print("checks: \(checks), failures: \(failures)")
exit(failures == 0 ? 0 : 1)
