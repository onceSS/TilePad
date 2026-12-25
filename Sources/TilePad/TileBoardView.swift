import SwiftUI

/// Root of the main window: sidebar + tile board.
///
/// The sidebar drag model is deliberately held with `@State` (not `@StateObject`) so the
/// root does not subscribe to it: pointer movement only invalidates `BoardPane` and the
/// floating `SidebarDragGhost`, never the eager sidebar list.
struct TileBoardView: View {
    @EnvironmentObject var state: AppState
    @State private var sidebarDrag = SidebarDragModel()

    var body: some View {
        let corner: CGFloat = state.windowStyle == "rounded" ? 10 : 0
        HStack(spacing: 0) {
            AppListView(sidebarDrag: sidebarDrag).frame(width: 320)
            BoardPane(sidebarDrag: sidebarDrag)
        }
        .overlay(alignment: .topLeading) {
            SidebarDragGhost(model: sidebarDrag)
        }
        .coordinateSpace(name: "root")
        .background(TilePalette.canvas)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .frame(minWidth: 860, minHeight: 560)
        .onExitCommand { AppDelegate.shared?.hide() }
        .onChange(of: state.columnWidth1) { AppDelegate.shared?.centerWindow() }
        .onChange(of: state.columnWidth2) { AppDelegate.shared?.centerWindow() }
    }
}

/// The right-hand tile board. Observes the sidebar drag to show a live insertion preview.
struct BoardPane: View {
    @ObservedObject var sidebarDrag: SidebarDragModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject var state: AppState

    @State private var draggedID: UUID?
    @State private var dragBlockID: UUID?
    @State private var dragTranslation: CGSize = .zero
    @State private var dragGhostCenter: CGPoint = .zero
    @State private var pressedTileID: UUID?

    @State private var draggedBlockID: UUID?
    @State private var blockDragTranslation: CGSize = .zero

    @State private var renameTileTarget: Tile?
    @State private var renameTileBlockID: UUID?
    @State private var renameTileText = ""

