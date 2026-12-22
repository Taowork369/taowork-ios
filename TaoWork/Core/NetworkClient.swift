import Foundation

/// TV 采集网络层：对齐 V2 `Maccms.fetchText`，解决「加载慢 / 中文乱码 / 自签证书被拦」。
///
/// 关键能力（V2 已具备、v3 早期缺失）：
/// 1. 自签证书放行：用户自导入源大量用自签证书，系统 URLSession 会直接拒绝，
///    导致「地址能访问但 App 里加载到超时」。这里用 URLSessionDelegate 放行。
/// 2. 按响应头 charset 解码：GBK/GB18030 采集站返回非 UTF-8，直接用 .utf8 会乱码。
/// 3. HTTP 管线复用 + 合理超时：连接 5s / 读取 8s，与 V2 一致。
/// 4. 分级 TTL 内存缓存：list 3 分钟 / search 30 秒 / detail 5 分钟。
/// 5. 重试：瞬态失败（超时/DNS）快速重试一次，减少「偶尔加载不出来」。
final class NetworkClient {
  static let shared = NetworkClient()

  /// 放行自签证书的 URLSession（仅用于 TV 采集，不用于 App 其他网络）。
  private lazy var session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.timeoutIntervalForRequest = 8
    config.timeoutIntervalForResource = 12
    config.httpMaximumConnectionsPerHost = 6
    config.urlCache = nil  // 自己管缓存，避免重复落盘
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    return URLSession(configuration: config, delegate: SessionDelegate(), delegateQueue: nil)
  }()

  private struct CacheEntry { let value: Data; let at: Date; let ttl: TimeInterval }
  private var cache: [String: CacheEntry] = [:]
  private let lock = NSLock()

  /// 非阻塞双通道调度：只维护在飞计数与等待队列，绝不阻塞任何线程。
  enum Priority: Hashable {
    case interactive
    case background
  }

  private struct Channel {
    let maxConcurrent: Int
    var activeCount = 0
    var pending: [() -> Void] = []
  }

  private var channels: [Priority: Channel] = [
    .interactive: Channel(maxConcurrent: 16),
    .background: Channel(maxConcurrent: 24)
  ]

  /// 所有完成回调统一走专用并发队列，避免调用方线程（可能主线程）被同步拖住。
  private let callbackQueue = DispatchQueue(label: "com.taowork.network.callback", attributes: .concurrent)

  /// 同 cacheKey（无 key 时按 url）正在请求的调用方列表：后续调用追加回调，不重复发请求。
  private struct InFlight {
    var callbacks: [(Data?) -> Void] = []
  }
  private var inFlight: [String: InFlight] = [:]

  // MARK: - 分级 TTL

  enum TTL {
    static let list: TimeInterval = 180
    static let search: TimeInterval = 30
    static let detail: TimeInterval = 300
    static let config: TimeInterval = 300
  }

  private func cached(_ key: String, ttl: TimeInterval) -> Data? {
    lock.lock(); defer { lock.unlock() }
    guard let e = cache[key], Date().timeIntervalSince(e.at) < min(ttl, e.ttl) else {
      cache.removeValue(forKey: key)
      return nil
    }
    return e.value
  }

  private func remember(_ key: String, _ value: Data, ttl: TimeInterval) {
    lock.lock(); cache[key] = CacheEntry(value: value, at: Date(), ttl: ttl); lock.unlock()
  }

  /// 供导入探测写穿缓存：后续 resolveAllConfigs / loadLiveChannels 直接命中，不再二次下载。
  func store(_ data: Data, forKey key: String, ttl: TimeInterval) {
    remember(key, data, ttl: ttl)
  }

  func clearCache() {
    lock.lock(); cache.removeAll(); lock.unlock()
  }

  /// 精确删除单个源的缓存，避免删源后旧数据从缓存复活（不影响其他源）。
  func removeCache(forKey key: String) {
    lock.lock(); cache.removeValue(forKey: key); lock.unlock()
  }

  private func enqueue(_ priority: Priority, _ work: @escaping () -> Void) {
    lock.lock()
    guard var channel = channels[priority] else { lock.unlock(); return }
    if channel.activeCount < channel.maxConcurrent {
      channel.activeCount += 1
      channels[priority] = channel
      lock.unlock()
      work()
    } else {
      channel.pending.append(work)
      channels[priority] = channel
      lock.unlock()
    }
  }

  private func complete(_ priority: Priority) {
    lock.lock()
    guard var channel = channels[priority] else { lock.unlock(); return }
    channel.activeCount = max(0, channel.activeCount - 1)
    let next = channel.pending.isEmpty ? nil : channel.pending.removeFirst()
    if next != nil { channel.activeCount += 1 }
    channels[priority] = channel
    lock.unlock()
    next?()
  }

  // MARK: - 公开接口

  /// 拉取并解码为字符串。cacheKey 为空表示不走缓存。
  func fetchText(
    _ urlString: String,
    cacheKey: String? = nil,
    ttl: TimeInterval = TTL.list,
    priority: Priority = .background,
    timeout: TimeInterval = 5,
    retries: Int = 0,
    done: @escaping (String?) -> Void
  ) {
    fetchData(urlString, cacheKey: cacheKey, ttl: ttl, priority: priority, timeout: timeout, retries: retries) { data in
      guard let data else { done(nil); return }
      done(Self.decode(data))
    }
  }

  /// 拉取原始 Data（配置 / 直播 / 列表 / 详情 / 聚合统一入口）。
  /// - cacheKey 为空仍参与 in-flight 合并（按 url），但不写 TTL 缓存。
  /// - 双通道非阻塞限流；相同 key 的并发调用共享一次网络请求。
  func fetchData(
    _ urlString: String,
    cacheKey: String? = nil,
    ttl: TimeInterval = TTL.config,
    priority: Priority = .background,
    timeout: TimeInterval = 5,
    retries: Int = 0,
    headers: [String: String]? = nil,
    done: @escaping (Data?) -> Void
  ) {
    if let key = cacheKey, let hit = cached(key, ttl: ttl) {
      DispatchQueue.global(qos: .userInitiated).async { done(hit) }
      return
    }
    guard let url = URL(string: urlString) else {
      callbackQueue.async { done(nil) }
      return
    }
    // 带自定义请求头的调用不参与跨调用 in-flight 合并，避免不同 Referer 复用同一请求。
    let flightKey = headers == nil ? (cacheKey ?? urlString) : "\(cacheKey ?? urlString)|h=\(UUID().uuidString)"
    var shouldStart = false
    lock.lock()
    if var entry = inFlight[flightKey] {
      entry.callbacks.append(done)
      inFlight[flightKey] = entry
    } else {
      inFlight[flightKey] = InFlight(callbacks: [done])
      shouldStart = true
    }
    lock.unlock()
    guard shouldStart else { return }

    enqueue(priority) { [weak self] in
      guard let self else { return }
      self.dataTask(url: url, timeout: timeout, retries: retries, headers: headers) { data in
        if let data, let key = cacheKey { self.remember(key, data, ttl: ttl) }
        // 先释放通道并启动下一个等待请求，再分发回调。
        self.complete(priority)
        self.lock.lock()
        let callbacks = self.inFlight.removeValue(forKey: flightKey)?.callbacks ?? []
        self.lock.unlock()
        self.callbackQueue.async {
          for callback in callbacks { callback(data) }
        }
      }
    }
  }

  /// 并发探测多条线路，返回响应最快的那条（性能关键：避免用户点播后卡在慢线路）。
  /// 用 HEAD 请求只读响应头，2.5s 超时；首个成功即回调，其余取消。
  /// 全部失败时回退到第一条候选，保证一定能起播。
  func probeFastest(_ urls: [URL], done: @escaping (URL?) -> Void) {
    guard !urls.isEmpty else { done(nil); return }
    if urls.count == 1 { done(urls[0]); return }

    let lock = NSLock()
    var tasks: [URLSessionDataTask] = []
    var settled = false

    func finish(with url: URL?) {
      lock.lock()
      guard !settled else { lock.unlock(); return }
      settled = true
      let all = tasks
      lock.unlock()
      all.forEach { $0.cancel() }
      done(url)
    }

    for url in urls {
      var request = URLRequest(url: url)
      request.httpMethod = "HEAD"
      request.timeoutInterval = 2.5
      request.setValue("okhttp/3.12.13", forHTTPHeaderField: "User-Agent")
      let task = session.dataTask(with: request) { _, response, error in
        guard error == nil,
              let http = response as? HTTPURLResponse,
              (200..<500).contains(http.statusCode) else { return }
        finish(with: url)
      }
      lock.lock(); tasks.append(task); lock.unlock()
      task.resume()
    }

    // 兜底：3 秒内没有任何线路响应，回退第一条，不让用户干等。
    DispatchQueue.global().asyncAfter(deadline: .now() + 3) {
      finish(with: urls[0])
    }
  }

  private func dataTask(
    url: URL,
    timeout: TimeInterval,
    retries: Int,
    headers: [String: String]? = nil,
    done: @escaping (Data?) -> Void
  ) {
    var request = URLRequest(url: url)
    request.timeoutInterval = timeout
    // V2 用 okhttp UA，大量采集站对浏览器 UA 返回拦截页；对齐后兼容性更好。
    request.setValue("okhttp/3.12.13", forHTTPHeaderField: "User-Agent")
    request.setValue("*/*", forHTTPHeaderField: "Accept")
    for (field, value) in headers ?? [:] { request.setValue(value, forHTTPHeaderField: field) }
    session.dataTask(with: request) { data, response, error in
      guard let data,
            let http = response as? HTTPURLResponse,
            (200..<400).contains(http.statusCode) else {
        // 仅瞬态失败（超时 / 连接中断）且调用方允许时才重试。
        let transient = error != nil && response == nil
        if transient, retries > 0 {
          self.dataTask(url: url, timeout: timeout, retries: retries - 1, headers: headers, done: done)
        } else {
          done(nil)
        }
        return
      }
      done(data)
    }.resume()
  }

  /// 按响应字节自动识别编码：UTF-8 优先，失败回退 GB18030。
  /// 采集站多数不写 charset，所以优先严格 UTF-8 解码，失败即用 GB18030（覆盖 GBK/GB2312）。
  static func decode(_ data: Data) -> String {
    var bytes = [UInt8](data)
    if bytes.count >= 3, bytes[0] == 0xEF, bytes[1] == 0xBB, bytes[2] == 0xBF {
      bytes = Array(bytes.dropFirst(3))  // UTF-8 BOM
    }
    if let utf8 = String(bytes: bytes, encoding: .utf8) { return utf8 }
    // GB18030 是 GBK/GB2312 超集，CFString 编码常量 0x80000630。
    let gb18030 = CFStringEncoding(0x80000630)
    let cf = bytes.withUnsafeBufferPointer { buf -> CFString? in
      guard let base = buf.baseAddress else { return nil }
      return CFStringCreateWithBytes(nil, base, bytes.count, gb18030, false)
    }
    if let cf { return cf as String }
    return String(decoding: bytes, as: UTF8.self)
  }

  /// 从 Data 解码并通过 URLComponents 补齐相对封面地址（对齐 V2 absolutePic）。
  static func absolutePic(_ pic: String, base: String) -> String {
    let p = pic.trimmingCharacters(in: .whitespacesAndNewlines)
    if p.isEmpty { return "" }
    if p.hasPrefix("http://") || p.hasPrefix("https://") { return p }
    guard let b = URL(string: base), let scheme = b.scheme, let host = b.host else { return p }
    let port = b.port.map { ":\($0)" } ?? ""
    let origin = scheme + "://" + host + port
    if p.hasPrefix("//") { return scheme + ":" + p }
    if p.hasPrefix("/") { return origin + p }
    return origin + "/" + p
  }

  // MARK: - 自签证书放行

  private final class SessionDelegate: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession,
                    didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
      // 只对 serverTrust 放行；用户自导入的影视采集站大量使用自签证书。
      if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
         let trust = challenge.protectionSpace.serverTrust {
        completionHandler(.useCredential, URLCredential(trust: trust))
      } else {
        completionHandler(.performDefaultHandling, nil)
      }
    }
  }
}
