import Foundation
import Combine

/// 跨网中继连接状态。
enum RelayState: String {
  case idle, connecting, online, offline, paused

  var label: String {
    switch self {
    case .idle: return "未启动"
    case .connecting: return "连接中"
    case .online: return "在线"
    case .offline: return "离线"
    case .paused: return "已暂停"
    }
  }
}

/// 小豆跨网中继客户端：App 主动外连固定公网中继长轮询，拿到指令后用
/// XiaoDouCommand 执行并把结果回传。使用独立 URLSession，绝不占用 NetworkClient 通道。
final class RelayClient: ObservableObject {
  static let shared = RelayClient()

  private let baseUrl = "https://taowork-control-relay.app.workbuddy.host"
  let shareCode = "TQNQIFRW6R"

  /// 令牌不入库：构建期 Info.plist → 环境变量 → 本地默认值。
  private var token: String {
    if let value = Bundle.main.object(forInfoDictionaryKey: "TWRelayToken") as? String,
       !value.isEmpty { return value }
    if let value = ProcessInfo.processInfo.environment["TW_RELAY_TOKEN"],
       !value.isEmpty { return value }
    return "taowork-local"
  }

  @Published private(set) var state: RelayState = .idle
  @Published private(set) var lastError: String = ""
  @Published private(set) var lastAction: String = ""
  @Published private(set) var commandsHandled: Int = 0

  private let session: URLSession
  private let stateLock = NSLock()
  private let outboxLock = NSLock()
  private var started = false
  private var foreground = true
  /// App 是否在后台。后台保活（BackgroundKeeper）期间不暂停轮询，
  /// 只把长轮询等待从 8s 拉长到中继允许的 20s，降低耗电与请求量。
  private var appInBackground = false
  private var probeNext = true
  private var failures = 0
  /// 结果回传失败退避级数：1.2s → 3s → 5s（上限 5s）。
  private var resultRetryAttempt = 0
  private var generation: UInt64 = 0
  private var activeTask: URLSessionDataTask?
  private var outbox: [[String: Any]] = []

  private init() {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 8
    config.urlCache = nil
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    session = URLSession(configuration: config)
  }

  // MARK: - 生命周期

  func start() {
    stateLock.lock()
    guard !started else { stateLock.unlock(); return }
    started = true
    foreground = true
    failures = 0
    resultRetryAttempt = 0
    probeNext = true
    generation += 1
    let gen = generation
    stateLock.unlock()
    publish(state: .connecting, error: "")
    scheduleNext(0, gen)
  }

  /// 回到前台 / 切网后放弃旧连接，立即快速探测。
  func reconnect() {
    stateLock.lock()
    guard started else { stateLock.unlock(); return }
    foreground = true
    appInBackground = false
    failures = 0
    resultRetryAttempt = 0
    probeNext = true
    generation += 1
    activeTask?.cancel()
    activeTask = nil
    let gen = generation
    stateLock.unlock()
    publish(state: .connecting, error: "")
    scheduleNext(0, gen)
  }

  /// 退到后台且无法保活时的手动暂停入口：停止长轮询但保留 started。
  /// 现已由 BackgroundKeeper 保活，场景切换走 setAppInBackground(_:)，不再调用这里。
  func pause() {
    stateLock.lock()
    guard started else { stateLock.unlock(); return }
    foreground = false
    resultRetryAttempt = 0
    generation += 1
    activeTask?.cancel()
    activeTask = nil
    stateLock.unlock()
    publish(state: .paused, error: "")
  }

  /// 场景切换：进入后台只切换轮询节奏（长轮询 20s + 退避放慢），不中断连接；
  /// 回到前台由 reconnect() 复位。
  func setAppInBackground(_ value: Bool) {
    stateLock.lock()
    appInBackground = value
    stateLock.unlock()
  }

  func stop() {
    stateLock.lock()
    started = false
    foreground = false
    appInBackground = false
    resultRetryAttempt = 0
    generation += 1
    activeTask?.cancel()
    activeTask = nil
    stateLock.unlock()
    publish(state: .idle, error: "")
  }

