import SwiftUI

/// 首页 shelf 用到的卡片组件。尺寸全部来自 DesignToken，
/// 对齐 Kumone `Theme.swift`（card 160 / coverShelf 206 / artistShelf 160）。
/// 视觉：continuous 圆角 + 发丝线 + 克制的柔和投影，贴近原生卡片质感。

// MARK: - 入口卡（报数 / 新功能开发中）

struct EntryCard: View {
  enum Kind: String {
    case report = "报数"
    case comingSoon = "新功能开发中"
  }

  let kind: Kind
  let isDark: Bool

  @EnvironmentObject var theme: AppTheme

  private var glyph: String { kind == .report ? "chart.bar" : "ellipsis.circle" }

  /// 浅色淡蓝底只承载图标，强调色只染图标本身（HIG：染色不染文字）。
  private var iconFill: Color {
    isDark ? Color.white.opacity(0.10) : Color(red: 0.933, green: 0.961, blue: 1.0)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ZStack {
        Circle()
          .fill(iconFill)
        Image(systemName: glyph)
          .font(.system(size: 26, weight: .semibold))
          .foregroundStyle(theme.accent)
      }
      .frame(width: 52, height: 52)

      Spacer(minLength: 0)

      Text(kind.rawValue)
        .font(AppFont.title(.bold))
        .foregroundStyle(theme.primaryText)
      Text(kind == .report ? "录入 · 预览 · 复制" : "更多功能筹备中")
        .font(AppFont.micro(.medium))
        .foregroundStyle(theme.tertiaryText)
    }
    .padding(16)
    .frame(width: DesignToken.Layout.entryCardWidth, height: DesignToken.Layout.coverShelfHeight, alignment: .topLeading)
    .background(theme.panel)
    .overlay(
      RoundedRectangle(cornerRadius: DesignToken.Radius.card, style: .continuous)
        .stroke(theme.hairline, lineWidth: 0.5)
    )
    .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.card, style: .continuous))
    .shadow(color: Color.black.opacity(isDark ? 0.24 : 0.05), radius: 3, x: 0, y: 1)
    .accessibilityLabel(kind.rawValue)
  }
}

// MARK: - 内容卡片（封面 shelf：首页 TV 入口 / 壁纸入口）

struct ContentCard: View {
  let title: String
  let subtitle: String
  let symbol: String
  let imageURL: String
  let badge: String?
  /// 固定本地主题封面（直播 / 报数等），优先于远程 URL 与中性灰占位。
  var localImageName: String? = nil

  @EnvironmentObject var theme: AppTheme

  /// 影视海报统一 2:3 比例，与详情/网格/搜索页一致。
  private var posterHeight: CGFloat {
    DesignToken.Layout.posterHeight(width: DesignToken.Layout.cardSize)
  }

  /// 无封面时统一中性灰占位；强调色只留给选中态与主操作，不做彩虹 tint。
  private var neutralPlaceholder: [Color] {
    theme.isDark
      ? [Color(white: 0.20), Color(white: 0.13)]
      : [Color(red: 0.914, green: 0.918, blue: 0.940),
         Color(red: 0.780, green: 0.792, blue: 0.827)]
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ZStack(alignment: .topTrailing) {
        if let localImageName, !localImageName.isEmpty {
          // 固定主题封面：本地 Asset Catalog 资源，不依赖网络与片源。
          Image(localImageName)
            .resizable()
            .scaledToFill()
            .frame(width: DesignToken.Layout.cardSize, height: posterHeight)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous))
        } else {
          CoverImage(
            urlString: imageURL,
            cornerRadius: DesignToken.Radius.large,
            placeholderSymbol: symbol
          )
          .frame(width: DesignToken.Layout.cardSize, height: posterHeight)

          // 无封面时统一中性灰占位 + 灰符号；强调色只留给选中态与主操作。
          if imageURL.isEmpty {
            ZStack {
              LinearGradient(
                colors: neutralPlaceholder,
                startPoint: .topLeading, endPoint: .bottomTrailing
              )
              Image(systemName: symbol)
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
            }
            .frame(width: DesignToken.Layout.cardSize, height: posterHeight)
            .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous))
          }
        }

        if let badge, !badge.isEmpty {
          Text(badge)
            .font(AppFont.micro(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(.black.opacity(0.6), in: Capsule())
            .padding(7)
        }
      }

      Text(title)
        .font(AppFont.body(.semibold))
        .foregroundStyle(theme.primaryText)
        .lineLimit(1)

      if !subtitle.isEmpty {
        Text(subtitle)
          .font(AppFont.callout())
          .foregroundStyle(theme.tertiaryText)
          .lineLimit(1)
      }
    }
    .frame(width: DesignToken.Layout.cardSize, alignment: .leading)
    .accessibilityLabel(title)
  }
}

// MARK: - 分区标题（Kumone SectionHeaderView）

struct ShelfHeader: View {
  let title: String
  var actionTitle: String? = nil
  var action: (() -> Void)? = nil
  @EnvironmentObject var theme: AppTheme

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: 9) {
      // 分区小竖条：与全局唯一强调色统一，不做第二种品牌色。
      Capsule()
        .fill(theme.accent)
        .frame(width: 3, height: 15)
      Text(title)
        .font(AppFont.title(.semibold))
        .foregroundStyle(theme.primaryText)
      Spacer(minLength: 8)
      if let actionTitle, let action {
        Button(action: action) {
          HStack(spacing: 2) {
            Text(actionTitle)
            Image(systemName: "chevron.right")
              .font(.system(size: 11, weight: .semibold))
          }
          .font(AppFont.callout(.medium))
          .foregroundStyle(theme.secondaryText)
          .frame(height: DesignToken.Layout.minTouchTarget)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
  }
}

// MARK: - 横向 shelf 容器

struct Shelf<Content: View>: View {
  let header: String?
  var actionTitle: String? = nil
  var action: (() -> Void)? = nil
  let content: Content

  init(header: String?,
       actionTitle: String? = nil,
       action: (() -> Void)? = nil,
       @ViewBuilder content: () -> Content) {
    self.header = header
    self.actionTitle = actionTitle
    self.action = action
    self.content = content()
  }

  var body: some View {
    VStack(alignment: .leading, spacing: header == nil ? 0 : DesignToken.Layout.sectionHeaderSpacing) {
      if let header = header {
        ShelfHeader(title: header, actionTitle: actionTitle, action: action)
      }
      ScrollView(.horizontal, showsIndicators: false) {
        HStack(alignment: .top, spacing: DesignToken.Layout.shelfSpacing) {
          content
          // 尾部留白，保证最后一张卡能完整滑到左边界且右侧边距与左侧一致。
          Color.clear.frame(width: max(4, DesignToken.Layout.contentInset - DesignToken.Layout.shelfSpacing))
        }
        .padding(.leading, DesignToken.Layout.contentInset)
        .padding(.vertical, 8) // 给卡片投影留出空间，避免被裁切。
      }
    }
  }
}
