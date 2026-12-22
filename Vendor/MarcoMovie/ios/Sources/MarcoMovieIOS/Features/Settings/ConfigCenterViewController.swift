// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Unified Config Center (1:1 Port of flutter/lib/ui/netdisk_sheet.dart)

import MarcoIOSCore
import UIKit

// MARK: - Brand Visual Styling for All 11 Personal Netdisks

internal struct NetdiskBrandStyle {
    let provider: NetdiskProvider
    let colorStart: UIColor
    let colorEnd: UIColor
    let symbolName: String
    let shortTag: String
    let manualPlaceholder: String
    let supportsNativeQr: Bool
    let supportsPersonalBrowse: Bool

    static func style(for provider: NetdiskProvider) -> NetdiskBrandStyle {
        switch provider {
        case .quark:
            return NetdiskBrandStyle(
                provider: .quark,
                colorStart: UIColor(red: 0.24, green: 0.42, blue: 0.98, alpha: 1.0),
                colorEnd: UIColor(red: 0.36, green: 0.24, blue: 0.88, alpha: 1.0),
                symbolName: "bolt.circle.fill",
                shortTag: "夸父4K",
                manualPlaceholder: "粘贴夸克 Cookie（含 __pus / __puus）…",
                supportsNativeQr: true,
                supportsPersonalBrowse: true
            )
        case .uc:
            return NetdiskBrandStyle(
                provider: .uc,
                colorStart: UIColor(red: 0.98, green: 0.54, blue: 0.14, alpha: 1.0),
                colorEnd: UIColor(red: 0.88, green: 0.32, blue: 0.12, alpha: 1.0),
                symbolName: "flame.fill",
                shortTag: "优汐4K",
                manualPlaceholder: "粘贴 UC 网盘 Cookie（含 __pus / __puus）…",
                supportsNativeQr: true,
                supportsPersonalBrowse: true
            )
        case .ali:
            return NetdiskBrandStyle(
                provider: .ali,
                colorStart: UIColor(red: 0.38, green: 0.40, blue: 0.96, alpha: 1.0),
                colorEnd: UIColor(red: 0.24, green: 0.26, blue: 0.78, alpha: 1.0),
                symbolName: "icloud.fill",
                shortTag: "阿狸4K",
                manualPlaceholder: "粘贴阿里云盘 refresh_token 或 ali_token=…",
                supportsNativeQr: true,
                supportsPersonalBrowse: true
            )
        case .baidu:
            return NetdiskBrandStyle(
                provider: .baidu,
                colorStart: UIColor(red: 0.06, green: 0.54, blue: 0.96, alpha: 1.0),
                colorEnd: UIColor(red: 0.04, green: 0.34, blue: 0.82, alpha: 1.0),
                symbolName: "cloud.fill",
                shortTag: "嘟嘟4K",
                manualPlaceholder: "粘贴百度网盘 Cookie（含 BDUSS / STOKEN）…",
                supportsNativeQr: true,
                supportsPersonalBrowse: true
            )
        case .drive115:
            return NetdiskBrandStyle(
                provider: .drive115,
                colorStart: UIColor(red: 0.08, green: 0.66, blue: 0.58, alpha: 1.0),
                colorEnd: UIColor(red: 0.05, green: 0.44, blue: 0.46, alpha: 1.0),
                symbolName: "externaldrive.fill.badge.icloud",
                shortTag: "115原画",
                manualPlaceholder: "粘贴 115 Cookie（含 UID / CID / SEID）…",
                supportsNativeQr: true,
                supportsPersonalBrowse: true
            )
        case .xunlei:
            return NetdiskBrandStyle(
                provider: .xunlei,
                colorStart: UIColor(red: 0.220, green: 0.741, blue: 0.973, alpha: 1.0),
                colorEnd: UIColor(red: 0.008, green: 0.518, blue: 0.780, alpha: 1.0),
                symbolName: "bolt.fill",
                shortTag: "迅雷4K",
                manualPlaceholder: "粘贴迅雷云盘 Cookie 或 refresh_token / access_token…",
                supportsNativeQr: false,
                supportsPersonalBrowse: true
            )
        case .guangya:
            return NetdiskBrandStyle(
                provider: .guangya,
                colorStart: UIColor(red: 0.984, green: 0.749, blue: 0.141, alpha: 1.0),
                colorEnd: UIColor(red: 0.918, green: 0.345, blue: 0.047, alpha: 1.0),
                symbolName: "sparkles",
                shortTag: "光鸭4K",
                manualPlaceholder: "粘贴光鸭网盘 Cookie 或会话 Token…",
                supportsNativeQr: false,
                supportsPersonalBrowse: true
            )
        case .tianyi:
            return NetdiskBrandStyle(
                provider: .tianyi,
                colorStart: UIColor(red: 0.376, green: 0.647, blue: 0.980, alpha: 1.0),
                colorEnd: UIColor(red: 0.114, green: 0.306, blue: 0.847, alpha: 1.0),
                symbolName: "cloud.fill",
                shortTag: "天翼189",
                manualPlaceholder: "粘贴天翼云盘 Cookie（含 COOKIE_LOGIN_USER / SESSIONKEY）…",
                supportsNativeQr: false,
                supportsPersonalBrowse: true
            )
        case .yidong:
            return NetdiskBrandStyle(
                provider: .yidong,
                colorStart: UIColor(red: 0.204, green: 0.827, blue: 0.600, alpha: 1.0),
                colorEnd: UIColor(red: 0.055, green: 0.647, blue: 0.914, alpha: 1.0),
                symbolName: "antenna.radiowaves.left.and.right",
                shortTag: "移动139",
                manualPlaceholder: "粘贴移动云盘 Cookie（含 ORCHES-C-TOKEN / authorization）…",
                supportsNativeQr: false,
                supportsPersonalBrowse: true
            )
        case .pan123:
            return NetdiskBrandStyle(
                provider: .pan123,
                colorStart: UIColor(red: 0.388, green: 0.400, blue: 0.945, alpha: 1.0),
                colorEnd: UIColor(red: 0.263, green: 0.220, blue: 0.792, alpha: 1.0),
                symbolName: "tray.full.fill",
                shortTag: "123云盘",
                manualPlaceholder: "粘贴 123 云盘 Cookie 或 authorToken…",
                supportsNativeQr: false,
                supportsPersonalBrowse: true
            )
        case .pikpak:
            return NetdiskBrandStyle(
                provider: .pikpak,
                colorStart: UIColor(red: 0.486, green: 0.227, blue: 0.929, alpha: 1.0),
                colorEnd: UIColor(red: 0.145, green: 0.388, blue: 0.922, alpha: 1.0),
                symbolName: "paperplane.fill",
                shortTag: "PikPak",
                manualPlaceholder: "粘贴 PikPak refresh_token / access_token 或 Cookie…",
                supportsNativeQr: false,
                supportsPersonalBrowse: true
            )
        }
    }
}

// MARK: - Expandable Brand Netdisk Card

private final class ExpandableNetdiskCardView: UIView {
    let provider: NetdiskProvider
    private let brand: NetdiskBrandStyle

    private let mainStack = UIStackView()
    private let headerControl = UIControl()
    private let badgeView = MarcoGradientSquircleView(cornerRadius: 12, iconSize: 28)
    private let titleLabel = UILabel()
    private let lineTagLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let statusPill = UILabel()
    private let chevronView = UIImageView()

    private lazy var detailStack = UIStackView()
    private lazy var divider = UIView()
    private lazy var ucDualQrRow = UIStackView()
    private lazy var actionRowPrimary = UIStackView()
    private lazy var openAppAuthButton = UIButton(type: .system)
    private lazy var qrAuthButton = UIButton(type: .system)
    private lazy var ucTvQrAuthButton = UIButton(type: .system)
    private lazy var webAuthButton = UIButton(type: .system)

    private lazy var actionRowSecondary = UIStackView()
    private lazy var browseButton = UIButton(type: .system)
    private lazy var logoutButton = UIButton(type: .system)

    // Inline QR Container
    private lazy var qrContainer = UIView()
    private lazy var qrImageView = UIImageView()
    private lazy var qrSpinner = UIActivityIndicatorView(style: .medium)
    private lazy var qrStatusLabel = UILabel()
    private lazy var qrActionsStack = UIStackView()
    private lazy var qrOpenAppButton = UIButton(type: .system)
    private lazy var qrShareButton = UIButton(type: .system)
    private lazy var qrRefreshButton = UIButton(type: .system)
    private lazy var qrCancelButton = UIButton(type: .system)

    // Inline Manual Cookie/Token Box (lazy so collapsed cards never allocate TextKit 2 UITextView on open)
    private lazy var manualContainer = UIView()
    private lazy var manualHeaderLabel = UILabel()
    private lazy var manualTextView = UITextView()
    private lazy var manualFeedbackLabel = UILabel()
    private lazy var manualButtonsStack = UIStackView()
    private lazy var pasteButton = UIButton(type: .system)
    private lazy var verifySaveButton = UIButton(type: .system)

    var onToggleExpand: (() -> Void)?
    var onOpenAppAuth: (() -> Void)?
    var onWebAuth: (() -> Void)?
    var onStartQr: (() -> Void)?
    var onStartUcTvQr: (() -> Void)?
    var onRefreshQr: (() -> Void)?
    var onCancelQr: (() -> Void)?
    var onOpenQrApp: (() -> Void)?
    var onShareQr: ((UIView) -> Void)?
    var onBrowse: (() -> Void)?
    var onQuickSync: (() -> Void)?
    var onLogout: (() -> Void)?
    var onSaveManual: ((String) -> Void)?

    private var isExpandedState = false
    private var isDetailBodyBuilt = false
    private var lastAppliedCredential: String = ""
    var isDetailBodyBuiltForTesting: Bool { isDetailBodyBuilt }

