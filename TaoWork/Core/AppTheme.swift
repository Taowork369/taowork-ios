import SwiftUI

/// 全局主题：跟随系统深浅色，强调色单一（Apple 蓝），正文用系统默认字体。
/// 遵循 Apple HIG：颜色只做强调，层级靠字重/字号/灰阶建立。
final class AppTheme: ObservableObject {
  static let shared = AppTheme()

  @Published var isDark: Bool = false

  /// 主背景：浅色 #f5f5f7 / 深色 #000000
  var canvas: Color {
    isDark ? Color(white: 0.0) : Color(red: 0.961, green: 0.961, blue: 0.969)
  }

  /// 面板实色：浅色白 / 深色 #1c1c1e
  var panel: Color {
    isDark ? Color(red: 0.110, green: 0.110, blue: 0.118) : .white
  }

  /// 主文 / 次文
  var primaryText: Color { isDark ? .white : Color(red: 0.114, green: 0.114, blue: 0.122) }
  var secondaryText: Color { isDark ? Color.white.opacity(0.6) : Color(red: 0.431, green: 0.431, blue: 0.451) }

  /// 发丝线
  var hairline: Color { isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07) }

  /// 唯一强调色
  let accent = Color(red: 0.0, green: 0.443, blue: 0.894)

  private init() {}
}
