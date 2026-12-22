// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — LocalAuthentication Biometrics & Pure UIKit Privacy Space PIN Controller

import LocalAuthentication
import MarcoIOSCore
import UIKit

// MARK: - Biometric Authentication Helper

public enum BiometricKind: Equatable, Sendable {
    case none
    case touchID
    case faceID
    case opticID

    public var displayName: String {
        switch self {
        case .faceID: return "面容 ID"
        case .touchID: return "触控 ID"
        case .opticID: return "Optic ID"
        case .none: return "生物识别"
        }
    }

    public var symbolName: String {
        switch self {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        case .none: return "lock.shield"
        }
    }
}

public enum BiometricAuthOutcome: Equatable, Sendable {
    case authenticated
    case cancelled
    case fallbackToPin
    case notAvailable(String)
    case failed(String)
}

public enum BiometricPrivacyAuth {
    /// Inspects the device's available biometric hardware without prompting the user.
    public static func availableBiometry() -> BiometricKind {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error) else {
            return .none
        }
        if #available(iOS 17.0, *), context.biometryType == .opticID {
            return .opticID
        }
        switch context.biometryType {
        case .faceID:
            return .faceID
        case .touchID:
            return .touchID
        default:
            return .none
        }
    }

    public static func isBiometricAvailable() -> Bool {
        availableBiometry() != .none
    }

    /// Evaluates Face ID / Touch ID (or device authentication if requested) via `LAContext`.
    /// Completion is always delivered on the main queue.
    public static func authenticate(
        reason: String = "验证身份以进入私密空间",
        allowDevicePasscodeFallback: Bool = false,
        fallbackButtonTitle: String? = "使用 PIN 码",
        completion: @escaping (BiometricAuthOutcome) -> Void
    ) {
        let context = LAContext()
        context.localizedFallbackTitle = fallbackButtonTitle
        context.localizedCancelTitle = "取消"

        let policy: LAPolicy = allowDevicePasscodeFallback
            ? .deviceOwnerAuthentication
            : .deviceOwnerAuthenticationWithBiometrics

        var authError: NSError?
        guard context.canEvaluatePolicy(policy, error: &authError) else {
            let message = authError?.localizedDescription ?? "当前设备不支持或未启用生物识别"
            DispatchQueue.main.async {
                completion(.notAvailable(message))
            }
            return
        }

        context.evaluatePolicy(policy, localizedReason: reason) { success, error in
            DispatchQueue.main.async {
                if success {
                    completion(.authenticated)
                    return
                }
                guard let laError = error as? LAError else {
                    completion(.failed(error?.localizedDescription ?? "身份验证未通过"))
                    return
                }
                switch laError.code {
                case .userCancel, .systemCancel, .appCancel:
                    completion(.cancelled)
                case .userFallback:
                    completion(.fallbackToPin)
                case .biometryNotAvailable, .biometryNotEnrolled, .passcodeNotSet:
                    completion(.notAvailable(laError.localizedDescription))
                default:
                    completion(.failed(laError.localizedDescription))
                }
            }
        }
    }

    /// Swift concurrency wrapper backed by iOS 14-compatible completion bridging.
    public static func authenticate(
        reason: String = "验证身份以进入私密空间",
        allowDevicePasscodeFallback: Bool = false,
        fallbackButtonTitle: String? = "使用 PIN 码"
    ) async -> BiometricAuthOutcome {
        await withCheckedContinuation { continuation in
            authenticate(
                reason: reason,
                allowDevicePasscodeFallback: allowDevicePasscodeFallback,
                fallbackButtonTitle: fallbackButtonTitle
            ) { outcome in
                continuation.resume(returning: outcome)
            }
        }
    }
}

// MARK: - Privacy PIN Types

public enum PrivacyPinMode: Equatable, Sendable {
    /// First-time PIN creation with 2-step enter + confirm verification.
    case setup
    /// Verify existing PIN (with optional Face ID / Touch ID unlock).
    case verify
}

public enum PrivacyPinResult: Equatable, Sendable {
    /// Setup completed with the newly confirmed PIN string.
    case created(String)
    /// PIN matched successfully in `.verify` mode.
    case verified
    /// Unlocked via Face ID / Touch ID in `.verify` mode.
    case biometricUnlocked
    /// User dismissed or tapped Cancel.
    case cancelled
}

// MARK: - Thread-Safe Result Delivery Box

private final class PinCompletionBox {
    private let lock = NSLock()
    private var handler: ((PrivacyPinResult) -> Void)?

    init(_ handler: ((PrivacyPinResult) -> Void)?) {
        self.handler = handler
    }

    func set(_ handler: ((PrivacyPinResult) -> Void)?) {
        lock.lock()
        self.handler = handler
        lock.unlock()
    }

    func fireOnce(_ result: PrivacyPinResult) {
        let cb: ((PrivacyPinResult) -> Void)?
        lock.lock()
        cb = handler
        handler = nil
        lock.unlock()
        guard let cb = cb else { return }
        if Thread.isMainThread {
            cb(result)
        } else {
            DispatchQueue.main.async { cb(result) }
        }
    }
}

// MARK: - Native Apple Lock Screen Minimal Padlock Glyph

private final class VaultPadlockBadgeView: UIView {
    private let iconImageView = UIImageView()
    private var isUnlockedVisual = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        backgroundColor = .clear
        clipsToBounds = false
        isUserInteractionEnabled = false

        iconImageView.translatesAutoresizingMaskIntoConstraints = false
        iconImageView.contentMode = .scaleAspectFit
        iconImageView.tintColor = UIColor.white.withAlphaComponent(0.96)
        addSubview(iconImageView)

        NSLayoutConstraint.activate([
            iconImageView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconImageView.centerYAnchor.constraint(equalTo: centerYAnchor),
            iconImageView.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor),
            iconImageView.heightAnchor.constraint(lessThanOrEqualTo: heightAnchor),
        ])
        applyLockSymbol(unlocked: false, pointSize: 26)
    }

    private var lastAppliedPointSize: CGFloat = 0

    private func applyLockSymbol(unlocked: Bool, pointSize: CGFloat) {
        if isUnlockedVisual == unlocked,
           abs(lastAppliedPointSize - pointSize) < 0.25,
           iconImageView.image != nil
        {
            return
        }
        isUnlockedVisual = unlocked
        lastAppliedPointSize = pointSize
        let name = unlocked ? "lock.open.fill" : "lock.fill"
        iconImageView.image = MarcoSymbols.image(
            name,
            pointSize: pointSize,
            weight: .medium,
            hierarchicalColor: UIColor.white.withAlphaComponent(0.96)
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = min(bounds.width, bounds.height)
        if side > 0 {
            let pt = max(20.0, min(28.0, side * 0.68))
            applyLockSymbol(unlocked: isUnlockedVisual, pointSize: pt)
        }
    }

    func startShimmerIfAllowed() {
        // Apple Lock Screen padlock stays calm and restrained without glowing orb shimmer.
    }

    func pulseSuccess() {
        let side = min(bounds.width, bounds.height)
        let pt = side > 0 ? max(20.0, min(28.0, side * 0.68)) : 26.0
        applyLockSymbol(unlocked: true, pointSize: pt)
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(
            withDuration: 0.14,
            delay: 0,
            options: [.curveEaseOut],
            animations: {
                self.iconImageView.transform = CGAffineTransform(translationX: 0, y: -3).scaledBy(x: 1.12, y: 1.12)
            },
            completion: { _ in
                UIView.animate(
                    withDuration: 0.24,
                    delay: 0,
                    usingSpringWithDamping: 0.72,
                    initialSpringVelocity: 0.4,
                    options: [],
                    animations: {
                        self.iconImageView.transform = .identity
                    }
                )
            }
        )
    }
}

// MARK: - Native Apple iOS Lock Screen Circular Translucent Keypad Button

private final class PrivacyKeypadButton: UIButton, UIPointerInteractionDelegate {
    private static let letterSubtitles: [String: String] = [
        "2": "A B C",
        "3": "D E F",
        "4": "G H I",
        "5": "J K L",
        "6": "M N O",
        "7": "P Q R S",
        "8": "T U V",
        "9": "W X Y Z",
    ]

    private let isDigitKey: Bool
    private let hasLetters: Bool
    private let frostBlurView: UIVisualEffectView?
    private let glassTintOverlay: UIView
    private let digitStack: UIStackView?
    private let digitLabel: UILabel?
    private let lettersLabel: UILabel?

    init(digit: String) {
        self.isDigitKey = true
        let letters = Self.letterSubtitles[digit] ?? ""
        self.hasLetters = !letters.isEmpty
        self.frostBlurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        self.glassTintOverlay = UIView()

        let stack = UIStackView()
        let numLbl = UILabel()
        let subLbl = UILabel()
        self.digitStack = stack
        self.digitLabel = numLbl
        self.lettersLabel = subLbl

        super.init(frame: .zero)
        setupBase()
        accessibilityLabel = digit

        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = -1.5
        stack.isUserInteractionEnabled = false

        numLbl.text = digit
        numLbl.textAlignment = .center
        numLbl.textColor = .white
        numLbl.isUserInteractionEnabled = false

        subLbl.textAlignment = .center
        subLbl.isUserInteractionEnabled = false
        if !letters.isEmpty {
            subLbl.attributedText = NSAttributedString(
                string: letters,
                attributes: [
                    .font: UIFont.systemFont(ofSize: 9.5, weight: .bold),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.92),
                    .kern: 1.5,
                ]
            )
        } else {
            subLbl.isHidden = true
        }

