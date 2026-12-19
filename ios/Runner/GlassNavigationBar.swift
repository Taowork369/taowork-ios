import Foundation
import UIKit
import Flutter

enum GlassNavConstants {
  static let channelName = "com.taowork/glass_nav_bar"
}

/// 把原生导航栏按钮事件转发给 Flutter 的 EventChannel。
/// 与 GestaltX 的 `.toolbar { ToolbarItem(...) }` 等价，只是事件跨到 Flutter 侧处理。
final class NavEventRelay: NSObject, FlutterStreamHandler {
  static let shared = NavEventRelay()
  private var sink: FlutterEventSink?

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink) -> FlutterError? {
    sink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    sink = nil
    return nil
  }

  func send(_ action: String) {
    DispatchQueue.main.async { [weak self] in
      self?.sink?(action)
    }
  }
}

/// 容器视图：在挂到窗口后读取系统安全区，兜底校正胶囊的顶部位置。
final class GlassNavContainerView: UIView {
  var onSafeAreaChange: ((CGFloat) -> Void)?
  private var lastTop: CGFloat = -1

  override func didMoveToWindow() {
    super.didMoveToWindow()
    syncSafeArea()
  }

  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()
    syncSafeArea()
  }

  private func syncSafeArea() {
    let top = window?.safeAreaInsets.top ?? safeAreaInsets.top
    if top > 0 && abs(top - lastTop) > 0.5 {
      lastTop = top
      onSafeAreaChange?(top)
    }
  }
}

