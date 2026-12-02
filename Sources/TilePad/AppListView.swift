import SwiftUI
import AppKit

private let listRowHeight: CGFloat = 44

struct AppListView: View {
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var leftSearch = ""
    @State private var showLetters = false
    @FocusState private var searchFocused: Bool
    // MARK: 左侧
    var body: some View {
        let groups = visibleGroups
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(TilePalette.secondaryText)
                TextField("模糊搜索…", text: $leftSearch)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
            }
            .padding(12)
            .onAppear { searchFocused = true }
            ScrollViewReader { proxy in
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
            .scaleEffect(showLetters && !reduceMotion ? 0.93 : 1)
            .opacity(showLetters ? 0 : 1)
            .allowsHitTesting(!showLetters)
            .accessibilityHidden(showLetters)
            .overlay {
                if showLetters {
                    VStack(alignment: .trailing, spacing: 4) {
                        Button { showLetters = false } label: {
                            Image(systemName: "xmark").frame(width: 32, height: 32)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭字母选择")

                        ScrollView {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                                ForEach(Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init) + ["#"], id: \.self) { letter in
                                    Button {
                                        showLetters = false
                                        proxy.scrollTo(letter, anchor: .top)
                                    } label: {
                                        Text(letter).font(.title2.weight(.semibold))
                                            .frame(maxWidth: .infinity).frame(height: 60)
                                    }
                                    .buttonStyle(LetterKeyStyle())
                                    .disabled(!groups.contains { $0.letter == letter })
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(TilePalette.canvas)
                    .transition(reduceMotion ? .identity : .scale(scale: 1.07).combined(with: .opacity))
                    .onExitCommand { showLetters = false }
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: showLetters)
            .clipped()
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
        Button { showLetters = true; searchFocused = false } label: {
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
                    Rectangle().fill(TilePalette.hover)
                }
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1)
            .onHover { hovered = $0 }
            .padding(.horizontal, 8)
    }
}

private struct LetterKeyStyle: ButtonStyle {
    @State private var hovered = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(enabled ? 1 : 0.3)
            .contentShape(Rectangle())
            .overlay {
                if hovered && enabled {
                    Rectangle().strokeBorder(Color.primary.opacity(0.7), lineWidth: 1.5)
                        .allowsHitTesting(false)
                }
            }
            .onHover { hovered = $0 }
    }
}
