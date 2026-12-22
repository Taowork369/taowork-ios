import SwiftUI
import ImageIO
import CryptoKit

/// 网络封面加载 + 三级缓存 + 按 URL 请求合并 + 后台预解码。
///
/// 对照 MarcoMovie `PosterImageLoader` 的实现要点：
/// - 同步内存快路径，滚动时不再闪占位图；
/// - `URLCache` + 自建磁盘缓存保存**原始字节**，同一张图可按不同尺寸重复降采样；
/// - 同一 URL 并发只下载一次（in-flight 按 URL 合并，不再按 URL+尺寸拆开），
///   这是 prefetch 能真正命中的前提；
/// - 后台 ImageIO 降采样 + iOS 15 `preparingForDisplay()` 预解码，主线程不解码大图；
/// - 后台低优先级 prefetch：前 12 张预解码，其余只预热字节，滚动到时 0 次网络请求；
/// - Hero / 详情页用 1200~1600px 目标，避免放大后被降采样糊掉。
struct CoverImage: View {
  let urlString: String
  var base: String = ""
  var cornerRadius: CGFloat = DesignToken.Radius.standard
  var placeholderSymbol: String = "photo"
  /// 目标解码边长（像素）。用户硬要求「封面必须超清」：
  /// 网格默认 1600，Hero / 详情 2160（4K 短边）。>=1100 时 MMPosterLoader 把
  /// maccms 缩略图升到 l 图、豆瓣升 large、TMDB 升 w1280；请求上限随之提高。
  /// 注意：源站封面原图多为 600~1200px，请求更高只会命中「原图上限」，不会虚构细节；
  /// 真正清晰度由源图决定，这里的分级保证「有多少细节就取多少」，同时缓存+预解码保证速度。
  var maxPixel: CGFloat = 1600
  var priority: CoverPriority = .visible

  @State private var image: UIImage?
  @State private var loadedURL: String = ""
  @State private var loadedPixel: CGFloat = 0

  private var resolvedURL: String {
    CoverImage.absolute(urlString, base: base)
  }

  var body: some View {
    ZStack {
      if let image, loadedURL == resolvedURL, loadedPixel == maxPixel {
        Image(uiImage: image)
          .resizable()
          .scaledToFill()
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      } else {
        ZStack {
          Rectangle().fill(Color.secondary.opacity(0.12))
          Image(systemName: placeholderSymbol)
            .font(.system(size: 22, weight: .regular))
            .foregroundStyle(Color.secondary.opacity(0.5))
        }
      }
    }
    .clipped()
    .cornerRadius(cornerRadius)
    .task(id: "\(resolvedURL)|\(Int(maxPixel))") {
      await load(resolvedURL)
    }
  }

  @MainActor
  private func load(_ key: String) async {
    // 不用 URL(string:) 预校验：采集站封面常含中文/空格/@Referer= 内联头，
    // 裸 URL(string:) 会解析失败导致封面永远加载不出来。MMPosterLoader 内部用 makeSafeURL 做百分号编码。
    guard !key.isEmpty else { return }
    if let cached = ImageCache.shared.get(key, maxPixel: maxPixel) {
      image = cached
      loadedURL = key
      loadedPixel = maxPixel
      return
    }
    let loaded = await ImageCache.shared.loadAsync(
      key: key, maxPixel: maxPixel, priority: priority
    )
    guard let loaded else { return }
    image = loaded
    loadedURL = key
    loadedPixel = maxPixel
  }

  /// 相对路径补全：// → https:，/path → scheme://host + path。
  static func absolute(_ pic: String, base: String) -> String {
    let p = pic.trimmingCharacters(in: .whitespacesAndNewlines)
    if p.isEmpty { return "" }
    if p.hasPrefix("http://") || p.hasPrefix("https://") { return p }
    if p.hasPrefix("//") { return "https:" + p }
    guard let b = URL(string: base), let scheme = b.scheme, let host = b.host else { return p }
    if p.hasPrefix("/") { return scheme + "://" + host + p }
    // maccms 相对路径可能不带前导斜杠，如 "upload/vod.jpg"。
    var root = scheme + "://" + host
    let path = b.path  // URL.path 是非 Optional String（iOS 15）。
    if !path.isEmpty, path != "/" { root += path.hasSuffix("/") ? path : path + "/" }
    return root + p
  }
}

