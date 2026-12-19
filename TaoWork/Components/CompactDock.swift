import SwiftUI

/// 紧凑态 Dock：Kumone 图2 滚动后的形态 —— 左「首页」图标 + 中间紧凑播放条 + 右「搜索」图标。
/// 由 HomeView 滚动位置触发（AppChrome.dockCompact）。点击中间播放条可回到展开态。
/// 单色标签 + 唯一强调色（左侧首页选中态），符合 HIG `color.md › Liquid Glass color`。
struct CompactDock: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var chrome: AppChrome
  let onHome: () -> Void
  let onSearch: () -> Void

  var body: some View {
    HStack(spacing: 8) {
      // 首页图标（选中态，强调色）
      Button(action: onHome) {
        Image(systemName: "house.fill")
          .font(.system(size: 21, weight: .semibold))
          .foregroundStyle(theme.accent)
          .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.dockHeight - 8)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("首页")

      // 中间紧凑播放条：封面 + 歌名 + 播放
      Button {
        withAnimation(AppMotion.spring) {
          chrome.dockCompact = false
        }
      } label: {
        HStack(spacing: 8) {
          ZStack {
            LinearGradient(
              colors: theme.isDark
                ? [Color(red: 0.36, green: 0.28, blue: 0.52), Color(red: 0.20, green: 0.34, blue: 0.48)]
                : [Color(red: 0.62, green: 0.55, blue: 0.78), Color(red: 0.40, green: 0.58, blue: 0.70)],
              startPoint: .topLeading, endPoint: .bottomTrailing
            )
            Image(systemName: "music.note")
              .font(.system(size: 13, weight: .semibold))
              .foregroundStyle(.white.opacity(0.95))
          }
          .frame(width: 30, height: 30)
          .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

          Text("暂未播放")
            .font(AppFont.callout(.medium))
            .foregroundStyle(theme.primaryText)
            .lineLimit(1)

          Spacer(minLength: 2)

          Image(systemName: "play.fill")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(theme.primaryText)
        }
        .padding(.horizontal, 10)
        .frame(height: 48)
        .background(theme.secondaryFill.opacity(0.94))
        .clipShape(Capsule())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("展开播放器")

      // 搜索图标（未选中态，单色）
      Button(action: onSearch) {
        Image(systemName: "magnifyingglass")
          .font(.system(size: 21, weight: .semibold))
          .foregroundStyle(theme.secondaryText)
          .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.dockHeight - 8)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("搜索")
    }
    .padding(.horizontal, 6)
    .frame(height: DesignToken.Layout.dockHeight)
    .background(compactSurface)
    .clipShape(Capsule())
    .overlay(
      Capsule().stroke(theme.hairline, lineWidth: 0.5)
    )
    .shadow(color: .black.opacity(0.16), radius: 12, x: 0, y: 4)
  }

  @ViewBuilder
  private var compactSurface: some View {
    if #available(iOS 26.0, *) {
      Color.clear.background(.regularMaterial)
    } else {
      theme.isDark ? Color(white: 0.11).opacity(0.92) : Color.white.opacity(0.88)
    }
  }
}
