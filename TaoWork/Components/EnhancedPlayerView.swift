import SwiftUI
import UIKit

/// 一个可切换的播放选项（线路或选集）。
struct PlayerChoice: Identifiable, Hashable {
  let id: String
  let name: String
  let url: URL
}

/// 借鉴 MarcoMovie 播放器的信息架构：系统原生播放器 + 克制的信息层。
/// 系统 AVPlayerViewController 自带音轨/字幕/画中画/隔空播放，这里只补：
/// 线路切换、选集、倍速、错误恢复、进度回写。HUD 5 秒自动隐藏，点击画面唤出。
struct EnhancedPlayerView: View {
  @EnvironmentObject var theme: AppTheme
  @StateObject private var controller = PlayerController()
  @State private var showHUD = true
  @State private var showEpisodes = false
  @State private var showLines = false
  @State private var lastTick = Date()
  /// 正在拖动进度条：拖动中不让定时回写覆盖滑杆位置。
  @State private var isSeeking = false
  @State private var seekValue: Double = 0

  let url: URL
  /// 播放身份（同一 URL 重试也要真换源）。
  let sourceID: String
  let title: String
  let lines: [PlayerChoice]
  let episodes: [PlayerChoice]
  let onSwitch: (PlayerChoice) -> Void
  let onClose: () -> Void
  let onProgress: (Double, Double) -> Void
  /// 失败/成功回调：写入失败记忆，供坏线路降权（可选，默认空）。
  var onFailure: (() -> Void)? = nil
  var onPlaying: (() -> Void)? = nil

  private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

  /// 真正的"下一集"：按选集列表顺序定位当前集，取其后的第一集（对齐 V2）。
  private var nextEpisode: PlayerChoice? {
    guard let idx = episodes.firstIndex(where: { $0.url == url }) else {
      return episodes.first(where: { $0.url != url })
    }
    guard idx + 1 < episodes.count else { return nil }
    return episodes[idx + 1]
  }

  var body: some View {
    ZStack {
      SystemPlayer(
        url: url,
        title: title,
        onClose: onClose,
        autoLandscape: true,
        enablePiP: Store.shared.bool("player.pip", default: true),
        controller: controller,
        onProgress: onProgress,
        onFailure: onFailure,
        onPlaying: onPlaying,
        // 本页唯一控制层：关掉 AVPlayerViewController 原生控件，避免两套 UI 重叠。
        showsNativeControls: false,
        sourceID: sourceID
      )
      .ignoresSafeArea()

      // 点击层常驻：HUD 隐藏时唤出，HUD 可见时由 Spacer 接住点击收起。
      // 绝不穿透到播放器原生手势（原生控件已关闭）。
      Color.clear
        .contentShape(Rectangle())
        .onTapGesture { revealHUD() }

      if showHUD {
        VStack(spacing: 0) {
          topBar
          Spacer(minLength: 0)
            .contentShape(Rectangle())
            .onTapGesture { hideHUD() }
          bottomBar
        }
        .transition(.opacity)
      }

      if let message = controller.errorMessage {
        errorOverlay(message)
          .transition(.scale(scale: 0.94).combined(with: .opacity))
      }
    }
    .onReceive(timer) { now in
      guard showHUD, now.timeIntervalSince(lastTick) > 5 else { return }
      withAnimation(.easeOut(duration: 0.25)) { showHUD = false }
    }
    .onAppear { revealHUD() }
    .sheet(isPresented: $showEpisodes) { choiceSheet(title: "选集", choices: episodes) }
    .sheet(isPresented: $showLines) { choiceSheet(title: "线路", choices: lines) }
  }

  private func revealHUD() {
    lastTick = Date()
    if !showHUD {
      withAnimation(.easeOut(duration: 0.2)) { showHUD = true }
    }
  }

  private func hideHUD() {
    withAnimation(.easeOut(duration: 0.2)) { showHUD = false }
  }

  /// 换集 / 关闭前补写进度，再由 DetailView 决定是否重开播放器。
  private func switchChoice(_ choice: PlayerChoice) {
    controller.flushProgress?()
    onSwitch(choice)
  }