    init(provider: NetdiskProvider) {
        self.provider = provider
        self.brand = NetdiskBrandStyle.style(for: provider)
        super.init(frame: .zero)
        badgeView.configure(brand: MarcoResourceBrandIcon.from(provider: provider), iconSize: 28, cornerRadius: 12)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setup() {
        backgroundColor = MarcoColors.cardSurface
        applyContinuousCorners(MarcoRadii.card)
        applyHairlineBorder()

        mainStack.translatesAutoresizingMaskIntoConstraints = false
        mainStack.axis = .vertical
        mainStack.spacing = 0
        addSubview(mainStack)

        NSLayoutConstraint.activate([
            mainStack.topAnchor.constraint(equalTo: topAnchor),
            mainStack.leadingAnchor.constraint(equalTo: leadingAnchor),
            mainStack.trailingAnchor.constraint(equalTo: trailingAnchor),
            mainStack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])

        setupHeader()
    }

    private func setupHeader() {
        headerControl.translatesAutoresizingMaskIntoConstraints = false
        headerControl.addTarget(self, action: #selector(handleHeaderTap), for: .touchUpInside)
        mainStack.addArrangedSubview(headerControl)

        badgeView.translatesAutoresizingMaskIntoConstraints = false
        badgeView.isUserInteractionEnabled = false
        headerControl.addSubview(badgeView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = provider.displayName
        titleLabel.font = MarcoTypography.bodySemibold
        titleLabel.textColor = MarcoColors.primaryText
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)

        lineTagLabel.translatesAutoresizingMaskIntoConstraints = false
        lineTagLabel.text = "  \(brand.shortTag)  "
        lineTagLabel.font = MarcoTypography.badge
        lineTagLabel.textColor = brand.colorStart
        lineTagLabel.backgroundColor = brand.colorStart.withAlphaComponent(0.14)
        lineTagLabel.applyContinuousCorners(6)
        lineTagLabel.lineBreakMode = .byTruncatingTail
        lineTagLabel.setContentHuggingPriority(.required, for: .horizontal)
        lineTagLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false
        subtitleLabel.font = MarcoTypography.caption
        subtitleLabel.textColor = MarcoColors.secondaryText
        subtitleLabel.numberOfLines = (provider == .uc) ? 2 : 1
        subtitleLabel.lineBreakMode = .byTruncatingTail

        statusPill.translatesAutoresizingMaskIntoConstraints = false
        statusPill.font = MarcoTypography.badge
        statusPill.textAlignment = .center
        statusPill.applyContinuousCorners(9)
        statusPill.setContentHuggingPriority(.required, for: .horizontal)
        statusPill.setContentCompressionResistancePriority(.required, for: .horizontal)

        chevronView.translatesAutoresizingMaskIntoConstraints = false
        chevronView.image = MarcoSymbols.image(
            "chevron.down",
            pointSize: 13,
            weight: .semibold,
            hierarchicalColor: MarcoColors.tertiaryText
        )
        chevronView.contentMode = .scaleAspectFit

        headerControl.addSubview(titleLabel)
        headerControl.addSubview(lineTagLabel)
        headerControl.addSubview(subtitleLabel)
        headerControl.addSubview(statusPill)
        headerControl.addSubview(chevronView)

        NSLayoutConstraint.activate([
            headerControl.heightAnchor.constraint(greaterThanOrEqualToConstant: 70),

            badgeView.leadingAnchor.constraint(equalTo: headerControl.leadingAnchor, constant: 14),
            badgeView.centerYAnchor.constraint(equalTo: headerControl.centerYAnchor),
            badgeView.widthAnchor.constraint(equalToConstant: 42),
            badgeView.heightAnchor.constraint(equalToConstant: 42),

            titleLabel.topAnchor.constraint(equalTo: headerControl.topAnchor, constant: 14),
            titleLabel.leadingAnchor.constraint(equalTo: badgeView.trailingAnchor, constant: 12),

            lineTagLabel.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            lineTagLabel.leadingAnchor.constraint(equalTo: titleLabel.trailingAnchor, constant: 6),
            lineTagLabel.trailingAnchor.constraint(lessThanOrEqualTo: statusPill.leadingAnchor, constant: -6),
            lineTagLabel.heightAnchor.constraint(equalToConstant: 18),

            subtitleLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 4),
            subtitleLabel.leadingAnchor.constraint(equalTo: titleLabel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(lessThanOrEqualTo: chevronView.leadingAnchor, constant: -10),
            subtitleLabel.bottomAnchor.constraint(equalTo: headerControl.bottomAnchor, constant: -14),

            chevronView.trailingAnchor.constraint(equalTo: headerControl.trailingAnchor, constant: -14),
            chevronView.centerYAnchor.constraint(equalTo: headerControl.centerYAnchor),
            chevronView.widthAnchor.constraint(equalToConstant: 14),
            chevronView.heightAnchor.constraint(equalToConstant: 14),

            statusPill.trailingAnchor.constraint(equalTo: chevronView.leadingAnchor, constant: -8),
            statusPill.centerYAnchor.constraint(equalTo: titleLabel.centerYAnchor),
            statusPill.heightAnchor.constraint(equalToConstant: 20),
        ])
    }

    private func ensureDetailBodyBuiltIfNeeded() {
        guard !isDetailBodyBuilt else { return }
        isDetailBodyBuilt = true
        setupDetailBody()
    }

    private func setupDetailBody() {
        detailStack.axis = .vertical
        detailStack.spacing = 12
        detailStack.isLayoutMarginsRelativeArrangement = true
        detailStack.layoutMargins = UIEdgeInsets(top: 0, left: 14, bottom: 14, right: 14)
        detailStack.isHidden = !isExpandedState
        mainStack.addArrangedSubview(detailStack)

        divider.backgroundColor = MarcoColors.separator
        divider.translatesAutoresizingMaskIntoConstraints = false
        let dividerH = divider.heightAnchor.constraint(equalToConstant: 1.0 / max(UIScreen.main.scale, 1.0))
        dividerH.priority = UILayoutPriority(999)
        dividerH.isActive = true
        detailStack.addArrangedSubview(divider)

        // Row 1: Open Native App Auth (when supported) + QR Login (when supported) + Web Auth
        let supportsNativeApp = NetdiskService.supportsNativeAppLaunch(driveKey: provider.rawValue)

        styleActionPill(
            openAppAuthButton,
            title: "打开 App 授权",
            symbol: "arrow.up.forward.app",
            fillColor: provider == .uc ? MarcoColors.subtleFill : brand.colorStart,
            foreground: provider == .uc ? MarcoColors.primaryText : .white
        )
        openAppAuthButton.accessibilityIdentifier = "marco.config_center.open_app.\(provider.rawValue)"
        openAppAuthButton.titleLabel?.minimumScaleFactor = 0.72
        openAppAuthButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 4, bottom: 6, right: 4)
        openAppAuthButton.addTarget(self, action: #selector(handleOpenAppAuth), for: .touchUpInside)
        openAppAuthButton.isHidden = !supportsNativeApp

        styleActionPill(
            qrAuthButton,
            title: provider == .uc ? "扫码① Cookie" : "扫码登录",
            symbol: "qrcode",
            fillColor: provider == .uc ? brand.colorStart : MarcoColors.subtleFill,
            foreground: provider == .uc ? .white : MarcoColors.primaryText
        )
        qrAuthButton.accessibilityIdentifier = provider == .uc
            ? "marco.config.uc.qr_cookie"
            : "marco.config_center.qr_auth.\(provider.rawValue)"
        qrAuthButton.titleLabel?.minimumScaleFactor = 0.75
        qrAuthButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 4, bottom: 6, right: 4)
        qrAuthButton.addTarget(self, action: #selector(handleStartQr), for: .touchUpInside)
        qrAuthButton.isHidden = !brand.supportsNativeQr

        styleActionPill(
            ucTvQrAuthButton,
            title: "扫码② TV原画",
            symbol: "tv",
            fillColor: MarcoColors.accentTint,
            foreground: .white
        )
        ucTvQrAuthButton.accessibilityIdentifier = "marco.config.uc.qr_tv_token"
        ucTvQrAuthButton.titleLabel?.minimumScaleFactor = 0.75
        ucTvQrAuthButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
        ucTvQrAuthButton.addTarget(self, action: #selector(handleStartUcTvQr), for: .touchUpInside)
        ucTvQrAuthButton.isHidden = (provider != .uc)

        styleActionPill(
            webAuthButton,
            title: "网页登录",
            symbol: "safari.fill",
            fillColor: (supportsNativeApp || provider == .uc) ? MarcoColors.subtleFill : brand.colorStart,
            foreground: (supportsNativeApp || provider == .uc) ? MarcoColors.primaryText : .white
        )
        webAuthButton.accessibilityIdentifier = "marco.config_center.web_auth.\(provider.rawValue)"
        webAuthButton.titleLabel?.minimumScaleFactor = 0.75
        webAuthButton.contentEdgeInsets = UIEdgeInsets(top: 6, left: 4, bottom: 6, right: 4)
        webAuthButton.addTarget(self, action: #selector(handleWebAuth), for: .touchUpInside)

        actionRowPrimary.axis = .horizontal
        actionRowPrimary.spacing = 8
        actionRowPrimary.distribution = .fillEqually
        if provider == .uc {
            ucDualQrRow.axis = .horizontal
            ucDualQrRow.spacing = 8
            ucDualQrRow.distribution = .fillEqually
            ucDualQrRow.addArrangedSubview(qrAuthButton)
            ucDualQrRow.addArrangedSubview(ucTvQrAuthButton)
            detailStack.addArrangedSubview(ucDualQrRow)

            if supportsNativeApp {
                actionRowPrimary.addArrangedSubview(openAppAuthButton)
            }
            actionRowPrimary.addArrangedSubview(webAuthButton)
        } else if supportsNativeApp && brand.supportsNativeQr {
            actionRowPrimary.addArrangedSubview(openAppAuthButton)
            actionRowPrimary.addArrangedSubview(qrAuthButton)
            actionRowPrimary.addArrangedSubview(webAuthButton)
        } else if supportsNativeApp {
            actionRowPrimary.addArrangedSubview(openAppAuthButton)
            actionRowPrimary.addArrangedSubview(webAuthButton)
        } else if brand.supportsNativeQr {
            actionRowPrimary.addArrangedSubview(qrAuthButton)
            actionRowPrimary.addArrangedSubview(webAuthButton)
        } else {
            actionRowPrimary.addArrangedSubview(webAuthButton)
        }
        detailStack.addArrangedSubview(actionRowPrimary)

        // Row 2: Browse (or Sync to Subscriptions for extended drives) + Logout (visible when logged in)
        styleActionPill(
            browseButton,
            title: brand.supportsPersonalBrowse ? "浏览网盘文件" : "同步至订阅源",
            symbol: brand.supportsPersonalBrowse ? "folder.fill" : "arrow.triangle.2.circlepath",
            fillColor: MarcoColors.accentTint.withAlphaComponent(0.14),
            foreground: MarcoColors.accentTint
        )
        browseButton.addTarget(self, action: #selector(handleBrowse), for: .touchUpInside)

        styleActionPill(
            logoutButton,
            title: "退出登录",
            symbol: "arrow.right.square",
            fillColor: MarcoColors.destructive.withAlphaComponent(0.12),
            foreground: MarcoColors.destructive
        )
        logoutButton.addTarget(self, action: #selector(handleLogout), for: .touchUpInside)

        actionRowSecondary.axis = .horizontal
        actionRowSecondary.distribution = .fillEqually
        actionRowSecondary.spacing = 10
        actionRowSecondary.addArrangedSubview(browseButton)
        actionRowSecondary.addArrangedSubview(logoutButton)
        detailStack.addArrangedSubview(actionRowSecondary)

        // Inline QR Panel
        qrContainer.backgroundColor = MarcoColors.elevatedSurface
        qrContainer.applyContinuousCorners(14)
        qrContainer.applyHairlineBorder()
        qrContainer.isHidden = true

        let qrVStack = UIStackView()
        qrVStack.translatesAutoresizingMaskIntoConstraints = false
        qrVStack.axis = .vertical
        qrVStack.alignment = .center
        qrVStack.spacing = 10
        qrContainer.addSubview(qrVStack)

        let qrImageWrap = UIView()
        qrImageWrap.translatesAutoresizingMaskIntoConstraints = false
        qrImageWrap.backgroundColor = .white
        qrImageWrap.applyContinuousCorners(12)
        let qrWrapW = qrImageWrap.widthAnchor.constraint(equalToConstant: 172)
        let qrWrapH = qrImageWrap.heightAnchor.constraint(equalToConstant: 172)
        qrWrapW.priority = UILayoutPriority(999)
        qrWrapH.priority = UILayoutPriority(999)
        qrWrapW.isActive = true
        qrWrapH.isActive = true

        qrImageView.translatesAutoresizingMaskIntoConstraints = false
        qrImageView.contentMode = .scaleAspectFit
        qrImageWrap.addSubview(qrImageView)

        qrSpinner.translatesAutoresizingMaskIntoConstraints = false
        qrSpinner.color = .darkGray
        qrImageWrap.addSubview(qrSpinner)

        NSLayoutConstraint.activate([
            qrImageView.topAnchor.constraint(equalTo: qrImageWrap.topAnchor, constant: 8),
            qrImageView.leadingAnchor.constraint(equalTo: qrImageWrap.leadingAnchor, constant: 8),
            qrImageView.trailingAnchor.constraint(equalTo: qrImageWrap.trailingAnchor, constant: -8),
            qrImageView.bottomAnchor.constraint(equalTo: qrImageWrap.bottomAnchor, constant: -8),
            qrSpinner.centerXAnchor.constraint(equalTo: qrImageWrap.centerXAnchor),
            qrSpinner.centerYAnchor.constraint(equalTo: qrImageWrap.centerYAnchor),
        ])

        qrStatusLabel.font = MarcoTypography.caption
        qrStatusLabel.textColor = MarcoColors.secondaryText
        qrStatusLabel.textAlignment = .center
        qrStatusLabel.numberOfLines = 0

        styleCompactPill(qrOpenAppButton, title: "打开 App", symbol: "arrow.up.forward.app")
        qrOpenAppButton.addTarget(self, action: #selector(handleOpenQrApp), for: .touchUpInside)

        styleCompactPill(qrShareButton, title: "分享/保存", symbol: "square.and.arrow.up")
        qrShareButton.addTarget(self, action: #selector(handleShareQr), for: .touchUpInside)

        styleCompactPill(qrRefreshButton, title: "刷新码", symbol: "arrow.clockwise")
        qrRefreshButton.addTarget(self, action: #selector(handleRefreshQr), for: .touchUpInside)

        styleCompactPill(qrCancelButton, title: "关闭", symbol: "xmark")
        qrCancelButton.addTarget(self, action: #selector(handleCancelQr), for: .touchUpInside)

        let qrRowTop = UIStackView(arrangedSubviews: [qrOpenAppButton, qrShareButton])
        qrRowTop.axis = .horizontal
        qrRowTop.spacing = 8
        qrRowTop.distribution = .fillEqually

        let qrRowBottom = UIStackView(arrangedSubviews: [qrRefreshButton, qrCancelButton])
        qrRowBottom.axis = .horizontal
        qrRowBottom.spacing = 8
        qrRowBottom.distribution = .fillEqually

        qrActionsStack.axis = .vertical
        qrActionsStack.spacing = 8
        qrActionsStack.alignment = .fill
        qrActionsStack.addArrangedSubview(qrRowTop)
        qrActionsStack.addArrangedSubview(qrRowBottom)

        qrVStack.addArrangedSubview(qrImageWrap)
        qrVStack.addArrangedSubview(qrStatusLabel)
        qrVStack.addArrangedSubview(qrActionsStack)

        let qrBottom = qrVStack.bottomAnchor.constraint(equalTo: qrContainer.bottomAnchor, constant: -14)
        qrBottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            qrVStack.topAnchor.constraint(equalTo: qrContainer.topAnchor, constant: 14),
            qrVStack.leadingAnchor.constraint(equalTo: qrContainer.leadingAnchor, constant: 12),
            qrVStack.trailingAnchor.constraint(equalTo: qrContainer.trailingAnchor, constant: -12),
            qrBottom,
            qrActionsStack.widthAnchor.constraint(equalTo: qrVStack.widthAnchor),
        ])
        detailStack.addArrangedSubview(qrContainer)

        // Inline Manual Cookie/Token Panel
        manualContainer.backgroundColor = MarcoColors.elevatedSurface
        manualContainer.applyContinuousCorners(12)
        manualContainer.applyHairlineBorder()

        let manualVStack = UIStackView()
        manualVStack.translatesAutoresizingMaskIntoConstraints = false
        manualVStack.axis = .vertical
        manualVStack.spacing = 8
        manualContainer.addSubview(manualVStack)

        manualHeaderLabel.text = "手动粘贴 Cookie / Token（存入 Apple Keychain）"
        manualHeaderLabel.font = MarcoTypography.caption
        manualHeaderLabel.textColor = MarcoColors.secondaryText

        manualTextView.translatesAutoresizingMaskIntoConstraints = false
        manualTextView.font = UIFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        manualTextView.textColor = MarcoColors.primaryText
        manualTextView.backgroundColor = MarcoColors.cardSurface
        manualTextView.autocorrectionType = .no
        manualTextView.autocapitalizationType = .none
        manualTextView.spellCheckingType = .no
        manualTextView.applyContinuousCorners(9)
        manualTextView.applyHairlineBorder()
        manualTextView.textContainerInset = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
        let textHeight = manualTextView.heightAnchor.constraint(equalToConstant: 66)
        textHeight.priority = UILayoutPriority(999)
        textHeight.isActive = true

        manualFeedbackLabel.font = MarcoTypography.caption
        manualFeedbackLabel.numberOfLines = 0
        manualFeedbackLabel.isHidden = true

        styleCompactPill(pasteButton, title: "粘贴剪贴板", symbol: "doc.on.clipboard")
        pasteButton.addTarget(self, action: #selector(handlePaste), for: .touchUpInside)

        styleActionPill(
            verifySaveButton,
            title: provider == .quark ? "验证并保存" : "立即验证保存",
            symbol: "checkmark.shield.fill",
            fillColor: MarcoColors.primaryActionFill,
            foreground: MarcoColors.primaryActionForeground,
            height: 34
        )
        verifySaveButton.addTarget(self, action: #selector(handleSaveManual), for: .touchUpInside)

        manualButtonsStack.axis = .horizontal
        manualButtonsStack.spacing = 8
        manualButtonsStack.distribution = .fillEqually
        manualButtonsStack.addArrangedSubview(pasteButton)
        manualButtonsStack.addArrangedSubview(verifySaveButton)

        manualVStack.addArrangedSubview(manualHeaderLabel)
        manualVStack.addArrangedSubview(manualTextView)
        manualVStack.addArrangedSubview(manualFeedbackLabel)
        manualVStack.addArrangedSubview(manualButtonsStack)

        let manualBottom = manualVStack.bottomAnchor.constraint(equalTo: manualContainer.bottomAnchor, constant: -10)
        manualBottom.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            manualVStack.topAnchor.constraint(equalTo: manualContainer.topAnchor, constant: 10),
            manualVStack.leadingAnchor.constraint(equalTo: manualContainer.leadingAnchor, constant: 10),
            manualVStack.trailingAnchor.constraint(equalTo: manualContainer.trailingAnchor, constant: -10),
            manualBottom,
        ])
        detailStack.addArrangedSubview(manualContainer)
    }

    private func styleActionPill(
        _ button: UIButton,
        title: String,
        symbol: String,
        fillColor: UIColor,
        foreground: UIColor,
        height: CGFloat = 38
    ) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle(" \(title)", for: .normal)
        button.setTitleColor(foreground, for: .normal)
        button.tintColor = foreground
        button.titleLabel?.font = MarcoTypography.caption
        button.titleLabel?.lineBreakMode = .byTruncatingTail
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.85
        button.setImage(MarcoSymbols.image(symbol, pointSize: 13, weight: .semibold, hierarchicalColor: foreground), for: .normal)
        button.backgroundColor = fillColor
        button.applyContinuousCorners(10)
        button.contentEdgeInsets = UIEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        let h = button.heightAnchor.constraint(equalToConstant: height)
        h.priority = UILayoutPriority(999)
        h.isActive = true
    }

    private func styleCompactPill(_ button: UIButton, title: String, symbol: String) {
        button.translatesAutoresizingMaskIntoConstraints = false
        button.setTitle(" \(title)", for: .normal)
        button.setTitleColor(MarcoColors.primaryText, for: .normal)
        button.tintColor = MarcoColors.accentTint
        button.titleLabel?.font = MarcoTypography.badge
        button.titleLabel?.lineBreakMode = .byTruncatingTail
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.85
        button.setImage(MarcoSymbols.image(symbol, pointSize: 12, weight: .medium, hierarchicalColor: MarcoColors.accentTint), for: .normal)
        button.backgroundColor = MarcoColors.subtleFill
        button.applyContinuousCorners(9)
        button.contentEdgeInsets = UIEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
        let h = button.heightAnchor.constraint(equalToConstant: 32)
        h.priority = UILayoutPriority(999)
        h.isActive = true
    }

    func update(
        isLoggedIn: Bool,
        isUsable: Bool,
        accountSummary: String,
        expanded: Bool,
        existingCredential: String,
        validationNote: (text: String, isError: Bool)?
    ) {
        isExpandedState = expanded
        chevronView.transform = expanded ? CGAffineTransform(rotationAngle: .pi) : .identity

        let ucDual: NetdiskService.UcDualCredential?
        if provider == .uc {
            let dual = NetdiskService.parseUcDualCredential(existingCredential)
            ucDual = dual
            if dual.isDualReady {
                statusPill.text = "  双凭据原画  "
                statusPill.textColor = MarcoColors.success
                statusPill.backgroundColor = MarcoColors.success.withAlphaComponent(0.15)
                subtitleLabel.text = "PC Cookie ✓ · TV 原画 Token ✓（免会员满速原画已就绪）"
            } else if dual.hasPcCookie && !dual.hasTvToken {
                statusPill.text = "  已授权  "
                statusPill.textColor = MarcoColors.success
                statusPill.backgroundColor = MarcoColors.success.withAlphaComponent(0.15)
                subtitleLabel.text = "PC Cookie ✓ · 未扫②（补扫 TV Token 解锁免会员满速原画）"
            } else if !dual.hasPcCookie && dual.hasTvToken {
                statusPill.text = "  仅 TV 令牌  "
                statusPill.textColor = MarcoColors.ratingGold
                statusPill.backgroundColor = MarcoColors.ratingGold.withAlphaComponent(0.16)
                subtitleLabel.text = "TV Token ✓ · 未扫①（补扫网页 Cookie 支持分享转存）"
            } else {
                statusPill.text = "  未登录  "
                statusPill.textColor = MarcoColors.tertiaryText
                statusPill.backgroundColor = MarcoColors.subtleFill
                subtitleLabel.text = "支持扫码①（网页 Cookie）+ 扫码②（TV 原画 Token）免会员满速"
            }
        } else {
            ucDual = nil
            if isLoggedIn && isUsable {
                statusPill.text = "  已授权  "
                statusPill.textColor = MarcoColors.success
                statusPill.backgroundColor = MarcoColors.success.withAlphaComponent(0.15)
            } else if isLoggedIn {
                statusPill.text = "  待校验  "
                statusPill.textColor = MarcoColors.ratingGold
                statusPill.backgroundColor = MarcoColors.ratingGold.withAlphaComponent(0.16)
            } else {
                statusPill.text = "  未登录  "
                statusPill.textColor = MarcoColors.tertiaryText
                statusPill.backgroundColor = MarcoColors.subtleFill
            }
            subtitleLabel.text = accountSummary
        }

        if !expanded {
            if isDetailBodyBuilt {
                detailStack.isHidden = true
            }
            return
        }

        ensureDetailBodyBuiltIfNeeded()
        detailStack.isHidden = false

        if let dual = ucDual {
            actionRowSecondary.isHidden = !(isLoggedIn || dual.hasPcCookie || dual.hasTvToken)
        } else {
            actionRowSecondary.isHidden = !isLoggedIn
        }

        if !manualTextView.isFirstResponder {
            if let dual = ucDual {
                let targetText = dual.hasPcCookie ? dual.pcCookie : ""
                if !targetText.isEmpty {
                    if manualTextView.text != targetText {
                        manualTextView.text = targetText
                    }
                    manualTextView.textColor = MarcoColors.primaryText
                } else if !lastAppliedCredential.isEmpty && !manualTextView.text.isEmpty {
                    manualTextView.text = ""
                }
                lastAppliedCredential = targetText
            } else if !existingCredential.isEmpty {
                let extracted = NetdiskSessionValidator.extractCookieHeader(
                    driveKey: provider.rawValue,
                    credential: existingCredential
                )
                if manualTextView.text != extracted {
                    manualTextView.text = extracted
                }
                manualTextView.textColor = MarcoColors.primaryText
                lastAppliedCredential = existingCredential
            } else {
                if !lastAppliedCredential.isEmpty && !manualTextView.text.isEmpty {
                    manualTextView.text = ""
                }
                lastAppliedCredential = ""
            }
        }
        manualHeaderLabel.text = brand.manualPlaceholder

        if let note = validationNote, !note.text.isEmpty {
            manualFeedbackLabel.isHidden = false
            manualFeedbackLabel.text = note.text
            manualFeedbackLabel.textColor = note.isError ? MarcoColors.destructive : MarcoColors.success
        } else {
            manualFeedbackLabel.isHidden = true
        }
    }

    func updateQrState(active: Bool, loading: Bool, qrImage: UIImage?, statusText: String, canOpenApp: Bool) {
        if !active && !isDetailBodyBuilt {
            return
        }
        if active {
            ensureDetailBodyBuiltIfNeeded()
        }
        qrContainer.isHidden = !active
        if loading {
            qrSpinner.startAnimating()
        } else {
            qrSpinner.stopAnimating()
        }
        qrImageView.image = qrImage
        qrStatusLabel.text = statusText
        qrOpenAppButton.isHidden = !canOpenApp
        qrShareButton.isEnabled = qrImage != nil
    }

    func setSavingManual(_ saving: Bool) {
        guard isDetailBodyBuilt else { return }
        verifySaveButton.isEnabled = !saving
        let title = saving ? " 正在验证…" : (provider == .quark ? " 验证并保存" : " 立即验证保存")
        verifySaveButton.setTitle(title, for: .normal)
    }

    @objc private func handleHeaderTap() {
        MarcoHaptics.selection()
        onToggleExpand?()
    }

    @objc private func handleOpenAppAuth() {
        MarcoHaptics.selection()
        onOpenAppAuth?()
    }

    @objc private func handleWebAuth() {
        MarcoHaptics.selection()
        onWebAuth?()
    }

    @objc private func handleStartQr() {
        MarcoHaptics.selection()
        onStartQr?()
    }

    @objc private func handleStartUcTvQr() {
        MarcoHaptics.selection()
        onStartUcTvQr?()
    }

    @objc private func handleRefreshQr() {
        MarcoHaptics.selection()
        if let onRefreshQr = onRefreshQr {
            onRefreshQr()
        } else {
            onStartQr?()
        }
    }

    @objc private func handleCancelQr() {
        MarcoHaptics.light()
        onCancelQr?()
    }

    @objc private func handleOpenQrApp() {
        MarcoHaptics.selection()
        onOpenQrApp?()
    }

    @objc private func handleShareQr() {
        MarcoHaptics.selection()
        onShareQr?(qrShareButton)
    }

    @objc private func handleBrowse() {
        MarcoHaptics.selection()
        if brand.supportsPersonalBrowse {
            onBrowse?()
        } else {
            onQuickSync?()
        }
    }

    @objc private func handleLogout() {
        MarcoHaptics.warning()
        onLogout?()
    }

    @objc private func handlePaste() {
        MarcoHaptics.light()
        if let str = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty {
            manualTextView.text = str
            manualTextView.textColor = MarcoColors.primaryText
        }
    }

    @objc private func handleSaveManual() {
        MarcoHaptics.selection()
        manualTextView.resignFirstResponder()
        onSaveManual?(manualTextView.text ?? "")
    }
}

// MARK: - Unified Config Center View Controller (All 11 Mainstream Drives & Chain C One-Tap Sync)

public final class ConfigCenterViewController: UIViewController {
    private static var displayProviders: [NetdiskProvider] {
        NetdiskProvider.defaultOrder
    }

    private let store: AppStateStore
    private let initialDriveFilter: NetdiskProvider?
    private let focusSourceConfigCenters: Bool

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private var contentLeadingConstraint: NSLayoutConstraint?
    private var contentTrailingConstraint: NSLayoutConstraint?

    /// Exposed for layout verification tests to assert full-width non-shrunk card stacking.
    public var mainContentStackForTesting: UIStackView { contentStack }

    /// Exposed for performance regression tests verifying collapsed cards do not eagerly construct UITextView detail bodies on load.
    public var builtDetailCardCountForTesting: Int {
        driveCards.values.filter(\.isDetailBodyBuiltForTesting).count
    }

    // Privacy Space One-Click Outer Settings Import Banner (shown only when unlocked)
    private let privacyImportBanner = UIView()
    private let privacyImportButton = UIButton(type: .system)

    // Top Summary Card (high-contrast opaque cardSurface so Light & Dark readability always exceeds WCAG AA/AAA)
    private let summaryCard = UIView()
    private let summaryTitleLabel = UILabel()
    private let summaryStatsLabel = UILabel()
    private let priorityStripView = UIView()
    private let prioritySummaryLabel = UILabel()
    private let syncAllButton = UIButton(type: .system)
    private let syncReceiptBanner = UIView()
    private let syncReceiptLabel = UILabel()
    private let priorityButton = UIButton(type: .system)
    private let lanTransferButton = UIButton(type: .system)
    private let validateAllButton = UIButton(type: .system)

    // Dedicated Per-Source Config Center Hub Section (auto-detected subscription config centers)
    private let sourceCentersContainer = UIView()
    private let sourceCentersTitleLabel = UILabel()
    private let sourceCentersSubtitleLabel = UILabel()
    private let sourceCentersListStack = UIStackView()
    private var sourceCenterStatuses: [SourceConfigCenterStatus] = []
    private var sourceCentersLoadTask: Task<Void, Never>?
    private var sourceCentersLoadGeneration: UInt64 = 0
    private var needsFullRefreshWhenVisible = false

    // Horizontal Scrollable Filter Pill Strip ("全部" + 11 Drives)
    private let filterScrollView = UIScrollView()
    private let filterPillStack = UIStackView()
    private var selectedFilterProvider: NetdiskProvider?
    private var filterAllPillButton: UIButton?
    private var filterProviderPillButtons: [NetdiskProvider: UIButton] = [:]

    private struct DriveCredentialSnapshot {
        let credential: String
        let isLoggedIn: Bool
        let isUsable: Bool
    }

    private var driveCards: [NetdiskProvider: ExpandableNetdiskCardView] = [:]
    private var lastDriveSnapshots: [NetdiskProvider: DriveCredentialSnapshot] = [:]
    private var expandedProviders: Set<NetdiskProvider> = []
    private var feedbackByProvider: [NetdiskProvider: (text: String, isError: Bool)] = [:]
    private enum UcQrMode {
        case pcCookie
        case tvToken
    }

    private var activeQrProvider: NetdiskProvider?
    private var activeUcQrMode: UcQrMode = .pcCookie
    private var activeQrSession: NetdiskQrSession?
    private var activeQrImage: UIImage?
    private var qrPollTask: Task<Void, Never>?
    private var immediateQrPollTask: Task<Void, Never>?
    private var isImmediateQrPollInFlight = false
    private var didScrollToInitialDrive = false
    private var didScrollToSourceCenters = false

    private let autoOpenBrowserOnLogin: Bool
    private var didAutoOpenBrowserAfterLogin = false

    public init(
        store: AppStateStore = .shared,
        initialDriveFilter: NetdiskProvider? = nil,
        autoOpenBrowserOnLogin: Bool = false,
        focusSourceConfigCenters: Bool = false
    ) {
        self.store = store
        self.initialDriveFilter = initialDriveFilter
        self.autoOpenBrowserOnLogin = autoOpenBrowserOnLogin
        self.focusSourceConfigCenters = focusSourceConfigCenters
        super.init(nibName: nil, bundle: nil)
        if let initial = initialDriveFilter {
            expandedProviders.insert(initial)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        sourceCentersLoadTask?.cancel()
        qrPollTask?.cancel()
        immediateQrPollTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    public static func presentSheet(
        from presenter: UIViewController,
        store: AppStateStore = .shared,
        initialDriveFilter: NetdiskProvider? = nil,
        autoOpenBrowserOnLogin: Bool = false,
        focusSourceConfigCenters: Bool = false
    ) {
        let vc = ConfigCenterViewController(
            store: store,
            initialDriveFilter: initialDriveFilter,
            autoOpenBrowserOnLogin: autoOpenBrowserOnLogin,
            focusSourceConfigCenters: focusSourceConfigCenters
        )
        vc.navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "完成",
            style: .done,
            target: vc,
            action: #selector(closeSheetTapped)
        )
        let options = MarcoModalOptions(
            detents: [.large],
            preferredFormSheetSize: CGSize(width: 580, height: 680),
            prefersGrabberVisible: true,
            wrapInNavigationController: true
        )
        MarcoModalPresenter.present(vc, from: presenter, options: options)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = "配置中心"
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = MarcoColors.canvasBackground

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "线路排序",
            style: .plain,
            target: self,
            action: #selector(openDrivePriorityTapped)
        )

        setupLayout()
        buildSummaryCard()
        buildSourceConfigCentersSection()
        buildFilterAndDriveCards()
        refreshAllUI(refreshSourceCenters: true)

        let nc = NotificationCenter.default
        nc.addObserver(
            self,
            selector: #selector(handleStateChanged),
            name: .marcoStateDidChange,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handlePrivacyDidChange),
            name: .marcoPrivacyDidChange,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleAppReturnedToForeground),
            name: UIApplication.didBecomeActiveNotification,
            object: nil
        )
        nc.addObserver(
            self,
            selector: #selector(handleAppReturnedToForeground),
            name: UIApplication.willEnterForegroundNotification,
            object: nil
        )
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
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if needsFullRefreshWhenVisible {
            needsFullRefreshWhenVisible = false
            refreshAllUI(refreshSourceCenters: true)
        }
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateContentHorizontalMargins()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard isViewLoaded else { return }
        if previousTraitCollection?.horizontalSizeClass != traitCollection.horizontalSizeClass {
            updateContentHorizontalMargins()
        }
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            updateFilterPillStyles()
            summaryCard.applyHairlineBorder(color: MarcoColors.hairlineBorder)
            priorityStripView.applyHairlineBorder(color: Self.priorityStripBorderColor)
            priorityButton.applyHairlineBorder(color: MarcoColors.hairlineBorder)
            lanTransferButton.applyHairlineBorder(color: MarcoColors.hairlineBorder)
            validateAllButton.applyHairlineBorder(color: MarcoColors.hairlineBorder)
            syncReceiptBanner.applyHairlineBorder(color: MarcoColors.success.withAlphaComponent(0.36))
            privacyImportBanner.applyHairlineBorder(color: MarcoColors.ratingGold.withAlphaComponent(0.45))
            sourceCentersContainer.applyHairlineBorder(color: MarcoColors.hairlineBorder)
            renderSourceConfigCenterRows()
        }
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !didScrollToInitialDrive, let target = initialDriveFilter, let card = driveCards[target] {
            didScrollToInitialDrive = true
            view.layoutIfNeeded()
            let rect = card.convert(card.bounds, to: scrollView)
            scrollView.scrollRectToVisible(rect.insetBy(dx: 0, dy: -16), animated: true)
        } else if focusSourceConfigCenters, !didScrollToSourceCenters, !sourceCentersContainer.isHidden {
            didScrollToSourceCenters = true
            view.layoutIfNeeded()
            let rect = sourceCentersContainer.convert(sourceCentersContainer.bounds, to: scrollView)
            scrollView.scrollRectToVisible(rect.insetBy(dx: 0, dy: -14), animated: true)
        }
    }

    @objc private func closeSheetTapped() {
        sourceCentersLoadTask?.cancel()
        qrPollTask?.cancel()
        immediateQrPollTask?.cancel()
        dismiss(animated: true)
    }

    @objc private func handleStateChanged() {
        guard viewIfLoaded?.window != nil else {
            needsFullRefreshWhenVisible = true
            return
        }
        needsFullRefreshWhenVisible = false
        refreshAllUI(refreshSourceCenters: true)
    }

    @objc private func handlePrivacyDidChange() {
        cancelActiveQr()
        feedbackByProvider.removeAll()
        needsFullRefreshWhenVisible = false
        refreshAllUI(refreshSourceCenters: true)
    }

    @objc private func importOuterSettingsTapped(_ sender: UIButton) {
        MarcoHaptics.selection()
        store.presentImportOuterSettingsSheet(from: self, sourceView: sender) { [weak self] _ in
            self?.refreshAllUI()
        }
    }

    @objc private func handleAppReturnedToForeground() {
        pollActiveQrSessionNow()
    }

    @objc private func handleKeyboardWillChangeFrame(_ note: Notification) {
        guard let endFrame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let localFrame = view.convert(endFrame, from: nil)
        let overlap = max(0, view.bounds.maxY - localFrame.minY - view.safeAreaInsets.bottom)
        let bottomInset = max(24, overlap + 16)
        scrollView.contentInset.bottom = bottomInset
        scrollView.verticalScrollIndicatorInsets.bottom = bottomInset
    }

    @objc private func handleKeyboardWillHide(_ note: Notification) {
        scrollView.contentInset.bottom = 24
        scrollView.verticalScrollIndicatorInsets.bottom = 24
    }

    private func updateContentHorizontalMargins() {
        let width = view.bounds.width
        guard width > 0 else { return }
        let sideMargin: CGFloat
        if width > 860 {
            sideMargin = max(24, floor((width - 720) * 0.5))
        } else {
            sideMargin = traitCollection.horizontalSizeClass == .regular ? 24 : 16
        }
        if contentLeadingConstraint?.constant != sideMargin {
            contentLeadingConstraint?.constant = sideMargin
            contentTrailingConstraint?.constant = -sideMargin
        }
    }

    // MARK: - View Construction

    private func setupLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.keyboardDismissMode = .interactive
        scrollView.contentInset.bottom = 24
        scrollView.verticalScrollIndicatorInsets.bottom = 24
        view.addSubview(scrollView)

        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.alignment = .fill
        scrollView.addSubview(contentStack)

        let guide = view.safeAreaLayoutGuide
        let initialMargin: CGFloat = traitCollection.horizontalSizeClass == .regular ? 24 : 16
        let leadingC = contentStack.leadingAnchor.constraint(
            equalTo: scrollView.contentLayoutGuide.leadingAnchor,
            constant: initialMargin
        )
        let trailingC = contentStack.trailingAnchor.constraint(
            equalTo: scrollView.contentLayoutGuide.trailingAnchor,
            constant: -initialMargin
        )
        contentLeadingConstraint = leadingC
        contentTrailingConstraint = trailingC

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: guide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 14),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -28),
            leadingC,
            trailingC,
        ])
    }

    private func buildSummaryCard() {
        privacyImportBanner.translatesAutoresizingMaskIntoConstraints = false
        privacyImportBanner.backgroundColor = MarcoColors.ratingGold.withAlphaComponent(0.12)
        privacyImportBanner.applyContinuousCorners(MarcoRadii.card)
        privacyImportBanner.applyHairlineBorder(color: MarcoColors.ratingGold.withAlphaComponent(0.45))
        privacyImportBanner.isHidden = !store.isPrivacySpaceUnlocked

        let privStack = UIStackView()
        privStack.translatesAutoresizingMaskIntoConstraints = false
        privStack.axis = .vertical
        privStack.spacing = 8
        privacyImportBanner.addSubview(privStack)

        let privHeaderRow = UIStackView()
        privHeaderRow.axis = .horizontal
        privHeaderRow.alignment = .center
        privHeaderRow.spacing = 6

        let privIcon = UIImageView(image: MarcoSymbols.image(
            "lock.shield.fill",
            pointSize: 16,
            weight: .semibold,
            hierarchicalColor: MarcoColors.ratingGold
        ))
        privIcon.contentMode = .scaleAspectFit
        privIcon.setContentHuggingPriority(.required, for: .horizontal)

        let privTitle = UILabel()
        privTitle.text = "隐私空间独立网盘配置"
        privTitle.font = MarcoTypography.cardTitle
        privTitle.textColor = MarcoColors.ratingGold

        privHeaderRow.addArrangedSubview(privIcon)
        privHeaderRow.addArrangedSubview(privTitle)

        let privSub = UILabel()
        privSub.text = "当前网盘登录态与排序仅保存在隐私空间内，也可一键深拷贝外部空间的网盘授权与配置。"
        privSub.font = MarcoTypography.caption
        privSub.textColor = MarcoColors.secondaryText
        privSub.numberOfLines = 0

        privacyImportButton.translatesAutoresizingMaskIntoConstraints = false
        privacyImportButton.accessibilityIdentifier = "marco.privacy.import_outer_settings_button"
        privacyImportButton.setTitle(" 一键读取外部空间设置", for: .normal)
        privacyImportButton.setTitleColor(.black, for: .normal)
        privacyImportButton.tintColor = .black
        privacyImportButton.titleLabel?.font = UIFont.systemFont(ofSize: 13.5, weight: .semibold)
        privacyImportButton.setImage(
            MarcoSymbols.image("square.and.arrow.down", pointSize: 13.5, weight: .semibold, hierarchicalColor: .black),
            for: .normal
        )
        privacyImportButton.backgroundColor = MarcoColors.ratingGold
        privacyImportButton.applyContinuousCorners(10)
        privacyImportButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)
        privacyImportButton.heightAnchor.constraint(equalToConstant: 38).isActive = true
        privacyImportButton.addTarget(self, action: #selector(importOuterSettingsTapped(_:)), for: .touchUpInside)

        privStack.addArrangedSubview(privHeaderRow)
        privStack.addArrangedSubview(privSub)
        privStack.addArrangedSubview(privacyImportButton)

        NSLayoutConstraint.activate([
            privStack.topAnchor.constraint(equalTo: privacyImportBanner.topAnchor, constant: 12),
            privStack.leadingAnchor.constraint(equalTo: privacyImportBanner.leadingAnchor, constant: 14),
            privStack.trailingAnchor.constraint(equalTo: privacyImportBanner.trailingAnchor, constant: -14),
            privStack.bottomAnchor.constraint(equalTo: privacyImportBanner.bottomAnchor, constant: -12),
        ])
        contentStack.addArrangedSubview(privacyImportBanner)

        summaryCard.translatesAutoresizingMaskIntoConstraints = false
        summaryCard.accessibilityIdentifier = "marco.config_center.summary_card"
        summaryCard.backgroundColor = MarcoColors.cardSurface
        summaryCard.applyContinuousCorners(MarcoRadii.card)
        summaryCard.applyHairlineBorder(color: MarcoColors.hairlineBorder)
        contentStack.addArrangedSubview(summaryCard)

        let vStack = UIStackView()
        vStack.translatesAutoresizingMaskIntoConstraints = false
        vStack.axis = .vertical
        vStack.spacing = 10
        summaryCard.addSubview(vStack)

        let headerRow = UIStackView()
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 8

        let icon = UIImageView(image: MarcoSymbols.image(
            "externaldrive.fill.badge.icloud",
            pointSize: 19,
            weight: .semibold,
            hierarchicalColor: MarcoColors.accentTint
        ))
        icon.contentMode = .scaleAspectFit
        icon.setContentHuggingPriority(.required, for: .horizontal)

        summaryTitleLabel.font = MarcoTypography.sectionHeader
        summaryTitleLabel.textColor = MarcoColors.primaryText
        summaryTitleLabel.adjustsFontSizeToFitWidth = true
        summaryTitleLabel.minimumScaleFactor = 0.85

        headerRow.addArrangedSubview(icon)
        headerRow.addArrangedSubview(summaryTitleLabel)

        summaryStatsLabel.font = MarcoTypography.cardSubtitle
        summaryStatsLabel.textColor = Self.highContrastBodyInk
        summaryStatsLabel.numberOfLines = 0

        priorityStripView.translatesAutoresizingMaskIntoConstraints = false
        priorityStripView.backgroundColor = Self.priorityStripFillColor
        priorityStripView.applyContinuousCorners(10)
        priorityStripView.applyHairlineBorder(color: Self.priorityStripBorderColor)

        prioritySummaryLabel.translatesAutoresizingMaskIntoConstraints = false
        prioritySummaryLabel.font = UIFont.systemFont(ofSize: 12.5, weight: .medium)
        prioritySummaryLabel.textColor = Self.priorityStripInkColor
        prioritySummaryLabel.numberOfLines = 2
        priorityStripView.addSubview(prioritySummaryLabel)
        NSLayoutConstraint.activate([
            prioritySummaryLabel.topAnchor.constraint(equalTo: priorityStripView.topAnchor, constant: 8),
            prioritySummaryLabel.leadingAnchor.constraint(equalTo: priorityStripView.leadingAnchor, constant: 10),
            prioritySummaryLabel.trailingAnchor.constraint(equalTo: priorityStripView.trailingAnchor, constant: -10),
            prioritySummaryLabel.bottomAnchor.constraint(equalTo: priorityStripView.bottomAnchor, constant: -8),
        ])

        // Chain C Prominent One-Tap Full-Chain Cookie Sync CTA
        syncAllButton.translatesAutoresizingMaskIntoConstraints = false
        syncAllButton.accessibilityIdentifier = "marco.config_center.sync_all_button"
        syncAllButton.setTitle(" 一键同步 Cookie 至全部订阅源", for: .normal)
        syncAllButton.setTitleColor(.white, for: .normal)
        syncAllButton.tintColor = .white
        syncAllButton.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        syncAllButton.titleLabel?.numberOfLines = 1
        syncAllButton.titleLabel?.adjustsFontSizeToFitWidth = true
        syncAllButton.titleLabel?.minimumScaleFactor = 0.85
        syncAllButton.setImage(
            MarcoSymbols.image("arrow.triangle.2.circlepath", pointSize: 14, weight: .semibold, hierarchicalColor: .white),
            for: .normal
        )
        syncAllButton.backgroundColor = MarcoColors.accentTint
        syncAllButton.applyContinuousCorners(12)
        syncAllButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
        syncAllButton.heightAnchor.constraint(equalToConstant: 42).isActive = true
        syncAllButton.addTarget(self, action: #selector(syncAllNetdiskCredentialsTapped), for: .touchUpInside)

        // Inline Verification Receipt Banner (shown after one-tap or automatic sync)
        syncReceiptBanner.translatesAutoresizingMaskIntoConstraints = false
        syncReceiptBanner.accessibilityIdentifier = "marco.config_center.sync_receipt_banner"
        syncReceiptBanner.backgroundColor = MarcoColors.success.withAlphaComponent(0.13)
        syncReceiptBanner.applyContinuousCorners(10)
        syncReceiptBanner.applyHairlineBorder(color: MarcoColors.success.withAlphaComponent(0.36))
        syncReceiptBanner.isHidden = true

        let receiptIcon = UIImageView(image: MarcoSymbols.image(
            "checkmark.circle.fill",
            pointSize: 15,
            weight: .semibold,
            hierarchicalColor: MarcoColors.success
        ))
        receiptIcon.translatesAutoresizingMaskIntoConstraints = false
        receiptIcon.contentMode = .scaleAspectFit
        receiptIcon.setContentHuggingPriority(.required, for: .horizontal)

        syncReceiptLabel.translatesAutoresizingMaskIntoConstraints = false
        syncReceiptLabel.font = MarcoTypography.caption
        syncReceiptLabel.textColor = MarcoColors.primaryText
        syncReceiptLabel.numberOfLines = 0

        syncReceiptBanner.addSubview(receiptIcon)
        syncReceiptBanner.addSubview(syncReceiptLabel)
        NSLayoutConstraint.activate([
            receiptIcon.leadingAnchor.constraint(equalTo: syncReceiptBanner.leadingAnchor, constant: 10),
            receiptIcon.topAnchor.constraint(equalTo: syncReceiptBanner.topAnchor, constant: 9),
            receiptIcon.widthAnchor.constraint(equalToConstant: 16),
            receiptIcon.heightAnchor.constraint(equalToConstant: 16),

            syncReceiptLabel.leadingAnchor.constraint(equalTo: receiptIcon.trailingAnchor, constant: 8),
            syncReceiptLabel.trailingAnchor.constraint(equalTo: syncReceiptBanner.trailingAnchor, constant: -10),
            syncReceiptLabel.topAnchor.constraint(equalTo: syncReceiptBanner.topAnchor, constant: 8),
            syncReceiptLabel.bottomAnchor.constraint(equalTo: syncReceiptBanner.bottomAnchor, constant: -8),
        ])

        configureSummaryPill(priorityButton, title: "线路排序", symbol: "arrow.up.arrow.down", primary: false)
        priorityButton.addTarget(self, action: #selector(openDrivePriorityTapped), for: .touchUpInside)

        configureSummaryPill(lanTransferButton, title: "扫码快传", symbol: "qrcode.viewfinder", primary: false)
        lanTransferButton.addTarget(self, action: #selector(openLanTransferTapped), for: .touchUpInside)

        configureSummaryPill(validateAllButton, title: "校验会话", symbol: "checkmark.seal", primary: false)
        validateAllButton.addTarget(self, action: #selector(validateAllAccountsTapped), for: .touchUpInside)

        let btnRow = UIStackView(arrangedSubviews: [priorityButton, lanTransferButton, validateAllButton])
        btnRow.axis = .horizontal
        btnRow.spacing = 8
        btnRow.distribution = .fillEqually

        vStack.addArrangedSubview(headerRow)
        vStack.addArrangedSubview(summaryStatsLabel)
        vStack.addArrangedSubview(priorityStripView)
        vStack.addArrangedSubview(syncAllButton)
        vStack.addArrangedSubview(syncReceiptBanner)
        vStack.addArrangedSubview(btnRow)

        NSLayoutConstraint.activate([
            vStack.topAnchor.constraint(equalTo: summaryCard.topAnchor, constant: 14),
            vStack.leadingAnchor.constraint(equalTo: summaryCard.leadingAnchor, constant: 16),
            vStack.trailingAnchor.constraint(equalTo: summaryCard.trailingAnchor, constant: -16),
            vStack.bottomAnchor.constraint(equalTo: summaryCard.bottomAnchor, constant: -14),
        ])
    }

    internal static let highContrastBodyInk: UIColor = MarcoColors.dynamic(
        light: UIColor(red: 0.247, green: 0.278, blue: 0.345, alpha: 1.0),
        dark: UIColor(red: 0.761, green: 0.796, blue: 0.867, alpha: 1.0)
    )

    internal static let secondaryPillFillColor: UIColor = MarcoColors.dynamic(
        light: UIColor(red: 0.933, green: 0.945, blue: 0.969, alpha: 1.0),
        dark: UIColor(red: 0.141, green: 0.157, blue: 0.212, alpha: 1.0)
    )

    private static let priorityStripFillColor: UIColor = MarcoColors.dynamic(
        light: UIColor(red: 0.929, green: 0.961, blue: 1.000, alpha: 1.0),
        dark: UIColor(red: 0.114, green: 0.161, blue: 0.247, alpha: 1.0)
    )

    private static let priorityStripBorderColor: UIColor = MarcoColors.dynamic(
        light: UIColor(red: 0.000, green: 0.353, blue: 0.780, alpha: 0.18),
        dark: UIColor(red: 0.431, green: 0.714, blue: 1.000, alpha: 0.26)
    )

    private static let priorityStripInkColor: UIColor = MarcoColors.dynamic(
        light: UIColor(red: 0.000, green: 0.314, blue: 0.698, alpha: 1.0),
        dark: UIColor(red: 0.576, green: 0.792, blue: 1.000, alpha: 1.0)
    )

    private func configureSummaryPill(_ button: UIButton, title: String, symbol: String, primary: Bool) {
        let fg = primary ? MarcoColors.primaryActionForeground : MarcoColors.primaryText
        let bg = primary ? MarcoColors.primaryActionFill : Self.secondaryPillFillColor
        button.setTitle(" \(title)", for: .normal)
        button.setTitleColor(fg, for: .normal)
        button.tintColor = fg
        button.titleLabel?.font = MarcoTypography.badge
        button.titleLabel?.numberOfLines = 1
        button.titleLabel?.lineBreakMode = .byTruncatingTail
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.82
        button.setImage(MarcoSymbols.image(symbol, pointSize: 12, weight: .semibold, hierarchicalColor: fg), for: .normal)
        button.backgroundColor = bg
        button.applyContinuousCorners(10)
        if !primary {
            button.applyHairlineBorder(color: MarcoColors.hairlineBorder)
        }
        button.contentEdgeInsets = UIEdgeInsets(top: 7, left: 6, bottom: 7, right: 6)
        button.heightAnchor.constraint(equalToConstant: 36).isActive = true
    }

    private func buildSourceConfigCentersSection() {
        sourceCentersContainer.translatesAutoresizingMaskIntoConstraints = false
        sourceCentersContainer.accessibilityIdentifier = "marco.config_center.source_centers_section"
        sourceCentersContainer.backgroundColor = MarcoColors.cardSurface
        sourceCentersContainer.applyContinuousCorners(MarcoRadii.card)
        sourceCentersContainer.applyHairlineBorder(color: MarcoColors.hairlineBorder)
        sourceCentersContainer.isHidden = true

        let outerStack = UIStackView()
        outerStack.translatesAutoresizingMaskIntoConstraints = false
        outerStack.axis = .vertical
        outerStack.spacing = 10
        sourceCentersContainer.addSubview(outerStack)

        let headerRow = UIStackView()
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 8

        let icon = UIImageView(image: MarcoSymbols.image(
            "gearshape.2.fill",
            pointSize: 17,
            weight: .semibold,
            hierarchicalColor: MarcoColors.accentTint
        ))
        icon.contentMode = .scaleAspectFit
        icon.setContentHuggingPriority(.required, for: .horizontal)

        sourceCentersTitleLabel.font = MarcoTypography.cardTitle
        sourceCentersTitleLabel.textColor = MarcoColors.primaryText
        sourceCentersTitleLabel.numberOfLines = 1
        sourceCentersTitleLabel.adjustsFontSizeToFitWidth = true
        sourceCentersTitleLabel.minimumScaleFactor = 0.85

        headerRow.addArrangedSubview(icon)
        headerRow.addArrangedSubview(sourceCentersTitleLabel)

        sourceCentersSubtitleLabel.font = MarcoTypography.caption
        sourceCentersSubtitleLabel.textColor = MarcoColors.secondaryText
        sourceCentersSubtitleLabel.numberOfLines = 0
        sourceCentersSubtitleLabel.text = "已自动从播放线路独立分离 · 点击任意源进入专属配置中心，直观核验网盘 Cookie 是否已同步"

        sourceCentersListStack.axis = .vertical
        sourceCentersListStack.spacing = 8
        sourceCentersListStack.alignment = .fill

        outerStack.addArrangedSubview(headerRow)
        outerStack.addArrangedSubview(sourceCentersSubtitleLabel)
        outerStack.addArrangedSubview(sourceCentersListStack)

        NSLayoutConstraint.activate([
            outerStack.topAnchor.constraint(equalTo: sourceCentersContainer.topAnchor, constant: 14),
            outerStack.leadingAnchor.constraint(equalTo: sourceCentersContainer.leadingAnchor, constant: 14),
            outerStack.trailingAnchor.constraint(equalTo: sourceCentersContainer.trailingAnchor, constant: -14),
            outerStack.bottomAnchor.constraint(equalTo: sourceCentersContainer.bottomAnchor, constant: -14),
        ])

        contentStack.addArrangedSubview(sourceCentersContainer)
    }

    private func scheduleSourceConfigCentersRefresh() {
        sourceCentersLoadTask?.cancel()
        sourceCentersLoadGeneration &+= 1
        let generation = sourceCentersLoadGeneration

        if store.visibleConfigCenterSites().isEmpty {
            sourceCenterStatuses = []
            renderSourceConfigCenterRows()
            return
        }

        sourceCentersLoadTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            let statuses = await self.store.loadVisibleSourceConfigCenterStatuses(includeMaskedExtPreview: false)
            guard !Task.isCancelled, self.sourceCentersLoadGeneration == generation else { return }
            self.sourceCenterStatuses = statuses
            self.renderSourceConfigCenterRows()
            if self.focusSourceConfigCenters,
               !self.didScrollToSourceCenters,
               !self.sourceCentersContainer.isHidden,
               self.viewIfLoaded?.window != nil
            {
                self.didScrollToSourceCenters = true
                self.view.layoutIfNeeded()
                let rect = self.sourceCentersContainer.convert(self.sourceCentersContainer.bounds, to: self.scrollView)
                self.scrollView.scrollRectToVisible(rect.insetBy(dx: 0, dy: -14), animated: true)
            }
        }
    }

    private func renderSourceConfigCenterRows() {
        let statuses = sourceCenterStatuses
        sourceCentersContainer.isHidden = statuses.isEmpty

        for sub in sourceCentersListStack.arrangedSubviews {
            sourceCentersListStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        guard !statuses.isEmpty else { return }

        sourceCentersTitleLabel.text = "各订阅源配置中心（\(statuses.count) 个）"
        for status in statuses {
            sourceCentersListStack.addArrangedSubview(makeSourceCenterRowView(for: status))
        }
    }

    private func makeSourceCenterRowView(for status: SourceConfigCenterStatus) -> UIControl {
        let row = UIControl()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.accessibilityIdentifier = "marco.config_center.source_center_row.\(status.site.key)"
        row.backgroundColor = MarcoColors.subtleFill
        row.applyContinuousCorners(12)
        row.applyHairlineBorder(color: MarcoColors.hairlineBorder)

        let hStack = UIStackView()
        hStack.translatesAutoresizingMaskIntoConstraints = false
        hStack.axis = .horizontal
        hStack.alignment = .center
        hStack.spacing = 10
        hStack.isUserInteractionEnabled = false
        row.addSubview(hStack)

        let leftStack = UIStackView()
        leftStack.axis = .vertical
        leftStack.spacing = 4
        leftStack.alignment = .fill

        let titleRow = UIStackView()
        titleRow.axis = .horizontal
        titleRow.alignment = .center
        titleRow.spacing = 6

        let nameLabel = UILabel()
        nameLabel.text = status.site.name
        nameLabel.font = UIFont.systemFont(ofSize: 14.5, weight: .semibold)
        nameLabel.textColor = MarcoColors.primaryText
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let kindBadge = UILabel()
        kindBadge.text = "  \(status.kind.badgeTitle)  "
        kindBadge.font = UIFont.systemFont(ofSize: 10.5, weight: .semibold)
        kindBadge.textColor = MarcoColors.accentTint
        kindBadge.backgroundColor = MarcoColors.accentTint.withAlphaComponent(0.14)
        kindBadge.layer.cornerRadius = 6
        kindBadge.clipsToBounds = true
        kindBadge.setContentHuggingPriority(.required, for: .horizontal)
        kindBadge.setContentCompressionResistancePriority(.required, for: .horizontal)

        let (pillText, pillFg, pillBg) = Self.syncSummaryPillStyle(for: status)
        let syncPill = UILabel()
        syncPill.text = "  \(pillText)  "
        syncPill.font = UIFont.systemFont(ofSize: 10.5, weight: .semibold)
        syncPill.textColor = pillFg
        syncPill.backgroundColor = pillBg
        syncPill.layer.cornerRadius = 6
        syncPill.clipsToBounds = true
        syncPill.setContentHuggingPriority(.required, for: .horizontal)
        syncPill.setContentCompressionResistancePriority(.required, for: .horizontal)

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        titleRow.addArrangedSubview(nameLabel)
        titleRow.addArrangedSubview(kindBadge)
        titleRow.addArrangedSubview(syncPill)
        titleRow.addArrangedSubview(spacer)

        let metaLabel = UILabel()
        metaLabel.font = MarcoTypography.caption
        metaLabel.textColor = MarcoColors.secondaryText
        metaLabel.numberOfLines = 1
        metaLabel.lineBreakMode = .byTruncatingTail
        metaLabel.text = "所属：\(status.subscriptionName) · \(status.kind.displayTitle)"

        let driveSummaryLabel = UILabel()
        driveSummaryLabel.font = UIFont.systemFont(ofSize: 12, weight: .medium)
        driveSummaryLabel.numberOfLines = 2
        let syncedDrives = status.driveEntries.filter { $0.isSyncedToSource }
        let pendingDrives = status.driveEntries.filter { $0.channel == .pendingSync }
        if !syncedDrives.isEmpty || !pendingDrives.isEmpty {
            var parts: [String] = []
            if !syncedDrives.isEmpty {
                let names = syncedDrives.map {
                    "\(IOSDrivePrioritySheetViewController.driveShortName(for: $0.provider.rawValue)) ✓"
                }
                parts.append("已同步：\(names.joined(separator: " · "))")
            }
            if !pendingDrives.isEmpty {
                let names = pendingDrives.map {
                    IOSDrivePrioritySheetViewController.driveShortName(for: $0.provider.rawValue)
                }
                parts.append("待同步：\(names.joined(separator: " · "))")
            }
            driveSummaryLabel.text = parts.joined(separator: " ｜ ")
            driveSummaryLabel.textColor = pendingDrives.isEmpty ? MarcoColors.success : UIColor.systemOrange
        } else {
            driveSummaryLabel.text = "暂未登录网盘账号 · 进入可查看此源配置与同步说明"
            driveSummaryLabel.textColor = MarcoColors.secondaryText
        }

        leftStack.addArrangedSubview(titleRow)
        leftStack.addArrangedSubview(metaLabel)
        leftStack.addArrangedSubview(driveSummaryLabel)

        let chevron = UIImageView(image: MarcoSymbols.image(
            "chevron.right",
            pointSize: 13,
            weight: .semibold,
            hierarchicalColor: MarcoColors.secondaryText
        ))
        chevron.contentMode = .scaleAspectFit
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)

        hStack.addArrangedSubview(leftStack)
        hStack.addArrangedSubview(chevron)

        NSLayoutConstraint.activate([
            hStack.topAnchor.constraint(equalTo: row.topAnchor, constant: 11),
            hStack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
            hStack.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
            hStack.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -11),
        ])

        row.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            MarcoHaptics.selection()
            SourceConfigCenterDetailViewController.presentOrPush(
                from: self,
                store: self.store,
                site: status.site
            )
        }, for: .touchUpInside)

        return row
    }

    fileprivate static func syncSummaryPillStyle(
        for status: SourceConfigCenterStatus
    ) -> (text: String, fg: UIColor, bg: UIColor) {
        if status.loggedInDriveCount == 0 {
            if status.embeddedOnlyDriveCount > 0 {
                return ("源自带 \(status.embeddedOnlyDriveCount) 盘", MarcoColors.accentTint, MarcoColors.accentTint.withAlphaComponent(0.14))
            }
            return ("未登录网盘", MarcoColors.secondaryText, MarcoColors.cardSurface)
        }
        if status.pendingDriveCount == 0 {
            return (
                "已同步 \(status.syncedDriveCount)/\(status.loggedInDriveCount)",
                MarcoColors.success,
                MarcoColors.success.withAlphaComponent(0.15)
            )
        }
        return (
            "待同步 \(status.pendingDriveCount) 项",
            UIColor.systemOrange,
            UIColor.systemOrange.withAlphaComponent(0.16)
        )
    }

    private func buildFilterAndDriveCards() {
        // Sleek Horizontal Scrollable Filter Pill Strip ("全部" + all 11 drives)
        filterScrollView.translatesAutoresizingMaskIntoConstraints = false
        filterScrollView.showsHorizontalScrollIndicator = false
        filterScrollView.showsVerticalScrollIndicator = false
        filterScrollView.alwaysBounceHorizontal = true
        filterScrollView.clipsToBounds = true
        filterScrollView.heightAnchor.constraint(equalToConstant: 36).isActive = true

        filterPillStack.translatesAutoresizingMaskIntoConstraints = false
        filterPillStack.axis = .horizontal
        filterPillStack.spacing = 8
        filterPillStack.alignment = .center
        filterScrollView.addSubview(filterPillStack)

        NSLayoutConstraint.activate([
            filterPillStack.topAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.topAnchor),
            filterPillStack.bottomAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.bottomAnchor),
            filterPillStack.leadingAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.leadingAnchor),
            filterPillStack.trailingAnchor.constraint(equalTo: filterScrollView.contentLayoutGuide.trailingAnchor),
            filterPillStack.heightAnchor.constraint(equalTo: filterScrollView.frameLayoutGuide.heightAnchor),
        ])

        let allBtn = makeFilterPillButton(title: "全部", provider: nil)
        filterAllPillButton = allBtn
        filterPillStack.addArrangedSubview(allBtn)

        for provider in Self.displayProviders {
            let shortTitle = IOSDrivePrioritySheetViewController.driveShortName(for: provider.rawValue)
            let pill = makeFilterPillButton(title: shortTitle, provider: provider)
            filterProviderPillButtons[provider] = pill
            filterPillStack.addArrangedSubview(pill)
        }
        contentStack.addArrangedSubview(filterScrollView)

        for provider in Self.displayProviders {
            let card = ExpandableNetdiskCardView(provider: provider)
            card.onToggleExpand = { [weak self] in
                guard let self = self else { return }
                if self.expandedProviders.contains(provider) {
                    self.expandedProviders.remove(provider)
                } else {
                    self.expandedProviders.insert(provider)
                }
                UIView.animate(withDuration: 0.24, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
                    self.refreshCard(for: provider)
                    self.view.layoutIfNeeded()
                }
            }
            card.onOpenAppAuth = { [weak self] in self?.launchNativeAppAuth(for: provider) }
            card.onWebAuth = { [weak self] in self?.startWebAuth(for: provider) }
            card.onStartQr = { [weak self] in
                self?.startQrLogin(for: provider, ucMode: .pcCookie, autoOpenNativeApp: false)
            }
            card.onStartUcTvQr = { [weak self] in
                self?.startQrLogin(for: .uc, ucMode: .tvToken, autoOpenNativeApp: false)
            }
            card.onRefreshQr = { [weak self] in
                guard let self = self else { return }
                let mode: UcQrMode = (provider == .uc && self.activeQrProvider == .uc) ? self.activeUcQrMode : .pcCookie
                self.startQrLogin(for: provider, ucMode: mode, autoOpenNativeApp: false)
            }
            card.onCancelQr = { [weak self] in self?.cancelActiveQr() }
            card.onOpenQrApp = { [weak self] in self?.openNativeDriveAppForActiveQr() }
            card.onShareQr = { [weak self] anchor in self?.shareActiveQrImage(from: anchor) }
            card.onBrowse = { [weak self] in self?.openDriveBrowser(for: provider) }
            card.onQuickSync = { [weak self] in self?.syncAllNetdiskCredentialsTapped() }
            card.onLogout = { [weak self] in self?.confirmLogout(for: provider) }
            card.onSaveManual = { [weak self] raw in self?.saveManualCredential(raw, for: provider) }

            driveCards[provider] = card
            contentStack.addArrangedSubview(card)
        }
    }

    private func makeFilterPillButton(title: String, provider: NetdiskProvider?) -> UIButton {
        let btn = UIButton(type: .system)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        btn.titleLabel?.numberOfLines = 1
        btn.applyContinuousCorners(16)
        btn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 13, bottom: 6, right: 13)
        btn.heightAnchor.constraint(equalToConstant: 32).isActive = true
        btn.setContentHuggingPriority(.required, for: .horizontal)
        btn.setContentCompressionResistancePriority(.required, for: .horizontal)
        btn.addAction(UIAction { [weak self, weak btn] _ in
            guard let self = self else { return }
            self.selectFilterProvider(provider, sourceButton: btn)
        }, for: .touchUpInside)
        return btn
    }

    private func snapshotDriveCredential(for provider: NetdiskProvider) -> DriveCredentialSnapshot {
        let cred = store.storage.netdiskCredential(for: provider.rawValue)
        let loggedIn = !cred.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let usable: Bool
        if provider == .uc && loggedIn {
            let dual = NetdiskService.parseUcDualCredential(cred)
            usable = dual.hasPcCookie || dual.hasTvToken || NetdiskSessionValidator.isUsable(driveKey: provider.rawValue, credential: cred)
        } else {
            usable = loggedIn && NetdiskSessionValidator.isUsable(driveKey: provider.rawValue, credential: cred)
        }
        return DriveCredentialSnapshot(credential: cred, isLoggedIn: loggedIn, isUsable: usable)
    }

    private func snapshotDriveCredentials(for providers: [NetdiskProvider]) -> [NetdiskProvider: DriveCredentialSnapshot] {
        var snapshots: [NetdiskProvider: DriveCredentialSnapshot] = [:]
        snapshots.reserveCapacity(providers.count)
        for provider in providers {
            snapshots[provider] = snapshotDriveCredential(for: provider)
        }
        return snapshots
    }

    private func updateFilterPillStyles(
        snapshots: [NetdiskProvider: DriveCredentialSnapshot]? = nil
    ) {
        let resolvedSnapshots: [NetdiskProvider: DriveCredentialSnapshot]
        if let provided = snapshots {
            resolvedSnapshots = provided
        } else if !lastDriveSnapshots.isEmpty {
            resolvedSnapshots = lastDriveSnapshots
        } else {
            let fresh = snapshotDriveCredentials(for: Self.displayProviders)
            lastDriveSnapshots = fresh
            resolvedSnapshots = fresh
        }

        let totalLogged = resolvedSnapshots.values.filter(\.isLoggedIn).count
        if let allBtn = filterAllPillButton {
            let isSelected = (selectedFilterProvider == nil)
            allBtn.setTitle("全部 (\(totalLogged)/\(Self.displayProviders.count))", for: .normal)
            allBtn.backgroundColor = isSelected ? MarcoColors.primaryActionFill : MarcoColors.cardSurface
            allBtn.setTitleColor(isSelected ? MarcoColors.primaryActionForeground : MarcoColors.primaryText, for: .normal)
            if isSelected {
                allBtn.layer.borderWidth = 0
                allBtn.layer.borderColor = nil
            } else {
                allBtn.applyHairlineBorder()
            }
        }

        for provider in Self.displayProviders {
            guard let btn = filterProviderPillButtons[provider] else { continue }
            let isSelected = (selectedFilterProvider == provider)
            let isLoggedIn = resolvedSnapshots[provider]?.isLoggedIn ?? false
            let shortName = IOSDrivePrioritySheetViewController.driveShortName(for: provider.rawValue)
            let title = isLoggedIn ? "● \(shortName)" : shortName
            let brand = NetdiskBrandStyle.style(for: provider)

            btn.setTitle(title, for: .normal)
            if isSelected {
                btn.backgroundColor = brand.colorStart
                btn.setTitleColor(.white, for: .normal)
                btn.layer.borderWidth = 0
                btn.layer.borderColor = nil
            } else {
                btn.backgroundColor = isLoggedIn
                    ? brand.colorStart.withAlphaComponent(0.11)
                    : MarcoColors.cardSurface
                btn.setTitleColor(isLoggedIn ? brand.colorStart : MarcoColors.primaryText, for: .normal)
                btn.applyHairlineBorder(
                    color: isLoggedIn ? brand.colorStart.withAlphaComponent(0.35) : MarcoColors.hairlineBorder
                )
            }
        }
    }

    // MARK: - Refresh UI

    private func refreshAllUI(refreshSourceCenters: Bool = true) {
        privacyImportBanner.isHidden = !store.isPrivacySpaceUnlocked
        let providers = Self.displayProviders
        let snapshots = snapshotDriveCredentials(for: providers)
        lastDriveSnapshots = snapshots

        let isPriv = store.isPrivacySpaceUnlocked
        let loggedCount = snapshots.values.filter(\.isLoggedIn).count
        let visibleSubs = store.storage.subscriptions().filter { $0.isEffectivelyPrivate == isPriv }
        let mediaCount = store.storage.embyAccounts(isPrivate: isPriv).count
            + store.storage.mediaLibraryAccounts(isPrivate: isPriv).count

        summaryTitleLabel.text = "多源网盘与配置中心（\(loggedCount)/\(providers.count)）"
        summaryStatsLabel.text = "已配置 \(visibleSubs.count) 条片源订阅 · \(mediaCount) 个媒体库 · 一次登录全片源通用（Apple Keychain 加密）"

        let prefs = store.storage.preferences()
        let orderNames = prefs.netdiskDriveOrder.compactMap { NetdiskProvider.fromKey($0)?.tvName }
        let orderText = orderNames.isEmpty
            ? NetdiskProvider.defaultOrder.map(\.tvName).joined(separator: " > ")
            : orderNames.joined(separator: " > ")
        prioritySummaryLabel.text = "当前网盘优先序：\(orderText)"

        updateFilterPillStyles(snapshots: snapshots)
        if refreshSourceCenters {
            scheduleSourceConfigCentersRefresh()
        }

        for provider in providers {
            let visible = (selectedFilterProvider == nil) || (selectedFilterProvider == provider)
            driveCards[provider]?.isHidden = !visible
            refreshCard(for: provider, snapshot: snapshots[provider])
        }
    }

    private func refreshCard(
        for provider: NetdiskProvider,
        snapshot: DriveCredentialSnapshot? = nil
    ) {
        guard let card = driveCards[provider] else { return }
        let resolved: DriveCredentialSnapshot
        if let provided = snapshot {
            resolved = provided
        } else {
            let fresh = snapshotDriveCredential(for: provider)
            lastDriveSnapshots[provider] = fresh
            resolved = fresh
        }
        let summary = buildAccountSummary(
            provider: provider,
            credential: resolved.credential,
            isLoggedIn: resolved.isLoggedIn,
            isUsable: resolved.isUsable
        )

        card.update(
            isLoggedIn: resolved.isLoggedIn,
            isUsable: resolved.isUsable,
            accountSummary: summary,
            expanded: expandedProviders.contains(provider),
            existingCredential: resolved.credential,
            validationNote: feedbackByProvider[provider]
        )

        if activeQrProvider != provider {
            card.updateQrState(active: false, loading: false, qrImage: nil, statusText: "", canOpenApp: false)
        }
    }

    private func buildAccountSummary(
        provider: NetdiskProvider,
        credential: String,
        isLoggedIn: Bool,
        isUsable: Bool
    ) -> String {
        guard isLoggedIn else {
            let supportsApp = NetdiskService.supportsNativeAppLaunch(driveKey: provider.rawValue)
            let brand = NetdiskBrandStyle.style(for: provider)
            if supportsApp && brand.supportsNativeQr {
                return "未授权 · 展开支持打开 App 授权、扫码登录、网页登录或手动粘贴"
            }
            if supportsApp {
                return "未授权 · 展开支持打开 App 授权、网页登录或手动粘贴凭证"
            }
            return "未授权 · 展开支持网页授权自动捕获或手动粘贴凭证"
        }
        let meta = extractCredentialMetadata(credential)
        var parts: [String] = []
        if let nick = meta.nickname, !nick.isEmpty {
            parts.append("账号：\(nick)")
        }
        if let vip = meta.vipBadge, !vip.isEmpty {
            parts.append(vip)
        }
        if parts.isEmpty {
            parts.append(isUsable ? "会话凭证有效 · 已接入全片源网盘解析" : "凭证格式待重新校验，建议重新授权")
        } else {
            parts.append(isUsable ? "会话有效" : "待校验")
        }
        return parts.joined(separator: " · ")
    }

    private func extractCredentialMetadata(_ raw: String) -> (nickname: String?, vipBadge: String?) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("{"),
              let data = trimmed.data(using: .utf8),
              let dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        else {
            return (nil, nil)
        }
        let nickname = (dict["nickname"] as? String)
            ?? (dict["userName"] as? String)
            ?? (dict["username"] as? String)
            ?? (dict["nick_name"] as? String)
        let memberType = (dict["memberType"] as? String) ?? (dict["member_type"] as? String) ?? ""
        let isVip = (dict["isVip"] as? Bool) ?? (dict["vip"] as? Bool) ?? !memberType.isEmpty
        let vipBadge: String? = {
            if !memberType.isEmpty { return memberType.uppercased() }
            return isVip ? "VIP 会员" : nil
        }()
        return (nickname, vipBadge)
    }

    private func formatSyncReceipt(_ report: NetdiskSyncAuditReport) -> String {
        "已同步 \(report.loggedInDriveCount) 个已登录网盘凭证至 \(report.matchedSiteCount) 个订阅源站点与本地沙盒（\(report.syncedFileCount) 份配置文件），旧无凭证详情缓存已清空。"
    }

    private func showSyncReceiptBanner(_ message: String) {
        syncReceiptLabel.text = message
        if syncReceiptBanner.isHidden {
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                self.syncReceiptBanner.isHidden = false
                self.view.layoutIfNeeded()
            }
        }
    }

    // MARK: - Actions

    private func selectFilterProvider(_ provider: NetdiskProvider?, sourceButton: UIButton?) {
        MarcoHaptics.selection()
        selectedFilterProvider = provider
        if let target = provider {
            expandedProviders.insert(target)
        }
        let snapshots = lastDriveSnapshots.isEmpty
            ? snapshotDriveCredentials(for: Self.displayProviders)
            : lastDriveSnapshots
        updateFilterPillStyles(snapshots: snapshots)
        for item in Self.displayProviders {
            let visible = (selectedFilterProvider == nil) || (selectedFilterProvider == item)
            driveCards[item]?.isHidden = !visible
            if visible {
                refreshCard(for: item, snapshot: snapshots[item])
            }
        }
        if let btn = sourceButton {
            filterScrollView.layoutIfNeeded()
            filterScrollView.scrollRectToVisible(btn.frame.insetBy(dx: -16, dy: 0), animated: true)
        }
    }

    @objc private func syncAllNetdiskCredentialsTapped() {
        MarcoHaptics.selection()
        syncAllButton.isEnabled = false
        syncAllButton.setTitle(" 正在同步至全部订阅源与沙盒…", for: .normal)
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer {
                self.syncAllButton.isEnabled = true
                self.syncAllButton.setTitle(" 一键同步 Cookie 至全部订阅源", for: .normal)
            }
            let report = await self.store.syncAllNetdiskCredentialsAndWait()
            MarcoHaptics.success()
            let message = self.formatSyncReceipt(report)
            self.showSyncReceiptBanner(message)
            self.refreshAllUI()

            let alert = UIAlertController(
                title: "凭证同步完成",
                message: message,
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "好", style: .default))
            self.present(alert, animated: true)
        }
    }

    @objc private func openDrivePriorityTapped() {
        MarcoHaptics.selection()
        IOSDrivePrioritySheetViewController.presentSheet(from: self, store: store)
    }

    @objc private func openLanTransferTapped() {
        MarcoHaptics.selection()
        let vc = CloudSyncAndLanSettingsViewController(store: store)
        if let nav = navigationController {
            nav.pushViewController(vc, animated: true)
        } else {
            MarcoModalPresenter.present(
                vc,
                from: self,
                options: MarcoModalOptions(detents: [.large], wrapInNavigationController: true)
            )
        }
    }

    @objc private func validateAllAccountsTapped() {
        MarcoHaptics.selection()
        validateAllButton.isEnabled = false
        validateAllButton.setTitle(" 校验中…", for: .normal)
        Task { [weak self] in
            guard let self = self else { return }
            defer {
                self.validateAllButton.isEnabled = true
                self.validateAllButton.setTitle(" 校验会话", for: .normal)
            }
            for provider in Self.displayProviders {
                let cred = self.store.storage.netdiskCredential(for: provider.rawValue)
                guard !cred.isEmpty else { continue }
                if provider == .quark {
                    do {
                        let refreshed = try await self.store.netdiskService.validateQuarkSessionCookie(cred)
                        try? self.store.storage.setNetdiskCredential(refreshed, for: provider.rawValue)
                        self.feedbackByProvider[provider] = ("夸克云端会话验证通过，已刷新最新凭据", false)
                    } catch {
                        self.feedbackByProvider[provider] = (error.localizedDescription, true)
                    }
                } else if provider == .uc {
                    let dual = NetdiskService.parseUcDualCredential(cred)
                    if dual.isDualReady {
                        self.feedbackByProvider[provider] = ("UC 双凭据原画有效（PC Cookie + TV 原画 Token 均已就绪）", false)
                    } else if dual.hasPcCookie {
                        self.feedbackByProvider[provider] = ("UC PC Cookie 有效（可补扫② TV 原画 Token 解锁免会员满速原画）", false)
                    } else if dual.hasTvToken {
                        self.feedbackByProvider[provider] = ("UC TV 原画 Token 有效（可补扫① 网页 Cookie 支持分享转存）", false)
                    } else {
                        let ok = NetdiskSessionValidator.isUsable(driveKey: provider.rawValue, credential: cred)
                        self.feedbackByProvider[provider] = ok
                            ? ("\(provider.displayName)本地凭证结构完整有效", false)
                            : ("\(provider.displayName)凭证无效或已失效，请重新登录", true)
                    }
                } else {
                    let ok = NetdiskSessionValidator.isUsable(driveKey: provider.rawValue, credential: cred)
                    self.feedbackByProvider[provider] = ok
                        ? ("\(provider.displayName)本地凭证结构完整有效", false)
                        : ("\(provider.displayName)凭证无效或已失效，请重新登录", true)
                }
            }
            self.syncAllCredentialsAfterMutation()
        }
    }

    private func startWebAuth(for provider: NetdiskProvider) {
        cancelActiveQr()
        guard let kind = NetdiskDriveKind(identifier: provider.rawValue) else { return }
        NetdiskWebAuthViewController.present(from: self, drive: kind) { [weak self] result in
            guard let self = self, let result = result else { return }
            switch result {
            case .credential(let raw):
                self.saveManualCredential(raw, for: provider)
            case .bizExt(let biz):
                if let rt = NetdiskService.extractAliRefreshTokenFromBizExt(biz) {
                    self.saveManualCredential("ali_token=\(rt)", for: provider)
                } else {
                    self.feedbackByProvider[provider] = ("未能从阿里云盘网页回调解析令牌，请改用扫码登录", true)
                    self.refreshCard(for: provider)
                }
            case .openScanApp:
                self.launchNativeAppAuth(for: provider)
            }
        }
    }

    private func launchNativeAppAuth(for provider: NetdiskProvider) {
        let brand = NetdiskBrandStyle.style(for: provider)
        if brand.supportsNativeQr {
            expandedProviders.insert(provider)
            if activeQrProvider == provider, activeQrSession != nil, !(provider == .uc && activeUcQrMode == .tvToken) {
                refreshCard(for: provider)
                openNativeDriveAppForActiveQr()
                pollActiveQrSessionNow()
                return
            }
            startQrLogin(for: provider, ucMode: .pcCookie, autoOpenNativeApp: true)
            return
        }

        // Drives with native app deep links that do not expose a native QR polling endpoint (e.g. Xunlei).
        let isPad = traitCollection.userInterfaceIdiom == .pad
        let webUrl = NetdiskService.buildNativeWebAuthUrl(driveKey: provider.rawValue)
        let links = NetdiskService.buildNativeAppDeepLinks(
            driveKey: provider.rawValue,
            qrContent: webUrl,
            isTablet: isPad
        )
        openFirstSupportedDeepLink(links)
        feedbackByProvider[provider] = ("已尝试唤起 \(provider.displayName) 客户端，若未自动回调可使用「网页登录」完成授权", false)
        refreshCard(for: provider)
    }

    private static func resolveQrImage(for qrUrl: String, size: CGSize) -> UIImage? {
        let trimmed = qrUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("data:image/"),
           let commaRange = trimmed.range(of: ",")
        {
            let b64Payload = String(trimmed[commaRange.upperBound...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let pngData = Data(base64Encoded: b64Payload, options: .ignoreUnknownCharacters),
               let decodedImage = UIImage(data: pngData)
            {
                return decodedImage
            }
        }
        return MarcoQrCodeGenerator.image(for: trimmed, size: size)
    }

    private func startQrLogin(
        for provider: NetdiskProvider,
        ucMode: UcQrMode = .pcCookie,
        autoOpenNativeApp: Bool = false
    ) {
        cancelActiveQr()
        expandedProviders.insert(provider)
        let resolvedUcMode: UcQrMode = (provider == .uc) ? ucMode : .pcCookie
        activeQrProvider = provider
        activeUcQrMode = resolvedUcMode
        activeQrSession = nil
        activeQrImage = nil

        let loadingText: String = {
            if provider == .uc && resolvedUcMode == .tvToken {
                return "正在连接 UC TV 开放平台生成原画授权二维码…"
            }
            if autoOpenNativeApp {
                return "正在创建 \(provider.displayName) 授权会话并唤起客户端…"
            }
            if provider == .uc {
                return "正在连接 UC 网盘生成扫码①（网页 Cookie）二维码…"
            }
            return "正在连接 \(provider.displayName) 生成登录二维码…"
        }()

        let card = driveCards[provider]
        card?.updateQrState(
            active: true,
            loading: true,
            qrImage: nil,
            statusText: loadingText,
            canOpenApp: false
        )
        refreshCard(for: provider)

        qrPollTask = Task { [weak self] in
            guard let self = self else { return }
            do {
                let session: NetdiskQrSession
                if provider == .uc && resolvedUcMode == .tvToken {
                    let existingDual = NetdiskService.parseUcDualCredential(
                        self.store.storage.netdiskCredential(for: "uc")
                    )
                    session = try await self.store.netdiskService.startUcTvQrSession(
                        existingDeviceId: existingDual.tvDeviceId.isEmpty ? nil : existingDual.tvDeviceId
                    )
                } else {
                    session = try await self.store.netdiskService.startQrSession(driveKey: provider.rawValue)
                }
                guard !Task.isCancelled, self.activeQrProvider == provider else { return }
                let img = Self.resolveQrImage(for: session.qrUrl, size: CGSize(width: 240, height: 240))
                let isDataImageQr = session.qrUrl.trimmingCharacters(in: .whitespacesAndNewlines)
                    .lowercased()
                    .hasPrefix("data:image/")
                let isPad = self.traitCollection.userInterfaceIdiom == .pad
                let deepLinks: [String] = isDataImageQr
                    ? []
                    : NetdiskService.buildNativeAppDeepLinks(
                        driveKey: provider.rawValue,
                        qrContent: session.qrUrl,
                        isTablet: isPad
                    )
                let hint: String = {
                    if provider == .uc && resolvedUcMode == .tvToken {
                        return "请使用手机 UC 网盘 App 扫描此 TV 原画二维码，授权后自动解锁免会员满速原画"
                    }
                    return NetdiskDriveInfo.info(for: provider.rawValue)?.appHint ?? "请使用对应网盘 App 扫码确认登录"
                }()

                self.activeQrSession = session
                self.activeQrImage = img
                self.driveCards[provider]?.updateQrState(
                    active: true,
                    loading: false,
                    qrImage: img,
                    statusText: (autoOpenNativeApp && !deepLinks.isEmpty)
                        ? "正在唤起 \(provider.displayName) App，授权确认后返回 Marco Movie 即自动完成"
                        : hint,
                    canOpenApp: !deepLinks.isEmpty
                )

                if autoOpenNativeApp && !deepLinks.isEmpty {
                    self.openNativeDriveAppForActiveQr()
                }

                for _ in 0..<75 {
                    try? await Task.sleep(nanoseconds: 2_500_000_000)
                    guard !Task.isCancelled, self.activeQrProvider == provider, self.activeQrSession?.token == session.token else { return }
                    let poll: NetdiskPollResult
                    if provider == .uc && resolvedUcMode == .tvToken {
                        do {
                            poll = try await self.store.netdiskService.pollUcTvQrSession(session)
                        } catch {
                            poll = NetdiskPollResult(state: .error, message: "TV 扫码状态检查失败：\(error.localizedDescription)")
                        }
                    } else {
                        poll = await self.store.netdiskService.pollQrSession(session)
                    }
                    guard !Task.isCancelled, self.activeQrProvider == provider, self.activeQrSession?.token == session.token else { return }

                    let shouldStop = self.applyQrPollResult(poll, for: provider, session: session, canOpenApp: !deepLinks.isEmpty)
                    if shouldStop {
                        return
                    }
                }
            } catch {
                guard !Task.isCancelled, self.activeQrProvider == provider else { return }
                self.driveCards[provider]?.updateQrState(
                    active: true,
                    loading: false,
                    qrImage: nil,
                    statusText: "二维码获取失败：\(error.localizedDescription)",
                    canOpenApp: false
                )
            }
        }
    }

    /// Immediately executes an out-of-band QR status poll when Marco Movie returns to foreground,
    /// avoiding any 2.5s sleep latency after returning from a native netdisk app authorization flow.
    public func pollActiveQrSessionNow() {
        guard let provider = activeQrProvider,
              let session = activeQrSession,
              !isImmediateQrPollInFlight
        else {
            return
        }
        isImmediateQrPollInFlight = true
        let modeForPoll = activeUcQrMode
        let isDataImageQr = session.qrUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .hasPrefix("data:image/")
        let isPad = traitCollection.userInterfaceIdiom == .pad
        let canOpenApp = isDataImageQr
            ? false
            : !NetdiskService.buildNativeAppDeepLinks(
                driveKey: provider.rawValue,
                qrContent: session.qrUrl,
                isTablet: isPad
            ).isEmpty

        immediateQrPollTask?.cancel()
        immediateQrPollTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer { self.isImmediateQrPollInFlight = false }
            let poll: NetdiskPollResult
            if provider == .uc && modeForPoll == .tvToken {
                do {
                    poll = try await self.store.netdiskService.pollUcTvQrSession(session)
                } catch {
                    poll = NetdiskPollResult(state: .error, message: "TV 扫码状态检查失败：\(error.localizedDescription)")
                }
            } else {
                poll = await self.store.netdiskService.pollQrSession(session)
            }
            guard !Task.isCancelled,
                  self.activeQrProvider == provider,
                  self.activeQrSession?.token == session.token
            else {
                return
            }
            _ = self.applyQrPollResult(poll, for: provider, session: session, canOpenApp: canOpenApp)
        }
    }

    /// Processes a poll result for an active QR/App auth session. Returns `true` when polling should terminate.
    @discardableResult
    private func applyQrPollResult(
        _ poll: NetdiskPollResult,
        for provider: NetdiskProvider,
        session: NetdiskQrSession,
        canOpenApp: Bool
    ) -> Bool {
        guard activeQrProvider == provider, activeQrSession?.token == session.token else {
            return true
        }
        driveCards[provider]?.updateQrState(
            active: true,
            loading: false,
            qrImage: activeQrImage,
            statusText: poll.message,
            canOpenApp: canOpenApp
        )

        if poll.state == .confirmed && !poll.credential.isEmpty {
            do {
                let credentialToStore: String
                let feedbackText: String
                if provider == .uc {
                    let existingRaw = store.storage.netdiskCredential(for: "uc")
                    if activeUcQrMode == .tvToken {
                        let parsed = NetdiskService.parseUcDualCredential(poll.credential)
                        credentialToStore = NetdiskService.mergeUcDualCredential(
                            existing: existingRaw,
                            tvAccessToken: parsed.tvAccessToken.isEmpty ? nil : parsed.tvAccessToken,
                            tvRefreshToken: parsed.tvRefreshToken.isEmpty ? nil : parsed.tvRefreshToken,
                            tvDeviceId: parsed.tvDeviceId.isEmpty ? nil : parsed.tvDeviceId,
                            tvExpiresAtMs: parsed.tvExpiresAtMs > 0 ? parsed.tvExpiresAtMs : nil,
                            tvRawTokenJson: parsed.tvRawTokenJson.isEmpty ? nil : parsed.tvRawTokenJson
                        )
                        let afterDual = NetdiskService.parseUcDualCredential(credentialToStore)
                        feedbackText = afterDual.isDualReady
                            ? "UC TV 原画 Token 已保存，双凭据原画已就绪（免会员满速原画）"
                            : "UC TV 原画 Token 已保存，可继续扫码①网页 Cookie 支持分享转存"
                    } else {
                        let normalized = NetdiskSessionValidator.normalizeCredential(
                            driveKey: provider.rawValue,
                            rawCredential: poll.credential
                        )
                        credentialToStore = NetdiskService.mergeUcDualCredential(
                            existing: existingRaw,
                            pcCookie: normalized
                        )
                        let afterDual = NetdiskService.parseUcDualCredential(credentialToStore)
                        feedbackText = afterDual.isDualReady
                            ? "UC 网页 Cookie 已更新，双凭据原画已就绪（免会员满速原画）"
                            : "UC 网页 Cookie 授权成功，可继续点击「扫码② TV原画」解锁免会员满速原画"
                    }
                } else {
                    credentialToStore = NetdiskSessionValidator.normalizeCredential(
                        driveKey: provider.rawValue,
                        rawCredential: poll.credential
                    )
                    feedbackText = "\(provider.displayName)授权成功，凭证已安全存入钥匙串并同步至全部订阅源"
                }

                try store.storage.setNetdiskCredential(credentialToStore, for: provider.rawValue)
                MarcoHaptics.success()
                feedbackByProvider[provider] = (feedbackText, false)
                cancelActiveQr()
                syncAllCredentialsAfterMutation(receiptPrefix: "\(provider.displayName)授权成功")
                if autoOpenBrowserOnLogin, !didAutoOpenBrowserAfterLogin, initialDriveFilter == provider {
                    didAutoOpenBrowserAfterLogin = true
                    openDriveBrowser(for: provider)
                }
            } catch {
                feedbackByProvider[provider] = ("凭据保存失败：\(error.localizedDescription)", true)
                refreshCard(for: provider)
            }
            return true
        }
        if poll.state == .expired {
            qrPollTask?.cancel()
            qrPollTask = nil
            return true
        }
        return false
    }

    private func cancelActiveQr() {
        qrPollTask?.cancel()
        qrPollTask = nil
        immediateQrPollTask?.cancel()
        immediateQrPollTask = nil
        isImmediateQrPollInFlight = false
        if let prev = activeQrProvider {
            driveCards[prev]?.updateQrState(active: false, loading: false, qrImage: nil, statusText: "", canOpenApp: false)
        }
        activeQrProvider = nil
        activeUcQrMode = .pcCookie
        activeQrSession = nil
        activeQrImage = nil
    }

    private func openNativeDriveAppForActiveQr() {
        guard let provider = activeQrProvider, let session = activeQrSession else { return }
        let isPad = traitCollection.userInterfaceIdiom == .pad
        let links = NetdiskService.buildNativeAppDeepLinks(
            driveKey: provider.rawValue,
            qrContent: session.qrUrl,
            isTablet: isPad
        )
        openFirstSupportedDeepLink(links)
    }

    private func openFirstSupportedDeepLink(_ links: [String]) {
        for raw in links {
            if let url = URL(string: raw), UIApplication.shared.canOpenURL(url) {
                UIApplication.shared.open(url)
                return
            }
        }
        if let first = links.first, let url = URL(string: first) {
            UIApplication.shared.open(url)
        }
    }

    private func shareActiveQrImage(from anchor: UIView) {
        guard let img = activeQrImage else { return }
        let activity = UIActivityViewController(activityItems: [img], applicationActivities: nil)
        if let pop = activity.popoverPresentationController {
            pop.sourceView = anchor
            pop.sourceRect = anchor.bounds
        }
        present(activity, animated: true)
    }

    private func saveManualCredential(_ rawInput: String, for provider: NetdiskProvider) {
        let trimmed = rawInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            feedbackByProvider[provider] = ("请输入有效的 Cookie 或 Refresh Token", true)
            refreshCard(for: provider)
            return
        }

        driveCards[provider]?.setSavingManual(true)
        Task { [weak self] in
            guard let self = self else { return }
            defer { self.driveCards[provider]?.setSavingManual(false) }

            do {
                let credentialToStore: String
                if provider == .uc {
                    let existingRaw = self.store.storage.netdiskCredential(for: "uc")
                    let incomingDual = NetdiskService.parseUcDualCredential(trimmed)
                    if incomingDual.hasTvToken {
                        credentialToStore = NetdiskService.mergeUcDualCredential(
                            existing: existingRaw,
                            pcCookie: incomingDual.hasPcCookie ? incomingDual.pcCookie : nil,
                            tvAccessToken: incomingDual.tvAccessToken.isEmpty ? nil : incomingDual.tvAccessToken,
                            tvRefreshToken: incomingDual.tvRefreshToken.isEmpty ? nil : incomingDual.tvRefreshToken,
                            tvDeviceId: incomingDual.tvDeviceId.isEmpty ? nil : incomingDual.tvDeviceId,
                            tvExpiresAtMs: incomingDual.tvExpiresAtMs > 0 ? incomingDual.tvExpiresAtMs : nil,
                            tvRawTokenJson: incomingDual.tvRawTokenJson.isEmpty ? nil : incomingDual.tvRawTokenJson
                        )
                    } else {
                        let normalized = NetdiskSessionValidator.normalizeCredential(
                            driveKey: provider.rawValue,
                            rawCredential: trimmed
                        )
                        guard NetdiskSessionValidator.isUsable(driveKey: provider.rawValue, credential: normalized) else {
                            throw MarcoError.invalidFormat("凭据格式不符合 \(provider.displayName) 要求，请检查后重试")
                        }
                        credentialToStore = NetdiskService.mergeUcDualCredential(
                            existing: existingRaw,
                            pcCookie: normalized
                        )
                    }
                } else {
                    var normalized = NetdiskSessionValidator.normalizeCredential(
                        driveKey: provider.rawValue,
                        rawCredential: trimmed
                    )
                    if provider == .quark {
                        normalized = try await self.store.netdiskService.validateQuarkSessionCookie(normalized)
                    } else if !NetdiskSessionValidator.isUsable(driveKey: provider.rawValue, credential: normalized) {
                        throw MarcoError.invalidFormat("凭据格式不符合 \(provider.displayName) 要求，请检查后重试")
                    }
                    credentialToStore = normalized
                }
                try self.store.storage.setNetdiskCredential(credentialToStore, for: provider.rawValue)
                MarcoHaptics.success()
                self.feedbackByProvider[provider] = ("验证通过并已加密保存，已同步至全部订阅源", false)
                self.syncAllCredentialsAfterMutation()
                if self.autoOpenBrowserOnLogin, !self.didAutoOpenBrowserAfterLogin, self.initialDriveFilter == provider {
                    self.didAutoOpenBrowserAfterLogin = true
                    self.openDriveBrowser(for: provider)
                }
            } catch {
                MarcoHaptics.error()
                self.feedbackByProvider[provider] = (error.localizedDescription, true)
                self.refreshCard(for: provider)
            }
        }
    }

    private func openDriveBrowser(for provider: NetdiskProvider) {
        let browser = NetdiskAndMediaBrowserViewController(
            mode: .personalNetdisk(
                provider: provider,
                folderId: provider.rootFolderId,
                driveId: "",
                title: provider.displayName
            )
        )
        if let nav = navigationController {
            nav.pushViewController(browser, animated: true)
        } else {
            MarcoModalPresenter.present(
                browser,
                from: self,
                options: MarcoModalOptions(detents: [.large], wrapInNavigationController: true)
            )
        }
    }

    private func confirmLogout(for provider: NetdiskProvider) {
        let alert = UIAlertController(
            title: "退出 \(provider.displayName)",
            message: "将从本机 Keychain 清除该网盘的授权凭证，确认退出？",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "退出登录", style: .destructive) { [weak self] _ in
            guard let self = self else { return }
            if self.activeQrProvider == provider {
                self.cancelActiveQr()
            }
            try? self.store.storage.removeNetdiskCredential(for: provider.rawValue)
            self.feedbackByProvider[provider] = ("已清除本地授权凭证并刷新订阅源配置", false)
            self.syncAllCredentialsAfterMutation()
        })
        present(alert, animated: true)
    }

    @discardableResult
    private func syncAllCredentialsAfterMutation(receiptPrefix: String? = nil) -> NetdiskSyncAuditReport {
        let report = store.syncAllNetdiskCredentials()
        let receipt = formatSyncReceipt(report)
        let bannerText = (receiptPrefix?.isEmpty == false) ? "\(receiptPrefix!) · \(receipt)" : receipt
        showSyncReceiptBanner(bannerText)
        return report
    }
}

