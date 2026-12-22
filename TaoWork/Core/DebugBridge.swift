import Foundation
import UIKit

// ============================================================================
// AI 远程调试桥（经「小豆」中继暴露）
//
// 所有能力统一走 XiaoDouCommand 的 `diagnostics` action + params["debug"] 子命令，
// 因为线上中继只放行固定 action 白名单，而 params 原样透传。
// 本文件不引第三方库，兼容 iOS 15 / Swift 5.10。
//
// 组成：
//  1. DebugLog       —— 线程安全环形日志（cap 400）
//  2. SessionTracker —— 异常退出判定 + 心跳 + NSException 捕获
//  3. HangWatch      —— 主线程卡死检测（0.5s ping / 1.5s 超时）
//  4. DebugRegistry  —— UI hook 注册表（保证「可点」不依赖 AX）
//  5. DebugBridge    —— 子命令分发：screenshot/ui/tap/exec/logs/perf/crash/note
// ============================================================================

// MARK: - 1. DebugLog（环形日志）

final class DebugLog {
  static let shared = DebugLog()

  private let lock = NSLock()
  private let cap = 400
  private var buffer: [[String: Any]] = []
  private let timeFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "HH:mm:ss.SSS"
    f.locale = Locale(identifier: "en_US_POSIX")
    return f
  }()

  private init() {}

  func add(_ tag: String, _ msg: String) {
    let now = Date()
    let entry: [String: Any] = [
      "ts": now.timeIntervalSince1970 * 1000,
      "t": timeFormatter.string(from: now),
      "tag": tag,
      "msg": String(msg.prefix(200))
    ]
    lock.lock()
    buffer.append(entry)
    if buffer.count > cap { buffer.removeFirst(buffer.count - cap) }
    lock.unlock()
  }

  func snapshot(tail: Int, since: Double?) -> [[String: Any]] {
    lock.lock()
    var rows = buffer
    lock.unlock()
    if let since {
      rows = rows.filter { ($0["ts"] as? Double ?? 0) >= since }
    }
    guard tail > 0 else { return [] }
    return Array(rows.suffix(tail))
  }
}

// MARK: - 2. SessionTracker（异常退出判定 + 心跳）

final class SessionTracker {
  static let shared = SessionTracker()

  private let sessionKey = "debug.session"
  private let lastSessionKey = "debug.lastSession"
  private let lastExceptionKey = "debug.lastException"
  private var timer: Timer?
  private let lock = NSLock()
  private var started = false
  /// 真实前后台状态：由生命周期回调维护，beat() 只读它，避免后台窗口期内
  /// 心跳把 bg 覆盖回 false，导致被杀后被误判成 foreground-crash。
  private var inBackground = false

  private init() {}

  /// 在 AppDelegate.didFinishLaunching 调用（主线程）。
  func start() {
    lock.lock()
    guard !started else { lock.unlock(); return }
    started = true
    lock.unlock()

    let defaults = UserDefaults.standard
    // 上一次会话若仍标记 active，说明这次是异常退出（崩溃或被杀）。
    if let previous = defaults.dictionary(forKey: sessionKey),
       let wasActive = previous["active"] as? Bool, wasActive {
      let beat = previous["beat"] as? Double ?? 0
      let route = previous["route"] as? String ?? ""
      let inBackground = previous["bg"] as? Bool ?? false
      let classification = inBackground ? "background-terminated" : "foreground-crash"
      let record: [String: Any] = [
        "at": beat,
        "route": route,
        "classification": classification
      ]
      defaults.set(record, forKey: lastSessionKey)
      DebugLog.shared.add("session", "上次异常退出：\(classification) \(route)")
    }

    writeSession(active: true, background: false, route: DebugBridge.routeSummary())

    let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
      self?.beat()
    }
    RunLoop.main.add(t, forMode: .common)
    timer = t

