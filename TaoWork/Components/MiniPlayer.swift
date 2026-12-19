import SwiftUI

/// 悬浮 mini player：Kumone 悬浮播放条的视觉还原。
/// 玻璃胶囊 + 封面 + 标题 + 播放/暂停 + 下一首，交互为占位（不接真实音源）。
/// 只用于悬浮功能层，符合 HIG `liquid-glass.md › The two layers`；
/// 单色标签 + 唯一强调色主操作，符合 `color.md › Liquid Glass color`。
struct MiniPlayer: View {
  @EnvironmentObject var theme: AppTheme
  @State private var playing = false

  var body: some View {
    HStack(spacing: 10) {
      // 封面占位：渐变 + 音符，避免空灰块（反 slop）。
      ZStack {
        LinearGradient(
          colors: theme.isDark
            ? [Color(red: 0.36, green: 0.28, blue: 0.52), Color(red: 0.20, green: 0.34, blue: 0.48)]
            : [Color(red: 0.62, green: 0.55, blue: 0.78), Color(red: 0.40, green: 0.58, blue: 0.70)],
          startPoint: .topLeading, endPoint: .bottomTrailing
        )
        Image(systemName: "music.note")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(.white.opacity(0.95))
      }
      .frame(width: 38, height: 38)
      .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.standard, style: .continuous))

      VStack(alignment: .leading, spacing: 2) {
        Text("暂未播放")
          .font(AppFont.body(.semibold))
          .foregroundStyle(theme.primaryText)
          .lineLimit(1)
        Text("点击播放 · 占位")
          .font(AppFont.micro())
          .foregroundStyle(theme.tertiaryText)
          .lineLimit(1)
      }

      Spacer(minLength: 4)

      Button {
        withAnimation(AppMotion.spring) { playing.toggle() }
      } label: {
        Image(systemName: playing ? "pause.fill" : "play.fill")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(.white)
          .frame(width: 34, height: 34)
          .background(Circle().fill(theme.accent))
      }
      .buttonStyle(.plain)
      .accessibilityLabel(playing ? "暂停" : "播放")

      Button {
        // 占位：下一首。
      } label: {
        Image(systemName: "forward.fill")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(theme.secondaryText)
          .frame(width: 34, height: DesignToken.Layout.minTouchTarget)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("下一首")
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .frame(height: DesignToken.Layout.miniPlayerHeight)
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
      theme.isDark ? Color(white: 0.14).opacity(0.94) : Color.white.opacity(0.9)
    }
  }
}
