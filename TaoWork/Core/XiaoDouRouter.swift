import Foundation
import UIKit

/// 小豆控制的总路由。
///
/// 修复点：`XiaoDouServer` 过去只把 search/find/play/detail 等 UI 类指令
/// 转发到一个没有任何监听者的通知，导致「接口返回成功但软件没反应」。
/// 这里把协议指令落到真实可观察状态：跳转、搜索、打开详情/播放、切 Tab、
/// 报数填充/复制、工时增删、外观设置，全部有实际执行者。
struct XiaoDouDetailRequest: Identifiable {
  let id = UUID()
  let item: VodItem
  let episode: String?
}

final class XiaoDouRouter: ObservableObject {
  static let shared = XiaoDouRouter()

  // MARK: - 导航 / 页面状态

  @Published var openTV = false
  /// 当前底部 tab（供调试桥 routeSummary / ui 读取，ContentView 的 selection 镜像）。
  @Published var currentTab: Int = 0
  @Published var targetTab: Int? = nil
  @Published var searchQuery = ""
  @Published var searchToken = 0
  @Published var detailRequest: XiaoDouDetailRequest?
  @Published var mmTab = 0
  @Published var mmTabToken = 0
  /// 直播频道筛选关键词（G5）：小豆 live/search 设置，LiveView 观察并过滤当前分组频道。
  @Published var liveSearchKeyword = ""
  @Published var toast = ""

  /// 让调用方在无 UI 上下文时也能反馈执行结果。
  @Published var toastToken = 0

  private init() {}

  /// 一键清空时复位临时 UI 状态（搜索词 / 详情请求 / mm 分段）。
  /// 不退出 TV 板块（openTV 保持原样），避免清空数据时把用户踢出当前页。
  func resetTransientState() {
    searchQuery = ""
    searchToken += 1
    detailRequest = nil
    mmTab = 0
    mmTabToken += 1
    liveSearchKeyword = ""
  }

  // MARK: - 指令入口

  /// TV 类 UI 指令（由 ContentView.handleTVAction 转发）。
  func handleTV(action: String, body: String) {
    let obj = Self.object(body)
    switch action {
    case "search", "find":
      let keyword = Self.string(obj, "keyword")
        ?? Self.string(obj, "wd")
        ?? Self.string(obj, "q")
        ?? Self.string(obj, "query")
        ?? ""
      guard !keyword.isEmpty else { return }
      search(keyword)
      notify("已搜索：\(keyword)")

    case "detail", "episode", "play":
      let item = findItem(obj)
      guard let item else { notify("没有找到对应影片"); return }
      let episode = Self.string(obj, "episode")
        ?? Self.string(obj, "name")
        ?? Self.string(obj, "title")
      if action == "detail" {
        openDetail(item, episode: nil)
      } else if action == "play" {
        openDetail(item, episode: episode)
      } else {
        openDetail(item, episode: episode)
      }

    case "navigate":
      let target = Self.string(obj, "target") ?? ""
      navigate(target)

    case "ui":
      let sub = Self.string(obj, "action") ?? Self.string(obj, "type") ?? ""
      handleUI(sub, body: body)

    case "favorite":
      guard let item = findItem(obj) else { notify("没有找到对应影片"); return }
      var set = Set(Store.shared.string("tv.favorites")?.split(separator: ",").map(String.init) ?? [])
      if set.contains(item.id) { set.remove(item.id); notify("已取消收藏") }
      else { set.insert(item.id); notify("已收藏") }
      Store.shared.setString(set.joined(separator: ","), "tv.favorites")

    case "live/search":
      let keyword = Self.string(obj, "keyword") ?? Self.string(obj, "q") ?? ""
      openTV = true
      mmTab = 1
      mmTabToken += 1
      // 不再调用 search() 跳到搜索 Tab；直播页自己观察该关键词过滤频道（G5）。
      liveSearchKeyword = keyword

    default:
      break
    }
  }

