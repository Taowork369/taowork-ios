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
  /// 目标解码边长（像素）。卡片 620、Hero 1200、详情 1600。
  var maxPixel: CGFloat = 620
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
    guard !key.isEmpty, let url = URL(string: key) else { return }
    if let cached = ImageCache.shared.get(key, maxPixel: maxPixel) {
      image = cached
      loadedURL = key
      loadedPixel = maxPixel
      return
    }
    let loaded = await ImageCache.shared.loadAsync(
      key: key, url: url, maxPixel: maxPixel, priority: priority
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

/// 内存图片 + 原始字节 + URLCache + 磁盘缓存 + 请求合并。
final class ImageCache {
  static let shared = ImageCache()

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

  init() {
    memory.totalCostLimit = 180 * 1024 * 1024
    memory.countLimit = 600
    rawMemory.totalCostLimit = 72 * 1024 * 1024
    rawMemory.countLimit = 160
    if let dir = diskDir {
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
      diskQueue.async { [weak self] in
        guard let self = self, let dir = self.diskDir else { return }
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
      self?.rawMemory.removeAllObjects()
    }
  }

  // MARK: - 同步内存快路径

  func get(_ key: String, maxPixel: CGFloat) -> UIImage? {
    memory.object(forKey: Self.imageKey(key, maxPixel: maxPixel) as NSString)
  }

  private func set(_ image: UIImage, key: String, maxPixel: CGFloat) {
    // cost 用像素估算，绝不调用 pngData()（旧版卡主线程的根因）。
    let cost = Int(image.size.width * image.size.height * 4)
    memory.setObject(image, forKey: Self.imageKey(key, maxPixel: maxPixel) as NSString, cost: cost)
  }

  private static func imageKey(_ key: String, maxPixel: CGFloat) -> String {
    "\(key)|\(Int(maxPixel))"
  }

  // MARK: - 加载

  func loadAsync(
    key: String,
    url: URL,
    maxPixel: CGFloat,
    priority: CoverPriority
  ) async -> UIImage? {
    if let hit = get(key, maxPixel: maxPixel) { return hit }
    guard let data = await byteData(key: key, url: url, priority: priority) else { return nil }
    guard let image = Self.downsample(data: data, maxPixel: maxPixel) else { return nil }
    set(image, key: key, maxPixel: maxPixel)
    return image
  }

  /// 取原始字节：内存 → 磁盘 → 网络（按 URL 合并）。
  private func byteData(key: String, url: URL, priority: CoverPriority) async -> Data? {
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
      guard let data = await self.download(key: key, url: url) else { return nil }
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

  /// 后台预热：前 12 张直接解码（首屏秒开），其余只把字节落盘，滚动到时无需网络。
  func prefetch(urls: [String], maxPixel: CGFloat = 620) {
    let keys = Array(urls.compactMap { url in
      let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
      return trimmed.hasPrefix("http") ? trimmed : nil
    }.prefix(72))
    guard !keys.isEmpty else { return }
    Task.detached(priority: .background) { [weak self] in
      guard let self = self else { return }
      for (index, key) in keys.enumerated() {
        if Task.isCancelled { return }
        guard let url = URL(string: key) else { continue }
        if index < 12 {
          if self.get(key, maxPixel: maxPixel) == nil {
            _ = await self.loadAsync(key: key, url: url, maxPixel: maxPixel, priority: .prefetch)
          }
        } else if self.rawMemory.object(forKey: key as NSString) == nil {
          _ = await self.byteData(key: key, url: url, priority: .prefetch)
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
    }
  }

  // MARK: - 网络

  private func download(key: String, url: URL) async -> Data? {
    var request = URLRequest(url: url)
    request.timeoutInterval = 6
    request.setValue("okhttp/3.12.13", forHTTPHeaderField: "User-Agent")
    request.setValue("image/avif,image/webp,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
    do {
      let (data, response) = try await session.data(for: request)
      guard let http = response as? HTTPURLResponse,
            (200..<400).contains(http.statusCode),
            !data.isEmpty else { return nil }
      return data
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
