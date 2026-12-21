import SwiftUI

/// 完整 TV 板块 — 1:1 复刻 MarcoMovie iOS 的沉浸式影院首页。
///
/// 关键规范（取自 MarcoMovie `HomeViewController.swift` / `VideoDetailViewController.swift`）：
/// - 全屏 hero：全 Bleed y=0，iPhone 竖屏高度 = 屏高 ×0.76（820+ 屏钳制 630–710）。
/// - 顶部浮动玻璃胶囊 header（Floating Header Glass Pill），搜索 / 片源 / 分类。
/// - hero 底部 smoothstep 渐隐（跨度约 280pt）融入内容层，无分割线。
/// - 分类 chip 横滑 + 继续观看横卡 + 2:3 固定比例海报墙（多 archetype shelf）。
/// - 点海报进全屏海报详情页 `DetailView`。
///
/// 数据全部接 TVRepository（真实 maccms 源），不内置任何内容。
struct TVHomeView: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var chrome: AppChrome
  @EnvironmentObject var router: XiaoDouRouter
  @Environment(\.presentationMode) var presentationMode
  @ObservedObject private var tv = TVRepository.shared
  @ObservedObject private var history = WatchHistory.shared

  @State private var selectedChip = "全部"
  /// F5：分类按需加载状态（正在加载 / 加载失败的分类名）。
  @State private var loadingCategories: Set<String> = []
  @State private var failedCategories: Set<String> = []
  @State private var showSources = false
  @State private var showSearch = false
  @State private var heroIndex = 0
  /// Hero 粘性快照：候选池为空但已导入源时不切占位，避免刷新瞬间轮播闪成灰块。
  @State private var featured: [VodItem] = []
  /// 预热治理：已预热 URL 不重复；items 稳定 1.2s 后才预热新增封面，加载中不预热。
  @State private var prefetchedCovers: Set<String> = []
  @State private var prefetchWork: DispatchWorkItem?
  /// 分类热播榜后台缓存：items / 观看历史变化才重建，避免 body 里全表排序卡主线程。
  @State private var hotRanked: [String: [VodItem]] = [:]
  @State private var hotWork: DispatchWorkItem?
  @State private var hotGeneration = 0

  /// 首页分类用源 `ac=list` 返回的真实分类（对齐 V2），源没给时回退到内容里出现的分类。
  private var entries: [String] { tv.realCategoryNames }

  var body: some View {
    ZStack(alignment: .top) {
      // Layer 0：全屏内容底色
      theme.canvas.ignoresSafeArea()

      ScrollViewReader { proxy in
        ScrollView(.vertical, showsIndicators: false) {
          VStack(alignment: .leading, spacing: 0) {
            heroStage.id("tvTop")
            categoryBar(proxy)
            // 轮播 = 新作品；下方每个分类板块 = 有封面的热播作品（见 posterShelf）。
            if !history.entries.isEmpty { continueShelf }
            if tv.state == .loaded {
              ForEach(entries, id: \.self) { entry in
                posterShelf(entry)
              }
              liveEntry
            } else {
              stateView
            }
            footerNote

            // 小豆在 TV 板块内打开详情 / 直达播放。
            if let request = router.detailRequest, chrome.mmDockActive {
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
          // 给 mm Dock 留出安全空间，最后一张海报不被遮挡。
          .padding(.bottom, 104)
        }
        .ignoresSafeArea(edges: .top)
        .onReceive(NotificationCenter.default.publisher(for: .xiaodouScrollTop)) { _ in
          withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo("tvTop", anchor: .top) }
        }
        .overlay(alignment: .bottom) {
          MMDockBar(
            onHome: {
              withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo("tvTop", anchor: .top) }
              selectedChip = "全部"
            },
            onSearch: { showSearch = true },
            onExitTV: { router.openTV = false }
          )
        }
      }

      // 浮动玻璃胶囊 header
      floatingHeader
    }
    .navigationBarHidden(true)
    .onAppear {
      tv.loadIfNeeded()
      updateFeatured(tv.items)
      rebuildHotRank()   // 分类热播榜（首次用当前数据）
      // 进入 TV = 进入 mm：自有 Dock 让位给 mm Dock。
      chrome.setMMDock(true)
    }
    .onDisappear { chrome.setMMDock(false) }
    .onReceive(NotificationCenter.default.publisher(for: Notification.Name("tv.data.didClear"))) { _ in
      featured = []
      heroIndex = 0
      prefetchedCovers = []
      prefetchWork?.cancel()
      prefetchWork = nil
      selectedChip = "全部"
    }
    .onChange(of: tv.items) { newItems in
      updateFeatured(newItems)
      rebuildHotRank()
    }
    // 观看行为变化会改变热度分（时间衰减 + 播放记录），重排分类热播榜。
    .onChange(of: history.entries) { _ in rebuildHotRank() }
    .onChange(of: featured.count) { count in
      if count > 0 { heroIndex = min(max(heroIndex, 0), count - 1) }
    }
    // 预热治理：不再 .task(id: items.count) 每次增量都开 96 张预热风暴。
    // items 稳定 1.2s 后只预热「新增且未预热过」的封面，单批最多 36 张，820px 不触发 1200 升级。
    .onChange(of: tv.items) { newItems in
      prefetchWork?.cancel()
      guard tv.state != .loading else { return }
      // View 是值类型，不能 weak 捕获；@State 的 wrappedValue setter 是非变更的，可直接写回。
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
    .sheet(isPresented: $showSources) {
      NavigationView {
        SourceManageView()
          .navigationBarTitleDisplayMode(.inline)
          .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
              Button("完成") { showSources = false }
            }
          }
      }
      .navigationViewStyle(.stack)
      .environmentObject(theme)
      .environmentObject(router)
    }
    .sheet(isPresented: $showSearch) { SearchView() }
  }

  // MARK: - 全屏 Hero（y=0，×0.76 屏高，底部渐隐）
  private var heroStage: some View {
    Group {
      let slides = heroItems
      if slides.isEmpty {
        heroPlaceholder
      } else {
        TabView(selection: $heroIndex) {
          ForEach(slides.indices, id: \.self) { index in
            NavigationLink(destination: DetailView(item: slides[index])) {
              heroSlide(slides[index])
            }
            .buttonStyle(.plain)
            .tag(index)
          }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .frame(height: heroHeight)
        .overlay(alignment: .bottom) { heroDots(slides.count) }
      }
    }
    .frame(height: heroHeight)
  }

  /// 轮播只展示新作品：源列表按更新时间返回，取有封面的前 5 条。
  private var heroItems: [VodItem] {
    Array(featured.prefix(5))
  }

  // MARK: - 分类热播榜（行为加权 × 时间衰减）

  /// 热播判定方法论：行为加权 × 时间衰减（业界通用，见 tools/AI_DEBUG.md）。
  /// 采集站 API 不返回播放量/完播率，因此用本机真实可得的信号，不引入外部热榜接口
  /// （既避免不稳定依赖，也不复现此前多源重载卡死）：
  ///   - 观看历史命中：基础分最高，按观看时刻做 7 天半衰期衰减
  ///   - 有播放进度：说明用户真的看过并继续过
  ///   - 已收藏：高价值行为
  ///   - 源站 remarks / tag 里的「热播/爆/完结/更新至」文本信号
  ///   - 年份新近度作为弱信号（新片轻微加权）
  /// 全部分类在后台一次算完并缓存，body 只读缓存，不阻塞主线程。
  private func rebuildHotRank() {
    hotWork?.cancel()
    let all = tv.items
    let viewed = history.entries           // [HistoryEntry]：含 watchedAt
    let favorites = Set(Store.shared.string("tv.favorites")?.split(separator: ",").map(String.init) ?? [])
    let cats = entries
    // View 是值类型，不能 weak 捕获（编译报错）；@State 的 wrappedValue setter 非变更，可直接写回。
    // 用 generation 计数替代 work.isCancelled：闭包内引用 work 自身会形成捕获循环。
    hotGeneration += 1
    let generation = hotGeneration
    let work = DispatchWorkItem {
      let now = Date()
      var viewedAt: [String: Date] = [:]
      for e in viewed { viewedAt[e.id] = e.watchedAt }
      var result: [String: [VodItem]] = [:]
      for cat in cats {
        // 只保留有封面的作品（用户硬要求：每个分类板块都展示有封面的热播作品）。
        let covered = all.filter {
          $0.category == cat && !$0.pic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        let ranked = covered.sorted { Self.heat($0, viewedAt: viewedAt, favorites: favorites, now: now)
                                    > Self.heat($1, viewedAt: viewedAt, favorites: favorites, now: now) }
        result[cat] = ranked
      }
      DispatchQueue.main.async {
        // 仅最新一次计算回写，避免旧结果覆盖新数据。
        guard generation == self.hotGeneration else { return }
        self.hotRanked = result
      }
    }
    hotWork = work
    DispatchQueue.global(qos: .utility).async(execute: work)
  }

  private static func heat(
    _ item: VodItem, viewedAt: [String: Date], favorites: Set<String>, now: Date
  ) -> Double {
    var score = 0.0
    if let watched = viewedAt[item.id] {
      let days = max(0, now.timeIntervalSince(watched) / 86400)
      // 7 天半衰期：H = H0 * (1/2)^(Δt/7)，最近观看权重最高。
      score += 100 * pow(0.5, days / 7)
    }
    if (Store.shared.double("playback.\(item.id).position") ?? 0) > 0 { score += 24 }
    if favorites.contains(item.id) { score += 36 }
    let hotWords = ["热播", "爆", "完结", "更新至", "热门", "经典"]
    if hotWords.contains(where: { item.remarks.contains($0) || item.tag.contains($0) }) { score += 12 }
    if let y = Int(item.year), y > 0 { score += Double(min(max(y - 2000, 0), 26)) * 0.5 }
    return score
  }

  /// 新作品候选池非空才更新粘性快照；池空但已导入源时保留旧 featured。
  /// 下方「热播作品」会主动避开这 5 条，避免同一部片在上下重复出现。
  /// 只有「无源且完全无数据」才显示空占位（文案也只在该态出现）。
  private func updateFeatured(_ allItems: [VodItem]) {
    let pool = allItems.filter {
      !$0.pic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    if !pool.isEmpty {
      featured = Array(pool.prefix(5))
    } else if tv.savedSources().isEmpty && allItems.isEmpty {
      featured = []
    }
  }

  private var showHeroPlaceholder: Bool {
    featured.isEmpty && tv.savedSources().isEmpty && tv.items.isEmpty
  }

  private var heroHeight: CGFloat {
    // 用屏幕长边：横屏播放器退出后 bounds 的宽高会互换，按 height 算会让 hero 突然变矮。
    let b = UIScreen.main.bounds
    let h = max(b.width, b.height)
    let target = floor(h * 0.76)
    return h >= 820 ? min(max(target, 630), 710) : target
  }

  @ViewBuilder
  private func heroSlide(_ item: VodItem) -> some View {
    ZStack(alignment: .bottomLeading) {
      CoverImage(urlString: item.pic, cornerRadius: 0, maxPixel: 1200, priority: .hero)
        .frame(width: UIScreen.main.bounds.width, height: heroHeight)
        .clipped()

      // 顶部压暗，保证浮动胶囊文字可读
      LinearGradient(
        colors: [Color.black.opacity(0.55), Color.black.opacity(0.0)],
        startPoint: .top, endPoint: .center
      )
      .frame(height: heroHeight * 0.4)
      .frame(maxHeight: .infinity, alignment: .top)
      .allowsHitTesting(false)

      // 底部 smoothstep 渐隐：海报 → 内容底色，零分割线
      LinearGradient(
        stops: [
          .init(color: theme.canvas.opacity(0), location: 0.0),
          .init(color: theme.canvas.opacity(0.35), location: 0.45),
          .init(color: theme.canvas.opacity(0.92), location: 0.82),
          .init(color: theme.canvas, location: 1.0),
        ],
        startPoint: .top, endPoint: .bottom
      )
      .frame(height: 280)
      .frame(maxHeight: .infinity, alignment: .bottom)
      .allowsHitTesting(false)

      VStack(alignment: .leading, spacing: 10) {
        if !item.remarks.isEmpty {
          Text(item.remarks)
            .font(AppFont.micro())
            .foregroundStyle(.white.opacity(0.82))
        }
        Text(item.name)
          .font(.system(size: 30, weight: .bold, design: .rounded))
          .foregroundStyle(.white)
          .lineLimit(2)
        HStack(spacing: 12) {
          if !item.year.isEmpty {
            Label(item.year, systemImage: "calendar").font(AppFont.micro())
          }
          if !item.area.isEmpty {
            Label(item.area, systemImage: "globe").font(AppFont.micro())
          }
          if !item.category.isEmpty {
            Label(item.category, systemImage: "film").font(AppFont.micro())
          }
        }
        .foregroundStyle(.white.opacity(0.75))

        HStack(spacing: 8) {
          Image(systemName: "play.fill").font(.system(size: 14, weight: .bold))
          Text("查看详情").font(AppFont.callout(.semibold))
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 20).frame(height: 42)
        .background(Capsule().fill(.white))
        .padding(.top, 4)
      }
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.bottom, 34)
    }
    .frame(width: UIScreen.main.bounds.width, height: heroHeight)
    .clipped()
  }

  private func heroDots(_ count: Int) -> some View {
    HStack(spacing: 6) {
      ForEach(0..<count, id: \.self) { i in
        Capsule()
          .fill(i == heroIndex ? Color.white : Color.white.opacity(0.4))
          .frame(width: i == heroIndex ? 18 : 6, height: 5)
          .animation(.easeInOut(duration: 0.25), value: heroIndex)
      }
    }
    .padding(.bottom, 20)
  }

  private var heroPlaceholder: some View {
    ZStack {
      LinearGradient(
        colors: theme.aurora.map { $0.opacity(0.5) },
        startPoint: .topLeading, endPoint: .bottomTrailing
      )
      VStack(spacing: 14) {
        Image(systemName: "film.stack")
          .font(.system(size: 44, weight: .light))
          .foregroundStyle(.white.opacity(0.9))
        Text("影院")
          .font(.system(size: 30, weight: .bold, design: .rounded))
          .foregroundStyle(.white)
        Text(showHeroPlaceholder ? "导入片源后，这里会显示为你精选的影片" : "正在准备精选内容…")
          .font(AppFont.callout())
          .foregroundStyle(.white.opacity(0.72))
        // 空态只保留一个 CTA：下方 stateView 已有「重试/去订阅源」入口，不再重复放按钮。
      }
      .multilineTextAlignment(.center)
      .padding(.horizontal, 32)
      .padding(.bottom, 40)
    }
    .frame(height: heroHeight)
  }

  // MARK: - 浮动玻璃胶囊 Header（对齐 MarcoMovie Floating Header Glass Pill）
  private var floatingHeader: some View {
    HStack(spacing: 10) {
      // 返回 TaoWork 首页：全屏板块必须有一个明确、常驻的出口。
      Button { router.openTV = false } label: {
        Image(systemName: "chevron.left")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 38, height: 38)
          .background(.ultraThinMaterial, in: Capsule())
          .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 0.5))
      }
      .buttonStyle(.plain)
      .accessibilityLabel("返回首页")
      .accessibilityIdentifier("tv.home")
      .onAppear {
        DebugRegistry.shared.register("tv.home") { router.openTV = false }
      }

      Button { showSearch = true } label: {
        HStack(spacing: 6) {
          Image(systemName: "magnifyingglass")
            .font(.system(size: 15, weight: .semibold))
          Text("搜索影片").font(AppFont.callout(.medium))
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).frame(height: 38)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 0.5))
      }
      .buttonStyle(.plain)

      Spacer(minLength: 4)

      // 片源胶囊：Button + maxWidth + 截断，长源名不撑破顶部条。
      Button { showSources = true } label: {
        HStack(spacing: 6) {
          Image(systemName: "server.rack")
            .font(.system(size: 14, weight: .semibold))
          Text(tv.activeSourceInput.isEmpty ? "全部源(\(tv.sites.count))" : tv.activeSourceDisplayName)
            .font(AppFont.callout(.semibold))
            .lineLimit(1)
            .truncationMode(.tail)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 14).frame(height: 38)
        .frame(maxWidth: 190)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.white.opacity(0.25), lineWidth: 0.5))
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, max(10, ScreenMetrics.topSafeInset))
  }

  // MARK: - 分类 chip 横滑
  private func categoryBar(_ proxy: ScrollViewProxy) -> some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ForEach(["全部"] + entries, id: \.self) { chip in
          Button {
            withAnimation(.easeInOut(duration: 0.2)) { selectedChip = chip }
            // 点分类后滚到对应 shelf（qoder 反馈）；"全部"回顶部。
            if chip == "全部" {
              withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo("tvTop", anchor: .top) }
            } else {
              withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo("shelf-\(chip)", anchor: .top) }
            }
          } label: {
            Text(chip)
              .font(AppFont.callout(.semibold))
              .foregroundStyle(selectedChip == chip ? theme.primaryText : theme.secondaryText)
              .padding(.horizontal, 16).frame(height: 34)
              .background(
                Capsule().fill(selectedChip == chip ? theme.accent.opacity(0.16) : theme.secondaryFill)
              )
              .overlay(
                Capsule().stroke(selectedChip == chip ? theme.accent.opacity(0.5) : Color.clear, lineWidth: 0.5)
              )
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.horizontal, DesignToken.Layout.contentInset)
    }
    .padding(.top, 12)
    .padding(.bottom, 4)
  }

  // MARK: - 继续观看（MarcoMovie Continue Watching 横卡）
  private var continueShelf: some View {
    VStack(alignment: .leading, spacing: 12) {
      sectionTitle("继续观看")
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 12) {
          ForEach(history.entries.prefix(12), id: \.id) { entry in
            NavigationLink(destination: DetailView(item: entry.toVodItem())) {
              VStack(alignment: .leading, spacing: 6) {
                ZStack(alignment: .bottomLeading) {
                  CoverImage(urlString: entry.pic, cornerRadius: 10)
                    .frame(width: 190, height: 108)
                  // 进度条
                  Rectangle()
                    .fill(theme.accent)
                    .frame(width: 190 * progress(for: entry.id), height: 3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text(entry.name)
                  .font(AppFont.callout(.medium))
                  .foregroundStyle(theme.primaryText)
                  .lineLimit(1)
              }
              .frame(width: 190, alignment: .leading)
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, DesignToken.Layout.contentInset)
      }
    }
    .padding(.top, 14)
  }

  private func progress(for id: String) -> CGFloat {
    // 优先读最近观看集；读不到回退旧 key，避免老用户进度归零（C4）。
    var p = 0.0, d = 0.0
    let ep = Store.shared.string("playback.\(id).lastEpisode") ?? ""
    if !ep.isEmpty {
      p = Store.shared.double("playback.\(id).\(ep).position") ?? 0
      d = Store.shared.double("playback.\(id).\(ep).duration") ?? 0
    }
    if d <= 0 {
      p = Store.shared.double("playback.\(id).position") ?? 0
      d = Store.shared.double("playback.\(id).duration") ?? 0
    }
    guard d > 0 else { return 0 }
    return CGFloat(min(max(p / d, 0), 1))
  }

  // MARK: - 海报墙 shelf（按 chip 过滤，2:3 固定比例）
  private func posterShelf(_ entry: String) -> some View {
    let pool = chipItems(for: entry)
    let isActiveEmpty = selectedChip == entry && pool.isEmpty
    return Group {
      if !pool.isEmpty {
        VStack(alignment: .leading, spacing: 12) {
          sectionTitle(entry, count: pool.count)
          ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .top, spacing: 12) {
              ForEach(pool.prefix(24), id: \.id) { item in
                NavigationLink(destination: DetailView(item: item)) {
                  posterCard(item)
                }
                .buttonStyle(PressableCard())
              }
            }
            .padding(.horizontal, DesignToken.Layout.contentInset)
          }
        }
        .padding(.top, 18)
        .id("shelf-\(entry)")
      } else if isActiveEmpty {
        // F5：选中的分类为空时，按需加载 / 显示空态 + 重试，不再整页空白。
        categoryPlaceholder(entry)
          .id("shelf-\(entry)")
      }
    }
    .onAppear {
      if isActiveEmpty, !loadingCategories.contains(entry), !failedCategories.contains(entry) {
        loadingCategories.insert(entry)
        loadCategory(entry)
      }
    }
  }

  private func loadCategory(_ name: String) {
    let id = tv.categoryID(for: name)
    guard !id.isEmpty else { return }
    tv.loadCategoryIfNeeded(categoryID: id, categoryName: name) { ok in
      DispatchQueue.main.async {
        loadingCategories.remove(name)
        if !ok { failedCategories.insert(name) } else { failedCategories.remove(name) }
      }
    }
  }

  private func categoryPlaceholder(_ name: String) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      sectionTitle(name, count: 0)
      if loadingCategories.contains(name) {
        HStack(spacing: 8) {
          ProgressView().tint(theme.brandTint)
          Text("正在加载分类…").font(.system(size: 13)).foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 20)
      } else {
        HStack(spacing: 8) {
          Text("该分类暂无内容").font(.system(size: 13)).foregroundStyle(theme.secondaryText)
          Button {
            failedCategories.remove(name)
            loadingCategories.insert(name)
            loadCategory(name)
          } label: {
            Text("重试").font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.accent)
          }
          .buttonStyle(.plain)
        }
        .padding(.vertical, 20)
      }
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 18)
  }

  private func chipItems(for entry: String) -> [VodItem] {
    // 每个分类只展示「有封面的热播作品」：优先读后台算好的热播榜（已过滤无封面并按热度排序），
    // 缓存尚未就绪时回退到有封面的原始列表，绝不让无封面的占位卡占住分类板块。
    if selectedChip != "全部" && selectedChip != entry { return [] }
    if let ranked = hotRanked[entry] { return ranked }
    return tv.items(inCategory: entry).filter {
      !$0.pic.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
  }

  @ViewBuilder
  private func posterCard(_ item: VodItem) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      ZStack(alignment: .topTrailing) {
        CoverImage(urlString: item.pic, cornerRadius: DesignToken.Radius.standard, maxPixel: 820)
          .frame(width: 116, height: 174)
          .clipped()
          .cornerRadius(DesignToken.Radius.standard)
        if !item.remarks.isEmpty {
          Text(item.remarks)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Color.black.opacity(0.6), in: Capsule())
            .padding(5)
            .lineLimit(1)
        }
      }
      Text(item.name)
        .font(AppFont.callout(.medium))
        .foregroundStyle(theme.primaryText)
        .lineLimit(1)
      if !item.year.isEmpty {
        Text(item.year)
          .font(.system(size: 10))
          .foregroundStyle(theme.tertiaryText)
      }
    }
    .frame(width: 116, alignment: .leading)
  }

  // MARK: - 直播入口
  private var liveEntry: some View {
    NavigationLink(destination: LiveView()) {
      HStack(spacing: 14) {
        Image(systemName: "bolt.fill")
          .font(.system(size: 22, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 46, height: 46)
          .background(Capsule().fill(Color(red: 0.62, green: 0.62, blue: 0.65)))
        VStack(alignment: .leading, spacing: 3) {
          Text("直播频道").font(AppFont.title(.bold)).foregroundStyle(theme.primaryText)
          Text("导入 m3u / txt 直播源后即可观看").font(AppFont.callout()).foregroundStyle(theme.secondaryText)
        }
        Spacer()
        Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold))
          .foregroundStyle(theme.tertiaryText)
      }
      .padding(14)
      .background(theme.panel, in: RoundedRectangle(cornerRadius: DesignToken.Radius.panel, style: .continuous))
      .padding(.horizontal, DesignToken.Layout.contentInset)
    }
    .buttonStyle(PressableCard())
    .padding(.top, 20)
  }

  // MARK: - 状态视图
  @ViewBuilder
  private var stateView: some View {
    switch tv.state {
    case .loading:
      HStack(spacing: 10) {
        ProgressView().tint(theme.secondaryText)
        Text("正在加载片源…").font(AppFont.callout()).foregroundStyle(theme.secondaryText)
      }
      .frame(maxWidth: .infinity, alignment: .center)
      .padding(.top, 40)
    case .failed(let msg):
      VStack(spacing: 12) {
        Image(systemName: "wifi.exclamationmark").font(.system(size: 30))
          .foregroundStyle(theme.tertiaryText)
        Text(msg).font(AppFont.callout()).foregroundStyle(theme.secondaryText)
          .multilineTextAlignment(.center)
        Button { tv.requestReloadAll(immediate: true) } label: {
          Text("重试").font(AppFont.callout(.semibold)).foregroundStyle(.white)
            .padding(.horizontal, 20).frame(height: 36)
            .background(Capsule().fill(theme.accent))
        }
        .buttonStyle(.plain)
      }
      .frame(maxWidth: .infinity).padding(.top, 40)
    case .idle:
      EmptyView()
    case .loaded:
      EmptyView()
    }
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
    Text("内容来自你导入的片源 · 上滑查看更多")
      .font(AppFont.micro())
      .foregroundStyle(theme.tertiaryText)
      .frame(maxWidth: .infinity, alignment: .center)
      .padding(.top, 28)
  }
}
