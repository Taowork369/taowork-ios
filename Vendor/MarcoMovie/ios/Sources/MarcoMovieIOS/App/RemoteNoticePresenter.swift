// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only

import MarcoIOSCore
import UIKit

/// Coordinates startup/foreground remote notice checks, offline-cached blocking enforcement,
/// and per-scene top-level `UIWindow` presentation so blocking gates cover EVERY iPhone/iPad
/// Split View / Stage Manager window and cannot be bypassed by gestures, deep links, or players.
@MainActor
public final class RemoteNoticeCoordinator {
    public static let shared = RemoteNoticeCoordinator()

    private static let cachedBlockingKey = "marco_ios_remote_notice_cached_blocking_v1"
    private static let dismissedIdsKey = "marco_ios_remote_notice_dismissed_ids_v1"

    private final class WeakRootBox {
        weak var controller: UIViewController?
        init(_ controller: UIViewController) { self.controller = controller }
    }

    private let service: RemoteNoticeService
    private let defaults: UserDefaults

    private var trackedRoots: [ObjectIdentifier: WeakRootBox] = [:]
    private var blockingWindows: [ObjectIdentifier: (window: UIWindow, vc: RemoteNoticeBlockingViewController)] = [:]

    public private(set) var activeBlockingNotice: RemoteNotice?
    private var activeDismissibleAlert: UIAlertController?
    private var lastSuccessfulFetchDate: Date?
    private var hasStartedInitialFetch = false
    private var isFetchInFlight = false
    private var fetchGeneration: UInt64 = 0
    private var fetchTask: Task<Void, Never>?

    public var isBlockingActive: Bool {
        activeBlockingNotice != nil
    }

    public init(
        service: RemoteNoticeService = RemoteNoticeService(),
        defaults: UserDefaults = .standard
    ) {
        self.service = service
        self.defaults = defaults
    }

    public func attach(windowScene: UIWindowScene, rootController: UIViewController) {
        let key = ObjectIdentifier(windowScene)
        trackedRoots[key] = WeakRootBox(rootController)
        onForeground(windowScene: windowScene)
    }

    public func detach(windowScene: UIWindowScene?) {
        guard let scene = windowScene else { return }
        let key = ObjectIdentifier(scene)
        trackedRoots.removeValue(forKey: key)
        if let entry = blockingWindows.removeValue(forKey: key) {
            entry.window.isHidden = true
            entry.window.rootViewController = nil
        }
    }

    public func onForeground(windowScene: UIWindowScene?) {
        #if DEBUG || targetEnvironment(simulator)
        if SimulatorVerificationHook.isVerifyModeEnabled
            || ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        {
            return
        }
        #endif

        restoreCachedBlockingIfNeeded()
        if let blocking = activeBlockingNotice {
            presentBlockingWindowsAcrossAllScenes(for: blocking)
        }

        if isFetchInFlight {
            return
        }
        let shouldFetch: Bool
        if !hasStartedInitialFetch {
            shouldFetch = true
        } else if let last = lastSuccessfulFetchDate {
            shouldFetch = Date().timeIntervalSince(last) >= RemoteNoticeService.foregroundRecheckInterval
        } else {
            shouldFetch = true
        }
        if shouldFetch {
            hasStartedInitialFetch = true
            refresh(manualRetry: false)
        }
    }

    public func refresh(manualRetry: Bool) {
        if !manualRetry && isFetchInFlight {
            return
        }
        if manualRetry {
            setBlockingStatusText("正在连接服务器重新检查状态…", isError: false)
        }
        fetchTask?.cancel()
        isFetchInFlight = true
        fetchGeneration &+= 1
        let generation = fetchGeneration
        let (ver, build) = RemoteNoticeService.installedAppVersionAndBuild()
        let dismissed = RemoteNoticeService.decodeDismissedIds(
            from: defaults.stringArray(forKey: Self.dismissedIdsKey)
        )
        let svc = service
        fetchTask = Task { [weak self] in
            defer {
                if let strongSelf = self, strongSelf.fetchGeneration == generation {
                    strongSelf.isFetchInFlight = false
                }
            }
            do {
                let eval = try await svc.fetchAndEvaluate(
                    platform: "ios",
                    currentVersion: ver,
                    currentBuild: build,
                    dismissedIds: dismissed
                )
                guard !Task.isCancelled else { return }
                self?.applyEvaluation(eval, version: ver, build: build, manualRetry: manualRetry)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                if manualRetry {
                    self?.setBlockingStatusText(
                        "暂时无法连接服务器，请检查网络后重试。",
                        isError: true
                    )
                }
                if let blocking = self?.activeBlockingNotice {
                    self?.presentBlockingWindowsAcrossAllScenes(for: blocking)
                }
            }
        }
    }

