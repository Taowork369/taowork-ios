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

  func applyRate(_ value: Float) {
    rate = value
    if isPlaying { player?.rate = value }
  }

  func togglePlay() {
    isPlaying.toggle()
    player?.rate = isPlaying ? rate : 0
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
    vc.showsPlaybackControls = true
    vc.allowsPictureInPicturePlayback = enablePiP
    vc.modalPresentationStyle = .fullScreen

    let coordinator = context.coordinator
    coordinator.owner = vc
    coordinator.autoLandscape = autoLandscape
    coordinator.controller = controller
    coordinator.onProgress = onProgress
    controller?.player = player
    controller?.errorMessage = nil
    if let item = player.currentItem {
      coordinator.observeSize(item: item)
      coordinator.observeStatus(item: item)
    }
    coordinator.observeTime(player: player)

    // 下拉返回手势：与系统播放器手势并存，不干扰播放控制。
    let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.onPan(_:)))
    pan.delegate = coordinator
    pan.cancelsTouchesInView = false
    vc.view.addGestureRecognizer(pan)
    player.play()
    return vc
  }

  func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

  static func dismantleUIViewController(_ vc: AVPlayerViewController, coordinator: Coordinator) {
    vc.player?.pause()
    coordinator.sizeObservation = nil
    coordinator.statusObservation = nil
    if let observer = coordinator.timeObserver {
      vc.player?.removeTimeObserver(observer)
      coordinator.timeObserver = nil
    }
    coordinator.controller?.player = nil
    // 退出播放器必须恢复竖屏（关键修复）。
    OrientationManager.shared.lockPortrait()
    coordinator.onClose?()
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
    var sizeObservation: NSKeyValueObservation?
    var statusObservation: NSKeyValueObservation?
    var timeObserver: Any?
    private var didRequestLandscape = false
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

    /// 播放失败给出明确原因，配合 HUD 的「重试 / 换线路」。
    func observeStatus(item: AVPlayerItem) {
      statusObservation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
        guard let self, item.status == .failed else { return }
        let message = item.error?.localizedDescription ?? "视频加载失败"
        DispatchQueue.main.async { self.controller?.errorMessage = message }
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
        self.onProgress?(time.seconds, finiteDuration)
      }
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
