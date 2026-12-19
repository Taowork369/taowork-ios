import SwiftUI

/// 工时 / 排班页（迁移自 v2 schedule_page + wage_logic）：
/// 班次录入 + 按人汇总 + 休息规则（实际−记录+每满4小时10分钟）+ 工资结算。
struct ScheduleView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var work = WorkStore.shared

  @State private var name = ""
  @State private var date = Date()
  @State private var start = "09:00"
  @State private var end = "18:00"
  @State private var recorded = "9:00"
  @State private var showAdd = false

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        header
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
  }

  private var header: some View {
    HStack {
      Text("工时")
        .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
        .foregroundStyle(theme.primaryText)
      Spacer()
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

  /// 概览：总工时 / 总工资 / 总休息。
  private var overviewCard: some View {
    let totalMin = work.shifts.reduce(0) { $0 + $1.effectiveMinutes }
    let totalRest = work.shifts.reduce(0) { $0 + $1.restMinutes }
    let totalSalary = work.allNames.reduce(0.0) { $0 + work.summary(for: $1).salary }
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
        .lineLimit(1)
        .minimumScaleFactor(0.8)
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
      if work.allNames.isEmpty {
        Text("添加班次后，这里会按人汇总工时与工资")
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.tertiaryText)
      } else {
        ForEach(work.allNames, id: \.self) { person in
          personRow(person)
        }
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

  /// 班次记录列表（可删）。
  private var recordsCard: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("班次记录 (\(work.shifts.count))")
        .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
        .foregroundStyle(theme.primaryText)
      if work.shifts.isEmpty {
        Text("还没有班次，点右上角 + 添加")
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.tertiaryText)
      } else {
        ForEach(work.shifts, id: \.id) { shift in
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
        Text(shift.name)
          .font(.system(size: DesignToken.Typography.body, weight: .medium))
          .foregroundStyle(theme.primaryText)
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

  /// 添加班次 sheet。
  private var addSheet: some View {
    NavigationView {
      Form {
        Section("班次") {
          TextField("姓名", text: $name)
          DatePicker("日期", selection: $date, displayedComponents: .date)
          TextField("开始 09:00", text: $start)
            .keyboardType(.numbersAndPunctuation)
          TextField("结束 18:00", text: $end)
            .keyboardType(.numbersAndPunctuation)
          TextField("记录工时（分钟）", text: $recorded)
            .keyboardType(.numberPad)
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
        ToolbarItem(placement: .cancellationAction) {
          Button("取消") { showAdd = false }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("保存") { saveShift() }
            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
      }
    }
    .navigationViewStyle(.stack)
  }

  private func saveShift() {
    guard let s = WorkMath.toMinutes(start),
          let e = WorkMath.toMinutes(end),
          let r = Int(recorded.trimmingCharacters(in: .whitespaces)) else { return }
    work.addShift(ShiftRecord(
      name: name.trimmingCharacters(in: .whitespaces),
      date: date, startMinutes: s, endMinutes: e, recordedMinutes: r
    ))
    showAdd = false
  }
}
