import AppKit
import SwiftUI

final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var layout: Layout
    @Published var apps: [DiscoveredApp] = []
    @Published var groupedApps: [(letter: String, apps: [DiscoveredApp])] = []
    @Published var settingsVisible = false
    /// 左侧字母跳转面板是否展开。
    @Published var lettersVisible = false
    @Published var tileCorner: String = "small" {
        didSet { UserDefaults.standard.set(tileCorner, forKey: "tileCorner") }
    }
    @Published var windowStyle: String = "square" {
        didSet { UserDefaults.standard.set(windowStyle, forKey: "windowStyle") }
    }
    /// 第一列（左列）分组宽度（格），4-8，默认 6。
    @Published var columnWidth1: Int = 6 {
        didSet {
            let v = clampColumn(columnWidth1)
            if v != columnWidth1 { columnWidth1 = v; return }
            UserDefaults.standard.set(columnWidth1, forKey: "columnWidth1")
            clampAllTiles()
            persist()
        }
    }
    /// 第二列（右列）分组宽度（格），4-8，默认 6。
    @Published var columnWidth2: Int = 6 {
        didSet {
            let v = clampColumn(columnWidth2)
            if v != columnWidth2 { columnWidth2 = v; return }
            UserDefaults.standard.set(columnWidth2, forKey: "columnWidth2")
            clampAllTiles()
            persist()
        }
    }
    @Published var appearance: String = "system" {
        didSet { UserDefaults.standard.set(appearance, forKey: "appearance"); applyAppearance() }
    }

    private let store = LayoutStore()

    private func clampColumn(_ v: Int) -> Int { min(8, max(4, v)) }

    private init() {
        let hadFile = FileManager.default.fileExists(atPath: store.fileURL.path)
        layout = store.load()
        appearance = UserDefaults.standard.string(forKey: "appearance") ?? "system"
        tileCorner = UserDefaults.standard.string(forKey: "tileCorner") ?? "small"
        windowStyle = UserDefaults.standard.string(forKey: "windowStyle") ?? "square"
        columnWidth1 = clampColumn(UserDefaults.standard.integer(forKey: "columnWidth1") == 0 ? 6 : UserDefaults.standard.integer(forKey: "columnWidth1"))
        columnWidth2 = clampColumn(UserDefaults.standard.integer(forKey: "columnWidth2") == 0 ? 6 : UserDefaults.standard.integer(forKey: "columnWidth2"))
        reloadApps()
        clampAllTiles()
        if layout.blocks.isEmpty && !hadFile { generateDemo() }
    }

    /// 后台刷新应用列表；暂时不可访问的应用路径不应导致用户布局被删除。
    func refreshApps() {
        guard !scanning else { return }
        scanning = true
        DispatchQueue.global(qos: .userInitiated).async {
            let discovered = AppScanner.scan()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.applyApps(discovered)
                self.scanning = false
            }
        }
    }

    /// 磁贴圆角半径（否/小/大）。
    var tileCornerRadius: CGFloat {
        switch tileCorner {
        case "none": return 0
        case "large": return 14
        default: return 6
        }
    }

    func applyAppearance() {
        switch appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    private var scanning = false

    func reloadApps() {
        applyApps(AppScanner.scan())
    }

    private func applyApps(_ discovered: [DiscoveredApp]) {
        apps = discovered
        let sorted = apps.sorted { Pinyin.string($0.name) < Pinyin.string($1.name) }
        var dict: [String: [DiscoveredApp]] = [:]
        for a in sorted { dict[Pinyin.firstLetter(a.name), default: []].append(a) }
        let letters = dict.keys.sorted { l1, l2 in
            if l1 == "#" { return false }
            if l2 == "#" { return true }
            return l1 < l2
        }
        groupedApps = letters.map { ($0, dict[$0]!) }
    }

    // MARK: 分组宽度 / 瀑布流列

    func columnWidth(for block: Block) -> Int { block.column == 0 ? columnWidth1 : columnWidth2 }

    /// 组内磁贴最大列 = 该分组所在列的宽度。
    func maxCol(for size: TileSize, block: Block) -> Int {
        max(0, columnWidth(for: block) - size.w)
    }

    /// 某分组的近似高度（格），用于瀑布流「哪列更矮放哪列」。
    func blockHeightCells(_ block: Block) -> Int {
        let b = blockBounds(block)
        return max(1, b.maxRow - b.minRow)
    }

    /// 返回当前更矮的一列（0 左 / 1 右）。
    func shorterColumn() -> Int {
        var h0 = 0, h1 = 0
        for b in layout.blocks {
            if b.column == 0 { h0 += blockHeightCells(b) } else { h1 += blockHeightCells(b) }
        }
        return h0 <= h1 ? 0 : 1
    }

    /// 把越界磁贴夹紧到各自列宽度内。
    private func clampAllTiles() {
        for bi in layout.blocks.indices {
            let cw = columnWidth(for: layout.blocks[bi])
            for ti in layout.blocks[bi].tiles.indices {
                let t = layout.blocks[bi].tiles[ti]
                let mc = max(0, cw - t.size.w)
                layout.blocks[bi].tiles[ti].col = min(max(0, t.col), mc)
            }
            layout.blocks[bi].tiles = resolveOverlaps(layout.blocks[bi])
        }
    }

    // MARK: 分组

    func moveBlock(_ blockID: UUID, toColumn: Int) {
        guard let i = layout.blocks.firstIndex(where: { $0.id == blockID }) else { return }
        layout.blocks[i].column = min(max(0, toColumn), 1)
        clampBlockTiles(layout.blocks[i].id)
        persist()
    }

    /// 预览：把指定分组插入到目标列的第 index 个位置（用于拖拽实时预览）。
    func previewBlocksInsert(_ blockID: UUID, targetColumn: Int, targetIndex: Int) -> [Block] {
        var blocks = layout.blocks
        guard let from = blocks.firstIndex(where: { $0.id == blockID }) else { return blocks }
        var b = blocks.remove(at: from)
        b.column = min(max(0, targetColumn), 1)
        var colCount = 0
        var insertAt = blocks.count
        for (idx, blk) in blocks.enumerated() {
            if blk.column == b.column {
                if colCount == targetIndex { insertAt = idx; break }
                colCount += 1
            }
        }
        blocks.insert(b, at: insertAt)
        return blocks
    }

    /// 组间移动：把分组插入到目标列的第 index 个位置。
    func moveBlockInsert(_ blockID: UUID, toColumn: Int, index: Int) {
        layout.blocks = previewBlocksInsert(blockID, targetColumn: toColumn, targetIndex: index)
        clampBlockTiles(blockID)
        persist()
    }

    func pruneEmptyBlocks() {
        layout.blocks.removeAll { $0.tiles.isEmpty }
    }

    // MARK: 分组边界

    func blockBounds(_ block: Block) -> (minCol: Int, minRow: Int, maxCol: Int, maxRow: Int) {
        var minC = 0, minR = 0, maxC = 0, maxR = 0
        if let t = block.tiles.first {
            minC = t.col; minR = t.row; maxC = t.col + t.size.w; maxR = t.row + t.size.h
            for t in block.tiles.dropFirst() {
                minC = min(minC, t.col); minR = min(minR, t.row)
                maxC = max(maxC, t.col + t.size.w); maxR = max(maxR, t.row + t.size.h)
            }
        }
        return (min(0, minC), min(0, minR), maxC, maxR)
    }

    // MARK: 磁贴

    func pin(_ app: DiscoveredApp) {
        guard !onBoardPaths.contains(app.path) else { return }
        let column = shorterColumn()
        let block = layout.blocks.last { $0.column == column } ?? Block(column: column)
        let (col, row) = nearestFree(block, size: .medium, col: 0, row: 0, excluding: [])
        _ = drop(app, in: block.id, column: column, col: col, row: row)
    }

    @discardableResult
    func drop(_ app: DiscoveredApp, in id: UUID?, column: Int, col: Int, row: Int) -> Bool {
        let index = layout.blocks.firstIndex { $0.id == id }
        var block = index.map { layout.blocks[$0] } ?? Block(column: column)
        let tile = Tile(name: app.name, path: app.path, bundleID: app.bundleID, size: .medium,
                        col: min(max(0, col), columnWidth(for: block) - TileSize.medium.w), row: row)
        block.tiles.removeAll { $0.path == app.path }
        // Reserve the drop cell first. Move intersecting tiles downward so the canvas origin stays fixed.
        var placed = block
        placed.tiles = [tile]
        for var other in block.tiles.sorted(by: { $0.row < $1.row }) {
            while !isFree(placed, size: other.size, col: other.col, row: other.row, excluding: []) {
                other.row += 1
            }
            placed.tiles.append(other)
        }
        if let index { layout.blocks[index] = placed } else { layout.blocks.append(placed) }
        persist()
        return true
    }

    func removeTile(_ blockID: UUID, _ tileID: UUID) {
        guard let i = layout.blocks.firstIndex(where: { $0.id == blockID }) else { return }
        layout.blocks[i].tiles.removeAll { $0.id == tileID }
        layout.blocks[i].tiles = resolveOverlaps(layout.blocks[i])
        pruneEmptyBlocks()
        persist()
    }

    func setSize(_ blockID: UUID, _ tileID: UUID, _ size: TileSize) {
        guard let i = layout.blocks.firstIndex(where: { $0.id == blockID }),
              let j = layout.blocks[i].tiles.firstIndex(where: { $0.id == tileID }) else { return }
        layout.blocks[i].tiles[j].size = size
        let cw = columnWidth(for: layout.blocks[i])
        let mc = max(0, cw - size.w)
        layout.blocks[i].tiles[j].col = min(max(0, layout.blocks[i].tiles[j].col), mc)
        layout.blocks[i].tiles = resolveOverlaps(layout.blocks[i])
        persist()
    }

    func renameTile(_ blockID: UUID, _ tileID: UUID, _ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, let i = layout.blocks.firstIndex(where: { $0.id == blockID }),
              let j = layout.blocks[i].tiles.firstIndex(where: { $0.id == tileID }) else { return }
        layout.blocks[i].tiles[j].name = n
        persist()
    }

    /// 组内移动：被拖磁贴占据目标位，其它重叠磁贴就近让位。
    func moveTile(_ blockID: UUID, _ tileID: UUID, col: Int, row: Int) {
        guard let i = layout.blocks.firstIndex(where: { $0.id == blockID }) else { return }
        let resolved = previewLayout(layout.blocks[i], draggedID: tileID, targetCol: col, targetRow: row)
        var newTiles: [Tile] = []
        for (t, c, r) in resolved {
            var nt = t
            nt.col = c
            nt.row = r
            newTiles.append(nt)
        }
        layout.blocks[i].tiles = compact(newTiles)
        persist()
    }

    /// 跨组移动（可同时改变所在列）。
    func moveTileToBlock(_ tileID: UUID, from fromBlock: UUID, to toBlock: UUID) {
        guard fromBlock != toBlock,
              let fi = layout.blocks.firstIndex(where: { $0.id == fromBlock }),
              let ti = layout.blocks.firstIndex(where: { $0.id == toBlock }) else { return }
        guard let j = layout.blocks[fi].tiles.firstIndex(where: { $0.id == tileID }) else { return }
        let t = layout.blocks[fi].tiles.remove(at: j)
        let (c, r) = nearestFree(layout.blocks[ti], size: t.size, col: 0, row: 0, excluding: [])
        var nt = t
        nt.col = c; nt.row = r
        layout.blocks[ti].tiles.append(nt)
        if layout.blocks[fi].tiles.isEmpty {
            layout.blocks.remove(at: fi)
        } else {
            layout.blocks[fi].tiles = compact(layout.blocks[fi].tiles)
        }
        persist()
    }

    func launch(_ tile: Tile) { NSWorkspace.shared.open(URL(fileURLWithPath: tile.path)) }
    func launchApp(_ app: DiscoveredApp) { NSWorkspace.shared.open(URL(fileURLWithPath: app.path)) }

    var onBoardPaths: Set<String> {
        var s = Set<String>()
        for b in layout.blocks { for t in b.tiles { s.insert(t.path) } }
        return s
    }

    private func clampBlockTiles(_ blockID: UUID) {
        guard let i = layout.blocks.firstIndex(where: { $0.id == blockID }) else { return }
        let cw = columnWidth(for: layout.blocks[i])
        for ti in layout.blocks[i].tiles.indices {
            let t = layout.blocks[i].tiles[ti]
            let mc = max(0, cw - t.size.w)
            layout.blocks[i].tiles[ti].col = min(max(0, t.col), mc)
        }
        layout.blocks[i].tiles = resolveOverlaps(layout.blocks[i])
    }

    /// 尺寸或列宽变化后按原顺序放置，确保磁贴不会覆盖彼此。
    private func resolveOverlaps(_ block: Block) -> [Tile] {
        var placed = Block(column: block.column)
        for var tile in block.tiles {
            let position = nearestFree(placed, size: tile.size, col: tile.col, row: tile.row, excluding: [])
            tile.col = position.0
            tile.row = position.1
            placed.tiles.append(tile)
        }
        return placed.tiles
    }

    func generateDemo() {
        let specs: [(String, TileSize, String)] = [
            ("com.apple.Safari", .wide, "常用"), ("com.apple.mail", .medium, "常用"),
            ("com.apple.Notes", .medium, "常用"), ("com.apple.calculator", .small, "常用"),
            ("com.apple.iCal", .medium, "常用"), ("com.apple.reminders", .small, "常用"),
            ("com.apple.Photos", .wide, "常用"),
            ("com.apple.Terminal", .medium, "系统工具"), ("com.apple.ActivityMonitor", .medium, "系统工具"),
            ("com.apple.systempreferences", .medium, "系统工具"), ("com.apple.DiskUtility", .small, "系统工具"),
            ("com.apple.console", .small, "系统工具"),
            ("com.apple.Music", .wide, "媒体"), ("com.apple.Preview", .medium, "媒体"),
            ("com.apple.QuickTimePlayerX", .medium, "媒体"), ("com.apple.TextEdit", .small, "媒体"),
        ]
        var used = Set<String>()
        var blocks: [Block] = []
        var idx: [String: Int] = [:]
        func blockFor(_ n: String) -> Int {
            if let i = idx[n] { return i }
            blocks.append(Block(column: blocks.count % 2)); idx[n] = blocks.count - 1; return blocks.count - 1
        }
        for s in specs {
            guard let app = apps.first(where: { $0.bundleID == s.0 }), !used.contains(app.path) else { continue }
            used.insert(app.path)
            let bi = blockFor(s.2)
            let (c, r) = nearestFree(blocks[bi], size: s.1, col: 0, row: 0, excluding: [])
            blocks[bi].tiles.append(Tile(name: app.name, path: app.path, bundleID: app.bundleID, size: s.1, col: c, row: r))
        }
        if used.count < 10 {
            let bi = blockFor("其他")
            for app in apps where !used.contains(app.path) && used.count < 16 {
                used.insert(app.path)
                let (c, r) = nearestFree(blocks[bi], size: .medium, col: 0, row: 0, excluding: [])
                blocks[bi].tiles.append(Tile(name: app.name, path: app.path, bundleID: app.bundleID, size: .medium, col: c, row: r))
            }
        }
        layout.blocks = blocks
        persist()
    }

    func persist() { store.save(layout) }
}