  // MARK: - 轮询

  private func scheduleNext(_ delay: TimeInterval, _ gen: UInt64) {
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { [weak self] in
      self?.pollOnce(gen)
    }
  }

  private func pollOnce(_ gen: UInt64) {
    stateLock.lock()
    let isStarted = started
    let isForeground = foreground
    let inBackground = appInBackground
    stateLock.unlock()
    guard isStarted, gen == generation else { return }
    guard isForeground else {
      // 暂停态不需要 0.2s 高频空轮询，1s 兜底即可，避免无谓唤醒耗电。
      scheduleNext(1.0, gen)
      return
    }

    flushOutbox(gen) { [weak self] in
      guard let self else { return }
      self.stateLock.lock()
      let live = self.started && self.foreground
      self.stateLock.unlock()
      guard live, gen == self.generation else { return }

      let wait = self.probeNext ? 0 : (inBackground ? 20 : 8)
      self.probeNext = false
      guard let target = self.url("/v1/app/poll", extra: ["wait": String(wait)]) else {
        self.failOnce("中继地址无效", gen)
        return
      }
      var request = URLRequest(url: target)
      request.timeoutInterval = TimeInterval(wait + 8)
      request.setValue("close", forHTTPHeaderField: "Connection")
      request.setValue("application/json", forHTTPHeaderField: "Accept")

      let task = self.session.dataTask(with: request) { [weak self] data, response, error in
        guard let self, gen == self.generation else { return }
        if let error {
          self.failOnce(Self.describe(error), gen)
          return
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
          self.failOnce("中继返回 HTTP \(status)", gen)
          return
        }
        guard let data,
              let raw = try? JSONSerialization.jsonObject(with: data),
              let obj = raw as? [String: Any],
              obj["ok"] as? Bool == true else {
          self.failOnce("中继响应异常", gen)
          return
        }
        self.markOnline()
        guard let command = obj["command"] as? [String: Any] else {
          self.scheduleNext(0, gen)
          return
        }
        let id = (command["id"] as? String)
          ?? (command["id"] as? NSNumber)?.stringValue ?? ""
        let action = (command["action"] as? String) ?? ""
        let params = command["params"] as? [String: Any] ?? [:]
        // 小豆指令统一在主线程执行：execute 里大量分支读 tv.items / savedSources /
        // work.shifts 等主线程状态，后台线程读会与 reload 写形成竞态，"连上后更卡"。
        // 主线程串行化后，指令与手动操作互斥，且内部 onMain 分支变成同线程直通。
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          XiaoDouCommand.shared.execute(action: action, params: params) { result in
            let code = (result["code"] as? Int) ?? 0
            let item: [String: Any] = [
              "id": id,
              "ok": code == 0,
              "code": code,
              "message": (result["message"] as? String) ?? "",
              "data": result["data"] ?? [:]
            ]
            self.enqueue(item)
            // execute 的 completion 可能来自异步分支（search/find/detail 等）的后台回调，
            // @Published 必须在主线程写，否则 SwiftUI 会告警甚至崩溃。
            let publishUI = {
              self.lastAction = action
              self.commandsHandled += 1
            }
            if Thread.isMainThread { publishUI() }
            else { DispatchQueue.main.async(execute: publishUI) }
            self.flushOutbox(gen) { self.scheduleNext(0, gen) }
          }
        }
      }
      self.stateLock.lock()
      self.activeTask = task
      self.stateLock.unlock()
      task.resume()
    }
  }

  private func failOnce(_ message: String, _ gen: UInt64) {
    stateLock.lock()
    failures += 1
    probeNext = true
    let count = failures
    let inBackground = appInBackground
    stateLock.unlock()
    publish(state: count == 1 ? .connecting : .offline, error: message)
    let delay: TimeInterval
    if inBackground {
      // 后台断网时不紧循环重试，退避上限放到 15s 省电。
      delay = count <= 1 ? 1 : (count == 2 ? 3 : (count == 3 ? 8 : 15))
    } else {
      delay = count <= 1 ? 0.35 : (count == 2 ? 1.2 : (count == 3 ? 3 : 5))
    }
    scheduleNext(delay, gen)
  }

  private func markOnline() {
    stateLock.lock()
    failures = 0
    stateLock.unlock()
    publish(state: .online, error: "")
  }

  private func publish(state: RelayState, error: String) {
    DispatchQueue.main.async {
      self.state = state
      self.lastError = error
    }
  }

  // MARK: - 结果回传

  private func enqueue(_ item: [String: Any]) {
    outboxLock.lock()
    outbox.append(item)
    if outbox.count > 30 { outbox.removeFirst() }
    outboxLock.unlock()
  }

  private func flushOutbox(_ gen: UInt64, done: @escaping () -> Void) {
    outboxLock.lock()
    guard let item = outbox.first else { outboxLock.unlock(); done(); return }
    outboxLock.unlock()
    guard let target = url("/v1/app/result") else {
      scheduleFlushRetry(gen, done: done)
      return
    }
    var request = URLRequest(url: target)
    request.httpMethod = "POST"
    request.timeoutInterval = 8
    request.setValue("close", forHTTPHeaderField: "Connection")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try? JSONSerialization.data(withJSONObject: item)

    session.dataTask(with: request) { [weak self] data, response, _ in
      guard let self else { return }
      let status = (response as? HTTPURLResponse)?.statusCode ?? 0
      var accepted = status == 404  // 中继已清理该指令，过期丢弃
      if status == 200, let data,
         let raw = try? JSONSerialization.jsonObject(with: data),
         let obj = raw as? [String: Any],
         obj["ok"] as? Bool == true {
        accepted = true
      }
      if accepted {
        self.outboxLock.lock()
        if !self.outbox.isEmpty { self.outbox.removeFirst() }
        self.outboxLock.unlock()
        self.stateLock.lock()
        self.resultRetryAttempt = 0
        self.stateLock.unlock()
        self.flushOutbox(gen, done: done)
      } else {
        // 快速失败时不能立刻 done()：那会让 poll 以 0 间隔重试形成紧循环。
        self.publishError("结果回传失败，稍后重试")
        self.scheduleFlushRetry(gen, done: done)
      }
    }.resume()
  }

  /// 结果回传退避：1.2s → 3s → 5s（之后保持 5s），成功或 404 才继续下一轮 poll。
  private func scheduleFlushRetry(_ gen: UInt64, done: @escaping () -> Void) {
    stateLock.lock()
    resultRetryAttempt += 1
    let delay: TimeInterval = resultRetryAttempt <= 1 ? 1.2 : (resultRetryAttempt == 2 ? 3 : 5)
    stateLock.unlock()
    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + delay) { [weak self] in
      guard let self else { return }
      self.stateLock.lock()
      let live = self.started && self.foreground
      self.stateLock.unlock()
      guard live, gen == self.generation else { return }
      self.flushOutbox(gen, done: done)
    }
  }

  /// 只更新错误文案；不读取 @Published state（后台线程读同样不安全）。
  private func publishError(_ message: String) {
    DispatchQueue.main.async { self.lastError = message }
  }

  // MARK: - 工具

  private func url(_ path: String, extra: [String: String] = [:]) -> URL? {
    var components = URLComponents(string: baseUrl + path)
    var items = [
      URLQueryItem(name: "sharecode", value: shareCode),
      URLQueryItem(name: "token", value: token)
    ]
    items.append(contentsOf: extra.map { URLQueryItem(name: $0.key, value: $0.value) })
    components?.queryItems = items
    return components?.url
  }

  private static func describe(_ error: Error) -> String {
    let ns = error as NSError
    if ns.domain == NSURLErrorDomain && ns.code == NSURLErrorTimedOut {
      return "中继响应超时，正在自动重试"
    }
    if ns.domain == NSURLErrorDomain &&
        (ns.code == NSURLErrorNotConnectedToInternet || ns.code == NSURLErrorCannotFindHost) {
      return "无法连接公网中继（当前网络可能无外网或需要网页登录），正在自动重试"
    }
    return "连接中断：\(error.localizedDescription)"
  }
}