// MARK: - 封面加载优先级（对齐 mm 的三条 lane）

enum CoverPriority {
  case hero
  case visible
  case prefetch
}

/// Task 是值类型，不能用 `===` 比较；用引用包装做 in-flight 身份判定。
private final class CoverDataTask {
  let task: Task<Data?, Never>
  init(_ task: Task<Data?, Never>) { self.task = task }
}

/// 解码并发闸门（对标大厂图片库）：Task.detached 无上限时会同时解码几十张大图，
/// 造成内存尖峰与 CPU 争抢主线程。用异步计数信号量把并发解码限制在 3 个以内，
/// 不阻塞 GCD/协作线程池线程（不用 DispatchSemaphore.wait 阻塞线程）。
private final class DecodeGate {
  private let limit = 3
  private let lock = NSLock()
  private var running = 0
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func acquire() async {
    // 判定与入队必须在同一把锁内完成，否则 release 可能看到空 waiters 而丢名额。
    await withCheckedContinuation { continuation in
      lock.lock()
      if running < limit {
        running += 1
        lock.unlock()
        continuation.resume()
      } else {
        waiters.append(continuation)
        lock.unlock()
      }
    }
  }

  func release() {
    lock.lock()
    if !waiters.isEmpty {
      // 名额直接移交给下一个等待者，running 不变。
      let next = waiters.removeFirst()
      lock.unlock()
      next.resume()
    } else {
      if running > 0 { running -= 1 }
      lock.unlock()
    }
  }
}

/// 内存图片 + 原始字节 + URLCache + 磁盘缓存 + 请求合并。
final class ImageCache {
  static let shared = ImageCache()

  private let decodeGate = DecodeGate()
  private let memory = NSCache<NSString, UIImage>()
  /// 同一 URL 的原始字节：prefetch 与高清详情共用，避免重复下载。
  private let rawMemory = NSCache<NSString, NSData>()
  private let urlCache = URLCache(
    memoryCapacity: 16 * 1024 * 1024,
    diskCapacity: 96 * 1024 * 1024,
    diskPath: "tw_covers_urlcache"
  )
  private lazy var session: URLSession = {
    let config = URLSessionConfiguration.default
    config.timeoutIntervalForRequest = 6
    config.timeoutIntervalForResource = 12
    config.httpMaximumConnectionsPerHost = 12
    config.urlCache = urlCache
    config.requestCachePolicy = .useProtocolCachePolicy
    return URLSession(configuration: config, delegate: CoverSessionDelegate(), delegateQueue: nil)
  }()

  private let diskDir: URL? = {
    let urls = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
    return urls.first?.appendingPathComponent("tw_covers_v3", isDirectory: true)
  }()
  private let diskQueue = DispatchQueue(label: "tw.cover.disk.write", qos: .utility)
  private let diskReadQueue = DispatchQueue(label: "tw.cover.disk.read", qos: .userInitiated)
  private let stateQueue = DispatchQueue(label: "tw.cover.state", qos: .utility)
  private let indexLock = NSLock()
  /// 按 URL 合并，关键：尺寸不同不代表要下载两次。
  private var inFlight: [String: CoverDataTask] = [:]
  private var diskIndex: Set<String>?
  /// 仅在 diskQueue 上读写：累计写入次数，每 24 次触发一次 LRU 裁剪。
  private var writesSincePrune = 0
  /// 预热治理：单飞队列 + 已处理 URL 集合，避免同一 URL 反复预热 / 多个 detached Task 风暴。
  private var prefetchQueue: [String] = []
  private var prefetchedURLs: Set<String> = []
  private var prefetchRunning = false

