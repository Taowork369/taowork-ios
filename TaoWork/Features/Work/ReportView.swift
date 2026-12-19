import SwiftUI
import UIKit

/// 报数页（对齐 v2 report_page 完整功能）：
/// 概览卡（Sales/ADT/AT/food/sr）+ 字段录入 + 实时预览（emoji/全角对齐）+ 自动暂存 +
/// 自定义类目 + 历史/草稿 + 快速摘要 + 一键复制 + 盖章彩蛋 + 企业微信 + 全屏预览 + 清空。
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
  @State private var showFullPreview = false
  @State private var showClearConfirm = false
  @State private var stampScale: CGFloat = 0.5
  @State private var stampOpacity: Double = 0
  @State private var toast: String = ""
  @State private var savedAt: Date?

  private let fields = ReportData.defaultFields

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        header
        overviewCard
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
    .overlay(alignment: .center) { stampOverlay }
    .overlay(alignment: .bottom) { toastView }
    .onAppear {
      store = work.storeName
      values = work.reportValues
      savedAt = work.saveReportAt
    }
    .sheet(isPresented: $showHistory) { historySheet }
    .sheet(isPresented: $showCustomEditor) { customEditorSheet }
    .sheet(isPresented: $showFullPreview) { fullPreviewSheet }
    .alert("清空报数数据", isPresented: $showClearConfirm) {
      Button("取消", role: .cancel) { }
      Button("清空", role: .destructive) { clearAllData() }
    } message: {
      Text("将清空所有报数数值；门店名称、自定义类目、草稿和历史都会保留。")
    }
    // 切后台立即落盘，避免丢失（对齐 v2 自动暂存）。
    .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
      work.autosave(values: values, store: store)
    }
  }

  // MARK: - 头部
  private var header: some View {
    HStack {
      Text("报数")
        .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
        .foregroundStyle(theme.primaryText)
      Spacer()
      Button {
        copyQuickSummary()
      } label: {
        Image(systemName: quickCopied ? "checkmark.circle.fill" : "bolt.fill")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(theme.accent)
          .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.minTouchTarget)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("复制快速摘要")
      Button { showClearConfirm = true } label: {
        Image(systemName: "eraser")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(theme.secondaryText)
          .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.minTouchTarget)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("清空表单")
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 8)
    .padding(.bottom, 14)
    .appearIn(delay: 0.02)
  }

  // MARK: - 概览卡（对齐 v2 _ReportOverview）
  private var overviewCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 3) {
          Text("Sales").font(.system(size: 12)).foregroundStyle(theme.secondaryText)
          Text(displayValue("sales"))
            .font(.system(size: 34, weight: .bold))
            .foregroundStyle(theme.primaryText)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        }
        Spacer()
        VStack(alignment: .trailing, spacing: 2) {
          Text(dateText)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(theme.accent)
          Text(weekText)
            .font(.system(size: 12))
            .foregroundStyle(theme.secondaryText)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(theme.accent.opacity(0.12))
        .cornerRadius(10)
      }

      Rectangle().fill(theme.hairline).frame(height: 0.5)

      HStack(spacing: 0) {
        miniStat("ADT", displayValue("adt"))
        statDivider
        miniStat("AT", displayValue("at"))
        statDivider
        miniStat("food", displayValue("foodStore"), accent: true)
        statDivider
        miniStat("sr", displayValue("sr"), accent: true)
      }

      HStack(spacing: 7) {
        Circle().fill(Color.green).frame(width: 6, height: 6)
        Text(savedTimeText)
          .font(.system(size: 11))
          .foregroundStyle(theme.secondaryText)
        Spacer()
      }
    }
    .padding(18)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.04)
  }

  private func miniStat(_ label: String, _ value: String, accent: Bool = false) -> some View {
    VStack(spacing: 3) {
      Text(label).font(.system(size: 11)).foregroundStyle(theme.secondaryText)
      Text(value)
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(accent ? theme.accent : theme.primaryText)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
    }
    .frame(maxWidth: .infinity)
  }

  private var statDivider: some View {
    Rectangle().fill(theme.hairline).frame(width: 0.5, height: 26)
  }

  private func displayValue(_ key: String) -> String {
    let v = (values[key] ?? "").trimmingCharacters(in: .whitespaces)
    return v.isEmpty ? "—" : v
  }

  private var dateText: String {
    let now = Date()
    return String(format: "%d月%d日", Calendar.current.component(.month, from: now),
                  Calendar.current.component(.day, from: now))
  }
  private var weekText: String {
    let names = ["日", "一", "二", "三", "四", "五", "六"]
    let w = Calendar.current.component(.weekday, from: Date())
    return "周\(names[w - 1])"
  }
  private var savedTimeText: String {
    guard let d = savedAt else { return "编辑后自动暂存，切到后台也不会丢" }
    let cal = Calendar.current
    return String(format: "已自动保存 %02d:%02d · 切到后台也不会丢",
                  cal.component(.hour, from: d), cal.component(.minute, from: d))
  }

  // MARK: - 字段录入
  private var inputCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      labeledField("门店", text: Binding(get: { store }, set: { store = $0; scheduleAutosave() }), placeholder: "如 星巴克XX店")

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
        Text("复制效果预览")
          .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
          .foregroundStyle(theme.primaryText)
        Spacer()
        Toggle("表情", isOn: $showEmoji)
          .toggleStyle(.switch)
          .tint(theme.accent)
          .font(.system(size: DesignToken.Typography.footnote))
      }

      Button { if filledCount > 0 { showFullPreview = true } } label: {
        Text(previewText)
          .font(.system(size: DesignToken.Typography.footnote, weight: .regular))
          .foregroundStyle(theme.secondaryText)
          .lineSpacing(6)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(14)
          .background(theme.secondaryFill)
          .cornerRadius(DesignToken.Radius.standard)
      }
      .buttonStyle(.plain)
      .disabled(filledCount == 0)

      HStack(spacing: 10) {
        Button { copyReport() } label: {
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

        Button { showHistory = true } label: {
          Image(systemName: "clock.arrow.circlepath")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(theme.accent)
            .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.minTouchTarget)
            .background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard)
        }
        .buttonStyle(PressableCard())
        .accessibilityLabel("草稿与历史")

        Button { openWeCom() } label: {
          Image(systemName: "message.fill")
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(theme.accent)
            .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.minTouchTarget)
            .background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard)
        }
        .buttonStyle(PressableCard())
        .accessibilityLabel("发到企业微信")
      }

      HStack(spacing: 10) {
        Button { saveEntry(action: work.saveDraft) } label: {
          Label("存草稿", systemImage: "doc.badge.plus")
            .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
            .foregroundStyle(theme.accent)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard)
        }
        .buttonStyle(PressableCard())
        Button { saveEntry(action: work.saveHistory) } label: {
          Label("归档", systemImage: "archivebox")
            .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
            .foregroundStyle(theme.accent)
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard)
        }
        .buttonStyle(PressableCard())
      }
    }
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, DesignToken.Layout.sectionSpacing)
    .appearIn(delay: 0.10)
  }

  private var filledCount: Int {
    values.values.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
  }

  private func saveEntry(action: (ReportEntry) -> Void) {
    work.autosave(values: values, store: store)
    action(ReportEntry(values: values, store: store))
    savedAt = Date()
    showToast("已保存 · 当前共 \(work.reportHistory.count) 条历史")
  }

  private func copyReport() {
    UIPasteboard.general.string = previewText
    work.autosave(values: values, store: store)
    copied = true
    playStamp()
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { copied = false }
  }

  private func copyQuickSummary() {
    UIPasteboard.general.string = ReportData.quickSummary(store: store, values: values, now: Date())
    quickCopied = true
    showToast("已复制快速摘要")
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { quickCopied = false }
  }

  private func openWeCom() {
    UIPasteboard.general.string = previewText
    work.autosave(values: values, store: store)
    if let url = URL(string: "weixin://"), UIApplication.shared.canOpenURL(url) {
      UIApplication.shared.open(url, options: [:]) { _ in }
      showToast("已复制，粘贴到企微即可发送")
    } else {
      showToast("未检测到企业微信，内容已复制")
    }
  }

  private func clearAllData() {
    values = [:]
    work.autosave(values: values, store: store)
    savedAt = Date()
    showToast("已清空报数数据")
  }

  private func scheduleAutosave() {
    work.autosave(values: values, store: store)
    savedAt = Date()
  }

  private func binding(for key: String) -> Binding<String> {
    Binding(get: { values[key] ?? "" }, set: { values[key] = $0; scheduleAutosave() })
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

  private var previewText: String {
    ReportData.buildTextWithEmoji(store: store.isEmpty ? "门店" : store,
                                  fields: fields, custom: work.customFields,
                                  values: values, showEmoji: showEmoji)
  }

  // MARK: - 盖章彩蛋
  private func playStamp() {
    stampScale = 0.4; stampOpacity = 0
    withAnimation(.spring(response: 0.32, dampingFraction: 0.55)) {
      stampScale = 1.0; stampOpacity = 1
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) {
      withAnimation(.easeOut(duration: 0.3)) { stampOpacity = 0 }
    }
  }

  private var stampOverlay: some View {
    ZStack {
      if stampOpacity > 0 {
        VStack(spacing: 6) {
          Image(systemName: "checkmark.seal.fill")
            .font(.system(size: 76, weight: .bold))
            .foregroundStyle(.green)
          Text("已盖章")
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.green)
        }
        .padding(24)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
        .scaleEffect(stampScale)
        .opacity(stampOpacity)
        .allowsHitTesting(false)
      }
    }
  }

  private func showToast(_ msg: String) {
    toast = msg
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { toast = "" }
  }

  private var toastView: some View {
    Group {
      if !toast.isEmpty {
        Text(toast)
          .font(.system(size: DesignToken.Typography.footnote, weight: .medium))
          .foregroundStyle(.white)
          .padding(.horizontal, 16)
          .padding(.vertical, 10)
          .background(Color.black.opacity(0.78))
          .cornerRadius(20)
          .padding(.bottom, 24)
          .transition(.opacity)
          .allowsHitTesting(false)
      }
    }
    .animation(.easeInOut(duration: 0.2), value: toast)
  }

  // MARK: - 全屏预览
  private var fullPreviewSheet: some View {
    NavigationView {
      ScrollView {
        Text(previewText)
          .font(.system(size: 15, weight: .regular))
          .foregroundStyle(theme.primaryText)
          .lineSpacing(8)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(20)
      }
      .background(theme.canvas)
      .navigationTitle("完整预览")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("关闭") { showFullPreview = false }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("复制全部") { copyReport(); showFullPreview = false }
        }
      }
    }
    .navigationViewStyle(.stack)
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
        work.autosave(values: values, store: store)
        savedAt = Date()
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
