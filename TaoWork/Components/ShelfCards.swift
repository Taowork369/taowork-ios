import SwiftUI

/// 首页 shelf 用到的卡片组件。尺寸全部来自 DesignToken，
/// 对齐 Kumone `Theme.swift`（card 160 / coverShelf 206 / artistShelf 160）。
/// 美化：continuous 大圆角 + 顶部高光 + 底部柔和投影，贴近原生卡片质感。

// MARK: - 入口卡（报数 / 班次工时）

struct EntryCard: View {
  enum Kind: String {
    case report = "报数"
    case shift = "班次工时"
  }

  let kind: Kind
  let isDark: Bool

  private var gradient: [Color] {
    kind == .report ? themeReport : themeShift
  }
  private var themeReport: [Color] {
    isDark
      ? [Color(red: 0.95, green: 0.55, blue: 0.28), Color(red: 0.78, green: 0.32, blue: 0.16)]
      : [Color(red: 1.0, green: 0.72, blue: 0.42), Color(red: 0.94, green: 0.46, blue: 0.22)]
  }
  private var themeShift: [Color] {
    isDark
      ? [Color(red: 0.28, green: 0.72, blue: 0.52), Color(red: 0.12, green: 0.48, blue: 0.34)]
      : [Color(red: 0.42, green: 0.84, blue: 0.62), Color(red: 0.16, green: 0.62, blue: 0.42)]
  }

  private var glyph: String { kind == .report ? "chart.bar.fill" : "clock.fill" }

  var body: some View {
    ZStack(alignment: .topLeading) {
      LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)

      // 顶部高光 + 右下角大号水印符号，制造层次，避免「一块纯色」。
      RadialGradient(
        colors: [Color.white.opacity(0.28), Color.white.opacity(0)],
        center: .topLeading, startRadius: 0, endRadius: 150
      )
      .blendMode(.screen)
      Image(systemName: glyph)
        .font(.system(size: 96, weight: .bold))
        .foregroundStyle(.white.opacity(0.10))
        .rotationEffect(.degrees(-12))
        .offset(x: 92, y: 66)
        .clipped()

      VStack(alignment: .leading, spacing: 8) {
        ZStack {
          Circle()
            .fill(Color.white.opacity(0.16))
          Circle()
            .stroke(Color.white.opacity(0.75), lineWidth: 1.5)
          Image(systemName: glyph)
            .font(.system(size: 24, weight: .semibold))
            .foregroundStyle(.white)
        }
        .frame(width: 52, height: 52)

        Spacer(minLength: 0)

        Text(kind.rawValue)
          .font(AppFont.title(.bold))
          .foregroundStyle(.white)
        Text(kind == .report ? "录入 · 预览 · 复制" : "班次 · 休息 · 结算")
          .font(AppFont.micro(.medium))
          .foregroundStyle(.white.opacity(0.82))
      }
      .padding(16)
    }
    .frame(width: DesignToken.Layout.entryCardWidth, height: DesignToken.Layout.coverShelfHeight)
    .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.card, style: .continuous))
    .shadow(color: Color.black.opacity(isDark ? 0.35 : 0.12), radius: 14, x: 0, y: 8)
    .accessibilityLabel(kind.rawValue)
  }
}

// MARK: - 内容卡片（封面 shelf：TV 分类 / 热播 / Music 占位）

struct ContentCard: View {
  let title: String
  let subtitle: String
  let symbol: String
  let tint: Color
  let imageURL: String
  let badge: String?

  @EnvironmentObject var theme: AppTheme

  /// 影视海报统一 2:3 比例，与详情/网格/搜索页一致。
  private var posterHeight: CGFloat {
    DesignToken.Layout.posterHeight(width: DesignToken.Layout.cardSize)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ZStack(alignment: .topTrailing) {
        CoverImage(
          urlString: imageURL,
          cornerRadius: DesignToken.Radius.large,
          placeholderSymbol: symbol
        )
        .frame(width: DesignToken.Layout.cardSize, height: posterHeight)

        // 占位渐变色：无封面时用符号 + 低饱和色块，避免灰方块（反 slop）。
        if imageURL.isEmpty {
          ZStack {
            LinearGradient(
              colors: [tint.opacity(0.9), tint.opacity(0.55)],
              startPoint: .topLeading, endPoint: .bottomTrailing
            )
            RadialGradient(
              colors: [Color.white.opacity(0.22), Color.white.opacity(0)],
              center: .topLeading, startRadius: 0, endRadius: 120
            )
            Image(systemName: symbol)
              .font(.system(size: 36, weight: .semibold))
              .foregroundStyle(.white.opacity(0.95))
          }
          .frame(width: DesignToken.Layout.cardSize, height: posterHeight)
          .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous))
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
      // 品牌色小竖条：分区的签名记号，克制且统一。
      Capsule()
        .fill(theme.brandTint)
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
        HStack(alignment: .top, spacing: 14) {
          content
          // 尾部留白，保证最后一张卡能完整滑到左边界。
          Color.clear.frame(width: DesignToken.Layout.contentInset - 14)
        }
        .padding(.leading, DesignToken.Layout.contentInset)
        .padding(.vertical, 6) // 给卡片投影留出空间，避免被裁切。
      }
    }
  }
}
