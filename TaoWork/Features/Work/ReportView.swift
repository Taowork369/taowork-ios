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
  @State private var showEmoji = Store.shared.bool("report.emoji", default: true)
  @State private var copied = false
  @State private var showHistory = false
  @State private var showCustomEditor = false
  @State private var quickCopied = false
  @State private var showFullPreview = false
  @State private var showClearConfirm = false
  @State private var stampProgress: CGFloat = 0
  @State private var toast: String = ""
  @State private var savedAt: Date?
  /// 进入页面时的清空代次。若与 work.resetEpoch 不一致，说明数据已被一键清空，
  /// 本地 @State 镜像已失效，禁止在 willResignActive 写回（豆包 P0-2「数据复活」）。
  @State private var epoch: Int = 0
  /// 外部报数填充代次（G1）：小豆 report_fill 写入后把仓库值同步到本地镜像。
  @State private var externalEpoch: Int = 0
  /// 自动保存防抖（H4）：每次输入取消上一个，0.3s 后落盘；切后台/离开立即 flush。
  @State private var autosaveWork: DispatchWorkItem?

  private let fields = ReportData.defaultFields

  /// 与 V2 一致的字段分组：基础数据 / 自动计算 / 其他数据。
  private let basicFields = ["comps", "fp", "sales", "adt", "at", "posAdt", "mopAdt"]
  private let calcFields = ["sr", "foodUsd", "foodStore"]
  private let otherFields = ["mer", "bevApu", "cupMix", "mopScan", "ext", "lto"]

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        overviewCard
        trendCard
        storeCard
        sectionHeader("基础数据")
        basicCard
        sectionHeader("自动计算", trailing: "手填值 ÷ 基数 × 1000")
        calcCard
        sectionHeader("其他数据")
        otherCard
        customCard
        sectionHeader("复制效果预览")
        previewCard
      }
      .padding(.bottom, 32)
    }
    .background(theme.canvas.ignoresSafeArea())
    .navigationTitle("报数")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItemGroup(placement: .navigationBarTrailing) {
        Button {
          copyQuickSummary()
        } label: {
          Image(systemName: quickCopied ? "checkmark.circle.fill" : "bolt.fill")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(theme.accent)
        }
        .accessibilityLabel("复制快速摘要")
        Button { showClearConfirm = true } label: {
          Image(systemName: "eraser")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(theme.secondaryText)
        }
        .accessibilityLabel("清空表单")
      }
    }
    .hidesFloatingChrome()
    .overlay(alignment: .center) { stampOverlay }
    .overlay(alignment: .bottom) { toastView }
    .onAppear {
      epoch = work.resetEpoch
      externalEpoch = work.externalReportEpoch
      store = work.storeName
      values = work.reportValues
      savedAt = work.saveReportAt
      showEmoji = Store.shared.bool("report.emoji", default: true)
    }
    // emoji 开关持久化（H4），onChange 只写本地绑定，不触碰 externalEpoch。
    .onChange(of: showEmoji) { _ in Store.shared.setBool(showEmoji, "report.emoji") }
    // 一键清空后：若本页仍在内存，同步空值到镜像，防止旧值残留或被写回。
    .onReceive(work.$resetEpoch) { newEpoch in
      if newEpoch != epoch {
        epoch = newEpoch
        values = [:]
        store = ""
        savedAt = nil
      }
    }
    // 小豆 report_fill 外部填充：同步仓库值到本地镜像（G1）。
    // 只在此处更新 externalEpoch，本地输入绑定不触碰它，避免写回循环。
    .onReceive(work.$externalReportEpoch) { newEpoch in
      guard newEpoch != externalEpoch else { return }
      externalEpoch = newEpoch
      values = work.reportValues
      store = work.storeName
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
    // 切后台 / 离开页面立即 flush 待保存值，避免防抖窗口内丢失（H4）。
    // epoch 不一致说明刚发生一键清空，跳过写回，避免旧数据复活。
    .onReceive(NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)) { _ in
      flushPendingSave()
    }
    .onDisappear { flushPendingSave() }
  }

  // MARK: - 分区标题（对齐 v2 SectionTitle）
  private func sectionHeader(_ title: String, trailing: String? = nil) -> some View {
    HStack {
      Text(title)
        .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
        .foregroundStyle(theme.primaryText)
      Spacer()
      if let trailing = trailing {
        Text(trailing)
          .font(.system(size: DesignToken.Typography.caption))
          .foregroundStyle(theme.tertiaryText)
      }
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, DesignToken.Layout.sectionSpacing)
    .padding(.bottom, 8)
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
        // H4：已保存才显示绿点；未保存显示灰点。
        Circle().fill(savedAt == nil ? Color.gray : Color.green).frame(width: 6, height: 6)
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

  // MARK: - V2 FieldRow：标签与数值同一行（flex 5:5，右对齐等宽数字）
  private func fieldRow(_ label: String, text: Binding<String>, placeholder: String,
                        suffix: String = "", numeric: Bool = true, showDivider: Bool = true) -> some View {
    VStack(spacing: 0) {
      HStack(alignment: .center, spacing: 8) {
        Text(label)
          .font(.system(size: 15))
          .foregroundStyle(theme.primaryText)
          .lineLimit(2)
          .frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: 4) {
          TextField(placeholder, text: text)
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(theme.primaryText)
            .keyboardType(numeric ? .decimalPad : .default)
            .multilineTextAlignment(.trailing)
            .textFieldStyle(.plain)
            .frame(maxWidth: .infinity)
            // H4：数字键盘加「完成」收起按钮。
            .toolbar {
              ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { hideKeyboard() }
              }
            }
          if !suffix.isEmpty {
            Text(suffix)
              .font(.system(size: 14))
              .foregroundStyle(theme.tertiaryText)
          }
        }
        .frame(maxWidth: .infinity)
      }
      .frame(minHeight: 52)
      if showDivider {
        Rectangle().fill(theme.hairline).frame(height: 0.5)
      }
    }
  }

  /// 自动计算行：标签左、计算值右（等宽数字，强调色）。
  private func calcRow(_ field: ReportField, showDivider: Bool) -> some View {
    let val = ReportData.display(field, values: values)
    return VStack(spacing: 0) {
      HStack {
        Text(field.label)
          .font(.system(size: 15))
          .foregroundStyle(theme.primaryText)
          .lineLimit(2)
        Spacer()
        Text(val.isEmpty ? "—" : val)
          .font(.system(size: 17, weight: .medium).monospacedDigit())
          .foregroundStyle(theme.accent)
          .lineLimit(1)
      }
      .frame(minHeight: 52)
      if showDivider { Rectangle().fill(theme.hairline).frame(height: 0.5) }
    }
  }

  private func field(for id: String) -> ReportField? {
    fields.first { $0.id == id }
  }

  // MARK: - 门店卡（对齐 v2 门店卡：门店名称 + 清空表单）
  private var storeCard: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack {
        Text("门店").font(.system(size: 13)).foregroundStyle(theme.secondaryText)
        Spacer()
        Button { showClearConfirm = true } label: {
          Text("清空表单").font(.system(size: 12)).foregroundStyle(theme.accent)
        }
        .buttonStyle(.plain)
      }
      .padding(.bottom, 4)
      fieldRow("门店名称", text: Binding(get: { store }, set: { store = $0; scheduleAutosave() }),
               placeholder: "填写门店", numeric: false, showDivider: false)
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 10)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.03)
  }

  // MARK: - 基础数据卡
  private var basicCard: some View {
    VStack(spacing: 0) {
      ForEach(basicFields.indices, id: \.self) { i in
        let id = basicFields[i]
        if let f = field(for: id) {
          fieldRow(f.label, text: binding(for: id), placeholder: f.placeholder,
                   suffix: f.suffix, showDivider: i != basicFields.count - 1)
        }
      }
    }
    .padding(.horizontal, 16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.04)
  }

  // MARK: - 自动计算卡
  private var calcCard: some View {
    VStack(spacing: 0) {
      ForEach(calcFields.indices, id: \.self) { i in
        if let f = field(for: calcFields[i]) {
          calcRow(f, showDivider: i != calcFields.count - 1)
        }
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 2)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.05)
  }

  // MARK: - 其他数据卡（Bev apu 只读 + 可填项）
  private var otherCard: some View {
    VStack(spacing: 0) {
      // Bev apu = bev1 ÷ bev2（v2 StatRow emphasize）
      HStack {
        Text("Bev apu").font(.system(size: 15)).foregroundStyle(theme.primaryText)
        Spacer()
        Text(ReportData.ratio(values["bev1"] ?? "", values["bev2"] ?? ""))
          .font(.system(size: 17, weight: .semibold).monospacedDigit())
          .foregroundStyle(theme.accent)
      }
      .frame(minHeight: 52)
      Rectangle().fill(theme.hairline).frame(height: 0.5)
      // bev1 / bev2 两数相除
      fieldRow("Bev 数值1", text: binding(for: "bev1"), placeholder: "如 21")
      fieldRow("Bev 数值2", text: binding(for: "bev2"), placeholder: "如 1")
      ForEach(otherFields.indices, id: \.self) { i in
        let id = otherFields[i]
        if let f = field(for: id) {
          fieldRow(f.label, text: binding(for: id), placeholder: f.placeholder,
                   suffix: f.suffix, showDivider: i != otherFields.count - 1)
        }
      }
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 2)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.06)
  }

  // MARK: - 经营趋势卡（对齐 v2 TrendCard，惊喜功能）
  @State private var trendMetric = 0
  private let trendKeys = ["sales", "adt", "at", "foodStore"]
  private let trendLabels = ["Sales", "ADT", "AT", "food"]

  private var trendCard: some View {
    let series = trendSeries(trendKeys[trendMetric])
    return VStack(alignment: .leading, spacing: 12) {
      HStack {
        Image(systemName: "chart.line.uptrend.xyaxis")
          .font(.system(size: 17, weight: .semibold))
          .foregroundStyle(theme.accent)
        Text("经营趋势").font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.primaryText)
        Spacer()
        if series.count >= 2 {
          let last = series[series.count - 1], prev = series[series.count - 2]
          let pct = prev != 0 ? (last - prev) / prev * 100 : 0
          HStack(spacing: 3) {
            Image(systemName: pct >= 0 ? "arrow.up.right" : "arrow.down.right")
            Text(String(format: "%.1f%%", abs(pct)))
          }
          .font(.system(size: 12, weight: .semibold))
          .foregroundStyle(pct >= 0 ? Color.red : Color.green) // 国内习惯：涨红跌绿
        }
      }
      Picker("", selection: $trendMetric) {
        ForEach(trendLabels.indices, id: \.self) { i in Text(trendLabels[i]).tag(i) }
      }
      .pickerStyle(.segmented)
      if series.isEmpty {
        Text("存 2 次以上历史后，这里会画出 \(trendLabels[trendMetric]) 走势")
          .font(.system(size: 12)).foregroundStyle(theme.tertiaryText)
          .frame(maxWidth: .infinity).multilineTextAlignment(.center)
          .padding(.vertical, 14)
      } else {
        trendBars(series)
      }
    }
    .padding(.horizontal, 16).padding(.vertical, 14)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 10)
    .appearIn(delay: 0.04)
  }

  private func trendSeries(_ key: String) -> [Double] {
    var out: [Double] = []
    for entry in Array(work.reportHistory.prefix(7)) {
      let t = (entry.values[key] ?? "").trimmingCharacters(in: .whitespaces)
      guard let v = Double(t), v > 0 else { continue }
      out.append(v)
    }
    return out.reversed()
  }

  private func trendBars(_ series: [Double]) -> some View {
    let maxV = series.max() ?? 1
    return HStack(alignment: .bottom, spacing: 8) {
      ForEach(series.indices, id: \.self) { i in
        VStack(spacing: 4) {
          Rectangle()
            .fill(theme.accent.opacity(0.35 + 0.65 * CGFloat(i + 1) / CGFloat(series.count)))
            .frame(maxWidth: 26)
            .frame(height: max(6, 70 * CGFloat(series[i] / maxV)))
            .cornerRadius(4)
          Text(trendFmt(series[i]))
            .font(.system(size: 9)).foregroundStyle(theme.tertiaryText)
        }
        .frame(maxWidth: .infinity)
      }
    }
    .frame(height: 96)
  }

  private func trendFmt(_ v: Double) -> String {
    if v >= 10000 { return String(format: "%.1fw", v / 10000) }
    if v >= 1000 { return String(format: "%.1fk", v / 1000) }
    return v.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(v))" : String(format: "%.1f", v)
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
            fieldRow(field.label + " ①", text: binding(for: field.id + "1"), placeholder: "分子")
            fieldRow(field.label + " ②", text: binding(for: field.id + "2"), placeholder: "分母")
          } else {
            fieldRow(field.label, text: binding(for: field.id), placeholder: ruleHint(field))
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
        .accessibilityIdentifier("report.copy")
        .onAppear {
          DebugRegistry.shared.register("report.copy") { copyReport() }
        }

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
        .accessibilityIdentifier("report.save")
        .onAppear {
          DebugRegistry.shared.register("report.save") { saveEntry(action: work.saveDraft) }
        }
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
    // H4：空表单不生成空记录。
    guard filledCount > 0 else { showToast("请先填写报数内容"); return }
    work.autosave(values: values, store: store)
    action(ReportEntry(values: values, store: store))
    savedAt = Date()
    showToast("已保存 · 当前共 \(work.reportHistory.count) 条历史")
  }

  private func copyReport() {
    guard filledCount > 0 else { showToast("请先填写报数内容"); return }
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
    // 对齐 V2 NativeBridge：先企业微信 wxwork://，再微信 weixin://（顺序不能反）。
    let candidates = ["wxwork://", "weixin://"]
    for scheme in candidates {
      if let url = URL(string: scheme), UIApplication.shared.canOpenURL(url) {
        UIApplication.shared.open(url, options: [:]) { ok in
          DispatchQueue.main.async {
            if ok {
              self.showToast("已跳转，粘贴到企微即可发送")
              self.playStamp()
            } else {
              self.showToast("已复制，请手动打开企微粘贴")
            }
          }
        }
        return
      }
    }
    showToast("未检测到企业微信，内容已复制到剪贴板")
  }

  private func clearAllData() {
    values = [:]
    work.autosave(values: values, store: store)
    savedAt = Date()
    showToast("已清空报数数据")
  }

  /// 输入防抖：取消上一个，0.3s 后落盘（H4）。
  private func scheduleAutosave() {
    autosaveWork?.cancel()
    // View 是结构体，不能 [weak self]；直接捕获 self 的不可变副本（@State 写回仍生效）。
    let workItem = DispatchWorkItem {
      guard self.epoch == self.work.resetEpoch else { return }
      self.work.autosave(values: self.values, store: self.store)
      DispatchQueue.main.async { self.savedAt = Date() }
    }
    autosaveWork = workItem
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: workItem)
  }

  /// 立即落盘：取消待执行的防抖项，马上写一次（切后台 / 离开时）。
  private func flushPendingSave() {
    guard epoch == work.resetEpoch else { return }
    autosaveWork?.cancel()
    autosaveWork = nil
    work.autosave(values: values, store: store)
    DispatchQueue.main.async { savedAt = Date() }
  }

  private func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                    to: nil, from: nil, for: nil)
  }

  private func binding(for key: String) -> Binding<String> {
    Binding(get: { values[key] ?? "" }, set: { values[key] = $0; scheduleAutosave() })
  }

  private var previewText: String {
    ReportData.buildTextWithEmoji(store: store.isEmpty ? "门店" : store,
                                  fields: fields, custom: work.customFields,
                                  values: values, showEmoji: showEmoji)
  }

  // MARK: - 盖章彩蛋（V2 星巴克印章 1:1）
  private func playStamp() {
    stampProgress = 0
    // V2 节奏：入场 0.36 → 停留至 0.87 → 淡出到 1.0，总时长约 1.15s。
    withAnimation(.linear(duration: 1.15)) {
      stampProgress = 1
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
      stampProgress = 0
    }
  }

  private var stampOverlay: some View {
    StarbucksStamp(progress: stampProgress, isDark: theme.isDark)
      .frame(width: 300, height: 300)
      .allowsHitTesting(false)
      .opacity(stampProgress > 0 ? 1 : 0)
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
