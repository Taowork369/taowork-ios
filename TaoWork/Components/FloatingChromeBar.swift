import SwiftUI
import UIKit

/// 统一悬浮 chrome：mini player 与 Dock 是**同一个玻璃容器**里的两种连续形态。
///
/// 借鉴 Kumone（单 material capsule / sliding pill）与 MarcoMovie
/// （`updateScrollCollapseProgress` 逐帧跟手 + `settleCollapseProgress` 单次 spring 落位、
///  `UIGlassContainerEffect.spacing` 10pt→0pt 光学融合）。
/// 关键差异于旧实现：不再有 `MiniPlayer / GlassDock / CompactDock` 三套组件硬切，
/// 出现、消失、展开、紧凑全部是同一个 UIView 上的 frame / alpha / transform 插值。
struct FloatingChromeBar: UIViewRepresentable {
  @EnvironmentObject var chrome: AppChrome
  @EnvironmentObject var theme: AppTheme
  @Binding var selection: Int

  let titles: [String]
  let symbols: [String]
  /// TV 板块内嵌的 dock：主悬浮 chrome 被 mmDock 隐藏，这里强制可见且不响应隐藏通知。
  var forceVisible: Bool = false

  func makeUIView(context: Context) -> FloatingChromeView {
    let view = FloatingChromeView(
      titles: titles, symbols: symbols,
      isDark: theme.isDark,
      progress: forceVisible ? 0 : chrome.collapseProgress,
      visibility: forceVisible ? 0 : chrome.chromeVisibility,
      forceVisible: forceVisible
    )
    view.onSelect = { [weak coordinator = context.coordinator] index in
      coordinator?.selected = index
    }
    view.onPlayToggle = { [weak coordinator = context.coordinator] in
      coordinator?.playing.toggle()
    }
    return view
  }

  func updateUIView(_ uiView: FloatingChromeView, context: Context) {
    uiView.apply(selection: selection, isDark: theme.isDark, playing: context.coordinator.playing)
  }

  func makeCoordinator() -> Coordinator { Coordinator(self) }

  final class Coordinator {
    var selected: Int {
      didSet { if oldValue != selected { parent.selection = selected } }
    }
    var playing = false
    let parent: FloatingChromeBar
    init(_ parent: FloatingChromeBar) {
      self.parent = parent
      self.selected = parent.selection
    }
  }
}

// MARK: - UIKit 实现

final class FloatingChromeView: UIView {
  /// 外层固定高度（SwiftUI 侧 .frame(height:)）。内部玻璃体底部对齐，随 progress 收缩。
  static let totalHeight: CGFloat = 78
  private static let expandedSurface: CGFloat = 64
  private static let compactSurface: CGFloat = 52
  // mini player 已按要求移除：Dock 独占同一块玻璃容器（mm 竖屏 Dock 为 62pt，这里保持 64pt）。
  private static let expandedMini: CGFloat = 0
  private static let compactMini: CGFloat = 0
  private static let expandedDock: CGFloat = 64
  private static let compactDock: CGFloat = 52
  private static let expandedGap: CGFloat = 0
  private static let compactGap: CGFloat = 0
  private static let glassSpacing: CGFloat = 10

  var onSelect: ((Int) -> Void)?
  var onPlayToggle: (() -> Void)?

  private let titles: [String]
  private let symbols: [String]
  private var isDark: Bool
  private var collapse: CGFloat
  private var visibility: CGFloat
  private var selected: Int = 0
  private var playing = false
  /// TV 板块内嵌：忽略全局 chrome 的隐藏通知，始终可见。
  private let forceVisible: Bool

  /// iOS 26：容器玻璃 + 两个子玻璃，spacing 从 10pt 插值到 0pt，实现真正光学融合。
  private let backdrop = UIVisualEffectView(effect: nil)
  private let miniSurface = UIVisualEffectView(effect: nil)
  private let dockSurface = UIVisualEffectView(effect: nil)
  /// 以 UIVisualEffect  existential 存储，避免在类级别暴露 iOS 26 类型可用性。
  private var containerEffect: UIVisualEffect?
  /// iOS 15–25：单个 systemMaterial + 烟色底，两行仍是同一块表面。
  private let smokedFill = UIView()