        stack.addArrangedSubview(numLbl)
        stack.addArrangedSubview(subLbl)
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor, constant: hasLetters ? -0.5 : 0.0),
        ])

        updateFontScale(compact: false)
    }

    init(symbolName: String, accessibilityLabel: String) {
        self.isDigitKey = false
        self.hasLetters = false
        self.frostBlurView = nil
        self.glassTintOverlay = UIView()
        self.digitStack = nil
        self.digitLabel = nil
        self.lettersLabel = nil
        super.init(frame: .zero)
        setupBase()
        self.accessibilityLabel = accessibilityLabel
        let icon = MarcoSymbols.image(
            symbolName,
            pointSize: 25,
            weight: .light,
            hierarchicalColor: UIColor.white.withAlphaComponent(0.94)
        )
        setImage(icon, for: .normal)
        tintColor = UIColor.white.withAlphaComponent(0.94)
    }

    init(actionTitle: String, accessibilityLabel: String) {
        self.isDigitKey = false
        self.hasLetters = false
        self.frostBlurView = nil
        self.glassTintOverlay = UIView()
        self.digitStack = nil
        self.digitLabel = nil
        self.lettersLabel = nil
        super.init(frame: .zero)
        setupBase()
        self.accessibilityLabel = accessibilityLabel
        setTitle(actionTitle, for: .normal)
        titleLabel?.font = UIFont.systemFont(ofSize: 16.5, weight: .regular)
        setTitleColor(UIColor.white.withAlphaComponent(0.94), for: .normal)
        setTitleColor(UIColor.white.withAlphaComponent(0.50), for: .highlighted)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupBase() {
        translatesAutoresizingMaskIntoConstraints = false
        adjustsImageWhenHighlighted = false
        backgroundColor = .clear
        clipsToBounds = true
        addInteraction(UIPointerInteraction(delegate: self))

        if let blur = frostBlurView {
            blur.translatesAutoresizingMaskIntoConstraints = false
            blur.isUserInteractionEnabled = false
            insertSubview(blur, at: 0)
            NSLayoutConstraint.activate([
                blur.topAnchor.constraint(equalTo: topAnchor),
                blur.leadingAnchor.constraint(equalTo: leadingAnchor),
                blur.trailingAnchor.constraint(equalTo: trailingAnchor),
                blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }

        glassTintOverlay.translatesAutoresizingMaskIntoConstraints = false
        glassTintOverlay.isUserInteractionEnabled = false
        // Authentic iOS Lock Screen borderless translucent white wash (no outer outline stroke)
        glassTintOverlay.backgroundColor = isDigitKey
            ? UIColor.white.withAlphaComponent(0.13)
            : .clear
        if let blur = frostBlurView {
            insertSubview(glassTintOverlay, aboveSubview: blur)
        } else {
            insertSubview(glassTintOverlay, at: 0)
        }
        NSLayoutConstraint.activate([
            glassTintOverlay.topAnchor.constraint(equalTo: topAnchor),
            glassTintOverlay.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassTintOverlay.trailingAnchor.constraint(equalTo: trailingAnchor),
            glassTintOverlay.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    func updateFontScale(compact: Bool) {
        guard isDigitKey, let numLbl = digitLabel else { return }
        numLbl.font = MarcoTypography.monospacedDigits(
            size: compact ? 27 : 34,
            weight: .light,
            textStyle: .largeTitle
        )
        if hasLetters, let letters = lettersLabel?.attributedText?.string {
            lettersLabel?.attributedText = NSAttributedString(
                string: letters,
                attributes: [
                    .font: UIFont.systemFont(ofSize: compact ? 8.0 : 9.5, weight: .bold),
                    .foregroundColor: UIColor.white.withAlphaComponent(0.92),
                    .kern: compact ? 1.1 : 1.5,
                ]
            )
        }
        digitStack?.spacing = compact ? -2.0 : -1.5
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius = min(bounds.width, bounds.height) * 0.5
        layer.cornerRadius = radius
        frostBlurView?.layer.cornerRadius = radius
        frostBlurView?.clipsToBounds = true
        glassTintOverlay.layer.cornerRadius = radius
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            let activeTint = isDigitKey
                ? UIColor.white.withAlphaComponent(0.46)
                : UIColor.white.withAlphaComponent(0.14)
            let restingTint = isDigitKey
                ? UIColor.white.withAlphaComponent(0.13)
                : UIColor.clear

            if UIAccessibility.isReduceMotionEnabled {
                glassTintOverlay.backgroundColor = isHighlighted ? activeTint : restingTint
                alpha = (!isDigitKey && isHighlighted) ? 0.60 : 1.0
                return
            }

            if isHighlighted {
                // Instant luminous Apple Lock Screen press-in illumination
                UIView.animate(
                    withDuration: 0.045,
                    delay: 0,
                    options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut],
                    animations: {
                        self.glassTintOverlay.backgroundColor = activeTint
                        self.transform = self.isDigitKey
                            ? CGAffineTransform(scaleX: 0.975, y: 0.975)
                            : CGAffineTransform(scaleX: 0.94, y: 0.94)
                    }
                )
            } else {
                // Iconic smooth trailing afterglow fade-out on finger lift
                UIView.animate(
                    withDuration: 0.38,
                    delay: 0,
                    options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut],
                    animations: {
                        self.glassTintOverlay.backgroundColor = restingTint
                        self.transform = .identity
                    }
                )
            }
        }
    }

    func pointerInteraction(
        _ interaction: UIPointerInteraction,
        styleFor region: UIPointerRegion
    ) -> UIPointerStyle? {
        let preview = UITargetedPreview(view: self)
        return UIPointerStyle(effect: .highlight(preview))
    }
}

// MARK: - Fullscreen Obsidian Liquid Glass Privacy PIN View Controller

/// Fullscreen obsidian liquid-glass Privacy Vault PIN setup (2-step) and verification cabin
/// with animated purple-indigo aurora glow, metallic vector padlock badge, starlight PIN dots,
/// 72pt circular frosted-glass keypad, optional Face ID / Touch ID unlock, and iPad Magic Keyboard shortcuts.
public final class PrivacyPinViewController: UIViewController,
    UIAdaptivePresentationControllerDelegate,
    MarcoFixedDarkAppearance
{
    public let mode: PrivacyPinMode
    public let pinLength: Int
    public let allowsBiometrics: Bool
    public let autoPromptBiometrics: Bool
    public let biometricReason: String

    /// Called in `.verify` mode to validate the entered PIN against caller-managed Keychain/hash storage.
    public var verifyHandler: ((String) -> Bool)?

    /// Invoked once on completion or dismissal.
    public var onComplete: ((PrivacyPinResult) -> Void)? {
        didSet {
            completionBox.set(onComplete)
        }
    }

    // MARK: - Testing Hooks

    public var usesObsidianFullScreenStyleForTesting: Bool {
        modalPresentationStyle == .overFullScreen && overrideUserInterfaceStyle == .dark
    }

    public var vaultContentFrameForTesting: CGRect {
        contentStack.frame
    }

    public var keypadFrameForTesting: CGRect {
        keypadRowsStack.convert(keypadRowsStack.bounds, to: view)
    }

    public var closeButtonFrameForTesting: CGRect {
        closeGlassView.frame
    }

    public var currentPostureForTesting: MarcoDevicePosture {
        MarcoFormFactorPostureCoordinator.shared.snapshot(for: self).posture
    }

    public func enterPinDigitsForTesting(_ digits: String) {
        loadViewIfNeeded()
        for ch in digits where ch.isASCII && ch.isNumber {
            guard !finished else { break }
            clearError()
            if enteredDigits.count < pinLength {
                enteredDigits.append(ch)
                refreshDots(animatedIndex: nil)
            }
            if enteredDigits.count == pinLength {
                let completedPin = enteredDigits
                isProcessingTransition = true
                evaluateCompletedPin(completedPin)
            }
        }
    }

    private let completionBox: PinCompletionBox
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private var finished = false
    private var firstStepPin: String?
    private var enteredDigits = ""
    private var isProcessingTransition = false
    private var didAutoPromptBiometrics = false

    private let blurBackdropView = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterialDark))
    private let obsidianBaseView = UIView()
    private let vignetteLayer = CAGradientLayer()

    private let closeGlassView = MarcoGlassSurfaceView(style: .capsule, cornerRadius: 18, isInteractive: true)
    private let closeButton = UIButton(type: .system)

    private let contentStack = UIStackView()
    private let padlockBadge = VaultPadlockBadgeView()
    private var padlockWidthConstraint: NSLayoutConstraint?
    private var padlockHeightConstraint: NSLayoutConstraint?
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let dotsStack = UIStackView()
    private var dotViews: [UIView] = []
    private let errorLabel = UILabel()
    private let keypadRowsStack = UIStackView()
    private var keypadRowStacks: [UIStackView] = []
    private var keypadButtons: [PrivacyKeypadButton] = []
    private var keypadSizeConstraints: [NSLayoutConstraint] = []
    private var biometricButton: PrivacyKeypadButton?
    private var backspaceButton: PrivacyKeypadButton?
    private var currentKeypadButtonSize: CGFloat = 76
    private var currentKeypadRowSpacing: CGFloat = 15
    private var currentKeypadColSpacing: CGFloat = 24

    // Posture-aware container constraints (iPhone / iPad / Duo Book / Duo Tabletop)
    private var contentStackCenterXConstraint: NSLayoutConstraint?
    private var contentStackLeadingConstraint: NSLayoutConstraint?
    private var contentStackTrailingConstraint: NSLayoutConstraint?
    private var contentStackMaxWidthConstraint: NSLayoutConstraint?
    private var contentStackCenterYConstraint: NSLayoutConstraint?
    private var contentStackTopToCloseConstraint: NSLayoutConstraint?
    private var contentStackTopToSafeConstraint: NSLayoutConstraint?
    private var contentStackBottomConstraint: NSLayoutConstraint?
    private var tabletopKeypadConstraints: [NSLayoutConstraint] = []
    private var tabletopKeypadTopConstraint: NSLayoutConstraint?
    private var tabletopKeypadCenterYConstraint: NSLayoutConstraint?
    private var isKeypadDetachedForTabletop = false
    private var lastPostureLayoutKey = ""

    private let availableBiometry: BiometricKind

    public init(
        mode: PrivacyPinMode,
        pinLength: Int = 4,
        allowsBiometrics: Bool = true,
        autoPromptBiometrics: Bool = true,
        biometricReason: String = "验证身份以进入私密空间",
        verifyHandler: ((String) -> Bool)? = nil,
        onComplete: ((PrivacyPinResult) -> Void)? = nil
    ) {
        self.mode = mode
        self.pinLength = min(max(pinLength, 4), 6)
        self.availableBiometry = BiometricPrivacyAuth.availableBiometry()
        self.allowsBiometrics = allowsBiometrics && (mode == .verify) && (self.availableBiometry != .none)
        self.autoPromptBiometrics = autoPromptBiometrics
        self.biometricReason = biometricReason
        self.verifyHandler = verifyHandler
        self.onComplete = onComplete
        self.completionBox = PinCompletionBox(onComplete)
        super.init(nibName: nil, bundle: nil)
        self.overrideUserInterfaceStyle = .dark
        self.modalPresentationStyle = .overFullScreen
        self.modalTransitionStyle = .crossDissolve
        self.modalPresentationCapturesStatusBarAppearance = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        completionBox.fireOnce(.cancelled)
    }

    /// Presents the fullscreen Apple Lock Screen privacy passcode overlay directly via `.overFullScreen` cross-dissolve.
    public static func present(
        from host: UIViewController,
        mode: PrivacyPinMode,
        pinLength: Int = 4,
        allowsBiometrics: Bool = true,
        autoPromptBiometrics: Bool = true,
        biometricReason: String = "验证身份以进入私密空间",
        verifyHandler: ((String) -> Bool)? = nil,
        onComplete: @escaping (PrivacyPinResult) -> Void
    ) {
        let vc = PrivacyPinViewController(
            mode: mode,
            pinLength: pinLength,
            allowsBiometrics: allowsBiometrics,
            autoPromptBiometrics: autoPromptBiometrics,
            biometricReason: biometricReason,
            verifyHandler: verifyHandler,
            onComplete: onComplete
        )
        vc.modalPresentationStyle = .overFullScreen
        vc.modalTransitionStyle = .crossDissolve
        vc.modalPresentationCapturesStatusBarAppearance = true
        MarcoModalPresenter.topPresenter(from: host).present(vc, animated: true)
    }

    // MARK: - Lifecycle

    public override var preferredStatusBarStyle: UIStatusBarStyle {
        .lightContent
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        overrideUserInterfaceStyle = .dark
        view.backgroundColor = .clear
        view.accessibilityIdentifier = "marco.privacy.pin_vault"
        lightImpact.prepare()
        setupBackdrop()
        setupCloseButton()
        setupVaultContent()
        updateHeaderText()
        refreshDots(animatedIndex: nil)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleDevicePostureDidChange),
            name: .marcoDevicePostureDidChange,
            object: nil
        )
        applyPostureLayout(for: nil)
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        vignetteLayer.frame = view.bounds
        CATransaction.commit()
        applyPostureLayout(for: nil)
    }

    public override func viewWillTransition(
        to size: CGSize,
        with coordinator: UIViewControllerTransitionCoordinator
    ) {
        super.viewWillTransition(to: size, with: coordinator)
        guard isViewLoaded else { return }
        coordinator.animate(alongsideTransition: { [weak self] _ in
            guard let self = self, self.isViewLoaded else { return }
            self.lastPostureLayoutKey = ""
            self.applyPostureLayout(for: size)
            self.view.layoutIfNeeded()
        }) { [weak self] _ in
            guard let self = self, self.isViewLoaded else { return }
            self.lastPostureLayoutKey = ""
            self.applyPostureLayout(for: nil)
        }
    }

    @objc private func handleDevicePostureDidChange() {
        guard isViewLoaded, view.window != nil else { return }
        lastPostureLayoutKey = ""
        applyPostureLayout(for: nil)
        view.setNeedsLayout()
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
        if allowsBiometrics && autoPromptBiometrics && !didAutoPromptBiometrics {
            didAutoPromptBiometrics = true
            triggerBiometricAuthentication()
        }
    }

    public override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || navigationController?.isBeingDismissed == true {
            finish(with: .cancelled, dismissModal: false)
        }
    }

    public func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish(with: .cancelled, dismissModal: false)
    }

    // MARK: - Hardware Keyboard Support (iPad Magic Keyboard)

    public override var canBecomeFirstResponder: Bool { true }

    public override var keyCommands: [UIKeyCommand]? {
        var commands: [UIKeyCommand] = (0...9).map { digit in
            UIKeyCommand(
                input: "\(digit)",
                modifierFlags: [],
                action: #selector(handleKeyboardDigit(_:))
            )
        }
        commands.append(UIKeyCommand(
            input: "\u{8}",
            modifierFlags: [],
            action: #selector(backspaceTapped)
        ))
        commands.append(UIKeyCommand(
            input: UIKeyCommand.inputEscape,
            modifierFlags: [],
            action: #selector(cancelTapped)
        ))
        return commands
    }

    @objc private func handleKeyboardDigit(_ command: UIKeyCommand) {
        guard let input = command.input, !input.isEmpty else { return }
        appendDigit(input)
    }

    // MARK: - Layout Construction

    private func setupBackdrop() {
        // Authentic Apple iOS Lock Screen frosted blur revealing blurred ambient content beneath
        blurBackdropView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(blurBackdropView)

        // Neutral dark vibrancy scrim + subtle vertical luminance vignette (zero purple neon aura)
        obsidianBaseView.translatesAutoresizingMaskIntoConstraints = false
        obsidianBaseView.isUserInteractionEnabled = false
        obsidianBaseView.backgroundColor = UIColor(white: 0.03, alpha: 0.36)
        view.addSubview(obsidianBaseView)

        vignetteLayer.colors = [
            UIColor.black.withAlphaComponent(0.24).cgColor,
            UIColor.black.withAlphaComponent(0.04).cgColor,
            UIColor.black.withAlphaComponent(0.28).cgColor,
        ]
        vignetteLayer.locations = [0.0, 0.48, 1.0]
        vignetteLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        vignetteLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        obsidianBaseView.layer.addSublayer(vignetteLayer)

        NSLayoutConstraint.activate([
            blurBackdropView.topAnchor.constraint(equalTo: view.topAnchor),
            blurBackdropView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            blurBackdropView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            blurBackdropView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            obsidianBaseView.topAnchor.constraint(equalTo: view.topAnchor),
            obsidianBaseView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            obsidianBaseView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            obsidianBaseView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func setupCloseButton() {
        closeGlassView.translatesAutoresizingMaskIntoConstraints = false
        closeGlassView.layer.borderWidth = 0
        closeGlassView.backgroundColor = UIColor.white.withAlphaComponent(0.12)
        closeGlassView.layer.cornerRadius = 18
        closeGlassView.clipsToBounds = true
        view.addSubview(closeGlassView)

        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.accessibilityIdentifier = "marco.privacy.close_button"
        closeButton.accessibilityLabel = "关闭"
        let xIcon = MarcoSymbols.image(
            "xmark",
            pointSize: 13.5,
            weight: .medium,
            hierarchicalColor: UIColor.white.withAlphaComponent(0.88)
        )
        closeButton.setImage(xIcon, for: .normal)
        closeButton.tintColor = UIColor.white.withAlphaComponent(0.88)
        closeButton.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        closeGlassView.contentView.addSubview(closeButton)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            closeGlassView.topAnchor.constraint(equalTo: guide.topAnchor, constant: 12),
            closeGlassView.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 18),
            closeGlassView.widthAnchor.constraint(equalToConstant: 36),
            closeGlassView.heightAnchor.constraint(equalToConstant: 36),

            closeButton.topAnchor.constraint(equalTo: closeGlassView.contentView.topAnchor),
            closeButton.leadingAnchor.constraint(equalTo: closeGlassView.contentView.leadingAnchor),
            closeButton.trailingAnchor.constraint(equalTo: closeGlassView.contentView.trailingAnchor),
            closeButton.bottomAnchor.constraint(equalTo: closeGlassView.contentView.bottomAnchor),
        ])
    }

    private func setupVaultContent() {
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.axis = .vertical
        contentStack.alignment = .center
        contentStack.spacing = 10
        view.addSubview(contentStack)

        padlockBadge.translatesAutoresizingMaskIntoConstraints = false
        let padW = padlockBadge.widthAnchor.constraint(equalToConstant: 36)
        let padH = padlockBadge.heightAnchor.constraint(equalToConstant: 36)
        padlockWidthConstraint = padW
        padlockHeightConstraint = padH
        NSLayoutConstraint.activate([padW, padH])

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        let baseTitleFont = UIFont.systemFont(ofSize: 20, weight: .regular)
        titleLabel.font = UIFontMetrics(forTextStyle: .title3).scaledFont(for: baseTitleFont, maximumPointSize: 24)
        titleLabel.textColor = UIColor.white.withAlphaComponent(0.96)
        titleLabel.textAlignment = .center

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = UIFont.systemFont(ofSize: 13.0, weight: .regular)
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.58)
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 2

        dotsStack.translatesAutoresizingMaskIntoConstraints = false
        dotsStack.axis = .horizontal
        dotsStack.spacing = 22
        dotsStack.alignment = .center
        dotsStack.distribution = .equalSpacing
        dotsStack.clipsToBounds = false

        for _ in 0..<pinLength {
            let dot = UIView()
            dot.translatesAutoresizingMaskIntoConstraints = false
            dot.layer.cornerRadius = 6.5
            dot.clipsToBounds = false
            dot.backgroundColor = .clear
            dot.layer.borderWidth = 1.35
            dot.layer.borderColor = UIColor.white.withAlphaComponent(0.86).cgColor
            NSLayoutConstraint.activate([
                dot.widthAnchor.constraint(equalToConstant: 13),
                dot.heightAnchor.constraint(equalToConstant: 13),
            ])
            dotsStack.addArrangedSubview(dot)
            dotViews.append(dot)
        }

        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.font = UIFont.systemFont(ofSize: 13.0, weight: .regular)
        errorLabel.textColor = UIColor(red: 1.0, green: 0.42, blue: 0.42, alpha: 0.96)
        errorLabel.textAlignment = .center
        errorLabel.text = " "
        errorLabel.alpha = 0

        buildKeypadGrid()

        contentStack.addArrangedSubview(padlockBadge)
        contentStack.addArrangedSubview(titleLabel)
        contentStack.addArrangedSubview(subtitleLabel)
        contentStack.addArrangedSubview(dotsStack)
        contentStack.addArrangedSubview(errorLabel)
        contentStack.addArrangedSubview(keypadRowsStack)

        contentStack.setCustomSpacing(12, after: padlockBadge)
        contentStack.setCustomSpacing(4, after: titleLabel)
        contentStack.setCustomSpacing(22, after: subtitleLabel)
        contentStack.setCustomSpacing(10, after: dotsStack)
        contentStack.setCustomSpacing(24, after: errorLabel)

        let guide = view.safeAreaLayoutGuide
        let centerXConstraint = contentStack.centerXAnchor.constraint(equalTo: view.leadingAnchor, constant: 195)
        centerXConstraint.priority = .defaultHigh
        let centerYConstraint = contentStack.centerYAnchor.constraint(equalTo: view.topAnchor, constant: 340)
        centerYConstraint.priority = .defaultHigh
        let topToClose = contentStack.topAnchor.constraint(greaterThanOrEqualTo: closeGlassView.bottomAnchor, constant: 6)
        let topToSafe = contentStack.topAnchor.constraint(greaterThanOrEqualTo: guide.topAnchor, constant: 12)
        let bottomC = contentStack.bottomAnchor.constraint(lessThanOrEqualTo: view.bottomAnchor, constant: -10)
        let leadingC = contentStack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16)
        let trailingC = contentStack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16)
        let maxW = contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 420)
        maxW.priority = UILayoutPriority(999)

        contentStackCenterXConstraint = centerXConstraint
        contentStackCenterYConstraint = centerYConstraint
        contentStackTopToCloseConstraint = topToClose
        contentStackTopToSafeConstraint = topToSafe
        contentStackBottomConstraint = bottomC
        contentStackLeadingConstraint = leadingC
        contentStackTrailingConstraint = trailingC
        contentStackMaxWidthConstraint = maxW

        NSLayoutConstraint.activate([
            centerXConstraint,
            centerYConstraint,
            topToClose,
            bottomC,
            leadingC,
            trailingC,
            maxW,
            dotsStack.heightAnchor.constraint(equalToConstant: 18),
        ])
    }

    private func buildKeypadGrid() {
        keypadRowsStack.translatesAutoresizingMaskIntoConstraints = false
        keypadRowsStack.axis = .vertical
        keypadRowsStack.spacing = currentKeypadRowSpacing
        keypadRowsStack.alignment = .center
        keypadRowsStack.distribution = .fillEqually

        let digitRows = [
            ["1", "2", "3"],
            ["4", "5", "6"],
            ["7", "8", "9"],
        ]

        func registerSizedView(_ subview: UIView) {
            let w = subview.widthAnchor.constraint(equalToConstant: currentKeypadButtonSize)
            let h = subview.heightAnchor.constraint(equalToConstant: currentKeypadButtonSize)
            keypadSizeConstraints.append(contentsOf: [w, h])
            NSLayoutConstraint.activate([w, h])
        }

        for rowDigits in digitRows {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = currentKeypadColSpacing
            row.distribution = .fillEqually
            for digit in rowDigits {
                let button = PrivacyKeypadButton(digit: digit)
                button.tag = Int(digit) ?? 0
                button.addTarget(self, action: #selector(digitButtonTapped(_:)), for: .touchUpInside)
                registerSizedView(button)
                keypadButtons.append(button)
                row.addArrangedSubview(button)
            }
            keypadRowStacks.append(row)
            keypadRowsStack.addArrangedSubview(row)
        }

        // Bottom row: [Biometric / Spacer] [0] [Cancel / Delete]
        let bottomRow = UIStackView()
        bottomRow.axis = .horizontal
        bottomRow.spacing = currentKeypadColSpacing
        bottomRow.distribution = .fillEqually

        if allowsBiometrics {
            let bioBtn = PrivacyKeypadButton(
                symbolName: availableBiometry.symbolName,
                accessibilityLabel: "使用\(availableBiometry.displayName)解锁"
            )
            bioBtn.addTarget(self, action: #selector(biometricButtonTapped), for: .touchUpInside)
            biometricButton = bioBtn
            registerSizedView(bioBtn)
            keypadButtons.append(bioBtn)
            bottomRow.addArrangedSubview(bioBtn)
        } else {
            let spacer = UIView()
            spacer.translatesAutoresizingMaskIntoConstraints = false
            registerSizedView(spacer)
            bottomRow.addArrangedSubview(spacer)
        }

        let zeroBtn = PrivacyKeypadButton(digit: "0")
        zeroBtn.tag = 0
        zeroBtn.addTarget(self, action: #selector(digitButtonTapped(_:)), for: .touchUpInside)
        registerSizedView(zeroBtn)
        keypadButtons.append(zeroBtn)
        bottomRow.addArrangedSubview(zeroBtn)

        let delBtn = PrivacyKeypadButton(actionTitle: "取消", accessibilityLabel: "取消")
        delBtn.addTarget(self, action: #selector(bottomRightActionTapped), for: .touchUpInside)
        backspaceButton = delBtn
        registerSizedView(delBtn)
        keypadButtons.append(delBtn)
        bottomRow.addArrangedSubview(delBtn)

        keypadRowStacks.append(bottomRow)
        keypadRowsStack.addArrangedSubview(bottomRow)
    }

    private func detachKeypadForTabletopIfNeeded(bottomDeckRect: CGRect, boundsHeight: CGFloat) {
        let topOffset = bottomDeckRect.minY + 10.0
        let bottomSafe = view.safeAreaInsets.bottom
        let usableBottomH = max(80.0, boundsHeight - bottomSafe - topOffset)
        let centerY = topOffset + usableBottomH * 0.5

        if !isKeypadDetachedForTabletop {
            isKeypadDetachedForTabletop = true
            contentStack.removeArrangedSubview(keypadRowsStack)
            keypadRowsStack.removeFromSuperview()
            view.addSubview(keypadRowsStack)

            let topC = keypadRowsStack.topAnchor.constraint(
                greaterThanOrEqualTo: view.topAnchor,
                constant: topOffset
            )
            let centerYC = keypadRowsStack.centerYAnchor.constraint(
                equalTo: view.topAnchor,
                constant: centerY
            )
            centerYC.priority = .defaultHigh
            let constraints = [
                keypadRowsStack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
                topC,
                centerYC,
                keypadRowsStack.bottomAnchor.constraint(
                    lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor,
                    constant: -8
                ),
                keypadRowsStack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
                keypadRowsStack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16),
            ]
            tabletopKeypadTopConstraint = topC
            tabletopKeypadCenterYConstraint = centerYC
            tabletopKeypadConstraints = constraints
            NSLayoutConstraint.activate(constraints)
        } else {
            tabletopKeypadTopConstraint?.constant = topOffset
            tabletopKeypadCenterYConstraint?.constant = centerY
        }
    }

    private func reattachKeypadIntoContentStackIfNeeded() {
        guard isKeypadDetachedForTabletop else { return }
        isKeypadDetachedForTabletop = false
        NSLayoutConstraint.deactivate(tabletopKeypadConstraints)
        tabletopKeypadConstraints.removeAll()
        tabletopKeypadTopConstraint = nil
        tabletopKeypadCenterYConstraint = nil
        keypadRowsStack.removeFromSuperview()
        contentStack.addArrangedSubview(keypadRowsStack)
    }

    private func applyPostureLayout(for overrideSize: CGSize?) {
        let boundsW = overrideSize?.width ?? view.bounds.width
        let boundsH = overrideSize?.height ?? view.bounds.height
        guard boundsW > 100, boundsH > 100 else { return }

        let snapshot = MarcoFormFactorPostureCoordinator.shared.snapshot(for: self, overrideSize: overrideSize)
        let safeTop = view.safeAreaInsets.top
        let safeBottom = view.safeAreaInsets.bottom
        let key = "\(snapshot.posture.rawValue)|\(snapshot.partialFoldMode.rawValue)|\(Int(boundsW.rounded()))x\(Int(boundsH.rounded()))|\(Int(safeTop.rounded()))|\(Int(safeBottom.rounded()))"
        guard key != lastPostureLayoutKey else { return }
        lastPostureLayoutKey = key

        if snapshot.isDuoBook, snapshot.trailingPaneRect.width > 120 {
            // Duo Book: anchor PIN vault strictly inside trailingPaneRect avoiding center hinge.
            // Close button remains safely in leadingPaneRect top-left.
            reattachKeypadIntoContentStackIfNeeded()
            let trailing = snapshot.trailingPaneRect
            let pad: CGFloat = trailing.width >= 300 ? 16.0 : 10.0
            let maxPaneW = max(160.0, trailing.width - pad * 2.0)
            let safeMidY = safeTop + max(0.0, boundsH - safeTop - safeBottom) * 0.5

            contentStackTopToCloseConstraint?.isActive = false
            contentStackTopToSafeConstraint?.isActive = true
            contentStackCenterXConstraint?.constant = trailing.midX
            contentStackLeadingConstraint?.constant = trailing.minX + pad
            contentStackTrailingConstraint?.constant = -pad
            contentStackMaxWidthConstraint?.constant = maxPaneW
            contentStackCenterYConstraint?.constant = safeMidY + 6.0
            contentStackBottomConstraint?.constant = -(safeBottom + 10.0)
            padlockWidthConstraint?.constant = 32.0
            padlockHeightConstraint?.constant = 32.0
        } else if snapshot.isDuoTabletop,
                  snapshot.topCinemaPaneRect.height > 100,
                  snapshot.bottomDeckPaneRect.height > 120
        {
            // Duo Tabletop: padlock & title prompt in topCinemaPaneRect; numeric keypad strictly in bottomDeckPaneRect.
            let topPane = snapshot.topCinemaPaneRect
            let bottomPane = snapshot.bottomDeckPaneRect
            detachKeypadForTabletopIfNeeded(bottomDeckRect: bottomPane, boundsHeight: boundsH)

            let topUsableMidY = safeTop + max(40.0, (topPane.maxY - safeTop) * 0.5)
            contentStackTopToSafeConstraint?.isActive = false
            contentStackTopToCloseConstraint?.isActive = true
            contentStackCenterXConstraint?.constant = boundsW * 0.5
            contentStackLeadingConstraint?.constant = 16.0
            contentStackTrailingConstraint?.constant = -16.0
            contentStackMaxWidthConstraint?.constant = max(240.0, boundsW - 32.0)
            contentStackCenterYConstraint?.constant = topUsableMidY
            contentStackBottomConstraint?.constant = -(boundsH - topPane.maxY + 10.0)
            let compactPad: CGFloat = topPane.height < 340 ? 28.0 : 34.0
            padlockWidthConstraint?.constant = compactPad
            padlockHeightConstraint?.constant = compactPad
        } else {
            // Standard iPhone & iPad: centered fullscreen Apple Lock Screen layout.
            reattachKeypadIntoContentStackIfNeeded()
            let safeMidY = safeTop + max(0.0, boundsH - safeTop - safeBottom) * 0.5
            let leftPad = max(16.0, view.safeAreaInsets.left + 16.0)
            let rightPad = max(16.0, view.safeAreaInsets.right + 16.0)

            contentStackTopToSafeConstraint?.isActive = false
            contentStackTopToCloseConstraint?.isActive = true
            contentStackCenterXConstraint?.constant = boundsW * 0.5
            contentStackLeadingConstraint?.constant = leftPad
            contentStackTrailingConstraint?.constant = -rightPad
            contentStackMaxWidthConstraint?.constant = max(280.0, boundsW - leftPad - rightPad)
            contentStackCenterYConstraint?.constant = safeMidY + 4.0
            contentStackBottomConstraint?.constant = -(safeBottom + 10.0)
            padlockWidthConstraint?.constant = 36.0
            padlockHeightConstraint?.constant = 36.0
        }

        adaptKeypadMetricsIfNeeded(for: snapshot, boundsSize: CGSize(width: boundsW, height: boundsH))
    }

    private func adaptKeypadMetricsIfNeeded(
        for snapshot: MarcoPostureSnapshot,
        boundsSize: CGSize
    ) {
        let safeHeight = max(
            view.safeAreaLayoutGuide.layoutFrame.height,
            boundsSize.height - view.safeAreaInsets.top - view.safeAreaInsets.bottom
        )
        guard safeHeight > 100 else { return }

        let targetButtonSize: CGFloat
        let rowSpacing: CGFloat
        let colSpacing: CGFloat

        if snapshot.isDuoTabletop, snapshot.bottomDeckPaneRect.height > 120 {
            let availH = max(140.0, snapshot.bottomDeckPaneRect.height - view.safeAreaInsets.bottom - 24.0)
            rowSpacing = availH >= 280 ? 10.0 : 6.0
            colSpacing = availH >= 280 ? 20.0 : 16.0
            targetButtonSize = min(66.0, max(36.0, floor((availH - rowSpacing * 3.0) / 4.0)))
        } else if snapshot.isDuoBook, snapshot.trailingPaneRect.width > 120 {
            let heightSize: CGFloat = safeHeight >= 630 ? 72.0 : (safeHeight >= 520 ? 62.0 : 48.0)
            let pad: CGFloat = snapshot.trailingPaneRect.width >= 300 ? 16.0 : 10.0
            let availW = max(140.0, snapshot.trailingPaneRect.width - pad * 2.0)
            colSpacing = availW >= 280 ? 20.0 : 12.0
            let maxByWidth = floor((availW - colSpacing * 2.0) / 3.0)
            targetButtonSize = max(38.0, min(heightSize, maxByWidth))
            rowSpacing = targetButtonSize >= 64 ? 14.0 : (targetButtonSize >= 56 ? 10.0 : 7.0)
        } else if safeHeight >= 630 {
            targetButtonSize = 76
            rowSpacing = 15
            colSpacing = 24
        } else if safeHeight >= 520 {
            targetButtonSize = 64
            rowSpacing = 11
            colSpacing = 20
        } else {
            targetButtonSize = 52
            rowSpacing = 8
            colSpacing = 16
        }

        let sizeChanged = abs(targetButtonSize - currentKeypadButtonSize) > 0.5
        let rowChanged = abs(rowSpacing - currentKeypadRowSpacing) > 0.5
        let colChanged = abs(colSpacing - currentKeypadColSpacing) > 0.5
        guard sizeChanged || rowChanged || colChanged else { return }

        currentKeypadButtonSize = targetButtonSize
        currentKeypadRowSpacing = rowSpacing
        currentKeypadColSpacing = colSpacing
        for c in keypadSizeConstraints {
            c.constant = targetButtonSize
        }
        keypadRowsStack.spacing = rowSpacing
        for row in keypadRowStacks {
            row.spacing = colSpacing
        }
        let isCompact = targetButtonSize < 68
        for btn in keypadButtons {
            btn.updateFontScale(compact: isCompact)
        }
        contentStack.setCustomSpacing(isCompact ? 8 : 12, after: padlockBadge)
        contentStack.setCustomSpacing(isCompact ? 14 : 22, after: subtitleLabel)
        contentStack.setCustomSpacing(isCompact ? 12 : 24, after: errorLabel)
    }

    // MARK: - State & Animations

    private func updateHeaderText() {
        switch mode {
        case .setup:
            if firstStepPin == nil {
                titleLabel.text = "设置密码"
                subtitleLabel.text = "输入 \(pinLength) 位数字以保护私密空间"
            } else {
                titleLabel.text = "请再次输入密码"
                subtitleLabel.text = "确认您刚刚设置的 \(pinLength) 位密码"
            }
        case .verify:
            titleLabel.text = "输入密码"
            subtitleLabel.text = allowsBiometrics
                ? "私密空间 · 可轻点\(availableBiometry.displayName)解锁"
                : "私密空间已锁定"
        }
    }

    private func refreshDots(animatedIndex: Int?) {
        let filledCount = enteredDigits.count
        let hasInput = filledCount > 0
        if let actionBtn = backspaceButton {
            actionBtn.isEnabled = true
            actionBtn.alpha = 1.0
            let nextTitle = hasInput ? "删除" : "取消"
            if actionBtn.title(for: .normal) != nextTitle {
                UIView.performWithoutAnimation {
                    actionBtn.setTitle(nextTitle, for: .normal)
                    actionBtn.accessibilityLabel = nextTitle
                    actionBtn.layoutIfNeeded()
                }
            }
        }

        for (index, dot) in dotViews.enumerated() {
            let isFilled = index < filledCount
            if isFilled {
                dot.backgroundColor = .white
                dot.layer.borderColor = UIColor.white.cgColor
            } else {
                dot.backgroundColor = .clear
                dot.layer.borderColor = UIColor.white.withAlphaComponent(0.86).cgColor
            }
            if let target = animatedIndex, target == index, !UIAccessibility.isReduceMotionEnabled {
                dot.transform = CGAffineTransform(scaleX: 1.18, y: 1.18)
                UIView.animate(
                    withDuration: 0.18,
                    delay: 0,
                    usingSpringWithDamping: 0.68,
                    initialSpringVelocity: 0.45,
                    options: [.allowUserInteraction],
                    animations: {
                        dot.transform = .identity
                    }
                )
            }
        }
    }

    private func showError(_ message: String) {
        MarcoHaptics.error()
        errorLabel.text = message
        UIView.animate(withDuration: 0.16) {
            self.errorLabel.alpha = 1.0
        }
        shakeDots()
    }

    private func clearError() {
        guard errorLabel.alpha > 0 else { return }
        UIView.animate(withDuration: 0.15) {
            self.errorLabel.alpha = 0.0
        }
    }

    private func shakeDots() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.timingFunction = CAMediaTimingFunction(name: .easeOut)
        shake.duration = 0.44
        shake.values = [-16, 16, -12, 12, -7, 7, -3, 3, 0]
        dotsStack.layer.add(shake, forKey: "marcoPinShake")
    }

    // MARK: - Actions

    @objc private func digitButtonTapped(_ sender: UIButton) {
        appendDigit("\(sender.tag)")
    }

    private func appendDigit(_ digit: String) {
        guard !isProcessingTransition, !finished, enteredDigits.count < pinLength else { return }
        lightImpact.impactOccurred()
        lightImpact.prepare()
        clearError()

        let nextIndex = enteredDigits.count
        enteredDigits.append(digit)
        refreshDots(animatedIndex: nextIndex)

        if enteredDigits.count == pinLength {
            isProcessingTransition = true
            let completedPin = enteredDigits
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                self?.evaluateCompletedPin(completedPin)
            }
        }
    }

    @objc private func bottomRightActionTapped() {
        if enteredDigits.isEmpty {
            cancelTapped()
        } else {
            backspaceTapped()
        }
    }

    @objc private func backspaceTapped() {
        guard !isProcessingTransition, !finished, !enteredDigits.isEmpty else { return }
        lightImpact.impactOccurred()
        enteredDigits.removeLast()
        refreshDots(animatedIndex: nil)
    }

    @objc private func biometricButtonTapped() {
        MarcoHaptics.selection()
        triggerBiometricAuthentication()
    }

    @objc private func cancelTapped() {
        finish(with: .cancelled, dismissModal: true)
    }

    private func evaluateCompletedPin(_ pin: String) {
        switch mode {
        case .setup:
            if let first = firstStepPin {
                if first == pin {
                    MarcoHaptics.success()
                    padlockBadge.pulseSuccess()
                    finish(with: .created(pin), dismissModal: true)
                } else {
                    firstStepPin = nil
                    enteredDigits = ""
                    isProcessingTransition = false
                    updateHeaderText()
                    refreshDots(animatedIndex: nil)
                    showError("两次输入的 PIN 码不一致，请重新设置")
                }
            } else {
                firstStepPin = pin
                enteredDigits = ""
                isProcessingTransition = false
                MarcoHaptics.selection()
                UIView.transition(
                    with: view,
                    duration: 0.22,
                    options: [.transitionCrossDissolve],
                    animations: {
                        self.updateHeaderText()
                        self.refreshDots(animatedIndex: nil)
                    }
                )
            }

        case .verify:
            let matched = verifyHandler?(pin) ?? false
            if matched {
                MarcoHaptics.success()
                padlockBadge.pulseSuccess()
                finish(with: .verified, dismissModal: true)
            } else {
                enteredDigits = ""
                isProcessingTransition = false
                refreshDots(animatedIndex: nil)
                showError("PIN 码错误，请重试")
            }
        }
    }

    private func triggerBiometricAuthentication() {
        guard allowsBiometrics, !finished else { return }
        BiometricPrivacyAuth.authenticate(
            reason: biometricReason,
            allowDevicePasscodeFallback: false,
            fallbackButtonTitle: "输入 PIN 码"
        ) { [weak self] outcome in
            guard let self = self, !self.finished else { return }
            switch outcome {
            case .authenticated:
                MarcoHaptics.success()
                self.padlockBadge.pulseSuccess()
                self.finish(with: .biometricUnlocked, dismissModal: true)
            case .cancelled, .fallbackToPin:
                break
            case .notAvailable(let message), .failed(let message):
                self.showError(message)
            }
        }
    }

    private func finish(with result: PrivacyPinResult, dismissModal: Bool) {
        if !Thread.isMainThread {
            DispatchQueue.main.async { [weak self] in
                self?.finish(with: result, dismissModal: dismissModal)
            }
            return
        }
        guard !finished else { return }
        finished = true
        let box = completionBox
        let target = navigationController ?? self
        let animateDismiss = (result == .cancelled)
        if dismissModal, target.presentingViewController != nil, !target.isBeingDismissed {
            target.dismiss(animated: animateDismiss) {
                box.fireOnce(result)
            }
        } else {
            box.fireOnce(result)
        }
    }
}