  /// 非 TV 指令：工作、导航、设置、清理。
  func handleApp(action: String, body: String) {
    let obj = Self.object(body)
    switch action {
    case "report_fill":
      // 白名单校验：只接受默认字段 + 自定义类目 id（含 ratio 的 id1/id2），拒绝未知键。
      // 对齐 V2 的 unknown_keys 语义，避免小豆拼错键名却静默写入无效数据。
      let allowed = Self.allowedReportKeys()
      var incoming: [String: Any]
      if let fields = obj["values"] as? [String: Any] {
        incoming = fields
      } else {
        incoming = obj.filter { $0.key != "store" }
      }
      let unknown = incoming.keys.filter { !allowed.contains($0) }.sorted()
      let clean = incoming.filter { allowed.contains($0.key) }
      guard unknown.isEmpty else {
        notify("报数含未识别字段，未写入：\(unknown.prefix(4).joined(separator: ", "))")
        return
      }
      var values = WorkStore.shared.reportValues
      for (k, v) in clean {
        values[k] = (v as? String) ?? (v as? NSNumber)?.stringValue ?? ""
      }
      WorkStore.shared.applyExternalReport(
        values: values,
        store: Self.string(obj, "store") ?? WorkStore.shared.storeName
      )
      targetTab = 0
      notify("报数已填充")

    case "report_copy":
      let values = WorkStore.shared.reportValues
      let store = Self.string(obj, "store") ?? WorkStore.shared.storeName
      UIPasteboard.general.string = ReportData.quickSummary(store: store, values: values, now: Date())
      notify("报数摘要已复制")

    case "shift_add", "shift_upsert", "shift_update", "shift_delete", "shift_import":
      handleShift(action: action, obj: obj)

    case "settings_update":
      if let modeRaw = Self.int(obj, "mode") ?? Self.int(obj, "appearance"),
         let mode = AppearanceMode(rawValue: modeRaw) {
        AppTheme.shared.mode = mode
        AppTheme.shared.applyAppearance()
      }
      var portChanged = false
      if let port = Self.int(obj, "port"), port > 0 {
        UserDefaults.standard.set(min(max(port, 1), 65535), forKey: "xiaodou.port")
        portChanged = true
      }
      // 端口立即生效：重启本地监听，避免小豆按新端口连接一直失败。
      if portChanged { XiaoDouServer.shared.restart() }
      notify(portChanged ? "端口已更新，小豆可重新连接" : "设置已更新")

    default:
      break
    }
  }

  // MARK: - 具体行为

  func navigate(_ target: String) {
    switch target {
    case "tv", "cinema", "video":
      openTV = true
      targetTab = 0
      notify("已进入 TV 影院")
    case "home", "work":
      targetTab = 0
    case "profile", "mine", "settings":
      targetTab = 1
    case "search":
      targetTab = 2
    case "music", "wallpaper":
      // 占位板块在首页 shelf：回到首页即可看到，并给出明确提示。
      targetTab = 0
      notify(target == "music" ? "Music：免费听全网歌曲，敬请期待"
                               : "免费壁纸：全网高质量壁纸一键设置，敬请期待")
    default:
      break
    }
  }

  func search(_ keyword: String) {
    searchQuery = keyword
    searchToken += 1
    targetTab = 2
  }

  func openDetail(_ item: VodItem, episode: String?) {
    detailRequest = XiaoDouDetailRequest(item: item, episode: episode)
  }

  private func handleUI(_ sub: String, body: String) {
    let obj = Self.object(body)
    switch sub {
    case "refresh":
      TVRepository.shared.requestReloadAll(immediate: true)
      notify("片源已刷新")
    case "scrollToTop", "scroll_top":
      NotificationCenter.default.post(name: .xiaodouScrollTop, object: nil)
    case "clearSearchHistory":
      Store.shared.setJSON([String](), "search_history")
      notify("搜索历史已清空")
    case "switchSource":
      if let input = Self.string(obj, "input") {
        TVRepository.shared.setActiveSource(input)
        notify("已切换片源")
      }
    case "useAllSources":
      TVRepository.shared.useAllSources()
      notify("已切换为全部源")
    case "mmTab":
      if let index = Self.int(obj, "index") {
        mmTab = max(0, min(index, 3))
        mmTabToken += 1
      }
    default:
      break
    }
  }

  private func handleShift(action: String, obj: [String: Any]) {
    let work = WorkStore.shared
    switch action {
    case "shift_delete":
      if let id = Self.string(obj, "id") { work.removeShift(id) }
      notify("班次已删除")
    case "shift_add", "shift_upsert", "shift_update":
      guard let s = Self.shift(obj) else { notify("班次参数不完整"); return }
      if action == "shift_update" {
        guard work.shifts.contains(where: { $0.id == s.id }) else {
          notify("未找到对应班次")
          return
        }
        work.updateShift(s)
        notify("班次已保存")
      } else if action == "shift_upsert" {
        var updated = s
        // 匹配优先级（G3）：id → 姓名 + 日期(yyyy-MM-dd) + startMinutes 完全匹配。
        // 同一人同一天两个不同时段应共存，不能再只按姓名+日期匹配。
        let matched = work.shifts.first(where: { $0.id == s.id })
          ?? work.shifts.first(where: {
            $0.name == s.name
              && WorkLogic.dateKey($0.date) == WorkLogic.dateKey(s.date)
              && $0.startMinutes == s.startMinutes
          })
        if let matched {
          updated.id = matched.id
          work.updateShift(updated)
        } else {
          work.addShift(updated)
        }
        notify("班次已保存")
      } else {
        work.addShift(s)
        notify("班次已保存")
      }
    case "shift_import":
      let list = (obj["shifts"] as? [[String: Any]])?.compactMap(Self.shift) ?? []
      guard !list.isEmpty else { notify("没有可导入的班次"); return }
      let result = work.importShifts(list)
      notify("导入 \(result.added) 条，合并 \(result.merged) 条")
    default:
      break
    }
  }