    private func restoreCachedBlockingIfNeeded() {
        guard let cachedData = defaults.data(forKey: Self.cachedBlockingKey) else { return }
        let (ver, build) = RemoteNoticeService.installedAppVersionAndBuild()
        if let resolved = RemoteNoticeService.resolveCachedBlocking(
            data: cachedData,
            platform: "ios",
            currentVersion: ver,
            currentBuild: build
        ) {
            activeBlockingNotice = resolved
        } else {
            defaults.removeObject(forKey: Self.cachedBlockingKey)
            if activeBlockingNotice?.cacheOffline == true {
                activeBlockingNotice = nil
                tearDownAllBlockingWindows()
            }
        }
    }

    private func applyEvaluation(
        _ eval: RemoteNoticeEvaluation,
        version: String,
        build: Int,
        manualRetry: Bool
    ) {
        lastSuccessfulFetchDate = Date()

        if let blocking = eval.blockingNotice {
            activeBlockingNotice = blocking
            if blocking.cacheOffline,
               let encoded = RemoteNoticeService.encodeCachedBlocking(
                   blocking,
                   cachedVersion: version,
                   cachedBuild: build
               )
            {
                defaults.set(encoded, forKey: Self.cachedBlockingKey)
            } else {
                defaults.removeObject(forKey: Self.cachedBlockingKey)
            }
            dismissUnderlyingPresentedControllers()
            presentBlockingWindowsAcrossAllScenes(for: blocking)
            if manualRetry {
                setBlockingStatusText(
                    "当前版本仍受限，请按提示完成更新后再试。",
                    isError: true
                )
            }
            return
        }

        let wasBlocking = activeBlockingNotice != nil
        activeBlockingNotice = nil
        defaults.removeObject(forKey: Self.cachedBlockingKey)
        if wasBlocking {
            tearDownAllBlockingWindows()
        }

        if let notice = eval.dismissibleNotice {
            presentDismissibleAlert(for: notice)
        }
    }

    private func dismissUnderlyingPresentedControllers() {
        for (_, box) in trackedRoots {
            if let root = box.controller, root.presentedViewController != nil {
                root.dismiss(animated: false)
            }
        }
    }

    private func presentBlockingWindowsAcrossAllScenes(for notice: RemoteNotice) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let liveIds = Set(scenes.map { ObjectIdentifier($0) })
        for staleId in blockingWindows.keys where !liveIds.contains(staleId) {
            if let entry = blockingWindows.removeValue(forKey: staleId) {
                entry.window.isHidden = true
                entry.window.rootViewController = nil
            }
        }

