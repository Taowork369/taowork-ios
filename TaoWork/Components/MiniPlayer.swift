import SwiftUI

/// 占位 mini player：Kumone 悬浮播放条的视觉还原。
/// 玻璃胶囊 + 封面 + 标题 + 播放/暂停 + 下一首，交互为占位（不接真实音源）。
/// 只用于悬浮功能层，符合 HIG `liquid-glass.md › The two layers`。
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
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(.white.opacity(0.9))
      }
      .frame(width: 36, height: 36)
      .cornerRadius(DesignToken.Radius.standard)

      VStack(alignment: .leading, spacing: 2) {
        Text("暂未播放")
          .font(.system(size: DesignToken.Typography.body, weight: .medium))
          .foregroundStyle(theme.primaryText)
          .lineLimit(1)
        Text("点击播放 · 占位")
          .font(.system(size: DesignToken.Typography.caption))
          .foregroundStyle(theme.tertiaryText)
          .lineLimit(1)
      }

      Spacer(minLength: 4)

      Button {
        playing.toggle()
      } label: {
        Image(systemName: playing ? "pause.fill" : "play.fill")
          .font(.system(size: 20, weight: .semibold))
          .foregroundStyle(theme.primaryText)
          .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.minTouchTarget)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel(playing ? "暂停" : "播放")

      Button {
        // 占位：下一首。
      } label: {
        Image(systemName: "forward.fill")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(theme.secondaryText)
          .frame(width: 40, height: DesignToken.Layout.minTouchTarget)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("下一首")
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 4)
    .frame(height: DesignToken.Layout.miniPlayerHeight)
    .background(
      ZStack {
        if #available(iOS 26.0, *) {
          Color.clear.background(.regularMaterial)
        } else {
          theme.isDark ? Color(white: 0.14).opacity(0.92) : Color.white.opacity(0.86)
        }
      }
    )
    .cornerRadius(DesignToken.Layout.miniPlayerHeight / 2)
    .overlay(
      RoundedRectangle(cornerRadius: DesignToken.Layout.miniPlayerHeight / 2, style: .continuous)
        .stroke(theme.hairline, lineWidth: 0.5)
    )
    .shadow(color: .black.opacity(0.16), radius: 12, x: 0, y: 4)
  }
}
