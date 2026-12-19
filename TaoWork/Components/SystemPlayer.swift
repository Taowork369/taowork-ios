import SwiftUI
import AVKit

/// 直接调用 iOS 系统播放器（AVPlayerViewController）。
/// 遵循 Apple HIG「Playing video / Going full screen」：系统原生控件、原生横屏、
/// 画中画与隔空播放全部免费获得，无需自绘 HUD。
///
/// V3 增强（对齐全屋要求）：
/// - 横屏资源：视频 presentationSize 宽>高时自动请求 landscape；竖屏资源不触发。
/// - 小窗播放：enablePiP 开关控制 PiP（设置页可关）。
/// - 拖拽返回：从屏幕上半部向下拖动超过阈值则关闭播放器返回上级。
struct SystemPlayer: UIViewControllerRepresentable {
  let url: URL
  let title: String?
  let onClose: (() -> Void)?
  var autoLandscape: Bool = true
  var enablePiP: Bool = true

  func makeUIViewController(context: Context) -> AVPlayerViewController {
    let vc = AVPlayerViewController()
    let player = AVPlayer(url: url)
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
    vc.view.addGestureRecognizer(pan)
    return vc
  }

  func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

  static func dismantleUIViewController(_ vc: AVPlayerViewController, coordinator: Coordinator) {
    vc.player?.pause()
    coordinator.sizeObservation = nil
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
        self.forceLandscape()
      }
    }

    private func forceLandscape() {
      DispatchQueue.main.async {
        if #available(iOS 16.0, *) {
          guard let scene = self.owner?.view.window?.windowScene else { return }
          scene.requestGeometryUpdate(.iOS(interfaceOrientations: UIInterfaceOrientationMask.landscapeRight))
        } else {
          // iOS 15：用 UIDevice 方向 KVC（app 已在 Info.plist 声明支持横屏）。
          UIDevice.current.setValue(UIInterfaceOrientation.landscapeRight.rawValue, forKey: "orientation")
        }
      }
    }

    @objc func onPan(_ gesture: UIPanGestureRecognizer) {
      guard let view = gesture.view else { return }
      switch gesture.state {
      case .began:
        startY = gesture.location(in: view).y
      case .ended:
        let translation = gesture.translation(in: view)
        // 从上半屏起手 + 向下拖动超过 120pt + 横向偏移小 → 关闭返回。
        if translation.y > 120, abs(translation.x) < 80, startY < view.bounds.height * 0.4 {
          owner?.dismiss(animated: true) { [weak self] in self?.onClose?() }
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
