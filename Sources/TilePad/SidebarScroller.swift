import AppKit
import SwiftUI

/// Attaches to SwiftUI's underlying `NSScrollView` and provides:
///
/// 1. A single, modern, borderless overlay scroll thumb that only shows while scrolling.
///    The native scroller is turned off (`hasVerticalScroller = false`) so there is
///    never a second scrollbar; `.scrollIndicators(.never)` keeps SwiftUI from turning
///    it back on.
/// 2. A lightweight scroll-offset callback used by the sidebar's pinned section header.
///
/// The view is placed as the background of the scroll content; it is a passive
/// indicator (`hitTest` returns nil), so trackpad / mouse-wheel scrolling and
/// momentum are fully handled by AppKit.
struct SidebarScroller: NSViewRepresentable {
    var onOffsetChange: (CGFloat) -> Void = { _ in }
    /// Height of the pinned section header that overlays the top of the scroll view.
    /// The thumb starts below it so its top can never be hidden behind the header.
    var topInset: CGFloat = 0

    func makeNSView(context: Context) -> Anchor { Anchor() }

    func updateNSView(_ view: Anchor, context: Context) {
        view.onOffsetChange = onOffsetChange
        view.topInset = topInset
        view.notifyOffsetSoon()
    }

    static func dismantleNSView(_ view: Anchor, coordinator: ()) { view.detach() }

    final class Thumb: NSView {
        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.masksToBounds = false
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override var isOpaque: Bool { false }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            needsDisplay = true
        }

