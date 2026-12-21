import SwiftUI

/// 工作页（当前入口在首页「工作」分组）：报数 + 新功能开发中占位。
/// 排班·工时已下线，数据层保留兼容旧缓存，不再提供 UI 入口。
struct WorkView: View {
  @EnvironmentObject var theme: AppTheme

  var body: some View {
    // 已在 ContentView 的导航栈内，不再嵌 NavigationView，否则系统返回按钮被隐藏。
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        NavigationLink(destination: ReportView()) {
          entryCard(symbol: "chart.bar", title: "报数",
                    subtitle: "字段录入 · 实时预览 · 一键复制")
        }
        .buttonStyle(PressableCard())

        entryCard(symbol: "ellipsis.circle", title: "新功能开发中",
                  subtitle: "更多功能筹备中")
      }
      .padding(.bottom, DesignToken.Layout.clearance(hasMiniPlayer: false))
    }
    .background(theme.canvas.ignoresSafeArea())
    .navigationTitle("工作")
    .navigationBarTitleDisplayMode(.inline)
  }

  private func entryCard(symbol: String, title: String, subtitle: String) -> some View {
    HStack(spacing: 14) {
      ZStack {
        Circle().fill(theme.isDark
                      ? Color.white.opacity(0.10)
                      : Color(red: 0.933, green: 0.961, blue: 1.0))
        Image(systemName: symbol)
          .font(.system(size: 24, weight: .semibold))
          .foregroundStyle(theme.accent)
      }
      .frame(width: 52, height: 52)
      VStack(alignment: .leading, spacing: 4) {
        Text(title)
          .font(.system(size: DesignToken.Typography.body, weight: .semibold))
          .foregroundStyle(theme.primaryText)
        Text(subtitle)
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.secondaryText)
      }
      Spacer(minLength: 4)
      Image(systemName: "chevron.right")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(theme.tertiaryText)
    }
    .padding(14)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.bottom, 12)
  }
}
