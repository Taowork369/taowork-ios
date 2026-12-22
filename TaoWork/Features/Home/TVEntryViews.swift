import SwiftUI

/// 「澳门的朋友」板块的二级页：喜欢 / 播放历史。
/// 与 Music 板块一致：大标题 + 2:3 封面网格，iOS 15 NavigationView 兼容。
struct FavoritesView: View {
  @EnvironmentObject var theme: AppTheme
  @Environment(\.presentationMode) var presentationMode
  @ObservedObject private var tv = TVRepository.shared
  @ObservedObject private var favorites = FavoriteStore.shared

  private let columns = [
    GridItem(.flexible(), spacing: 12),
    GridItem(.flexible(), spacing: 12),
  ]

  /// 按加入时间倒序，最新收藏在最前；完整封面直接来自收藏记录，
  /// 即使该片已不在当前已加载片源中也能显示并可点进详情。
  private var items: [VodItem] {
    favorites.entries.map { $0.toVodItem() }
  }

  var body: some View {
    ZStack(alignment: .topLeading) {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          Text("喜欢")
            .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
            .foregroundStyle(theme.primaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DesignToken.Layout.contentInset)
            .padding(.top, ScreenMetrics.topSafeInset + 8)
            .padding(.bottom, 14)

          if items.isEmpty {
            emptyState("还没有收藏的影片，在详情页点右上角爱心即可加入")
          } else {
            LazyVGrid(columns: columns, spacing: 16) {
              ForEach(items, id: \.id) { item in
                NavigationLink(destination: DetailView(item: item)) {
                  entryCard(item)
                }
                .buttonStyle(PressableCard())
              }
            }
            .padding(.horizontal, DesignToken.Layout.contentInset)
          }
        }
        .padding(.bottom, 32)
      }
      .background(theme.canvas.ignoresSafeArea())

      // 自定义返回：宿主隐藏了系统导航栏，必须自带返回，否则进去出不来。
      Button { presentationMode.wrappedValue.dismiss() } label: {
        Image(systemName: "chevron.left")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(theme.primaryText)
          .frame(width: 40, height: 40)
          .background(.regularMaterial, in: Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("返回")
      .padding(.leading, DesignToken.Layout.contentInset - 6)
      .padding(.top, ScreenMetrics.topSafeInset - 2)
    }
    .navigationBarHidden(true)
    .onAppear {
      tv.loadIfNeeded()
      DebugRegistry.shared.register("favorites.back") { presentationMode.wrappedValue.dismiss() }
    }
    .hidesFloatingChrome()
  }

  private func entryCard(_ item: VodItem) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      CoverImage(urlString: item.pic, cornerRadius: DesignToken.Radius.standard)
        .aspectRatio(DesignToken.Layout.posterAspect, contentMode: .fit)
        .clipped()
        .cornerRadius(DesignToken.Radius.standard)
      Text(item.name)
        .font(.system(size: DesignToken.Typography.body, weight: .medium))
        .foregroundStyle(theme.primaryText)
        .lineLimit(2)
        .frame(height: 40, alignment: .top)
    }
  }

  private func emptyState(_ text: String) -> some View {
    VStack(spacing: 12) {
      Image(systemName: "heart").font(.system(size: 32)).foregroundStyle(theme.tertiaryText)
      Text(text)
        .font(.system(size: DesignToken.Typography.footnote))
        .foregroundStyle(theme.secondaryText)
        .multilineTextAlignment(.center)
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 80)
    .padding(.horizontal, DesignToken.Layout.contentInset)
  }
}

/// 播放历史页：复用 WatchHistory，点击进入对应详情（带站点身份）。
struct TVHistoryView: View {
  @EnvironmentObject var theme: AppTheme
  @Environment(\.presentationMode) var presentationMode
  @ObservedObject private var history = WatchHistory.shared

  var body: some View {
    ZStack(alignment: .topLeading) {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          Text("播放历史")
            .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
            .foregroundStyle(theme.primaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DesignToken.Layout.contentInset)
            .padding(.top, ScreenMetrics.topSafeInset + 8)
            .padding(.bottom, 14)

          if history.entries.isEmpty {
            VStack(spacing: 12) {
              Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 32)).foregroundStyle(theme.tertiaryText)
              Text("还没有播放记录")
                .font(.system(size: DesignToken.Typography.footnote))
                .foregroundStyle(theme.secondaryText)
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 80)
          } else {
            LazyVStack(spacing: 10) {
              ForEach(history.entries, id: \.id) { entry in
                NavigationLink(destination: DetailView(item: entry.toVodItem())) {
                  HStack(spacing: 12) {
                    CoverImage(urlString: entry.pic, cornerRadius: DesignToken.Radius.standard)
                      .frame(width: 54, height: 76)
                      .clipped()
                      .cornerRadius(DesignToken.Radius.standard)
                    VStack(alignment: .leading, spacing: 4) {
                      Text(entry.name)
                        .font(.system(size: DesignToken.Typography.body, weight: .medium))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(2)
                      if !entry.category.isEmpty {
                        Text(entry.category)
                          .font(.system(size: DesignToken.Typography.caption))
                          .foregroundStyle(theme.tertiaryText)
                      }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                      .font(.system(size: 12, weight: .semibold))
                      .foregroundStyle(theme.tertiaryText)
                  }
                  .padding(10)
                  .background(theme.panel, in: RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous))
                }
                .buttonStyle(PressableCard())
              }
            }
            .padding(.horizontal, DesignToken.Layout.contentInset)
          }
        }
        .padding(.bottom, 32)
      }
      .background(theme.canvas.ignoresSafeArea())

      // 自定义返回：宿主隐藏了系统导航栏，必须自带返回，否则进去出不来。
      Button { presentationMode.wrappedValue.dismiss() } label: {
        Image(systemName: "chevron.left")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(theme.primaryText)
          .frame(width: 40, height: 40)
          .background(.regularMaterial, in: Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("返回")
      .padding(.leading, DesignToken.Layout.contentInset - 6)
      .padding(.top, ScreenMetrics.topSafeInset - 2)
    }
    .navigationBarHidden(true)
    .onAppear {
      DebugRegistry.shared.register("history.back") { presentationMode.wrappedValue.dismiss() }
    }
    .hidesFloatingChrome()
  }
}
