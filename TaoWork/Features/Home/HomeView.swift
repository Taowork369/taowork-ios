import SwiftUI

/// 首页（万物）。Kumone 首页的完成度：大标题靠左 + 单「工作」tab + 多段横向 shelf。
/// 四段 shelf：①报数/工时入口卡 ②TV 分类 ③热播/继续观看（接 TVRepository 真实数据）④Music 占位。
/// 每段都可左右滑动；入口卡与卡片数量后期可扩展。
/// 导航用 iOS 15 兼容的 `NavigationLink(destination:)`，不用 NavigationPath（iOS 16+）。
struct HomeView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var tv = TVRepository.shared

  var body: some View {
    NavigationView {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          scrollOffsetReader
          header
          entryShelf
          tvCategoryShelf
          hotVodShelf
          musicShelf
          wallpaperShelf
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

  // MARK: - 顶部：大标题靠左 + 单「工作」tab + 铃铛

  private var header: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .center) {
        Text("Tao·万物")
          .font(.system(size: DesignToken.Typography.largeTitle, weight: .semibold))
          .foregroundStyle(theme.primaryText)
        Spacer(minLength: 8)
        Button {
          // 占位：通知入口。
        } label: {
          Image(systemName: "bell")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(theme.primaryText)
            .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.minTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("通知")
      }

      // 单 tab：Kumone 式选中态下划线（点击占位，不跳转）。
      HStack(spacing: 20) {
        Text("工作")
          .font(.system(size: DesignToken.Typography.body, weight: .semibold))
          .foregroundStyle(theme.primaryText)
          .overlay(alignment: .bottom) {
            Rectangle()
              .fill(theme.accent)
              .frame(height: 2)
              .offset(y: 6)
          }
      }
      .frame(height: DesignToken.Layout.minTouchTarget)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 8)
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - ① 报数 / 工时入口卡（可横滑、可扩展）

  private var entryShelf: some View {
    Shelf(header: "快捷入口") {
      EntryCard(kind: .report, isDark: theme.isDark) {
        // 入口：报数功能（后续迁入对应功能页）。
      }
      EntryCard(kind: .shift, isDark: theme.isDark) {
        // 入口：班次工时功能。
      }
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
            NavigationLink(destination: CatalogView(category: cat.0, title: cat.0)) {
              ContentCard(
                title: cat.0, subtitle: cat.1, symbol: cat.2, tint: cat.3,
                imageURL: "", badge: nil
              )
            }
          }
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - ③ 热播 / 继续观看（真实数据）

  private var hotVodShelf: some View {
    Shelf(header: "热播 · 继续观看", actionTitle: "更多") {
      if case .loaded = tv.state {
        ForEach(Array(tv.items.prefix(12)), id: \.id) { item in
          NavigationLink(destination: CatalogView(category: item.category.isEmpty ? "全部" : item.category,
                                                   title: item.name)) {
            ContentCard(
              title: item.name,
              subtitle: item.remarks.isEmpty ? item.category : item.remarks,
              symbol: "play.rectangle.fill",
              tint: theme.accent,
              imageURL: CoverImage.absolute(item.pic, base: ""),
              badge: item.year.isEmpty ? nil : item.year
            )
          }
          .buttonStyle(.plain)
        }
      } else if case .loading = tv.state {
        ForEach(0..<4, id: \.self) { _ in
          RoundedRectangle(cornerRadius: DesignToken.Radius.standard)
            .fill(theme.secondaryFill)
            .frame(width: DesignToken.Layout.cardSize, height: DesignToken.Layout.cardSize)
            .overlay(ProgressView().tint(theme.secondaryText))
        }
      } else {
        // 失败/空态：给出可点重试，不空着（HIG feedback.md）。
        Button {
          tv.reload()
        } label: {
          VStack(spacing: 8) {
            Image(systemName: "arrow.triangle.2.circlepath")
              .font(.system(size: 24, weight: .semibold))
            Text("加载内容")
              .font(.system(size: DesignToken.Typography.footnote))
          }
          .foregroundStyle(theme.secondaryText)
          .frame(width: DesignToken.Layout.cardSize, height: DesignToken.Layout.cardSize)
          .background(theme.secondaryFill)
          .cornerRadius(DesignToken.Radius.standard)
        }
        .buttonStyle(.plain)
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
            Text(item.name)
              .font(.system(size: DesignToken.Typography.body, weight: .medium))
              .foregroundStyle(theme.primaryText)
              .lineLimit(1)
          }
          .frame(width: DesignToken.Layout.cardSize, alignment: .leading)
        }
        .buttonStyle(.plain)
      }
    }
  }

  // MARK: - 滚动位置读取（驱动 mini player / Dock 形态）

  @EnvironmentObject private var chrome: AppChrome

  private var scrollOffsetReader: some View {
    GeometryReader { geo in
      Color.clear
        .preference(key: ScrollOffsetKey.self, value: geo.frame(in: .named("homeScroll")).minY)
        .onPreferenceChange(ScrollOffsetKey.self) { offset in
          // 向上滚动（minY 变负且超过阈值）→ 收起宽播放条，Dock 进入紧凑形态。
          let compact = offset < -60
          if compact != chrome.dockCompact {
            withAnimation(.easeInOut(duration: DesignToken.Motion.quick)) {
              chrome.dockCompact = compact
            }
          }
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
