import SwiftUI

/// 网络封面加载 + 内存缓存。等价 Kumone 的 ArtworkImageView。
/// 零新依赖：URLSession + NSCache，iOS 15 兼容。
/// 相对路径补全与 v2 `maccms.dart › absolutePic` 一致。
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
    var request = URLRequest(url: url)
    request.timeoutInterval = 12
    guard let (data, _) = try? await URLSession.shared.data(for: request),
          let img = UIImage(data: data) else { return }
    ImageCache.shared.set(img, for: key)
    image = img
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
    return p
  }
}

/// 进程内图片缓存，容量 64MB，收到内存警告时自动清空。
final class ImageCache {
  static let shared = ImageCache()
  private let cache = NSCache<NSString, UIImage>()

  init() {
    cache.totalCostLimit = 64 * 1024 * 1024
    cache.countLimit = 200
    NotificationCenter.default.addObserver(
      forName: UIApplication.didReceiveMemoryWarningNotification,
      object: nil, queue: .main
    ) { [weak self] _ in self?.cache.removeAllObjects() }
  }

  func get(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }
  func set(_ image: UIImage, for key: String) {
    cache.setObject(image, forKey: key as NSString, cost: image.pngData()?.count ?? 0)
  }
}
