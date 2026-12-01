import AppKit

// 入口：普通 Dock 应用（不驻留菜单栏、无全局快捷键）
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