  private let miniRow = UIView()
  private let coverBox = UIView()
  private let coverGradient = CAGradientLayer()
  private let coverNote = UIImageView()
  private let titleLabel = UILabel()
  private let subLabel = UILabel()
  private let playButton = UIButton(type: .system)
  private let nextButton = UIButton(type: .system)

  private let dockRow = UIView()
  private let pill = UIView()
  private var itemViews: [DockItemView] = []
  private var dragX: CGFloat?
  private var touchStartX: CGFloat?
  private let feedback = UISelectionFeedbackGenerator()

  private var settleAnimator: UIViewPropertyAnimator?
  private var visibilityAnimator: UIViewPropertyAnimator?
  private var observers: [NSObjectProtocol] = []

  init(titles: [String], symbols: [String], isDark: Bool,
       progress: CGFloat, visibility: CGFloat, forceVisible: Bool = false) {
    self.titles = titles
    self.symbols = symbols
    self.isDark = isDark
    self.forceVisible = forceVisible
    self.collapse = max(0, min(progress, 1))
    self.visibility = forceVisible ? 0 : max(0, min(visibility, 1))
    super.init(frame: .zero)
    build()
    observeChrome()
    applyGeometry()
    applyVisibility(animated: false)
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  deinit {
    observers.forEach { NotificationCenter.default.removeObserver($0) }
  }

  // MARK: - 构建

  private func build() {
    backgroundColor = .clear
    isUserInteractionEnabled = true

    // 玻璃背板：iOS 26 用容器玻璃，低版本（或 Reduce Transparency）用 systemMaterial + 烟色底。
    // 数值取自 MarcoMovie `AdaptiveGlassView`：obsidian smoked tint rgba(0.05,0.06,0.09,0.44)。
    applyMaterial()
    backdrop.layer.cornerCurve = .continuous
    backdrop.layer.masksToBounds = true
    backdrop.layer.borderWidth = 0.5
    addSubview(backdrop)

    // mini player 行
    coverBox.layer.cornerCurve = .continuous
    coverBox.layer.cornerRadius = 8
    coverBox.layer.masksToBounds = true
    coverGradient.startPoint = CGPoint(x: 0, y: 0)
    coverGradient.endPoint = CGPoint(x: 1, y: 1)
    coverGradient.frame = CGRect(x: 0, y: 0, width: 38, height: 38)
    coverBox.layer.insertSublayer(coverGradient, at: 0)
    applyCoverGradient()
    coverNote.image = UIImage(systemName: "music.note")
    coverNote.tintColor = .white
    coverNote.contentMode = .center
    coverNote.frame = CGRect(x: 0, y: 0, width: 38, height: 38)
    coverBox.addSubview(coverNote)

    titleLabel.text = "暂未播放"
    titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
    titleLabel.lineBreakMode = .byTruncatingTail
    subLabel.text = "点击播放 · 占位"
    subLabel.font = .systemFont(ofSize: 11, weight: .medium)

    playButton.setImage(UIImage(systemName: "play.fill"), for: .normal)
    playButton.tintColor = .white
    playButton.backgroundColor = UIColor(red: 0, green: 0.478, blue: 1, alpha: 1)
    playButton.layer.cornerRadius = 17
    playButton.layer.cornerCurve = .continuous
    playButton.addTarget(self, action: #selector(togglePlay), for: .touchUpInside)
    playButton.accessibilityLabel = "播放"

    nextButton.setImage(UIImage(systemName: "forward.fill"), for: .normal)
    nextButton.tintColor = isDark ? .white : UIColor(white: 0.2, alpha: 1)
    nextButton.addTarget(self, action: #selector(nextTrack), for: .touchUpInside)
    nextButton.accessibilityLabel = "下一首"

    [coverBox, titleLabel, subLabel, nextButton, playButton].forEach { miniRow.addSubview($0) }
    miniRow.isHidden = true  // 首页 mini player 已删除，视图保留仅为容器几何兼容

    // Dock 行
    pill.layer.cornerCurve = .continuous
    pill.isUserInteractionEnabled = false
    dockRow.addSubview(pill)
    for (index, title) in titles.enumerated() {
      let item = DockItemView(title: title, symbol: symbols[index])
      itemViews.append(item)
      dockRow.addSubview(item)
    }
    let dockTap = UITapGestureRecognizer(target: self, action: #selector(expandMini))
    dockTap.cancelsTouchesInView = false
    dockTap.delegate = self
    dockRow.addGestureRecognizer(dockTap)

    backdrop.contentView.addSubview(miniRow)
    backdrop.contentView.addSubview(dockRow)
    applyTheme()
  }

  /// 构建或重建玻璃材质。build 与日夜切换都走这里，保证深浅色一致。
  /// 借鉴 MarcoMovie `AdaptiveGlassView`：iOS 26 用 UIGlassEffect，深浅色不同 tint；
  /// iOS 15–25 用 systemMaterial + 烟色底，颜色由 `applyGeometry` 按 isDark 每帧写入。
  private func applyMaterial() {
    let reduce = UIAccessibility.isReduceTransparencyEnabled
    if #available(iOS 26.0, *), !reduce {
      // 日间用浅色烟色、夜间用黑曜石烟色，二者都保持玻璃通透。
      let tint: UIColor = isDark
        ? UIColor(red: 0.05, green: 0.06, blue: 0.09, alpha: 0.44)
        : UIColor.white.withAlphaComponent(0.30)
      if containerEffect == nil {
        let effect = UIGlassContainerEffect()
        effect.spacing = Self.glassSpacing
        containerEffect = effect
        backdrop.effect = effect
      }
      let miniGlass = UIGlassEffect(style: .clear)
      miniGlass.tintColor = tint
      let dockGlass = UIGlassEffect(style: .clear)
      dockGlass.tintColor = tint
      miniSurface.effect = miniGlass
      dockSurface.effect = dockGlass
      if miniSurface.superview == nil { backdrop.contentView.addSubview(miniSurface) }
      if dockSurface.superview == nil { backdrop.contentView.addSubview(dockSurface) }
      smokedFill.removeFromSuperview()
    } else {
      // 降级：单块 systemMaterial + 烟色底。深浅色由 applyGeometry 写入 smokedFill。
      containerEffect = nil
      backdrop.effect = UIBlurEffect(style: .systemMaterial)
      miniSurface.removeFromSuperview()
      dockSurface.removeFromSuperview()
      if smokedFill.superview == nil { backdrop.contentView.addSubview(smokedFill) }
    }
  }

  // MARK: - 通知：滚动跟手 / spring 落位 / 二级页隐藏

  private func observeChrome() {
    let center = NotificationCenter.default
    observers.append(center.addObserver(
      forName: .chromeProgressDidChange, object: AppChrome.shared, queue: .main
    ) { [weak self] note in
      guard let self, let p = note.userInfo?["progress"] as? CGFloat else { return }
      self.updateScrollCollapseProgress(p)
    })
    observers.append(center.addObserver(
      forName: .chromeSettleRequest, object: AppChrome.shared, queue: .main
    ) { [weak self] note in
      guard let self, let p = note.userInfo?["progress"] as? CGFloat else { return }
      self.settleCollapseProgress(p)
    })
    if !forceVisible {
      observers.append(center.addObserver(
        forName: .chromeVisibilityDidChange, object: AppChrome.shared, queue: .main
      ) { [weak self] note in
        guard let self, let v = note.userInfo?["visibility"] as? CGFloat else { return }
        self.applyVisibility(v, animated: true)
      })
    }
  }

  /// 逐帧跟手：禁用隐式动画，直接改 GPU 属性（transform / alpha / frame）。
  func updateScrollCollapseProgress(_ raw: CGFloat) {
    let p = max(0, min(raw, 1))
    if let anim = settleAnimator { anim.stopAnimation(true); settleAnimator = nil }
    guard abs(p - collapse) >= 0.001 else { return }
    collapse = p
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    applyGeometry()
    CATransaction.commit()
  }

  /// 滚动结束：单个 spring 动画落位，与 MarcoMovie 的 0.26 / 0.88 一致。
  func settleCollapseProgress(_ raw: CGFloat) {
    let target = max(0, min(raw, 1))
    if let anim = settleAnimator { anim.stopAnimation(true); settleAnimator = nil }
    guard window != nil else { collapse = target; applyGeometry(); return }
    guard abs(target - collapse) >= 0.004 else { collapse = target; applyGeometry(); return }
    collapse = target
    let animator = UIViewPropertyAnimator(duration: 0.26, dampingRatio: 0.88) { [weak self] in
      self?.applyGeometry()
    }
    animator.isUserInteractionEnabled = true
    animator.addCompletion { [weak self] position in
      guard position == .end else { return }
      self?.settleAnimator = nil
    }
    settleAnimator = animator
    animator.startAnimation()
  }

  /// 二级页进入/退出：整块 chrome 平滑下移淡出，而不是从视图树里硬切。
  func applyVisibility(_ value: CGFloat, animated: Bool) {
    let target = max(0, min(value, 1))
    if let anim = visibilityAnimator { anim.stopAnimation(true); visibilityAnimator = nil }
    guard animated, window != nil, !UIAccessibility.isReduceMotionEnabled else {
      visibility = target
      applyVisibilityTransform()
      return
    }
    visibility = target
    let animator = UIViewPropertyAnimator(duration: 0.32, dampingRatio: 0.86) { [weak self] in
      self?.applyVisibilityTransform()
    }
    animator.isUserInteractionEnabled = true
    visibilityAnimator = animator
    animator.startAnimation()
  }

  func applyVisibility(animated: Bool) { applyVisibility(visibility, animated: animated) }

  private func applyVisibilityTransform() {
    let v = visibility
    let distance = Self.expandedSurface + 32
    transform = CGAffineTransform(translationX: 0, y: v * distance)
      .scaledBy(x: 1 - 0.05 * v, y: 1 - 0.05 * v)
    alpha = 1 - v
    isUserInteractionEnabled = v < 0.6
  }

  // MARK: - 外部状态

  func apply(selection: Int, isDark: Bool, playing: Bool) {
    let selectionChanged = selection != self.selected
    let themeChanged = isDark != self.isDark
    let playingChanged = playing != self.playing
    self.selected = selection
    self.isDark = isDark
    self.playing = playing
    if themeChanged { applyTheme() }
    if playingChanged { applyPlayIcon() }
    if selectionChanged || themeChanged { applyGeometry() }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    applyGeometry()
    applyVisibilityTransform()
  }

  // MARK: - 几何：一个 progress 驱动全部形态

  private func applyGeometry() {
    guard bounds.width > 1 else { return }
    let p = collapse
    let w = bounds.width
    let surfaceH = Self.expandedSurface + (Self.compactSurface - Self.expandedSurface) * p
    let miniH = Self.expandedMini + (Self.compactMini - Self.expandedMini) * p
    let dockH = Self.expandedDock + (Self.compactDock - Self.expandedDock) * p
    let gap = Self.expandedGap + (Self.compactGap - Self.expandedGap) * p
    let top = Self.totalHeight - surfaceH
    let inset: CGFloat = 6 - 2 * p

    backdrop.frame = CGRect(x: 0, y: top, width: w, height: surfaceH)
    backdrop.layer.cornerRadius = surfaceH / 2
    backdrop.layer.borderColor = (isDark
      ? UIColor.white.withAlphaComponent(0.12)
      : UIColor.black.withAlphaComponent(0.06)).cgColor
    smokedFill.frame = backdrop.contentView.bounds
    smokedFill.layer.cornerRadius = surfaceH / 2
    smokedFill.backgroundColor = isDark
      ? UIColor(white: 0.08, alpha: 0.42)
      : UIColor.white.withAlphaComponent(0.34)

    // iOS 26：间距 10→0，两个玻璃体光学融合；低版本只有一块背板，无需子表面。
    if #available(iOS 26.0, *) {
      (containerEffect as? UIGlassContainerEffect)?.spacing = max(0, Self.glassSpacing * (1 - p))
      miniSurface.isHidden = true
      dockSurface.frame = CGRect(x: inset, y: miniH + gap, width: w - inset * 2, height: dockH)
      dockSurface.layer.cornerRadius = dockH / 2
      dockSurface.layer.cornerCurve = .continuous
    }

    let rowW = w - inset * 2
    miniRow.frame = CGRect(x: inset, y: 0, width: rowW, height: miniH)
    dockRow.frame = CGRect(x: inset, y: miniH + gap, width: rowW, height: dockH)

    // mini player 内容
    let coverSide = 38 - 8 * p
    coverBox.frame = CGRect(x: 7, y: (miniH - coverSide) / 2, width: coverSide, height: coverSide)
    coverBox.layer.cornerRadius = 8 - 2 * p
    coverNote.transform = CGAffineTransform(scaleX: coverSide / 38, y: coverSide / 38)
    let textX = coverBox.frame.maxX + 10
    let textW = max(40, rowW - textX - 84)
    titleLabel.frame = CGRect(x: textX, y: (miniH - 34) / 2, width: textW, height: 18)
    subLabel.frame = CGRect(x: textX, y: titleLabel.frame.maxY + 1, width: textW, height: 14)
    subLabel.alpha = 1 - 0.7 * p

    let playSide = 34 - 4 * p
    let playX = rowW - 8 - playSide - (1 - p) * 38
    playButton.frame = CGRect(x: playX, y: (miniH - playSide) / 2, width: playSide, height: playSide)
    playButton.layer.cornerRadius = playSide / 2
    nextButton.frame = CGRect(x: rowW - 8 - 34, y: (miniH - 34) / 2, width: 34, height: 34)
    nextButton.alpha = 1 - p

    // Dock 内容：sliding pill + 图标/标签，标签随 collapse 淡出。
    let cell = rowW / CGFloat(max(itemViews.count, 1))
    for (index, item) in itemViews.enumerated() {
      item.frame = CGRect(x: cell * CGFloat(index), y: 0, width: cell, height: dockH)
      item.applySelected(index == selected, isDark: isDark, collapse: p)
    }
    let pillInset: CGFloat = 4 - 2 * p
    let pillX = cell * CGFloat(max(selected, 0)) + pillInset
    let pillW = max(20, cell - pillInset * 2)
    var pillCenterX = pillX + pillW / 2
    if let dragX { pillCenterX = min(max(dragX, cell / 2), rowW - cell / 2) }
    pill.bounds = CGRect(x: 0, y: 0, width: pillW, height: dockH - pillInset * 2)
    pill.center = CGPoint(x: pillCenterX, y: dockH / 2)
    pill.layer.cornerRadius = pill.bounds.height / 2
    pill.backgroundColor = isDark
      ? UIColor.white.withAlphaComponent(0.10)
      : UIColor.black.withAlphaComponent(0.075)
  }

  private func applyCoverGradient() {
    coverGradient.colors = isDark
      ? [UIColor(red: 0.36, green: 0.28, blue: 0.52, alpha: 1).cgColor,
         UIColor(red: 0.20, green: 0.34, blue: 0.48, alpha: 1).cgColor]
      : [UIColor(red: 0.62, green: 0.55, blue: 0.78, alpha: 1).cgColor,
         UIColor(red: 0.40, green: 0.58, blue: 0.70, alpha: 1).cgColor]
  }

  private func applyTheme() {
    // 日夜切换：材质（iOS 26 玻璃 tint / 低版本烟色底）、封面渐变、按钮与图标色都要重算。
    applyMaterial()
    applyCoverGradient()
    nextButton.tintColor = isDark ? .white : UIColor(white: 0.2, alpha: 1)
    for item in itemViews { item.applySelected(item.isSelected, isDark: isDark, collapse: collapse) }
    applyGeometry()
  }

  private func applyPlayIcon() {
    let name = playing ? "pause.fill" : "play.fill"
    playButton.setImage(UIImage(systemName: name), for: .normal)
    playButton.accessibilityLabel = playing ? "暂停" : "播放"
  }

  // MARK: - 交互

  @objc private func togglePlay() {
    playing.toggle()
    applyPlayIcon()
    onPlayToggle?()
  }

  @objc private func nextTrack() {
    // 占位：接入真实播放队列时在此切下一集。
    feedback.selectionChanged()
  }

  @objc private func expandMini() {
    // 点紧凑态任意位置回到展开态；与 AppChrome.dockCompact setter 同一路径。
    AppChrome.shared.dockCompact = false
  }

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let t = touches.first else { return }
    let local = t.location(in: dockRow)
    guard dockRow.point(inside: local, with: event) else { touchStartX = nil; return }
    touchStartX = local.x
  }

  override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
    guard let t = touches.first, let start = touchStartX else { return }
    let x = t.location(in: dockRow).x
    if dragX == nil, abs(x - start) < 8 { return }
    dragX = x
    let cell = dockRow.bounds.width / CGFloat(max(itemViews.count, 1))
    let index = min(max(Int(x / max(cell, 1)), 0), itemViews.count - 1)
    if index != selected {
      selected = index
      feedback.selectionChanged()
      onSelect?(index)
      applyGeometry()
    }
  }

