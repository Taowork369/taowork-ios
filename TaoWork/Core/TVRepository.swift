import Foundation

// MARK: - 数据模型
// 字段与 v2 `lib/features/tv/maccms.dart`、`source_registry.dart` 对齐，
// 并补齐 cattv `conf.json` 的 lives / parses 结构。

/// 一个标准采集站点。type 兼容 cattv：显式 type 优先，否则按 api 路径 at/xml 推断。
struct MaccmsSite: Identifiable, Codable {
  let key: String
  let name: String
  let api: String
  let type: Int

  var id: String { key.isEmpty ? api : key }
  var isXML: Bool { type == 0 }

  init(key: String, name: String, api: String, type: Int) {
    self.key = key
    self.name = name
    self.api = api
    self.type = type
  }

  /// cattv 站点没有 type 字段，api 含 `at/xml` → 0，否则 1。
  static func inferType(api: String, explicit: Any?) -> Int {
    if let e = explicit {
      if let i = e as? Int { return i }
      if let n = e as? NSNumber { return n.intValue }
      if let s = e as? String, let i = Int(s) { return i }
    }
    return api.lowercased().contains("at/xml") ? 0 : 1
  }
}

/// 一条影片条目。字段映射与 maccms.dart `_itemsJson` 一致。
struct VodItem: Identifiable, Hashable, Codable {
  let id: String
  let name: String
  let pic: String
  let remarks: String
  let category: String
  let year: String
  let area: String
  let tag: String

  init(id: String, name: String, pic: String, remarks: String,
       category: String, year: String, area: String, tag: String) {
    self.id = id
    self.name = name
    self.pic = pic
    self.remarks = remarks
    self.category = category
    self.year = year
    self.area = area
    self.tag = tag
  }

  init?(json: [String: Any]) {
    let id = Self.string(json["vod_id"] ?? json["id"])
    guard !id.isEmpty else { return nil }
    self.id = id
    name = Self.string(json["vod_name"] ?? json["name"] ?? "未命名")
    pic = Self.string(json["vod_pic"] ?? json["pic"])
    remarks = Self.string(json["vod_remarks"] ?? json["remarks"] ?? json["type_name"])
    category = Self.string(json["type_name"] ?? json["category"] ?? json["vod_class"])
    year = Self.string(json["vod_year"] ?? json["year"])
    area = Self.string(json["vod_area"] ?? json["area"])
    tag = Self.string(json["vod_tag"] ?? json["tag"] ?? json["vod_class"])
  }

  private static func string(_ v: Any?) -> String {
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return ""
  }
}

/// 直播频道（cattv lives[].channels[]，可多线路）。
struct LiveChannel: Identifiable, Hashable, Codable {
  let id: String
  let name: String
  let urls: [String]

  init(name: String, urls: [String]) {
    self.name = name
    self.urls = urls
    self.id = name + "|" + (urls.first ?? "")
  }
}

/// 直播分组（cattv lives[]）。
struct LiveGroup: Identifiable, Hashable, Codable {
  let id: String
  let name: String
  let channels: [LiveChannel]

  init(name: String, channels: [LiveChannel]) {
    self.name = name
    self.channels = channels
    self.id = name
  }
}

/// 解析器（cattv parses[]）。
struct VodParse: Identifiable, Codable {
  let name: String
  let url: String
  var id: String { name + url }
}

/// 配置缓存：一次解析结果整体落盘，下次启动秒显。
struct CachedConfig: Codable {
  let sites: [MaccmsSite]
  let liveGroups: [LiveGroup]
  let parses: [VodParse]
  let sourceName: String
}

/// 单集（maccms `vod_play_url` 中 `名称$地址` 的一段）。
struct VodEpisode: Identifiable, Hashable {
  let name: String
  let url: String
  var id: String { name + "|" + url }
}

/// 一条播放线路（maccms `vod_play_from` 用 `$$$` 分隔）。
struct VodPlayLine: Identifiable, Hashable {
  let name: String
  let episodes: [VodEpisode]
  var id: String { name }
}

/// 影片详情：简介 + 多线路选集。
struct VodDetail: Identifiable {
  let id: String
  let name: String
  let pic: String
  let content: String
  let remarks: String
  let lines: [VodPlayLine]
}

/// 一条已保存的订阅源。id 用地址，避免同一地址重复添加。
struct TVSource: Identifiable, Hashable {
  let name: String
  let input: String
  var id: String { input }
}

/// 加载状态：驱动骨架屏 / 空态 / 错误态（HIG `loading.md`、`feedback.md`）。
enum LoadState: Equatable {
  case idle
  case loading
  case loaded
  case failed(String)
}

/// TV 数据仓库：SwiftUI 侧接现有 TV 数据的唯一入口。
/// 流程与 v2 一致：解析订阅配置 → 取 sites/lives/parses → 请求 `ac=list` → 映射条目。
/// 纯 Foundation 实现，零新依赖，iOS 15 兼容。
final class TVRepository: ObservableObject {
  static let shared = TVRepository()

  @Published private(set) var state: LoadState = .idle
  @Published private(set) var items: [VodItem] = []
  @Published private(set) var sites: [MaccmsSite] = []
  @Published private(set) var liveGroups: [LiveGroup] = []
  @Published private(set) var parses: [VodParse] = []
  @Published private(set) var sourceName: String = ""