  init() {
    // cost 现在按真实像素计（见 set），保守设 220MB 真实位图上限：
    // 真机曾冲到 884MB 被 jetsam 杀掉，这里留足安全余量；配合收到内存警告即清空，
    // 磁盘缓存仍保留原始字节可随时重采样，命中率不受太大影响。
    memory.totalCostLimit = 220 * 1024 * 1024
    memory.countLimit = 96
    rawMemory.totalCostLimit = 64 * 1024 * 1024
    rawMemory.countLimit = 120
    if let dir = diskDir {
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      diskQueue.async { [weak self] in
        guard let self = self, let dir = self.diskDir else { return }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        self.indexLock.lock()
        self.diskIndex = Set(names)
        self.indexLock.unlock()
        // 启动时做一次 LRU 裁剪，防止长期积累占满磁盘。
        self.pruneDiskCacheOnDiskQueue()
      }
    }
    NotificationCenter.default.addObserver(
      forName: UIApplication.didReceiveMemoryWarningNotification,
      object: nil, queue: .main
    ) { [weak self] _ in
      self?.memory.removeAllObjects()
      self?.rawMemory.removeAllObjects()
    }
  }

  // MARK: - 同步内存快路径

  func get(_ key: String, maxPixel: CGFloat) -> UIImage? {
    memory.object(forKey: Self.imageKey(key, maxPixel: maxPixel) as NSString)
  }

  private func set(_ image: UIImage, key: String, maxPixel: CGFloat) {
    // 【内存真凶修复】image.size 是「点尺寸(pt)」不是像素。解码图 scale=2.0 时，
    // 2160px 的图 size 只有 1080pt，用 size*4 估算 cost 会把真实位图内存低估 4 倍，
    // 导致 totalCostLimit=180MB 实际放行约 720MB 位图——真机实测内存飙到 884MB，
    // 触发系统内存压缩把主线程拖到 7s、进而被 jetsam 杀掉（foreground-crash）。
    // 必须用 cgImage 的真实像素字节数计 cost，绝不调用 pngData()（旧版卡主线程根因）。
    let pixelW = image.cgImage?.width ?? Int(image.size.width * image.scale)
    let pixelH = image.cgImage?.height ?? Int(image.size.height * image.scale)
    let cost = pixelW * pixelH * 4
    memory.setObject(image, forKey: Self.imageKey(key, maxPixel: maxPixel) as NSString, cost: cost)
  }

  private static func imageKey(_ key: String, maxPixel: CGFloat) -> String {
    "\(key)|\(Int(maxPixel))"
  }

  // MARK: - 加载

  func loadAsync(
    key: String,
    maxPixel: CGFloat,
    priority: CoverPriority
  ) async -> UIImage? {
    if let hit = get(key, maxPixel: maxPixel) { return hit }
    let preferHighRes = maxPixel >= 1100
    guard let data = await byteData(key: key, priority: priority, preferHighRes: preferHighRes,
                                    requestPixel: maxPixel) else { return nil }
    // 关键性能修复：降采样必须在后台线程做。
    // 此前 loadAsync 被 @MainActor 的 CoverImage.load() 调用，await 挂起后延续回到主线程，
    // 紧随其后的 downsample 里 CGImageSourceCreateThumbnailAtIndex / UIGraphicsImageRenderer /
    // preparingForDisplay() 全部同步跑在主线程 —— TV 页 5 张 2160px 轮播 + 大量网格封面
    // 陆续解码，实测主线程阻塞 3.5~5s。放到 detached 后台解码，主线程只做 NSCache 写入。
    await decodeGate.acquire()
    let image = await Task.detached(priority: .utility) {
      Self.downsample(data: data, maxPixel: maxPixel)
    }.value
    await decodeGate.release()
    guard let image else { return nil }
    set(image, key: key, maxPixel: maxPixel)
    return image
  }

