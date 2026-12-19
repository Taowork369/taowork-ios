import SwiftUI
import UIKit

/// 原生玻璃 Dock：iOS 26+ 用 UIGlassEffect，低版本降级 UIBlurEffect(systemMaterial)。
/// 只用于悬浮功能层（tab bar），符合 Apple HIG 的两层模型；选中态是 Apple 式胶囊。
struct GlassDock: UIViewRepresentable {
  @Binding var selection: Int
  let titles: [String]
  let isDark: Bool

  func makeUIView(context: Context) -> DockView {
    let view = DockView(titles: titles)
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
  var onSelect: ((Int) -> Void)?
  private let titles: [String]
  private var effectView: UIVisualEffectView?
  private var indicator: UIView?
  private var itemViews: [UILabel] = []
  private var current: Int = -1
  private var dark: Bool = false
  private let feedback = UISelectionFeedbackGenerator()

  init(titles: [String]) {
    self.titles = titles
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
    let ev = UIVisualEffectView(effect: effect)
    ev.layer.cornerRadius = 26
    ev.layer.masksToBounds = true
    ev.layer.borderWidth = 0.5
    ev.layer.shadowColor = UIColor.black.cgColor
    ev.layer.shadowOpacity = 0.16
    ev.layer.shadowOffset = CGSize(width: 0, height: 6)
    ev.layer.shadowRadius = 18
    ev.translatesAutoresizingMaskIntoConstraints = false
    addSubview(ev)
    effectView = ev

    NSLayoutConstraint.activate([
      ev.topAnchor.constraint(equalTo: topAnchor),
      ev.leadingAnchor.constraint(equalTo: leadingAnchor),
      ev.trailingAnchor.constraint(equalTo: trailingAnchor),
      ev.bottomAnchor.constraint(equalTo: bottomAnchor),
      ev.heightAnchor.constraint(equalToConstant: 56),
    ])

    let indicatorView = UIView()
    indicatorView.layer.cornerRadius = 20
    indicatorView.translatesAutoresizingMaskIntoConstraints = false
    ev.contentView.addSubview(indicatorView)
    indicator = indicatorView

    let stack = UIStackView()
    stack.axis = .horizontal
    stack.distribution = .fillEqually
    stack.alignment = .fill
    stack.translatesAutoresizingMaskIntoConstraints = false
    ev.contentView.addSubview(stack)
    NSLayoutConstraint.activate([
      stack.topAnchor.constraint(equalTo: ev.contentView.topAnchor, constant: 4),
      stack.leadingAnchor.constraint(equalTo: ev.contentView.leadingAnchor, constant: 4),
      stack.trailingAnchor.constraint(equalTo: ev.contentView.trailingAnchor, constant: -4),
      stack.bottomAnchor.constraint(equalTo: ev.contentView.bottomAnchor, constant: -4),
    ])

    for (index, title) in titles.enumerated() {
      let item = UILabel()
      item.text = title
      item.textAlignment = .center
      item.font = .systemFont(ofSize: 15, weight: .medium)
      item.isUserInteractionEnabled = true
      item.tag = index
      let tap = UITapGestureRecognizer(target: self, action: #selector(tapItem(_:)))
      item.addGestureRecognizer(tap)
      stack.addArrangedSubview(item)
      itemViews.append(item)
    }
  }

  @objc private func tapItem(_ sender: UITapGestureRecognizer) {
    guard let tag = sender.view?.tag else { return }
    feedback.selectionChanged()
    onSelect?(tag)
  }

  func apply(selection: Int, isDark: Bool) {
    let themeChanged = isDark != dark
    dark = isDark
    current = selection

    for (index, item) in itemViews.enumerated() {
      let selected = index == selection
      item.textColor = selected
        ? UIColor(red: 0, green: 0.443, blue: 0.894, alpha: 1)
        : (isDark ? UIColor.white.withAlphaComponent(0.62) : UIColor.black.withAlphaComponent(0.56))
      item.font = .systemFont(ofSize: 15, weight: selected ? .semibold : .medium)
    }

    guard let indicator = indicator,
          itemViews.indices.contains(selection) else { return }
    let selectedItem = itemViews[selection]
    effectView?.layer.borderColor = (isDark ? UIColor.white.withAlphaComponent(0.12) : UIColor.black.withAlphaComponent(0.06)).cgColor
    indicator.backgroundColor = (isDark ? UIColor.white.withAlphaComponent(0.14) : UIColor.white.withAlphaComponent(0.85))

    if themeChanged {
      indicator.frame = convertingFrame(of: selectedItem)
    } else {
      UIView.animate(withDuration: 0.32, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0.2, options: [.curveEaseInOut], animations: {
        indicator.frame = self.convertingFrame(of: selectedItem)
      })
    }
  }

  private func convertingFrame(of item: UIView) -> CGRect {
    guard let content = effectView?.contentView else { return .zero }
    let rect = content.convert(item.frame, from: item.superview)
    return rect.insetBy(dx: 6, dy: 4)
  }
}