// MARK: - Fullscreen 120Hz Padlock Unlock -> Marco Brand Logo Ceremony Overlay

/// Fullscreen 120Hz cinematic unlock ceremony triggered when entering Privacy Space:
/// Phase 1 (0.00–0.32s): metallic padlock shackle pops upward & swings open 30° with violet-gold shockwave aura.
/// Phase 2 (0.28–0.66s): padlock morphs seamlessly into the official Marco Brand Logo with diagonal light sweep
///                       while switching underlying privacy state invisibly at ~0.36s.
/// Phase 3 (0.66–0.90s): brand logo glides toward the top-left brand header anchor (or soft forward zoom) as the
///                       obsidian backdrop dissolves to reveal Privacy Space.
public final class PrivacyUnlockCeremonyOverlayView: UIView {
    // MARK: - Testing Hooks

    public private(set) var didCompleteUnlockPhaseForTesting: Bool = false
    public private(set) var didRevealBrandLogoForTesting: Bool = false
    public private(set) var didFinishCeremonyForTesting: Bool = false

    public var hasBrandLogoImageForTesting: Bool {
        brandLogoImageView.image != nil
    }

    public static weak var lastPlayedCeremonyForTesting: PrivacyUnlockCeremonyOverlayView?

    // MARK: - Subviews & Layers

