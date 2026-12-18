import Flutter
import UIKit

@UIApplicationMain
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    // 注册原生能力（Vision OCR / 图片 / 企微 / 玻璃 Dock / 玻璃导航栏）
    guard let registrar = self.registrar(forPlugin: "NativeBridge") else {
      return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }
    NativeBridge.register(with: registrar)

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}
