import SwiftUI
import UIKit

/// 报数页（对齐 v2 report_page 完整功能）：
/// 字段录入 + 实时预览（emoji/全角对齐）+ 自定义类目 + 历史/草稿 + 快速摘要 + 一键复制。
/// 计算规则见 WorkData.ReportData（与 v2 report_logic.dart 一致）。
struct ReportView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var work = WorkStore.shared

  @State private var store: String = ""
  @State private var values: [String: String] = [:]
  @State private var showEmoji = true
  @State private var copied = false
  @State private var showHistory = false
  @State private var showCustomEditor = false
  @State private var quickCopied = false

  private let fields = ReportData.defaultFields

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        header
        inputCard
        customCard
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
    .sheet(isPresented: $showHistory) { historySheet }
    .sheet(isPresented: $showCustomEditor) { customEditorSheet }
  }

  // MARK: - 头部
  private var header: some View {
    HStack {
      Text("报数")
        .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
        .foregroundStyle(theme.primaryText)
      Spacer()
      // 快速摘要（长按彩蛋改为显式按钮，便于发现）。
      Button {
        UIPasteboard.general.string = ReportData.quickSummary(store: store, values: values, now: Date())
        quickCopied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { quickCopied = false }
      } label: {
        Image(systemName: quickCopied ? "checkmark.circle.fill" : "bolt.fill")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(theme.accent)
          .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.minTouchTarget)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("复制快速摘要")
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 8)
    .padding(.bottom, 14)
    .appearIn(delay: 0.02)
  }

  // MARK: - 字段录入
  private var inputCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      labeledField("门店", text: Binding(get: { store }, set: { store = $0 }), placeholder: "如 星巴克XX店")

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

  // MARK: - 自定义类目
  private var customCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text("自定义类目")
          .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
          .foregroundStyle(theme.primaryText)
        Spacer()
        Button { showCustomEditor = true } label: {
          Image(systemName: "plus.circle.fill")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(theme.accent)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("管理自定义类目")
      }
      if work.customFields.isEmpty {
        Text("点 + 添加你自己的统计项（支持直接填写 / 加% / ÷基数×1000 / 两数相除）")
          .font(.system(size: DesignToken.Typography.caption))
          .foregroundStyle(theme.tertiaryText)
      } else {
        ForEach(work.customFields, id: \.id) { field in
          if field.rule == "ratio" {
            HStack(spacing: 8) {
              labeledField(field.label + " ①", text: binding(for: field.id + "1"), placeholder: "分子")
              labeledField("②", text: binding(for: field.id + "2"), placeholder: "分母")
            }
          } else {
            labeledField(field.label, text: binding(for: field.id), placeholder: ruleHint(field))
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, DesignToken.Layout.sectionSpacing)
    .appearIn(delay: 0.08)
  }

  private func ruleHint(_ field: ReportData.CustomField) -> String {
    switch field.rule {
    case "percent": return "自动加 %"
    case "base": return "÷\(field.base) × 1000"
    default: return "填写数值"
    }
  }

  // MARK: - 预览 + 操作栏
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

      HStack(spacing: 10) {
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

        Button { saveEntry(action: work.saveDraft) } label: {
          Image(systemName: "doc.badge.plus")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(theme.accent)
            .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.minTouchTarget)
            .background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard)
        }
        .buttonStyle(PressableCard())
        .accessibilityLabel("存草稿")

        Button { saveEntry(action: work.saveHistory) } label: {
          Image(systemName: "archivebox")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(theme.accent)
            .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.minTouchTarget)
            .background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard)
        }
        .buttonStyle(PressableCard())
        .accessibilityLabel("归档到历史")

        Button { showHistory = true } label: {
          Image(systemName: "clock.arrow.circlepath")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(theme.accent)
            .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.minTouchTarget)
            .background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard)
        }
        .buttonStyle(PressableCard())
        .accessibilityLabel("历史记录")
      }
    }
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, DesignToken.Layout.sectionSpacing)
    .appearIn(delay: 0.10)
  }

  private func saveEntry(action: (ReportEntry) -> Void) {
    work.saveReport(values: values, store: store)
    action(ReportEntry(values: values, store: store))
  }

  private var previewText: String {
    ReportData.buildTextWithEmoji(store: store.isEmpty ? "门店" : store,
                                  fields: fields, custom: work.customFields,
                                  values: values, showEmoji: showEmoji)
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

  // MARK: - 历史 / 草稿 sheet
  private var historySheet: some View {
    NavigationView {
      List {
        Section("历史（\(work.reportHistory.count)）") {
          if work.reportHistory.isEmpty {
            Text("暂无历史记录").foregroundStyle(theme.tertiaryText)
              .font(.system(size: DesignToken.Typography.footnote))
          } else {
            ForEach(work.reportHistory, id: \.id) { entry in
              entryRow(entry, isHistory: true)
            }
          }
        }
        Section("草稿（\(work.reportDrafts.count)）") {
          if work.reportDrafts.isEmpty {
            Text("暂无草稿").foregroundStyle(theme.tertiaryText)
              .font(.system(size: DesignToken.Typography.footnote))
          } else {
            ForEach(work.reportDrafts, id: \.id) { entry in
              entryRow(entry, isHistory: false)
            }
          }
        }
      }
      .navigationTitle("报数记录")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("完成") { showHistory = false }
        }
      }
    }
    .navigationViewStyle(.stack)
  }

  private func entryRow(_ entry: ReportEntry, isHistory: Bool) -> some View {
    HStack {
      Button {
        store = entry.store
        values = entry.values
        work.saveReport(values: values, store: store)
        showHistory = false
      } label: {
        VStack(alignment: .leading, spacing: 2) {
          Text(entry.store.isEmpty ? "未命名门店" : entry.store)
            .font(.system(size: DesignToken.Typography.body, weight: .medium))
            .foregroundStyle(theme.primaryText)
          Text(entry.createdAt.formatted(date: .abbreviated, time: .shortened))
            .font(.system(size: DesignToken.Typography.caption))
            .foregroundStyle(theme.tertiaryText)
        }
      }
      .buttonStyle(.plain)
      Spacer()
      Button {
        if isHistory { work.deleteHistory(entry.id) } else { work.deleteDraft(entry.id) }
      } label: {
        Image(systemName: "trash").foregroundStyle(.red)
      }
      .buttonStyle(.plain)
    }
  }

  // MARK: - 自定义类目编辑 sheet
  private var customEditorSheet: some View {
    NavigationView {
      List {
        ForEach(work.customFields, id: \.id) { field in
          customFieldRow(field)
        }
        .onDelete { offsets in
          var list = work.customFields
          list.remove(atOffsets: offsets)
          work.saveCustomFields(list)
        }
        Section {
          Button {
            work.saveCustomFields(work.customFields + [ReportData.CustomField()])
          } label: {
            Label("添加类目", systemImage: "plus.circle.fill")
          }
        }
      }
      .navigationTitle("自定义类目")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) {
          Button("完成") { showCustomEditor = false }
        }
      }
    }
    .navigationViewStyle(.stack)
  }

  private func customFieldRow(_ field: ReportData.CustomField) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      TextField("类目名称", text: Binding(
        get: { field.label },
        set: { v in updateCustom(field) { $0.label = v } }
      ))
      .textFieldStyle(.roundedBorder)

      Picker("规则", selection: Binding(
        get: { field.rule },
        set: { v in updateCustom(field) { $0.rule = v } }
      )) {
        ForEach(ReportData.CustomField.rules.indices, id: \.self) { i in
          Text(ReportData.CustomField.rules[i].name)
            .tag(ReportData.CustomField.rules[i].key)
        }
      }
      .pickerStyle(.segmented)

      if field.rule == "base" {
        Picker("基数", selection: Binding(
          get: { field.base },
          set: { v in updateCustom(field) { $0.base = v } }
        )) {
          ForEach(ReportData.CustomField.baseIDs, id: \.self) { base in
            Text(base).tag(base)
          }
        }
      }
    }
    .padding(.vertical, 4)
  }

  private func updateCustom(_ field: ReportData.CustomField, change: (inout ReportData.CustomField) -> Void) {
    var list = work.customFields
    guard let idx = list.firstIndex(where: { $0.id == field.id }) else { return }
    change(&list[idx])
    work.saveCustomFields(list)
  }
}