    // 捕获 Objective-C / UIKit 层未处理异常（Swift 错误不走这里，但 UIKit 崩溃会）。
    NSSetUncaughtExceptionHandler { exception in
      let name = exception.name.rawValue
      let reason = exception.reason ?? ""
      let allStack = exception.callStackSymbols.joined(separator: "\n")
      let nsStack = allStack as NSString
      let stack = nsStack.substring(to: min(6000, nsStack.length))
      let record: [String: Any] = [
        "name": name, "reason": String(reason.prefix(300)),
        "stack": stack, "at": Date().timeIntervalSince1970 * 1000
      ]
      UserDefaults.standard.set(record, forKey: "debug.lastException")
      DebugLog.shared.add("crash", "\(name): \(reason)")
    }
    DebugLog.shared.add("session", "会话启动")
  }

  private func beat() {
    writeSession(active: true, background: inBackground, route: DebugBridge.routeSummary())
  }

  private func writeSession(active: Bool, background: Bool, route: String) {
    let session: [String: Any] = [
      "active": active,
      "beat": Date().timeIntervalSince1970 * 1000,
      "route": route,
      "bg": background
    ]
    UserDefaults.standard.set(session, forKey: sessionKey)
  }

  func markBackground() {
    inBackground = true
    writeSession(active: true, background: true, route: DebugBridge.routeSummary())
  }

  func markActive() {
    inBackground = false
    writeSession(active: true, background: false, route: DebugBridge.routeSummary())
  }

  func markCleanExit() {
    let session: [String: Any] = [
      "active": false,
      "beat": Date().timeIntervalSince1970 * 1000,
      "route": DebugBridge.routeSummary(),
      "bg": false
    ]
    UserDefaults.standard.set(session, forKey: sessionKey)
    DebugLog.shared.add("session", "正常退出")
  }

  func lastSession() -> [String: Any]? {
    UserDefaults.standard.dictionary(forKey: lastSessionKey)
  }

  func lastException() -> [String: Any]? {
    UserDefaults.standard.dictionary(forKey: lastExceptionKey)
  }

  func clearCrash() {
    let defaults = UserDefaults.standard
    defaults.removeObject(forKey: lastSessionKey)
    defaults.removeObject(forKey: lastExceptionKey)
  }
}

// MARK: - 3. HangWatch（主线程卡死检测）

final class HangWatch {
  static let shared = HangWatch()

  private let queue = DispatchQueue(label: "tw.debug.hangwatch", qos: .utility)
  private let lock = NSLock()
  private var started = false

  private init() {}

  func start() {
    lock.lock()
    guard !started else { lock.unlock(); return }
    started = true
    lock.unlock()
    queue.async { [weak self] in self?.loop() }
  }

  private func loop() {
    while true {
      // 功耗优化：后台不做主线程 ping（后台无需响应 UI，且保活期间每 0.5s 唤醒
      // 主线程/utility 队列会白白耗电）。后台每 5s 检查一次场景状态即可。
      if UIApplication.shared.applicationState == .background {
        usleep(5_000_000)
        continue
      }
      let sem = DispatchSemaphore(value: 0)
      let begin = Date()
      DispatchQueue.main.async { sem.signal() }
      let result = sem.wait(timeout: .now() + 1.5)
      if result == .timedOut {
        // 主线程仍在阻塞：一直等到恢复，记录总阻塞时长与此刻路由。
        _ = sem.wait(timeout: .distantFuture)
        let ms = Int(Date().timeIntervalSince(begin) * 1000)
        var route = ""
        if Thread.isMainThread {
          route = DebugBridge.routeSummary()
        } else {
          // 主线程已恢复，同步读取不会死锁（本队列非主队列）。
          route = DispatchQueue.main.sync { DebugBridge.routeSummary() }
        }
        // 附带此刻内存 footprint，便于区分「纯主线程解码」与「内存压力拖死主线程」。
        let memMB = DebugBridge.memoryFootprintMB()
        let routeWithMem = "\(route) mem=\(Int(memMB))MB"
        DebugBridge.shared.addHang(ms: ms, route: routeWithMem)
        DebugLog.shared.add("hang", "主线程阻塞 \(ms)ms \(routeWithMem)")
      }
      usleep(500_000)
    }
  }
}

// MARK: - 4. DebugRegistry（UI hook 注册表）

final class DebugRegistry {
  static let shared = DebugRegistry()

  private let lock = NSLock()
  private var handlers: [String: () -> Void] = [:]