        override func draw(_ dirtyRect: NSRect) {
            let fill = NSColor.labelColor.withAlphaComponent(0.36)
            fill.setFill()
            let radius = min(bounds.width, bounds.height) / 2
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        }
    }

    final class Anchor: NSView {
        var onOffsetChange: (CGFloat) -> Void = { _ in }
        var topInset: CGFloat = 0

        private weak var scroll: NSScrollView?
        private weak var document: NSView?
        private let thumb = Thumb(frame: .zero)
        private var fadeWork: DispatchWorkItem?
        private var attachAttempts = 0
        private var lastThumbFrame: CGRect = .zero
        private var lastRange: CGFloat = 0
        private var lastOffset: CGFloat = 0

        // MARK: Lifecycle

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            detach()
            guard window != nil else { return }
            attachAttempts = 0
            DispatchQueue.main.async { [weak self] in self?.attach() }
        }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            if newWindow == nil { detach() }
            super.viewWillMove(toWindow: newWindow)
        }

        func notifyOffsetSoon() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let scroll = self.scroll else { return }
                self.onOffsetChange(scroll.contentView.bounds.minY)
            }
        }

        private var hasAttached: Bool { scroll != nil }

        private func attach() {
            guard window != nil, scroll == nil else { return }
            guard let view = enclosingScrollView else {
                // SwiftUI may not have inserted the NSScrollView into the hierarchy yet.
                attachAttempts += 1
                if attachAttempts < 20 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.attach() }
                }
                return
            }
            scroll = view
            document = view.documentView
            configureScrollView(view)

            thumb.alphaValue = 0
            thumb.isHidden = true
            view.addSubview(thumb, positioned: .above, relativeTo: view.contentView)

            let clip = view.contentView
            clip.postsBoundsChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(clipBoundsChanged),
                                                   name: NSView.boundsDidChangeNotification, object: clip)
            clip.postsFrameChangedNotifications = true
            NotificationCenter.default.addObserver(self, selector: #selector(contentGeometryChanged),
                                                   name: NSView.frameDidChangeNotification, object: clip)
            if let doc = view.documentView {
                doc.postsFrameChangedNotifications = true
                NotificationCenter.default.addObserver(self, selector: #selector(contentGeometryChanged),
                                                       name: NSView.frameDidChangeNotification, object: doc)
            }

            lastOffset = clip.bounds.minY
            onOffsetChange(lastOffset)
            synchronizeThumb(show: false)
            TileLog.debug("scroll", "attached NSScrollView \(type(of: view)) clip=\(clip.frame.size) doc=\(view.documentView?.frame.size ?? .zero)")

            // SwiftUI occasionally re-enables the native scroller after the first layout.
            DispatchQueue.main.async { [weak self] in self?.assertNativeScrollerOff() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.assertNativeScrollerOff() }
        }

        private func configureScrollView(_ view: NSScrollView) {
            view.scrollerStyle = .overlay
            view.hasVerticalScroller = false
            view.hasHorizontalScroller = false
            view.autohidesScrollers = true
            view.drawsBackground = false
            view.verticalScrollElasticity = .allowed
            view.horizontalScrollElasticity = .none
        }

        private func assertNativeScrollerOff() {
            guard let scroll else { return }
            if scroll.hasVerticalScroller { scroll.hasVerticalScroller = false }
            if scroll.hasHorizontalScroller { scroll.hasHorizontalScroller = false }
        }

        func detach() {
            fadeWork?.cancel()
            fadeWork = nil
            NotificationCenter.default.removeObserver(self)
            thumb.removeFromSuperview()
            scroll = nil
            document = nil
            thumb.alphaValue = 0
            thumb.isHidden = true
            lastThumbFrame = .zero
            lastRange = 0
        }

        // MARK: Events

        @objc private func clipBoundsChanged() {
            guard let scroll, let document else { return }
            assertNativeScrollerOff()
            let clip = scroll.contentView
            let offset = clip.bounds.minY
            if abs(offset - lastOffset) > 0.01 {
                lastOffset = offset
                onOffsetChange(offset)
            }
            TileLog.debug("scroll", "offset=\(Int(offset)) docH=\(Int(document.bounds.height)) range=\(Int(document.bounds.height - clip.bounds.height))")
            synchronizeThumb(show: true)
        }

        @objc private func contentGeometryChanged() {
            guard let scroll else { return }
            assertNativeScrollerOff()
            let offset = scroll.contentView.bounds.minY
            if abs(offset - lastOffset) > 0.01 {
                lastOffset = offset
                onOffsetChange(offset)
            }
            synchronizeThumb(show: false)
        }

        // MARK: Thumb

        /// Recomputes thumb frame / visibility. `show` is true only for real scrolling
        /// (bounds changes), so layout changes alone never make the scrollbar linger.
        private func synchronizeThumb(show: Bool) {
            guard let scroll, let document else { return }
            let clip = scroll.contentView
            let viewportH = clip.bounds.height
            let contentH = document.bounds.height
            let range = contentH - viewportH
            lastRange = range

            guard viewportH > 0, range > 1 else {
                hideThumb()
                return
            }

            let clipFrame = clip.frame
            var track = clipFrame.insetBy(dx: 0, dy: 4)
            // The pinned section header overlays the top `topInset` points of the
            // scroll view; start the thumb below it so its top stays visible.
            let inset = min(max(0, topInset), track.height)
            track.origin.y += inset
            track.size.height -= inset
            guard track.height > 0 else {
                hideThumb()
                return
            }
            let width: CGFloat = 5
            let minHeight: CGFloat = 28
            let height = min(track.height, max(minHeight, track.height * viewportH / contentH))
            let fraction = min(1, max(0, (clip.bounds.minY - document.bounds.minY) / range))
            let position = clip.isFlipped == document.isFlipped ? fraction : 1 - fraction
            let frame = CGRect(x: track.maxX - 4 - width,
                               y: track.minY + (track.height - height) * position,
                               width: width, height: height)

            if frame != lastThumbFrame {
                lastThumbFrame = frame
                thumb.frame = frame
                thumb.needsDisplay = true
            }

            guard show else { return }
            fadeWork?.cancel()
            if thumb.isHidden || thumb.alphaValue < 1 {
                thumb.isHidden = false
                thumb.alphaValue = 1
            }
            let work = DispatchWorkItem { [weak self] in self?.fadeOutThumb() }
            fadeWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: work)
        }

        private func fadeOutThumb() {
            guard !thumb.isHidden else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                thumb.animator().alphaValue = 0
            }, completionHandler: { [weak self] in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if self.thumb.alphaValue < 0.01 { self.thumb.isHidden = true }
                }
            })
        }

        private func hideThumb() {
            fadeWork?.cancel()
            fadeWork = nil
            thumb.isHidden = true
            thumb.alphaValue = 0
            lastThumbFrame = .zero
        }
    }
}
