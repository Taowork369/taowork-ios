import SwiftUI
import KumoneCore

/// 首页（万物）。大标题靠左 + 单「工作」分组标题 + 多段横向 shelf。
/// 视觉：灰阶为主、单一强调蓝；玻璃只属于悬浮 chrome，内容层不用彩色渐变与假控件。
/// 四段 shelf：①报数/新功能占位 ②TV 板块入口 ③Music 实时播放 ④免费壁纸。
/// 导航用 iOS 15 兼容的 `NavigationLink(destination:)`，不用 NavigationPath（iOS 16+）。
struct HomeView: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var chrome: AppChrome
  @EnvironmentObject var router: XiaoDouRouter
  @ObservedObject private var tv = TVRepository.shared
  @ObservedObject private var favorites = FavoriteStore.shared
  @ObservedObject private var history = WatchHistory.shared
  @ObservedObject private var musicBridge = MusicNowPlayingBridge.shared
  /// 调试桥 hook：驱动报数入口卡的真实 push（tap home.report）。
  @State private var debugPushReport = false
  /// 调试桥 hook：驱动 MM 入口卡的真实 push（tap home.mm）。
  @State private var debugPushMM = false

  var body: some View {
    NavigationView {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          scrollOffsetReader
          header.appearIn(delay: 0.02)
          entryShelf.appearIn(delay: 0.07)
          tvCategoryShelf.appearIn(delay: 0.11)
          musicShelf.appearIn(delay: 0.16)
          wallpaperShelf.appearIn(delay: 0.19)

          // 小豆指令的无形入口：打开影片详情（TV 进入改由全屏板块承载，见 body 的 fullScreenCover）。
          if let request = router.detailRequest, !chrome.mmDockActive {
            NavigationLink(
              destination: DetailView(item: request.item, autoPlayEpisode: request.episode),
              isActive: Binding(
                get: { router.detailRequest != nil },
                set: { if !$0 { router.detailRequest = nil } }
              )
            ) { EmptyView() }
            .frame(width: 0, height: 0)
            .hidden()
          }
        }
        .padding(.bottom, DesignToken.Layout.clearance(hasMiniPlayer: false))
      }
      // 完全沉浸：内容从物理屏幕顶端 y=0 开始，状态栏图标区显示内容。
      .ignoresSafeArea(edges: .top)
      .coordinateSpace(name: "homeScroll")
      .background(theme.canvas.ignoresSafeArea())
      .navigationBarHidden(true)
    }
    .navigationViewStyle(.stack)
    .onAppear { tv.loadIfNeeded() }
    // TV 是独立板块：全屏覆盖，完全脱离首页导航栈与自有 Dock。
    // 小豆 `navigate tv` 与首页入口共用同一个开关。
    .fullScreenCover(isPresented: $router.openTV) {
      NavigationView { TVHomeView() }
        .navigationViewStyle(.stack)
    }
    // Music 是独立板块：全屏承载完整 kumone，小豆 navigate music 与首页入口共用同一开关。
    .fullScreenCover(isPresented: $router.openMusic) {
      NavigationView { MusicHostView() }
        .navigationViewStyle(.stack)
    }
  }

  // MARK: - 顶部：品牌字标 + 单「工作」分组标题

  private var header: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 3) {
          // 大字标：系统字体（中文落回 PingFang，字重一致），「·」同主文色。
          HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Tao")
              .font(.system(.largeTitle, design: .default).weight(.bold))
              .foregroundStyle(theme.primaryText)
            Text("·")
              .font(.system(.largeTitle, design: .default).weight(.bold))
              .foregroundStyle(theme.primaryText)
            Text("万物")
              .font(.system(.largeTitle, design: .default).weight(.bold))
              .foregroundStyle(theme.primaryText)
          }
          // 副标：给大字标一个安静的注脚，克制不喧宾夺主。
          Text("你的工作与生活，都在这里")
            .font(AppFont.callout())
            .foregroundStyle(theme.secondaryText)
        }

        Spacer(minLength: 8)
      }

      // 非交互的分组小标题（H1）：去掉下划线与可点击暗示。
      Text("工作")
        .font(AppFont.body(.semibold))
        .foregroundStyle(theme.secondaryText)
        .frame(height: DesignToken.Layout.minTouchTarget, alignment: .leading)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    // 文字控件按状态栏高度内缩，背景从 y=0 铺满（mm 的 floating header 同款分层）。
    .padding(.top, ScreenMetrics.topSafeInset + 10)
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - ① 工作入口：报数 + 新功能开发中（工时排班已下线）

  private var entryShelf: some View {
    Shelf(header: nil) {
      NavigationLink(destination: ReportView(), isActive: $debugPushReport) {
        ContentCard(
          title: "报数", subtitle: "录入 · 预览 · 复制", symbol: "chart.bar",
          imageURL: "", badge: nil, localImageName: "ReportCard"
        )
      }
      .buttonStyle(PressableCard())
      .accessibilityIdentifier("home.report")
      .onAppear {
        DebugRegistry.shared.register("home.report") { debugPushReport = true }
      }
      // 占位卡不 pretend 成按钮：只说明状态，不给假入口。
      ContentCard(
        title: "新功能开发中", subtitle: "更多功能筹备中", symbol: "ellipsis.circle",
        imageURL: "", badge: nil
      )
      .accessibilityIdentifier("home.comingSoon")
      .onAppear {
        DebugRegistry.shared.register("home.comingSoon") {
          router.notify("新功能开发中，敬请期待")
        }
      }
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - ② TV 板块入口（单一入口 → 完整影院板块）

  /// 「澳门的人脉」板块：横向卡片 shelf，每张卡都有明确落点。
  /// 视频资源进原 TV 全屏板块；喜欢 / 播放历史显示最新加入的影视封面；
  /// 直播频道用固定主题封面；播放源（导入源）卡片已按需求移除，源管理仍在「我的」内。
  private var tvCategoryShelf: some View {
    Shelf(header: "澳门的人脉") {
      Button { router.openTV = true } label: {
        ContentCard(
          title: "视频资源", subtitle: "剧集 · 电影 · 综艺", symbol: "play.rectangle",
          imageURL: tv.cover(forEntry: "剧集"), badge: "TV"
        )
      }
      .buttonStyle(PressableCard())
      .accessibilityIdentifier("home.tv")
      .onAppear {
        DebugRegistry.shared.register("home.tv") { router.openTV = true }
      }

      NavigationLink(destination: FavoritesView()) {
        ContentCard(
          title: "喜欢", subtitle: "我的收藏", symbol: "heart",
          imageURL: favorites.entries.first?.pic ?? "", badge: nil
        )
      }
      .buttonStyle(PressableCard())

      NavigationLink(destination: TVHistoryView()) {
        ContentCard(
          title: "播放历史", subtitle: "继续观看", symbol: "clock.arrow.circlepath",
          imageURL: history.entries.first?.pic ?? "", badge: nil
        )
      }
      .buttonStyle(PressableCard())

      NavigationLink(destination: LiveView()) {
        ContentCard(
          title: "直播频道", subtitle: "m3u / txt", symbol: "antenna.radiowaves.left.and.right",
          imageURL: "", badge: nil, localImageName: "LiveCard"
        )
      }
      .buttonStyle(PressableCard())

      // MM：Marco Movie 完整原生体验（GPL-3.0-only，详见 Vendor/MarcoMovie/LICENSE）。
      NavigationLink(destination: MMHostView(), isActive: $debugPushMM) {
        ContentCard(
          title: "MM", subtitle: "Marco Movie · 原生引擎", symbol: "film",
          imageURL: "", badge: nil, localImageName: "MMCard"
        )
      }
      .buttonStyle(PressableCard())
      .accessibilityIdentifier("home.mm")
      .onAppear {
        DebugRegistry.shared.register("home.mm") { debugPushMM = true }
      }
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - ③ Music 板块入口（实时播放封面 / 歌名 / 歌手 · 完整 kumone）

  private var musicShelf: some View {
    Shelf(header: "Music · 全网聚合") {
      Button { router.openMusic = true } label: {
        ContentCard(
          title: musicNowPlaying?.title ?? "Music",
          subtitle: musicSubtitle,
          symbol: "music.note",
          imageURL: musicNowPlaying?.artworkURL ?? "",
          badge: musicBadge
        )
      }
      .buttonStyle(PressableCard())
      .accessibilityIdentifier("home.music")
      .onAppear {
        DebugRegistry.shared.register("home.music") { router.openMusic = true }
      }
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  /// 卡片副标题：歌手优先、专辑作补充；未播放时保持板块介绍文案。
  private var musicSubtitle: String {
    guard let info = musicNowPlaying else {
      return "免费听全网歌曲 · 歌词 · 歌单 · 播客"
    }
    let parts = [info.artist, info.album].filter { !$0.isEmpty }
    return parts.isEmpty ? "全网聚合 · 点击收听" : parts.joined(separator: " · ")
  }

  /// 播放状态角标：仅真实播放时出现，沿用全 App 统一的半透明胶囊。
  private var musicBadge: String? {
    guard let info = musicNowPlaying else { return nil }
    return info.isPlaying ? "正在播放" : "已暂停"
  }

  private var musicNowPlaying: MusicNowPlayingInfo? { musicBridge.current }

  // MARK: - ④ 免费壁纸 shelf（与 TV 同构）

  private var wallpaperShelf: some View {
    Shelf(header: "免费壁纸", actionTitle: "更多") {
      ForEach(WallpaperData.all, id: \.id) { item in
        NavigationLink(destination: WallpaperView(initialItemID: item.id)) {
          VStack(alignment: .leading, spacing: 8) {
            WallpaperSwatch(item: item)
              .frame(width: DesignToken.Layout.cardSize, height: DesignToken.Layout.cardSize * 1.3)
              .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.card, style: .continuous))
            Text(item.name)
              .font(AppFont.body(.medium))
              .foregroundStyle(theme.primaryText)
              .lineLimit(1)
          }
          .frame(width: DesignToken.Layout.cardSize, alignment: .leading)
        }
        .buttonStyle(PressableCard())
      }
    }
  }

  // MARK: - 滚动位置读取（驱动 Dock 形态）

  @State private var settleWork: DispatchWorkItem?

  private var scrollOffsetReader: some View {
    GeometryReader { geo in
      Color.clear
        .preference(key: ScrollOffsetKey.self, value: geo.frame(in: .named("homeScroll")).minY)
        .onPreferenceChange(ScrollOffsetKey.self) { offset in
          // 连续 progress：滚动中逐帧跟手，无动画；停止后 0.12s 做一次 spring 落位。
          // 20pt 前完全展开，90pt 后完全紧凑，中间区间是同一玻璃容器的光学形变。
          let p = max(0, min((-offset - 20) / 70, 1))
          chrome.updateCollapse(p)
          settleWork?.cancel()
          let work = DispatchWorkItem { chrome.settleCollapse() }
          settleWork = work
          DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
        }
    }
    .frame(height: 0)
  }
}

/// 滚动偏移 PreferenceKey。
private struct ScrollOffsetKey: PreferenceKey {
  static var defaultValue: CGFloat = 0
  static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
    value = nextValue()
  }
}