// MARK: - Per-Source Config Center Detail View Controller (各订阅源独立配置中心)

/// Dedicated configuration & Cookie-sync verification screen for a single source-bundled
/// Config Center (e.g. `配置中心`, `csp_Wexconfig`, `csp_Config`, `csp_MyDrive`, CatPaw
/// `/api/baseset`, Python/JS `config_center`). Replaces the erroneous drama detail route
/// and lets users inspect whether every netdisk Cookie has synced to this source, trigger
/// immediate sync, jump directly to any drive's login panel, and interact with this source's
/// own config center items natively.
public final class SourceConfigCenterDetailViewController: UIViewController {
    private let store: AppStateStore
    private var site: CmsSite

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private var contentLeadingConstraint: NSLayoutConstraint?
    private var contentTrailingConstraint: NSLayoutConstraint?

    // 1. Source Overview & Sync CTA Card (high-contrast opaque cardSurface)
    private let headerCard = UIView()
    private let titleLabel = UILabel()
    private let badgeRow = UIStackView()
    private let kindBadgeLabel = UILabel()
    private let syncStatusBadgeLabel = UILabel()
    private let subscriptionLabel = UILabel()
    private let mechanismLabel = UILabel()
    private let apiLabel = UILabel()
    private let syncSourceButton = UIButton(type: .system)
    private let openGlobalNetdiskButton = UIButton(type: .system)
    private let syncReceiptBanner = UIView()
    private let syncReceiptLabel = UILabel()