  private init() {}

  var ids: [String] {
    lock.lock()
    defer { lock.unlock() }
    return handlers.keys.sorted()
  }

  func register(_ id: String, _ handler: @escaping () -> Void) {
    lock.lock()
    handlers[id] = handler
    lock.unlock()
  }

  func unregister(_ id: String) {
    lock.lock()
    handlers.removeValue(forKey: id)
    lock.unlock()
  }

  @discardableResult
  func fire(_ id: String) -> Bool {
    lock.lock()
    let handler = handlers[id]
    lock.unlock()
    guard let handler else { return false }
    if Thread.isMainThread {
      handler()
    } else {
      DispatchQueue.main.async(execute: handler)
    }
    return true
  }
}

// MARK: - 5. DebugBridge（子命令分发）

final class DebugBridge {
  static let shared = DebugBridge()

  /// 启动时刻与首帧时刻（systemUptime），用于 perf.launchMs。
  private(set) static var launchUptime: TimeInterval = 0
  private(set) static var firstAppearUptime: TimeInterval = 0

  static func recordLaunch() {
    if launchUptime == 0 { launchUptime = ProcessInfo.processInfo.systemUptime }
  }

  static func recordFirstAppear() {
    if firstAppearUptime == 0 { firstAppearUptime = ProcessInfo.processInfo.systemUptime }
  }

  /// 路由摘要（SessionTracker / ui / perf 共用）。全部主线程读取。
  static func routeSummary() -> String {
    let r = XiaoDouRouter.shared
    let c = AppChrome.shared
    return "tab=\(r.currentTab) openTV=\(r.openTV) detail=\(r.detailRequest != nil) "
      + "search=\(r.searchQuery) toast=\(r.toast) mmDock=\(c.mmDockActive)"
  }

  private let hangLock = NSLock()
  private var hangBuffer: [[String: Any]] = []
  private let hangCap = 20

  private init() {}

  func addHang(ms: Int, route: String) {
    let entry: [String: Any] = [
      "ts": Date().timeIntervalSince1970 * 1000,
      "ms": ms,
      "route": route
    ]
    hangLock.lock()
    hangBuffer.append(entry)
    if hangBuffer.count > hangCap { hangBuffer.removeFirst(hangBuffer.count - hangCap) }
    hangLock.unlock()
  }

  func hangSnapshot(tail: Int) -> [[String: Any]] {
    hangLock.lock()
    let rows = hangBuffer
    hangLock.unlock()
    return Array(rows.suffix(tail))
  }

  /// 统一入口：所有指令都在主线程执行。
  func handle(
    _ sub: String,
    params: [String: Any],
    completion: @escaping ([String: Any]) -> Void
  ) {
    if Thread.isMainThread {
      dispatch(sub, params: params, completion: completion)
    } else {
      DispatchQueue.main.async { [weak self] in
        self?.dispatch(sub, params: params, completion: completion)
      }
    }
  }

  private func dispatch(
    _ sub: String,
    params: [String: Any],
    completion: @escaping ([String: Any]) -> Void
  ) {
    switch sub {
    case "screenshot":
      completion(screenshot(params))
    case "ui":
      completion(ui(params))
    case "tap":
      completion(tap(params))
    case "exec":
      exec(params, completion: completion)
    case "logs":
      completion(logs(params))
    case "perf":
      completion(perf())
    case "crash":
      completion(crash(params))
    case "note":
      completion(note(params))
    default:
      completion(["error": "unknown_debug", "message": "未知调试子命令：\(sub)"])
    }
  }

  // MARK: screenshot

