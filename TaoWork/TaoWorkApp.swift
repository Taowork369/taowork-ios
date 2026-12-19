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
/// - 跟随系统时不设置 preferredColorScheme（让系统配色原样透传）；
/// - 手动模式才强制 preferredColorScheme，并把实际深浅写回 theme.isDark 供 UI 取色。
struct RootView: View {
  @Environment(\.colorScheme) private var systemScheme
  @EnvironmentObject var theme: AppTheme

  private var preferred: ColorScheme? {
    switch theme.mode {
    case .system: return nil
    case .light: return .light
    case .dark: return .dark
    }
  }

  var body: some View {
    ContentView()
      .preferredColorScheme(preferred)
      .onAppear { sync() }
      .onChange(of: systemScheme) { _ in sync() }
      .onChange(of: theme.mode) { _ in sync() }
  }

  private func sync() {
    theme.isDark = theme.resolve(systemIsDark: (systemScheme == .dark))
  }
}
