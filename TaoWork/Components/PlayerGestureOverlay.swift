import SwiftUI
import UIKit
import AVFoundation
import MediaPlayer

/// 播放器手势的居中临时反馈。
enum PlayerGestureFeedback: Equatable {
  case playPause(Bool)
  case speed(Float)
  case seek(Double)
  case volume(Float)
  case brightness(CGFloat)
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
/// - 竖向滑动：左半屏调亮度、右半屏调音量（顶部 22% 向下拖为关闭）
/// - 顶部向下拖动：关闭播放器（与 SystemPlayer 的下拉返回语义一致）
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
      // 关键：pan 自带方向/速度门槛（见 gestureRecognizerShouldBegin），只有明确
      // 快进快退或下拉时才 begin。绝不能让 single / longPress require(toFail: pan)：
      // 旧实现里手指轻移几 pt 就会让 pan 抢先识别成功，单击唤 HUD 与长按 2x 大面积失效。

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
    private var isVerticalAdjust = false
    private var verticalMode: VerticalMode = .brightness
    private var adjustStartY: CGFloat = 0
    private var startBrightness: CGFloat = 0.5
    private var startVolume: Float = 0.5
    private var panStartY: CGFloat = 0
    private var panStartX: CGFloat = 0
    private var longPressDidFire = false
    /// 系统音量唯一合法入口：MPVolumeView 自带的 UISlider（非私有 API）。
    private lazy var volumeView: MPVolumeView = {
      let v = MPVolumeView(frame: CGRect(x: -1000, y: -1000, width: 1, height: 1))
      v.showsRouteButton = false
      return v
    }()

    private enum VerticalMode { case brightness, volume, close }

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

    /// 平移只在明确水平快进/快退或明确向下关闭时才启动，
    /// 避免轻微手抖抢占单击、双击与长按倍速。
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
      guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return true }
      let v = pan.velocity(in: view)
      let horizontal = abs(v.x) >= 140 && abs(v.x) > abs(v.y) * 1.6
      let vertical = abs(v.y) >= 180 && abs(v.y) > abs(v.x) * 1.6
      return horizontal || vertical
    }

    func gestureRecognizer(
      _ gestureRecognizer: UIGestureRecognizer,
      shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
      // 同一手势层内的手势互斥；不同 view 的系统手势允许并存。
      gestureRecognizer.view !== otherGestureRecognizer.view
    }

    @objc func handleSingleTap() {
      // 长按倍速松手时常伴生一次单击，吞掉它，避免倍速结束又弹出 HUD。
      if longPressDidFire {
        longPressDidFire = false
        return
      }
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
        longPressDidFire = true
        heldRate = controller.rate
        controller.applyRate(2.0)
        onFeedback(.speed(2.0))
      case .ended, .cancelled, .failed:
        if let rate = heldRate {
          controller.applyRate(rate)
          heldRate = nil
          onFeedback(.none)
        }
        // 只吞掉紧随长按抬手的单击；超过 0.15s 的后续点击正常唤 HUD。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
          self?.longPressDidFire = false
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
        isVerticalAdjust = false
        seekDelta = 0
        let loc = gesture.location(in: view)
        panStartY = loc.y
        panStartX = loc.x

      case .changed:
        if !isHorizontalSeek, !isVerticalAdjust,
           abs(t.x) > 24, abs(t.x) > abs(t.y) * 1.2 {
          isHorizontalSeek = true
          seekAnchor = controller.progress
        }
        if isHorizontalSeek {
          let span = min(180, max(45, controller.duration * 0.25))
          let usableWidth = max(160, view.bounds.width * 0.75)
          seekDelta = Double(t.x / usableWidth) * span
          onFeedback(.seek(seekDelta))
          return
        }
        // 竖向手势：顶部 22% 向下拖为关闭；其余区域左半屏调亮度、右半屏调音量。
        if !isVerticalAdjust, abs(t.y) > 24, abs(t.y) > abs(t.x) * 1.2 {
          isVerticalAdjust = true
          adjustStartY = t.y
          startBrightness = UIScreen.main.brightness
          startVolume = AVAudioSession.sharedInstance().outputVolume
          if panStartY < view.bounds.height * 0.22, t.y > 0 {
            verticalMode = .close
          } else {
            verticalMode = panStartX < view.bounds.width * 0.5 ? .brightness : .volume
          }
        }
        if isVerticalAdjust, verticalMode != .close {
          let delta = -t.y / max(180, view.bounds.height * 0.55)
          switch verticalMode {
          case .brightness:
            let value = min(1, max(0, startBrightness + delta))
            UIScreen.main.brightness = value
            onFeedback(.brightness(value))
          case .volume:
            let value = min(1, max(0, startVolume + Float(delta)))
            setSystemVolume(value)
            onFeedback(.volume(value))
          case .close:
            break
          }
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
        if isVerticalAdjust, verticalMode == .close,
           t.y - adjustStartY > 90, t.y > abs(t.x) * 1.2 {
          if let onClose { onClose() }
        }
        isVerticalAdjust = false
        onFeedback(.none)

      case .cancelled, .failed:
        isHorizontalSeek = false
        isVerticalAdjust = false
        seekDelta = 0
        onFeedback(.none)

      default:
        break
      }
    }

    private func setSystemVolume(_ value: Float) {
      guard let slider = volumeView.subviews.first(where: { $0 is UISlider }) as? UISlider else { return }
      slider.value = value
    }
  }
}
