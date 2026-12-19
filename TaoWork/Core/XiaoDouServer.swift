import Foundation
import Network

/// 小豆本地 HTTP 控制服务（v3 骨架）。
/// 协议与 v2 完全一致：Bearer Token 鉴权、/api/status 与 /api/navigate 等路由。
/// 宿主壳阶段先实现探活与导航；具体业务动作在对应页面迁入后逐步挂接。
final class XiaoDouServer: ObservableObject {
  static let shared = XiaoDouServer()

  @Published private(set) var running = false
  @Published private(set) var port: UInt16 = 8899

  private var listener: NWListener?
  private let token: String

  init() {
    // 与 v2 一致的默认 token；正式环境可由构建注入覆盖。
    self.token = ProcessInfo.processInfo.environment["TW_RELAY_TOKEN"] ?? "taowork-local"
  }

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

  private func handle(_ connection: NWConnection) {
    connection.start(queue: DispatchQueue.global(qos: .userInitiated))
    connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
      guard let self = self, let data = data, let raw = String(data: data, encoding: .utf8) else {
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
    let path = parts.count > 1 ? String(parts[1]) : "/"

    // Bearer 鉴权
    let authorized = raw.lowercased().contains("authorization: bearer \(token.lowercased())")
    guard authorized else {
      return "{\"ok\":false,\"message\":\"未授权\"}"
    }

    if method == "GET" && path == "/api/status" {
      return "{\"ok\":true,\"app\":\"taowork\",\"version\":\"3.0.0\",\"engine\":\"swiftui\"}"
    }

    if method == "POST" && path == "/api/navigate" {
      // 页面迁入后由 ContentView 监听导航意图；这里先回执成功。
      NotificationCenter.default.post(name: .xiaodouNavigate, object: nil, userInfo: ["path": path])
      return "{\"ok\":true,\"message\":\"已收到导航指令\"}"
    }

    return "{\"ok\":false,\"message\":\"未知接口\"}"
  }
}

extension Notification.Name {
  static let xiaodouNavigate = Notification.Name("xiaodou.navigate")
}
