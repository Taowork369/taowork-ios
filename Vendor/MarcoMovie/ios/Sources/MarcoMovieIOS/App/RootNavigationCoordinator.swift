// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Unified Persistent UITabBarController Shell with iPad/Duo Top Floating Liquid Glass Capsule & iPhone Bottom Dock

import MarcoIOSCore
import ObjectiveC
import UIKit

// MARK: - Primary App Sections

public enum AppSection: Int, CaseIterable, Hashable, Sendable {
    case home = 0
    case discover = 1
    case search = 2
    case live = 3
    case library = 4
    case settings = 5

    public var title: String {
        switch self {
        case .home: return "主页"
        case .discover: return "精选"
        case .search: return "搜索"
        case .live: return "直播"
        case .library: return "我的"
        case .settings: return "设置"
        }
    }

    public var sidebarTitle: String {
        switch self {
        case .home: return "主页"
        case .discover: return "精选发现"
        case .search: return "搜索"
        case .live: return "电视直播"
        case .library: return "我的"
        case .settings: return "设置"
        }
    }

    public var symbolName: String {
        switch self {
        case .home: return "house"
        case .discover: return "sparkles"
        case .search: return "magnifyingglass"
        case .live: return "play.tv"
        case .library: return "person.crop.circle"
        case .settings: return "gearshape"
        }
    }

    public var selectedSymbolName: String {
        switch self {
        case .home: return "house.fill"
        case .discover: return "sparkles"
        case .search: return "magnifyingglass"
        case .live: return "play.tv.fill"
        case .library: return "person.crop.circle.fill"
        case .settings: return "gearshape.fill"
        }
    }

    /// Strictly 4 primary compact-width iPhone tabs (`主页 / 直播 / 我的 / 设置`).
    /// Search lives in the detached right circular glass button; `.discover` is a pushed route alias ONLY.
    public static let compactTabs: [AppSection] = [.home, .live, .library, .settings]

    /// Primary iPad / iPhone Duo top floating Liquid Glass capsule tabs (`主页 / 直播 / 我的 / 设置`).
    /// Search lives in the paired sibling Liquid Glass pill inside `MarcoPadTopTabBarView`.
    public static let padTopTabs: [AppSection] = [.home, .live, .library, .settings]

    /// Alias of `padTopTabs` driving `MarcoPadTopTabBarView`.
    public static let padTopBarItems: [AppSection] = [.home, .live, .library, .settings]

    /// Legacy compatibility array preserved for tests inspecting the 5 primary top-level destinations.
    public static let regularSidebarItems: [AppSection] = [.home, .search, .live, .library, .settings]
}

// MARK: - Compact Floating Dock Ownership

public enum MarcoDockOwner: Equatable, Sendable {
    case home
    case rootTab
    case curated
    case hidden
}

// MARK: - UIViewController Ancestor Lookup

public extension UIViewController {
    /// Walks the parent/presenting chain to find the owning `RootNavigationCoordinator`.
    var marcoRootCoordinator: RootNavigationCoordinator? {
        var current: UIViewController? = self
        while let vc = current {
            if let coordinator = vc as? RootNavigationCoordinator {
                return coordinator
            }
            current = vc.parent ?? vc.presentingViewController
        }
        return nil
    }
}

// MARK: - Left-Edge Interactive Pop Gesture Coordinator (Supports Hidden Navigation Bars)

private var marcoInteractivePopDelegateKey: UInt8 = 0

/// Shared coordinator that attaches and maintains `MarcoInteractivePopDelegate` on any `UINavigationController`
/// so left-edge interactive swipe-back stays reliable even when navigation bars are hidden.
internal enum MarcoInteractivePopCoordinator {
    static func install(on nav: UINavigationController) {
        let popDelegate: MarcoInteractivePopDelegate
        if let existing = objc_getAssociatedObject(nav, &marcoInteractivePopDelegateKey) as? MarcoInteractivePopDelegate {
            popDelegate = existing
        } else {
            let created = MarcoInteractivePopDelegate(navigationController: nav)
            objc_setAssociatedObject(
                nav,
                &marcoInteractivePopDelegateKey,
                created,
                .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
            popDelegate = created
        }
        nav.interactivePopGestureRecognizer?.delegate = popDelegate
        nav.interactivePopGestureRecognizer?.isEnabled = true
    }

    static func hasInstalledDelegate(on nav: UINavigationController) -> Bool {
        guard let existing = objc_getAssociatedObject(nav, &marcoInteractivePopDelegateKey) as? MarcoInteractivePopDelegate,
              let current = nav.interactivePopGestureRecognizer?.delegate
        else { return false }
        return current === existing
    }

    static func ensureActive(on nav: UINavigationController) {
        if let existing = objc_getAssociatedObject(nav, &marcoInteractivePopDelegateKey) as? MarcoInteractivePopDelegate {
            if nav.interactivePopGestureRecognizer?.delegate == nil
                || nav.interactivePopGestureRecognizer?.delegate !== existing
            {
                nav.interactivePopGestureRecognizer?.delegate = existing
            }
        }
        nav.interactivePopGestureRecognizer?.isEnabled = nav.viewControllers.count > 1
    }
}

/// Enables reliable left-edge interactive swipe-back across every `UINavigationController`,
/// including screens whose navigation bar is intentionally hidden (`VideoDetail`, `CuratedPosterWall`,
/// `StudioRibbonHelix`) while yielding cleanly to horizontal carousels & 3D Ribbon Helix pans away from the edge.
private final class MarcoInteractivePopDelegate: NSObject, UIGestureRecognizerDelegate {
    private weak var navigationController: UINavigationController?

