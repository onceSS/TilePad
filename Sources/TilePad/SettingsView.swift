import SwiftUI

// MARK: - 设置页
struct SettingsView: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        let corner: CGFloat = state.windowStyle == "rounded" ? 10 : 0
        return VStack(alignment: .leading, spacing: 14) {
            Text("设置").font(.title3.bold())

            VStack(alignment: .leading, spacing: 4) {
                Text("外观").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: $state.appearance) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("磁贴圆角").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: $state.tileCorner) {
                    Text("否").tag("none")
                    Text("小").tag("small")
                    Text("大").tag("large")
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("窗口样式").font(.caption).foregroundStyle(.secondary)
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
                Text("第一列宽度（格）").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: $state.columnWidth1) {
                    ForEach(4...8, id: \.self) { n in Text("\(n)").tag(n) }
                }
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("第二列宽度（格）").font(.caption).foregroundStyle(.secondary)
                Picker("", selection: $state.columnWidth2) {
                    ForEach(4...8, id: \.self) { n in Text("\(n)").tag(n) }
                }
                .pickerStyle(.segmented)
            }
        }
        .padding(20)
        .frame(width: 360)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous)
            .strokeBorder(Color(nsColor: .separatorColor).opacity(0.7), lineWidth: 1))
        .onExitCommand { state.settingsVisible = false }
    }
}

