import SwiftUI

/// 我的页：个人头部 + 功能入口分组列表。视觉语言与首页统一。
/// 外观切换：跟随系统 / 浅色 / 深色（默认跟随系统，符合用户要求）。
struct ProfileView: View {
  @EnvironmentObject var theme: AppTheme
  @ObservedObject private var server = XiaoDouServer.shared
  @State private var pipEnabled: Bool = Store.shared.bool("player.pip", default: true)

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
        .padding(.bottom, DesignToken.Layout.clearance(hasMiniPlayer: true))
      }
      .background(theme.canvas.ignoresSafeArea())
      .navigationBarHidden(true)
    }
    .navigationViewStyle(.stack)
  }

  // MARK: - 个人头部

  private var profileHeader: some View {
    HStack(spacing: 14) {
      ZStack {
        Circle()
          .fill(theme.secondaryFill)
        Image(systemName: "person.fill")
          .font(.system(size: 30, weight: .semibold))
          .foregroundStyle(theme.secondaryText)
      }
      .frame(width: 64, height: 64)

      VStack(alignment: .leading, spacing: 4) {
        Text("Tao")
          .font(.system(size: DesignToken.Typography.sectionTitle, weight: .semibold))
          .foregroundStyle(theme.primaryText)
        Text("点击登录 / 设置")
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.tertiaryText)
      }
      Spacer(minLength: 0)
    }
    .padding(.horizontal, DesignToken.Layout.contentInset)
    .padding(.top, 12)
    .padding(.bottom, 20)
  }

  // MARK: - 服务状态分组

  private var serviceGroup: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle("服务")
      HStack(spacing: 8) {
        Circle()
          .fill(server.running ? Color.green : Color.orange)
          .frame(width: 8, height: 8)
        Text(server.running ? "小豆控制已启动 · 端口 \(server.port)" : "小豆控制未启动")
          .font(.system(size: DesignToken.Typography.footnote))
          .foregroundStyle(theme.secondaryText)
      }
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.vertical, 12)
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - 订阅源 / 小豆

  private var sourceGroup: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle("内容与控制")
      navigationRow(symbol: "antenna.radiowaves.left.and.right", title: "订阅源管理") {
        SourceManageView()
      }
      row(symbol: "externaldrive.connected.to.line.below", title: "小豆连接设置") {
        // 占位：小豆配置页。
      }
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  // MARK: - 数据（外观 + 清理）

  private var dataGroup: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle("偏好与数据")
      appearanceRow
      pipRow
      row(symbol: "trash", title: "清除缓存") {
        // 占位：清缓存动作。
      }
      row(symbol: "trash.fill", title: "一键清空数据", destructive: true) {
        // 占位：清空数据动作（需二次确认，HIG alerts.md）。
      }
    }
    .padding(.bottom, DesignToken.Layout.sectionSpacing)
  }

  private var aboutGroup: some View {
    VStack(alignment: .leading, spacing: 0) {
      sectionTitle("关于")
      row(symbol: "info.circle", title: "关于 / 版本") {
        // 占位：关于页。
      }
    }
  }

  // MARK: - 外观三态行

  private var appearanceRow: some View {
    VStack(spacing: 0) {
      HStack(spacing: 12) {
        Image(systemName: theme.mode.symbol)
          .font(.system(size: 20, weight: .semibold))
          .foregroundStyle(theme.secondaryText)
          .frame(width: 26)
        Text("外观")
          .font(.system(size: DesignToken.Typography.body))
          .foregroundStyle(theme.primaryText)
        Spacer(minLength: 8)
        Picker("", selection: $theme.mode) {
          ForEach(AppearanceMode.allCases, id: \.rawValue) { mode in
            Text(mode.title).tag(mode)
          }
        }
        .pickerStyle(.segmented)
        .frame(width: 210)
      }
      .frame(minHeight: DesignToken.Layout.minTouchTarget)
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.vertical, 6)
      .onChange(of: theme.mode) { _ in
        // 立即应用当前选择：由 RootView 的 resolve 统一处理。
      }
      Divider().padding(.leading, DesignToken.Layout.contentInset + 38)
    }
  }

  /// 小窗播放（画中画）开关：控制播放器是否允许进入小窗。
  private var pipRow: some View {
    VStack(spacing: 0) {
      Toggle(isOn: $pipEnabled) {
        HStack(spacing: 12) {
          Image(systemName: "rectangle.on.rectangle")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(theme.secondaryText)
            .frame(width: 26)
          Text("小窗播放")
            .font(.system(size: DesignToken.Typography.body))
            .foregroundStyle(theme.primaryText)
        }
      }
      .tint(theme.accent)
      .frame(minHeight: DesignToken.Layout.minTouchTarget)
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.vertical, 6)
      .onChange(of: pipEnabled) { value in
        Store.shared.setBool(value, "player.pip")
      }
      Divider().padding(.leading, DesignToken.Layout.contentInset + 38)
    }
  }

  // MARK: - 通用组件

  private func sectionTitle(_ title: String) -> some View {
    Text(title)
      .font(.system(size: DesignToken.Typography.footnote, weight: .semibold))
      .foregroundStyle(theme.tertiaryText)
      .textCase(.uppercase)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .padding(.bottom, 8)
  }

  private func row(symbol: String, title: String, destructive: Bool = false,
                   action: @escaping () -> Void) -> some View {
    Button(action: action) {
      HStack(spacing: 12) {
        Image(systemName: symbol)
          .font(.system(size: 20, weight: .semibold))
          .foregroundStyle(destructive ? Color.red : theme.secondaryText)
          .frame(width: 26)
        Text(title)
          .font(.system(size: DesignToken.Typography.body))
          .foregroundStyle(destructive ? Color.red : theme.primaryText)
        Spacer(minLength: 8)
        Image(systemName: "chevron.right")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(theme.tertiaryText)
      }
      .frame(minHeight: DesignToken.Layout.minTouchTarget)
      .padding(.horizontal, DesignToken.Layout.contentInset)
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
          .font(.system(size: 20, weight: .semibold))
          .foregroundStyle(theme.secondaryText)
          .frame(width: 26)
        Text(title)
          .font(.system(size: DesignToken.Typography.body))
          .foregroundStyle(theme.primaryText)
        Spacer(minLength: 8)
        Image(systemName: "chevron.right")
          .font(.system(size: 13, weight: .semibold))
          .foregroundStyle(theme.tertiaryText)
      }
      .frame(minHeight: DesignToken.Layout.minTouchTarget)
      .padding(.horizontal, DesignToken.Layout.contentInset)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
  }
}
