import SwiftUI

/// 外观模式：跟随系统 / 手动浅色 / 手动深色。
/// 说明：Apple HIG `dark-mode.md › Best practices` 建议避免 App 内独立外观开关；
/// 这里按用户明确要求保留手动切换，默认跟随系统，且只提供三态不增加额外主题。
enum AppearanceMode: Int, CaseIterable, Identifiable {
  case system = 0
  case light = 1
  case dark = 2

  var id: Int { rawValue }

  var title: String {
    switch self {
    case .system: return "跟随系统"
    case .light: return "浅色"
    case .dark: return "深色"
    }
  }

  var symbol: String {
    switch self {
    case .system: return "circle.lefthalf.filled"
    case .light: return "sun.max.fill"
    case .dark: return "moon.fill"
    }
  }
}

/// 设计 token。数值来源见每处注释：
/// - Kumone `Sources/Kumone/DesignSystem/Theme.swift`（卡片 160、shelf 206/160、section 20）
/// - Apple HIG `typography.md › Specifications`（iOS 默认 17pt / 最小 11pt）
/// - Apple HIG `accessibility.md`（触控目标 44×44pt）
/// - Apple HIG `color.md › Liquid Glass color`（单一强调色，标签单色）
enum DesignToken {
  enum Radius {
    static let badge: CGFloat = 4
    static let small: CGFloat = 6
    static let standard: CGFloat = 8
    static let large: CGFloat = 12
    static let panel: CGFloat = 20
  }

  enum Layout {
    /// 页面左右安全边距，Kumone contentInset = 24。
    static let contentInset: CGFloat = 20
    /// 分区之间的间距，Kumone iOS sectionSpacing = 20。
    static let sectionSpacing: CGFloat = 20
    /// 分区标题到卡片的间距，Kumone sectionHeaderSpacing = 10。
    static let sectionHeaderSpacing: CGFloat = 10
    /// shelf 卡片宽度，Kumone cardSize = 160。
    static let cardSize: CGFloat = 160
    /// 入口卡（报数/工时）宽度，比普通卡片略宽。
    static let entryCardWidth: CGFloat = 176
    /// 封面 shelf 行高（封面 + 标题 + 副标题），Kumone coverShelfHeight = 206。
    static let coverShelfHeight: CGFloat = 206
    /// 歌手圆形 shelf 行高，Kumone artistShelfHeight = 160。
    static let artistShelfHeight: CGFloat = 160
    /// 悬浮 Dock 高度：56pt 内容 + 2×4pt inset = 64（Kumone FloatingChrome.tabBarHeight）。
    static let dockHeight: CGFloat = 64
    /// 占位 mini player 高度，Kumone miniPlayerHeight = 52。
    static let miniPlayerHeight: CGFloat = 52
    /// Dock 距屏幕左右边距，Kumone horizontalMargin = 12。
    static let dockMargin: CGFloat = 12
    /// 内容需要为悬浮 chrome 预留的底部空间。
    static func clearance(hasMiniPlayer: Bool) -> CGFloat {
      hasMiniPlayer ? 132 : 80
    }
    /// 最小触控目标，HIG accessibility.md：44×44pt。
    static let minTouchTarget: CGFloat = 44
  }

  enum Typography {
    /// 大标题：iOS Large Title 34pt regular，这里用 semibold 增强品牌感。
    static let largeTitle: CGFloat = 34
    /// 分区标题：iOS Title 2 22pt。
    static let sectionTitle: CGFloat = 20
    /// 正文：iOS Body 17pt（HIG 默认）。
    static let body: CGFloat = 17
    /// 脚注：iOS Footnote 13pt（高于 11pt 下限）。
    static let footnote: CGFloat = 13
    /// 卡片副标题 / Dock 标签：Kumone 10pt semibold，HIG 下限 11pt，取 11。
    static let caption: CGFloat = 11
  }

  enum Motion {
    /// Kumone AppAnimation：quick 0.15 / standard 0.25 / smooth 0.35。
    static let quick = 0.15
    static let standard = 0.25
    static let smooth = 0.35
    /// Kumone GlassTabBar settle spring：response 0.35, damping 0.82。
    static let springResponse = 0.35
    static let springDamping = 0.82
  }
}

/// 全局主题：语义色适配深浅色，强调色单一（Apple 蓝）。
/// 品牌色只用于选中态与主要操作（`color.md › Liquid Glass color`）。
final class AppTheme: ObservableObject {
  static let shared = AppTheme()

  /// 外观模式持久化键。默认跟随系统。
  private static let modeKey = "tw.v3.appearance.mode"

  @Published var mode: AppearanceMode {
    didSet { UserDefaults.standard.set(mode.rawValue, forKey: Self.modeKey) }
  }

  /// 当前实际是否深色：由 RootView 根据 mode + 系统 colorScheme 计算后写回。
  @Published var isDark: Bool = false

  private init() {
    let raw = UserDefaults.standard.integer(forKey: Self.modeKey)
    self.mode = AppearanceMode(rawValue: raw) ?? .system
  }

  /// 根据系统配色与用户模式，算出实际生效的深浅色。
  func resolve(systemIsDark: Bool) -> Bool {
    switch mode {
    case .system: return systemIsDark
    case .light: return false
    case .dark: return true
    }
  }

  // MARK: - 语义色（深浅两套）

  /// 内容层底色。浅色 #f5f5f7 / 深色 #000（Kumone 用 systemBackground，这里保持纯黑沉浸）。
  var canvas: Color {
    isDark ? Color(white: 0.0) : Color(red: 0.961, green: 0.961, blue: 0.969)
  }

  /// 抬起的面板色。深色用 elevated（#1c1c1e），浅色纯白。
  var panel: Color {
    isDark ? Color(red: 0.110, green: 0.110, blue: 0.118) : .white
  }

  /// 次级填充：深色 #2c2c2e / 浅色 #f2f2f7。
  var secondaryFill: Color {
    isDark ? Color(red: 0.173, green: 0.173, blue: 0.180) : Color(red: 0.949, green: 0.949, blue: 0.969)
  }

  /// 主文 / 次文 / 三级文字（系统语义色等价）。
  var primaryText: Color { isDark ? .white : Color(red: 0.114, green: 0.114, blue: 0.122) }
  var secondaryText: Color { isDark ? Color.white.opacity(0.62) : Color(red: 0.431, green: 0.431, blue: 0.451) }
  var tertiaryText: Color { isDark ? Color.white.opacity(0.38) : Color(red: 0.60, green: 0.60, blue: 0.62) }

  /// 发丝线。
  var hairline: Color { isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07) }

  /// 唯一强调色：Apple 系统蓝 #007AFF。
  /// 说明：HIG tokens 指出 #007aff 配白字对比度约 4.02:1，仅用于图标/选中态，不承载白字。
  let accent = Color(red: 0.0, green: 0.478, blue: 1.0)

  /// 入口卡渐变（克制：低饱和，冷暖各一）。
  var reportGradient: [Color] {
    isDark
      ? [Color(red: 0.95, green: 0.55, blue: 0.28), Color(red: 0.78, green: 0.32, blue: 0.16)]
      : [Color(red: 1.0, green: 0.72, blue: 0.42), Color(red: 0.94, green: 0.46, blue: 0.22)]
  }
  var shiftGradient: [Color] {
    isDark
      ? [Color(red: 0.28, green: 0.72, blue: 0.52), Color(red: 0.12, green: 0.48, blue: 0.34)]
      : [Color(red: 0.42, green: 0.84, blue: 0.62), Color(red: 0.16, green: 0.62, blue: 0.42)]
  }
}
