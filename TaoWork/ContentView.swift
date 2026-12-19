import SwiftUI

/// 宿主壳：三页 TabView + 悬浮玻璃 Dock（自定义 tab bar）。
/// 用 ZStack 把内容页与 Dock 分层，Dock 只覆盖底部安全区，不与内容滚动互相遮挡。
struct ContentView: View {
  @EnvironmentObject var theme: AppTheme
  @State private var selection = 0

  private let titles = ["工作", "娱乐", "我的"]

  var body: some View {
    ZStack(alignment: .bottom) {
      TabView(selection: $selection) {
        WorkView().tag(0)
        EntertainmentView().tag(1)
        ProfileView().tag(2)
      }
      .tabViewStyle(.page(indexDisplayMode: .never))

      GlassDock(selection: $selection, titles: titles, isDark: theme.isDark)
        .frame(height: 56)
        .padding(.horizontal, 24)
        .padding(.bottom, 20)
    }
    .background(theme.canvas.ignoresSafeArea())
  }
}
