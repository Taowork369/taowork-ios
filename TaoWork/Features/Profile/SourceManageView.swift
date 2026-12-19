import SwiftUI

/// 订阅管理。功能对齐 V2 `SubscriptionPage`：
/// 导入配置地址 → 自动提取标准采集站 + m3u 直播源 → 保存 → 点播/直播页即可用。
/// 支持：多源同时添加并一起加载、单删/多选批量删除、多行粘贴批量导入。
/// 产品原则（V2）：App 不内置任何资源，请自行导入你有权限访问的配置。
struct SourceManageView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var tv = TVRepository.shared

  @State private var urlText: String = ""
  @State private var importing: Bool = false
  @State private var message: String = ""
  @State private var importOK: Bool = false
  @State private var editMode = false
  @State private var selectedSources: Set<String> = []
  @State private var selectedLive: Set<String> = []

  private var totalCount: Int { tv.savedSources().count + tv.savedLiveSources().count }

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        importCard
        currentSubscription
        savedSourcesGroup
        disclaimer
      }
      .padding(.bottom, 40)
    }
    .background(theme.canvas.ignoresSafeArea())
    .navigationTitle("订阅")
    .navigationBarTitleDisplayMode(.inline)
    .hidesFloatingChrome()
    .toolbar {
      ToolbarItem(placement: .navigationBarTrailing) {
        if totalCount > 0 {
          Button(editMode ? "完成" : "编辑") { editMode.toggle() }
        }
      }
    }
  }

  // MARK: - 导入卡片（V2 主入口）
  private var importCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("订阅地址")
        .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
        .foregroundStyle(theme.secondaryText)

      // 注意：TextField(axis:) 是 iOS 16+ API，部署目标 iOS 15，改用普通 TextField。
      TextField("https://.../config.json 或 .m3u（每行一个）", text: $urlText)
        .textFieldStyle(.roundedBorder)
        .autocapitalization(.none)
        .disableAutocorrection(true)
        .keyboardType(.URL)

      Text("一行一个地址，可同时导入多个。只提取标准采集站（HTTP/JSON/XML）与直播 M3U；脚本爬虫源会跳过。App 不内置任何资源，请自行导入你有权限访问的配置。")
        .font(.system(size: DesignToken.Typography.caption))
        .foregroundStyle(theme.tertiaryText)

      Button { importSubscriptions() } label: {
        HStack(spacing: 6) {
          if importing { ProgressView().tint(.white) }
          Text(importing ? "导入中…" : "导入订阅")
            .font(.system(size: DesignToken.Typography.body, weight: .semibold))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: DesignToken.Layout.minTouchTarget)
        .background(theme.accent)
        .cornerRadius(DesignToken.Radius.standard)
      }
      .buttonStyle(.plain)
      .disabled(importing || urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

      if !message.isEmpty {
        HStack(alignment: .top, spacing: 6) {
          Image(systemName: importOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(importOK ? .green : .orange)
          Text(message)
            .font(.system(size: DesignToken.Typography.footnote))
            .foregroundStyle(theme.secondaryText)
        }
      }
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 12)
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  /// 批量导入：逐行解析地址，并行测活后一次性保存，最后统一加载全部源。
  private func importSubscriptions() {
    let urls = urlText
      .components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { $0.hasPrefix("http") }
    guard !urls.isEmpty else {
      importOK = false
      message = "地址需以 http(s) 开头，一行一个"
      return
    }
    importing = true
    message = ""
    let group = DispatchGroup()
    let lock = NSLock()
    var added = 0
    var failed = 0
    for url in urls {
      group.enter()
      tv.testSource(input: url) { ok, _ in
        lock.lock()
        if ok { added += 1 } else { failed += 1 }
        lock.unlock()
        group.leave()
      }
    }
    group.notify(queue: .main) {
      // 逐个保存（addSource 内部去重）
      for url in urls {
        tv.addSource(name: Self.displayName(for: url), input: url)
      }
      importing = false
      importOK = added > 0
      message = "成功 \(added) 个\(failed > 0 ? " · 失败 \(failed) 个" : "") · 当前共 \(totalCount) 个源"
      if added > 0 {
        urlText = ""
        tv.reloadAll()  // 合并加载全部源
      }
    }
  }

  private static func displayName(for url: String) -> String {
    guard let u = URL(string: url) else { return url }
    let last = u.lastPathComponent
    if !last.isEmpty, last != "/" { return (last as NSString).deletingPathExtension }
    return u.host ?? url
  }

  // MARK: - 当前订阅状态
  private var currentSubscription: some View {
    group(title: "当前订阅") {
      let sources = tv.savedSources()
      let lives = tv.savedLiveSources()
      if sources.isEmpty && lives.isEmpty {
        emptyHint("粘贴配置地址并导入后，点播与直播页即可使用。")
      } else {
        VStack(alignment: .leading, spacing: 8) {
          if !tv.sourceName.isEmpty {
            Text(tv.sourceName)
              .font(.system(size: DesignToken.Typography.caption))
              .foregroundStyle(theme.secondaryText)
              .lineLimit(2)
          }
          Text("点播 \(sources.count) 个 · 直播 \(lives.count) 个")
            .font(.system(size: DesignToken.Typography.body))
            .foregroundStyle(theme.primaryText)
        }
        .padding(.horizontal, DesignToken.Layout.contentInset)
        .padding(.vertical, 8)
      }
    }
  }

  // MARK: - 已保存源（可删、可多选批量删除）
  private var savedSourcesGroup: some View {
    let sources = tv.savedSources()
    let lives = tv.savedLiveSources()
    return group(title: "已导入（\(totalCount)）") {
      if sources.isEmpty && lives.isEmpty {
        EmptyView()
      } else {
        ForEach(sources, id: \.id) { source in
          sourceRow(source: source)
        }
        ForEach(lives, id: \.url) { live in
          liveSourceRow(source: live)
        }
        if editMode {
          Button(role: .destructive) {
            tv.removeSources(inputs: Array(selectedSources))
            tv.removeLiveSources(urls: Array(selectedLive))
            selectedSources.removeAll()
            selectedLive.removeAll()
            editMode = false
            message = "已删除所选源"
            importOK = true
          } label: {
            HStack {
              Image(systemName: "trash")
              Text("删除选中（\(selectedSources.count + selectedLive.count)）")
                .font(.system(size: DesignToken.Typography.body, weight: .semibold))
            }
            .foregroundStyle(.red)
            .frame(maxWidth: .infinity, minHeight: DesignToken.Layout.minTouchTarget)
            .background(Color.red.opacity(0.1))
            .cornerRadius(DesignToken.Radius.standard)
          }
          .buttonStyle(.plain)
          .padding(.horizontal, DesignToken.Layout.contentInset)
          .padding(.top, 8)
          .disabled(selectedSources.isEmpty && selectedLive.isEmpty)
        }
      }
    }
  }

  private func sourceRow(source: TVSource) -> some View {
    HStack(spacing: 12) {
      if editMode {
        Image(systemName: selectedSources.contains(source.input) ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(selectedSources.contains(source.input) ? theme.accent : theme.tertiaryText)
          .onTapGesture {
            if selectedSources.contains(source.input) { selectedSources.remove(source.input) }
            else { selectedSources.insert(source.input) }
          }
      }
      Image(systemName: "antenna.radiowaves.left.and.right")
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(theme.accent)
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 3) {
        Text(Self.displayName(for: source.input))
          .font(.system(size: DesignToken.Typography.body, weight: .medium))
          .foregroundStyle(theme.primaryText)
        Text(source.input)
          .font(.system(size: DesignToken.Typography.caption))
          .foregroundStyle(theme.tertiaryText)
          .lineLimit(1)
      }
      Spacer(minLength: 8)
      if !editMode {
        Button { tv.removeSource(input: source.input) } label: {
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
    .contentShape(Rectangle())
    .onTapGesture {
      if editMode {
        if selectedSources.contains(source.input) { selectedSources.remove(source.input) }
        else { selectedSources.insert(source.input) }
      }
    }
  }

  private func liveSourceRow(source: LiveSource) -> some View {
    HStack(spacing: 12) {
      if editMode {
        Image(systemName: selectedLive.contains(source.url) ? "checkmark.circle.fill" : "circle")
          .foregroundStyle(selectedLive.contains(source.url) ? theme.accent : theme.tertiaryText)
      }
      Image(systemName: "tv.and.hifispeaker.fill")
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(theme.accent)
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 3) {
        Text(source.name.isEmpty ? "直播源" : source.name)
          .font(.system(size: DesignToken.Typography.body, weight: .medium))
          .foregroundStyle(theme.primaryText)
        Text(source.url)
          .font(.system(size: DesignToken.Typography.caption))
          .foregroundStyle(theme.tertiaryText)
          .lineLimit(1)
      }
      Spacer(minLength: 8)
      if !editMode {
        Button { tv.removeLiveURL(source.url) } label: {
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
    .contentShape(Rectangle())
    .onTapGesture {
      if editMode {
        if selectedLive.contains(source.url) { selectedLive.remove(source.url) }
        else { selectedLive.insert(source.url) }
      }
    }
  }

  // MARK: - 免责说明
  private var disclaimer: some View {
    Text("提示：标准采集站多为第三方公开接口，稳定性与合法性由源提供方负责，可能随时失效。")
      .font(.system(size: DesignToken.Typography.caption))
      .foregroundStyle(theme.tertiaryText)
      .padding(.horizontal, DesignToken.Layout.contentInset)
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
