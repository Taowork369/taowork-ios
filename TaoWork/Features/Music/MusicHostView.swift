import SwiftUI
import UIKit
import KumoneCore

/// Music 板块宿主壳：完整承载 kumone 的原生 iOS 界面。
/// 视觉与宿主统一：顶部固定导航条（返回 + Music）沿用 TV 板块的 `safeAreaInset` 预留方式，
/// 不压在 kumone 内容之上；强调色由 KumoneCore 的 NativeTheme 统一为宿主 Apple 蓝。
struct MusicHostView: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var chrome: AppChrome
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(spacing: 0) {
      topNavBar
      KumoneRootRepresentable()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .background(theme.canvas.ignoresSafeArea())
    .navigationBarHidden(true)
    .onAppear {
      // 与 TV 板块一致：覆盖期间隐藏宿主主 Dock，避免两套导航叠在一起。
      chrome.setMMDock(true)
      DebugRegistry.shared.register("music.back") { dismiss() }
    }
    .onDisappear { chrome.setMMDock(false) }
  }

  /// 固定顶部导航条：返回 / Music 同层级，44pt 命中区，实色底 + 发丝线（HIG two-layer）。
  private var topNavBar: some View {
    HStack(spacing: 8) {
      Button { dismiss() } label: {
        Image(systemName: "chevron.left")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(theme.primaryText)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("返回上一级")
      .accessibilityIdentifier("music.back")

      Text("Music")
        .font(AppFont.title(.bold))
        .foregroundStyle(theme.primaryText)

      Spacer(minLength: 4)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset - 6)
    .frame(height: 52)
    .background(theme.canvas)
    .overlay(alignment: .bottom) {
      Rectangle()
        .fill(theme.hairline)
        .frame(height: 0.5)
    }
  }
}

/// UIKit → SwiftUI 桥接：kumone 的完整 iOS 根控制器（含首次上游配置、首页/发现/播客、
/// 歌词与播放页、歌单与登录、下载与设置）。
private struct KumoneRootRepresentable: UIViewControllerRepresentable {
  func makeUIViewController(context: Context) -> KumoneRootViewController {
    KumoneRootViewController()
  }

  func updateUIViewController(_ uiViewController: KumoneRootViewController, context: Context) {}
}