    init(navigationController: UINavigationController) {
        self.navigationController = navigationController
        super.init()
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let nav = navigationController,
              gestureRecognizer === nav.interactivePopGestureRecognizer
        else { return true }
        return nav.viewControllers.count > 1 && nav.transitionCoordinator == nil
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let nav = navigationController,
              gestureRecognizer === nav.interactivePopGestureRecognizer
        else { return true }
        return nav.viewControllers.count > 1
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard let nav = navigationController,
              gestureRecognizer === nav.interactivePopGestureRecognizer,
              nav.viewControllers.count > 1
        else { return false }

        let edgeX: CGFloat? = {
            if gestureRecognizer.numberOfTouches > 0 {
                return gestureRecognizer.location(in: nav.view).x
            }
            if otherGestureRecognizer.numberOfTouches > 0 {
                return otherGestureRecognizer.location(in: nav.view).x
            }
            return nil
        }()

        if let x = edgeX {
            // Prioritize left-edge swipe-back within Apple's 44pt edge band over every scroll/pan recognizer.
            return x <= 44.0
        }
        // When UIKit evaluates failure dependencies before touch coordinates populate,
        // require pan gestures (including UIScrollView carousels) to wait for the screen-edge pop recognizer;
        // UIScreenEdgePanGestureRecognizer fails immediately for touches outside the left edge.
        return otherGestureRecognizer is UIPanGestureRecognizer
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard let nav = navigationController,
              gestureRecognizer === nav.interactivePopGestureRecognizer
        else { return false }
        return false
    }
}

// MARK: - Root Navigation Coordinator (Unified Persistent UITabBarController Shell)

/// Unified zero-state-loss Apple native application shell:
/// - Mounts a SINGLE persistent `UITabBarController` (with default `tabBar` hidden) hosting the 4 persistent
///   `UINavigationController` stacks (`.home`, `.live`, `.library`, `.settings`), NEVER destroying the shell
///   or child view controllers across rotations or size-class transitions.
/// - **Compact Width (`.compactPhone` / `.duoOuterCompact`)**: Native bottom floating Liquid Glass `MarcoFloatingDockView`.
/// - **Regular Width (`.padPortrait` / `.padLandscape` / `.duoInnerLandscape` / `.duoInnerPortrait`)**:
///   Centered top floating Liquid Glass capsule `MarcoPadTopTabBarView` with `.formSheet` (`780x660`) two-column
///   Settings modal and `additionalSafeAreaInsets.left == 0`, `additionalSafeAreaInsets.right == 0` guaranteed.
/// - **Partial Fold Book (`.duoPartiallyFolded` / `.bookVertical`)**: Compact top floating Liquid Glass capsule
///   strictly inside `leadingPaneRect` (`maxX <= hingeOcclusionRect.minX`) and single-pane Settings modal inside `singlePaneModalRect`.
/// - **Partial Fold Tabletop (`.duoPartiallyFolded` / `.tabletopHorizontal`)**: Navigation capsule docked in
///   `bottomDeckPaneRect` avoiding the horizontal crease, automatically hiding on pushed media / player views.
public final class RootNavigationCoordinator: UIViewController,
    UINavigationControllerDelegate
{
    public static let compactDockSafeAreaInset: CGFloat = 78

    public private(set) var activeSection: AppSection = .home
    public private(set) var dockOwner: MarcoDockOwner = .home

    private var embeddedShellController: UIViewController?
    private var rootTabBarController: UITabBarController?
    private var sectionNavControllers: [AppSection: UINavigationController] = [:]

    // Bottom floating dock (`.compactPhone`, `.duoInnerPortrait`, `.duoPartiallyFolded` Tabletop)
    private var floatingDockView: MarcoFloatingDockView?
    private var compactDockBottomConstraint: NSLayoutConstraint?
    private var dynamicPillDockView: MarcoDynamicPillDockView?
    private var dynamicPillBottomConstraint: NSLayoutConstraint?
    private var dynamicPillStyleOverrideForTesting: IosBottomDockStyle?
    private var dynamicPillPosterToken: PosterImageLoadToken?
    private var lastDynamicPillResumePosterUrl: String = ""
    private var lastDynamicPillResumePosterImage: UIImage?
    private var lastDynamicPillDataSignature: String = ""
    private var wasShowingPlaybackOrDetail: Bool = false
    private var lastObservedHistoryUpdatedMs: Int64 = 0
    private var dynamicPillPreviousScrollOffsetY: CGFloat = 0
    private var dynamicPillScrollIdleWorkItem: DispatchWorkItem?
    private var editorialTopBarView: MarcoEditorialTopBarView?
    private var homeEditorialOverDarkHero: Bool = true
    private var homeEditorialScrolled: Bool = false
    private var homeEditorialBackdropColor: UIColor?
    private var lastAppliedEditorialTopBarHidden: Bool?
    private var lastEditorialTopBarSection: AppSection?
    private weak var activeDockStyleToastView: UIView?
    private var editorialSwipePanGesture: UIPanGestureRecognizer?
    private var editorialSwipeStartSection: AppSection?

    // Dual-edge vertical Liquid Glass dock (`.duoOuterCompact`, `.duoOuterLandscape`, `.duoInnerLandscape`, Book)
    // Center axis pinned at 48pt from physical edge (`trailing = -20pt` / `leading = +20pt` standard 56pt; `-22pt`/`+22pt` compact 52pt)
    private var verticalSideDockView: MarcoVerticalSideDockView?
    private var verticalSideDockLeadingConstraint: NSLayoutConstraint?
    private var verticalSideDockTrailingConstraint: NSLayoutConstraint?
    private var verticalSideDockWidthConstraint: NSLayoutConstraint?

    // Top floating Liquid Glass capsule (iPadOS `.padPortrait`, `.padLandscape`)
    private var padTopTabBarView: MarcoPadTopTabBarView?
    private var padTopBarCenterXConstraint: NSLayoutConstraint?
    private var padTopBarTopConstraint: NSLayoutConstraint?
    private var padTopBarMaxWidthConstraint: NSLayoutConstraint?
    private var padTopBarHeightConstraint: NSLayoutConstraint?
    private var padTopBarTrailingGuardConstraint: NSLayoutConstraint?

    // Presented Settings modal state (iPad `.formSheet`)
    private weak var presentedSettingsNav: UINavigationController?
    private weak var presentedSettingsController: SettingsSplitViewController?
    private weak var activeFloatingSearchController: MarcoFloatingSearchOverlayController?

    // Shared chrome visibility, scroll collapse, posture tracking & prewarm state
    private var dockHideReasons = Set<String>()
    private var homeDockCollapseProgress: CGFloat = 0
    private var lastHomeScrollOffsetY: CGFloat = 0
    private var lastAppliedDockHidden: Bool?
    private var lastAppliedDockCollapseTarget: CGFloat?
    private var lastAppliedBottomDockStyle: IosBottomDockStyle?
    private var lastAppliedTopBarHidden: Bool?
    private var lastAppliedVerticalDockHidden: Bool?
    private var lastChromeUsesBottomDock: Bool?
    private var suppressNonDraggingScrollCollapseUntil: CFTimeInterval = 0
    private var lastAppliedOrientationPolicy: DuoSupportedOrientationPolicy?
    private var lastAppliedPostureKey: String = ""
    private var lastBroadcastPostureSnapshot: MarcoPostureSnapshot?
    private var isHandlingPostureNotification = false
    private var hasScheduledTabPrewarm = false

    // V24 rotation-transition debounce guard: prevents mid-rotation orientation-policy feedback loops
    // and converges `applyPostureChrome` + `.marcoDevicePostureDidChange` to strictly once in
    // `alongsideTransition` + once in `completion`.
    private var isRotationTransitionInFlight = false
    private var pendingRotationTransitionCount = 0
    private var pendingOrientationPolicyRefreshAfterTransition = false
    private var rotationTransitionTargetSize: CGSize?
    private var rotationTransitionTargetTraits: UITraitCollection?
    private var hasDispatchedRotationAlongsideApply = false

    // Persistent cached root pages (NEVER wiped across posture or orientation transitions)
    private var cachedControllers: [AppSection: UIViewController] = [:]

    private var effectiveBottomDockStyle: IosBottomDockStyle {
        if let override = dynamicPillStyleOverrideForTesting {
            return override
        }
        #if DEBUG || targetEnvironment(simulator)
        if SimulatorVerificationHook.isVerifyModeEnabled
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        {
            return .classicDock
        }
        #endif
        return AppStateStore.shared.storage.preferences().iosBottomDockStyle
    }

    // MARK: - Testing Hooks

    /// Exposes active shell chrome posture across compact-width, all 6 iPhone Duo postures, and iPadOS form factors.
    public var currentShellModeDescriptionForTesting: String {
        guard embeddedShellController != nil else { return "none" }
        let snapshot = resolveCurrentPostureSnapshot()
        switch snapshot.posture {
        case .compactPhone, .duoInnerPortrait:
            return "compactDock"
        case .duoOuterCompact, .duoOuterLandscape, .duoInnerLandscape:
            return "duoVerticalSideDock"
        case .duoPartiallyFolded:
            return snapshot.isDuoTabletop ? "duoTabletop" : "duoBookVerticalSideDock"
        case .padPortrait, .padLandscape:
            return "padTopCapsule"
        }
    }

    public var padTopTabBarViewForTesting: MarcoPadTopTabBarView? {
        padTopTabBarView
    }

    public var floatingDockViewForTesting: MarcoFloatingDockView? {
        floatingDockView
    }

    public var dynamicPillDockViewForTesting: MarcoDynamicPillDockView? {
        dynamicPillDockView
    }

    public var editorialTopBarViewForTesting: MarcoEditorialTopBarView? {
        editorialTopBarView
    }

    public func setBottomDockStyleOverrideForTesting(_ style: IosBottomDockStyle?) {
        dynamicPillStyleOverrideForTesting = style
        lastAppliedBottomDockStyle = nil
        lastAppliedDockHidden = nil
        lastAppliedEditorialTopBarHidden = nil
        lastEditorialTopBarSection = nil
        syncDynamicPillLiveData(force: true)
        applyPostureChrome(overrideSize: nil, traits: traitCollection, animated: false, force: true)
    }

    public func updateHomeEditorialTopBarPolarity(
        overDarkHero: Bool,
        scrolled: Bool,
        backdropColor: UIColor? = nil
    ) {
        homeEditorialOverDarkHero = overDarkHero
        homeEditorialScrolled = scrolled
        if let backdropColor {
            homeEditorialBackdropColor = backdropColor
        }
        guard (activeSection == .home || activeSection == .discover), dockOwner == .home else {
            return
        }
        if let bar = editorialTopBarView {
            bar.setOverDarkHero(overDarkHero, animated: true)
            bar.setContentScrolled(scrolled, animated: true)
        }
        dynamicPillDockView?.setOverDarkBackdrop(
            overDarkHero,
            tintColor: overDarkHero ? homeEditorialBackdropColor : nil,
            animated: true
        )
    }

    public var verticalSideDockViewForTesting: MarcoVerticalSideDockView? {
        verticalSideDockView
    }

    public var currentPostureSnapshotForTesting: MarcoPostureSnapshot {
        resolveCurrentPostureSnapshot()
    }

    public var activeSectionForTesting: AppSection {
        activeSection
    }

    public var isRotationTransitionInFlightForTesting: Bool {
        isRotationTransitionInFlight
    }

    // MARK: - Lifecycle

    deinit {
        dynamicPillScrollIdleWorkItem?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = MarcoColors.canvasBackground
        installPersistentShellIfNeeded()
        MarcoFormFactorPostureCoordinator.shared.attachLivePostureMonitoring(to: view)

        if #available(iOS 17.0, *) {
            registerForTraitChanges(
                [
                    UITraitHorizontalSizeClass.self,
                    UITraitVerticalSizeClass.self,
                    UITraitUserInterfaceIdiom.self,
                ]
            ) { (self: RootNavigationCoordinator, _: UITraitCollection) in
                guard !self.isRotationTransitionInFlight else { return }
                self.applyPostureChrome(overrideSize: nil, traits: self.traitCollection, animated: false, force: true)
            }
        }

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDevicePostureDidChange),
            name: .marcoDevicePostureDidChange,
            object: nil
        )
        for name: Notification.Name in [
            .marcoStateDidChange,
            .marcoSiteDidChange,
            .marcoPrivacyDidChange,
            .marcoThemeDidChange,
            .marcoAppDidRecoverFromBackground,
        ] {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(handleDynamicPillStateDidChange),
                name: name,
                object: nil
            )
        }
        syncDynamicPillLiveData(force: true)
        applyPostureChrome(overrideSize: nil, traits: traitCollection, animated: false, force: true)
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MarcoFormFactorPostureCoordinator.shared.attachLivePostureMonitoring(to: view)
        applyPostureChrome(overrideSize: nil, traits: traitCollection, animated: false, force: false)
        refreshSupportedInterfaceOrientationsIfNeeded(force: true)
        scheduleTabPrewarmIfNeeded()
        setNeedsStatusBarAppearanceUpdate()
    }

    public override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        guard !isRotationTransitionInFlight else { return }
        applyPostureChrome(overrideSize: nil, traits: traitCollection, animated: false, force: false)
    }

    public override func updateViewConstraints() {
        // Read iOS 27.1+ `UIView.reservedRegionsOfKind:` inside `updateViewConstraints()` so UIKit tracks
        // active/inactive fold & occlusion regions and re-invokes layout when the Duo folds/unfolds.
        MarcoFormFactorPostureCoordinator.shared.touchReservedRegionsForUIKitTracking(on: view)
        super.updateViewConstraints()
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard !isRotationTransitionInFlight else { return }
        // Live re-query on every settled layout pass (never skips due to cached empty reservedRegions).
        applyPostureChrome(overrideSize: nil, traits: traitCollection, animated: false, force: false)
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard isViewLoaded, !isRotationTransitionInFlight else { return }
        applyPostureChrome(overrideSize: nil, traits: traitCollection, animated: false, force: true)
    }

    public override func willTransition(
        to newCollection: UITraitCollection,
        with coordinator: UIViewControllerTransitionCoordinator
    ) {
        super.willTransition(to: newCollection, with: coordinator)
        guard isViewLoaded else { return }
        beginCoalescedRotationTransition(
            targetSize: nil,
            targetTraits: newCollection,
            coordinator: coordinator
        )
    }

    public override func viewWillTransition(
        to size: CGSize,
        with coordinator: UIViewControllerTransitionCoordinator
    ) {
        super.viewWillTransition(to: size, with: coordinator)
        guard isViewLoaded else { return }
        beginCoalescedRotationTransition(
            targetSize: size,
            targetTraits: nil,
            coordinator: coordinator
        )
    }

    private func beginCoalescedRotationTransition(
        targetSize: CGSize?,
        targetTraits: UITraitCollection?,
        coordinator: UIViewControllerTransitionCoordinator
    ) {
        if let targetSize, targetSize.width > 0, targetSize.height > 0 {
            rotationTransitionTargetSize = targetSize
        }
        if let targetTraits {
            rotationTransitionTargetTraits = targetTraits
        }
        suppressNonDraggingScrollCollapseUntil = CACurrentMediaTime() + 0.65

        let isFirstRegistration = !isRotationTransitionInFlight
        isRotationTransitionInFlight = true
        pendingRotationTransitionCount += 1
        if isFirstRegistration {
            hasDispatchedRotationAlongsideApply = false
        }

        coordinator.animate(alongsideTransition: { [weak self] _ in
            guard let self = self, self.isViewLoaded else { return }
            guard !self.hasDispatchedRotationAlongsideApply else { return }
            self.hasDispatchedRotationAlongsideApply = true
            let effectiveSize = self.rotationTransitionTargetSize
            let effectiveTraits = self.rotationTransitionTargetTraits ?? self.traitCollection
            self.applyPostureChrome(overrideSize: effectiveSize, traits: effectiveTraits, animated: false, force: true)
            self.view.layoutIfNeeded()
        }) { [weak self] _ in
            guard let self = self else { return }
            self.pendingRotationTransitionCount = max(0, self.pendingRotationTransitionCount - 1)
            guard self.pendingRotationTransitionCount == 0 else { return }
            let finalTraits = self.rotationTransitionTargetTraits ?? self.traitCollection
            self.rotationTransitionTargetSize = nil
            self.rotationTransitionTargetTraits = nil
            self.hasDispatchedRotationAlongsideApply = false
            self.isRotationTransitionInFlight = false
            guard self.isViewLoaded else { return }
            self.applyPostureChrome(overrideSize: nil, traits: finalTraits, animated: false, force: true)
            let needsDeferredRefresh = self.pendingOrientationPolicyRefreshAfterTransition
            self.pendingOrientationPolicyRefreshAfterTransition = false
            self.refreshSupportedInterfaceOrientationsIfNeeded(force: needsDeferredRefresh)
        }
    }

    @objc private func handleDevicePostureDidChange() {
        guard isViewLoaded, view.window != nil, !isHandlingPostureNotification, !isRotationTransitionInFlight else { return }
        isHandlingPostureNotification = true
        defer { isHandlingPostureNotification = false }
        applyPostureChrome(overrideSize: nil, traits: traitCollection, animated: false, force: true)
        refreshSupportedInterfaceOrientationsIfNeeded(force: true)
        view.setNeedsLayout()
    }

    // MARK: - Status Bar & Orientation Policy

    private func refreshSupportedInterfaceOrientationsIfNeeded(force: Bool = false) {
        if isRotationTransitionInFlight {
            pendingOrientationPolicyRefreshAfterTransition = true
            return
        }
        let posture = resolveCurrentPostureSnapshot()
        let policy = DuoPostureLayoutMath.supportedOrientationPolicy(
            for: posture.metrics,
            isPadIdiom: UIDevice.current.userInterfaceIdiom == .pad
        )
        guard force || policy != lastAppliedOrientationPolicy else { return }
        lastAppliedOrientationPolicy = policy
        if #available(iOS 16.0, *) {
            setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }

    public override var prefersStatusBarHidden: Bool {
        false
    }

    public override var preferredStatusBarStyle: UIStatusBarStyle {
        .default
    }

    public override var childForStatusBarHidden: UIViewController? {
        nil
    }

    public override var childForStatusBarStyle: UIViewController? {
        currentActiveNavigationController()?.topViewController
    }

    public override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        let posture = resolveCurrentPostureSnapshot()
        switch DuoPostureLayoutMath.supportedOrientationPolicy(
            for: posture.metrics,
            isPadIdiom: UIDevice.current.userInterfaceIdiom == .pad
        ) {
        case .all:
            return .all
        case .allButUpsideDown:
            return .allButUpsideDown
        case .portrait:
            return .portrait
        }
    }

    public override var shouldAutorotate: Bool {
        true
    }

    public override var preferredInterfaceOrientationForPresentation: UIInterfaceOrientation {
        .portrait
    }

    // MARK: - Magic Keyboard Shortcuts

    public override var canBecomeFirstResponder: Bool { true }

    public override var keyCommands: [UIKeyCommand]? {
        [
            UIKeyCommand(title: "搜索影片", action: #selector(shortcutSearch), input: "f", modifierFlags: .command),
            UIKeyCommand(title: "打开设置", action: #selector(shortcutSettings), input: ",", modifierFlags: .command),
            UIKeyCommand(title: "主页", action: #selector(shortcutTab1), input: "1", modifierFlags: .command),
            UIKeyCommand(title: "电视直播", action: #selector(shortcutTab2), input: "2", modifierFlags: .command),
            UIKeyCommand(title: "我的", action: #selector(shortcutTab3), input: "3", modifierFlags: .command),
            UIKeyCommand(title: "设置", action: #selector(shortcutTab4), input: "4", modifierFlags: .command),
            UIKeyCommand(title: "关闭弹窗或锁定隐私", action: #selector(shortcutEscape), input: UIKeyCommand.inputEscape, modifierFlags: []),
        ]
    }

    @objc private func shortcutSearch() { presentFloatingSearchOverlay() }
    @objc private func shortcutSettings() { selectSection(.settings) }
    @objc private func shortcutTab1() { selectSection(.home) }
    @objc private func shortcutTab2() { selectSection(.live) }
    @objc private func shortcutTab3() { selectSection(.library) }
    @objc private func shortcutTab4() { selectSection(.settings) }

    @objc private func shortcutEscape() {
        if let floating = activeFloatingSearchController, floating.presentingViewController != nil {
            floating.dismissOverlay(animated: true)
        } else if let presented = presentedViewController {
            presented.dismiss(animated: true)
        } else if AppStateStore.shared.isPrivacySpaceUnlocked {
            AppStateStore.shared.lockPrivacySpace()
        }
    }

    // MARK: - Public Navigation API

    public var isFloatingSearchPresentedForTesting: Bool {
        activeFloatingSearchController?.presentingViewController != nil
    }

    public var floatingSearchOverlayForTesting: MarcoFloatingSearchOverlayController? {
        activeFloatingSearchController
    }

    public func presentFloatingSearchForTesting(initialQuery: String = "", animated: Bool = false) {
        presentFloatingSearchOverlay(
            initialQuery: initialQuery,
            animated: animated,
            autoFocusKeyboard: false
        )
    }

    /// Backwards-compatible alias forwarding to `selectSection(_:)`.
    public func navigate(to section: AppSection) {
        selectSection(section)
    }

    public func selectSection(_ section: AppSection) {
        if section == .discover {
            pushCuratedPosterWall(initialPresetId: nil, animated: true)
            return
        }

        if section == .search {
            pushSearch(query: nil, animated: true)
            return
        }

        let snapshot = resolveCurrentPostureSnapshot()
        if section == .settings && snapshot.usesTopGlassCapsuleNav {
            // Regular-width (iPad & unfolded foldable) and partial-fold Book: open Settings as modal sheet while keeping the underlying active tab intact.
            let visualTab: AppSection = (activeSection == .discover || activeSection == .settings) ? .home : activeSection
            padTopTabBarView?.setSelectedSection(visualTab, animated: false)
            presentPadSettingsFormSheet(initialCategory: nil, animated: true)
            return
        }

        if let settingsNav = presentedSettingsNav, settingsNav.presentingViewController != nil {
            settingsNav.dismiss(animated: true)
        }

        let previousSection = activeSection
        activeSection = section
        switchTab(
            to: section,
            popIfSameTab: previousSection == section || (section == .home && previousSection == .discover)
        )
    }

    /// Single-tap Search entry point: presents the floating search overlay with upward pull handle (`拉手`).
    /// Dragging upward or submitting seamlessly promotes into the full `SearchViewController`.
    public func presentFloatingSearchOverlay(
        initialQuery: String = "",
        animated: Bool = true,
        autoFocusKeyboard: Bool = true
    ) {
        if let active = activeFloatingSearchController, active.presentingViewController != nil {
            return
        }
        // If user is already inside the full SearchViewController, avoid stacking a redundant overlay.
        if let nav = currentActiveNavigationController(), nav.topViewController is SearchViewController {
            return
        }

        let presentBlock: () -> Void = { [weak self] in
            guard let self = self else { return }
            guard self.presentedViewController == nil else { return }
            let overlay = MarcoFloatingSearchOverlayController(
                store: AppStateStore.shared,
                initialQuery: initialQuery,
                initialScope: nil,
                autoFocusKeyboard: autoFocusKeyboard,
                animateEntrance: animated
            )
            overlay.onExpandToFullSearch = { [weak self] payload in
                guard let self = self else { return }
                self.activeFloatingSearchController = nil
                self.pushSearch(
                    query: payload.shouldExecuteImmediately ? payload.query : nil,
                    prefillQuery: payload.shouldExecuteImmediately ? nil : payload.query,
                    scope: payload.scope,
                    animated: animated
                )
            }
            overlay.onDismissed = { [weak self] in
                self?.activeFloatingSearchController = nil
            }
            self.activeFloatingSearchController = overlay
            self.present(overlay, animated: false)
        }

        if let settingsNav = presentedSettingsNav, settingsNav.presentingViewController != nil {
            settingsNav.dismiss(animated: false, completion: presentBlock)
        } else {
            presentBlock()
        }
    }

    public func openSearch(withQuery query: String? = nil) {
        let trimmed = query?.trimmingCharacters(in: .whitespacesAndNewlines)
        if let nonEmpty = trimmed, !nonEmpty.isEmpty {
            if let settingsNav = presentedSettingsNav, settingsNav.presentingViewController != nil {
                settingsNav.dismiss(animated: false)
            }
            pushSearch(query: nonEmpty, animated: true)
            return
        }
        presentFloatingSearchOverlay()
    }

    public func setDockHidden(_ hidden: Bool, reason: String) {
        if hidden {
            dockHideReasons.insert(reason)
        } else {
            dockHideReasons.remove(reason)
        }
        let snapshot = resolveCurrentPostureSnapshot()
        applyChromeVisibility(for: snapshot, animated: true)
        NotificationCenter.default.post(
            name: .marcoDockVisibilityDidChange,
            object: self,
            userInfo: ["hidden": !dockHideReasons.isEmpty, "reason": reason]
        )
    }

    public func setDockOwner(_ owner: MarcoDockOwner, animated: Bool = true) {
        dockOwner = owner
        let snapshot = resolveCurrentPostureSnapshot()
        applyChromeVisibility(for: snapshot, animated: animated)
    }

    /// 120Hz zero-allocation scroll update: NEVER spawns spring animations during dragging or inertia!
    public func updateHomeScrollOffset(_ offsetY: CGFloat, isDragging: Bool) {
        let deltaY = offsetY - dynamicPillPreviousScrollOffsetY
        dynamicPillPreviousScrollOffsetY = offsetY
        lastHomeScrollOffsetY = offsetY
        guard resolveCurrentPostureSnapshot().usesBottomFloatingDock, dockOwner == .home else { return }
        let useDynamicPill = (effectiveBottomDockStyle == .dynamicPill)

        if useDynamicPill {
            dynamicPillScrollIdleWorkItem?.cancel()
            dynamicPillScrollIdleWorkItem = nil

            if !isDragging && CACurrentMediaTime() < suppressNonDraggingScrollCollapseUntil {
                homeDockCollapseProgress = 0
                lastAppliedDockCollapseTarget = 0
                dynamicPillDockView?.setScrollMinimized(false, animated: false)
                return
            }

            let currentlyMinimized = dynamicPillDockView?.isScrollMinimized ?? false
            let wantMinimized = DynamicPillDeckMath.resolveScrollMinimizedState(
                offsetY: Double(offsetY),
                deltaY: Double(deltaY),
                currentlyMinimized: currentlyMinimized
            )
            homeDockCollapseProgress = wantMinimized ? 1.0 : 0.0
            lastAppliedDockCollapseTarget = homeDockCollapseProgress
            dynamicPillDockView?.setScrollMinimized(wantMinimized, animated: true)

            if wantMinimized {
                let idleWork = DispatchWorkItem { [weak self] in
                    guard let self = self,
                          self.effectiveBottomDockStyle == .dynamicPill,
                          self.dockOwner == .home
                    else { return }
                    self.homeDockCollapseProgress = 0
                    self.lastAppliedDockCollapseTarget = 0
                    self.dynamicPillDockView?.setScrollMinimized(false, animated: true)
                }
                dynamicPillScrollIdleWorkItem = idleWork
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.42, execute: idleWork)
            }
            return
        }

        if !isDragging && CACurrentMediaTime() < suppressNonDraggingScrollCollapseUntil {
            if homeDockCollapseProgress > 0.002 || (floatingDockView?.collapseProgress ?? 0) > 0.002 {
                homeDockCollapseProgress = 0
                lastAppliedDockCollapseTarget = 0
                floatingDockView?.updateScrollCollapseProgress(0)
            }
            return
        }

        let targetProgress: CGFloat
        if offsetY <= 24 {
            targetProgress = 0
        } else if offsetY >= 172 {
            targetProgress = 1
        } else {
            targetProgress = (offsetY - 24) / (172 - 24)
        }
        homeDockCollapseProgress = targetProgress
        lastAppliedDockCollapseTarget = targetProgress
        floatingDockView?.updateScrollCollapseProgress(targetProgress)
    }

    /// Re-syncs contextual top buttons on `MarcoVerticalSideDockView` from the active top view controller.
    public func refreshVerticalSideDockContext() {
        guard isViewLoaded else { return }
        let snapshot = resolveCurrentPostureSnapshot()
        syncVerticalSideDockContext(for: snapshot)
    }

    /// Executes a single `UIViewPropertyAnimator` settle snap once dragging/deceleration ends.
    public func settleHomeDockAfterDrag() {
        guard resolveCurrentPostureSnapshot().usesBottomFloatingDock, dockOwner == .home else { return }
        let useDynamicPill = (effectiveBottomDockStyle == .dynamicPill)
        if useDynamicPill {
            // As soon as scrolling stops, smoothly expand the slim Logo+Text card back into the full Dynamic Pill.
            dynamicPillScrollIdleWorkItem?.cancel()
            dynamicPillScrollIdleWorkItem = nil
            homeDockCollapseProgress = 0
            lastAppliedDockCollapseTarget = 0
            dynamicPillDockView?.setScrollMinimized(false, animated: true)
            return
        }
        if CACurrentMediaTime() < suppressNonDraggingScrollCollapseUntil {
            homeDockCollapseProgress = 0
            lastAppliedDockCollapseTarget = 0
            floatingDockView?.settleCollapseProgress(0, animated: false)
            return
        }
        let snapped: CGFloat = (homeDockCollapseProgress >= 0.45 && lastHomeScrollOffsetY > 64) ? 1.0 : 0.0
        homeDockCollapseProgress = snapped
        lastAppliedDockCollapseTarget = snapped
        floatingDockView?.settleCollapseProgress(snapped, animated: true)
    }

    /// Pushes `CuratedPosterWallViewController` onto Home's navigation stack (never a separate tab).
    public func pushCuratedPosterWall(
        initialPresetId: String? = nil,
        customTitle: String? = nil,
        customSubtitle: String? = nil,
        initialVideos: [CmsVideo]? = nil,
        sourceViewProvider: (() -> UIView?)? = nil,
        animated: Bool = true
    ) {
        if activeSection != .home && activeSection != .discover {
            selectSection(.home)
        }
        activeSection = .discover

        let wall = CuratedPosterWallViewController(
            store: AppStateStore.shared,
            initialPresetId: initialPresetId,
            customTitle: customTitle,
            customSubtitle: customSubtitle,
            initialVideos: initialVideos
        )
        wall.onRequestSearch = { [weak self] keyword in
            self?.openSearch(withQuery: keyword)
        }

        if let homeNav = homeNavigationController() {
            if homeNav.topViewController is CuratedPosterWallViewController {
                var stack = homeNav.viewControllers
                stack.removeLast()
                stack.append(wall)
                homeNav.setViewControllers(stack, animated: animated)
            } else if let provider = sourceViewProvider {
                MarcoZoomTransitionHelper.push(wall, on: homeNav, from: provider, animated: animated)
            } else {
                homeNav.pushViewController(wall, animated: animated)
            }
            setDockOwner(.curated, animated: animated)
        } else {
            MarcoModalPresenter.present(
                wall,
                from: self,
                options: MarcoModalOptions(detents: [.large], wrapInNavigationController: true),
                animated: animated
            )
        }
    }

    /// Pushes `StudioRibbonHelixViewController` onto Home's navigation stack with optional zoom transition
    /// and hides floating navigation chrome cleanly while inside the immersive 3D Ribbon Helix.
    public func pushStudioRibbonHelix(
        initialPresetId: String = "marvel",
        customTitle: String? = nil,
        customSubtitle: String? = nil,
        initialVideos: [CmsVideo]? = nil,
        sourceViewProvider: (() -> UIView?)? = nil,
        animated: Bool = true
    ) {
        if activeSection != .home && activeSection != .discover {
            selectSection(.home)
        }
        activeSection = .discover

        let helix = StudioRibbonHelixViewController(
            store: AppStateStore.shared,
            initialPresetId: initialPresetId,
            initialTitle: customTitle,
            initialSubtitle: customSubtitle,
            initialVideos: initialVideos ?? []
        )

        if let homeNav = homeNavigationController() {
            if let provider = sourceViewProvider {
                MarcoZoomTransitionHelper.push(helix, on: homeNav, from: provider, animated: animated)
            } else {
                homeNav.pushViewController(helix, animated: animated)
            }
            setDockOwner(.hidden, animated: animated)
        } else {
            MarcoModalPresenter.present(
                helix,
                from: self,
                options: MarcoModalOptions(detents: [.large], wrapInNavigationController: true),
                animated: animated
            )
        }
    }

    /// Deterministic routing hook for `SimulatorVerificationHook` and hosted UI tests.
    public func presentDemoScreen(_ rawScreen: String) {
        let screen = rawScreen.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if screen != "settings", let presented = presentedViewController {
            presented.dismiss(animated: false) { [weak self] in
                self?.presentedSettingsNav = nil
                self?.presentedSettingsController = nil
                self?.executeDemoScreen(screen)
            }
            return
        }
        executeDemoScreen(screen)
    }

    private func executeDemoScreen(_ screen: String) {
        switch screen {
        case "home":
            activeSection = .home
            switchTab(to: .home, popIfSameTab: false)
            homeNavigationController()?.popToRootViewController(animated: false)
        case "discover", "curated":
            activeSection = .home
            switchTab(to: .home, popIfSameTab: false)
            homeNavigationController()?.popToRootViewController(animated: false)
            pushCuratedPosterWall(initialPresetId: nil, animated: false)
        case "studio", "helix":
            activeSection = .home
            switchTab(to: .home, popIfSameTab: false)
            homeNavigationController()?.popToRootViewController(animated: false)
            pushStudioRibbonHelix(initialPresetId: "marvel", animated: false)
        case "search":
            pushSearch(query: nil, animated: false)
        case "live":
            selectSection(.live)
        case "library":
            selectSection(.library)
        case "settings":
            let snapshot = resolveCurrentPostureSnapshot()
            if snapshot.usesTopGlassCapsuleNav {
                let visualTab: AppSection = (activeSection == .discover || activeSection == .settings) ? .home : activeSection
                padTopTabBarView?.setSelectedSection(visualTab, animated: false)
                presentPadSettingsFormSheet(initialCategory: nil, animated: false)
            } else {
                selectSection(.settings)
            }
        case "detail":
            activeSection = .home
            switchTab(to: .home, popIfSameTab: false)
            homeNavigationController()?.popToRootViewController(animated: false)
            #if DEBUG || targetEnvironment(simulator)
            let detail = VideoDetailViewController(
                store: AppStateStore.shared,
                site: SimulatorDemoFixtures.demoSite,
                video: SimulatorDemoFixtures.featuredVideo,
                initialSources: [],
                autoResumeHistory: nil
            )
            if let nav = currentActiveNavigationController() {
                nav.pushViewController(detail, animated: false)
            } else {
                MarcoModalPresenter.present(
                    detail,
                    from: self,
                    options: MarcoModalOptions(detents: [.large], wrapInNavigationController: true),
                    animated: false
                )
            }
            #endif
        case "split_detail", "stage2":
            activeSection = .home
            switchTab(to: .home, popIfSameTab: false)
            homeNavigationController()?.popToRootViewController(animated: false)
            #if DEBUG || targetEnvironment(simulator)
            let stage2Site = SimulatorDemoFixtures.sites.first ?? SimulatorDemoFixtures.demoSite
            let stage2 = SplitMiniPlayerViewController(
                store: AppStateStore.shared,
                site: stage2Site,
                video: SimulatorDemoFixtures.featuredVideo,
                onActorSearch: { [weak self] keyword in
                    self?.openSearch(withQuery: keyword)
                }
            )
            if let nav = currentActiveNavigationController() {
                nav.pushViewController(stage2, animated: false)
            } else {
                MarcoModalPresenter.present(
                    stage2,
                    from: self,
                    options: MarcoModalOptions(detents: [.large], wrapInNavigationController: true),
                    animated: false
                )
            }
            #endif
        case "player":
            activeSection = .home
            switchTab(to: .home, popIfSameTab: false)
            #if DEBUG || targetEnvironment(simulator)
            UIView.performWithoutAnimation {
                AppStateStore.shared.presentPlayer(
                    from: self,
                    video: SimulatorDemoFixtures.featuredVideo,
                    site: SimulatorDemoFixtures.demoSite,
                    lines: SimulatorDemoFixtures.featuredVideo.lines,
                    initialLineIndex: 0,
                    initialEpisodeIndex: 0,
                    startPositionMs: 185_000,
                    isLive: false,
                    demoPreviewMode: true
                )
            }
            #endif
        default:
            selectSection(.home)
        }
    }

    // MARK: - iPad / Regular-Width Centered .formSheet & Partial-Fold Book Single-Pane Settings Modal

    private func presentPadSettingsFormSheet(initialCategory: SettingsCategory?, animated: Bool) {
        if let existingNav = presentedSettingsNav, existingNav.presentingViewController != nil {
            if let category = initialCategory {
                presentedSettingsController?.openCategory(category)
            }
            return
        }

        let snapshot = resolveCurrentPostureSnapshot()
        let settingsVC = SettingsSplitViewController(store: AppStateStore.shared)
        settingsVC.navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "完成",
            style: .done,
            target: self,
            action: #selector(dismissPresentedSettingsModal)
        )
        if let category = initialCategory {
            settingsVC.openCategory(category)
        }

        let modalNav = makeStyledNavigationController(root: settingsVC, prefersLargeTitles: false)
        if snapshot.isDuoBook, snapshot.singlePaneModalRect.width > 120 {
            let paneRect = snapshot.singlePaneModalRect
            settingsVC.prefersTwoColumnModalLayout = paneRect.width >= 540
            MarcoModalPresenter.configureDuoBookSinglePanePopover(
                for: modalNav,
                in: view,
                modalRect: paneRect,
                preferredSize: paneRect.size,
                forwardingDelegate: nil
            )
            settingsVC.preferredContentSize = modalNav.preferredContentSize
        } else {
            settingsVC.prefersTwoColumnModalLayout = true
            modalNav.modalPresentationStyle = .formSheet
            let modalSize: CGSize
            if !snapshot.isPad, view.bounds.width > 120, view.bounds.height > 120 {
                let maxW = max(560.0, view.bounds.width - 32.0)
                let maxH = max(460.0, view.bounds.height - 48.0)
                modalSize = CGSize(width: min(780.0, maxW), height: min(660.0, maxH))
            } else {
                modalSize = CGSize(width: 780, height: 660)
            }
            modalNav.preferredContentSize = modalSize
            settingsVC.preferredContentSize = modalSize
        }

        presentedSettingsNav = modalNav
        presentedSettingsController = settingsVC

        // Present cleanly without disturbing the underlying active tab content.
        if let existing = presentedViewController {
            existing.dismiss(animated: false) { [weak self] in
                self?.present(modalNav, animated: animated)
            }
        } else {
            present(modalNav, animated: animated)
        }
    }

    @objc private func dismissPresentedSettingsModal() {
        MarcoHaptics.light()
        presentedSettingsNav?.dismiss(animated: true)
    }

    // MARK: - Persistent Zero-State-Loss UITabBarController Shell Construction

    private func installPersistentShellIfNeeded() {
        guard embeddedShellController == nil else { return }

        let tabController = UITabBarController()
        tabController.view.backgroundColor = MarcoColors.canvasBackground
        // Hide default UITabBar chrome (including iPadOS 18+/26 floating top tab bar); native Liquid Glass Dock
        // (iPhone) and floating Top Capsule (iPad / Duo) serve as the sole visual chrome while UITabBarController
        // maintains persistent zero-state-loss navigation stacks.
        tabController.tabBar.isHidden = true
        tabController.tabBar.alpha = 0
        tabController.tabBar.isUserInteractionEnabled = false
        if #available(iOS 18.0, *) {
            tabController.isTabBarHidden = true
            tabController.setTabBarHidden(true, animated: false)
        }

        var tabNavs: [UINavigationController] = []
        for section in AppSection.compactTabs {
            let nav = makeTabNavigationController(for: section)
            nav.tabBarItem = UITabBarItem(
                title: section.title,
                image: MarcoSymbols.image(section.symbolName, pointSize: 18),
                selectedImage: MarcoSymbols.image(section.selectedSymbolName, pointSize: 18)
            )
            sectionNavControllers[section] = nav
            tabNavs.append(nav)
        }
        tabController.setViewControllers(tabNavs, animated: false)

        // 1. Mount iPhone / Folded Duo Bottom Floating Liquid Glass Dock
        let dock = MarcoFloatingDockView()
        dock.translatesAutoresizingMaskIntoConstraints = false
        dock.isCompactLandscape = isCompactLandscape()
        dock.onSelectTab = { [weak self] section in
            self?.selectSection(section)
        }
        dock.onSelectSearch = { [weak self] in
            self?.openSearch(withQuery: nil)
        }
        dock.onScrollToTop = { [weak self] in
            self?.handleLogoMenuScrollToTop()
        }
        dock.onMenuAction = { [weak self] action in
            self?.handleDockMenuAction(action)
        }
        dock.onRequestSwitchToDynamicPill = { [weak self] in
            self?.switchBottomDockStyle(.dynamicPill, showFeedbackToast: true)
        }
        tabController.view.addSubview(dock)

        let safeGuide = tabController.view.safeAreaLayoutGuide
        let preferredDockWidth = dock.widthAnchor.constraint(lessThanOrEqualToConstant: 430)
        preferredDockWidth.priority = .required
        let fillDockWidth = dock.widthAnchor.constraint(equalTo: safeGuide.widthAnchor, constant: -32)
        fillDockWidth.priority = .defaultHigh
        let bottomC = dock.bottomAnchor.constraint(
            equalTo: tabController.view.bottomAnchor,
            constant: -dockBottomMarginForCurrentSafeArea()
        )
        compactDockBottomConstraint = bottomC

        NSLayoutConstraint.activate([
            dock.centerXAnchor.constraint(equalTo: safeGuide.centerXAnchor),
            dock.leadingAnchor.constraint(greaterThanOrEqualTo: safeGuide.leadingAnchor, constant: 16),
            dock.trailingAnchor.constraint(lessThanOrEqualTo: safeGuide.trailingAnchor, constant: -16),
            preferredDockWidth,
            fillDockWidth,
            bottomC,
        ])

        // 1b. Mount Native iOS Tactile Dynamic Pill Dock (coexists cleanly with classic Dock)
        let dynamicPill = MarcoDynamicPillDockView()
        dynamicPill.translatesAutoresizingMaskIntoConstraints = false
        dynamicPill.isCompactLandscape = isCompactLandscape()
        dynamicPill.isHidden = true
        dynamicPill.onTapCard = { [weak self] kind in
            self?.handleDynamicPillCardTapped(kind)
        }
        dynamicPill.onSelectSearch = { [weak self] in
            self?.openSearch(withQuery: nil)
        }
        dynamicPill.onSelectSettings = { [weak self] in
            guard let self = self else { return }
            if self.activeSection == .settings {
                self.selectSection(.home)
            } else {
                self.selectSection(.settings)
            }
        }
        dynamicPill.onSelectSection = { [weak self] section in
            self?.selectSection(section)
        }
        dynamicPill.onMenuAction = { [weak self] action in
            self?.handleDockMenuAction(action)
        }
        dynamicPill.onRequestSwitchToClassicDock = { [weak self] in
            self?.switchBottomDockStyle(.classicDock, showFeedbackToast: true)
        }
        dynamicPill.onTapSlimBrandCard = { [weak self] in
            self?.handleLogoMenuScrollToTop()
        }
        tabController.view.addSubview(dynamicPill)

        let preferredPillWidth = dynamicPill.widthAnchor.constraint(lessThanOrEqualToConstant: 430)
        preferredPillWidth.priority = .required
        let fillPillWidth = dynamicPill.widthAnchor.constraint(equalTo: safeGuide.widthAnchor, constant: -32)
        fillPillWidth.priority = .defaultHigh
        let pillBottomC = dynamicPill.bottomAnchor.constraint(
            equalTo: tabController.view.bottomAnchor,
            constant: -dockBottomMarginForCurrentSafeArea()
        )
        dynamicPillBottomConstraint = pillBottomC

        NSLayoutConstraint.activate([
            dynamicPill.centerXAnchor.constraint(equalTo: safeGuide.centerXAnchor),
            dynamicPill.leadingAnchor.constraint(greaterThanOrEqualTo: safeGuide.leadingAnchor, constant: 16),
            dynamicPill.trailingAnchor.constraint(lessThanOrEqualTo: safeGuide.trailingAnchor, constant: -16),
            preferredPillWidth,
            fillPillWidth,
            pillBottomC,
        ])

        // 1c. Mount Android-Aligned Persistent Editorial Top Bar for Dynamic Pill Mode (`发现 · 直播 · 我的` + Brand Hub)
        let editorialBar = MarcoEditorialTopBarView()
        editorialBar.translatesAutoresizingMaskIntoConstraints = false
        editorialBar.isHidden = true
        editorialBar.alpha = 0
        editorialBar.onSelectSection = { [weak self] section in
            self?.selectSection(section)
        }
        editorialBar.onTapBrandHub = { [weak self] in
            self?.presentEditorialBrandHubSheet()
        }
        editorialBar.onLongPressBrandHub = { [weak self] in
            guard let self = self else { return }
            let store = AppStateStore.shared
            if store.isPrivacySpaceUnlocked {
                store.lockPrivacySpace()
            } else {
                store.promptUnlockPrivacySpace(from: self)
            }
        }
        editorialBar.onTapExitPrivacy = { [weak self] in
            AppStateStore.shared.lockPrivacySpace()
            (self?.cachedControllers[.home] as? HomeViewController)?.refreshHomeContent()
        }
        tabController.view.addSubview(editorialBar)
        editorialTopBarView = editorialBar

        NSLayoutConstraint.activate([
            editorialBar.topAnchor.constraint(equalTo: tabController.view.topAnchor),
            editorialBar.leadingAnchor.constraint(equalTo: tabController.view.leadingAnchor),
            editorialBar.trailingAnchor.constraint(equalTo: tabController.view.trailingAnchor),
        ])

        // 1d. Horizontal blank-space swipe navigation (`发现 ↔ 直播 ↔ 我的`) in Dynamic Pill mode
        let swipePan = UIPanGestureRecognizer(
            target: self,
            action: #selector(handleEditorialHorizontalSwipe(_:))
        )
        swipePan.maximumNumberOfTouches = 1
        swipePan.cancelsTouchesInView = true
        swipePan.delegate = self
        tabController.view.addGestureRecognizer(swipePan)
        editorialSwipePanGesture = swipePan

        // 2. Mount Dual-Edge Vertical Liquid Glass Dock (center axis strictly aligned to 48pt from physical edge:
        //    trailing = -20pt / leading = +20pt for standard 56pt; -22pt / +22pt for compact 52pt outer landscape)
        let verticalDock = MarcoVerticalSideDockView()
        verticalDock.translatesAutoresizingMaskIntoConstraints = false
        verticalDock.isHidden = true
        verticalDock.onSelectSection = { [weak self] section in
            self?.selectSection(section)
        }
        verticalDock.onTapSearch = { [weak self] in
            self?.openSearch(withQuery: nil)
        }
        verticalDock.onTapBack = { [weak self] in
            self?.currentActiveNavigationController()?.popViewController(animated: true)
        }
        tabController.view.addSubview(verticalDock)

        let vDockLeading = verticalDock.leadingAnchor.constraint(
            equalTo: tabController.view.leadingAnchor,
            constant: MarcoVerticalSideDockView.trailingEdgeMargin
        )
        vDockLeading.isActive = false
        let vDockTrailing = verticalDock.trailingAnchor.constraint(
            equalTo: tabController.view.trailingAnchor,
            constant: -MarcoVerticalSideDockView.trailingEdgeMargin
        )
        let vDockWidth = verticalDock.widthAnchor.constraint(
            equalToConstant: MarcoVerticalSideDockView.dockWidth
        )
        verticalSideDockLeadingConstraint = vDockLeading
        verticalSideDockTrailingConstraint = vDockTrailing
        verticalSideDockWidthConstraint = vDockWidth
        NSLayoutConstraint.activate([
            verticalDock.topAnchor.constraint(equalTo: tabController.view.topAnchor),
            verticalDock.bottomAnchor.constraint(equalTo: tabController.view.bottomAnchor),
            vDockTrailing,
            vDockWidth,
        ])

        // 3. Mount iPad Top Floating Liquid Glass Capsule Bar
        let topBar = MarcoPadTopTabBarView()
        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.onSelectTab = { [weak self] section in
            self?.selectSection(section)
        }
        topBar.onSelectSearch = { [weak self] in
            self?.openSearch(withQuery: nil)
        }
        tabController.view.addSubview(topBar)

        let initialPadClearance = resolvedPadStatusBarClearance()
        let topCenterX = topBar.centerXAnchor.constraint(
            equalTo: tabController.view.leadingAnchor,
            constant: max(view.bounds.width * 0.5, 200.0)
        )
        topCenterX.priority = .defaultHigh
        let topY = topBar.topAnchor.constraint(
            equalTo: tabController.view.topAnchor,
            constant: CGFloat(DuoPostureLayoutMath.padTopCapsuleMinY(statusBarClearance: Double(initialPadClearance)))
        )
        let topMaxW = topBar.widthAnchor.constraint(lessThanOrEqualToConstant: 440.0)
        topMaxW.priority = .required
        let topHeight = topBar.heightAnchor.constraint(equalToConstant: MarcoPadTopTabBarView.standardHeight)
        let topLeadingGuard = topBar.leadingAnchor.constraint(
            greaterThanOrEqualTo: tabController.view.leadingAnchor,
            constant: 8.0
        )
        let topTrailingGuard = topBar.trailingAnchor.constraint(
            lessThanOrEqualTo: tabController.view.leadingAnchor,
            constant: max(view.bounds.width - 8.0, 320.0)
        )

        padTopBarCenterXConstraint = topCenterX
        padTopBarTopConstraint = topY
        padTopBarMaxWidthConstraint = topMaxW
        padTopBarHeightConstraint = topHeight
        padTopBarTrailingGuardConstraint = topTrailingGuard

        NSLayoutConstraint.activate([
            topCenterX,
            topY,
            topMaxW,
            topHeight,
            topLeadingGuard,
            topTrailingGuard,
        ])

        addChild(tabController)
        tabController.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(tabController.view)
        NSLayoutConstraint.activate([
            tabController.view.topAnchor.constraint(equalTo: view.topAnchor),
            tabController.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tabController.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tabController.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        tabController.didMove(toParent: self)

        embeddedShellController = tabController
        rootTabBarController = tabController
        floatingDockView = dock
        dynamicPillDockView = dynamicPill
        verticalSideDockView = verticalDock
        padTopTabBarView = topBar

        let initialTab: AppSection = AppSection.compactTabs.contains(activeSection) ? activeSection : .home
        activeSection = initialTab
        switchTab(to: initialTab, popIfSameTab: false)

        if view.window != nil {
            scheduleTabPrewarmIfNeeded()
        }
    }

    private func makeTabNavigationController(for section: AppSection) -> UINavigationController {
        let page = rootPageForSection(section)
        let nav = makeStyledNavigationController(
            root: page,
            prefersLargeTitles: false
        )
        nav.delegate = self
        nav.setNavigationBarHidden(true, animated: false)
        nav.additionalSafeAreaInsets.left = 0
        nav.additionalSafeAreaInsets.right = 0
        return nav
    }

    /// Staggers lightweight view-hierarchy prewarming for secondary tabs after the initial
    /// Home frame settles so the first tab tap is instant without delaying launch or disturbing Simulator tests.
    private func scheduleTabPrewarmIfNeeded() {
        guard !hasScheduledTabPrewarm,
              embeddedShellController != nil,
              !ProcessInfo.processInfo.arguments.contains("-MarcoSimVerifyMode")
        else { return }
        hasScheduledTabPrewarm = true

        let schedule: [(AppSection, TimeInterval)] = [
            (.live, 0.35),
            (.library, 0.55),
            (.settings, 0.75),
        ]
        for (section, delay) in schedule {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self = self,
                      self.view.window != nil,
                      let controller = self.cachedControllers[section],
                      !controller.isViewLoaded
                else { return }
                controller.loadViewIfNeeded()
            }
        }
    }

    // MARK: - Posture Resolution & Adaptive Chrome Layout

    private func resolvedPadStatusBarClearance() -> CGFloat {
        let physicalTop = view.window?.safeAreaInsets.top ?? view.safeAreaInsets.top
        let statusBarH = view.window?.windowScene?.statusBarManager?.statusBarFrame.height ?? 24.0
        let hidden = view.window?.windowScene?.statusBarManager?.isStatusBarHidden ?? false
        return CGFloat(DuoPostureLayoutMath.padStatusBarClearance(
            physicalSafeAreaTop: Double(physicalTop),
            statusBarFrameHeight: Double(statusBarH),
            isStatusBarHidden: hidden
        ))
    }

    private func resolveCurrentPostureSnapshot(
        overrideSize: CGSize? = nil,
        traits: UITraitCollection? = nil
    ) -> MarcoPostureSnapshot {
        if let traits {
            let resolvedSize: CGSize = {
                if let overrideSize, overrideSize.width > 0, overrideSize.height > 0 {
                    return overrideSize
                }
                if isViewLoaded, view.bounds.width > 0, view.bounds.height > 0 {
                    return view.bounds.size
                }
                if isViewLoaded, let winSize = view.window?.bounds.size, winSize.width > 0, winSize.height > 0 {
                    return winSize
                }
                return UIScreen.main.bounds.size
            }()
            let resolvedWindow = isViewLoaded ? view.window : nil
            let resolvedScene = resolvedWindow?.windowScene
            let insets: UIEdgeInsets = isViewLoaded
                ? (resolvedWindow?.safeAreaInsets ?? view.safeAreaInsets)
                : .zero
            return MarcoFormFactorPostureCoordinator.shared.snapshot(
                for: resolvedSize,
                traitCollection: traits,
                safeAreaInsets: insets,
                windowScene: resolvedScene,
                window: resolvedWindow,
                rootView: isViewLoaded ? view : nil
            )
        }
        return MarcoFormFactorPostureCoordinator.shared.snapshot(for: self, overrideSize: overrideSize)
    }

    private func applyPostureChrome(
        overrideSize: CGSize?,
        traits: UITraitCollection,
        animated: Bool,
        force: Bool
    ) {
        guard let tabController = rootTabBarController,
              let dock = floatingDockView,
              let verticalDock = verticalSideDockView,
              let topBar = padTopTabBarView
        else { return }

        if #available(iOS 18.0, *), !tabController.isTabBarHidden {
            tabController.isTabBarHidden = true
            tabController.setTabBarHidden(true, animated: false)
        }

        let snapshot = resolveCurrentPostureSnapshot(overrideSize: overrideSize, traits: traits)
        let boundsW = max(overrideSize?.width ?? view.bounds.width, snapshot.bounds.width)
        let boundsH = max(overrideSize?.height ?? view.bounds.height, snapshot.bounds.height)
        let physicalInsets = view.window?.safeAreaInsets ?? view.safeAreaInsets
        let safeTop = physicalInsets.top
        let safeBottom = physicalInsets.bottom
        let safeLeft = physicalInsets.left
        let safeRight = physicalInsets.right
        let padClearance = resolvedPadStatusBarClearance()
        let capsuleMinY = CGFloat(DuoPostureLayoutMath.padTopCapsuleMinY(statusBarClearance: Double(padClearance)))
        let hRect = snapshot.hingeOcclusionRect
        let bOcc = snapshot.bottomEdgeOcclusionUnionRect
        let vBottomClear = Int(snapshot.verticalRailBottomClearance.rounded())
        let vLowerBias = Int((snapshot.verticalRailLowerBias * 100.0).rounded())
        let activeDockStyle = effectiveBottomDockStyle
        let postureKey = "\(snapshot.posture.rawValue)|\(snapshot.partialFoldMode.rawValue)|\(snapshot.verticalBarEdge.rawValue)|\(snapshot.verticalSideDockCompactMode)|\(snapshot.interfaceOrientationHint.rawValue)|\(vBottomClear)|\(vLowerBias)|\(Int(boundsW.rounded()))x\(Int(boundsH.rounded()))|\(Int(safeTop.rounded()))|\(Int(padClearance.rounded()))|\(Int(safeBottom.rounded()))|\(Int(safeLeft.rounded()))|\(Int(safeRight.rounded()))|\(Int(hRect.minX.rounded())):\(Int(hRect.minY.rounded())):\(Int(hRect.width.rounded())):\(Int(hRect.height.rounded()))|\(Int(bOcc.minX.rounded())):\(Int(bOcc.minY.rounded())):\(Int(bOcc.width.rounded())):\(Int(bOcc.height.rounded()))|\(traits.verticalSizeClass.rawValue)|\(activeDockStyle.rawValue)"

        if !force && postureKey == lastAppliedPostureKey {
            syncPostureAdditionalSafeAreaInsets(snapshot: snapshot, traits: traits)
            return
        }
        let postureSnapshotChanged = (lastBroadcastPostureSnapshot != nil && lastBroadcastPostureSnapshot != snapshot)
        let previousUsedBottomDock = lastChromeUsesBottomDock
        lastAppliedPostureKey = postureKey
        lastBroadcastPostureSnapshot = snapshot

        // Update centered bottom floating dock geometry (used only on `.compactPhone`, `.duoInnerPortrait`, and Tabletop)
        let compactLand = (snapshot.posture == .compactPhone) && isCompactLandscape(for: traits)
        dock.isCompactLandscape = compactLand
        dynamicPillDockView?.isCompactLandscape = compactLand
        let dockMargin = dockBottomMarginForCurrentSafeArea(for: traits, snapshot: snapshot)
        if let bottomC = compactDockBottomConstraint, abs(bottomC.constant - (-dockMargin)) > 0.5 {
            bottomC.constant = -dockMargin
        }
        if let pillBottomC = dynamicPillBottomConstraint, abs(pillBottomC.constant - (-dockMargin)) > 0.5 {
            pillBottomC.constant = -dockMargin
        }

        // V23 6-Posture Native Apple UIKit Chrome Routing (zero teardown of persistent UITabBarController):
        // - Vertical Side Dock (`usesVerticalSideDock`: `.duoOuterCompact`, `.duoOuterLandscape`, `.duoInnerLandscape`, Book):
        //   center axis strictly aligned to 48pt from `.leading`/`.trailing` physical edge (`±20pt` for 56pt / `±22pt` for 52pt),
        //   NEVER subtracting `safeRight=84pt`, bottom floating dock HIDDEN (never collapses to floating circular Logo!).
        // - Bottom Floating Dock (`usesBottomFloatingDock`: `.compactPhone`, `.duoInnerPortrait`, Tabletop):
        //   centered bottom `MarcoDynamicPillDockView` or `MarcoFloatingDockView` (maxWidth 430pt), resetting stale collapse state on landscape->portrait return.
        // - Top Glass Capsule (`usesTopGlassCapsuleNav`: `.padPortrait`, `.padLandscape`):
        //   centered iPad `MarcoPadTopTabBarView`.
        if snapshot.usesVerticalSideDock {
            lastChromeUsesBottomDock = false
            homeDockCollapseProgress = 0
            lastHomeScrollOffsetY = 0
            lastAppliedDockCollapseTarget = 0
            hideAllBottomFloatingDocks()
            topBar.isHidden = true
            topBar.setHiddenForPushedContent(true, animated: false)
            lastAppliedTopBarHidden = true

            verticalDock.isHidden = false
            syncVerticalSideDockContext(for: snapshot)

            let targetDockW: CGFloat = snapshot.verticalSideDockCompactMode
                ? MarcoVerticalSideDockView.compactDockWidth
                : MarcoVerticalSideDockView.dockWidth
            // Center axis aligned strictly to 48pt from physical edge (`48 - 56/2 = 20pt`, `48 - 52/2 = 22pt`).
            let edgeOffset = max(4.0, MarcoVerticalSideDockView.centerAxisFromPhysicalEdge - targetDockW * 0.5)
            if let vWidth = verticalSideDockWidthConstraint, abs(vWidth.constant - targetDockW) > 0.5 {
                vWidth.constant = targetDockW
            }
            if snapshot.verticalBarEdge == .leading {
                verticalSideDockTrailingConstraint?.isActive = false
                if let vLeading = verticalSideDockLeadingConstraint {
                    if abs(vLeading.constant - edgeOffset) > 0.5 {
                        vLeading.constant = edgeOffset
                    }
                    vLeading.isActive = true
                }
            } else {
                verticalSideDockLeadingConstraint?.isActive = false
                if let vTrailing = verticalSideDockTrailingConstraint {
                    if abs(vTrailing.constant - (-edgeOffset)) > 0.5 {
                        vTrailing.constant = -edgeOffset
                    }
                    vTrailing.isActive = true
                }
            }
            if tabController.view.subviews.last !== verticalDock {
                tabController.view.bringSubviewToFront(verticalDock)
            }
        } else if snapshot.usesBottomFloatingDock {
            if previousUsedBottomDock == false {
                // Returning from vertical-dock / landscape back to Inner Portrait or Tabletop:
                // clear any stale collapse state and block non-dragging layout-scroll jitter from collapsing into circular `N`.
                homeDockCollapseProgress = 0
                lastHomeScrollOffsetY = 0
                lastAppliedDockCollapseTarget = nil
                suppressNonDraggingScrollCollapseUntil = CACurrentMediaTime() + 0.65
                dock.settleCollapseProgress(0, animated: false)
                dock.setNeedsLayout()
                dynamicPillDockView?.settleScrollCondenseProgress(0, animated: false)
                dynamicPillDockView?.setNeedsLayout()
            }
            lastChromeUsesBottomDock = true
            let activeBottomView: UIView = (activeDockStyle == .dynamicPill) ? (dynamicPillDockView ?? dock) : dock
            verticalDock.isHidden = true
            verticalDock.setHiddenForImmersiveContent(true, animated: false)
            lastAppliedVerticalDockHidden = true
            topBar.isHidden = true
            topBar.setHiddenForPushedContent(true, animated: false)
            lastAppliedTopBarHidden = true
            if activeDockStyle == .dynamicPill, let bar = editorialTopBarView {
                tabController.view.bringSubviewToFront(bar)
            }
            if tabController.view.subviews.last !== activeBottomView {
                tabController.view.bringSubviewToFront(activeBottomView)
            }
        } else {
            // iPadOS `.padPortrait` / `.padLandscape`
            lastChromeUsesBottomDock = false
            homeDockCollapseProgress = 0
            lastHomeScrollOffsetY = 0
            lastAppliedDockCollapseTarget = 0
            hideAllBottomFloatingDocks()
            verticalDock.isHidden = true
            verticalDock.setHiddenForImmersiveContent(true, animated: false)
            lastAppliedVerticalDockHidden = true

            topBar.isHidden = false
            topBar.isCompactDuoLayout = false
            let isPortraitCompactPad = boundsW >= 700.0 && boundsW < 980.0
            topBar.isCompactPortraitPadLayout = isPortraitCompactPad
            let maxW = isPortraitCompactPad
                ? max(240.0, min(320.0, max(boundsW - 32.0, 240.0)))
                : max(240.0, min(440.0, max(boundsW - 32.0, 240.0)))
            padTopBarHeightConstraint?.constant = MarcoPadTopTabBarView.standardHeight
            padTopBarMaxWidthConstraint?.constant = maxW
            padTopBarCenterXConstraint?.constant = max(boundsW * 0.5, maxW * 0.5 + 8.0)
            padTopBarTopConstraint?.constant = capsuleMinY
            padTopBarTrailingGuardConstraint?.constant = max(boundsW - 8.0, 248.0)
            if tabController.view.subviews.last !== topBar {
                tabController.view.bringSubviewToFront(topBar)
            }
        }

        // Sync active section highlight onto top capsule bar, vertical side dock, & dynamic pill
        let visualTab: AppSection = (activeSection == .discover) ? .home : activeSection
        if snapshot.usesTopGlassCapsuleNav && visualTab == .settings {
            topBar.setSelectedSection(.home, animated: false)
        } else if topBar.selectedSection != visualTab {
            topBar.setSelectedSection(visualTab, animated: false)
        }
        if verticalDock.selectedSection != visualTab {
            verticalDock.setSelectedSection(visualTab, animated: false)
        }
        if let pill = dynamicPillDockView, pill.selectedSection != visualTab {
            pill.setSelectedSection(visualTab, animated: false)
        }

        if let activeNav = currentActiveNavigationController() {
            reconcileNavigationChrome(for: activeNav, animated: animated)
        } else {
            applyChromeVisibility(for: snapshot, animated: animated)
        }
        syncPostureAdditionalSafeAreaInsets(snapshot: snapshot, traits: traits)
        refreshSupportedInterfaceOrientationsIfNeeded(force: postureSnapshotChanged)

        if postureSnapshotChanged && !isHandlingPostureNotification {
            isHandlingPostureNotification = true
            NotificationCenter.default.post(name: .marcoDevicePostureDidChange, object: self)
            isHandlingPostureNotification = false
        }
    }

    private func hideAllBottomFloatingDocks() {
        if let dock = floatingDockView {
            dock.isHidden = true
            dock.alpha = 0
            dock.isUserInteractionEnabled = false
            dock.setCollapseProgress(0, animated: false)
        }
        if let pill = dynamicPillDockView {
            pill.isHidden = true
            pill.alpha = 0
            pill.isUserInteractionEnabled = false
            pill.settleScrollCondenseProgress(0, animated: false)
        }
        if let bar = editorialTopBarView {
            bar.isHidden = true
            bar.alpha = 0
            bar.isUserInteractionEnabled = false
        }
        syncChildEditorialTopBarMode(false)
        lastAppliedEditorialTopBarHidden = true
        lastAppliedDockHidden = true
    }

    private func syncVerticalSideDockContext(for snapshot: MarcoPostureSnapshot) {
        guard let verticalDock = verticalSideDockView, snapshot.usesVerticalSideDock else { return }
        let activeNav = currentActiveNavigationController()
        let topVC = activeNav?.topViewController
        let handler = topVC as? MarcoVerticalDockContextActionHandler
        let showsBack = (activeNav?.viewControllers.count ?? 0) > 1
        verticalDock.applyPostureSnapshot(snapshot)
        verticalDock.configureContext(showsBackButton: showsBack, handler: handler)
    }

    private func isCompactLandscape(for traits: UITraitCollection? = nil) -> Bool {
        let resolved = traits ?? traitCollection
        return resolved.verticalSizeClass == .compact
    }

    private func dockBottomMarginForCurrentSafeArea(
        for traits: UITraitCollection? = nil,
        snapshot: MarcoPostureSnapshot? = nil
    ) -> CGFloat {
        let resolvedSnapshot = snapshot ?? resolveCurrentPostureSnapshot(traits: traits)
        let safeBottom = view.window?.safeAreaInsets.bottom ?? view.safeAreaInsets.bottom
        return CGFloat(
            DuoPostureLayoutMath.bottomFloatingDockBottomMargin(
                for: resolvedSnapshot.metrics,
                safeAreaBottom: Double(safeBottom),
                isCompactLandscape: isCompactLandscape(for: traits)
            )
        )
    }

    // MARK: - Tab Switching & Search Push

    private func switchTab(to section: AppSection, popIfSameTab: Bool) {
        guard let tabController = rootTabBarController,
              let idx = AppSection.compactTabs.firstIndex(of: section),
              let targetNav = sectionNavControllers[section]
        else { return }

        let wasSameTab = (tabController.selectedIndex == idx)
        if wasSameTab {
            if popIfSameTab {
                if targetNav.viewControllers.count > 1 {
                    targetNav.popToRootViewController(animated: true)
                } else if section == .home {
                    (cachedControllers[.home] as? HomeViewController)?.scrollToTop(animated: true)
                }
            }
        } else {
            tabController.selectedIndex = idx
        }

        let snapshot = resolveCurrentPostureSnapshot()
        let useDynamicPill = (effectiveBottomDockStyle == .dynamicPill)
        if let dock = floatingDockView {
            if snapshot.usesBottomFloatingDock && !useDynamicPill, tabController.view.subviews.last !== dock {
                tabController.view.bringSubviewToFront(dock)
            }
            if dock.selectedTab != section || dock.isSearchSelected {
                dock.setSelectedTab(section, animated: true)
            }
        }
        if let pill = dynamicPillDockView {
            if snapshot.usesBottomFloatingDock && useDynamicPill {
                if let bar = editorialTopBarView {
                    tabController.view.bringSubviewToFront(bar)
                }
                if tabController.view.subviews.last !== pill {
                    tabController.view.bringSubviewToFront(pill)
                }
            }
            pill.setSelectedSection(section, animated: !wasSameTab)
            syncDynamicPillLiveData(force: false)
        }
        if let verticalDock = verticalSideDockView {
            if snapshot.usesVerticalSideDock, tabController.view.subviews.last !== verticalDock {
                tabController.view.bringSubviewToFront(verticalDock)
            }
            if verticalDock.selectedSection != section {
                verticalDock.setSelectedSection(section, animated: !wasSameTab)
            }
        }
        if let topBar = padTopTabBarView {
            if (snapshot.usesTopGlassCapsuleNav || snapshot.isDuoTabletop), tabController.view.subviews.last !== topBar {
                tabController.view.bringSubviewToFront(topBar)
            }
            if topBar.selectedSection != section {
                topBar.setSelectedSection(section, animated: !wasSameTab)
            }
        }

        reconcileNavigationChrome(for: targetNav, animated: !wasSameTab)
        setNeedsStatusBarAppearanceUpdate()
    }

    private func pushSearch(
        query: String?,
        prefillQuery: String? = nil,
        scope: SearchSourceSelectionMode? = nil,
        animated: Bool
    ) {
        guard let nav = currentActiveNavigationController() else { return }
        if let existing = nav.topViewController as? SearchViewController {
            if let scope {
                existing.applySearchScope(scope, triggerSearchIfQueryPresent: false)
            }
            if let q = query, !q.isEmpty {
                existing.applySearchQuery(q)
            } else if let prefill = prefillQuery, !prefill.isEmpty {
                existing.prefillSearchText(prefill)
            }
            reconcileNavigationChrome(for: nav, animated: animated)
            return
        }
        let searchVC = SearchViewController(
            store: AppStateStore.shared,
            initialQuery: query,
            prefillQuery: prefillQuery,
            initialScope: scope
        )
        nav.setNavigationBarHidden(false, animated: animated)
        nav.pushViewController(searchVC, animated: animated)
        reconcileNavigationChrome(for: nav, animated: animated)
    }

    private func isPushedOrImmersiveContent(in nav: UINavigationController) -> Bool {
        if nav.viewControllers.count > 1 {
            return true
        }
        guard let top = nav.topViewController else { return false }
        return (top is StudioRibbonHelixViewController)
            || (top is VideoDetailViewController)
            || (top is SplitMiniPlayerViewController)
            || (top is DynamicIslandSplitStageTransitionable)
            || (top is SearchViewController)
            || (top is CuratedPosterWallViewController)
    }

    private func reconcileNavigationChrome(for nav: UINavigationController, animated: Bool) {
        if nav.topViewController is CuratedPosterWallViewController {
            dockOwner = .curated
        } else if isPushedOrImmersiveContent(in: nav) {
            dockOwner = .hidden
        } else if nav === sectionNavControllers[.home] {
            dockOwner = .home
        } else {
            dockOwner = .rootTab
        }

        let snapshot = resolveCurrentPostureSnapshot()
        applyChromeVisibility(for: snapshot, animated: animated)
    }

    private func syncPostureAdditionalSafeAreaInsets(
        snapshot: MarcoPostureSnapshot,
        traits: UITraitCollection? = nil
    ) {
        let compactLandscape = isCompactLandscape(for: traits)
        let margin = dockBottomMarginForCurrentSafeArea(for: traits, snapshot: snapshot)
        let dockHeight: CGFloat
        if effectiveBottomDockStyle == .dynamicPill {
            dockHeight = dynamicPillDockView?.currentDockHeight
                ?? (compactLandscape ? MarcoDynamicPillDockView.compactLandscapeHeight : MarcoDynamicPillDockView.expandedHeight)
        } else {
            dockHeight = floatingDockView?.currentDockHeight
                ?? (compactLandscape ? MarcoFloatingDockView.compactLandscapeHeight : MarcoFloatingDockView.expandedHeight)
        }
        let dockTopFromBottom = margin + dockHeight
        let safeBottom = view.window?.safeAreaInsets.bottom ?? view.safeAreaInsets.bottom
        let minExtra: CGFloat = compactLandscape ? 54.0 : 62.0
        let extraPadding: CGFloat = compactLandscape ? 10.0 : 16.0
        let neededCompactDockExtra = max(dockTopFromBottom - safeBottom + extraPadding, minExtra)
        let isChromeGloballyHidden = !dockHideReasons.isEmpty || dockOwner == .hidden
        let physicalTop = view.window?.safeAreaInsets.top ?? view.safeAreaInsets.top
        let padClearance = resolvedPadStatusBarClearance()
        let capsuleMinY = CGFloat(DuoPostureLayoutMath.padTopCapsuleMinY(statusBarClearance: Double(padClearance)))
        let capsuleHeight = snapshot.isDuoBook
            ? MarcoPadTopTabBarView.compactDuoHeight
            : MarcoPadTopTabBarView.standardHeight

        for (section, nav) in sectionNavControllers {
            let isPushed = nav.viewControllers.count > 1

            // GUARANTEE additionalSafeAreaInsets.left == 0 and .right == 0 on every navigation controller & child in EVERY posture!
            if abs(nav.additionalSafeAreaInsets.left) > 0.01 {
                nav.additionalSafeAreaInsets.left = 0
            }
            if abs(nav.additionalSafeAreaInsets.right) > 0.01 {
                nav.additionalSafeAreaInsets.right = 0
            }
            if let rootVC = nav.viewControllers.first {
                if abs(rootVC.additionalSafeAreaInsets.left) > 0.01 {
                    rootVC.additionalSafeAreaInsets.left = 0
                }
                if abs(rootVC.additionalSafeAreaInsets.right) > 0.01 {
                    rootVC.additionalSafeAreaInsets.right = 0
                }
            }

            // Top floating Liquid Glass capsule clearance on non-Home root tabs (`.live`, `.library`, `.settings`),
            // OR persistent editorial top bar clearance on `.live` / `.library` in Dynamic Pill mode.
            let targetTop: CGFloat
            if snapshot.usesTopGlassCapsuleNav
                && section != .home
                && !isPushed
                && dockHideReasons.isEmpty
            {
                let baseClearance: CGFloat = snapshot.isDuoBook ? 50.0 : 56.0
                let neededFromPhysical = max(0.0, (capsuleMinY + capsuleHeight + 6.0) - physicalTop)
                targetTop = max(baseClearance, neededFromPhysical)
            } else if snapshot.usesBottomFloatingDock
                && effectiveBottomDockStyle == .dynamicPill
                && (section == .live || section == .library)
                && !isPushed
                && dockHideReasons.isEmpty
            {
                if snapshot.isAnyDuoPosture {
                    let header = snapshot.statusHeaderGeometry
                    let row1CenterY = CGFloat(header.rowCenterY > 0.0 ? header.rowCenterY : Double(snapshot.topRowCenterY > 0 ? snapshot.topRowCenterY : 48.0))
                    let belowStatusMinY = max(CGFloat(header.contentBelowStatusMinY), row1CenterY + 28.0)
                    targetTop = max(0.0, belowStatusMinY - physicalTop)
                } else {
                    targetTop = MarcoEditorialTopBarView.contentHeight + 6.0
                }
            } else {
                targetTop = 0.0
            }
            if abs(nav.additionalSafeAreaInsets.top - targetTop) > 0.5 {
                nav.additionalSafeAreaInsets.top = targetTop
            }

            // Bottom floating dock clearance on compact-width & Duo Inner Portrait non-Home root tabs
            let targetBottom: CGFloat
            if snapshot.usesBottomFloatingDock {
                if section == .home || isChromeGloballyHidden || isPushed {
                    targetBottom = 0.0
                } else {
                    targetBottom = neededCompactDockExtra
                }
            } else {
                targetBottom = 0.0
            }
            if abs(nav.additionalSafeAreaInsets.bottom - targetBottom) > 0.5 {
                nav.additionalSafeAreaInsets.bottom = targetBottom
            }
        }
    }

    private func applyChromeVisibility(for snapshot: MarcoPostureSnapshot, animated: Bool) {
        if snapshot.usesBottomFloatingDock {
            applyCompactDockPresentation(animated: animated)
            if let verticalDock = verticalSideDockView, !verticalDock.isHidden || !verticalDock.isVisuallyHiddenForTesting {
                verticalDock.isHidden = true
                verticalDock.setHiddenForImmersiveContent(true, animated: false)
                lastAppliedVerticalDockHidden = true
            }
            if let topBar = padTopTabBarView, !topBar.isHidden {
                topBar.isHidden = true
                topBar.setHiddenForPushedContent(true, animated: false)
                lastAppliedTopBarHidden = true
            }
            syncPostureAdditionalSafeAreaInsets(snapshot: snapshot)
            return
        }

        if snapshot.usesVerticalSideDock {
            hideAllBottomFloatingDocks()
            if let topBar = padTopTabBarView, !topBar.isHidden {
                topBar.isHidden = true
                topBar.setHiddenForPushedContent(true, animated: false)
                lastAppliedTopBarHidden = true
            }
            if let verticalDock = verticalSideDockView {
                verticalDock.isHidden = false
                syncVerticalSideDockContext(for: snapshot)
                let activeNav = currentActiveNavigationController()
                let isPushedOrImmersive = activeNav.map { isPushedOrImmersiveContent(in: $0) } ?? false
                let shouldHideVerticalDock = !dockHideReasons.isEmpty || dockOwner == .hidden || isPushedOrImmersive
                if lastAppliedVerticalDockHidden != shouldHideVerticalDock
                    || verticalDock.isVisuallyHiddenForTesting != shouldHideVerticalDock
                {
                    lastAppliedVerticalDockHidden = shouldHideVerticalDock
                    verticalDock.setHiddenForImmersiveContent(shouldHideVerticalDock, animated: animated)
                }
            }
            syncPostureAdditionalSafeAreaInsets(snapshot: snapshot)
            return
        }

        // iPad & partial fold: top floating capsule owns visibility
        hideAllBottomFloatingDocks()
        if let verticalDock = verticalSideDockView, !verticalDock.isHidden || !verticalDock.isVisuallyHiddenForTesting {
            verticalDock.isHidden = true
            verticalDock.setHiddenForImmersiveContent(true, animated: false)
            lastAppliedVerticalDockHidden = true
        }

        guard let topBar = padTopTabBarView else {
            syncPostureAdditionalSafeAreaInsets(snapshot: snapshot)
            return
        }
        topBar.isHidden = false
        let activeNav = currentActiveNavigationController()
        let isPushedOrImmersive = activeNav.map { isPushedOrImmersiveContent(in: $0) } ?? false
        let shouldHideTopBar = !dockHideReasons.isEmpty || dockOwner == .hidden || isPushedOrImmersive
        if lastAppliedTopBarHidden != shouldHideTopBar || topBar.isVisuallyHiddenForTesting != shouldHideTopBar {
            lastAppliedTopBarHidden = shouldHideTopBar
            topBar.setHiddenForPushedContent(shouldHideTopBar, animated: animated)
        }
        syncPostureAdditionalSafeAreaInsets(snapshot: snapshot)
    }

    private func applyCompactDockPresentation(animated: Bool) {
        guard let classicDock = floatingDockView else { return }
        let style = effectiveBottomDockStyle
        let useDynamicPill = (style == .dynamicPill) && (dynamicPillDockView != nil)
        let styleChanged = (lastAppliedBottomDockStyle != style)
        lastAppliedBottomDockStyle = style

        let isHiddenNow = !dockHideReasons.isEmpty || dockOwner == .hidden
        syncEditorialTopBarPresentation(
            useDynamicPill: useDynamicPill,
            isHiddenNow: isHiddenNow,
            animated: animated && !styleChanged
        )

        if useDynamicPill, let pill = dynamicPillDockView {
            // Ensure classic dock stays completely hidden when Dynamic Pill is active
            if !classicDock.isHidden || classicDock.alpha > 0.005 || classicDock.isUserInteractionEnabled {
                classicDock.isHidden = true
                classicDock.alpha = 0
                classicDock.isUserInteractionEnabled = false
                classicDock.setCollapseProgress(0, animated: false)
            }
            pill.isHidden = false
            let targetCondense: CGFloat = (dockOwner == .home) ? homeDockCollapseProgress : 0.0
            if styleChanged || abs(pill.scrollCondenseProgress - targetCondense) > 0.002 {
                pill.settleScrollCondenseProgress(targetCondense, animated: animated && !styleChanged)
            }

            if isHiddenNow {
                pill.dismissArcFanIfNeeded(animated: false)
            }
            let expectedAlpha: CGFloat = isHiddenNow ? 0.0 : 1.0
            let visibilityAlreadyMatches = !styleChanged
                && (lastAppliedDockHidden == isHiddenNow)
                && abs(pill.alpha - expectedAlpha) < 0.005
                && pill.isUserInteractionEnabled == !isHiddenNow
            if visibilityAlreadyMatches {
                return
            }
            lastAppliedDockHidden = isHiddenNow

            let applyVisibility = {
                pill.alpha = expectedAlpha
                pill.transform = isHiddenNow ? CGAffineTransform(translationX: 0, y: 28) : .identity
                pill.isUserInteractionEnabled = !isHiddenNow
            }
            if animated && !UIAccessibility.isReduceMotionEnabled {
                UIView.animate(
                    withDuration: 0.26,
                    delay: 0,
                    usingSpringWithDamping: 0.88,
                    initialSpringVelocity: 0.15,
                    options: [.allowUserInteraction, .beginFromCurrentState],
                    animations: applyVisibility
                )
            } else {
                applyVisibility()
            }
            return
        }

        // Classic 4-tab floating Dock active: keep Dynamic Pill hidden
        if let pill = dynamicPillDockView, !pill.isHidden || pill.alpha > 0.005 || pill.isUserInteractionEnabled {
            pill.dismissArcFanIfNeeded(animated: false)
            pill.isHidden = true
            pill.alpha = 0
            pill.isUserInteractionEnabled = false
            pill.settleScrollCondenseProgress(0, animated: false)
        }

        classicDock.isHidden = false
        let targetCollapse: CGFloat
        switch dockOwner {
        case .curated:
            targetCollapse = 1.0
        case .home:
            targetCollapse = homeDockCollapseProgress
        case .rootTab, .hidden:
            targetCollapse = 0.0
        }

        let collapseNeedsUpdate = styleChanged
            || (lastAppliedDockCollapseTarget == nil)
            || abs((lastAppliedDockCollapseTarget ?? -1) - targetCollapse) > 0.002
            || abs(classicDock.collapseProgress - targetCollapse) > 0.002
        if collapseNeedsUpdate {
            lastAppliedDockCollapseTarget = targetCollapse
            classicDock.settleCollapseProgress(targetCollapse, animated: animated && !styleChanged)
        }

        let expectedAlpha: CGFloat = isHiddenNow ? 0.0 : 1.0
        let visibilityAlreadyMatches = !styleChanged
            && (lastAppliedDockHidden == isHiddenNow)
            && abs(classicDock.alpha - expectedAlpha) < 0.005
            && classicDock.isUserInteractionEnabled == !isHiddenNow
        if visibilityAlreadyMatches {
            return
        }
        lastAppliedDockHidden = isHiddenNow

        let applyVisibility = {
            classicDock.alpha = expectedAlpha
            classicDock.transform = isHiddenNow ? CGAffineTransform(translationX: 0, y: 28) : .identity
            classicDock.isUserInteractionEnabled = !isHiddenNow
        }

        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.26,
                delay: 0,
                usingSpringWithDamping: 0.88,
                initialSpringVelocity: 0.15,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: applyVisibility
            )
        } else {
            applyVisibility()
        }
    }

    /// Invoked explicitly from the collapsed Logo bubble menu's "回到顶部" item (never on bare tap).
    private func handleLogoMenuScrollToTop() {
        homeDockCollapseProgress = 0
        floatingDockView?.settleCollapseProgress(0, animated: true)
        dynamicPillDockView?.settleScrollCondenseProgress(0, animated: true)
        if let nav = currentActiveNavigationController() {
            if let home = nav.topViewController as? HomeViewController {
                home.scrollToTop(animated: true)
            } else if let scrollView = findPrimaryScrollView(in: nav.topViewController?.view) {
                let topY = -scrollView.adjustedContentInset.top
                scrollView.setContentOffset(CGPoint(x: 0, y: topY), animated: true)
            }
        }
    }

    private func findPrimaryScrollView(in view: UIView?) -> UIScrollView? {
        guard let root = view else { return nil }
        if let sv = root as? UIScrollView { return sv }
        for sub in root.subviews {
            if let found = findPrimaryScrollView(in: sub) { return found }
        }
        return nil
    }

    // MARK: - Dock Long-Press Menu Action Router

    private func handleDockMenuAction(_ action: MarcoDockMenuAction) {
        MarcoHaptics.selection()
        let store = AppStateStore.shared

        switch action {
        case .refreshHome:
            selectSection(.home)
            homeNavigationController()?.popToRootViewController(animated: false)
            (cachedControllers[.home] as? HomeViewController)?.refreshHomeContent()

        case .switchSource:
            selectSection(.home)
            homeNavigationController()?.popToRootViewController(animated: false)
            (cachedControllers[.home] as? HomeViewController)?.presentSitePicker()

        case .switchDepot:
            selectSection(.home)
            homeNavigationController()?.popToRootViewController(animated: false)
            (cachedControllers[.home] as? HomeViewController)?.presentMultiDepotPicker()

        case .scrollToTop:
            selectSection(.home)
            homeNavigationController()?.popToRootViewController(animated: false)
            (cachedControllers[.home] as? HomeViewController)?.scrollToTop(animated: true)

        case .importLive:
            selectSection(.live)
            if let liveVC = cachedControllers[.live] as? LiveTvViewController {
                liveVC.loadViewIfNeeded()
                liveVC.presentImportLiveSource()
            }

        case .manageLive:
            selectSection(.live)
            if let liveVC = cachedControllers[.live] as? LiveTvViewController {
                liveVC.loadViewIfNeeded()
                liveVC.presentManageLiveSources()
            }

        case .refreshLive:
            selectSection(.live)
            if let liveVC = cachedControllers[.live] as? LiveTvViewController {
                liveVC.loadViewIfNeeded()
                liveVC.refreshActiveLivePlaylist()
            }

        case .toggleHideUnreachable:
            selectSection(.live)
            if let liveVC = cachedControllers[.live] as? LiveTvViewController {
                liveVC.loadViewIfNeeded()
                liveVC.toggleHideUnreachable()
            }

        case .libraryFavorites:
            selectSection(.library)
            if let libVC = cachedControllers[.library] as? LibraryViewController {
                libVC.loadViewIfNeeded()
                libVC.selectSegment(0)
            }

        case .libraryHistory:
            selectSection(.library)
            if let libVC = cachedControllers[.library] as? LibraryViewController {
                libVC.loadViewIfNeeded()
                libVC.selectSegment(1)
            }

        case .libraryDownloads:
            selectSection(.library)
            if let libVC = cachedControllers[.library] as? LibraryViewController {
                libVC.loadViewIfNeeded()
                libVC.selectSegment(2)
            }

        case .libraryPersonal:
            selectSection(.library)
            if let libVC = cachedControllers[.library] as? LibraryViewController {
                libVC.loadViewIfNeeded()
                libVC.selectSegment(3)
            }

        case .libraryAdd:
            selectSection(.library)
            if let libVC = cachedControllers[.library] as? LibraryViewController {
                libVC.loadViewIfNeeded()
                libVC.presentAddResourceLibrary()
            }

        case .openConfigCenter:
            ConfigCenterViewController.presentSheet(from: self, store: store)

        case .settingsSources:
            openSettingsCategory(.sources)

        case .settingsNetdisk:
            openSettingsCategory(.netdisk)

        case .settingsCloudSync:
            openSettingsCategory(.cloudSync)

        case .settingsAiLab:
            openSettingsCategory(.aiLab)

        case .searchAggregate:
            pushSearch(query: nil, scope: .all, animated: true)

        case .searchSwitchSource:
            selectSection(.home)
            if let homeVC = cachedControllers[.home] as? HomeViewController {
                homeVC.loadViewIfNeeded()
                homeVC.presentSitePicker()
            }

        case .searchClearHistory:
            store.storage.clearSearchHistory(isPrivateSpace: store.isPrivacySpaceUnlocked)
            NotificationCenter.default.post(name: .marcoStateDidChange, object: store)
        }
    }

    private func openSettingsCategory(_ category: SettingsCategory) {
        let snapshot = resolveCurrentPostureSnapshot()
        if snapshot.usesTopGlassCapsuleNav {
            presentPadSettingsFormSheet(initialCategory: category, animated: true)
            return
        }
        selectSection(.settings)
        if let settingsVC = cachedControllers[.settings] as? SettingsSplitViewController {
            settingsVC.loadViewIfNeeded()
            settingsVC.openCategory(category)
        }
    }

    // MARK: - Editorial Top Bar & Dock Style Switching

    private func syncChildEditorialTopBarMode(_ active: Bool) {
        (cachedControllers[.home] as? HomeViewController)?.setEditorialTopBarMode(active)
        (cachedControllers[.live] as? LiveTvViewController)?.setEditorialTopBarMode(active)
        (cachedControllers[.library] as? LibraryViewController)?.setEditorialTopBarMode(active)
    }

    private func syncEditorialTopBarPresentation(
        useDynamicPill: Bool,
        isHiddenNow: Bool,
        animated: Bool,
        snapshot: MarcoPostureSnapshot? = nil
    ) {
        syncChildEditorialTopBarMode(useDynamicPill)
        guard let bar = editorialTopBarView else { return }

        let activeSnapshot = snapshot ?? resolveCurrentPostureSnapshot()
        if activeSnapshot.isAnyDuoPosture && activeSnapshot.usesBottomFloatingDock {
            let header = activeSnapshot.statusHeaderGeometry
            let row1CenterY = CGFloat(header.rowCenterY > 0.0 ? header.rowCenterY : Double(activeSnapshot.topRowCenterY > 0 ? activeSnapshot.topRowCenterY : 48.0))
            let leadAvoid = max(CGFloat(DuoPostureLayoutMath.duoDefaultTopRowLeadingAvoidance), CGFloat(header.topRowLeadingAvoidance))
            let trailAvoid = max(CGFloat(header.topRowTrailingAvoidance), 148.0)
            bar.applyDuoHeaderLayout(
                isDuo: true,
                rowCenterY: row1CenterY,
                leadingAvoidance: leadAvoid,
                trailingAvoidance: trailAvoid
            )
        } else {
            bar.applyDuoHeaderLayout(isDuo: false)
        }

        let visualSection: AppSection = (activeSection == .discover) ? .home : activeSection
        let isEditorialPrimaryTab = (visualSection == .home || visualSection == .live || visualSection == .library)
        let shouldHide = !useDynamicPill || isHiddenNow || !isEditorialPrimaryTab

        bar.refreshPrivacyBadge()

        let isHomeHeroContext = (activeSection == .home || activeSection == .discover)
            && dockOwner == .home
            && homeEditorialOverDarkHero
        dynamicPillDockView?.setOverDarkBackdrop(
            isHomeHeroContext,
            tintColor: isHomeHeroContext ? homeEditorialBackdropColor : nil,
            animated: animated
        )

        if !shouldHide {
            bar.isHidden = false
            if bar.selectedSection != visualSection {
                bar.setSelectedSection(visualSection, animated: animated)
            }
            if lastEditorialTopBarSection != visualSection {
                lastEditorialTopBarSection = visualSection
                switch visualSection {
                case .home, .discover:
                    bar.setRightBrandHub()
                    bar.setOverDarkHero(homeEditorialOverDarkHero, animated: animated)
                    bar.setContentScrolled(homeEditorialScrolled, animated: animated)
                case .live:
                    bar.setOverDarkHero(false, animated: animated)
                    bar.setContentScrolled(false, animated: animated)
                    bar.setRightActions([
                        MarcoEditorialTopAction(id: "live.import", title: "导入", symbolName: "plus.circle") { [weak self] in
                            if let liveVC = self?.cachedControllers[.live] as? LiveTvViewController {
                                liveVC.loadViewIfNeeded()
                                liveVC.presentImportLiveSource()
                            }
                        },
                        MarcoEditorialTopAction(id: "live.refresh", title: "刷新", symbolName: "arrow.clockwise") { [weak self] in
                            if let liveVC = self?.cachedControllers[.live] as? LiveTvViewController {
                                liveVC.loadViewIfNeeded()
                                liveVC.refreshActiveLivePlaylist()
                            }
                        },
                    ])
                case .library:
                    bar.setOverDarkHero(false, animated: animated)
                    bar.setContentScrolled(false, animated: animated)
                    bar.setRightActions([
                        MarcoEditorialTopAction(id: "library.netdisk", title: "网盘", symbolName: "icloud") { [weak self] in
                            self?.openSettingsCategory(.netdisk)
                        },
                        MarcoEditorialTopAction(id: "library.sync", title: "同步", symbolName: "arrow.2.circlepath") { [weak self] in
                            self?.openSettingsCategory(.cloudSync)
                        },
                    ])
                case .settings, .search:
                    break
                }
            } else if visualSection == .home {
                bar.setOverDarkHero(homeEditorialOverDarkHero, animated: animated)
                bar.setContentScrolled(homeEditorialScrolled, animated: animated)
            }

            if let hostView = rootTabBarController?.view {
                if let pill = dynamicPillDockView, pill.superview === hostView {
                    hostView.insertSubview(bar, belowSubview: pill)
                } else {
                    hostView.bringSubviewToFront(bar)
                }
            }
        }

        let targetAlpha: CGFloat = shouldHide ? 0.0 : 1.0
        let visibilityMatches = (lastAppliedEditorialTopBarHidden == shouldHide)
            && abs(bar.alpha - targetAlpha) < 0.005
            && bar.isUserInteractionEnabled == !shouldHide
        if visibilityMatches {
            if shouldHide {
                bar.isHidden = true
            }
            return
        }
        lastAppliedEditorialTopBarHidden = shouldHide

        let applyState = {
            bar.alpha = targetAlpha
            bar.transform = shouldHide ? CGAffineTransform(translationX: 0, y: -14) : .identity
            bar.isUserInteractionEnabled = !shouldHide
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.24,
                delay: 0,
                usingSpringWithDamping: 0.88,
                initialSpringVelocity: 0.15,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: applyState,
                completion: { _ in
                    if shouldHide {
                        bar.isHidden = true
                    }
                }
            )
        } else {
            applyState()
            if shouldHide {
                bar.isHidden = true
            }
        }
    }

    private func presentEditorialBrandHubSheet() {
        let store = AppStateStore.shared
        let activeSiteName = store.activeSite?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let subtitle = activeSiteName.isEmpty
            ? "选择数据源、多仓或网盘配置"
            : "当前片源：\(activeSiteName)"
        let sheet = UIAlertController(title: "Marco Movie", message: subtitle, preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: "切换片源", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.selectSection(.home)
            self.homeNavigationController()?.popToRootViewController(animated: false)
            (self.cachedControllers[.home] as? HomeViewController)?.presentSitePicker()
        })
        sheet.addAction(UIAlertAction(title: "切换多仓子源", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.selectSection(.home)
            self.homeNavigationController()?.popToRootViewController(animated: false)
            (self.cachedControllers[.home] as? HomeViewController)?.presentMultiDepotPicker()
        })
        sheet.addAction(UIAlertAction(title: "配置中心", style: .default) { [weak self] _ in
            guard let self = self else { return }
            ConfigCenterViewController.presentSheet(from: self, store: AppStateStore.shared)
        })
        sheet.addAction(UIAlertAction(title: "刷新首页内容", style: .default) { [weak self] _ in
            guard let self = self else { return }
            self.selectSection(.home)
            self.homeNavigationController()?.popToRootViewController(animated: false)
            (self.cachedControllers[.home] as? HomeViewController)?.refreshHomeContent()
        })
        sheet.addAction(UIAlertAction(title: "取消", style: .cancel))

        if let popover = sheet.popoverPresentationController, let anchor = editorialTopBarView?.brandHubContainerForTesting {
            popover.sourceView = anchor
            popover.sourceRect = anchor.bounds
            popover.permittedArrowDirections = .up
        }
        MarcoModalPresenter.topPresenter(from: self).present(sheet, animated: true)
    }

    // MARK: - Native Liquid Glass Dynamic Pill Live Data & Actions

    @objc private func handleDynamicPillStateDidChange() {
        syncDynamicPillLiveData(force: false)
        editorialTopBarView?.refreshPrivacyBadge()
        guard isViewLoaded, !isRotationTransitionInFlight else { return }
        if lastAppliedBottomDockStyle != effectiveBottomDockStyle {
            lastAppliedPostureKey = ""
            applyPostureChrome(overrideSize: nil, traits: traitCollection, animated: true, force: true)
        }
    }

    private func switchBottomDockStyle(
        _ style: IosBottomDockStyle,
        showFeedbackToast: Bool = false
    ) {
        let store = AppStateStore.shared
        store.storage.updatePreferences { $0.iosBottomDockStyle = style }
        if dynamicPillStyleOverrideForTesting != nil {
            dynamicPillStyleOverrideForTesting = style
        }
        NotificationCenter.default.post(name: .marcoStateDidChange, object: store)

        lastAppliedPostureKey = ""
        lastAppliedBottomDockStyle = nil
        lastAppliedDockHidden = nil
        lastAppliedEditorialTopBarHidden = nil
        lastEditorialTopBarSection = nil
        applyPostureChrome(overrideSize: nil, traits: traitCollection, animated: true, force: true)

        if showFeedbackToast {
            let label = (style == .dynamicPill) ? "已切换至灵动丸样式" : "已切换至经典四栏底栏"
            showDockStyleSwitchToast(label)
        }
    }

    private func showDockStyleSwitchToast(_ message: String) {
        guard let hostView = rootTabBarController?.view ?? view else { return }
        activeDockStyleToastView?.removeFromSuperview()

        let dark = (traitCollection.userInterfaceStyle == .dark)
        let container = UIView()
        container.translatesAutoresizingMaskIntoConstraints = false
        container.clipsToBounds = true
        container.layer.cornerCurve = .continuous
        container.layer.cornerRadius = 18
        container.layer.borderWidth = 0.6
        container.layer.borderColor = (dark
            ? UIColor.white.withAlphaComponent(0.22)
            : UIColor.black.withAlphaComponent(0.10)).cgColor
        container.backgroundColor = dark
            ? UIColor(red: 0.10, green: 0.12, blue: 0.17, alpha: 0.78)
            : UIColor.white.withAlphaComponent(0.86)
        container.isUserInteractionEnabled = false
        container.accessibilityIdentifier = "marco.dock_style_toast"

        let blur = UIVisualEffectView(
            effect: UIBlurEffect(style: dark ? .systemChromeMaterialDark : .systemChromeMaterialLight)
        )
        blur.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(blur)

        let iconView = UIImageView(
            image: MarcoSymbols.image(
                "sparkles",
                pointSize: 13,
                weight: .semibold,
                hierarchicalColor: MarcoColors.accentTint.resolvedColor(with: traitCollection)
            )
        )
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit

        let label = UILabel()
        label.translatesAutoresizingMaskIntoConstraints = false
        label.text = message
        label.font = UIFont.systemFont(ofSize: 13.0, weight: .semibold)
        label.textColor = dark ? .white : MarcoColors.primaryText.resolvedColor(with: traitCollection)

        let stack = UIStackView(arrangedSubviews: [iconView, label])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 6
        container.addSubview(stack)

        hostView.addSubview(container)
        activeDockStyleToastView = container

        let bottomOffset = dockBottomMarginForCurrentSafeArea() + 78.0
        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: container.topAnchor),
            blur.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            blur.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 9),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -9),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -15),

            container.centerXAnchor.constraint(equalTo: hostView.safeAreaLayoutGuide.centerXAnchor),
            container.bottomAnchor.constraint(equalTo: hostView.bottomAnchor, constant: -bottomOffset),
        ])

        container.alpha = 0
        container.transform = CGAffineTransform(translationX: 0, y: 12).scaledBy(x: 0.94, y: 0.94)
        UIView.animate(
            withDuration: 0.28,
            delay: 0,
            usingSpringWithDamping: 0.80,
            initialSpringVelocity: 0.4,
            options: [.allowUserInteraction],
            animations: {
                container.alpha = 1
                container.transform = .identity
            }
        )

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.85) { [weak container] in
            guard let toast = container, toast.superview != nil else { return }
            UIView.animate(
                withDuration: 0.24,
                delay: 0,
                options: [.curveEaseIn],
                animations: {
                    toast.alpha = 0
                    toast.transform = CGAffineTransform(translationX: 0, y: 8).scaledBy(x: 0.96, y: 0.96)
                },
                completion: { _ in
                    toast.removeFromSuperview()
                }
            )
        }
    }

    private func latestWatchHistoryItemForDynamicPill() -> WatchHistoryItem? {
        let store = AppStateStore.shared
        let items: [WatchHistoryItem] = store.isPrivacySpaceUnlocked
            ? store.storage.privateWatchHistory()
            : store.storage.visiblePublicWatchHistory(for: store.config)
        return items.max(by: { $0.updated < $1.updated }) ?? items.first
    }

    private func syncDynamicPillLiveData(force: Bool) {
        guard let pill = dynamicPillDockView else { return }
        let store = AppStateStore.shared
        let isPrivate = store.isPrivacySpaceUnlocked

        let latestHistory = latestWatchHistoryItemForDynamicPill()
        let visibleSites = store.visibleAvailableSites()
            .filter { !$0.isPickerHiddenUtilitySite && !$0.isBannerNoticeSite && !$0.isConfigCenterSite }
        let activeSiteName = store.activeSite?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let liveSources = store.visibleLiveSources()
        let loggedInDrives = store.loggedInNetdiskCount
        let mountedCount = store.mountedMediaLibraries().count
        let favorites = isPrivate ? store.storage.privateFavorites() : store.storage.favorites()
        let latestFavTitle = favorites.first?.title.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let historySig = latestHistory.map {
            "\($0.site)|\($0.id)|\($0.title)|\($0.episode)|\($0.position)|\($0.duration)|\($0.poster)|\($0.updated)"
        } ?? "none"
        let liveFirst = liveSources.first?.name ?? ""
        let signature = "\(isPrivate ? 1 : 0)|\(historySig)|\(activeSiteName)|\(visibleSites.count)|\(liveFirst)|\(liveSources.count)|\(activeSection.rawValue)|\(loggedInDrives)|\(mountedCount)|\(favorites.count)|\(latestFavTitle)"

        if !force && signature == lastDynamicPillDataSignature {
            return
        }
        lastDynamicPillDataSignature = signature

        // 1. Brand card
        pill.updateCard(
            .brand,
            content: MarcoDynamicPillCardContent(
                title: "Marco Movie",
                subtitle: activeSection == .home ? "滑卡切换 · 轻点回顶" : "轻点返回主页 · 滑卡切换"
            )
        )

        // 2. Resume card (position & duration in WatchHistoryItem are milliseconds)
        if let latest = latestHistory {
            let posSec = max(0, latest.position) / 1000
            let durSec = max(0, latest.duration) / 1000
            let progressFloat = DynamicPillDeckMath.resumeProgressFraction(
                positionSec: posSec,
                durationSec: durSec
            ).map { Float($0) }
            let cleanTitle = latest.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let subtitle = DynamicPillDeckMath.formatResumeSubtitle(
                episode: latest.episode,
                positionSec: posSec,
                durationSec: durSec
            )
            let posterUrl = latest.poster.trimmingCharacters(in: .whitespacesAndNewlines)
            let cachedPoster: UIImage? = (posterUrl == lastDynamicPillResumePosterUrl) ? lastDynamicPillResumePosterImage : nil
            let resumeContent = MarcoDynamicPillCardContent(
                title: cleanTitle.isEmpty ? "继续观看" : cleanTitle,
                subtitle: subtitle,
                badge: "续播",
                progress: progressFloat,
                poster: cachedPoster
            )
            pill.setHasWatchHistory(true)
            pill.updateCard(.resume, content: resumeContent)

            if !posterUrl.isEmpty && posterUrl != lastDynamicPillResumePosterUrl {
                lastDynamicPillResumePosterUrl = posterUrl
                lastDynamicPillResumePosterImage = nil
                dynamicPillPosterToken?.cancel()
                dynamicPillPosterToken = PosterImageLoader.shared.loadImage(
                    urlString: posterUrl,
                    isPrivate: isPrivate,
                    title: cleanTitle,
                    maxPixelDimension: 220,
                    priority: .visibleCard,
                    preferPortrait: true
                ) { [weak self, weak pill] image in
                    guard let self = self, let pill = pill else { return }
                    guard self.lastDynamicPillResumePosterUrl == posterUrl else { return }
                    self.lastDynamicPillResumePosterImage = image
                    var updated = resumeContent
                    updated.poster = image
                    pill.updateCard(.resume, content: updated)
                }
            } else if posterUrl.isEmpty {
                dynamicPillPosterToken?.cancel()
                dynamicPillPosterToken = nil
                lastDynamicPillResumePosterUrl = ""
                lastDynamicPillResumePosterImage = nil
            }
        } else {
            dynamicPillPosterToken?.cancel()
            dynamicPillPosterToken = nil
            lastDynamicPillResumePosterUrl = ""
            lastDynamicPillResumePosterImage = nil
            pill.setHasWatchHistory(false)
            pill.updateCard(
                .resume,
                content: MarcoDynamicPillCardContent(
                    title: "继续观看",
                    subtitle: "播放影片后自动出现在这里",
                    badge: ""
                )
            )
        }

        // 3. Quick Source card
        pill.updateCard(
            .source,
            content: MarcoDynamicPillCardContent(
                title: activeSiteName.isEmpty ? "尚未选择片源" : activeSiteName,
                subtitle: visibleSites.isEmpty ? "轻点导入或配置影视源" : "轻点一键切换片源",
                badge: visibleSites.isEmpty ? "换源" : "\(visibleSites.count) 站"
            )
        )

        // 4. Live TV card
        let liveSubtitle: String
        if activeSection == .live {
            liveSubtitle = liveSources.isEmpty ? "正在直播页 · 轻点导入直播源" : "正在浏览直播频道"
        } else if !liveFirst.isEmpty {
            liveSubtitle = "默认源 · \(liveFirst)"
        } else {
            liveSubtitle = "轻点进入高清频道直播"
        }
        pill.updateCard(
            .live,
            content: MarcoDynamicPillCardContent(
                title: "电视直播",
                subtitle: liveSubtitle,
                badge: liveSources.isEmpty ? "直播" : "\(liveSources.count) 源",
                isLiveIndicatorVisible: (activeSection == .live)
            )
        )

        // 5. Cloud & Netdisk Center card
        let cloudSub: String
        let cloudBadge: String
        if loggedInDrives > 0 && mountedCount > 0 {
            cloudSub = "已登录 \(loggedInDrives) 个网盘 · \(mountedCount) 个媒体库"
            cloudBadge = "已登 \(loggedInDrives)"
        } else if loggedInDrives > 0 {
            cloudSub = "管理网盘 Cookie 与配置中心同步"
            cloudBadge = "已登 \(loggedInDrives)"
        } else if mountedCount > 0 {
            cloudSub = "已挂载 \(mountedCount) 个个人媒体库"
            cloudBadge = "\(mountedCount) 库"
        } else {
            cloudSub = "登录夸克 / UC / 阿里云盘"
            cloudBadge = "去登录"
        }
        pill.updateCard(
            .cloud,
            content: MarcoDynamicPillCardContent(
                title: "云盘中心",
                subtitle: cloudSub,
                badge: cloudBadge
            )
        )

        // 6. Favorites / Library card
        pill.updateCard(
            .favorites,
            content: MarcoDynamicPillCardContent(
                title: "追剧收藏",
                subtitle: latestFavTitle.isEmpty ? "轻点查看收藏、历史与下载" : "最近：\(latestFavTitle)",
                badge: favorites.isEmpty ? "我的" : "\(favorites.count) 部"
            )
        )
    }

    private func handleDynamicPillCardTapped(_ kind: DynamicPillCardKind) {
        switch kind {
        case .brand:
            homeDockCollapseProgress = 0
            dynamicPillDockView?.settleScrollCondenseProgress(0, animated: true)
            if activeSection != .home {
                selectSection(.home)
            }
            homeNavigationController()?.popToRootViewController(animated: true)
            (cachedControllers[.home] as? HomeViewController)?.scrollToTop(animated: true)

        case .resume:
            if let latest = latestWatchHistoryItemForDynamicPill() {
                if activeSection != .home {
                    selectSection(.home)
                }
                homeNavigationController()?.popToRootViewController(animated: false)
                if let homeVC = cachedControllers[.home] as? HomeViewController {
                    homeVC.loadViewIfNeeded()
                    homeVC.resumeWatchHistoryItem(latest, autoResume: true)
                }
            } else {
                handleDockMenuAction(.libraryHistory)
            }

        case .source:
            handleDockMenuAction(.switchSource)

        case .live:
            selectSection(.live)

        case .cloud:
            ConfigCenterViewController.presentSheet(from: self, store: AppStateStore.shared)

        case .favorites:
            handleDockMenuAction(.libraryFavorites)
        }
    }

    // MARK: - UINavigationControllerDelegate

    public func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation,
        from fromVC: UIViewController,
        to toVC: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        if #available(iOS 18.0, *) {
            if toVC is DynamicIslandSplitStageTransitionable {
                toVC.preferredTransition = nil
            }
            if fromVC is DynamicIslandSplitStageTransitionable {
                fromVC.preferredTransition = nil
            }
        }
        if operation == .push, toVC is DynamicIslandSplitStageTransitionable {
            return DynamicIslandSplitDetailTransitionAnimator(operation: .push)
        }
        if operation == .pop, fromVC is DynamicIslandSplitStageTransitionable {
            let popState = navigationController.interactivePopGestureRecognizer?.state
            if popState != .began && popState != .changed {
                return DynamicIslandSplitDetailTransitionAnimator(operation: .pop)
            }
        }
        return MarcoZoomTransitionHelper.animationController(
            for: navigationController,
            operation: operation,
            from: fromVC,
            to: toVC
        )
    }

    public func navigationController(
        _ navigationController: UINavigationController,
        willShow viewController: UIViewController,
        animated: Bool
    ) {
        if #available(iOS 18.0, *), viewController is DynamicIslandSplitStageTransitionable {
            viewController.preferredTransition = nil
        }
        // Localize system back button across all pushed screens (never show English "< Back").
        viewController.navigationItem.backButtonTitle = "返回"
        viewController.navigationItem.backButtonDisplayMode = .minimal

        let isRootTabPage = (viewController === navigationController.viewControllers.first)
            && (
                (viewController is LiveTvViewController)
                || (viewController is LibraryViewController)
                || (viewController is SettingsSplitViewController)
            )

        let shouldHideNavBar = (viewController is HomeViewController)
            || (viewController is CuratedPosterWallViewController)
            || (viewController is StudioRibbonHelixViewController)
            || (viewController is VideoDetailViewController)
            || (viewController is SplitMiniPlayerViewController)
            || (viewController is DynamicIslandSplitStageTransitionable)
            || isRootTabPage
        navigationController.setNavigationBarHidden(shouldHideNavBar, animated: animated)
        if !shouldHideNavBar {
            navigationController.navigationBar.prefersLargeTitles = false
        }

        if navigationController === currentActiveNavigationController() {
            if viewController is CuratedPosterWallViewController {
                dockOwner = .curated
            } else if (viewController is StudioRibbonHelixViewController)
                || (viewController is VideoDetailViewController)
                || (viewController is SplitMiniPlayerViewController)
                || (viewController is DynamicIslandSplitStageTransitionable)
                || navigationController.viewControllers.count > 1
                || (viewController is SearchViewController)
            {
                dockOwner = .hidden
            } else if navigationController === sectionNavControllers[.home] {
                dockOwner = .home
            } else {
                dockOwner = .rootTab
            }
            let snapshot = resolveCurrentPostureSnapshot()
            applyChromeVisibility(for: snapshot, animated: animated)
        }
    }

    public func navigationController(
        _ navigationController: UINavigationController,
        didShow viewController: UIViewController,
        animated: Bool
    ) {
        MarcoInteractivePopCoordinator.ensureActive(on: navigationController)
        if navigationController === currentActiveNavigationController() {
            reconcileNavigationChrome(for: navigationController, animated: animated)
            setNeedsStatusBarAppearanceUpdate()
        }

        let isPlaybackOrDetailScreen = (viewController is VideoDetailViewController)
            || (viewController is SplitMiniPlayerViewController)
            || (viewController is DynamicIslandSplitStageTransitionable)
        if isPlaybackOrDetailScreen {
            wasShowingPlaybackOrDetail = true
            lastObservedHistoryUpdatedMs = latestWatchHistoryItemForDynamicPill()?.updated ?? lastObservedHistoryUpdatedMs
        } else if viewController === navigationController.viewControllers.first {
            syncDynamicPillLiveData(force: false)
            if wasShowingPlaybackOrDetail {
                wasShowingPlaybackOrDetail = false
                let newest = latestWatchHistoryItemForDynamicPill()
                let updatedAdvanced = (newest?.updated ?? 0) > lastObservedHistoryUpdatedMs
                if newest != nil && (updatedAdvanced || lastObservedHistoryUpdatedMs == 0) {
                    lastObservedHistoryUpdatedMs = newest?.updated ?? lastObservedHistoryUpdatedMs
                    dynamicPillDockView?.markPlaybackReturned(animated: animated)
                }
            }
        }

        if viewController is HomeViewController {
            activeSection = .home
            padTopTabBarView?.setSelectedSection(.home, animated: false)
            verticalSideDockView?.setSelectedSection(.home, animated: false)
            dynamicPillDockView?.setSelectedSection(.home, animated: false)
        } else if viewController is CuratedPosterWallViewController
            || viewController is StudioRibbonHelixViewController
        {
            activeSection = .discover
        }
    }

    // MARK: - Styled Navigation & Section Factory

    private func makeStyledNavigationController(
        root: UIViewController,
        prefersLargeTitles: Bool
    ) -> UINavigationController {
        root.navigationItem.backButtonTitle = "返回"
        root.navigationItem.backButtonDisplayMode = .minimal

        let nav = UINavigationController(rootViewController: root)
        nav.navigationBar.prefersLargeTitles = prefersLargeTitles
        nav.navigationBar.tintColor = MarcoColors.accentTint

        MarcoInteractivePopCoordinator.install(on: nav)

        let standard = UINavigationBarAppearance()
        standard.configureWithDefaultBackground()
        standard.backgroundEffect = UIBlurEffect(style: .systemChromeMaterial)
        standard.titleTextAttributes = [.foregroundColor: MarcoColors.primaryText]
        standard.largeTitleTextAttributes = [.foregroundColor: MarcoColors.primaryText]
        standard.shadowColor = MarcoColors.separator

        let scrollEdge = UINavigationBarAppearance()
        scrollEdge.configureWithTransparentBackground()
        scrollEdge.titleTextAttributes = [.foregroundColor: MarcoColors.primaryText]
        scrollEdge.largeTitleTextAttributes = [.foregroundColor: MarcoColors.primaryText]

        nav.navigationBar.standardAppearance = standard
        nav.navigationBar.compactAppearance = standard
        nav.navigationBar.scrollEdgeAppearance = scrollEdge
        return nav
    }

    private func rootPageForSection(_ section: AppSection) -> UIViewController {
        if let cached = cachedControllers[section] {
            return cached
        }
        let store = AppStateStore.shared
        let page: UIViewController
        switch section {
        case .home:
            let home = HomeViewController(store: store)
            home.onRequestSearch = { [weak self] in self?.openSearch(withQuery: nil) }
            home.onRequestOpenSettings = { [weak self] in self?.selectSection(.settings) }
            home.onRequestOpenCurated = { [weak self] in self?.pushCuratedPosterWall() }
            page = home
        case .discover:
            let discover = CuratedPosterWallViewController(store: store)
            discover.onRequestSearch = { [weak self] keyword in
                self?.openSearch(withQuery: keyword)
            }
            page = discover
        case .search:
            page = SearchViewController(store: store, initialQuery: nil)
        case .live:
            page = LiveTvViewController(store: store)
        case .library:
            page = LibraryViewController(store: store)
        case .settings:
            page = SettingsSplitViewController(store: store)
        }
        cachedControllers[section] = page
        return page
    }

    private func homeNavigationController() -> UINavigationController? {
        sectionNavControllers[.home]
    }

    public func currentActiveNavigationController() -> UINavigationController? {
        if let selected = rootTabBarController?.selectedViewController as? UINavigationController {
            return selected
        }
        return sectionNavControllers[activeSection] ?? sectionNavControllers[.home]
    }

    // MARK: - Editorial Blank-Space Horizontal Swipe Navigation (`发现 ↔ 直播 ↔ 我的`)

    private func editorialSwipeTargetSection(from current: AppSection, deltaX: CGFloat) -> AppSection? {
        let normalized: AppSection = (current == .discover) ? .home : current
        let order = MarcoEditorialTopBarView.primarySections
        guard let idx = order.firstIndex(of: normalized) else { return nil }
        if deltaX < 0, idx + 1 < order.count {
            return order[idx + 1]
        }
        if deltaX > 0, idx - 1 >= 0 {
            return order[idx - 1]
        }
        return nil
    }

    @objc private func handleEditorialHorizontalSwipe(_ pan: UIPanGestureRecognizer) {
        guard let hostView = rootTabBarController?.view,
              let currentNav = currentActiveNavigationController()
        else { return }
        let translation = pan.translation(in: hostView)
        let velocity = pan.velocity(in: hostView)

        switch pan.state {
        case .began:
            editorialSwipeStartSection = activeSection

        case .changed:
            let origin = editorialSwipeStartSection ?? activeSection
            let canGo = editorialSwipeTargetSection(from: origin, deltaX: translation.x) != nil
            let damped = canGo
                ? max(-56.0, min(56.0, translation.x * 0.28))
                : max(-18.0, min(18.0, translation.x * 0.10))
            currentNav.view.transform = CGAffineTransform(translationX: damped, y: 0)

        case .ended:
            let origin = editorialSwipeStartSection ?? activeSection
            editorialSwipeStartSection = nil
            let shouldCommit = abs(translation.x) >= 48.0
                || (abs(velocity.x) >= 320.0 && translation.x * velocity.x >= 0)
            if shouldCommit, let target = editorialSwipeTargetSection(from: origin, deltaX: translation.x) {
                currentNav.view.transform = .identity
                let enterFromX: CGFloat = (translation.x < 0) ? 44.0 : -44.0
                MarcoHaptics.selection()
                selectSection(target)
                if let incomingView = sectionNavControllers[target]?.view,
                   !UIAccessibility.isReduceMotionEnabled
                {
                    incomingView.transform = CGAffineTransform(translationX: enterFromX, y: 0)
                    incomingView.alpha = 0.88
                    UIView.animate(
                        withDuration: 0.26,
                        delay: 0,
                        usingSpringWithDamping: 0.88,
                        initialSpringVelocity: 0.30,
                        options: [.allowUserInteraction, .beginFromCurrentState]
                    ) {
                        incomingView.transform = .identity
                        incomingView.alpha = 1.0
                    }
                }
            } else {
                UIView.animate(
                    withDuration: 0.22,
                    delay: 0,
                    usingSpringWithDamping: 0.86,
                    initialSpringVelocity: 0.2,
                    options: [.allowUserInteraction, .beginFromCurrentState]
                ) {
                    currentNav.view.transform = .identity
                }
            }

        case .cancelled, .failed:
            editorialSwipeStartSection = nil
            UIView.animate(withDuration: 0.20) {
                currentNav.view.transform = .identity
            }

        default:
            break
        }
    }
}

