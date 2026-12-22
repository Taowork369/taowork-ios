import SwiftUI

/// 搜索页：搜索框 + 搜索历史 + 热门搜索 + 结果双列网格。
/// 输入即本地即时筛选；回车/点搜索「提交」后才触发跨站网络搜索（TVRepository.search 并行多站）。
/// committedQuery 区分「正在输入」与「已提交」；searchToken 作废过期请求，避免旧结果覆盖新词。
/// HIG `search-fields.md` / `searching.md`：搜索框常驻可见，结果即时反馈。
/// 美化：统一 Rounded 标题、continuous 圆角、卡片 stagger 进场、单强调色。
struct SearchView: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var router: XiaoDouRouter
  @ObservedObject private var tv = TVRepository.shared

  @State private var query: String = ""
  @State private var history: [String] = Store.shared.json([String].self, "search_history") ?? []
  /// 已提交的网络搜索词。为空表示当前只是输入态，只展示本地命中。
  @State private var committedQuery: String = ""
  /// 每次输入变化 / 提交 / 清空都换新，回调里校验，作废旧请求。
  @State private var searchToken = UUID()
  @State private var remoteResults: [VodItem] = []
  @State private var isSearching = false
  @FocusState private var focused: Bool

  private let hotTerms = ["电影", "电视剧", "综艺", "动漫"]

  private let columns = [
    GridItem(.flexible(), spacing: 12),
    GridItem(.flexible(), spacing: 12),
  ]

  private var trimmedQuery: String {
    query.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  /// 是否已提交且输入未再变化。
  private var isCommitted: Bool {
    !committedQuery.isEmpty && trimmedQuery == committedQuery
  }

  private var localHits: [VodItem] {
    let q = trimmedQuery
    guard !q.isEmpty else { return [] }
    return tv.items.filter {
      $0.name.localizedCaseInsensitiveContains(q) || $0.category.contains(q)
    }
  }

  private var results: [VodItem] {
    let q = trimmedQuery
    guard !q.isEmpty else { return [] }
    let local = localHits
    // 未提交：只给即时本地反馈，不展示任何远程结果。
    guard isCommitted else { return local }
    // 已提交：本地 + 远程按 id 去重，本地在前。本地有 1 条也不能吞掉远程多条。
    var seen: Set<String> = []
    var merged: [VodItem] = []
    for item in local + remoteResults where seen.insert(item.id).inserted {
      merged.append(item)
    }
    return merged
  }

  var body: some View {
    NavigationView {
      VStack(spacing: 0) {
        searchBar
        ScrollView(.vertical, showsIndicators: false) {
          if trimmedQuery.isEmpty {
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
    // 输入变化：立即清空远程结果与加载态，并作废进行中的请求。
    // query == committedQuery 说明是程序化提交（小豆 / 热门词），即将或已经 commitSearch，不在此处失效。
    .onChange(of: query) { _ in
      guard trimmedQuery != committedQuery else { return }
      searchToken = UUID()
      remoteResults = []
      isSearching = false
    }
    // 小豆 search / find：填入关键词并走同一 commitSearch，保证输入框/历史/结果一致。
    .onReceive(router.$searchToken) { _ in
      guard router.searchToken > 0 else { return }
      let q = router.searchQuery
      // 先标记已提交，避免随后的 onChange 把刚发起的请求作废。
      committedQuery = q
      query = q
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
          Button { clearAll() } label: {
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
        Text(isCommitted ? "共 \(results.count) 条结果" : "本地 \(results.count) 条 · 按搜索键搜索全网")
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
          Text(emptyMessage)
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

  private var emptyMessage: String {
    if isSearching { return "正在跨站搜索…" }
    if !isCommitted { return "按键盘搜索键搜索全网" }
    return "没有找到「\(query)」相关内容"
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

  // MARK: - 动作

  private func clearAll() {
    query = ""
    committedQuery = ""
    searchToken = UUID()   // 作废进行中的搜索
    remoteResults = []
    isSearching = false
  }

  private func commitSearch() {
    let q = trimmedQuery
    guard !q.isEmpty else { return }
    committedQuery = q

    // 历史：去重、最多 8 条、最新置顶。
    history.removeAll { $0 == q }
    history.insert(q, at: 0)
    if history.count > 8 { history = Array(history.prefix(8)) }
    Store.shared.setJSON(history, "search_history")

    // 换新 token，回调只认本次请求；旧请求即使晚到也不会覆盖新词结果。
    searchToken = UUID()
    let token = searchToken
    remoteResults = []
    isSearching = true
    tv.search(keyword: q, onUpdate: { found in
      DispatchQueue.main.async {
        guard token == self.searchToken else { return }
        self.remoteResults = found
        self.isSearching = false
      }
    }, onFinish: {
      DispatchQueue.main.async {
        guard token == self.searchToken else { return }
        self.isSearching = false
      }
    })
  }
}
