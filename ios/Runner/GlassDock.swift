import Foundation
import UIKit
import Flutter

/// 原生 Liquid Glass Dock。iOS 26+ 用 UIGlassEffect，低版本降级为系统材质。
/// 点击通过 EventChannel 回传 Flutter，选中高亮用原生动画，与玻璃形变一致。
final class GlassDockFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  init(messenger: FlutterBinaryMessenger) { self.messenger = messenger }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64,
              arguments args: Any?) -> FlutterPlatformView {
    let titles = (args as? [String: Any])?["titles"] as? [String] ?? ["报数", "排班", "我的"]
    let selected = (args as? [String: Any])?["selected"] as? Int ?? 0
    return GlassDockPlatformView(
      frame: frame, messenger: messenger, titles: titles, selected: selected)
  }

  func createArgsCodec() -> FlutterMessageCodec? {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

final class GlassDockPlatformView: NSObject, FlutterPlatformView {
  private let container: UIView
  private let titles: [String]
  private var selected: Int
  private var effectView: UIVisualEffectView?
  private var itemViews: [UIView] = []
  private let channel: FlutterMethodChannel
  private let nativeChannel: FlutterMethodChannel
  private var didDrag = false
  private var dragIndex = 0
  private let selectionFeedback = UISelectionFeedbackGenerator()

  init(frame: CGRect, messenger: FlutterBinaryMessenger,
       titles: [String], selected: Int) {
    self.titles = titles
    self.selected = selected
    self.container = UIView(frame: frame)
    self.channel = FlutterMethodChannel(
      name: NativeBridge.dockChannelName, binaryMessenger: messenger)
    self.nativeChannel = FlutterMethodChannel(
      name: NativeBridge.channelName, binaryMessenger: messenger)

    super.init()
    container.backgroundColor = .clear
    buildDock()

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      if call.method == "setSelected",
         let index = call.arguments as? Int {
        self.setSelected(index)
      }
      result(nil)
    }
  }

  func view() -> UIView { container }

  private func buildDock() {
    let dock = UIView()
    dock.translatesAutoresizingMaskIntoConstraints = false
    dock.layer.cornerRadius = 30
    dock.clipsToBounds = true
    container.addSubview(dock)

    NSLayoutConstraint.activate([
      dock.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      dock.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      dock.topAnchor.constraint(equalTo: container.topAnchor),
      dock.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])

    if #available(iOS 26.0, *) {
      let glass = UIGlassEffect(style: .regular)
      glass.isInteractive = true
      let ev = UIVisualEffectView(effect: glass)
      ev.translatesAutoresizingMaskIntoConstraints = false
      dock.addSubview(ev)
      NSLayoutConstraint.activate([
        ev.leadingAnchor.constraint(equalTo: dock.leadingAnchor),
        ev.trailingAnchor.constraint(equalTo: dock.trailingAnchor),
        ev.topAnchor.constraint(equalTo: dock.topAnchor),
        ev.bottomAnchor.constraint(equalTo: dock.bottomAnchor),
      ])
      effectView = ev
    } else {
      let blur = UIBlurEffect(style: .systemUltraThinMaterial)
      let ev = UIVisualEffectView(effect: blur)
      ev.translatesAutoresizingMaskIntoConstraints = false
      dock.addSubview(ev)
      NSLayoutConstraint.activate([
        ev.leadingAnchor.constraint(equalTo: dock.leadingAnchor),
        ev.trailingAnchor.constraint(equalTo: dock.trailingAnchor),
        ev.topAnchor.constraint(equalTo: dock.topAnchor),
        ev.bottomAnchor.constraint(equalTo: dock.bottomAnchor),
      ])
      dock.backgroundColor = UIColor.white.withAlphaComponent(0.22)
      effectView = ev
    }

    let stack = UIStackView()
    stack.axis = .horizontal
    stack.distribution = .fillEqually
    stack.translatesAutoresizingMaskIntoConstraints = false
    dock.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.leadingAnchor.constraint(equalTo: dock.leadingAnchor, constant: 4),
      stack.trailingAnchor.constraint(equalTo: dock.trailingAnchor, constant: -4),
      stack.topAnchor.constraint(equalTo: dock.topAnchor, constant: 4),
      stack.bottomAnchor.constraint(equalTo: dock.bottomAnchor, constant: -4),
    ])

    for (index, title) in titles.enumerated() {
      let item = UIView()
      item.backgroundColor = .clear
      item.layer.cornerRadius = 24
      item.isUserInteractionEnabled = true

      let label = UILabel()
      label.text = title
      label.font = .systemFont(ofSize: 11, weight: .medium)
      label.textAlignment = .center
      label.translatesAutoresizingMaskIntoConstraints = false
      item.addSubview(label)
      NSLayoutConstraint.activate([
        label.centerXAnchor.constraint(equalTo: item.centerXAnchor),
        label.centerYAnchor.constraint(equalTo: item.centerYAnchor),
      ])

      let tap = UITapGestureRecognizer(target: self, action: #selector(itemTapped(_:)))
      item.addGestureRecognizer(tap)
      item.tag = index
      stack.addArrangedSubview(item)
      itemViews.append(item)
    }

    // iOS 原生标签栏手感：按住后可在标签间拖动选择，松手才提交。
    let pan = UIPanGestureRecognizer(target: self, action: #selector(dockPanned(_:)))
    pan.cancelsTouchesInView = true
    dock.addGestureRecognizer(pan)

    applySelection(animated: false)
  }

  func setSelected(_ index: Int) {
    guard index >= 0, index < itemViews.count else { return }
    selected = index
    applySelection(animated: true)
  }

  @objc private func itemTapped(_ sender: UITapGestureRecognizer) {
    // 拖动结束后系统仍可能补一次 tap，这里吞掉，避免重复切页。
    if didDrag {
      didDrag = false
      return
    }
    guard let index = sender.view?.tag else { return }
    if index == selected { return }
    // 通过原生 MethodChannel 回传 Flutter，Flutter 侧切页后回调 setSelected。
    nativeChannel.invokeMethod("dockTap", arguments: index, result: nil)
  }

  @objc private func dockPanned(_ sender: UIPanGestureRecognizer) {
    guard !itemViews.isEmpty else { return }
    let point = sender.location(in: sender.view)
    switch sender.state {
    case .began:
      didDrag = false
      dragIndex = index(nearestTo: point, in: sender.view)
    case .changed:
      let next = index(nearestTo: point, in: sender.view)
      if next != dragIndex {
        dragIndex = next
        highlight(index: next)
        selectionFeedback.selectionChanged()
        didDrag = true
      }
    case .ended:
      let target = index(nearestTo: point, in: sender.view)
      didDrag = true
      dragIndex = target
      applySelection(animated: true)
      if target != selected {
        selected = target
        nativeChannel.invokeMethod("dockTap", arguments: target, result: nil)
      }
    case .cancelled, .failed:
      applySelection(animated: true)
    default:
      break
    }
  }

  private func index(nearestTo point: CGPoint, in view: UIView?) -> Int {
    var best = 0
    var bestDistance = CGFloat.greatestFiniteMagnitude
    for (i, item) in itemViews.enumerated() {
      let center = item.superview?.convert(item.center, to: view) ?? item.center
      let distance = abs(point.x - center.x)
      if distance < bestDistance {
        bestDistance = distance
        best = i
      }
    }
    return best
  }

  /// 拖动过程中只更新高亮与缩放，松手前不通知 Flutter 切页。
  private func highlight(index active: Int) {
    for (i, item) in itemViews.enumerated() {
      let on = i == active
      let label = item.subviews.first as? UILabel
      UIView.animate(withDuration: 0.16, delay: 0, options: .curveEaseOut) {
        item.backgroundColor = on
          ? UIColor.white.withAlphaComponent(0.42)
          : UIColor.clear
        item.transform = on
          ? CGAffineTransform(scaleX: 1.04, y: 1.04)
          : CGAffineTransform.identity
        label?.textColor = on ? .label : .secondaryLabel
      }
    }
  }

  private func applySelection(animated: Bool) {
    for (i, item) in itemViews.enumerated() {
      let on = i == selected
      let label = item.subviews.first as? UILabel
      let changes = {
        item.backgroundColor = on
          ? UIColor.white.withAlphaComponent(0.42)
          : UIColor.clear
        item.transform = on
          ? CGAffineTransform(scaleX: 1.04, y: 1.04)
          : CGAffineTransform.identity
        label?.textColor = on ? .label : .secondaryLabel
      }
      if animated {
        UIView.animate(
          withDuration: 0.32,
          delay: 0,
          usingSpringWithDamping: 0.8,
          initialSpringVelocity: 0.4,
          options: .curveEaseOut,
          animations: changes)
      } else {
        changes()
      }
    }
  }
}