  override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
    defer { touchStartX = nil }
    guard let t = touches.first, touchStartX != nil else { return }
    let local = t.location(in: dockRow)
    let wasDragging = dragX != nil
    // 纯点击必须落在 Dock 行内；拖拽结束允许手指所在位置略微越界。
    guard wasDragging || dockRow.point(inside: local, with: event) else { return }
    let cell = dockRow.bounds.width / CGFloat(max(itemViews.count, 1))
    let index = min(max(Int(local.x / max(cell, 1)), 0), itemViews.count - 1)
    if index != selected {
      selected = index
      feedback.selectionChanged()
      onSelect?(index)
    }
    dragX = nil
    applyGeometry()
  }

  override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
    touchStartX = nil
    if dragX != nil { dragX = nil; applyGeometry() }
  }
}

extension FloatingChromeView: UIGestureRecognizerDelegate {
  func gestureRecognizer(
    _ gestureRecognizer: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
  ) -> Bool { true }
}

// MARK: - 单个 tab

private final class DockItemView: UIView {
  let title: String
  let symbol: String
  private let icon = UIImageView()
  private let label = UILabel()
  private(set) var isSelected = false

  init(title: String, symbol: String) {
    self.title = title
    self.symbol = symbol
    super.init(frame: .zero)
    isUserInteractionEnabled = false
    icon.contentMode = .center
    label.text = title
    label.font = .systemFont(ofSize: 11, weight: .semibold)
    label.textAlignment = .center
    label.lineBreakMode = .byTruncatingTail
    addSubview(icon)
    addSubview(label)
    isAccessibilityElement = true
    accessibilityLabel = title
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

  func applySelected(_ selected: Bool, isDark: Bool, collapse: CGFloat) {
    isSelected = selected
    let color: UIColor = selected
      ? UIColor(red: 0, green: 0.478, blue: 1, alpha: 1)
      : (isDark ? UIColor.white.withAlphaComponent(0.62) : UIColor.black.withAlphaComponent(0.56))
    let config = UIImage.SymbolConfiguration(pointSize: 23, weight: .semibold)
    let filled = UIImage(systemName: symbol + ".fill", withConfiguration: config)
    icon.image = (filled ?? UIImage(systemName: symbol, withConfiguration: config))?
      .withRenderingMode(.alwaysTemplate)
    icon.tintColor = color
    label.textColor = color
    label.alpha = 1 - collapse * 0.96
    let iconSide: CGFloat = 26
    icon.frame = CGRect(x: (bounds.width - iconSide) / 2,
                        y: (bounds.height - 34) / 2 - 2,
                        width: iconSide, height: iconSide)
    label.frame = CGRect(x: 0, y: icon.frame.maxY + 2, width: bounds.width, height: 14)
    accessibilityTraits = selected ? [.button, .selected] : .button
  }
}
