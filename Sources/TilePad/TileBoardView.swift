import SwiftUI
import UniformTypeIdentifiers

/// Live preview of an app being dragged from the sidebar over the board.
private struct BoardDropPreview: Equatable {
    /// Path of the dragged app (from `AppState.sidebarDragPath`).
    let path: String
    /// Existing block the drop would land in; `nil` means a new block at the end of `column`.
    let blockID: UUID?
    /// Stable identity for a not-yet-existing block, so the preview doesn't flicker.
    let newBlockID: UUID
    let column: Int
    /// Drop point in the target block's canvas coordinates.
    let canvasPoint: CGPoint
    /// Stable identity for the previewed tile; reused when the drop is committed.
    let tileID: UUID
}

private struct DropTarget {
    let blockID: UUID?
    let column: Int
    let canvasPoint: CGPoint
}

private struct BoardDropDelegate: DropDelegate {
    let onUpdate: (CGPoint) -> DropProposal?
    let onExit: () -> Void
    let onPerform: (CGPoint, [NSItemProvider]) -> Bool

    func validateDrop(info: DropInfo) -> Bool { true }

    func dropEntered(info: DropInfo) { _ = onUpdate(info.location) }

    func dropUpdated(info: DropInfo) -> DropProposal? { onUpdate(info.location) }

    func dropExited(info: DropInfo) { onExit() }

    func performDrop(info: DropInfo) -> Bool {
        onPerform(info.location, info.itemProviders(for: [.plainText, .utf8PlainText]))
    }
}

