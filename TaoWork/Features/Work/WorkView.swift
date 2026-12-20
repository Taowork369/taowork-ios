import SwiftUI

/// 工作页：报数 / 工时两个功能入口（迁移自 v2 work_page）。
/// 每个功能是独立二级页，保留系统返回按钮（HIG tab-bars.md / 导航约定）。
struct WorkView: View {
  @EnvironmentObject var theme: AppTheme

  var body: some View {
    NavigationView {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          Text("工作")
            .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
            .foregroundStyle(theme.primaryText)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, DesignToken.Layout.contentInset)
            .padding(.top, 8)
            .padding(.bottom, 14)

          NavigationLink(destination: ReportView()) {
            entryCard(symbol: "doc.text.fill", title: "报数",
                      subtitle: "字段录入 · 实时预览 · 一键复制",
                      tint: theme.reportGradient)
          }
          .buttonStyle(PressableCard())

          NavigationLink(destination: ScheduleView()) {
            entryCard(symbol: "clock.fill", title: "工时",
                      subtitle: "班次记录 · 休息规则 · 工资结算",
                      tint: theme.shiftGradient)
          }
          .buttonStyle(PressableCard())
        }
        .padding(.bottom, DesignToken.Layout.clearance(hasMiniPlayer: false))
      }
      .background(theme.canvas.ignoresSafeArea())
      .navigationBarHidden(true)
    }
    .navigationViewStyle(.stack)
  }

  private func entryCard(symbol: String, title: String, subtitle: String,
                         tint: [Color]) -> some View {
    HStack(spacing: 14) {
      ZStack {
        LinearGradient(colors: tint, startPoint: .topLeading, endPoint: .bottomTrailing)
        Image(systemName: symbol)
          .font(.system(size: 26, weight: .semibold))
          .foregroundStyle(.white)
      }
      .frame(width: 56, height: 56)
      .cornerRadius(DesignToken.Radius.standard)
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
