import SwiftUI
import AVKit

/// 播放器共享状态：系统播放器与自定义 HUD 之间的唯一通道。
/// 保留 AVPlayerViewController 的全部原生控件（系统自带音轨/字幕/画中画），
/// HUD 只补充线路、选集、倍速与错误恢复，不重造播放器。
final class PlayerController: ObservableObject {
  @Published var rate: Float = 1
  @Published var isPlaying: Bool = true
  @Published var progress: Double = 0
  @Published var duration: Double = 0
  @Published var errorMessage: String?

  weak var player: AVPlayer?
  /// 暂停 / 关闭 / 换集时补写一次进度（平时 5s 节流写一次）。
  var flushProgress: (() -> Void)?

  func applyRate(_ value: Float) {
    rate = value
    // defaultRate 是 iOS 16+ API；iOS 15 用 playImmediately(atRate:) 保持倍速。
    if #available(iOS 16.0, *) { player?.defaultRate = value }
    if isPlaying { player?.playImmediately(atRate: value) }
  }

  func togglePlay() {
    isPlaying.toggle()
    if isPlaying {
      if #available(iOS 16.0, *) { player?.defaultRate = rate }
      player?.playImmediately(atRate: rate)
    } else {
      player?.pause()
      flushProgress?()
    }
  }

  func seek(to seconds: Double) {
    guard seconds.isFinite, seconds >= 0 else { return }
    player?.seek(to: CMTime(seconds: seconds, preferredTimescale: 600))
  }

  func clearError() { errorMessage = nil }
}

/// 直接调用 iOS 系统播放器（AVPlayerViewController）。
/// 遵循 Apple HIG「Playing video / Going full screen」：系统原生控件、原生横屏、
/// 画中画与隔空播放全部免费获得，无需自绘 HUD。
///
/// 本轮修复（用户硬要求）：
/// - 横屏资源退出后整个 App 停在横屏 → 由 OrientationManager 统一裁决，退出即恢复竖屏。
/// - 拖拽退出不管用 → 下拉手势优先走 onClose 回调（SwiftUI 层清空播放状态），
///   避免 UIKit dismiss 与 SwiftUI binding 状态不一致导致「关不掉 / 再点没反应」。
/// - 横屏资源自动横屏、竖屏资源不转。
struct SystemPlayer: UIViewControllerRepresentable {
  let url: URL
  let title: String?
  let onClose: (() -> Void)?
  var autoLandscape: Bool = true
  var enablePiP: Bool = true
  /// 自定义 HUD 与播放器共享状态；不传则纯系统播放器。
  var controller: PlayerController?
  var onProgress: ((Double, Double) -> Void)?
  /// 播放失败回调：写入失败记忆，供「坏线路降权」使用（避免下次又点到坏地址）。
  var onFailure: (() -> Void)?
  /// 播放成功起播回调：清除该 URL 的失败记忆（源恢复了）。
  var onPlaying: (() -> Void)?
  /// 详情播放器由自绘 HUD 独占控制层时传 false；直播页不传，保持系统原生控件。
  var showsNativeControls: Bool = true
  /// 播放身份：同一 URL 的「重试」也要重建 AVPlayerItem，不能只靠 URL 比较。
  var sourceID: String? = nil

  func makeUIViewController(context: Context) -> AVPlayerViewController {
    let vc = AVPlayerViewController()
    // 显式用 AVPlayerItem 创建：可配置预缓冲时长，起播更符合 HLS 分片节奏，
    // 减少"点开先转圈"（缓冲优化）。AVPlayer(url:) 无法调整该参数。
    let item = AVPlayerItem(url: url)
    item.preferredForwardBufferDuration = 2
    let player = AVPlayer(playerItem: item)
    player.automaticallyWaitsToMinimizeStalling = true
    vc.player = player
    vc.title = title
    vc.showsPlaybackControls = showsNativeControls
    vc.allowsPictureInPicturePlayback = enablePiP
    if !showsNativeControls, enablePiP, #available(iOS 14.2, *) {
      vc.canStartPictureInPictureAutomaticallyFromInline = true
    }
    vc.modalPresentationStyle = .fullScreen

