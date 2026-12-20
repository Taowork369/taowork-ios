import SwiftUI
import ImageIO
import CryptoKit

/// 网络封面加载 + 三级缓存 + 同 URL 请求合并 + 后台预解码。
///
/// 对照 MarcoMovie `PosterImageLoader` 的实现要点（只移植本项目需要的部分）：
/// - 同步内存快路径，滚动时不再闪占位图；
/// - `URLCache` + 自建磁盘缓存，磁盘文件名用 SHA-256（旧版用 `hashValue`，进程重启后必失效）；
/// - 同一 URL 并发只发一次请求（in-flight 合并），避免海报墙重复下载；
/// - 后台 ImageIO 降采样 + iOS 15 `preparingForDisplay()` 预解码，主线程不解码大图；
/// - 后台低优先级 prefetch，进入页面前先把首屏后续海报预热；
/// - 自签证书放行与 okhttp UA，兼容用户自导入的采集站封面。
struct CoverImage: View {
  let urlString: String
  var base: String = ""
  var cornerRadius: CGFloat = DesignToken.Radius.standard
  var placeholderSymbol: String = "photo"
  /// 目标解码边长（像素）。海报墙 480 足够，Hero 传 900~1080。
  var maxPixel: CGFloat = 480

  @State private var image: UIImage?
  @State private var loadedURL: String = ""

  private var resolvedURL: String {
    CoverImage.absolute(urlString, base: base)
  }

