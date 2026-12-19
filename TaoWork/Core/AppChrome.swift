import SwiftUI

/// 悬浮 chrome 的共享状态：由首页滚动位置驱动，ContentView 据此切换 Dock/Player 形态。
/// 展开态：宽 mini player + 三项 Dock；紧凑态：首页图标 + 紧凑播放条 + 搜索图标。
final class AppChrome: ObservableObject {
  static let shared = AppChrome()

  @Published var dockCompact: Bool = false

  private init() {}
}
