import Foundation
import UIKit

/// 小豆指令执行器：RelayClient 与本地 XiaoDouServer 共用同一套 V2 语义。
/// 查询结果直接读现有模型；写动作落到真实仓库 / 路由，并在 data 中给出执行结果。
final class XiaoDouCommand {
  static let shared = XiaoDouCommand()
  private init() {}

  typealias CommandResult = [String: Any]

  private func ok(_ message: String, _ data: [String: Any] = [:]) -> CommandResult {
    ["code": 0, "message": message, "data": data]
  }

  private func fail(_ message: String, code: Int = 1) -> CommandResult {
    ["code": code, "message": message, "data": [:]]
  }

  private func onMain(_ work: @escaping () -> Void) {
    if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
  }

  // MARK: - 参数兼容

  private func str(_ p: [String: Any], _ keys: [String]) -> String {
    for key in keys {
      if let value = p[key] as? String, !value.isEmpty { return value }
      if let value = p[key] as? NSNumber { return value.stringValue }
    }
    return ""
  }

  private func intValue(_ p: [String: Any], _ keys: [String]) -> Int? {
    for key in keys {
      if let value = p[key] as? Int { return value }
      if let value = p[key] as? NSNumber { return value.intValue }
      if let value = p[key] as? String, let parsed = Int(value) { return parsed }
    }
    return nil
  }

  private func boolValue(_ p: [String: Any], _ keys: [String]) -> Bool {
    for key in keys {
      if let value = p[key] as? Bool { return value }
      if let value = p[key] as? NSNumber { return value.boolValue }
      if let value = p[key] as? String {
        return ["true", "1", "on", "yes", "开启", "是"].contains(value.lowercased())
      }
    }
    return false
  }

  private func array(_ p: [String: Any], _ keys: [String]) -> [Any] {
    for key in keys {
      if let value = p[key] as? [Any] { return value }
      if let value = p[key] as? [String] { return value }
    }
    return []
  }

