import SwiftUI
import AppKit

private let listRowHeight: CGFloat = 44
private let letterColumns = 4

private struct SidebarSection: Identifiable {
    static let recentID = "recent"
    let id: String
    let title: String
    let isRecent: Bool
    let apps: [DiscoveredApp]
}

/// Only the pinned header overlay observes this, so switching the pinned section while
/// scrolling does not re-evaluate the whole (eager) app list.
private final class SidebarPinModel: ObservableObject {
    @Published var sectionID: String?
}

private struct RecentSectionHeader: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "sparkles").font(.system(size: 12, weight: .semibold))
                .foregroundStyle(TilePalette.secondaryText)
            Text("最近添加").font(TilePalette.body.weight(.semibold))
            Spacer(minLength: 4)
            Text("近 \(AppState.recentDays) 天").font(.caption)
                .foregroundStyle(TilePalette.secondaryText)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: listRowHeight)
        .padding(.horizontal, 8)
        .background(TilePalette.canvas)
    }
}

private struct LetterSectionHeader: View {
    let letter: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(letter).font(TilePalette.body.weight(.semibold))
        }
        .buttonStyle(ListRowStyle())
        .background(TilePalette.canvas)
        .help("选择字母快速跳转")
    }
}

/// Sticky header drawn above the ScrollView; shows the section currently at the top.
private struct SidebarPinnedHeader: View {
    @ObservedObject var model: SidebarPinModel
    let sections: [SidebarSection]
    let onLetter: () -> Void

    private var current: SidebarSection? {
        guard let first = sections.first else { return nil }
        if let id = model.sectionID, let match = sections.first(where: { $0.id == id }) { return match }
        return first
    }

    var body: some View {
        if let current {
            if current.isRecent {
                RecentSectionHeader()
            } else {
                LetterSectionHeader(letter: current.title, action: onLetter)
            }
        }
    }
}

struct AppListView: View {
    let sidebarDrag: SidebarDragModel
    @EnvironmentObject var state: AppState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var leftSearch = ""
    // Deliberately @State (not @StateObject): the parent must not subscribe to the
    // pinned-section changes, otherwise every section switch invalidates the whole
    // eager list and shows up as a dropped frame while scrolling. Only
    // SidebarPinnedHeader observes the model.
    @State private var pinModel = SidebarPinModel()
    @FocusState private var searchFocused: Bool
    // MARK: 左侧
    var body: some View {
        let groups = visibleGroups
        let sections = sidebarSections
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
                    // Eager VStack: the app list is small (a few hundred rows at most) and
                    // eager layout keeps the document height exact. A LazyVStack estimates
                    // its height while scrolling, which made scrollTo(letter:) land in the
                    // wrong place for lower letters and made the scrollbar jump.
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(sections) { section in
                            if section.isRecent {
                                RecentSectionHeader()
                            } else {
                                LetterSectionHeader(letter: section.title) {
                                    state.lettersVisible = true
                                    searchFocused = false
                                }
                                .id(section.title)
                            }
                            ForEach(section.apps) { app in
                                AppRowView(app: app, detail: section.isRecent ? recentDetail(app) : nil,
                                           sidebarDrag: sidebarDrag)
                            }
                        }
                    }
                    .padding(.vertical, 6)
                    .background(SidebarScroller(onOffsetChange: { offset in
                        let id = pinnedID(for: offset, in: sections)
                        if pinModel.sectionID != id {
                            pinModel.sectionID = id
                            TileLog.debug("sidebar", "scroll offset=\(Int(offset)) pinned=\(id ?? "nil")")
                        }
                    }, topInset: listRowHeight))
                }
                .scrollIndicators(.never)
                .scaleEffect(state.lettersVisible && !reduceMotion ? 0.93 : 1)
                .opacity(state.lettersVisible ? 0 : 1)
                .allowsHitTesting(!state.lettersVisible)
                .accessibilityHidden(state.lettersVisible)
                .overlay(alignment: .top) {
                    SidebarPinnedHeader(model: pinModel, sections: sections, onLetter: {
                        state.lettersVisible = true
                        searchFocused = false
                    })
                }
            }
            .overlay {
                lettersPanel(groups: groups, proxy: proxy)
                    .opacity(state.lettersVisible ? 1 : 0)
                    .allowsHitTesting(state.lettersVisible)
                    .accessibilityHidden(!state.lettersVisible)
            }
            .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: state.lettersVisible)
            .clipped()
        }
    }

    // MARK: 分组 / 最近添加

    private var visibleGroups: [(letter: String, apps: [DiscoveredApp])] {
        let groups = state.groupedApps
        let q = leftSearch.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return groups }
        return groups.compactMap { g in
            let f = g.apps.filter { Pinyin.fuzzyMatch(q, $0.name) }
            return f.isEmpty ? nil : (g.letter, f)
        }
    }

    private var sidebarSections: [SidebarSection] {
        var result: [SidebarSection] = []
        if leftSearch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !state.recentApps.isEmpty {
            result.append(SidebarSection(id: SidebarSection.recentID, title: "最近添加", isRecent: true, apps: state.recentApps))
        }
        for g in visibleGroups {
            result.append(SidebarSection(id: g.letter, title: g.letter, isRecent: false, apps: g.apps))
        }
        return result
    }

    /// Maps a scroll offset to the section whose header should be pinned at the top.
    /// Every row / header has a fixed height (`listRowHeight`), so this is exact.
    private func pinnedID(for offset: CGFloat, in sections: [SidebarSection]) -> String? {
        guard let first = sections.first else { return nil }
        var y: CGFloat = 6 // top content padding
        var current = first.id
        for s in sections {
            if offset + 0.5 >= y { current = s.id }
            y += CGFloat(1 + s.apps.count) * listRowHeight
        }
        return current
    }

    private func recentDetail(_ app: DiscoveredApp) -> String {
        let cal = Calendar.current
        let days = cal.dateComponents([.day],
                                      from: cal.startOfDay(for: app.installedAt),
                                      to: cal.startOfDay(for: Date())).day ?? 0
        if days <= 0 { return "今天" }
        if days == 1 { return "昨天" }
        return "\(days) 天前"
    }

    /// 字母跳转面板：按键默认无底色，仅在光标移到时出现高亮边缘；
    /// 没有关闭按钮，点击字母或任意空白处都会退出。
    /// 打开时字母网格由小放大、关闭时缩小并淡出。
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
                                .font(.system(size: min(22, max(14, cellHeight * 0.36)), weight: .medium))
                        }
                        .buttonStyle(LetterKeyStyle(cornerRadius: state.tileCornerRadius, dimmed: !hasApps))
                        .frame(height: cellHeight)
                        .accessibilityLabel(hasApps ? "跳转到 \(letter)" : "\(letter)，没有应用")
                    }
                }
                .padding(padding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
                .scaleEffect(state.lettersVisible ? 1 : 0.92)
            }
        }
    }


}

