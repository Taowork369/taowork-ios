import SwiftUI

/// 悬浮 chrome 的共享状态。
///
/// 设计要点（Kumone + MarcoMovie）：
/// - 不再用 `dockCompact: Bool` 硬切两套组件。只保留一个连续量 `collapseProgress`，
///   0 = 展开（mini player + 三项 Dock），1 = 紧凑（同一玻璃容器内的矮形态）。
/// - 滚动过程中直接写 progress（跟手、不加动画）；滚动停止后由 `settleCollapse()`
///   发一次通知，UIKit 侧用 `UIViewPropertyAnimator(duration: 0.26, dampingRatio: 0.88)`
///   做 MarcoMovie 式落位。
/// - 二级页隐藏同样是一个连续量 `chromeVisibility`，UIKit 侧统一做位移 + 淡出，
///   不再用 `if` 把整个悬浮层从视图树里摘掉。
final class AppChrome: ObservableObject {
  static let shared = AppChrome()

  /// 0 = 展开，1 = 紧凑。普通属性：滚动每帧都写，不触发 SwiftUI 重算。
  private(set) var collapseProgress: CGFloat = 0

  /// 0 = 完全显示，1 = 完全隐藏（二级页）。
  private(set) var chromeVisibility: CGFloat = 0

  /// 二级页 push 计数。>0 时隐藏悬浮 chrome。用计数而非 bool，嵌套时不错乱。
  @Published private(set) var detailDepth: Int = 0
  var chromeHidden: Bool { detailDepth > 0 }

  /// TV 板块使用 mm 同款 Dock 时，隐藏 TaoWork 自己的 Dock。
  /// 返回首页会 clear，两套 UI 不会同时出现。
  @Published private(set) var mmDockActive: Bool = false
  /// mm Dock 自身在详情页也要让位：进出 TV 内二级页时可见性跟随 detailDepth。
  var mmDockVisible: Bool { mmDockActive && detailDepth == 0 }

  /// 兼容旧调用：展开态 = false，紧凑态 = true。
  var dockCompact: Bool {
    get { collapseProgress >= 0.5 }
    set {
      let target: CGFloat = newValue ? 1 : 0
      collapseProgress = target
      NotificationCenter.default.post(
        name: .chromeSettleRequest, object: self,
        userInfo: ["progress": target]
      )
    }
  }

  // MARK: - 滚动连续形变

  /// 首页滚动回调：直接跟手，不产生任何动画（MarcoMovie 120Hz 原则）。
  func updateCollapse(_ raw: CGFloat) {
    let p = max(0, min(raw, 1))
    guard abs(p - collapseProgress) >= 0.001 else { return }
    collapseProgress = p
    NotificationCenter.default.post(
      name: .chromeProgressDidChange, object: self,
      userInfo: ["progress": p]
    )
  }

  /// 滚动停止后一次性落位到 0 或 1，带 spring 动画。
  func settleCollapse() {
    let target: CGFloat = collapseProgress >= 0.5 ? 1 : 0
    collapseProgress = target
    NotificationCenter.default.post(
      name: .chromeSettleRequest, object: self,
      userInfo: ["progress": target]
    )
  }

  // MARK: - 二级页隐藏

  func enterDetail() {
    detailDepth += 1
    applyVisibility()
  }

  func leaveDetail() {
    detailDepth = max(0, detailDepth - 1)
    applyVisibility()
  }

  func resetDetail() {
    detailDepth = 0
    applyVisibility()
  }

  func setMMDock(_ active: Bool) {
    guard mmDockActive != active else { return }
    mmDockActive = active
    applyVisibility()
  }

  private func applyVisibility() {
    // 自有 Dock：进入 TV（mm Dock 接管）或二级页时平滑隐藏。
    let value: CGFloat = (detailDepth > 0 || mmDockActive) ? 1 : 0
    chromeVisibility = value
    NotificationCenter.default.post(
      name: .chromeVisibilityDidChange, object: self,
      userInfo: ["visibility": value]
    )
  }

  private init() {}
}

extension Notification.Name {
  /// userInfo: ["progress": CGFloat]，滚动中逐帧调用，UIKit 侧禁用隐式动画。
  static let chromeProgressDidChange = Notification.Name("tw.v3.chrome.progress")
  /// userInfo: ["progress": CGFloat]，滚动结束，UIKit 侧执行 spring 落位。
  static let chromeSettleRequest = Notification.Name("tw.v3.chrome.settle")
  /// userInfo: ["visibility": CGFloat]，二级页进出。
  static let chromeVisibilityDidChange = Notification.Name("tw.v3.chrome.visibility")
}

/// 二级页统一挂这个 modifier：出现时隐藏悬浮 chrome，消失时恢复。
/// 隐藏/恢复都走连续动画，不再硬切。
struct DetailChromeModifier: ViewModifier {
  @EnvironmentObject var chrome: AppChrome
  func body(content: Content) -> some View {
    content
      .onAppear { chrome.enterDetail() }
      .onDisappear { chrome.leaveDetail() }
  }
}

extension View {
  func hidesFloatingChrome() -> some View {
    modifier(DetailChromeModifier())
  }
}