  /// 取原始字节：内存 → 磁盘 → 网络（按 URL 合并）。
  private func byteData(key: String, priority: CoverPriority, preferHighRes: Bool,
                        requestPixel: CGFloat = 1600) async -> Data? {
    let rawKey = key as NSString
    if let hit = rawMemory.object(forKey: rawKey) { return hit as Data }

    let taskKey = key
    if let existing = stateQueue.sync(execute: { inFlight[taskKey] }) {
      return await existing.task.value
    }

    let qos: TaskPriority = priority == .hero ? .userInitiated : (priority == .visible ? .utility : .background)
    let newTask = Task.detached(priority: qos) { [weak self] () -> Data? in
      guard let self = self else { return nil }
      if let disk = await self.diskData(key) {
        self.rawMemory.setObject(disk as NSData, forKey: rawKey, cost: disk.count)
        return disk
      }
      // 照搬 mm：图床反盗链 + 多阶段重试 + 高清 URL 升级。
      guard let data = await MMPosterLoader.fetchData(
        urlString: key, preferHighRes: preferHighRes,
        maxPixelDimension: preferHighRes ? requestPixel : 620, session: self.session
      ) else { return nil }
      self.rawMemory.setObject(data as NSData, forKey: rawKey, cost: data.count)
      self.writeDisk(data, key: key)
      return data
    }
    let wrapper = CoverDataTask(newTask)
    stateQueue.sync { inFlight[taskKey] = wrapper }

    let data = await newTask.value
    stateQueue.sync {
      if inFlight[taskKey] === wrapper { inFlight.removeValue(forKey: taskKey) }
    }
    return data
  }

  /// 后台预热：单飞队列，已处理 URL 直接跳过；单批最多 36 张，maxPixel 由调用方给定。
  /// 不再每次 items.count 变化就新开 Task.detached（此前造成 96 张 × 多次的预热风暴）。
  func prefetch(urls: [String], maxPixel: CGFloat = 620) {
    let keys = Array(urls.compactMap { url in
      let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.hasPrefix("http") ? trimmed : nil
    }.prefix(36))
    guard !keys.isEmpty else { return }
    let shouldStart = stateQueue.sync { () -> Bool in
      for key in keys where !prefetchedURLs.contains(key) {
        prefetchedURLs.insert(key)
        prefetchQueue.append(key)
      }
      if prefetchRunning { return false }
      prefetchRunning = true
      return true
    }
    guard shouldStart else { return }

    Task.detached(priority: .background) { [weak self] in
      guard let self else { return }
      while true {
        let batch: [String] = self.stateQueue.sync {
          let taken = Array(self.prefetchQueue.prefix(36))
          if !taken.isEmpty { self.prefetchQueue.removeFirst(taken.count) }
          if self.prefetchQueue.isEmpty { self.prefetchRunning = false }
          return taken
        }
        if batch.isEmpty { break }
        for (index, key) in batch.enumerated() {
          if Task.isCancelled { break }
          if index < 8 {
            if self.get(key, maxPixel: maxPixel) == nil {
              _ = await self.loadAsync(key: key, maxPixel: maxPixel, priority: .prefetch)
            }
          } else if self.rawMemory.object(forKey: key as NSString) == nil {
            _ = await self.byteData(key: key, priority: .prefetch, preferHighRes: maxPixel >= 1100)
          }
        }
      }
    }
  }

