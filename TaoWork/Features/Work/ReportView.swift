import SwiftUI
import UIKit

/// 报数页（迁移自 v2 report_page）：字段录入 + 实时预览 + 一键复制。
/// 计算规则与 v2 report_logic.dart 完全一致（见 WorkData.ReportData）。
struct ReportView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var work = WorkStore.shared

  @State private var store: String = ""
  @State private var values: [String: String] = [:]
  @State private var showEmoji = true
  @State private var copied = false

  private let fields = ReportData.defaultFields

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        header
        inputCard
        previewCard
      }
      .padding(.bottom, 32)
    }
    .background(theme.canvas.ignoresSafeArea())
    .navigationTitle("报数")
    .navigationBarTitleDisplayMode(.inline)
    .hidesFloatingChrome()
    .onAppear {
      store = work.storeName
      values = work.reportValues
    }
    .onDisappear { work.saveReport(values: values, store: store) }
  }

  private var header: some View {
    Text("报数")
      .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
      .foregroundStyle(theme.primaryText)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.top, 8)
      .padding(.bottom, 14)
      .appearIn(delay: 0.02)
  }

  private var inputCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      labeledField("门店", text: Binding(
        get: { store },
        set: { store = $0 }
      ), placeholder: "如 星巴克XX店")

      ForEach(fields, id: \.id) { field in
        if field.isDivider {
          HStack(spacing: 8) {
            Rectangle().fill(theme.hairline).frame(height: 1)
            Text("计算项").font(.system(size: DesignToken.Typography.caption))
              .foregroundStyle(theme.tertiaryText)
            Rectangle().fill(theme.hairline).frame(height: 1)
          }
          .padding(.vertical, 4)
        } else if field.rule == "ratio" {
          // Bev apu 需要两个数相除，拆成两个输入框。
          HStack(spacing: 8) {
            labeledField(field.label + " ①", text: binding(for: "bev1"), placeholder: "分子")
            labeledField("②", text: binding(for: "bev2"), placeholder: "分母")
          }
        } else {
          HStack(spacing: 6) {
            labeledField(field.label, text: binding(for: field.id), placeholder: field.placeholder)
            if !field.suffix.isEmpty {
              Text(field.suffix)
                .font(.system(size: DesignToken.Typography.footnote))
                .foregroundStyle(theme.tertiaryText)
                .frame(width: 20)
            }
          }
        }
      }
    }
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.06)
  }

  private var previewCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("预览")
          .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
          .foregroundStyle(theme.primaryText)
        Spacer()
        Toggle("表情", isOn: $showEmoji)
          .toggleStyle(.switch)
          .tint(theme.accent)
          .font(.system(size: DesignToken.Typography.footnote))
      }

      Text(previewText)
        .font(.system(size: DesignToken.Typography.footnote, weight: .regular))
        .foregroundStyle(theme.secondaryText)
        .lineSpacing(6)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(theme.secondaryFill)
        .cornerRadius(DesignToken.Radius.standard)

      Button {
        UIPasteboard.general.string = previewText
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
      } label: {
        HStack(spacing: 6) {
          Image(systemName: copied ? "checkmark.circle.fill" : "doc.on.doc.fill")
          Text(copied ? "已复制" : "一键复制")
            .font(.system(size: DesignToken.Typography.body, weight: .semibold))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: DesignToken.Layout.minTouchTarget)
        .background(theme.accent)
        .cornerRadius(DesignToken.Radius.standard)
      }
      .buttonStyle(PressableCard())
      .accessibilityLabel("一键复制报数")
    }
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, DesignToken.Layout.sectionSpacing)
    .appearIn(delay: 0.10)
  }

  private var previewText: String {
    ReportData.buildText(store: store.isEmpty ? "门店" : store, fields: fields, values: values)
  }

  private func binding(for key: String) -> Binding<String> {
    Binding(get: { values[key] ?? "" }, set: { values[key] = $0 })
  }

  private func labeledField(_ label: String, text: Binding<String>, placeholder: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(label)
        .font(.system(size: DesignToken.Typography.caption, weight: .semibold))
        .foregroundStyle(theme.secondaryText)
      TextField(placeholder, text: text)
        .font(.system(size: DesignToken.Typography.body))
        .foregroundStyle(theme.primaryText)
        .keyboardType(.decimalPad)
        .textFieldStyle(.roundedBorder)
    }
  }
}
