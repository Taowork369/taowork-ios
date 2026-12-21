import SwiftUI

/// 宿主壳：三页 TabView（首页 / 我的 / 搜索）+ 悬浮玻璃 Dock。
/// mini player 已按要求移除；进入 TV 板块后由 mm Dock 接管，返回首页自动恢复。
/// - 展开态：三项 Dock（首页/我的/搜索）
/// - 紧凑态（首页滚动后）：同一玻璃容器收矮，图标与标签比例跟随
/// 玻璃只在悬浮功能层，内容层实色（HIG `liquid-glass.md › The two layers`）。
struct ContentView: View {
  @EnvironmentObject var theme: AppTheme
  @EnvironmentObject var chrome: AppChrome
  @EnvironmentObject var router: XiaoDouRouter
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

      // 唯一的悬浮 chrome：mini player 与 Dock 是同一个玻璃容器的连续形态。
      // 二级页进入时由 chromeVisibility 做平滑下移淡出，不再用 if 硬切。
      FloatingChromeBar(
        selection: $selection,
        titles: titles,
        symbols: symbols
      )
      .frame(height: FloatingChromeView.totalHeight)
      .padding(.horizontal, DesignToken.Layout.dockMargin)
      .padding(.bottom, 8)
    }
    .background(theme.canvas.ignoresSafeArea())
    .overlay(alignment: .top) {
      if !router.toast.isEmpty {
        Text(router.toast)
          .font(AppFont.callout(.semibold))
          .foregroundStyle(.white)
          .padding(.horizontal, 16).frame(height: 36)
          .background(Capsule().fill(Color.black.opacity(0.74)))
          .padding(.top, ScreenMetrics.topSafeInset + 6)
          .transition(.opacity)
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .xiaodouNavigate)) { note in
      guard let target = note.userInfo?["target"] as? String else { return }
      router.navigate(target)
      let map: [String: Int] = ["home": 0, "profile": 1, "search": 2, "work": 0, "tv": 0,
                               "mine": 1, "settings": 1, "cinema": 0, "video": 0,
                               "music": 0, "wallpaper": 0, "live": 0]
      if let index = map[target] {
        withAnimation(AppMotion.spring) { selection = index }
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .xiaodouAction)) { note in
      guard let action = note.userInfo?["action"] as? String else { return }
      if action == "clear" {
        let scope = note.userInfo?["scope"] as? String ?? "cache"
        if scope == "all" {
          AppDataReset.clearAll()
        } else {
          AppDataReset.clearCache()
        }
        router.notify(scope == "all" ? "已清空全部数据" : "已清除缓存")
      } else {
        router.handleApp(action: action, body: note.userInfo?["body"] as? String ?? "{}")
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .xiaodouTVAction)) { note in
      guard let action = note.userInfo?["action"] as? String else { return }
      let body = note.userInfo?["body"] as? String ?? "{}"
      Self.handleTVAction(action, body: body)
    }
    .onReceive(router.$targetTab) { index in
      guard let index else { return }
      withAnimation(AppMotion.spring) { selection = index }
      router.targetTab = nil
    }
    .onChange(of: selection) { newValue in
      // 镜像到 router 供调试桥读取当前 tab。
      router.currentTab = newValue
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
    .onAppear {
      router.currentTab = selection
      // 调试桥 hook：Dock 三 tab 切页。ContentView 常驻，注册一次不注销。
      DebugRegistry.shared.register("tab.0") { withAnimation(AppMotion.spring) { selection = 0 } }
      DebugRegistry.shared.register("tab.1") { withAnimation(AppMotion.spring) { selection = 1 } }
      DebugRegistry.shared.register("tab.2") { withAnimation(AppMotion.spring) { selection = 2 } }
    }
  }

  // MARK: - 小豆 TV 动作分发（协议对齐 V2 control_server）

  /// 把小豆下发的 TV 指令落到 TVRepository。纯数据动作在这里做；
  /// 需要 UI 跳转（search/find/play/detail/navigate）的通过通知转给对应页面。
  private static func handleTVAction(_ action: String, body: String) {
    let tv = TVRepository.shared
    switch action {
    case "refresh":
      tv.requestReloadAll(immediate: true)
    case "source/add":
      if let name = jsonString(body, "name"), let input = jsonString(body, "input") {
        // 按内容探测：动态 m3u（.php/.nzk）也要存成直播源，否则直播页读不到。
        tv.classifyAndAdd(name: name, input: input) { ok, _, message in
          DispatchQueue.main.async {
            if ok { tv.requestReloadAll() }
            XiaoDouRouter.shared.notify("\(ok ? "已添加" : "添加失败") · \(message)")
          }
        }
      }
    case "source/add-many":
      if let arr = jsonArray(body, "sources") {
        let list = arr.compactMap { item -> TVSource? in
          let name = (item["name"] as? String) ?? ""
          let input = (item["input"] as? String) ?? ""
          guard !input.isEmpty else { return nil }
          return TVSource(name: name, input: input)
        }
        let group = DispatchGroup()
        let lock = NSLock()
        var added = 0
        for source in list {
          group.enter()
          tv.classifyAndAdd(name: source.name, input: source.input) { ok, _, _ in
            lock.lock()
            if ok { added += 1 }
            lock.unlock()
            group.leave()
          }
        }
        group.notify(queue: .main) {
          if added > 0 { tv.requestReloadAll() }
        }
      }
    case "source/delete":
      if let input = jsonString(body, "input") { tv.removeSource(input: input) }
    case "source/delete-many":
      if let arr = jsonStringArray(body, "inputs"), !arr.isEmpty {
        tv.removeSources(inputs: arr)  // 批量删除内部只 reload 一次。
      }
    case "source/test":
      if let input = jsonString(body, "input") {
        tv.testSource(input: input) { ok, message in
          let text = "\(ok ? "可用" : "不可用") · \(message)"
          if Thread.isMainThread {
            XiaoDouRouter.shared.notify(text)
          } else {
            DispatchQueue.main.async { XiaoDouRouter.shared.notify(text) }
          }
        }
      }
    case "source/clear":
      // 走批量删除的内部清理：内存 items/sites 一起复位并回到引导态。
      tv.removeSources(inputs: tv.savedSources().map(\.input))
      tv.saveLiveURLs([])
    case "source/select":
      if let input = jsonString(body, "input") {
        tv.setActiveSource(input)
        XiaoDouRouter.shared.notify("已切换片源")
      }
    case "source/use-all":
      tv.useAllSources()
      XiaoDouRouter.shared.notify("已切换为全部源")
    case "history/clear":
      WatchHistory.shared.clear()
    case "search", "find", "detail", "episode", "play", "navigate", "ui",
         "favorite", "live/search":
      // 需要 UI 上下文的动作交给总路由：过去这里转发到一个无人监听的通知，
      // 导致接口返回成功但软件没有任何反应（小豆"控制不了"的根因）。
      XiaoDouRouter.shared.handleTV(action: action, body: body)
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
