import SwiftUI

/// 宿主壳：三页 TabView（首页 / 我的 / 搜索）+ 悬浮玻璃 Dock + 占位 mini player。
/// 形态切换（Kumone 图1→图2）：
/// - 展开态：宽 mini player + 三项 Dock（首页/我的/搜索）
/// - 紧凑态（首页滚动后）：首页图标 + 紧凑播放条 + 搜索图标，其余 tab 收起
/// 玻璃只在悬浮功能层，内容层实色（HIG `liquid-glass.md › The two layers`）。
struct ContentView: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var chrome: AppChrome
  @State private var selection = 0

  private let titles = ["首页", "我的", "搜索"]
  private let symbols = ["house", "person", "magnifyingglass"]

  var body: some View {
    ZStack(alignment: .bottom) {
      TabView(selection: $selection) {
        HomeView().tag(0)
        ProfileView().tag(1)
        SearchView().tag(2)
      }
      .tabViewStyle(.page(indexDisplayMode: .never))

      // 二级页 push 后隐藏全部悬浮 chrome：二级页有自己的返回按钮，
      // mini player 是占位，浮在二级页只会遮挡底部按钮操作。
      if !chrome.chromeHidden {
        // 紧凑态只在首页（selection==0）且滚动触发时出现。
        if chrome.dockCompact && selection == 0 {
          CompactDock(
            onHome: { selection = 0 },
            onSearch: { selection = 2 }
          )
          .padding(.horizontal, DesignToken.Layout.dockMargin)
          .padding(.bottom, 8)
          .transition(.move(edge: .bottom).combined(with: .opacity))
        } else {
          VStack(spacing: 8) {
            MiniPlayer()
            GlassDock(selection: $selection, titles: titles, symbols: symbols, isDark: theme.isDark)
              .frame(height: DesignToken.Layout.dockHeight)
          }
          .padding(.horizontal, DesignToken.Layout.dockMargin)
          .padding(.bottom, 8)
          .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
    }
    .background(theme.canvas.ignoresSafeArea())
    .onReceive(NotificationCenter.default.publisher(for: .xiaodouNavigate)) { note in
      guard let target = note.userInfo?["target"] as? String else { return }
      let map: [String: Int] = ["home": 0, "profile": 1, "search": 2, "work": 0, "tv": 0]
      if let index = map[target] {
        withAnimation(AppMotion.spring) { selection = index }
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .xiaodouAction)) { note in
      guard let action = note.userInfo?["action"] as? String else { return }
      if action == "clear" {
        let scope = note.userInfo?["scope"] as? String ?? "cache"
        if scope == "all" {
          Store.shared.clearAll()
          WatchHistory.shared.clear()
          TVRepository.shared.clearCache()
          TVRepository.shared.saveSources([])
          TVRepository.shared.saveLiveURLs([])
        } else {
          TVRepository.shared.clearCache()
        }
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .xiaodouTVAction)) { note in
      guard let action = note.userInfo?["action"] as? String else { return }
      let body = note.userInfo?["body"] as? String ?? "{}"
      Self.handleTVAction(action, body: body)
    }
    .onChange(of: selection) { _ in
      // 切 tab 的形态变化用 spring 过渡，避免生硬跳变。
      withAnimation(AppMotion.spring) {
        // 离开首页时恢复展开态，避免紧凑态残留到其他 tab。
        if selection != 0 && chrome.dockCompact {
          chrome.dockCompact = false
        }
        // 切 tab 时清掉二级页计数，防止 pop 动画期间 chrome 状态残留。
        chrome.resetDetail()
      }
    }
  }

  // MARK: - 小豆 TV 动作分发（协议对齐 V2 control_server）

  /// 把小豆下发的 TV 指令落到 TVRepository。纯数据动作在这里做；
  /// 需要 UI 跳转（search/find/play/detail/navigate）的通过通知转给对应页面。
  private static func handleTVAction(_ action: String, body: String) {
    let tv = TVRepository.shared
    switch action {
    case "refresh":
      tv.reload()
    case "source/add":
      if let name = jsonString(body, "name"), let input = jsonString(body, "input") {
        tv.addSource(name: name, input: input)
      }
    case "source/add-many":
      if let arr = jsonArray(body, "sources") {
        for item in arr {
          let name = (item["name"] as? String) ?? ""
          let input = (item["input"] as? String) ?? ""
          if !input.isEmpty { tv.addSource(name: name, input: input) }
        }
      }
    case "source/delete":
      if let input = jsonString(body, "input") { tv.removeSource(input: input) }
    case "source/delete-many":
      if let arr = jsonStringArray(body, "inputs") {
        for input in arr { tv.removeSource(input: input) }
      }
    case "source/clear":
      tv.saveSources([])
      tv.saveLiveURLs([])
      tv.clearCache()
      tv.reload()
    case "history/clear":
      WatchHistory.shared.clear()
    case "search", "find", "detail", "episode", "play", "navigate", "ui",
         "favorite", "live/search":
      // 需要页面上下文的动作：转发给独立通知，避免与本方法监听的 .xiaodouTVAction 递归。
      NotificationCenter.default.post(
        name: .xiaodouTVUIAction, object: nil,
        userInfo: ["action": action, "body": body]
      )
    default:
      break
    }
  }

  private static func jsonString(_ json: String, _ key: String) -> String? {
    guard let data = json.data(using: .utf8),
          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let value = obj[key] else { return nil }
    return value as? String ?? (value as? NSNumber)?.stringValue
  }

  private static func jsonArray(_ json: String, _ key: String) -> [[String: Any]]? {
    guard let data = json.data(using: .utf8),
          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
    return obj[key] as? [[String: Any]]
  }

  private static func jsonStringArray(_ json: String, _ key: String) -> [String]? {
    guard let data = json.data(using: .utf8),
          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
    return obj[key] as? [String]
  }
}