  /// 新键：订阅源列表（JSON 数组 [{name,input}]）。保留 v2 的 tv_source_registry 读取兼容。
  private let registryKey = "tv_source_registry"
  private let legacyKey = "tv_maccms_sites"
  private var cache: [String: (date: Date, items: [VodItem])] = [:]
  /// 列表 TTL 对齐 V2（3 分钟），减少重复网络等待。
  private let cacheTTL: TimeInterval = 180

  // 持久化缓存：配置解析结果 + 影片列表落 UserDefaults，实现秒开 + 离线可见。
  private let configCacheKey = "tv3_config_cache"
  private let itemsCacheKey = "tv3_items_cache"
  private let cacheTimeKey = "tv3_cache_time"
  private let liveURLsKey = "tv3_live_urls"  // m3u/txt 直播源地址（对齐 V2 tv_live_urls）
  private let refreshInterval: TimeInterval = 180  // 3 分钟后台静默刷新

  private init() {}

  // MARK: - 公开接口

  /// 首次进入：先秒显缓存，再按策略后台刷新。避免「要点分类才出现」的等待。
  func loadIfNeeded() {
    if case .idle = state {
      let hasCache = restoreCache()
      state = hasCache ? .loaded : .loading
      refreshIfStale(force: !hasCache)
    }
  }

  /// 强制刷新（下拉 / 用户主动）。不内置任何源：未导入时给出明确引导。
  func reload() {
    state = .loading
    let saved = savedSources()
    guard !saved.isEmpty else {
      // V2 产品原则：App 不内置任何资源，请自行导入你有权限访问的配置。
      state = items.isEmpty ? .failed("尚未导入订阅源，请到「我的 · 订阅源」导入") : .loaded
      return
    }
    resolveFirstValidConfig(from: saved) { [weak self] in
      guard let strongSelf = self else { return }
      if strongSelf.sites.isEmpty && strongSelf.liveGroups.isEmpty {
        // 配置拉取失败但只要缓存有内容，就保持可用，不把用户踢到失败态。
        if strongSelf.items.isEmpty {
          strongSelf.state = .failed("订阅源不可用，请在「我的 · 订阅源」更换或添加")
        } else {
          strongSelf.state = .loaded
        }
      } else {
        strongSelf.fetchAllItems()
      }
    }
  }

  /// 缓存过期（>3 分钟）或强制时，后台静默刷新，不影响已显示内容。
  private func refreshIfStale(force: Bool) {
    let last = UserDefaults.standard.double(forKey: cacheTimeKey)
    let stale = force || Date().timeIntervalSince1970 - last > refreshInterval
    guard stale else { return }
    reload(silent: true)
  }

  /// silent=YES 时不切 loading 态，避免后台刷新让已显示内容闪成骨架屏。
  private func reload(silent: Bool) {
    let saved = savedSources()
    guard !saved.isEmpty else { return }  // 未导入源：静默刷新直接跳过。
    if !silent { state = .loading }
    resolveFirstValidConfig(from: saved) { [weak self] in
      guard let strongSelf = self else { return }
      if strongSelf.sites.isEmpty && strongSelf.liveGroups.isEmpty {
        // 静默刷新失败：保留缓存内容，不打扰用户。
        if strongSelf.items.isEmpty, !silent {
          strongSelf.state = .failed("订阅源不可用，请在「我的 · 订阅源」更换或添加")
        }
      } else {
        strongSelf.fetchAllItems(silent: silent)
      }
    }
  }

  // MARK: - 持久化缓存

  private func restoreCache() -> Bool {
    let defaults = UserDefaults.standard
    var restored = false
    if let data = defaults.data(forKey: configCacheKey),
       let dict = try? JSONDecoder().decode(CachedConfig.self, from: data) {
      sites = dict.sites
      liveGroups = dict.liveGroups
      parses = dict.parses
      sourceName = dict.sourceName
      restored = true
    }
    if let data = defaults.data(forKey: itemsCacheKey),
       let list = try? JSONDecoder().decode([VodItem].self, from: data), !list.isEmpty {
      items = list
      restored = true
    }
    return restored
  }

  private func persistCache() {
    let defaults = UserDefaults.standard
    let config = CachedConfig(sites: sites, liveGroups: liveGroups, parses: parses, sourceName: sourceName)
    if let data = try? JSONEncoder().encode(config) { defaults.set(data, forKey: configCacheKey) }
    if let data = try? JSONEncoder().encode(items) { defaults.set(data, forKey: itemsCacheKey) }
    defaults.set(Date().timeIntervalSince1970, forKey: cacheTimeKey)
  }

  /// 清空缓存（卸载源 / 一键清空时调用）。
  func clearCache() {
    let defaults = UserDefaults.standard
    defaults.removeObject(forKey: configCacheKey)
    defaults.removeObject(forKey: itemsCacheKey)
    defaults.removeObject(forKey: cacheTimeKey)
    cache.removeAll()
    NetworkClient.shared.clearCache()
  }

  // MARK: - 订阅源管理（我的 · 订阅源 页面调用）

