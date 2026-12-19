import Foundation
import Darwin
import UIKit
import AVKit
import Vision
import Flutter
import Photos
import UniformTypeIdentifiers

/// 原生能力桥：Vision OCR、图片保存到相册、剪贴板图片、企微跳转、玻璃 Dock。
/// 所有 Flutter 侧调用都通过 com.taowork/native 这个 MethodChannel。
final class NativeBridge: NSObject, FlutterPlugin {

  static let channelName = "com.taowork/native"
  static let dockChannelName = "com.taowork/glass_dock"
  static let systemPlayerEventsName = "com.taowork/system_player/events"

  private var dockView: GlassDockPlatformView?
  private var textPickerDelegate: TextFilePickerDelegate?
  private var systemPlayer: SystemPlayerViewController?

  static func register(with registrar: FlutterPluginRegistrar) {
    let instance = NativeBridge()
    registrar.addMethodCallDelegate(instance, channel: FlutterMethodChannel(
      name: channelName, binaryMessenger: registrar.messenger()))

    let dock = FlutterEventChannel(
      name: dockChannelName + "/events", binaryMessenger: registrar.messenger())
    dock.setStreamHandler(DockEventRelay.shared)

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

    let playerEvents = FlutterEventChannel(
      name: systemPlayerEventsName, binaryMessenger: registrar.messenger())
    playerEvents.setStreamHandler(SystemPlayerEventRelay.shared)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "recognizeText":
      recognizeText(call, result)
    case "saveImageToPhotos":
      saveImageToPhotos(call, result)
    case "openWeCom":
      openWeCom(result)
    case "isWeComInstalled":
      let ok = UIApplication.shared.canOpenURL(URL(string: "wxwork://")!)
      result(ok)
    case "decodeText":
      decodeText(call, result)
    case "deviceCapabilities":
      deviceCapabilities(result)
    case "openSystemPlayer":
      openSystemPlayer(call, result)
    case "closeSystemPlayer":
      closeSystemPlayer(result)
    case "pickTextFile":
      pickTextFile(result)
    case "dockTap":
      // 兼容旧调用：统一转发到 Dock 自己的事件流。
      if let num = call.arguments as? NSNumber {
        DockEventRelay.shared.send(num.intValue)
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

  // MARK: - 文件导入（订阅配置 / M3U）

  private func pickTextFile(_ result: @escaping FlutterResult) {
    let delegate = TextFilePickerDelegate(result: result)
    textPickerDelegate = delegate
    let picker = UIDocumentPickerViewController(
      forOpeningContentTypes: [UTType.json, UTType.plainText, UTType.text],
      asCopy: true)
    picker.delegate = delegate
    picker.allowsMultipleSelection = false
    guard let presenter = Self.topViewController() else {
      result(nil)
      return
    }
    presenter.present(picker, animated: true)
  }

  private static func topViewController() -> UIViewController? {
    var vc = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
      .first(where: { $0.isKeyWindow })?.rootViewController
    while let presented = vc?.presentedViewController {
      vc = presented
    }
    return vc
  }

  // MARK: - 设备能力（用于屏蔽当前机型不支持的播放格式）

  private func deviceCapabilities(_ result: @escaping FlutterResult) {
    let system = UIDevice.current.systemVersion
    let major = Int(system.split(separator: ".").first ?? "0") ?? 0
    var size: Int = 0
    sysctlbyname("hw.machine", nil, &size, nil, 0)
    var buffer = [CChar](repeating: 0, count: max(size, 1))
    sysctlbyname("hw.machine", &buffer, &size, nil, 0)
    let machine = String(cString: buffer)
    #if targetEnvironment(simulator)
    let physical = false
    #else
    let physical = true
    #endif
    result([
      "systemVersion": system,
      "systemMajor": major,
      "machine": machine,
      "model": UIDevice.current.model,
      "physical": physical,
    ])
  }

  // MARK: - 系统播放器（AVPlayerViewController）

  private func openSystemPlayer(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let urlString = args["url"] as? String,
          let url = URL(string: urlString) else {
      result(false)
      return
    }
    // 若上一次调用尚未关闭，先静默释放，避免多个播放器叠加。
    if systemPlayer != nil {
      systemPlayer?.onDismiss = nil
      systemPlayer?.dismiss(animated: false)
      systemPlayer = nil
    }
    let item = AVPlayerItem(url: url)
    let player = AVPlayer(playerItem: item)
    let controller = SystemPlayerViewController()
    controller.player = player
    controller.modalPresentationStyle = .fullScreen
    controller.showsPlaybackControls = true

    if let ms = (args["positionMs"] as? NSNumber)?.int64Value, ms > 0 {
      let time = CMTime(value: ms, timescale: 1000)
      item.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
        DispatchQueue.main.async { player.play() }
      }
    } else {
      player.play()
    }

    controller.onDismiss = { [weak self] positionMs in
      SystemPlayerEventRelay.shared.send([
        "closed": true,
        "positionMs": positionMs,
      ])
      self?.systemPlayer = nil
    }
    systemPlayer = controller

    guard let presenter = Self.topViewController() else {
      result(false)
      return
    }
    presenter.present(controller, animated: true) {
      result(true)
    }
  }

  private func closeSystemPlayer(_ result: @escaping FlutterResult) {
    guard let controller = systemPlayer else {
      result(false)
      return
    }
    controller.dismiss(animated: true) {
      result(true)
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

  // MARK: - 网络文本解码（GBK/GB18030 防乱码）

  private func decodeText(_ call: FlutterMethodCall, _ result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let typed = args["bytes"] as? FlutterStandardTypedData else {
      result(nil)
      return
    }
    result(NativeBridge.decodeBytes(typed.data, preferred: args["charset"] as? String))
  }

  private static func foundationEncoding(_ name: String) -> String.Encoding? {
    let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
    guard cf != kCFStringEncodingInvalidId else { return nil }
    return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
  }

  private static func decodeBytes(_ data: Data, preferred: String?) -> String? {
    if data.isEmpty { return "" }
    // BOM 优先，避免把 UTF-16 误判成 GBK。
    if data.starts(with: [0xEF, 0xBB, 0xBF]) {
      return String(data: Data(data.dropFirst(3)), encoding: .utf8)
    }
    if data.starts(with: [0xFF, 0xFE]) {
      return String(data: Data(data.dropFirst(2)), encoding: .utf16LittleEndian)
    }
    if data.starts(with: [0xFE, 0xFF]) {
      return String(data: Data(data.dropFirst(2)), encoding: .utf16BigEndian)
    }
    var names: [String] = []
    if let preferred = preferred, !preferred.isEmpty { names.append(preferred) }
    names.append(contentsOf: ["UTF-8", "GB18030", "GBK", "GB2312", "Big5", "UTF-16"])
    for name in names {
      guard let encoding = foundationEncoding(name),
            let text = String(data: data, encoding: encoding),
            !text.isEmpty else { continue }
      return text
    }
    return nil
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

private final class TextFilePickerDelegate: NSObject, UIDocumentPickerDelegate {
  private let result: FlutterResult

  init(result: @escaping FlutterResult) {
    self.result = result
  }

  func documentPicker(_ controller: UIDocumentPickerViewController,
                      didPickDocumentsAt urls: [URL]) {
    guard let url = urls.first else {
      result(nil)
      return
    }
    do {
      let text = try String(contentsOf: url, encoding: .utf8)
      result(["name": url.lastPathComponent, "text": text])
    } catch {
      result(FlutterError(code: "READ_FAILED",
                          message: "无法读取该文件，请确认是 UTF-8 文本",
                          details: nil))
    }
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    result(nil)
  }
}

/// 系统播放器关闭时回传进度，Flutter 侧据此更新「继续观看」。
private final class SystemPlayerViewController: AVPlayerViewController {
  var onDismiss: ((Int64) -> Void)?

  override func viewWillDisappear(_ animated: Bool) {
    super.viewWillDisappear(animated)
    guard isBeingDismissed || isMovingFromParent else { return }
    let handler = onDismiss
    onDismiss = nil
    let seconds = player?.currentItem?.currentTime().seconds ?? 0
    let ms = seconds.isFinite ? Int64(max(0, seconds) * 1000) : 0
    handler?(ms)
  }
}

private final class SystemPlayerEventRelay: NSObject, FlutterStreamHandler {
  static let shared = SystemPlayerEventRelay()
  private var sink: FlutterEventSink?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  func send(_ event: [String: Any]) {
    DispatchQueue.main.async { [weak self] in
      self?.sink?(event)
    }
  }
}
