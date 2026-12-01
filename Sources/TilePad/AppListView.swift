import SwiftUI
import AppKit

private let listRowHeight: CGFloat = 44

struct AppListView: View {
    @EnvironmentObject var state: AppState
    @State private var leftSearch = ""
    @State private var showLetters = false
    @FocusState private var searchFocused: Bool
    // MARK: 左侧
    var body: some View {
        let groups = visibleGroups
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("模糊搜索…", text: $leftSearch)
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
            }
            .padding(12)
            .onAppear { searchFocused = true }
            Divider()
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
            .overlay {
                if showLetters {
                    VStack(spacing: 16) {
                        HStack {
                            Text("跳转到字母").font(.headline)
                            Spacer()
                            Button { showLetters = false } label: { Image(systemName: "xmark") }
                                .buttonStyle(.plain).accessibilityLabel("关闭字母选择")
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                            ForEach(Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ").map(String.init) + ["#"], id: \.self) { letter in
                                Button {
                                    showLetters = false
                                    proxy.scrollTo(letter, anchor: .top)
                                } label: {
                                    Text(letter).font(.title3.weight(.semibold))
                                        .frame(maxWidth: .infinity).frame(height: 38)
                                        .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                                }
                                .buttonStyle(.plain)
                                .disabled(!groups.contains { $0.letter == letter })
                            }
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(nsColor: .windowBackgroundColor))
                    .onExitCommand { showLetters = false }
                }
            }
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
        Text(l).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14).frame(height: listRowHeight)
            .background(Color(nsColor: .controlBackgroundColor))
        }
        .buttonStyle(.plain)
        .help("选择字母快速跳转")
    }

}

struct AppRowView: View {
    let app: DiscoveredApp
    @EnvironmentObject var state: AppState
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: IconCache.icon(for: app.path)).resizable().frame(width: 30, height: 30)
            Text(app.name).font(.system(size: 14)).lineLimit(1)
            Spacer()
        }
        .padding(.horizontal, 12).frame(height: listRowHeight)
        .contentShape(Rectangle())
        .onTapGesture {
            pressed = true
            AppDelegate.shared?.hide()
            state.launchApp(app)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { pressed = false }
        }
        .draggable(app.path)
        .background(RoundedRectangle(cornerRadius: 6).fill(hovering ? Color(nsColor: .controlBackgroundColor).opacity(0.5) : Color.clear))
        .padding(.horizontal, 8)
        .onHover { hovering = $0 }
        .scaleEffect(pressed ? 0.94 : 1.0)
        .animation(.easeInOut(duration: 0.08), value: pressed)
        .contextMenu {
            Button("固定到磁贴") { state.pin(app) }
                .disabled(state.onBoardPaths.contains(app.path))
            Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)]) }
        }
    }
}


private struct OverlayScroller: NSViewRepresentable {
    final class Anchor: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in
                self?.enclosingScrollView?.scrollerStyle = .overlay
                self?.enclosingScrollView?.autohidesScrollers = true
            }
        }
    }
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {}
}
