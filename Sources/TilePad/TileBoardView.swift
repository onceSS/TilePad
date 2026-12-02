import SwiftUI

private struct BlockPlacement {
    let block: Block
    let frame: CGRect
}

struct TileBoardView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject var state: AppState


    @State private var draggedID: UUID?
    @State private var dragBlockID: UUID?
    @State private var dragTranslation: CGSize = .zero
    @State private var dragStartCol = 0
    @State private var dragStartRow = 0
    @State private var dragGhostCenter: CGPoint = .zero
    @State private var pressedTileID: UUID?

    @State private var draggedBlockID: UUID?
    @State private var blockDragTranslation: CGSize = .zero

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
                blockFlow(width: geo.size.width - Grid.boardPadding * 2, viewport: geo.size.height - Grid.boardPadding * 2)
            }
            .overlay { if state.layout.blocks.isEmpty { emptyHint.allowsHitTesting(false) } }
        }
    }

    private func blockCanvasSize(_ block: Block) -> CGSize {
        let b = state.blockBounds(block)
        return CGSize(width: max(CGFloat(b.maxCol - b.minCol) * Grid.stride - Grid.gap, Grid.cell),
                      height: max(CGFloat(b.maxRow - b.minRow) * Grid.stride - Grid.gap, Grid.cell))
    }

    private func blockOuterSize(_ block: Block) -> CGSize {
        let s = blockCanvasSize(block)
        return CGSize(width: s.width + Grid.blockPadding, height: s.height + blockHeaderH + 4 + Grid.blockPadding)
    }

    private func placeBlocks(_ blocks: [Block]) -> ([BlockPlacement], CGFloat) {
        let leftMaxOuter = (CGFloat(state.columnWidth1) * Grid.stride - Grid.gap) + Grid.blockPadding
        let rightX = leftMaxOuter + Grid.blockHGap
        var h0: CGFloat = 0, h1: CGFloat = 0
        var placements: [BlockPlacement] = []
        for b in blocks {
            let outer = blockOuterSize(b)
            if b.column == 0 {
                placements.append(BlockPlacement(block: b, frame: CGRect(x: 0, y: h0, width: outer.width, height: outer.height)))
                h0 += outer.height + Grid.blockVGap
            } else {
                placements.append(BlockPlacement(block: b, frame: CGRect(x: rightX, y: h1, width: outer.width, height: outer.height)))
                h1 += outer.height + Grid.blockVGap
            }
        }
        let h = max(h0, h1) - (placements.isEmpty ? 0 : Grid.blockVGap)
        return (placements, max(h, 0))
    }

    private func blockTarget(blockID: UUID, translation: CGSize) -> (column: Int, index: Int) {
        let (placements, _) = placeBlocks(state.layout.blocks)
        guard let p = placements.first(where: { $0.block.id == blockID }) else { return (0, 0) }
        let leftMaxOuter = (CGFloat(state.columnWidth1) * Grid.stride - Grid.gap) + Grid.blockPadding
        let rightX = leftMaxOuter + Grid.blockHGap
        let cx = p.frame.origin.x + p.frame.width / 2 + translation.width
        let cy = p.frame.origin.y + p.frame.height / 2 + translation.height
        let column = cx < rightX ? 0 : 1
        var index = 0
        for q in placements where q.block.id != blockID && q.block.column == column {
            if q.frame.midY < cy { index += 1 }
        }
        return (column, index)
    }

    private func blockFlow(width: CGFloat, viewport: CGFloat) -> some View {
        let isDragging = draggedBlockID != nil
        let previewBlocks: [Block]
        if isDragging, let did = draggedBlockID {
            let (col, idx) = blockTarget(blockID: did, translation: blockDragTranslation)
            previewBlocks = state.previewBlocksInsert(did, targetColumn: col, targetIndex: idx)
        } else {
            previewBlocks = state.layout.blocks
        }
        let (placements, previewH) = placeBlocks(previewBlocks)
        let (_, committedH) = placeBlocks(state.layout.blocks)
        let totalH = isDragging ? committedH : previewH
        let (startPlacements, _) = placeBlocks(state.layout.blocks)
        let startPos = startPlacements.first { $0.block.id == draggedBlockID }?.frame.origin ?? .zero
        let frameMap = Dictionary(uniqueKeysWithValues: placements.map { ($0.block.id, $0.frame) })

        func hitTest(_ p: CGPoint) -> UUID? {
            for (id, f) in frameMap where f.contains(p) { return id }
            return nil
        }

        return ZStack(alignment: .topLeading) {
            ForEach(placements, id: \.block.id) { p in
                let isDragged = p.block.id == draggedBlockID
                let origin = isDragged ? startPos : p.frame.origin
                blockSection(p.block, flowOrigin: origin, hitTest: hitTest)
                    .frame(width: p.frame.width, height: p.frame.height, alignment: .topLeading)
                    .position(x: origin.x + p.frame.width / 2, y: origin.y + p.frame.height / 2)
                    .offset(isDragged ? blockDragTranslation : .zero)
                    .zIndex(isDragged ? 1 : 0)
                    .animation(isDragged || reduceMotion ? nil : .easeInOut(duration: 0.18), value: p.frame.origin)
            }
            if let did = draggedID,
               let block = state.layout.blocks.first(where: { $0.tiles.contains(where: { $0.id == did }) }),
               let tile = block.tiles.first(where: { $0.id == did }) {
                let size = tileSizePoints(tile.size)
                TileView(tile: tile, size: size, cornerRadius: state.tileCornerRadius)
                    .frame(width: size.width, height: size.height)
                    .position(x: dragGhostCenter.x + dragTranslation.width,
                              y: dragGhostCenter.y + dragTranslation.height)
                    .scaleEffect(0.96)
                    .zIndex(100)
            }
        }
        .frame(width: width, height: max(totalH, viewport), alignment: .topLeading)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { paths, point in
            guard let path = paths.first, let app = state.apps.first(where: { $0.path == path }) else { return false }
            let rightX = CGFloat(state.columnWidth1) * Grid.stride - Grid.gap + Grid.blockPadding + Grid.blockHGap
            let column = point.x >= rightX - Grid.blockHGap / 2 ? 1 : 0
            let candidates = placements.filter { $0.block.column == column }
            let target = candidates.last { $0.frame.minY <= point.y }
            let existing = target.flatMap { point.y <= $0.frame.maxY ? $0 : nil }
            let originY = existing?.frame.minY ?? target.map { $0.frame.maxY + Grid.blockVGap } ?? 0
            let bounds = existing.map { state.blockBounds($0.block) }
            let x = point.x - (column == 1 ? rightX : 0) - Grid.blockPadding / 2
            let y = point.y - originY - Grid.blockPadding / 2 - blockHeaderH - 4
            let col = (bounds?.minCol ?? 0) + max(0, Int(x / Grid.stride))
            let row = (bounds?.minRow ?? 0) + max(0, Int(y / Grid.stride))
            return state.drop(app, in: existing?.block.id, column: column, col: col, row: row)
        }
        .coordinateSpace(name: "flow")
        .padding(Grid.boardPadding)
    }

    private func blockSection(_ block: Block, flowOrigin: CGPoint, hitTest: @escaping (CGPoint) -> UUID?) -> some View {
        let isTileDragging = dragBlockID == block.id && draggedID != nil
        let layout: [(Tile, Int, Int)]
        let minCol: Int, minRow: Int, maxCol: Int, maxRow: Int
        if isTileDragging, let did = draggedID {
            let targetCol = dragStartCol + Int((dragTranslation.width / Grid.stride).rounded())
            let targetRow = dragStartRow + Int((dragTranslation.height / Grid.stride).rounded())
            layout = state.previewLayout(block, draggedID: did, targetCol: targetCol, targetRow: targetRow)
            var mnC = Int.max, mnR = Int.max, mxC = Int.min, mxR = Int.min
            for (t, c, r) in layout {
                mnC = min(mnC, c); mnR = min(mnR, r); mxC = max(mxC, c + t.size.w); mxR = max(mxR, r + t.size.h)
            }
            let bounds = state.blockBounds(block)
            minCol = bounds.minCol; minRow = bounds.minRow
            maxCol = mxC == Int.min ? 0 : mxC; maxRow = mxR == Int.min ? 0 : mxR
        } else {
            layout = block.tiles.map { ($0, $0.col, $0.row) }
            let b = state.blockBounds(block)
            minCol = b.minCol; minRow = b.minRow; maxCol = b.maxCol; maxRow = b.maxRow
        }
        let canvasW = max(CGFloat(maxCol - minCol) * Grid.stride - Grid.gap, Grid.cell)
        let canvasH = max(CGFloat(maxRow - minRow) * Grid.stride - Grid.gap, Grid.cell)
        let isBlockDragging = draggedBlockID == block.id
        let canvasFlowOrigin = CGPoint(x: flowOrigin.x + Grid.blockPadding / 2, y: flowOrigin.y + Grid.blockPadding / 2 + blockHeaderH + 4)

        return VStack(alignment: .leading, spacing: 4) {
            blockHeader(block)
            ZStack(alignment: .topLeading) {
                ForEach(layout, id: \.0.id) { item in
                    tileNode(item.0, col: item.1, row: item.2, minCol: minCol, minRow: minRow,
                             block: block, canvasFlowOrigin: canvasFlowOrigin, hitTest: hitTest)
                }
            }
            .frame(width: canvasW, height: canvasH, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .padding(Grid.blockPadding / 2)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(isBlockDragging ? Color.accentColor.opacity(0.16) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .strokeBorder(isBlockDragging ? Color.accentColor.opacity(0.6) : Color.clear, lineWidth: 1.5))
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

    private func tileNode(_ tile: Tile, col: Int, row: Int, minCol: Int, minRow: Int, block: Block,
                          canvasFlowOrigin: CGPoint, hitTest: @escaping (CGPoint) -> UUID?) -> some View {
        let size = tileSizePoints(tile.size)
        let localCenter = CGPoint(x: CGFloat(col - minCol) * Grid.stride + size.width / 2,
                                  y: CGFloat(row - minRow) * Grid.stride + size.height / 2)
        let flowCenter = CGPoint(x: canvasFlowOrigin.x + localCenter.x, y: canvasFlowOrigin.y + localCenter.y)
        let isDragged = draggedID == tile.id
        return TileView(tile: tile, size: size, cornerRadius: state.tileCornerRadius, pressed: pressedTileID == tile.id)
            .frame(width: size.width, height: size.height)
            .contextMenu { tileMenu(tile, block: block) }
            .position(localCenter)
            .opacity(isDragged ? 0 : 1)
            .animation(isDragged || reduceMotion ? nil : .easeInOut(duration: 0.15), value: localCenter)
            .highPriorityGesture(tileDrag(tile, flowCenter: flowCenter, block: block, hitTest: hitTest))

    }

    private func tileDrag(_ tile: Tile, flowCenter: CGPoint, block: Block, hitTest: @escaping (CGPoint) -> UUID?) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("flow"))
            .onChanged { v in
                if pressedTileID == nil { pressedTileID = tile.id }
                let moved = abs(v.translation.width) > 6 || abs(v.translation.height) > 6
                if moved && draggedID == nil {
                    draggedID = tile.id
                    dragBlockID = block.id
                    dragStartCol = tile.col
                    dragStartRow = tile.row
                    dragGhostCenter = flowCenter
                }
                if draggedID == tile.id { dragTranslation = v.translation }
            }
            .onEnded { _ in
                if draggedID == tile.id {
                    pressedTileID = nil
                    let dropCol = dragStartCol + Int((dragTranslation.width / Grid.stride).rounded())
                    let dropRow = dragStartRow + Int((dragTranslation.height / Grid.stride).rounded())
                    let ghostEnd = CGPoint(x: dragGhostCenter.x + dragTranslation.width,
                                           y: dragGhostCenter.y + dragTranslation.height)
                    if let target = hitTest(ghostEnd), target != block.id {
                        state.moveTileToBlock(tile.id, from: block.id, to: target)
                    } else {
                        state.moveTile(block.id, tile.id, col: dropCol, row: dropRow)
                    }
                    draggedID = nil; dragBlockID = nil; dragTranslation = .zero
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

    private func tileSizePoints(_ size: TileSize) -> CGSize {
        CGSize(width: CGFloat(size.w) * Grid.stride - Grid.gap,
               height: CGFloat(size.h) * Grid.stride - Grid.gap)
    }
}



private struct BlockGrip: View {
    @State private var hovered = false

    var body: some View {
        Image(systemName: "line.3.horizontal")
            .foregroundStyle(.secondary)
            .opacity(hovered ? 1 : 0)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: blockHeaderH)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .accessibilityLabel("拖动磁贴分组")
    }
}
