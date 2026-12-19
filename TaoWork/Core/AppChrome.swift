import SwiftUI

/// 悬浮 chrome 的共享状态：由首页滚动位置驱动，ContentView 据此切换 Dock/Player 形态。
/// 展开态：宽 mini player + 三项 Dock；紧凑态：首页图标 + 紧凑播放条 + 搜索图标。
final class AppChrome: ObservableObject {
  static let shared = AppChrome()

  @Published var dockCompact: Bool = false

  /// 二级页 push 计数。>0 时隐藏悬浮 chrome（二级页有返回按钮，不需要底部 dock，
  /// 且 mini player 目前是占位，浮在二级页只遮挡按钮）。用计数而非 bool，
  /// 保证「二级页再 push 三级页」嵌套时状态不错乱。
  @Published private(set) var detailDepth: Int = 0
  var chromeHidden: Bool { detailDepth > 0 }

  func enterDetail() { detailDepth += 1 }
  func leaveDetail() { detailDepth = max(0, detailDepth - 1) }
  func resetDetail() { detailDepth = 0 }

  private init() {}
}

/// 二级页统一挂这个 modifier：出现时隐藏悬浮 chrome，消失时恢复。
/// 用法：在二级页 body 最外层 `.modifier(DetailChromeModifier())`。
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