struct AppRowView: View {
    let app: DiscoveredApp
    var detail: String? = nil
    let sidebarDrag: SidebarDragModel
    @EnvironmentObject var state: AppState
    @State private var hovered = false
    @State private var dragging = false

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: IconCache.icon(for: app.path)).resizable().frame(width: 30, height: 30)
            Text(app.name).font(TilePalette.body).lineLimit(1)
            if let detail {
                Spacer(minLength: 8)
                Text(detail).font(.caption).foregroundStyle(TilePalette.secondaryText).lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: listRowHeight)
        .contentShape(Rectangle())
        .background {
            if hovered || dragging {
                Rectangle().fill(TilePalette.surface)
            }
        }
        .opacity(dragging ? 0.5 : 1)
        .onHover { hovered = $0 }
        .padding(.horizontal, 8)
        // A plain row with gestures instead of a Button: .onDrag / .draggable on a
        // Button inside a ScrollView never started a drag session on macOS 14. A
        // DragGesture is reliable here and lets the board show a live preview.
        .onTapGesture { launch() }
        .gesture(dragGesture)
        .contextMenu {
            Button("固定到磁贴") { state.pin(app) }
                .disabled(state.onBoardPaths.contains(app.path))
            Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: app.path)]) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { launch() }
    }

    private func launch() {
        AppDelegate.shared?.hide()
        state.launchApp(app)
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .named("root"))
            .onChanged { value in
                if !dragging { dragging = true }
                sidebarDrag.update(app: app, location: value.location)
                // 已在磁贴里：显示禁止光标（ghost 同时显示 🚫 / “已在磁贴中”）。
                (state.onBoardPaths.contains(app.path) ? NSCursor.operationNotAllowed : NSCursor.arrow).set()
            }
            .onEnded { value in
                dragging = false
                NSCursor.arrow.set()
                let finished = sidebarDrag.finish(app: app, location: value.location)
                if let finished { state.commitSidebarDrag(finished) }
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

/// 字母键：默认无底色，只有悬停 / 按下时的边缘高亮，不做缩放。
private struct LetterKeyStyle: ButtonStyle {
    var cornerRadius: CGFloat = 6
    var dimmed = false
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(dimmed ? 0.32 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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

