import SwiftUI

/// 首页（万物）。Kumone 首页的完成度：大标题靠左 + 单「工作」tab + 多段横向 shelf。
/// 美化方向：原生骨架 + 极光内容层——标题用 SF Pro Rounded 做大字标，
/// 顶部一抹极光氛围光作为签名元素（只在内容层，玻璃只属于悬浮 chrome）。
/// 三段 shelf：①报数/工时入口卡 ②TV 板块入口 ③Music / 壁纸（观看历史已按要求移除）。
/// 导航用 iOS 15 兼容的 `NavigationLink(destination:)`，不用 NavigationPath（iOS 16+）。
struct HomeView: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var chrome: AppChrome
  @EnvironmentObject var router: XiaoDouRouter
  @ObservedObject private var tv = TVRepository.shared

  var body: some View {
    NavigationView {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          scrollOffsetReader
          header.appearIn(delay: 0.02)
          entryShelf.appearIn(delay: 0.07)
          tvCategoryShelf.appearIn(delay: 0.11)
          musicShelf.appearIn(delay: 0.19)
          wallpaperShelf.appearIn(delay: 0.23)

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
      // 完全沉浸：内容从物理屏幕顶端 y=0 开始，状态栏图标区显示极光/内容。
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
  }

  // MARK: - 顶部：品牌字标 + 签名极光 + 单「工作」tab + 铃铛

  private var header: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .center) {
        VStack(alignment: .leading, spacing: 3) {
          // 签名大字标：Rounded semibold，中间「·」用品牌色点亮。
          HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("Tao")
              .font(AppFont.hero(.bold))
              .foregroundStyle(theme.primaryText)
            Text("·")
              .font(AppFont.hero(.bold))
              .foregroundStyle(theme.brandTint)
            Text("万物")
              .font(AppFont.hero(.bold))
              .foregroundStyle(theme.primaryText)
          }
          // 副标：给大字标一个安静的注脚，克制不喧宾夺主。
          Text("你的工作与生活，都在这里")
            .font(AppFont.callout())
            .foregroundStyle(theme.secondaryText)
        }

        Spacer(minLength: 8)

        Button {
          // 占位：通知入口。
        } label: {
          ZStack(alignment: .topTrailing) {
            Image(systemName: "bell")
              .font(.system(size: 19, weight: .semibold))
              .foregroundStyle(theme.primaryText)
              .frame(width: DesignToken.Layout.minTouchTarget,
                     height: DesignToken.Layout.minTouchTarget)
            // 未读提示点：状态用颜色 + 形状双通道（HIG accessibility.md）。
            Circle()
              .fill(Color.red)
              .frame(width: 8, height: 8)
              .offset(x: 12, y: 10)
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("通知")
      }

      // 单 tab：Kumone 式选中态下划线（点击占位，不跳转）。
      HStack(spacing: 20) {
        Text("工作")
          .font(AppFont.body(.semibold))
          .foregroundStyle(theme.primaryText)
          .overlay(alignment: .bottom) {
            Capsule()
              .fill(theme.brandTint)
              .frame(width: 22, height: 3)
              .offset(y: 7)
          }
      }
      .frame(height: DesignToken.Layout.minTouchTarget)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    // 文字控件按状态栏高度内缩，背景/极光仍从 y=0 铺满（mm 的 floating header 同款分层）。
    .padding(.top, ScreenMetrics.topSafeInset + 10)
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
    .background(
      // 极光只在标题区域淡淡铺一层，随滚动被内容盖过，不侵入卡片层。
      LinearGradient(
        colors: theme.aurora.map { $0.opacity(theme.isDark ? 0.16 : 0.11) },
        startPoint: .topLeading, endPoint: .bottomTrailing
      )
      .blur(radius: 34)
      .offset(y: -40)
      .allowsHitTesting(false)
    )
  }

  // MARK: - ① 报数 / 工时入口卡（可横滑、可扩展）

  private var entryShelf: some View {
    Shelf(header: nil) {
      NavigationLink(destination: ReportView()) {
        EntryCard(kind: .report, isDark: theme.isDark)
      }
      .buttonStyle(PressableCard())
      NavigationLink(destination: ScheduleView()) {
        EntryCard(kind: .shift, isDark: theme.isDark)
      }
      .buttonStyle(PressableCard())
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - ② TV 板块入口（单一入口 → 完整影院板块）

  /// 「澳门的朋友」板块：与 Music 同构的横向卡片 shelf。
  /// 每张卡都有明确落点：视频资源进原 TV 全屏板块，喜欢/历史/导入源/直播进对应页面。
  private var tvCategoryShelf: some View {
    Shelf(header: "澳门的朋友") {
      Button { router.openTV = true } label: {
        ContentCard(
          title: "视频资源", subtitle: "剧集 · 电影 · 综艺", symbol: "play.rectangle.fill",
          tint: Color(red: 0.62, green: 0.42, blue: 0.86),
          imageURL: tv.cover(forEntry: "剧集"), badge: "TV"
        )
      }
      .buttonStyle(PressableCard())

      NavigationLink(destination: FavoritesView()) {
        ContentCard(
          title: "喜欢", subtitle: "我的收藏", symbol: "heart.fill",
          tint: Color(red: 0.92, green: 0.38, blue: 0.52),
          imageURL: "", badge: nil
        )
      }
      .buttonStyle(PressableCard())

      NavigationLink(destination: TVHistoryView()) {
        ContentCard(
          title: "播放历史", subtitle: "继续观看", symbol: "clock.arrow.circlepath",
          tint: Color(red: 0.28, green: 0.62, blue: 0.82),
          imageURL: "", badge: nil
        )
      }
      .buttonStyle(PressableCard())

      NavigationLink(destination: SourceManageView()) {
        ContentCard(
          title: "导入源", subtitle: "管理订阅", symbol: "square.and.arrow.down.fill",
          tint: Color(red: 0.30, green: 0.72, blue: 0.56),
          imageURL: "", badge: nil
        )
      }
      .buttonStyle(PressableCard())

      NavigationLink(destination: LiveView()) {
        ContentCard(
          title: "直播频道", subtitle: "m3u / txt", symbol: "antenna.radiowaves.left.and.right",
          tint: Color(red: 0.94, green: 0.58, blue: 0.28),
          imageURL: "", badge: nil
        )
      }
      .buttonStyle(PressableCard())
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - ③ Music 占位 shelf

  private var musicCats: [(String, String, Color)] {
    [
      ("排行榜", "chart.bar.fill", Color(red: 0.89, green: 0.38, blue: 0.56)),
      ("歌单", "music.note.list", Color(red: 0.94, green: 0.56, blue: 0.31)),
      ("歌手", "mic.fill", Color(red: 0.29, green: 0.61, blue: 0.91)),
      ("新歌", "disc.fill", Color(red: 0.53, green: 0.45, blue: 0.81)),
    ]
  }

  private var musicShelf: some View {
    Shelf(header: "Music") {
      ForEach(musicCats, id: \.0) { cat in
        ContentCard(
          title: cat.0, subtitle: "即将开放", symbol: cat.1, tint: cat.2,
          imageURL: "", badge: nil
        )
        .frame(width: DesignToken.Layout.cardSize)
      }
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - ⑤ 壁纸 shelf（与 TV/Music 同构）

  private var wallpaperShelf: some View {
    Shelf(header: "壁纸", actionTitle: "更多") {
      ForEach(WallpaperData.all, id: \.id) { item in
        NavigationLink(destination: WallpaperView()) {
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