  private func screenshot(_ params: [String: Any]) -> [String: Any] {
    guard let window = Self.keyWindow() else {
      return ["error": "no_window", "message": "未找到可见窗口（App 可能在后台）"]
    }

    let scale = clamp(Self.num(params["scale"]) ?? 0.35, 0.1, 1.0)
    let quality = clamp(Self.num(params["quality"]) ?? 0.5, 0.2, 0.9)
    let budget = Int(clamp(Self.num(params["budget"]) ?? 42000, 2000, 200000))
    var cropNorm: CGRect?
    if let arr = params["crop"] as? [Any], arr.count == 4 {
      let x = clamp(Self.num(arr[0]) ?? 0, 0, 1)
      let y = clamp(Self.num(arr[1]) ?? 0, 0, 1)
      let w = clamp(Self.num(arr[2]) ?? 1, 0, 1)
      let h = clamp(Self.num(arr[3]) ?? 1, 0, 1)
      if w > 0, h > 0 { cropNorm = CGRect(x: x, y: y, width: w, height: h) }
    }

    var scaleUsed = scale
    var qualityUsed = quality
    var base64 = ""
    var finalImage: UIImage?

    for _ in 0..<4 {
      guard let rendered = Self.render(window: window, scale: scaleUsed) else { break }
      let image: UIImage
      if let cropNorm, let cg = rendered.cgImage,
         let cropped = cg.cropping(to: CGRect(
          x: cropNorm.origin.x * CGFloat(cg.width),
          y: cropNorm.origin.y * CGFloat(cg.height),
          width: cropNorm.width * CGFloat(cg.width),
          height: cropNorm.height * CGFloat(cg.height)
         )) {
        image = UIImage(cgImage: cropped, scale: rendered.scale, orientation: rendered.imageOrientation)
      } else {
        image = rendered
      }
      finalImage = image

      var q = qualityUsed
      while q >= 0.19 {
        if let data = image.jpegData(compressionQuality: CGFloat(q)) {
          let encoded = data.base64EncodedString()
          if encoded.count <= budget {
            base64 = encoded
            qualityUsed = q
            break
          }
        }
        q -= 0.1
      }
      if !base64.isEmpty { break }
      // 质量降到 0.2 仍超预算 → 降低渲染 scale 重来。
      scaleUsed *= 0.75
      qualityUsed = 0.2
      if scaleUsed < 0.1 { break }
    }

    guard !base64.isEmpty, let image = finalImage else {
      return ["error": "too_large", "hint": "减小 scale 或传 crop"]
    }
    let pixelWidth = image.cgImage?.width ?? Int(image.size.width * scaleUsed)
    let pixelHeight = image.cgImage?.height ?? Int(image.size.height * scaleUsed)
    let isLandscape = window.windowScene?.interfaceOrientation.isLandscape ?? false
    return [
      "format": "jpeg",
      "width": pixelWidth,
      "height": pixelHeight,
      "scaleUsed": scaleUsed,
      "qualityUsed": qualityUsed,
      "bytes": base64.count * 3 / 4,
      "base64": base64,
      "window": [
        "w": Double(window.bounds.width),
        "h": Double(window.bounds.height),
        "scale": scaleUsed
      ],
      "orientation": isLandscape ? "landscape" : "portrait"
    ]
  }

  private static func render(window: UIWindow, scale: CGFloat) -> UIImage? {
    let format = UIGraphicsImageRendererFormat()
    format.scale = scale
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(bounds: window.bounds, format: format)
    return renderer.image { ctx in
      if !window.drawHierarchy(in: window.bounds, afterScreenUpdates: false) {
        window.layer.render(in: ctx.cgContext)
      }
    }
  }

  // MARK: ui

  private func ui(_ params: [String: Any]) -> [String: Any] {
    let maxCount = Int(clamp(Self.num(params["max"]) ?? 80, 1, 300))
    guard let window = Self.keyWindow() else {
      return ["error": "no_window", "message": "未找到可见窗口"]
    }

    var elements: [[String: Any]] = []
    Self.collectUIKit(from: window, window: window, into: &elements)
    Self.collectAX(from: window, window: window, into: &elements)
    let hookIDs = DebugRegistry.shared.ids
    for id in hookIDs {
      elements.append([
        "src": "hook", "type": "Hook", "id": id, "label": id,
        "frame": [0, 0, 0, 0], "enabled": true
      ])
    }

    let truncated = elements.count > maxCount
    if truncated { elements = Array(elements.prefix(maxCount)) }

    let r = XiaoDouRouter.shared
    let c = AppChrome.shared
    let route: [String: Any] = [
      "currentTab": r.currentTab,
      "openTV": r.openTV,
      "hasDetail": r.detailRequest != nil,
      "searchQuery": r.searchQuery,
      "toast": r.toast,
      "mmDockActive": c.mmDockActive
    ]
    return [
      "route": route,
      "screen": [
        "w": Double(window.bounds.width),
        "h": Double(window.bounds.height),
        "scale": Double(UIScreen.main.scale)
      ],
      "hookIds": hookIDs,
      "elements": elements,
      "counts": [
        "ax": elements.filter { ($0["src"] as? String) == "ax" }.count,
        "uikit": elements.filter { ($0["src"] as? String) == "uikit" }.count,
        "hook": hookIDs.count
      ],
      "truncated": truncated
    ]
  }

