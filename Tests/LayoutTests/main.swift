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

print("checks: \(checks), failures: \(failures)")
exit(failures == 0 ? 0 : 1)
