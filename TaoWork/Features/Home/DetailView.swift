import SwiftUI

/// 影片详情：MarcoMovie 风格全屏海报详情页。
/// 顶部悬浮返回 + 片源胶囊 + 下载/收藏；全屏海报背景 + 渐变遮罩；
/// 大播放按钮 + 已观看进度；线路切换 + 选集（正序/倒序 + 全部剧集）。
/// 播放逻辑对齐 v2：选集 → 同集多线路并发探测 → 系统播放器全屏。
struct DetailView: View {
  @EnvironmentObject var theme: AppTheme
  @Environment(\.presentationMode) var presentationMode
  @ObservedObject private var tv = TVRepository.shared
  /// 系统播放器模式下的进度通道（原生控件由 AVPlayerViewController 独占）。
  @StateObject private var systemController = PlayerController()

  let item: VodItem
  /// 小豆「播放 / 找集」指令直达指定集数；nil 表示不自动播放。
  var autoPlayEpisode: String? = nil
  /// 方案 C：豆瓣发现页点进来的封面透传。首屏用它，避免封面突变；
  /// 片源详情接口返回更大封面时仍允许覆盖（同一部片的更清晰版本）。
  var coverOverride: String? = nil

  @State private var detail: VodDetail?
  /// 详情页接口往往返回比列表页更大 size 的封面，优先用它做全屏背景。
  @State private var heroPic: String = ""
  @State private var isLoading = true
  /// 全源聚合线路：主站先到先显示，其余站点渐进追加，每条带源名。
  @State private var aggregatedLines: [VodPlayLine] = []
  @State private var isAggregating = true
  @State private var selectedLineID: String = ""
  @State private var didStartLoad = false
  @State private var didAutoPlay = false
  @State private var playURL: PlayableURL?
  @State private var showError = false
  @State private var playError = ""
  @State private var playerLines: [PlayerChoice] = []
  @State private var playerEpisodes: [PlayerChoice] = []
  @State private var episodesAscending = true
  @State private var favorite = false
  @State private var showAllEpisodes = false
  /// 当前正在播放的集名（C4）：进度按集存储，兼容旧 key。
  @State private var currentEpisodeName = ""
  /// 播放器控制层由本页状态驱动：切换内置/系统时只换 fullScreenCover 内的分支，
  /// 不 dismiss 整张播放器，避免「切回去要重进详情 / 退出后回不来」。
  @State private var activePlayerMode: PlayerMode = PlayerMode.current

  private func isFavorite(_ id: String) -> Bool {
    let set = Set(Store.shared.string("tv.favorites")?.split(separator: ",").map(String.init) ?? [])
    return set.contains(id)
  }

  private var currentLine: VodPlayLine? {
    aggregatedLines.first { $0.id == selectedLineID } ?? aggregatedLines.first
  }

  /// 线路按「失败记忆」降权：同集曾播放失败的线路排到后面（不硬删，源会恢复）。
  /// 排序键只按该线路首集 URL 的失败权重，避免每行都查全表；失败权重相同则保持原顺序。
  private var orderedLines: [VodPlayLine] {
    aggregatedLines.enumerated().sorted { a, b in
      let wa = a.element.episodes.first.map { PlaybackFailureStore.shared.weight($0.url) } ?? 0
      let wb = b.element.episodes.first.map { PlaybackFailureStore.shared.weight($0.url) } ?? 0
      if wa != wb { return wa < wb }
      return a.offset < b.offset
    }.map { $0.element }
  }

  private func lineLabel(_ line: VodPlayLine) -> String {
    line.sourceName.isEmpty ? line.name : "\(line.sourceName) · \(line.name)"
  }

  private var orderedEpisodes: [VodEpisode] {
    guard let episodes = currentLine?.episodes else { return [] }
    return episodesAscending ? episodes : episodes.reversed()
  }

  /// 最近观看集：新用户读 lastEpisode，旧用户回退旧 key（C4，不归零）。
  private var lastEpisodeName: String { Store.shared.string("playback.\(item.id).lastEpisode") ?? "" }

