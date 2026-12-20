import Foundation
import Network

/// 小豆本地 HTTP 控制服务。协议与 V2 对齐：Bearer Token 鉴权 + 同一套 /api 路由。
/// 路由只做「协议层」：鉴权、解析、应答与数据查询；会改变 SwiftUI 状态的动作
/// 通过 NotificationCenter 分发给对应模块（ContentView / TVRepository / 工作页）执行，
/// 保证 UI 状态只在主线程变更。
final class XiaoDouServer: ObservableObject {
  static let shared = XiaoDouServer()

  @Published private(set) var running = false
  @Published private(set) var port: UInt16 = UInt16(
    UserDefaults.standard.integer(forKey: "xiaodou.port") == 0
      ? 8899
      : UserDefaults.standard.integer(forKey: "xiaodou.port")
  )

  private var listener: NWListener?
  private let token: String

  /// 单次请求体上限（1MB）。超限返回 413，避免恶意/误传大包占满内存。
  private static let maxBodyBytes = 1024 * 1024

  /// 路由结果：真实 HTTP 状态码 + JSON body。
  private typealias RouteResult = (status: Int, body: String)

  /// 解析后的 HTTP 请求。
  private struct Request {
    let method: String
    let path: String
    let headers: [String: String]
    let body: String
  }

  /// 只列真实已实现的接口，status 一并返回供小豆发现能力。
  private static let endpoints = [
    "GET /api/status",
    "GET /api/diagnostics",
    "GET /api/logs",
    "POST /api/navigate",
    "GET /api/report/schema",
    "GET /api/report/draft",
    "GET /api/report/history",
    "POST /api/report/fill",
    "POST /api/report/copy",
    "GET /api/shift/list",
    "GET /api/shift/summary",
    "GET /api/shift/conflicts",
    "POST /api/shift/add",
    "POST /api/shift/upsert",
    "POST /api/shift/update",
    "POST /api/shift/delete",
    "POST /api/shift/import",
    "GET /api/tv/sources",
    "POST /api/tv/source/add",
    "POST /api/tv/source/add-many",
    "POST /api/tv/source/delete",
    "POST /api/tv/source/delete-many",
    "POST /api/tv/source/clear",
    "POST /api/tv/source/select",
    "POST /api/tv/source/use-all",
    "POST /api/tv/source/test",
    "POST /api/tv/search",
    "POST /api/tv/find",
    "POST /api/tv/detail",
    "POST /api/tv/episode",
    "POST /api/tv/play",
    "POST /api/tv/navigate",
    "POST /api/tv/refresh",
    "POST /api/tv/favorite",
    "GET /api/tv/favorites",
    "GET /api/tv/history",
    "POST /api/tv/history/clear",
    "POST /api/tv/live/search",
    "POST /api/tv/ui",
    "POST /api/cache/clear",
    "POST /api/data/clear",
    "POST /api/settings/update",
  ]

  init() {
    // 保留与 V2 一致的默认 token：小豆侧已按 taowork-local 配置并验证可用。
    // 如需更换，可在启动环境注入 TW_RELAY_TOKEN；不在 UI 暴露随机化以免破坏既有连接。
    self.token = ProcessInfo.processInfo.environment["TW_RELAY_TOKEN"] ?? "taowork-local"
  }

  // MARK: - 生命周期

  func start() {
    guard listener == nil else { return }
    let params = NWParameters.tcp
    params.allowLocalEndpointReuse = true
    guard let l = try? NWListener(using: params, on: NWEndpoint.Port(integerLiteral: port)) else { return }
    l.newConnectionHandler = { [weak self] conn in self?.handle(conn) }
    l.stateUpdateHandler = { [weak self] state in
      DispatchQueue.main.async {
        guard let self else { return }
        if case .ready = state { self.running = true }
        if case .failed = state {
          // 失败后释放 listener，允许后续 restart 重新绑定同一端口。
          self.running = false
          self.listener = nil
        }
      }
    }
    l.start(queue: DispatchQueue.global(qos: .userInitiated))
    listener = l
  }