struct TileBoardView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject var state: AppState

    @State private var draggedID: UUID?
    @State private var dragBlockID: UUID?
    @State private var dragTranslation: CGSize = .zero
    @State private var dragGhostCenter: CGPoint = .zero
    @State private var pressedTileID: UUID?

    @State private var draggedBlockID: UUID?
    @State private var blockDragTranslation: CGSize = .zero

    @State private var dropPreview: BoardDropPreview?

    @State private var renameTileTarget: Tile?
    @State private var renameTileBlockID: UUID?
    @State private var renameTileText = ""

    var body: some View {
        let corner: CGFloat = state.windowStyle == "rounded" ? 10 : 0
        return HStack(spacing: 0) {
            AppListView().frame(width: 320)
            rightBoard.overlay {
                if state.settingsVisible {
                    ZStack {
                        Color.black.opacity(0.12).onTapGesture { state.settingsVisible = false }
                        SettingsView().shadow(radius: 8)
                    }
                }
            }
        }
        .background(TilePalette.canvas)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .frame(minWidth: 860, minHeight: 560)
        .onExitCommand { AppDelegate.shared?.hide() }
        .onChange(of: state.columnWidth1) { AppDelegate.shared?.centerWindow() }
        .onChange(of: state.columnWidth2) { AppDelegate.shared?.centerWindow() }
        .alert("重命名磁贴", isPresented: showRenameTile) {
            TextField("应用名称", text: $renameTileText)
            Button("确定") {
                if let t = renameTileTarget, let bid = renameTileBlockID { state.renameTile(bid, t.id, renameTileText) }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var showRenameTile: Binding<Bool> {
        Binding(get: { renameTileTarget != nil }, set: { if !$0 { renameTileTarget = nil } })
    }

    // MARK: 右侧

    private var rightBoard: some View {
        GeometryReader { geo in
            ScrollView {
                blockFlow(width: geo.size.width - Grid.boardPadding * 2,
                          viewport: geo.size.height - Grid.boardPadding * 2)
            }
            .overlay {
                if state.layout.blocks.isEmpty && dropPreview == nil {
                    emptyHint.allowsHitTesting(false)
                }
            }
        }
    }

    // MARK: 全局预览布局

    /// The blocks that should currently be drawn: either the persisted layout or a live
    /// preview of a tile drag, a group drag or an app being dragged in from the sidebar.
    private func previewBlocks() -> [Block] {
        if let bid = draggedBlockID {
            let (col, idx) = blockTarget(blockID: bid, translation: blockDragTranslation)
            return state.previewBlocksInsert(bid, targetColumn: col, targetIndex: idx)
        }
        if let tid = draggedID, let bid = dragBlockID {
            return state.previewTileDrag(tileID: tid, from: bid, translation: dragTranslation)
        }
        if let dp = dropPreview, let app = state.apps.first(where: { $0.path == dp.path }) {
            return state.previewInsertion(app, into: dp.blockID, newBlockID: dp.newBlockID,
                                          column: dp.column, canvasPoint: dp.canvasPoint, tileID: dp.tileID)
        }
        return state.layout.blocks
    }

    private func blockTarget(blockID: UUID, translation: CGSize) -> (column: Int, index: Int) {
        let (placements, _) = BoardLayout.placements(state.layout.blocks,
                                                     columnWidth1: state.columnWidth1,
                                                     columnWidth2: state.columnWidth2)
        guard let p = placements.first(where: { $0.block.id == blockID }) else { return (0, 0) }
        let leftMaxOuter = (CGFloat(state.columnWidth1) * Grid.stride - Grid.gap) + Grid.blockPadding
        let rightX = leftMaxOuter + Grid.blockHGap
        let cx = p.frame.midX + translation.width
        let cy = p.frame.midY + translation.height
        let column = cx < rightX ? 0 : 1
        var index = 0
        for q in placements where q.block.id != blockID && q.block.column == column {
            if q.frame.midY < cy { index += 1 }
        }
        return (column, index)
    }

    private func blockFlow(width: CGFloat, viewport: CGFloat) -> some View {
        let blocks = previewBlocks()
        let (placements, previewH) = BoardLayout.placements(blocks,
                                                            columnWidth1: state.columnWidth1,
                                                            columnWidth2: state.columnWidth2)
        let (startPlacements, _) = BoardLayout.placements(state.layout.blocks,
                                                          columnWidth1: state.columnWidth1,
                                                          columnWidth2: state.columnWidth2)
        let startPos = startPlacements.first { $0.block.id == draggedBlockID }?.frame.origin ?? .zero
        let totalH = max(previewH, viewport)

        return ZStack(alignment: .topLeading) {
            ForEach(placements, id: \.block.id) { p in
                let isDragged = p.block.id == draggedBlockID
                let origin = isDragged ? startPos : p.frame.origin
                let isDropTarget = isDropTarget(p.block.id)
                blockSection(p.block, flowOrigin: origin, isDropTarget: isDropTarget)
                    .frame(width: p.frame.width, height: p.frame.height, alignment: .topLeading)
                    .position(x: origin.x + p.frame.width / 2, y: origin.y + p.frame.height / 2)
                    .offset(isDragged ? blockDragTranslation : .zero)
                    .zIndex(isDragged ? 1 : 0)
                    .animation(isDragged || reduceMotion ? nil : .easeInOut(duration: 0.18), value: p.frame)
            }
            if let did = draggedID,
               let block = state.layout.blocks.first(where: { $0.tiles.contains(where: { $0.id == did }) }),
               let tile = block.tiles.first(where: { $0.id == did }) {
                let size = BoardLayout.tileSize(tile.size)
                TileView(tile: tile, size: size, cornerRadius: state.tileCornerRadius)
                    .frame(width: size.width, height: size.height)
                    .scaleEffect(1.04)
                    .shadow(color: Color.black.opacity(0.28), radius: 16, x: 0, y: 9)
                    .position(x: dragGhostCenter.x + dragTranslation.width,
                              y: dragGhostCenter.y + dragTranslation.height)
                    .zIndex(100)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: width, height: max(totalH, viewport), alignment: .topLeading)
        .contentShape(Rectangle())
        .onDrop(of: [.plainText, .utf8PlainText], delegate: BoardDropDelegate(
            onUpdate: { point in handleDropUpdate(at: point) },
            onExit: { if dropPreview != nil { dropPreview = nil } },
            onPerform: { point, providers in handleDropPerform(at: point, providers: providers) }
        ))
        .coordinateSpace(name: "flow")
        .padding(Grid.boardPadding)
    }

    private func isDropTarget(_ blockID: UUID) -> Bool {
        guard let dp = dropPreview else { return false }
        if let bid = dp.blockID { return bid == blockID }
        return dp.newBlockID == blockID
    }

    // MARK: 侧边栏拖入

    private func dropTarget(for point: CGPoint, blocks: [Block]) -> DropTarget {
        let cw1 = state.columnWidth1, cw2 = state.columnWidth2
        let leftMaxOuter = (CGFloat(cw1) * Grid.stride - Grid.gap) + Grid.blockPadding
        let rightX = leftMaxOuter + Grid.blockHGap
        let column = point.x >= rightX - Grid.blockHGap / 2 ? 1 : 0
        let (placements, _) = BoardLayout.placements(blocks, columnWidth1: cw1, columnWidth2: cw2)
        let candidates = placements.filter { $0.block.column == column }

        if let hit = candidates.first(where: { $0.frame.contains(point) }) {
            let origin = BoardLayout.canvasOrigin(forFlowOrigin: hit.frame.origin)
            return DropTarget(blockID: hit.block.id, column: column,
                              canvasPoint: CGPoint(x: point.x - origin.x, y: point.y - origin.y))
        }
        if let last = candidates.last, point.y > last.frame.maxY {
            // Empty space below a column: create a new group at the bottom of that column.
            return DropTarget(blockID: nil, column: column, canvasPoint: .zero)
        }
        if let nearest = candidates.min(by: { verticalDistance($0.frame, point.y) < verticalDistance($1.frame, point.y) }) {
            let origin = BoardLayout.canvasOrigin(forFlowOrigin: nearest.frame.origin)
            return DropTarget(blockID: nearest.block.id, column: column,
                              canvasPoint: CGPoint(x: point.x - origin.x, y: point.y - origin.y))
        }
        return DropTarget(blockID: nil, column: column, canvasPoint: .zero)
    }

    private func verticalDistance(_ frame: CGRect, _ y: CGFloat) -> CGFloat {
        if y < frame.minY { return frame.minY - y }
        if y > frame.maxY { return y - frame.maxY }
        return 0
    }

    private func handleDropUpdate(at point: CGPoint) -> DropProposal? {
        let path = state.sidebarDragPath
        // Only preview known sidebar apps. The app can also already be on the board, in
        // which case the drop is a no-op; and for other drag payloads (plain text from
        // elsewhere) we wait for performDrop to resolve the actual item.
        if let path, state.apps.contains(where: { $0.path == path }), !state.onBoardPaths.contains(path) {
            // fall through to preview
        } else {
            if dropPreview != nil { dropPreview = nil }
            return DropProposal(operation: .copy)
        }
        let target = dropTarget(for: point, blocks: state.layout.blocks)
        let resolvedPath = path ?? ""
        let sameDrag = dropPreview?.path == resolvedPath
        let tileID = sameDrag ? (dropPreview?.tileID ?? UUID()) : UUID()
        let newBlockID = sameDrag ? (dropPreview?.newBlockID ?? UUID()) : UUID()
        let next = BoardDropPreview(path: resolvedPath, blockID: target.blockID, newBlockID: newBlockID,
                                    column: target.column, canvasPoint: target.canvasPoint, tileID: tileID)
        if dropPreview != next {
            dropPreview = next
            TileLog.debug("drop", "hover point=(\(Int(point.x)),\(Int(point.y))) block=\(target.blockID?.uuidString.prefix(8) ?? "new") column=\(target.column) canvas=(\(Int(target.canvasPoint.x)),\(Int(target.canvasPoint.y)))")
        }
        return DropProposal(operation: .copy)
    }

    private func handleDropPerform(at point: CGPoint, providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first else {
            dropPreview = nil
            return false
        }
        let preview = dropPreview
        let fallbackTileID = UUID()
        let fallbackBlockID = UUID()
        provider.loadObject(ofClass: NSString.self) { object, _ in
            DispatchQueue.main.async {
                guard let path = object as? String,
                      let app = state.apps.first(where: { $0.path == path }) else {
                    TileLog.info("drop", "performDrop: could not resolve dropped item")
                    dropPreview = nil
                    state.sidebarDragPath = nil
                    return
                }
                let target = dropTarget(for: point, blocks: state.layout.blocks)
                let tileID = preview?.tileID ?? fallbackTileID
                let newBlockID = preview?.newBlockID ?? fallbackBlockID
                let inserted = state.commitInsertion(app, into: target.blockID, newBlockID: newBlockID,
                                                     column: target.column, canvasPoint: target.canvasPoint,
                                                     tileID: tileID)
                TileLog.info("drop", "performDrop \"\(app.name)\" at (\(Int(point.x)),\(Int(point.y))) block=\(target.blockID?.uuidString.prefix(8) ?? "new") inserted=\(inserted)")
                dropPreview = nil
                state.sidebarDragPath = nil
            }
        }
        return true
    }

    // MARK: 分组视图

    private func blockSection(_ block: Block, flowOrigin: CGPoint, isDropTarget: Bool) -> some View {
        let b = BoardLayout.bounds(block)
        let canvasW = max(CGFloat(b.maxCol - b.minCol) * Grid.stride - Grid.gap, Grid.cell)
        let canvasH = max(CGFloat(b.maxRow - b.minRow) * Grid.stride - Grid.gap, Grid.cell)
        let isBlockDragging = draggedBlockID == block.id
        let canvasFlowOrigin = BoardLayout.canvasOrigin(forFlowOrigin: flowOrigin)

        return VStack(alignment: .leading, spacing: 4) {
            blockHeader(block)
            ZStack(alignment: .topLeading) {
                ForEach(block.tiles.sorted(by: BoardLayout.readingOrder), id: \.id) { tile in
                    tileNode(tile, minCol: b.minCol, minRow: b.minRow, block: block,
                             canvasFlowOrigin: canvasFlowOrigin)
                }
            }
            .frame(width: canvasW, height: canvasH, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .padding(Grid.blockPadding / 2)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(isBlockDragging ? Color.accentColor.opacity(0.16)
                  : (isDropTarget ? TilePalette.surface.opacity(0.45) : Color.clear)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(isBlockDragging ? Color.accentColor.opacity(0.6)
                          : (isDropTarget ? Color.accentColor.opacity(0.45) : Color.clear), lineWidth: 1.5))
    }

    private func blockHeader(_ block: Block) -> some View {
        BlockGrip()
            .gesture(blockDrag(block))
            .contextMenu {
                Button("移动到另一列") { state.moveBlock(block.id, toColumn: 1 - block.column) }
            }
    }

    private func blockDrag(_ block: Block) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("flow"))
            .onChanged { v in
                if draggedBlockID == nil { draggedBlockID = block.id }
                blockDragTranslation = v.translation
            }
            .onEnded { _ in
                if draggedBlockID == block.id {
                    let (col, idx) = blockTarget(blockID: block.id, translation: blockDragTranslation)
                    state.moveBlockInsert(block.id, toColumn: col, index: idx)
                }
                draggedBlockID = nil
                blockDragTranslation = .zero
            }
    }

    private func tileNode(_ tile: Tile, minCol: Int, minRow: Int, block: Block,
                          canvasFlowOrigin: CGPoint) -> some View {
        let size = BoardLayout.tileSize(tile.size)
        let localCenter = CGPoint(x: CGFloat(tile.col - minCol) * Grid.stride + size.width / 2,
                                  y: CGFloat(tile.row - minRow) * Grid.stride + size.height / 2)
        let flowCenter = CGPoint(x: canvasFlowOrigin.x + localCenter.x, y: canvasFlowOrigin.y + localCenter.y)
        let isDragged = draggedID == tile.id
        return ZStack {
            if isDragged {
                // The dragged tile's slot in the preview: a quiet outline showing where
                // it will land, while the real tile follows the pointer as a ghost.
                RoundedRectangle(cornerRadius: state.tileCornerRadius, style: .continuous)
                    .fill(TilePalette.surface.opacity(0.55))
                    .overlay(RoundedRectangle(cornerRadius: state.tileCornerRadius, style: .continuous)
                        .strokeBorder(TilePalette.highlight, lineWidth: 2))
                    .allowsHitTesting(false)
            } else {
                TileView(tile: tile, size: size, cornerRadius: state.tileCornerRadius, pressed: pressedTileID == tile.id)
            }
        }
        .frame(width: size.width, height: size.height)
        .contextMenu { tileMenu(tile, block: block) }
        .position(localCenter)
        .animation(isDragged || reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.82), value: localCenter)
        .highPriorityGesture(tileDrag(tile, flowCenter: flowCenter, block: block))
    }

    private func hitTestBlock(at point: CGPoint, blocks: [Block]) -> UUID? {
        let (placements, _) = BoardLayout.placements(blocks,
                                                     columnWidth1: state.columnWidth1,
                                                     columnWidth2: state.columnWidth2)
        return placements.first { $0.frame.contains(point) }?.block.id
    }

    private func tileDrag(_ tile: Tile, flowCenter: CGPoint, block: Block) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("flow"))
            .onChanged { v in
                if pressedTileID == nil { pressedTileID = tile.id }
                let moved = abs(v.translation.width) > 6 || abs(v.translation.height) > 6
                if moved && draggedID == nil {
                    draggedID = tile.id
                    dragBlockID = block.id
                    dragGhostCenter = flowCenter
                }
                if draggedID == tile.id { dragTranslation = v.translation }
            }
            .onEnded { _ in
                if draggedID == tile.id {
                    pressedTileID = nil
                    let translation = dragTranslation
                    let ghostEnd = CGPoint(x: dragGhostCenter.x + translation.width,
                                           y: dragGhostCenter.y + translation.height)
                    let preview = state.previewTileDrag(tileID: tile.id, from: block.id, translation: translation)
                    let targetBlock = hitTestBlock(at: ghostEnd, blocks: preview)
                    draggedID = nil
                    dragBlockID = nil
                    dragTranslation = .zero
                    if let targetBlock, targetBlock != block.id {
                        state.moveTileToBlock(tile.id, from: block.id, to: targetBlock, ghostCenter: ghostEnd)
                    } else {
                        state.commitTileDrag(tileID: tile.id, from: block.id, translation: translation)
                    }
                } else {
                    pressedTileID = tile.id
                    AppDelegate.shared?.hide()
                    state.launch(tile)
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { pressedTileID = nil }
                }
            }
    }

    @ViewBuilder
    private func tileMenu(_ tile: Tile, block: Block) -> some View {
        Menu("更改大小") {
            ForEach(TileSize.allCases) { s in Button(s.label) { state.setSize(block.id, tile.id, s) } }
        }
        Button("重命名…") { renameTileTarget = tile; renameTileBlockID = block.id; renameTileText = tile.name }
        Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: tile.path)]) }
        Button("移除磁贴", role: .destructive) { state.removeTile(block.id, tile.id) }
    }

    private var emptyHint: some View {
        VStack(spacing: 14) {
            Image(systemName: "square.grid.3x3.fill").font(.system(size: 48)).foregroundStyle(.tertiary)
            Text("还没有磁贴").font(.title3)
            Text("从左侧拖入应用，或右键选择“固定到磁贴”").foregroundStyle(TilePalette.secondaryText)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}



private struct BlockGrip: View {
    @State private var hovered = false

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .opacity(hovered ? 1 : 0.38)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: blockHeaderH)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .accessibilityLabel("拖动磁贴分组")
    }
}