  private var progressPosition: Double {
    let ep = lastEpisodeName
    if !ep.isEmpty {
      let key = "playback.\(item.id).\(ep).position"
      if let v = Store.shared.double(key) { return v }
    }
    return Store.shared.double("playback.\(item.id).position") ?? 0
  }
  private var progressDuration: Double {
    let ep = lastEpisodeName
    if !ep.isEmpty {
      let key = "playback.\(item.id).\(ep).duration"
      if let v = Store.shared.double(key) { return v }
    }
    return Store.shared.double("playback.\(item.id).duration") ?? 0
  }
  private var watchedText: String? {
    guard progressPosition > 0, progressDuration > 0 else { return nil }
    let pct = Int(progressPosition / progressDuration * 100)
    let ep = lastEpisodeName.isEmpty ? "" : " · \(lastEpisodeName)"
    return "已观看\(ep) \(WorkMath.timeText(Int(progressPosition) / 60)) · \(pct)%"
  }

  var body: some View {
    ZStack(alignment: .top) {
      theme.canvas.ignoresSafeArea()

      // 可滚动内容
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          heroBackdrop
          infoBlock
          if !aggregatedLines.isEmpty {
            lineChips()
            episodeSection()
          } else if isLoading || isAggregating {
            loadingView
          } else {
            emptyView
          }
        }
      }
      .ignoresSafeArea(edges: .top)