  private func findItem(_ obj: [String: Any]) -> VodItem? {
    let tv = TVRepository.shared
    if let id = Self.string(obj, "id"), let hit = tv.items.first(where: { $0.id == id }) { return hit }
    let keyword = Self.string(obj, "name") ?? Self.string(obj, "title") ?? Self.string(obj, "keyword") ?? ""
    guard !keyword.isEmpty else { return nil }
    if let hit = tv.items.first(where: { $0.name == keyword }) { return hit }
    return tv.items.first { $0.name.localizedCaseInsensitiveContains(keyword) }
  }

  func notify(_ text: String) {
    toast = text
    toastToken += 1
    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
      if self?.toast == text { self?.toast = "" }
    }
  }

  // MARK: - 报数字段白名单

  /// 默认字段 id + 自定义类目 id（含 ratio 规则的 id1/id2）+ 两数相除的 bev1/bev2。
  private static func allowedReportKeys() -> Set<String> {
    var set = Set(ReportData.defaultFields.filter { !$0.isDivider }.map { $0.id })
    set.insert("bev1")
    set.insert("bev2")
    for c in WorkStore.shared.customFields {
      set.insert(c.id)
      set.insert(c.id + "1")
      set.insert(c.id + "2")
    }
    return set
  }

  // MARK: - JSON 解析

  private static func object(_ json: String) -> [String: Any] {
    guard let data = json.data(using: .utf8),
          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [:] }
    return obj
  }

  private static func string(_ obj: [String: Any], _ key: String) -> String? {
    guard let v = obj[key] else { return nil }
    return v as? String ?? (v as? NSNumber)?.stringValue
  }

  private static func int(_ obj: [String: Any], _ key: String) -> Int? {
    guard let v = obj[key] else { return nil }
    return v as? Int ?? (v as? NSNumber)?.intValue ?? Int(v as? String ?? "")
  }

  private static func double(_ obj: [String: Any], _ key: String) -> Double? {
    guard let v = obj[key] else { return nil }
    return v as? Double ?? (v as? NSNumber)?.doubleValue ?? Double(v as? String ?? "")
  }

  private static func shift(_ obj: [String: Any]) -> ShiftRecord? {
    guard let name = string(obj, "name"), !name.isEmpty else { return nil }
    let date: Date
    if let ts = double(obj, "date") {
      date = Date(timeIntervalSince1970: ts)
    } else if let text = string(obj, "date") {
      let fmt = DateFormatter()
      fmt.dateFormat = "yyyy-MM-dd"
      date = fmt.date(from: text) ?? Date()
    } else {
      date = Date()
    }
    let start = int(obj, "startMinutes") ?? Self.minutes(string(obj, "start") ?? "09:00")
    let end = int(obj, "endMinutes") ?? Self.minutes(string(obj, "end") ?? "18:00")
    // 跨 midnight 的实际时长，用作 recorded 缺省值与钳制上界（G2）。
    var actual = end - start
    if actual <= 0 { actual += 1440 }
    actual = max(0, actual)
    let recorded: Int
    if let explicit = int(obj, "recordedMinutes") {
      recorded = explicit
    } else if let text = string(obj, "recorded"), !text.isEmpty {
      // 纯数字按分钟；含冒号按 HH:mm；无法解析则回退实际时长（不能解析成 0）。
      recorded = text.contains(":") ? Self.minutes(text) : (Int(text) ?? actual)
    } else {
      recorded = actual
    }
    let clamped = max(0, min(actual, recorded))
    return ShiftRecord(
      id: string(obj, "id") ?? UUID().uuidString,
      name: name,
      date: date,
      startMinutes: start,
      endMinutes: end,
      recordedMinutes: clamped,
      role: string(obj, "role") ?? "",
      staffId: string(obj, "staffId") ?? ""
    )
  }

  private static func minutes(_ text: String) -> Int {
    let parts = text.split(separator: ":").map(String.init)
    guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return 0 }
    return h * 60 + m
  }
}

extension Notification.Name {
  static let xiaodouScrollTop = Notification.Name("xiaodou.scrollTop")
}
