import SwiftUI
import UIKit

/// 悬浮玻璃 Dock：Kumone `GlassTabBarView+iOS.swift` 的实现思路。
/// - 56pt 内容 + 2×4pt inset = 64pt 胶囊，距屏幕左右 12pt
/// - 选中胶囊可随手指拖动，实时切换 tab，松手 spring 回弹
/// - 23pt 填充 SF Symbol + 11pt semibold 标签，共用单色；选中态才上强调色
/// - iOS 26+ 用 UIGlassEffect，低版本降级 UIBlurEffect(systemMaterial)
/// 只用于悬浮功能层，符合 HIG `liquid-glass.md › The two layers`；
/// 每项 44pt+ 触控目标（`accessibility.md`）。
struct GlassDock: UIViewRepresentable {
  @Binding var selection: Int
  let titles: [String]
  let symbols: [String]
  let isDark: Bool

  func makeUIView(context: Context) -> DockView {
    let items = zip(titles, symbols).map { DockView.Item(title: $0.0, symbol: $0.1) }
    let view = DockView(items: items)
    let coordinator = context.coordinator
    view.onSelect = { [weak coordinator] index in
      coordinator?.selected = index
    }
    return view
  }

  func updateUIView(_ uiView: DockView, context: Context) {
    uiView.apply(selection: selection, isDark: isDark)
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  final class Coordinator {
    var selected: Int {
      didSet { if oldValue != selected { parent.selection = selected } }
    }
    let parent: GlassDock
    init(_ parent: GlassDock) {
      self.parent = parent
      self.selected = parent.selection
    }
  }
}

final class DockView: UIView {
  struct Item {
    let title: String
    let symbol: String
  }

  private static let contentHeight: CGFloat = 56
  private static let innerInset: CGFloat = 4

  var onSelect: ((Int) -> Void)?
  private let items: [Item]
  private let surface = UIVisualEffectView(effect: nil)
  private let pill = UIView()
  private var itemViews: [ItemView] = []
  private var current: Int = -1
  private var dark: Bool = false
  private var dragX: CGFloat?
  private var touchStartX: CGFloat?
  private let feedback = UISelectionFeedbackGenerator()

  init(items: [Item]) {
    self.items = items
    super.init(frame: .zero)
    build()
  }
  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  private func build() {
    backgroundColor = .clear

    let effect: UIVisualEffect
    if #available(iOS 26.0, *) {
      effect = UIGlassEffect()
    } else {
      effect = UIBlurEffect(style: .systemMaterial)
    }
    surface.effect = effect
    surface.layer.cornerRadius = (Self.contentHeight + Self.innerInset * 2) / 2
    surface.layer.cornerCurve = .continuous
    surface.layer.masksToBounds = true
    surface.layer.borderWidth = 0.5
    surface.layer.shadowColor = UIColor.black.cgColor
    surface.layer.shadowOpacity = 0.18
    surface.layer.shadowOffset = CGSize(width: 0, height: 6)
    surface.layer.shadowRadius = 18
    surface.translatesAutoresizingMaskIntoConstraints = false
    addSubview(surface)
    NSLayoutConstraint.activate([
      surface.topAnchor.constraint(equalTo: topAnchor),
      surface.leadingAnchor.constraint(equalTo: leadingAnchor),
      surface.trailingAnchor.constraint(equalTo: trailingAnchor),
      surface.bottomAnchor.constraint(equalTo: bottomAnchor),
    ])

    // 选中胶囊：填充 item 高度，浅色黑 7.5% / 深色白 10%（Kumone 数值）。
    pill.layer.cornerCurve = .continuous
    pill.isUserInteractionEnabled = false
    surface.contentView.addSubview(pill)

