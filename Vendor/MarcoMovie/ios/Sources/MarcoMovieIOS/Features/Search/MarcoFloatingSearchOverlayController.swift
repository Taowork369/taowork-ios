// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Floating Quick-Search Overlay with Upward Grab Handle & Source Group / Ad-Hoc Picker

import MarcoIOSCore
import UIKit

/// Floating Liquid Glass quick-search input overlay presented on single-tap of the Search button.
/// Features:
/// - Top tactile grab handle (`拉手`): drag upward smoothly to expand into the full `SearchViewController`,
///   or drag downward / tap backdrop to dismiss.
/// - Compact floating input bar docked cleanly above the keyboard (auto-tracking keyboard height).
/// - Quick source-scope pill strip supporting persistent fixed groups (`固定分组`) as well as
///   one-time single-select / multi-select sources (`单次选源`).
/// - One-tap recent search history chips.
public final class MarcoFloatingSearchOverlayController: UIViewController,
    UITextFieldDelegate,
    UIGestureRecognizerDelegate
{
    public struct HandoffPayload: Equatable {
        public let query: String
        public let scope: SearchSourceSelectionMode
        public let shouldExecuteImmediately: Bool
    }

    private let store: AppStateStore
    private let initialQuery: String
    private var currentScope: SearchSourceSelectionMode
    private let autoFocusKeyboard: Bool
    private let animateEntrance: Bool

    public var onExpandToFullSearch: ((HandoffPayload) -> Void)?
    public var onDismissed: (() -> Void)?

    // MARK: - Subviews

    private let backdropView = UIView()
    private let cardShadowContainer = UIView()
    private let cardSurface = MarcoGlassSurfaceView(style: .chrome, cornerRadius: 26, isInteractive: true)
    private let contentStack = UIStackView()

    // Grab handle header (拉手)
    private let grabHeaderView = UIView()
    private let grabberPill = UIView()
    private let grabHintLabel = UILabel()
    private let expandButton = UIButton(type: .system)

    // Floating search input row
    private let inputContainer = UIView()
    private let searchIconView = UIImageView()
    private let inputTextField = UITextField()
    private let submitButton = UIButton(type: .system)

    // Source scope strip (`全部` / Fixed Groups / `单次选源` / `+ 分组`)
    private let scopeScrollView = UIScrollView()
    private let scopeStack = UIStackView()

    // Quick recent search history strip
    private let historyScrollView = UIScrollView()
    private let historyStack = UIStackView()
    private let extraSpaceView = UIView()

    // Dynamic keyboard & drag layout constraints
    private var cardBottomConstraint: NSLayoutConstraint?
    private var cardExtraUpwardHeightConstraint: NSLayoutConstraint?
    private var keyboardOverlapHeight: CGFloat = 0
    private var isTransitioningOut: Bool = false
    private var hasAppearedOnce: Bool = false

    // MARK: - Testing Hooks

    public var inputTextFieldForTesting: UITextField { inputTextField }
    public var grabHandleViewForTesting: UIView { grabHeaderView }
    public var expandButtonForTesting: UIButton { expandButton }
    public var currentScopeForTesting: SearchSourceSelectionMode { currentScope }

    public func triggerExpandToFullSearchForTesting() {
        promoteToFullSearch(executeImmediately: !(inputTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true))
    }

    // MARK: - Init & Lifecycle

    public init(
        store: AppStateStore = .shared,
        initialQuery: String = "",
        initialScope: SearchSourceSelectionMode? = nil,
        autoFocusKeyboard: Bool = true,
        animateEntrance: Bool = true
    ) {
        self.store = store
        self.initialQuery = initialQuery
        self.autoFocusKeyboard = autoFocusKeyboard
        self.animateEntrance = animateEntrance
        if let explicit = initialScope {
            self.currentScope = explicit
        } else if let savedActiveGroup = store.storage.activeSearchSourceGroupId(isPrivateSpace: store.isPrivacySpaceUnlocked) {
            self.currentScope = .fixedGroup(groupId: savedActiveGroup)
        } else {
            self.currentScope = .all
        }
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        view.accessibilityIdentifier = "marco.floating_search.overlay"

        setupHierarchy()
        rebuildScopeStrip()
        rebuildHistoryStrip()

        if !initialQuery.isEmpty {
            inputTextField.text = initialQuery
        }

        let nc = NotificationCenter.default
        nc.addObserver(
            self,
            selector: #selector(handleKeyboardWillChangeFrame(_:)),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleKeyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleStateDidChange),
            name: .marcoStateDidChange,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleStateDidChange),
            name: .marcoPrivacyDidChange,
            object: nil
        )
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        guard !hasAppearedOnce else { return }
        if animateEntrance && !UIAccessibility.isReduceMotionEnabled {
            backdropView.alpha = 0
            cardShadowContainer.alpha = 0
            cardShadowContainer.transform = CGAffineTransform(translationX: 0, y: 42).scaledBy(x: 0.96, y: 0.96)
        }
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !hasAppearedOnce else { return }
        hasAppearedOnce = true

        let showBlock = {
            self.backdropView.alpha = 1.0
            self.cardShadowContainer.alpha = 1.0
            self.cardShadowContainer.transform = .identity
        }
        if animateEntrance && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.30,
                delay: 0,
                usingSpringWithDamping: 0.84,
                initialSpringVelocity: 0.55,
                options: [.allowUserInteraction, .curveEaseOut],
                animations: showBlock
            )
        } else {
            showBlock()
        }

        if autoFocusKeyboard {
            DispatchQueue.main.async { [weak self] in
                self?.inputTextField.becomeFirstResponder()
            }
        }
    }

    public override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        updateCardBottomOffset(animated: false, duration: 0)
    }

    // MARK: - UI Setup

    private func setupHierarchy() {
        backdropView.translatesAutoresizingMaskIntoConstraints = false
        backdropView.backgroundColor = UIColor.black.withAlphaComponent(0.38)
        let backdropTap = UITapGestureRecognizer(target: self, action: #selector(handleBackdropTapped))
        backdropView.addGestureRecognizer(backdropTap)
        view.addSubview(backdropView)

        cardShadowContainer.translatesAutoresizingMaskIntoConstraints = false
        cardShadowContainer.backgroundColor = .clear
        cardShadowContainer.layer.shadowColor = UIColor.black.cgColor
        cardShadowContainer.layer.shadowOpacity = 0.28
        cardShadowContainer.layer.shadowRadius = 24
        cardShadowContainer.layer.shadowOffset = CGSize(width: 0, height: 10)
        cardShadowContainer.accessibilityIdentifier = "marco.floating_search.card"
        view.addSubview(cardShadowContainer)

        cardSurface.translatesAutoresizingMaskIntoConstraints = false
        cardShadowContainer.addSubview(cardSurface)

        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.axis = .vertical
        contentStack.spacing = 10
        contentStack.alignment = .fill
        cardSurface.contentView.addSubview(contentStack)

        // 1. Grab Handle Header (拉手) — pan upward to expand into full SearchViewController
        grabHeaderView.translatesAutoresizingMaskIntoConstraints = false
        grabHeaderView.backgroundColor = .clear
        grabHeaderView.accessibilityIdentifier = "marco.floating_search.grab_handle"
        grabHeaderView.accessibilityLabel = "上拉展开完整搜索页"

        grabberPill.translatesAutoresizingMaskIntoConstraints = false
        grabberPill.backgroundColor = MarcoColors.tertiaryText.withAlphaComponent(0.55)
        grabberPill.layer.cornerRadius = 2.5
        grabberPill.layer.cornerCurve = .continuous
        grabHeaderView.addSubview(grabberPill)

        grabHintLabel.translatesAutoresizingMaskIntoConstraints = false
        grabHintLabel.text = "上拉展开完整搜索"
        grabHintLabel.font = UIFont.systemFont(ofSize: 11.5, weight: .medium)
        grabHintLabel.textColor = MarcoColors.secondaryText
        grabHeaderView.addSubview(grabHintLabel)

        expandButton.translatesAutoresizingMaskIntoConstraints = false
        expandButton.setTitle("完整页", for: .normal)
        expandButton.setImage(MarcoSymbols.image("chevron.up", pointSize: 11, weight: .bold), for: .normal)
        expandButton.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        expandButton.tintColor = MarcoColors.accentTint
        expandButton.setTitleColor(MarcoColors.accentTint, for: .normal)
        expandButton.semanticContentAttribute = .forceRightToLeft
        expandButton.imageEdgeInsets = UIEdgeInsets(top: 0, left: 3, bottom: 0, right: -3)
        expandButton.contentEdgeInsets = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        expandButton.accessibilityIdentifier = "marco.floating_search.expand_button"
        expandButton.accessibilityLabel = "展开完整搜索页"
        expandButton.addTarget(self, action: #selector(handleExpandButtonTapped), for: .touchUpInside)
        grabHeaderView.addSubview(expandButton)

        NSLayoutConstraint.activate([
            grabHeaderView.heightAnchor.constraint(equalToConstant: 36),
            grabberPill.topAnchor.constraint(equalTo: grabHeaderView.topAnchor, constant: 6),
            grabberPill.centerXAnchor.constraint(equalTo: grabHeaderView.centerXAnchor),
            grabberPill.widthAnchor.constraint(equalToConstant: 42),
            grabberPill.heightAnchor.constraint(equalToConstant: 5),

            grabHintLabel.bottomAnchor.constraint(equalTo: grabHeaderView.bottomAnchor, constant: -2),
            grabHintLabel.centerXAnchor.constraint(equalTo: grabHeaderView.centerXAnchor),

            expandButton.centerYAnchor.constraint(equalTo: grabHintLabel.centerYAnchor),
            expandButton.trailingAnchor.constraint(equalTo: grabHeaderView.trailingAnchor),
        ])
        contentStack.addArrangedSubview(grabHeaderView)

        let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handleVerticalDrag(_:)))
        panGesture.maximumNumberOfTouches = 1
        panGesture.delegate = self
        cardShadowContainer.addGestureRecognizer(panGesture)

        // 2. Floating Search Input Capsule
        inputContainer.translatesAutoresizingMaskIntoConstraints = false
        inputContainer.backgroundColor = MarcoColors.subtleFill
        inputContainer.applyContinuousCorners(16)
        inputContainer.applyHairlineBorder()

        searchIconView.translatesAutoresizingMaskIntoConstraints = false
        searchIconView.image = MarcoSymbols.image("magnifyingglass", pointSize: 16, weight: .semibold, hierarchicalColor: MarcoColors.secondaryText)
        searchIconView.contentMode = .scaleAspectFit
        inputContainer.addSubview(searchIconView)

        inputTextField.translatesAutoresizingMaskIntoConstraints = false
        inputTextField.placeholder = "搜索片名、演员、导演..."
        inputTextField.font = UIFont.systemFont(ofSize: 16, weight: .medium)
        inputTextField.textColor = MarcoColors.primaryText
        inputTextField.returnKeyType = .search
        inputTextField.clearButtonMode = .whileEditing
        inputTextField.autocorrectionType = .no
        inputTextField.delegate = self
        inputTextField.accessibilityIdentifier = "marco.floating_search.input"
        inputContainer.addSubview(inputTextField)

        submitButton.translatesAutoresizingMaskIntoConstraints = false
        submitButton.setTitle("搜索", for: .normal)
        submitButton.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .bold)
        submitButton.setTitleColor(.white, for: .normal)
        submitButton.backgroundColor = MarcoColors.accentTint
        submitButton.applyContinuousCorners(14)
        submitButton.contentEdgeInsets = UIEdgeInsets(top: 7, left: 14, bottom: 7, right: 14)
        submitButton.setContentHuggingPriority(.required, for: .horizontal)
        submitButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        submitButton.accessibilityIdentifier = "marco.floating_search.submit"
        submitButton.addTarget(self, action: #selector(handleSubmitTapped), for: .touchUpInside)
        inputContainer.addSubview(submitButton)

        NSLayoutConstraint.activate([
            inputContainer.heightAnchor.constraint(equalToConstant: 46),

            searchIconView.leadingAnchor.constraint(equalTo: inputContainer.leadingAnchor, constant: 12),
            searchIconView.centerYAnchor.constraint(equalTo: inputContainer.centerYAnchor),
            searchIconView.widthAnchor.constraint(equalToConstant: 18),
            searchIconView.heightAnchor.constraint(equalToConstant: 18),

            inputTextField.leadingAnchor.constraint(equalTo: searchIconView.trailingAnchor, constant: 8),
            inputTextField.trailingAnchor.constraint(equalTo: submitButton.leadingAnchor, constant: -8),
            inputTextField.topAnchor.constraint(equalTo: inputContainer.topAnchor, constant: 4),
            inputTextField.bottomAnchor.constraint(equalTo: inputContainer.bottomAnchor, constant: -4),

            submitButton.trailingAnchor.constraint(equalTo: inputContainer.trailingAnchor, constant: -6),
            submitButton.centerYAnchor.constraint(equalTo: inputContainer.centerYAnchor),
            submitButton.heightAnchor.constraint(equalToConstant: 34),
        ])
        contentStack.addArrangedSubview(inputContainer)

        // 3. Source Scope Strip (Fixed Groups + One-Time Single/Multi Selection)
        scopeScrollView.showsHorizontalScrollIndicator = false
        scopeScrollView.contentInsetAdjustmentBehavior = .never
        scopeScrollView.heightAnchor.constraint(equalToConstant: 34).isActive = true
        scopeScrollView.accessibilityIdentifier = "marco.floating_search.scope_strip"

        scopeStack.translatesAutoresizingMaskIntoConstraints = false
        scopeStack.axis = .horizontal
        scopeStack.spacing = 7
        scopeStack.alignment = .center
        scopeScrollView.addSubview(scopeStack)
        NSLayoutConstraint.activate([
            scopeStack.topAnchor.constraint(equalTo: scopeScrollView.topAnchor),
            scopeStack.bottomAnchor.constraint(equalTo: scopeScrollView.bottomAnchor),
            scopeStack.leadingAnchor.constraint(equalTo: scopeScrollView.leadingAnchor),
            scopeStack.trailingAnchor.constraint(equalTo: scopeScrollView.trailingAnchor),
            scopeStack.heightAnchor.constraint(equalTo: scopeScrollView.heightAnchor),
        ])
        contentStack.addArrangedSubview(scopeScrollView)

        // 4. Recent Search History Chips (compact single-row)
        historyScrollView.showsHorizontalScrollIndicator = false
        historyScrollView.contentInsetAdjustmentBehavior = .never
        historyScrollView.heightAnchor.constraint(equalToConstant: 30).isActive = true
        historyScrollView.isHidden = true

        historyStack.translatesAutoresizingMaskIntoConstraints = false
        historyStack.axis = .horizontal
        historyStack.spacing = 7
        historyStack.alignment = .center
        historyScrollView.addSubview(historyStack)
        NSLayoutConstraint.activate([
            historyStack.topAnchor.constraint(equalTo: historyScrollView.topAnchor),
            historyStack.bottomAnchor.constraint(equalTo: historyScrollView.bottomAnchor),
            historyStack.leadingAnchor.constraint(equalTo: historyScrollView.leadingAnchor),
            historyStack.trailingAnchor.constraint(equalTo: historyScrollView.trailingAnchor),
            historyStack.heightAnchor.constraint(equalTo: historyScrollView.heightAnchor),
        ])
        contentStack.addArrangedSubview(historyScrollView)

        // Optional upward stretch space for tactile pull-up expansion feedback (hidden at rest so zero dead space)
        extraSpaceView.translatesAutoresizingMaskIntoConstraints = false
        extraSpaceView.backgroundColor = .clear
        extraSpaceView.isUserInteractionEnabled = false
        extraSpaceView.isHidden = true
        let extraHeightC = extraSpaceView.heightAnchor.constraint(equalToConstant: 0)
        cardExtraUpwardHeightConstraint = extraHeightC
        extraHeightC.isActive = true
        contentStack.addArrangedSubview(extraSpaceView)

        let guide = view.safeAreaLayoutGuide
        let bottomC = cardShadowContainer.bottomAnchor.constraint(
            equalTo: view.bottomAnchor,
            constant: -restingBottomOffset()
        )
        bottomC.priority = .defaultHigh
        cardBottomConstraint = bottomC

        let maxWidthC = cardShadowContainer.widthAnchor.constraint(lessThanOrEqualToConstant: 540)
        maxWidthC.priority = .required
        let fillWidthC = cardShadowContainer.widthAnchor.constraint(equalTo: guide.widthAnchor, constant: -24)
        fillWidthC.priority = .defaultHigh

        NSLayoutConstraint.activate([
            backdropView.topAnchor.constraint(equalTo: view.topAnchor),
            backdropView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            backdropView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            backdropView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            cardShadowContainer.topAnchor.constraint(greaterThanOrEqualTo: guide.topAnchor, constant: 12),
            cardShadowContainer.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            cardShadowContainer.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 12),
            cardShadowContainer.trailingAnchor.constraint(lessThanOrEqualTo: guide.trailingAnchor, constant: -12),
            maxWidthC,
            fillWidthC,
            bottomC,

            cardSurface.topAnchor.constraint(equalTo: cardShadowContainer.topAnchor),
            cardSurface.bottomAnchor.constraint(equalTo: cardShadowContainer.bottomAnchor),
            cardSurface.leadingAnchor.constraint(equalTo: cardShadowContainer.leadingAnchor),
            cardSurface.trailingAnchor.constraint(equalTo: cardShadowContainer.trailingAnchor),

            contentStack.topAnchor.constraint(equalTo: cardSurface.contentView.topAnchor, constant: 6),
            contentStack.bottomAnchor.constraint(equalTo: cardSurface.contentView.bottomAnchor, constant: -14),
            contentStack.leadingAnchor.constraint(equalTo: cardSurface.contentView.leadingAnchor, constant: 14),
            contentStack.trailingAnchor.constraint(equalTo: cardSurface.contentView.trailingAnchor, constant: -14),
        ])
    }

    private func restingBottomOffset() -> CGFloat {
        let safeBot = view.safeAreaInsets.bottom
        if keyboardOverlapHeight > 1 {
            return keyboardOverlapHeight + 12
        }
        return max(24, safeBot + 16)
    }

    private func updateCardBottomOffset(animated: Bool, duration: TimeInterval) {
        let target = -restingBottomOffset()
        guard let bottomC = cardBottomConstraint, abs(bottomC.constant - target) > 0.5 else { return }
        bottomC.constant = target
        if animated && duration > 0 && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: duration, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
                self.view.layoutIfNeeded()
            }
        } else {
            view.layoutIfNeeded()
        }
    }

    // MARK: - Scope & History Strips

    private func eligibleSites() -> [CmsSite] {
        SearchViewController.eligibleSearchableSites(store: store)
    }

    private func rebuildScopeStrip() {
        for sub in scopeStack.arrangedSubviews {
            scopeStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }

        let isPriv = store.isPrivacySpaceUnlocked
        let sites = eligibleSites()
        let groups = store.storage.searchSourceGroups(isPrivateSpace: isPriv)

        // Normalize scope if active fixed group was deleted
        if case .fixedGroup(let gid) = currentScope,
           !groups.contains(where: { $0.id == gid })
        {
            currentScope = .all
        }

        // 1. All sites pill
        let allChip = makeScopePill(
            title: "全部",
            symbol: nil,
            isSelected: currentScope == .all
        ) { [weak self] in
            guard let self = self else { return }
            MarcoHaptics.selection()
            self.currentScope = .all
            self.store.storage.setActiveSearchSourceGroupId(nil, isPrivateSpace: isPriv)
            self.rebuildScopeStrip()
        }
        scopeStack.addArrangedSubview(allChip)

        // 2. Saved fixed source groups
        let eligibleKeySet = Set(sites.map(\.key))
        for group in groups {
            let matchedCount = SearchSourceScopeResolver.normalizeSiteKeys(group.siteKeys)
                .filter { eligibleKeySet.contains($0) }
                .count
            let isSelected = (currentScope == .fixedGroup(groupId: group.id))
            let chip = makeScopePill(
                title: "\(group.name) (\(matchedCount))",
                symbol: "folder.fill",
                isSelected: isSelected
            ) { [weak self] in
                guard let self = self else { return }
                MarcoHaptics.selection()
                self.currentScope = .fixedGroup(groupId: group.id)
                self.store.storage.setActiveSearchSourceGroupId(group.id, isPrivateSpace: isPriv)
                self.rebuildScopeStrip()
            }
            scopeStack.addArrangedSubview(chip)
        }

        // 3. One-time single / multi source selector pill
        let isAdHoc = currentScope.isOneTimeAdHoc
        let adHocTitle: String = {
            if isAdHoc {
                return SearchSourceScopeResolver.scopeSummary(
                    mode: currentScope,
                    groups: groups,
                    eligibleSites: sites
                ).badgeTitle
            }
            return "单次选源"
        }()
        let adHocChip = makeScopePill(
            title: adHocTitle,
            symbol: "checklist",
            isSelected: isAdHoc
        ) { [weak self] in
            self?.presentSourcePicker(initialTab: .oneTimeSelection)
        }
        scopeStack.addArrangedSubview(adHocChip)

        // 4. Manage / create fixed groups pill
        let manageChip = makeScopePill(
            title: groups.isEmpty ? "+ 固定分组" : "管理分组",
            symbol: "plus.circle",
            isSelected: false
        ) { [weak self] in
            self?.presentSourcePicker(initialTab: .fixedGroups)
        }
        scopeStack.addArrangedSubview(manageChip)
    }

    private func rebuildHistoryStrip() {
        for sub in historyStack.arrangedSubviews {
            historyStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        let history = store.storage.searchHistory(isPrivateSpace: store.isPrivacySpaceUnlocked)
        guard !history.isEmpty else {
            historyScrollView.isHidden = true
            return
        }
        historyScrollView.isHidden = false
        for kw in history.prefix(10) {
            let chip = UIButton(type: .system)
            chip.setTitle(kw, for: .normal)
            chip.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .medium)
            chip.setTitleColor(MarcoColors.secondaryText, for: .normal)
            chip.backgroundColor = MarcoColors.subtleFill
            chip.applyContinuousCorners(13)
            chip.contentEdgeInsets = UIEdgeInsets(top: 4, left: 10, bottom: 4, right: 10)
            chip.addAction(UIAction { [weak self] _ in
                guard let self = self else { return }
                MarcoHaptics.selection()
                self.inputTextField.text = kw
                self.promoteToFullSearch(executeImmediately: true)
            }, for: .touchUpInside)
            historyStack.addArrangedSubview(chip)
        }
    }

    private func makeScopePill(
        title: String,
        symbol: String?,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: isSelected ? .bold : .semibold)
        btn.setTitleColor(isSelected ? .white : MarcoColors.primaryText, for: .normal)
        btn.backgroundColor = isSelected ? MarcoColors.accentTint : MarcoColors.cardSurface
        btn.applyContinuousCorners(14)
        if !isSelected {
            btn.applyHairlineBorder()
        }
        if let symbol {
            btn.setImage(MarcoSymbols.image(symbol, pointSize: 11, weight: .semibold), for: .normal)
            btn.tintColor = isSelected ? .white : MarcoColors.accentTint
            btn.imageEdgeInsets = UIEdgeInsets(top: 0, left: -2, bottom: 0, right: 3)
        }
        btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        btn.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return btn
    }

    private func presentSourcePicker(initialTab: SearchSourcePickerSheetViewController.InitialTab) {
        MarcoHaptics.selection()
        inputTextField.resignFirstResponder()
        let picker = SearchSourcePickerSheetViewController(
            store: store,
            sites: eligibleSites(),
            currentMode: currentScope,
            initialTab: initialTab,
            onApplyScope: { [weak self] nextScope in
                guard let self = self else { return }
                self.currentScope = nextScope
                self.rebuildScopeStrip()
            },
            onGroupsChanged: { [weak self] in
                self?.rebuildScopeStrip()
            }
        )
        let options = MarcoModalOptions(
            detents: [.medium, .large],
            preferredFormSheetSize: CGSize(width: 440, height: 540),
            sourceView: nil,
            barButtonItem: nil,
            wrapInNavigationController: true
        )
        MarcoModalPresenter.present(picker, from: self, options: options)
    }

    // MARK: - Actions & Upward Grab-Handle Gesture

    @objc private func handleStateDidChange() {
        guard isViewLoaded else { return }
        rebuildScopeStrip()
        rebuildHistoryStrip()
    }

    @objc private func handleKeyboardWillChangeFrame(_ notification: Notification) {
        guard !isTransitioningOut,
              let userInfo = notification.userInfo,
              let endFrameScreen = userInfo[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
        else { return }
        let endFrame = view.convert(endFrameScreen, from: nil)
        // Only track bottom-docked keyboard overlap; ignore undocked/floating iPad keyboards
        let isBottomDocked = endFrame.intersects(view.bounds)
            && endFrame.height > 44
            && endFrame.maxY >= view.bounds.maxY - 24
        keyboardOverlapHeight = isBottomDocked ? max(0, view.bounds.maxY - endFrame.minY) : 0
        let duration = (userInfo[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval) ?? 0.25
        updateCardBottomOffset(animated: true, duration: duration)
    }

    @objc private func handleKeyboardWillHide(_ notification: Notification) {
        guard !isTransitioningOut else { return }
        keyboardOverlapHeight = 0
        let duration = (notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval) ?? 0.25
        updateCardBottomOffset(animated: true, duration: duration)
    }

    @objc private func handleBackdropTapped() {
        MarcoHaptics.light()
        dismissOverlay(animated: true)
    }

    @objc private func handleExpandButtonTapped() {
        MarcoHaptics.selection()
        let trimmed = inputTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        promoteToFullSearch(executeImmediately: !trimmed.isEmpty)
    }

    @objc private func handleSubmitTapped() {
        MarcoHaptics.selection()
        let trimmed = inputTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        promoteToFullSearch(executeImmediately: !trimmed.isEmpty)
    }

    @objc private func handleVerticalDrag(_ pan: UIPanGestureRecognizer) {
        guard !isTransitioningOut else { return }
        let translation = pan.translation(in: view)
        let velocity = pan.velocity(in: view)

        switch pan.state {
        case .began:
            grabberPill.backgroundColor = MarcoColors.accentTint.withAlphaComponent(0.85)

        case .changed:
            if translation.y < 0 {
                // Pulling upward: stretch card height & lift smoothly toward full SearchViewController
                let pullUp = min(220.0, -translation.y)
                let stretch = pullUp * 0.65
                extraSpaceView.isHidden = stretch <= 0.5
                cardExtraUpwardHeightConstraint?.constant = stretch
                cardShadowContainer.transform = CGAffineTransform(translationX: 0, y: -pullUp * 0.28)
                let progress = min(1.0, pullUp / 76.0)
                grabHintLabel.text = progress >= 0.82 ? "松手打开完整搜索页" : "继续上拉展开完整搜索"
                grabHintLabel.textColor = progress >= 0.82 ? MarcoColors.accentTint : MarcoColors.secondaryText
                backdropView.alpha = 1.0
                backdropView.backgroundColor = UIColor.black.withAlphaComponent(0.38 + 0.16 * progress)
            } else {
                // Pulling downward: glide card downward to dismiss
                extraSpaceView.isHidden = true
                cardExtraUpwardHeightConstraint?.constant = 0
                cardShadowContainer.transform = CGAffineTransform(translationX: 0, y: translation.y * 0.85)
                let fade = max(0.25, 1.0 - translation.y / 220.0)
                backdropView.backgroundColor = UIColor.black.withAlphaComponent(0.38)
                backdropView.alpha = fade
                grabHintLabel.text = "下拉收起"
                grabHintLabel.textColor = MarcoColors.secondaryText
            }

        case .ended:
            grabberPill.backgroundColor = MarcoColors.tertiaryText.withAlphaComponent(0.55)
            let outcome = SearchSourceScopeResolver.floatingSearchDragDecision(
                translationY: Double(translation.y),
                velocityY: Double(velocity.y)
            )
            switch outcome {
            case .expandToFullSearch:
                MarcoHaptics.medium()
                let trimmed = inputTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                promoteToFullSearch(executeImmediately: !trimmed.isEmpty)
            case .dismiss:
                MarcoHaptics.light()
                dismissOverlay(animated: true)
            case .settle:
                resetDragPoseAnimated()
            }

        case .cancelled, .failed:
            grabberPill.backgroundColor = MarcoColors.tertiaryText.withAlphaComponent(0.55)
            resetDragPoseAnimated()

        default:
            break
        }
    }

    private func resetDragPoseAnimated() {
        grabHintLabel.text = "上拉展开完整搜索"
        grabHintLabel.textColor = MarcoColors.secondaryText
        extraSpaceView.isHidden = true
        cardExtraUpwardHeightConstraint?.constant = 0
        UIView.animate(
            withDuration: 0.26,
            delay: 0,
            usingSpringWithDamping: 0.82,
            initialSpringVelocity: 0.4,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.cardShadowContainer.transform = .identity
            self.backdropView.backgroundColor = UIColor.black.withAlphaComponent(0.38)
            self.backdropView.alpha = 1.0
            self.view.layoutIfNeeded()
        }
    }

    private func promoteToFullSearch(executeImmediately: Bool) {
        guard !isTransitioningOut else { return }
        isTransitioningOut = true
        let query = inputTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let payload = HandoffPayload(
            query: query,
            scope: currentScope,
            shouldExecuteImmediately: executeImmediately && !query.isEmpty
        )
        inputTextField.resignFirstResponder()

        let finish = { [weak self] in
            guard let self = self else { return }
            let expandHandler = self.onExpandToFullSearch
            self.dismiss(animated: false) {
                expandHandler?(payload)
            }
        }
        if UIAccessibility.isReduceMotionEnabled || view.window == nil {
            finish()
            return
        }
        UIView.animate(
            withDuration: 0.20,
            delay: 0,
            options: [.curveEaseInOut, .beginFromCurrentState],
            animations: {
                self.cardShadowContainer.transform = CGAffineTransform(translationX: 0, y: -56)
                self.cardShadowContainer.alpha = 0.0
                self.backdropView.alpha = 0.0
            },
            completion: { _ in finish() }
        )
    }

    public func dismissOverlay(animated: Bool) {
        guard !isTransitioningOut else { return }
        isTransitioningOut = true
        inputTextField.resignFirstResponder()

        let finish = { [weak self] in
            guard let self = self else { return }
            let cb = self.onDismissed
            self.dismiss(animated: false) {
                cb?()
            }
        }
        if !animated || UIAccessibility.isReduceMotionEnabled || view.window == nil {
            finish()
            return
        }
        UIView.animate(
            withDuration: 0.20,
            delay: 0,
            options: [.curveEaseIn, .beginFromCurrentState],
            animations: {
                self.cardShadowContainer.transform = CGAffineTransform(translationX: 0, y: 48).scaledBy(x: 0.96, y: 0.96)
                self.cardShadowContainer.alpha = 0.0
                self.backdropView.alpha = 0.0
            },
            completion: { _ in finish() }
        )
    }

    // MARK: - UITextFieldDelegate

    public func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        handleSubmitTapped()
        return true
    }

    // MARK: - UIGestureRecognizerDelegate

    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
        let vel = pan.velocity(in: cardShadowContainer)
        // Prioritize vertical pull-up/pull-down over horizontal scroll inside scope/history strips
        return abs(vel.y) > abs(vel.x) * 1.15
    }
}
