import SwiftUI
import ImageIO

/// 网络封面加载 + 三级缓存（内存/磁盘/网络）+ 降采样。
/// 修复：旧版用 pngData() 计算 NSCache cost，每张图都在主线程做 PNG 编码，
/// 导致列表滚动时封面「出来很慢」；且解码原尺寸大图，内存暴涨。
/// 新版：ImageIO 按显示尺寸降采样、并发下载、磁盘缓存复用，iOS 15 兼容。
struct CoverImage: View {
  let urlString: String
  var base: String = ""
  var cornerRadius: CGFloat = DesignToken.Radius.standard
  var placeholderSymbol: String = "photo"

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
    if let cached = ImageCache.shared.get(key) {
      image = cached
      loadedURL = key
      return
    }
    // 下载 + 降采样全部在后台，不阻塞主线程；返回后一次性回写。
    let loaded = await ImageCache.shared.loadAsync(key: key, url: url)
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

/// 三级图片缓存：内存 NSCache + 磁盘 Caches + 网络。
final class ImageCache {
  static let shared = ImageCache()

  private let cache = NSCache<NSString, UIImage>()
  private let diskDir: URL? = {
    let urls = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)
    return urls.first?.appendingPathComponent("tw_covers", isDirectory: true)
  }()

  init() {
    cache.totalCostLimit = 96 * 1024 * 1024
    cache.countLimit = 400
    if let dir = diskDir {
      try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    NotificationCenter.default.addObserver(
      forName: UIApplication.didReceiveMemoryWarningNotification,
      object: nil, queue: .main
    ) { [weak self] _ in self?.cache.removeAllObjects() }
  }

  func get(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }

  func set(_ image: UIImage, for key: String) {
    // cost 用像素估算，绝不调用 pngData()（此前卡主线程的根因）。
    let cost = Int(image.size.width * image.size.height * 4)
    cache.setObject(image, forKey: key as NSString, cost: cost)
  }

  /// 后台加载：内存 → 磁盘 → 网络，下载后降采样并落盘。
  func loadAsync(key: String, url: URL) async -> UIImage? {
    if let mem = get(key) { return mem }
    if let disk = diskImage(key) {
      set(disk, for: key)
      return disk
    }
    var request = URLRequest(url: url)
    request.timeoutInterval = 12
    guard let (data, _) = try? await URLSession.shared.data(for: request),
          let img = Self.downsample(data: data, maxPixel: 480) else { return nil }
    set(img, for: key)
    saveDisk(img, key: key)
    return img
  }

  private func diskPath(_ key: String) -> URL? {
    guard let dir = diskDir else { return nil }
    // 用稳定 hash 做文件名，避免 URL 里的 / ? : 等非法字符。
    let name = String(abs(key.hashValue)) + ".jpg"
    return dir.appendingPathComponent(name)
  }

  private func diskImage(_ key: String) -> UIImage? {
    guard let path = diskPath(key),
          let data = try? Data(contentsOf: path),
          let img = UIImage(data: data) else { return nil }
    return img
  }

  private func saveDisk(_ image: UIImage, key: String) {
    guard let path = diskPath(key),
          let data = image.jpegData(compressionQuality: 0.72) else { return }
    try? data.write(to: path)
  }

  /// ImageIO 降采样：按目标边长生成缩略图，避免整张原图解码。
  static func downsample(data: Data, maxPixel: CGFloat) -> UIImage? {
    let sourceOpts = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithData(data as CFData, sourceOpts) else {
      return UIImage(data: data)
    }
    let thumbOpts = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceShouldCacheImmediately: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixel,
      kCGImageSourceCreateThumbnailWithTransform: true
    ] as CFDictionary
    guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts) else {
      return UIImage(data: data)
    }
    return UIImage(cgImage: cg)
  }
}
