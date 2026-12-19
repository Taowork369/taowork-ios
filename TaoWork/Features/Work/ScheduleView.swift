import SwiftUI
import UIKit

/// 工时 / 排班页（对齐 v2 schedule_page + wage_logic + shift_actions）：
/// 班次录入（含角色）+ 冲突检测 + 周期切换 + 按人结算 + 模板 + 文本/CSV 导出。
struct ScheduleView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var work = WorkStore.shared

  @State private var name = ""
  @State private var role = ""
  @State private var date = Date()
  @State private var start = "09:00"
  @State private var end = "18:00"
  @State private var recorded = "540"
  @State private var showAdd = false
  @State private var showTemplates = false
  @State private var showExport = false
  @State private var periodOffset = 0  // 0 本期，-1 上期，1 下期
  @State private var conflictMessage: String?

  private let roles = ["", "SM", "BA", "SS"]

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        header
        periodBar
        overviewCard
        addShiftCard
        recordsCard
      }
      .padding(.bottom, 32)
    }
    .background(theme.canvas.ignoresSafeArea())
    .navigationTitle("工时")
    .navigationBarTitleDisplayMode(.inline)
    .hidesFloatingChrome()
    .sheet(isPresented: $showAdd) { addSheet }
    .sheet(isPresented: $showTemplates) { templatesSheet }
    .sheet(isPresented: $showExport) { exportSheet }
    .alert("班次冲突", isPresented: Binding(
      get: { conflictMessage != nil },
      set: { if !$0 { conflictMessage = nil } }
    )) {
      Button("仍要保存", role: .destructive) { if let msg = conflictMessage { performSave(force: true); conflictMessage = nil } }
      Button("取消", role: .cancel) { conflictMessage = nil }
    } message: {
      Text(conflictMessage ?? "")
    }
  }

  // MARK: - 头部
  private var header: some View {
    HStack {
      Text("工时")
        .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
        .foregroundStyle(theme.primaryText)
      Spacer()
      Button { showExport = true } label: {
        Image(systemName: "square.and.arrow.up")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(theme.accent)
          .frame(width: 40, height: DesignToken.Layout.minTouchTarget)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("导出")
      Button { showTemplates = true } label: {
        Image(systemName: "rectangle.stack")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(theme.accent)
          .frame(width: 40, height: DesignToken.Layout.minTouchTarget)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("班次模板")
      Button { showAdd = true } label: {
        Image(systemName: "plus.circle.fill")
          .font(.system(size: 28, weight: .semibold))
          .foregroundStyle(theme.accent)
          .frame(width: DesignToken.Layout.minTouchTarget, height: DesignToken.Layout.minTouchTarget)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("添加班次")
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 8)
    .padding(.bottom, 14)
    .appearIn(delay: 0.02)
  }

  /// 当前周期（半月）。
  private var currentPeriod: Date {
    let cal = Calendar.current
    var comps = cal.dateComponents([.year, .month], from: Date())
    // 基准：本期 1 号；offset 按月移动（半月视图用月内 1/16 分界）。
    comps.month = (comps.month ?? 1) + periodOffset
    comps.day = 1
    return cal.date(from: comps) ?? Date()
  }

  private var periodTitle: String {
    let f = DateFormatter(); f.dateFormat = "yyyy年M月"
    let base = currentPeriod
    return periodOffset == 0 ? "\(f.string(from: base)) · 本期" : f.string(from: base)
  }

  private var periodBar: some View {
    HStack {
      Button { periodOffset -= 1 } label: {
        Image(systemName: "chevron.left").foregroundStyle(theme.secondaryText)
      }.frame(width: 44, height: 40)
      Spacer()
      Text(periodTitle)
        .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
        .foregroundStyle(theme.primaryText)
      Spacer()
      Button { periodOffset += 1 } label: {
        Image(systemName: "chevron.right").foregroundStyle(theme.secondaryText)
      }.frame(width: 44, height: 40)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.04)
  }

  private func isInPeriod(_ shift: ShiftRecord) -> Bool {
    let cal = Calendar.current
    let base = currentPeriod
    return cal.component(.year, from: shift.date) == cal.component(.year, from: base)
      && cal.component(.month, from: shift.date) == cal.component(.month, from: base)
  }

  private var periodShifts: [ShiftRecord] { work.shifts.filter { isInPeriod($0) } }

  /// 概览：总工时 / 总工资 / 总休息。
  private var overviewCard: some View {
    let totalMin = periodShifts.reduce(0) { $0 + $1.effectiveMinutes }
    let totalRest = periodShifts.reduce(0) { $0 + $1.restMinutes }
    let periodNames = Array(Set(periodShifts.map { $0.name }))
    let totalSalary = periodNames.reduce(0.0) { $0 + work.summary(for: $1).salary }
    return HStack(spacing: 0) {
      stat(title: "总工时", value: WorkMath.hoursText(totalMin))
      Divider().frame(height: 36)
      stat(title: "总休息", value: WorkMath.hoursText(totalRest))
      Divider().frame(height: 36)
      stat(title: "总工资", value: WorkMath.money(totalSalary))
    }
    .padding(.vertical, 16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .appearIn(delay: 0.06)
  }

  private func stat(title: String, value: String) -> some View {
    VStack(spacing: 4) {
      Text(value)
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(theme.primaryText)
        .lineLimit(1).minimumScaleFactor(0.8)
      Text(title)
        .font(.system(size: DesignToken.Typography.caption))
        .foregroundStyle(theme.tertiaryText)
    }
    .frame(maxWidth: .infinity)
  }

  /// 按人汇总 + 时薪录入。
  private var addShiftCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("人员结算")
        .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
        .foregroundStyle(theme.primaryText)
      let names = Array(Set(periodShifts.map { $0.name })).sorted()
      if names.isEmpty {
        Text("添加班次后，这里会按人汇总工时与工资")
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.tertiaryText)
      } else {
        ForEach(names, id: \.self) { person in personRow(person) }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, DesignToken.Layout.sectionSpacing)
    .appearIn(delay: 0.10)
  }

  private func personRow(_ person: String) -> some View {
    let s = work.summary(for: person)
    return VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(person)
          .font(.system(size: DesignToken.Typography.body, weight: .medium))
          .foregroundStyle(theme.primaryText)
        Spacer()
        Text("\(WorkMath.hoursText(s.minutes)) · 休 \(WorkMath.hoursText(s.rest))")
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.secondaryText)
        Text(WorkMath.money(s.salary))
          .font(.system(size: DesignToken.Typography.body, weight: .semibold))
          .foregroundStyle(theme.accent)
      }
      HStack(spacing: 6) {
        Text("时薪")
          .font(.system(size: DesignToken.Typography.caption))
          .foregroundStyle(theme.tertiaryText)
        TextField("如 25", value: Binding<Double>(
          get: { work.wages[person] ?? 0 },
          set: { (v: Double) in work.setWage(v, for: person) }
        ), format: .number)
        .keyboardType(.decimalPad)
        .textFieldStyle(.roundedBorder)
        .frame(width: 100)
      }
    }
    .padding(.vertical, 6)
  }

  /// 班次记录列表（可删，显示角色）。
  private var recordsCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("班次记录 (\(periodShifts.count))")
        .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
        .foregroundStyle(theme.primaryText)
      if periodShifts.isEmpty {
        Text("本周期还没有班次，点右上角 + 添加")
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.tertiaryText)
      } else {
        ForEach(periodShifts.sorted(by: { ($0.date, $0.startMinutes) > ($1.date, $1.startMinutes) }), id: \.id) { shift in
          shiftRow(shift)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(16)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.panel)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, DesignToken.Layout.sectionSpacing)
    .appearIn(delay: 0.14)
  }

  private func shiftRow(_ shift: ShiftRecord) -> some View {
    HStack(spacing: 10) {
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          if !shift.role.isEmpty {
            Text(shift.role)
              .font(.system(size: 9, weight: .bold))
              .foregroundStyle(.white)
              .padding(.horizontal, 5).padding(.vertical, 2)
              .background(Capsule().fill(roleColor(shift.role)))
          }
          Text(shift.name)
            .font(.system(size: DesignToken.Typography.body, weight: .medium))
            .foregroundStyle(theme.primaryText)
        }
        Text("\(WorkMath.timeText(shift.startMinutes))–\(WorkMath.timeText(shift.endMinutes)) · 记 \(shift.recordedMinutes)分 · 休 \(shift.restMinutes)分")
          .font(.system(size: DesignToken.Typography.caption))
          .foregroundStyle(theme.tertiaryText)
      }
      Spacer()
      Text(WorkMath.hoursText(shift.effectiveMinutes))
        .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
        .foregroundStyle(theme.accent)
      Button { work.removeShift(shift.id) } label: {
        Image(systemName: "trash")
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(.red)
          .frame(width: 44, height: DesignToken.Layout.minTouchTarget)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("删除班次")
    }
    .frame(minHeight: DesignToken.Layout.minTouchTarget)
  }

  private func roleColor(_ role: String) -> Color {
    switch role {
    case "SM": return .blue
    case "BA": return .orange
    case "SS": return .green
    default: return .gray
    }
  }

  // MARK: - 添加班次 sheet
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
            .font(.system(size: DesignToken.Typography.caption))
            .foregroundStyle(theme.tertiaryText)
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

  private func performSave(force: Bool) {
    guard let s = WorkMath.toMinutes(start),
          let e = WorkMath.toMinutes(end),
          let r = Int(recorded.trimmingCharacters(in: .whitespaces)) else { return }
    let candidate = ShiftRecord(name: name.trimmingCharacters(in: .whitespaces),
                                date: date, startMinutes: s, endMinutes: e,
                                recordedMinutes: r, role: role)
    if !force {
      let conflicts = WorkLogic.conflicts(for: candidate, in: work.shifts)
      if !conflicts.isEmpty {
        conflictMessage = conflicts.map { $0.message }.joined(separator: "\n")
        return
      }
    }
    work.addShift(candidate)
    showAdd = false
  }

  // MARK: - 模板 sheet
  private var templatesSheet: some View {
    NavigationView {
      List {
        ForEach(work.templates, id: \.id) { tpl in
          HStack {
            Button {
              name = tpl.name
              role = tpl.role
              start = WorkMath.timeText(tpl.startMinutes)
              end = WorkMath.timeText(tpl.endMinutes)
              showTemplates = false
              showAdd = true
            } label: {
              VStack(alignment: .leading) {
                Text(tpl.name).foregroundStyle(theme.primaryText)
                Text("\(WorkMath.timeText(tpl.startMinutes))–\(WorkMath.timeText(tpl.endMinutes)) \(tpl.role)")
                  .font(.system(size: DesignToken.Typography.caption))
                  .foregroundStyle(theme.tertiaryText)
              }
            }
            Spacer()
            Button {
              // 用当前录入值保存为模板。
              guard let s = WorkMath.toMinutes(start), let e = WorkMath.toMinutes(end) else { return }
              work.saveTemplate(WorkLogic.Template(name: tpl.name, startMinutes: s, endMinutes: e, role: role))
            } label: {
              Image(systemName: "arrow.triangle.branch").foregroundStyle(theme.accent)
            }
            .buttonStyle(.plain)
          }
        }
        .onDelete { offsets in
          work.deleteTemplates(at: offsets)
        }
        Section {
          Button {
            guard let s = WorkMath.toMinutes(start), let e = WorkMath.toMinutes(end),
                  !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            work.saveTemplate(WorkLogic.Template(name: name.trimmingCharacters(in: .whitespaces),
                                                 startMinutes: s, endMinutes: e, role: role))
          } label: {
            Label("用当前录入保存为模板", systemImage: "plus.circle.fill")
          }
        }
      }
      .navigationTitle("班次模板")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("完成") { showTemplates = false } }
      }
    }
    .navigationViewStyle(.stack)
  }

  // MARK: - 导出 sheet
  private var exportSheet: some View {
    NavigationView {
      VStack(alignment: .leading, spacing: 12) {
        Text("导出本周期班次（\(periodShifts.count) 条）")
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.secondaryText)
        Button {
          UIPasteboard.general.string = WorkLogic.exportText(work.shifts)
        } label: {
          Label("复制文本汇总", systemImage: "doc.on.doc")
            .frame(maxWidth: .infinity)
            .padding().background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard)
            .foregroundStyle(theme.primaryText)
        }.buttonStyle(.plain)
        Button {
          UIPasteboard.general.string = WorkLogic.exportCSV(work.shifts)
        } label: {
          Label("复制 CSV（可粘贴到表格）", systemImage: "tablecells")
            .frame(maxWidth: .infinity)
            .padding().background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard)
            .foregroundStyle(theme.primaryText)
        }.buttonStyle(.plain)
        Spacer()
      }
      .padding(DesignToken.Layout.contentInset)
      .navigationTitle("导出")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .confirmationAction) { Button("完成") { showExport = false } }
      }
    }
    .navigationViewStyle(.stack)
  }
}
