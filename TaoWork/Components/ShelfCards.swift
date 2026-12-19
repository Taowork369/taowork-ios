import SwiftUI

/// 首页 shelf 用到的卡片组件。尺寸全部来自 DesignToken，
/// 对齐 Kumone `Theme.swift`（card 160 / coverShelf 206 / artistShelf 160）。

// MARK: - 入口卡（报数 / 班次工时）

struct EntryCard: View {
  enum Kind: String {
    case report = "报数"
    case shift = "班次工时"
  }

  let kind: Kind
  let isDark: Bool
  let action: () -> Void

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

  var body: some View {
    Button(action: action) {
      ZStack(alignment: .topLeading) {
        LinearGradient(colors: gradient, startPoint: .topLeading, endPoint: .bottomTrailing)

        // 发光圆环 + 大数字/图标，克制处理：只用一层半透明描边。
        VStack(spacing: 8) {
          ZStack {
            Circle()
              .stroke(Color.white.opacity(0.75), lineWidth: 2)
              .frame(width: 58, height: 58)
            if kind == .report {
              Text("报\n数")
                .font(.system(size: DesignToken.Typography.body, weight: .semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineSpacing(2)
            } else {
              Image(systemName: "clock.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.white)
            }
          }
          Spacer(minLength: 0)
          HStack {
            Text(kind.rawValue)
              .font(.system(size: DesignToken.Typography.body, weight: .semibold))
              .foregroundStyle(.white)
            Spacer(minLength: 0)
          }
        }
        .padding(14)
      }
      .frame(width: DesignToken.Layout.entryCardWidth, height: DesignToken.Layout.coverShelfHeight)
      .cornerRadius(DesignToken.Radius.large)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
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

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      ZStack(alignment: .topTrailing) {
        CoverImage(
          urlString: imageURL,
          cornerRadius: DesignToken.Radius.standard,
          placeholderSymbol: symbol
        )
        .frame(width: DesignToken.Layout.cardSize, height: DesignToken.Layout.cardSize)

        // 占位渐变色：无封面时用符号 + 低饱和色块，避免灰方块（反 slop）。
        if imageURL.isEmpty {
          ZStack {
            LinearGradient(
              colors: [tint.opacity(0.85), tint.opacity(0.55)],
              startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Image(systemName: symbol)
              .font(.system(size: 34, weight: .semibold))
              .foregroundStyle(.white.opacity(0.92))
          }
          .frame(width: DesignToken.Layout.cardSize, height: DesignToken.Layout.cardSize)
          .cornerRadius(DesignToken.Radius.standard)
        }

        if let badge, !badge.isEmpty {
          Text(badge)
            .font(.system(size: DesignToken.Typography.caption, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.55))
            .cornerRadius(DesignToken.Radius.badge)
            .padding(6)
        }
      }

      Text(title)
        .font(.system(size: DesignToken.Typography.body, weight: .medium))
        .foregroundStyle(theme.primaryText)
        .lineLimit(1)

      if !subtitle.isEmpty {
        Text(subtitle)
          .font(.system(size: DesignToken.Typography.footnote))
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
    HStack(alignment: .firstTextBaseline) {
      Text(title)
        .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
        .foregroundStyle(theme.primaryText)
      Spacer(minLength: 8)
      if let actionTitle, let action {
        Button(action: action) {
          HStack(spacing: 2) {
            Text(actionTitle)
            Image(systemName: "chevron.right")
              .font(.system(size: 11, weight: .semibold))
          }
          .font(.system(size: DesignToken.Typography.footnote))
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
        HStack(alignment: .top, spacing: 12) {
          content
          // 尾部留白，保证最后一张卡能完整滑到左边界。
          Color.clear.frame(width: DesignToken.Layout.contentInset - 12)
        }
        .padding(.leading, DesignToken.Layout.contentInset)
      }
    }
  }
}
