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

  /// V2 完整接口清单，status 一并返回，小豆据此发现能力。
  private static let endpoints = [
    "GET /api/status",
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
    "POST /api/navigate",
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
    "GET /api/diagnostics",
    "GET /api/logs",
    "POST /api/storage/restore",
  ]

  init() {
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
        if case .ready = state { self?.running = true }
        if case .failed = state { self?.running = false }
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

  // MARK: - HTTP

  private func handle(_ connection: NWConnection) {
    connection.start(queue: DispatchQueue.global(qos: .userInitiated))
    connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
      guard let self, let data, let raw = String(data: data, encoding: .utf8) else {
        connection.cancel()
        return
      }
      let response = self.route(raw)
      let body = Data(response.utf8)
      let header = "HTTP/1.1 200 OK\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
      connection.send(content: Data(header.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
    }
  }

  private func route(_ raw: String) -> String {
    let firstLine = raw.split(separator: "\r\n").first.map(String.init) ?? ""
    let parts = firstLine.split(separator: " ")
    let method = parts.first ?? ""
    let fullPath = parts.count > 1 ? String(parts[1]) : "/"
    let path = fullPath.components(separatedBy: "?").first ?? fullPath
    let body = Self.body(of: raw)

    // Bearer 鉴权（与 V2 一致）。
    let authorized = raw.lowercased().contains("authorization: bearer \(token.lowercased())")
    guard authorized else { return Self.json(ok: false, code: 401, message: "未授权") }

    // —— 探活与能力发现 ——
    if method == "GET" && path == "/api/status" {
      return Self.statusJSON()
    }
    if method == "GET" && path == "/api/diagnostics" {
      return Self.json(ok: true, data: [
        "app": "Tao work", "version": "3.0.0", "engine": "swiftui",
        "device": "ios", "server": "local", "port": Int(port),
        "running": running, "sourceCount": TVRepository.shared.savedSources().count,
        "itemCount": TVRepository.shared.items.count,
      ])
    }
    if method == "GET" && path == "/api/logs" {
      return Self.json(ok: true, data: ["logs": [], "note": "v3 日志暂不落盘"])
    }

    // —— 导航 ——
    if method == "POST" && path == "/api/navigate" {
      let target = Self.stringValue(body, key: "target") ?? ""
      Self.post(.xiaodouNavigate, ["target": target])
      return Self.json(ok: true, message: "已收到导航指令")
    }

    // —— 报数 ——
    if method == "GET" && path == "/api/report/schema" {
      let fields = ReportData.defaultFields.filter { !$0.isDivider }.map { f -> [String: Any] in
        ["key": f.id, "label": f.label, "placeholder": f.placeholder, "suffix": f.suffix]
      }
      return Self.json(ok: true, data: ["fields": fields])
    }
    if method == "POST" && (path == "/api/report/fill" || path == "/api/report/copy") {
      Self.post(.xiaodouAction, ["action": path.hasSuffix("copy") ? "report_copy" : "report_fill", "body": body])
      return Self.json(ok: true, message: "已收到报数指令")
    }

    // —— 排班 / 工时（动作分发给工作页）——
    if path.hasPrefix("/api/shift/") || path == "/api/shift" {
      let action = String(path.dropFirst("/api/shift/".count))
      Self.post(.xiaodouAction, ["action": "shift_\(action)", "body": body, "method": method])
      return Self.json(ok: true, message: "已收到工时指令")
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
      return Self.json(ok: true, data: [
        "sources": list, "liveSources": live,
        "activeSource": tv.activeSourceInput,
        "activeLiveSource": tv.activeLiveSourceURL,
      ] as [String: Any])
    }
    if method == "GET" && path == "/api/tv/history" {
      let list = WatchHistory.shared.entries.map { e in
        ["id": e.id, "name": e.name, "category": e.category, "pic": e.pic] as [String: Any]
      }
      return Self.json(ok: true, data: ["history": list])
    }
    if method == "GET" && path == "/api/tv/favorites" {
      let ids = Set(Store.shared.string("tv.favorites")?.split(separator: ",").map(String.init) ?? [])
      let list = TVRepository.shared.items.filter { ids.contains($0.id) }.map { item in
        ["id": item.id, "name": item.name, "pic": item.pic, "category": item.category] as [String: Any]
      }
      return Self.json(ok: true, data: ["favorites": list])
    }

    // —— TV 动作（分发给 TV 页 / 仓库）——
    if path.hasPrefix("/api/tv/") {
      let action = String(path.dropFirst("/api/tv/".count))
      // 源管理类交给 TVRepository，其余（搜索/找片/播放/导航/UI）交给 TV 页面。
      if action.hasPrefix("source/") || action == "refresh" || action == "history/clear" {
        Self.post(.xiaodouTVAction, ["action": action, "body": body])
      } else {
        Self.post(.xiaodouTVAction, ["action": action, "body": body, "method": method])
      }
      return Self.json(ok: true, message: "已收到 TV 指令")
    }

    // —— 缓存 / 数据清理（兼容 V2 两个路径 + v3 的 /api/clear）——
    if method == "POST" && (path == "/api/cache/clear" || path == "/api/clear") {
      Self.post(.xiaodouAction, ["action": "clear", "scope": "cache"])
      return Self.json(ok: true, message: "已清除缓存数据")
    }
    if method == "POST" && (path == "/api/data/clear" || path == "/api/storage/restore") {
      Self.post(.xiaodouAction, ["action": "clear", "scope": "all"])
      return Self.json(ok: true, message: "已清空全部软件数据")
    }

    // —— 设置 ——
    if method == "POST" && path == "/api/settings/update" {
      Self.post(.xiaodouAction, ["action": "settings_update", "body": body])
      return Self.json(ok: true, message: "已收到设置指令")
    }

    return Self.json(ok: false, code: 404, message: "未知接口")
  }

  // MARK: - 通知分发

  private static func post(_ name: Notification.Name, _ userInfo: [AnyHashable: Any]) {
    DispatchQueue.main.async {
      NotificationCenter.default.post(name: name, object: nil, userInfo: userInfo)
    }
  }

  // MARK: - JSON 构造（用 JSONSerialization，避免手写转义出错）

  private static func statusJSON() -> String {
    let info: [String: Any] = [
      "ok": true, "code": 0, "message": "ok",
      "data": [
        "app": "Tao work", "version": "3.0.0", "device": "ios",
        "nickname": Store.shared.string("nickname") ?? "",
        "server": "local", "port": Int(shared.port),
        "endpoints": endpoints,
        "engine": "swiftui",
      ] as [String: Any],
    ]
    return stringify(info)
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

  /// 取 HTTP 请求体（第一个空行之后的内容）。
  private static func body(of raw: String) -> String {
    guard let range = raw.range(of: "\r\n\r\n") else { return "" }
    return String(raw[range.upperBound...])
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