    private let obsidianBackdrop = UIView()
    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
    private let auroraView = UIView()
    private let auroraGradient = CAGradientLayer()

    private let padlockContainer = UIView()
    private let auraRingLayer = CAShapeLayer()
    private let padlockShackleLayer = CAShapeLayer()
    private let padlockBodyLayer = CAShapeLayer()
    private let padlockKeyholeLayer = CAShapeLayer()

    private let brandLogoContainer = UIView()
    private let brandLogoImageView = UIImageView()
    private let specularSweepLayer = CAGradientLayer()
    private let specularMaskLayer = CALayer()

    private var didFireMidpoint = false
    private var didFireCompletion = false

    @discardableResult
    public static func play(
        in window: UIWindow,
        targetAnchorPoint: CGPoint? = nil,
        onMidpointSwitch: @escaping () -> Void,
        completion: (() -> Void)? = nil
    ) -> PrivacyUnlockCeremonyOverlayView {
        let overlay = PrivacyUnlockCeremonyOverlayView(frame: window.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        Self.lastPlayedCeremonyForTesting = overlay
        window.addSubview(overlay)
        overlay.layoutIfNeeded()
        overlay.runCeremony(
            targetAnchorPoint: targetAnchorPoint,
            onMidpointSwitch: onMidpointSwitch,
            completion: completion
        )
        return overlay
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        overrideUserInterfaceStyle = .dark
        accessibilityIdentifier = "marco.privacy.unlock_ceremony"
        backgroundColor = .clear
        isUserInteractionEnabled = true

        obsidianBackdrop.frame = bounds
        obsidianBackdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        obsidianBackdrop.backgroundColor = UIColor(red: 0.025, green: 0.025, blue: 0.052, alpha: 0.94)
        addSubview(obsidianBackdrop)

        blurView.frame = bounds
        blurView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        addSubview(blurView)

        auroraView.translatesAutoresizingMaskIntoConstraints = false
        auroraView.alpha = 0.42
        auroraGradient.type = .radial
        auroraGradient.colors = [
            UIColor(red: 0.486, green: 0.227, blue: 0.929, alpha: 0.78).cgColor,
            UIColor(red: 0.310, green: 0.275, blue: 0.898, alpha: 0.36).cgColor,
            UIColor(red: 0.310, green: 0.275, blue: 0.898, alpha: 0.0).cgColor,
        ]
        auroraGradient.locations = [0.0, 0.5, 1.0]
        auroraGradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        auroraGradient.endPoint = CGPoint(x: 1.0, y: 1.0)
        auroraView.layer.addSublayer(auroraGradient)
        addSubview(auroraView)

        // Centered vector padlock canvas (88x88)
        padlockContainer.translatesAutoresizingMaskIntoConstraints = false
        padlockContainer.backgroundColor = .clear
        padlockContainer.clipsToBounds = false
        addSubview(padlockContainer)

        // Expanding violet-gold shockwave aura ring
        auraRingLayer.fillColor = UIColor.clear.cgColor
        auraRingLayer.strokeColor = UIColor(red: 0.769, green: 0.710, blue: 0.992, alpha: 0.95).cgColor
        auraRingLayer.lineWidth = 3.2
        auraRingLayer.shadowColor = UIColor(red: 0.992, green: 0.902, blue: 0.541, alpha: 1.0).cgColor
        auraRingLayer.shadowOpacity = 0.85
        auraRingLayer.shadowRadius = 10
        auraRingLayer.shadowOffset = .zero
        auraRingLayer.opacity = 0.0
        padlockContainer.layer.addSublayer(auraRingLayer)

        // Padlock vector shackle (pivots on right shackle leg)
        padlockShackleLayer.fillColor = UIColor.clear.cgColor
        padlockShackleLayer.strokeColor = UIColor(red: 0.910, green: 0.886, blue: 1.000, alpha: 1.0).cgColor
        padlockShackleLayer.lineWidth = 6.2
        padlockShackleLayer.lineCap = .round
        padlockShackleLayer.lineJoin = .round
        padlockShackleLayer.shadowColor = UIColor(red: 0.655, green: 0.545, blue: 0.980, alpha: 1.0).cgColor
        padlockShackleLayer.shadowOpacity = 0.65
        padlockShackleLayer.shadowRadius = 8
        padlockShackleLayer.shadowOffset = .zero
        padlockContainer.layer.addSublayer(padlockShackleLayer)

        // Padlock metallic sheen body
        padlockBodyLayer.fillColor = UIColor(red: 0.847, green: 0.824, blue: 0.976, alpha: 1.0).cgColor
        padlockBodyLayer.strokeColor = UIColor.white.withAlphaComponent(0.75).cgColor
        padlockBodyLayer.lineWidth = 1.2
        padlockBodyLayer.shadowColor = UIColor(red: 0.486, green: 0.227, blue: 0.929, alpha: 1.0).cgColor
        padlockBodyLayer.shadowOpacity = 0.6
        padlockBodyLayer.shadowRadius = 14
        padlockBodyLayer.shadowOffset = CGSize(width: 0, height: 4)
        padlockContainer.layer.addSublayer(padlockBodyLayer)

        // Keyhole accent
        padlockKeyholeLayer.fillColor = UIColor(red: 0.145, green: 0.125, blue: 0.267, alpha: 0.95).cgColor
        padlockBodyLayer.addSublayer(padlockKeyholeLayer)

        // Official Marco Brand Logo container
        brandLogoContainer.translatesAutoresizingMaskIntoConstraints = false
        brandLogoContainer.backgroundColor = .clear
        brandLogoContainer.alpha = 0
        brandLogoContainer.transform = CGAffineTransform(scaleX: 0.62, y: 0.62)
        brandLogoContainer.clipsToBounds = false
        addSubview(brandLogoContainer)

        let resolvedBrandImage = (
            UIImage(named: "BrandHorizontalDark")
                ?? UIImage(named: "BrandLogoMark")
                ?? MarcoSymbols.image("film.fill", pointSize: 42, weight: .semibold, hierarchicalColor: .white)
        )?.withRenderingMode(.alwaysOriginal)

        brandLogoImageView.translatesAutoresizingMaskIntoConstraints = false
        brandLogoImageView.image = resolvedBrandImage
        brandLogoImageView.contentMode = .scaleAspectFit
        brandLogoImageView.layer.shadowColor = UIColor(red: 0.655, green: 0.545, blue: 0.980, alpha: 1.0).cgColor
        brandLogoImageView.layer.shadowOpacity = 0.48
        brandLogoImageView.layer.shadowRadius = 18
        brandLogoImageView.layer.shadowOffset = .zero
        brandLogoContainer.addSubview(brandLogoImageView)

        specularSweepLayer.colors = [
            UIColor.clear.cgColor,
            UIColor.white.withAlphaComponent(0.55).cgColor,
            UIColor(red: 0.87, green: 0.82, blue: 1.0, alpha: 0.78).cgColor,
            UIColor.white.withAlphaComponent(0.55).cgColor,
            UIColor.clear.cgColor,
        ]
        specularSweepLayer.locations = [-0.5, -0.35, -0.25, -0.15, 0.0]
        specularSweepLayer.startPoint = CGPoint(x: 0.0, y: 0.15)
        specularSweepLayer.endPoint = CGPoint(x: 1.0, y: 0.85)
        specularSweepLayer.opacity = 0.0
        if let cgImage = resolvedBrandImage?.cgImage {
            specularMaskLayer.contents = cgImage
            specularMaskLayer.contentsGravity = .resizeAspect
            specularSweepLayer.mask = specularMaskLayer
        }
        brandLogoContainer.layer.addSublayer(specularSweepLayer)

        let preferredLogoWidth = brandLogoContainer.widthAnchor.constraint(equalToConstant: 240)
        preferredLogoWidth.priority = .defaultHigh

        NSLayoutConstraint.activate([
            auroraView.centerXAnchor.constraint(equalTo: centerXAnchor),
            auroraView.centerYAnchor.constraint(equalTo: centerYAnchor),
            auroraView.widthAnchor.constraint(equalToConstant: 420),
            auroraView.heightAnchor.constraint(equalToConstant: 420),

            padlockContainer.centerXAnchor.constraint(equalTo: centerXAnchor),
            padlockContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            padlockContainer.widthAnchor.constraint(equalToConstant: 88),
            padlockContainer.heightAnchor.constraint(equalToConstant: 88),

            brandLogoContainer.centerXAnchor.constraint(equalTo: centerXAnchor),
            brandLogoContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            preferredLogoWidth,
            brandLogoContainer.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.68),
            brandLogoContainer.widthAnchor.constraint(lessThanOrEqualToConstant: 248),
            brandLogoContainer.heightAnchor.constraint(equalToConstant: 64),

            brandLogoImageView.topAnchor.constraint(equalTo: brandLogoContainer.topAnchor),
            brandLogoImageView.leadingAnchor.constraint(equalTo: brandLogoContainer.leadingAnchor),
            brandLogoImageView.trailingAnchor.constraint(equalTo: brandLogoContainer.trailingAnchor),
            brandLogoImageView.bottomAnchor.constraint(equalTo: brandLogoContainer.bottomAnchor),
        ])
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        auroraGradient.frame = auroraView.bounds
        layoutPadlockLayers()
        specularSweepLayer.frame = brandLogoContainer.bounds
        specularMaskLayer.frame = brandLogoContainer.bounds
    }

