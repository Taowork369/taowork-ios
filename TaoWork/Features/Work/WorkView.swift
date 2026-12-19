import SwiftUI

/// 工作页（宿主壳占位）。第二阶段迁入：报数 / 排班分段、休息计算规则、趋势卡片。
struct WorkView: View {
  @EnvironmentObject var theme: AppTheme

  var body: some View {
    NavigationView {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          Text("工作")
            .font(.largeTitle.bold())
            .foregroundStyle(theme.primaryText)

          Text("报数 · 排班工时")
            .font(.subheadline)
            .foregroundStyle(theme.secondaryText)

          placeholderCard(title: "报数", note: "第二阶段迁入")
          placeholderCard(title: "排班 · 工时", note: "休息规则：实际时间 − 记录时间 + 每满 4 小时 10 分钟")
        }
        .padding(20)
      }
      .background(theme.canvas.ignoresSafeArea())
      .navigationTitle("工作")
      .navigationBarTitleDisplayMode(.inline)
    }
  }

  private func placeholderCard(title: String, note: String) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      Text(title).font(.headline).foregroundStyle(theme.primaryText)
      Text(note).font(.caption).foregroundStyle(theme.secondaryText)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(18)
    .background(theme.panel)
    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
  }
}
