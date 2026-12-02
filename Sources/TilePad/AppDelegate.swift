import AppKit
import SwiftUI

final class KeyableWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?
    var window: NSWindow!
    private var hideWork: DispatchWorkItem?
    private var hiding = false
    private var transition = UUID()

    func applicationDidFinishLaunching(_ notification: Notification) {
        Self.shared = self
        AppState.shared.applyAppearance()

        let root = TileBoardView().environmentObject(AppState.shared)
        let hosting = NSHostingController(rootView: root)

        window = KeyableWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.title = "TilePad"
        window.isReleasedWhenClosed = false
        window.isOpaque = true
        window.backgroundColor = TilePalette.canvasNSColor
        window.hasShadow = true
        window.isMovableByWindowBackground = false
        window.contentViewController = hosting
        applyWindowStyle()
        centerWindow()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        // 失焦（切到其它 App）→ 消失
        NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.scheduleHide()
        }

        setupMenu()

        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // 字母面板展开时，Esc 只退出面板，不隐藏窗口。
            if event.keyCode == 53, AppState.shared.lettersVisible {
                AppState.shared.lettersVisible = false
                return nil
            }
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if event.modifierFlags.contains(.control) && chars == "," {
                self.toggleSettings()
                return nil
            }
            return event
        }
    }

    private func setupMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        let settingsItem = NSMenuItem(title: "设置…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        settingsItem.keyEquivalentModifierMask = [.command]
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(NSMenuItem(title: "退出 TilePad", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        NSApp.mainMenu = mainMenu
    }

    @objc private func menuOpenSettings() { toggleSettings() }

    func toggleSettings() {
        AppState.shared.settingsVisible.toggle()
    }

    // MARK: 动画

    private func scheduleHide() {
        hideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, !NSApp.isActive else { return }
            self.hide()
        }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }

    func hide() {
        hideWork?.cancel()
        guard let window, window.isVisible, !hiding else { return }
        AppState.shared.settingsVisible = false
        AppState.shared.lettersVisible = false
        hiding = true
        transition = UUID()
        let token = transition
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.16
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().alphaValue = 0
        }, completionHandler: {
            guard self.transition == token else { return }
            self.hiding = false
            window.orderOut(nil)
            window.alphaValue = 1
        })
    }

    func show() {
        hideWork?.cancel()
        transition = UUID()
        hiding = false
        centerWindow()
        NSApp.activate(ignoringOtherApps: true)
        guard let window else { return }
        window.alphaValue = 0
        window.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.20
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            window.animator().alphaValue = 1
        }
        // 扫描延迟到动画之后，避免卡顿
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { AppState.shared.refreshApps() }
    }

    func applyWindowStyle() {
        guard let window else { return }
        window.styleMask = [.borderless]
        if AppState.shared.windowStyle == "rounded" {
            window.isOpaque = false
            window.backgroundColor = .clear
        } else {
            window.isOpaque = true
            window.backgroundColor = TilePalette.canvasNSColor
        }
        window.hasShadow = true
        window.isMovableByWindowBackground = false
    }

    private func computeWindowSize() -> NSSize {
        guard let screen = NSScreen.main else { return NSSize(width: 1000, height: 700) }
        let visible = screen.visibleFrame
        let leftPanel: CGFloat = 320
        let boardPadding: CGFloat = Grid.boardPadding * 2
        // 两列瀑布流：左列外宽 + 左右间距 + 右列外宽。
        let leftMaxOuter = (CGFloat(AppState.shared.columnWidth1) * Grid.stride - Grid.gap) + Grid.blockPadding
        let rightMaxOuter = (CGFloat(AppState.shared.columnWidth2) * Grid.stride - Grid.gap) + Grid.blockPadding
        let boardFlowW = leftMaxOuter + Grid.blockHGap + rightMaxOuter
        let width = leftPanel + boardPadding + boardFlowW
        let clampedW = min(width, visible.width - 40)
        // 高度：约 10 格磁贴 + 2 个标题栏 + 内边距（不同分辨率下保持稳定）。
        let tileArea = 10 * Grid.stride - Grid.gap
        let headers = 2 * blockHeaderH
        let paddings = 2 * Grid.blockPadding + Grid.boardPadding * 2 + 8 + Grid.blockVGap
        let height = min(tileArea + headers + paddings, visible.height - 16)
        return NSSize(width: max(700, clampedW), height: height)
    }

    func centerWindow() {
        guard let screen = NSScreen.main ?? window.screen else { return }
        let visible = screen.visibleFrame
        let size = computeWindowSize()
        let origin = NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2)
        window.setFrame(NSRect(origin: origin, size: size), display: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if window?.isVisible == true && !hiding { hide() } else { show() }
        return true
    }
}
