import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - 设置页
struct SettingsView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        let corner: CGFloat = state.windowStyle == "rounded" ? 10 : 0
        return VStack(alignment: .leading, spacing: 14) {
            Text("设置").font(TilePalette.title)

            VStack(alignment: .leading, spacing: 4) {
                Text("外观").font(.caption).foregroundStyle(TilePalette.secondaryText)
                Picker("", selection: $state.appearance) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("磁贴圆角").font(.caption).foregroundStyle(TilePalette.secondaryText)
                Picker("", selection: $state.tileCorner) {
                    Text("否").tag("none")
                    Text("小").tag("small")
                    Text("大").tag("large")
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("窗口样式").font(.caption).foregroundStyle(TilePalette.secondaryText)
                Picker("", selection: $state.windowStyle) {
                    Text("圆角").tag("rounded")
                    Text("直角").tag("square")
                }
                .pickerStyle(.segmented)
                .onChange(of: state.windowStyle) { _, _ in
                    AppDelegate.shared?.applyWindowStyle()
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("第一列宽度（格）").font(.caption).foregroundStyle(TilePalette.secondaryText)
                Picker("", selection: $state.columnWidth1) {
                    ForEach(4...8, id: \.self) { n in Text("\(n)").tag(n) }
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("第二列宽度（格）").font(.caption).foregroundStyle(TilePalette.secondaryText)
                Picker("", selection: $state.columnWidth2) {
                    ForEach(4...8, id: \.self) { n in Text("\(n)").tag(n) }
                }
                .pickerStyle(.segmented)
            }

            HStack(spacing: 8) {
                Button("备份") { backup() }
                Button("恢复") { restore() }
            }
        }
        .padding(20)
        .frame(width: 360)
        .background(TilePalette.canvas)
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .onExitCommand { state.settingsVisible = false }
    }

    // MARK: 备份 / 恢复

    /// 选择目录，把设置页配置 + 磁贴布局写进同一个备份文件。
    private func backup() {
        let panel = NSOpenPanel()
        panel.title = "备份"
        panel.prompt = "备份"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let dir = panel.url else { return }
        do {
            let url = try state.backup(to: dir)
            showAlert("备份", "已保存到：\n\(url.path)")
        } catch {
            showAlert("备份", "失败：\(error.localizedDescription)")
        }
    }

    /// 选择备份文件，恢复设置页配置与磁贴布局。
    private func restore() {
        let panel = NSOpenPanel()
        panel.title = "恢复"
        panel.prompt = "恢复"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try state.restore(from: url)
            showAlert("恢复", "已恢复设置和磁贴布局")
        } catch {
            showAlert("恢复", "失败：\(error.localizedDescription)")
        }
    }

    private func showAlert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}

