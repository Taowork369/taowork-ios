import SwiftUI

/// 搜索页：搜索框 + 搜索历史 + 热门搜索 + 结果双列网格。
/// 输入即本地即时筛选，回车/点搜索触发跨站网络搜索（TVRepository.search 并行多站）。
/// HIG `search-fields.md` / `searching.md`：搜索框常驻可见，结果即时反馈。
/// 美化：统一 Rounded 标题、continuous 圆角、卡片 stagger 进场、单强调色。
struct SearchView: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var router: XiaoDouRouter
  @ObservedObject private var tv = TVRepository.shared

  @State private var query: String = ""
  @State private var history: [String] = Store.shared.json([String].self, "search_history") ?? []
  @State private var committed: Bool = false
  @State private var remoteResults: [VodItem] = []
  @State private var isSearching = false
  @FocusState private var focused: Bool

  private let hotTerms = ["电影", "电视剧", "综艺", "动漫"]

  private let columns = [
    GridItem(.flexible(), spacing: 12),
    GridItem(.flexible(), spacing: 12),
  ]

  private var results: [VodItem] {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return [] }
    // 先给即时本地反馈；本地无命中时展示跨站搜索结果。
    let local = tv.items.filter {
      $0.name.localizedCaseInsensitiveContains(q) || $0.category.contains(q)
    }
    return local.isEmpty ? remoteResults : local
  }

  var body: some View {
    NavigationView {
      VStack(spacing: 0) {
        searchBar
        ScrollView(.vertical, showsIndicators: false) {
          if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            discoverView
          } else {
            resultView
          }
        }
      }
      // 完全沉浸：搜索框与结果从 y=0 起，状态栏区显示内容底色。
      .ignoresSafeArea(edges: .top)
      .background(theme.canvas.ignoresSafeArea())
      .navigationBarHidden(true)
    }
    .navigationViewStyle(.stack)
    .onAppear { tv.loadIfNeeded() }
    // 小豆 search / find：填入关键词并立即执行跨站搜索。
    .onReceive(router.$searchToken) { _ in
      guard router.searchToken > 0 else { return }
      query = router.searchQuery
      commitSearch()
    }
  }

  // MARK: - 搜索框

  private var searchBar: some View {
    HStack(spacing: 10) {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(focused ? theme.brandTint : theme.tertiaryText)
        TextField("搜索影片 / 分类", text: $query)
          .font(AppFont.body())
          .foregroundStyle(theme.primaryText)
          .focused($focused)
          .onSubmit { commitSearch() }
        if !query.isEmpty {
          Button {
            query = ""
            committed = false
            remoteResults = []
            isSearching = false
          } label: {
            Image(systemName: "xmark.circle.fill")
              .foregroundStyle(theme.tertiaryText)
          }
          .buttonStyle(.plain)
          .accessibilityLabel("清除")
        }
      }
      .padding(.horizontal, 12)
      .frame(height: 44)
      .background(theme.secondaryFill)
      .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous))
      .overlay(
        RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous)
          .stroke(focused ? theme.brandTint.opacity(0.7) : theme.hairline, lineWidth: focused ? 1.5 : 0.5)
      )
      .animation(.easeInOut(duration: DesignToken.Motion.quick), value: focused)

      Button {
        focused = false
        commitSearch()
      } label: {
        Text("搜索")
          .font(AppFont.callout(.semibold))
          .foregroundStyle(.white)
          .frame(height: 44)
          .padding(.horizontal, 4)
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, ScreenMetrics.topSafeInset + 8)
    .padding(.bottom, 8)
  }

  // MARK: - 发现态（无输入）

  private var discoverView: some View {
    VStack(alignment: .leading, spacing: 0) {
      if !history.isEmpty {
        chipSection(title: "搜索历史", terms: history, removable: true)
      }
      chipSection(title: "热门搜索", terms: hotTerms, removable: false)
    }
    .padding(.bottom, DesignToken.Layout.clearance(hasMiniPlayer: false))
  }

  private func chipSection(title: String, terms: [String], removable: Bool) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 9) {
        Capsule().fill(theme.brandTint).frame(width: 3, height: 15)
        Text(title)
          .font(AppFont.title(.semibold))
          .foregroundStyle(theme.primaryText)
      }
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], spacing: 8) {
        ForEach(terms.indices, id: \.self) { index in
          let term = terms[index]
          HStack(spacing: 5) {
            if !removable {
              Text("\(index + 1)")
                .font(AppFont.micro(.bold))
                .foregroundStyle(index < 3 ? theme.brandTint : theme.tertiaryText)
            }
            Text(term)
              .font(AppFont.callout(.medium))
              .foregroundStyle(theme.secondaryText)
            if removable {
              Button {
                history.removeAll { $0 == term }
                Store.shared.setJSON(history, "search_history")
              } label: {
                Image(systemName: "xmark")
                  .font(.system(size: 10, weight: .semibold))
                  .foregroundStyle(theme.tertiaryText)
              }
              .buttonStyle(.plain)
            }
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 9)
          .background(theme.secondaryFill)
          .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous))
          .contentShape(Rectangle())
          .onTapGesture { query = term; commitSearch() }
        }
      }
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 18)
    .padding(.bottom, 14)
  }

  // MARK: - 结果态

  private var resultView: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("结果 · \(results.count)")
          .font(AppFont.callout(.semibold))
          .foregroundStyle(theme.tertiaryText)
        Spacer()
        if isSearching {
          ProgressView()
            .tint(theme.brandTint)
        }
      }
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.top, 12)
      .padding(.bottom, 10)

      if results.isEmpty {
        VStack(spacing: 12) {
          Image(systemName: "magnifyingglass")
            .font(.system(size: 32, weight: .regular))
            .foregroundStyle(theme.tertiaryText)
          Text(isSearching ? "正在跨站搜索…" : "没有找到「\(query)」相关内容")
            .font(AppFont.callout())
            .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
      } else {
        LazyVGrid(columns: columns, spacing: 16) {
          ForEach(results.indices, id: \.self) { index in
            let item = results[index]
            NavigationLink(destination: DetailView(item: item)) {
              resultCard(item)
            }
            .buttonStyle(PressableCard())
            .appearIn(delay: min(Double(index) * 0.03, 0.3), distance: 10)
          }
        }
        .padding(.horizontal, DesignToken.Layout.contentInset)
      }
    }
    .padding(.bottom, DesignToken.Layout.clearance(hasMiniPlayer: false))
  }

  /// 搜索结果封面必须与 CatalogView.gridCard / TVHomeView.posterCard 完全一致：
  /// 固定 2:3、GeometryReader 读取真实列宽并设置确定高度。
  /// 旧版用 0.78 + 无高度 frame，会让不同来源的封面比例和行高漂移，这里彻底移除。
  private func resultCard(_ item: VodItem) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      GeometryReader { geo in
        CoverImage(urlString: item.pic, cornerRadius: DesignToken.Radius.large)
          .frame(width: geo.size.width, height: geo.size.width / DesignToken.Layout.posterAspect)
          .clipped()
          .cornerRadius(DesignToken.Radius.large)
      }
      .aspectRatio(DesignToken.Layout.posterAspect, contentMode: .fit)

      Text(item.name)
        .font(AppFont.body(.medium))
        .foregroundStyle(theme.primaryText)
        .lineLimit(2)
        .multilineTextAlignment(.leading)
        .frame(height: 40, alignment: .top)
    }
  }

  private func commitSearch() {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return }
    committed = true
    if !history.contains(q) {
      history.insert(q, at: 0)
      if history.count > 8 { history.removeLast() }
      Store.shared.setJSON(history, "search_history")
    }
    remoteResults = []
    isSearching = true
    tv.search(keyword: q) { found in
      self.remoteResults = found
      self.isSearching = false
    }
  }
}