  private static func collectUIKit(from view: UIView, window: UIWindow, into out: inout [[String: Any]]) {
    guard !view.isHidden, view.alpha >= 0.01 else { return }
    let frame = view.convert(view.bounds, to: window)
    guard frame.width > 0.5, frame.height > 0.5 else { return }

    let isControl = view.isKind(of: UIControl.self)
      || view.isKind(of: UILabel.self)
      || view.isKind(of: UITextField.self)
      || view.isKind(of: UITextView.self)
    if view.isAccessibilityElement || view.accessibilityIdentifier != nil
        || view.accessibilityLabel != nil || isControl {
      let ident = view.accessibilityIdentifier ?? ""
      let label = String((view.accessibilityLabel ?? "").prefix(60))
      var enabled = true
      if let control = view as? UIControl { enabled = control.isEnabled }
      out.append([
        "src": "uikit",
        "type": shortType(view),
        "id": ident,
        "label": label,
        "frame": [frame.origin.x, frame.origin.y, frame.width, frame.height],
        "enabled": enabled
      ])
    }
    for sub in view.subviews { collectUIKit(from: sub, window: window, into: &out) }
  }

  private static func collectAX(from view: UIView, window: UIWindow, into out: inout [[String: Any]]) {
    guard !view.isHidden, view.alpha >= 0.01 else { return }
    // ① 显式容器：accessibilityElements
    if let elements = view.accessibilityElements, !elements.isEmpty {
      for anyElement in elements { appendAX(anyElement, into: &out) }
    } else if view.accessibilityElementCount() > 0 {
      // ② 协议式容器：只实现 accessibilityElementCount/at 的自定义容器。
      //    与 ① 互斥，避免同一元素被计两次。
      for i in 0..<min(view.accessibilityElementCount(), 200) {
        if let el = view.accessibilityElement(at: i) { appendAX(el, into: &out) }
      }
    }
    // ③ 关键修复：UIWindow.accessibilityElements 通常为 nil，不递归则 counts.ax 恒为 0，
    //    SwiftUI 控件的 AX 元素永远收集不到，tap --label 只能靠 hook。
    for sub in view.subviews { collectAX(from: sub, window: window, into: &out) }
  }

  private static func appendAX(_ anyElement: Any, into out: inout [[String: Any]]) {
    guard let ax = anyElement as? UIAccessibilityElement else { return }
    let frame = ax.accessibilityFrame
    guard frame.width > 0.5, frame.height > 0.5 else { return }
    let ident = ax.accessibilityIdentifier ?? ""
    let label = String((ax.accessibilityLabel ?? "").prefix(60))
    out.append([
      "src": "ax",
      "type": "AX",
      "id": ident,
      "label": label,
      "frame": [frame.origin.x, frame.origin.y, frame.width, frame.height],
      "enabled": ax.isAccessibilityElement
    ])
  }

  private static func shortType(_ view: UIView) -> String {
    let name = String(describing: type(of: view))
    let map: [String: String] = [
      "UILabel": "Text", "UIButton": "Button", "UITextField": "TextField",
      "UITextView": "TextView", "UIImageView": "Image", "UISwitch": "Switch",
      "UISlider": "Slider", "UISegmentedControl": "Segmented"
    ]
    if let mapped = map[name] { return mapped }
    if name.hasPrefix("_") { return String(name.dropFirst()) }
    return name
  }

  // MARK: tap

