import AppKit

/// 扫描到的一个可启动应用。
struct DiscoveredApp: Identifiable, Hashable, Codable {
    let id: String          // 用 .app 路径作为唯一标识
    let name: String
    let path: String
    let bundleID: String
    /// 安装时间（bundle 创建时间 / 加入 Applications 目录的时间），用于“最近添加”。
    var installedAt: Date

    func hash(into hasher: inout Hasher) { hasher.combine(id) }

}

enum AppScanner {

    /// 递归扫描 /Applications、/System/Applications、~/Applications，返回去重后的应用列表（按名称排序）。
    static func scan() -> [DiscoveredApp] {
        var dirs: [URL] = [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/System/Applications")
        ]
        if let userApps = FileManager.default.urls(for: .applicationDirectory, in: .userDomainMask).first {
            dirs.append(userApps)
        }

        let fm = FileManager.default
        var results: [DiscoveredApp] = []
        var seen = Set<String>()

        func add(_ appURL: URL) {
            let path = appURL.path
            guard seen.insert(path).inserted else { return }
            let bundle = Bundle(url: appURL)
            let bundleID = bundle?.bundleIdentifier ?? ""
            let name = displayName(of: bundle, fallback: appURL.deletingPathExtension().lastPathComponent)
            let values = try? appURL.resourceValues(forKeys: [.creationDateKey, .addedToDirectoryDateKey])
            let created = values?.creationDate ?? .distantPast
            let added = values?.addedToDirectoryDate ?? .distantPast
            let installedAt = max(created, added)
            results.append(DiscoveredApp(id: path, name: name, path: path, bundleID: bundleID, installedAt: installedAt))
        }

        func walk(_ url: URL, depth: Int) {
            guard depth <= 3 else { return }
            guard let items = try? fm.contentsOfDirectory(
                at: url,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            ) else { return }

            for item in items {
                if item.pathExtension.lowercased() == "app" {
                    add(item)
                } else {
                    var isDir: ObjCBool = false
                    if fm.fileExists(atPath: item.path, isDirectory: &isDir), isDir.boolValue {
                        walk(item, depth: depth + 1)
                    }
                }
            }
        }

        for d in dirs { walk(d, depth: 0) }
        return results.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private static func displayName(of bundle: Bundle?, fallback: String) -> String {
        guard let bundle else { return fallback }
        let info = bundle.infoDictionary
        if let s = info?["CFBundleDisplayName"] as? String, !s.isEmpty { return s }
        if let s = info?["CFBundleName"] as? String, !s.isEmpty { return s }
        return fallback
    }
}