    // 2. Per-Source Netdisk Cookie Sync Matrix (11 Drives)
    private let matrixCard = UIView()
    private let matrixTitleLabel = UILabel()
    private let matrixSubtitleLabel = UILabel()
    private let matrixStack = UIStackView()

    // 3. Source's Own Live Config Center Items
    private let liveItemsCard = UIView()
    private let liveItemsTitleLabel = UILabel()
    private let liveItemsRefreshButton = UIButton(type: .system)
    private let liveItemsSpinner = UIActivityIndicatorView(style: .medium)
    private let liveItemsStatusLabel = UILabel()
    private let liveItemsStack = UIStackView()

    // 4. Sandbox & Effective `ext` Verification Card
    private let diagnosticsCard = UIView()
    private let sandboxFilesLabel = UILabel()
    private let extPreviewLabel = UILabel()
    private let copyExtButton = UIButton(type: .system)

    private var currentStatus: SourceConfigCenterStatus?
    private var liveItems: [CmsVideo] = []
    private var liveLoadTask: Task<Void, Never>?
    private var auditLoadTask: Task<Void, Never>?
    private var auditLoadGeneration: UInt64 = 0
    private var hasAppearedOnce = false

    public init(store: AppStateStore = .shared, site: CmsSite) {
        self.store = store
        self.site = site
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        auditLoadTask?.cancel()
        liveLoadTask?.cancel()
        NotificationCenter.default.removeObserver(self)
    }