    private func layoutPadlockLayers() {
        let size = padlockContainer.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let cx = size.width * 0.5
        let cy = size.height * 0.5

        // Shockwave ring centered on padlock
        auraRingLayer.frame = padlockContainer.bounds
        auraRingLayer.path = UIBezierPath(
            arcCenter: CGPoint(x: cx, y: cy),
            radius: 30,
            startAngle: 0,
            endAngle: .pi * 2,
            clockwise: true
        ).cgPath

        // Shackle U-arch anchored at right shackle leg pivot (x = cx + 15, y = cy - 4)
        let shackleHalfW: CGFloat = 15.0
        let pivotX = cx + shackleHalfW
        let pivotY = cy - 4.0
        padlockShackleLayer.bounds = padlockContainer.bounds
        padlockShackleLayer.anchorPoint = CGPoint(x: pivotX / size.width, y: pivotY / size.height)
        padlockShackleLayer.position = CGPoint(x: pivotX, y: pivotY)

        let shacklePath = UIBezierPath()
        shacklePath.move(to: CGPoint(x: cx - shackleHalfW, y: pivotY + 4))
        shacklePath.addLine(to: CGPoint(x: cx - shackleHalfW, y: cy - 16))
        shacklePath.addArc(
            withCenter: CGPoint(x: cx, y: cy - 16),
            radius: shackleHalfW,
            startAngle: .pi,
            endAngle: 0,
            clockwise: true
        )
        shacklePath.addLine(to: CGPoint(x: cx + shackleHalfW, y: pivotY + 4))
        padlockShackleLayer.path = shacklePath.cgPath

        // Rounded padlock body
        let bodyRect = CGRect(x: cx - 26, y: cy - 4, width: 52, height: 39)
        padlockBodyLayer.frame = padlockContainer.bounds
        padlockBodyLayer.path = UIBezierPath(roundedRect: bodyRect, cornerRadius: 11).cgPath

        // Keyhole centered inside body
        let keyholePath = UIBezierPath(
            arcCenter: CGPoint(x: cx, y: bodyRect.midY - 3),
            radius: 4.5,
            startAngle: 0,
            endAngle: .pi * 2,
            clockwise: true
        )
        keyholePath.append(
            UIBezierPath(
                roundedRect: CGRect(x: cx - 2.2, y: bodyRect.midY - 1, width: 4.4, height: 9.5),
                cornerRadius: 2.0
            )
        )
        padlockKeyholeLayer.path = keyholePath.cgPath
    }

