import SwiftUI

@main
struct TaoWorkApp: App {
  @StateObject private var theme = AppTheme.shared

  var body: some Scene {
    WindowGroup {
      RootView()
        .environmentObject(theme)
        .onAppear { XiaoDouServer.shared.start() }
    }
  }
}

/// 读取系统 colorScheme 并同步到主题，保证昼夜模式跟随系统。
struct RootView: View {
  @Environment(\.colorScheme) private var systemScheme
  @EnvironmentObject var theme: AppTheme

  var body: some View {
    ContentView()
      .preferredColorScheme(theme.isDark ? .dark : .light)
      .onAppear { theme.isDark = (systemScheme == .dark) }
      .onChange(of: systemScheme) { scheme in
        theme.isDark = (scheme == .dark)
      }
  }
}
