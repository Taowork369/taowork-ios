import SwiftUI

/// 宿主壳：三页 TabView（首页 / 我的 / 搜索）+ 悬浮玻璃 Dock + 占位 mini player。
/// 形态切换（Kumone 图1→图2）：
/// - 展开态：宽 mini player + 三项 Dock（首页/我的/搜索）
/// - 紧凑态（首页滚动后）：首页图标 + 紧凑播放条 + 搜索图标，其余 tab 收起
/// 玻璃只在悬浮功能层，内容层实色（HIG `liquid-glass.md › The two layers`）。
struct ContentView: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var chrome: AppChrome
  @State private var selection = 0

  private let titles = ["首页", "我的", "搜索"]
  private let symbols = ["house", "person", "magnifyingglass"]

  var body: some View {
    ZStack(alignment: .bottom) {
      TabView(selection: $selection) {
        HomeView().tag(0)
        ProfileView().tag(1)
        SearchView().tag(2)
      }
      .tabViewStyle(.page(indexDisplayMode: .never))

      // 二级页 push 后隐藏全部悬浮 chrome：二级页有自己的返回按钮，
      // mini player 是占位，浮在二级页只会遮挡底部按钮操作。
      if !chrome.chromeHidden {
        // 紧凑态只在首页（selection==0）且滚动触发时出现。
        if chrome.dockCompact && selection == 0 {
          CompactDock(
            onHome: { selection = 0 },
            onSearch: { selection = 2 }
          )
          .padding(.horizontal, DesignToken.Layout.dockMargin)
          .padding(.bottom, 8)
          .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
          VStack(spacing: 8) {
            MiniPlayer()
            GlassDock(selection: $selection, titles: titles, symbols: symbols, isDark: theme.isDark)
              .frame(height: DesignToken.Layout.dockHeight)
          }
          .padding(.horizontal, DesignToken.Layout.dockMargin)
          .padding(.bottom, 8)
          .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
    }
    .background(theme.canvas.ignoresSafeArea())
    .onChange(of: selection) { _ in
      // 离开首页时恢复展开态，避免紧凑态残留到其他 tab。
      if selection != 0 && chrome.dockCompact {
        chrome.dockCompact = false
      }
      // 切 tab 时清掉二级页计数，防止 pop 动画期间 chrome 状态残留。
      chrome.resetDetail()
    }
  }
}