      // 顶部悬浮操作栏
      topBar
    }
    .navigationBarHidden(true)
    // 二级页必须隐藏悬浮 chrome，否则 mini player + Dock 会浮在剧集列表上造成遮挡。
    .hidesFloatingChrome()
    .onAppear {
      favorite = isFavorite(item.id)
      activePlayerMode = PlayerMode.current
      // 方案 C：从豆瓣发现页点进来时先把来源封面设为首屏，
      // 保证「列表看到的海报」与「点进去的海报」是同一张，不突变。
      if let cover = coverOverride, !cover.isEmpty { heroPic = cover }
      load()
    }
    .alert("无法播放", isPresented: $showError) {
      Button("知道了", role: .cancel) {}
    } message: { Text(playError) }
    .fullScreenCover(item: $playURL) { target in
      Group {
        if activePlayerMode == .system {
          // 系统原生控制层：只叠加「关闭 / 切回内置」两个悬浮操作，不重造播放 HUD。
          SystemPlayer(
            url: target.url,
            title: item.name,
            onClose: { playURL = nil },
            autoLandscape: true,
            enablePiP: Store.shared.bool("player.pip", default: true),
            controller: systemController,
            onProgress: { position, duration in recordProgress(position, duration) },
            onFailure: { PlaybackFailureStore.shared.record(url: target.url.absoluteString) },
            onPlaying: { PlaybackFailureStore.shared.clear(url: target.url.absoluteString) },
            showsNativeControls: true,
            sourceID: target.id.uuidString
          )
          // 系统播放器原生控件不一定给出可靠的关闭入口（全屏 cover 下尤其）。
          // 补两个明确的悬浮操作：关闭返回详情、切回内置影院。
          .overlay(alignment: .top) {
            HStack(spacing: 10) {
              Button { playURL = nil } label: {
                Image(systemName: "xmark")
                  .font(.system(size: 16, weight: .semibold))
                  .foregroundStyle(.white)
                  .frame(width: 38, height: 38)
                  .background(.black.opacity(0.42), in: Circle())
              }
              .accessibilityLabel("关闭播放器")
              Spacer()
              Button {
                PlayerMode.current = .cinema
                activePlayerMode = .cinema
              } label: {
                Text("内置")
                  .font(.system(size: 13, weight: .semibold))
                  .foregroundStyle(.white)
                  .padding(.horizontal, 14)
                  .frame(height: 36)
                  .background(.black.opacity(0.42), in: Capsule())
              }
              .accessibilityLabel("切回内置播放器")
            }
            .padding(.horizontal, 16)
            .padding(.top, max(10, ScreenMetrics.topSafeInset))
          }
        } else {
          // 内置影院：自绘 HUD 是唯一控制层。
          EnhancedPlayerView(
            url: target.url,
            sourceID: target.id.uuidString,
            title: item.name,
            lines: playerLines,
            episodes: playerEpisodes,
            onSwitch: { reopen(with: $0) },
            onClose: { playURL = nil },
            onProgress: { position, duration in recordProgress(position, duration) },
            onFailure: { PlaybackFailureStore.shared.record(url: target.url.absoluteString) },
            onPlaying: { PlaybackFailureStore.shared.clear(url: target.url.absoluteString) }
          )
        }
      }
      .ignoresSafeArea()
    }
  }

  private func recordProgress(_ position: Double, _ duration: Double) {
    // 按集存储 + 维护 lastEpisode（C4）；同时写旧 key 兼容老版本与 TVHomeView 回退。
    Store.shared.setDouble(position, "playback.\(item.id).position")
    if duration > 0 { Store.shared.setDouble(duration, "playback.\(item.id).duration") }
    let ep = currentEpisodeName
    guard !ep.isEmpty else { return }
    Store.shared.setString(ep, "playback.\(item.id).lastEpisode")
    Store.shared.setDouble(position, "playback.\(item.id).\(ep).position")
    if duration > 0 { Store.shared.setDouble(duration, "playback.\(item.id).\(ep).duration") }
  }

  // MARK: - 顶部悬浮栏
  private var topBar: some View {
    HStack(spacing: 12) {
      Button { presentationMode.wrappedValue.dismiss() } label: {
        Image(systemName: "chevron.left")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 36, height: 36)
          .background(.ultraThinMaterial, in: Circle())
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .accessibilityLabel("返回上一级")
      Spacer()
      // 片源胶囊（显示当前站点名）
      HStack(spacing: 5) {
        Image(systemName: "tv.and.hifispeaker.fill").font(.system(size: 13))
        Text(tv.sourceName.isEmpty ? "片源" : tv.sourceName)
          .font(.system(size: 13, weight: .semibold))
          .lineLimit(1)
      }
      .foregroundStyle(.white)
      .padding(.horizontal, 14).frame(height: 36)
      .background(.ultraThinMaterial, in: Capsule())
      Spacer()
      playerModeMenu
      Button { favorite.toggle(); toggleFavorite() } label: {
        Image(systemName: favorite ? "heart.fill" : "heart")
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(favorite ? .red : .white)
          .frame(width: 40, height: 40)
          .background(.ultraThinMaterial, in: Circle())
      }
    }
    .padding(.horizontal, 16)
    .padding(.top, max(8, ScreenMetrics.topSafeInset))
    .padding(.bottom, 8)
  }

  /// 播放器切换入口：进入播放前也能明确选择内置影院 / 系统播放器。
  private var playerModeMenu: some View {
    Menu {
      ForEach(PlayerMode.allCases) { mode in
        Button {
          PlayerMode.current = mode
          activePlayerMode = mode
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              Text(mode.title)
              Text(mode.note).font(AppFont.micro()).foregroundStyle(.secondary)
            }
            if mode == PlayerMode.current { Spacer(); Image(systemName: "checkmark") }
          }
        }
      }
    } label: {
      Image(systemName: "rectangle.on.rectangle")
        .font(.system(size: 17, weight: .semibold))
        .foregroundStyle(.white)
        .frame(width: 40, height: 40)
        .background(.ultraThinMaterial, in: Circle())
    }
    .accessibilityLabel("切换播放器")
  }

  // MARK: - 全屏海报背景（hero）
  /// 对齐 MarcoMovie `VideoDetailViewController`：海报从 y=0 铺满，高度 = 屏高 ×0.77；
  /// 底部用 smoothstep 渐隐（跨度约 280pt）融入内容底色，零分割线、不与信息重叠。
  private var heroBackdrop: some View {
    ZStack(alignment: .bottom) {
      CoverImage(urlString: heroPic.isEmpty ? item.pic : heroPic,
                 cornerRadius: 0, placeholderSymbol: "film",
                 maxPixel: 1200, priority: .hero)
        .frame(width: UIScreen.main.bounds.width, height: heroHeight)
        .clipped()

      // 顶部压暗，保证浮动操作栏文字可读
      LinearGradient(
        colors: [Color.black.opacity(0.45), Color.black.opacity(0)],
        startPoint: .top, endPoint: .center
      )
      .frame(height: heroHeight * 0.35)
      .frame(maxHeight: .infinity, alignment: .top)
      .allowsHitTesting(false)

      // 底部渐隐：海报 → 内容底色
      LinearGradient(
        stops: [
          .init(color: theme.canvas.opacity(0), location: 0.0),
          .init(color: theme.canvas.opacity(0.3), location: 0.4),
          .init(color: theme.canvas.opacity(0.9), location: 0.8),
          .init(color: theme.canvas, location: 1.0),
        ],
        startPoint: .top, endPoint: .bottom
      )
      .frame(height: 280)
      .frame(maxHeight: .infinity, alignment: .bottom)
      .allowsHitTesting(false)
    }
    .frame(width: UIScreen.main.bounds.width, height: heroHeight)
    .clipped()
  }

  /// 用短边而非屏幕高度：横屏播放器退出后 UIScreen.bounds.height 会短暂是旧值，
  /// 按高度算会让海报突然变矮（用户反馈「退出后比例错误」）。短边在横竖屏下一致。
  private var heroHeight: CGFloat {
    let b = UIScreen.main.bounds
    return round(min(b.width, b.height) * 1.66)
  }

  // MARK: - 标题信息块（叠在海报下方）
  private var infoBlock: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(item.name)
        .font(.system(size: 26, weight: .bold))
        .foregroundStyle(theme.primaryText)
        .lineLimit(2)
      HStack(spacing: 10) {
        if !item.year.isEmpty { Text(item.year).font(.system(size: 13)).foregroundStyle(theme.secondaryText) }
        if !item.area.isEmpty { Text(item.area).font(.system(size: 13)).foregroundStyle(theme.secondaryText) }
        if !item.category.isEmpty {
          Text(item.category).font(.system(size: 12, weight: .semibold))
            .foregroundStyle(theme.accent)
            .padding(.horizontal, 9).padding(.vertical, 3)
            .background(theme.accent.opacity(0.14), in: Capsule())
        }
      }
      if let content = detail?.content, !content.isEmpty {
        Text(content)
          .font(.system(size: 13))
          .foregroundStyle(theme.secondaryText)
          .lineLimit(3)
          .lineSpacing(3)
      } else if !item.remarks.isEmpty {
        Text(item.remarks).font(.system(size: 13)).foregroundStyle(theme.secondaryText).lineLimit(2)
      }

      // 大播放按钮
      Button {
        if let first = currentLine?.episodes.first { play(episode: first) }
      } label: {
        HStack(spacing: 8) {
          Image(systemName: "play.fill").font(.system(size: 15, weight: .bold))
          Text(firstPlayLabel)
            .font(.system(size: 14, weight: .semibold))
            .lineLimit(1)
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, minHeight: 46)
        .background(Color.white, in: Capsule())
      }
      .buttonStyle(.plain)
      .disabled(currentLine?.episodes.isEmpty ?? true)

      if let watched = watchedText {
        HStack(spacing: 6) {
          Image(systemName: "clock.arrow.circlepath").font(.system(size: 12))
          Text(watched).font(.system(size: 12))
        }
        .foregroundStyle(theme.tertiaryText)
      }
    }
    .padding(.horizontal, 20)
    // 信息块从海报渐隐区下方自然开始，不再用负偏移压进海报造成重叠。
    .padding(.top, 8)
  }

  private var firstPlayLabel: String {
    let name = currentLine?.episodes.first?.name ?? "第1集"
    return "播放 · \(item.name) · \(name)"
  }

  // MARK: - 线路 chips（全源聚合，标注源名）
  private func lineChips() -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 8) {
        Text("线路").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.secondaryText)
        if isAggregating {
          ProgressView().scaleEffect(0.65)
          Text("正在聚合更多源…").font(.system(size: 12)).foregroundStyle(theme.tertiaryText)
        } else {
          Text("线路 (\(aggregatedLines.count))").font(.system(size: 12)).foregroundStyle(theme.tertiaryText)
        }
      }
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(orderedLines, id: \.id) { line in
            let active = line.id == selectedLineID
            let failing = line.episodes.first.map { PlaybackFailureStore.shared.isFailing($0.url) } ?? false
            Button {
              withAnimation(.easeInOut(duration: 0.2)) {
                selectedLineID = line.id
                episodesAscending = true
                showAllEpisodes = false
              }
            } label: {
              HStack(spacing: 5) {
                Text(lineLabel(line))
                  .font(.system(size: 13, weight: .semibold))
                  .lineLimit(1)
                if failing {
                  Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 11))
                    .accessibilityLabel("曾播放失败")
                }
              }
              .foregroundStyle(active ? .white : (failing ? theme.tertiaryText : theme.secondaryText))
              .padding(.horizontal, 14).frame(height: 32)
              .background(Capsule().fill(active ? theme.accent : theme.secondaryFill))
            }
            .buttonStyle(.plain)
          }
        }
      }
    }
    .padding(.horizontal, 20)
    .padding(.top, 18)
  }

  // MARK: - 选集区
  private func episodeSection() -> some View {
    let episodes = orderedEpisodes
    let total = episodes.count
    let shown = showAllEpisodes ? episodes : Array(episodes.prefix(60))
    return VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 10) {
        // H3：标题改「选集 + 数量」纯文本，去掉按钮样暗示与无效 chevron。
        Text("选集 · \(total)").font(.system(size: 16, weight: .bold)).foregroundStyle(theme.primaryText)
        Spacer()
        // 正序/倒序（真实生效）
        Button {
          withAnimation(.easeInOut(duration: 0.2)) { episodesAscending.toggle() }
        } label: {
          HStack(spacing: 4) {
            Image(systemName: episodesAscending ? "arrow.up" : "arrow.down")
            Text(episodesAscending ? "正序" : "倒序")
          }
          .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.accent)
          .padding(.horizontal, 10).frame(height: 28)
          .background(theme.accent.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
      }

      // 集数数字按钮
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 46), spacing: 10)], spacing: 10) {
        ForEach(shown, id: \.id) { ep in
          Button { play(episode: ep) } label: {
            Text(ep.name)
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(theme.primaryText)
              .frame(maxWidth: .infinity, minHeight: 40)
              .background(theme.secondaryFill, in: RoundedRectangle(cornerRadius: 10))
          }
          .buttonStyle(PressableCard())
        }
      }

      if total > 60 {
        Button { showAllEpisodes.toggle() } label: {
          Text(showAllEpisodes ? "收起" : "展开全部 \(total) 集")
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.accent)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
      }

      // 去重：上面数字网格已覆盖全部剧集，不再重复渲染同一批集数胶囊。
    }
    .padding(.horizontal, 20)
    .padding(.top, 22)
  }

  private func episodeFileName(_ ep: VodEpisode) -> String {
    (ep.url as NSString).lastPathComponent
  }

  // MARK: - 播放（点哪集就播当前线路该集；该集失败过时自动优选未失败的线路）
  private func play(episode: VodEpisode, line: VodPlayLine? = nil) {
    var selected = line ?? currentLine
    var targetURL = episode.url

    // 失败记忆：若当前线路该集曾失败，尝试同集名的其它线路，挑一个未失败的。
    if PlaybackFailureStore.shared.isFailing(targetURL) {
      for candidate in orderedLines where candidate.id != selected?.id {
        guard let alt = candidate.episodes.first(where: { $0.name == episode.name }),
              !PlaybackFailureStore.shared.isFailing(alt.url),
              PlaybackSupport.supports(alt.url) else { continue }
        selected = candidate
        targetURL = alt.url
        break
      }
    }

    guard PlaybackSupport.supports(targetURL), let target = URL(string: targetURL) else {
      playError = PlaybackSupport.reason(targetURL)
      showError = true
      return
    }
    guard let selected else { return }
    if selected.id != (line?.id ?? currentLine?.id) { selectedLineID = selected.id }
    WatchHistory.shared.record(item)
    currentEpisodeName = episode.name
    rebuildPlayerChoices(url: target, line: selected)
    playURL = PlayableURL(url: target, title: item.name)
  }

  /// 播放器内「换线路 / 换集 / 重试」：按选择 URL 定位聚合线路，同步详情页选中态。
  private func reopen(with choice: PlayerChoice) {
    var matchedLine: VodPlayLine?
    var matchedName = ""
    for line in aggregatedLines {
      if let ep = line.episodes.first(where: { $0.url == choice.url.absoluteString }) {
        matchedLine = line
        matchedName = ep.name
        break
      }
    }
    // 内置播放器内切到系统播放器时，先把本页控制层状态同步过去。
    activePlayerMode = PlayerMode.current
    if let line = matchedLine {
      selectedLineID = line.id
      // 同步选集/线路列表，确保播放器内「下一集」基于新线路（C3）。
      rebuildPlayerChoices(url: choice.url, line: line)
    }
    if !matchedName.isEmpty { currentEpisodeName = matchedName }
    playURL = PlayableURL(url: choice.url, title: item.name)
  }

  /// 换线路候选：同名集优先，其次同序号；名称带源前缀，便于识别坏线路。
  private func rebuildPlayerChoices(url: URL, line: VodPlayLine? = nil) {
    let selected = line ?? currentLine
    let currentEp = selected?.episodes.first { $0.url == url.absoluteString }
    let epName = currentEp?.name
    let epIndex = selected?.episodes.firstIndex(where: { $0.url == url.absoluteString })

    var choices: [PlayerChoice] = []
    for candidate in aggregatedLines {
      var episode: VodEpisode? = nil
      if let epName { episode = candidate.episodes.first(where: { $0.name == epName }) }
      if episode == nil, let epIndex, epIndex < candidate.episodes.count {
        episode = candidate.episodes[epIndex]
      }
      guard let episode, let u = URL(string: episode.url),
            PlaybackSupport.supports(episode.url) else { continue }
      choices.append(PlayerChoice(
        id: "\(candidate.id)|\(episode.url)",
        name: lineLabel(candidate), url: u
      ))
    }
    choices.removeAll { $0.url == url }
    choices.insert(PlayerChoice(id: "current|\(url.absoluteString)",
                                name: "当前线路", url: url), at: 0)
    playerLines = choices
    playerEpisodes = (selected?.episodes ?? []).compactMap { ep in
      guard let u = URL(string: ep.url), PlaybackSupport.supports(ep.url) else { return nil }
      return PlayerChoice(id: "\(ep.id)-\(ep.url)", name: ep.name, url: u)
    }
  }

  private func toggleFavorite() {
    var set = Set(Store.shared.string("tv.favorites")?.split(separator: ",").map(String.init) ?? [])
    if favorite { set.insert(item.id) } else { set.remove(item.id) }
    Store.shared.setString(set.joined(separator: ","), "tv.favorites")
  }

  private func load() {
    guard !didStartLoad else { return }
    didStartLoad = true
    isLoading = true
    isAggregating = true
    tv.aggregatedDetail(for: item) { lines, meta, finished in
      self.aggregatedLines = lines
      self.isAggregating = !finished
      self.isLoading = false
      // 主站详情的简介 / 大封面随聚合首包渐进回传，不再等全部站点结束。
      if meta.hasValue {
        self.detail = VodDetail(
          id: item.id, name: item.name,
          pic: meta.pic.isEmpty ? item.pic : meta.pic,
          content: meta.content, remarks: item.remarks, lines: []
        )
        // 方案 C：带豆瓣封面进来时不被片源封面覆盖（保持视觉一致）；
        // 只有没有来源封面时才用详情接口返回的更大封面。
        if self.heroPic.isEmpty, !meta.pic.isEmpty { self.heroPic = meta.pic }
      }
      if self.selectedLineID.isEmpty || !lines.contains(where: { $0.id == self.selectedLineID }) {
        self.selectedLineID = lines.first?.id ?? ""
      }
      // 小豆直达播放：聚合出第一批线路后按集名匹配，找不到就取第一集。
      guard !self.didAutoPlay, !lines.isEmpty,
            let requested = self.autoPlayEpisode, !requested.isEmpty else { return }
      self.didAutoPlay = true
      let line = lines.first { $0.id == self.selectedLineID } ?? lines.first
      guard let line,
            let ep = line.episodes.first(where: { $0.name == requested })
              ?? line.episodes.first else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
        self.play(episode: ep, line: line)
      }
    }
  }

  // MARK: - 状态视图
  private var loadingView: some View {
    VStack(spacing: 12) {
      ProgressView().tint(theme.secondaryText)
      Text("正在寻找片源").font(.system(size: 13)).foregroundStyle(theme.secondaryText)
    }
    .frame(maxWidth: .infinity).padding(.top, 60)
  }

  private var emptyView: some View {
    VStack(spacing: 12) {
      Image(systemName: "film").font(.system(size: 32)).foregroundStyle(theme.tertiaryText)
      Text("暂时没有找到可播放的线路").font(.system(size: 13)).foregroundStyle(theme.secondaryText)
      Button {
        didStartLoad = false
        didAutoPlay = false
        load()
      } label: {
        Text("重新寻找").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
          .padding(.horizontal, 20).padding(.vertical, 8)
          .background(Capsule().fill(theme.accent))
      }
      .buttonStyle(.plain)
    }
    .frame(maxWidth: .infinity).padding(.top, 60)
  }
}
