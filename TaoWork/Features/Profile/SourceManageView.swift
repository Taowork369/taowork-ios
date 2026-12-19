import SwiftUI

/// 订阅源管理。Kumone 二级页骨架：大标题 + 分组列表 + 测活反馈。
/// 数据层全部走 TVRepository，导入后立即生效并刷新首页。
struct SourceManageView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var tv = TVRepository.shared

  @State private var inputText: String = ""
  @State private var nameText: String = ""
  @State private var testing: Bool = false
  @State private var testMessage: String = ""
  @State private var testOK: Bool = false

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        header
        savedGroup
        builtInGroup
        addGroup
      }
      .padding(.bottom, 40)
    }
    .background(theme.canvas.ignoresSafeArea())
    .navigationTitle("订阅源")
    .navigationBarTitleDisplayMode(.inline)
    .hidesFloatingChrome()
  }

  // MARK: - 顶部说明

  private var header: some View {
    VStack(alignment: .leading, spacing: 6) {
      Text("当前使用：\(tv.sourceName.isEmpty ? "内置源" : tv.sourceName)")
        .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
        .foregroundStyle(theme.secondaryText)
      Text("导入一个 tvbox / cattv 配置地址，App 会自动解析其中的采集站与直播源。")
        .font(.system(size: DesignToken.Typography.footnote))
        .foregroundStyle(theme.tertiaryText)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 12)
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - 已保存源

  private var savedGroup: some View {
    let sources = tv.savedSources()
    let liveURLs = tv.savedLiveURLs()
    return group(title: "我添加的 (\(sources.count + liveURLs.count))") {
      if sources.isEmpty && liveURLs.isEmpty {
        emptyHint("还没有添加订阅源，可从下方内置源一键导入，或手动添加地址（支持 m3u 直播源）。")
      } else {
        // 采集配置源
        ForEach(sources, id: \.id) { source in
          sourceRow(source: source, removable: true)
        }
        // m3u / txt 直播源
        ForEach(liveURLs, id: \.self) { url in
          liveSourceRow(url: url)
        }
      }
    }
  }

  private func liveSourceRow(url: String) -> some View {
    HStack(spacing: 12) {
      Image(systemName: "tv.and.hifispeaker.fill")
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(theme.accent)
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 3) {
        Text("直播源")
          .font(.system(size: DesignToken.Typography.body, weight: .medium))
          .foregroundStyle(theme.primaryText)
        Text(url)
          .font(.system(size: DesignToken.Typography.caption))
          .foregroundStyle(theme.tertiaryText)
          .lineLimit(1)
      }
      Spacer(minLength: 8)
      Button {
        tv.removeLiveURL(url)
      } label: {
        Image(systemName: "trash")
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(.red)
          .frame(width: 44, height: DesignToken.Layout.minTouchTarget)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
    }
    .frame(minHeight: DesignToken.Layout.minTouchTarget)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.vertical, 6)
  }

  // MARK: - 内置推荐源

  private var builtInGroup: some View {
    group(title: "内置推荐") {
      ForEach(BuiltInSource.sources, id: \.id) { source in
        sourceRow(source: source, removable: false)
      }
    }
  }

  private func sourceRow(source: TVSource, removable: Bool) -> some View {
    HStack(spacing: 12) {
      Image(systemName: "antenna.radiowaves.left.and.right")
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(theme.accent)
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 3) {
        Text(source.name)
          .font(.system(size: DesignToken.Typography.body, weight: .medium))
          .foregroundStyle(theme.primaryText)
        Text(source.input)
          .font(.system(size: DesignToken.Typography.caption))
          .foregroundStyle(theme.tertiaryText)
          .lineLimit(1)
      }
      Spacer(minLength: 8)
      Button {
        tv.applySource(source)
      } label: {
        Text("使用")
          .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
          .foregroundStyle(theme.accent)
          .frame(minWidth: 44, minHeight: DesignToken.Layout.minTouchTarget)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      if removable {
        Button {
          tv.removeSource(input: source.input)
        } label: {
          Image(systemName: "trash")
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(.red)
            .frame(width: 44, height: DesignToken.Layout.minTouchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
    }
    .frame(minHeight: DesignToken.Layout.minTouchTarget)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.vertical, 6)
  }

  // MARK: - 手动添加

  private var addGroup: some View {
    group(title: "手动添加") {
      VStack(alignment: .leading, spacing: 10) {
        TextField("名称（可选）", text: $nameText)
          .textFieldStyle(.roundedBorder)
        TextField("https://.../config.json", text: $inputText)
          .textFieldStyle(.roundedBorder)
          .autocapitalization(.none)
          .disableAutocorrection(true)
          .keyboardType(.URL)

        HStack(spacing: 12) {
          Button {
            testAndAdd()
          } label: {
            HStack(spacing: 6) {
              if testing { ProgressView().tint(.white) }
              Text(testing ? "检测中…" : "检测并添加")
            }
            .font(.system(size: DesignToken.Typography.body, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: DesignToken.Layout.minTouchTarget)
            .background(theme.accent)
            .cornerRadius(DesignToken.Radius.standard)
          }
          .buttonStyle(.plain)
          .disabled(testing || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }

        if !testMessage.isEmpty {
          HStack(spacing: 6) {
            Image(systemName: testOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
              .foregroundStyle(testOK ? .green : .orange)
            Text(testMessage)
              .font(.system(size: DesignToken.Typography.footnote))
              .foregroundStyle(theme.secondaryText)
          }
        }
      }
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.vertical, 8)
    }
  }

  private func testAndAdd() {
    let url = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !url.isEmpty else { return }
    testing = true
    testMessage = ""
    tv.testSource(input: url) { ok, message in
      DispatchQueue.main.async {
        testing = false
        testOK = ok
        testMessage = message
        if ok {
          tv.addSource(name: nameText, input: url)
          tv.applySource(TVSource(name: nameText.isEmpty ? "订阅源" : nameText, input: url))
          inputText = ""
          nameText = ""
        }
      }
    }
  }

  // MARK: - 通用组件

  private func group(title: String, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title)
        .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
        .foregroundStyle(theme.tertiaryText)
        .textCase(.uppercase)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignToken.Layout.contentInset)
        .padding(.bottom, 6)
      content()
      Divider()
        .padding(.leading, DesignToken.Layout.contentInset)
        .padding(.top, 8)
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  private func emptyHint(_ text: String) -> some View {
    Text(text)
      .font(.system(size: DesignToken.Typography.footnote))
      .foregroundStyle(theme.tertiaryText)
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.vertical, 10)
  }
}