  /// source/add 与 source/add-many 共用：兼容 input/source/sources/text 多种写法。
  private func sourcePairs(_ p: [String: Any]) -> [(name: String, input: String)] {
    var out: [(name: String, input: String)] = []
    let name = str(p, ["name", "title"])
    let single = str(p, ["input", "source", "url", "subscription"])
    if !single.isEmpty {
      out.append((name, single))
      return out
    }
    for raw in array(p, ["sources", "items", "list"]) {
      if let text = raw as? String {
        if !text.isEmpty { out.append(("", text)) }
      } else if let dict = raw as? [String: Any] {
        let input = str(dict, ["input", "source", "url"])
        if !input.isEmpty { out.append((str(dict, ["name", "title"]), input)) }
      }
    }
    if out.isEmpty {
      let text = str(p, ["text", "content", "body"])
      for line in text.components(separatedBy: .newlines) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
          out.append(("", trimmed))
        }
      }
    }
    return out
  }

  private func sourceInputs(_ p: [String: Any]) -> [String] {
    var values = sourcePairs(p).map { $0.input }
    for key in ["inputs", "ids", "id", "source", "input"] {
      if let value = p[key] as? String, !value.isEmpty, !values.contains(value) { values.append(value) }
      if let list = p[key] as? [String] {
        for value in list where !value.isEmpty && !values.contains(value) { values.append(value) }
      }
    }
    return values
  }

  // MARK: - 数据映射

  private func itemDict(_ item: VodItem) -> [String: Any] {
    [
      "id": item.id, "name": item.name, "pic": item.pic,
      "category": item.category, "remarks": item.remarks,
      "year": item.year, "area": item.area,
      "siteName": item.siteName, "siteApi": item.siteApi
    ]
  }

  private func shiftDict(_ shift: ShiftRecord) -> [String: Any] {
    [
      "id": shift.id, "name": shift.name,
      "date": WorkLogic.dateKey(shift.date),
      "start": WorkMath.timeText(shift.startMinutes),
      "end": WorkMath.timeText(shift.endMinutes),
      "startMinutes": shift.startMinutes, "endMinutes": shift.endMinutes,
      "recordedMinutes": shift.recordedMinutes, "role": shift.role,
      "staffId": shift.staffId
    ]
  }

  private func minutes(from text: String) -> Int {
    let parts = text.components(separatedBy: ":")
    if parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]) {
      return hour * 60 + minute
    }
    return Int(text) ?? 0
  }

  private func date(from text: String) -> Date {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyy-MM-dd"
    return formatter.date(from: text) ?? Date()
  }

  private func shift(from dict: [String: Any], fallback: ShiftRecord? = nil) -> ShiftRecord? {
    let name = str(dict, ["name", "person", "staff"])
    guard !name.isEmpty || fallback != nil else { return nil }
    let startText = str(dict, ["start", "startMinutes", "from"])
    let endText = str(dict, ["end", "endMinutes", "to"])
    let dateText = str(dict, ["date", "day"])
    return ShiftRecord(
      id: str(dict, ["id"]).isEmpty ? (fallback?.id ?? UUID().uuidString) : str(dict, ["id"]),
      name: name.isEmpty ? (fallback?.name ?? "") : name,
      date: dateText.isEmpty ? (fallback?.date ?? Date()) : date(from: dateText),
      startMinutes: startText.isEmpty ? (fallback?.startMinutes ?? 0) : minutes(from: startText),
      endMinutes: endText.isEmpty ? (fallback?.endMinutes ?? 0) : minutes(from: endText),
      recordedMinutes: intValue(dict, ["recordedMinutes"]) ?? fallback?.recordedMinutes ?? 0,
      role: str(dict, ["role"]).isEmpty ? (fallback?.role ?? "") : str(dict, ["role"]),
      staffId: str(dict, ["staffId"]).isEmpty ? (fallback?.staffId ?? "") : str(dict, ["staffId"])
    )
  }

  /// 保证异步动作只回调一次（8s 超时与真实回调竞争）。
  private final class Once {
    private let lock = NSLock()
    private var fired = false
    func fire(_ result: CommandResult, _ completion: @escaping (CommandResult) -> Void) {
      lock.lock()
      guard !fired else { lock.unlock(); return }
      fired = true
      lock.unlock()
      completion(result)
    }
  }

  // MARK: - 入口

  func execute(action: String, params: [String: Any], completion: @escaping (CommandResult) -> Void) {
    let tv = TVRepository.shared
    let work = WorkStore.shared
    let router = XiaoDouRouter.shared

    // 调试桥：每条指令记录耗时与返回码；超时/未回调由 Once 的 timer 分支同样走到这里。
    // 不打印 params / data，避免把报数数值等大字段写进日志。
    let started = Date()
    let logged: (CommandResult) -> Void = { result in
      let code = (result["code"] as? Int) ?? 0
      let ms = Int(Date().timeIntervalSince(started) * 1000)
      DebugLog.shared.add("cmd", "\(action) code=\(code) ms=\(ms)")
      // 注意：这里必须直接调外部 completion。闭包不能捕获正在初始化的 logged 自身，
      // 否则 Swift 报 "closure captures 'logged' before it is declared"，整包编译失败。
      completion(result)
    }

    switch action {
    case "ping":
      let data: [String: Any] = [
        "app": "Tao work", "version": "3.0.1",
        "build": Bundle.main.object(forInfoDictionaryKey: "TWBuildTag") as? String ?? "unknown",
        "playerMode": PlayerMode.current.rawValue, "engine": "swiftui",
        "relay": RelayClient.shared.state.label, "online": true,
        "time": ISO8601DateFormatter().string(from: Date())
      ]
      logged(ok("pong", data))

    case "status":
      logged(ok("ok", [
        "app": "Tao work", "version": "3.0.1",
        "build": Bundle.main.object(forInfoDictionaryKey: "TWBuildTag") as? String ?? "unknown",
        "playerMode": PlayerMode.current.rawValue, "engine": "swiftui",
        "device": "ios", "port": Int(XiaoDouServer.shared.port),
        "relay": RelayClient.shared.state.label,
        "sourceCount": tv.savedSources().count + tv.savedLiveSources().count,
        "itemCount": tv.items.count, "shiftCount": work.shifts.count
      ]))

    case "diagnostics":
      // AI 远程调试桥：所有新能力复用 diagnostics action，靠 params.debug 分发子命令。
      // 无 debug 参数时保持原逻辑一字不改，向后兼容旧小豆客户端。
      if let sub = params["debug"] as? String, !sub.isEmpty {
        DebugBridge.shared.handle(sub, params: params) { data in
          if let err = data["error"] as? String {
            logged(self.fail("debug \(sub): \(err)", code: 1))
          } else {
            logged(self.ok("debug \(sub)", data))
          }
        }
        return
      }
      logged(ok("ok", [
        "app": "Tao work", "version": "3.0.1",
        "build": Bundle.main.object(forInfoDictionaryKey: "TWBuildTag") as? String ?? "unknown",
        "playerMode": PlayerMode.current.rawValue, "engine": "swiftui",
        "device": "ios", "server": "relay+local",
        "port": Int(XiaoDouServer.shared.port), "running": XiaoDouServer.shared.running,
        "relayState": RelayClient.shared.state.label,
        "commandsHandled": RelayClient.shared.commandsHandled,
        "sourceCount": tv.savedSources().count, "liveSourceCount": tv.savedLiveSources().count,
        "itemCount": tv.items.count, "liveGroupCount": tv.liveGroups.count
      ]))

    case "logs":
      // 调试桥日志：最近 100 条 + 挂起记录 + 上次会话判定（保留 logs 键名兼容旧调用）。
      let rows = DebugLog.shared.snapshot(tail: 100, since: nil)
      logged(ok("ok", [
        "logs": rows,
        "count": rows.count,
        "hangs": DebugBridge.shared.hangSnapshot(tail: 10),
        "lastSession": SessionTracker.shared.lastSession() ?? NSNull()
      ]))

    case "report.schema":
      let fields = ReportData.defaultFields.filter { !$0.isDivider }.map { field -> [String: Any] in
        ["key": field.id, "label": field.label, "placeholder": field.placeholder, "suffix": field.suffix]
      }
      let custom = work.customFields.map { field -> [String: Any] in
        ["key": field.id, "label": field.label, "rule": field.rule, "base": field.base]
      }
      logged(ok("ok", ["fields": fields, "customFields": custom]))

    case "report.draft":
      let rows = work.reportDrafts.map { entry -> [String: Any] in
        ["id": entry.id, "createdAt": ISO8601DateFormatter().string(from: entry.createdAt),
         "values": entry.values, "store": entry.store]
      }
      logged(ok("ok", ["draft": work.reportValues, "store": work.storeName, "history": rows]))

    case "report.history":
      let rows = work.reportHistory.suffix(30).reversed().map { entry -> [String: Any] in
        ["id": entry.id, "createdAt": ISO8601DateFormatter().string(from: entry.createdAt),
         "values": entry.values, "store": entry.store]
      }
      logged(ok("ok", ["history": rows]))

    case "report.fill":
      // V2 语义：先按 key/标签/别名归一，再按共享白名单校验；未知键一律不写入。
      let rawValues = params["values"] as? [String: Any] ?? params
      let incoming = rawValues.filter { $0.key != "store" }
      let normalized = ReportFieldResolver.normalize(incoming, customFields: work.customFields)
      guard normalized.unknown.isEmpty else {
        logged(fail("报数含未识别字段，未写入：\(normalized.unknown.prefix(4).joined(separator: ", "))"))
        return
      }
      var values = work.reportValues
      for (key, value) in normalized.values {
        values[key] = (value as? String) ?? (value as? NSNumber)?.stringValue ?? ""
      }
      let storeName = str(params, ["store"]).isEmpty ? work.storeName : str(params, ["store"])
      onMain {
        work.applyExternalReport(values: values, store: storeName)
        router.notify("报数已填充")
      }
      logged(ok("报数已填充", ["count": values.count, "store": storeName]))

    case "report.copy", "report.quickcopy":
      let text = ReportData.quickSummary(store: work.storeName, values: work.reportValues, now: Date())
      onMain {
        UIPasteboard.general.string = text
        router.notify("报数摘要已复制")
      }
      logged(ok("已复制报数摘要", ["text": text]))

    case "report.clear":
      onMain {
        work.reportValues = [:]
        Store.shared.setJSON([String: String](), "work_report_values")
        router.notify("报数已清空")
      }
      logged(ok("报数已清空"))

    case "shift.list":
      let rows = work.shifts.sorted { $0.date > $1.date }.map(shiftDict)
      logged(ok("ok", ["shifts": rows, "count": rows.count]))

    // V3 没有换班记录模型：明确失败，不伪装成班次增删改查。
    case "shift.swap.add", "shift.swap.update", "shift.swap.delete", "shift.swap.list":
      logged(fail("V3 暂不支持换班记录"))

    case "shift.delete":
      let id = str(params, ["id", "shiftId"])
      guard !id.isEmpty, work.shifts.contains(where: { $0.id == id }) else {
        logged(fail("未找到班次 id：\(id)"))
        return
      }
      onMain {
        work.removeShift(id)
        router.notify("班次已删除")
      }
      logged(ok("班次已删除", ["id": id]))

    case "shift.template.apply":
      let id = str(params, ["id", "templateId"])
      guard let tpl = work.templates.first(where: { $0.id == id }) else {
        logged(fail("未找到模板 id：\(id)"))
        return
      }
      let name = str(params, ["name", "person", "staff"])
      let dateText = str(params, ["date", "day"])
      guard !name.isEmpty, !dateText.isEmpty else {
        logged(fail("套用模板需要 name 与 date"))
        return
      }
      let record = ShiftRecord(
        name: name,
        date: date(from: dateText),
        startMinutes: tpl.startMinutes,
        endMinutes: tpl.endMinutes,
        recordedMinutes: 0,
        role: tpl.role
      )
      onMain {
        work.addShift(record)
        router.notify("模板已套用")
      }
      logged(ok("模板已套用", [
        "shift": shiftDict(record),
        "template": ["id": tpl.id, "name": tpl.name]
      ]))

    case "shift.summary":
      let name = str(params, ["name", "person", "staff"])
      if name.isEmpty {
        let summary = WorkMath.summarize(work.shifts, wages: work.wages)
        logged(ok("ok", ["minutes": summary.minutes, "rest": summary.rest,
                             "salary": summary.salary, "count": work.shifts.count]))
      } else {
        let summary = work.summary(for: name)
        logged(ok("ok", ["name": name, "minutes": summary.minutes,
                             "rest": summary.rest, "salary": summary.salary]))
      }

    case "shift.conflicts":
      var rows: [[String: Any]] = []
      for shift in work.shifts {
        let conflicts = WorkLogic.conflicts(for: shift, in: work.shifts, excludeId: shift.id)
        for conflict in conflicts {
          rows.append(["id": shift.id, "message": conflict.message])
        }
      }
      logged(ok("ok", ["conflicts": rows, "count": rows.count]))

    case "shift.export":
      let text = WorkLogic.exportText(work.shifts)
      logged(ok("已导出班次", ["text": text, "count": work.shifts.count]))

    case "shift.add", "shift.upsert", "shift.update", "shift.import",
         "shift.template.save", "shift.template.delete":
      if action == "shift.template.delete" {
        let wanted = str(params, ["id"])
        if let found = work.templates.first(where: { $0.id == wanted }) {
          onMain { work.deleteTemplate(found.id) }
          logged(ok("模板已删除", ["id": found.id]))
        } else {
          logged(fail("未找到模板 id：\(wanted)"))
        }
        return
      }
      if action.hasPrefix("shift.template.") {
        let tpl = WorkLogic.Template(
          id: str(params, ["id"]).isEmpty ? UUID().uuidString : str(params, ["id"]),
          name: str(params, ["name", "title"]),
          startMinutes: intValue(params, ["startMinutes"]) ?? minutes(from: str(params, ["start"])),
          endMinutes: intValue(params, ["endMinutes"]) ?? minutes(from: str(params, ["end"])),
          role: str(params, ["role"])
        )
        guard !tpl.name.isEmpty else { logged(fail("缺少模板名称 name")); return }
        onMain { work.saveTemplate(tpl) }
        logged(ok("模板已保存", ["template": ["id": tpl.id, "name": tpl.name]]))
        return
      }
      if action == "shift.import" {
        let rawList = array(params, ["shifts", "items", "list"])
        let rows = rawList.compactMap { $0 as? [String: Any] }.compactMap { shift(from: $0) }
        guard !rows.isEmpty else { logged(fail("没有可导入的班次，请提供 shifts 数组")); return }
        var result = (added: 0, merged: 0)
        onMain { result = work.importShifts(rows) }
        logged(ok("导入完成", ["added": result.added, "merged": result.merged]))
        return
      }
      let raw = (params["shift"] as? [String: Any]) ?? params
      let existingID = str(raw, ["id"])
      let existing = work.shifts.first { $0.id == existingID }
      guard var record = shift(from: raw, fallback: existing) else {
        logged(fail("班次参数不足：需要 name / date / start / end"))
        return
      }
      onMain {
        if action == "shift.update" {
          work.updateShift(record)
        } else {
          if record.id.isEmpty { record.id = UUID().uuidString }
          work.addShift(record)
        }
        router.notify("班次已更新")
      }
      logged(ok("班次已更新", ["shift": shiftDict(record)]))

    case "tv.sources":
      let pointcast = tv.savedSources().map { source -> [String: Any] in
        ["name": source.name, "input": source.input]
      }
      let live = tv.savedLiveSources().map { source -> [String: Any] in
        ["name": source.name, "url": source.url]
      }
      logged(ok("ok", ["sources": pointcast, "liveSources": live,
                           "count": pointcast.count + live.count]))

    case "tv.history":
      let rows = WatchHistory.shared.entries.map { entry -> [String: Any] in
        ["id": entry.id, "name": entry.name, "pic": entry.pic,
         "siteApi": entry.siteApi, "siteName": entry.siteName]
      }
      logged(ok("ok", ["history": rows, "count": rows.count]))

    case "tv.favorites":
      let ids = Set(Store.shared.string("tv.favorites")?.split(separator: ",").map(String.init) ?? [])
      let rows = tv.items.filter { ids.contains($0.id) }.map(itemDict)
      logged(ok("ok", ["favorites": rows, "count": rows.count]))

    case "tv.search", "tv.search.exact", "tv.search.fuzzy":
      let keyword = str(params, ["keyword", "wd", "q", "query", "name"])
      guard !keyword.isEmpty else { logged(fail("缺少 keyword")); return }
      onMain { router.search(keyword) }
      let once = Once()
      let timer = DispatchWorkItem {
        once.fire(self.fail("搜索超时（8 秒）")) { logged($0) }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: timer)
      tv.search(keyword: keyword) { items in
        timer.cancel()
        let rows = items.map(self.itemDict)
        once.fire(self.ok("搜索完成", ["items": rows, "count": rows.count])) { logged($0) }
      }

    case "tv.find":
      let name = str(params, ["name", "keyword", "wd", "q", "title"])
      let id = str(params, ["id", "vod_id"])
      let siteKey = str(params, ["siteKey", "siteApi", "site"])
      let pool = tv.items
      let matched = pool.first { item in
        (!id.isEmpty && item.id == id)
          || (!siteKey.isEmpty && item.siteApi == siteKey && !name.isEmpty && item.name == name)
      } ?? pool.first { !name.isEmpty && $0.name == name }
      guard let item = matched else {
        logged(fail("未找到对应影片，请先用 tv.search 获取 id / siteApi / name"))
        return
      }
      let once = Once()
      let timer = DispatchWorkItem {
        once.fire(self.fail("寻找片源超时（8 秒）")) { logged($0) }
      }
      DispatchQueue.global().asyncAfter(deadline: .now() + 8, execute: timer)
      tv.aggregatedDetail(for: item) { lines, meta, finished in
        guard finished else { return }
        timer.cancel()
        let rows = lines.map { line -> [String: Any] in
          let playable = line.episodes.contains { PlaybackSupport.supports($0.url) }
          return [
            "name": line.name, "sourceName": line.sourceName, "sourceApi": line.sourceApi,
            "episodeCount": line.episodes.count, "playable": playable,
            "episodes": line.episodes.map { ["name": $0.name, "url": $0.url] }
          ]
        }
        once.fire(self.ok("已找到 \(rows.count) 条线路", [
          "item": self.itemDict(item), "lines": rows,
          "content": meta.content, "pic": meta.pic
        ])) { logged($0) }
      }

    case "tv.detail", "tv.episode":
      let name = str(params, ["name", "keyword", "wd", "q", "title"])
      let id = str(params, ["id", "vod_id"])
      let siteKey = str(params, ["siteKey", "siteApi", "site"])
      let matched = tv.items.first { item in
        (!id.isEmpty && item.id == id)
          || (!siteKey.isEmpty && item.siteApi == siteKey && !name.isEmpty && item.name == name)
      } ?? tv.items.first { !name.isEmpty && $0.name == name }
      guard let item = matched else { logged(fail("未找到对应影片")); return }
      let episode = str(params, ["episode", "ep", "title"])
      onMain { router.openDetail(item, episode: episode.isEmpty ? nil : episode) }
      var data = itemDict(item)
      data["episode"] = episode
      logged(ok("已打开详情", data))

    case "tv.play":
      let name = str(params, ["name", "keyword", "wd", "q", "title"])
      let id = str(params, ["id", "vod_id"])
      let matched = tv.items.first { !id.isEmpty && $0.id == id }
        ?? tv.items.first { !name.isEmpty && $0.name == name }
      guard let item = matched else { logged(fail("未找到可播放影片")); return }
      let episode = str(params, ["episode", "ep"])
      onMain { router.openDetail(item, episode: episode.isEmpty ? nil : episode) }
      logged(ok("已打开播放器", ["item": itemDict(item), "episode": episode]))

    case "tv.navigate":
      let section = str(params, ["section", "target", "page"])
      let target = section.isEmpty ? "vod" : section
      onMain { router.navigate(target) }
      logged(ok("已跳转", ["section": section, "target": target]))

    case "tv.favorite":
      let name = str(params, ["name", "keyword", "wd", "q"])
      let id = str(params, ["id", "vod_id"])
      let matched = tv.items.first { !id.isEmpty && $0.id == id }
        ?? tv.items.first { !name.isEmpty && $0.name == name }
      guard let item = matched else { logged(fail("未找到对应影片")); return }
      var ids = Set(Store.shared.string("tv.favorites")?.split(separator: ",").map(String.init) ?? [])
      let added = !ids.contains(item.id)
      if added { ids.insert(item.id) } else { ids.remove(item.id) }
      Store.shared.setString(ids.joined(separator: ","), "tv.favorites")
      onMain { router.notify(added ? "已收藏" : "已取消收藏") }
      logged(ok(added ? "已收藏" : "已取消收藏", ["id": item.id, "favorited": added]))

    case "tv.live.search":
      let keyword = str(params, ["keyword", "wd", "q", "query"])
      onMain {
        router.liveSearchKeyword = keyword
        router.openTV = true
        router.mmTab = 1
        router.mmTabToken += 1
      }
      logged(ok("直播搜索已设置", ["keyword": keyword]))

    case "tv.refresh":
      onMain {
        tv.requestReloadAll(immediate: true)
        router.notify("片源已刷新")
      }
      logged(ok("片源刷新中"))

    case "tv.ui":
      let sub = str(params, ["action", "type", "sub"])
      switch sub {
      case "refresh":
        onMain { tv.requestReloadAll(immediate: true) }
        logged(ok("片源刷新中"))
      case "site", "switchSource":
        let input = str(params, ["input", "source", "url"])
        guard !input.isEmpty else { logged(fail("缺少 input")); return }
        onMain { tv.setActiveSource(input) }
        logged(ok("已切换片源", ["input": input]))
      case "systemPlayer":
        let mode: PlayerMode = boolValue(params, ["on", "enabled"]) ? .system : .cinema
        PlayerMode.current = mode
        logged(ok("播放器已切换", ["mode": mode.rawValue]))
      case "scrollToTop", "scroll_top":
        onMain { NotificationCenter.default.post(name: .xiaodouScrollTop, object: nil) }
        logged(ok("已回到顶部"))
      default:
        logged(fail("V3 暂不支持 tv.ui 子动作：\(sub.isEmpty ? "(空)" : sub)"))
      }

    case "navigate":
      let target = str(params, ["target", "page", "section"])
      guard !target.isEmpty else { logged(fail("缺少 target")); return }
      onMain { router.navigate(target) }
      logged(ok("已跳转", ["target": target]))

    case "settings.update", "theme.set", "emoji.set", "avatar.set":
      var applied: [String: Any] = [:]
      if action == "theme.set" || action == "emoji.set" || action == "avatar.set" {
        let raw = str(params, ["theme", "mode", "appearance"])
        if !raw.isEmpty {
          let mode: AppearanceMode?
          switch raw.lowercased() {
          case "light", "1": mode = .light
          case "dark", "2": mode = .dark
          case "toggle": mode = AppTheme.shared.mode == .dark ? .light : .dark
          default: mode = .system
          }
          if let mode { onMain { AppTheme.shared.mode = mode; AppTheme.shared.applyAppearance() } }
          applied["theme"] = raw
        }
        if action == "emoji.set" {
          let enabled = boolValue(params, ["on", "emojiOn", "enabled"])
          Store.shared.setBool(enabled, "report.emoji")
          applied["emojiOn"] = enabled
        }
        if action == "avatar.set" {
          let avatar = str(params, ["avatar", "emoji"])
          if !avatar.isEmpty { Store.shared.setString(avatar, "report.avatar"); applied["avatar"] = avatar }
        }
      } else {
        if let raw = intValue(params, ["mode"]) ?? intValue(params, ["appearance"]),
           let mode = AppearanceMode(rawValue: raw) {
          onMain { AppTheme.shared.mode = mode; AppTheme.shared.applyAppearance() }
          applied["mode"] = raw
        } else {
          let themeRaw = str(params, ["theme"])
          if !themeRaw.isEmpty {
            let mode: AppearanceMode
            switch themeRaw.lowercased() {
            case "light": mode = .light
            case "dark": mode = .dark
            case "toggle": mode = AppTheme.shared.mode == .dark ? .light : .dark
            default: mode = .system
            }
            onMain { AppTheme.shared.mode = mode; AppTheme.shared.applyAppearance() }
            applied["theme"] = themeRaw
          }
        }
        if let port = intValue(params, ["port"]), port > 0 {
          let safe = min(max(port, 1), 65535)
          UserDefaults.standard.set(safe, forKey: "xiaodou.port")
          // 端口没变就不重启：重启会短暂断开本地控制通道，没必要。
          onMain {
            if Int(XiaoDouServer.shared.port) != safe { XiaoDouServer.shared.restart() }
          }
          applied["port"] = safe
        }
        let nickname = str(params, ["nickname", "myName"])
        if !nickname.isEmpty { onMain { work.setMyName(nickname) }; applied["nickname"] = nickname }
        if params["emojiOn"] != nil {
          let enabled = boolValue(params, ["emojiOn"])
          Store.shared.setBool(enabled, "report.emoji")
          applied["emojiOn"] = enabled
        }
        let avatar = str(params, ["avatar"])
        if !avatar.isEmpty { Store.shared.setString(avatar, "report.avatar"); applied["avatar"] = avatar }
      }
      onMain { router.notify("设置已更新") }
      logged(ok("设置已更新", applied))

    case "cache.clear":
      onMain { AppDataReset.clearCache(); router.notify("已清除缓存") }
      logged(ok("已清除缓存"))

    case "data.clear":
      onMain {
        AppDataReset.clearAll()
        router.resetTransientState()
        router.notify("已清空全部数据")
      }
      logged(ok("已清空全部数据"))

    case "source/add", "source/add-many", "tv.source.add", "tv.source.add-many":
      let pairs = sourcePairs(params)
      guard !pairs.isEmpty else { logged(fail("缺少 input / sources / text")); return }
      let group = DispatchGroup()
      let lock = NSLock()
      var added = 0
      var failed = 0
      for pair in pairs {
        group.enter()
        tv.classifyAndAdd(name: pair.name, input: pair.input) { ok, _, _ in
          lock.lock()
          if ok { added += 1 } else { failed += 1 }
          lock.unlock()
          group.leave()
        }
      }
      group.notify(queue: .main) {
        if added > 0 { tv.requestReloadAll() }
        logged(self.ok("导入完成", ["added": added, "failed": failed]))
      }

    case "source/delete", "source/delete-many", "tv.source.delete", "tv.source.delete-many":
      let inputs = sourceInputs(params)
      guard !inputs.isEmpty else { logged(fail("缺少 input / inputs / id / ids")); return }
      onMain {
        tv.removeSources(inputs: inputs)
        tv.removeLiveSources(urls: inputs)
        router.notify("已删除 \(inputs.count) 个源")
      }
      logged(ok("已删除源", ["inputs": inputs]))

    case "source/clear", "tv.source.clear":
      onMain {
        tv.removeSources(inputs: tv.savedSources().map { $0.input })
        tv.removeLiveSources(urls: tv.savedLiveSources().map { $0.url })
        tv.saveLiveURLs([])
        router.notify("已清空订阅源")
      }
      logged(ok("已清空订阅源"))

    case "source/test", "tv.source.test":
      let input = str(params, ["input", "source", "url"])
      guard !input.isEmpty, URL(string: input) != nil else {
        logged(fail("缺少有效的 input"))
        return
      }
      NetworkClient.shared.fetchData(
        input, cacheKey: nil, ttl: NetworkClient.TTL.config,
        priority: .interactive, timeout: 4, retries: 0
      ) { data in
        guard let data else { logged(self.fail("无法连接或源已失效")); return }
        let text = NetworkClient.decode(data)
        let stripped = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let isConfig = stripped.hasPrefix("{") || stripped.hasPrefix("[")
        let channels = TVRepository.parseM3UGroups(text).reduce(0) { $0 + $1.channels.count }
        logged(self.ok("源可访问", [
          "input": input, "bytes": data.count, "isConfig": isConfig,
          "isLive": channels > 0 || TVRepository.isSingleStreamURL(input),
          "channelCount": channels
        ]))
      }

    case "shift.template.list":
      let rows = work.templates.map { ["id": $0.id, "name": $0.name,
                                       "startMinutes": $0.startMinutes,
                                       "endMinutes": $0.endMinutes, "role": $0.role] }
      logged(ok("ok", ["templates": rows]))

    case "storage.restore":
      logged(fail("V3 不支持"))

    case "report.stamp", "openwecom":
      logged(fail("V3 不支持 \(action)"))

    default:
      logged(fail("不支持的 action：\(action)"))
    }
  }
}