    private func fireMidpointOnce(_ onMidpointSwitch: @escaping () -> Void) {
        guard !didFireMidpoint else { return }
        didFireMidpoint = true
        onMidpointSwitch()
    }

    private func fireCompletionOnce(_ completion: (() -> Void)?) {
        guard !didFireCompletion else { return }
        didFireCompletion = true
        didFinishCeremonyForTesting = true
        removeFromSuperview()
        completion?()
    }

    private func runCeremony(
        targetAnchorPoint: CGPoint?,
        onMidpointSwitch: @escaping () -> Void,
        completion: (() -> Void)?
    ) {
        if UIAccessibility.isReduceMotionEnabled {
            padlockContainer.isHidden = true
            brandLogoContainer.transform = .identity
            brandLogoContainer.alpha = 1.0
            didCompleteUnlockPhaseForTesting = true
            didRevealBrandLogoForTesting = true
            MarcoHaptics.success()

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                self?.fireMidpointOnce(onMidpointSwitch)
            }
            UIView.animate(
                withDuration: 0.28,
                delay: 0.08,
                options: [.curveEaseOut],
                animations: {
                    self.alpha = 0
                },
                completion: { [weak self] _ in
                    self?.fireMidpointOnce(onMidpointSwitch)
                    self?.fireCompletionOnce(completion)
                }
            )
            return
        }

