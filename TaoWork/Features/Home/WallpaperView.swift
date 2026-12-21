import SwiftUI

/// 壁纸板块：与 TV/Music 同样的 UI 逻辑 —— 首页横滑 shelf + 二级页（大标题 + chips + 双列网格）。
/// 当前用渐变色块占位（反 slop：低饱和、有层次，不用灰方块），后续接真实壁纸源只需替换数据层。
struct WallpaperItem: Identifiable, Hashable {
  let id: String
  let name: String
  let tags: [String]
  let colors: [String]  // 十六进制渐变色，仅此处固定（占位视觉，不随主题）

  init(id: String, name: String, tags: [String], colors: [String]) {
    self.id = id
    self.name = name
    self.tags = tags
    self.colors = colors
  }
}

enum WallpaperData {
  static let all: [WallpaperItem] = [
    WallpaperItem(id: "w1", name: "暮色山海", tags: ["风景", "精选"], colors: ["#2B3A55", "#7B6F9B"]),
    WallpaperItem(id: "w2", name: "晨雾森林", tags: ["自然", "精选"], colors: ["#3E5C50", "#8FBFA0"]),
    WallpaperItem(id: "w3", name: "深空蓝调", tags: ["抽象", "科技"], colors: ["#101A3A", "#3A5BA8"]),
    WallpaperItem(id: "w4", name: "暖阳晓筑", tags: ["建筑", "精选"], colors: ["#C8845A", "#E8C39E"]),
    WallpaperItem(id: "w5", name: "极光之夜", tags: ["自然", "风景"], colors: ["#1B3A4B", "#4FD1C5"]),
    WallpaperItem(id: "w6", name: "霓虹都市", tags: ["城市", "科技"], colors: ["#2A1B3D", "#B06AB3"]),
    WallpaperItem(id: "w7", name: "沙丘日落", tags: ["风景", "精选"], colors: ["#8C5A45", "#E0A56B"]),
    WallpaperItem(id: "w8", name: "静谧湖畔", tags: ["自然", "风景"], colors: ["#2E4A5A", "#7FA8B8"]),
  ]

  static let chips = ["全部", "精选", "风景", "自然", "科技", "城市", "建筑", "抽象"]
}

/// 壁纸色块（渐变占位，避免灰方块）。
struct WallpaperSwatch: View {
  let item: WallpaperItem
  var cornerRadius: CGFloat = DesignToken.Radius.standard

  private func color(_ hex: String) -> Color {
    var h = hex
    if h.hasPrefix("#") { h.removeFirst() }
    guard h.count == 6,
          let r = Int(String(h.prefix(2)), radix: 16),
          let g = Int(String(h.dropFirst(2).prefix(2)), radix: 16),
          let b = Int(String(h.dropFirst(4)), radix: 16) else { return .gray }
    return Color(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255)
  }

  var body: some View {
    ZStack {
      if item.colors.count >= 2 {
        LinearGradient(colors: item.colors.map { color($0) },
                       startPoint: .topLeading, endPoint: .bottomTrailing)
      } else if let first = item.colors.first {
        color(first)
      } else {
        Color.gray.opacity(0.3)
      }
    }
    .cornerRadius(cornerRadius)
  }
}

/// 壁纸二级页：大标题 + chips + 双列网格（与 Kumone 精选页同构）。
struct WallpaperView: View {
  @EnvironmentObject var theme: AppTheme
  @State private var selectedChip = "全部"
  /// 从首页壁纸卡片进入时定位到该壁纸（H1）。
  var initialItemID: String? = nil

  private let columns = [
    GridItem(.flexible(), spacing: 12),
    GridItem(.flexible(), spacing: 12),
  ]

  private var filtered: [WallpaperItem] {
    selectedChip == "全部" ? WallpaperData.all
      : WallpaperData.all.filter { $0.tags.contains(selectedChip) }
  }

  var body: some View {
    ScrollViewReader { proxy in
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        VStack(alignment: .leading, spacing: 4) {
          Text("免费壁纸")
            .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
            .foregroundStyle(theme.primaryText)
          Text("全网高质量壁纸一键设置，敬请期待。。。")
            .font(AppFont.callout())
            .foregroundStyle(theme.secondaryText)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignToken.Layout.contentInset)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .appearIn(delay: 0.02)

        ScrollView(.horizontal, showsIndicators: false) {
          HStack(spacing: 8) {
            ForEach(WallpaperData.chips, id: \.self) { chip in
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
                  .background(Capsule().fill(selectedChip == chip ? theme.accent : theme.secondaryFill))
                  .frame(height: 32)
              }
              .buttonStyle(.plain)
            }
          }
          .padding(.horizontal, DesignToken.Layout.contentInset)
        }
        .padding(.bottom, 16)

        LazyVGrid(columns: columns, spacing: 16) {
          ForEach(filtered, id: \.id) { item in
            VStack(alignment: .leading, spacing: 8) {
              WallpaperSwatch(item: item)
                .aspectRatio(0.62, contentMode: .fill)
                .frame(maxWidth: .infinity)
                .clipped()
                .cornerRadius(DesignToken.Radius.standard)
              Text(item.name)
                .font(.system(size: DesignToken.Typography.body, weight: .medium))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
            }
            .id(item.id)
          }
        }
        .padding(.horizontal, DesignToken.Layout.contentInset)
      }
      .padding(.bottom, 32)
    }
    // 从首页指定壁纸进入时，布局完成后滚动定位到该项（H1）。
    .onAppear {
      // 小豆控制：壁纸页可切换分类 / 回到全部。
      DebugRegistry.shared.register("wallpaper.all") { selectedChip = "全部" }
      DebugRegistry.shared.register("wallpaper.next") {
        guard let idx = WallpaperData.chips.firstIndex(of: selectedChip) else { return }
        selectedChip = WallpaperData.chips[(idx + 1) % WallpaperData.chips.count]
      }
      guard let id = initialItemID else { return }
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
        withAnimation(.easeInOut(duration: 0.25)) {
          proxy.scrollTo(id, anchor: .center)
        }
      }
    }
    }
    .background(theme.canvas.ignoresSafeArea())
    // 大标题已自定义渲染，导航标题留空避免重复（返回按钮仍在）。
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
    .hidesFloatingChrome()
  }
}
