import SwiftUI
import UIKit
import Foundation

/// 小豆连接设置：展示本地控制服务状态、端口、鉴权 Token 与局域网地址，
/// 方便外部控制端（小豆）在同一 Wi-Fi 下连接。协议见 XiaoDouServer。
struct XiaoDouSettingsView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var server = XiaoDouServer.shared
  @ObservedObject private var relay = RelayClient.shared
  @State private var copied = ""

  private let token = ProcessInfo.processInfo.environment["TW_RELAY_TOKEN"] ?? "taowork-local"

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 16) {
        statusSection
        relaySection
        connectionSection
        apiSection
      }
      .padding(.bottom, 32)
    }
    .background(theme.canvas.ignoresSafeArea())
    .navigationTitle("小豆连接")
    .navigationBarTitleDisplayMode(.inline)
    .hidesFloatingChrome()
  }

  private var statusSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(spacing: 8) {
        Circle()
          .fill(server.running ? Color.green : Color.orange)
          .frame(width: 10, height: 10)
        Text(server.running ? "服务运行中" : "服务未启动")
          .font(.system(size: DesignToken.Typography.body, weight: .semibold))
          .foregroundStyle(theme.primaryText)
      }
      Text("本地 HTTP 服务随 App 启动，仅在局域网内可达，使用 Bearer Token 鉴权。")
        .font(.system(size: DesignToken.Typography.footnote))
        .foregroundStyle(theme.secondaryText)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.02)
  }

  private var relaySection: some View {
    VStack(alignment: .leading, spacing: 10) {
      sectionTitle("跨网中继")
      HStack(spacing: 8) {
        Circle()
          .fill(relay.state == .online ? Color.green
                : (relay.state == .offline ? Color.orange : Color.secondary))
          .frame(width: 10, height: 10)
        Text("状态：\(relay.state.label)")
          .font(.system(size: DesignToken.Typography.body, weight: .semibold))
          .foregroundStyle(theme.primaryText)
      }
      infoRow(title: "中继地址", value: "https://taowork-control-relay.app.workbuddy.host", masked: true)
      infoRow(title: "分享码", value: relay.shareCode, masked: true)
      infoRow(title: "最近动作", value: relay.lastAction.isEmpty ? "暂无" : relay.lastAction, masked: true)
      infoRow(title: "已处理指令", value: "\(relay.commandsHandled)", masked: true)
      if !relay.lastError.isEmpty {
        Text(relay.lastError)
          .font(.system(size: DesignToken.Typography.caption))
          .foregroundStyle(theme.secondaryText)
      }
      Button {
        relay.reconnect()
      } label: {
        Text("立即重连")
          .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
          .foregroundStyle(theme.accent)
      }
      .buttonStyle(.plain)
      Text("跨网控制需 App 保持前台；退到后台会暂停长轮询。")
        .font(.system(size: DesignToken.Typography.caption))
        .foregroundStyle(theme.tertiaryText)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.04)
  }

  private var connectionSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      sectionTitle("连接信息")
      infoRow(title: "端口", value: "\(server.port)")
      infoRow(title: "局域网地址", value: "http://\(localIP):\(server.port)")
      infoRow(title: "Token", value: token, masked: true)
      Button {
        copy("Bearer \(token)", tag: "token")
      } label: {
        HStack(spacing: 6) {
          Image(systemName: copied == "token" ? "checkmark.circle.fill" : "doc.on.doc.fill")
          Text(copied == "token" ? "已复制鉴权头" : "复制鉴权头 (Bearer Token)")
        }
        .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
        .foregroundStyle(theme.accent)
      }
      .buttonStyle(.plain)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.06)
  }

  private var apiSection: some View {
    VStack(alignment: .leading, spacing: 10) {
      sectionTitle("常用接口（完整清单见 /api/status）")
      apiRow("GET", "/api/status", "探活 + 接口清单")
      apiRow("POST", "/api/navigate", "页面导航")
      apiRow("GET", "/api/report/schema", "报数字段清单")
      apiRow("POST", "/api/report/fill", "填入报数")
      apiRow("POST", "/api/report/copy", "复制报数摘要")
      apiRow("GET", "/api/shift/list", "班次列表")
      apiRow("GET", "/api/shift/summary", "工时汇总")
      apiRow("POST", "/api/cache/clear", "仅清缓存")
      apiRow("POST", "/api/data/clear", "清空全部数据")
      Text("请求头需带 Authorization: Bearer \(token)")
        .font(.system(size: DesignToken.Typography.caption))
        .foregroundStyle(theme.tertiaryText)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.10)
  }

  private func sectionTitle(_ title: String) -> some View {
    Text(title)
      .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
      .foregroundStyle(theme.primaryText)
  }

  private func infoRow(title: String, value: String, masked: Bool = false) -> some View {
    HStack {
      Text(title)
        .font(.system(size: DesignToken.Typography.footnote))
        .foregroundStyle(theme.secondaryText)
      Spacer()
      Text(masked ? String(value.prefix(4)) + "••••" : value)
        .font(.system(size: DesignToken.Typography.footnote, weight: .medium))
        .foregroundStyle(theme.primaryText)
        .lineLimit(1)
    }
  }

  private func apiRow(_ method: String, _ path: String, _ note: String) -> some View {
    HStack(spacing: 8) {
      Text(method)
        .font(.system(size: DesignToken.Typography.caption, weight: .bold))
        .foregroundStyle(.white)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(theme.accent)
        .cornerRadius(DesignToken.Radius.badge)
      Text(path)
        .font(.system(size: DesignToken.Typography.footnote, weight: .medium))
        .foregroundStyle(theme.primaryText)
      Spacer()
      Text(note)
        .font(.system(size: DesignToken.Typography.caption))
        .foregroundStyle(theme.tertiaryText)
    }
  }

  private func copy(_ text: String, tag: String) {
    UIPasteboard.general.string = text
    copied = tag
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = "" }
  }

  /// 取本机局域网 IP（en0 的 IPv4）。
  private var localIP: String {
    let fallback = "192.168.x.x"
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0 else { return fallback }
    defer { freeifaddrs(ifaddr) }
    var cursor = ifaddr
    while let p = cursor {
      let flags = Int32(p.pointee.ifa_flags)
      if (flags & IFF_UP) == IFF_UP,
         let sa = p.pointee.ifa_addr,
         sa.pointee.sa_family == UInt8(AF_INET),
         let ifaName = p.pointee.ifa_name,
         String(cString: ifaName) == "en0" {
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        getnameinfo(sa, socklen_t(sa.pointee.sa_len),
                    &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
        return String(cString: host)
      }
      cursor = p.pointee.ifa_next
    }
    return fallback
  }
}
