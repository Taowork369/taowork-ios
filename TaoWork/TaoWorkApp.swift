import SwiftUI

@main
struct TaoWorkApp: App {
  // 屏幕方向由 OrientationManager 统一裁决（播放器横屏 / 退出恢复竖屏）。
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
  @StateObject private var theme = AppTheme.shared
  @StateObject private var chrome = AppChrome.shared

  var body: some Scene {
    WindowGroup {
      RootView()
        .environmentObject(theme)
        .environmentObject(chrome)
        .onAppear { XiaoDouServer.shared.start() }
    }
  }
}

/// 外观三态：跟随系统 / 浅色 / 深色。
/// 修复：旧版用 preferredColorScheme + environment colorScheme 的 onChange 互相触发，
/// 形成反馈环，导致深浅色不受控制地来回自动切换。
/// 新版统一由 AppTheme.applyAppearance() 设置 window.overrideUserInterfaceStyle，
/// 只在 mode 真正改变 / App 回到前台时应用一次，不读被污染的 environment colorScheme。
struct RootView: View {
  @EnvironmentObject var theme: AppTheme
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    ContentView()
      .onAppear { theme.applyAppearance() }
      .onChange(of: theme.mode) { _ in theme.applyAppearance() }
      .onChange(of: scenePhase) { phase in
        if phase == .active { theme.applyAppearance() }
      }
  }
}
