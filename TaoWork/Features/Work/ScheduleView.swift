import SwiftUI
import UIKit

/// 排班·工时页，对齐 v2 schedule_page.dart 的结构与功能：
/// PageHeading + 概览（班次/出勤人数/总工时 + 角色点 + 冲突提示）+ 周期条（周期/自然月/自定义 + DayStrip）
/// + 录入班次（姓名/日期/起止/记录工时 + 添加 + 文档识别 + 复制本周/换班记录）
/// + 当日视图（班次/每人/我的）+ 工时与薪资（三排序 + 合计工时/预估薪资）。
struct ScheduleView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var work = WorkStore.shared

  // 录入表单
  @State private var name = ""
  @State private var role = ""
  @State private var date = Date()
  @State private var start = "09:00"
  @State private var end = "18:00"
  @State private var recorded = ""
  @State private var showAdd = false
  @State private var showTemplates = false
  @State private var showExport = false
  @State private var showPaste = false
  @State private var showOCR = false
  @State private var showSwaps = false
  /// 待确认的冲突保存（A3）：区分新增与编辑，避免编辑时被父级遮挡的 alert 拦截。
  enum PendingSave {
    case new(ShiftRecord)
    case edit(ShiftRecord)
  }
  @State private var pendingSave: PendingSave?
  @State private var conflictMessage: String?
  @State private var editingShift: ShiftRecord?
  @State private var renamingPerson: String?
  @State private var renameText = ""
  @State private var toast: String = ""
  /// 导出 sheet 内的复制反馈：sheet 会遮挡父级 toast，必须在 sheet 内可见。
  @State private var copiedKind: String = ""
  /// 「我的姓名」独立输入（A2）：与录入表单的 name 解耦，只改 work.myName。
  @State private var myNameInput = ""
  @FocusState private var myNameFocused: Bool
  /// 模板独立名称（A9）：默认 "{开始}-{结束} {角色}"，不用员工姓名。
  @State private var templateName = ""

  // 周期
  @State private var periodMode: PeriodMode = .period
  enum PeriodMode: String, CaseIterable { case period = "周期", month = "自然月", custom = "自定义" }
  @State private var periodOffset = 0
  @State private var customStart = Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date()
  @State private var customEnd = Date()
  /// 自定义周期起止日期选择 sheet（A5）。
  @State private var showCustomDatePicker = false
  @State private var customDatePickerIsStart = true

  // 当日视图 / 薪资排序
  @State private var dayView = 0
  @State private var sortKey = "salary"
  @State private var selectedDate = Date()

  private let roles = ["", "SM", "BA", "SS"]

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        pageHeading
        overviewCard
        periodBar
        sectionTitle("录入班次")
        addShiftCard
        sectionTitle("当日视图", trailing: dateLabel(workLogKey(selectedDate)))
        myNameRow
        dayViewCard
        sectionTitle("工时与薪资")
        wageSection
      }
      .padding(.bottom, 32)
    }
    .background(theme.canvas.ignoresSafeArea())
    .navigationTitle("工时")
    .navigationBarTitleDisplayMode(.inline)
    .toolbar {
      ToolbarItemGroup(placement: .navigationBarTrailing) {
        Button { showPaste = true } label: {
          Image(systemName: "doc.text").font(.system(size: 16, weight: .semibold))
        }.accessibilityLabel("粘贴表格导入")
        Button { showOCR = true } label: {
          Image(systemName: "camera.viewfinder").font(.system(size: 16, weight: .semibold))
        }.accessibilityLabel("文档识别")
        Button { showExport = true } label: {
          Image(systemName: "square.and.arrow.up").font(.system(size: 16, weight: .semibold))
        }
        .accessibilityLabel("导出")
        .accessibilityIdentifier("schedule.export")
        .onAppear {
          DebugRegistry.shared.register("schedule.export") { showExport = true }
        }
        Button { showTemplates = true } label: {
          Image(systemName: "rectangle.stack").font(.system(size: 16, weight: .semibold))
        }.accessibilityLabel("班次模板")
      }
    }
    .hidesFloatingChrome()
    .onAppear {
      if name.isEmpty { name = work.myName }
      myNameInput = work.myName
    }
    .onReceive(work.$myName) { newValue in
      if !myNameFocused { myNameInput = newValue }
    }
    .overlay(alignment: .bottom) { toastView }
    .sheet(isPresented: $showAdd) { addSheet }
    .sheet(isPresented: $showTemplates) { templatesSheet }
    .sheet(isPresented: $showExport) { exportSheet }
    .sheet(isPresented: $showPaste) { pasteSheet }
    .sheet(isPresented: $showCustomDatePicker) { customDatePickerSheet }
    .sheet(isPresented: $showOCR) { OCRSheet { importParsedText($0) } }
    .sheet(isPresented: $showSwaps) { swapsSheet }
    .sheet(item: $editingShift) { editSheet($0) }
    .alert("重命名员工", isPresented: Binding(
      get: { renamingPerson != nil }, set: { if !$0 { renamingPerson = nil } }
    )) {
      TextField("新姓名", text: $renameText)
      Button("取消", role: .cancel) { renamingPerson = nil }
      Button("保存") {
        if let old = renamingPerson { work.renamePerson(from: old, to: renameText) }
        renamingPerson = nil
      }
    } message: { Text("将同步更新该员工所有班次与时薪设置") }
    // 父级 alert 只负责「新增」冲突确认；编辑冲突在 EditShiftSheet 内部弹（A3）。
    .alert("班次冲突", isPresented: Binding(
      get: { pendingSave != nil }, set: { if !$0 { pendingSave = nil } }
    )) {
      Button("仍要保存", role: .destructive) {
        if case .new(let s) = pendingSave { work.addShift(s); showToast("已添加 \(s.name) 的班次") }
        pendingSave = nil
      }
      Button("取消", role: .cancel) { pendingSave = nil }
    } message: { Text(conflictMessage ?? "") }
  }

  // MARK: - Page heading（对齐 V2 PageHeading）
  private var pageHeading: some View {
    VStack(alignment: .leading, spacing: 2) {
      Text("排班·工时")
        .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
        .foregroundStyle(theme.primaryText)
      Text("排班、工时与薪资")
        .font(.system(size: DesignToken.Typography.footnote))
        .foregroundStyle(theme.secondaryText)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 6)
    .padding(.bottom, 12)
    .appearIn(delay: 0.02)
  }

  private func sectionTitle(_ title: String, trailing: String? = nil) -> some View {
    HStack {
      Text(title).font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
        .foregroundStyle(theme.primaryText)
      Spacer()
      if let trailing = trailing {
        Text(trailing).font(.system(size: 13)).foregroundStyle(theme.secondaryText)
      }
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, DesignToken.Layout.sectionSpacing)
    .padding(.bottom, 8)
  }

  // MARK: - 周期范围
  private var rangeStart: Date {
    switch periodMode {
    case .custom: return customStart
    case .month:
      let cal = Calendar.current
      var c = cal.dateComponents([.year, .month], from: Date())
      c.month = (c.month ?? 1) + periodOffset; c.day = 1
      return cal.date(from: c) ?? Date()
    case .period:
      // 半月：以今天所在半月为基准，offset 按月半区移动。
      let cal = Calendar.current
      var c = cal.dateComponents([.year, .month], from: Date())
      let todayDay = cal.component(.day, from: Date())
      var half = todayDay >= 16 ? 16 : 1
      half += periodOffset * 15
      while half < 1 { c.month = (c.month ?? 1) - 1; half += 30 }
      while half > 16 { c.month = (c.month ?? 1) + 1; half -= 30 }
      c.day = half
      return cal.date(from: c) ?? Date()
    }
  }

  /// 闭区间末日（A4）：半月周期为 1–15 / 16–真实月末，自然月为月末。
  private var rangeEnd: Date {
    let cal = Calendar.current
    switch periodMode {
    case .custom: return customEnd
    case .month:
      let comps = cal.dateComponents([.year, .month], from: rangeStart)
      return cal.date(from: DateComponents(year: comps.year, month: comps.month, day: 1))?
        .addingTimeInterval(-1) ?? Date()  // 下月 1 日减 1 秒 = 本月末
    case .period:
      let day = cal.component(.day, from: rangeStart)
      if day <= 15 {
        var c = cal.dateComponents([.year, .month], from: rangeStart)
        c.day = 15
        return cal.date(from: c) ?? Date()
      } else {
        // 16 日起：真实月末（考虑大小月 / 闰年）。
        guard let nextMonth = cal.date(byAdding: .month, value: 1, to: rangeStart) else { return Date() }
        var c = cal.dateComponents([.year, .month], from: nextMonth)
        c.day = 1
        return cal.date(from: c)?.addingTimeInterval(-1) ?? Date()
      }
    }
  }

  /// 半开区间右界：末日+1 天，用于过滤避免 16 日重叠（A4）。
  private var rangeEndExclusive: Date {
    Calendar.current.date(byAdding: .day, value: 1, to: rangeEnd) ?? rangeEnd
  }

  private var periodLabel: String {
    let f = DateFormatter(); f.dateFormat = "M/d"
    return "\(f.string(from: rangeStart)) – \(f.string(from: rangeEnd))"
  }

  private var periodShifts: [ShiftRecord] {
    work.shifts.filter { $0.date >= rangeStart && $0.date < rangeEndExclusive }
  }

  // MARK: - 概览卡
  private var overviewCard: some View {
    let shifts = periodShifts
    let shiftCount = shifts.count
    let people = Set(shifts.map { $0.name.trimmingCharacters(in: .whitespaces) }).count
    // 总工时与每人行、合计统一走 WorkMath.summarize(periodShifts) 口径（A1）。
    let summary = WorkMath.summarize(shifts, wages: work.wages)
    let hours = Double(summary.minutes) / 60.0
    let hoursInt = hours.rounded()
    let roleCount: [(String, Int)] = {
      var m: [String: Int] = [:]
      for s in shifts where !s.role.isEmpty { m[s.role, default: 0] += 1 }
      return m.sorted { $0.0 < $1.0 }
    }()
    // 冲突按无序对去重，避免 A↔B 双向重复计数（A10）。
    let rawConflicts = shifts.flatMap { s in
      WorkLogic.conflicts(for: s, in: shifts, excludeId: s.id).map { (s.id, $0) }
    }
    var seenPairs: Set<String> = []
    let conflicts = rawConflicts.filter { pair in
      let key = [pair.0, pair.1.withId].sorted().joined(separator: "|")
      return seenPairs.insert(key).inserted
    }

    return VStack(alignment: .leading, spacing: 12) {
      HStack(spacing: 6) {
        Image(systemName: periodOffset == 0 ? "circle.fill" : "calendar")
          .font(.system(size: 8))
          .foregroundStyle(periodOffset == 0 ? theme.accent : theme.tertiaryText)
        Text(periodOffset == 0 ? "当前周期 · \(periodLabel)" : periodLabel)
          .font(.system(size: 13, weight: periodOffset == 0 ? .semibold : .regular))
          .foregroundStyle(periodOffset == 0 ? theme.accent : theme.secondaryText)
      }
      HStack {
        overviewCell("班次", "\(shiftCount)")
        overviewCell("出勤人数", "\(people)")
        overviewCell("总工时", hours == hoursInt ? "\(Int(hoursInt))h" : String(format: "%.1fh", hours))
      }
      if !roleCount.isEmpty {
        HStack(spacing: 12) {
          ForEach(roleCount.indices, id: \.self) { i in
            HStack(spacing: 5) {
              Circle().fill(roleColor(roleCount[i].0)).frame(width: 9, height: 9)
              Text("\(roleCount[i].0) \(roleCount[i].1)")
                .font(.system(size: 12)).foregroundStyle(theme.secondaryText)
            }
          }
        }
      }
      if !conflicts.isEmpty {
        HStack(spacing: 6) {
          Image(systemName: "exclamationmark.triangle.fill")
            .font(.system(size: 14)).foregroundStyle(.red)
          Text("检测到 \(conflicts.count) 条班次存在时间冲突或重复，已在列表中标红")
            .font(.system(size: 12)).foregroundStyle(.red)
        }
      }
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.04)
  }

  private func overviewCell(_ label: String, _ value: String) -> some View {
    VStack(alignment: .leading, spacing: 3) {
      Text(label).font(.system(size: 12)).foregroundStyle(theme.secondaryText)
      Text(value).font(.system(size: 20, weight: .semibold).monospacedDigit())
        .foregroundStyle(theme.primaryText)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  // MARK: - 周期条 + DayStrip
  private var periodBar: some View {
    VStack(spacing: 8) {
      Picker("", selection: $periodMode) {
        ForEach(PeriodMode.allCases, id: \.self) { m in Text(m.rawValue).tag(m) }
      }
      .pickerStyle(.segmented)
      HStack {
        Button { movePeriod(-1) } label: {
          HStack(spacing: 2) {
            Image(systemName: "chevron.left")
            Text("上一周期").font(.system(size: 12))
          }.foregroundStyle(theme.secondaryText)
        }
        Spacer()
        if periodMode == .custom {
          HStack(spacing: 6) {
            Button { customDatePickerIsStart = true; showCustomDatePicker = true } label: {
              Text("起 \(dateLabel(workLogKey(customStart)))").font(.system(size: 12))
            }
            Text("至").font(.system(size: 12)).foregroundStyle(theme.tertiaryText)
            Button { customDatePickerIsStart = false; showCustomDatePicker = true } label: {
              Text("止 \(dateLabel(workLogKey(customEnd)))").font(.system(size: 12))
            }
          }
          .foregroundStyle(theme.primaryText)
        } else {
          Text(periodLabel).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.primaryText)
        }
        Spacer()
        Button { movePeriod(1) } label: {
          HStack(spacing: 2) {
            Text("下一周期").font(.system(size: 12))
            Image(systemName: "chevron.right")
          }.foregroundStyle(theme.secondaryText)
        }
      }
      if periodMode == .custom {
        HStack(spacing: 6) {
          quickChip("今天") { selectToday }
          quickChip("上一周") { selectWeek(-1) }
          quickChip("本周") { selectWeek(0) }
          quickChip("下一周") { selectWeek(1) }
        }
      }
      Text("按天查看 · 点击某天看每人工时与休息")
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(theme.secondaryText)
        .frame(maxWidth: .infinity, alignment: .leading)
      dayStrip
    }
    .padding(12)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.05)
  }

  private func quickChip(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.system(size: 12, weight: .semibold))
        .foregroundStyle(theme.accent)
        .padding(.horizontal, 10).frame(height: 28)
        .background(theme.accent.opacity(0.12)).cornerRadius(14)
    }
    .buttonStyle(.plain)
  }

  private var dayStrip: some View {
    let days = stripDates
    return ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ForEach(days, id: \.self) { d in
          let key = workLogKey(d)
          let count = work.shifts.filter { workLogKey($0.date) == key }.count
          let selected = workLogKey(selectedDate) == key
          Button { selectedDate = d } label: {
            VStack(spacing: 3) {
              Text(weekdayShort(d)).font(.system(size: 11)).foregroundStyle(selected ? theme.accent : theme.tertiaryText)
              Text("\(Calendar.current.component(.day, from: d))")
                .font(.system(size: 16, weight: selected ? .bold : .medium))
                .foregroundStyle(selected ? theme.accent : theme.primaryText)
              Circle().fill(count > 0 ? theme.accent : Color.clear).frame(width: 4, height: 4)
            }
            .frame(width: 42, height: 62)
            .background(selected ? theme.accent.opacity(0.12) : theme.secondaryFill)
            .cornerRadius(12)
          }
          .buttonStyle(.plain)
          .accessibilityLabel("\(dateLabel(key))，\(count) 个班次")
        }
      }
    }
  }

  private var stripDates: [Date] {
    let cal = Calendar.current
    // 一律以 selectedDate 为锚点（A4），周期切换后 strip 跟着代表日走。
    return (-3...3).compactMap { cal.date(byAdding: .day, value: $0, to: selectedDate) }
  }

  private func movePeriod(_ delta: Int) {
    if periodMode == .custom {
      let span = Calendar.current.dateComponents([.day], from: customStart, to: customEnd).day ?? 6
      guard let ns = Calendar.current.date(byAdding: .day, value: delta * (span + 1), to: customStart),
            let ne = Calendar.current.date(byAdding: .day, value: delta * (span + 1), to: customEnd) else { return }
      customStart = ns; customEnd = ne
      // 把代表日钳到新周期（A4）。
      selectedDate = min(max(selectedDate, ns), ne)
    } else {
      periodOffset += delta
      // 周期改变后，把 selectedDate 移到新周期内的代表日（A4）。
      let start = rangeStart
      let end = rangeEnd
      let cal = Calendar.current
      if selectedDate < start {
        selectedDate = start
      } else if selectedDate > end {
        selectedDate = end
      } else {
        // 保持日号，钳到新周期范围；例如 20 日在上半月则落到 15 日。
        let day = cal.component(.day, from: selectedDate)
        let clamped = min(max(day, cal.component(.day, from: start)), cal.component(.day, from: end))
        var c = cal.dateComponents([.year, .month], from: start)
        c.day = clamped
        selectedDate = cal.date(from: c) ?? start
      }
    }
  }

  private var selectToday: Void { selectedDate = Date(); customStart = Calendar.current.date(byAdding: .day, value: -6, to: Date()) ?? Date(); customEnd = Date() }
  private func selectWeek(_ offset: Int) {
    let cal = Calendar.current
    let base = Calendar.current.date(byAdding: .weekOfYear, value: offset, to: Date()) ?? Date()
    customStart = cal.date(byAdding: .day, value: -6, to: base) ?? base
    customEnd = base
    selectedDate = base
  }

  // MARK: - 录入班次卡（内联，对齐 V2 录入班次）
  private var addShiftCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      fieldRowInline("姓名", text: $name, placeholder: "本人姓名", numeric: false)
      Button {
        // 日期由系统日期选择器承载：用 sheet 里的 DatePicker 太重，这里用 compactDatePicker 弹层。
        showAdd = true
      } label: {
        HStack {
          Image(systemName: "calendar")
          Text(dateKeySelected).font(.system(size: 15, weight: .medium))
        }
        .foregroundStyle(theme.primaryText)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(theme.secondaryFill).cornerRadius(DesignToken.Radius.standard)
      }.buttonStyle(.plain)

      HStack(spacing: 10) {
        timeChip("开始 \(start)") { showAdd = true }
        timeChip("结束 \(end)") { showAdd = true }
      }
      fieldRowInline("记录工时", text: $recorded, placeholder: "留空按实际时长")
      primaryButton("添加班次", icon: "plus") { performSave(force: false) }
        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        .accessibilityIdentifier("schedule.add")
        .onAppear {
          DebugRegistry.shared.register("schedule.add") { performSave(force: false) }
        }
      secondaryButton("文档识别 · 拍照或选图", icon: "doc.text.viewfinder") { showOCR = true }
      HStack(spacing: 10) {
        secondaryButton("复制本周", icon: "doc.on.doc") { copyWeekText }
        secondaryButton("换班记录", icon: "arrow.left.arrow.right") { showSwaps = true }
      }
    }
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.06)
  }

  private var dateKeySelected: String {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: date)
  }

  private func fieldRowInline(_ label: String, text: Binding<String>, placeholder: String, numeric: Bool = true) -> some View {
    HStack(spacing: 8) {
      Text(label).font(.system(size: 15)).foregroundStyle(theme.primaryText)
        .frame(maxWidth: .infinity, alignment: .leading)
      TextField(placeholder, text: text)
        .font(.system(size: 15)).foregroundStyle(theme.primaryText)
        .keyboardType(numeric ? .decimalPad : .default)
        .multilineTextAlignment(.trailing)
        .textFieldStyle(.plain)
        .frame(maxWidth: .infinity)
    }
    .frame(minHeight: 44)
    .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline).frame(height: 0.5) }
  }

  private func timeChip(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: "clock")
        Text(title).font(.system(size: 14, weight: .medium))
      }
      .foregroundStyle(theme.primaryText)
      .frame(maxWidth: .infinity, minHeight: 44)
      .background(theme.secondaryFill).cornerRadius(DesignToken.Radius.standard)
    }.buttonStyle(.plain)
  }

  private func primaryButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: icon)
        Text(title).font(.system(size: 15, weight: .semibold))
      }
      .foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 46)
      .background(theme.accent).cornerRadius(DesignToken.Radius.standard)
    }.buttonStyle(.plain)
  }

  private func secondaryButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 6) {
        Image(systemName: icon)
        Text(title).font(.system(size: 14, weight: .medium))
      }
      .foregroundStyle(theme.accent).frame(maxWidth: .infinity, minHeight: 44)
      .background(theme.accent.opacity(0.10)).cornerRadius(DesignToken.Radius.standard)
    }.buttonStyle(.plain)
  }

  // MARK: - 我的姓名（A2，独立于录入表单的姓名）
  private var myNameRow: some View {
    HStack(spacing: 10) {
      Image(systemName: "person.crop.circle")
        .font(.system(size: 15, weight: .semibold))
        .foregroundStyle(theme.accent)
      Text("我的姓名").font(.system(size: 14, weight: .medium)).foregroundStyle(theme.secondaryText)
      TextField("输入我的姓名", text: $myNameInput)
        .font(.system(size: 14))
        .foregroundStyle(theme.primaryText)
        .focused($myNameFocused)
        .onSubmit { commitMyName() }
      if !myNameInput.isEmpty {
        Button {
          myNameInput = ""
          work.setMyName("")
        } label: {
          Image(systemName: "xmark.circle.fill").font(.system(size: 14)).foregroundStyle(theme.tertiaryText)
        }
        .buttonStyle(.plain)
      }
    }
    .padding(.horizontal, 14)
    .padding(.vertical, 10)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.standard)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.bottom, 10)
    // 失焦即提交，避免输入后不点回车不生效。
    .onChange(of: myNameFocused) { focused in
      if !focused { commitMyName() }
    }
  }

  private func commitMyName() {
    work.setMyName(myNameInput)
    myNameInput = work.myName
  }

  // MARK: - 当日视图（班次/每人/我的）
  private var dayViewCard: some View {
    let dayShifts = work.shifts.filter { workLogKey($0.date) == workLogKey(selectedDate) }
    let names = Array(Set(dayShifts.map { $0.name })).sorted()
    let myName = work.myName
    let mine = dayShifts.filter { $0.name == myName }
    let colleagues = dayShifts.filter { $0.name != myName }

    return VStack(spacing: 10) {
      Picker("", selection: $dayView) {
        Text("班次").tag(0); Text("每人").tag(1); Text("我的").tag(2)
      }
      .pickerStyle(.segmented)
      if dayView == 0 {
        if dayShifts.isEmpty {
          EmptyView(text: "当天暂无班次", icon: "calendar.badge.plus", theme: theme)
        } else {
          ForEach(dayShifts.sorted { $0.startMinutes < $1.startMinutes }, id: \.id) { s in
            shiftRow(s)
          }
        }
      } else if dayView == 1 {
        if names.isEmpty {
          EmptyView(text: "当天暂无人员班次", icon: "person.2", theme: theme)
        } else {
          ForEach(names, id: \.self) { person in
            let list = dayShifts.filter { $0.name == person }
            HStack {
              Text(person).font(.system(size: 15, weight: .medium)).foregroundStyle(theme.primaryText)
              Spacer()
              Text(WorkMath.hoursText(list.reduce(0) { $0 + $1.effectiveMinutes }))
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.accent)
            }
            .frame(minHeight: 44)
            .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline).frame(height: 0.5) }
          }
        }
      } else {
        if mine.isEmpty && colleagues.isEmpty {
          EmptyView(text: "当天没有我的班次或重叠同事", icon: "person.crop.circle", theme: theme)
        } else {
          if !mine.isEmpty {
            Text("我的班次").font(.system(size: 12)).foregroundStyle(theme.secondaryText)
              .frame(maxWidth: .infinity, alignment: .leading)
            ForEach(mine, id: \.id) { s in
              infoRow(title: "\(WorkMath.timeText(s.startMinutes))–\(WorkMath.timeText(s.endMinutes)) · \(WorkMath.hoursText(s.effectiveMinutes))",
                      subtitle: s.recordedMinutes > 0 ? "可休息 \(WorkMath.hoursText(s.restMinutes))" : "未填写记录工时")
            }
          }
          if !colleagues.isEmpty {
            Text("重叠同事").font(.system(size: 12)).foregroundStyle(theme.secondaryText)
              .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            ForEach(colleagues, id: \.id) { s in
              HStack {
                Text("\(s.name)  \(WorkMath.timeText(s.startMinutes))–\(WorkMath.timeText(s.endMinutes))")
                  .font(.system(size: 14)).foregroundStyle(theme.primaryText)
                Spacer()
                Text(WorkMath.hoursText(s.effectiveMinutes))
                  .font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.secondaryText)
              }.frame(minHeight: 40)
            }
          }
        }
      }
    }
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.07)
  }

  private func infoRow(title: String, subtitle: String) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      Text(title).font(.system(size: 14)).foregroundStyle(theme.primaryText)
      Text(subtitle).font(.system(size: 12)).foregroundStyle(theme.secondaryText)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .frame(minHeight: 44)
    .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline).frame(height: 0.5) }
  }

  private func shiftRow(_ s: ShiftRecord) -> some View {
    let conflict = !WorkLogic.conflicts(for: s, in: work.shifts, excludeId: s.id).isEmpty
    return HStack(spacing: 10) {
      Button { editingShift = s } label: {
        HStack(spacing: 10) {
          VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
              if conflict { Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundStyle(.red) }
              if !s.role.isEmpty {
                Text(s.role).font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                  .padding(.horizontal, 5).padding(.vertical, 2).background(Capsule().fill(roleColor(s.role)))
              }
              Text(s.name).font(.system(size: 15, weight: .medium)).foregroundStyle(theme.primaryText)
            }
            // 冲突行时间文本标红，与概览「已标红」文案一致（A10）。
            Text("\(WorkMath.timeText(s.startMinutes))–\(WorkMath.timeText(s.endMinutes)) · 记 \(s.recordedMinutes)分 · 休 \(s.restMinutes)分")
              .font(.system(size: 12)).foregroundStyle(conflict ? .red : theme.tertiaryText)
          }
          Spacer()
          VStack(alignment: .trailing, spacing: 2) {
            Text(WorkMath.hoursText(s.effectiveMinutes))
              .font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.accent)
            Text(WorkMath.money(work.wages[s.name] ?? 0))
              .font(.system(size: 11)).foregroundStyle(theme.tertiaryText)
          }
        }
      }
      .buttonStyle(.plain)
      .contextMenu {
        Button("修改 \(s.name) 的班次") { editingShift = s }
        Button("重命名 \(s.name)") { renamingPerson = s.name; renameText = s.name }
        Button("删除 \(s.name) 的班次", role: .destructive) { work.removeShift(s.id) }
      }
      Button { work.removeShift(s.id) } label: {
        Image(systemName: "trash").font(.system(size: 14)).foregroundStyle(.red)
          .frame(width: 40, height: 44).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityLabel("删除班次")
    }
    .frame(minHeight: 48)
    .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline).frame(height: 0.5) }
  }

  // MARK: - 工时与薪资（三排序 + 合计）
  private var wageSection: some View {
    let rows = sortedWageRows
    return VStack(spacing: 10) {
      Picker("", selection: $sortKey) {
        Text("按薪资").tag("salary"); Text("按工时").tag("hours"); Text("按姓名").tag("name")
      }
      .pickerStyle(.segmented)
      VStack(spacing: 0) {
        if rows.isEmpty {
          EmptyView(text: "当前周期没有排班数据", icon: "calendar.badge.plus", theme: theme)
        } else {
          ForEach(rows, id: \.name) { row in wageRow(row) }
        }
        // 合计与每人行、总工时统一口径：summarize 内按姓名去重各算一次（A1）。
        let period = periodShifts
        let summary = WorkMath.summarize(period, wages: work.wages)
        let totalMin = summary.minutes
        let totalSalary = summary.salary
        let missing = Set(period.filter { (work.wages[$0.name] ?? 0) <= 0 }.map { $0.name }).count
        VStack(alignment: .leading, spacing: 4) {
          Rectangle().fill(theme.hairline).frame(height: 0.5)
          HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
              Text("合计工时").font(.system(size: 13)).foregroundStyle(theme.secondaryText)
              Text(WorkMath.hoursText(totalMin)).font(.system(size: 24, weight: .semibold).monospacedDigit())
                .foregroundStyle(theme.primaryText)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
              Text("预估薪资").font(.system(size: 13)).foregroundStyle(theme.secondaryText)
              Text(WorkMath.money(totalSalary)).font(.system(size: 24, weight: .bold).monospacedDigit())
                .foregroundStyle(theme.accent)
            }
          }
          .padding(.top, 12)
          if missing > 0 {
            Text("\(missing) 人未设时薪，未计入薪资")
              .font(.system(size: 12)).foregroundStyle(theme.secondaryText)
          }
        }
      }
      .padding(16)
      .background(theme.panel)
      .cornerRadius(DesignToken.Radius.panel)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.08)
  }

  private struct WageRow { let name: String; let minutes: Int; let rest: Int; let salary: Double }
  private var sortedWageRows: [WageRow] {
    let period = periodShifts
    let names = Set(period.map { $0.name })
    // 每人行只统计当前周期内该人的班次，与总工时/合计口径一致（A1）。
    let rows = names.map { n -> WageRow in
      let s = WorkMath.summarize(period.filter { $0.name == n }, wages: work.wages)
      return WageRow(name: n, minutes: s.minutes, rest: s.rest, salary: s.salary)
    }
    switch sortKey {
    case "hours": return rows.sorted { $0.minutes > $1.minutes }
    case "name": return rows.sorted { $0.name < $1.name }
    default: return rows.sorted { $0.salary > $1.salary }
    }
  }

  private func wageRow(_ row: WageRow) -> some View {
    VStack(spacing: 6) {
      HStack {
        HStack(spacing: 6) {
          Text(row.name).font(.system(size: 15, weight: .medium)).foregroundStyle(theme.primaryText)
          Button { renamingPerson = row.name; renameText = row.name } label: {
            Image(systemName: "pencil").font(.system(size: 11)).foregroundStyle(theme.tertiaryText)
          }.buttonStyle(.plain)
        }
        Spacer()
        Text("\(WorkMath.hoursText(row.minutes)) · 休 \(WorkMath.hoursText(row.rest))")
          .font(.system(size: 12)).foregroundStyle(theme.secondaryText)
        Text(WorkMath.money(row.salary))
          .font(.system(size: 15, weight: .semibold)).foregroundStyle(theme.accent)
      }
      HStack(spacing: 6) {
        Text("时薪").font(.system(size: 12)).foregroundStyle(theme.tertiaryText)
        TextField("如 25", value: Binding<Double>(
          get: { work.wages[row.name] ?? 0 },
          set: { work.setWage($0, for: row.name) }
        ), format: .number)
        .keyboardType(.decimalPad).textFieldStyle(.roundedBorder).frame(width: 100)
      }
    }
    .padding(.vertical, 8)
    .overlay(alignment: .bottom) { Rectangle().fill(theme.hairline).frame(height: 0.5) }
  }

  // MARK: - 工具
  private func workLogKey(_ d: Date) -> String {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d)
  }
  private func dateLabel(_ key: String) -> String {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
    guard let d = f.date(from: key) else { return key }
    let f2 = DateFormatter(); f2.dateFormat = "M月d日"; return f2.string(from: d)
  }
  private func weekdayShort(_ d: Date) -> String {
    let names = ["日", "一", "二", "三", "四", "五", "六"]
    return names[Calendar.current.component(.weekday, from: d) - 1]
  }
  private func roleColor(_ role: String) -> Color {
    switch role { case "SM": return .blue; case "BA": return .orange; case "SS": return .green; default: return .gray }
  }

  private var copyWeekText: Void {
    UIPasteboard.general.string = WorkLogic.exportText(periodShifts)
    showToast("已复制本周排班文本，可粘贴到店长群 / 企微")
  }

  /// 新增班次保存（A3：performSave 只负责新增；A6：记录工时钳制 + 非法时间 toast）。
  private func performSave(force: Bool) {
    guard let s = WorkMath.toMinutes(start), let e = WorkMath.toMinutes(end) else {
      showToast("开始或结束时间格式不正确，请填 HH:mm")
      return
    }
    let actual = s < e ? e - s : e + 1440 - s
    let rawRecorded = Int(recorded.trimmingCharacters(in: .whitespaces))
    // 留空按实际时长；非空钳制到 0...实际分钟（A6）。
    let r = max(0, min(actual, rawRecorded ?? actual))
    let candidate = ShiftRecord(name: name.trimmingCharacters(in: .whitespaces), date: date,
                                startMinutes: s, endMinutes: e, recordedMinutes: r, role: role)
    if !force {
      let conflicts = WorkLogic.conflicts(for: candidate, in: work.shifts)
      if !conflicts.isEmpty {
        pendingSave = .new(candidate)
        conflictMessage = conflicts.map { $0.message }.joined(separator: "\n")
        return
      }
    }
    work.addShift(candidate)
    showAdd = false
    showToast("已添加 \(candidate.name) 的班次")
  }

  private func importParsedText(_ text: String) {
    let year = Calendar.current.component(.year, from: Date())
    var hasDateHeader = false
    let parsed = WorkLogic.parsePastedTable(text, year: year, dateHeaderFound: &hasDateHeader)
    guard !parsed.isEmpty else { showToast("未识别到班次，请检查格式"); return }
    let result = work.importShifts(parsed)
    if hasDateHeader {
      showToast("已导入 \(result.added) 条，合并重复 \(result.merged) 条")
    } else {
      // 未定位到日期表头：明确提示已按今天记录，避免静默误区（A8）。
      showToast("未识别到日期列，已按今天记录 \(result.added) 条；如需指定日期请在首行加 12/1 12/2 表头")
    }
  }

  private func showToast(_ msg: String) {
    toast = msg
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.9) { toast = "" }
  }

  /// sheet 内的复制反馈：1.5 秒后恢复按钮原文案。
  private func markCopied(_ kind: String) {
    copiedKind = kind
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
      if copiedKind == kind { copiedKind = "" }
    }
  }

  private var toastView: some View {
    Group {
      if !toast.isEmpty {
        Text(toast).font(.system(size: DesignToken.Typography.footnote, weight: .medium))
          .foregroundStyle(.white).padding(.horizontal, 16).padding(.vertical, 10)
          .background(Color.black.opacity(0.78)).cornerRadius(20).padding(.bottom, 24)
          .allowsHitTesting(false)
      }
    }
    .animation(.easeInOut(duration: 0.2), value: toast)
  }

  // MARK: - 空态
  private struct EmptyView: View {
    let text: String; let icon: String; let theme: AppTheme
    var body: some View {
      VStack(spacing: 8) {
        Image(systemName: icon).font(.system(size: 28)).foregroundStyle(theme.tertiaryText)
        Text(text).font(.system(size: 13)).foregroundStyle(theme.secondaryText)
      }.frame(maxWidth: .infinity).padding(.vertical, 20)
    }
  }

  // MARK: - 添加班次 sheet（完整日期/时间/角色编辑）
  private var addSheet: some View {
    NavigationView {
      Form {
        Section("班次") {
          TextField("姓名", text: $name)
          Picker("角色", selection: $role) {
            ForEach(roles, id: \.self) { r in Text(r.isEmpty ? "无" : r).tag(r) }
          }
          DatePicker("日期", selection: $date, displayedComponents: .date)
          TextField("开始 09:00", text: $start).keyboardType(.numbersAndPunctuation)
          TextField("结束 18:00", text: $end).keyboardType(.numbersAndPunctuation)
          TextField("记录工时（分钟）", text: $recorded).keyboardType(.numberPad)
        }
        Section {
          Text("休息 = 实际 − 记录 + 每满 4 小时补 10 分钟")
            .font(.system(size: DesignToken.Typography.caption)).foregroundStyle(theme.tertiaryText)
        }
      }
      .navigationTitle("添加班次")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("取消") { showAdd = false } }
        ToolbarItem(placement: .confirmationAction) {
          Button("保存") { performSave(force: false) }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
      }
    }
    .navigationViewStyle(.stack)
  }

  // MARK: - 模板 sheet
  private var templatesSheet: some View {
    NavigationView {
      List {
        ForEach(work.templates, id: \.id) { tpl in
          HStack {
          Button {
            // 模板只填时间/角色，不改录入表单的姓名，更不改 myName（A2/A9）。
            role = tpl.role
            start = WorkMath.timeText(tpl.startMinutes)
            end = WorkMath.timeText(tpl.endMinutes)
            showTemplates = false; showAdd = true
          } label: {
            VStack(alignment: .leading) {
              Text(tpl.name).foregroundStyle(theme.primaryText)
              Text("\(WorkMath.timeText(tpl.startMinutes))–\(WorkMath.timeText(tpl.endMinutes)) \(tpl.role)")
                .font(.system(size: DesignToken.Typography.caption)).foregroundStyle(theme.tertiaryText)
            }
          }
          Spacer()
          Button {
            work.saveTemplate(WorkLogic.Template(name: tpl.name, startMinutes: tpl.startMinutes,
                                                  endMinutes: tpl.endMinutes, role: tpl.role))
          } label: { Image(systemName: "arrow.triangle.branch").foregroundStyle(theme.accent) }
          .buttonStyle(.plain)
          }
        }
        .onDelete { work.deleteTemplates(at: $0) }
        Section("新建模板") {
          // 模板名独立，默认 "{开始}-{结束} {角色}"（A9），不再是员工姓名。
          TextField("模板名称", text: $templateName)
          Button {
            guard let s = WorkMath.toMinutes(start), let e = WorkMath.toMinutes(end) else { return }
            let defaultName = "\(WorkMath.timeText(s))-\(WorkMath.timeText(e))\(role.isEmpty ? "" : " \(role)")"
            let finalName = templateName.trimmingCharacters(in: .whitespaces).isEmpty
              ? defaultName : templateName.trimmingCharacters(in: .whitespaces)
            work.saveTemplate(WorkLogic.Template(name: finalName, startMinutes: s, endMinutes: e, role: role))
            templateName = ""
          } label: { Label("用当前起止时间保存为模板", systemImage: "plus.circle.fill") }
        }
      }
      .navigationTitle("班次模板").navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showTemplates = false } } }
    }
    .navigationViewStyle(.stack)
  }

  // MARK: - 自定义周期起止日期 sheet（A5）
  private var customDatePickerSheet: some View {
    NavigationView {
      VStack(alignment: .leading, spacing: 12) {
        Text(customDatePickerIsStart ? "选择起始日期" : "选择结束日期")
          .font(.system(size: DesignToken.Typography.footnote)).foregroundStyle(theme.secondaryText)
        DatePicker(
          customDatePickerIsStart ? "起始" : "结束",
          selection: Binding<Date>(
            get: { customDatePickerIsStart ? customStart : customEnd },
            set: { newValue in
              if customDatePickerIsStart {
                customStart = min(newValue, customEnd)
                selectedDate = customStart
              } else {
                customEnd = max(newValue, customStart)
                selectedDate = customEnd
              }
            }
          ),
          displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        Spacer()
      }
      .padding(DesignToken.Layout.contentInset)
      .navigationTitle("自定义周期").navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showCustomDatePicker = false } } }
    }
    .navigationViewStyle(.stack)
  }

  // MARK: - 导出 sheet
  private var exportSheet: some View {
    NavigationView {
      VStack(alignment: .leading, spacing: 12) {
        Text("导出本周期班次（\(periodShifts.count) 条）")
          .font(.system(size: DesignToken.Typography.footnote)).foregroundStyle(theme.secondaryText)
        Button {
          UIPasteboard.general.string = WorkLogic.exportText(periodShifts)
          markCopied("text")
        } label: {
          Label(copiedKind == "text" ? "已复制 ✓" : "复制本周排班（可发店长群）",
                systemImage: copiedKind == "text" ? "checkmark.circle.fill" : "doc.on.doc")
            .frame(maxWidth: .infinity).padding().background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard).foregroundStyle(theme.primaryText)
        }
        .buttonStyle(.plain)
        Button {
          UIPasteboard.general.string = WorkLogic.exportCSV(periodShifts)
          markCopied("csv")
        } label: {
          Label(copiedKind == "csv" ? "已复制 ✓" : "复制 CSV（可粘贴到表格软件）",
                systemImage: copiedKind == "csv" ? "checkmark.circle.fill" : "tablecells")
            .frame(maxWidth: .infinity).padding().background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard).foregroundStyle(theme.primaryText)
        }
        .buttonStyle(.plain)
        Spacer()
      }
      .padding(DesignToken.Layout.contentInset)
      .navigationTitle("导出").navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showExport = false } } }
    }
    .navigationViewStyle(.stack)
  }

  // MARK: - 粘贴表格 sheet
  @State private var pasteText = ""
  private var pasteSheet: some View {
    NavigationView {
      VStack(alignment: .leading, spacing: 12) {
        Text("从表格复制后粘贴，列之间用 Tab 或多个空格分隔；首行为日期表头（如 12/1 12/2）")
          .font(.system(size: DesignToken.Typography.footnote)).foregroundStyle(theme.secondaryText)
        TextEditor(text: $pasteText).font(.system(size: 14)).frame(minHeight: 220)
          .padding(8).background(theme.secondaryFill).cornerRadius(DesignToken.Radius.standard)
          .autocapitalization(.none).disableAutocorrection(true)
        Spacer()
      }
      .padding(DesignToken.Layout.contentInset)
      .navigationTitle("粘贴表格").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("取消") { showPaste = false } }
        ToolbarItem(placement: .confirmationAction) {
          Button("导入") { importParsedText(pasteText); showPaste = false }
            .disabled(pasteText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
      }
    }
    .navigationViewStyle(.stack)
  }

  // MARK: - 换班记录 sheet（基于班次列表的只读时间线）
  private var swapsSheet: some View {
    NavigationView {
      List {
        if periodShifts.isEmpty {
          Text("当前周期没有换班记录").foregroundStyle(theme.tertiaryText)
        } else {
          ForEach(periodShifts.sorted { $0.date > $1.date }, id: \.id) { s in
            HStack {
              VStack(alignment: .leading) {
                Text(s.name).foregroundStyle(theme.primaryText)
                Text("\(dateLabel(workLogKey(s.date))) \(WorkMath.timeText(s.startMinutes))–\(WorkMath.timeText(s.endMinutes))")
                  .font(.system(size: 12)).foregroundStyle(theme.tertiaryText)
              }
              Spacer()
              if !s.role.isEmpty { Text(s.role).font(.system(size: 11, weight: .bold)).foregroundStyle(roleColor(s.role)) }
            }
          }
        }
      }
      .navigationTitle("班次一览").navigationBarTitleDisplayMode(.inline)
      .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showSwaps = false } } }
    }
    .navigationViewStyle(.stack)
  }

  // MARK: - 编辑班次（A3：冲突提示在 sheet 内部，确认后强制更新）
  private func editSheet(_ shift: ShiftRecord) -> some View {
    EditShiftSheet(
      shift: shift,
      roles: roles,
      theme: theme,
      conflictText: { updated in
        let conflicts = WorkLogic.conflicts(for: updated, in: work.shifts, excludeId: updated.id)
        return conflicts.map { $0.message }.joined(separator: "\n")
      },
      onSave: { updated in
        work.updateShift(updated)
        editingShift = nil
        showToast("班次已更新")
      },
      onForceSave: { updated in
        work.updateShift(updated)
        editingShift = nil
        showToast("班次已更新")
      },
      onCancel: { editingShift = nil }
    )
  }
}

