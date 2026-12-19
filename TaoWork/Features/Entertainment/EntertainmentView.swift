import SwiftUI

/// 娱乐页（宿主壳占位）。最后阶段迁入：订阅源、maccms 解析、点播/直播、搜索详情播放。
/// 这里放一个系统播放器验证入口，确认 AVPlayerViewController 在宿主壳里可用。
struct EntertainmentView: View {
  @EnvironmentObject var theme: AppTheme
  @State private var showPlayer = false

  // 用一个公开的 HLS 测试源验证系统播放器，仅宿主壳阶段使用。
  private let demoURL = URL(string: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8")!

  var body: some View {
    NavigationView {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          Text("娱乐")
            .font(.largeTitle.bold())
            .foregroundStyle(theme.primaryText)

          Text("点播 · 直播 · 聚合搜索")
            .font(.subheadline)
            .foregroundStyle(theme.secondaryText)

          Button {
            showPlayer = true
          } label: {
            HStack {
              Image(systemName: "play.circle.fill")
              Text("测试系统播放器")
            }
            .frame(maxWidth: .infinity)
            .padding(16)
            .foregroundStyle(.white)
            .background(theme.accent)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
          }
          .buttonStyle(.plain)

          placeholderCard(title: "点播", note: "最后阶段迁入：封面 / 分类 / 标签 / 筛选")
          placeholderCard(title: "直播", note: "最后阶段迁入：频道分组 / 聚合搜索")
        }
        .padding(20)
      }
      .background(theme.canvas.ignoresSafeArea())
      .navigationTitle("娱乐")
      .navigationBarTitleDisplayMode(.inline)
      .sheet(isPresented: $showPlayer) {
        SystemPlayer(url: demoURL, title: "系统播放器验证", onClose: nil)
          .ignoresSafeArea()
      }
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
