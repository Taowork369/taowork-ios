import SwiftUI
import UIKit

/// 订阅管理。功能对齐 V2 `SubscriptionPage`：
/// 导入配置地址 → 自动提取标准采集站 + m3u 直播源 → 保存 → 点播/直播页即可用。
/// 支持：多源同时添加并一起加载、单删/多选批量删除、多行粘贴批量导入。
/// 产品原则（V2）：App 不内置任何资源，请自行导入你有权限访问的配置。
///
/// UI 采用 Kumone / MarcoMovie 的原生控件语言：
/// 分组标题 + 实色内容卡 + 单个系统强调色主按钮 + 等宽地址文本 + 状态徽标。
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

  /// 逐行解析，导入前就能看到条数与类型，避免"点了没反应"。
  private var stagedURLs: [String] {
    urlText
      .components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { $0.hasPrefix("http://") || $0.hasPrefix("https://") }
  }

  private var stagedLiveCount: Int {
    stagedURLs.filter {
      let s = $0.lowercased()
      return s.contains(".m3u") || s.contains("m3u8")
    }.count
  }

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
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .firstTextBaseline) {
        Text("添加订阅")
          .font(AppFont.section())
          .foregroundStyle(theme.primaryText)
        Spacer(minLength: 8)
        if !stagedURLs.isEmpty {
          Text("\(stagedURLs.count) 个地址")
            .font(AppFont.micro())
            .foregroundStyle(theme.secondaryText)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(theme.secondaryFill))
        }
      }

      // 大输入框：占位文字用 overlay，iOS 15 的 TextEditor 没有原生 placeholder。
      ZStack(alignment: .topLeading) {
        TextEditor(text: $urlText)
          .font(.system(size: 15, design: .monospaced))
          .foregroundStyle(theme.primaryText)
          // scrollContentBackground 是 iOS 16+；iOS 15 用 appearance 全局去掉 TextView 背景。
          .modifier(PlainTextEditorBackground())
          .frame(minHeight: 104, alignment: .topLeading)
          .padding(.horizontal, 10)
          .padding(.vertical, 8)
          .background(theme.panel)
          .cornerRadius(DesignToken.Radius.large)
          .overlay(
            RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous)
              .stroke(theme.hairline, lineWidth: 0.5)
          )
        if urlText.isEmpty {
          Text("每行一个地址\nhttps://.../config.json\nhttps://.../live.m3u")
            .font(.system(size: 15))
            .foregroundStyle(theme.tertiaryText)
            .padding(.horizontal, 14)
            .padding(.vertical, 15)
            .allowsHitTesting(false)
        }
      }

      // 工具行：粘贴 / 识别结果 / 清空
      HStack(spacing: 10) {
        Button {
          urlText = UIPasteboard.general.string ?? ""
        } label: {
          Label("粘贴剪贴板", systemImage: "doc.on.clipboard")
            .font(AppFont.callout(.semibold))
            .foregroundStyle(theme.accent)
            .frame(minHeight: 36)
            .padding(.horizontal, 12)
            .background(theme.secondaryFill)
            .cornerRadius(DesignToken.Radius.standard)
        }
        .buttonStyle(.plain)

        if !stagedURLs.isEmpty {
          Text("识别：点播 \(max(0, stagedURLs.count - stagedLiveCount)) · 直播 \(stagedLiveCount)")
            .font(AppFont.micro())
            .foregroundStyle(theme.secondaryText)
            .lineLimit(1)
        }

        Spacer(minLength: 4)

        if !urlText.isEmpty {
          Button("清空") { urlText = "" }
            .font(AppFont.callout())
            .foregroundStyle(theme.tertiaryText)
        }
      }

      Text("支持标准采集站 JSON/XML 与直播 M3U/TXT；脚本爬虫源会跳过。App 不内置任何资源，请自行导入你有权限访问的配置。")
        .font(AppFont.micro())
        .foregroundStyle(theme.tertiaryText)
        .fixedSize(horizontal: false, vertical: true)

      Button { importSubscriptions() } label: {
        HStack(spacing: 8) {
          if importing { ProgressView().tint(.white) }
          Image(systemName: "square.and.arrow.down")
            .font(.system(size: 16, weight: .semibold))
          Text(importing ? "导入中…" : "导入并加载")
            .font(AppFont.body(.semibold))
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: DesignToken.Layout.minTouchTarget)
        .background(theme.accent)
        .cornerRadius(DesignToken.Radius.large)
      }
      .buttonStyle(.plain)
      .disabled(importing || stagedURLs.isEmpty)
      .opacity(stagedURLs.isEmpty ? 0.45 : 1)
      .animation(.easeInOut(duration: DesignToken.Motion.quick), value: stagedURLs.isEmpty)

      if !message.isEmpty {
        HStack(alignment: .top, spacing: 8) {
          Image(systemName: importOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(importOK ? .green : .orange)
          Text(message)
            .font(AppFont.callout())
            .foregroundStyle(theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
        }
        .appearIn()
      }
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 12)
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  /// 批量导入：逐行解析地址，并行测活后一次性保存，最后统一加载全部源。
  private func importSubscriptions() {
    let urls = stagedURLs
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
      // 逐个保存（addSource 内部去重）；即使测活失败也保留地址，方便用户后续重试。
      for url in urls {
        tv.addSource(name: Self.displayName(for: url), input: url)
      }
      importing = false
      importOK = added > 0
      message = "成功 \(added) 个\(failed > 0 ? " · 待验证 \(failed) 个" : "") · 当前共 \(totalCount) 个源"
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
        HStack(spacing: 14) {
          statusTile(icon: "antenna.radiowaves.left.and.right",
                     value: "\(sources.count)", label: "点播源", tint: theme.accent)
          statusTile(icon: "tv.and.hifispeaker.fill",
                     value: "\(lives.count)", label: "直播源", tint: .orange)
          if !tv.sourceName.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
              Text("当前站点")
                .font(AppFont.micro())
                .foregroundStyle(theme.tertiaryText)
              Text(tv.sourceName)
                .font(AppFont.callout(.medium))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(2)
            }
          }
          Spacer(minLength: 4)
        }
        .padding(.horizontal, DesignToken.Layout.contentInset)
        .padding(.vertical, 6)
      }
    }
  }

  private func statusTile(icon: String, value: String, label: String, tint: Color) -> some View {
    VStack(spacing: 4) {
      Image(systemName: icon)
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(tint)
      Text(value)
        .font(AppFont.title(.bold))
        .foregroundStyle(theme.primaryText)
      Text(label)
        .font(AppFont.micro())
        .foregroundStyle(theme.tertiaryText)
    }
    .frame(minWidth: 64)
    .padding(.vertical, 8)
    .padding(.horizontal, 10)
    .background(theme.secondaryFill)
    .cornerRadius(DesignToken.Radius.large)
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
                .font(AppFont.body(.semibold))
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
            toggle($selectedSources, source.input)
          }
      }
      Image(systemName: "antenna.radiowaves.left.and.right")
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(theme.accent)
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 3) {
        Text(Self.displayName(for: source.input))
          .font(AppFont.body(.medium))
          .foregroundStyle(theme.primaryText)
        Text(source.input)
          .font(.system(size: DesignToken.Typography.caption, design: .monospaced))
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
      if editMode { toggle($selectedSources, source.input) }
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
        .foregroundStyle(.orange)
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 3) {
        Text(source.name.isEmpty ? "直播源" : source.name)
          .font(AppFont.body(.medium))
          .foregroundStyle(theme.primaryText)
        Text(source.url)
          .font(.system(size: DesignToken.Typography.caption, design: .monospaced))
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
      if editMode { toggle($selectedLive, source.url) }
    }
  }

  private func toggle(_ set: Binding<Set<String>>, _ key: String) {
    if set.wrappedValue.contains(key) { set.wrappedValue.remove(key) }
    else { set.wrappedValue.insert(key) }
  }

  // MARK: - 免责说明
  private var disclaimer: some View {
    Text("提示：标准采集站多为第三方公开接口，稳定性与合法性由源提供方负责，可能随时失效。")
      .font(AppFont.micro())
      .foregroundStyle(theme.tertiaryText)
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .fixedSize(horizontal: false, vertical: true)
  }

  // MARK: - 通用组件
  private func group(title: String, @ViewBuilder content: () -> some View) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(title)
        .font(AppFont.micro())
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
      .font(AppFont.callout())
      .foregroundStyle(theme.tertiaryText)
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.vertical, 10)
  }
}

/// iOS 15 没有 `.scrollContentBackground`，用 UITextView  appearance 抹掉默认底色。
private struct PlainTextEditorBackground: ViewModifier {
  func body(content: Content) -> some View {
    Group {
      if #available(iOS 16.0, *) {
        content.scrollContentBackground(.hidden)
      } else {
        content
      }
    }
    .onAppear { UITextView.appearance().backgroundColor = .clear }
  }
}
