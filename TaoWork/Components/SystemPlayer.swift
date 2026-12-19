import SwiftUI
import AVKit

/// 直接调用 iOS 系统播放器（AVPlayerViewController）。
/// 遵循 Apple HIG「Playing video / Going full screen」：系统原生控件、原生横屏、
/// 画中画与隔空播放全部免费获得，无需自绘 HUD。
struct SystemPlayer: UIViewControllerRepresentable {
  let url: URL
  let title: String?
  let onClose: (() -> Void)?

  func makeUIViewController(context: Context) -> AVPlayerViewController {
    let vc = AVPlayerViewController()
    vc.player = AVPlayer(url: url)
    vc.title = title
    vc.showsPlaybackControls = true
    if #available(iOS 16.0, *) {
      vc.allowsPictureInPicturePlayback = true
    }
    vc.modalPresentationStyle = .fullScreen
    context.coordinator.player = vc.player
    return vc
  }

  func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {}

  static func dismantleUIViewController(_ uiViewController: AVPlayerViewController, coordinator: Coordinator) {
    uiViewController.player?.pause()
    coordinator.onClose?()
  }

  func makeCoordinator() -> Coordinator { Coordinator(onClose: onClose) }

  final class Coordinator {
    var player: AVPlayer?
    let onClose: (() -> Void)?
    init(onClose: (() -> Void)?) { self.onClose = onClose }
  }
}
