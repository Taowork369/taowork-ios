import SwiftUI
import UIKit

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
    /// 大卡片 / 入口卡的柔和圆角，配合 continuous 曲线更接近系统观感。
    static let card: CGFloat = 22
  }

  enum Layout {
    /// 页面左右安全边距（HIG layout.md › Guides and safe areas：标准 24pt 边距）。
    static let contentInset: CGFloat = 24
    /// 分区之间的留白：负空间区分不同内容分组（HIG layout.md › Visual hierarchy）。
    static let sectionSpacing: CGFloat = 34
    /// 分区标题到卡片的间距。
    static let sectionHeaderSpacing: CGFloat = 16
    /// 横向 shelf 卡片间距：给每张封面足够呼吸空间（HIG collections.md › Best practices）。
    static let shelfSpacing: CGFloat = 22
    /// shelf 卡片宽度：由 160 缩至 138，让首页更疏朗、同类卡片更多留白。
    static let cardSize: CGFloat = 138
    /// 影视海报标准比例 2:3（宽:高 = 0.667）。所有影片封面统一按此比例裁切，
    /// 避免正方形拉伸导致「封面不规范」（HIG：保持素材原始宽高比）。
    static let posterAspect: CGFloat = 2.0 / 3.0
    /// 按卡片宽度推算海报高度。
    static func posterHeight(width: CGFloat) -> CGFloat { width / posterAspect }
    /// 入口卡宽度，随卡片整体缩小并保持略宽于普通卡片。
    static let entryCardWidth: CGFloat = 156
    /// 封面 shelf 行高（封面 + 标题 + 副标题）。
    static let coverShelfHeight: CGFloat = 192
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
    /// 更沉稳的 spring，用于大幅位移，减少回弹（HIG motion.md：brief and precise）。
    static let calmResponse = 0.42
    static let calmDamping = 0.9
  }
}

/// 语义字体：Dynamic Type 友好（HIG `typography.md › Supporting Dynamic Type`）。
/// - 品牌字与标题用 SF Pro Rounded，亲和、年轻，与圆角内容层呼应；
/// - 正文与说明用系统默认 SF Pro，保证小字号可读性；
/// - 不再把字号写死，系统放大字号时布局随之成长。
enum AppFont {
  // 注意：`.system(_:design:weight:)` 是 iOS 16+ API；项目部署目标 iOS 15，
  // 因此改用 iOS 14+ 的 `.system(_:design:)` 再链式 `.weight(_:)`。
  static func hero(_ weight: Font.Weight = .semibold) -> Font {
    .system(.largeTitle, design: .rounded).weight(weight)
  }
  static func title(_ weight: Font.Weight = .semibold) -> Font {
    .system(.title2, design: .rounded).weight(weight)
  }
  static func section(_ weight: Font.Weight = .semibold) -> Font {
    .system(.headline, design: .rounded).weight(weight)
  }
  static func body(_ weight: Font.Weight = .regular) -> Font {
    .system(.body, design: .default).weight(weight)
  }
  static func callout(_ weight: Font.Weight = .regular) -> Font {
    .system(.footnote, design: .default).weight(weight)
  }
  static func micro(_ weight: Font.Weight = .semibold) -> Font {
    .system(.caption2, design: .default).weight(weight)
  }
}

