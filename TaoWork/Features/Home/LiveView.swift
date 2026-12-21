import SwiftUI

/// 直播页：cattv lives 分组交互 —— 分组横向 tab + 频道网格 + 多线路切换 + 系统播放器。
/// 交互逻辑对齐 cattv：点频道 → 若多线路则弹出线路选择 → 选中后系统播放器全屏播放。
struct LiveView: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var router: XiaoDouRouter
  @ObservedObject private var tv = TVRepository.shared

  @State private var selectedGroup: String = ""
  @State private var playingChannel: LiveChannel?
  @State private var showLines = false
  @State private var playURL: PlayableURL?
  @State private var showPlayError = false
  @State private var playErrorText = ""

  private var groups: [LiveGroup] { tv.liveGroups }
  private var channels: [LiveChannel] {
    guard !selectedGroup.isEmpty else { return filteredChannels(groups.first?.channels ?? []) }
    return filteredChannels(groups.first { $0.name == selectedGroup }?.channels ?? [])
  }

  /// 小豆 live/search 关键词过滤当前分组频道（G5），忽略大小写。
  private func filteredChannels(_ source: [LiveChannel]) -> [LiveChannel] {
    let keyword = router.liveSearchKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !keyword.isEmpty else { return source }
    return source.filter { $0.name.localizedCaseInsensitiveContains(keyword) }
  }

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        Text("直播")
          .font(.system(size: DesignToken.Typography.largeTitle, weight: .bold))
          .foregroundStyle(theme.primaryText)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal, DesignToken.Layout.contentInset)
          .padding(.top, 8)
          .padding(.bottom, 14)

        if !router.liveSearchKeyword.isEmpty {
          searchBanner
        }
        if groups.isEmpty {
          // 已保存直播源但还没解析出频道：明确显示加载态与重试，避免误以为导入失败。
          if tv.activeLiveSources().isEmpty { emptyState } else { loadingLiveState }
        } else {
          groupTabs
          channelGrid
        }
      }
      .padding(.bottom, 32)
    }
    .background(theme.canvas.ignoresSafeArea())
    // 大标题已自定义渲染，导航标题留空避免重复（返回按钮仍在）。
    .navigationTitle("")
    .navigationBarTitleDisplayMode(.inline)
    .sheet(isPresented: $showLines) {
      if let channel = playingChannel {
        lineSheet(channel)
      }
    }
    .fullScreenCover(item: $playURL) { item in
      SystemPlayer(
        url: item.url,
        title: item.title.isEmpty ? item.url.lastPathComponent : item.title,
        onClose: { playURL = nil },
        autoLandscape: true,
        enablePiP: Store.shared.bool("player.pip", default: true)
      )
      .ignoresSafeArea()
    }
    .alert("无法播放", isPresented: $showPlayError) {
      Button("知道了", role: .cancel) {}
    } message: { Text(playErrorText) }
    .onAppear {
      // 进直播页即拉取已保存的 m3u/txt 直播源，解析出频道分组（对齐 V2 LivePage）。
      tv.loadLiveChannels { }
      // 小豆控制：直播页可打开首个频道 / 指定名称频道。
      DebugRegistry.shared.register("live.playFirst") {
        if let first = channels.first { open(first) }
      }
      DebugRegistry.shared.register("live.clearSearch") { router.liveSearchKeyword = "" }
    }
    .hidesFloatingChrome()
  }

  // MARK: - 直播搜索提示条（小豆 live/search）

  private var searchBanner: some View {
    HStack(spacing: 8) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(theme.accent)
      Text("搜索：\(router.liveSearchKeyword)")
        .font(.system(size: DesignToken.Typography.footnote, weight: .medium))
        .foregroundStyle(theme.primaryText)
        .lineLimit(1)
      Spacer(minLength: 0)
      Button {
        router.liveSearchKeyword = ""
      } label: {
        Image(systemName: "xmark.circle.fill")
          .font(.system(size: 15))
          .foregroundStyle(theme.tertiaryText)
      }
      .buttonStyle(.plain)
      .accessibilityLabel("清除直播搜索")
    }
    .padding(.horizontal, 12)
    .padding(.vertical, 9)
    .background(theme.accent.opacity(0.12))
    .cornerRadius(DesignToken.Radius.standard)
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.bottom, 12)
  }

  // MARK: - 分组横向 tab

  private var groupTabs: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      HStack(spacing: 8) {
        ForEach(groups, id: \.id) { group in
          Button {
            withAnimation(.easeInOut(duration: DesignToken.Motion.quick)) {
              selectedGroup = group.name
            }
          }           label: {
            let isActive = selectedGroup == group.name || (selectedGroup.isEmpty && group.name == groups.first?.name)
            Text(group.name)
              .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
              .foregroundStyle(isActive ? Color.white : theme.secondaryText)
              .padding(.horizontal, 14)
              .padding(.vertical, 8)
              .background(Capsule().fill(isActive ? theme.accent : theme.secondaryFill))
              .frame(height: 32)
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.horizontal, DesignToken.Layout.contentInset)
    }
    .padding(.bottom, 16)
  }

  // MARK: - 频道列表（统一面板 + 发丝线，不做碎片卡片墙）

  private var channelGrid: some View {
    VStack(spacing: 0) {
      ForEach(channels, id: \.id) { channel in
        Button { open(channel) } label: {
          HStack(spacing: 12) {
            Image(systemName: "tv")
              .font(.system(size: 17, weight: .semibold))
              .foregroundStyle(theme.accent)
              .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
              Text(channel.name)
                .font(AppFont.body(.medium))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
              if !channel.sourceName.isEmpty {
                Text("源：\(channel.sourceName)")
                  .font(AppFont.micro())
                  .foregroundStyle(theme.tertiaryText)
                  .lineLimit(1)
              }
            }
            Spacer(minLength: 8)
            if channel.urls.count > 1 {
              Text("\(channel.urls.count) 线路")
                .font(AppFont.micro())
                .foregroundStyle(theme.tertiaryText)
            }
            Image(systemName: "chevron.right")
              .font(.system(size: 12, weight: .semibold))
              .foregroundStyle(theme.tertiaryText)
          }
          .frame(minHeight: 56, alignment: .leading)
          .padding(.horizontal, 14)
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("live.channel.\(channel.name)")
        if channel.id != channels.last?.id {
          Divider().padding(.leading, 52)
        }
      }
    }
    .background(theme.panel, in: RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous)
        .stroke(theme.hairline, lineWidth: 0.5)
    )
    .padding(.horizontal, DesignToken.Layout.contentInset)
  }

  private func open(_ channel: LiveChannel) {
    playingChannel = channel
    if channel.urls.count == 1 {
      play(url: channel.urls[0], title: channel.name)
    } else {
      showLines = true
    }
  }

  /// 多线路选择 sheet（cattv 交互：一个频道多条 url）。
  private func lineSheet(_ channel: LiveChannel) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(channel.name)
        .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
        .foregroundStyle(theme.primaryText)
        .padding(.horizontal, DesignToken.Layout.contentInset)
        .padding(.top, 16)
        .padding(.bottom, 12)

      Text("选择线路")
        .font(.system(size: DesignToken.Typography.footnote))
        .foregroundStyle(theme.tertiaryText)
        .padding(.horizontal, DesignToken.Layout.contentInset)
        .padding(.bottom, 8)

      List {
        ForEach(0..<channel.urls.count, id: \.self) { idx in
          Button {
            showLines = false
            play(url: channel.urls[idx], title: channel.name)
          } label: {
            HStack {
              Text("线路 \(idx + 1)")
                .foregroundStyle(theme.primaryText)
              Spacer()
              Image(systemName: "play.circle.fill")
                .foregroundStyle(theme.accent)
            }
          }
        }
      }
      .listStyle(.plain)
    }
    .presentationDetentsIfAvailable()
    .background(theme.canvas)
  }

  /// 系统播放器全屏播放（用户已在线路 sheet 里选定线路）。
  private func play(url: String, title: String) {
    guard let u = URL(string: url) else { return }
    guard PlaybackSupport.supports(url) else {
      // 不支持的格式明确提示原因，不再静默 return（C6）。
      playErrorText = PlaybackSupport.reason(url)
      showPlayError = true
      return
    }
    playURL = PlayableURL(url: u, title: title)
  }

  private var loadingLiveState: some View {
    VStack(spacing: 14) {
      ProgressView()
        .progressViewStyle(.circular)
        .tint(theme.accent)
      Text("正在加载直播源…")
        .font(.system(size: DesignToken.Typography.footnote, weight: .medium))
        .foregroundStyle(theme.secondaryText)
      Button {
        tv.loadLiveChannels { }
      } label: {
        Text("重试")
          .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
          .foregroundStyle(theme.accent)
          .padding(.horizontal, 20)
          .padding(.vertical, 8)
          .background(Capsule().fill(theme.secondaryFill))
      }
      .buttonStyle(.plain)
      .accessibilityLabel("重试加载直播源")
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 80)
  }

  private var emptyState: some View {
    VStack(spacing: 12) {
      Image(systemName: "antenna.radiowaves.left.and.right")
        .font(.system(size: 32, weight: .regular))
        .foregroundStyle(theme.tertiaryText)
      Text("未加载到直播源。请导入订阅配置内嵌的直播，或在「我的 · 订阅源」添加手动 m3u/txt 直播源")
        .font(.system(size: DesignToken.Typography.footnote))
        .foregroundStyle(theme.secondaryText)
        .multilineTextAlignment(.center)
      Button {
        tv.requestReloadAll(immediate: true)
      } label: {
        Text("重新加载")
          .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
          .foregroundStyle(.white)
          .padding(.horizontal, 20)
          .padding(.vertical, 8)
          .background(Capsule().fill(theme.accent))
      }
      .buttonStyle(.plain)
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 80)
  }
}

/// 可播放 URL 包装，驱动 fullScreenCover(item:)。
struct PlayableURL: Identifiable {
  let id = UUID()
  let url: URL
  /// 展示标题：直播传频道名、点播传片名（C6）；默认回退文件名，保持旧调用兼容。
  var title: String = ""
}

/// presentationDetents 只在 iOS 16+ 提供，低版本降级为默认 sheet。
private struct DetentsCompat: ViewModifier {
  func body(content: Content) -> some View {
    content
  }
}
private extension View {
  func presentationDetentsIfAvailable() -> some View {
    modifier(DetentsCompat())
  }
}