        for scene in scenes {
            let key = ObjectIdentifier(scene)
            if let existing = blockingWindows[key], !existing.window.isHidden {
                existing.vc.update(notice: notice)
                existing.window.makeKeyAndVisible()
                continue
            }

            let vc = RemoteNoticeBlockingViewController(
                notice: notice,
                onTriggerUpdate: { [weak self] hostVC in
                    self?.presentSoftwareUpdateAboveBlocking(from: hostVC)
                },
                onOpenUrl: { urlString in
                    Self.openSanitizedExternalUrl(urlString)
                },
                onRetryCheck: { [weak self] in
                    self?.refresh(manualRetry: true)
                }
            )
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 10
            window.backgroundColor = .clear
            window.rootViewController = vc
            MarcoThemeManager.shared.apply(to: window)
            window.tintColor = MarcoColors.accentTint
            window.makeKeyAndVisible()
            blockingWindows[key] = (window, vc)
        }
    }

    private func setBlockingStatusText(_ text: String, isError: Bool) {
        for (_, entry) in blockingWindows {
            entry.vc.setStatusText(text, isError: isError)
        }
    }

    private func tearDownAllBlockingWindows() {
        for (_, entry) in blockingWindows {
            entry.window.isHidden = true
            entry.window.rootViewController = nil
        }
        blockingWindows.removeAll()
    }

    private func presentSoftwareUpdateAboveBlocking(from hostVC: UIViewController) {
        guard hostVC.presentedViewController == nil else { return }
        let updateVC = AboutAndUpdateSettingsViewController(store: .shared)
        let nav = UINavigationController(rootViewController: updateVC)
        nav.modalPresentationStyle = .pageSheet
        let closeBtn = UIBarButtonItem(
            title: "返回",
            style: .done,
            target: hostVC,
            action: #selector(RemoteNoticeBlockingViewController.dismissPresentedUpdateSheet)
        )
        updateVC.navigationItem.leftBarButtonItem = closeBtn
        hostVC.present(nav, animated: true)
    }

    private func presentDismissibleAlert(for notice: RemoteNotice) {
        guard activeBlockingNotice == nil else { return }
        guard activeDismissibleAlert == nil else { return }
        guard let root = trackedRoots.values.compactMap(\.controller).first else { return }
        let presenter = MarcoModalPresenter.topPresenter(from: root)
        guard !(presenter is UIAlertController) else { return }

        let alert = UIAlertController(
            title: notice.effectiveTitle,
            message: notice.message,
            preferredStyle: .alert
        )
        let hasPrimary = notice.primaryActionType != RemoteNoticeService.actionNone
        if hasPrimary {
            let label = !notice.primaryActionLabel.isEmpty
                ? notice.primaryActionLabel
                : (notice.primaryActionType == RemoteNoticeService.actionUpdate ? "立即更新" : "查看详情")
            alert.addAction(UIAlertAction(title: label, style: .default) { [weak self] _ in
                self?.markDismissed(notice.id)
                self?.activeDismissibleAlert = nil
                if notice.primaryActionType == RemoteNoticeService.actionUpdate {
                    let updateVC = AboutAndUpdateSettingsViewController(store: .shared)
                    let nav = UINavigationController(rootViewController: updateVC)
                    updateVC.navigationItem.leftBarButtonItem = UIBarButtonItem(
                        barButtonSystemItem: .close,
                        target: nav,
                        action: #selector(UINavigationController.marcoDismissSelf)
                    )
                    MarcoModalPresenter.topPresenter(from: root).present(nav, animated: true)
                } else {
                    Self.openSanitizedExternalUrl(notice.effectivePrimaryUrl)
                }
            })
        }
        if !notice.secondaryActionLabel.isEmpty && !notice.secondaryActionUrl.isEmpty {
            alert.addAction(UIAlertAction(title: notice.secondaryActionLabel, style: .default) { [weak self] _ in
                self?.markDismissed(notice.id)
                self?.activeDismissibleAlert = nil
                Self.openSanitizedExternalUrl(notice.secondaryActionUrl)
            })
        }
        alert.addAction(UIAlertAction(title: notice.dismissLabel, style: .cancel) { [weak self] _ in
            self?.markDismissed(notice.id)
            self?.activeDismissibleAlert = nil
        })

        activeDismissibleAlert = alert
        presenter.present(alert, animated: true)
    }

    private func markDismissed(_ id: String) {
        let updated = RemoteNoticeService.appendDismissedId(
            id,
            existing: defaults.stringArray(forKey: Self.dismissedIdsKey)
        )
        defaults.set(updated, forKey: Self.dismissedIdsKey)
    }

    private static func openSanitizedExternalUrl(_ raw: String) {
        let clean = RemoteNoticeService.sanitizeActionUrl(raw)
        guard !clean.isEmpty, let url = URL(string: clean) else { return }
        UIApplication.shared.open(url, options: [:], completionHandler: nil)
    }
}

