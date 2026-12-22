// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Android-Aligned Persistent Editorial Top Bar for Dynamic Pill Mode

import MarcoIOSCore
import UIKit

/// Descriptor for a single segment inside the unified frosted top-right action capsule on
/// Live (`直播`) and Library (`我的`) when Dynamic Pill mode is active.
public struct MarcoEditorialTopAction: Sendable {
    public let id: String
    public let title: String
    public let symbolName: String
    public let accentHighlight: Bool
    public let onTap: @MainActor () -> Void

    public init(
        id: String,
        title: String,
        symbolName: String,
        accentHighlight: Bool = false,
        onTap: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.symbolName = symbolName
        self.accentHighlight = accentHighlight
        self.onTap = onTap
    }
}

/// Persistent editorial top bar mounted on compact/bottom-dock devices when `IosBottomDockStyle.dynamicPill`
/// is active — faithfully matching Android's `MobileEditorialChrome.PersistentTopBarView` in pure UIKit:
///
/// - **Left**: Editorial 3-module tab strip (`发现 · 直播 · 我的`) with spring-gliding rounded underline
///   indicator + optional compact violet `隐私` exit chip when Privacy Space is unlocked.
/// - **Right (Home)**: Borderless official `BrandHorizontalDark` / `BrandHorizontalLight` wordmark
///   (tap opens consolidated Source / Depot / Config hub; long-press enters/exits Privacy Space).
/// - **Right (Live / Library)**: Unified frosted pill action capsule matching the bottom Dynamic Pill material.
public final class MarcoEditorialTopBarView: UIView {
    public static let contentHeight: CGFloat = 46.0
    public static let primarySections: [AppSection] = [.home, .live, .library]

    private static let tabTitles: [AppSection: String] = [
        .home: "发现",
        .live: "直播",
        .library: "我的",
    ]

    // MARK: - Callbacks

    public var onSelectSection: ((AppSection) -> Void)?
    public var onTapBrandHub: (() -> Void)?
    public var onLongPressBrandHub: (() -> Void)?
    public var onTapExitPrivacy: (() -> Void)?

    // MARK: - Public State

    public private(set) var selectedSection: AppSection = .home
    public private(set) var isOverDarkHero: Bool = true
    public private(set) var isContentScrolled: Bool = false

    // MARK: - Testing Hooks

    public var tabButtonsForTesting: [UIButton] { tabButtons }
    public var brandHubContainerForTesting: UIView { brandHubButton }
    public var usesBorderlessBrandWordmarkForTesting: Bool {
        !brandHubButton.isHidden && brandWordmarkImageView.image != nil
    }

    // MARK: - Subviews

    private let backdropBlurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let backdropScrimGradientLayer = CAGradientLayer()
    private let backdropBlurMaskLayer = CAGradientLayer()
    private let backdropGradientLayer = CAGradientLayer()
    private let contentRow = UIView()

    private let tabsContainer = UIView()
    private var tabButtons: [UIButton] = []
    private let underlineIndicatorView = UIView()
    private let privacyExitButton = UIButton(type: .custom)
    private let privacyGradientLayer = CAGradientLayer()

    private let rightHostView = UIView()
    private let brandHubButton = UIButton(type: .custom)
    private let brandWordmarkImageView = UIImageView()

    private let actionCapsuleView = UIView()
    private let actionCapsuleBlurView = UIVisualEffectView(effect: nil)
    private let actionCapsuleStack = UIStackView()
    private var currentActions: [MarcoEditorialTopAction] = []
    private var actionSegmentButtons: [UIButton] = []
    private var actionDividerViews: [UIView] = []
    private var showsBrandHub: Bool = true

    private var indicatorCenterXConstraint: NSLayoutConstraint?
    private var compactRowConstraints: [NSLayoutConstraint] = []
    private var duoRowConstraints: [NSLayoutConstraint] = []
    private var duoRowCenterYConstraint: NSLayoutConstraint?
    private var duoRowLeadingConstraint: NSLayoutConstraint?
    private var duoRowTrailingConstraint: NSLayoutConstraint?
    private var isDuoHeaderLayoutActive: Bool = false

