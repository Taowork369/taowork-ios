import SwiftUI

/// 二级页：Kumone 精选式 —— 大标题 + 横向筛选 chips + 双列封面网格。
/// 数据接 TVRepository（现有 maccms 协议）。含加载/空/错误态。
/// 用 iOS 15 兼容的 NavigationView，返回按钮由系统提供（HIG `tab-bars.md` / 导航约定）。
struct CatalogView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var tv = TVRepository.shared

  let category: String
  let title: String

  private let columns = [
    GridItem(.flexible(), spacing: 12),
    GridItem(.flexible(), spacing: 12),
  ]

  private var chips: [String] {
    ["全部"] + tv.categories(forEntry: category)
  }

  private var filtered: [VodItem] {
    // 先按入口大类收敛，再按选中的 chip 细分。
    let pool = tv.items(forEntry: category)
    if selectedChip == "全部" { return pool }
    return pool.filter { $0.category.contains(selectedChip) || $0.tag.contains(selectedChip) }
  }

  @State private var selectedChip: String = "全部"

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        bigTitle.appearIn(delay: 0.02)
        heroBanner.appearIn(delay: 0.05)
        chipRow.appearIn(delay: 0.08)
        contentGrid.appearIn(delay: 0.12)
      }
      .padding(.bottom, 32)
    }
    .background(theme.canvas.ignoresSafeArea())
    // 大标题已由 bigTitle 自定义渲染，导航标题留空避免双重标题（返回按钮仍在）。
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
    .onAppear {
      tv.loadIfNeeded()
      // 入口名（剧集/电影/综艺）是大类，不是源里的真实分类名，
      // 默认必须选「全部」，否则 chip 对不上会显示空页。
      selectedChip = "全部"
    }
    .hidesFloatingChrome()
  }

  // MARK: - 大标题

  private var bigTitle: some View {
    Text(title)
      .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
      .foregroundStyle(theme.primaryText)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.top, 8)
      .padding(.bottom, 14)
  }

  // MARK: - MarcoMovie 式 hero：真实海报 + 渐变遮罩 + 一句话信息
  /// 取当前筛选结果第一条作为焦点内容；无结果时不占位、不留白块。
  private var heroBanner: some View {
    Group {
      if let featured = filtered.first {
        NavigationLink(destination: DetailView(item: featured)) {
          ZStack(alignment: .leading) {
            CoverImage(urlString: featured.pic, cornerRadius: 0)
              .frame(height: 190)
              .clipped()
              .overlay(
                LinearGradient(
                  colors: [Color.black.opacity(0.05), Color.black.opacity(0.78)],
                  startPoint: .top, endPoint: .bottom
                )
              )
              .overlay(
                LinearGradient(
                  colors: [Color.black.opacity(0.62), Color.black.opacity(0.05)],
                  startPoint: .leading, endPoint: .trailing
                )
              )

            VStack(alignment: .leading, spacing: 8) {
              Text(featured.name)
                .font(AppFont.title(.bold))
                .foregroundStyle(.white)
                .lineLimit(2)
              if !featured.remarks.isEmpty {
                Text(featured.remarks)
                  .font(AppFont.callout(.medium))
                  .foregroundStyle(.white.opacity(0.78))
                  .lineLimit(2)
              }
              HStack(spacing: 6) {
                Image(systemName: "play.fill")
                  .font(.system(size: 12, weight: .bold))
                Text("查看详情")
                  .font(AppFont.callout(.semibold))
              }
              .foregroundStyle(.white)
              .padding(.horizontal, 12)
              .padding(.vertical, 7)
              .background(Capsule().fill(Color.white.opacity(0.22)))
              .overlay(Capsule().stroke(Color.white.opacity(0.35), lineWidth: 0.5))
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
          }
          .frame(height: 190)
          .cornerRadius(DesignToken.Radius.card)
          .padding(.horizontal, DesignToken.Layout.contentInset)
        }
        .buttonStyle(PressableCard())
      }
    }
    .padding(.bottom, 16)
  }

  // MARK: - 横向筛选 chips

  private var chipRow: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ForEach(chips, id: \.self) { chip in
          Button {
            withAnimation(.easeInOut(duration: DesignToken.Motion.quick)) {
              selectedChip = chip
            }
          } label: {
            Text(chip)
              .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
              .foregroundStyle(selectedChip == chip ? Color.white : theme.secondaryText)
              .padding(.horizontal, 14)
              .padding(.vertical, 8)
              .background(
                Capsule().fill(selectedChip == chip ? theme.accent : theme.secondaryFill)
              )
              .frame(height: 32)
          }
          .buttonStyle(.plain)
          .accessibilityLabel(chip)
        }
      }
      .padding(.horizontal, DesignToken.Layout.contentInset)
    }
    .padding(.bottom, 16)
  }

  // MARK: - 双列网格 / 状态

  @ViewBuilder
  private var contentGrid: some View {
    switch tv.state {
    case .loaded:
      if filtered.isEmpty {
        emptyState(symbol: "tray", text: "「\(selectedChip)」下暂时没有内容")
      } else {
        LazyVGrid(columns: columns, spacing: 16) {
          ForEach(filtered, id: \.id) { item in
            NavigationLink(destination: DetailView(item: item)) {
              gridCard(item)
            }
            .buttonStyle(PressableCard())
          }
        }
        .padding(.horizontal, DesignToken.Layout.contentInset)
      }
    case .loading:
      LazyVGrid(columns: columns, spacing: 16) {
        ForEach(0..<6, id: \.self) { _ in skeletonCard }
      }
      .padding(.horizontal, DesignToken.Layout.contentInset)
    case .failed(let message):
      VStack(spacing: 12) {
        Image(systemName: "wifi.exclamationmark")
          .font(.system(size: 32, weight: .regular))
          .foregroundStyle(theme.tertiaryText)
        Text(message)
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.secondaryText)
          .multilineTextAlignment(.center)
        Button {
          tv.requestReloadAll(immediate: true)
        } label: {
          Text("重试")
            .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(Capsule().fill(theme.accent))
        }
        .buttonStyle(.plain)
      }
      .frame(maxWidth: .infinity)
      .padding(.top, 80)
    case .idle:
      emptyState(symbol: "hand.raised", text: "正在准备内容")
    }
  }

  /// 双列网格卡片：封面 + 标题（Kumone 精选页观感）。
  /// 封面按 2:3 固定宽高比 + GeometryReader 读取实际列宽，
  /// 且标题区固定高度，确保每行卡片等高、不重叠（修复旧版大小不一/错综重叠）。
  private func gridCard(_ item: VodItem) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      GeometryReader { geo in
        ZStack(alignment: .topTrailing) {
          CoverImage(urlString: item.pic, cornerRadius: DesignToken.Radius.standard)
            .frame(width: geo.size.width, height: geo.size.width / DesignToken.Layout.posterAspect)
            .clipped()
            .cornerRadius(DesignToken.Radius.standard)

          if !item.remarks.isEmpty {
            Text(item.remarks)
              .font(.system(size: DesignToken.Typography.caption, weight: .semibold))
              .foregroundStyle(.white)
              .padding(.horizontal, 6)
              .padding(.vertical, 3)
              .background(Color.black.opacity(0.55))
              .cornerRadius(DesignToken.Radius.badge)
              .padding(6)
              .lineLimit(1)
          }
        }
      }
      // 封面高度 = 列宽 / 2:3 比例；列宽由父级网格给定。
      .aspectRatio(DesignToken.Layout.posterAspect, contentMode: .fit)

      // 标题固定两行高度，避免长短标题导致行高跳动。
      Text(item.name)
        .font(.system(size: DesignToken.Typography.body, weight: .medium))
        .foregroundStyle(theme.primaryText)
        .lineLimit(2)
        .multilineTextAlignment(.leading)
        .frame(height: 40, alignment: .top)
    }
  }

  private var skeletonCard: some View {
    VStack(alignment: .leading, spacing: 8) {
      RoundedRectangle(cornerRadius: DesignToken.Radius.standard)
        .fill(theme.secondaryFill)
        .aspectRatio(DesignToken.Layout.posterAspect, contentMode: .fit)
      RoundedRectangle(cornerRadius: DesignToken.Radius.badge)
        .fill(theme.secondaryFill)
        .frame(height: 12)
    }
  }

  private func emptyState(symbol: String, text: String) -> some View {
    VStack(spacing: 12) {
      Image(systemName: symbol)
        .font(.system(size: 32, weight: .regular))
        .foregroundStyle(theme.tertiaryText)
      Text(text)
        .font(.system(size: DesignToken.Typography.footnote))
        .foregroundStyle(theme.secondaryText)
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 80)
  }
}
