import SwiftUI

/// Live state of an app being dragged from the sidebar onto the tile board.
///
/// Kept in a separate observable object so that moving the pointer only re-renders the
/// board and the floating ghost — not the eager sidebar list.
struct SidebarDrag: Equatable {
    let app: DiscoveredApp
    /// Pointer position in the root (window content) coordinate space, origin top-left.
    var location: CGPoint
    /// Stable identity for the previewed tile; reused when the drop is committed.
    let tileID: UUID
    /// Stable identity for a not-yet-existing block, so the preview doesn't flicker.
    let newBlockID: UUID
}

final class SidebarDragModel: ObservableObject {
    @Published var drag: SidebarDrag?

    func update(app: DiscoveredApp, location: CGPoint) {
        if var d = drag, d.app.id == app.id {
            if d.location != location {
                d.location = location
                drag = d
            }
        } else {
            drag = SidebarDrag(app: app, location: location, tileID: UUID(), newBlockID: UUID())
        }
    }

    /// Ends the drag and returns the final state (nil if no drag was active for this app).
    @discardableResult
    func finish(app: DiscoveredApp, location: CGPoint) -> SidebarDrag? {
        guard var d = drag, d.app.id == app.id else {
            drag = nil
            return nil
        }
        d.location = location
        drag = nil
        return d
    }

    func cancel() {
        if drag != nil { drag = nil }
    }
}

/// Where a sidebar drag would land: an existing block (with a canvas point) or a new
/// block appended to the end of a column.
struct SidebarDropTarget: Equatable {
    let blockID: UUID?
    let column: Int
    let canvasPoint: CGPoint
}

/// Floating tile that follows the pointer while an app is dragged from the sidebar.
///
/// This is the only thing shown under the pointer (the board preview shows a landing
/// placeholder, not a second tile). If the app is already pinned on the board, the ghost
/// switches to a "forbidden" look (dimmed tile + red border + 🚫 + "已在磁贴中").
struct SidebarDragGhost: View {
    @ObservedObject var model: SidebarDragModel
    @EnvironmentObject var state: AppState

    var body: some View {
        if let drag = model.drag {
            let tile = Tile(id: drag.tileID, name: drag.app.name, path: drag.app.path,
                            bundleID: drag.app.bundleID, size: .medium)
            let size = BoardLayout.tileSize(.medium)
            let forbidden = state.onBoardPaths.contains(drag.app.path)
            let corner = state.tileCornerRadius
            ZStack {
                TileView(tile: tile, size: size, cornerRadius: corner)
                    .opacity(forbidden ? 0.5 : 1)
                if forbidden {
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Color.red.opacity(0.85), lineWidth: 2.5)
                    Image(systemName: "nosign")
                        .font(.system(size: 46, weight: .bold))
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.5), radius: 4, x: 0, y: 1)
                    Text("已在磁贴中")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.red.opacity(0.92)))
                        .offset(y: size.height / 2 + 14)
                }
            }
            .frame(width: size.width, height: size.height)
            .scaleEffect(1.04)
            .shadow(color: Color.black.opacity(forbidden ? 0.16 : 0.28), radius: 16, x: 0, y: 9)
            .offset(x: drag.location.x - size.width / 2, y: drag.location.y - size.height / 2)
            .allowsHitTesting(false)
        }
    }
}
