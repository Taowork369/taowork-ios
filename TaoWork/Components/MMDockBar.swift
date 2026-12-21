import SwiftUI

/// MarcoMovie 同款悬浮 Dock（TV 板块专用）。
///
/// 不是只抄样式：4 个分区（首页 / 直播 / 媒体库 / 设置）+ 独立搜索按钮，
/// 每个 tab 带长按快捷菜单（对齐 mm `MarcoDockMenuAction`），点击切换真实内容；
/// 选中态用滑动态胶囊，62pt 高度、24pt 填充图标、10pt 标签；
/// 与 TaoWork 自有 Dock 共用同一套 `AppTheme` token，日夜表现一致。
struct MMDockBar: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var chrome: AppChrome
  @EnvironmentObject var router: XiaoDouRouter
  @ObservedObject private var tv = TVRepository.shared
  /// 媒体库观看历史（H5）：列表项可点进详情。
  @ObservedObject private var history = WatchHistory.shared

  /// 回到 TV 首页顶部并重置筛选。
  var onHome: () -> Void
  /// 打开 TV 搜索。
  var onSearch: () -> Void
  /// 返回 TaoWork 首页（pop 掉 TV 板块）。
  var onExitTV: () -> Void

  @State private var tab = 0
  @State private var showLive = false
  @State private var showLibrary = false
  @State private var librarySegment = 0
  @State private var showSources = false
  @State private var toast = ""

  private let tabs: [(String, String)] = [
    ("首页", "house.fill"),
    ("直播", "tv.fill"),
    ("媒体库", "square.stack.fill"),
    ("片源", "server.rack"),
  ]

  var body: some View {
    VStack(spacing: 8) {
      if !toast.isEmpty {
        Text(toast)
          .font(AppFont.callout(.medium))
          .foregroundStyle(.white)
          .padding(.horizontal, 14).frame(height: 32)
          .background(Capsule().fill(Color.black.opacity(0.72)))
          .transition(.opacity)
      }

      // 与主首页 FloatingChromeBar 同款：玻璃胶囊 + 等分 sliding pill + 左右滑动切换。
      GeometryReader { geo in
        let inset: CGFloat = 6
        let rowW = geo.size.width - inset * 2
        let cell = rowW / CGFloat(tabs.count + 1)  // 4 tab + 1 搜索位，等分避免错位
        ZStack(alignment: .leading) {
          // 滑动选中胶囊：几何与主首页一致（cell 等分 + inset），不再用魔法数 62。
          Capsule()
            .fill(theme.isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.075))
            .frame(width: max(20, cell - 8), height: 52)
            .offset(x: inset + cell * CGFloat(tab) + 4)
            .animation(.spring(response: 0.32, dampingFraction: 0.86), value: tab)

          HStack(spacing: 0) {
            ForEach(tabs.indices, id: \.self) { index in tabButton(index) }
            searchButton
          }
        }
        .frame(width: rowW, height: 52)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        // 左右滑动切换分区（对齐主首页 FloatingChromeBar 的拖拽交互）。
        .gesture(
          DragGesture(minimumDistance: 24)
            .onEnded { value in
              let dx = value.translation.width
              guard abs(dx) > abs(value.translation.height), abs(dx) > 40 else { return }
              let target = dx < 0 ? min(tab + 1, tabs.count - 1) : max(tab - 1, 0)
              if target != tab { select(target) }
            }
        )
      }
      .frame(height: 62)
      .background(.ultraThinMaterial, in: Capsule())
      .overlay(
        Capsule().stroke(
          theme.isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.07),
          lineWidth: 0.5
        )
      )
      .padding(.horizontal, DesignToken.Layout.dockMargin)
      .padding(.bottom, 8)
    }
    .onReceive(router.$mmTabToken) { _ in
      // 小豆 `ui / mmTab` 可直接切换 mm Dock 分区。
      if router.mmTabToken > 0 { tab = router.mmTab; select(router.mmTab) }
    }
    .opacity(chrome.mmDockVisible ? 1 : 0)
    .animation(.easeInOut(duration: 0.22), value: chrome.mmDockVisible)
    .allowsHitTesting(chrome.mmDockVisible)
    // sheet 关闭后 tab 复位到 0：dock 的选中态必须与当前显示的内容一致（qoder 反馈）。
    .sheet(isPresented: $showLive, onDismiss: { tab = 0 }) {
      NavigationView {
        LiveView()
          .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
              Button("完成") { showLive = false }
            }
          }
      }
      .navigationViewStyle(.stack)
    }
    .sheet(isPresented: $showLibrary, onDismiss: { tab = 0 }) { librarySheet }
    .sheet(isPresented: $showSources, onDismiss: { tab = 0 }) {
      NavigationView {
        SourceManageView()
          .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
              Button("完成") { showSources = false }
            }
          }
      }
      .navigationViewStyle(.stack)
    }
  }

  // MARK: - Dock 单元（拆开写，避免 SwiftUI 闭包类型推断超时）

  private func tabButton(_ index: Int) -> some View {
    let selected = tab == index
    let tint: Color = selected ? theme.accent : theme.secondaryText
    return Button { select(index) } label: {
      VStack(spacing: 3) {
        Image(systemName: tabs[index].1)
          .font(.system(size: 23, weight: .semibold))
          .foregroundStyle(tint)
        Text(tabs[index].0)
          .font(AppFont.micro())
          .foregroundStyle(tint)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(tabs[index].0)
    .accessibilityAddTraits(selected ? [.isSelected] : AccessibilityTraits())
    .contextMenu { tabMenu(index) }
  }

  private var searchButton: some View {
    Button(action: onSearch) {
      Image(systemName: "magnifyingglass")
        .font(.system(size: 20, weight: .semibold))
        .foregroundStyle(theme.primaryText)
        .frame(width: 44, height: 44)
        .background(Circle().fill(theme.secondaryFill))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("搜索影片")
    .padding(.trailing, 9)
  }

  // MARK: - 交互

  private func select(_ index: Int) {
    tab = index
    switch index {
    case 0: onHome()
    case 1: showLive = true
    case 2: showLibrary = true
    case 3: showSources = true
    default: break
    }
  }

  @ViewBuilder
  private func tabMenu(_ index: Int) -> some View {
    switch index {
    case 0:
      Button { onHome() } label: { Label("回到顶部", systemImage: "arrow.up.to.line") }
      Button { tv.requestReloadAll(immediate: true); flash("正在刷新首页") } label: { Label("刷新首页", systemImage: "arrow.clockwise") }
      Button { showSources = true } label: { Label("切换片源", systemImage: "server.rack") }
    case 1:
      Button { tv.loadLiveChannels {}; flash("正在刷新直播源") } label: {
        Label("刷新直播源", systemImage: "arrow.clockwise")
      }
      Button { showSources = true } label: { Label("管理直播源", systemImage: "server.rack") }
    case 2:
      Button { librarySegment = 0; showLibrary = true } label: {
        Label("观看历史", systemImage: "clock")
      }
      Button { librarySegment = 1; showLibrary = true } label: {
        Label("我的收藏", systemImage: "heart")
      }
    default:
      Button { showSources = true } label: { Label("片源管理", systemImage: "server.rack") }
      Button { ImageCache.shared.clearCache(); flash("封面缓存已清空") } label: {
        Label("清空封面缓存", systemImage: "trash")
      }
      Button(role: .destructive) { onExitTV() } label: {
        Label("返回 TaoWork 首页", systemImage: "rectangle.portrait.to.caret.leading")
      }
    }
  }

  private func flash(_ text: String) {
    toast = text
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { toast = "" }
  }

  // MARK: - 媒体库（继续观看 + 收藏）

  private var librarySheet: some View {
    NavigationView {
      VStack(spacing: 12) {
        Picker("媒体库", selection: $librarySegment) {
          Text("观看历史").tag(0)
          Text("我的收藏").tag(1)
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)

        if librarySegment == 0 {
          if history.entries.isEmpty {
            emptyNote("还没有观看记录")
          } else {
            // H5：历史项可点进详情（用 entry 还原 VodItem）。
            List(history.entries, id: \.id) { entry in
              NavigationLink(destination: DetailView(item: entry.toVodItem())) {
                VStack(alignment: .leading, spacing: 3) {
                  Text(entry.name).font(AppFont.body(.semibold))
                  Text(entry.category).font(AppFont.micro()).foregroundStyle(theme.tertiaryText)
                }
              }
            }
          }
        } else {
          let ids = Set(Store.shared.string("tv.favorites")?.split(separator: ",").map(String.init) ?? [])
          let items = tv.items.filter { ids.contains($0.id) }
          if items.isEmpty {
            emptyNote("还没有收藏影片")
          } else {
            // H5：收藏项可点进详情。
            List(items, id: \.id) { item in
              NavigationLink(destination: DetailView(item: item)) {
                VStack(alignment: .leading, spacing: 3) {
                  Text(item.name).font(AppFont.body(.semibold))
                  Text(item.category).font(AppFont.micro()).foregroundStyle(theme.tertiaryText)
                }
              }
            }
          }
        }
      }
      .navigationTitle("媒体库")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .navigationBarTrailing) {
          Button("完成") { showLibrary = false }
        }
      }
    }
    .navigationViewStyle(.stack)
  }

  private func emptyNote(_ text: String) -> some View {
    VStack(spacing: 10) {
      Image(systemName: "square.stack")
        .font(.system(size: 34, weight: .light))
        .foregroundStyle(theme.tertiaryText)
      Text(text).font(AppFont.callout()).foregroundStyle(theme.secondaryText)
      Spacer()
    }
    .frame(maxWidth: .infinity)
    .padding(.top, 60)
  }
}
