import SwiftUI
import UIKit

/// 订阅管理，对齐 MarcoMovie「切换片源」界面语言：
/// 顶部搜索 + 全部/我的收藏分段 + 源卡片网格（名称/类型标签/星标/状态徽标）+ 批量删除。
/// 导入逻辑对齐 V2 SubscriptionPage：配置地址 → 提取采集站 + m3u 直播源 → 保存并加载。
/// 产品原则：App 不内置任何资源，请自行导入你有权限访问的配置。
struct SourceManageView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var tv = TVRepository.shared

  @State private var urlText: String = ""
  @State private var importing: Bool = false
  @State private var probeDone: Int = 0
  @State private var probeTotal: Int = 0
  @State private var message: String = ""
  @State private var importOK: Bool = false
  @State private var editMode = false
  @State private var selectedSources: Set<String> = []
  @State private var selectedLive: Set<String> = []
  @State private var searchText = ""
  @State private var filterFavorites = false
  @State private var favorites: Set<String> = []
  /// 批量删除确认：先弹 alert 告知将删除 N 个源，确认后才真正执行。
  @State private var showDeleteConfirm = false
  /// 源有效性检查：只在用户主动点「检测」时发起，不随页面出现自动探测。
  @State private var sourceHealth: [String: Bool] = [:]
  @State private var healthTesting = false

  private let favoritesKey = "tv.favorite.sources"

  private var totalCount: Int { tv.savedSources().count + tv.savedLiveSources().count }

  /// 逐行解析，导入前就能看到条数与类型。
  private var stagedURLs: [String] {
    urlText.components(separatedBy: .newlines)
      .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
      .filter { $0.hasPrefix("http://") || $0.hasPrefix("https://") }
  }

  private var stagedLiveCount: Int {
    stagedURLs.filter { let s = $0.lowercased(); return s.contains(".m3u") || s.contains("m3u8") }.count
  }

  // 统一卡片数据源
  private struct SourceCard: Identifiable {
    let id: String
    let name: String
    let url: String
    let live: Bool
    var favorite: Bool
    var selected: Bool
    var active: Bool
  }

  private var cards: [SourceCard] {
    // 关键修复：savedSources()/savedLiveSources() 是普通方法（直读 UserDefaults），
    // 本身不构成 SwiftUI 观察依赖。删除后 TVRepository 只改 sourceRevision，
    // 若这里不读它，body 不会重算 → 已删源仍留在界面上，表现为"删除失败"。
    // revision 仅用于触发依赖追踪，不参与业务逻辑。
    let revision = tv.sourceRevision
    let q = searchText.trimmingCharacters(in: .whitespaces).lowercased()
    var out: [SourceCard] = []
    _ = revision
    for s in tv.savedSources() {
      let name = s.name.isEmpty ? Self.displayName(for: s.input) : s.name
      out.append(SourceCard(id: s.input, name: name, url: s.input, live: false,
                            favorite: favorites.contains(s.input), selected: selectedSources.contains(s.input),
                            active: tv.activeSourceInput == s.input))
    }
    for l in tv.savedLiveSources() {
      let name = l.name.isEmpty ? Self.displayName(for: l.url) : l.name
      out.append(SourceCard(id: l.url, name: name, url: l.url, live: true,
                            favorite: favorites.contains(l.url), selected: selectedLive.contains(l.url),
                            active: tv.activeLiveSourceURL == l.url))
    }
    return out.filter { card in
      if filterFavorites && !card.favorite { return false }
      if q.isEmpty { return true }
      return card.name.lowercased().contains(q) || card.url.lowercased().contains(q)
    }
  }

  var body: some View {
    ScrollView(.vertical, showsIndicators: false) {
      VStack(alignment: .leading, spacing: 0) {
        importCard
        sourceSection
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
    .onAppear { loadFavorites() }
    .alert("删除订阅源", isPresented: $showDeleteConfirm) {
      Button("取消", role: .cancel) { }
      Button("删除", role: .destructive) { performBatchDelete() }
    } message: {
      Text("将删除选中的 \(selectedSources.count + selectedLive.count) 个源，已缓存的影片也会一并清除。")
    }
  }

  /// 真正执行批量删除（仅在确认 alert 后调用）。
  private func performBatchDelete() {
    // 先固化待删集合，再清 UI 选中态：界面立刻响应，删除用的是快照不会被清空影响。
    let toDeleteVod = Array(selectedSources)
    let toDeleteLive = Array(selectedLive)
    let removed = selectedSources.union(selectedLive)
    favorites.subtract(removed); saveFavorites()
    selectedSources.removeAll(); selectedLive.removeAll()
    editMode = false; message = "已删除所选源"; importOK = true
    // 删除内部已收敛到防抖重载入口（300ms 合并），不再额外触发全量刷新。
    tv.removeSources(inputs: toDeleteVod)
    tv.removeLiveSources(urls: toDeleteLive)
  }

  // MARK: - 导入卡片（V2 主入口）
  private var importCard: some View {
    VStack(alignment: .leading, spacing: 14) {
      HStack(alignment: .firstTextBaseline) {
        Text("添加订阅").font(AppFont.section()).foregroundStyle(theme.primaryText)
        Spacer(minLength: 8)
        if !stagedURLs.isEmpty {
          Text("\(stagedURLs.count) 个地址").font(AppFont.micro()).foregroundStyle(theme.secondaryText)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(Capsule().fill(theme.secondaryFill))
        }
      }

      ZStack(alignment: .topLeading) {
        TextEditor(text: $urlText)
          .font(.system(size: 15, design: .monospaced))
          .foregroundStyle(theme.primaryText)
          .modifier(PlainTextEditorBackground())
          .frame(minHeight: 104, alignment: .topLeading)
          .padding(.horizontal, 10).padding(.vertical, 8)
          .background(theme.panel).cornerRadius(DesignToken.Radius.large)
          .overlay(RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous)
            .stroke(theme.hairline, lineWidth: 0.5))
        if urlText.isEmpty {
          Text("每行一个地址\nhttps://.../config.json\nhttps://.../live.m3u")
            .font(.system(size: 15)).foregroundStyle(theme.tertiaryText)
            .padding(.horizontal, 14).padding(.vertical, 15).allowsHitTesting(false)
        }
      }

      HStack(spacing: 10) {
        Button { urlText = UIPasteboard.general.string ?? "" } label: {
          Label("粘贴剪贴板", systemImage: "doc.on.clipboard")
            .font(AppFont.callout(.semibold))
        }
        .buttonStyle(.bordered)
        .tint(theme.accent)
        if !stagedURLs.isEmpty {
          Text("识别：点播 \(max(0, stagedURLs.count - stagedLiveCount)) · 直播 \(stagedLiveCount)")
            .font(AppFont.micro()).foregroundStyle(theme.secondaryText).lineLimit(1)
        }
        Spacer(minLength: 4)
        if !urlText.isEmpty {
          Button("清空") { urlText = "" }.font(AppFont.callout()).foregroundStyle(theme.tertiaryText)
        }
      }

      Text("支持标准采集站 JSON/XML 与直播 M3U/TXT；脚本爬虫源会跳过。App 不内置任何资源，请自行导入你有权限访问的配置。")
        .font(AppFont.micro()).foregroundStyle(theme.tertiaryText).fixedSize(horizontal: false, vertical: true)

      Button { importSubscriptions() } label: {
        HStack(spacing: 8) {
          if importing { ProgressView().tint(.white) }
          Image(systemName: "square.and.arrow.down").font(.system(size: 16, weight: .semibold))
          Text(importing ? "探测中 \(probeDone)/\(probeTotal)" : "导入并加载").font(AppFont.body(.semibold))
        }
        .frame(maxWidth: .infinity, minHeight: DesignToken.Layout.minTouchTarget)
      }
      .buttonStyle(.borderedProminent)
      .tint(theme.accent)
      .disabled(importing || stagedURLs.isEmpty)
      .opacity(stagedURLs.isEmpty ? 0.45 : 1)
      .animation(.easeInOut(duration: DesignToken.Motion.quick), value: stagedURLs.isEmpty)

      if !message.isEmpty {
        HStack(alignment: .top, spacing: 8) {
          Image(systemName: importOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
            .foregroundStyle(importOK ? .green : .orange)
          Text(message).font(AppFont.callout()).foregroundStyle(theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
        }.appearIn()
      }
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 12).padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  private func importSubscriptions() {
    let urls = stagedURLs
    guard !urls.isEmpty else { importOK = false; message = "地址需以 http(s) 开头，一行一个"; return }
    importing = true; message = ""
    probeDone = 0; probeTotal = urls.count
    let group = DispatchGroup(); let lock = NSLock()
    var added = 0; var failed = 0; var liveAdded = 0
    for url in urls {
      group.enter()
      // 对齐 V2：按内容探测类型后入库，动态 m3u（.php/.nzk）不会被误存成点播配置。
      tv.classifyAndAdd(name: Self.displayName(for: url), input: url) { ok, isLive, _ in
        lock.lock()
        if ok { added += 1; if isLive { liveAdded += 1 } } else { failed += 1 }
        lock.unlock()
        DispatchQueue.main.async { self.probeDone += 1 }
        group.leave()
      }
    }
    group.notify(queue: .main) {
      // 探测结束即放开界面；内容加载由 TV 页渐进完成，不在这里卡住按钮。
      importing = false; importOK = added > 0
      let liveNote = liveAdded > 0 ? " · 直播 \(liveAdded)" : ""
      message = "成功 \(added) 个\(liveNote)\(failed > 0 ? " · 失败 \(failed) 个" : "") · 当前共 \(totalCount) 个源"
      if added > 0 { urlText = ""; tv.requestReloadAll() }
    }
  }

  /// 主动检测已配置源：只做一次轻量探测，不做全量拉取，避免复现多源重载卡死。
  /// 关键：检测对象取「全部已保存源」，不能用 cards（会被搜索/收藏过滤，导致漏检）。
  /// 上限 20 个，结果写到 sourceHealth，失败源给出明确提示便于删除。
  private func testSources() {
    let vodURLs = tv.savedSources().map { $0.input }
    let liveURLs = tv.savedLiveSources().map { $0.url }
    let targets = Array((vodURLs + liveURLs).prefix(20))
    guard !targets.isEmpty else { return }
    healthTesting = true
    sourceHealth = [:]  // 清除上一次残留，避免过滤后显示旧源的过期结果
    let group = DispatchGroup()
    let lock = NSLock()
    var alive = 0
    for url in targets {
      group.enter()
      tv.testSource(input: url) { ok, _ in
        lock.lock(); if ok { alive += 1 }; lock.unlock()
        DispatchQueue.main.async { self.sourceHealth[url] = ok }
        group.leave()
      }
    }
    group.notify(queue: .main) {
      self.healthTesting = false
      self.importOK = alive > 0
      self.message = "检测 \(targets.count) 个源：可用 \(alive)，失效 \(targets.count - alive)"
    }
  }

  private static func displayName(for url: String) -> String {
    guard let u = URL(string: url) else { return url }
    let last = u.lastPathComponent
    if !last.isEmpty, last != "/" { return (last as NSString).deletingPathExtension }
    return u.host ?? url
  }

  // MARK: - 片源网格（MarcoMovie 切换片源风格）
  private var sourceSection: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .firstTextBaseline) {
        Text("切换片源").font(AppFont.section()).foregroundStyle(theme.primaryText)
        Spacer()
        if healthTesting {
          Text("检测中…").font(AppFont.micro()).foregroundStyle(theme.secondaryText)
        } else if totalCount > 0 {
          Button { testSources() } label: {
            Text("检测有效性").font(AppFont.callout(.semibold))
          }
          .buttonStyle(.bordered)
          .tint(theme.accent)
          .accessibilityLabel("检测源有效性")
        }
      }

      // mm 的 activeSite 语义：必须能看出「当前使用源」，并能一键切回全部合并。
      HStack(spacing: 8) {
        Image(systemName: tv.activeSourceInput.isEmpty && tv.activeLiveSourceURL.isEmpty
              ? "checkmark.circle.fill" : "circle")
          .font(.system(size: 16, weight: .semibold))
          .foregroundStyle(theme.accent)
        VStack(alignment: .leading, spacing: 2) {
          Text("全部源合并加载").font(AppFont.callout(.semibold)).foregroundStyle(theme.primaryText)
          Text("点播：\(tv.activeSourceDisplayName) · 直播：\(tv.activeLiveSourceDisplayName)")
            .font(AppFont.micro()).foregroundStyle(theme.tertiaryText).lineLimit(1)
        }
        Spacer(minLength: 4)
      }
      .padding(.horizontal, 12).padding(.vertical, 10)
      .background(theme.panel, in: RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous)
        .stroke(theme.hairline, lineWidth: 0.5))
      .contentShape(Rectangle())
      .onTapGesture { tv.useAllSources(); message = "已切换为全部源"; importOK = true }

      // 搜索框
      HStack(spacing: 8) {
        Image(systemName: "magnifyingglass").font(.system(size: 15)).foregroundStyle(theme.tertiaryText)
        TextField("搜索片源名称或地址", text: $searchText)
          .font(AppFont.callout()).foregroundStyle(theme.primaryText)
          .autocapitalization(.none).disableAutocorrection(true)
        if !searchText.isEmpty {
          Button { searchText = "" } label: {
            Image(systemName: "xmark.circle.fill").foregroundStyle(theme.tertiaryText)
          }.buttonStyle(.plain)
        }
      }
      .padding(.horizontal, 12).frame(height: 40)
      .background(theme.secondaryFill).cornerRadius(DesignToken.Radius.standard)

      // 全部 / 收藏
      Picker("", selection: $filterFavorites) {
        Text("全部 \(totalCount)").tag(false)
        Text("我的收藏 \(favorites.count)").tag(true)
      }
      .pickerStyle(.segmented)

      if cards.isEmpty {
        VStack(spacing: 8) {
          Image(systemName: filterFavorites ? "star" : "antenna.radiowaves.left.and.right")
            .font(.system(size: 30)).foregroundStyle(theme.tertiaryText)
          Text(filterFavorites ? "还没有收藏的片源" : "粘贴配置地址并导入后，点播与直播页即可使用")
            .font(AppFont.callout()).foregroundStyle(theme.tertiaryText)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 36)
      } else {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
          ForEach(cards) { card in sourceCard(card) }
        }
        // 双保险：源注册表版本变化时强制重建网格，杜绝删除后旧卡片残留。
        .id(tv.sourceRevision)
        if editMode {
          Button(role: .destructive) {
            showDeleteConfirm = true
          } label: {
            HStack {
              Image(systemName: "trash")
              Text("删除选中（\(selectedSources.count + selectedLive.count)）").font(AppFont.body(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: DesignToken.Layout.minTouchTarget)
          }
          .buttonStyle(.bordered)
          .tint(.red)
          .disabled(selectedSources.isEmpty && selectedLive.isEmpty)
        }
      }
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
  }

  private func sourceCard(_ card: SourceCard) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(alignment: .top, spacing: 6) {
        // 类型标签
        Text(card.live ? "直播" : "点播")
          .font(.system(size: 10, weight: .bold))
          .foregroundStyle(card.live ? .orange : theme.accent)
          .padding(.horizontal, 7).padding(.vertical, 3)
          .background((card.live ? Color.orange : theme.accent).opacity(0.14), in: Capsule())
        Spacer(minLength: 4)
        if editMode {
          Image(systemName: card.selected ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(card.selected ? theme.accent : theme.tertiaryText)
            .font(.system(size: 18))
        } else {
          Button { toggleFavorite(card) } label: {
            Image(systemName: card.favorite ? "star.fill" : "star")
              .font(.system(size: 16, weight: .semibold))
              .foregroundStyle(card.favorite ? .yellow : theme.tertiaryText)
          }.buttonStyle(.plain)
        }
      }
      Text(card.name)
        .font(AppFont.body(.semibold)).foregroundStyle(theme.primaryText)
        .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 40, alignment: .top)
      Text(card.url)
        .font(.system(size: 10, design: .monospaced)).foregroundStyle(theme.tertiaryText)
        .lineLimit(2)
      HStack(spacing: 6) {
        if card.active {
          Image(systemName: "checkmark.circle.fill")
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.accent)
          Text("使用中").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accent)
        } else {
          // 未检测时不假装可用（旧版绿点误导），检测后明确显示结果。
          if let healthy = sourceHealth[card.url] {
            Circle().fill(healthy ? Color.green : Color.orange).frame(width: 6, height: 6)
            Text(healthy ? "可用" : "失效")
              .font(.system(size: 10)).foregroundStyle(theme.secondaryText)
          } else {
            Circle().fill(theme.tertiaryText.opacity(0.5)).frame(width: 6, height: 6)
            Text("未检测").font(.system(size: 10)).foregroundStyle(theme.tertiaryText)
          }
          Spacer(minLength: 4)
          // 编辑模式禁用内层按钮的命中：否则点卡片会命中「使用」而非外层选中手势，
          // 造成"点了没选中 → 删不掉"。编辑态整卡只负责切换选中。
          Button { activate(card) } label: {
            Text("使用").font(.system(size: 11, weight: .semibold))
              .foregroundStyle(.white)
              .padding(.horizontal, 10).frame(height: 26)
              .background(theme.accent, in: Capsule())
          }
          .buttonStyle(.plain)
          .disabled(editMode)
          .allowsHitTesting(!editMode)
        }
      }
      .frame(height: 26)
    }
    .padding(12)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(theme.panel)
    .cornerRadius(DesignToken.Radius.large)
    .overlay(RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous)
      .stroke(card.selected ? theme.accent : theme.hairline, lineWidth: card.selected ? 1.5 : 0.5))
    .contentShape(Rectangle())
    .onTapGesture {
      if editMode {
        if card.live { toggle($selectedLive, card.id) } else { toggle($selectedSources, card.id) }
      }
    }
  }

  // MARK: - 收藏持久化
  private func loadFavorites() {
    favorites = Set(Store.shared.string(favoritesKey)?.split(separator: "|").map(String.init) ?? [])
  }
  private func saveFavorites() {
    Store.shared.setString(favorites.joined(separator: "|"), favoritesKey)
  }
  private func toggleFavorite(_ card: SourceCard) {
    if favorites.contains(card.id) { favorites.remove(card.id) } else { favorites.insert(card.id) }
    saveFavorites()
  }

  /// 与 mm `store.selectSite(site)` 一致：切换当前使用源后立即生效。
  private func activate(_ card: SourceCard) {
    if card.live {
      tv.setActiveLiveSource(card.url)
      message = "已使用直播源：\(card.name)"
    } else {
      tv.setActiveSource(card.url)
      message = "已使用片源：\(card.name)"
    }
    importOK = true
  }
  private func toggle(_ set: Binding<Set<String>>, _ key: String) {
    if set.wrappedValue.contains(key) { set.wrappedValue.remove(key) } else { set.wrappedValue.insert(key) }
  }

  private var disclaimer: some View {
    Text("提示：标准采集站多为第三方公开接口，稳定性与合法性由源提供方负责，可能随时失效。")
      .font(AppFont.micro()).foregroundStyle(theme.tertiaryText)
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.top, 12)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// iOS 15 没有 `.scrollContentBackground`，用 UITextView appearance 抹掉默认底色。
private struct PlainTextEditorBackground: ViewModifier {
  func body(content: Content) -> some View {
    Group {
      if #available(iOS 16.0, *) { content.scrollContentBackground(.hidden) } else { content }
    }
    .onAppear { UITextView.appearance().backgroundColor = .clear }
  }
}
