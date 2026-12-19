import SwiftUI

/// 订阅管理。功能对齐 V2 `SubscriptionPage`：
/// 导入配置地址 → 自动提取标准采集站 + m3u 直播源 → 保存 → 点播/直播页即可用。
/// 产品原则（V2）：App 不内置任何资源，请自行导入你有权限访问的配置。
struct SourceManageView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var tv = TVRepository.shared

  @State private var urlText: String = ""
  @State private var importing: Bool = false
  @State private var message: String = ""
  @State private var importOK: Bool = false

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
  }

  // MARK: - 导入卡片（V2 主入口）

  private var importCard: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("订阅地址")
        .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
        .foregroundStyle(theme.secondaryText)

      TextField("https://.../config.json 或 .m3u", text: $urlText)
        .textFieldStyle(.roundedBorder)
        .autocapitalization(.none)
        .disableAutocorrection(true)
        .keyboardType(.URL)

      Text("只提取标准采集站（HTTP/JSON/XML）与直播 M3U；脚本爬虫源会跳过。App 不内置任何资源，请自行导入你有权限访问的配置。")
        .font(.system(size: DesignToken.Typography.caption))
        .foregroundStyle(theme.tertiaryText)

      Button {
        importSubscription()
      } label: {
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

  private func importSubscription() {
    let url = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
    guard url.hasPrefix("http") else {
      importOK = false
      message = "地址需以 http(s) 开头"
      return
    }
    importing = true
    message = ""
    tv.testSource(input: url) { ok, info in
      DispatchQueue.main.async {
        importing = false
        importOK = ok
        if ok {
          tv.addSource(name: url, input: url)
          tv.applySource(TVSource(name: url, input: url))
          message = "导入成功 · \(info)"
          urlText = ""
        } else {
          message = "导入失败：\(info)"
        }
      }
    }
  }

  // MARK: - 当前订阅状态（V2：名称 + 点播/直播数量）

  private var currentSubscription: some View {
    group(title: "当前订阅") {
      let sources = tv.savedSources()
      let liveURLs = tv.savedLiveURLs()
      if sources.isEmpty && liveURLs.isEmpty {
        emptyHint("粘贴配置地址并导入后，点播与直播页即可使用。")
      } else {
        VStack(alignment: .leading, spacing: 8) {
          if !tv.sourceName.isEmpty {
            Text(tv.sourceName)
              .font(.system(size: DesignToken.Typography.caption))
              .foregroundStyle(theme.secondaryText)
              .lineLimit(2)
          }
          Text("点播 \(sources.count) 个 · 直播 \(liveURLs.count) 个")
            .font(.system(size: DesignToken.Typography.body))
            .foregroundStyle(theme.primaryText)
        }
        .padding(.horizontal, DesignToken.Layout.contentInset)
        .padding(.vertical, 8)
      }
    }
  }

  // MARK: - 已保存源（可删、可切换）

  private var savedSourcesGroup: some View {
    let sources = tv.savedSources()
    let liveURLs = tv.savedLiveURLs()
    return group(title: "已导入") {
      if sources.isEmpty && liveURLs.isEmpty {
        EmptyView()
      } else {
        ForEach(sources, id: \.id) { source in
          sourceRow(source: source)
        }
        ForEach(liveURLs, id: \.self) { url in
          liveSourceRow(url: url)
        }
      }
    }
  }

  private func sourceRow(source: TVSource) -> some View {
    HStack(spacing: 12) {
      Image(systemName: "antenna.radiowaves.left.and.right")
        .font(.system(size: 18, weight: .semibold))
        .foregroundStyle(theme.accent)
        .frame(width: 24)
      VStack(alignment: .leading, spacing: 3) {
        Text("采集配置")
          .font(.system(size: DesignToken.Typography.body, weight: .medium))
          .foregroundStyle(theme.primaryText)
        Text(source.input)
          .font(.system(size: DesignToken.Typography.caption))
          .foregroundStyle(theme.tertiaryText)
          .lineLimit(1)
      }
      Spacer(minLength: 8)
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
    .frame(minHeight: DesignToken.Layout.minTouchTarget)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.vertical, 6)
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

  // MARK: - 免责说明（V2 原文）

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
