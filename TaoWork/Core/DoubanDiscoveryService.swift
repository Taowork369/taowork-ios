import Foundation

// ============================================================================
// 豆瓣发现层（KVideo PopularFeatures 的 iOS 落地）
//
// - 电影 / 电视剧两种内容类型，各自有独立的动态标签（热门 / 国产剧 / 欧美…）。
// - 标签来自 movie.douban.com/j/search_tags?type=movie|tv&source=index，缓存 24 小时。
// - 海报网格来自 search_subjects?type=&tag=&sort=recommend&page_limit=20&page_start=，缓存 6 小时。
// - 所有请求走 NetworkClient 后台通道 + TTL 缓存；代际计数防止旧结果覆盖新标签/新类型。
// - 这一层只解决「看什么」；真正播放仍走用户自己导入的片源（TVRepository.search）。
// ============================================================================

enum DiscoveryContentType: String, Hashable {
  case movie
  case tv
}

struct DiscoveryTitle: Identifiable, Hashable {
  let id: String
  let name: String
  let rating: String
  let cover: String
}

final class DoubanDiscoveryService: ObservableObject {
  static let shared = DoubanDiscoveryService()

  @Published private(set) var contentType: DiscoveryContentType = .movie
  @Published private(set) var tags: [String] = ["热门"]
  @Published private(set) var selectedTag: String = "热门"
  @Published private(set) var titles: [DiscoveryTitle] = []
  @Published private(set) var loading = false
  @Published private(set) var hasMore = true

  /// 轮播「新作品」：豆瓣按上映时间排序的真实新片（电影 / 剧集各一组），封面升级 large 超清。
  @Published private(set) var newReleases: [DiscoveryContentType: [DiscoveryTitle]] = [:]
  private var newReleaseGen = 0

  private let pageLimit = 20
  private var page = 0
  private var generation = 0

  private init() {}

  /// 轮播数据源：拉取豆瓣按时间排序的新片。独立代际计数，不干扰海报网格的标签分页。
  /// 调用于页面出现与类型切换，失败时保留上一组，不改变轮播现状。
  func refreshNewReleases() {
    newReleaseGen += 1
    let gen = newReleaseGen
    for type in [DiscoveryContentType.movie, .tv] {
      let url = "https://movie.douban.com/j/search_subjects?type=\(type.rawValue)&tag=%E7%83%AD%E9%97%A8&sort=time&page_limit=8&page_start=0"
      NetworkClient.shared.fetchData(
        url, cacheKey: "douban|new|\(type.rawValue)", ttl: 6 * 3600,
        priority: .background, timeout: 8, retries: 0
      ) { [weak self] data in
        guard let self else { return }
        let list = Self.parse(data)
        guard !list.isEmpty else { return }
        let superClear = list.map { item -> DiscoveryTitle in
          DiscoveryTitle(id: item.id, name: item.name, rating: item.rating,
                         cover: Self.upscaleCover(item.cover))
        }
        DispatchQueue.main.async {
          guard gen == self.newReleaseGen else { return }
          self.newReleases[type] = Array(superClear.prefix(5))
        }
      }
    }
  }

  /// 豆瓣 s_ratio_poster 小图 → large 超清封面（海报尺寸），供轮播使用。
  private static func upscaleCover(_ url: String) -> String {
    guard !url.isEmpty else { return url }
    return url.replacingOccurrences(of: "s_ratio_poster", with: "large")
  }

  /// 切换电影 / 电视剧：立即清空当前网格，用「热门」重启；标签在后台补齐。
  func activate(type: DiscoveryContentType) {
    guard type != contentType || titles.isEmpty else { return }
    generation += 1
    contentType = type
    selectedTag = "热门"
    tags = ["热门"]
    titles = []
    page = 0
    hasMore = true
    loadTags(type: type, generation: generation)
    load(type: type, tag: "热门", page: 0, append: false, generation: generation)
  }

  /// 冷启动首次加载。
  func loadIfNeeded() {
    guard titles.isEmpty, !loading else { return }
    activate(type: contentType)
  }

  func selectTag(_ tag: String) {
    guard tag != selectedTag else { return }
    generation += 1
    selectedTag = tag
    titles = []
    page = 0
    hasMore = true
    load(type: contentType, tag: tag, page: 0, append: false, generation: generation)
  }

  /// 网格滑到底部时调用；内部做并发与页尾保护。
  func loadMoreIfNeeded(current: DiscoveryTitle?) {
    guard let current, let last = titles.last, current.id == last.id else { return }
    guard hasMore, !loading else { return }
    page += 1
    load(type: contentType, tag: selectedTag, page: page, append: true, generation: generation)
  }

  private func loadTags(type: DiscoveryContentType, generation: Int) {
    let url = "https://movie.douban.com/j/search_tags?type=\(type.rawValue)&source=index"
    NetworkClient.shared.fetchData(
      url, cacheKey: "douban|tags|\(type.rawValue)", ttl: 24 * 3600,
      priority: .background, timeout: 8, retries: 0
    ) { [weak self] data in
      guard let self, let data,
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let raw = obj["tags"] as? [String] else { return }
      let list = raw.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
      guard !list.isEmpty else { return }
      DispatchQueue.main.async {
        guard generation == self.generation else { return }
        self.tags = list
      }
    }
  }

  private func load(
    type: DiscoveryContentType,
    tag: String,
    page: Int,
    append: Bool,
    generation: Int
  ) {
    let encoded = Self.encode(tag)
    let url = "https://movie.douban.com/j/search_subjects?type=\(type.rawValue)&tag=\(encoded)&sort=recommend&page_limit=\(pageLimit)&page_start=\(page * pageLimit)"
    DispatchQueue.main.async { self.loading = true }
    NetworkClient.shared.fetchData(
      url,
      cacheKey: "douban|subjects|\(type.rawValue)|\(tag)|\(page)",
      ttl: 6 * 3600,
      priority: .background,
      timeout: 8,
      retries: 0
    ) { [weak self] data in
      guard let self else { return }
      let parsed: [DiscoveryTitle] = Self.parse(data)
      DispatchQueue.main.async {
        guard generation == self.generation else { return }
        self.loading = false
        self.hasMore = parsed.count >= self.pageLimit
        if append {
          var seen = Set(self.titles.map { $0.id })
          self.titles.append(contentsOf: parsed.filter { seen.insert($0.id).inserted })
        } else {
          self.titles = parsed
        }
      }
    }
  }

  private static func parse(_ data: Data?) -> [DiscoveryTitle] {
    guard let data,
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let subjects = obj["subjects"] as? [[String: Any]] else { return [] }
    return subjects.compactMap { s in
      guard let id = s["id"] as? String, !id.isEmpty,
            let name = s["title"] as? String, !name.isEmpty else { return nil }
        // 保留豆瓣原始 s_ratio_poster（竖版海报）。MMPosterLoader 会按 maxPixel
        // 统一升级到 l_ratio_poster，网格与详情走同一条升级路径，封面天然一致。
        // 切勿在这里换成 large —— large 是横向剧照，会导致列表/详情封面错乱。
        return DiscoveryTitle(
          id: id,
          name: name,
          rating: (s["rate"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
          cover: (s["cover"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
  }

  private static func encode(_ s: String) -> String {
    s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? s
  }
}
