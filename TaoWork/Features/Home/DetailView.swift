import SwiftUI

/// 影片详情：Kumone 二级页同构（大标题 + 横向 chips + 网格）。
/// 交互对齐 cattv / maccms：进详情 → 选线路 → 选集 → 系统播放器全屏播放。
struct DetailView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var tv = TVRepository.shared

  let item: VodItem

  @State private var detail: VodDetail?
  @State private var isLoading = true
  @State private var selectedLine = 0
  @State private var playURL: PlayableURL?

  private let columns = [
    GridItem(.flexible(), spacing: 12),
    GridItem(.flexible(), spacing: 12),
  ]

  private var currentLine: VodPlayLine? {
    guard let detail = detail, !detail.lines.isEmpty else { return nil }
    return detail.lines[min(selectedLine, detail.lines.count - 1)]
  }

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        hero
        if isLoading {
          loadingView
        } else if let detail = detail, !detail.lines.isEmpty {
          lineChips(detail)
          episodeGrid
        } else {
          emptyView
        }
      }
      .padding(.bottom, 32)
    }
    .background(theme.canvas.ignoresSafeArea())
    .navigationTitle("详情")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear(perform: load)
    .hidesFloatingChrome()
    .fullScreenCover(item: $playURL) { target in
      SystemPlayer(
        url: target.url,
        title: target.url.lastPathComponent,
        onClose: nil,
        autoLandscape: true,
        enablePiP: Store.shared.bool("player.pip", default: true)
      )
      .ignoresSafeArea()
    }
  }

  private func load() {
    guard detail == nil else { return }
    isLoading = true
    tv.detail(for: item.id) { result in
      self.detail = result
      self.isLoading = false
    }
  }

  // MARK: - 封面 + 元信息

  private var hero: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top, spacing: 14) {
        CoverImage(urlString: item.pic, cornerRadius: DesignToken.Radius.large)
          .frame(width: 108, height: 148)

        VStack(alignment: .leading, spacing: 8) {
          Text(item.name)
            .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
            .foregroundStyle(theme.primaryText)
            .lineLimit(2)
          if !item.remarks.isEmpty {
            Text(item.remarks)
              .font(.system(size: DesignToken.Typography.footnote))
              .foregroundStyle(theme.secondaryText)
          }
          if !item.category.isEmpty {
            Text(item.category)
              .font(.system(size: DesignToken.Typography.caption))
              .foregroundStyle(theme.tertiaryText)
          }
          Spacer(minLength: 0)
        }
      }

      if let content = detail?.content, !content.isEmpty {
        Text(content)
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.secondaryText)
          .lineLimit(3)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 12)
    .padding(.bottom, 18)
  }

  // MARK: - 线路 chips（maccms vod_play_from）

  private func lineChips(_ detail: VodDetail) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ForEach(detail.lines, id: \.id) { line in
          let index = detail.lines.firstIndex(of: line) ?? 0
          Button {
            withAnimation(.easeInOut(duration: DesignToken.Motion.quick)) {
              selectedLine = index
            }
          } label: {
            Text(line.name)
              .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
              .foregroundStyle(index == selectedLine ? Color.white : theme.secondaryText)
              .padding(.horizontal, 14)
              .frame(height: 32)
              .background(Capsule().fill(index == selectedLine ? theme.accent : theme.secondaryFill))
          }
          .buttonStyle(.plain)
          .accessibilityLabel(line.name)
        }
      }
      .padding(.horizontal, DesignToken.Layout.contentInset)
    }
    .padding(.bottom, 16)
  }

  // MARK: - 剧集网格

  private var episodeGrid: some View {
    LazyVGrid(columns: columns, spacing: 10) {
      if let line = currentLine {
        ForEach(line.episodes, id: \.id) { episode in
          Button {
            guard let url = URL(string: episode.url) else { return }
            playURL = PlayableURL(url: url)
          } label: {
            HStack(spacing: 8) {
              Image(systemName: "play.circle")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(theme.accent)
              Text(episode.name)
                .font(.system(size: DesignToken.Typography.footnote))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
              Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: DesignToken.Layout.minTouchTarget)
            .background(theme.panel)
            .cornerRadius(DesignToken.Radius.small)
          }
          .buttonStyle(.plain)
        }
      }
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
  }

  // MARK: - 状态

  private var loadingView: some View {
    VStack(spacing: 12) {
      ProgressView().tint(theme.secondaryText)
      Text("正在寻找片源")
        .font(.system(size: DesignToken.Typography.footnote))
        .foregroundStyle(theme.secondaryText)
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 60)
  }

  private var emptyView: some View {
    VStack(spacing: 12) {
      Image(systemName: "film")
        .font(.system(size: 32, weight: .regular))
        .foregroundStyle(theme.tertiaryText)
      Text("暂时没有找到可播放的线路")
        .font(.system(size: DesignToken.Typography.footnote))
        .foregroundStyle(theme.secondaryText)
      Button {
        detail = nil
        load()
      } label: {
        Text("重新寻找")
          .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
          .foregroundStyle(.white)
          .padding(.horizontal, 20)
          .padding(.vertical, 8)
          .background(Capsule().fill(theme.accent))
      }
      .buttonStyle(.plain)
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 60)
  }
}