  func clearCache() {
    let tasks = stateQueue.sync { () -> [CoverDataTask] in
      let all = Array(inFlight.values)
      inFlight.removeAll()
      return all
    }
    tasks.forEach { $0.task.cancel() }
    stateQueue.sync {
      prefetchedURLs.removeAll()
      prefetchQueue.removeAll()
    }
    memory.removeAllObjects()
    rawMemory.removeAllObjects()
    urlCache.removeAllCachedResponses()
    indexLock.lock()
    diskIndex = nil
    indexLock.unlock()
    diskQueue.async { [weak self] in
      guard let dir = self?.diskDir else { return }
      try? FileManager.default.removeItem(at: dir)
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
  }

  // MARK: - 磁盘缓存（保存原始字节，可反复高清重采样）

  private func diskPath(_ key: String) -> URL? {
    guard let dir = diskDir else { return nil }
    return dir.appendingPathComponent(Self.sha256(key) + ".img")
  }

  private static func sha256(_ input: String) -> String {
    let digest = SHA256.hash(data: Data(input.utf8))
    return digest.map { String(format: "%02x", Int($0)) }.joined()
  }

  private func diskIndexMayContain(_ fileName: String) -> Bool {
    indexLock.lock(); defer { indexLock.unlock() }
    guard let index = diskIndex else { return true }
    return index.contains(fileName)
  }

  private func diskData(_ key: String) async -> Data? {
    guard let path = diskPath(key) else { return nil }
    let fileName = path.lastPathComponent
    // mm 的关键优化：文件名索引 miss 时 0ms 返回，不做 stat 系统调用。
    guard diskIndexMayContain(fileName) else { return nil }
    return await withCheckedContinuation { continuation in
      diskReadQueue.async {
        guard let data = try? Data(contentsOf: path), !data.isEmpty else {
          continuation.resume(returning: nil)
          return
        }
        continuation.resume(returning: data)
      }
    }
  }

  private func writeDisk(_ data: Data, key: String) {
    guard let path = diskPath(key) else { return }
    diskQueue.async { [weak self] in
      guard let self = self else { return }
      try? data.write(to: path, options: [.atomic])
      self.indexLock.lock()
      self.diskIndex?.insert(path.lastPathComponent)
      self.indexLock.unlock()
      // 每写入 24 张做一次 LRU 裁剪，均摊开销、不阻塞单次写入。
      self.writesSincePrune += 1
      if self.writesSincePrune >= 24 {
        self.writesSincePrune = 0
        self.pruneDiskCacheOnDiskQueue()
      }
    }
  }

  /// 磁盘封面缓存 LRU：超过 150MB 时按修改时间淘汰最旧文件，裁到 110MB。
  /// 必须在 diskQueue 上调用（串行，无需额外锁）。
  private func pruneDiskCacheOnDiskQueue() {
    guard let dir = diskDir else { return }
    guard let entries = try? FileManager.default.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
      options: [.skipsHiddenFiles]
    ) else { return }
    var items: [(url: URL, size: Int, date: Date)] = []
    var total = 0
    for url in entries {
      guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
            let size = values.fileSize, let date = values.contentModificationDate else { continue }
      items.append((url, size, date))
      total += size
    }
    let maxBytes = 150 * 1024 * 1024
    let targetBytes = 110 * 1024 * 1024
    guard total > maxBytes else { return }
    items.sort { $0.date < $1.date }
    var evictedNames: [String] = []
    for item in items {
      if total <= targetBytes { break }
      if (try? FileManager.default.removeItem(at: item.url)) != nil {
        evictedNames.append(item.url.lastPathComponent)
        total -= item.size
      }
    }
    if !evictedNames.isEmpty {
      let removed = Set(evictedNames)
      indexLock.lock()
      diskIndex?.subtract(removed)
      indexLock.unlock()
    }
  }

  // MARK: - 降采样（照搬 mm 的 decodeDownsampledImage）

  /// ImageIO 降采样 + iOS 15 预解码，全部在后台线程执行。
  static func downsample(data: Data, maxPixel: CGFloat) -> UIImage? {
    MMPosterLoader.decodeDownsampledImage(from: data, maxPixelDimension: maxPixel)
  }
}

/// 用户自导入采集站的封面经常是自签证书，沿用 NetworkClient 的放行策略。
private final class CoverSessionDelegate: NSObject, URLSessionDelegate {
  func urlSession(
    _ session: URLSession,
    didReceive challenge: URLAuthenticationChallenge,
    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
  ) {
    if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
       let trust = challenge.protectionSpace.serverTrust {
      completionHandler(.useCredential, URLCredential(trust: trust))
    } else {
      completionHandler(.performDefaultHandling, nil)
    }
  }
}