    var body: some View {
        rightBoard
            .overlay {
                if state.settingsVisible {
                    ZStack {
                        Color.black.opacity(0.12).onTapGesture { state.settingsVisible = false }
                        SettingsView().shadow(radius: 8)
                    }
                }
            }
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
                if state.layout.blocks.isEmpty && sidebarDrag.drag == nil {
                    emptyHint.allowsHitTesting(false)
                }
            }
        }
    }

    // MARK: 全局预览布局

    /// The blocks that should currently be drawn: either the persisted layout or a live
    /// preview of a tile drag (within or across groups), a group drag, or an app being
    /// dragged in from the sidebar.
    /// Sidebar drag target, or nil when the pointer is outside the board or the app is
    /// already pinned (dragging a pinned app from the sidebar is a no-op).
    private func sidebarTarget() -> SidebarDropTarget? {
        guard let drag = sidebarDrag.drag, !state.onBoardPaths.contains(drag.app.path) else { return nil }
        return state.sidebarDropTarget(rootLocation: drag.location)
    }

    private func previewBlocks() -> [Block] {
        if let drag = sidebarDrag.drag, let target = sidebarTarget() {
            return state.previewInsertion(drag.app, into: target.blockID, newBlockID: drag.newBlockID,
                                          column: target.column, canvasPoint: target.canvasPoint, tileID: drag.tileID)
        }
        if let bid = draggedBlockID {
            let (col, idx) = blockTarget(blockID: bid, translation: blockDragTranslation)
            return state.previewBlocksInsert(bid, targetColumn: col, targetIndex: idx)
        }
        if let tid = draggedID, let bid = dragBlockID {
            let ghostCenter = CGPoint(x: dragGhostCenter.x + dragTranslation.width,
                                      y: dragGhostCenter.y + dragTranslation.height)
            return state.previewTileDrag(tileID: tid, from: bid, translation: dragTranslation, ghostCenter: ghostCenter)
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

        // Which group is highlighted as the drop destination, and is a tile being dragged
        // over a *different* group (so its old slot in the source block stays invisible)?
        var highlightedBlockID: UUID?
        var tileCrossTargetID: UUID?
        if let drag = sidebarDrag.drag, let target = sidebarTarget() {
            highlightedBlockID = target.blockID ?? drag.newBlockID
        } else if let tid = draggedID, let bid = dragBlockID, draggedTile(tid) != nil {
            let ghostCenter = CGPoint(x: dragGhostCenter.x + dragTranslation.width,
                                      y: dragGhostCenter.y + dragTranslation.height)
            let target = state.tileDragTarget(ghostCenter: ghostCenter, sourceBlockID: bid)
            if target != bid {
                highlightedBlockID = target
                tileCrossTargetID = target
            }
        }
        let isCrossBlockDrag = tileCrossTargetID != nil

        return ZStack(alignment: .topLeading) {
            ForEach(placements, id: \.block.id) { p in
                let isDragged = p.block.id == draggedBlockID
                let origin = isDragged ? startPos : p.frame.origin
                blockSection(p.block, flowOrigin: origin, isDropTarget: p.block.id == highlightedBlockID,
                             isCrossBlockDrag: isCrossBlockDrag)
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
        .coordinateSpace(name: "flow")
        .padding(Grid.boardPadding)
    }

    private func draggedTile(_ id: UUID) -> Tile? {
        for b in state.layout.blocks {
            if let t = b.tiles.first(where: { $0.id == id }) { return t }
        }
        return nil
    }

    // MARK: 分组视图

    private func blockSection(_ block: Block, flowOrigin: CGPoint, isDropTarget: Bool,
                              isCrossBlockDrag: Bool) -> some View {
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
                             canvasFlowOrigin: canvasFlowOrigin, isCrossBlockDrag: isCrossBlockDrag)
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
                          canvasFlowOrigin: CGPoint, isCrossBlockDrag: Bool) -> some View {
        let size = BoardLayout.tileSize(tile.size)
        let localCenter = CGPoint(x: CGFloat(tile.col - minCol) * Grid.stride + size.width / 2,
                                  y: CGFloat(tile.row - minRow) * Grid.stride + size.height / 2)
        let flowCenter = CGPoint(x: canvasFlowOrigin.x + localCenter.x, y: canvasFlowOrigin.y + localCenter.y)
        let isDragged = draggedID == tile.id
        let isPlaceholder = tile.id == Tile.previewPlaceholderID
        return ZStack {
            if isDragged && isCrossBlockDrag {
                // Cross-group drag: the tile has left its old slot. Its view stays here
                // (invisible) so the active DragGesture keeps its identity.
                Color.clear
            } else if isDragged || isPlaceholder {
                // Landing slot: a quiet outline showing where the tile will end up.
                placeholderSlot
            } else {
                TileView(tile: tile, size: size, cornerRadius: state.tileCornerRadius, pressed: pressedTileID == tile.id)
            }
        }
        .frame(width: size.width, height: size.height)
        .contentShape(Rectangle())
        .contextMenu { tileMenu(tile, block: block) }
        .position(localCenter)
        .animation(isDragged || isPlaceholder || reduceMotion ? nil
                   : .spring(response: 0.3, dampingFraction: 0.82), value: localCenter)
        .allowsHitTesting(!isPlaceholder)
        .highPriorityGesture(tileDrag(tile, flowCenter: flowCenter, block: block))
    }

    private var placeholderSlot: some View {
        RoundedRectangle(cornerRadius: state.tileCornerRadius, style: .continuous)
            .fill(TilePalette.surface.opacity(0.55))
            .overlay(RoundedRectangle(cornerRadius: state.tileCornerRadius, style: .continuous)
                .strokeBorder(TilePalette.highlight, lineWidth: 2))
            .allowsHitTesting(false)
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
                    let sourceBlockID = dragBlockID ?? block.id
                    draggedID = nil
                    dragBlockID = nil
                    dragTranslation = .zero
                    // The same deterministic preview function is used to commit, so a
                    // within-group or cross-group drop lands exactly where the preview
                    // showed it (no jump on release).
                    state.commitTileDrag(tileID: tile.id, from: sourceBlockID,
                                         translation: translation, ghostCenter: ghostEnd)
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