/// 全局主题：语义色适配深浅色，强调色单一（Apple 蓝）。
/// 品牌色只用于选中态与主要操作（`color.md › Liquid Glass color`）；
/// 极光色仅存在于内容层氛围与标题点缀（`branding.md`：把品牌色放进内容层）。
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

  /// 权威外观应用：直接设置 window.overrideUserInterfaceStyle，
  /// 不再依赖 preferredColorScheme + environment colorScheme 的 onChange 反馈环
  /// （那个反馈环会导致深浅色不受控制地来回自动切换）。
  /// - 跟随系统：override = .unspecified，isDark 取系统真实 trait。
  /// - 手动浅/深：override 固定，isDark 直接由 mode 决定。
  func applyAppearance() {
    let style: UIUserInterfaceStyle
    switch mode {
    case .system: style = .unspecified
    case .light:  style = .light
    case .dark:   style = .dark
    }
    // 先写 override，再读系统 trait：系统模式下才能拿到未被 override 影响的真实外观。
    for scene in UIApplication.shared.connectedScenes {
      guard let ws = scene as? UIWindowScene else { continue }
      for window in ws.windows where window.overrideUserInterfaceStyle != style {
        window.overrideUserInterfaceStyle = style
      }
    }
    let systemDark = Self.systemIsDark()
    let resolved = resolve(systemIsDark: systemDark)
    if isDark != resolved { isDark = resolved }
  }

  /// 读取系统真实外观（用 UIScreen 的 trait，不受单个 window override 影响）。
  static func systemIsDark() -> Bool {
    if let scene = UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene })
        .first(where: { $0.activationState == .foregroundActive }) {
      return scene.traitCollection.userInterfaceStyle == .dark
    }
    return UIScreen.main.traitCollection.userInterfaceStyle == .dark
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
  /// 三级文字从原来的 0.38/0.60 提升，浅色约 4.7:1、深色约 5.2:1，
  /// 满足 HIG `accessibility.md` 对 ≤17pt 文本 4.5:1 的要求。
  var primaryText: Color { isDark ? .white : Color(red: 0.114, green: 0.114, blue: 0.122) }
  var secondaryText: Color { isDark ? Color.white.opacity(0.68) : Color(red: 0.40, green: 0.40, blue: 0.42) }
  // 深色 0.62 白叠在 secondaryFill(#2c2c2e) 上实测 ≈5.3:1，满足 ≤17pt 文本 4.5:1。
  var tertiaryText: Color { isDark ? Color.white.opacity(0.62) : Color(white: 0.43) }

  /// 发丝线。
  var hairline: Color { isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.07) }

  /// 唯一强调色：Apple 系统蓝 #007AFF。
  /// 说明：HIG tokens 指出 #007aff 配白字对比度约 4.02:1，仅用于图标/选中态，不承载白字。
  let accent = Color(red: 0.0, green: 0.478, blue: 1.0)

  /// 承载白字的强调填充色 #0071EC（白字对比度 4.59:1，满足 4.5:1）。
  /// accent 仅用于图标/选中描边；凡「白字压在蓝底」的胶囊/按钮一律用 accentFill。
  let accentFill = Color(red: 0.0, green: 113.0 / 255.0, blue: 236.0 / 255.0)

  // MARK: - 品牌表达（只在内容层，克制）

  /// 极光渐变：靛蓝 → 品红 → 暖橙，用于首页顶部氛围光与字标点缀。
  /// 低饱和、只用小面积，避免与强调蓝争夺注意力（HIG `branding.md`）。
  var aurora: [Color] {
    isDark
      ? [Color(red: 0.36, green: 0.36, blue: 0.84),
         Color(red: 0.72, green: 0.38, blue: 0.80),
         Color(red: 0.92, green: 0.55, blue: 0.36)]
      : [Color(red: 0.42, green: 0.45, blue: 0.92),
         Color(red: 0.76, green: 0.44, blue: 0.86),
         Color(red: 0.98, green: 0.64, blue: 0.40)]
  }

  /// 字标高亮色（"·" 与关键数字），取极光中段，深浅各校一次对比。
  var brandTint: Color {
    isDark ? Color(red: 0.66, green: 0.56, blue: 0.98) : Color(red: 0.42, green: 0.36, blue: 0.86)
  }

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

/// 屏幕几何：用于「完全沉浸」页面。
/// mm 的 HomeViewController 把 collectionView 顶边约束到 `view.topAnchor` 且
/// `contentInsetAdjustmentBehavior = .never`，内容从 y=0 开始，状态栏图标区照样显示海报/极光；
/// 只有文字控件自己按 safeArea 内缩。SwiftUI 侧用 `.ignoresSafeArea(edges: .top)` + 这里的内缩实现同一效果。
enum ScreenMetrics {
  static var topSafeInset: CGFloat {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let top = scenes.flatMap { $0.windows }.map { $0.safeAreaInsets.top }.max() ?? 0
    return top > 0 ? top : (UIDevice.current.userInterfaceIdiom == .pad ? 24 : 44)
  }
}
