import SwiftUI

/// 我的页（宿主壳占位）。第二阶段迁入：小豆配置 / 订阅源 / 清缓存 / 清空数据 / 备份恢复。
struct ProfileView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject var server = XiaoDouServer.shared
  @State private var showSettings = false

  var body: some View {
    NavigationView {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          Text("我的")
            .font(.largeTitle.bold())
            .foregroundStyle(theme.primaryText)

          NavigationLink {
            SettingsView()
          } label: {
            HStack {
              Image(systemName: "gearshape").foregroundStyle(theme.secondaryText)
              Text("设置").foregroundStyle(theme.primaryText)
              Spacer()
              Image(systemName: "chevron.right").foregroundStyle(theme.secondaryText)
            }
            .padding(16)
            .background(theme.panel)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
          }
          .buttonStyle(.plain)

          HStack(spacing: 8) {
            Circle()
              .fill(server.running ? Color.green : Color.orange)
              .frame(width: 8, height: 8)
            Text(server.running ? "小豆控制已启动 · 端口 \(server.port)" : "小豆控制未启动")
              .font(.caption)
              .foregroundStyle(theme.secondaryText)
          }
          .padding(.top, 4)

          placeholderCard(title: "订阅源", note: "第二阶段迁入")
          placeholderCard(title: "小豆配置", note: "第二阶段迁入")
        }
        .padding(20)
      }
      .background(theme.canvas.ignoresSafeArea())
      .navigationTitle("我的")
      .navigationBarTitleDisplayMode(.inline)
    }
  }

  private func placeholderCard(title: String, note: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.headline).foregroundStyle(theme.primaryText)
      Text(note).font(.caption).foregroundStyle(theme.secondaryText)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(18)
    .background(theme.panel)
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
  }
}

/// 设置页：证明二级页面有返回按钮、实色背景、独立滚动，不与底层页面穿透。
struct SettingsView: View {
  @EnvironmentObject var theme: AppTheme

  var body: some View {
    List {
      Section("小豆") {
        Label("外部控制", systemImage: "antenna.radiowaves.left.and.right")
        Label("中继配置", systemImage: "cloud")
      }
      Section("数据") {
        Label("清除缓存", systemImage: "trash")
        Label("一键清空数据", systemImage: "trash.fill")
      }
    }
    .navigationTitle("设置")
    .navigationBarTitleDisplayMode(.inline)
    .background(theme.canvas)
  }
}
