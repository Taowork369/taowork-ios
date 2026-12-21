import SwiftUI

@main
struct TaoWorkApp: App {
  // 屏幕方向由 OrientationManager 统一裁决（播放器横屏 / 退出恢复竖屏）。
  @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
  @StateObject private var theme = AppTheme.shared
  @StateObject private var chrome = AppChrome.shared
  @StateObject private var router = XiaoDouRouter.shared

  var body: some Scene {
    WindowGroup {
      RootView()
        .environmentObject(theme)
        .environmentObject(chrome)
        .environmentObject(router)
        .onAppear {
          // 启动止血：首帧渲染（缓存解码 + 首页 body）完成后再拉起小豆服务与跨网中继。
          // 之前在 onAppear 同步 start()，socket 绑定 + 长轮询握手与首页加载抢占主线程，
          // 造成启动黑屏数秒、进入后短暂卡死。延迟到后台 + 首屏后启动，UI 不再被拖住。
          DispatchQueue.global(qos: .utility).async {
            XiaoDouServer.shared.start()
          }
          DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            RelayClient.shared.start()
            // 静音音频保活：退后台/锁屏后进程不被挂起，小豆中继继续在线。
            BackgroundKeeper.shared.start()
          }
        }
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
  @Environment(\.colorScheme) private var colorScheme

  var body: some View {
    ContentView()
      .onAppear {
        theme.applyAppearance()
        // 调试桥：首帧出现时刻，供 perf.launchMs 计算。
        DebugBridge.recordFirstAppear()
      }
      .onChange(of: theme.mode) { _ in theme.applyAppearance() }
      // 跟随系统时，系统外观切换要实时刷新 isDark（进而刷新 Dock 玻璃材质）。
      // 只在 .system 模式响应：手动浅/深模式下 colorScheme 变化是 override 的结果，
      // 再写回会造成反馈环，所以这里显式过滤，避免旧版"不受控制自动切换"的问题。
      .onChange(of: colorScheme) { _ in
        if theme.mode == .system { theme.applyAppearance() }
      }
      .onChange(of: scenePhase) { phase in
        if phase == .active {
          theme.applyAppearance()
          RelayClient.shared.reconnect()
          BackgroundKeeper.shared.start()
          SessionTracker.shared.markActive()
        } else if phase == .background {
          // 后台保活：不再暂停中继，交给静音音频保活 + 20s 长轮询，锁屏后仍可执行小豆指令。
          BackgroundKeeper.shared.start()
          RelayClient.shared.setAppInBackground(true)
          SessionTracker.shared.markBackground()
        }
        // .inactive 只是瞬时失活（控制中心、来电弹窗等），不暂停中继。
      }
  }
}