private extension UINavigationController {
    @objc func marcoDismissSelf() {
        dismiss(animated: true)
    }
}

/// Non-dismissible full-screen glass blocking gate rendered in a dedicated top-level `UIWindow`.
@MainActor
private final class RemoteNoticeBlockingViewController: UIViewController {
    private var notice: RemoteNotice
    private let onTriggerUpdate: (UIViewController) -> Void
    private let onOpenUrl: (String) -> Void
    private let onRetryCheck: () -> Void

    private let badgeLabel = UILabel()
    private let titleLabel = UILabel()
    private let messageLabel = UILabel()
    private let statusLabel = UILabel()
    private let buttonsStack = UIStackView()

    override var preferredStatusBarStyle: UIStatusBarStyle {
        .lightContent
    }

    init(
        notice: RemoteNotice,
        onTriggerUpdate: @escaping (UIViewController) -> Void,
        onOpenUrl: @escaping (String) -> Void,
        onRetryCheck: @escaping () -> Void
    ) {
        self.notice = notice
        self.onTriggerUpdate = onTriggerUpdate
        self.onOpenUrl = onOpenUrl
        self.onRetryCheck = onRetryCheck
        super.init(nibName: nil, bundle: nil)
        isModalInPresentation = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        buildUI()
        applyNotice()
    }

    func update(notice: RemoteNotice) {
        self.notice = notice
        if isViewLoaded {
            applyNotice()
        }
    }

    func setStatusText(_ text: String, isError: Bool) {
        statusLabel.text = text
        statusLabel.textColor = isError ? UIColor.systemOrange : UIColor.systemBlue
        statusLabel.isHidden = text.isEmpty
    }

    @objc func dismissPresentedUpdateSheet() {
        presentedViewController?.dismiss(animated: true)
    }

