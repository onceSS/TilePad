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

/// Floating chip that follows the pointer while an app is dragged from the sidebar.
struct SidebarDragGhost: View {
    @ObservedObject var model: SidebarDragModel

    var body: some View {
        if let drag = model.drag {
            HStack(spacing: 8) {
                Image(nsImage: IconCache.icon(for: drag.app.path))
                    .resizable().interpolation(.high).frame(width: 26, height: 26)
                Text(drag.app.name).font(TilePalette.body).lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(TilePalette.surface))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(TilePalette.highlight, lineWidth: 1))
            .shadow(color: Color.black.opacity(0.22), radius: 12, x: 0, y: 6)
            .fixedSize()
            .offset(x: drag.location.x + 14, y: drag.location.y + 12)
            .allowsHitTesting(false)
        }
    }
}