  /// 已保存的订阅源。兼容三种历史格式：新数组、v2 的 tv_source_registry、v2 的 tv_maccms_sites。
  func savedSources() -> [TVSource] {
    let defaults = UserDefaults.standard
    // 1) 新格式：[{name,input}]
    if let raw = defaults.string(forKey: registryKey),
       let data = raw.data(using: .utf8),
       let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
      let list = arr.compactMap { d -> TVSource? in
        guard let input = d["input"] as? String, !input.isEmpty else { return nil }
        return TVSource(name: (d["name"] as? String) ?? "订阅源", input: input)
      }
      if !list.isEmpty { return list }
    }
    // 2) v2 旧格式：tv_source_registry 里 [{input}]，或 tv_maccms_sites 里的站点 api
    if let raw = defaults.string(forKey: legacyKey),
       let data = raw.data(using: .utf8),
       let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
      let list = arr.compactMap { d -> TVSource? in
        guard let api = d["api"] as? String, api.hasPrefix("http") else { return nil }
        return TVSource(name: (d["name"] as? String) ?? "旧订阅源", input: api)
      }
      if !list.isEmpty { return list }
    }
    return []
  }

  /// 保存订阅源列表（覆盖）。
  func saveSources(_ sources: [TVSource]) {
    let arr: [[String: String]] = sources.map { ["name": $0.name, "input": $0.input] }
    if let data = try? JSONSerialization.data(withJSONObject: arr),
       let raw = String(data: data, encoding: .utf8) {
      UserDefaults.standard.set(raw, forKey: registryKey)
    }
  }

  // MARK: - m3u / txt 直播源（V2 兼容：订阅里的 lives[].url 指向 m3u 列表）

  /// 判断输入是不是 m3u/txt 直播源地址（而非 JSON 采集配置）。
  static func isLiveListURL(_ input: String) -> Bool {
    let s = input.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    // 去掉 query 后看路径结尾，避免误伤 api 里带 live 参数的采集配置。
    let path = s.components(separatedBy: "?").first ?? s
    return path.hasSuffix(".m3u") || path.hasSuffix(".m3u8") || path.hasSuffix(".txt")
  }

  /// 已保存的 m3u 直播源地址。
  func savedLiveURLs() -> [String] {
    guard let raw = UserDefaults.standard.string(forKey: liveURLsKey),
          let data = raw.data(using: .utf8),
          let arr = try? JSONSerialization.jsonObject(with: data) as? [String] else { return [] }
    return arr
  }

  func addLiveURL(_ url: String) {
    let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    var list = savedLiveURLs()
    guard !list.contains(trimmed) else { return }
    list.append(trimmed)
    saveLiveURLs(list)
  }

  func removeLiveURL(_ url: String) {
    var list = savedLiveURLs()
    list.removeAll { $0 == url }
    saveLiveURLs(list)
  }

  func saveLiveURLs(_ urls: [String]) {
    if let data = try? JSONSerialization.data(withJSONObject: urls),
       let raw = String(data: data, encoding: .utf8) {
      UserDefaults.standard.set(raw, forKey: liveURLsKey)
    }
  }

  /// 解析 m3u 文本为直播分组（对齐 V2 Subscription.parseM3uChannels）。
  /// 支持 #EXTINF 的 group-title 分组，多线路 URL 合并到同一频道。
  static func parseM3UGroups(_ text: String, fallback: String = "直播") -> [LiveGroup] {
    var groups: [String: [LiveChannel]] = [:]
    var order: [String] = []
    var pendingName = ""
    var group = fallback
    var idx = 0
    for raw in text.replacingOccurrences(of: "\u{FEFF}", with: "").components(separatedBy: .newlines) {
      let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      if line.isEmpty { continue }
      if line.hasPrefix("#EXTINF:") {
        let comma = line.firstIndex(of: ",")
        let n = comma.map { String(line[line.index(after: $0)...]).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        if let gRange = line.range(of: "group-title=\""),
           let end = line[line.index(after: gRange.lowerBound)...].firstIndex(of: "\"") {
          let g = String(line[line.index(after: gRange.lowerBound)..<end])
          if !g.isEmpty { group = g }
        }
        pendingName = n
      } else if line.hasPrefix("#") {
        continue
      } else {
        let plausible = line.hasPrefix("http") &&
          (line.contains(".m3u8") || line.contains(".mp4") || line.contains("://"))
        guard plausible else { continue }
        idx += 1
        let name = pendingName.isEmpty ? "\(fallback) \(idx)" : pendingName
        let channel = LiveChannel(name: name, urls: [line])
        if groups[group] == nil { order.append(group); groups[group] = [] }
        // 同名频道合并线路（V2 多线路等价）。
        if let at = groups[group]?.firstIndex(where: { $0.name == name }) {
          var urls = groups[group]![at].urls
          if !urls.contains(line) { urls.append(line) }
          groups[group]![at] = LiveChannel(name: name, urls: urls)
        } else {
          groups[group]?.append(channel)
        }
        pendingName = ""
      }
    }
    return order.compactMap { name in
      guard let channels = groups[name], !channels.isEmpty else { return nil }
      return LiveGroup(name: name, channels: channels)
    }
  }

  /// 下载并解析所有已保存的 m3u 地址，合并进 liveGroups（保留配置内嵌的直播）。
  func loadLiveChannels(done: @escaping () -> Void) {
    let urls = savedLiveURLs()
    guard !urls.isEmpty else { done(); return }
    let group = DispatchGroup()
    let lock = NSLock()
    var merged: [LiveGroup] = []
    for u in urls {
      guard let url = URL(string: u) else { continue }
      group.enter()
      fetchData(url: url) { data in
        defer { group.leave() }
        guard let data,
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else { return }
        let parsed = Self.parseM3UGroups(text)
        lock.lock(); merged.append(contentsOf: parsed); lock.unlock()
      }
    }
    group.notify(queue: .main) { [weak self] in
      guard let strongSelf = self, !merged.isEmpty else { done(); return }
      // 合并同名分组：内嵌直播 + m3u 直播，频道去重。
      var byName: [String: [LiveChannel]] = [:]
      var order: [String] = []
      for g in strongSelf.liveGroups + merged {
        if byName[g.name] == nil { order.append(g.name); byName[g.name] = [] }
        var seen = Set(byName[g.name]?.map { $0.id } ?? [])
        for ch in g.channels where seen.insert(ch.id).inserted {
          byName[g.name]?.append(ch)
        }
      }
      strongSelf.liveGroups = order.compactMap { name in
        guard let chs = byName[name], !chs.isEmpty else { return nil }
        return LiveGroup(name: name, channels: chs)
      }
      strongSelf.persistCache()
      done()
    }
  }

  func addSource(name: String, input: String) {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return }
    // m3u/txt 直播源单独存，不走采集配置。
    if Self.isLiveListURL(trimmed) {
      addLiveURL(trimmed)
      return
    }
    var list = savedSources()
    guard !list.contains(where: { $0.input == trimmed }) else { return }
    list.append(TVSource(name: name.isEmpty ? "订阅源 \(list.count + 1)" : name, input: trimmed))
    saveSources(list)
  }

  func removeSource(input: String) {
    var list = savedSources()
    list.removeAll { $0.input == input }
    saveSources(list)
    if list.isEmpty {
      // 产品硬要求：不内置任何源。删空后清空内容与缓存，回到明确的引导态。
      items = []
      sites = []
      liveGroups = []
      parses = []
      sourceName = ""
      clearCache()
      state = .failed("尚未导入订阅源，请到「我的 · 订阅源」导入")
    }
  }

  /// 导入前测活：返回是否解析出站点/直播，附带统计。
  func testSource(input: String, done: @escaping (Bool, String) -> Void) {
    let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let url = URL(string: trimmed) else {
      done(false, "地址格式不正确")
      return
    }
    let checkM3U = Self.isLiveListURL(trimmed)
    fetchData(url: url) { [weak self] data in
      guard let strongSelf = self, let data else {
        done(false, "无法连接或源已失效")
        return
      }
      // m3u/txt 直播源：按文本解析频道。
      if checkM3U {
        let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        let groups = Self.parseM3UGroups(text)
        let count = groups.reduce(0) { $0 + $1.channels.count }
        if count > 0 {
          done(true, "可用 · \(count) 个直播频道（\(groups.count) 组）")
        } else {
          done(false, "能连接，但未解析到频道")
        }
        return
      }
      // JSON 采集配置。
      let sites = strongSelf.parseSites(data: data)
      let lives = strongSelf.parseLives(data: data)
      if sites.isEmpty && lives.isEmpty {
        done(false, "能连接，但未识别到有效站点或直播")
      } else {
        done(true, "可用 · \(sites.count) 个采集站 · \(lives.count) 个直播分组")
      }
    }
  }

  /// 应用某个源为当前源并立即刷新：先存为唯一源，再 reload。
  func applySource(_ source: TVSource) {
    if Self.isLiveListURL(source.input) {
      // m3u 直播源：加入直播列表并立即解析频道，不动点播配置。
      addLiveURL(source.input)
      loadLiveChannels { }
      return
    }
    saveSources([source])
    state = .idle
    cache.removeAll()
    items = []
    sites = []
    liveGroups = []
    // V2 语义：导入新配置整体替换旧的直播源（新配置会重新提取 lives[].url）。
    saveLiveURLs([])
    clearCache()  // 换源后旧缓存必须清，否则失败时残留旧源内容。
    reload()
  }

  /// 入口大类名 → 源里真实分类的关键词。源的分类名五花八门（电视剧/欧美剧、电影/院线…），
  /// 直接用入口名 contains 会匹配不到导致空页，所以这里做一层语义映射。
  /// 精度要点：剧集与电影关键词互斥——「喜剧片」含「剧」字，绝不能被剧集入口误吞；
  /// 因此剧集侧不收单字「剧」，电影侧用完整词「喜剧片」等。
  static func categoryKeywords(for entry: String) -> [String] {
    switch entry {
    case "剧集":
      return ["电视剧", "国产剧", "港剧", "台剧", "欧美剧", "美剧", "韩剧", "日剧",
              "泰剧", "连续剧", "剧集", "华语剧", "新加坡剧", "越南剧", "家庭剧", "爱情剧"]
    case "电影":
      return ["电影", "院线", "影片", "动作片", "喜剧片", "爱情片", "科幻片", "恐怖片",
              "剧情片", "冒险片", "悬疑片", "犯罪片", "奇幻片", "战争片", "高清"]
    case "综艺":
      return ["综艺", "真人秀", "脱口秀", "选秀", "娱乐"]
    case "动漫":
      return ["动漫", "动画", "番剧", "卡通"]
    default:
      return []
    }
  }

  /// 一个条目是否属于某个入口大类。只看分类字段与类型标签，不看片名——
  /// 片名里出现「剧」「电影」等字属于噪声，会导致分类串门（用户反馈「分类不精准」）。
  private static func item(_ item: VodItem, matchesEntry entry: String) -> Bool {
    let kws = categoryKeywords(for: entry)
    if kws.isEmpty { return false }
    let hay = item.category + " " + item.tag
    return kws.contains { hay.localizedCaseInsensitiveContains($0) }
  }

  /// 某个入口下的条目（剧集/电影/综艺）。严格按分类匹配，匹配不到返回空——
  /// 宁可显示空态，也不把无关内容塞进分类（用户硬要求「分类要准」）。
  func items(forEntry entry: String) -> [VodItem] {
    guard !entry.isEmpty, entry != "全部" else { return items }
    return items.filter { Self.item($0, matchesEntry: entry) }
  }

  /// 某个入口的代表封面：在该入口的真实影片里取一张有海报的图。
  /// 不同入口用不同偏移量取图，保证「剧集」「电影」卡片不会显示同一张海报（用户反馈点）。
  func cover(forEntry entry: String) -> String {
    let pool = items(forEntry: entry).filter { !$0.pic.isEmpty }
    guard !pool.isEmpty else { return "" }
    // 用入口名的哈希做稳定偏移，让各门类落到不同海报。
    let hash = entry.unicodeScalars.reduce(0) { $0 + Int($1.value) }
    let offset = abs(hash) % pool.count
    let ordered = (offset..<pool.count).map { pool[$0] } + Array(pool.prefix(offset))
    for it in ordered {
      let url = CoverImage.absolute(it.pic, base: it.pic)
      if !url.isEmpty { return url }
    }
    return ""
  }

  /// 某个入口下实际出现的真实分类（用于 chips），基于该入口匹配到的条目。
  func categories(forEntry entry: String) -> [String] {
    let pool = items(forEntry: entry)
    var seen: Set<String> = []
    var result: [String] = []
    for it in pool {
      let c = it.category
      if !c.isEmpty, !seen.contains(c) {
        seen.insert(c)
        result.append(c)
        if result.count >= 12 { break }
      }
    }
    // 没有细分分类时给个兜底，chips 不至于只剩「全部」。
    return result.isEmpty ? ["全部"] : result
  }

  /// 按分类筛选（二级页 chips）。
  func items(for category: String?) -> [VodItem] {
    guard let c = category, !c.isEmpty, c != "全部" else { return items }
    var matched = items.filter { $0.category.contains(c) || $0.tag.contains(c) }
    if matched.isEmpty {
      // 传进来的是入口大类（剧集/电影/…）时，用语义映射兜底。
      matched = items(forEntry: c)
    }
    return matched
  }

  var categories: [String] {
    var seen: Set<String> = []
    var result: [String] = []
    for it in items {
      let c = it.category
      if !c.isEmpty, !seen.contains(c) {
        seen.insert(c)
        result.append(c)
        if result.count >= 8 { break }
      }
    }
    return result
  }

  // MARK: - 订阅配置解析

  private func resolveFirstValidConfig(from sources: [TVSource], done: @escaping () -> Void) {
    // 并行探测所有源（性能关键）：串行 fallback 下每个失败源要等满 8s 超时，
    // 多个失效源叠加会让首屏卡十几秒。并发同时发，取第一个返回有效配置的源。
    // 解析结果只在第一个成功者写回 sites/lives，避免互相覆盖。
    let group = DispatchGroup()
    let lock = NSLock()
    var completed = false  // 保证 done 只回调一次（首个成功源 or 全失败兜底）

    func finishOnce() -> Bool {
      lock.lock(); defer { lock.unlock() }
      if completed { return false }
      completed = true
      return true
    }

    for source in sources {
      group.enter()
      NetworkClient.shared.fetchData(source.input, done: { [weak self] data in
        defer { group.leave() }
        guard let strongSelf = self, let data, !data.isEmpty else { return }
        let parsedSites = strongSelf.parseSites(data: data)
        let parsedLives = strongSelf.parseLives(data: data)
        let parsedLiveURLs = Self.parseLiveURLs(data: data)
        let parsedParses = strongSelf.parseParses(data: data)
        let ok = !parsedSites.isEmpty || !parsedLives.isEmpty || !parsedLiveURLs.isEmpty
        guard ok, finishOnce() else { return }  // 只有第一个有效源写回
        DispatchQueue.main.async {
          if !parsedSites.isEmpty { strongSelf.sites = parsedSites }
          if !parsedLives.isEmpty { strongSelf.liveGroups = parsedLives }
          if !parsedParses.isEmpty { strongSelf.parses = parsedParses }
          if !source.name.isEmpty { strongSelf.sourceName = source.name }
          for u in parsedLiveURLs { strongSelf.addLiveURL(u) }
          strongSelf.persistCache()
          done()
        }
      })
    }

    // 全失败兜底：所有源都结束后才回调，抢不占用成功源（finishOnce 保序）。
    group.notify(queue: .main) { if finishOnce() { done() } }
  }

  /// 解析一个订阅配置地址：site / lives / parses 一次拿全。
  private func resolveConfig(from input: String, sourceName: String, done: @escaping (Bool) -> Void) {
    guard let url = URL(string: input) else { done(false); return }
    fetchData(url: url) { [weak self] data in
      guard let strongSelf = self, let data else { done(false); return }
      let parsedSites = strongSelf.parseSites(data: data)
      let parsedLives = strongSelf.parseLives(data: data)
      let parsedLiveURLs = Self.parseLiveURLs(data: data)
      let parsedParses = strongSelf.parseParses(data: data)
      let ok = !parsedSites.isEmpty || !parsedLives.isEmpty || !parsedLiveURLs.isEmpty
      DispatchQueue.main.async {
        if !parsedSites.isEmpty { strongSelf.sites = parsedSites }
        if !parsedLives.isEmpty { strongSelf.liveGroups = parsedLives }
        if !parsedParses.isEmpty { strongSelf.parses = parsedParses }
        if !sourceName.isEmpty { strongSelf.sourceName = sourceName }
        // V2 语义：配置里的 lives[].url 是 m3u 地址，存下来供直播页下载解析。
        for u in parsedLiveURLs { strongSelf.addLiveURL(u) }
        if ok { strongSelf.persistCache() }
        done(ok)
      }
    }
  }

  /// 从配置 JSON 提取 lives[].url（m3u/txt 直播地址），对齐 V2 Subscription.parse。
  private static func parseLiveURLs(data: Data) -> [String] {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any],
          let lives = dict["lives"] as? [[String: Any]] else { return [] }
    return lives.compactMap { raw -> String? in
      let url = str(raw["url"])
      guard url.hasPrefix("http"), url.contains(".m3u") || url.contains(".txt") else { return nil }
      return url
    }
  }

  /// 解析 sites。兼容 FongMi（显式 type）与 cattv（靠 api 路径推断）。
  private func parseSites(data: Data) -> [MaccmsSite] {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any] else { return [] }
    let candidates = dict["sites"] as? [[String: Any]] ?? dict["site"] as? [[String: Any]] ?? []
    return candidates.compactMap { raw -> MaccmsSite? in
      let api = Self.str(raw["api"] ?? raw["url"])
      guard !api.isEmpty else { return nil }
      let type = MaccmsSite.inferType(api: api, explicit: raw["type"])
      guard type == 0 || type == 1 else { return nil }
      return MaccmsSite(
        key: Self.str(raw["key"] ?? raw["id"]),
        name: Self.str(raw["name"]),
        api: api,
        type: type
      )
    }
  }

  /// 解析 cattv lives：group + channels(name + urls 多线路)。
  private func parseLives(data: Data) -> [LiveGroup] {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any],
          let lives = dict["lives"] as? [[String: Any]] else { return [] }
    return lives.compactMap { raw -> LiveGroup? in
      let groupName = Self.str(raw["group"])
      guard !groupName.isEmpty else { return nil }
      let channels = (raw["channels"] as? [[String: Any]] ?? []).compactMap { ch -> LiveChannel? in
        let name = Self.str(ch["name"])
        guard !name.isEmpty else { return nil }
        let urls = (ch["urls"] as? [Any] ?? []).compactMap { Self.str($0) }.filter {
          $0.hasPrefix("http://") || $0.hasPrefix("https://")
        }
        guard !urls.isEmpty else { return nil }
        return LiveChannel(name: name, urls: urls)
      }
      return LiveGroup(name: groupName, channels: channels)
    }
  }

  /// 解析 cattv parses（解析器）。
  private func parseParses(data: Data) -> [VodParse] {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any],
          let rows = dict["parses"] as? [[String: Any]] else { return [] }
    return rows.compactMap { raw -> VodParse? in
      let name = Self.str(raw["name"])
      let url = Self.str(raw["url"])
      guard !name.isEmpty, !url.isEmpty else { return nil }
      return VodParse(name: name, url: url)
    }
  }

  // MARK: - maccms 列表拉取

  private func fetchAllItems(silent: Bool = false) {
    // 并发拉更多站点（12 个）以凑够内容量；已缓存的站点直接复用。
    let targets = Array(sites.prefix(12))
    guard !targets.isEmpty else {
      if !silent {
        DispatchQueue.main.async {
          self.state = .failed("未找到可用采集站，请到「我的 · 订阅源」添加")
        }
      }
      return
    }

    let group = DispatchGroup()
    var collected: [VodItem] = []
    let lock = NSLock()

    for site in targets {
      guard let url = endpoint(site: site, params: ["ac": "list"]) else { continue }
      let cacheKey = site.api + "|home"
      if let hit = cache[cacheKey], Date().timeIntervalSince(hit.date) < cacheTTL {
        lock.lock(); collected.append(contentsOf: hit.items); lock.unlock()
        continue
      }
      group.enter()
      // 走 NetworkClient 缓存（3 分钟），双层缓存命中都跳过网络；注意 cacheKey 用 site.api。
      NetworkClient.shared.fetchText(url.absoluteString, cacheKey: site.api + "|list", ttl: NetworkClient.TTL.list) { [weak self] text in
        defer { group.leave() }
        guard let strongSelf = self, let text, !text.isEmpty else { return }
        let data = Data(text.utf8)
        let parsed = site.isXML
          ? strongSelf.parseItemsXML(data: data, base: site.api)
          : strongSelf.parseItemsJSON(data: data, base: site.api)
        if !parsed.isEmpty {
          strongSelf.cache[cacheKey] = (date: Date(), items: parsed)
          lock.lock(); collected.append(contentsOf: parsed); lock.unlock()
        }
      }
    }

    group.notify(queue: .main) { [weak self] in
      guard let strongSelf = self else { return }
      var seen: Set<String> = []
      let unique = collected.filter { seen.insert($0.id).inserted }
      // 只有拉到新内容才覆盖，否则保留缓存，避免刷新失败把页面清空。
      if !unique.isEmpty {
        strongSelf.items = unique
        strongSelf.persistCache()
      }
      if !silent {
        strongSelf.state = strongSelf.items.isEmpty ? .failed("暂时没有加载到内容，下拉重试") : .loaded
      }
    }
  }

  /// 拼接 maccms 采集参数。与 maccms.dart `_endpoint` 一致：保留原 query 再覆盖。
  private func endpoint(site: MaccmsSite, params: [String: String]) -> URL? {
    guard var comps = URLComponents(string: site.api) else { return nil }
    var query = comps.queryItems ?? []
    for (k, v) in params {
      query.removeAll { $0.name == k }
      query.append(URLQueryItem(name: k, value: v))
    }
    comps.queryItems = query
    return comps.url
  }

  private func parseItemsJSON(data: Data, base: String = "") -> [VodItem] {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any],
          let list = dict["list"] as? [[String: Any]] else { return [] }
    return list.compactMap { raw -> VodItem? in
      guard var item = VodItem(json: raw) else { return nil }
      // V2 absolutePic：相对封面必须按站点 api 补全，否则列表不显示封面。
      if !base.isEmpty, !item.pic.hasPrefix("http") {
        item = VodItem(id: item.id, name: item.name,
                       pic: NetworkClient.absolutePic(item.pic, base: base),
                       remarks: item.remarks, category: item.category,
                       year: item.year, area: item.area, tag: item.tag)
      }
      return item
    }
  }

  /// 解析 maccms XML（`at/xml`）：用 XMLParser 提取 <video> 节点字段。
  private func parseItemsXML(data: Data, base: String = "") -> [VodItem] {
    let parser = XMLItemsParser()
    guard parser.parse(data) else { return [] }
    guard !base.isEmpty else { return parser.items }
    return parser.items.map { item in
      guard !item.pic.hasPrefix("http") else { return item }
      return VodItem(id: item.id, name: item.name,
                     pic: NetworkClient.absolutePic(item.pic, base: base),
                     remarks: item.remarks, category: item.category,
                     year: item.year, area: item.area, tag: item.tag)
    }
  }

  // MARK: - 搜索

  /// 跨站点搜索（ac=detail&wd），与 v2 `MaccmsApi.search` 一致。
  func search(keyword: String, done: @escaping ([VodItem]) -> Void) {
    let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { done([]); return }
    let targets = Array(sites.prefix(8))
    let group = DispatchGroup()
    var collected: [VodItem] = []
    let lock = NSLock()
    for site in targets {
      guard let url = endpoint(site: site, params: ["ac": "detail", "wd": q]) else { continue }
      group.enter()
      NetworkClient.shared.fetchText(
        url.absoluteString,
        cacheKey: site.api + "|search|" + q,
        ttl: NetworkClient.TTL.search
      ) { [weak self] text in
        defer { group.leave() }
        guard let strongSelf = self, let text, !text.isEmpty else { return }
        let data = Data(text.utf8)
        let parsed = site.isXML
          ? strongSelf.parseItemsXML(data: data, base: site.api)
          : strongSelf.parseItemsJSON(data: data, base: site.api)
        lock.lock(); collected.append(contentsOf: parsed); lock.unlock()
      }
    }
    group.notify(queue: .main) {
      var seen: Set<String> = []
      done(collected.filter { seen.insert($0.id).inserted })
    }
  }

  // MARK: - 详情 / 选集（cattv 交互：进详情 → 选线路 → 选集 → 系统播放器）

  /// 跨站点取详情：同一 ids 并行请求，首个带播放线路的站点立即回调（等价「寻找片源」）。
  /// 性能关键：不等全部 8 个站点（最慢 8s），谁先返回可用线路就用谁，进详情更快。
  func detail(for id: String, done: @escaping (VodDetail?) -> Void) {
    let targets = Array(sites.prefix(8))
    guard !targets.isEmpty, !id.isEmpty else { done(nil); return }
    let group = DispatchGroup()
    let lock = NSLock()
    var delivered = false

    func deliver(_ detail: VodDetail?) {
      lock.lock()
      if delivered { lock.unlock(); return }
      delivered = true
      lock.unlock()
      DispatchQueue.main.async { done(detail) }
    }

    for site in targets {
      guard let url = endpoint(site: site, params: ["ac": "detail", "ids": id]) else { continue }
      group.enter()
      NetworkClient.shared.fetchText(
        url.absoluteString,
        cacheKey: site.api + "|detail|" + id,
        ttl: NetworkClient.TTL.detail
      ) { [weak self] text in
        defer { group.leave() }
        guard let strongSelf = self, let text, !text.isEmpty else { return }
        let data = Data(text.utf8)
        let parsed = site.isXML
          ? strongSelf.parseDetailXML(data: data, fallbackID: id, base: site.api)
          : strongSelf.parseDetailJSON(data: data, fallbackID: id, base: site.api)
        guard let detail = parsed, !detail.lines.isEmpty else { return }
        deliver(detail)
      }
    }
    // 全部站点都无可用线路时才回调 nil（此时尚未成功过）。
    group.notify(queue: .main) {
      lock.lock()
      let hasResult = delivered
      lock.unlock()
      if !hasResult { done(nil) }
    }
  }

  private func parseDetailJSON(data: Data, fallbackID: String, base: String = "") -> VodDetail? {
    guard let obj = try? JSONSerialization.jsonObject(with: data),
          let dict = obj as? [String: Any],
          let list = dict["list"] as? [[String: Any]],
          let row = list.first else { return nil }
    let rawPic = Self.str(row["vod_pic"] ?? row["pic"])
    return VodDetail(
      id: Self.str(row["vod_id"] ?? fallbackID),
      name: Self.str(row["vod_name"] ?? row["name"] ?? "未命名"),
      pic: base.isEmpty ? rawPic : NetworkClient.absolutePic(rawPic, base: base),
      content: Self.str(row["vod_content"] ?? row["content"]),
      remarks: Self.str(row["vod_remarks"] ?? row["remarks"]),
      lines: Self.parseLines(from: Self.str(row["vod_play_from"] ?? row["play_from"]),
                             text: Self.str(row["vod_play_url"] ?? row["play_url"]))
    )
  }

  private func parseDetailXML(data: Data, fallbackID: String, base: String = "") -> VodDetail? {
    let parser = XMLDetailParser(fallbackID: fallbackID)
    guard parser.parse(data) else { return nil }
    guard var detail = parser.detail, !base.isEmpty, !detail.pic.hasPrefix("http") else { return parser.detail }
    detail = VodDetail(id: detail.id, name: detail.name,
                       pic: NetworkClient.absolutePic(detail.pic, base: base),
                       content: detail.content, remarks: detail.remarks, lines: detail.lines)
    return detail
  }

  /// maccms 线路格式：from = "线路A$$$线路B"；url = "第1集$http...#第2集$http...$$$..."。
  fileprivate static func parseLines(from: String, text: String) -> [VodPlayLine] {
    guard !text.isEmpty else { return [] }
    let froms = from.components(separatedBy: "$$$")
    let blocks = text.components(separatedBy: "$$$")
    var lines: [VodPlayLine] = []
    for (i, block) in blocks.enumerated() {
      let rawName = i < froms.count
        ? froms[i].trimmingCharacters(in: .whitespacesAndNewlines) : ""
      let lineName = rawName.isEmpty ? "线路 \(i + 1)" : rawName
      var episodes: [VodEpisode] = []
      for segment in block.components(separatedBy: "#") {
        let piece = segment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !piece.isEmpty else { continue }
        var epName = ""
        var epURL = piece
        if let dollar = piece.firstIndex(of: "$") {
          epName = String(piece[..<dollar]).trimmingCharacters(in: .whitespacesAndNewlines)
          epURL = String(piece[piece.index(after: dollar)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard epURL.hasPrefix("http") || epURL.hasPrefix("file") else { continue }
        episodes.append(VodEpisode(
          name: epName.isEmpty ? "第 \(episodes.count + 1) 集" : epName,
          url: epURL
        ))
      }
      if !episodes.isEmpty {
        lines.append(VodPlayLine(name: lineName, episodes: episodes))
      }
    }
    return lines
  }

  // MARK: - 网络

  /// 统一走 NetworkClient：放行自签证书、GBK 解码、okhttp UA、失败重试。
  private func fetchData(url: URL, done: @escaping (Data?) -> Void) {
    NetworkClient.shared.fetchData(url.absoluteString, done: done)
  }

  private static func str(_ v: Any?) -> String {
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return n.stringValue }
    return ""
  }
}

// MARK: - maccms XML 解析器

/// 轻量 XMLParser 委托：按 <video> 节点收集 vod_* 字段。
private final class XMLItemsParser: NSObject, XMLParserDelegate {
  private(set) var items: [VodItem] = []
  private var current: [String: String] = [:]
  private var element = ""

  func parse(_ data: Data) -> Bool {
    let parser = XMLParser(data: data)
    parser.delegate = self
    return parser.parse()
  }

  func parser(_ parser: XMLParser, didStartElement name: String,
              namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String] = [:]) {
    element = name.lowercased()
    if element == "video" { current = [:] }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    guard !element.isEmpty else { return }
    current[element] = (current[element] ?? "") + string
  }

  func parser(_ parser: XMLParser, didEndElement name: String,
              namespaceURI: String?, qualifiedName qName: String?) {
    if name.lowercased() == "video" {
      let value: (String) -> String = { key in
        self.current[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
      }
      let id = value("vod_id")
      if !id.isEmpty {
        items.append(VodItem(
          id: id,
          name: value("vod_name").isEmpty ? "未命名" : value("vod_name"),
          pic: value("vod_pic"),
          remarks: value("vod_remarks"),
          category: value("type_name").isEmpty ? value("vod_class") : value("type_name"),
          year: value("vod_year"),
          area: value("vod_area"),
          tag: value("vod_tag")
        ))
      }
      current = [:]
    }
    element = ""
  }
}

/// 详情 XML 解析器：提取 vod_* / play_* 字段，线路解析复用 TVRepository.parseLines。
private final class XMLDetailParser: NSObject, XMLParserDelegate {
  private(set) var detail: VodDetail?
  private var current: [String: String] = [:]
  private var element = ""
  private let fallbackID: String

  init(fallbackID: String) { self.fallbackID = fallbackID }

  func parse(_ data: Data) -> Bool {
    let parser = XMLParser(data: data)
    parser.delegate = self
    return parser.parse()
  }

  func parser(_ parser: XMLParser, didStartElement name: String,
              namespaceURI: String?, qualifiedName qName: String?, attributes: [String: String] = [:]) {
    element = name.lowercased()
    if element == "video" { current = [:] }
  }

  func parser(_ parser: XMLParser, foundCharacters string: String) {
    guard !element.isEmpty else { return }
    current[element] = (current[element] ?? "") + string
  }

  func parser(_ parser: XMLParser, didEndElement name: String,
              namespaceURI: String?, qualifiedName qName: String?) {
    if name.lowercased() == "video" {
      let value: ([String]) -> String = { keys in
        for key in keys {
          let s = self.current[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
          if !s.isEmpty { return s }
        }
        return ""
      }
      let id = value(["vod_id", "id"])
      let name = value(["vod_name", "name"])
      detail = VodDetail(
        id: id.isEmpty ? fallbackID : id,
        name: name.isEmpty ? "未命名" : name,
        pic: value(["vod_pic", "pic"]),
        content: value(["vod_content", "content"]),
        remarks: value(["vod_remarks", "remarks"]),
        lines: TVRepository.parseLines(from: value(["vod_play_from", "play_from"]),
                                       text: value(["vod_play_url", "play_url"]))
      )
      current = [:]
    }
    element = ""
  }
}