    let coordinator = context.coordinator
    coordinator.owner = vc
    coordinator.autoLandscape = autoLandscape
    coordinator.controller = controller
    coordinator.onProgress = onProgress
    coordinator.onFailure = onFailure
    coordinator.onPlaying = onPlaying
    coordinator.currentURL = url
    coordinator.currentSourceID = sourceID
    controller?.player = player
    controller?.errorMessage = nil
    controller?.flushProgress = { [weak coordinator] in
      coordinator?.flushProgress()
    }
    if let item = player.currentItem {
      coordinator.observeSize(item: item)
      coordinator.observeStatus(item: item)
    }
    coordinator.observeTime(player: player)

    // 下拉返回手势：仅系统原生控件模式自己挂；内置影院模式由 PlayerGestureOverlay
    // 统一处理单击/双击/长按/横滑/下拉，避免两套 UIPanGestureRecognizer 互相抢触摸。
    if showsNativeControls {
      let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.onPan(_:)))
      pan.delegate = coordinator
      pan.cancelsTouchesInView = false
      vc.view.addGestureRecognizer(pan)
    }
    player.play()
    return vc
  }

  /// 真正的换源：同一 AVPlayer 上 replaceCurrentItem，不重建整个播放器。
  /// 这样换集 / 换线路 / 重试不会因 fullScreenCover 重建而闪退或"点了没反应"。
  func updateUIViewController(_ vc: AVPlayerViewController, context: Context) {
    let coordinator = context.coordinator
    guard coordinator.currentURL != url || coordinator.currentSourceID != sourceID else { return }
    coordinator.currentURL = url
    coordinator.currentSourceID = sourceID
    coordinator.didReportPlaying = false
    coordinator.didRequestLandscape = false
    coordinator.sizeObservation = nil
    coordinator.statusObservation = nil
    if let observer = coordinator.timeObserver {
      vc.player?.removeTimeObserver(observer)
      coordinator.timeObserver = nil
    }

    let item = AVPlayerItem(url: url)
    item.preferredForwardBufferDuration = 2
    vc.player?.replaceCurrentItem(with: item)
    coordinator.controller?.errorMessage = nil
    coordinator.controller?.progress = 0
    coordinator.controller?.duration = 0
    coordinator.controller?.isPlaying = true
    if let player = vc.player {
      let rate = coordinator.controller?.rate ?? 1
      if #available(iOS 16.0, *) { player.defaultRate = rate }
      player.playImmediately(atRate: rate)
    }
    if let item = vc.player?.currentItem {
      coordinator.observeSize(item: item)
      coordinator.observeStatus(item: item)
    }
    if let player = vc.player { coordinator.observeTime(player: player) }
  }

  static func dismantleUIViewController(_ vc: AVPlayerViewController, coordinator: Coordinator) {
    // 关闭只由 X 按钮 / 下拉手势触发；这里若再回调 onClose 会把 SwiftUI 的 playURL 清空，
    // 导致换集重建时旧实例 dismantle 直接把新播放器关掉。
    coordinator.flushProgress()
    vc.player?.pause()
    coordinator.sizeObservation = nil
    coordinator.statusObservation = nil
    if let observer = coordinator.timeObserver {
      vc.player?.removeTimeObserver(observer)
      coordinator.timeObserver = nil
    }
    coordinator.controller?.player = nil
    coordinator.controller?.flushProgress = nil
    // 退出播放器必须恢复竖屏（关键修复）。
    OrientationManager.shared.lockPortrait()
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(onClose: onClose, autoLandscape: autoLandscape)
  }

  // MARK: - Coordinator：横屏探测 + 拖拽返回 + 进度/错误

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    weak var owner: AVPlayerViewController?
    let onClose: (() -> Void)?
    var autoLandscape: Bool
    weak var controller: PlayerController?
    var onProgress: ((Double, Double) -> Void)?
    var onFailure: (() -> Void)?
    var onPlaying: (() -> Void)?
    /// 本次播放是否已回报过起播成功，避免重复清记录。
    /// updateUIViewController 换源时需要重置，故不能是 private。
    var didReportPlaying = false
    var currentURL: URL?
    var currentSourceID: String?
    private var lastProgressWrite = Date()
    var sizeObservation: NSKeyValueObservation?
    var statusObservation: NSKeyValueObservation?
    var timeObserver: Any?
    fileprivate var didRequestLandscape = false
    private var startY: CGFloat = 0
    private var startX: CGFloat = 0

    init(onClose: (() -> Void)?, autoLandscape: Bool) {
      self.onClose = onClose
      self.autoLandscape = autoLandscape
    }

    /// 监听视频真实尺寸：仅横屏资源（宽 > 高 ×1.2）请求横屏，竖屏资源不处理。
    func observeSize(item: AVPlayerItem) {
      sizeObservation = item.observe(\.presentationSize, options: [.initial, .new]) { [weak self] item, _ in
        guard let self = self, self.autoLandscape, !self.didRequestLandscape else { return }
        let size = item.presentationSize
        guard size.width > 0, size.width > size.height * 1.2 else { return }
        self.didRequestLandscape = true
        OrientationManager.shared.requestLandscape()
      }
    }

    /// 播放失败给出明确原因，配合 HUD 的「重试 / 换线路」，并写入失败记忆。
    func observeStatus(item: AVPlayerItem) {
      statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
        guard let self else { return }
        if item.status == .failed {
          let message = item.error?.localizedDescription ?? "视频加载失败"
          DispatchQueue.main.async {
            self.controller?.errorMessage = message
            self.onFailure?()
          }
        } else if item.status == .readyToPlay, !self.didReportPlaying {
          // 真正起播成功：清掉该 URL 的失败记忆。
          self.didReportPlaying = true
          DispatchQueue.main.async { self.onPlaying?() }
        }
      }
    }

    /// 每 0.5s 回写进度，供 HUD 显示与观看历史记录。
    func observeTime(player: AVPlayer) {
      timeObserver = player.addPeriodicTimeObserver(
        forInterval: CMTime(value: 1, timescale: 2), queue: .main
      ) { [weak self] time in
        guard let self else { return }
        let duration = player.currentItem?.duration.seconds ?? 0
        let finiteDuration = duration.isFinite ? duration : 0
        self.controller?.progress = time.seconds
        self.controller?.duration = finiteDuration
        self.controller?.isPlaying = player.rate > 0.01
        // 落盘节流：0.5s 更新 HUD，5s 才写一次 UserDefaults。
        let now = Date()
        if now.timeIntervalSince(self.lastProgressWrite) >= 5 {
          self.lastProgressWrite = now
          self.onProgress?(time.seconds, finiteDuration)
        }
      }
    }

    /// 暂停 / 关闭 / 换集时补写一次，保证观看进度不丢。
    func flushProgress() {
      guard let player = owner?.player else { return }
      let raw = player.currentItem?.duration.seconds ?? 0
      let duration = raw.isFinite ? raw : 0
      lastProgressWrite = Date()
      onProgress?(player.currentTime().seconds, duration)
    }

    @objc func onPan(_ gesture: UIPanGestureRecognizer) {
      guard let view = gesture.view else { return }
      switch gesture.state {
      case .began:
        let p = gesture.location(in: view)
        startY = p.y
        startX = p.x
      case .ended:
        let t = gesture.translation(in: view)
        // 向下拖动超过阈值 + 纵向位移占主导 → 关闭返回。
        let downward = t.y > 90
        let mostlyVertical = t.y > abs(t.x) * 1.2
        let fromUpper = startY < view.bounds.height * 0.7
        guard downward, mostlyVertical, fromUpper else { return }
        // 优先走 SwiftUI 回调（清空 binding → 自动 dismiss），
        // 保证状态一致；没有回调时才退回 UIKit 直接 dismiss。
        if let onClose {
          onClose()
        } else {
          owner?.dismiss(animated: true)
        }
      default:
        break
      }
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      true
    }
  }
}