  var body: some View {
    ZStack {
      if let image, loadedURL == resolvedURL {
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
    .task(id: resolvedURL) {
      await load(resolvedURL)
    }
  }

  @MainActor
  private func load(_ key: String) async {
    guard !key.isEmpty, let url = URL(string: key) else { return }
    if let cached = ImageCache.shared.get(key, maxPixel: maxPixel) {
      image = cached
      loadedURL = key
      return
    }
    let loaded = await ImageCache.shared.loadAsync(
      key: key, url: url, maxPixel: maxPixel, priority: .visible
    )
    guard let loaded else { return }
    image = loaded
    loadedURL = key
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

/// 内存 NSCache + URLCache + 磁盘缓存 + 请求合并。
/// Task 是值类型，不能用 `===` 比较；用引用包装做 in-flight 身份判定。
private final class CoverLoadTask {
  let task: Task<UIImage?, Never>
  init(_ task: Task<UIImage?, Never>) { self.task = task }
}

final class ImageCache {
  static let shared = ImageCache()

  private let memory = NSCache<NSString, UIImage>()
  private let urlCache = URLCache(
    memoryCapacity: 16 * 1024 * 1024,
    diskCapacity: 64 * 1024 * 1024,
    diskPath: "tw_covers_urlcache"
  )
  private lazy var session: URLSession = {
    let config = URLSessionConfiguration.default
    config.timeoutIntervalForRequest = 8
    config.timeoutIntervalForResource = 16
    config.httpMaximumConnectionsPerHost = 6
    config.urlCache = urlCache
    config.requestCachePolicy = .useProtocolCachePolicy
    return URLSession(configuration: config, delegate: CoverSessionDelegate(), delegateQueue: nil)
  }()

  private let diskDir: URL? = {
    let urls = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
    return urls.first?.appendingPathComponent("tw_covers_v2", isDirectory: true)
  }()
  private let diskQueue = DispatchQueue(label: "tw.cover.disk.write", qos: .utility)
  private let diskReadQueue = DispatchQueue(label: "tw.cover.disk.read", qos: .userInitiated)
  private let stateQueue = DispatchQueue(label: "tw.cover.state", qos: .utility)
  private let indexLock = NSLock()
  private var inFlight: [String: CoverLoadTask] = [:]
  private var diskIndex: Set<String>?

  init() {
    memory.totalCostLimit = 96 * 1024 * 1024
    memory.countLimit = 400
    if let dir = diskDir {
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      diskQueue.async { [weak self] in
        guard let self, let dir = self.diskDir else { return }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        self.indexLock.lock()
        self.diskIndex = Set(names)
        self.indexLock.unlock()
      }
    }
    NotificationCenter.default.addObserver(
      forName: UIApplication.didReceiveMemoryWarningNotification,
      object: nil, queue: .main
    ) { [weak self] _ in
      self?.memory.removeAllObjects()
    }
  }

  // MARK: - 同步内存快路径

  func get(_ key: String, maxPixel: CGFloat) -> UIImage? {
    memory.object(forKey: Self.memoryKey(key, maxPixel: maxPixel) as NSString)
  }

  private func set(_ image: UIImage, key: String, maxPixel: CGFloat) {
    // cost 用像素估算，绝不调用 pngData()（旧版卡主线程的根因）。
    let cost = Int(image.size.width * image.size.height * 4)
    memory.setObject(image, forKey: Self.memoryKey(key, maxPixel: maxPixel) as NSString, cost: cost)
  }

  private static func memoryKey(_ key: String, maxPixel: CGFloat) -> String {
    "\(key)|\(Int(maxPixel))"
  }

  // MARK: - 加载（请求合并）

  func loadAsync(
    key: String,
    url: URL,
    maxPixel: CGFloat,
    priority: CoverPriority
  ) async -> UIImage? {
    if let hit = get(key, maxPixel: maxPixel) { return hit }

    let taskKey = Self.memoryKey(key, maxPixel: maxPixel)
    if let existing = stateQueue.sync(execute: { inFlight[taskKey] }) {
      return await existing.task.value
    }
    let qos: TaskPriority = priority == .hero ? .userInitiated : (priority == .visible ? .utility : .background)
    let newTask = Task.detached(priority: qos) { [weak self] () -> UIImage? in
      guard let self = self else { return nil }
      if let disk = await self.diskImage(key, maxPixel: maxPixel) {
        self.set(disk, key: key, maxPixel: maxPixel)
        return disk
      }
      guard let image = await self.download(key: key, url: url, maxPixel: maxPixel) else { return nil }
      self.set(image, key: key, maxPixel: maxPixel)
      return image
    }
    let wrapper = CoverLoadTask(newTask)
    stateQueue.sync { inFlight[taskKey] = wrapper }

    let image = await newTask.value
    stateQueue.sync {
      if inFlight[taskKey] === wrapper { inFlight.removeValue(forKey: taskKey) }
    }
    return image
  }

  /// 后台低速预热：只取首屏附近有限张，避免与可见请求抢带宽。
  func prefetch(urls: [String], maxPixel: CGFloat = 360) {
    let keys = Array(urls.compactMap { url in
      let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.hasPrefix("http") ? trimmed : nil
    }.prefix(24))
    guard !keys.isEmpty else { return }
    Task.detached(priority: .background) { [weak self] in
      guard let self = self else { return }
      for key in keys {
        if Task.isCancelled { return }
        guard let url = URL(string: key), self.get(key, maxPixel: maxPixel) == nil else { continue }
        _ = await self.loadAsync(key: key, url: url, maxPixel: maxPixel, priority: .prefetch)
      }
    }
  }

  func clearCache() {
    let tasks = stateQueue.sync { () -> [CoverLoadTask] in
      let all = Array(inFlight.values)
      inFlight.removeAll()
      return all
    }
    tasks.forEach { $0.task.cancel() }
    memory.removeAllObjects()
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

  // MARK: - 磁盘缓存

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

  private func diskImage(_ key: String, maxPixel: CGFloat) async -> UIImage? {
    guard let path = diskPath(key) else { return nil }
    let fileName = path.lastPathComponent
    // mm 的关键优化：内存文件名索引命中失败时 0ms 返回，不做 stat 系统调用。
    guard diskIndexMayContain(fileName) else { return nil }
    return await withCheckedContinuation { continuation in
      diskReadQueue.async {
        guard let data = try? Data(contentsOf: path), !data.isEmpty else { continuation.resume(returning: nil); return }
        let image = Self.downsample(data: data, maxPixel: maxPixel)
        continuation.resume(returning: image)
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
    }
  }

  // MARK: - 网络

  private func download(key: String, url: URL, maxPixel: CGFloat) async -> UIImage? {
    var request = URLRequest(url: url)
    request.timeoutInterval = 8
    request.setValue("okhttp/3.12.13", forHTTPHeaderField: "User-Agent")
    request.setValue("image/avif,image/webp,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
    do {
      let (data, response) = try await session.data(for: request)
      guard let http = response as? HTTPURLResponse,
            (200..<400).contains(http.statusCode),
            !data.isEmpty else { return nil }
      guard let image = Self.downsample(data: data, maxPixel: maxPixel) else { return nil }
      writeDisk(data, key: key)
      return image
    } catch {
      return nil
    }
  }

  /// ImageIO 降采样 + iOS 15 预解码，全部在后台线程执行。
  static func downsample(data: Data, maxPixel: CGFloat) -> UIImage? {
    let sourceOpts = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithData(data as CFData, sourceOpts) else {
      return UIImage(data: data)
    }
    let clamped = max(64, Int(maxPixel))
    let thumbOpts = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: clamped,
      kCGImageSourceCreateThumbnailWithTransform: true
    ] as CFDictionary
    var image: UIImage?
    if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts) {
      image = UIImage(cgImage: cg)
    } else if let cg = CGImageSourceCreateImageAtIndex(source, 0, nil) {
      image = UIImage(cgImage: cg)
    }
    guard var result = image else { return UIImage(data: data) }
    if #available(iOS 15.0, *), let prepared = result.preparingForDisplay() {
      result = prepared
    }
    return result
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
