import SwiftUI

/// 搜索页：搜索框 + 搜索历史 + 热门搜索 + 结果双列网格。
/// 接 TVRepository 现有数据做本地筛选；真实网络搜索动作后续挂接。
/// HIG `search-fields.md` / `searching.md`：搜索框常驻可见，结果即时反馈。
struct SearchView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var tv = TVRepository.shared

  @State private var query: String = ""
  @State private var history: [String] = ["报数", "直播源", "排班"]
  @State private var committed: Bool = false
  @State private var remoteResults: [VodItem] = []
  @State private var isSearching = false

  private let hotTerms = ["热播影视", "排行榜", "工时统计", "4K 电影"]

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
      .background(theme.canvas.ignoresSafeArea())
      .navigationBarHidden(true)
    }
    .navigationViewStyle(.stack)
    .onAppear { tv.loadIfNeeded() }
  }

  // MARK: - 搜索框

  private var searchBar: some View {
    HStack(spacing: 8) {
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(theme.tertiaryText)
        TextField("搜索影片 / 分类", text: $query)
          .font(.system(size: DesignToken.Typography.body))
          .foregroundStyle(theme.primaryText)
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
      .frame(height: 40)
      .background(theme.secondaryFill)
      .cornerRadius(DesignToken.Radius.large)

      Button {
        commitSearch()
      } label: {
        Text("搜索")
          .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
          .foregroundStyle(theme.accent)
          .frame(height: 40)
      }
      .buttonStyle(.plain)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.vertical, 8)
  }

  // MARK: - 发现态（无输入）

  private var discoverView: some View {
    VStack(alignment: .leading, spacing: 0) {
      if !history.isEmpty {
        chipSection(title: "搜索历史", terms: history, removable: true)
      }
      chipSection(title: "热门搜索", terms: hotTerms, removable: false)
    }
    .padding(.bottom, DesignToken.Layout.clearance(hasMiniPlayer: true))
  }

  private func chipSection(title: String, terms: [String], removable: Bool) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(title)
        .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
        .foregroundStyle(theme.primaryText)
      LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 8)], spacing: 8) {
        ForEach(terms, id: \.self) { term in
          HStack(spacing: 4) {
            Text(term)
              .font(.system(size: DesignToken.Typography.footnote))
              .foregroundStyle(theme.secondaryText)
            if removable {
              Button {
                history.removeAll { $0 == term }
              } label: {
                Image(systemName: "xmark")
                  .font(.system(size: 10, weight: .semibold))
                  .foregroundStyle(theme.tertiaryText)
              }
              .buttonStyle(.plain)
            }
          }
          .padding(.horizontal, 12)
          .padding(.vertical, 8)
          .background(theme.secondaryFill)
          .cornerRadius(DesignToken.Radius.large)
          .onTapGesture { query = term; commitSearch() }
        }
      }
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 16)
    .padding(.bottom, 12)
  }

  // MARK: - 结果态

  private var resultView: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("结果 · \(results.count)")
          .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
          .foregroundStyle(theme.tertiaryText)
        Spacer()
        if isSearching {
          ProgressView()
            .tint(theme.secondaryText)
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
            .font(.system(size: DesignToken.Typography.footnote))
            .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
      } else {
        LazyVGrid(columns: columns, spacing: 16) {
          ForEach(results, id: \.id) { item in
            NavigationLink(destination: DetailView(item: item)) {
              VStack(alignment: .leading, spacing: 8) {
                CoverImage(urlString: item.pic, cornerRadius: DesignToken.Radius.standard)
                  .aspectRatio(0.78, contentMode: .fill)
                  .frame(maxWidth: .infinity)
                  .clipped()
                  .cornerRadius(DesignToken.Radius.standard)
                Text(item.name)
                  .font(.system(size: DesignToken.Typography.body, weight: .medium))
                  .foregroundStyle(theme.primaryText)
                  .lineLimit(2)
              }
            }
            .buttonStyle(.plain)
          }
        }
        .padding(.horizontal, DesignToken.Layout.contentInset)
      }
    }
    .padding(.bottom, DesignToken.Layout.clearance(hasMiniPlayer: true))
  }

  private func commitSearch() {
    let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !q.isEmpty else { return }
    committed = true
    if !history.contains(q) {
      history.insert(q, at: 0)
      if history.count > 8 { history.removeLast() }
    }
    remoteResults = []
    isSearching = true
    tv.search(keyword: q) { found in
      self.remoteResults = found
      self.isSearching = false
    }
  }
}