        // Phase 1 — Unlock (0.00s – 0.32s): shackle pops upward (-9pt) & swings open -30° + aura shockwave
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
            guard let self = self else { return }
            MarcoHaptics.medium()

            var openTransform = CATransform3DIdentity
            openTransform = CATransform3DTranslate(openTransform, 0, -9, 0)
            openTransform = CATransform3DRotate(openTransform, -CGFloat.pi / 6.0, 0, 0, 1)

            let shackleAnim = CASpringAnimation(keyPath: "transform")
            shackleAnim.fromValue = CATransform3DIdentity
            shackleAnim.toValue = openTransform
            shackleAnim.damping = 14
            shackleAnim.stiffness = 280
            shackleAnim.mass = 0.85
            shackleAnim.duration = 0.28
            self.padlockShackleLayer.transform = openTransform
            self.padlockShackleLayer.add(shackleAnim, forKey: "shackleOpen")

            let ringScale = CABasicAnimation(keyPath: "transform.scale")
            ringScale.fromValue = 0.6
            ringScale.toValue = 2.8
            ringScale.duration = 0.34
            ringScale.timingFunction = CAMediaTimingFunction(name: .easeOut)

            let ringOpacity = CAKeyframeAnimation(keyPath: "opacity")
            ringOpacity.values = [0.0, 0.85, 0.0]
            ringOpacity.keyTimes = [0.0, 0.22, 1.0]
            ringOpacity.duration = 0.34