/// 编辑班次弹层（自持输入状态）。A7：起止时间用 DatePicker(hourAndMinute) 避免退格被旧值还原。
private struct EditShiftSheet: View {
  @State var shift: ShiftRecord
  let roles: [String]
  let theme: AppTheme
  /// 返回冲突文案（空串表示无冲突），由 sheet 内部决定是否弹 alert（A3）。
  let conflictText: (ShiftRecord) -> String
  let onSave: (ShiftRecord) -> Void
  let onForceSave: (ShiftRecord) -> Void
  let onCancel: () -> Void

  @State private var localConflict: String?

  /// 分钟值 ↔ Date，供 DatePicker(hourAndMinute) 使用（iOS 15 兼容）。
  private func timeDate(_ minutes: Int) -> Date {
    var comps = DateComponents()
    comps.hour = minutes / 60
    comps.minute = minutes % 60
    return Calendar.current.date(from: comps) ?? Date()
  }
  private func minutesFromDate(_ date: Date) -> Int {
    let cal = Calendar.current
    return cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
  }

  var body: some View {
    NavigationView {
      Form {
        Section("班次") {
          TextField("姓名", text: $shift.name)
          Picker("角色", selection: $shift.role) {
            ForEach(roles, id: \.self) { r in Text(r.isEmpty ? "无" : r).tag(r) }
          }
          DatePicker("日期", selection: $shift.date, displayedComponents: .date)
          DatePicker("开始", selection: Binding(
            get: { timeDate(shift.startMinutes) },
            set: { shift.startMinutes = minutesFromDate($0) }
          ), displayedComponents: .hourAndMinute)
          DatePicker("结束", selection: Binding(
            get: { timeDate(shift.endMinutes) },
            set: { shift.endMinutes = minutesFromDate($0) }
          ), displayedComponents: .hourAndMinute)
          TextField("记录工时（分钟）", text: Binding(
            get: { String(shift.recordedMinutes) },
            set: { shift.recordedMinutes = Int($0.trimmingCharacters(in: .whitespaces)) ?? 0 }
          )).keyboardType(.numberPad)
        }
      }
      .navigationTitle("编辑班次").navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("取消", action: onCancel) }
        ToolbarItem(placement: .confirmationAction) {
          Button("保存") { requestSave() }
            .disabled(shift.name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
      }
      // 编辑冲突在 sheet 内部弹，不依赖被 sheet 遮挡的父级 alert（A3）。
      .alert("班次冲突", isPresented: Binding(
        get: { localConflict != nil }, set: { if !$0 { localConflict = nil } }
      )) {
        Button("仍要保存", role: .destructive) {
          onForceSave(shift)
          localConflict = nil
        }
        Button("取消", role: .cancel) { localConflict = nil }
      } message: { Text(localConflict ?? "") }
    }
    .navigationViewStyle(.stack)
    .environmentObject(theme)
  }

  private func requestSave() {
    let text = conflictText(shift)
    if text.isEmpty {
      onSave(shift)
    } else {
      localConflict = text
    }
  }
}
