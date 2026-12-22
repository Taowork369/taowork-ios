import SwiftUI

/// 统一动效语义（Kumone AppAnimation：quick .15 / standard .25 / smooth .35）。
/// 全 App 页面、分组、卡片共用，保证过渡节奏一致，告别「一点动画都没有」。
/// HIG `motion.md`：目的明确、简短、可取消；不为动而动。
enum AppMotion {
  /// 卡片 / 列表项进场：轻微上移 + 淡入。
  static func itemIn(delay: Double = 0) -> Animation {
    .easeOut(duration: DesignToken.Motion.standard).delay(delay)
  }
  /// spring：Kumone GlassTabBar settle（response .35 / damping .82）。
  static var spring: Animation {
    .spring(response: DesignToken.Motion.springResponse,
            dampingFraction: DesignToken.Motion.springDamping)
  }
  /// 大幅位移用的沉稳 spring，回弹更小。
  static var calm: Animation {
    .spring(response: DesignToken.Motion.calmResponse,
            dampingFraction: DesignToken.Motion.calmDamping)
  }
  /// 呼吸 / 微光这类装饰动画：慢、可循环、幅度极小。
  static var shimmer: Animation {
    .easeInOut(duration: 1.8)
  }
}

/// 读取系统「减弱动态效果」开关，让所有自定义动效可被一键关闭。
/// HIG `accessibility.md`：reduce motion 时去掉缩放、位移与闪烁，仅保留淡入。
private struct ReduceMotionReader: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduce
  let onChange: (Bool) -> Void
  func body(content: Content) -> some View {
    content.onAppear { onChange(reduce) }.onChange(of: reduce) { onChange($0) }
  }
}

/// 进场动画：内容首次出现时从下方淡入，可用 delay 做 stagger。
/// 纯 SwiftUI、iOS 15 兼容；一次触发，切 tab 再回来不重复播放。
/// reduce motion 下退化为纯淡入，不做位移。
struct AppearIn: ViewModifier {
  var delay: Double = 0
  var distance: CGFloat = 14
  @State private var shown = false
  @State private var reduce = false

  func body(content: Content) -> some View {
    content
      .opacity(shown ? 1 : 0)
      .offset(y: shown ? 0 : (reduce ? 0 : distance))
      .modifier(ReduceMotionReader { reduce = $0 })
      .onAppear {
        guard !shown else { return }
        withAnimation(AppMotion.itemIn(delay: delay)) { shown = true }
      }
  }
}

extension View {
  func appearIn(delay: Double = 0, distance: CGFloat = 14) -> some View {
    modifier(AppearIn(delay: delay, distance: distance))
  }
}

/// 卡片按压缩放：原生触控反馈，按下轻微缩小 + 降透明。
/// reduce motion 下只保留轻微透明度变化，不缩放。
struct PressableCard: ButtonStyle {
  var scale: CGFloat = 0.97
  @Environment(\.accessibilityReduceMotion) private var reduce

  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .scaleEffect(configuration.isPressed && !reduce ? scale : 1)
      .opacity(configuration.isPressed ? 0.86 : 1)
      .animation(.easeInOut(duration: DesignToken.Motion.quick), value: configuration.isPressed)
  }
}

/// 活体呼吸：用于「服务运行中」等状态点，慢速、低幅度，reduce motion 下静止。
struct Breathing: ViewModifier {
  @Environment(\.accessibilityReduceMotion) private var reduce
  @State private var active = false
  var scale: CGFloat = 1.12
  func body(content: Content) -> some View {
    content
      .scaleEffect(active && !reduce ? scale : 1)
      .animation(reduce ? nil : AppMotion.shimmer.repeatForever(autoreverses: true), value: active)
      .onAppear { active = true }
  }
}

extension View {
  func breathing(scale: CGFloat = 1.12) -> some View {
    modifier(Breathing(scale: scale))
  }
}
