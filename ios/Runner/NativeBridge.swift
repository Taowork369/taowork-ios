import Foundation
import UIKit
import Vision
import Flutter
import Photos

/// 原生能力桥：Vision OCR、图片保存到相册、剪贴板图片、企微跳转、玻璃 Dock。
/// 所有 Flutter 侧调用都通过 com.taowork/native 这个 MethodChannel。
final class NativeBridge: NSObject, FlutterPlugin, FlutterStreamHandler {

  static let channelName = "com.taowork/native"
  static let dockChannelName = "com.taowork/glass_dock"

  private var dockSink: FlutterEventSink?
  private var dockView: GlassDockPlatformView?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = NativeBridge()
    registrar.addMethodCallDelegate(instance, channel: FlutterMethodChannel(
      name: channelName, binaryMessenger: registrar.messenger()))

    let dock = FlutterEventChannel(
      name: dockChannelName + "/events", binaryMessenger: registrar.messenger())
    dock.setStreamHandler(instance)

    registrar.register(
      GlassDockFactory(messenger: registrar.messenger()),
      withId: dockChannelName)

    let navEvents = FlutterEventChannel(
      name: GlassNavConstants.channelName + "/events",
      binaryMessenger: registrar.messenger())
    navEvents.setStreamHandler(NavEventRelay.shared)
    registrar.register(
      GlassNavigationBarFactory(messenger: registrar.messenger()),
      withId: GlassNavConstants.channelName)
  }

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    dockSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    dockSink = nil
    return nil
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "recognizeText":
      recognizeText(call, result)
    case "saveImageToPhotos":
      saveImageToPhotos(call, result)
    case "copyImagesToClipboard":
      copyImagesToClipboard(call, result)
    case "openWeCom":
      openWeCom(result)
    case "isWeComInstalled":
      let ok = UIApplication.shared.canOpenURL(URL(string: "wxwork://")!)
      result(ok)
    case "dockTap":
      // 原生 Dock 点击回传 Flutter（index）
      if let index = call.arguments as? Int {
        dockSink?(index)
      }
      result(nil)
    case "navAction":
      // 原生玻璃导航栏右侧按钮回传 Flutter（主题切换等）
      if let action = call.arguments as? String {
        NavEventRelay.shared.send(action)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  // MARK: - Vision 文字识别

  private func recognizeText(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let path = args["path"] as? String else {
      result(FlutterError(code: "BAD_ARGS", message: "path required", details: nil))
      return
    }
    guard let image = UIImage(contentsOfFile: path), let cg = image.cgImage else {
      result(FlutterError(code: "NO_IMAGE", message: "cannot load image", details: nil))
      return
    }

    let request = VNRecognizeTextRequest { req, error in
      guard error == nil, let observations = req.results as? [VNRecognizedTextObservation] else {
        result([])
        return
      }
      var items: [[String: Any]] = []
      for obs in observations {
        guard let candidate = obs.topCandidates(1).first else { continue }
        let box = obs.boundingBox
        items.append([
          "text": candidate.string,
          "confidence": candidate.confidence,
          "x": box.minX,
          "y": box.minY,
          "w": box.width,
          "h": box.height,
        ])
      }
      result(items)
    }
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    if let langs = (call.arguments as? [String: Any])?["languages"] as? [String], !langs.isEmpty {
      request.recognitionLanguages = langs
    }

    let handler = VNImageRequestHandler(cgImage: cg, options: [:])
    DispatchQueue.global(qos: .userInitiated).async {
      do {
        try handler.perform([request])
      } catch {
        DispatchQueue.main.async { result([]) }
      }
    }
  }

  // MARK: - 图片保存到相册

  private func saveImageToPhotos(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let path = args["path"] as? String,
          let image = UIImage(contentsOfFile: path) else {
      result(false)
      return
    }
    // Info.plist 需声明 NSPhotoLibraryAddUsageDescription
    PHPhotoLibrary.shared().performChanges({
      PHAssetChangeRequest.creationRequestForAsset(from: image)
    }) { success, _ in
      DispatchQueue.main.async { result(success) }
    }
  }

  // MARK: - 复制图片到剪贴板（企微粘贴用）

  private func copyImagesToClipboard(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let paths = args["paths"] as? [String] else {
      result(false)
      return
    }
    var images: [UIImage] = []
    for p in paths {
      if let img = UIImage(contentsOfFile: p) { images.append(img) }
    }
    guard !images.isEmpty else { result(false); return }
    UIPasteboard.general.images = images
    result(true)
  }

  // MARK: - 企业微信 / 微信跳转

  private func openWeCom(_ result: @escaping FlutterResult) {
    let candidates = ["wxwork://", "weixin://"]
    for s in candidates {
      if let url = URL(string: s), UIApplication.shared.canOpenURL(url) {
        UIApplication.shared.open(url, options: [:]) { ok in result(ok) }
        return
      }
    }
    result(false)
  }
}