final class GlassNavigationBarFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger
  init(messenger: FlutterBinaryMessenger) { self.messenger = messenger }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64,
              arguments args: Any?) -> FlutterPlatformView {
    let params = args as? [String: Any] ?? [:]
    let topInset = CGFloat((params["topInset"] as? NSNumber)?.doubleValue ?? 0)
    return GlassNavigationBarPlatformView(
      frame: frame,
      messenger: messenger,
      title: params["title"] as? String ?? "Tao-Work",
      isDark: (params["isDark"] as? NSNumber)?.boolValue ?? false,
      busy: (params["busy"] as? NSNumber)?.boolValue ?? false,
      topInset: topInset)
  }

  func createArgsCodec() -> FlutterMessageCodec? {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

/// 原生透明玻璃导航栏（iOS 26 Liquid Glass 浮动胶囊工具栏）。
/// 只有一个悬浮玻璃表面（44pt 高胶囊，左右 16pt 边距，状态栏安全区之下 4pt）：
/// 左侧 17pt semibold 标题，右侧 44×44pt 玻璃融入的图标按钮。
/// 内容层不做玻璃：大标题由 Flutter 页面用 34pt 实色文字绘制，并允许滚动到胶囊下方。
/// iOS 26+ 使用 UIGlassEffect（regular，遵循系统深浅色/对比度/减弱透明度）；
/// 低版本降级 systemThinMaterial；Reduce Transparency 降级实色。
final class GlassNavigationBarPlatformView: NSObject, FlutterPlatformView {
  private let container: GlassNavContainerView
  private let barGlass: UIVisualEffectView
  private var barTopConstraint: NSLayoutConstraint?
  private let titleLabel = UILabel()
  private let actionButton = UIButton(type: .system)
  private let spinner = UIActivityIndicatorView(style: .medium)
  private let channel: FlutterMethodChannel

  private var isDark: Bool
  private var busy: Bool
  private var progress: CGFloat = 0

  init(frame: CGRect, messenger: FlutterBinaryMessenger,
       title: String, isDark: Bool, busy: Bool, topInset: CGFloat) {
    self.isDark = isDark
    self.busy = busy
    self.container = GlassNavContainerView(frame: frame)
    self.barGlass = GlassNavigationBarPlatformView.makeBarGlass()
    self.channel = FlutterMethodChannel(
      name: GlassNavConstants.channelName, binaryMessenger: messenger)

    super.init()

    container.backgroundColor = .clear
    container.clipsToBounds = false
    buildHierarchy(title: title, topInset: topInset)
    applyTheme(animated: false)
    applyBusy(animated: false)

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "setTitle":
        if let text = call.arguments as? String { self.setTitle(text) }
      case "setScrollProgress":
        if let value = call.arguments as? NSNumber {
          self.progress = CGFloat(value.doubleValue)
        }
      case "setTheme":
        let dark: Bool?
        if let num = call.arguments as? NSNumber {
          dark = num.boolValue
        } else {
          dark = call.arguments as? Bool
        }
        if let dark = dark, dark != self.isDark {
          self.isDark = dark
          self.applyTheme(animated: true)
        }
      case "setBusy":
        if let value = call.arguments as? NSNumber {
          self.busy = value.boolValue
          self.applyBusy(animated: true)
        }
      default:
        break
      }
      result(nil)
    }
  }

  func view() -> UIView { container }

  // MARK: - 材质

  /// 系统 Liquid Glass regular；低版本与无障碍设置分级降级。
  private static func makeBarGlass() -> UIVisualEffectView {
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

  // MARK: - 层级

  private func buildHierarchy(title: String, topInset: CGFloat) {
    // 唯一的玻璃功能层：浮动胶囊工具栏。
    barGlass.translatesAutoresizingMaskIntoConstraints = false
    barGlass.layer.cornerRadius = 26
    barGlass.layer.cornerCurve = .continuous
    barGlass.layer.borderWidth = 0.6
    barGlass.layer.shadowOpacity = 1
    barGlass.layer.shadowRadius = 18
    barGlass.layer.shadowOffset = CGSize(width: 0, height: 6)
    barGlass.clipsToBounds = true
    container.addSubview(barGlass)
    let topConstraint = barGlass.topAnchor.constraint(
      equalTo: container.topAnchor, constant: topInset + 4)
    barTopConstraint = topConstraint
    NSLayoutConstraint.activate([
      barGlass.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 16),
      barGlass.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -16),
      topConstraint,
      barGlass.heightAnchor.constraint(equalToConstant: 52),
    ])
    // 挂到窗口后以系统安全区为准再校正一次，确保胶囊始终在状态栏下方。
    container.onSafeAreaChange = { [weak self] safeTop in
      self?.barTopConstraint?.constant = safeTop + 4
    }

    titleLabel.text = title
    titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
    titleLabel.translatesAutoresizingMaskIntoConstraints = false
    titleLabel.isUserInteractionEnabled = false
    barGlass.contentView.addSubview(titleLabel)

    actionButton.translatesAutoresizingMaskIntoConstraints = false
    actionButton.addTarget(self, action: #selector(actionTapped), for: .touchUpInside)
    actionButton.addTarget(self, action: #selector(actionPressed), for: .touchDown)
    actionButton.addTarget(self, action: #selector(actionPressed), for: .touchDragEnter)
    actionButton.addTarget(
      self, action: #selector(actionReleased),
      for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    barGlass.contentView.addSubview(actionButton)

    NSLayoutConstraint.activate([
      titleLabel.leadingAnchor.constraint(equalTo: barGlass.contentView.leadingAnchor, constant: 18),
      titleLabel.centerYAnchor.constraint(equalTo: barGlass.contentView.centerYAnchor),
      titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: actionButton.leadingAnchor, constant: -6),
      actionButton.trailingAnchor.constraint(equalTo: barGlass.contentView.trailingAnchor, constant: -2),
      actionButton.centerYAnchor.constraint(equalTo: barGlass.contentView.centerYAnchor),
      actionButton.widthAnchor.constraint(equalToConstant: 44),
      actionButton.heightAnchor.constraint(equalToConstant: 44),
    ])

    spinner.translatesAutoresizingMaskIntoConstraints = false
    spinner.hidesWhenStopped = true
    barGlass.contentView.addSubview(spinner)
    NSLayoutConstraint.activate([
      spinner.centerXAnchor.constraint(equalTo: actionButton.centerXAnchor),
      spinner.centerYAnchor.constraint(equalTo: actionButton.centerYAnchor),
    ])
  }

  // MARK: - 状态

  private func setTitle(_ text: String) {
    UIView.transition(with: titleLabel, duration: 0.24,
                      options: .transitionCrossDissolve,
                      animations: { self.titleLabel.text = text })
  }

  private func applyTheme(animated: Bool) {
    let text: UIColor = isDark
      ? UIColor(white: 0.96, alpha: 1)
      : UIColor(white: 0.11, alpha: 1)
    let style: UIUserInterfaceStyle = isDark ? .dark : .light
    // 与底部 Dock 完全一致的填充、描边与阴影；染色很轻，玻璃本体仍然可见。
    let fill: UIColor = UIAccessibility.isReduceTransparencyEnabled
      ? (isDark ? UIColor(white: 0.11, alpha: 1) : UIColor.white)
      : (isDark
          ? UIColor(white: 0.10, alpha: 0.09)
          : UIColor.white.withAlphaComponent(0.05))
    let border = isDark
      ? UIColor.white.withAlphaComponent(0.14)
      : UIColor.white.withAlphaComponent(0.85)
    let shadow = isDark
      ? UIColor.black.withAlphaComponent(0.34)
      : UIColor.black.withAlphaComponent(0.10)
    let changes = {
      self.container.overrideUserInterfaceStyle = style
      self.titleLabel.textColor = text
      self.actionButton.tintColor = text
      self.spinner.color = text
      self.barGlass.contentView.backgroundColor = fill
      self.barGlass.layer.borderColor = border.cgColor
      self.barGlass.layer.shadowColor = shadow.cgColor
    }
    if animated {
      UIView.animate(withDuration: 0.26, delay: 0, options: .curveEaseInOut, animations: changes)
    } else {
      changes()
    }
    let symbol = isDark ? "sun.max.fill" : "moon.fill"
    actionButton.setImage(UIImage(systemName: symbol), for: .normal)
    actionButton.accessibilityLabel = isDark ? "切换到浅色模式" : "切换到深色模式"
  }

  private func applyBusy(animated: Bool) {
    let changes = {
      if self.busy {
        self.spinner.startAnimating()
        self.actionButton.alpha = 0
        self.actionButton.isUserInteractionEnabled = false
      } else {
        self.spinner.stopAnimating()
        self.actionButton.alpha = 1
        self.actionButton.isUserInteractionEnabled = true
      }
    }
    if animated {
      UIView.animate(withDuration: 0.2, animations: changes)
    } else {
      changes()
    }
  }

  // MARK: - 交互

  @objc private func actionTapped() {
    // 直接经 EventChannel 通知 Flutter 侧（不依赖 Dart 端 MethodCallHandler）。
    NavEventRelay.shared.send("theme")
  }

  @objc private func actionPressed() {
    UIView.animate(withDuration: 0.12, delay: 0, options: .curveEaseOut) {
      self.actionButton.transform = CGAffineTransform(scaleX: 0.88, y: 0.88)
    }
  }

  @objc private func actionReleased() {
    UIView.animate(withDuration: 0.32, delay: 0,
                   usingSpringWithDamping: 0.7, initialSpringVelocity: 0.5,
                   options: .curveEaseOut) {
      self.actionButton.transform = .identity
    }
  }
}