  func stop() {
    listener?.cancel()
    listener = nil
    running = false
  }

  /// 小豆下发新端口后立即重启监听，避免"端口已保存但连接仍失败"要重启 App。
  func restart() {
    let saved = UserDefaults.standard.integer(forKey: "xiaodou.port")
    let newPort = UInt16(saved == 0 ? 8899 : min(max(saved, 1), 65535))
    stop()
    port = newPort
    // 同端口立即重绑会失败，延迟 0.3s 再启动。
    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.3) { [weak self] in
      self?.start()
    }
  }

  // MARK: - HTTP

  private func handle(_ connection: NWConnection) {
    connection.start(queue: DispatchQueue.global(qos: .userInitiated))
    readRequest(connection, buffer: Data())
  }

  /// 按 Content-Length 循环读取，直到收满请求体；超限返回 413。
  private func readRequest(_ connection: NWConnection, buffer: Data) {
    connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
      guard let self = self else { connection.cancel(); return }
      var next = buffer
      if let chunk = data, !chunk.isEmpty { next.append(chunk) }
      let raw = String(data: next, encoding: .utf8) ?? ""

      guard let sep = raw.range(of: "\r\n\r\n") else {
        // 还没拿到 header 结束符。
        if next.count > Self.maxBodyBytes {
          self.send(status: 413, body: Self.json(ok: false, code: 413, message: "请求体过大"), on: connection)
        } else if isComplete || error != nil {
          self.send(status: 400, body: Self.json(ok: false, code: 400, message: "请求格式错误"), on: connection)
        } else {
          self.readRequest(connection, buffer: next)
        }
        return
      }

      // header 为纯 ASCII，字符数即字节数，可直接换算 body 起点。
      let headerByteCount = raw.distance(from: raw.startIndex, to: sep.upperBound)
      let need = Self.contentLength(from: String(raw[..<sep.lowerBound]))
      let have = next.count - headerByteCount

      if have >= need {
        let result = self.route(raw)
        self.send(status: result.status, body: result.body, on: connection)
      } else if next.count > Self.maxBodyBytes {
        self.send(status: 413, body: Self.json(ok: false, code: 413, message: "请求体过大"), on: connection)
      } else if isComplete || error != nil {
        self.send(status: 400, body: Self.json(ok: false, code: 400, message: "请求体不完整"), on: connection)
      } else {
        self.readRequest(connection, buffer: next)
      }
    }
  }

  private func send(status: Int, body: String, on connection: NWConnection) {
    let data = Data(body.utf8)
    let header = "HTTP/1.1 \(status) \(Self.reasonPhrase(status))\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
    connection.send(content: Data(header.utf8) + data, completion: .contentProcessed { _ in connection.cancel() })
  }

  private static func reasonPhrase(_ code: Int) -> String {
    switch code {
    case 200: return "OK"
    case 400: return "Bad Request"
    case 401: return "Unauthorized"
    case 404: return "Not Found"
    case 405: return "Method Not Allowed"
    case 413: return "Payload Too Large"
    case 500: return "Internal Server Error"
    case 501: return "Not Implemented"
    default: return "OK"
    }
  }

  private static func contentLength(from headerPart: String) -> Int {
    for line in headerPart.split(separator: "\r\n") {
      let kv = line.split(separator: ":", maxSplits: 1)
      if kv.count == 2,
         kv[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length",
         let n = Int(kv[1].trimmingCharacters(in: .whitespaces)), n >= 0 {
        return n
      }
    }
    return 0
  }

  private static func parseRequest(_ raw: String) -> Request {
    let headPart: String
    let bodyPart: String
    if let range = raw.range(of: "\r\n\r\n") {
      headPart = String(raw[..<range.lowerBound])
      bodyPart = String(raw[range.upperBound...])
    } else {
      headPart = raw
      bodyPart = ""
    }
    let lines = headPart.split(separator: "\r\n", omittingEmptySubsequences: false).map(String.init)
    let firstLine = lines.first ?? ""
    let tokens = firstLine.split(separator: " ")
    let method = tokens.first.map(String.init) ?? ""
    let fullPath = tokens.count > 1 ? String(tokens[1]) : "/"
    let path = fullPath.components(separatedBy: "?").first ?? fullPath
    var headers: [String: String] = [:]
    for line in lines.dropFirst() {
      guard let idx = line.firstIndex(of: ":") else { continue }
      let key = String(line[..<idx].trimmingCharacters(in: .whitespaces).lowercased())
      let value = String(line[line.index(after: idx)...].trimmingCharacters(in: .whitespaces))
      headers[key] = value
    }
    return Request(method: method, path: path, headers: headers, body: bodyPart)
  }

  /// 逐字节异或累积，恒定时间比较，避免按内容提前返回泄露 token 前缀。
  private static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
    let aBytes = Array(a.utf8)
    let bBytes = Array(b.utf8)
    guard aBytes.count == bBytes.count else { return false }
    var diff = 0
    for i in aBytes.indices { diff |= Int(aBytes[i] ^ bBytes[i]) }
    return diff == 0
  }

  private func route(_ raw: String) -> RouteResult {
    let req = Self.parseRequest(raw)
    let method = req.method
    let path = req.path
    let body = req.body

    // Bearer 鉴权：从解析出的 header 取值做恒定时间比较（与 V2 协议一致）。
    let authValue = req.headers["authorization"] ?? ""
    let expected = "bearer \(token.lowercased())"
    guard Self.constantTimeEqual(authValue.lowercased(), expected) else {
      return Self.fail(401, 401, "未授权")
    }

    // —— 探活与能力发现 ——
    if method == "GET" && path == "/api/status" {
      return Self.ok(nil, "ok", Self.statusData())
    }
    if method == "GET" && path == "/api/diagnostics" {
      return Self.ok([
        "app": "Tao work", "version": "3.0.0", "engine": "swiftui",
        "device": "ios", "server": "local", "port": Int(port),
        "running": running, "sourceCount": TVRepository.shared.savedSources().count,
        "itemCount": TVRepository.shared.items.count,
      ])
    }
    if method == "GET" && path == "/api/logs" {
      return Self.ok(["logs": [], "note": "v3 日志暂不落盘"])
    }

    // —— 导航 ——
    if method == "POST" && path == "/api/navigate" {
      let target = Self.stringValue(body, key: "target") ?? ""
      Self.post(.xiaodouNavigate, ["target": target])
      return Self.ok(nil, "已收到导航指令")
    }

    // —— 报数 ——
    if method == "GET" && path == "/api/report/schema" {
      let fields = ReportData.defaultFields.filter { !$0.isDivider }.map { f -> [String: Any] in
        ["key": f.id, "label": f.label, "placeholder": f.placeholder, "suffix": f.suffix]
      }
      // 自定义类目同步给小豆（G6），保持原 fields 不变。
      let customFields = WorkStore.shared.customFields.map { c -> [String: Any] in
        ["id": c.id, "label": c.label, "rule": c.rule, "base": c.base]
      }
      return Self.ok(["fields": fields, "customFields": customFields])
    }
    if method == "GET" && path == "/api/report/draft" {
      let list = WorkStore.shared.reportDrafts.map { e -> [String: Any] in
        ["id": e.id, "createdAt": e.createdAt.timeIntervalSince1970, "values": e.values, "store": e.store]
      }
      return Self.ok(["drafts": list, "count": list.count])
    }
    if method == "GET" && path == "/api/report/history" {
      let list = WorkStore.shared.reportHistory.map { e -> [String: Any] in
        ["id": e.id, "createdAt": e.createdAt.timeIntervalSince1970, "values": e.values, "store": e.store]
      }
      return Self.ok(["history": list, "count": list.count])
    }
    if method == "POST" && (path == "/api/report/fill" || path == "/api/report/copy") {
      let action = path.hasSuffix("copy") ? "report_copy" : "report_fill"
      Self.post(.xiaodouAction, ["action": action, "body": body])
      return Self.ok(nil, "已收到报数指令")
    }

    // —— 排班 / 工时查询（返回真实数据；写动作在下方分发）——
    if method == "GET" && path == "/api/shift/list" {
      let list = WorkStore.shared.shifts.map { s -> [String: Any] in
        ["id": s.id, "name": s.name, "date": WorkLogic.dateKey(s.date),
         "startMinutes": s.startMinutes, "endMinutes": s.endMinutes,
         "recordedMinutes": s.recordedMinutes, "role": s.role, "staffId": s.staffId]
      }
      return Self.ok(["shifts": list, "count": list.count])
    }
    if method == "GET" && path == "/api/shift/summary" {
      let work = WorkStore.shared
      let rows = work.allNames.map { name -> [String: Any] in
        let s = work.summary(for: name)
        return ["name": name, "minutes": s.minutes, "salary": s.salary, "rest": s.rest]
      }
      return Self.ok(["summary": rows, "count": rows.count])
    }
    if method == "GET" && path == "/api/shift/conflicts" {
      let shifts = WorkStore.shared.shifts
      var found: [[String: Any]] = []
      for i in shifts.indices {
        for j in shifts.indices where j > i {
          for c in WorkLogic.conflicts(for: shifts[i], in: [shifts[j]]) {
            found.append(["type": c.type, "withId": c.withId, "message": c.message])
          }
        }
      }
      return Self.ok(["conflicts": found, "count": found.count])
    }

    // —— 排班 / 工时写动作（分发给工作页）——
    if path.hasPrefix("/api/shift/") || path == "/api/shift" {
      let action = String(path.dropFirst("/api/shift/".count))
      Self.post(.xiaodouAction, ["action": "shift_\(action)", "body": body, "method": method])
      return Self.ok(nil, "已收到工时指令")
    }

    // —— TV 数据查询（同步返回真实数据）——
    if method == "GET" && path == "/api/tv/sources" {
      let tv = TVRepository.shared
      let list = tv.savedSources().map { [
        "name": $0.name, "input": $0.input,
        "active": tv.activeSourceInput == $0.input,
      ] as [String: Any] }
      let live = tv.savedLiveSources().map { [
        "name": $0.name, "url": $0.url,
        "active": tv.activeLiveSourceURL == $0.url,
      ] as [String: Any] }
      return Self.ok([
        "sources": list, "liveSources": live,
        "activeSource": tv.activeSourceInput,
        "activeLiveSource": tv.activeLiveSourceURL,
      ])
    }
    if method == "GET" && path == "/api/tv/history" {
      let list = WatchHistory.shared.entries.map { e in
        ["id": e.id, "name": e.name, "category": e.category, "pic": e.pic] as [String: Any]
      }
      return Self.ok(["history": list])
    }
    if method == "GET" && path == "/api/tv/favorites" {
      let ids = Set(Store.shared.string("tv.favorites")?.split(separator: ",").map(String.init) ?? [])
      let list = TVRepository.shared.items.filter { ids.contains($0.id) }.map { item in
        ["id": item.id, "name": item.name, "pic": item.pic, "category": item.category] as [String: Any]
      }
      return Self.ok(["favorites": list])
    }

    // —— TV 动作（分发给 TV 页 / 仓库）——
    if path.hasPrefix("/api/tv/") {
      let action = String(path.dropFirst("/api/tv/".count))
      if action.hasPrefix("source/") || action == "refresh" || action == "history/clear" {
        Self.post(.xiaodouTVAction, ["action": action, "body": body])
      } else {
        Self.post(.xiaodouTVAction, ["action": action, "body": body, "method": method])
      }
      return Self.ok(nil, "已收到 TV 指令")
    }

    // —— 缓存清理（仅清缓存，保留数据）——
    // 服务器在后台 socket 队列处理请求，AppDataReset 会改 @Published 内存态，必须回主线程。
    if method == "POST" && (path == "/api/cache/clear" || path == "/api/clear") {
      Self.runOnMain { AppDataReset.clearCache() }
      return Self.ok(nil, "已清除缓存数据")
    }

    // —— 一键清空（内存态 + 持久化全清）——
    if method == "POST" && path == "/api/data/clear" {
      Self.runOnMain { AppDataReset.clearAll() }
      return Self.ok(nil, "已清空全部软件数据")
    }

    // —— 恢复：V3 无备份机制，绝不能误当成清空。明确返回 501 ——
    if path == "/api/storage/restore" {
      return Self.fail(501, 501, "V3 暂无备份/恢复机制，未执行任何操作；如需恢复请使用 V2 备份或系统级还原")
    }

    // —— 设置 ——
    if method == "POST" && path == "/api/settings/update" {
      Self.post(.xiaodouAction, ["action": "settings_update", "body": body])
      return Self.ok(nil, "已收到设置指令")
    }

    return Self.fail(404, 404, "未知接口")
  }

  // MARK: - 应答构造

  /// 小豆请求运行在后台 socket 队列；任何会改 @Published / UI 状态的清空动作必须主线程执行。
  private static func runOnMain(_ work: @escaping () -> Void) {
    if Thread.isMainThread {
      work()
      return
    }
    let done = DispatchSemaphore(value: 0)
    DispatchQueue.main.async {
      work()
      done.signal()
    }
    // 主线程卡顿时最多等 2s，绝不无限阻塞小豆服务器线程。
    _ = done.wait(timeout: .now() + 2)
  }

  private static func ok(_ data: [String: Any]? = nil, _ message: String = "ok", _ extra: [String: Any]? = nil) -> RouteResult {
    var payload: [String: Any] = ["ok": true, "code": 0, "message": message]
    var merged = data ?? [:]
    if let extra { for (k, v) in extra { merged[k] = v } }
    if !merged.isEmpty { payload["data"] = merged }
    return (200, stringify(payload))
  }

  private static func fail(_ status: Int, _ code: Int, _ message: String) -> RouteResult {
    (status, stringify(["ok": false, "code": code, "message": message]))
  }

  private static func statusData() -> [String: Any] {
    [
      "app": "Tao work", "version": "3.0.0", "device": "ios",
      "nickname": Store.shared.string("nickname") ?? "",
      "server": "local", "port": Int(shared.port),
      "endpoints": endpoints, "engine": "swiftui",
    ]
  }

  private static func json(ok: Bool, code: Int = 0, message: String = "", data: [String: Any]? = nil) -> String {
    var obj: [String: Any] = ["ok": ok, "code": code, "message": message]
    if let data { obj["data"] = data }
    return stringify(obj)
  }

  private static func stringify(_ obj: [String: Any]) -> String {
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: []),
          let s = String(data: data, encoding: .utf8) else {
      return "{\"ok\":false,\"message\":\"序列化失败\"}"
    }
    return s
  }

  // MARK: - 通知分发

  private static func post(_ name: Notification.Name, _ userInfo: [AnyHashable: Any]) {
    DispatchQueue.main.async {
      NotificationCenter.default.post(name: name, object: nil, userInfo: userInfo)
    }
  }

  private static func stringValue(_ json: String, key: String) -> String? {
    guard let data = json.data(using: .utf8),
          let any = try? JSONSerialization.jsonObject(with: data),
          let obj = any as? [String: Any],
          let value = obj[key] else { return nil }
    if let s = value as? String { return s }
    if let n = value as? NSNumber { return n.stringValue }
    return nil
  }
}

extension Notification.Name {
  static let xiaodouNavigate = Notification.Name("xiaodou.navigate")
  static let xiaodouAction = Notification.Name("xiaodou.action")
  static let xiaodouTVAction = Notification.Name("xiaodou.tvAction")
  static let xiaodouTVUIAction = Notification.Name("xiaodou.tvUIAction")
}
