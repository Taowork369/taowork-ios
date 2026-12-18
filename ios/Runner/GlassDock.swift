import Foundation
import UIKit
import Flutter

/// 原生 Liquid Glass Dock（iOS 26+ UIGlassEffect，低版本系统材质降级）。
/// 点击与拖动共存：tap 负责点击切换，pan 负责跟手拖动；拖动时只做无动画的连续高亮，
/// 松手才用弹簧归位，避免逐帧堆积 UIView 动画造成顿挫。
final class GlassDockFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  init(messenger: FlutterBinaryMessenger) { self.messenger = messenger }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64,
              arguments args: Any?) -> FlutterPlatformView {
    let params = (args as? [String: Any]) ?? [:]
    let titles = params["titles"] as? [String] ?? ["报数", "排班", "我的"]
    let selected = params["selected"] as? Int ?? 0
    let isDark = params["isDark"] as? Bool ?? false
    return GlassDockPlatformView(
      frame: frame, messenger: messenger, titles: titles,
      selected: selected, isDark: isDark)
  }

  func createArgsCodec() -> FlutterMessageCodec? {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

final class GlassDockPlatformView: NSObject, FlutterPlatformView, UIGestureRecognizerDelegate {
  private let container: UIView
  private let titles: [String]
  private var selected: Int
  private var isDark: Bool
  private var effectView: UIVisualEffectView?
  private var itemViews: [UIView] = []
  private let channel: FlutterMethodChannel
  private let nativeChannel: FlutterMethodChannel
  private var didDrag = false
  private var dragStartX: CGFloat = 0
  private let selectionFeedback = UISelectionFeedbackGenerator()

  init(frame: CGRect, messenger: FlutterBinaryMessenger,
       titles: [String], selected: Int, isDark: Bool) {
    self.titles = titles
    self.selected = selected
    self.isDark = isDark
    self.container = UIView(frame: frame)
    self.channel = FlutterMethodChannel(
      name: NativeBridge.dockChannelName, binaryMessenger: messenger)
    self.nativeChannel = FlutterMethodChannel(
      name: NativeBridge.channelName, binaryMessenger: messenger)

    super.init()
    container.backgroundColor = .clear
    buildDock()
    applyTheme(animated: false)

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "setSelected":
        if let index = call.arguments as? Int { self.setSelected(index) }
      case "setTheme":
        if let dark = call.arguments as? Bool {
          self.setTheme(dark)
        } else if let num = call.arguments as? NSNumber {
          self.setTheme(num.boolValue)
        }
      default:
        break
      }
      result(nil)
    }
  }

  func view() -> UIView { container }

  // MARK: - 材质（与顶部导航胶囊完全一致）

  private static func makeGlass() -> UIVisualEffectView {
    if UIAccessibility.isReduceTransparencyEnabled {
      return UIVisualEffectView(effect: nil)
    }
    if #available(iOS 26.0, *) {
      let glass = UIGlassEffect(style: .regular)
      glass.isInteractive = true
      return UIVisualEffectView(effect: glass)
    }
    return UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
  }

  /// 深浅色统一染色：与顶部导航胶囊共用同一组数值，保证颜色/透明度一致且随 App 主题切换。
  private func tintColor() -> UIColor {
    if UIAccessibility.isReduceTransparencyEnabled {
      return isDark ? UIColor(white: 0.11, alpha: 1) : UIColor.white
    }
    return isDark
      ? UIColor(white: 0.11, alpha: 0.72)
      : UIColor.white.withAlphaComponent(0.72)
  }

  private func buildDock() {
    let dock = UIView()
    dock.translatesAutoresizingMaskIntoConstraints = false
    dock.layer.cornerRadius = 30
    dock.layer.cornerCurve = .continuous
    dock.clipsToBounds = true
    container.addSubview(dock)

    NSLayoutConstraint.activate([
      dock.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      dock.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      dock.topAnchor.constraint(equalTo: container.topAnchor),
      dock.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])

    let ev = GlassDockPlatformView.makeGlass()
    ev.translatesAutoresizingMaskIntoConstraints = false
    dock.addSubview(ev)
    NSLayoutConstraint.activate([
      ev.leadingAnchor.constraint(equalTo: dock.leadingAnchor),
      ev.trailingAnchor.constraint(equalTo: dock.trailingAnchor),
      ev.topAnchor.constraint(equalTo: dock.topAnchor),
      ev.bottomAnchor.constraint(equalTo: dock.bottomAnchor),
    ])
    effectView = ev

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
      item.layer.cornerCurve = .continuous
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
      tap.cancelsTouchesInView = false
      item.addGestureRecognizer(tap)
      item.tag = index
      stack.addArrangedSubview(item)
      itemViews.append(item)
    }

    // 跟手拖动：pan 与 tap 共存，不再吞掉点击（原来 cancelsTouchesInView = true 导致点击无效）。
    let pan = UIPanGestureRecognizer(target: self, action: #selector(dockPanned(_:)))
    pan.cancelsTouchesInView = false
    pan.delegate = self
    dock.addGestureRecognizer(pan)
  }

  func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                         shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
    return true
  }

  // MARK: - 状态

  func setTheme(_ dark: Bool) {
    guard dark != isDark else { return }
    isDark = dark
    applyTheme(animated: true)
  }

  func setSelected(_ index: Int) {
    guard index >= 0, index < itemViews.count else { return }
    selected = index
    applySelection(animated: true)
  }

  @objc private func itemTapped(_ sender: UITapGestureRecognizer) {
    // 拖动结束后系统仍可能补一次 tap，这里吞掉，避免重复切页。
    if didDrag { return }
    guard let index = sender.view?.tag else { return }
    if index == selected { return }
    nativeChannel.invokeMethod("dockTap", arguments: index, result: nil)
  }

  @objc private func dockPanned(_ sender: UIPanGestureRecognizer) {
    guard !itemViews.isEmpty else { return }
    guard let host = sender.view else { return }
    let point = sender.location(in: host)
    switch sender.state {
    case .began:
      didDrag = false
      dragStartX = point.x
      highlight(index: index(nearestTo: point, in: host), animated: false)
    case .changed:
      if abs(point.x - dragStartX) > 6 { didDrag = true }
      if didDrag {
        highlight(index: index(nearestTo: point, in: host), animated: false)
      }
    case .ended:
      let target = index(nearestTo: point, in: host)
      if didDrag {
        selectionFeedback.selectionChanged()
        if target != selected {
          selected = target
          nativeChannel.invokeMethod("dockTap", arguments: target, result: nil)
        }
      }
      applySelection(animated: true)
      // 下一帧再放开 didDrag，避免同一次手势补发的 tap 误触。
      DispatchQueue.main.async { [weak self] in self?.didDrag = false }
    case .cancelled, .failed:
      applySelection(animated: true)
      didDrag = false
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

  /// 拖动中的高亮：直接设置 layer，无 UIView 动画，跟手不顿挫。
  private func highlight(index active: Int, animated: Bool) {
    for (i, item) in itemViews.enumerated() {
      let on = i == active
      let label = item.subviews.first as? UILabel
      let color = itemColor(on: on)
      let textColor = textContentColor(on: on)
      if animated {
        UIView.animate(withDuration: 0.2, delay: 0, options: .curveEaseOut) {
          item.backgroundColor = color
          label?.textColor = textColor
        }
      } else {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        item.backgroundColor = color
        label?.textColor = textColor
        CATransaction.commit()
      }
    }
  }

  private func itemColor(on: Bool) -> UIColor {
    guard on else { return .clear }
    return isDark
      ? UIColor.white.withAlphaComponent(0.20)
      : UIColor.white.withAlphaComponent(0.85)
  }

  private func textContentColor(on: Bool) -> UIColor {
    if isDark {
      return on ? UIColor(white: 0.98, alpha: 1) : UIColor(white: 0.72, alpha: 1)
    }
    return on ? UIColor(white: 0.11, alpha: 1) : UIColor(white: 0.35, alpha: 1)
  }

  private func applyTheme(animated: Bool) {
    let tint = tintColor()
    let changes = { [weak self] in
      guard let self = self else { return }
      self.effectView?.contentView.backgroundColor = tint
      self.applySelection(animated: false)
    }
    if animated {
      UIView.animate(withDuration: 0.26, delay: 0, options: .curveEaseInOut, animations: changes)
    } else {
      changes()
    }
  }

  private func applySelection(animated: Bool) {
    if animated {
      UIView.animate(withDuration: 0.3, delay: 0,
                     usingSpringWithDamping: 0.82, initialSpringVelocity: 0.4,
                     options: .curveEaseOut, animations: { [weak self] in
        guard let self = self else { return }
        for (i, item) in self.itemViews.enumerated() {
          let on = i == self.selected
          item.backgroundColor = self.itemColor(on: on)
          (item.subviews.first as? UILabel)?.textColor = self.textContentColor(on: on)
        }
      })
    } else {
      for (i, item) in itemViews.enumerated() {
        let on = i == selected
        item.backgroundColor = itemColor(on: on)
        (item.subviews.first as? UILabel)?.textColor = textContentColor(on: on)
      }
    }
  }
}
