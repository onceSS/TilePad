import SwiftUI
import AppKit

private let listRowHeight: CGFloat = 44
private let letterColumns = 4

struct AppListView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var leftSearch = ""
    @FocusState private var searchFocused: Bool
    // MARK: 左侧
    var body: some View {
        let groups = visibleGroups
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(TilePalette.secondaryText)
                    TextField("模糊搜索…", text: $leftSearch)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                }
                .padding(12)
                .onAppear { searchFocused = true }
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        ForEach(groups, id: \.letter) { g in
                            Section {
                                ForEach(g.apps) { app in
                                    AppRowView(app: app)
                                }
                            } header: { letterHeader(g.letter) }
                            .id(g.letter)
                        }
                    }
                    .padding(.vertical, 6)
                    .background(OverlayScroller())
                }
                .scrollIndicators(.hidden)
                .scaleEffect(state.lettersVisible && !reduceMotion ? 0.93 : 1)
                .opacity(state.lettersVisible ? 0 : 1)
                .allowsHitTesting(!state.lettersVisible)
                .accessibilityHidden(state.lettersVisible)
            }
            .overlay {
                if state.lettersVisible {
                    lettersPanel(groups: groups, proxy: proxy)
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: state.lettersVisible)
            .clipped()
        }
    }

    /// 字母跳转面板：按键样式与磁贴一致（磁贴底色 + 悬停高亮边），
    /// 没有关闭按钮，点击字母或任意空白处都会退出。
    private func lettersPanel(groups: [(letter: String, apps: [DiscoveredApp])],
                              proxy: ScrollViewProxy) -> some View {
        GeometryReader { geo in
            let letters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init) + ["#"]
            let rows = (letters.count + letterColumns - 1) / letterColumns
            let spacing: CGFloat = 6
            let padding: CGFloat = 12
            let available = geo.size.height - padding * 2 - spacing * CGFloat(rows - 1)
            let cellHeight = min(64, max(34, available / CGFloat(rows)))
            ZStack {
                TilePalette.canvas
                    .contentShape(Rectangle())
                    .onTapGesture { state.lettersVisible = false }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: spacing),
                                         count: letterColumns),
                          spacing: spacing) {
                    ForEach(letters, id: \.self) { letter in
                        let hasApps = groups.contains { $0.letter == letter }
                        Button {
                            state.lettersVisible = false
                            if hasApps { proxy.scrollTo(letter, anchor: .top) }
                        } label: {
                            Text(letter)
                                .font(.system(size: min(22, max(14, cellHeight * 0.36)), weight: .semibold))
                        }
                        .buttonStyle(LetterKeyStyle(cornerRadius: state.tileCornerRadius, dimmed: !hasApps))
                        .frame(height: cellHeight)
                        .accessibilityLabel(hasApps ? "跳转到 \(letter)" : "\(letter)，没有应用")
                    }
                }
                .padding(padding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            }
        }
    }

    private var visibleGroups: [(letter: String, apps: [DiscoveredApp])] {
        let groups = state.groupedApps
        let q = leftSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return groups }
        return groups.compactMap { g in
            let f = g.apps.filter { Pinyin.fuzzyMatch(q, $0.name) }
            return f.isEmpty ? nil : (g.letter, f)
        }
    }

    private func letterHeader(_ l: String) -> some View {
        Button { state.lettersVisible = true; searchFocused = false } label: {
            Text(l).font(TilePalette.body.weight(.semibold))
        }
        .buttonStyle(ListRowStyle())
        .background(TilePalette.canvas)
        .help("选择字母快速跳转")
    }

}

struct AppRowView: View {
    let app: DiscoveredApp
    @EnvironmentObject var state: AppState

    var body: some View {
        Button {
            AppDelegate.shared?.hide()
            state.launchApp(app)
        } label: {
            HStack(spacing: 10) {
                Image(nsImage: IconCache.icon(for: app.path)).resizable().frame(width: 30, height: 30)
                Text(app.name).font(TilePalette.body).lineLimit(1)
            }
        }
        .buttonStyle(ListRowStyle())
        .draggable(app.path)
        .contextMenu {
            Button("固定到磁贴") { state.pin(app) }
                .disabled(state.onBoardPaths.contains(app.path))
            Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)]) }
        }
    }
}


private struct ListRowStyle: ButtonStyle {
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: listRowHeight)
            .contentShape(Rectangle())
            .background {
                if hovered || configuration.isPressed {
                    Rectangle().fill(TilePalette.surface)
                }
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .onHover { hovered = $0 }
            .padding(.horizontal, 8)
    }
}

/// 字母键：外观与交互和磁贴一致，只有悬停 / 按下时的边缘高亮，不做缩放。
private struct LetterKeyStyle: ButtonStyle {
    var cornerRadius: CGFloat = 6
    var dimmed = false
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(dimmed ? 0.32 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .fill(TilePalette.surface))
            .overlay {
                if hovered || configuration.isPressed {
                    RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .strokeBorder(TilePalette.highlight, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .onHover { hovered = $0 }
    }
}