  private func tap(_ params: [String: Any]) -> [String: Any] {
    let wantedID = params["id"] as? String ?? ""
    let wantedLabel = params["label"] as? String ?? ""
    let exact = Self.bool(params["exact"]) ?? false
    let index = max(0, Int(Self.num(params["index"]) ?? 0))

    // ① hook 优先。
    if !wantedID.isEmpty, DebugRegistry.shared.fire(wantedID) {
      return [
        "via": "hook",
        "matched": ["id": wantedID, "label": wantedID, "frame": [0, 0, 0, 0]]
      ]
    }

    guard let window = Self.keyWindow() else {
      return ["error": "no_window", "message": "未找到可见窗口"]
    }
    var candidates: [[String: Any]] = []
    Self.collectTappables(from: window, window: window, into: &candidates)

    func matches(_ entry: [String: Any]) -> Bool {
      if !wantedID.isEmpty, let ident = entry["id"] as? String, !ident.isEmpty {
        return exact ? ident == wantedID : ident.localizedCaseInsensitiveContains(wantedID)
      }
      if !wantedLabel.isEmpty, let label = entry["label"] as? String, !label.isEmpty {
        return exact ? label == wantedLabel : label.localizedCaseInsensitiveContains(wantedLabel)
      }
      return false
    }

    let hits = candidates.filter(matches)
    guard index < hits.count else {
      // candidates 含 UIView 引用，不能进 JSON；只回传纯数据字段。
      let suggestion: [[String: Any]] = candidates
        .filter { !($0["label"] as? String ?? "").isEmpty }
        .prefix(5)
        .map { entry in
          [
            "id": entry["id"] ?? "",
            "label": entry["label"] ?? "",
            "frame": entry["frame"] ?? []
          ]
        }
      return ["error": "not_found", "candidates": suggestion]
    }

    let target = hits[index]
    let view = target["_view"] as? UIView
    var activated = false
    if let control = view as? UIControl {
      control.sendActions(for: .touchUpInside)
      activated = true
    } else if let view {
      activated = view.accessibilityActivate()
    }

    if !activated {
      return [
        "error": "not_activatable",
        "candidates": [target].map { entry -> [String: Any] in
          ["id": entry["id"] ?? "", "label": entry["label"] ?? "", "frame": entry["frame"] ?? []]
        }
      ]
    }
    return [
      "via": view is UIControl ? "uikit" : "ax",
      "matched": [
        "id": target["id"] ?? "",
        "label": target["label"] ?? "",
        "frame": target["frame"] ?? []
      ]
    ]
  }

  private static func collectTappables(from view: UIView, window: UIWindow, into out: inout [[String: Any]]) {
    guard !view.isHidden, view.alpha >= 0.01 else { return }
    let frame = view.convert(view.bounds, to: window)
    guard frame.width > 0.5, frame.height > 0.5 else { return }
    let ident = view.accessibilityIdentifier ?? ""
    let label = view.accessibilityLabel ?? ""
    if view is UIControl || view.isAccessibilityElement || !ident.isEmpty || !label.isEmpty {
      var entry: [String: Any] = [
        "id": ident,
        "label": String(label.prefix(60)),
        "frame": [frame.origin.x, frame.origin.y, frame.width, frame.height],
        "_view": view
      ]
      out.append(entry)
    }
    for sub in view.subviews { collectTappables(from: sub, window: window, into: &out) }
  }

  // MARK: exec

  private func exec(_ params: [String: Any], completion: @escaping ([String: Any]) -> Void) {
    guard let action = params["action"] as? String, !action.isEmpty else {
      completion(["error": "missing_action", "message": "缺少 action"])
      return
    }
    // 防递归：不允许 exec 再调 diagnostics 且带 debug 参数。
    if action == "diagnostics", let inner = params["params"] as? [String: Any],
       let debug = inner["debug"] as? String, !debug.isEmpty {
      completion(["error": "recursion", "message": "不允许 exec 调用 diagnostics+debug"])
      return
    }
    let inner = params["params"] as? [String: Any] ?? [:]
    XiaoDouCommand.shared.execute(action: action, params: inner) { result in
      let payload: [String: Any] = [
        "execAction": action,
        "code": result["code"] ?? 0,
        "message": result["message"] ?? "",
        "data": result["data"] ?? [:]
      ]
      if Thread.isMainThread {
        completion(payload)
      } else {
        DispatchQueue.main.async { completion(payload) }
      }
    }
  }