  // MARK: - 顶部信息层

  private var topBar: some View {
    HStack(alignment: .top, spacing: 12) {
      Button {
        controller.flushProgress?()
        onClose()
      } label: {
        Image(systemName: "xmark")
          .font(.system(size: 17, weight: .bold))
          .foregroundStyle(.white)
          .frame(width: 44, height: 44)
          .background(Circle().fill(Color.black.opacity(0.34)))
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("关闭播放器")

      VStack(alignment: .leading, spacing: 3) {
        Text(title)
          .font(AppFont.body(.semibold))
          .foregroundStyle(.white)
          .lineLimit(1)
        if controller.duration > 0 {
          Text("\(timeString(controller.progress)) / \(timeString(controller.duration))")
            .font(AppFont.micro())
            .foregroundStyle(.white.opacity(0.72))
            .monospacedDigit()
        }
      }

      Spacer(minLength: 4)

      if episodes.count > 1 {
        hudButton(icon: "list.bullet", label: "选集") { showEpisodes = true }
      }
      if lines.count > 1 {
        hudButton(icon: "server.rack", label: "线路") { showLines = true }
      }
      playerModeMenu
      speedMenu
    }
    .padding(.horizontal, 12)
    .padding(.top, 12)
    .background(
      LinearGradient(colors: [Color.black.opacity(0.55), Color.black.opacity(0)],
                     startPoint: .top, endPoint: .bottom)
    )
  }

  private func hudButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: 2) {
        Image(systemName: icon)
          .font(.system(size: 17, weight: .semibold))
        Text(label)
          .font(AppFont.micro())
      }
      .foregroundStyle(.white)
      .frame(minWidth: 46, minHeight: 44)
      .background(Capsule().fill(Color.black.opacity(0.34)))
    }
    .buttonStyle(.plain)
  }

  /// 播放器切换：与 MarcoMovie 的播放器偏好一致，切换后立刻用新控制层重开同一地址。
  private var playerModeMenu: some View {
    Menu {
      ForEach(PlayerMode.allCases) { mode in
        Button {
          guard mode != PlayerMode.current else { return }
          PlayerMode.current = mode
          switchChoice(PlayerChoice(
            id: "player-mode-\(mode.rawValue)-\(url.absoluteString)",
            name: title, url: url
          ))
        } label: {
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              Text(mode.title)
              Text(mode.note).font(AppFont.micro()).foregroundStyle(.secondary)
            }
            if mode == PlayerMode.current { Spacer(); Image(systemName: "checkmark") }
          }
        }
      }
    } label: {
      Image(systemName: "rectangle.on.rectangle")
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(.white)
        .frame(minWidth: 40, minHeight: 44)
        .background(Capsule().fill(Color.black.opacity(0.34)))
    }
  }

  private var speedMenu: some View {
    Menu {
      ForEach([0.75, 1.0, 1.25, 1.5, 2.0], id: \.self) { value in
        Button {
          controller.applyRate(Float(value))
          revealHUD()
        } label: {
          HStack {
            Text(String(format: "%.2fx", value))
            if abs(controller.rate - Float(value)) < 0.01 {
              Image(systemName: "checkmark")
            }
          }
        }
      }
    } label: {
      Text(String(format: "%.2fx", controller.rate))
        .font(AppFont.callout(.semibold))
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .frame(minHeight: 44)
        .background(Capsule().fill(Color.black.opacity(0.34)))
    }
  }

  // MARK: - 底部操作层

  private var bottomBar: some View {
    VStack(spacing: 8) {
      if controller.duration > 0 {
        // 可拖动进度条：拖动时只更新本地 seekValue，松手才真正 seek（对齐 V2 的 seek 交互）。
        Slider(
          value: Binding(
            get: { isSeeking ? seekValue : min(max(controller.progress, 0), controller.duration) },
            set: { newValue in
              seekValue = newValue
              // 拖动过程中实时 seek 会卡顿，松手时在 onEditingChanged 里统一 seek。
              if !isSeeking { controller.seek(to: newValue) }
            }
          ),
          in: 0...controller.duration,
          onEditingChanged: { editing in
            isSeeking = editing
            if !editing {
              controller.seek(to: seekValue)
              revealHUD()
            }
          }
        )
        .tint(.white)
        .padding(.horizontal, 4)
      }
      HStack(spacing: 18) {
        Button { controller.togglePlay(); revealHUD() } label: {
          Image(systemName: controller.isPlaying ? "pause.circle.fill" : "play.circle.fill")
            .font(.system(size: 30, weight: .semibold))
            .foregroundStyle(.white)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(controller.isPlaying ? "暂停" : "播放")

        Text(controller.isPlaying ? "播放中" : "已暂停")
          .font(AppFont.callout(.medium))
          .foregroundStyle(.white.opacity(0.8))

        Spacer(minLength: 4)

        if let next = nextEpisode {
          Button { switchChoice(next) } label: {
            HStack(spacing: 5) {
              Text("下一集")
              Image(systemName: "forward.end.fill")
            }
            .font(AppFont.callout(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color.white.opacity(0.18)))
          }
          .buttonStyle(.plain)
        }
      }
    }
    .padding(.horizontal, 16)
    .padding(.bottom, 16)
    .background(
      LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.58)],
                     startPoint: .top, endPoint: .bottom)
    )
  }

  // MARK: - 错误恢复（MarcoMovie 的 retry / 换线路）

  private func errorOverlay(_ message: String) -> some View {
    VStack(spacing: 14) {
      Image(systemName: "wifi.exclamationmark")
        .font(.system(size: 36, weight: .regular))
        .foregroundStyle(.white)
      Text("播放失败")
        .font(AppFont.title(.bold))
        .foregroundStyle(.white)
      Text(message)
        .font(AppFont.callout())
        .foregroundStyle(.white.opacity(0.78))
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)

      HStack(spacing: 12) {
        Button {
          controller.clearError()
          switchChoice(PlayerChoice(id: url.absoluteString, name: title, url: url))
        } label: {
          Text("重试")
            .font(AppFont.callout(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color.white.opacity(0.22)))
        }
        if lines.count > 1 {
          Button {
            controller.clearError()
            showLines = true
          } label: {
            Text("换线路")
              .font(AppFont.callout(.semibold))
              .foregroundStyle(.white)
              .padding(.horizontal, 18)
              .frame(minHeight: 44)
              .background(Capsule().fill(Color.white.opacity(0.22)))
          }
        }
        Button {
        controller.flushProgress?()
        onClose()
      } label: {
          Text("关闭")
            .font(AppFont.callout(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .background(Capsule().fill(Color.black.opacity(0.4)))
        }
      }
    }
    .padding(24)
    .background(RoundedRectangle(cornerRadius: DesignToken.Radius.panel).fill(Color.black.opacity(0.82)))
    .padding(.horizontal, 36)
  }

  // MARK: - 选集 / 线路

  private func choiceSheet(title sheetTitle: String, choices: [PlayerChoice]) -> some View {
    NavigationView {
      List(choices) { choice in
        Button {
          switchChoice(choice)
          showEpisodes = false
          showLines = false
        } label: {
          HStack(spacing: 10) {
            Text(choice.name)
              .font(AppFont.body())
              .foregroundStyle(theme.primaryText)
              .lineLimit(1)
            Spacer(minLength: 6)
            if choice.url == url {
              Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(theme.accent)
            }
          }
          .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
      }
      .navigationTitle(sheetTitle)
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .navigationBarTrailing) {
          Button("完成") {
            showEpisodes = false
            showLines = false
          }
        }
      }
    }
    .navigationViewStyle(.stack)
  }

  private func timeString(_ value: Double) -> String {
    guard value.isFinite, value > 0 else { return "0:00" }
    let total = Int(value)
    return String(format: "%d:%02d", total / 60, total % 60)
  }
}
