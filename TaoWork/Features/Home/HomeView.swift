import SwiftUI

/// 首页（万物）。Kumone 首页的完成度：大标题靠左 + 单「工作」tab + 多段横向 shelf。
/// 美化方向：原生骨架 + 极光内容层——标题用 SF Pro Rounded 做大字标，
/// 顶部一抹极光氛围光作为签名元素（只在内容层，玻璃只属于悬浮 chrome）。
/// 四段 shelf：①报数/工时入口卡 ②观看历史 ③TV 分类 ④Music ⑤壁纸。
/// 导航用 iOS 15 兼容的 `NavigationLink(destination:)`，不用 NavigationPath（iOS 16+）。
struct HomeView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var tv = TVRepository.shared
  @ObservedObject private var history = WatchHistory.shared

  var body: some View {
    NavigationView {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          scrollOffsetReader
          header.appearIn(delay: 0.02)
          entryShelf.appearIn(delay: 0.07)
          historyShelf.appearIn(delay: 0.11)
          tvCategoryShelf.appearIn(delay: 0.15)
          musicShelf.appearIn(delay: 0.19)
          wallpaperShelf.appearIn(delay: 0.23)
        }
        .padding(.bottom, DesignToken.Layout.clearance(hasMiniPlayer: true))
      }
      .coordinateSpace(name: "homeScroll")
      .background(theme.canvas.ignoresSafeArea())
      .navigationBarHidden(true)
    }
    .navigationViewStyle(.stack)
    .onAppear { tv.loadIfNeeded() }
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
    .padding(.top, 10)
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

  // MARK: - ② TV 分类 shelf

  private var tvCategories: [(String, String, String, Color)] {
    [
      ("剧集", "剧集 · 连续剧", "tv.fill", Color(red: 0.48, green: 0.44, blue: 0.91)),
      ("电影", "电影 · 院线", "film.fill", Color(red: 0.20, green: 0.72, blue: 0.54)),
      ("综艺", "综艺 · 真人秀", "sparkles.rectangle.stack.fill", Color(red: 0.29, green: 0.61, blue: 0.91)),
      ("直播", "直播 · 频道", "bolt.fill", Color(red: 0.62, green: 0.62, blue: 0.65)),
    ]
  }

  private var tvCategoryShelf: some View {
    Shelf(header: "TV") {
      ForEach(tvCategories, id: \.0) { cat in
        Group {
          if cat.0 == "直播" {
            NavigationLink(destination: LiveView()) {
              ContentCard(
                title: cat.0, subtitle: cat.1, symbol: cat.2, tint: cat.3,
                imageURL: "", badge: nil
              )
            }
          } else {
            // 用该门类最近热播的真实海报做卡片封面，无海报时 ContentCard 回退图标。
            NavigationLink(destination: CatalogView(category: cat.0, title: cat.0)) {
              ContentCard(
                title: cat.0, subtitle: cat.1, symbol: cat.2, tint: cat.3,
                imageURL: tv.cover(forEntry: cat.0), badge: nil
              )
            }
          }
        }
        .buttonStyle(PressableCard())
      }
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - ③ 观看历史（播放后真实记录，置于 TV 板块上方）

  private var historyShelf: some View {
    Shelf(header: "观看历史") {
      if history.entries.isEmpty {
        // 空态：给出明确引导，不留白（HIG feedback.md）。
        HStack(spacing: 10) {
          Image(systemName: "clock")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(theme.tertiaryText)
          Text("观看过的影片会出现在这里")
            .font(AppFont.callout())
            .foregroundStyle(theme.secondaryText)
        }
        .frame(height: DesignToken.Layout.posterHeight(width: DesignToken.Layout.cardSize))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignToken.Layout.contentInset)
      } else {
        ForEach(history.entries, id: \.id) { entry in
          NavigationLink(destination: DetailView(item: entry.toVodItem())) {
            ContentCard(
              title: entry.name,
              subtitle: entry.remarks.isEmpty ? entry.category : entry.remarks,
              symbol: "play.rectangle.fill",
              tint: theme.accent,
              imageURL: CoverImage.absolute(entry.pic, base: ""),
              badge: nil
            )
          }
          .buttonStyle(PressableCard())
        }
      }
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - ④ Music 占位 shelf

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

  // MARK: - 滚动位置读取（驱动 mini player / Dock 形态）

  @EnvironmentObject private var chrome: AppChrome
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
