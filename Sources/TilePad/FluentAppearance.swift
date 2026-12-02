import FluentUI
import SwiftUI

enum TilePalette {
    static let canvas = FluentTheme.shared.dynamicColor(.background2)
    static let surface = FluentTheme.shared.dynamicColor(.background1Selected)
    static let hover = FluentTheme.shared.dynamicColor(.background4Hover)
    static let secondaryText = FluentTheme.shared.dynamicColor(.foreground2)
    static let body = Font(FluentTheme.shared.typography(.body2))
    static let title = Font(FluentTheme.shared.typography(.title3))
}
