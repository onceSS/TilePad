import AppKit
import SwiftUI

enum Grid {
    static let cell: CGFloat = 62
    static let gap: CGFloat = 8
    static let stride: CGFloat = cell + gap
    static let blockPadding: CGFloat = 16      // 分组内边距（8×2）
    static let blockHGap: CGFloat = 18         // 分组左右间距
    static let blockVGap: CGFloat = 2          // 分组上下间距
    static let boardPadding: CGFloat = 12      // 画布外边距
}

enum IconCache {
    static let cache = NSCache<NSString, NSImage>()
    static func icon(for path: String) -> NSImage {
        if let img = cache.object(forKey: path as NSString) { return img }
        let img = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(img, forKey: path as NSString)
        return img
    }
}

let blockHeaderH: CGFloat = 18
