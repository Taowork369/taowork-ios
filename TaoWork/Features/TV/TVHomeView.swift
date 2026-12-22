import SwiftUI

/// TV 板块（单页三分类）
///
/// 页面组织：顶部搜索框 + 右上角「最近播放」→ 新作品轮播（豆瓣真实新片，超清封面）
/// → 电影 / 电视剧 / 直播 三分类同级切换：
///   · 电影 / 电视剧：豆瓣动态标签分类 + 超清海报网格；点击先匹配本地片库，未匹配带片名跳搜索。
///   · 直播：m3u/txt 源的 LiveGroup 分组切换 + 频道列表，收藏频道时同步收藏源。
/// 发现层用豆瓣解决「看什么」，播放仍走用户自己导入的片源；缓存、防抖、预加载、
/// 起播缓冲、多线路聚合等既有性能资产全部保留。
struct TVHomeView: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var chrome: AppChrome
  @EnvironmentObject var router: XiaoDouRouter
  @ObservedObject private var tv = TVRepository.shared
  @ObservedObject private var history = WatchHistory.shared
  @ObservedObject private var discovery = DoubanDiscoveryService.shared

  // 三分类：0 电影 / 1 电视剧 / 2 直播
  @State private var tab: Int = 0
  @State private var searchText = ""
  @State private var hasSearched = false
  @State private var searching = false
  @State private var searchGeneration = 0
  @State private var searchResults: [VodItem] = []
  @State private var showSearch = false
  @State private var showHistory = false
  @State private var heroIndex = 0

  /// 预热治理：已预热 URL 不重复；items 稳定 1.2s 后才预热新增封面，加载中不预热。
  @State private var prefetchedCovers: Set<String> = []
  @State private var prefetchWork: DispatchWorkItem?

  /// 直播：分组切换 + 收藏（与 LiveView 共用 key，收藏频道时同步收藏源）。
  @State private var selectedLiveGroup: String = ""
  @State private var favoriteChannelIDs: Set<String> = []
  @State private var playingChannel: LiveChannel?
  @State private var showLines = false
  @State private var playURL: PlayableURL?
  @State private var showPlayError = false
  @State private var playErrorText = ""
  private let favChannelsKey = "live.favorite.channels"
  private let favSourcesKey = "tv.favorite.sources"

  private enum Tab: Int { case movie = 0, tvShow = 1, live = 2 }

  var body: some View {
    ZStack(alignment: .top) {
      theme.canvas.ignoresSafeArea()

      ScrollViewReader { proxy in
        ScrollView(.vertical, showsIndicators: false) {
          VStack(alignment: .leading, spacing: 0) {
            Color.clear.frame(height: 0).id("tvTop")
            searchBar
            // 轮播只在「非搜索 + 非直播」的浏览态显示：
            // 搜索结果页用户要的是结果列表，轮播占满屏且无关，隐藏之；直播页避免电影内容错配。
            if !hasSearched && tab != Tab.live.rawValue { heroStage }
            tabSwitcher

            if hasSearched {
              searchResultsSection
            } else if tab == Tab.live.rawValue {
              liveSection
            } else {
              discoverySection
            }

            footerNote
          }
          // 已移除悬浮 Dock，无需再为其预留 104pt；只留系统 Home Indicator 空间。
          .padding(.bottom, 34)
        }
        .onReceive(NotificationCenter.default.publisher(for: .xiaodouScrollTop)) { _ in
          withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo("tvTop", anchor: .top) }
        }
        // 顶部导航栏用 safeAreaInset「预留空间」而非 overlay「压在内容上」：
        // 返回 / 影院标题 / 历史 处于同一条固定导航条，滚动内容始终在导航条之下，
        // 从机制上杜绝返回按钮压搜索框或遮挡海报。
        .safeAreaInset(edge: .top, spacing: 0) {
          topNavBar
        }
      }
    }
    .navigationBarHidden(true)
    .onAppear {
      tv.loadIfNeeded()
      discovery.loadIfNeeded()
      discovery.refreshNewReleases()
      favoriteChannelIDs = Set(Store.shared.string(favChannelsKey)?.split(separator: "|").map(String.init) ?? [])
      tv.loadLiveChannels { }
      // TV 板块已移除悬浮 Dock：这里仍标记 mmDockActive 是为了让宿主隐藏主 Dock，
      // 但不再渲染任何 Dock 视图，页面底部完全留白给内容。
      chrome.setMMDock(true)
      DebugRegistry.shared.register("tv.home") { tvBack() }
      DebugRegistry.shared.register("tv.back") { tvBack() }
      DebugRegistry.shared.register("tv.search") { searchText = "热门"; runSearch() }
      DebugRegistry.shared.register("tv.tab.movie") { tab = 0 }
      DebugRegistry.shared.register("tv.tab.tv") { tab = 1 }
      DebugRegistry.shared.register("tv.tab.live") { tab = 2 }
    }
    .onDisappear { chrome.setMMDock(false) }
    .onReceive(NotificationCenter.default.publisher(for: Notification.Name("tv.data.didClear"))) { _ in
      heroIndex = 0
      prefetchedCovers = []
      prefetchWork?.cancel()
      prefetchWork = nil
      searchResults = []
      hasSearched = false
      searchText = ""
    }
    .onChange(of: tab) { newTab in
      if newTab != Tab.live.rawValue {
        discovery.activate(type: newTab == Tab.tvShow.rawValue ? .tv : .movie)
      }
      hasSearched = false
      searchText = ""
      heroIndex = 0
    }
    // 小豆 tv.navigate(live) 通过 mmTabToken 下发；Dock 移除后由本页接管切到直播分类。
    .onReceive(router.$mmTabToken) { _ in
      guard router.mmTabToken > 0 else { return }
      if router.mmTab == 1 { tab = Tab.live.rawValue }
    }
    .onChange(of: tv.items) { newItems in
      prefetchWork?.cancel()
      guard tv.state != .loading else { return }
      let work = DispatchWorkItem {
        let fresh = Array(newItems.compactMap { item -> String? in
          let pic = item.pic.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !pic.isEmpty, !self.prefetchedCovers.contains(pic) else { return nil }
          return pic
        }.prefix(36))
        guard !fresh.isEmpty else { return }
        self.prefetchedCovers.formUnion(fresh)
        ImageCache.shared.prefetch(urls: fresh, maxPixel: 820)
      }
      prefetchWork = work
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }
    .sheet(isPresented: $showSearch) { SearchView() }
    .sheet(isPresented: $showHistory) { historySheet }
    .sheet(isPresented: $showLines) {
      if let channel = playingChannel { liveLineSheet(channel) }
    }
    .fullScreenCover(item: $playURL) { item in
      SystemPlayer(
        url: item.url,
        title: item.title.isEmpty ? item.url.lastPathComponent : item.title,
        onClose: { playURL = nil },
        autoLandscape: true,
        enablePiP: Store.shared.bool("player.pip", default: true),
        onFailure: { PlaybackFailureStore.shared.record(url: item.url.absoluteString) },
        onPlaying: { PlaybackFailureStore.shared.clear(url: item.url.absoluteString) },
        preferredForwardBufferDuration: 6
      )
      .ignoresSafeArea()
    }
    // TV 板块自己承载详情：HomeView 的详情入口被 mmDockActive 屏蔽，
    // 方案 C（豆瓣点片名）、最近播放、小豆 detail 指令都靠这里真正打开详情页。
    // fullScreenCover(item:) 的 dismiss 不会自动清空 binding，故在消失时手动复位，
    // 避免下次点同一部片因 detailRequest 仍旧而打不开。
    .fullScreenCover(item: $router.detailRequest) { request in
      NavigationView {
        DetailView(
          item: request.item,
          autoPlayEpisode: request.episode,
          coverOverride: request.coverOverride
        )
        .onDisappear { router.detailRequest = nil }
      }
      .navigationViewStyle(.stack)
      .environmentObject(theme)
      .environmentObject(router)
      .environmentObject(chrome)
    }
    .alert("无法播放", isPresented: $showPlayError) {
      Button("知道了", role: .cancel) {}
    } message: { Text(playErrorText) }
  }

  // MARK: - 搜索框（页面第一优先级）
  private var searchBar: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(theme.tertiaryText)
      TextField("搜索片名，从你的片源里找", text: $searchText)
        .font(AppFont.callout())
        .foregroundStyle(theme.primaryText)
        .submitLabel(.search)
        .onSubmit { runSearch() }
      if !searchText.isEmpty {
        Button {
          searchText = ""
          hasSearched = false
          searchResults = []
        } label: {
          Image(systemName: "xmark.circle.fill")
            .font(.system(size: 16))
            .foregroundStyle(theme.tertiaryText)
        }
        .buttonStyle(.plain)
      }
      Button { runSearch() } label: {
        Text(searching ? "搜索中" : "搜索")
          .font(AppFont.callout(.semibold))
          .foregroundStyle(.white)
          .padding(.horizontal, 14).frame(height: 32)
          .background(Capsule().fill(theme.accentFill))
      }
      .buttonStyle(.plain)
      .disabled(searching || searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    .padding(.horizontal, 12)
    .frame(height: 44)
    .background(theme.panel, in: RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous)
        .stroke(theme.hairline, lineWidth: 0.5)
    )
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 8)
  }

  /// 固定顶部导航栏：返回 / 影院 / 历史 同一层级，由 safeAreaInset 预留 52pt。
  /// 命中区统一 44pt（HIG 最小触控目标），不再出现孤零零压在搜索框上的返回箭头。
  private var topNavBar: some View {
    HStack(spacing: 8) {
      Button { tvBack() } label: {
        Image(systemName: "chevron.left")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(theme.primaryText)
          .frame(width: 44, height: 44)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("返回上一级")
      .accessibilityIdentifier("tv.back")

      Text("影院")
        .font(AppFont.title(.bold))
        .foregroundStyle(theme.primaryText)

      Spacer(minLength: 4)

      Button { showHistory = true } label: {
        HStack(spacing: 5) {
          Image(systemName: "clock.arrow.circlepath")
            .font(.system(size: 14, weight: .semibold))
          Text("历史")
            .font(AppFont.callout(.medium))
        }
        .foregroundStyle(theme.secondaryText)
        .frame(height: 34)
        .padding(.horizontal, 10)
        .background(theme.secondaryFill, in: Capsule())
        .frame(minHeight: 44)
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("最近播放")
    }
    .padding(.horizontal, DesignToken.Layout.contentInset - 6)
    .frame(height: 52)
    .background(theme.canvas)
  }

  /// 真正的层级返回：先退当前子状态（弹窗 / 搜索结果 / 非默认分类），
  /// 只有已在影院浏览态时才退出 TV 板块回首页，避免「一点返回就出影院」。
  private func tvBack() {
    if showLines { showLines = false; return }
    if showHistory { showHistory = false; return }
    if showSearch { showSearch = false; return }
    if router.detailRequest != nil { router.detailRequest = nil; return }
    if hasSearched {
      withAnimation(.easeInOut(duration: 0.2)) {
        hasSearched = false
        searchText = ""
        searchResults = []
      }
      return
    }
    if tab != Tab.movie.rawValue {
      withAnimation(.easeInOut(duration: 0.2)) { tab = Tab.movie.rawValue }
      return
    }
    withAnimation { router.openTV = false }
  }

  private func runSearch() {
    let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return }
    searchGeneration += 1
    let generation = searchGeneration
    hasSearched = true
    searching = true
    searchResults = []
    // 渐进式搜索：首个站点命中即显示结果，后续站点增量补充，不等最慢的源。
    tv.search(keyword: q, onUpdate: { items in
      DispatchQueue.main.async {
        guard generation == self.searchGeneration else { return }
        self.searching = false
        self.searchResults = items
      }
    }, onFinish: {
      DispatchQueue.main.async {
        guard generation == self.searchGeneration else { return }
        self.searching = false
      }
    })
  }

  // MARK: - 三分类切换（电影 / 电视剧 / 直播，同级）
  private var tabSwitcher: some View {
    HStack(spacing: 0) {
      ForEach([Tab.movie, .tvShow, .live], id: \.rawValue) { item in
        Button {
          guard item.rawValue != tab else { return }
          tab = item.rawValue
        } label: {
          Text(item == .movie ? "电影" : item == .tvShow ? "电视剧" : "直播")
            .font(AppFont.callout(.semibold))
            .foregroundStyle(item.rawValue == tab ? theme.primaryText : theme.secondaryText)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(item.rawValue == tab ? theme.accentFill.opacity(0.16) : Color.clear)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(item.rawValue == tab ? .isSelected : [])
      }
    }
    .background(theme.secondaryFill, in: Capsule())
    .overlay(Capsule().stroke(theme.hairline, lineWidth: 0.5))
    .frame(maxWidth: 320)
    .padding(.top, 18)
    .frame(maxWidth: .infinity, alignment: .center)
  }

  /// 两列海报网格的固定尺寸：屏宽减去左右边距与列间距后二等分，高度按 2:3。
  /// 用确定值而非 aspectRatio + infinity，保证每张封面加载前后尺寸完全一致。
  private var posterWidth: CGFloat {
    let w = min(UIScreen.main.bounds.width, UIScreen.main.bounds.height) - DesignToken.Layout.contentInset * 2 - 12
    return floor(w / 2)
  }
  private var posterHeight: CGFloat { floor(posterWidth * 3.0 / 2.0) }

  // MARK: - 电影 / 电视剧：豆瓣动态标签 + 超清海报网格
  private var discoverySection: some View {
    VStack(alignment: .leading, spacing: 12) {
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 8) {
          ForEach(discovery.tags, id: \.self) { tag in
            Button { discovery.selectTag(tag) } label: {
              Text(tag)
                .font(AppFont.callout(.medium))
                .foregroundStyle(tag == discovery.selectedTag ? .white : theme.secondaryText)
                .padding(.horizontal, 14).frame(height: 32)
                .background(Capsule().fill(tag == discovery.selectedTag ? theme.accentFill : theme.secondaryFill))
                .frame(height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(tag == discovery.selectedTag ? .isSelected : [])
          }
        }
        .padding(.horizontal, DesignToken.Layout.contentInset)
      }
      .padding(.top, 4)

      sectionTitle(discovery.selectedTag, count: discovery.titles.count)
      if discovery.titles.isEmpty && discovery.loading {
        HStack(spacing: 8) {
          ProgressView().tint(theme.accent)
          Text("正在整理片单…").font(AppFont.callout()).foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 40)
      } else if discovery.titles.isEmpty {
        VStack(spacing: 12) {
          Text("暂时没有片单，检查网络后重新进入影院即可重试")
            .font(AppFont.callout()).foregroundStyle(theme.tertiaryText)
            .multilineTextAlignment(.center)
          Button { discovery.loadIfNeeded() } label: {
            Text("重新加载").font(AppFont.callout(.semibold)).foregroundStyle(theme.accentFill)
          }.buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 40)
      } else {
        LazyVGrid(
          columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
          spacing: 16
        ) {
          ForEach(discovery.titles) { title in
            Button { openDiscoveryTitle(title) } label: {
              VStack(alignment: .leading, spacing: 6) {
                // 固定容器尺寸（2:3），封面一律 scaledToFill 填满：无论源图横竖，
                // 所有格子高度一致，加载前后不跳动（HIG: 避免布局在内容加载后漂移）。
                ZStack(alignment: .topTrailing) {
                  CoverImage(urlString: title.cover, cornerRadius: 0, maxPixel: 1200)
                    .frame(width: posterWidth, height: posterHeight)
                    .clipped()
                    .cornerRadius(DesignToken.Radius.standard)
                  if !title.rating.isEmpty {
                    Text(title.rating)
                      .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                      .padding(.horizontal, 6).padding(.vertical, 2)
                      .background(Color.black.opacity(0.6), in: Capsule()).padding(6)
                  }
                }
                .frame(width: posterWidth, height: posterHeight)
                Text(title.name).font(AppFont.callout(.medium))
                  .foregroundStyle(theme.primaryText).lineLimit(1)
                  .frame(width: posterWidth, alignment: .leading)
              }
            }
            .buttonStyle(PressableCard())
            .onAppear { discovery.loadMoreIfNeeded(current: title) }
          }
        }
        .padding(.horizontal, DesignToken.Layout.contentInset)
        if discovery.loading {
          ProgressView().tint(theme.accent).frame(maxWidth: .infinity).padding(.vertical, 12)
        }
      }
    }
    .padding(.top, 4)
  }

  /// 方案 C：豆瓣片名先在片库按名匹配，匹配到直接进详情；未匹配带片名跳搜索框。
  private func openDiscoveryTitle(_ title: DiscoveryTitle) {
    if let matched = TVRepository.shared.items.first(where: {
      Self.normalized($0.name) == Self.normalized(title.name)
    }) {
      // 透传豆瓣封面：直接用列表那张原始 URL（loader 按同一规则升级），
      // 保证「列表看到的」与「点进去详情的」是同一张图，不再二次换链接。
      router.detailRequest = XiaoDouDetailRequest(
        item: matched, episode: nil, coverOverride: title.cover
      )
    } else {
      searchText = title.name
      runSearch()
    }
  }

  private static func normalized(_ s: String) -> String {
    s.lowercased().filter { !$0.isWhitespace && !$0.isPunctuation }
  }

  // MARK: - 直播：LiveGroup 分组 + 频道列表（每频道带收藏）
  private var liveSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      if tv.liveGroups.isEmpty {
        Text("导入 m3u / txt 直播源后，这里会按分组显示频道")
          .font(AppFont.callout()).foregroundStyle(theme.tertiaryText)
          .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 40)
      } else {
        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            ForEach(tv.liveGroups, id: \.id) { group in
              let isSelected = (selectedLiveGroup.isEmpty ? tv.liveGroups.first?.id : selectedLiveGroup) == group.id
              Button { selectedLiveGroup = group.id } label: {
                Text(group.name)
                  .font(AppFont.callout(.medium))
                  .foregroundStyle(isSelected ? .white : theme.secondaryText)
                  .padding(.horizontal, 14).frame(height: 32)
                  .background(Capsule().fill(isSelected ? theme.accentFill : theme.secondaryFill))
                  .frame(height: 44)
                  .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
          }
          .padding(.horizontal, DesignToken.Layout.contentInset)
        }

        let channels = currentLiveGroup?.channels ?? []
        sectionTitle(currentLiveGroup?.name ?? "直播频道", count: channels.count)
        LazyVStack(spacing: 8) {
          ForEach(channels, id: \.id) { channel in
            HStack(spacing: 10) {
              Button { open(channel) } label: {
                HStack(spacing: 8) {
                  Image(systemName: "play.circle.fill")
                    .font(.system(size: 16)).foregroundStyle(theme.accentFill)
                  Text(channel.name).font(AppFont.callout(.medium))
                    .foregroundStyle(theme.primaryText).lineLimit(1)
                  Spacer(minLength: 4)
                }
                .padding(.horizontal, 12).frame(height: 44)
              }
              .buttonStyle(.plain)
              Button { toggleFavorite(channel) } label: {
                Image(systemName: favoriteChannelIDs.contains(channel.id) ? "star.fill" : "star")
                  .font(.system(size: 16))
                  .foregroundStyle(favoriteChannelIDs.contains(channel.id) ? .yellow : theme.tertiaryText)
                  .frame(width: 44, height: 44).contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityLabel(favoriteChannelIDs.contains(channel.id) ? "取消收藏频道" : "收藏频道")
            }
            .background(theme.panel, in: RoundedRectangle(cornerRadius: DesignToken.Radius.standard, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: DesignToken.Radius.standard, style: .continuous)
              .stroke(theme.hairline, lineWidth: 0.5))
          }
        }
        .padding(.horizontal, DesignToken.Layout.contentInset)
      }
    }
    .padding(.top, 4)
  }

  private var currentLiveGroup: LiveGroup? {
    guard let first = tv.liveGroups.first else { return nil }
    if selectedLiveGroup.isEmpty { return first }
    return tv.liveGroups.first { $0.id == selectedLiveGroup } ?? first
  }

  private func open(_ channel: LiveChannel) {
    playingChannel = channel
    if channel.urls.count == 1 {
      play(url: channel.urls[0], title: channel.name)
    } else {
      showLines = true
    }
  }

  private func toggleFavorite(_ channel: LiveChannel) {
    let wasFavorite = favoriteChannelIDs.contains(channel.id)
    if wasFavorite { favoriteChannelIDs.remove(channel.id) }
    else { favoriteChannelIDs.insert(channel.id) }
    Store.shared.setString(favoriteChannelIDs.joined(separator: "|"), favChannelsKey)
    if !wasFavorite && !channel.sourceURL.isEmpty {
      var sources = Set(Store.shared.string(favSourcesKey)?.split(separator: "|").map(String.init) ?? [])
      sources.insert(channel.sourceURL)
      Store.shared.setString(sources.joined(separator: "|"), favSourcesKey)
    }
    router.notify(wasFavorite ? "已取消收藏频道" : "已收藏频道与源")
  }

  private func liveLineSheet(_ channel: LiveChannel) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(channel.name).font(AppFont.title(.bold)).foregroundStyle(theme.primaryText)
        .padding(.horizontal, DesignToken.Layout.contentInset).padding(.top, 16).padding(.bottom, 12)
      List {
        ForEach(0..<channel.urls.count, id: \.self) { idx in
          Button {
            showLines = false
            play(url: channel.urls[idx], title: channel.name)
          } label: {
            HStack {
              Text("线路 \(idx + 1)").foregroundStyle(theme.primaryText)
              Spacer()
              Image(systemName: "play.circle.fill").foregroundStyle(theme.accentFill)
            }
          }
        }
      }
      .listStyle(.plain)
    }
    .background(theme.canvas)
  }

  private func play(url: String, title: String) {
    guard let u = URL(string: url) else { return }
    guard PlaybackSupport.supports(url) else {
      playErrorText = PlaybackSupport.reason(url)
      showPlayError = true
      return
    }
    playURL = PlayableURL(url: u, title: title)
  }

  // MARK: - 新作品轮播（豆瓣真实新片 + 真实横版剧照）
  private var heroStage: some View {
    Group {
      let slides = discovery.newReleases[tab == Tab.tvShow.rawValue ? .tv : .movie] ?? []
      if slides.isEmpty { heroPlaceholder } else {
        TabView(selection: $heroIndex) {
          ForEach(Array(slides.prefix(5).enumerated()), id: \.offset) { index, entry in
            Button { openHeroTitle(entry) } label: { heroSlide(entry) }
              .buttonStyle(.plain).tag(index)
          }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(width: heroCardWidth, height: heroHeight)
        .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.card, style: .continuous))
        .overlay(alignment: .bottomTrailing) { heroDots(min(5, slides.count)) }
      }
    }
    .frame(width: heroCardWidth, height: heroHeight)
    // 左右留安全边距、与搜索框/分类栏拉开呼吸距离，不再全宽贴边。
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 18)
    .padding(.bottom, 6)
  }

  private func openHeroTitle(_ entry: DiscoveryTitle) {
    if let matched = TVRepository.shared.items.first(where: {
      Self.normalized($0.name) == Self.normalized(entry.name)
    }) {
      router.detailRequest = XiaoDouDetailRequest(
        item: matched, episode: nil, coverOverride: entry.cover
      )
    } else {
      searchText = entry.name
      runSearch()
    }
  }

  /// 轮播卡片宽 = 屏宽 - 左右安全边距；高度约 0.56 倍卡宽，横版剧照（1.5:1）自然适配。
  private var heroCardWidth: CGFloat {
    min(UIScreen.main.bounds.width, UIScreen.main.bounds.height) - DesignToken.Layout.contentInset * 2
  }
  private var heroHeight: CGFloat { floor(heroCardWidth * 0.56) }

  @ViewBuilder
  private func heroSlide(_ entry: DiscoveryTitle) -> some View {
    let card = RoundedRectangle(cornerRadius: DesignToken.Radius.card, style: .continuous)
    if let backdrop = entry.backdrop, !backdrop.isEmpty {
      // 真实横版剧照（豆瓣 rexxar photos type=R，实测 1200~1600px、1.5:1）：
      // 直接铺入横版圆角卡，底部渐变托底片名与评分，绝不裁剪竖版海报。
      ZStack(alignment: .bottomLeading) {
        CoverImage(urlString: backdrop, cornerRadius: 0,
                   maxPixel: 1600, priority: .hero)
          .frame(width: heroCardWidth, height: heroHeight)
        LinearGradient(
          stops: [
            .init(color: .clear, location: 0),
            .init(color: Color.black.opacity(0.18), location: 0.42),
            .init(color: Color.black.opacity(0.82), location: 1)
          ],
          startPoint: .top, endPoint: .bottom
        )
        VStack(alignment: .leading, spacing: 5) {
          Text("新作品").font(AppFont.micro()).foregroundStyle(.white.opacity(0.85))
          Text(entry.name).font(AppFont.title(.bold)).foregroundStyle(.white).lineLimit(1)
          if !entry.rating.isEmpty {
            Text("豆瓣 \(entry.rating)").font(AppFont.callout(.medium))
              .foregroundStyle(.white.opacity(0.92))
          }
        }
        .padding(.horizontal, 16).padding(.bottom, 20)
        .padding(.trailing, 72)
      }
      .frame(width: heroCardWidth, height: heroHeight)
      .clipShape(card)
    } else {
      // 尚无横版剧照时的兜底：完整竖版海报 + 右侧片名评分，保持 22pt 圆角一致。
      let posterH = heroHeight - 24
      let posterW = floor(posterH * 0.68)
      ZStack {
        LinearGradient(colors: theme.aurora.map { $0.opacity(0.55) },
          startPoint: .topLeading, endPoint: .bottomTrailing)
        HStack(alignment: .center, spacing: 16) {
          CoverImage(urlString: entry.cover, cornerRadius: DesignToken.Radius.standard,
                     maxPixel: 1200, priority: .hero)
            .frame(width: posterW, height: posterH)
            .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
          VStack(alignment: .leading, spacing: 8) {
            Text("新作品").font(AppFont.micro()).foregroundStyle(theme.secondaryText)
            Text(entry.name).font(AppFont.title(.bold)).foregroundStyle(theme.primaryText)
              .lineLimit(2)
            if !entry.rating.isEmpty {
              Text("豆瓣 \(entry.rating)").font(AppFont.callout())
                .foregroundStyle(theme.secondaryText)
            }
            Spacer(minLength: 0)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
      }
      .frame(width: heroCardWidth, height: heroHeight)
      .clipShape(card)
    }
  }

  private func heroDots(_ count: Int) -> some View {
    HStack(spacing: 6) {
      ForEach(0..<count, id: \.self) { i in
        Capsule().fill(i == heroIndex ? Color.white : Color.white.opacity(0.45))
          .frame(width: i == heroIndex ? 18 : 6, height: 5)
          .animation(.easeInOut(duration: 0.25), value: heroIndex)
      }
    }
    .padding(.trailing, 14).padding(.bottom, 14)
  }

  private var heroPlaceholder: some View {
    ZStack {
      LinearGradient(colors: theme.aurora.map { $0.opacity(0.5) },
        startPoint: .topLeading, endPoint: .bottomTrailing)
      VStack(spacing: 14) {
        Image(systemName: "film.stack").font(.system(size: 44, weight: .light))
          .foregroundStyle(.white.opacity(0.9))
        Text("影院").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(.white)
        Text(discovery.loading ? "正在准备新作品…" : "检查网络后重新进入影院即可加载新作品")
          .font(AppFont.callout()).foregroundStyle(.white.opacity(0.72))
          .multilineTextAlignment(.center)
      }
      .padding(.horizontal, 32).padding(.bottom, 40)
    }
    .frame(width: heroCardWidth, height: heroHeight)
    .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.card, style: .continuous))
  }

  // MARK: - 最近播放（顶部行「历史」按钮弹出）


  private var historySheet: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("最近播放").font(AppFont.title(.bold)).foregroundStyle(theme.primaryText)
        Spacer()
        Button("完成") { showHistory = false }.font(AppFont.callout()).foregroundStyle(theme.accentFill)
      }
      .padding(.horizontal, DesignToken.Layout.contentInset).padding(.vertical, 14)
      if history.entries.isEmpty {
        Text("还没有观看记录").font(AppFont.callout()).foregroundStyle(theme.tertiaryText)
          .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 60)
      } else {
        List {
          ForEach(history.entries.prefix(60), id: \.id) { entry in
            Button {
              showHistory = false
              // sheet 先 dismiss，稍后再 present 详情，避免两个 presentation 同帧冲突。
              let request = XiaoDouDetailRequest(item: entry.toVodItem(), episode: nil)
              DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) {
                router.detailRequest = request
              }
            } label: {
              HStack(spacing: 12) {
                CoverImage(urlString: entry.pic, cornerRadius: DesignToken.Radius.small, maxPixel: 620)
                  .frame(width: 48, height: 68).clipped()
                VStack(alignment: .leading, spacing: 4) {
                  Text(entry.name).font(AppFont.callout(.medium)).foregroundStyle(theme.primaryText).lineLimit(1)
                  Text([entry.remarks, entry.category].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(AppFont.micro()).foregroundStyle(theme.tertiaryText).lineLimit(1)
                }
                Spacer(minLength: 0)
              }
            }
            .buttonStyle(.plain)
          }
        }
        .listStyle(.plain)
      }
    }
    .background(theme.canvas)
  }

  // MARK: - 搜索结果
  private var searchResultsSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      sectionTitle("搜索结果", count: searchResults.count)
      if searching {
        HStack(spacing: 8) {
          ProgressView().tint(theme.accent)
          Text("正在从你的片源里查找…").font(AppFont.callout()).foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .center).padding(.vertical, 40)
      } else if searchResults.isEmpty {
        Text("没有找到可用片源，换个关键词试试。内容来自你导入的片源，App 不内置资源。")
          .font(AppFont.callout()).foregroundStyle(theme.tertiaryText)
          .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 40)
      } else {
        LazyVStack(spacing: 0) {
          ForEach(searchResults.prefix(80)) { item in
            Button { router.detailRequest = XiaoDouDetailRequest(item: item, episode: nil) } label: {
              HStack(spacing: 12) {
                CoverImage(urlString: item.pic, cornerRadius: DesignToken.Radius.small, maxPixel: 620)
                  .frame(width: 48, height: 68).clipped()
                VStack(alignment: .leading, spacing: 4) {
                  Text(item.name).font(AppFont.callout(.medium)).foregroundStyle(theme.primaryText).lineLimit(1)
                  Text([item.year, item.category, item.remarks].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(AppFont.micro()).foregroundStyle(theme.tertiaryText).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13)).foregroundStyle(theme.tertiaryText)
              }
              .padding(.horizontal, DesignToken.Layout.contentInset).padding(.vertical, 10)
            }
            .buttonStyle(.plain)
          }
        }
      }
    }
    .padding(.top, 18)
  }

  private func sectionTitle(_ title: String, count: Int? = nil) -> some View {
    HStack(spacing: 8) {
      Text(title).font(AppFont.title(.bold)).foregroundStyle(theme.primaryText)
      if let count { Text("\(count)").font(AppFont.callout()).foregroundStyle(theme.tertiaryText) }
      Spacer()
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
  }

  private var footerNote: some View {
    Text("发现来自豆瓣真实片单 · 播放来自你导入的片源")
      .font(AppFont.micro()).foregroundStyle(theme.tertiaryText)
      .frame(maxWidth: .infinity, alignment: .center).padding(.top, 28)
  }
}