  // MARK: logs / perf / crash / note

  private func logs(_ params: [String: Any]) -> [String: Any] {
    let tail = Int(clamp(Self.num(params["tail"]) ?? 40, 1, 100))
    let since = Self.num(params["since"])
    let logs = DebugLog.shared.snapshot(tail: tail, since: since)
    return [
      "count": logs.count,
      "logs": logs,
      "hangs": hangSnapshot(tail: 10),
      "lastSession": SessionTracker.shared.lastSession() ?? NSNull()
    ]
  }

  private func perf() -> [String: Any] {
    let tv = TVRepository.shared
    let work = WorkStore.shared
    let launchMs: Double = {
      guard DebugBridge.launchUptime > 0 else { return 0 }
      let appear = DebugBridge.firstAppearUptime > 0
        ? DebugBridge.firstAppearUptime
        : ProcessInfo.processInfo.systemUptime
      return max(0, (appear - DebugBridge.launchUptime) * 1000)
    }()
    let uptime = ProcessInfo.processInfo.systemUptime
    let bounds = Self.keyWindow()?.bounds ?? UIScreen.main.bounds
    return [
      "memFootprintMB": Self.memoryFootprintMB(),
      "uptimeSec": Double(uptime),
      "launchMs": launchMs,
      "items": tv.items.count,
      "sources": tv.savedSources().count + tv.savedLiveSources().count,
      "shifts": work.shifts.count,
      "commandsHandled": RelayClient.shared.commandsHandled,
      "relayState": RelayClient.shared.state.label,
      "os": UIDevice.current.systemVersion,
      "model": UIDevice.current.model,
      "bounds": ["w": Double(bounds.width), "h": Double(bounds.height)]
    ]
  }

  private func crash(_ params: [String: Any]) -> [String: Any] {
    if Self.bool(params["clear"]) == true {
      SessionTracker.shared.clearCrash()
      DebugLog.shared.add("crash", "已清除崩溃记录")
    }
    return [
      "lastSession": SessionTracker.shared.lastSession() ?? NSNull(),
      "lastException": SessionTracker.shared.lastException() ?? NSNull()
    ]
  }

  private func note(_ params: [String: Any]) -> [String: Any] {
    guard let text = params["text"] as? String, !text.isEmpty else {
      return ["error": "missing_text", "message": "缺少 text"]
    }
    DebugLog.shared.add("note", text)
    return ["ok": true]
  }

  // MARK: 工具

  private static func keyWindow() -> UIWindow? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    for scene in scenes {
      if let window = scene.windows.first(where: { $0.isKeyWindow }) { return window }
    }
    return scenes.flatMap { $0.windows }.first
  }

  private static func num(_ value: Any?) -> Double? {
    if let d = value as? Double { return d }
    if let i = value as? Int { return Double(i) }
    if let n = value as? NSNumber { return n.doubleValue }
    if let s = value as? String { return Double(s) }
    return nil
  }

  private static func bool(_ value: Any?) -> Bool? {
    if let b = value as? Bool { return b }
    if let n = value as? NSNumber { return n.boolValue }
    if let s = value as? String {
      return ["true", "1", "yes", "on"].contains(s.lowercased())
    }
    return nil
  }

  private func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
    min(max(value, low), high)
  }

  fileprivate static func memoryFootprintMB() -> Double {
    #if canImport(Darwin)
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(
      MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size
    )
    let result = withUnsafeMutablePointer(to: &info) { ptr -> kern_return_t in
      ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { rebound in
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), rebound, &count)
      }
    }
    if result == KERN_SUCCESS {
      let mb = Double(info.phys_footprint) / 1024.0 / 1024.0
      if mb > 0 { return mb }
    }
    #endif
    // 兜底：设备物理内存总量（说明性，非精确 footprint）。
    return Double(ProcessInfo.processInfo.physicalMemory) / 1024.0 / 1024.0
  }
}
