import SwiftUI
import UIKit

/// 播放器手势的居中临时反馈。
enum PlayerGestureFeedback: Equatable {
  case playPause(Bool)
  case speed(Float)
  case seek(Double)
  case none
}

/// 播放器手势层：用 UIKit 手势识别器统一处理单击 / 双击 / 长按 / 横滑 / 下拉，
/// 避免 SwiftUI 多个 onTapGesture 相互吞事件。仅用于自绘 HUD 模式（内置影院），
/// 系统播放器模式保留 AVPlayerViewController 的原生手势。
///
/// - 单击：唤出 / 收起 HUD
/// - 双击：播放 / 暂停
/// - 长按（0.45s）：按住 2.0x 倍速，松手恢复原倍速
/// - 左右滑动：快退 / 快进（松手提交 seek）
/// - 向下拖动：关闭播放器（与 SystemPlayer 的下拉返回语义一致）
struct PlayerGestureOverlay: UIViewRepresentable {
  let controller: PlayerController
  var onClose: (() -> Void)?
  var onSingleTap: () -> Void
  var onFeedback: (PlayerGestureFeedback) -> Void

  func makeUIView(context: Context) -> GestureView {
    let view = GestureView(frame: .zero)
    view.backgroundColor = .clear
    view.isUserInteractionEnabled = true
    view.setupGestures(coordinator: context.coordinator)
    return view
  }

  func updateUIView(_ uiView: GestureView, context: Context) {
    let c = context.coordinator
    c.controller = controller
    c.onClose = onClose
    c.onSingleTap = onSingleTap
    c.onFeedback = onFeedback
  }

  func makeCoordinator() -> Coordinator {
    Coordinator(
      controller: controller,
      onClose: onClose,
      onSingleTap: onSingleTap,
      onFeedback: onFeedback
    )
  }

  final class GestureView: UIView {
    func setupGestures(coordinator: Coordinator) {
      let single = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleSingleTap))
      let double = UITapGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleDoubleTap))
      double.numberOfTapsRequired = 2
      single.require(toFail: double)

      let longPress = UILongPressGestureRecognizer(target: coordinator, action: #selector(Coordinator.handleLongPress))
      longPress.minimumPressDuration = 0.45
      longPress.allowableMovement = 16

      let pan = UIPanGestureRecognizer(target: coordinator, action: #selector(Coordinator.handlePan))
      pan.delegate = coordinator
      // 单击等 pan 判定失败后再触发，避免拖动结束时误触 HUD 开关。
      single.require(toFail: pan)
      // 长按与平移互斥：一旦开始横/纵向拖拽，长按即失败；按住不动时长按生效。
      longPress.require(toFail: pan)

      for gesture in [single, double, longPress, pan] {
        gesture.cancelsTouchesInView = false
        addGestureRecognizer(gesture)
      }
    }
  }

  final class Coordinator: NSObject, UIGestureRecognizerDelegate {
    weak var controller: PlayerController?
    var onClose: (() -> Void)?
    var onSingleTap: () -> Void
    var onFeedback: (PlayerGestureFeedback) -> Void

    private var heldRate: Float? = nil
    private var seekAnchor: Double = 0
    private var seekDelta: Double = 0
    private var isHorizontalSeek = false
    private var panStartY: CGFloat = 0

    init(
      controller: PlayerController,
      onClose: (() -> Void)?,
      onSingleTap: @escaping () -> Void,
      onFeedback: @escaping (PlayerGestureFeedback) -> Void
    ) {
      self.controller = controller
      self.onClose = onClose
      self.onSingleTap = onSingleTap
      self.onFeedback = onFeedback
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { false }

    @objc func handleSingleTap() {
      onSingleTap()
    }

    @objc func handleDoubleTap() {
      guard let controller else { return }
      controller.togglePlay()
      onFeedback(.playPause(controller.isPlaying))
    }

    @objc func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
      guard let controller else { return }
      switch gesture.state {
      case .began:
        heldRate = controller.rate
        controller.applyRate(2.0)
        onFeedback(.speed(2.0))
      case .ended, .cancelled, .failed:
        if let rate = heldRate {
          controller.applyRate(rate)
          heldRate = nil
          onFeedback(.none)
        }
      default:
        break
      }
    }

    @objc func handlePan(_ gesture: UIPanGestureRecognizer) {
      guard let view = gesture.view, let controller else { return }
      let t = gesture.translation(in: view)
      switch gesture.state {
      case .began:
        isHorizontalSeek = false
        seekDelta = 0
        panStartY = gesture.location(in: view).y

      case .changed:
        if !isHorizontalSeek, abs(t.x) > 24, abs(t.x) > abs(t.y) * 1.2 {
          isHorizontalSeek = true
          seekAnchor = controller.progress
        }
        if isHorizontalSeek {
          let span = min(180, max(45, controller.duration * 0.25))
          let usableWidth = max(160, view.bounds.width * 0.75)
          seekDelta = Double(t.x / usableWidth) * span
          onFeedback(.seek(seekDelta))
        }

      case .ended:
        if isHorizontalSeek {
          let target = seekAnchor + seekDelta
          let upper = controller.duration > 0 ? controller.duration : Double.infinity
          controller.seek(to: max(0, min(target, upper)))
          isHorizontalSeek = false
          seekDelta = 0
          onFeedback(.none)
          return
        }
        // 向下拖动超过阈值 + 纵向主导 + 起点在上 70% 区域 → 关闭返回。
        let downward = t.y > 90
        let mostlyVertical = t.y > abs(t.x) * 1.2
        let fromUpper = panStartY < view.bounds.height * 0.7
        if downward, mostlyVertical, fromUpper {
          if let onClose { onClose() }
        }

      case .cancelled, .failed:
        isHorizontalSeek = false
        seekDelta = 0
        onFeedback(.none)

      default:
        break
      }
    }
  }
}
