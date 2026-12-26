import Foundation

enum TileSize: String, Codable, CaseIterable, Identifiable {
    case small, medium, wide
    var id: String { rawValue }
    var w: Int { self == .wide ? 4 : (self == .medium ? 2 : 1) }
    var h: Int { self == .small ? 1 : 2 }
    var label: String {
        switch self {
        case .small: return "小 (1×1)"
        case .medium: return "中 (2×2)"
        case .wide: return "宽 (4×2)"
        }
    }
}

/// 一块磁贴。用分组内的 (col, row) 自由定位，允许负值（向左/上扩展）。
struct Tile: Identifiable, Codable, Equatable {
    /// Sentinel id for the "landing slot" placeholder shown in a target group while a
    /// tile from another group is dragged over it. Never persisted.
    static let previewPlaceholderID = UUID(uuidString: "00000000-0000-0000-0000-0000000000AA")!

    var id: UUID
    var name: String
    var path: String
    var bundleID: String
    var size: TileSize
    var col: Int
    var row: Int

    init(id: UUID = UUID(), name: String, path: String, bundleID: String,
         size: TileSize = .medium, col: Int = 0, row: Int = 0) {
        self.id = id
        self.name = name
        self.path = path
        self.bundleID = bundleID
        self.size = size
        self.col = col
        self.row = row
    }
}

struct Block: Identifiable, Codable, Equatable {
    var id: UUID
    var tiles: [Tile]
    /// 瀑布流所在列：0=左列，1=右列。
    var column: Int

    init(id: UUID = UUID(), tiles: [Tile] = [], column: Int = 0) {
        self.id = id
        self.tiles = tiles
        self.column = column
    }

    private enum CodingKeys: String, CodingKey { case id, tiles, column }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        tiles = try c.decode([Tile].self, forKey: .tiles)
        column = try c.decodeIfPresent(Int.self, forKey: .column) ?? 0
    }
}

struct Layout: Codable, Equatable {
    var blocks: [Block] = []
}

/// 备份文件的内容：设置页的全部配置 + 当前磁贴布局，放在同一个 JSON 配置文件里。
struct TilePadConfig: Codable, Equatable {
    var version: Int = 1
    var appearance: String
    var tileCorner: String
    var windowStyle: String
    var columnWidth1: Int
    var columnWidth2: Int
    var layout: Layout
}

enum TilePadBackupError: LocalizedError {
    case invalidFile
    case unsupportedVersion

    var errorDescription: String? {
        switch self {
        case .invalidFile: return "备份文件格式不正确"
        case .unsupportedVersion: return "备份文件版本不受支持"
        }
    }
}

final class LayoutStore {
    let directory: URL
    private(set) var fileURL: URL

    init() {
        if let override = ProcessInfo.processInfo.environment["TILEPAD_DATA_DIR"], !override.isEmpty {
            directory = URL(fileURLWithPath: override, isDirectory: true)
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            directory = base.appendingPathComponent("TilePad", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        fileURL = directory.appendingPathComponent("layout.json")
    }

    var appsCacheURL: URL { directory.appendingPathComponent("apps-cache.json") }

    func load() -> Layout {
        guard let data = try? Data(contentsOf: fileURL),
              let layout = try? JSONDecoder().decode(Layout.self, from: data) else { return Layout() }
        return layout
    }

    func save(_ layout: Layout) {
        do { try JSONEncoder().encode(layout).write(to: fileURL, options: .atomic) }
        catch { NSLog("TilePad: save failed: \(error)") }
    }

    /// Last known app list (with install dates) so the sidebar can paint instantly at launch.
    func loadCachedApps() -> [DiscoveredApp]? {
        guard let data = try? Data(contentsOf: appsCacheURL) else { return nil }
        return try? JSONDecoder().decode([DiscoveredApp].self, from: data)
    }

    func saveCachedApps(_ apps: [DiscoveredApp]) {
        do { try JSONEncoder().encode(apps).write(to: appsCacheURL, options: .atomic) }
        catch { NSLog("TilePad: app cache save failed: \(error)") }
    }
}
