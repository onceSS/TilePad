import AppKit
import SwiftUI

final class AppState: ObservableObject {
    static let shared = AppState()

    /// Apps installed within this many days are listed in the "最近添加" section.
    static let recentDays = 7

    @Published var layout: Layout
    /// Origin of the board's "flow" coordinate space in root (window content) coordinates.
    /// Updated by the board as it scrolls/resizes; converts pointer positions between the
    /// root space (sidebar gestures, ghost overlay) and the board's content space.
    var boardFlowOriginInRoot = CGPoint(x: 320 + Grid.boardPadding, y: Grid.boardPadding)
    @Published var apps: [DiscoveredApp] = []
    @Published var groupedApps: [(letter: String, apps: [DiscoveredApp])] = []
    /// Newly installed apps, newest first (shown at the top of the sidebar).
    @Published var recentApps: [DiscoveredApp] = []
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

    /// Set while an app row is being dragged from the sidebar (used by the board for a
    /// live drop preview). Not published: only the drop delegate reads it.
    var sidebarDragPath: String?

    let store = LayoutStore()

    private func clampColumn(_ v: Int) -> Int { min(8, max(4, v)) }

    private init() {
        let hadFile = FileManager.default.fileExists(atPath: store.fileURL.path)
        layout = store.load()
        appearance = UserDefaults.standard.string(forKey: "appearance") ?? "system"
        tileCorner = UserDefaults.standard.string(forKey: "tileCorner") ?? "small"
        windowStyle = UserDefaults.standard.string(forKey: "windowStyle") ?? "square"
        columnWidth1 = clampColumn(UserDefaults.standard.integer(forKey: "columnWidth1") == 0 ? 6 : UserDefaults.standard.integer(forKey: "columnWidth1"))
        columnWidth2 = clampColumn(UserDefaults.standard.integer(forKey: "columnWidth2") == 0 ? 6 : UserDefaults.standard.integer(forKey: "columnWidth2"))
        clampAllTiles()
        if layout.blocks.isEmpty && !hadFile { pendingDemo = true }
        bootstrapApps()
    }

    // MARK: 应用扫描 / 最近添加

    private var scanning = false
    private var pendingDemo = false

    /// Load the cached app list for an instant first paint, then refresh in the background.
    private func bootstrapApps() {
        if let cached = store.loadCachedApps(), !cached.isEmpty {
            applyApps(cached, source: "cache")
        }
        refreshApps()
    }

