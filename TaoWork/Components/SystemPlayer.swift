import SwiftUI
import AVKit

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
    if let item = player.currentItem {
      coordinator.observeSize(item: item)
    }

    // 下拉返回手势：与系统播放器手势并存，不干扰播放控制。
    let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.onPan(_:)))
    pan.delegate = coordinator
    pan.cancelsTouchesInView = false
    vc.view.addGestureRecognizer(pan)
    return vc
  }

  func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

  static func dismantleUIViewController(_ vc: AVPlayerViewController, coordinator: Coordinator) {
    vc.player?.pause()
    coordinator.sizeObservation = nil
    // 退出播放器必须恢复竖屏（关键修复）。
    OrientationManager.shared.lockPortrait()
    coordinator.onClose?()
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(onClose: onClose, autoLandscape: autoLandscape)
  }

  // MARK: - Coordinator：横屏探测 + 拖拽返回

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    weak var owner: AVPlayerViewController?
    let onClose: (() -> Void)?
    var autoLandscape: Bool
    var sizeObservation: NSKeyValueObservation?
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