    /// Presents or pushes the dedicated per-source Config Center cleanly from any screen.
    public static func presentOrPush(
        from presenter: UIViewController,
        store: AppStateStore = .shared,
        site: CmsSite
    ) {
        let vc = SourceConfigCenterDetailViewController(store: store, site: site)
        if let nav = presenter.navigationController {
            nav.pushViewController(vc, animated: true)
            return
        }
        vc.navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "完成",
            style: .done,
            target: vc,
            action: #selector(closeSheetTapped)
        )
        let options = MarcoModalOptions(
            detents: [.large],
            preferredFormSheetSize: CGSize(width: 580, height: 680),
            prefersGrabberVisible: true,
            wrapInNavigationController: true
        )
        MarcoModalPresenter.present(vc, from: presenter, options: options)
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.title = site.name.isEmpty ? "源配置中心" : site.name
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = MarcoColors.canvasBackground

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "全部网盘",
            style: .plain,
            target: self,
            action: #selector(openGlobalConfigCenterTapped)
        )

        setupLayout()
        buildHeaderCard()
        buildCookieMatrixCard()
        buildLiveItemsCard()
        buildDiagnosticsCard()
        titleLabel.text = site.name.isEmpty ? "源配置中心" : site.name
        apiLabel.text = "API：\(site.api.isEmpty ? site.key : site.api)"
        refreshAuditUI()
        loadLiveSourceConfigItems()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleStateChanged),
            name: .marcoStateDidChange,
            object: nil
        )
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if hasAppearedOnce {
            refreshAuditUI()
        } else {
            hasAppearedOnce = true
        }
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateHorizontalMargins()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard isViewLoaded else { return }
        if previousTraitCollection?.horizontalSizeClass != traitCollection.horizontalSizeClass {
            updateHorizontalMargins()
        }
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            headerCard.applyHairlineBorder(color: MarcoColors.hairlineBorder)
            openGlobalNetdiskButton.applyHairlineBorder(color: MarcoColors.hairlineBorder)
            matrixCard.applyHairlineBorder(color: MarcoColors.hairlineBorder)
            liveItemsCard.applyHairlineBorder(color: MarcoColors.hairlineBorder)
            diagnosticsCard.applyHairlineBorder(color: MarcoColors.hairlineBorder)
            syncReceiptBanner.applyHairlineBorder(color: MarcoColors.success.withAlphaComponent(0.36))
            if let status = currentStatus {
                applyAuditStatus(status)
            }
            renderLiveItems()
        }
    }

    @objc private func closeSheetTapped() {
        auditLoadTask?.cancel()
        liveLoadTask?.cancel()
        dismiss(animated: true)
    }

    @objc private func handleStateChanged() {
        refreshAuditUI()
    }

    private func updateHorizontalMargins() {
        let width = view.bounds.width
        guard width > 0 else { return }
        let sideMargin: CGFloat
        if width > 860 {
            sideMargin = max(24, floor((width - 720) * 0.5))
        } else {
            sideMargin = traitCollection.horizontalSizeClass == .regular ? 24 : 16
        }
        if contentLeadingConstraint?.constant != sideMargin {
            contentLeadingConstraint?.constant = sideMargin
            contentTrailingConstraint?.constant = -sideMargin
        }
    }

    // MARK: - View Construction

    private func setupLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        scrollView.contentInset.bottom = 28
        scrollView.verticalScrollIndicatorInsets.bottom = 28
        view.addSubview(scrollView)

        contentStack.translatesAutoresizingMaskIntoConstraints = false
        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.alignment = .fill
        scrollView.addSubview(contentStack)

        let guide = view.safeAreaLayoutGuide
        let initialMargin: CGFloat = traitCollection.horizontalSizeClass == .regular ? 24 : 16
        let leadingC = contentStack.leadingAnchor.constraint(
            equalTo: scrollView.contentLayoutGuide.leadingAnchor,
            constant: initialMargin
        )
        let trailingC = contentStack.trailingAnchor.constraint(
            equalTo: scrollView.contentLayoutGuide.trailingAnchor,
            constant: -initialMargin
        )
        contentLeadingConstraint = leadingC
        contentTrailingConstraint = trailingC

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: guide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 14),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -24),
            leadingC,
            trailingC,
        ])
    }

    private func buildHeaderCard() {
        headerCard.translatesAutoresizingMaskIntoConstraints = false
        headerCard.accessibilityIdentifier = "marco.source_config_center.header_card"
        headerCard.backgroundColor = MarcoColors.cardSurface
        headerCard.applyContinuousCorners(MarcoRadii.card)
        headerCard.applyHairlineBorder(color: MarcoColors.hairlineBorder)
        contentStack.addArrangedSubview(headerCard)

        let vStack = UIStackView()
        vStack.translatesAutoresizingMaskIntoConstraints = false
        vStack.axis = .vertical
        vStack.spacing = 9
        headerCard.addSubview(vStack)

        titleLabel.font = MarcoTypography.sectionHeader
        titleLabel.textColor = MarcoColors.primaryText
        titleLabel.numberOfLines = 2

        badgeRow.axis = .horizontal
        badgeRow.alignment = .center
        badgeRow.spacing = 8

        kindBadgeLabel.font = UIFont.systemFont(ofSize: 11.5, weight: .semibold)
        kindBadgeLabel.textColor = MarcoColors.accentTint
        kindBadgeLabel.backgroundColor = MarcoColors.accentTint.withAlphaComponent(0.14)
        kindBadgeLabel.layer.cornerRadius = 7
        kindBadgeLabel.clipsToBounds = true
        kindBadgeLabel.setContentHuggingPriority(.required, for: .horizontal)

        syncStatusBadgeLabel.font = UIFont.systemFont(ofSize: 11.5, weight: .semibold)
        syncStatusBadgeLabel.layer.cornerRadius = 7
        syncStatusBadgeLabel.clipsToBounds = true
        syncStatusBadgeLabel.setContentHuggingPriority(.required, for: .horizontal)

        let badgeSpacer = UIView()
        badgeSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        badgeRow.addArrangedSubview(kindBadgeLabel)
        badgeRow.addArrangedSubview(syncStatusBadgeLabel)
        badgeRow.addArrangedSubview(badgeSpacer)

        subscriptionLabel.font = MarcoTypography.cardSubtitle
        subscriptionLabel.textColor = MarcoColors.primaryText
        subscriptionLabel.numberOfLines = 0

        mechanismLabel.font = MarcoTypography.caption
        mechanismLabel.textColor = ConfigCenterViewController.highContrastBodyInk
        mechanismLabel.numberOfLines = 0

        apiLabel.font = UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        apiLabel.textColor = ConfigCenterViewController.highContrastBodyInk
        apiLabel.numberOfLines = 2
        apiLabel.lineBreakMode = .byTruncatingMiddle

        syncSourceButton.translatesAutoresizingMaskIntoConstraints = false
        syncSourceButton.accessibilityIdentifier = "marco.source_config_center.sync_button"
        syncSourceButton.setTitle(" 立即同步网盘 Cookie 到此源", for: .normal)
        syncSourceButton.setTitleColor(.white, for: .normal)
        syncSourceButton.tintColor = .white
        syncSourceButton.titleLabel?.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        syncSourceButton.setImage(
            MarcoSymbols.image("arrow.triangle.2.circlepath", pointSize: 14, weight: .semibold, hierarchicalColor: .white),
            for: .normal
        )
        syncSourceButton.backgroundColor = MarcoColors.accentTint
        syncSourceButton.applyContinuousCorners(11)
        syncSourceButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
        syncSourceButton.heightAnchor.constraint(equalToConstant: 42).isActive = true
        syncSourceButton.addTarget(self, action: #selector(syncThisSourceTapped), for: .touchUpInside)

        openGlobalNetdiskButton.translatesAutoresizingMaskIntoConstraints = false
        openGlobalNetdiskButton.setTitle(" 前往网盘登录与扫码授权中心", for: .normal)
        openGlobalNetdiskButton.setTitleColor(MarcoColors.primaryText, for: .normal)
        openGlobalNetdiskButton.tintColor = MarcoColors.primaryText
        openGlobalNetdiskButton.titleLabel?.font = UIFont.systemFont(ofSize: 13.5, weight: .semibold)
        openGlobalNetdiskButton.setImage(
            MarcoSymbols.image("externaldrive.fill.badge.icloud", pointSize: 13.5, weight: .semibold, hierarchicalColor: MarcoColors.accentTint),
            for: .normal
        )
        openGlobalNetdiskButton.backgroundColor = ConfigCenterViewController.secondaryPillFillColor
        openGlobalNetdiskButton.applyContinuousCorners(11)
        openGlobalNetdiskButton.applyHairlineBorder(color: MarcoColors.hairlineBorder)
        openGlobalNetdiskButton.contentEdgeInsets = UIEdgeInsets(top: 9, left: 14, bottom: 9, right: 14)
        openGlobalNetdiskButton.heightAnchor.constraint(equalToConstant: 38).isActive = true
        openGlobalNetdiskButton.addTarget(self, action: #selector(openGlobalConfigCenterTapped), for: .touchUpInside)

        syncReceiptBanner.translatesAutoresizingMaskIntoConstraints = false
        syncReceiptBanner.backgroundColor = MarcoColors.success.withAlphaComponent(0.13)
        syncReceiptBanner.applyContinuousCorners(10)
        syncReceiptBanner.applyHairlineBorder(color: MarcoColors.success.withAlphaComponent(0.36))
        syncReceiptBanner.isHidden = true

        syncReceiptLabel.translatesAutoresizingMaskIntoConstraints = false
        syncReceiptLabel.font = MarcoTypography.caption
        syncReceiptLabel.textColor = MarcoColors.primaryText
        syncReceiptLabel.numberOfLines = 0
        syncReceiptBanner.addSubview(syncReceiptLabel)

        NSLayoutConstraint.activate([
            syncReceiptLabel.topAnchor.constraint(equalTo: syncReceiptBanner.topAnchor, constant: 8),
            syncReceiptLabel.leadingAnchor.constraint(equalTo: syncReceiptBanner.leadingAnchor, constant: 10),
            syncReceiptLabel.trailingAnchor.constraint(equalTo: syncReceiptBanner.trailingAnchor, constant: -10),
            syncReceiptLabel.bottomAnchor.constraint(equalTo: syncReceiptBanner.bottomAnchor, constant: -8),
        ])

        vStack.addArrangedSubview(titleLabel)
        vStack.addArrangedSubview(badgeRow)
        vStack.addArrangedSubview(subscriptionLabel)
        vStack.addArrangedSubview(mechanismLabel)
        vStack.addArrangedSubview(apiLabel)
        vStack.addArrangedSubview(syncSourceButton)
        vStack.addArrangedSubview(openGlobalNetdiskButton)
        vStack.addArrangedSubview(syncReceiptBanner)

        NSLayoutConstraint.activate([
            vStack.topAnchor.constraint(equalTo: headerCard.topAnchor, constant: 14),
            vStack.leadingAnchor.constraint(equalTo: headerCard.leadingAnchor, constant: 14),
            vStack.trailingAnchor.constraint(equalTo: headerCard.trailingAnchor, constant: -14),
            vStack.bottomAnchor.constraint(equalTo: headerCard.bottomAnchor, constant: -14),
        ])
    }

    private func buildCookieMatrixCard() {
        matrixCard.translatesAutoresizingMaskIntoConstraints = false
        matrixCard.accessibilityIdentifier = "marco.source_config_center.cookie_matrix"
        matrixCard.backgroundColor = MarcoColors.cardSurface
        matrixCard.applyContinuousCorners(MarcoRadii.card)
        matrixCard.applyHairlineBorder(color: MarcoColors.hairlineBorder)
        contentStack.addArrangedSubview(matrixCard)

        let outer = UIStackView()
        outer.translatesAutoresizingMaskIntoConstraints = false
        outer.axis = .vertical
        outer.spacing = 10
        matrixCard.addSubview(outer)

        matrixTitleLabel.font = MarcoTypography.cardTitle
        matrixTitleLabel.textColor = MarcoColors.primaryText
        matrixTitleLabel.text = "各网盘 Cookie 同步核验（11 大网盘）"

        matrixSubtitleLabel.font = MarcoTypography.caption
        matrixSubtitleLabel.textColor = MarcoColors.secondaryText
        matrixSubtitleLabel.numberOfLines = 0
        matrixSubtitleLabel.text = "点击任意网盘可直接前往登录 / 更新 Cookie，返回后自动重新核验此源同步状态"

        matrixStack.axis = .vertical
        matrixStack.spacing = 7
        matrixStack.alignment = .fill

        outer.addArrangedSubview(matrixTitleLabel)
        outer.addArrangedSubview(matrixSubtitleLabel)
        outer.addArrangedSubview(matrixStack)

        NSLayoutConstraint.activate([
            outer.topAnchor.constraint(equalTo: matrixCard.topAnchor, constant: 14),
            outer.leadingAnchor.constraint(equalTo: matrixCard.leadingAnchor, constant: 14),
            outer.trailingAnchor.constraint(equalTo: matrixCard.trailingAnchor, constant: -14),
            outer.bottomAnchor.constraint(equalTo: matrixCard.bottomAnchor, constant: -14),
        ])
    }

    private func buildLiveItemsCard() {
        liveItemsCard.translatesAutoresizingMaskIntoConstraints = false
        liveItemsCard.accessibilityIdentifier = "marco.source_config_center.live_items"
        liveItemsCard.backgroundColor = MarcoColors.cardSurface
        liveItemsCard.applyContinuousCorners(MarcoRadii.card)
        liveItemsCard.applyHairlineBorder(color: MarcoColors.hairlineBorder)
        contentStack.addArrangedSubview(liveItemsCard)

        let outer = UIStackView()
        outer.translatesAutoresizingMaskIntoConstraints = false
        outer.axis = .vertical
        outer.spacing = 10
        liveItemsCard.addSubview(outer)

        let headerRow = UIStackView()
        headerRow.axis = .horizontal
        headerRow.alignment = .center
        headerRow.spacing = 8

        liveItemsTitleLabel.font = MarcoTypography.cardTitle
        liveItemsTitleLabel.textColor = MarcoColors.primaryText
        liveItemsTitleLabel.text = "此源自带配置项"

        liveItemsSpinner.hidesWhenStopped = true

        liveItemsRefreshButton.setTitle("刷新", for: .normal)
        liveItemsRefreshButton.titleLabel?.font = UIFont.systemFont(ofSize: 12.5, weight: .semibold)
        liveItemsRefreshButton.setTitleColor(MarcoColors.accentTint, for: .normal)
        liveItemsRefreshButton.setContentHuggingPriority(.required, for: .horizontal)
        liveItemsRefreshButton.addTarget(self, action: #selector(refreshLiveItemsTapped), for: .touchUpInside)

        headerRow.addArrangedSubview(liveItemsTitleLabel)
        headerRow.addArrangedSubview(liveItemsSpinner)
        headerRow.addArrangedSubview(liveItemsRefreshButton)

        liveItemsStatusLabel.font = MarcoTypography.caption
        liveItemsStatusLabel.textColor = MarcoColors.secondaryText
        liveItemsStatusLabel.numberOfLines = 0
        liveItemsStatusLabel.text = "正在读取该源的配置中心菜单项…"

        liveItemsStack.axis = .vertical
        liveItemsStack.spacing = 7
        liveItemsStack.alignment = .fill

        outer.addArrangedSubview(headerRow)
        outer.addArrangedSubview(liveItemsStatusLabel)
        outer.addArrangedSubview(liveItemsStack)

        NSLayoutConstraint.activate([
            outer.topAnchor.constraint(equalTo: liveItemsCard.topAnchor, constant: 14),
            outer.leadingAnchor.constraint(equalTo: liveItemsCard.leadingAnchor, constant: 14),
            outer.trailingAnchor.constraint(equalTo: liveItemsCard.trailingAnchor, constant: -14),
            outer.bottomAnchor.constraint(equalTo: liveItemsCard.bottomAnchor, constant: -14),
        ])
    }

    private func buildDiagnosticsCard() {
        diagnosticsCard.translatesAutoresizingMaskIntoConstraints = false
        diagnosticsCard.backgroundColor = MarcoColors.cardSurface
        diagnosticsCard.applyContinuousCorners(MarcoRadii.card)
        diagnosticsCard.applyHairlineBorder(color: MarcoColors.hairlineBorder)
        contentStack.addArrangedSubview(diagnosticsCard)

        let outer = UIStackView()
        outer.translatesAutoresizingMaskIntoConstraints = false
        outer.axis = .vertical
        outer.spacing = 9
        diagnosticsCard.addSubview(outer)

        let titleRow = UIStackView()
        titleRow.axis = .horizontal
        titleRow.alignment = .center
        titleRow.spacing = 8

        let diagTitle = UILabel()
        diagTitle.font = MarcoTypography.cardTitle
        diagTitle.textColor = MarcoColors.primaryText
        diagTitle.text = "沙盒配置与注入参数核验"

        copyExtButton.setTitle("复制脱敏预览", for: .normal)
        copyExtButton.titleLabel?.font = UIFont.systemFont(ofSize: 12, weight: .semibold)
        copyExtButton.setTitleColor(MarcoColors.accentTint, for: .normal)
        copyExtButton.setContentHuggingPriority(.required, for: .horizontal)
        copyExtButton.addTarget(self, action: #selector(copyExtPreviewTapped), for: .touchUpInside)

        titleRow.addArrangedSubview(diagTitle)
        titleRow.addArrangedSubview(copyExtButton)

        sandboxFilesLabel.font = MarcoTypography.caption
        sandboxFilesLabel.textColor = MarcoColors.secondaryText
        sandboxFilesLabel.numberOfLines = 0

        let previewBox = UIView()
        previewBox.backgroundColor = MarcoColors.subtleFill
        previewBox.applyContinuousCorners(10)

        extPreviewLabel.translatesAutoresizingMaskIntoConstraints = false
        extPreviewLabel.font = UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        extPreviewLabel.textColor = MarcoColors.primaryText
        extPreviewLabel.numberOfLines = 0
        previewBox.addSubview(extPreviewLabel)

        NSLayoutConstraint.activate([
            extPreviewLabel.topAnchor.constraint(equalTo: previewBox.topAnchor, constant: 10),
            extPreviewLabel.leadingAnchor.constraint(equalTo: previewBox.leadingAnchor, constant: 10),
            extPreviewLabel.trailingAnchor.constraint(equalTo: previewBox.trailingAnchor, constant: -10),
            extPreviewLabel.bottomAnchor.constraint(equalTo: previewBox.bottomAnchor, constant: -10),
        ])

        outer.addArrangedSubview(titleRow)
        outer.addArrangedSubview(sandboxFilesLabel)
        outer.addArrangedSubview(previewBox)

        NSLayoutConstraint.activate([
            outer.topAnchor.constraint(equalTo: diagnosticsCard.topAnchor, constant: 14),
            outer.leadingAnchor.constraint(equalTo: diagnosticsCard.leadingAnchor, constant: 14),
            outer.trailingAnchor.constraint(equalTo: diagnosticsCard.trailingAnchor, constant: -14),
            outer.bottomAnchor.constraint(equalTo: diagnosticsCard.bottomAnchor, constant: -14),
        ])
    }

    // MARK: - Refresh Audit & Live Items

    private func refreshAuditUI() {
        auditLoadTask?.cancel()
        auditLoadGeneration &+= 1
        let generation = auditLoadGeneration

        // Re-resolve latest site definition from merged config so injected `ext` reflects recent syncs
        if let latest = store.config.sites.first(where: { $0.key == site.key }) {
            site = latest
        }
        let targetSite = site
        let subs = store.storage.subscriptions()
        let storageRef = store.storage

        auditLoadTask = Task { @MainActor [weak self] in
            let status = await Task.detached(priority: .userInitiated) {
                NetdiskCredentialSyncBridge.inspectSourceConfigCenter(
                    targetSite,
                    subscriptions: subs,
                    storage: storageRef
                )
            }.value
            guard let self = self, !Task.isCancelled, self.auditLoadGeneration == generation else { return }
            self.applyAuditStatus(status)
        }
    }

    @discardableResult
    private func refreshAuditUIAndWait() async -> SourceConfigCenterStatus? {
        auditLoadTask?.cancel()
        auditLoadGeneration &+= 1
        let generation = auditLoadGeneration

        if let latest = store.config.sites.first(where: { $0.key == site.key }) {
            site = latest
        }
        let targetSite = site
        let subs = store.storage.subscriptions()
        let storageRef = store.storage

        let status = await Task.detached(priority: .userInitiated) {
            NetdiskCredentialSyncBridge.inspectSourceConfigCenter(
                targetSite,
                subscriptions: subs,
                storage: storageRef
            )
        }.value
        guard !Task.isCancelled else { return nil }
        if auditLoadGeneration == generation {
            applyAuditStatus(status)
            return status
        }
        if let latestTask = auditLoadTask {
            await latestTask.value
        }
        return currentStatus ?? status
    }

    private func applyAuditStatus(_ status: SourceConfigCenterStatus) {
        currentStatus = status

        titleLabel.text = status.site.name.isEmpty ? status.kind.displayTitle : status.site.name
        kindBadgeLabel.text = "  \(status.kind.badgeTitle)  "
        let (pillText, pillFg, pillBg) = ConfigCenterViewController.syncSummaryPillStyle(for: status)
        syncStatusBadgeLabel.text = "  \(pillText)  "
        syncStatusBadgeLabel.textColor = pillFg
        syncStatusBadgeLabel.backgroundColor = pillBg

        subscriptionLabel.text = "所属订阅：\(status.subscriptionName) · \(status.kind.displayTitle)"
        mechanismLabel.text = "同步链路：\(status.syncMechanismSummary)"
        apiLabel.text = "API：\(status.site.api.isEmpty ? status.site.key : status.site.api)"

        // Populate 11-drive Cookie matrix (logged-in / synced drives first for instant readability)
        for sub in matrixStack.arrangedSubviews {
            matrixStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        let sortedEntries = status.driveEntries.sorted { lhs, rhs in
            let lScore = lhs.isLoggedInGlobally ? 2 : (lhs.isSyncedToSource ? 1 : 0)
            let rScore = rhs.isLoggedInGlobally ? 2 : (rhs.isSyncedToSource ? 1 : 0)
            if lScore != rScore { return lScore > rScore }
            return false
        }
        for entry in sortedEntries {
            matrixStack.addArrangedSubview(makeDriveSyncRow(entry))
        }

        if status.verifiedSandboxFiles.isEmpty {
            sandboxFilesLabel.text = "已核验沙盒文件：暂未检测到已写入的沙盒配置文件（点击上方「立即同步网盘 Cookie 到此源」可写入）"
        } else {
            sandboxFilesLabel.text = "已核验沙盒文件：\(status.verifiedSandboxFiles.joined(separator: " · "))"
        }
        extPreviewLabel.text = status.maskedExtPreview
    }

    private func makeDriveSyncRow(_ entry: SourceDriveCookieSyncEntry) -> UIControl {
        let row = UIControl()
        row.translatesAutoresizingMaskIntoConstraints = false
        row.backgroundColor = MarcoColors.subtleFill
        row.applyContinuousCorners(11)
        row.applyHairlineBorder(color: MarcoColors.hairlineBorder)

        let hStack = UIStackView()
        hStack.translatesAutoresizingMaskIntoConstraints = false
        hStack.axis = .horizontal
        hStack.alignment = .center
        hStack.spacing = 10
        hStack.isUserInteractionEnabled = false
        row.addSubview(hStack)

        let brand = NetdiskBrandStyle.style(for: entry.provider)
        let dot = UIView()
        dot.translatesAutoresizingMaskIntoConstraints = false
        dot.backgroundColor = entry.isSyncedToSource ? brand.colorStart : brand.colorStart.withAlphaComponent(0.35)
        dot.layer.cornerRadius = 6
        dot.widthAnchor.constraint(equalToConstant: 12).isActive = true
        dot.heightAnchor.constraint(equalToConstant: 12).isActive = true

        let textStack = UIStackView()
        textStack.axis = .vertical
        textStack.spacing = 3

        let topRow = UIStackView()
        topRow.axis = .horizontal
        topRow.alignment = .center
        topRow.spacing = 6

        let nameLabel = UILabel()
        nameLabel.text = entry.provider.displayName
        nameLabel.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
        nameLabel.textColor = entry.isLoggedInGlobally || entry.isSyncedToSource
            ? MarcoColors.primaryText
            : MarcoColors.secondaryText

        let statusPill = UILabel()
        statusPill.font = UIFont.systemFont(ofSize: 10.5, weight: .semibold)
        statusPill.layer.cornerRadius = 6
        statusPill.clipsToBounds = true
        statusPill.setContentHuggingPriority(.required, for: .horizontal)
        statusPill.setContentCompressionResistancePriority(.required, for: .horizontal)

        switch entry.channel {
        case .sandboxAndExt, .sandboxFile, .extInjected, .virtualLocalConfig:
            statusPill.text = "  ✓ \(entry.channel.shortLabel)  "
            statusPill.textColor = MarcoColors.success
            statusPill.backgroundColor = MarcoColors.success.withAlphaComponent(0.15)
        case .extEmbedded:
            statusPill.text = "  \(entry.channel.shortLabel)  "
            statusPill.textColor = MarcoColors.accentTint
            statusPill.backgroundColor = MarcoColors.accentTint.withAlphaComponent(0.14)
        case .pendingSync:
            statusPill.text = "  \(entry.channel.shortLabel)  "
            statusPill.textColor = UIColor.systemOrange
            statusPill.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.16)
        case .notLoggedIn:
            statusPill.text = "  未登录  "
            statusPill.textColor = MarcoColors.secondaryText
            statusPill.backgroundColor = MarcoColors.cardSurface
        }

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        topRow.addArrangedSubview(nameLabel)
        topRow.addArrangedSubview(statusPill)
        topRow.addArrangedSubview(spacer)

        let detailLabel = UILabel()
        detailLabel.font = MarcoTypography.caption
        detailLabel.textColor = MarcoColors.secondaryText
        detailLabel.numberOfLines = 2
        if entry.channel == .notLoggedIn {
            detailLabel.text = "未登录 · 轻点前往扫码或网页登录，登录后自动同步到此源"
        } else {
            detailLabel.text = "\(entry.channel.detailLabel) · \(entry.sourceTargetHint) · \(entry.maskedPreview)"
        }

        textStack.addArrangedSubview(topRow)
        textStack.addArrangedSubview(detailLabel)

        let chevron = UIImageView(image: MarcoSymbols.image(
            "chevron.right",
            pointSize: 12,
            weight: .semibold,
            hierarchicalColor: MarcoColors.secondaryText
        ))
        chevron.contentMode = .scaleAspectFit
        chevron.setContentHuggingPriority(.required, for: .horizontal)

        hStack.addArrangedSubview(dot)
        hStack.addArrangedSubview(textStack)
        hStack.addArrangedSubview(chevron)

        NSLayoutConstraint.activate([
            hStack.topAnchor.constraint(equalTo: row.topAnchor, constant: 10),
            hStack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
            hStack.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
            hStack.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -10),
        ])

        row.addAction(UIAction { [weak self] _ in
            guard let self = self else { return }
            MarcoHaptics.selection()
            self.openGlobalConfigCenter(focusing: entry.provider)
        }, for: .touchUpInside)

        return row
    }

    private func loadLiveSourceConfigItems() {
        liveLoadTask?.cancel()
        liveItemsSpinner.startAnimating()
        liveItemsStatusLabel.isHidden = false
        liveItemsStatusLabel.text = "正在读取该源配置中心菜单项…"
        let targetSite = site
        let client = store.cmsClient
        let storage = store.storage

        liveLoadTask = Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer { self.liveItemsSpinner.stopAnimating() }
            do {
                let payload = try await marcoWithHardTimeout(
                    seconds: 5.0,
                    timeoutError: MarcoError.networkFailure("读取源配置项超时")
                ) {
                    try await client.fetchHome(site: targetSite, storage: storage)
                }
                guard !Task.isCancelled else { return }
                self.liveItems = payload.listing.videos
                self.renderLiveItems()
            } catch {
                guard !Task.isCancelled else { return }
                self.liveItems = []
                self.renderLiveItems(fallbackNote: "该源未返回在线配置菜单，已由原生配置中心接管网盘 Cookie 与沙盒同步。")
            }
        }
    }

    private func renderLiveItems(fallbackNote: String? = nil) {
        for sub in liveItemsStack.arrangedSubviews {
            liveItemsStack.removeArrangedSubview(sub)
            sub.removeFromSuperview()
        }
        guard !liveItems.isEmpty else {
            liveItemsStatusLabel.isHidden = false
            liveItemsStatusLabel.text = fallbackNote ?? "此源未提供额外菜单项，上方 11 大网盘 Cookie 同步状态已生效。"
            return
        }
        liveItemsStatusLabel.isHidden = false
        liveItemsStatusLabel.text = "共检测到 \(liveItems.count) 个源配置项 · 点击直接以配置方式处理（不会误判为影视剧集）"

        let statusByDrive: [NetdiskProvider: SourceDriveCookieSyncEntry] = {
            guard let entries = currentStatus?.driveEntries else { return [:] }
            return Dictionary(uniqueKeysWithValues: entries.map { ($0.provider, $0) })
        }()

        for item in liveItems {
            let row = UIControl()
            row.translatesAutoresizingMaskIntoConstraints = false
            row.backgroundColor = MarcoColors.subtleFill
            row.applyContinuousCorners(11)
            row.applyHairlineBorder(color: MarcoColors.hairlineBorder)

            let hStack = UIStackView()
            hStack.translatesAutoresizingMaskIntoConstraints = false
            hStack.axis = .horizontal
            hStack.alignment = .center
            hStack.spacing = 10
            hStack.isUserInteractionEnabled = false
            row.addSubview(hStack)

            let matchedProvider = NetdiskCredentialSyncBridge.detectDriveProvider(
                forConfigItemTitle: item.title,
                id: item.id,
                description: item.description
            )

            let iconName = matchedProvider != nil ? "key.fill" : "slider.horizontal.3"
            let icon = UIImageView(image: MarcoSymbols.image(
                iconName,
                pointSize: 15,
                weight: .semibold,
                hierarchicalColor: MarcoColors.accentTint
            ))
            icon.contentMode = .scaleAspectFit
            icon.setContentHuggingPriority(.required, for: .horizontal)

            let textStack = UIStackView()
            textStack.axis = .vertical
            textStack.spacing = 3

            let titleLbl = UILabel()
            titleLbl.text = item.title
            titleLbl.font = UIFont.systemFont(ofSize: 14, weight: .semibold)
            titleLbl.textColor = MarcoColors.primaryText
            titleLbl.numberOfLines = 1

            let subLbl = UILabel()
            subLbl.font = MarcoTypography.caption
            subLbl.textColor = MarcoColors.secondaryText
            subLbl.numberOfLines = 2
            if let provider = matchedProvider, let entry = statusByDrive[provider] {
                let stateText = entry.isSyncedToSource
                    ? "✓ \(provider.displayName)已同步（\(entry.channel.shortLabel)）"
                    : (entry.isLoggedInGlobally ? "\(provider.displayName)待同步 · 点击立即处理" : "\(provider.displayName)未登录 · 点击前往授权")
                subLbl.text = stateText
                subLbl.textColor = entry.isSyncedToSource ? MarcoColors.success : MarcoColors.secondaryText
            } else {
                let parts = [item.remarks, item.description]
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                subLbl.text = parts.isEmpty ? "源内置配置项 · 点击查看配置详情" : parts.joined(separator: " · ")
            }

            textStack.addArrangedSubview(titleLbl)
            textStack.addArrangedSubview(subLbl)

            let chevron = UIImageView(image: MarcoSymbols.image(
                "chevron.right",
                pointSize: 12,
                weight: .semibold,
                hierarchicalColor: MarcoColors.secondaryText
            ))
            chevron.contentMode = .scaleAspectFit
            chevron.setContentHuggingPriority(.required, for: .horizontal)

            hStack.addArrangedSubview(icon)
            hStack.addArrangedSubview(textStack)
            hStack.addArrangedSubview(chevron)

            NSLayoutConstraint.activate([
                hStack.topAnchor.constraint(equalTo: row.topAnchor, constant: 10),
                hStack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
                hStack.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
                hStack.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -10),
            ])

            row.addAction(UIAction { [weak self] _ in
                self?.handleTapConfigItem(item, matchedProvider: matchedProvider)
            }, for: .touchUpInside)

            liveItemsStack.addArrangedSubview(row)
        }
    }

    // MARK: - Actions

    @objc private func syncThisSourceTapped() {
        MarcoHaptics.selection()
        syncSourceButton.isEnabled = false
        syncSourceButton.setTitle(" 正在写入沙盒与刷新此源…", for: .normal)
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer {
                self.syncSourceButton.isEnabled = true
                self.syncSourceButton.setTitle(" 立即同步网盘 Cookie 到此源", for: .normal)
            }
            let report = await self.store.syncAllNetdiskCredentialsAndWait()
            MarcoHaptics.success()
            let latestStatus = await self.refreshAuditUIAndWait() ?? self.currentStatus
            self.renderLiveItems()
            if let status = latestStatus {
                self.syncReceiptLabel.text = "同步完成：\(status.syncedDriveCount)/\(status.loggedInDriveCount) 个已登录网盘已核验同步至此源（共写入 \(report.syncedFileCount) 份本地配置）。"
                self.syncReceiptBanner.isHidden = false
            }
        }
    }

    @objc private func openGlobalConfigCenterTapped() {
        MarcoHaptics.selection()
        openGlobalConfigCenter(focusing: nil)
    }

    private func openGlobalConfigCenter(focusing provider: NetdiskProvider?) {
        if let nav = navigationController {
            if let existing = nav.viewControllers.first(where: { $0 is ConfigCenterViewController }) as? ConfigCenterViewController,
               provider == nil
            {
                nav.popToViewController(existing, animated: true)
                return
            }
            let vc = ConfigCenterViewController(store: store, initialDriveFilter: provider)
            nav.pushViewController(vc, animated: true)
        } else {
            ConfigCenterViewController.presentSheet(
                from: self,
                store: store,
                initialDriveFilter: provider
            )
        }
    }

    @objc private func refreshLiveItemsTapped() {
        MarcoHaptics.selection()
        loadLiveSourceConfigItems()
    }

    @objc private func copyExtPreviewTapped() {
        MarcoHaptics.success()
        UIPasteboard.general.string = currentStatus?.maskedExtPreview ?? ""
        syncReceiptLabel.text = "已复制此源脱敏后的配置参数预览。"
        syncReceiptBanner.isHidden = false
    }

    private func handleTapConfigItem(_ item: CmsVideo, matchedProvider: NetdiskProvider?) {
        MarcoHaptics.selection()
        if let provider = matchedProvider {
            openGlobalConfigCenter(focusing: provider)
            return
        }
        let combined = "\(item.title) \(item.remarks) \(item.description)".lowercased()
        if combined.contains("排序") || combined.contains("优先") {
            IOSDrivePrioritySheetViewController.presentSheet(from: self, store: store)
            return
        }
        if combined.contains("快传") || combined.contains("局域网") || combined.contains("推送") || combined.contains("lan") {
            let vc = CloudSyncAndLanSettingsViewController(store: store)
            if let nav = navigationController {
                nav.pushViewController(vc, animated: true)
            } else {
                MarcoModalPresenter.present(
                    vc,
                    from: self,
                    options: MarcoModalOptions(detents: [.large], wrapInNavigationController: true)
                )
            }
            return
        }

        var lines: [String] = []
        if !item.remarks.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("说明：\(item.remarks)")
        }
        if !item.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append(item.description)
        }
        if !item.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            lines.append("配置标识：\(item.id)")
        }
        lines.append("提示：网盘账号与 Cookie 统一由配置中心加密保存并自动同步至此源。")

        let alert = UIAlertController(
            title: item.title,
            message: lines.joined(separator: "\n"),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "前往网盘登录中心", style: .default) { [weak self] _ in
            self?.openGlobalConfigCenter(focusing: nil)
        })
        alert.addAction(UIAlertAction(title: "立即同步 Cookie", style: .default) { [weak self] _ in
            self?.syncThisSourceTapped()
        })
        alert.addAction(UIAlertAction(title: "关闭", style: .cancel))
        present(alert, animated: true)
    }
}