    /// 后台刷新应用列表；暂时不可访问的应用路径不应导致用户布局被删除。
    func refreshApps() {
        guard !scanning else { return }
        scanning = true
        let t0 = CFAbsoluteTimeGetCurrent()
        DispatchQueue.global(qos: .userInitiated).async {
            let discovered = AppScanner.scan()
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.scanning = false
                let ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000
                TileLog.info("scan", String(format: "scan done count=%d in %.0fms", discovered.count, ms))
                self.applyApps(discovered, source: "scan")
                DispatchQueue.global(qos: .utility).async { [store = self.store] in
                    store.saveCachedApps(discovered)
                }
            }
        }
    }

    private func sameAppContent(_ other: [DiscoveredApp]) -> Bool {
        guard other.count == apps.count else { return false }
        for (a, b) in zip(apps, other) {
            if a.id != b.id || a.name != b.name || a.path != b.path || a.bundleID != b.bundleID { return false }
        }
        return true
    }

    private func applyApps(_ discovered: [DiscoveredApp], source: String) {
        let changed = !sameAppContent(discovered)
        if changed {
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
            recomputeRecent()
            TileLog.info("scan", "apps updated source=\(source) count=\(apps.count) groups=\(groupedApps.count) recent=\(recentApps.count)")
        } else {
            TileLog.debug("scan", "apps unchanged source=\(source) count=\(discovered.count)")
        }
        if pendingDemo, !apps.isEmpty {
            pendingDemo = false
            if layout.blocks.isEmpty { generateDemo() }
        }
    }

    private func recomputeRecent() {
        let cutoff = Date().addingTimeInterval(-Double(Self.recentDays) * 24 * 3600)
        recentApps = apps
            .filter { $0.installedAt >= cutoff }
            .sorted { $0.installedAt > $1.installedAt }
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

    // MARK: 分组宽度 / 瀑布流列

    func columnWidth(for block: Block) -> Int { block.column == 0 ? columnWidth1 : columnWidth2 }

    /// 某分组的近似高度（格），用于瀑布流「哪列更矮放哪列」。
    func blockHeightCells(_ block: Block) -> Int {
        let b = BoardLayout.bounds(block)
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

    /// 把越界 / 重叠的磁贴重新整理到各自列宽内。
    private func clampAllTiles() {
        for bi in layout.blocks.indices {
            layout.blocks[bi].tiles = BoardLayout.resolved(layout.blocks[bi].tiles,
                                                         width: columnWidth(for: layout.blocks[bi]))
        }
    }

    // MARK: 分组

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

    // MARK: 磁贴

    /// “固定到磁贴”：附加到更矮一列最后一个分组的**最下面一行**，不留下空白。
    func pin(_ app: DiscoveredApp) {
        guard !onBoardPaths.contains(app.path) else { return }
        let column = shorterColumn()
        if !layout.blocks.contains(where: { $0.column == column }) {
            layout.blocks.append(Block(column: column))
        }
        guard let i = layout.blocks.lastIndex(where: { $0.column == column }) else { return }
        let before = BoardLayout.bounds(layout.blocks[i])
        let tile = Tile(name: app.name, path: app.path, bundleID: app.bundleID, size: .medium, col: 0, row: 0)
        layout.blocks[i].tiles = BoardLayout.appending(tile, to: layout.blocks[i], width: columnWidth(for: layout.blocks[i]))
        let after = BoardLayout.bounds(layout.blocks[i])
        TileLog.info("layout", "pin \"\(app.name)\" -> column=\(column) block=\(layout.blocks[i].id.uuidString.prefix(8)) bottom=\(before.maxRow) -> new tile row=\(after.maxRow - 2) cols=\(after.minCol)...\(after.maxCol)")
        persist()
    }

    func removeTile(_ blockID: UUID, _ tileID: UUID) {
        guard let i = layout.blocks.firstIndex(where: { $0.id == blockID }) else { return }
        layout.blocks[i].tiles = BoardLayout.removing(tileID, from: layout.blocks[i])
        pruneEmptyBlocks()
        persist()
    }

    func setSize(_ blockID: UUID, _ tileID: UUID, _ size: TileSize) {
        guard let i = layout.blocks.firstIndex(where: { $0.id == blockID }) else { return }
        layout.blocks[i].tiles = BoardLayout.resizing(tileID, to: size, in: layout.blocks[i],
                                                      width: columnWidth(for: layout.blocks[i]))
        persist()
    }

    func renameTile(_ blockID: UUID, _ tileID: UUID, _ name: String) {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, let i = layout.blocks.firstIndex(where: { $0.id == blockID }),
              let j = layout.blocks[i].tiles.firstIndex(where: { $0.id == tileID }) else { return }
        layout.blocks[i].tiles[j].name = n
        persist()
    }

    // MARK: 拖拽预览 / 提交

    /// 拖动预览（含跨组）：返回带预览位置的完整 blocks（不修改已持久化的 layout）。
    /// 同一分组内 → previewDrag；落在其它分组上 → 从源分组取出并插入目标分组。
    func previewTileDrag(tileID: UUID, from blockID: UUID, translation: CGSize, ghostCenter: CGPoint) -> [Block] {
        BoardLayout.previewTileDrag(layout.blocks, tileID: tileID, placeholderID: Tile.previewPlaceholderID,
                                    from: blockID, translation: translation, ghostCenter: ghostCenter,
                                    columnWidth1: columnWidth1, columnWidth2: columnWidth2)
    }

    /// 目标分组（与 previewTileDrag 的判定完全一致）。
    func tileDragTarget(ghostCenter: CGPoint, sourceBlockID: UUID) -> UUID {
        BoardLayout.tileDragTarget(layout.blocks, sourceBlockID: sourceBlockID, ghostCenter: ghostCenter,
                                   columnWidth1: columnWidth1, columnWidth2: columnWidth2)
    }

    /// 提交拖动：与预览使用完全相同的计算，落点不会跳动（组内 / 跨组统一）。
    func commitTileDrag(tileID: UUID, from blockID: UUID, translation: CGSize, ghostCenter: CGPoint) {
        guard let beforeBlock = layout.blocks.first(where: { $0.id == blockID }),
              let before = beforeBlock.tiles.first(where: { $0.id == tileID }) else { return }
        let target = tileDragTarget(ghostCenter: ghostCenter, sourceBlockID: blockID)
        let blocks = BoardLayout.commitTileDrag(layout.blocks, tileID: tileID, from: blockID,
                                                translation: translation, ghostCenter: ghostCenter,
                                                columnWidth1: columnWidth1, columnWidth2: columnWidth2)
        guard blocks != layout.blocks else { return }
        layout.blocks = blocks
        let afterBlock = layout.blocks.first { $0.tiles.contains { $0.id == tileID } }
        let after = afterBlock?.tiles.first { $0.id == tileID }
        TileLog.info("drag", "tile \"\(before.name)\" (\(before.col),\(before.row)) -> block \(afterBlock?.id.uuidString.prefix(8) ?? "?") (\(after?.col ?? -1),\(after?.row ?? -1)); target=\(target.uuidString.prefix(8))")
        persist()
    }

    // MARK: 侧边栏拖入

    /// 把 root 坐标（窗口内容左上角为原点）换算成落点；不在磁贴区域内返回 nil。
    func sidebarDropTarget(rootLocation: CGPoint) -> SidebarDropTarget? {
        guard rootLocation.x >= 320 else { return nil }
        if let win = NSApp.keyWindow ?? NSApp.mainWindow ?? NSApp.windows.first(where: { $0.isVisible }),
           let size = win.contentView?.bounds.size {
            guard rootLocation.x <= size.width, rootLocation.y >= 0, rootLocation.y <= size.height else { return nil }
        }
        let origin = boardFlowOriginInRoot
        let point = CGPoint(x: rootLocation.x - origin.x,
                            y: rootLocation.y - origin.y)
        return sidebarDropTarget(flowPoint: point)
    }

    private func sidebarDropTarget(flowPoint point: CGPoint) -> SidebarDropTarget {
        let cw1 = columnWidth1, cw2 = columnWidth2
        let leftMaxOuter = (CGFloat(cw1) * Grid.stride - Grid.gap) + Grid.blockPadding
        let rightX = leftMaxOuter + Grid.blockHGap
        let column = point.x >= rightX - Grid.blockHGap / 2 ? 1 : 0
        let (placements, _) = BoardLayout.placements(layout.blocks, columnWidth1: cw1, columnWidth2: cw2)
        let candidates = placements.filter { $0.block.column == column }

        if let hit = candidates.first(where: { $0.frame.contains(point) }) {
            let origin = BoardLayout.canvasOrigin(forFlowOrigin: hit.frame.origin)
            return SidebarDropTarget(blockID: hit.block.id, column: column,
                                     canvasPoint: CGPoint(x: point.x - origin.x, y: point.y - origin.y))
        }
        if let last = candidates.last, point.y > last.frame.maxY {
            // Empty space below a column: create a new group at the bottom of that column.
            return SidebarDropTarget(blockID: nil, column: column, canvasPoint: .zero)
        }
        if let nearest = candidates.min(by: { verticalDistance($0.frame, point.y) < verticalDistance($1.frame, point.y) }) {
            let origin = BoardLayout.canvasOrigin(forFlowOrigin: nearest.frame.origin)
            return SidebarDropTarget(blockID: nearest.block.id, column: column,
                                     canvasPoint: CGPoint(x: point.x - origin.x, y: point.y - origin.y))
        }
        return SidebarDropTarget(blockID: nil, column: column, canvasPoint: .zero)
    }

    private func verticalDistance(_ frame: CGRect, _ y: CGFloat) -> CGFloat {
        if y < frame.minY { return frame.minY - y }
        if y > frame.maxY { return y - frame.maxY }
        return 0
    }

    /// 提交侧边栏拖入（由侧栏行手势在 onEnded 调用）。
    func commitSidebarDrag(_ drag: SidebarDrag) {
        guard let target = sidebarDropTarget(rootLocation: drag.location) else {
            TileLog.info("drop", "sidebar drag of \"\(drag.app.name)\" cancelled outside board")
            return
        }
        guard !onBoardPaths.contains(drag.app.path) else {
            TileLog.info("drop", "sidebar drag of \"\(drag.app.name)\" ignored: already on board")
            return
        }
        _ = commitInsertion(drag.app, into: target.blockID, newBlockID: drag.newBlockID,
                            column: target.column, canvasPoint: target.canvasPoint, tileID: drag.tileID)
    }

    /// 侧边栏拖入：实时预览。`blockID == nil` 表示在目标列末尾新建一个分组。
    ///
    /// `placeholder == true` draws the landing slot as an outline only (the floating tile
    /// ghost is the only real tile under the pointer while dragging). Commit passes
    /// `placeholder == false` so the persisted tile gets its real `tileID`.
    func previewInsertion(_ app: DiscoveredApp, into blockID: UUID?, newBlockID: UUID, column: Int,
                          canvasPoint: CGPoint, tileID: UUID, placeholder: Bool = false) -> [Block] {
        guard !onBoardPaths.contains(app.path) else { return layout.blocks }
        var blocks = layout.blocks
        let tile = Tile(id: placeholder ? Tile.previewPlaceholderID : tileID,
                        name: app.name, path: app.path, bundleID: app.bundleID,
                        size: .medium, col: 0, row: 0)
        if let bid = blockID, let i = blocks.firstIndex(where: { $0.id == bid }) {
            blocks[i].tiles = BoardLayout.inserting(tile, into: blocks[i], canvasPoint: canvasPoint,
                                                    width: columnWidth(for: blocks[i]))
        } else {
            var b = Block(id: newBlockID, column: min(max(0, column), 1))
            b.tiles = [tile]
            let insertAt = blocks.lastIndex(where: { $0.column == b.column }).map { $0 + 1 } ?? blocks.count
            blocks.insert(b, at: insertAt)
        }
        return blocks
    }

    /// 提交侧边栏拖入。返回是否实际插入了磁贴。
    @discardableResult
    func commitInsertion(_ app: DiscoveredApp, into blockID: UUID?, newBlockID: UUID, column: Int,
                         canvasPoint: CGPoint, tileID: UUID) -> Bool {
        guard !onBoardPaths.contains(app.path) else { return false }
        let blocks = previewInsertion(app, into: blockID, newBlockID: newBlockID, column: column,
                                      canvasPoint: canvasPoint, tileID: tileID)
        guard blocks != layout.blocks else { return false }
        layout.blocks = blocks
        TileLog.info("drop", "sidebar app dropped \"\(app.name)\" block=\(blockID?.uuidString.prefix(8) ?? "new") column=\(column) canvasPoint=(\(Int(canvasPoint.x)),\(Int(canvasPoint.y)))")
        persist()
        return true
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
        layout.blocks[i].tiles = BoardLayout.resolved(layout.blocks[i].tiles,
                                                      width: columnWidth(for: layout.blocks[i]))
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
            blocks[bi].tiles.append(Tile(name: app.name, path: app.path, bundleID: app.bundleID, size: s.1))
        }
        if used.count < 10 {
            let bi = blockFor("其他")
            for app in apps where !used.contains(app.path) && used.count < 16 {
                used.insert(app.path)
                blocks[bi].tiles.append(Tile(name: app.name, path: app.path, bundleID: app.bundleID, size: .medium))
            }
        }
        for bi in blocks.indices {
            blocks[bi].tiles = BoardLayout.resolved(blocks[bi].tiles, width: columnWidth(for: blocks[bi]))
        }
        layout.blocks = blocks
        persist()
    }

    // MARK: 备份 / 恢复

    /// 把「设置页的全部配置 + 当前磁贴布局」写入指定目录里的一个 JSON 文件。
    func backup(to directory: URL) throws -> URL {
        let config = TilePadConfig(appearance: appearance, tileCorner: tileCorner,
                                   windowStyle: windowStyle, columnWidth1: columnWidth1,
                                   columnWidth2: columnWidth2, layout: layout)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let url = directory.appendingPathComponent("TilePad-备份-\(formatter.string(from: Date())).json")
        try data.write(to: url, options: .atomic)
        TileLog.info("backup", "saved config to \(url.path) (\(data.count) bytes)")
        return url
    }

    /// 从同一个备份文件恢复设置页配置与磁贴布局。
    @discardableResult
    func restore(from url: URL) throws -> Bool {
        let data = try Data(contentsOf: url)
        let config: TilePadConfig
        do {
            config = try JSONDecoder().decode(TilePadConfig.self, from: data)
        } catch {
            throw TilePadBackupError.invalidFile
        }
        guard config.version == 1 else { throw TilePadBackupError.unsupportedVersion }
        let newAppearance = ["system", "light", "dark"].contains(config.appearance) ? config.appearance : "system"
        let newCorner = ["none", "small", "large"].contains(config.tileCorner) ? config.tileCorner : "small"
        let newStyle = ["rounded", "square"].contains(config.windowStyle) ? config.windowStyle : "square"
        let cw1 = clampColumn(config.columnWidth1)
        let cw2 = clampColumn(config.columnWidth2)
        var blocks: [Block] = []
        for b in config.layout.blocks {
            let column = min(max(0, b.column), 1)
            let tiles = BoardLayout.resolved(b.tiles, width: column == 0 ? cw1 : cw2)
            guard !tiles.isEmpty else { continue }
            blocks.append(Block(id: b.id, tiles: tiles, column: column))
        }
        // 先应用设置（列宽会 clamp 旧布局），再换上新布局并落盘。
        appearance = newAppearance
        tileCorner = newCorner
        windowStyle = newStyle
        columnWidth1 = cw1
        columnWidth2 = cw2
        layout = Layout(blocks: blocks)
        persist()
        AppDelegate.shared?.applyWindowStyle()
        AppDelegate.shared?.centerWindow()
        TileLog.info("backup", "restored from \(url.lastPathComponent): blocks=\(blocks.count) tiles=\(blocks.reduce(0) { $0 + $1.tiles.count }) appearance=\(appearance) corner=\(tileCorner) style=\(windowStyle) widths=\(columnWidth1)/\(columnWidth2)")
        return true
    }

    func persist() { store.save(layout) }
}