extension RootNavigationCoordinator: UIGestureRecognizerDelegate {
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === editorialSwipePanGesture,
              let pan = gestureRecognizer as? UIPanGestureRecognizer,
              let hostView = rootTabBarController?.view
        else {
            return true
        }
        let snapshot = resolveCurrentPostureSnapshot()
        guard snapshot.usesBottomFloatingDock,
              effectiveBottomDockStyle == .dynamicPill,
              dockHideReasons.isEmpty,
              let activeNav = currentActiveNavigationController(),
              !isPushedOrImmersiveContent(in: activeNav)
        else {
            return false
        }

        let vel = pan.velocity(in: hostView)
        let trans = pan.translation(in: hostView)
        let dominantDX = abs(vel.x) > 1.0 ? vel.x : trans.x
        let dominantDY = abs(vel.y) > 1.0 ? vel.y : trans.y
        guard abs(dominantDX) > abs(dominantDY) * 1.25,
              abs(dominantDX) > 12.0 || abs(trans.x) > 4.0
        else {
            return false
        }
        guard editorialSwipeTargetSection(from: activeSection, deltaX: dominantDX) != nil else {
            return false
        }

        // Never intercept touches on the Dynamic Pill, sliders, or horizontal carousels
        let startPoint = pan.location(in: hostView)
        if let pill = dynamicPillDockView, !pill.isHidden, pill.alpha > 0.05 {
            let ptInPill = hostView.convert(startPoint, to: pill)
            if pill.bounds.insetBy(dx: -8, dy: -8).contains(ptInPill) {
                return false
            }
        }
        var cursor: UIView? = hostView.hitTest(startPoint, with: nil)
        while let current = cursor, current !== hostView {
            if current is UISlider || current is UISwitch || current is UISegmentedControl {
                return false
            }
            if let sv = current as? UIScrollView,
               sv.isScrollEnabled,
               sv.contentSize.width > sv.bounds.width + 6.0
            {
                let minX = -sv.adjustedContentInset.left
                let maxX = max(minX, sv.contentSize.width - sv.bounds.width + sv.adjustedContentInset.right)
                let atLeadingEdge = (sv.contentOffset.x <= minX + 2.0)
                let atTrailingEdge = (sv.contentOffset.x >= maxX - 2.0)
                if dominantDX > 0 && !atLeadingEdge {
                    return false
                }
                if dominantDX < 0 && !atTrailingEdge {
                    return false
                }
            }
            cursor = current.superview
        }
        return true
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        guard gestureRecognizer === editorialSwipePanGesture else { return false }
        if let otherScroll = otherGestureRecognizer.view as? UIScrollView,
           otherGestureRecognizer === otherScroll.panGestureRecognizer,
           otherScroll.contentSize.width <= otherScroll.bounds.width + 6.0
        {
            return true
        }
        return false
    }

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }
}
