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
    let titles = params["titles"] as? [String] ?? ["工作", "娱乐", "我的"]
    let selected = (params["selected"] as? NSNumber)?.intValue ?? 0
    let isDark = (params["isDark"] as? NSNumber)?.boolValue ?? false
    return GlassDockPlatformView(
      frame: frame, messenger: messenger, titles: titles,
      selected: selected, isDark: isDark)
  }

  func createArgsCodec() -> FlutterMessageCodec? {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

/// Dock 点击直接走自己的 EventChannel，不再绕 com.taowork/native 的 MethodChannel
/// 中转，避免 sink 尚未注册或参数桥接失败导致点击无响应。
final class DockEventRelay: NSObject, FlutterStreamHandler {
  static let shared = DockEventRelay()
  private var sink: FlutterEventSink?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  func send(_ index: Int) {
    DispatchQueue.main.async { [weak self] in self?.sink?(index) }
  }
}

final class GlassDockPlatformView: NSObject, FlutterPlatformView, UIGestureRecognizerDelegate {
  private let container: UIView
  private let titles: [String]
  private var selected: Int
  private var isDark: Bool
  private var effectView: UIVisualEffectView?
  private var dockView: UIView?
  private var itemViews: [UIView] = []
  private var indicator: UIView?
  private let channel: FlutterMethodChannel
  private var didDrag = false
  private var dragStartX: CGFloat = 0
  private var dragStartOffset: CGFloat = 0
  private let selectionFeedback = UISelectionFeedbackGenerator()

  init(frame: CGRect, messenger: FlutterBinaryMessenger,
       titles: [String], selected: Int, isDark: Bool) {
    self.titles = titles
    self.selected = selected
    self.isDark = isDark
    self.container = UIView(frame: frame)
    self.channel = FlutterMethodChannel(
      name: NativeBridge.dockChannelName, binaryMessenger: messenger)

    super.init()
    container.backgroundColor = .clear
    buildDock()
    applyTheme(animated: false)

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "setSelected":
        if let num = call.arguments as? NSNumber {
          self.setSelected(num.intValue)
        }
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

  /// 极轻染色：材质交给 UIGlassEffect 本身，contentView 只补一点 App 主题色。
  /// 不再叠加厚白/厚黑层，避免整条看起来不透明（用户反馈的「多一层背景」）。
  private func tintColor() -> UIColor {
    if UIAccessibility.isReduceTransparencyEnabled {
      return isDark ? UIColor(white: 0.11, alpha: 1) : UIColor.white
    }
    return isDark
      ? UIColor(white: 0.10, alpha: 0.08)
      : UIColor.white.withAlphaComponent(0.05)
  }

  private func buildDock() {
    let dock = UIView()
    dock.translatesAutoresizingMaskIntoConstraints = false
    dock.layer.cornerRadius = 30
    dock.layer.cornerCurve = .continuous
    dock.layer.borderWidth = 0.6
    dock.layer.shadowColor = UIColor.black.cgColor
    dock.layer.shadowOpacity = 0.10
    dock.layer.shadowRadius = 18
    dock.layer.shadowOffset = CGSize(width: 0, height: 6)
    dock.clipsToBounds = false
    container.addSubview(dock)
    dockView = dock

    NSLayoutConstraint.activate([
      dock.leadingAnchor.constraint(equalTo: container.leadingAnchor),
      dock.trailingAnchor.constraint(equalTo: container.trailingAnchor),
      dock.topAnchor.constraint(equalTo: container.topAnchor),
      dock.bottomAnchor.constraint(equalTo: container.bottomAnchor),
    ])

    let ev = GlassDockPlatformView.makeGlass()
    ev.translatesAutoresizingMaskIntoConstraints = false
    ev.layer.cornerRadius = 30
    ev.layer.cornerCurve = .continuous
    ev.clipsToBounds = true
    dock.addSubview(ev)
    NSLayoutConstraint.activate([
      ev.leadingAnchor.constraint(equalTo: dock.leadingAnchor),
      ev.trailingAnchor.constraint(equalTo: dock.trailingAnchor),
      ev.topAnchor.constraint(equalTo: dock.topAnchor),
      ev.bottomAnchor.constraint(equalTo: dock.bottomAnchor),
    ])
    effectView = ev

    // 独立的高亮滑块：每个 item 自身不再铺白底，避免「多一层背景」造成的不透明。
    // 只有这一层跟随手指连续移动，拖动全程无离散跳变、无逐帧动画堆积。
    let indicator = UIView()
    indicator.translatesAutoresizingMaskIntoConstraints = false
    indicator.backgroundColor = itemColor(on: true)
    indicator.layer.cornerRadius = 24
    indicator.layer.cornerCurve = .continuous
    indicator.isUserInteractionEnabled = false
    dock.insertSubview(indicator, aboveSubview: ev)
    NSLayoutConstraint.activate([
      indicator.topAnchor.constraint(equalTo: dock.topAnchor, constant: 4),
      indicator.bottomAnchor.constraint(equalTo: dock.bottomAnchor, constant: -4),
      indicator.widthAnchor.constraint(equalTo: dock.widthAnchor,
                                      multiplier: 1 / CGFloat(max(1, titles.count)),
                                      constant: -8 / CGFloat(max(1, titles.count))),
      indicator.leadingAnchor.constraint(equalTo: dock.leadingAnchor, constant: 4),
    ])
    self.indicator = indicator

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
    DockEventRelay.shared.send(index)
  }

  @objc private func dockPanned(_ sender: UIPanGestureRecognizer) {
    guard !itemViews.isEmpty else { return }
    guard let host = sender.view else { return }
    let point = sender.location(in: host)
    switch sender.state {
    case .began:
      didDrag = false
      dragStartX = point.x
      dragStartOffset = indicatorOffset(index: selected)
    case .changed:
      // 滑块中心 = 起始偏移 + 手指位移，逐帧直接写到 transform，不排队任何动画。
      let delta = point.x - dragStartX
      if abs(delta) > 5 { didDrag = true }
      if didDrag {
        let maxOffset = indicatorOffset(index: itemViews.count - 1)
        let raw = dragStartOffset + delta
        let offset = max(0, min(raw, maxOffset))
        setIndicatorOffset(offset, animated: false)
        // 文字对比度跟随滑块中心，不需要给每个 item 铺背景。
        let centerX = point.x
        let active = nearestIndex(toX: centerX, in: host)
        applyLabelColors(active: active)
      }
    case .ended:
      let target = nearestIndex(toX: point.x, in: host)
      if didDrag {
        selectionFeedback.selectionChanged()
        if target != selected {
          selected = target
          DockEventRelay.shared.send(target)
        }
      }
      applySelection(animated: true)
      DispatchQueue.main.async { [weak self] in self?.didDrag = false }
    case .cancelled, .failed:
      applySelection(animated: true)
      didDrag = false
    default:
      break
    }
  }

  /// 第 index 格对应的滑块偏移量（相邻格间距）。
  private func indicatorOffset(index: Int) -> CGFloat {
    guard itemViews.count > 1,
          let first = itemViews.first,
          let second = itemViews.dropFirst().first else { return 0 }
    let step = second.center.x - first.center.x
    return step * CGFloat(max(0, min(index, itemViews.count - 1)))
  }

  private func setIndicatorOffset(_ offset: CGFloat, animated: Bool) {
    guard let indicator = indicator else { return }
    let transform = CGAffineTransform(translationX: offset, y: 0)
    if animated {
      UIView.animate(withDuration: 0.28, delay: 0,
                     usingSpringWithDamping: 0.86, initialSpringVelocity: 0.2,
                     options: .curveEaseOut) {
        indicator.transform = transform
      }
    } else {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      indicator.transform = transform
      CATransaction.commit()
    }
  }

  private func nearestIndex(toX x: CGFloat, in view: UIView?) -> Int {
    var best = 0
    var bestDistance = CGFloat.greatestFiniteMagnitude
    for (i, item) in itemViews.enumerated() {
      let center = item.superview?.convert(item.center, to: view) ?? item.center
      let distance = abs(x - center.x)
      if distance < bestDistance {
        bestDistance = distance
        best = i
      }
    }
    return best
  }

  /// 只切换文字颜色保证对比度；item 自身不再铺背景，避免多余的一层。
  private func applyLabelColors(active: Int) {
    for (i, item) in itemViews.enumerated() {
      let label = item.subviews.first as? UILabel
      label?.textColor = textContentColor(on: i == active)
    }
  }

  private func itemColor(on: Bool) -> UIColor {
    guard on else { return .clear }
    // 选中态胶囊：对标 App Store 底部 Tab，浅灰白（日间）/ 深灰（夜间）清晰可见。
    return isDark
      ? UIColor(white: 0.28, alpha: 1)
      : UIColor(white: 0.92, alpha: 1)
  }

  private func textContentColor(on: Bool) -> UIColor {
    // 选中项用系统蓝强调色，与 App Store 一致；未选中维持次要灰。
    let accent = UIColor(red: 0, green: 0.443, blue: 0.925, alpha: 1) // #0071EC
    if isDark {
      return on ? accent : UIColor(white: 0.72, alpha: 1)
    }
    return on ? accent : UIColor(white: 0.38, alpha: 1)
  }

  private func applyTheme(animated: Bool) {
    let tint = tintColor()
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    let border = isDark
      ? UIColor.white.withAlphaComponent(0.14)
      : UIColor.white.withAlphaComponent(0.85)
    let shadow: UIColor = isDark
      ? UIColor.black.withAlphaComponent(0.34)
      : UIColor.black.withAlphaComponent(0.10)
    let changes = { [weak self] in
      guard let self = self else { return }
      // App 内主题而非系统主题决定玻璃材质，日间/夜间都必须可见。
      self.container.overrideUserInterfaceStyle = style
      self.effectView?.contentView.backgroundColor = tint
      self.indicator?.backgroundColor = self.itemColor(on: true)
      self.dockView?.layer.borderColor = border.cgColor
      self.dockView?.layer.shadowColor = shadow.cgColor
      self.applySelection(animated: false)
    }
    if animated {
      UIView.animate(withDuration: 0.26, delay: 0, options: .curveEaseInOut, animations: changes)
    } else {
      changes()
    }
  }

  private func applySelection(animated: Bool) {
    let offset = indicatorOffset(index: selected)
    setIndicatorOffset(offset, animated: animated)
    applyLabelColors(active: selected)
  }
}
