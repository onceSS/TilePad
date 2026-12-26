import SwiftUI
import AppKit

/// Reports the position of the board's flow content in root (window content) coordinates,
/// where root = top-left of the window content view.
///
/// A SwiftUI `GeometryReader` preference inside a `ScrollView` is not reliable for this,
/// because SwiftUI does not re-run its layout when the enclosing `NSScrollView` scrolls.
/// Instead this view sits in the flow content's background, watches the enclosing scroll
/// view's clip-view bounds (the same mechanism the sidebar scrollbar uses) and converts its
/// own frame to window coordinates, so the reported origin follows scrolling exactly.
struct BoardFlowObserver: NSViewRepresentable {
    var onChange: (CGPoint) -> Void

    func makeNSView(context: Context) -> ObserverView {
        let v = ObserverView()
        v.onChange = onChange
        return v
    }

    func updateNSView(_ view: ObserverView, context: Context) {
        view.onChange = onChange
        view.report()
    }

    final class ObserverView: NSView {
        var onChange: ((CGPoint) -> Void)?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeObservers()
            guard window != nil, let sv = enclosingScrollView else { return }
            sv.contentView.postsBoundsChangedNotifications = true
            sv.contentView.postsFrameChangedNotifications = true
            sv.postsFrameChangedNotifications = true
            let nc = NotificationCenter.default
            let objects: [Any?] = [sv.contentView, sv, window]
            let names: [Notification.Name] = [NSView.boundsDidChangeNotification,
                                              NSView.frameDidChangeNotification,
                                              NSView.frameDidChangeNotification,
                                              NSWindow.didResizeNotification]
            for (name, object) in zip(names, objects) {
                observers.append(nc.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                    self?.report()
                })
            }
            report()
        }

        override func layout() {
            super.layout()
            report()
        }

        private func removeObservers() {
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers = []
        }

        func report() {
            guard let window, let content = window.contentView else { return }
            // Window base coordinates are bottom-left; root coordinates are top-left.
            let inWindow = convert(bounds, to: nil)
            let root = CGPoint(x: inWindow.minX,
                               y: content.bounds.height - inWindow.maxY)
            onChange?(root)
        }

        deinit { removeObservers() }
    }
}
