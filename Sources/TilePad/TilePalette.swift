import AppKit
import FluentUI
import SwiftUI

/// TilePad 的自定义色板。
///
/// 亮色：画布 `#E4E4E4`、磁贴与列表选中 `#EFEFEF`、磁贴 / 字母键悬停高亮边 `#F7F7F7`。
/// 暗色沿用相同的层次关系：画布最深，磁贴略亮，高亮边再亮一档。
enum TilePalette {
    /// 窗口与画布背景。
    static let canvasNSColor = NSColor.tileDynamic(light: 0xE4E4E4, dark: 0x1F1F1F)
    static let canvas = Color(nsColor: canvasNSColor)
    /// 磁贴底色，同时用于列表行的悬停 / 选中。
    static let surface = Color(nsColor: NSColor.tileDynamic(light: 0xEFEFEF, dark: 0x2B2B2B))
    /// 磁贴、字母键悬停或按下时的边缘高亮。
    static let highlight = Color(nsColor: NSColor.tileDynamic(light: 0xF7F7F7, dark: 0x454545))

    static let secondaryText = FluentTheme.shared.dynamicColor(.foreground2)
    static let body = Font(FluentTheme.shared.typography(.body2))
    static let title = Font(FluentTheme.shared.typography(.title3))
}

extension NSColor {
    /// 生成随浅色 / 深色外观自动切换的不透明颜色。
    static func tileDynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return NSColor(tileHex: isDark ? dark : light)
        }
    }

    convenience init(tileHex hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