    let stack = UIStackView()
    stack.axis = .horizontal
    stack.distribution = .fillEqually
    stack.alignment = .fill
    stack.translatesAutoresizingMaskIntoConstraints = false
    surface.contentView.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: surface.contentView.topAnchor, constant: Self.innerInset),
      stack.leadingAnchor.constraint(equalTo: surface.contentView.leadingAnchor, constant: Self.innerInset),
      stack.trailingAnchor.constraint(equalTo: surface.contentView.trailingAnchor, constant: -Self.innerInset),
      stack.bottomAnchor.constraint(equalTo: surface.contentView.bottomAnchor, constant: -Self.innerInset),
    ])

    for (index, item) in items.enumerated() {
      let view = ItemView(item: item)
      view.tag = index
      itemViews.append(view)
      stack.addArrangedSubview(view)
    }
    isUserInteractionEnabled = true
    isAccessibilityElement = false
    accessibilityContainerType = .semanticGroup
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    surface.layoutIfNeeded()
    let content = contentBounds
    let cell = cellWidth
    for (index, view) in itemViews.enumerated() {
      view.frame = CGRect(x: content.minX + cell * CGFloat(index),
                          y: content.minY, width: cell, height: content.height)
    }
    layoutPill()
  }

  private var contentBounds: CGRect {
    surface.contentView.bounds.insetBy(dx: Self.innerInset, dy: Self.innerInset)
  }
  private var cellWidth: CGFloat { contentBounds.width / CGFloat(max(items.count, 1)) }

  private func layoutPill() {
    let content = contentBounds
    let cell = cellWidth
    let rest = content.minX + cell * (CGFloat(max(current, 0)) + 0.5)
    var centerX = rest
    if let dragX {
      centerX = min(max(dragX, content.minX + cell / 2), content.maxX - cell / 2)
    }
    let size = CGSize(width: max(0, cell - 8), height: Self.contentHeight)
    pill.bounds = CGRect(origin: .zero, size: size)
    pill.center = CGPoint(x: centerX, y: content.midY)
    pill.layer.cornerRadius = size.height / 2
  }

  func apply(selection: Int, isDark: Bool) {
    let themeChanged = isDark != dark
    dark = isDark
    current = selection
    surface.layer.borderColor = (isDark
      ? UIColor.white.withAlphaComponent(0.12)
      : UIColor.black.withAlphaComponent(0.06)).cgColor
    pill.backgroundColor = isDark
      ? UIColor.white.withAlphaComponent(0.10)
      : UIColor.black.withAlphaComponent(0.075)

    for (index, view) in itemViews.enumerated() {
      view.applySelected(index == selection, isDark: isDark)
    }
    if themeChanged {
      layoutPill()
    } else {
      settle()
    }
  }

  // MARK: - 拖拽跟手

  private func index(at x: CGFloat) -> Int {
    min(max(Int((x - contentBounds.minX) / cellWidth), 0), items.count - 1)
  }
  private func pointX(_ touch: UITouch) -> CGFloat {
    touch.location(in: surface.contentView).x
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let t = touches.first else { return }
    touchStartX = pointX(t)
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let t = touches.first, let start = touchStartX else { return }
    let x = pointX(t)
    // 位移超过 8pt 才认定为拖拽，纯点击走 touchesEnded 的滑动分支。
    if dragX == nil, abs(x - start) < 8 { return }
    dragX = x
    let idx = index(at: x)
    if idx != current {
      current = idx
      feedback.selectionChanged()
      onSelect?(idx)
      for (i, view) in itemViews.enumerated() { view.applySelected(i == idx, isDark: dark) }
    }
    layoutPill()
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    defer { touchStartX = nil }
    guard let t = touches.first, touchStartX != nil else { return }
    let idx = index(at: pointX(t))
    if dragX != nil {
      dragX = nil
      if idx != current { current = idx; onSelect?(idx) }
      settle()
    } else if idx != current {
      current = idx
      onSelect?(idx)
      for (i, view) in itemViews.enumerated() { view.applySelected(i == idx, isDark: dark) }
      settle()
    }
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    touchStartX = nil
    if dragX != nil { dragX = nil; settle() }
  }

  private func settle() {
    UIView.animate(
      withDuration: DesignToken.Motion.smooth, delay: 0,
      usingSpringWithDamping: CGFloat(DesignToken.Motion.springDamping),
      initialSpringVelocity: 0.2, options: [.curveEaseInOut],
      animations: { self.layoutPill() }
    )
  }

  // MARK: - 单项：填充图标 + 标签

  private final class ItemView: UIView {
    let item: Item
    private let iconView = UIImageView()
    private let label = UILabel()

    init(item: Item) {
      self.item = item
      super.init(frame: .zero)
      isUserInteractionEnabled = false

      let config = UIImage.SymbolConfiguration(pointSize: 23, weight: .semibold)
      let filled = UIImage(systemName: item.symbol + ".fill", withConfiguration: config)
      iconView.image = filled ?? UIImage(systemName: item.symbol, withConfiguration: config)
      iconView.contentMode = .center

      label.text = item.title
      label.font = .systemFont(ofSize: DesignToken.Typography.caption, weight: .semibold)
      label.textAlignment = .center

      let stack = UIStackView(arrangedSubviews: [iconView, label])
      stack.axis = .vertical
      stack.alignment = .center
      stack.spacing = 3
      stack.translatesAutoresizingMaskIntoConstraints = false
      addSubview(stack)
      NSLayoutConstraint.activate([
        stack.centerXAnchor.constraint(equalTo: centerXAnchor),
        stack.centerYAnchor.constraint(equalTo: centerYAnchor),
        stack.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor),
        stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
      ])

      isAccessibilityElement = true
      accessibilityLabel = item.title
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func applySelected(_ selected: Bool, isDark: Bool) {
      let color: UIColor = selected
        ? UIColor(red: 0, green: 0.478, blue: 1.0, alpha: 1)
        : (isDark
            ? UIColor.white.withAlphaComponent(0.62)
            : UIColor.black.withAlphaComponent(0.56))
      iconView.tintColor = color
      label.textColor = color
      accessibilityTraits = selected ? [.button, .selected] : .button
    }
  }
}