    private func buildUI() {
        view.backgroundColor = UIColor.black.withAlphaComponent(0.72)

        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        blur.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(blur)
        NSLayoutConstraint.activate([
            blur.topAnchor.constraint(equalTo: view.topAnchor),
            blur.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            blur.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            blur.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        let card = UIView()
        card.translatesAutoresizingMaskIntoConstraints = false
        card.backgroundColor = UIColor(white: 0.12, alpha: 0.96)
        card.layer.cornerRadius = 24
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.45
        card.layer.shadowRadius = 24
        card.layer.shadowOffset = CGSize(width: 0, height: 12)
        view.addSubview(card)

        // Wrap entire card body in a single ScrollView so compact-height landscape iPhones
        // never collapse content or break AutoLayout constraints even with 3 buttons.
        let cardScroll = UIScrollView()
        cardScroll.translatesAutoresizingMaskIntoConstraints = false
        cardScroll.showsVerticalScrollIndicator = true
        cardScroll.alwaysBounceVertical = false
        card.addSubview(cardScroll)

        let stack = UIStackView()
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.spacing = 14
        stack.alignment = .fill
        cardScroll.addSubview(stack)

        badgeLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        badgeLabel.textColor = UIColor(red: 1.0, green: 0.84, blue: 0.80, alpha: 1.0)
        badgeLabel.backgroundColor = UIColor.systemRed.withAlphaComponent(0.28)
        badgeLabel.textAlignment = .center
        badgeLabel.layer.cornerRadius = 11
        badgeLabel.clipsToBounds = true
        let badgeWrap = UIView()
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false
        badgeWrap.addSubview(badgeLabel)
        NSLayoutConstraint.activate([
            badgeLabel.topAnchor.constraint(equalTo: badgeWrap.topAnchor),
            badgeLabel.bottomAnchor.constraint(equalTo: badgeWrap.bottomAnchor),
            badgeLabel.centerXAnchor.constraint(equalTo: badgeWrap.centerXAnchor),
            badgeLabel.heightAnchor.constraint(equalToConstant: 24),
            badgeLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 96),
        ])
        stack.addArrangedSubview(badgeWrap)

        titleLabel.font = .systemFont(ofSize: 21, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0
        stack.addArrangedSubview(titleLabel)

        messageLabel.font = .systemFont(ofSize: 15, weight: .regular)
        messageLabel.textColor = UIColor.white.withAlphaComponent(0.88)
        messageLabel.textAlignment = .left
        messageLabel.numberOfLines = 0
        stack.addArrangedSubview(messageLabel)

        statusLabel.font = .systemFont(ofSize: 13, weight: .medium)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0
        statusLabel.isHidden = true
        stack.addArrangedSubview(statusLabel)

        buttonsStack.axis = .vertical
        buttonsStack.spacing = 10
        buttonsStack.alignment = .fill
        stack.addArrangedSubview(buttonsStack)

        let maxCardWidth = card.widthAnchor.constraint(lessThanOrEqualToConstant: 420)
        let preferredWidth = card.widthAnchor.constraint(equalTo: view.safeAreaLayoutGuide.widthAnchor, constant: -40)
        preferredWidth.priority = .defaultHigh
        let scrollHeight = cardScroll.heightAnchor.constraint(equalTo: cardScroll.contentLayoutGuide.heightAnchor)
        scrollHeight.priority = .defaultHigh
        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
            maxCardWidth,
            preferredWidth,
            card.topAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.topAnchor, constant: 16),
            card.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),

            cardScroll.topAnchor.constraint(equalTo: card.topAnchor),
            cardScroll.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            cardScroll.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            cardScroll.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            scrollHeight,

            stack.topAnchor.constraint(equalTo: cardScroll.contentLayoutGuide.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(equalTo: cardScroll.contentLayoutGuide.bottomAnchor, constant: -22),
            stack.leadingAnchor.constraint(equalTo: cardScroll.frameLayoutGuide.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: cardScroll.frameLayoutGuide.trailingAnchor, constant: -22),
        ])
    }

    private func applyNotice() {
        badgeLabel.text = notice.kind.lowercased() == "force_upgrade" ? "  强制版本更新  " : "  重要系统通知  "
        titleLabel.text = notice.effectiveTitle
        messageLabel.text = notice.message

        for sub in buttonsStack.arrangedSubviews {
            buttonsStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }

        let hasPrimary = notice.primaryActionType != RemoteNoticeService.actionNone
        if hasPrimary {
            let label = !notice.primaryActionLabel.isEmpty
                ? notice.primaryActionLabel
                : (notice.primaryActionType == RemoteNoticeService.actionUpdate ? "立即更新" : "前往下载")
            let btn = makeActionButton(title: label, prominent: true)
            btn.addTarget(self, action: #selector(handlePrimaryTap), for: .touchUpInside)
            buttonsStack.addArrangedSubview(btn)
        }

        if !notice.secondaryActionLabel.isEmpty && !notice.secondaryActionUrl.isEmpty {
            let btn = makeActionButton(title: notice.secondaryActionLabel, prominent: false)
            btn.addTarget(self, action: #selector(handleSecondaryTap), for: .touchUpInside)
            buttonsStack.addArrangedSubview(btn)
        }

        if notice.allowRetryCheck {
            let btn = makeActionButton(title: "重新检查状态", prominent: !hasPrimary)
            btn.addTarget(self, action: #selector(handleRetryTap), for: .touchUpInside)
            buttonsStack.addArrangedSubview(btn)
        }
    }

    private func makeActionButton(title: String, prominent: Bool) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 16, weight: prominent ? .semibold : .medium)
        btn.setTitleColor(prominent ? .white : UIColor.white.withAlphaComponent(0.92), for: .normal)
        btn.backgroundColor = prominent
            ? MarcoColors.accentTint
            : UIColor.white.withAlphaComponent(0.12)
        btn.layer.cornerRadius = 14
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.heightAnchor.constraint(equalToConstant: 46).isActive = true
        return btn
    }

    @objc private func handlePrimaryTap() {
        if notice.primaryActionType == RemoteNoticeService.actionUpdate {
            onTriggerUpdate(self)
        } else {
            onOpenUrl(notice.effectivePrimaryUrl)
        }
    }

    @objc private func handleSecondaryTap() {
        onOpenUrl(notice.secondaryActionUrl)
    }

    @objc private func handleRetryTap() {
        onRetryCheck()
    }
}