            let ringWidth = CABasicAnimation(keyPath: "lineWidth")
            ringWidth.fromValue = 3.6
            ringWidth.toValue = 0.5
            ringWidth.duration = 0.34

            let ringGroup = CAAnimationGroup()
            ringGroup.animations = [ringScale, ringOpacity, ringWidth]
            ringGroup.duration = 0.34
            ringGroup.isRemovedOnCompletion = false
            ringGroup.fillMode = .forwards
            self.auraRingLayer.add(ringGroup, forKey: "auraShockwave")
        }

        // Phase 2 — Morph (0.28s – 0.66s): padlock collapses & Marco Brand Logo blooms with diagonal shimmer
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.28) { [weak self] in
            guard let self = self else { return }
            self.didCompleteUnlockPhaseForTesting = true

            UIView.animate(
                withDuration: 0.18,
                delay: 0,
                options: [.curveEaseIn],
                animations: {
                    self.padlockContainer.transform = CGAffineTransform(scaleX: 0.45, y: 0.45)
                    self.padlockContainer.alpha = 0
                }
            )

            self.didRevealBrandLogoForTesting = true
            MarcoHaptics.success()

            UIView.animate(
                withDuration: 0.22,
                delay: 0.04,
                usingSpringWithDamping: 0.72,
                initialSpringVelocity: 0.6,
                options: [],
                animations: {
                    self.brandLogoContainer.alpha = 1.0
                    self.brandLogoContainer.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
                },
                completion: { _ in
                    UIView.animate(withDuration: 0.14, delay: 0, options: [.curveEaseOut]) {
                        self.brandLogoContainer.transform = .identity
                    }
                }
            )

            // Diagonal specular light-sweep across the brand logo
            self.specularSweepLayer.opacity = 0.75
            let sweep = CABasicAnimation(keyPath: "locations")
            sweep.fromValue = [-0.5, -0.35, -0.25, -0.15, 0.0]
            sweep.toValue = [1.0, 1.15, 1.25, 1.35, 1.5]
            sweep.duration = 0.36
            sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            let sweepFade = CAKeyframeAnimation(keyPath: "opacity")
            sweepFade.values = [0.0, 0.85, 0.0]
            sweepFade.keyTimes = [0.0, 0.5, 1.0]
            sweepFade.duration = 0.36
            let sweepGroup = CAAnimationGroup()
            sweepGroup.animations = [sweep, sweepFade]
            sweepGroup.duration = 0.36
            self.specularSweepLayer.opacity = 0.0
            self.specularSweepLayer.add(sweepGroup, forKey: "brandSpecularSweep")
        }

        // Invisible underlying Privacy Space switch behind the obsidian veil at ~0.36s
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.36) { [weak self] in
            self?.fireMidpointOnce(onMidpointSwitch)
        }

        // Phase 3 — Reveal (0.66s – 0.90s): logo glides to brand header anchor (or zooms gently) & veil dissolves
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.66) { [weak self] in
            guard let self = self else { return }
            self.fireMidpointOnce(onMidpointSwitch)

            let logoCenter = self.brandLogoContainer.center
            let hasValidAnchor: Bool = {
                guard let anchor = targetAnchorPoint else { return false }
                return self.bounds.insetBy(dx: -40, dy: -40).contains(anchor)
            }()

            UIView.animate(
                withDuration: 0.24,
                delay: 0,
                options: [.curveEaseInOut],
                animations: {
                    if hasValidAnchor, let anchor = targetAnchorPoint {
                        let dx = anchor.x - logoCenter.x
                        let dy = anchor.y - logoCenter.y
                        self.brandLogoContainer.transform = CGAffineTransform(translationX: dx, y: dy)
                            .scaledBy(x: 0.78, y: 0.78)
                    } else {
                        self.brandLogoContainer.transform = CGAffineTransform(scaleX: 1.12, y: 1.12)
                    }
                    self.brandLogoContainer.alpha = 0
                    self.obsidianBackdrop.alpha = 0
                    self.blurView.alpha = 0
                    self.auroraView.alpha = 0
                },
                completion: { [weak self] _ in
                    self?.fireCompletionOnce(completion)
                }
            )
        }
    }
}
