import SwiftUI

/// 我的页：个人头部 + 卡片化功能分组（原生 inset grouped 观感）。
/// 外观切换：跟随系统 / 浅色 / 深色（默认跟随系统，符合用户要求）。
/// 视觉语言与首页统一：SF Pro Rounded 标题、continuous 圆角、单强调色、极光只点缀。
struct ProfileView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var server = XiaoDouServer.shared
  @ObservedObject private var history = WatchHistory.shared
  @State private var pipEnabled: Bool = Store.shared.bool("player.pip", default: true)
  @State private var playerMode: PlayerMode = PlayerMode.current
  @State private var showClearConfirm = false
  @State private var showAbout = false
  @State private var toast: String = ""

  /// 版本号：短版本 + build（H2），从 Bundle 读取。
  private var versionText: String {
    let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "3.0.1"
    let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    return "Tao work \(short) (\(build))"
  }

  var body: some View {
    NavigationView {
      ScrollView(.vertical, showsIndicators: false) {
        VStack(alignment: .leading, spacing: 0) {
          profileHeader
          serviceGroup
          sourceGroup
          dataGroup
          aboutGroup
        }
        .padding(.bottom, DesignToken.Layout.clearance(hasMiniPlayer: false))
      }
      // 完全沉浸：内容从状态栏图标区背后开始，文字按 safeArea 内缩。
      .ignoresSafeArea(edges: .top)
      .background(theme.canvas.ignoresSafeArea())
      .navigationBarHidden(true)
      .alert("清空全部数据", isPresented: $showClearConfirm) {
        Button("取消", role: .cancel) {}
        Button("确认清空", role: .destructive) { clearAllData() }
      } message: {
        Text("将清除报数、工时、观看历史、订阅缓存与所有偏好设置，且不可恢复。")
      }
      .alert("关于", isPresented: $showAbout) {
        Button("知道了", role: .cancel) {}
      } message: { Text(versionText) }
      .overlay(alignment: .bottom) {
        if !toast.isEmpty {
          Text(toast)
            .font(AppFont.callout(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.black.opacity(0.82), in: Capsule())
            .padding(.bottom, DesignToken.Layout.clearance(hasMiniPlayer: false))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
      }
      .animation(AppMotion.calm, value: toast)
    }
    .navigationViewStyle(.stack)
  }

  /// 清除 TV 缓存（保留订阅源与偏好）。
  private func clearCacheAction() {
    TVRepository.shared.clearCache()
    showToast("缓存已清除")
  }

  /// 一键清空：统一走 AppDataReset（内存态 + 持久化一起清，防止数据复活）。
  private func clearAllData() {
    AppDataReset.clearAll()
    showToast("已清空全部数据")
  }

  private func showToast(_ text: String) {
    toast = text
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { toast = "" }
  }

  // MARK: - 个人头部（签名极光头像环）

  private var profileHeader: some View {
    HStack(spacing: 16) {
      ZStack {
        // 极光描边：品牌色只做点缀，不铺满。
        Circle()
          .stroke(
            LinearGradient(colors: theme.aurora, startPoint: .topLeading, endPoint: .bottomTrailing),
            lineWidth: 2.5
          )
        Circle()
          .fill(theme.secondaryFill)
          .padding(3)
        Image(systemName: "person.fill")
          .font(.system(size: 30, weight: .semibold))
          .foregroundStyle(theme.secondaryText)
      }
      .frame(width: 68, height: 68)

      VStack(alignment: .leading, spacing: 5) {
        Text("Tao")
          .font(AppFont.title(.bold))
          .foregroundStyle(theme.primaryText)
        Text("本地模式 · 数据保存在本机")
          .font(AppFont.callout())
          .foregroundStyle(theme.tertiaryText)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, ScreenMetrics.topSafeInset + 14)
    .padding(.bottom, 22)
  }

  // MARK: - 服务状态分组

  private var serviceGroup: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle("服务")
      HStack(spacing: 10) {
        ZStack {
          Circle().fill(server.running ? Color.green.opacity(0.18) : Color.orange.opacity(0.18))
          Circle()
            .fill(server.running ? Color.green : Color.orange)
            .frame(width: 8, height: 8)
            .breathing(scale: 1.35)
        }
        .frame(width: 20, height: 20)
        Text(server.running ? "小豆控制已启动 · 端口 \(server.port)" : "小豆控制未启动")
          .font(AppFont.callout())
          .foregroundStyle(theme.secondaryText)
      }
      .padding(.horizontal, 16)
      .padding(.vertical, 14)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(theme.panel)
      .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous))
      .padding(.horizontal, DesignToken.Layout.contentInset)
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - 订阅源 / 小豆

  private var sourceGroup: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle("内容与控制")
      groupedCard {
        navigationRow(symbol: "antenna.radiowaves.left.and.right", title: "订阅源管理") {
          SourceManageView()
        }
        navigationRow(symbol: "externaldrive.connected.to.line.below", title: "小豆连接设置") {
          XiaoDouSettingsView()
        }
      }
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - 数据（外观 + 清理）

  private var dataGroup: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle("偏好与数据")
      groupedCard {
        appearanceRow
        playerModeRow
        pipRow
        row(symbol: "trash", title: "清除缓存") {
          clearCacheAction()
        }
        row(symbol: "trash.fill", title: "一键清空数据", destructive: true) {
          showClearConfirm = true
        }
      }
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  private var aboutGroup: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle("关于")
      groupedCard {
        row(symbol: "info.circle", title: "关于 / 版本") {
          showAbout = true
        }
      }
    }
  }

  // MARK: - 外观三态行

  private var appearanceRow: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: theme.mode.symbol)
          .font(.system(size: 19, weight: .semibold))
          .foregroundStyle(theme.brandTint)
          .frame(width: 26)
        Text("外观")
          .font(AppFont.body())
          .foregroundStyle(theme.primaryText)
        Spacer(minLength: 8)
        Picker("", selection: $theme.mode) {
          ForEach(AppearanceMode.allCases, id: \.rawValue) { mode in
            Text(mode.title).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 220)
        .accessibilityIdentifier("profile.theme")
        .onAppear {
          DebugRegistry.shared.register("profile.theme") {
            theme.mode = theme.mode == .dark ? .light : .dark
          }
        }
      }
      .frame(minHeight: DesignToken.Layout.minTouchTarget)
      .padding(.horizontal, 14)
      .padding(.vertical, 6)
      Divider().padding(.leading, 52)
    }
  }

  /// 视频播放器切换：内置影院 HUD / 系统原生控件，同一时刻只有一套控制层。
  private var playerModeRow: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: "rectangle.on.rectangle")
          .font(.system(size: 19, weight: .semibold))
          .foregroundStyle(theme.brandTint)
          .frame(width: 26)
        Text("视频播放器")
          .font(AppFont.body())
          .foregroundStyle(theme.primaryText)
        Spacer(minLength: 8)
        Picker("", selection: $playerMode) {
          ForEach(PlayerMode.allCases) { mode in
            Text(mode.title).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        .frame(width: 220)
        .onChange(of: playerMode) { value in
          PlayerMode.current = value
        }
      }
      .frame(minHeight: DesignToken.Layout.minTouchTarget)
      .padding(.horizontal, 14)
      .padding(.vertical, 6)
      Text(playerMode.note)
        .font(AppFont.micro())
        .foregroundStyle(theme.tertiaryText)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 52)
        .padding(.bottom, 8)
      Divider().padding(.leading, 52)
    }
  }

  /// 小窗播放（画中画）开关：控制播放器是否允许进入小窗。
  private var pipRow: some View {
    VStack(spacing: 0) {
      Toggle(isOn: $pipEnabled) {
        HStack(spacing: 12) {
          Image(systemName: "rectangle.on.rectangle")
            .font(.system(size: 19, weight: .semibold))
            .foregroundStyle(theme.brandTint)
            .frame(width: 26)
          Text("小窗播放")
            .font(AppFont.body())
            .foregroundStyle(theme.primaryText)
        }
      }
      .tint(theme.accent)
      .frame(minHeight: DesignToken.Layout.minTouchTarget)
      .padding(.horizontal, 14)
      .padding(.vertical, 6)
      .onChange(of: pipEnabled) { value in
        Store.shared.setBool(value, "player.pip")
      }
      Divider().padding(.leading, 52)
    }
  }

  // MARK: - 通用组件

  private func sectionTitle(_ title: String) -> some View {
    Text(title)
      .font(AppFont.micro(.semibold))
      .foregroundStyle(theme.tertiaryText)
      .textCase(.uppercase)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, DesignToken.Layout.contentInset + 2)
      .padding(.bottom, 8)
  }

  /// inset grouped 卡片容器：把一组行包进连续圆角面板。
  private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    VStack(spacing: 0) { content() }
      .background(theme.panel)
      .clipShape(RoundedRectangle(cornerRadius: DesignToken.Radius.large, style: .continuous))
      .padding(.horizontal, DesignToken.Layout.contentInset)
  }

  private func row(symbol: String, title: String, destructive: Bool = false,
                   action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: symbol)
          .font(.system(size: 19, weight: .semibold))
          .foregroundStyle(destructive ? Color.red : theme.brandTint)
          .frame(width: 26)
        Text(title)
          .font(AppFont.body())
          .foregroundStyle(destructive ? Color.red : theme.primaryText)
        Spacer(minLength: 8)
        Image(systemName: "chevron.right")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(theme.tertiaryText)
      }
      .frame(minHeight: DesignToken.Layout.minTouchTarget)
      .padding(.horizontal, 14)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }

  private func navigationRow<Destination: View>(
    symbol: String, title: String,
    destination: @escaping () -> Destination
  ) -> some View {
    NavigationLink(destination: destination()) {
      HStack(spacing: 12) {
        Image(systemName: symbol)
          .font(.system(size: 19, weight: .semibold))
          .foregroundStyle(theme.brandTint)
          .frame(width: 26)
        Text(title)
          .font(AppFont.body())
          .foregroundStyle(theme.primaryText)
        Spacer(minLength: 8)
        Image(systemName: "chevron.right")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(theme.tertiaryText)
      }
      .frame(minHeight: DesignToken.Layout.minTouchTarget)
      .padding(.horizontal, 14)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}
