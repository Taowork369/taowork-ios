import SwiftUI

/// 屏幕方向统一管理器。
/// 产品硬要求：默认全 App 锁定竖屏；只有系统播放器在确认是横屏资源时，
/// 才临时放开横屏；播放器退出（含拖拽关闭）后必须立刻恢复竖屏，
/// 杜绝「退出播放后整个软件还停在横屏」。
///
/// 实现说明（iOS 15 兼容）：
/// - 由 AppDelegate 的 `supportedInterfaceOrientationsFor` 读取 `mask` 作为方向约束。
/// - iOS 16+ 额外用 `requestGeometryUpdate` 更新 scene 方向偏好（优先级高于 AppDelegate），
///   每次 setMask 都同步更新，保证两个体系始终一致。
/// - iOS 15 用 UIDevice KVC + attemptRotationToDeviceOrientation 触发旋转。
final class OrientationManager: ObservableObject {
  static let shared = OrientationManager()

  @Published private(set) var mask: UIInterfaceOrientationMask = .portrait

  private init() {}

  /// 播放器确认是横屏资源后调用：临时放开右横屏。
  func requestLandscape() {
    apply(.landscapeRight)
  }

  /// 播放器退出 / 关闭时调用：恢复竖屏，避免整个 App 卡在横屏。
  func lockPortrait() {
    apply(.portrait)
  }

  private func apply(_ newMask: UIInterfaceOrientationMask) {
    guard mask != newMask else { return }
    mask = newMask
    DispatchQueue.main.async {
      if #available(iOS 16.0, *) {
        UIApplication.shared.connectedScenes
          .compactMap { $0 as? UIWindowScene }
          .forEach { scene in
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: newMask))
            scene.windows.forEach { $0.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations() }
          }
      } else {
        let raw: Int = newMask == .portrait
          ? UIInterfaceOrientation.portrait.rawValue
          : UIInterfaceOrientation.landscapeRight.rawValue
        UIDevice.current.setValue(raw, forKey: "orientation")
        UIViewController.attemptRotationToDeviceOrientation()
      }
    }
  }
}

/// SwiftUI App 生命周期下的 AppDelegate 桥接：
/// 让屏幕方向由 OrientationManager 统一裁决（见上）。
final class AppDelegate: NSObject, UIApplicationDelegate {
  func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
  ) -> Bool {
    // 调试桥：记录启动时刻、拉起会话追踪与主线程卡死监控。
    DebugBridge.recordLaunch()
    DebugLog.shared.add("launch", "didFinishLaunching")
    SessionTracker.shared.start()
    HangWatch.shared.start()
    return true
  }

  func applicationWillTerminate(_ application: UIApplication) {
    SessionTracker.shared.markCleanExit()
  }

  func application(
    _ application: UIApplication,
    supportedInterfaceOrientationsFor window: UIWindow?
  ) -> UIInterfaceOrientationMask {
    OrientationManager.shared.mask
  }
}
