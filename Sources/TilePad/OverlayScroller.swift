import AppKit
import SwiftUI

/// A passive indicator. The scroll view continues to handle scrolling and momentum.
struct OverlayScroller: NSViewRepresentable {
    final class Thumb: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func draw(_ dirtyRect: NSRect) {
            NSColor.labelColor.withAlphaComponent(0.45).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 2, yRadius: 2).fill()
        }
    }

    final class Anchor: NSView {
        private let thumb = Thumb()
        private weak var scroll: NSScrollView?
        private var previousOffset: CGFloat = 0

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard window != nil else { return }
            DispatchQueue.main.async { [weak self] in self?.attach() }
        }

        private func attach() {
            guard window != nil, scroll == nil, let view = enclosingScrollView else { return }
            scroll = view
            thumb.alphaValue = 0
            view.addSubview(thumb, positioned: .above, relativeTo: view.contentView)
            let clip = view.contentView
            previousOffset = clip.bounds.minY
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(scrolled),
                name: NSView.boundsDidChangeNotification, object: clip)
        }

        func detach() {
            NSObject.cancelPreviousPerformRequests(withTarget: self)
            NotificationCenter.default.removeObserver(self)
            thumb.removeFromSuperview()
            scroll = nil
        }

        @objc private func scrolled() {
            guard let scroll, let document = scroll.documentView else { return }
            let clip = scroll.contentView
            let y = clip.bounds.minY
            defer { previousOffset = y }
            let range = document.bounds.height - clip.bounds.height
            guard range > 0, y != previousOffset else { return }
            let track = clip.frame.insetBy(dx: 3, dy: 3)
            let height = min(track.height, max(24, track.height * clip.bounds.height / document.bounds.height))
            let fraction = min(1, max(0, (y - document.bounds.minY) / range))
            let position = scroll.isFlipped == document.isFlipped ? fraction : 1 - fraction
            thumb.frame = NSRect(x: track.maxX - 4, y: track.minY + (track.height - height) * position,
                                 width: 4, height: height)
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0
                thumb.animator().alphaValue = 1
            }
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(fade), object: nil)
            perform(#selector(fade), with: nil, afterDelay: 0.14, inModes: [.common])
        }

        @objc private func fade() {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.20
                thumb.animator().alphaValue = 0
            }
        }
    }

    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {}
    static func dismantleNSView(_ view: Anchor, coordinator: ()) { view.detach() }
}
