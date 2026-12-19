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
  @State private var showError = false
  @State private var playError = ""
  /// 播放器 HUD 用：同集多线路候选 + 当前线路全部选集。
  @State private var playerLines: [PlayerChoice] = []
  @State private var playerEpisodes: [PlayerChoice] = []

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
        hero.appearIn(delay: 0.02)
        if isLoading {
          loadingView
        } else if let detail = detail, !detail.lines.isEmpty {
          lineChips(detail).appearIn(delay: 0.06)
          episodeGrid.appearIn(delay: 0.10)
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
      .alert("无法播放", isPresented: $showError) {
        Button("知道了", role: .cancel) {}
      } message: {
        Text(playError)
      }
    .fullScreenCover(item: $playURL) { target in
      EnhancedPlayerView(
        url: target.url,
        title: item.name,
        lines: playerLines,
        episodes: playerEpisodes,
        onSwitch: { choice in reopen(with: choice) },
        onClose: { playURL = nil },
        onProgress: { position, duration in
          // 轻量记录：下次可从同一位置继续（不额外占用持久化结构）。
          Store.shared.setDouble(position, "playback.\(item.id).position")
          if duration > 0 { Store.shared.setDouble(duration, "playback.\(item.id).duration") }
        }
      )
      .ignoresSafeArea()
    }
  }

  /// 点击某一集：多线路候选 → 格式过滤 → 探测最快线路 → 进入播放器。
  /// 对齐 V2：切换线路/自动选路的体验，避免卡在慢线路缓冲。
  private func play(episode: VodEpisode) {
    guard PlaybackSupport.supports(episode.url) else {
      // 不支持的格式明确提示，不让用户误以为"缓冲慢"（V2 PlaybackSupport.reason）。
      playError = PlaybackSupport.reason(episode.url)
      showError = true
      return
    }
    WatchHistory.shared.record(item)

    // 收集所有线路里「同一集名」的地址作为候选（V2 alternates 语义）。
    var candidates: [String] = [episode.url]
    if let detail = detail {
      for line in detail.lines {
        for alt in line.episodes where alt.name == episode.name && alt.url != episode.url {
          if PlaybackSupport.supports(alt.url), !candidates.contains(alt.url) {
            candidates.append(alt.url)
          }
        }
      }
    }
    let urls = candidates.compactMap { URL(string: $0) }
    guard !urls.isEmpty else { return }

    // 线路名映射：HUD 里显示真实线路名，而不是「线路 1 / 2」这种占位。
    var lineNameByURL: [String: String] = [:]
    if let detail = detail {
      for line in detail.lines {
        for alt in line.episodes where alt.name == episode.name {
          lineNameByURL[alt.url] = line.name
        }
      }
    }
    playerLines = urls.enumerated().map { offset, u in
      PlayerChoice(
        id: "\(offset)-\(u.absoluteString)",
        name: lineNameByURL[u.absoluteString] ?? "线路 \(offset + 1)",
        url: u
      )
    }
    playerEpisodes = (currentLine?.episodes ?? []).compactMap { ep in
      guard let u = URL(string: ep.url), PlaybackSupport.supports(ep.url) else { return nil }
      return PlayerChoice(id: "\(ep.id)-\(ep.url)", name: ep.name, url: u)
    }

    // 单线路直接播；多线路并发探测选最快。
    if urls.count == 1 {
      playURL = PlayableURL(url: urls[0])
    } else {
      NetworkClient.shared.probeFastest(urls) { best in
        DispatchQueue.main.async {
          // DetailView 是 struct，不能 weak 捕获；@State 的写入是安全的。
          self.playURL = PlayableURL(url: best ?? urls[0])
        }
      }
    }
  }

  /// HUD 切换线路/选集：先移除 cover 再重建，确保 AVPlayer 用新 URL 重新创建。
  private func reopen(with choice: PlayerChoice) {
    playURL = nil
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
      playURL = PlayableURL(url: choice.url)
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
            play(episode: episode)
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