    public var isDuoHeaderLayoutActiveForTesting: Bool { isDuoHeaderLayoutActive }

    // MARK: - Init

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupHierarchy()
        applyPolarityAndTypography(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            applyPolarityAndTypography(animated: false)
        }
    }

    // MARK: - Hierarchy

    private func setupHierarchy() {
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        accessibilityIdentifier = "marco.editorial_top_bar"

        // Progressive borderless frosted blur shield (exact same 4-stop feather mask as Classic Home)
        // Extends 32pt below bottomAnchor so there is NEVER a solid block or visible cutoff line.
        backdropBlurView.translatesAutoresizingMaskIntoConstraints = false
        backdropBlurView.isUserInteractionEnabled = false
        backdropBlurView.alpha = 0
        backdropScrimGradientLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        backdropScrimGradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        backdropScrimGradientLayer.locations = [0.0, 0.52, 0.84, 1.0]
        backdropBlurView.contentView.layer.addSublayer(backdropScrimGradientLayer)

        backdropBlurMaskLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        backdropBlurMaskLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        backdropBlurMaskLayer.locations = [0.0, 0.58, 0.85, 1.0]
        backdropBlurMaskLayer.colors = [
            UIColor.white.withAlphaComponent(1.0).cgColor,
            UIColor.white.withAlphaComponent(0.92).cgColor,
            UIColor.white.withAlphaComponent(0.34).cgColor,
            UIColor.white.withAlphaComponent(0.0).cgColor,
        ]
        backdropBlurView.layer.mask = backdropBlurMaskLayer
        addSubview(backdropBlurView)

        backdropGradientLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        backdropGradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        backdropGradientLayer.locations = [0.0, 0.38, 0.72, 1.0]
        layer.addSublayer(backdropGradientLayer)

        contentRow.translatesAutoresizingMaskIntoConstraints = false
        contentRow.backgroundColor = .clear
        addSubview(contentRow)

        tabsContainer.translatesAutoresizingMaskIntoConstraints = false
        tabsContainer.backgroundColor = .clear
        contentRow.addSubview(tabsContainer)

        var previousButton: UIButton?
        for (idx, section) in Self.primarySections.enumerated() {
            let btn = UIButton(type: .custom)
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.tag = idx
            btn.setTitle(Self.tabTitles[section] ?? section.title, for: .normal)
            btn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 2, bottom: 10, right: 2)
            btn.accessibilityIdentifier = "marco.editorial_top_bar.tab.\(section.rawValue)"
            btn.accessibilityLabel = Self.tabTitles[section] ?? section.title
            btn.addTarget(self, action: #selector(handleTabTapped(_:)), for: .touchUpInside)
            tabsContainer.addSubview(btn)

            NSLayoutConstraint.activate([
                btn.topAnchor.constraint(equalTo: tabsContainer.topAnchor),
                btn.bottomAnchor.constraint(equalTo: tabsContainer.bottomAnchor),
            ])
            if let prev = previousButton {
                btn.leadingAnchor.constraint(equalTo: prev.trailingAnchor, constant: 15).isActive = true
            } else {
                btn.leadingAnchor.constraint(equalTo: tabsContainer.leadingAnchor).isActive = true
            }
            previousButton = btn
            tabButtons.append(btn)
        }
        if let lastBtn = previousButton {
            lastBtn.trailingAnchor.constraint(equalTo: tabsContainer.trailingAnchor).isActive = true
        }

        underlineIndicatorView.translatesAutoresizingMaskIntoConstraints = false
        underlineIndicatorView.layer.cornerRadius = 1.4
        underlineIndicatorView.isUserInteractionEnabled = false
        tabsContainer.addSubview(underlineIndicatorView)

        let initCenter = underlineIndicatorView.centerXAnchor.constraint(
            equalTo: tabButtons[0].centerXAnchor
        )
        indicatorCenterXConstraint = initCenter
        NSLayoutConstraint.activate([
            underlineIndicatorView.bottomAnchor.constraint(equalTo: tabsContainer.bottomAnchor, constant: -2),
            underlineIndicatorView.widthAnchor.constraint(equalToConstant: 18),
            underlineIndicatorView.heightAnchor.constraint(equalToConstant: 2.8),
            initCenter,
        ])

        // Compact violet Privacy exit pill (only visible when Privacy Space is unlocked)
        privacyExitButton.translatesAutoresizingMaskIntoConstraints = false
        privacyExitButton.isHidden = true
        privacyExitButton.clipsToBounds = true
        privacyExitButton.layer.cornerCurve = .continuous
        privacyExitButton.layer.cornerRadius = 11
        privacyExitButton.layer.borderWidth = 0.6
        privacyExitButton.layer.borderColor = UIColor(red: 0.77, green: 0.71, blue: 0.99, alpha: 0.55).cgColor
        privacyExitButton.setTitle("隐私 · 退出", for: .normal)
        privacyExitButton.titleLabel?.font = UIFont.systemFont(ofSize: 10.5, weight: .bold)
        privacyExitButton.setTitleColor(.white, for: .normal)
        privacyExitButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        privacyExitButton.accessibilityIdentifier = "marco.editorial_top_bar.exit_privacy"
        privacyExitButton.addTarget(self, action: #selector(handleExitPrivacyTapped), for: .touchUpInside)

        privacyGradientLayer.colors = [
            UIColor(red: 0.486, green: 0.227, blue: 0.929, alpha: 1.0).cgColor,
            UIColor(red: 0.310, green: 0.275, blue: 0.898, alpha: 1.0).cgColor,
        ]
        privacyGradientLayer.startPoint = CGPoint(x: 0, y: 0.5)
        privacyGradientLayer.endPoint = CGPoint(x: 1, y: 0.5)
        privacyExitButton.layer.insertSublayer(privacyGradientLayer, at: 0)
        contentRow.addSubview(privacyExitButton)

        rightHostView.translatesAutoresizingMaskIntoConstraints = false
        rightHostView.backgroundColor = .clear
        contentRow.addSubview(rightHostView)

        // Borderless official Brand Wordmark trigger (Home right side, zero box/border/arrow)
        brandHubButton.translatesAutoresizingMaskIntoConstraints = false
        brandHubButton.backgroundColor = .clear
        brandHubButton.accessibilityIdentifier = "marco.editorial_top_bar.brand_hub"
        brandHubButton.accessibilityLabel = "Marco Movie 片源与配置"
        brandHubButton.accessibilityHint = "轻点打开片源与配置中心，长按切换隐私空间"
        brandHubButton.addTarget(self, action: #selector(handleBrandHubTapped), for: .touchUpInside)
        let brandLongPress = UILongPressGestureRecognizer(
            target: self,
            action: #selector(handleBrandHubLongPress(_:))
        )
        brandLongPress.minimumPressDuration = 0.45
        brandHubButton.addGestureRecognizer(brandLongPress)
        rightHostView.addSubview(brandHubButton)

        brandWordmarkImageView.translatesAutoresizingMaskIntoConstraints = false
        brandWordmarkImageView.contentMode = .scaleAspectFit
        brandWordmarkImageView.isUserInteractionEnabled = false
        brandHubButton.addSubview(brandWordmarkImageView)

        // Unified frosted right action capsule (Live / Library right side)
        actionCapsuleView.translatesAutoresizingMaskIntoConstraints = false
        actionCapsuleView.clipsToBounds = true
        actionCapsuleView.layer.cornerCurve = .continuous
        actionCapsuleView.layer.cornerRadius = 17
        actionCapsuleView.isHidden = true
        rightHostView.addSubview(actionCapsuleView)

        actionCapsuleBlurView.translatesAutoresizingMaskIntoConstraints = false
        actionCapsuleBlurView.isUserInteractionEnabled = false
        actionCapsuleView.addSubview(actionCapsuleBlurView)

        actionCapsuleStack.translatesAutoresizingMaskIntoConstraints = false
        actionCapsuleStack.axis = .horizontal
        actionCapsuleStack.alignment = .center
        actionCapsuleStack.spacing = 0
        actionCapsuleView.addSubview(actionCapsuleStack)

        let guide = safeAreaLayoutGuide
        let compactTop = contentRow.topAnchor.constraint(equalTo: guide.topAnchor, constant: 2)
        let compactLeading = contentRow.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 16)
        let compactTrailing = contentRow.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -14)
        compactRowConstraints = [compactTop, compactLeading, compactTrailing]

        let duoCY = contentRow.centerYAnchor.constraint(equalTo: topAnchor, constant: 48.0)
        let duoLead = contentRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 20.0)
        let duoTrail = contentRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -148.0)
        duoRowCenterYConstraint = duoCY
        duoRowLeadingConstraint = duoLead
        duoRowTrailingConstraint = duoTrail
        duoRowConstraints = [duoCY, duoLead, duoTrail]

        NSLayoutConstraint.activate([
            backdropBlurView.topAnchor.constraint(equalTo: topAnchor),
            backdropBlurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            backdropBlurView.trailingAnchor.constraint(equalTo: trailingAnchor),
            backdropBlurView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: 32),

            compactTop,
            compactLeading,
            compactTrailing,
            contentRow.heightAnchor.constraint(equalToConstant: Self.contentHeight),
            contentRow.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -4),

            tabsContainer.leadingAnchor.constraint(equalTo: contentRow.leadingAnchor),
            tabsContainer.centerYAnchor.constraint(equalTo: contentRow.centerYAnchor),

            privacyExitButton.leadingAnchor.constraint(equalTo: tabsContainer.trailingAnchor, constant: 8),
            privacyExitButton.centerYAnchor.constraint(equalTo: contentRow.centerYAnchor),
            privacyExitButton.heightAnchor.constraint(equalToConstant: 22),

            rightHostView.trailingAnchor.constraint(equalTo: contentRow.trailingAnchor),
            rightHostView.centerYAnchor.constraint(equalTo: contentRow.centerYAnchor),
            rightHostView.heightAnchor.constraint(equalToConstant: 36),
            rightHostView.leadingAnchor.constraint(greaterThanOrEqualTo: privacyExitButton.trailingAnchor, constant: 8),

            brandHubButton.topAnchor.constraint(equalTo: rightHostView.topAnchor),
            brandHubButton.bottomAnchor.constraint(equalTo: rightHostView.bottomAnchor),
            brandHubButton.trailingAnchor.constraint(equalTo: rightHostView.trailingAnchor),
            brandHubButton.leadingAnchor.constraint(equalTo: rightHostView.leadingAnchor),

            brandWordmarkImageView.trailingAnchor.constraint(equalTo: brandHubButton.trailingAnchor),
            brandWordmarkImageView.leadingAnchor.constraint(greaterThanOrEqualTo: brandHubButton.leadingAnchor, constant: 4),
            brandWordmarkImageView.centerYAnchor.constraint(equalTo: brandHubButton.centerYAnchor),
            brandWordmarkImageView.heightAnchor.constraint(equalToConstant: 26),
            brandWordmarkImageView.widthAnchor.constraint(lessThanOrEqualToConstant: 136),

            actionCapsuleView.trailingAnchor.constraint(equalTo: rightHostView.trailingAnchor),
            actionCapsuleView.leadingAnchor.constraint(greaterThanOrEqualTo: rightHostView.leadingAnchor),
            actionCapsuleView.centerYAnchor.constraint(equalTo: rightHostView.centerYAnchor),
            actionCapsuleView.heightAnchor.constraint(equalToConstant: 34),

            actionCapsuleBlurView.topAnchor.constraint(equalTo: actionCapsuleView.topAnchor),
            actionCapsuleBlurView.leadingAnchor.constraint(equalTo: actionCapsuleView.leadingAnchor),
            actionCapsuleBlurView.trailingAnchor.constraint(equalTo: actionCapsuleView.trailingAnchor),
            actionCapsuleBlurView.bottomAnchor.constraint(equalTo: actionCapsuleView.bottomAnchor),

            actionCapsuleStack.topAnchor.constraint(equalTo: actionCapsuleView.topAnchor),
            actionCapsuleStack.bottomAnchor.constraint(equalTo: actionCapsuleView.bottomAnchor),
            actionCapsuleStack.leadingAnchor.constraint(equalTo: actionCapsuleView.leadingAnchor, constant: 4),
            actionCapsuleStack.trailingAnchor.constraint(equalTo: actionCapsuleView.trailingAnchor, constant: -4),
        ])

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handlePrivacyChanged),
            name: .marcoPrivacyDidChange,
            object: nil
        )
        refreshPrivacyBadge()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdropBlurMaskLayer.frame = backdropBlurView.bounds
        backdropScrimGradientLayer.frame = backdropBlurView.bounds
        backdropGradientLayer.frame = CGRect(
            x: 0,
            y: 0,
            width: bounds.width,
            height: bounds.height + 40.0
        )
        privacyGradientLayer.frame = privacyExitButton.bounds
        CATransaction.commit()
    }

    // MARK: - Public API

    /// Aligns `contentRow` directly to the hardware status / Wi-Fi / clock axis on iPhone Duo
    /// bottom-dock postures (`.duoInnerPortrait`, `.duoTabletop`), keeping compact iPhones pinned
    /// below `safeAreaLayoutGuide.topAnchor`.
    public func applyDuoHeaderLayout(
        isDuo: Bool,
        rowCenterY: CGFloat = 48.0,
        leadingAvoidance: CGFloat = 20.0,
        trailingAvoidance: CGFloat = 148.0
    ) {
        if isDuo {
            let clampedCY = max(Self.contentHeight * 0.5, rowCenterY)
            let clampedLead = max(16.0, leadingAvoidance)
            let clampedTrail = max(20.0, trailingAvoidance)
            var changed = !isDuoHeaderLayoutActive
            if let cy = duoRowCenterYConstraint, abs(cy.constant - clampedCY) > 0.5 {
                cy.constant = clampedCY
                changed = true
            }
            if let lead = duoRowLeadingConstraint, abs(lead.constant - clampedLead) > 0.5 {
                lead.constant = clampedLead
                changed = true
            }
            if let trail = duoRowTrailingConstraint, abs(trail.constant - (-clampedTrail)) > 0.5 {
                trail.constant = -clampedTrail
                changed = true
            }
            if !isDuoHeaderLayoutActive {
                NSLayoutConstraint.deactivate(compactRowConstraints)
                NSLayoutConstraint.activate(duoRowConstraints)
                isDuoHeaderLayoutActive = true
            }
            if changed {
                setNeedsLayout()
            }
        } else if isDuoHeaderLayoutActive {
            NSLayoutConstraint.deactivate(duoRowConstraints)
            NSLayoutConstraint.activate(compactRowConstraints)
            isDuoHeaderLayoutActive = false
            setNeedsLayout()
        }
    }

    public func setSelectedSection(_ section: AppSection, animated: Bool) {
        let normalized: AppSection = (section == .discover) ? .home : section
        guard let idx = Self.primarySections.firstIndex(of: normalized) else { return }
        selectedSection = normalized

        indicatorCenterXConstraint?.isActive = false
        let nextCenter = underlineIndicatorView.centerXAnchor.constraint(
            equalTo: tabButtons[idx].centerXAnchor
        )
        nextCenter.isActive = true
        indicatorCenterXConstraint = nextCenter

        applyPolarityAndTypography(animated: animated)
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.30,
                delay: 0,
                usingSpringWithDamping: 0.80,
                initialSpringVelocity: 0.35,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                self.tabsContainer.layoutIfNeeded()
            }
        } else {
            tabsContainer.layoutIfNeeded()
        }
    }

    public func setRightBrandHub() {
        showsBrandHub = true
        currentActions = []
        brandHubButton.isHidden = false
        actionCapsuleView.isHidden = true
        applyPolarityAndTypography(animated: false)
    }

    public func setRightActions(_ actions: [MarcoEditorialTopAction]) {
        showsBrandHub = false
        currentActions = actions
        brandHubButton.isHidden = true
        actionCapsuleView.isHidden = actions.isEmpty

        for view in actionCapsuleStack.arrangedSubviews {
            actionCapsuleStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        actionSegmentButtons.removeAll()
        actionDividerViews.removeAll()

        let scale = window?.screen.scale ?? UIScreen.main.scale
        let pixel = 1.0 / max(scale, 1.0)

        for (i, spec) in actions.enumerated() {
            if i > 0 {
                let divider = UIView()
                divider.translatesAutoresizingMaskIntoConstraints = false
                NSLayoutConstraint.activate([
                    divider.widthAnchor.constraint(equalToConstant: pixel),
                    divider.heightAnchor.constraint(equalToConstant: 14),
                ])
                actionCapsuleStack.addArrangedSubview(divider)
                actionDividerViews.append(divider)
            }
            let btn = UIButton(type: .system)
            btn.translatesAutoresizingMaskIntoConstraints = false
            btn.tag = i
            btn.accessibilityIdentifier = "marco.editorial_top_bar.action.\(spec.id)"
            btn.accessibilityLabel = spec.title
            btn.titleLabel?.font = UIFont.systemFont(ofSize: 12.0, weight: .semibold)
            btn.setTitle(spec.title.isEmpty ? nil : " \(spec.title)", for: .normal)
            btn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
            btn.heightAnchor.constraint(equalToConstant: 32).isActive = true
            btn.addTarget(self, action: #selector(handleActionSegmentTapped(_:)), for: .touchUpInside)
            actionCapsuleStack.addArrangedSubview(btn)
            actionSegmentButtons.append(btn)
        }
        applyPolarityAndTypography(animated: false)
    }

    public func setOverDarkHero(_ overHero: Bool, animated: Bool = true) {
        guard isOverDarkHero != overHero else { return }
        isOverDarkHero = overHero
        applyPolarityAndTypography(animated: animated)
    }

    public func setContentScrolled(_ scrolled: Bool, animated: Bool = true) {
        guard isContentScrolled != scrolled else { return }
        isContentScrolled = scrolled
        applyPolarityAndTypography(animated: animated)
    }

    public func refreshPrivacyBadge() {
        privacyExitButton.isHidden = !AppStateStore.shared.isPrivacySpaceUnlocked
    }

    // MARK: - Polarity & Styling

    private func applyPolarityAndTypography(animated: Bool) {
        let dark = (traitCollection.userInterfaceStyle == .dark)
        let lightInkOnHero = isOverDarkHero
        let useLightArtwork = lightInkOnHero || dark
        let accent = MarcoColors.accentTint.resolvedColor(with: traitCollection)
        let canvas = MarcoColors.canvasBackground.resolvedColor(with: traitCollection)
        let heroObsidian = UIColor(red: 0.03, green: 0.04, blue: 0.06, alpha: 1.0)

        let activeInk: UIColor = lightInkOnHero ? .white : MarcoColors.primaryText.resolvedColor(with: traitCollection)
        let inactiveInk: UIColor = lightInkOnHero
            ? UIColor.white.withAlphaComponent(0.82)
            : MarcoColors.secondaryText.resolvedColor(with: traitCollection)
        let barColor: UIColor = lightInkOnHero ? .white : accent

        let shouldAnimate = animated && !UIAccessibility.isReduceMotionEnabled
        let targetScrimColors: [CGColor] = lightInkOnHero
            ? [
                heroObsidian.withAlphaComponent(isContentScrolled ? 0.64 : 0.54).cgColor,
                heroObsidian.withAlphaComponent(isContentScrolled ? 0.38 : 0.30).cgColor,
                heroObsidian.withAlphaComponent(isContentScrolled ? 0.14 : 0.08).cgColor,
                heroObsidian.withAlphaComponent(0.0).cgColor,
            ]
            : [
                canvas.withAlphaComponent(dark ? 0.86 : 0.90).cgColor,
                canvas.withAlphaComponent(dark ? 0.62 : 0.72).cgColor,
                canvas.withAlphaComponent(dark ? 0.24 : 0.30).cgColor,
                canvas.withAlphaComponent(0.0).cgColor,
            ]
        let targetTopGradientColors: [CGColor] = lightInkOnHero
            ? [
                UIColor.black.withAlphaComponent(isContentScrolled ? 0.50 : 0.42).cgColor,
                UIColor.black.withAlphaComponent(isContentScrolled ? 0.26 : 0.20).cgColor,
                UIColor.black.withAlphaComponent(isContentScrolled ? 0.08 : 0.05).cgColor,
                UIColor.clear.cgColor,
            ]
            : [
                canvas.withAlphaComponent(dark ? 0.68 : 0.76).cgColor,
                canvas.withAlphaComponent(dark ? 0.44 : 0.52).cgColor,
                canvas.withAlphaComponent(dark ? 0.16 : 0.20).cgColor,
                canvas.withAlphaComponent(0.0).cgColor,
            ]

        // Seamless progressive scrim matching Classic Home's borderless gradient-masked blur (zero solid cutoff line).
        // CRITICAL: Over dark Hero in Light Mode, tint the blur scrim with deep cinema obsidian (NEVER light #F2F2F7 canvas!).
        CATransaction.begin()
        if shouldAnimate {
            CATransaction.setAnimationDuration(0.22)
        } else {
            CATransaction.setDisableActions(true)
        }
        backdropScrimGradientLayer.colors = targetScrimColors
        backdropGradientLayer.colors = targetTopGradientColors
        CATransaction.commit()

        let heroTextShadowOpacity: Float = lightInkOnHero ? 0.48 : 0.0
        let applyColors = {
            for (i, section) in Self.primarySections.enumerated() {
                let isSelected = (section == self.selectedSection)
                let btn = self.tabButtons[i]
                btn.setTitleColor(isSelected ? activeInk : inactiveInk, for: .normal)
                btn.titleLabel?.font = UIFont.systemFont(
                    ofSize: isSelected ? 18.0 : 15.0,
                    weight: isSelected ? .bold : .medium
                )
                btn.layer.shadowColor = UIColor.black.cgColor
                btn.layer.shadowOpacity = heroTextShadowOpacity
                btn.layer.shadowRadius = 3.0
                btn.layer.shadowOffset = CGSize(width: 0, height: 1.0)
            }
            self.underlineIndicatorView.backgroundColor = barColor
            self.brandWordmarkImageView.layer.shadowColor = UIColor.black.cgColor
            self.brandWordmarkImageView.layer.shadowOpacity = lightInkOnHero ? 0.42 : 0.0
            self.brandWordmarkImageView.layer.shadowRadius = 4.0
            self.brandWordmarkImageView.layer.shadowOffset = CGSize(width: 0, height: 1.0)

            let reduceTrans = UIAccessibility.isReduceTransparencyEnabled
            if self.isOverDarkHero {
                // Over full-bleed Hero: gentle progressive gradient blur fading smoothly to the top edge
                // so `发现 · 直播 · 我的` + logo remain unmistakably clear even over bright/detailed posters.
                self.backdropBlurView.effect = reduceTrans ? nil : UIBlurEffect(style: .systemUltraThinMaterialDark)
                self.backdropBlurView.alpha = self.isContentScrolled ? 0.84 : 0.68
            } else {
                // Scrolled off Hero OR Live / Library: soft gradient-masked progressive blur melting smoothly into canvas
                self.backdropBlurView.effect = reduceTrans ? nil : UIBlurEffect(style: dark ? .systemChromeMaterialDark : .systemChromeMaterialLight)
                self.backdropBlurView.alpha = self.isContentScrolled ? 0.96 : 0.88
            }
        }

        if shouldAnimate {
            UIView.animate(withDuration: 0.22, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: applyColors)
        } else {
            applyColors()
        }

        // Borderless brand wordmark artwork matching current surface luminance
        let assetName = useLightArtwork ? "BrandHorizontalDark" : "BrandHorizontalLight"
        if let lockup = UIImage(named: assetName)?.withRenderingMode(.alwaysOriginal) {
            brandWordmarkImageView.image = lockup
        } else {
            brandWordmarkImageView.image = UIImage(named: "BrandLogoMark")?.withRenderingMode(.alwaysOriginal)
        }

        // Unified frosted right action capsule polarity
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let pixel = 1.0 / max(scale, 1.0)
        actionCapsuleBlurView.effect = UIBlurEffect(
            style: (lightInkOnHero || dark) ? .systemChromeMaterialDark : .systemChromeMaterialLight
        )
        actionCapsuleView.backgroundColor = (lightInkOnHero || dark)
            ? UIColor(red: 0.09, green: 0.11, blue: 0.16, alpha: 0.62)
            : UIColor.white.withAlphaComponent(0.76)
        actionCapsuleView.layer.borderWidth = pixel
        actionCapsuleView.layer.borderColor = (lightInkOnHero || dark)
            ? UIColor.white.withAlphaComponent(0.22).cgColor
            : UIColor.black.withAlphaComponent(0.10).cgColor

        let capsuleInk: UIColor = (lightInkOnHero || dark) ? .white : MarcoColors.primaryText.resolvedColor(with: traitCollection)
        let capsuleAccent: UIColor = (lightInkOnHero || dark)
            ? UIColor(red: 0.49, green: 0.83, blue: 0.99, alpha: 1.0)
            : accent
        let divColor: UIColor = (lightInkOnHero || dark)
            ? UIColor.white.withAlphaComponent(0.18)
            : UIColor.black.withAlphaComponent(0.12)

        for (i, btn) in actionSegmentButtons.enumerated() where i < currentActions.count {
            let spec = currentActions[i]
            let ink = spec.accentHighlight ? capsuleAccent : capsuleInk
            let icon = MarcoSymbols.image(spec.symbolName, pointSize: 13.0, weight: .semibold, hierarchicalColor: ink)
            btn.setImage(icon, for: .normal)
            btn.tintColor = ink
            btn.setTitleColor(ink, for: .normal)
        }
        for div in actionDividerViews {
            div.backgroundColor = divColor
        }
    }

    // MARK: - Actions

    @objc private func handleTabTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard Self.primarySections.indices.contains(idx) else { return }
        let target = Self.primarySections[idx]
        MarcoHaptics.selection()
        setSelectedSection(target, animated: true)
        onSelectSection?(target)
    }

    @objc private func handleBrandHubTapped() {
        MarcoHaptics.selection()
        onTapBrandHub?()
    }

    @objc private func handleBrandHubLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        MarcoHaptics.medium()
        onLongPressBrandHub?()
    }

    @objc private func handleExitPrivacyTapped() {
        MarcoHaptics.medium()
        onTapExitPrivacy?()
    }

    @objc private func handleActionSegmentTapped(_ sender: UIButton) {
        let idx = sender.tag
        guard currentActions.indices.contains(idx) else { return }
        MarcoHaptics.selection()
        currentActions[idx].onTap()
    }

    @objc private func handlePrivacyChanged() {
        refreshPrivacyBadge()
    }
}
