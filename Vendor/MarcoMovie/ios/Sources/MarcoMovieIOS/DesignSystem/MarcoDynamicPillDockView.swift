// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Native UIKit Tactile Dynamic Pill Dock
// Sculpted Ceramic/Gemstone 6-Card Deck + macOS-Style Semi-Arc Fan Showcase + Scroll Slim Capsule

import MarcoIOSCore
import UIKit

// MARK: - Dynamic Pill Card Content Model

/// Live display snapshot bound to one card slot of `MarcoDynamicPillDockView`.
public struct MarcoDynamicPillCardContent: Equatable {
    public var title: String
    public var subtitle: String
    public var badge: String
    public var progress: Float?
    public var poster: UIImage?
    public var isLiveIndicatorVisible: Bool

    public init(
        title: String,
        subtitle: String,
        badge: String = "",
        progress: Float? = nil,
        poster: UIImage? = nil,
        isLiveIndicatorVisible: Bool = false
    ) {
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.progress = progress
        self.poster = poster
        self.isLiveIndicatorVisible = isLiveIndicatorVisible
    }
}

// MARK: - Tactile Ceramic & Anodized Gemstone Palette (Native iOS Port of Android MobileDynamicPill)

private struct MarcoTactileCardTheme {
    let topColor: UIColor
    let midColor: UIColor
    let botColor: UIColor
    let glowColor: UIColor
    let accentColor: UIColor
    let medallionFill: UIColor
    let medallionRim: UIColor
    let badgeText: UIColor
    let badgeFill: UIColor
    let badgeRim: UIColor
    let subtitleColor: UIColor
}

private enum MarcoDynamicPillPalette {
    static func hex(_ argb: UInt32) -> UIColor {
        let a = CGFloat((argb >> 24) & 0xFF) / 255.0
        let r = CGFloat((argb >> 16) & 0xFF) / 255.0
        let g = CGFloat((argb >> 8) & 0xFF) / 255.0
        let b = CGFloat(argb & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: a)
    }

    static func titleInk(dark: Bool) -> UIColor {
        dark ? .white : hex(0xFF0F172A)
    }

    static func symbolName(for kind: DynamicPillCardKind) -> String {
        switch kind {
        case .brand: return "sparkles"
        case .resume: return "play.fill"
        case .source: return "arrow.triangle.2.circlepath"
        case .live: return "tv.fill"
        case .cloud: return "icloud.fill"
        case .favorites: return "heart.fill"
        }
    }

    static func cardTheme(for kind: DynamicPillCardKind, dark: Bool) -> MarcoTactileCardTheme {
        switch kind {
        case .brand:
            // Light: Luminous Pearl-Ivory Ceramic / Dark: Obsidian Titanium
            return MarcoTactileCardTheme(
                topColor: hex(dark ? 0xFF2D3346 : 0xFFFFFFFF),
                midColor: hex(dark ? 0xFF1B202E : 0xFFF6F8FC),
                botColor: hex(dark ? 0xFF11141E : 0xFFE8EEF7),
                glowColor: hex(dark ? 0x4293C5FD : 0x2660A5FA),
                accentColor: hex(dark ? 0xFF93C5FD : 0xFF2563EB),
                medallionFill: hex(dark ? 0x2B60A5FA : 0x1A2563EB),
                medallionRim: hex(dark ? 0x5493C5FD : 0x332563EB),
                badgeText: hex(dark ? 0xFFDBEAFE : 0xFF1D4ED8),
                badgeFill: hex(dark ? 0x2E60A5FA : 0x1F2563EB),
                badgeRim: hex(dark ? 0x5493C5FD : 0x382563EB),
                subtitleColor: hex(dark ? 0xFFBBD0EE : 0xFF52637A)
            )
        case .resume:
            // Light: Rose-Porcelain Ceramic / Dark: Ruby Velvet
            return MarcoTactileCardTheme(
                topColor: hex(dark ? 0xFF422130 : 0xFFFFFDFE),
                midColor: hex(dark ? 0xFF271722 : 0xFFFDF1F4),
                botColor: hex(dark ? 0xFF16111B : 0xFFF4DFE6),
                glowColor: hex(dark ? 0x4EFF5A79 : 0x2AFF4D6D),
                accentColor: hex(dark ? 0xFFFF6B86 : 0xFFE11D48),
                medallionFill: hex(dark ? 0x30FF5A79 : 0x1EE11D48),
                medallionRim: hex(dark ? 0x58FF8CA2 : 0x38E11D48),
                badgeText: hex(dark ? 0xFFFFDCE4 : 0xFFBE123C),
                badgeFill: hex(dark ? 0x30FF5A79 : 0x22E11D48),
                badgeRim: hex(dark ? 0x58FF8CA2 : 0x3CE11D48),
                subtitleColor: hex(dark ? 0xD4FFDCE4 : 0xFF7B4A58)
            )
        case .source:
            // Light: Glacier-Sky Ceramic / Dark: Deep Sapphire
            return MarcoTactileCardTheme(
                topColor: hex(dark ? 0xFF1A3554 : 0xFFFCFEFF),
                midColor: hex(dark ? 0xFF13243B : 0xFFEEF6FF),
                botColor: hex(dark ? 0xFF0D1827 : 0xFFDCEBFE),
                glowColor: hex(dark ? 0x4838BDF8 : 0x2E38BDF8),
                accentColor: hex(dark ? 0xFF7DD3FC : 0xFF0284C7),
                medallionFill: hex(dark ? 0x2E38BDF8 : 0x1F0284C7),
                medallionRim: hex(dark ? 0x587DD3FC : 0x380284C7),
                badgeText: hex(dark ? 0xFFE0F2FE : 0xFF0369A1),
                badgeFill: hex(dark ? 0x2E38BDF8 : 0x240284C7),
                badgeRim: hex(dark ? 0x587DD3FC : 0x3C0284C7),
                subtitleColor: hex(dark ? 0xC4CDE9FE : 0xFF476282)
            )
        case .live:
            // Light: Meadow-Emerald Ceramic / Dark: Forest Emerald
            return MarcoTactileCardTheme(
                topColor: hex(dark ? 0xFF173D2B : 0xFFFCFFFD),
                midColor: hex(dark ? 0xFF102A1E : 0xFFEDFBF3),
                botColor: hex(dark ? 0xFF0A1C15 : 0xFFD6F4E4),
                glowColor: hex(dark ? 0x4822C55E : 0x2A16A34A),
                accentColor: hex(dark ? 0xFF4ADE80 : 0xFF16A34A),
                medallionFill: hex(dark ? 0x2E22C55E : 0x1F16A34A),
                medallionRim: hex(dark ? 0x5886EFAC : 0x3816A34A),
                badgeText: hex(dark ? 0xFFDCFCE7 : 0xFF15803D),
                badgeFill: hex(dark ? 0x2E22C55E : 0x2416A34A),
                badgeRim: hex(dark ? 0x5886EFAC : 0x3C16A34A),
                subtitleColor: hex(dark ? 0xC4CFFAE0 : 0xFF3D6950)
            )
        case .cloud:
            // Light: Jade-Mint Ceramic / Dark: Emerald Jade
            return MarcoTactileCardTheme(
                topColor: hex(dark ? 0xFF153D36 : 0xFFFAFFFD),
                midColor: hex(dark ? 0xFF0F2B26 : 0xFFECFAF4),
                botColor: hex(dark ? 0xFF0A1D1B : 0xFFD5F3E6),
                glowColor: hex(dark ? 0x4834D399 : 0x2C10B981),
                accentColor: hex(dark ? 0xFF6EE7B7 : 0xFF059669),
                medallionFill: hex(dark ? 0x2E34D399 : 0x1F059669),
                medallionRim: hex(dark ? 0x586EE7B7 : 0x38059669),
                badgeText: hex(dark ? 0xFFD1FAE5 : 0xFF047857),
                badgeFill: hex(dark ? 0x2E34D399 : 0x24059669),
                badgeRim: hex(dark ? 0x586EE7B7 : 0x3C059669),
                subtitleColor: hex(dark ? 0xC4C9F6E5 : 0xFF3F6B5D)
            )
        case .favorites:
            // Light: Amber-Ivory Ceramic / Dark: Warm Bronze
            return MarcoTactileCardTheme(
                topColor: hex(dark ? 0xFF47331B : 0xFFFFFEFA),
                midColor: hex(dark ? 0xFF2E2113 : 0xFFFFF5E4),
                botColor: hex(dark ? 0xFF1D150D : 0xFFFCE7C6),
                glowColor: hex(dark ? 0x4CFBBF24 : 0x2CEAB308),
                accentColor: hex(dark ? 0xFFFDE68A : 0xFFD97706),
                medallionFill: hex(dark ? 0x30FBBF24 : 0x1FD97706),
                medallionRim: hex(dark ? 0x58FDE68A : 0x38D97706),
                badgeText: hex(dark ? 0xFFFEF3C7 : 0xFFB45309),
                badgeFill: hex(dark ? 0x30FBBF24 : 0x24D97706),
                badgeRim: hex(dark ? 0x58FDE68A : 0x3CD97706),
                subtitleColor: hex(dark ? 0xD0FEF3C7 : 0xFF7A5620)
            )
        }
    }
}

// MARK: - Native CoreAnimation Tactile Surface View (Pure Borderless 135° Ceramic/Gemstone + Ambient Glow)

/// GPU-composited borderless tactile surface (`CAGradientLayer` + soft radial glow + elevation shadow)
/// with zero top white line or perimeter wireframe stroke so stacked and fanned cards look purely solid.
private final class MarcoTactileSurfaceLayerView: UIView {
    let contentContainer = UIView()

    private let baseGradientLayer = CAGradientLayer()
    private let glowGradientLayer = CAGradientLayer()
    private let sheenGradientLayer = CAGradientLayer()

    private var cornerRadiusValue: CGFloat = 18.0
    private var usesFullCapsuleRadius: Bool = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        layer.allowsEdgeAntialiasing = true

        contentContainer.backgroundColor = .clear
        contentContainer.layer.cornerCurve = .continuous
        contentContainer.layer.allowsEdgeAntialiasing = true
        contentContainer.clipsToBounds = true
        addSubview(contentContainer)

        baseGradientLayer.startPoint = CGPoint(x: 0.0, y: 0.0)
        baseGradientLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        baseGradientLayer.locations = [0.0, 0.52, 1.0]
        contentContainer.layer.addSublayer(baseGradientLayer)

        glowGradientLayer.type = .radial
        glowGradientLayer.startPoint = CGPoint(x: 0.22, y: 0.44)
        glowGradientLayer.endPoint = CGPoint(x: 0.85, y: 1.45)
        glowGradientLayer.locations = [0.0, 0.55, 1.0]
        contentContainer.layer.addSublayer(glowGradientLayer)

        sheenGradientLayer.startPoint = CGPoint(x: 0.0, y: 0.0)
        sheenGradientLayer.endPoint = CGPoint(x: 0.62, y: 1.0)
        sheenGradientLayer.locations = [0.0, 0.34, 0.68]
        contentContainer.layer.addSublayer(sheenGradientLayer)

        for sublayer in [
            baseGradientLayer,
            glowGradientLayer,
            sheenGradientLayer,
        ] as [CALayer] {
            sublayer.allowsEdgeAntialiasing = true
        }
    }

    func setCornerStyle(radius: CGFloat, fullCapsule: Bool = false) {
        cornerRadiusValue = radius
        usesFullCapsuleRadius = fullCapsule
        setNeedsLayout()
    }

    func applyCardTheme(_ theme: MarcoTactileCardTheme, dark: Bool, shadowStrength: Float = 1.0) {
        baseGradientLayer.colors = [
            theme.topColor.cgColor,
            theme.midColor.cgColor,
            theme.botColor.cgColor,
        ]
        glowGradientLayer.colors = [
            theme.glowColor.cgColor,
            theme.glowColor.withAlphaComponent(dark ? 0.09 : 0.06).cgColor,
            UIColor.clear.cgColor,
        ]
        sheenGradientLayer.colors = dark
            ? [
                UIColor.white.withAlphaComponent(0.08).cgColor,
                UIColor.white.withAlphaComponent(0.025).cgColor,
                UIColor.clear.cgColor,
            ]
            : [
                UIColor.white.withAlphaComponent(0.20).cgColor,
                UIColor.white.withAlphaComponent(0.06).cgColor,
                UIColor.clear.cgColor,
            ]

        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = (dark ? 0.30 : 0.12) * shadowStrength
        layer.shadowRadius = dark ? 8.0 : 6.0
        layer.shadowOffset = CGSize(width: 0, height: dark ? 3.5 : 2.5)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let b = bounds
        guard b.width > 1.0, b.height > 1.0 else { return }

        let r = usesFullCapsuleRadius ? (min(b.width, b.height) * 0.5) : min(cornerRadiusValue, min(b.width, b.height) * 0.5)
        let scale = window?.screen.scale ?? UIScreen.main.scale

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        contentContainer.frame = b
        contentContainer.layer.cornerRadius = r
        contentContainer.layer.contentsScale = scale
        for sublayer in [
            baseGradientLayer,
            glowGradientLayer,
            sheenGradientLayer,
        ] as [CALayer] {
            sublayer.contentsScale = scale
        }
        baseGradientLayer.frame = b
        glowGradientLayer.frame = b
        sheenGradientLayer.frame = b
        layer.shadowPath = UIBezierPath(roundedRect: b, cornerRadius: r).cgPath
        CATransaction.commit()
    }
}

// MARK: - Tactile Stacked Deck Card View

private final class MarcoTactilePillCardView: UIView {
    private let surfaceView = MarcoTactileSurfaceLayerView()

    private let brandWordmarkView = UIImageView()
    private let brandFallbackLabel = UILabel()
    private let brandHintLabel = UILabel()
    private let brandHintMaskLayer = CAGradientLayer()

    private let medallionContainer = UIView()
    private let symbolImageView = UIImageView()
    private let posterContainer = UIView()
    private let posterImageView = UIImageView()
    private let posterPlayScrim = UIView()
    private let posterPlayIcon = UIImageView()
    private let livePulseDot = UIView()

    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let badgeContainer = UIView()
    private let badgeLabel = UILabel()
    private let progressTrackView = UIView()
    private let progressFillView = UIView()

    private(set) var kind: DynamicPillCardKind = .brand
    private var content = MarcoDynamicPillCardContent(title: "Marco Movie", subtitle: "点击回到首页顶部")
    private var brandHintPresence: CGFloat = 0.0
    private var isCompactMetrics: Bool = false
    private var overrideDarkAppearance: Bool?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupHierarchy()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupHierarchy() {
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        clipsToBounds = false
        layer.allowsEdgeAntialiasing = true

        surfaceView.setCornerStyle(radius: 18.0)
        addSubview(surfaceView)

        let host = surfaceView.contentContainer

        brandWordmarkView.contentMode = .scaleAspectFit
        brandWordmarkView.isUserInteractionEnabled = false
        host.addSubview(brandWordmarkView)

        brandFallbackLabel.font = UIFont.systemFont(ofSize: 15.5, weight: .bold)
        brandFallbackLabel.textAlignment = .center
        brandFallbackLabel.text = "Marco Movie"
        brandFallbackLabel.isHidden = true
        host.addSubview(brandFallbackLabel)

        brandHintLabel.font = UIFont.systemFont(ofSize: 9.8, weight: .medium)
        brandHintLabel.textAlignment = .center
        brandHintLabel.lineBreakMode = .byTruncatingTail
        brandHintLabel.alpha = 0
        host.addSubview(brandHintLabel)

        brandHintMaskLayer.startPoint = CGPoint(x: 0.0, y: 0.5)
        brandHintMaskLayer.endPoint = CGPoint(x: 1.0, y: 0.5)
        brandHintMaskLayer.colors = [
            UIColor.black.withAlphaComponent(0.32).cgColor,
            UIColor.black.cgColor,
            UIColor.black.cgColor,
            UIColor.black.withAlphaComponent(0.32).cgColor,
        ]
        brandHintMaskLayer.locations = [0.0, 0.16, 0.84, 1.0]
        brandHintLabel.layer.mask = brandHintMaskLayer

        medallionContainer.layer.cornerCurve = .continuous
        medallionContainer.layer.allowsEdgeAntialiasing = true
        medallionContainer.clipsToBounds = true
        host.addSubview(medallionContainer)

        symbolImageView.contentMode = .scaleAspectFit
        medallionContainer.addSubview(symbolImageView)

        posterContainer.layer.cornerCurve = .continuous
        posterContainer.layer.allowsEdgeAntialiasing = true
        posterContainer.clipsToBounds = true
        posterContainer.isHidden = true
        host.addSubview(posterContainer)

        posterImageView.contentMode = .scaleAspectFill
        posterContainer.addSubview(posterImageView)

        posterPlayScrim.backgroundColor = UIColor.black.withAlphaComponent(0.28)
        posterContainer.addSubview(posterPlayScrim)

        posterPlayIcon.contentMode = .scaleAspectFit
        posterPlayIcon.image = MarcoSymbols.image("play.fill", pointSize: 10.5, weight: .bold, hierarchicalColor: .white)
        posterPlayScrim.addSubview(posterPlayIcon)

        livePulseDot.layer.cornerRadius = 3.25
        livePulseDot.isHidden = true
        host.addSubview(livePulseDot)

        titleLabel.font = UIFont.systemFont(ofSize: 13.0, weight: .bold)
        titleLabel.lineBreakMode = .byTruncatingTail
        host.addSubview(titleLabel)

        subtitleLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 10.2, weight: .medium)
        subtitleLabel.lineBreakMode = .byTruncatingTail
        host.addSubview(subtitleLabel)

        badgeContainer.layer.cornerCurve = .continuous
        badgeContainer.layer.allowsEdgeAntialiasing = true
        badgeContainer.clipsToBounds = true
        host.addSubview(badgeContainer)

        badgeLabel.font = UIFont.systemFont(ofSize: 9.8, weight: .bold)
        badgeLabel.textAlignment = .center
        badgeContainer.addSubview(badgeLabel)

        progressTrackView.layer.cornerCurve = .continuous
        progressTrackView.layer.allowsEdgeAntialiasing = true
        progressTrackView.clipsToBounds = true
        progressTrackView.isHidden = true
        host.addSubview(progressTrackView)

        progressFillView.layer.cornerCurve = .continuous
        progressFillView.layer.allowsEdgeAntialiasing = true
        progressFillView.clipsToBounds = true
        progressTrackView.addSubview(progressFillView)

        refreshPalette()
    }

    func setCompactMetrics(_ compact: Bool) {
        guard isCompactMetrics != compact else { return }
        isCompactMetrics = compact
        surfaceView.setCornerStyle(radius: compact ? 15.5 : 18.0)
        titleLabel.font = UIFont.systemFont(ofSize: compact ? 12.2 : 13.0, weight: .bold)
        subtitleLabel.font = UIFont.monospacedDigitSystemFont(ofSize: compact ? 9.6 : 10.2, weight: .medium)
        setNeedsLayout()
    }

    func setEffectiveDarkAppearance(_ dark: Bool?) {
        overrideDarkAppearance = dark
    }

    func configure(
        kind: DynamicPillCardKind,
        content: MarcoDynamicPillCardContent,
        darkOverride: Bool? = nil,
        shadowStrength: Float = 1.0
    ) {
        self.kind = kind
        self.content = content
        if let darkOverride {
            self.overrideDarkAppearance = darkOverride
        }

        let isBrand = (kind == .brand)
        let hasPoster = (!isBrand && content.poster != nil)

        brandWordmarkView.isHidden = !isBrand
        brandHintLabel.isHidden = !isBrand
        medallionContainer.isHidden = isBrand || hasPoster
        posterContainer.isHidden = !hasPoster
        titleLabel.isHidden = isBrand
        subtitleLabel.isHidden = isBrand
        badgeContainer.isHidden = isBrand || content.badge.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        progressTrackView.isHidden = isBrand || content.progress == nil
        livePulseDot.isHidden = !(kind == .live && content.isLiveIndicatorVisible)

        if isBrand {
            brandHintLabel.text = content.subtitle.isEmpty ? "点击回到首页顶部" : content.subtitle
        } else {
            titleLabel.text = content.title
            subtitleLabel.text = content.subtitle
            badgeLabel.text = content.badge
            posterImageView.image = content.poster
        }

        refreshPalette(shadowStrength: shadowStrength)
        setNeedsLayout()
    }

    func applyBrandHintVisual(alpha: CGFloat) {
        let clamped = min(1.0, max(0.0, alpha))
        let presence = min(1.0, clamped / 0.84)
        brandHintPresence = presence
        brandHintLabel.alpha = clamped
        let yShift = -4.8 * presence
        let scale = 1.02 - 0.08 * presence
        let transform = CGAffineTransform(translationX: 0, y: yShift).scaledBy(x: scale, y: scale)
        brandWordmarkView.transform = transform
        brandFallbackLabel.transform = transform
    }

    func accessibilitySummary() -> String {
        let parts = [content.title, content.subtitle, content.badge]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return parts.joined(separator: "，")
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            refreshPalette()
        }
    }

    func refreshPalette(shadowStrength: Float = 1.0) {
        let dark = overrideDarkAppearance ?? (traitCollection.userInterfaceStyle == .dark)
        let theme = MarcoDynamicPillPalette.cardTheme(for: kind, dark: dark)
        let titleInk = MarcoDynamicPillPalette.titleInk(dark: dark)
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let pixel = 1.0 / max(scale, 1.0)

        surfaceView.applyCardTheme(theme, dark: dark, shadowStrength: shadowStrength)

        if kind == .brand {
            let assetName = dark ? "BrandHorizontalDark" : "BrandHorizontalLight"
            let wordmark = UIImage(named: assetName)?.withRenderingMode(.alwaysOriginal)
            brandWordmarkView.image = wordmark
            brandWordmarkView.isHidden = (wordmark == nil)
            brandFallbackLabel.isHidden = (wordmark != nil)
            brandFallbackLabel.textColor = titleInk
            brandHintLabel.textColor = theme.subtitleColor
        } else {
            brandFallbackLabel.isHidden = true
            let symbolSize: CGFloat = isCompactMetrics ? 14.0 : 15.5
            let symbolName = MarcoDynamicPillPalette.symbolName(for: kind)
            symbolImageView.image = MarcoSymbols.image(
                symbolName,
                pointSize: symbolSize,
                weight: .semibold,
                hierarchicalColor: theme.accentColor
            )
            medallionContainer.backgroundColor = theme.medallionFill
            medallionContainer.layer.borderWidth = pixel
            medallionContainer.layer.borderColor = theme.medallionRim.cgColor

            posterContainer.backgroundColor = dark
                ? MarcoDynamicPillPalette.hex(0xFF1D1520)
                : MarcoDynamicPillPalette.hex(0xFFF3E5EA)
            posterContainer.layer.borderWidth = pixel
            posterContainer.layer.borderColor = (dark ? UIColor.white : MarcoDynamicPillPalette.hex(0xFF9F1239))
                .withAlphaComponent(dark ? 0.30 : 0.16).cgColor

            livePulseDot.backgroundColor = MarcoDynamicPillPalette.cardTheme(for: .live, dark: dark).accentColor

            titleLabel.textColor = titleInk
            subtitleLabel.textColor = theme.subtitleColor

            badgeContainer.backgroundColor = theme.badgeFill
            badgeContainer.layer.borderWidth = pixel
            badgeContainer.layer.borderColor = theme.badgeRim.cgColor
            badgeLabel.textColor = theme.badgeText

            progressTrackView.backgroundColor = (dark ? UIColor.white : MarcoDynamicPillPalette.hex(0xFFBE123C))
                .withAlphaComponent(dark ? 0.20 : 0.14)
            progressFillView.backgroundColor = theme.accentColor
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        guard w > 1.0, h > 1.0 else { return }

        surfaceView.frame = bounds

        if kind == .brand {
            let wordmarkH: CGFloat = isCompactMetrics ? 21.0 : 26.0
            let wordmarkW = max(78.0, w - 28.0)
            brandWordmarkView.bounds = CGRect(x: 0, y: 0, width: wordmarkW, height: wordmarkH)
            brandWordmarkView.center = CGPoint(x: w * 0.5, y: h * 0.5)

            brandFallbackLabel.bounds = CGRect(x: 0, y: 0, width: wordmarkW, height: wordmarkH)
            brandFallbackLabel.center = CGPoint(x: w * 0.5, y: h * 0.5)

            let hintH: CGFloat = 12.5
            brandHintLabel.frame = CGRect(
                x: 12.0,
                y: h - hintH - (isCompactMetrics ? 3.5 : 4.5),
                width: max(0.0, w - 24.0),
                height: hintH
            )
            brandHintMaskLayer.frame = brandHintLabel.bounds
            applyBrandHintVisual(alpha: brandHintPresence * 0.84)
            return
        }

        let sidePad: CGFloat = isCompactMetrics ? 8.5 : 10.0
        let leadingVisualMaxX: CGFloat

        if !posterContainer.isHidden {
            let posterH: CGFloat = min(h - 10.0, isCompactMetrics ? 31.0 : 36.0)
            let posterW: CGFloat = isCompactMetrics ? 24.0 : 28.0
            posterContainer.frame = CGRect(
                x: sidePad,
                y: (h - posterH) * 0.5,
                width: posterW,
                height: posterH
            )
            posterContainer.layer.cornerRadius = 7.5
            posterImageView.frame = posterContainer.bounds
            posterPlayScrim.frame = posterContainer.bounds
            posterPlayIcon.frame = CGRect(
                x: (posterW - 11.0) * 0.5,
                y: (posterH - 11.0) * 0.5,
                width: 11.0,
                height: 11.0
            )
            leadingVisualMaxX = posterContainer.frame.maxX
        } else {
            let medallionSize: CGFloat = isCompactMetrics ? 28.0 : 32.0
            medallionContainer.frame = CGRect(
                x: sidePad,
                y: (h - medallionSize) * 0.5,
                width: medallionSize,
                height: medallionSize
            )
            medallionContainer.layer.cornerRadius = isCompactMetrics ? 9.0 : 10.0
            let symSize: CGFloat = isCompactMetrics ? 14.5 : 16.0
            symbolImageView.frame = CGRect(
                x: (medallionSize - symSize) * 0.5,
                y: (medallionSize - symSize) * 0.5,
                width: symSize,
                height: symSize
            )
            leadingVisualMaxX = medallionContainer.frame.maxX
        }

        if !livePulseDot.isHidden {
            livePulseDot.frame = CGRect(
                x: medallionContainer.frame.maxX - 6.0,
                y: medallionContainer.frame.minY - 1.0,
                width: 6.5,
                height: 6.5
            )
        }

        let showBadge = !badgeContainer.isHidden && w >= 164.0
        if showBadge {
            let textW = badgeLabel.intrinsicContentSize.width
            let badgeW = min(56.0, max(34.0, ceil(textW) + 14.0))
            let badgeH: CGFloat = isCompactMetrics ? 18.0 : 20.0
            badgeContainer.frame = CGRect(
                x: w - sidePad - badgeW,
                y: (h - badgeH) * 0.5,
                width: badgeW,
                height: badgeH
            )
            badgeContainer.layer.cornerRadius = badgeH * 0.5
            badgeLabel.frame = badgeContainer.bounds.insetBy(dx: 5.0, dy: 0.0)
        } else {
            badgeContainer.frame = .zero
        }

        let textX = leadingVisualMaxX + 9.0
        let textRight = showBadge ? (badgeContainer.frame.minX - 6.0) : (w - sidePad)
        let textW = max(0.0, textRight - textX)

        if !progressTrackView.isHidden {
            let titleH: CGFloat = isCompactMetrics ? 15.0 : 16.0
            let subH: CGFloat = isCompactMetrics ? 12.0 : 13.0
            let trackH: CGFloat = 2.5
            let totalH = titleH + 1.5 + subH + 3.5 + trackH
            let startY = (h - totalH) * 0.5
            titleLabel.frame = CGRect(x: textX, y: startY, width: textW, height: titleH)
            subtitleLabel.frame = CGRect(x: textX, y: titleLabel.frame.maxY + 1.5, width: textW, height: subH)
            progressTrackView.frame = CGRect(x: textX, y: subtitleLabel.frame.maxY + 3.5, width: textW, height: trackH)
            progressTrackView.layer.cornerRadius = trackH * 0.5
            let ratio = CGFloat(min(1.0, max(0.06, content.progress ?? 0.06)))
            progressFillView.frame = CGRect(x: 0, y: 0, width: max(trackH, textW * ratio), height: trackH)
            progressFillView.layer.cornerRadius = trackH * 0.5
        } else {
            let titleH: CGFloat = isCompactMetrics ? 15.5 : 16.5
            let subH: CGFloat = isCompactMetrics ? 12.5 : 13.5
            let totalH = titleH + 1.5 + subH
            let startY = (h - totalH) * 0.5
            titleLabel.frame = CGRect(x: textX, y: startY, width: textW, height: titleH)
            subtitleLabel.frame = CGRect(x: textX, y: titleLabel.frame.maxY + 1.5, width: textW, height: subH)
        }
    }
}

// MARK: - Sculpted Circular Action Medallion Button (Search / Settings)

private final class MarcoTactileCircleButton: UIButton {
    private let backdropContainer = UIView()
    private let medallionLayer = CAGradientLayer()
    private let rimLayer = CAGradientLayer()
    private let rimMaskLayer = CAShapeLayer()
    private let pressSpecularLayer = CALayer()
    private var isActiveHighlight: Bool = false
    private var visualDiameter: CGFloat = 42.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupLayers()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupLayers() {
        backgroundColor = .clear
        clipsToBounds = false
        adjustsImageWhenHighlighted = false

        // Dedicated non-interactive backdrop view kept strictly behind UIButton.imageView so opaque Light Mode
        // medallions can NEVER occlude Search/Settings SF Symbols on iOS 14–27.
        backdropContainer.backgroundColor = .clear
        backdropContainer.isUserInteractionEnabled = false
        backdropContainer.layer.zPosition = -10
        insertSubview(backdropContainer, at: 0)

        medallionLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        medallionLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        backdropContainer.layer.addSublayer(medallionLayer)

        rimLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        rimLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        rimMaskLayer.fillColor = UIColor.clear.cgColor
        rimMaskLayer.strokeColor = UIColor.black.cgColor
        rimLayer.mask = rimMaskLayer
        backdropContainer.layer.addSublayer(rimLayer)

        pressSpecularLayer.opacity = 0
        backdropContainer.layer.addSublayer(pressSpecularLayer)
    }

    func setVisualDiameter(_ diameter: CGFloat) {
        guard abs(visualDiameter - diameter) > 0.1 else { return }
        visualDiameter = diameter
        setNeedsLayout()
    }

    func applyStyle(dark: Bool, active: Bool, accentColor: UIColor) {
        isActiveHighlight = active
        if active {
            let topTint = accentColor.blended(with: .white, fraction: 0.22)
            medallionLayer.colors = [topTint.cgColor, accentColor.cgColor]
            rimLayer.colors = [
                UIColor.white.withAlphaComponent(0.45).cgColor,
                UIColor.white.withAlphaComponent(0.10).cgColor,
            ]
        } else {
            medallionLayer.colors = dark
                ? [
                    UIColor.white.withAlphaComponent(0.16).cgColor,
                    UIColor.white.withAlphaComponent(0.06).cgColor,
                ]
                : [
                    UIColor.white.withAlphaComponent(0.98).cgColor,
                    MarcoDynamicPillPalette.hex(0xFFE6ECF5).cgColor,
                ]
            rimLayer.colors = dark
                ? [
                    UIColor.white.withAlphaComponent(0.24).cgColor,
                    UIColor.white.withAlphaComponent(0.08).cgColor,
                ]
                : [
                    UIColor.white.cgColor,
                    MarcoDynamicPillPalette.hex(0x2E0F172A).cgColor,
                ]
        }
        pressSpecularLayer.backgroundColor = (dark ? UIColor.white : accentColor)
            .withAlphaComponent(dark ? 0.18 : 0.14).cgColor
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            let pressed = isHighlighted
            if UIAccessibility.isReduceMotionEnabled {
                pressSpecularLayer.opacity = pressed ? 1 : 0
                return
            }
            UIView.animate(
                withDuration: pressed ? 0.12 : 0.26,
                delay: 0,
                usingSpringWithDamping: pressed ? 0.92 : 0.72,
                initialSpringVelocity: pressed ? 0.2 : 0.4,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                self.transform = pressed ? CGAffineTransform(scaleX: 0.90, y: 0.90) : .identity
                self.pressSpecularLayer.opacity = pressed ? 1 : 0
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        backdropContainer.frame = bounds
        if subviews.first !== backdropContainer {
            sendSubviewToBack(backdropContainer)
        }
        if let iv = imageView {
            if subviews.last !== iv {
                bringSubviewToFront(iv)
            }
            iv.layer.zPosition = 5
        }
        let side = min(visualDiameter, min(bounds.width, bounds.height))
        guard side > 4.0 else { return }
        let circleRect = CGRect(
            x: (bounds.width - side) * 0.5,
            y: (bounds.height - side) * 0.5,
            width: side,
            height: side
        )
        let r = side * 0.5
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let pixel = 1.0 / max(scale, 1.0)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        medallionLayer.contentsScale = scale
        rimLayer.contentsScale = scale
        rimMaskLayer.contentsScale = scale
        medallionLayer.frame = circleRect
        medallionLayer.cornerRadius = r
        rimLayer.frame = circleRect
        rimMaskLayer.lineWidth = pixel * 1.1
        rimMaskLayer.path = UIBezierPath(
            ovalIn: CGRect(origin: .zero, size: circleRect.size).insetBy(dx: pixel * 0.65, dy: pixel * 0.65)
        ).cgPath
        pressSpecularLayer.frame = circleRect
        pressSpecularLayer.cornerRadius = r
        CATransaction.commit()
    }
}

private extension UIColor {
    func blended(with other: UIColor, fraction: CGFloat) -> UIColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        guard getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        else { return self }
        let f = min(1.0, max(0.0, fraction))
        return UIColor(
            red: r1 + (r2 - r1) * f,
            green: g1 + (g2 - g1) * f,
            blue: b1 + (b2 - b1) * f,
            alpha: a1 + (a2 - a1) * f
        )
    }

    func approximatelyEqualsRGBA(_ other: UIColor, tolerance: CGFloat = 0.01) -> Bool {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        guard getRed(&r1, green: &g1, blue: &b1, alpha: &a1),
              other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        else { return isEqual(other) }
        return abs(r1 - r2) <= tolerance
            && abs(g1 - g2) <= tolerance
            && abs(b1 - b2) <= tolerance
            && abs(a1 - a2) <= tolerance
    }
}

// MARK: - Curved Upward Tactile Card Fan Showcase (Direct Slide-to-Select)

private final class MarcoArcFanCardItemView: UIControl {
    let kind: DynamicPillCardKind
    private let cardView = MarcoTactilePillCardView()
    private var currentAccentColor: UIColor = MarcoColors.accentTint
    private var cardCornerRadius: CGFloat = 18.0

    var baseCenter: CGPoint = .zero
    var baseRotation: CGFloat = 0.0
    var baseZPosition: CGFloat = 2.0
    var isCurrentCard: Bool = false {
        didSet { updateHoverGlowAppearance() }
    }
    var isHovered: Bool = false {
        didSet {
            guard oldValue != isHovered else { return }
            updateHoverGlowAppearance()
        }
    }

    init(kind: DynamicPillCardKind) {
        self.kind = kind
        super.init(frame: CGRect(x: 0, y: 0, width: 236, height: 48))
        setupHierarchy()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupHierarchy() {
        backgroundColor = .clear
        clipsToBounds = false
        layer.allowsEdgeAntialiasing = true
        accessibilityIdentifier = "marco.dynamic_pill.arc_fan.\(kind.rawValue)"
        accessibilityLabel = kind.displayName

        cardView.isUserInteractionEnabled = false
        cardView.layer.allowsEdgeAntialiasing = true
        addSubview(cardView)
    }

    func configure(content: MarcoDynamicPillCardContent, isCurrent: Bool, dark: Bool, isCompact: Bool) {
        isCurrentCard = isCurrent
        cardCornerRadius = isCompact ? 15.5 : 18.0
        cardView.setCompactMetrics(isCompact)
        let theme = MarcoDynamicPillPalette.cardTheme(for: kind, dark: dark)
        currentAccentColor = theme.accentColor
        cardView.configure(kind: kind, content: content, darkOverride: dark, shadowStrength: isHovered ? 1.55 : 1.15)
        if kind == .brand {
            cardView.applyBrandHintVisual(alpha: 0.0)
        }
        updateHoverGlowAppearance()
        setNeedsLayout()
    }

    private func updateHoverGlowAppearance() {
        if isHovered {
            layer.shadowColor = currentAccentColor.cgColor
            layer.shadowOpacity = 0.44
            layer.shadowRadius = 16.0
            layer.shadowOffset = CGSize(width: 0, height: 6.0)
        } else {
            layer.shadowOpacity = 0.0
        }
    }

    func applyFanPose(
        offsetY: CGFloat,
        offsetX: CGFloat,
        scale: CGFloat,
        rotation: CGFloat,
        zPosition: CGFloat,
        alpha: CGFloat? = nil
    ) {
        center = CGPoint(x: baseCenter.x + offsetX, y: baseCenter.y + offsetY)
        transform = CGAffineTransform(rotationAngle: rotation).scaledBy(x: scale, y: scale)
        layer.zPosition = zPosition
        if let alpha {
            self.alpha = alpha
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let h = bounds.height
        guard w > 1, h > 1 else { return }

        cardView.frame = bounds
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: cardCornerRadius).cgPath
    }
}

/// Full-screen overlay fanning the other 5 real tactile cards diagonally upward out from
/// underneath the held bottom Dynamic Pill card — with a borderless auto-fading top hint and
/// fluid hover magnification + neighbor parting as the thumb glides upward.
private final class MarcoDynamicPillArcFanOverlay: UIView {
    private let backdropBlurView = UIVisualEffectView(effect: nil)
    private let backdropDimView = UIView()
    private let hintPill = UIView()
    private let hintLabel = UILabel()

    private var itemViews: [MarcoArcFanCardItemView] = []
    private var itemLayouts: [DynamicPillArcFanItemLayout] = []
    private var contentsSnapshot: [DynamicPillCardKind: MarcoDynamicPillCardContent] = [:]
    private var currentFrontKind: DynamicPillCardKind = .brand
    private var anchorPointInSelf: CGPoint = .zero
    private var launchOriginInSelf: CGPoint = .zero
    private var fanBowSign: CGFloat = 1.0
    private var currentCardSize: CGSize = CGSize(width: 236, height: 50)
    private var hoveredIndex: Int?
    private var hintFadeOutWorkItem: DispatchWorkItem?
    private let selectionFeedback = UISelectionFeedbackGenerator()

    var onSelectKind: ((DynamicPillCardKind) -> Void)?
    var onDismiss: (() -> Void)?

    var itemCount: Int { itemViews.count }
    var presentedKindsForTesting: [DynamicPillCardKind] { itemViews.map(\.kind) }
    var currentCardSizeForTesting: CGSize { currentCardSize }

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupHierarchy()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        hintFadeOutWorkItem?.cancel()
    }

    private func setupHierarchy() {
        accessibilityIdentifier = "marco.dynamic_pill.arc_fan_overlay"
        backgroundColor = .clear
        clipsToBounds = false

        backdropBlurView.alpha = 0
        backdropBlurView.isUserInteractionEnabled = false
        addSubview(backdropBlurView)

        backdropDimView.alpha = 0
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleBackdropTapped))
        backdropDimView.addGestureRecognizer(tap)
        addSubview(backdropDimView)

        // Allow continuous thumb scrubbing across the fanned cards even after lifting from long-press
        let scrubPan = UIPanGestureRecognizer(target: self, action: #selector(handleOverlayScrubPan(_:)))
        scrubPan.maximumNumberOfTouches = 1
        addGestureRecognizer(scrubPan)

        // Borderless floating top guidance text (zero background box, zero border; auto-fades cleanly)
        hintPill.backgroundColor = .clear
        hintPill.layer.borderWidth = 0
        hintPill.layer.cornerRadius = 0
        hintPill.alpha = 0
        hintPill.isUserInteractionEnabled = false
        hintPill.layer.zPosition = 90
        addSubview(hintPill)

        hintLabel.font = UIFont.systemFont(ofSize: 13.0, weight: .semibold)
        hintLabel.textAlignment = .center
        hintLabel.lineBreakMode = .byTruncatingTail
        hintLabel.backgroundColor = .clear
        hintLabel.layer.shadowColor = UIColor.black.cgColor
        hintLabel.layer.shadowOpacity = 0.65
        hintLabel.layer.shadowRadius = 4.0
        hintLabel.layer.shadowOffset = CGSize(width: 0, height: 1.0)
        hintPill.addSubview(hintLabel)
    }

    private func rebuildCandidateItems(excluding currentKind: DynamicPillCardKind) {
        for view in itemViews {
            view.removeFromSuperview()
        }
        itemViews.removeAll()

        // Only fan the OTHER 5 cards (never duplicate the currently held bottom card)
        var candidates: [DynamicPillCardKind] = []
        var cursor = currentKind.next
        while cursor != currentKind && candidates.count < DynamicPillCardKind.allCases.count {
            candidates.append(cursor)
            cursor = cursor.next
        }
        for kind in candidates {
            let item = MarcoArcFanCardItemView(kind: kind)
            item.addTarget(self, action: #selector(handleItemTapped(_:)), for: .touchUpInside)
            addSubview(item)
            itemViews.append(item)
        }
    }

    func present(
        in hostView: UIView,
        belowView dockView: UIView?,
        anchorPointInHost: CGPoint,
        launchOriginInHost: CGPoint,
        deckCardSize: CGSize,
        isCompact: Bool,
        effectiveDark: Bool,
        contents: [DynamicPillCardKind: MarcoDynamicPillCardContent],
        currentKind: DynamicPillCardKind,
        animated: Bool
    ) {
        frame = hostView.bounds
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        if let dock = dockView, dock.superview === hostView {
            hostView.insertSubview(self, belowSubview: dock)
        } else {
            hostView.addSubview(self)
        }

        contentsSnapshot = contents
        currentFrontKind = currentKind
        anchorPointInSelf = anchorPointInHost
        launchOriginInSelf = launchOriginInHost
        fanBowSign = (anchorPointInHost.x <= bounds.width * 0.5) ? 1.0 : -1.0
        hoveredIndex = nil
        hintFadeOutWorkItem?.cancel()
        selectionFeedback.prepare()

        rebuildCandidateItems(excluding: currentKind)

        let dark = effectiveDark
        backdropBlurView.frame = bounds
        backdropBlurView.effect = UIBlurEffect(style: dark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight)
        backdropDimView.frame = bounds
        backdropDimView.backgroundColor = (dark ? UIColor.black : UIColor(white: 0.06, alpha: 1.0))
            .withAlphaComponent(dark ? 0.36 : 0.18)

        hintPill.backgroundColor = .clear
        hintPill.layer.borderWidth = 0
        hintLabel.textColor = UIColor.white.withAlphaComponent(0.94)

        let safeTop = Double(hostView.safeAreaInsets.top)
        // Match the Dynamic Pill's real card control dimensions 1:1 so cards visibly emerge from the same deck
        let cardW: Double = (deckCardSize.width >= 100.0)
            ? Double(deckCardSize.width)
            : min(max(204.0, Double(bounds.width) - 120.0), 248.0)
        let cardH: Double = (deckCardSize.height >= 34.0)
            ? Double(deckCardSize.height)
            : (isCompact ? 40.0 : 48.0)
        currentCardSize = CGSize(width: cardW, height: cardH)

        if bounds.height >= 320.0 {
            itemLayouts = DynamicPillDeckMath.upwardCardFanLayouts(
                count: itemViews.count,
                anchorX: Double(anchorPointInHost.x),
                anchorY: Double(anchorPointInHost.y),
                containerWidth: Double(bounds.width),
                containerHeight: Double(bounds.height),
                topSafeInset: max(safeTop, 44.0),
                cardWidth: cardW,
                cardHeight: cardH
            )
        } else {
            itemLayouts = DynamicPillDeckMath.arcFanItemLayouts(
                count: itemViews.count,
                preferredRadius: 112.0,
                startAngleDeg: -60.0,
                endAngleDeg: 60.0,
                anchorX: Double(anchorPointInHost.x),
                anchorY: Double(anchorPointInHost.y),
                containerWidth: Double(bounds.width),
                itemHalfWidth: cardW * 0.5,
                horizontalInset: 14.0
            )
        }

        // Borderless top guidance text positioned cleanly above the rotated upper corner of the highest fanned card
        let highestCardTop = itemLayouts.map { layout -> Double in
            let absRot = abs(layout.rotationRadians)
            let rotatedHalfH = (cardW * sin(absRot) + cardH * cos(absRot)) * 0.5
            return layout.centerY - rotatedHalfH
        }.min() ?? Double(anchorPointInHost.y - 240)
        let hintW = min(bounds.width - 40.0, 260.0)
        let hintH: CGFloat = 24.0
        let hintY = max(CGFloat(safeTop) + 18.0, CGFloat(highestCardTop) - 22.0)
        hintPill.bounds = CGRect(x: 0, y: 0, width: hintW, height: hintH)
        hintPill.center = CGPoint(x: bounds.width * 0.5, y: hintY)
        hintLabel.frame = hintPill.bounds
        updateHintCaption(hoveredKind: nil, autoFadeAfter: animated ? 1.35 : nil)

        // Pre-layout every freshly instantiated card synchronously before launching so inner labels/surfaces
        // NEVER spring outward from .zero during the emergence animation.
        for (i, item) in itemViews.enumerated() {
            let content = contents[item.kind] ?? MarcoDynamicPillCardContent(title: item.kind.displayName, subtitle: "")
            item.bounds = CGRect(origin: .zero, size: currentCardSize)
            item.configure(content: content, isCurrent: false, dark: dark, isCompact: isCompact)
            item.layoutIfNeeded()
            let layout = itemLayouts[i]
            item.baseCenter = CGPoint(x: layout.centerX, y: layout.centerY)
            item.baseRotation = CGFloat(layout.rotationRadians)
            item.baseZPosition = CGFloat(10 + i)
            item.isHovered = false

            if animated && !UIAccessibility.isReduceMotionEnabled {
                item.center = launchOriginInHost
                item.transform = CGAffineTransform(scaleX: 0.94, y: 0.94)
                item.layer.zPosition = item.baseZPosition
                item.alpha = 0
            } else {
                item.applyFanPose(
                    offsetY: 0,
                    offsetX: 0,
                    scale: 1.0,
                    rotation: item.baseRotation,
                    zPosition: item.baseZPosition,
                    alpha: 1.0
                )
            }
        }

        if !animated || UIAccessibility.isReduceMotionEnabled {
            backdropBlurView.alpha = 0.74
            backdropDimView.alpha = 1.0
            hintPill.alpha = 0.0
            hintPill.transform = .identity
            return
        }

        hintPill.transform = CGAffineTransform(translationX: 0, y: 6)
        UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            self.backdropBlurView.alpha = 0.74
            self.backdropDimView.alpha = 1.0
            self.hintPill.alpha = 0.92
            self.hintPill.transform = .identity
        }

        // Launch cards briskly and sequentially straight out from underneath the bottom Dynamic Pill card
        // (alpha reveals cleanly in 0.08s without colliding with the 0.30s position/rotation spring).
        for (i, item) in itemViews.enumerated() {
            let layout = itemLayouts[i]
            UIView.animate(
                withDuration: 0.08,
                delay: layout.staggerDelay,
                options: [.curveEaseOut, .allowUserInteraction]
            ) {
                item.alpha = 1.0
            }
            UIView.animate(
                withDuration: 0.30,
                delay: layout.staggerDelay,
                usingSpringWithDamping: 0.78,
                initialSpringVelocity: 1.05,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                item.applyFanPose(
                    offsetY: 0,
                    offsetX: 0,
                    scale: 1.0,
                    rotation: item.baseRotation,
                    zPosition: item.baseZPosition,
                    alpha: nil
                )
            }
        }
    }

    func updateDragLocation(inOverlay point: CGPoint) {
        let hitIdx = DynamicPillDeckMath.nearestUpwardCardFanIndex(
            pointX: Double(point.x),
            pointY: Double(point.y),
            layouts: itemLayouts,
            cardHalfWidth: Double(currentCardSize.width) * 0.5,
            cardHalfHeight: Double(currentCardSize.height) * 0.5
        )
        guard hitIdx != hoveredIndex else { return }
        hoveredIndex = hitIdx
        applyHoverChoreography(hoveredIndex: hitIdx, animated: true)

        if let idx = hitIdx, itemViews.indices.contains(idx) {
            selectionFeedback.selectionChanged()
            updateHintCaption(hoveredKind: itemViews[idx].kind, autoFadeAfter: 0.95)
        } else {
            fadeOutHintCaption(duration: 0.28)
        }
    }

    private func applyHoverChoreography(hoveredIndex: Int?, animated: Bool) {
        let update = {
            for (i, item) in self.itemViews.enumerated() {
                let isSelected = (hoveredIndex == i)
                item.isHovered = isSelected
                if let active = hoveredIndex {
                    if isSelected {
                        // Pop card forward with crisp 3D depth, straighten to horizontal, glide outward along curved fan
                        item.applyFanPose(
                            offsetY: -4.0,
                            offsetX: self.fanBowSign * 16.0,
                            scale: 1.075,
                            rotation: 0.0,
                            zPosition: 60.0,
                            alpha: 1.0
                        )
                    } else {
                        // Gracefully part neighboring cards above & below to match tighter fan spacing
                        let delta = i - active
                        let partY: CGFloat = delta > 0 ? -12.0 : 11.0
                        let dampAlpha: CGFloat = abs(delta) == 1 ? 0.80 : 0.66
                        item.applyFanPose(
                            offsetY: partY,
                            offsetX: 0.0,
                            scale: 0.945,
                            rotation: item.baseRotation,
                            zPosition: item.baseZPosition,
                            alpha: dampAlpha
                        )
                    }
                } else {
                    item.applyFanPose(
                        offsetY: 0,
                        offsetX: 0,
                        scale: 1.0,
                        rotation: item.baseRotation,
                        zPosition: item.baseZPosition,
                        alpha: 1.0
                    )
                }
            }
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.24,
                delay: 0,
                usingSpringWithDamping: 0.74,
                initialSpringVelocity: 0.50,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: update
            )
        } else {
            update()
        }
    }

    /// Returns the hovered card if the user dragged onto a fanned card before releasing; otherwise keeps the fan open for scrubbing/tapping.
    func commitHoveredSelectionIfAny() -> DynamicPillCardKind? {
        guard let idx = hoveredIndex, itemViews.indices.contains(idx) else {
            return nil
        }
        return itemViews[idx].kind
    }

    func dismiss(animated: Bool, completion: (() -> Void)? = nil) {
        hintFadeOutWorkItem?.cancel()
        hintFadeOutWorkItem = nil
        isUserInteractionEnabled = false
        if !animated || UIAccessibility.isReduceMotionEnabled {
            removeFromSuperview()
            completion?()
            return
        }
        UIView.animate(
            withDuration: 0.20,
            delay: 0,
            usingSpringWithDamping: 0.88,
            initialSpringVelocity: 0.25,
            options: [.beginFromCurrentState],
            animations: {
                self.backdropBlurView.alpha = 0
                self.backdropDimView.alpha = 0
                self.hintPill.alpha = 0
                self.hintPill.transform = CGAffineTransform(translationX: 0, y: -6)
                for item in self.itemViews {
                    item.center = self.launchOriginInSelf
                    item.transform = CGAffineTransform(scaleX: 0.92, y: 0.92)
                    item.alpha = 0
                }
            },
            completion: { _ in
                self.removeFromSuperview()
                completion?()
            }
        )
    }

    private func updateHintCaption(hoveredKind: DynamicPillCardKind?, autoFadeAfter delay: TimeInterval?) {
        hintFadeOutWorkItem?.cancel()
        hintFadeOutWorkItem = nil

        if let kind = hoveredKind {
            hintLabel.text = "松手打开 · \(kind.displayName)"
            if !UIAccessibility.isReduceMotionEnabled {
                UIView.animate(withDuration: 0.16, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                    self.hintPill.alpha = 0.92
                    self.hintPill.transform = .identity
                }
            }
        } else {
            hintLabel.text = "向上滑动选择卡片 · 松手直达"
        }

        if let fadeDelay = delay, !UIAccessibility.isReduceMotionEnabled {
            let work = DispatchWorkItem { [weak self] in
                self?.fadeOutHintCaption(duration: 0.55)
            }
            hintFadeOutWorkItem = work
            DispatchQueue.main.asyncAfter(deadline: .now() + fadeDelay, execute: work)
        }
    }

    private func fadeOutHintCaption(duration: TimeInterval) {
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
            self.hintPill.alpha = 0.0
            self.hintPill.transform = CGAffineTransform(translationX: 0, y: -4)
        }
    }

    @objc private func handleOverlayScrubPan(_ pan: UIPanGestureRecognizer) {
        let pt = pan.location(in: self)
        switch pan.state {
        case .began, .changed:
            updateDragLocation(inOverlay: pt)
        case .ended:
            if let chosen = commitHoveredSelectionIfAny() {
                onSelectKind?(chosen)
            } else {
                hoveredIndex = nil
                applyHoverChoreography(hoveredIndex: nil, animated: true)
                fadeOutHintCaption(duration: 0.24)
            }
        case .cancelled, .failed:
            hoveredIndex = nil
            applyHoverChoreography(hoveredIndex: nil, animated: true)
            fadeOutHintCaption(duration: 0.24)
        default:
            break
        }
    }

    @objc private func handleBackdropTapped() {
        MarcoHaptics.selection()
        onDismiss?()
    }

    @objc private func handleItemTapped(_ sender: MarcoArcFanCardItemView) {
        MarcoHaptics.selection()
        onSelectKind?(sender.kind)
    }
}

// MARK: - Native iOS Tactile Dynamic Pill Dock

/// Native UIKit tactile Dynamic Pill Dock delivering the refined Android `MobileDynamicPill`
/// ceramic/gemstone card deck craftsmanship in pure Core Animation, augmented with:
/// 1. 360-degree omni-directional peel-and-tuck stacked card physics (`DynamicPillDeckMath`).
/// 2. Long-press macOS Dock-style curved semi-arc fan-out showcase (`MarcoDynamicPillArcFanOverlay`).
/// 3. Scroll-down morph into a sleek centered slim `Logo + Marco Movie` capsule that springs back
///    to the full Dynamic Pill when scrolling stops.
public final class MarcoDynamicPillDockView: UIView, UIPointerInteractionDelegate, UIGestureRecognizerDelegate {
    public static let expandedHeight: CGFloat = 64.0
    public static let compactLandscapeHeight: CGFloat = 54.0
    public static let slimMinimizedHeight: CGFloat = 38.0
    public static let slimMinimizedWidth: CGFloat = 166.0
    public static let pillSpacing: CGFloat = 10.0

    // MARK: - Public Callbacks & State

    public var onTapCard: ((DynamicPillCardKind) -> Void)?
    public var onSelectSearch: (() -> Void)?
    public var onSelectSettings: (() -> Void)?
    public var onMenuAction: ((MarcoDockMenuAction) -> Void)?
    public var onRequestSwitchToClassicDock: (() -> Void)?
    public var onSelectSection: ((AppSection) -> Void)?
    public var onTapSlimBrandCard: (() -> Void)?

    public private(set) var frontCard: DynamicPillCardKind = .brand
    public private(set) var selectedSection: AppSection = .home
    public private(set) var scrollCondenseProgress: CGFloat = 0.0
    public private(set) var isScrollMinimized: Bool = false
    public private(set) var isOverDarkBackdrop: Bool = false
    public private(set) var adaptiveBackdropTint: UIColor?

    private var effectiveDarkAppearance: Bool {
        traitCollection.userInterfaceStyle == .dark || isOverDarkBackdrop
    }

    public var isCompactLandscape: Bool = false {
        didSet {
            guard isCompactLandscape != oldValue else { return }
            applyCompactMetrics()
        }
    }

    public var currentDockHeight: CGFloat {
        isCompactLandscape ? Self.compactLandscapeHeight : Self.expandedHeight
    }

    /// Harmonizes the Dynamic Pill surface with immersive dark cinema Hero backdrops even in Light Mode,
    /// seamlessly transitioning back to Light Ceramic once scrolled onto light canvas or secondary tabs.
    public func setOverDarkBackdrop(_ overDark: Bool, tintColor: UIColor? = nil, animated: Bool = true) {
        let polarityChanged = (isOverDarkBackdrop != overDark)
        let tintChanged: Bool = {
            switch (adaptiveBackdropTint, tintColor) {
            case (nil, nil): return false
            case (let a?, let b?): return !a.approximatelyEqualsRGBA(b, tolerance: 0.01)
            default: return true
            }
        }()
        guard polarityChanged || tintChanged else { return }
        isOverDarkBackdrop = overDark
        adaptiveBackdropTint = tintColor

        let allowAnimation = animated
            && window != nil
            && !isDraggingDeck
            && !isAnimatingDeck
            && !UIAccessibility.isReduceMotionEnabled
        // Never snapshot `self` with `UIView.transition(with: self, .transitionCrossDissolve)`:
        // `bottomMistBlurView` and outer drop shadows intentionally extend outside `self.bounds`, and
        // snapshotting mid-120Hz scroll morph or on 6s Hero slide changes causes clipping and ghosting.
        refreshMaterialsAndPalette(animated: allowAnimation)
    }

    // MARK: - Testing Hooks

    public var effectiveDarkAppearanceForTesting: Bool {
        effectiveDarkAppearance
    }

    public var outerCapsuleViewForTesting: UIView {
        capsuleShadowContainer
    }

    public var searchActionButtonForTesting: UIButton {
        searchButton
    }

    public var settingsActionButtonForTesting: UIButton {
        settingsButton
    }

    public var deckActionButtonForTesting: UIButton {
        deckTapControl
    }

    public var slimBrandButtonForTesting: UIButton {
        slimBrandButton
    }

    public var bottomMistBlurViewForTesting: UIView {
        bottomMistBlurView
    }

    public var isArcFanPresentedForTesting: Bool {
        activeArcFanOverlay?.superview != nil
    }

    public var arcFanItemCountForTesting: Int {
        activeArcFanOverlay?.itemCount ?? 0
    }

    public var arcFanPresentedKindsForTesting: [DynamicPillCardKind] {
        activeArcFanOverlay?.presentedKindsForTesting ?? []
    }

    public var arcFanCardSizeForTesting: CGSize {
        activeArcFanOverlay?.currentCardSizeForTesting ?? .zero
    }

    public var deckCardSizeForTesting: CGSize {
        currentDeckFrameInStage.size
    }

    public func presentArcFanForTesting(animated: Bool = false) {
        presentArcFanOverlay(animated: animated)
    }

    public func dismissArcFanForTesting(animated: Bool = false) {
        dismissArcFanIfNeeded(animated: animated)
    }

    public func cardContentForTesting(_ kind: DynamicPillCardKind) -> MarcoDynamicPillCardContent {
        cardContents[kind] ?? MarcoDynamicPillCardContent(title: kind.displayName, subtitle: "")
    }

    /// Deterministic test helper to advance to the next card cleanly without gesture flakiness.
    public func advanceCardForTesting(animated: Bool = false) {
        if animated && !UIAccessibility.isReduceMotionEnabled {
            performPeelAndTuck(direction: CGPoint(x: 0, y: -1), startOffset: .zero)
        } else {
            frontCard = frontCard.next
            syncVisibleCards()
            triggerBrandHintIfNeeded()
        }
    }

    // MARK: - Subviews

    private final class WeakDisplayLinkTarget: NSObject {
        private let handler: (CADisplayLink) -> Void

        init(_ handler: @escaping (CADisplayLink) -> Void) {
            self.handler = handler
        }

        @objc func tick(_ link: CADisplayLink) {
            handler(link)
        }
    }

    private struct TuckAnimationState {
        let outgoingKind: DynamicPillCardKind
        let incomingKind: DynamicPillCardKind
        let startOffset: CGPoint
        let direction: CGPoint
        let releaseVelocity: CGPoint
        let startTiltRadians: Double
        let startPitchRadians: Double
        let startYawRadians: Double
        let startScale: Double
        let startElevationZ: Double
        let startRevealProgress: CGFloat
        let startTime: CFTimeInterval
        let duration: CFTimeInterval
    }

    // Scroll-down delicate bottom-edge progressive blur mist band (replaces clunky shrunk card)
    private let bottomMistBlurView = UIVisualEffectView(effect: nil)
    private let bottomMistMaskLayer = CAGradientLayer()
    private let bottomMistScrimLayer = CAGradientLayer()

    private let capsuleShadowContainer = UIView()
    private let capsuleClipView = UIView()
    private let capsuleBlurView = UIVisualEffectView(effect: nil)
    private let capsuleGradientLayer = CAGradientLayer()
    private let capsuleRimLayer = CAGradientLayer()
    private let capsuleRimMaskLayer = CAShapeLayer()
    private let capsuleInnerHighlightLayer = CAGradientLayer()

    // Full Dynamic Pill content row (4 visible depth cards + flying peel-and-tuck card)
    private let fullContentContainer = UIView()
    private let deckStageView = UIView()
    private let rearCard3View = MarcoTactilePillCardView()
    private let rearCard2View = MarcoTactilePillCardView()
    private let rearCard1View = MarcoTactilePillCardView()
    private let frontCardView = MarcoTactilePillCardView()
    private let flyingCardView = MarcoTactilePillCardView()
    private let deckTapControl = UIButton(type: .custom)

    private let dividerView = UIView()
    private let searchButton = MarcoTactileCircleButton(type: .custom)
    private let settingsButton = MarcoTactileCircleButton(type: .custom)

    // Scroll-down borderless floating official Brand Wordmark (BrandHorizontalDark / Light) over bottom mist
    private let slimBrandButton = UIButton(type: .custom)
    private let slimWordmarkImageView = UIImageView()
    private let slimFallbackMarkImageView = UIImageView()

    private var heightConstraint: NSLayoutConstraint?
    private var currentDeckFrameInStage: CGRect = .zero
    private var activeArcFanOverlay: MarcoDynamicPillArcFanOverlay?
    private var deckPanGesture: UIPanGestureRecognizer?
    private var deckLongPressGesture: UILongPressGestureRecognizer?

    // 120Hz physics display links (weak proxy -> zero retain cycles)
    private var scrollMorphDisplayLink: CADisplayLink?
    private var scrollMorphTarget: CGFloat = 0.0
    private var scrollMorphVelocity: CGFloat = 0.0
    private var scrollMorphLastTimestamp: CFTimeInterval = 0.0

    private var tuckDisplayLink: CADisplayLink?
    private var tuckState: TuckAnimationState?

    // MARK: - Live Data & Physics State

    private var cardContents: [DynamicPillCardKind: MarcoDynamicPillCardContent] = [
        .brand: MarcoDynamicPillCardContent(title: "Marco Movie", subtitle: "点击回到首页顶部"),
        .resume: MarcoDynamicPillCardContent(title: "继续观看", subtitle: "播放影片后自动出现在这里", badge: "续播"),
        .source: MarcoDynamicPillCardContent(title: "切换片源", subtitle: "轻点一键切换片源", badge: "换源"),
        .live: MarcoDynamicPillCardContent(title: "电视直播", subtitle: "轻点进入高清频道直播", badge: "直播"),
        .cloud: MarcoDynamicPillCardContent(title: "云盘中心", subtitle: "管理网盘账号与个人媒体库", badge: "网盘"),
        .favorites: MarcoDynamicPillCardContent(title: "追剧收藏", subtitle: "轻点查看收藏与我的片单", badge: "收藏"),
    ]

    private var hasWatchHistory: Bool = false
    private var isDraggingDeck: Bool = false
    private var isAnimatingDeck: Bool = false
    private var pendingPlaybackReturn: Bool = false
    private var brandHintDismissWorkItem: DispatchWorkItem?
    private let selectionFeedback = UISelectionFeedbackGenerator()

    // MARK: - Init & Lifecycle

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setupHierarchy()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        brandHintDismissWorkItem?.cancel()
        stopScrollMorphDisplayLink()
        stopTuckDisplayLink()
        NotificationCenter.default.removeObserver(self)
    }

    public override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: currentDockHeight)
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            if traitCollection.verticalSizeClass == .compact {
                isCompactLandscape = true
            }
            refreshMaterialsAndPalette()
            rebuildActionMenus()
            triggerBrandHintIfNeeded()
        } else {
            brandHintDismissWorkItem?.cancel()
            brandHintDismissWorkItem = nil
            stopScrollMorphDisplayLink()
            finishTuckImmediatelyIfNeeded()
            dismissArcFanIfNeeded(animated: false)
        }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            refreshMaterialsAndPalette()
            rebuildActionMenus()
        }
        if previousTraitCollection?.verticalSizeClass != traitCollection.verticalSizeClass,
           traitCollection.verticalSizeClass != .unspecified
        {
            isCompactLandscape = (traitCollection.verticalSizeClass == .compact)
        }
    }

    // MARK: - Setup

    private func setupHierarchy() {
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        accessibilityIdentifier = "marco.dynamic_pill.container"

        let hC = heightAnchor.constraint(equalToConstant: currentDockHeight)
        heightConstraint = hC
        hC.isActive = true

        // 0. Delicate bottom-edge progressive blur mist band (shown smoothly while scrolling down)
        bottomMistBlurView.isUserInteractionEnabled = false
        bottomMistBlurView.alpha = 0
        bottomMistBlurView.isHidden = true
        bottomMistBlurView.accessibilityIdentifier = "marco.dynamic_pill.bottom_mist"
        bottomMistScrimLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        bottomMistScrimLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        bottomMistScrimLayer.locations = [0.0, 0.34, 0.72, 1.0]
        bottomMistBlurView.contentView.layer.addSublayer(bottomMistScrimLayer)

        bottomMistMaskLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        bottomMistMaskLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        bottomMistMaskLayer.colors = [
            UIColor.clear.cgColor,
            UIColor.white.withAlphaComponent(0.24).cgColor,
            UIColor.white.withAlphaComponent(0.78).cgColor,
            UIColor.white.cgColor,
        ]
        bottomMistMaskLayer.locations = [0.0, 0.30, 0.68, 1.0]
        bottomMistBlurView.layer.mask = bottomMistMaskLayer
        insertSubview(bottomMistBlurView, at: 0)

        // 1. Sculpted outer frosted-capsule shell (shadow container + clipped blur/gradient surface)
        capsuleShadowContainer.backgroundColor = .clear
        capsuleShadowContainer.clipsToBounds = false
        capsuleShadowContainer.accessibilityIdentifier = "marco.dynamic_pill.shell"
        addSubview(capsuleShadowContainer)

        capsuleClipView.backgroundColor = .clear
        capsuleClipView.layer.cornerCurve = .continuous
        capsuleClipView.clipsToBounds = true
        capsuleShadowContainer.addSubview(capsuleClipView)

        capsuleBlurView.isUserInteractionEnabled = false
        capsuleClipView.addSubview(capsuleBlurView)

        capsuleGradientLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        capsuleGradientLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        capsuleClipView.layer.addSublayer(capsuleGradientLayer)

        capsuleRimLayer.startPoint = CGPoint(x: 0.5, y: 0.0)
        capsuleRimLayer.endPoint = CGPoint(x: 0.5, y: 1.0)
        capsuleRimMaskLayer.fillColor = UIColor.clear.cgColor
        capsuleRimMaskLayer.strokeColor = UIColor.black.cgColor
        capsuleRimLayer.mask = capsuleRimMaskLayer
        capsuleClipView.layer.addSublayer(capsuleRimLayer)

        capsuleInnerHighlightLayer.startPoint = CGPoint(x: 0.06, y: 0.5)
        capsuleInnerHighlightLayer.endPoint = CGPoint(x: 0.94, y: 0.5)
        capsuleInnerHighlightLayer.locations = [0.0, 0.25, 0.75, 1.0]
        capsuleClipView.layer.addSublayer(capsuleInnerHighlightLayer)

        // 2. Full Dynamic Pill content row (unclipped so cards peel & tuck freely in 360°)
        fullContentContainer.backgroundColor = .clear
        fullContentContainer.clipsToBounds = false
        capsuleShadowContainer.addSubview(fullContentContainer)

        deckStageView.backgroundColor = .clear
        deckStageView.clipsToBounds = false
        deckStageView.accessibilityIdentifier = "marco.dynamic_pill.deck"
        fullContentContainer.addSubview(deckStageView)

        rearCard3View.layer.zPosition = 0
        rearCard2View.layer.zPosition = 60
        rearCard1View.layer.zPosition = 120
        frontCardView.layer.zPosition = 180
        flyingCardView.layer.zPosition = 260
        flyingCardView.isHidden = true
        flyingCardView.alpha = 0

        deckStageView.addSubview(rearCard3View)
        deckStageView.addSubview(rearCard2View)
        deckStageView.addSubview(rearCard1View)
        deckStageView.addSubview(frontCardView)
        deckStageView.addSubview(flyingCardView)

        deckTapControl.backgroundColor = .clear
        deckTapControl.isExclusiveTouch = true
        deckTapControl.layer.zPosition = 320
        deckTapControl.accessibilityIdentifier = "marco.dynamic_pill.deck_button"
        deckTapControl.accessibilityHint = "轻点打开，任意方向轻滑切换并堆叠到底部，长按向上扇形展开卡片"
        deckTapControl.addTarget(self, action: #selector(handleDeckTouchDown), for: .touchDown)
        deckTapControl.addTarget(self, action: #selector(handleDeckTouchCancel), for: [.touchDragExit, .touchCancel])
        deckTapControl.addTarget(self, action: #selector(handleDeckTapped), for: .touchUpInside)
        deckTapControl.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "下一张卡片") { [weak self] _ in
                guard let self = self, !self.isAnimatingDeck else { return false }
                self.performPeelAndTuck(direction: CGPoint(x: 0, y: -1), startOffset: .zero)
                return true
            },
            UIAccessibilityCustomAction(name: "扇形展开快捷卡片") { [weak self] _ in
                self?.presentArcFanOverlay(animated: true)
                return true
            },
        ]
        deckStageView.addSubview(deckTapControl)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleDeckPan(_:)))
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = true
        pan.delegate = self
        deckTapControl.addGestureRecognizer(pan)
        deckPanGesture = pan

        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleDeckLongPress(_:)))
        longPress.minimumPressDuration = 0.34
        longPress.allowableMovement = 14.0
        longPress.delegate = self
        deckTapControl.addGestureRecognizer(longPress)
        deckLongPressGesture = longPress

        dividerView.isUserInteractionEnabled = false
        fullContentContainer.addSubview(dividerView)

        configureActionButton(
            searchButton,
            identifier: "marco.dynamic_pill.search",
            label: "搜索",
            action: #selector(handleSearchTapped)
        )
        configureActionButton(
            settingsButton,
            identifier: "marco.dynamic_pill.settings",
            label: "设置",
            action: #selector(handleSettingsTapped)
        )
        settingsButton.showsMenuAsPrimaryAction = false
        settingsButton.accessibilityHint = "轻点打开设置，长按呼出设置快捷菜单与底栏样式切换"

        fullContentContainer.addSubview(searchButton)
        fullContentContainer.addSubview(settingsButton)

        // 3. Borderless floating official Brand Wordmark (floats cleanly over bottom mist while scrolling)
        slimBrandButton.backgroundColor = .clear
        slimBrandButton.layer.borderWidth = 0
        slimBrandButton.layer.cornerRadius = 0
        slimBrandButton.alpha = 0
        slimBrandButton.isHidden = true
        slimBrandButton.accessibilityIdentifier = "marco.dynamic_pill.slim_brand"
        slimBrandButton.accessibilityLabel = "Marco Movie，轻点回到首页顶部"
        slimBrandButton.addTarget(self, action: #selector(handleSlimBrandTapped), for: .touchUpInside)
        addSubview(slimBrandButton)

        slimWordmarkImageView.contentMode = .scaleAspectFit
        slimWordmarkImageView.clipsToBounds = false
        slimWordmarkImageView.isUserInteractionEnabled = false
        slimBrandButton.addSubview(slimWordmarkImageView)

        slimFallbackMarkImageView.contentMode = .scaleAspectFit
        slimFallbackMarkImageView.isHidden = true
        slimFallbackMarkImageView.isUserInteractionEnabled = false
        slimBrandButton.addSubview(slimFallbackMarkImageView)

        accessibilityElements = [deckTapControl, searchButton, settingsButton, slimBrandButton]

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleReduceTransparencyChanged),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
            object: nil
        )

        refreshMaterialsAndPalette()
        syncVisibleCards()
        rebuildActionMenus()
    }

    private func configureActionButton(
        _ button: MarcoTactileCircleButton,
        identifier: String,
        label: String,
        action: Selector
    ) {
        button.accessibilityIdentifier = identifier
        button.accessibilityLabel = label
        button.isExclusiveTouch = true
        if #available(iOS 17.0, *) {
            button.isSymbolAnimationEnabled = true
        }
        button.addTarget(self, action: action, for: .touchUpInside)
        button.addInteraction(UIPointerInteraction(delegate: self))
    }

    // MARK: - Public Data & State API

    public func updateCard(_ kind: DynamicPillCardKind, content: MarcoDynamicPillCardContent) {
        let previous = cardContents[kind]
        cardContents[kind] = content
        if kind == .resume {
            hasWatchHistory = (content.progress != nil) || (content.poster != nil) || (content.title != "继续观看")
        }
        if previous != content && !isDraggingDeck && !isAnimatingDeck {
            syncVisibleCards()
        } else if previous != content, kind == frontCard {
            frontCardView.configure(kind: kind, content: content, darkOverride: effectiveDarkAppearance, shadowStrength: 1.0)
            updateDeckAccessibility()
        }
    }

    public func setHasWatchHistory(_ hasHistory: Bool) {
        hasWatchHistory = hasHistory
    }

    /// Strict playback-return Resume activation: smoothly brings `.resume` to the front when history exists.
    public func markPlaybackReturned(animated: Bool = true) {
        guard hasWatchHistory else { return }
        if isDraggingDeck || isAnimatingDeck {
            pendingPlaybackReturn = true
            return
        }
        let target = DynamicPillDeckMath.resolveCardOnPlaybackReturn(
            current: frontCard,
            hasWatchHistory: hasWatchHistory
        )
        guard target != frontCard else {
            syncVisibleCards()
            return
        }
        frontCard = target
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(
                with: frontCardView,
                duration: 0.24,
                options: [.transitionCrossDissolve, .allowUserInteraction],
                animations: {
                    self.syncVisibleCards()
                }
            )
        } else {
            syncVisibleCards()
        }
    }

    public func setSelectedSection(_ section: AppSection, animated: Bool) {
        let normalized: AppSection = (section == .discover) ? .home : section
        let changed = (selectedSection != normalized)
        selectedSection = normalized
        refreshActionButtonsAppearance()
        if changed {
            rebuildActionMenus()
        }
    }

    /// Morphs smoothly via a 120Hz critically-damped spring between the full Dynamic Pill
    /// (`minimized = false`) and the slim official brand-wordmark capsule (`minimized = true`).
    public func setScrollMinimized(_ minimized: Bool, animated: Bool) {
        if minimized && (isDraggingDeck || isAnimatingDeck || activeArcFanOverlay != nil) {
            return
        }
        let target: CGFloat = minimized ? 1.0 : 0.0
        let targetChanged = (isScrollMinimized != minimized) || abs(scrollMorphTarget - target) > 0.001
        isScrollMinimized = minimized
        scrollMorphTarget = target

        if !animated || UIAccessibility.isReduceMotionEnabled || window == nil {
            stopScrollMorphDisplayLink()
            scrollMorphVelocity = 0.0
            scrollCondenseProgress = target
            applyScrollMorphGeometry(progress: target)
            return
        }
        guard targetChanged || abs(scrollCondenseProgress - target) > 0.002 else { return }
        startScrollMorphDisplayLink()
    }

    /// Backwards-compatible scroll condense hook used by `RootNavigationCoordinator`.
    public func updateScrollCondenseProgress(_ progress: CGFloat) {
        let clamped = min(1.0, max(0.0, progress))
        setScrollMinimized(clamped >= 0.5, animated: true)
    }

    /// Backwards-compatible scroll settle hook used by `RootNavigationCoordinator`.
    public func settleScrollCondenseProgress(_ progress: CGFloat, animated: Bool) {
        let clamped = min(1.0, max(0.0, progress))
        setScrollMinimized(clamped >= 0.5, animated: animated)
    }

    public func dismissArcFanIfNeeded(animated: Bool = true) {
        guard let overlay = activeArcFanOverlay else { return }
        activeArcFanOverlay = nil
        overlay.dismiss(animated: animated)
    }

    // MARK: - 120Hz Fluid Spring Scroll Morph Engine

    private func startScrollMorphDisplayLink() {
        guard scrollMorphDisplayLink == nil else { return }
        scrollMorphLastTimestamp = CACurrentMediaTime()
        let proxy = WeakDisplayLinkTarget { [weak self] link in
            guard let self = self else {
                link.invalidate()
                return
            }
            self.handleScrollMorphTick(link)
        }
        let link = CADisplayLink(target: proxy, selector: #selector(WeakDisplayLinkTarget.tick(_:)))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.add(to: .main, forMode: .common)
        scrollMorphDisplayLink = link
    }

    private func stopScrollMorphDisplayLink() {
        scrollMorphDisplayLink?.invalidate()
        scrollMorphDisplayLink = nil
    }

    @objc private func handleScrollMorphTick(_ link: CADisplayLink) {
        let now = link.timestamp
        let rawDt = (scrollMorphLastTimestamp > 0) ? (now - scrollMorphLastTimestamp) : (1.0 / 60.0)
        scrollMorphLastTimestamp = now
        let dt = CGFloat(min(0.032, max(0.004, rawDt)))

        // Smooth critically/gently-damped spring: snappy expand, graceful silk shrink
        let stiffness: CGFloat = (scrollMorphTarget > 0.5) ? 185.0 : 215.0
        let damping: CGFloat = (scrollMorphTarget > 0.5) ? 25.5 : 24.0
        let displacement = scrollCondenseProgress - scrollMorphTarget
        let acceleration = -stiffness * displacement - damping * scrollMorphVelocity
        scrollMorphVelocity += acceleration * dt
        scrollCondenseProgress += scrollMorphVelocity * dt

        if abs(scrollCondenseProgress - scrollMorphTarget) < 0.0012 && abs(scrollMorphVelocity) < 0.004 {
            scrollCondenseProgress = scrollMorphTarget
            scrollMorphVelocity = 0.0
            applyScrollMorphGeometry(progress: scrollCondenseProgress)
            stopScrollMorphDisplayLink()
            return
        }

        // Clamp visual overshoot gently within subtle elastic bounds [-0.03, 1.03]
        let visualProgress = min(1.03, max(-0.03, scrollCondenseProgress))
        applyScrollMorphGeometry(progress: visualProgress)
    }

    // MARK: - Layout

    private func applyCompactMetrics() {
        heightConstraint?.constant = currentDockHeight
        for card in [rearCard3View, rearCard2View, rearCard1View, frontCardView, flyingCardView] {
            card.setCompactMetrics(isCompactLandscape)
        }
        searchButton.setVisualDiameter(isCompactLandscape ? 38.0 : 42.0)
        settingsButton.setVisualDiameter(isCompactLandscape ? 38.0 : 42.0)
        refreshActionButtonsAppearance()
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        applyScrollMorphGeometry(progress: scrollCondenseProgress)
    }

    private func applyScrollMorphGeometry(progress rawProgress: CGFloat) {
        let cw = bounds.width
        let ch = bounds.height
        guard cw > 1.0, ch > 1.0 else { return }

        let p = min(1.0, max(0.0, rawProgress))
        let elasticP = rawProgress // allows micro-spring settle on dimensions without breaking alpha
        let fullH = min(currentDockHeight, ch)
        let slimW = min(Self.slimMinimizedWidth, cw)
        let slimH = min(Self.slimMinimizedHeight, fullH)

        // Anchor the floating borderless logo softly inside the bottom-edge mist above the Home Indicator
        let logoCenterY = ch - 14.0
        let restShellCenterY = ch - fullH * 0.5
        let targetW = max(slimW * 0.92, min(cw * 1.02, cw + (slimW - cw) * elasticP))
        let targetH = max(slimH * 0.92, min(fullH * 1.02, fullH + (slimH - fullH) * elasticP))
        let targetCenterY = restShellCenterY + (logoCenterY - restShellCenterY) * elasticP
        let shellFrame = CGRect(
            x: (cw - targetW) * 0.5,
            y: targetCenterY - targetH * 0.5,
            width: targetW,
            height: targetH
        )
        let radius = targetH * 0.5
        let scale = window?.screen.scale ?? UIScreen.main.scale
        let pixel = 1.0 / max(scale, 1.0)

        let morph = DynamicPillDeckMath.scrollMorphSample(progress: Double(p))
        let showFull = morph.fullContentAlpha > 0.01

        // Smooth edge-to-edge bottom mist fade (`0 -> 0.94`) synchronized with scroll hide/reveal
        let mistT = min(1.0, max(0.0, (p - 0.16) / 0.76))
        let mistAlpha = mistT * mistT * (3.0 - 2.0 * mistT) * 0.94

        let hostWidth = superview?.bounds.width ?? (cw + 128.0)
        let hostOriginX = superview.map { convert(CGPoint(x: $0.bounds.minX, y: 0), from: $0).x } ?? -64.0
        let hostBottomY = superview.map { convert(CGPoint(x: 0, y: $0.bounds.maxY), from: $0).y } ?? (ch + 28.0)
        let mistHeight: CGFloat = 92.0
        let mistFrame = CGRect(
            x: hostOriginX - 4.0,
            y: hostBottomY - mistHeight,
            width: hostWidth + 8.0,
            height: mistHeight + 4.0
        )

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // 0. Delicate bottom-edge progressive blur mist band (edge-to-edge, zero hard cutoff line)
        bottomMistBlurView.frame = mistFrame
        bottomMistMaskLayer.frame = bottomMistBlurView.bounds
        bottomMistScrimLayer.frame = bottomMistBlurView.bounds
        bottomMistBlurView.alpha = mistAlpha
        bottomMistBlurView.isHidden = mistAlpha <= 0.008

        // 1. Complete Dynamic Pill shell (dissolves smoothly into mist while scrolling; blooms upward from logo on stop)
        capsuleShadowContainer.frame = shellFrame
        capsuleShadowContainer.alpha = CGFloat(morph.fullContentAlpha)
        capsuleShadowContainer.isHidden = !showFull
        capsuleShadowContainer.isUserInteractionEnabled = (p < 0.5)
        capsuleShadowContainer.layer.shadowPath = UIBezierPath(
            roundedRect: capsuleShadowContainer.bounds,
            cornerRadius: radius
        ).cgPath

        capsuleClipView.frame = capsuleShadowContainer.bounds
        capsuleClipView.layer.cornerRadius = radius
        capsuleBlurView.frame = capsuleClipView.bounds
        capsuleGradientLayer.frame = capsuleClipView.bounds
        capsuleRimLayer.frame = capsuleClipView.bounds
        capsuleRimMaskLayer.lineWidth = pixel * 1.15
        capsuleRimMaskLayer.path = UIBezierPath(
            roundedRect: capsuleClipView.bounds.insetBy(dx: pixel * 0.6, dy: pixel * 0.6),
            cornerRadius: max(1.0, radius - pixel * 0.6)
        ).cgPath
        capsuleInnerHighlightLayer.frame = CGRect(
            x: radius * 0.55,
            y: pixel,
            width: max(0.0, targetW - radius * 1.10),
            height: pixel
        )

        // 2. Full Dynamic Pill content geometry (non-overlapping 2-phase fade + upward bloom scale)
        let fullBounds = CGRect(x: 0, y: 0, width: cw, height: fullH)
        fullContentContainer.bounds = fullBounds
        fullContentContainer.center = CGPoint(x: targetW * 0.5, y: targetH * 0.5)
        fullContentContainer.alpha = CGFloat(morph.fullContentAlpha)
        fullContentContainer.transform = CGAffineTransform(
            translationX: 0,
            y: CGFloat(morph.fullContentOffsetY)
        ).scaledBy(
            x: CGFloat(morph.fullContentScale),
            y: CGFloat(morph.fullContentScale)
        )
        fullContentContainer.isHidden = !showFull
        fullContentContainer.isUserInteractionEnabled = (p < 0.5)

        let sidePad: CGFloat = 10.0
        let btnHitSide: CGFloat = 44.0
        let btnVisualSide: CGFloat = isCompactLandscape ? 38.0 : 42.0
        let btnGap: CGFloat = isCompactLandscape ? 2.0 : 4.0
        let dividerGap: CGFloat = 7.0

        searchButton.setVisualDiameter(btnVisualSide)
        settingsButton.setVisualDiameter(btnVisualSide)

        let settingsX = cw - sidePad - btnHitSide
        let searchX = settingsX - btnGap - btnHitSide
        let btnY = (fullH - btnHitSide) * 0.5
        settingsButton.frame = CGRect(x: settingsX, y: btnY, width: btnHitSide, height: btnHitSide)
        searchButton.frame = CGRect(x: searchX, y: btnY, width: btnHitSide, height: btnHitSide)

        let divH: CGFloat = isCompactLandscape ? 22.0 : 28.0
        let divX = searchX - dividerGap - pixel
        dividerView.frame = CGRect(x: divX, y: (fullH - divH) * 0.5, width: pixel, height: divH)

        let deckW = max(132.0, divX - dividerGap - sidePad)
        deckStageView.frame = CGRect(x: sidePad, y: 0, width: deckW, height: fullH)

        let cardH = max(38.0, fullH - (isCompactLandscape ? 14.0 : 16.0))
        let cardFrame = CGRect(x: 0, y: (fullH - cardH) * 0.5 - 2.0, width: deckW, height: cardH)
        currentDeckFrameInStage = cardFrame
        deckTapControl.frame = CGRect(x: 0, y: 0, width: deckW, height: fullH)

        if !isDraggingDeck && !isAnimatingDeck {
            let cardCenter = CGPoint(x: cardFrame.midX, y: cardFrame.midY)
            for card in [rearCard3View, rearCard2View, rearCard1View, frontCardView, flyingCardView] {
                card.bounds = CGRect(origin: .zero, size: cardFrame.size)
                card.center = cardCenter
            }
            applyRestingStackTransforms()
        }

        // 3. Borderless floating official Brand Wordmark (`BrandHorizontalDark` / `BrandHorizontalLight`)
        let brandH: CGFloat = 34.0
        slimBrandButton.bounds = CGRect(x: 0, y: 0, width: slimW, height: brandH)
        slimBrandButton.center = CGPoint(x: cw * 0.5, y: logoCenterY)
        slimBrandButton.alpha = CGFloat(morph.slimBrandAlpha)
        slimBrandButton.transform = CGAffineTransform(
            translationX: 0,
            y: CGFloat(morph.slimBrandOffsetY)
        ).scaledBy(
            x: CGFloat(morph.slimBrandScale),
            y: CGFloat(morph.slimBrandScale)
        )
        let showSlim = morph.slimBrandAlpha > 0.01
        slimBrandButton.isHidden = !showSlim
        slimBrandButton.isUserInteractionEnabled = (p >= 0.5)

        let wordmarkH: CGFloat = 22.0
        let wordmarkW = max(92.0, slimW - 20.0)
        slimWordmarkImageView.frame = CGRect(
            x: (slimW - wordmarkW) * 0.5,
            y: (brandH - wordmarkH) * 0.5,
            width: wordmarkW,
            height: wordmarkH
        )
        let markSide: CGFloat = 22.0
        slimFallbackMarkImageView.frame = CGRect(
            x: (slimW - markSide) * 0.5,
            y: (brandH - markSide) * 0.5,
            width: markSide,
            height: markSide
        )

        CATransaction.commit()
    }

    private func applyRestingStackTransforms() {
        frontCardView.layer.zPosition = 180
        frontCardView.alpha = 1.0
        frontCardView.transform = .identity

        rearCard1View.layer.zPosition = 120
        rearCard1View.alpha = 0.96
        rearCard1View.layer.transform = Self.makeCard3DTransform(
            tx: 0,
            ty: 3.6,
            tz: 0.0,
            pitch: -0.028,
            yaw: 0,
            tilt: 0,
            scale: 0.945
        )

        rearCard2View.layer.zPosition = 60
        rearCard2View.alpha = 0.84
        rearCard2View.transform = CGAffineTransform(translationX: 0, y: 7.0).scaledBy(x: 0.89, y: 0.89)

        rearCard3View.layer.zPosition = 0
        rearCard3View.alpha = 0.72
        rearCard3View.transform = CGAffineTransform(translationX: 0, y: 10.2).scaledBy(x: 0.85, y: 0.85)
    }

    /// Pass transparent gutter & bottom-mist touches cleanly to feed content underneath.
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled else { return nil }
        if !slimBrandButton.isHidden, slimBrandButton.alpha > 0.1, slimBrandButton.isUserInteractionEnabled {
            let ptInBrand = convert(point, to: slimBrandButton)
            if slimBrandButton.bounds.insetBy(dx: -8.0, dy: -8.0).contains(ptInBrand) {
                return slimBrandButton
            }
            if capsuleShadowContainer.isHidden || capsuleShadowContainer.alpha <= 0.05 {
                return nil
            }
        }
        guard !capsuleShadowContainer.isHidden, capsuleShadowContainer.alpha > 0.05 else { return nil }
        let ptInShell = convert(point, to: capsuleShadowContainer)
        guard capsuleShadowContainer.bounds.contains(ptInShell) else { return nil }
        guard let hit = super.hitTest(point, with: event) else { return nil }
        if hit === self || hit === bottomMistBlurView || hit === capsuleShadowContainer || hit === capsuleClipView || hit === fullContentContainer || hit === deckStageView {
            return nil
        }
        return hit
    }

    // MARK: - Materials & Appearance

    @objc private func handleReduceTransparencyChanged() {
        refreshMaterialsAndPalette()
        setNeedsLayout()
    }

    private func refreshMaterialsAndPalette(animated: Bool = false) {
        let dark = effectiveDarkAppearance
        let reduceTrans = UIAccessibility.isReduceTransparencyEnabled
        let canvasColor = dark
            ? (adaptiveBackdropTint ?? UIColor(red: 0.043, green: 0.047, blue: 0.063, alpha: 1.0))
            : MarcoColors.canvasBackground.resolvedColor(with: traitCollection)

        // When floating over an immersive dark cinema Hero (including in Light Mode), harmonize the
        // smoked obsidian capsule gently with the Hero's live extracted backdrop color.
        let darkTopBase = MarcoDynamicPillPalette.hex(0xFF171B26)
        let darkBotBase = MarcoDynamicPillPalette.hex(0xFF0A0D15)
        let resolvedDarkTop: UIColor = (isOverDarkBackdrop ? adaptiveBackdropTint : nil)
            .map { darkTopBase.blended(with: $0, fraction: 0.34) } ?? darkTopBase
        let resolvedDarkBot: UIColor = (isOverDarkBackdrop ? adaptiveBackdropTint : nil)
            .map { darkBotBase.blended(with: $0, fraction: 0.28) } ?? darkBotBase

        let applyLayerPalette = {
            if reduceTrans {
                self.bottomMistScrimLayer.colors = [
                    canvasColor.withAlphaComponent(0.0).cgColor,
                    canvasColor.withAlphaComponent(0.45).cgColor,
                    canvasColor.withAlphaComponent(0.84).cgColor,
                    canvasColor.withAlphaComponent(0.96).cgColor,
                ]
                self.capsuleGradientLayer.colors = dark
                    ? [resolvedDarkTop.cgColor, resolvedDarkBot.cgColor]
                    : [MarcoDynamicPillPalette.hex(0xFFEAEFF7).cgColor, MarcoDynamicPillPalette.hex(0xFFD8E0EE).cgColor]
            } else {
                self.bottomMistScrimLayer.colors = [
                    canvasColor.withAlphaComponent(0.0).cgColor,
                    canvasColor.withAlphaComponent(dark ? 0.14 : 0.12).cgColor,
                    canvasColor.withAlphaComponent(dark ? 0.44 : 0.36).cgColor,
                    canvasColor.withAlphaComponent(dark ? 0.72 : 0.62).cgColor,
                ]
                self.capsuleGradientLayer.colors = dark
                    ? [
                        resolvedDarkTop.withAlphaComponent(0.85).cgColor,
                        resolvedDarkBot.withAlphaComponent(0.91).cgColor,
                    ]
                    : [MarcoDynamicPillPalette.hex(0xD8EAEFF7).cgColor, MarcoDynamicPillPalette.hex(0xE2D8E0EE).cgColor]
            }

            self.capsuleRimLayer.colors = dark
                ? [UIColor.white.withAlphaComponent(0.24).cgColor, UIColor.white.withAlphaComponent(0.08).cgColor]
                : [UIColor.white.withAlphaComponent(0.96).cgColor, MarcoDynamicPillPalette.hex(0x260F172A).cgColor]

            self.capsuleInnerHighlightLayer.colors = [
                UIColor.clear.cgColor,
                UIColor.white.withAlphaComponent(dark ? 0.16 : 0.72).cgColor,
                UIColor.white.withAlphaComponent(dark ? 0.10 : 0.45).cgColor,
                UIColor.clear.cgColor,
            ]

            self.capsuleShadowContainer.layer.shadowColor = UIColor.black.cgColor
            self.capsuleShadowContainer.layer.shadowOpacity = dark ? 0.36 : 0.15
            self.capsuleShadowContainer.layer.shadowRadius = dark ? 18.0 : 14.0
            self.capsuleShadowContainer.layer.shadowOffset = CGSize(width: 0, height: dark ? 9.0 : 7.0)

            for card in [self.frontCardView, self.rearCard1View, self.rearCard2View, self.rearCard3View, self.flyingCardView] {
                card.setEffectiveDarkAppearance(dark)
            }
            self.frontCardView.refreshPalette(shadowStrength: 1.0)
            self.rearCard1View.refreshPalette(shadowStrength: 0.45)
            self.rearCard2View.refreshPalette(shadowStrength: 0.25)
            self.rearCard3View.refreshPalette(shadowStrength: 0.14)
            self.flyingCardView.refreshPalette(shadowStrength: 1.25)
            self.refreshActionButtonsAppearance()
        }

        let applyViewEffects = {
            if reduceTrans {
                self.bottomMistBlurView.effect = nil
                self.capsuleBlurView.effect = nil
            } else {
                self.bottomMistBlurView.effect = UIBlurEffect(style: dark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight)
                self.capsuleBlurView.effect = UIBlurEffect(style: dark ? .systemChromeMaterialDark : .systemChromeMaterialLight)
            }
            self.dividerView.backgroundColor = (dark ? UIColor.white : MarcoDynamicPillPalette.hex(0xFF0F172A))
                .withAlphaComponent(dark ? 0.16 : 0.12)
        }

        CATransaction.begin()
        if animated && !UIAccessibility.isReduceMotionEnabled {
            CATransaction.setAnimationDuration(0.24)
        } else {
            CATransaction.setDisableActions(true)
        }
        applyLayerPalette()
        CATransaction.commit()

        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.24,
                delay: 0,
                options: [.allowUserInteraction, .beginFromCurrentState],
                animations: applyViewEffects
            )
        } else {
            applyViewEffects()
        }

        // Official Visual Asset Pack borderless wordmark (`BrandHorizontalDark` / `BrandHorizontalLight`)
        let lockupName = dark ? "BrandHorizontalDark" : "BrandHorizontalLight"
        if let lockup = UIImage(named: lockupName)?.withRenderingMode(.alwaysOriginal) {
            slimWordmarkImageView.image = lockup
            slimWordmarkImageView.isHidden = false
            slimFallbackMarkImageView.isHidden = true
        } else if let mark = UIImage(named: "BrandLogoMark")?.withRenderingMode(.alwaysOriginal) {
            slimWordmarkImageView.isHidden = true
            slimFallbackMarkImageView.image = mark
            slimFallbackMarkImageView.isHidden = false
        } else {
            slimWordmarkImageView.isHidden = true
            slimFallbackMarkImageView.image = MarcoSymbols.image(
                "film",
                pointSize: 16.0,
                weight: .semibold,
                hierarchicalColor: MarcoColors.accentTint.resolvedColor(with: traitCollection)
            )
            slimFallbackMarkImageView.isHidden = false
        }

        // Subtle legibility shadow so borderless wordmark stays crisp over bright/dark scrolling posters
        let wordmarkShadowOpacity: Float = dark ? 0.52 : 0.14
        for imgView in [slimWordmarkImageView, slimFallbackMarkImageView] {
            imgView.layer.shadowColor = UIColor.black.cgColor
            imgView.layer.shadowOpacity = wordmarkShadowOpacity
            imgView.layer.shadowRadius = dark ? 6.0 : 4.0
            imgView.layer.shadowOffset = CGSize(width: 0, height: 1.0)
        }
    }

    private func refreshActionButtonsAppearance() {
        let dark = effectiveDarkAppearance
        let pointSize: CGFloat = isCompactLandscape ? 16.0 : 18.0
        // High-contrast ink (> 14:1 on Light pearl disc, > 12:1 on Dark/Adaptive smoked disc)
        let inactiveInk: UIColor = dark
            ? UIColor.white.withAlphaComponent(0.96)
            : UIColor(red: 0.067, green: 0.094, blue: 0.153, alpha: 1.0)
        let accent = MarcoColors.accentTint.resolvedColor(with: traitCollection)
        let settingsActive = (selectedSection == .settings)

        searchButton.applyStyle(dark: dark, active: false, accentColor: accent)
        settingsButton.applyStyle(dark: dark, active: settingsActive, accentColor: accent)

        let searchImage = MarcoSymbols.image(
            "magnifyingglass",
            pointSize: pointSize,
            weight: .semibold
        )?.withRenderingMode(.alwaysTemplate)
        let settingsImage = MarcoSymbols.image(
            settingsActive ? "gearshape.fill" : "gearshape",
            pointSize: pointSize,
            weight: .semibold
        )?.withRenderingMode(.alwaysTemplate)

        searchButton.setImage(searchImage, for: .normal)
        searchButton.tintColor = inactiveInk

        settingsButton.setImage(settingsImage, for: .normal)
        settingsButton.tintColor = settingsActive ? .white : inactiveInk
        searchButton.setNeedsLayout()
        settingsButton.setNeedsLayout()
    }

    // MARK: - Card Stack Sync & Brand Micro-Caption

    private func previousKind(before kind: DynamicPillCardKind) -> DynamicPillCardKind {
        let all = DynamicPillCardKind.allCases
        return all[(kind.rawValue + all.count - 1) % all.count]
    }

    private func syncVisibleCards() {
        let dark = effectiveDarkAppearance
        let k0 = frontCard
        let k1 = k0.next
        let k2 = k1.next
        let kBottom = previousKind(before: k0)

        let c0 = cardContents[k0] ?? MarcoDynamicPillCardContent(title: k0.displayName, subtitle: "")
        let c1 = cardContents[k1] ?? MarcoDynamicPillCardContent(title: k1.displayName, subtitle: "")
        let c2 = cardContents[k2] ?? MarcoDynamicPillCardContent(title: k2.displayName, subtitle: "")
        let cBottom = cardContents[kBottom] ?? MarcoDynamicPillCardContent(title: kBottom.displayName, subtitle: "")

        frontCardView.configure(kind: k0, content: c0, darkOverride: dark, shadowStrength: 1.0)
        rearCard1View.configure(kind: k1, content: c1, darkOverride: dark, shadowStrength: 0.45)
        rearCard2View.configure(kind: k2, content: c2, darkOverride: dark, shadowStrength: 0.25)
        rearCard3View.configure(kind: kBottom, content: cBottom, darkOverride: dark, shadowStrength: 0.14)
        applyRestingStackTransforms()
        updateDeckAccessibility()
    }

    private func updateDeckAccessibility() {
        deckTapControl.accessibilityLabel = frontCardView.accessibilitySummary()
        deckTapControl.accessibilityValue = "\(frontCard.rawValue + 1) / \(DynamicPillCardKind.allCases.count)"
    }

    private func triggerBrandHintIfNeeded() {
        brandHintDismissWorkItem?.cancel()
        brandHintDismissWorkItem = nil
        guard frontCard == .brand else { return }

        if UIAccessibility.isReduceMotionEnabled {
            frontCardView.applyBrandHintVisual(alpha: 0.0)
            return
        }

        frontCardView.applyBrandHintVisual(alpha: 0.0)
        UIView.animate(
            withDuration: 0.28,
            delay: 0.04,
            options: [.curveEaseOut, .allowUserInteraction, .beginFromCurrentState],
            animations: {
                self.frontCardView.applyBrandHintVisual(
                    alpha: CGFloat(DynamicPillDeckMath.brandHintAlpha(elapsedSeconds: 0.5))
                )
            }
        )

        let work = DispatchWorkItem { [weak self] in
            guard let self = self, self.frontCard == .brand, !self.isDraggingDeck else { return }
            UIView.animate(
                withDuration: 0.95,
                delay: 0,
                options: [.curveEaseInOut, .allowUserInteraction, .beginFromCurrentState],
                animations: {
                    self.frontCardView.applyBrandHintVisual(alpha: 0.0)
                }
            )
        }
        brandHintDismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.10, execute: work)
    }

    // MARK: - Long-Press Curved Upward Tactile Card Fan Showcase

    @objc private func handleDeckLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard !isScrollMinimized, !isAnimatingDeck else { return }
        switch gesture.state {
        case .began:
            isDraggingDeck = false
            brandHintDismissWorkItem?.cancel()
            frontCardView.transform = .identity
            MarcoHaptics.medium()
            presentArcFanOverlay(animated: true)

        case .changed:
            if let overlay = activeArcFanOverlay {
                let pt = gesture.location(in: overlay)
                overlay.updateDragLocation(inOverlay: pt)
            }

        case .ended:
            if let overlay = activeArcFanOverlay, let chosen = overlay.commitHoveredSelectionIfAny() {
                selectCardFromArcFan(chosen)
            }

        case .cancelled, .failed:
            dismissArcFanIfNeeded(animated: true)

        default:
            break
        }
    }

    private func presentArcFanOverlay(animated: Bool) {
        dismissArcFanIfNeeded(animated: false)
        guard let hostView = superview ?? window else { return }
        if superview === hostView {
            hostView.bringSubviewToFront(self)
        }
        let anchorInStage = CGPoint(
            x: currentDeckFrameInStage.width > 1 ? currentDeckFrameInStage.midX : deckStageView.bounds.midX,
            y: currentDeckFrameInStage.width > 1 ? currentDeckFrameInStage.minY : 0
        )
        let launchInStage = CGPoint(
            x: currentDeckFrameInStage.width > 1 ? currentDeckFrameInStage.midX : deckStageView.bounds.midX,
            y: currentDeckFrameInStage.width > 1 ? currentDeckFrameInStage.midY : deckStageView.bounds.midY
        )
        let anchorInHost = deckStageView.convert(anchorInStage, to: hostView)
        let launchOriginInHost = deckStageView.convert(launchInStage, to: hostView)
        let deckSize = currentDeckFrameInStage.width > 1 ? currentDeckFrameInStage.size : frontCardView.bounds.size

        let overlay = MarcoDynamicPillArcFanOverlay(frame: hostView.bounds)
        overlay.onSelectKind = { [weak self] kind in
            self?.selectCardFromArcFan(kind)
        }
        overlay.onDismiss = { [weak self] in
            self?.dismissArcFanIfNeeded(animated: true)
        }
        activeArcFanOverlay = overlay
        overlay.present(
            in: hostView,
            belowView: self,
            anchorPointInHost: anchorInHost,
            launchOriginInHost: launchOriginInHost,
            deckCardSize: deckSize,
            isCompact: isCompactLandscape,
            effectiveDark: effectiveDarkAppearance,
            contents: cardContents,
            currentKind: frontCard,
            animated: animated
        )
    }

    private func selectCardFromArcFan(_ kind: DynamicPillCardKind) {
        dismissArcFanIfNeeded(animated: true)
        if frontCard != kind {
            frontCard = kind
            syncVisibleCards()
            triggerBrandHintIfNeeded()
        }
        MarcoHaptics.selection()
        onTapCard?(kind)
    }

    // MARK: - 360-Degree Omni-Directional Card Peel & Tuck-to-Bottom Physics

    @objc private func handleDeckTouchDown() {
        guard !isDraggingDeck, !isAnimatingDeck, activeArcFanOverlay == nil, !UIAccessibility.isReduceMotionEnabled else { return }
        UIView.animate(
            withDuration: 0.14,
            delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState],
            animations: {
                self.frontCardView.transform = CGAffineTransform(scaleX: 0.972, y: 0.972)
            }
        )
    }

    @objc private func handleDeckTouchCancel() {
        guard !isDraggingDeck else { return }
        UIView.animate(
            withDuration: 0.22,
            delay: 0,
            usingSpringWithDamping: 0.80,
            initialSpringVelocity: 0.2,
            options: [.allowUserInteraction, .beginFromCurrentState],
            animations: {
                self.frontCardView.transform = .identity
            }
        )
    }

    @objc private func handleDeckTapped() {
        handleDeckTouchCancel()
        if activeArcFanOverlay != nil {
            dismissArcFanIfNeeded(animated: true)
            return
        }
        guard !isDraggingDeck, !isAnimatingDeck else { return }
        MarcoHaptics.selection()
        onTapCard?(frontCard)
    }

    @objc private func handleSlimBrandTapped() {
        MarcoHaptics.selection()
        setScrollMinimized(false, animated: true)
        if let onTapSlimBrandCard {
            onTapSlimBrandCard()
        } else {
            onMenuAction?(.scrollToTop)
        }
    }

    private static func makeCard3DTransform(
        tx: CGFloat,
        ty: CGFloat,
        tz: CGFloat,
        pitch: CGFloat,
        yaw: CGFloat,
        tilt: CGFloat,
        scale: CGFloat
    ) -> CATransform3D {
        var t = CATransform3DIdentity
        t.m34 = -1.0 / 560.0
        t = CATransform3DTranslate(t, tx, ty, tz)
        if abs(pitch) > 0.0001 {
            t = CATransform3DRotate(t, pitch, 1.0, 0.0, 0.0)
        }
        if abs(yaw) > 0.0001 {
            t = CATransform3DRotate(t, yaw, 0.0, 1.0, 0.0)
        }
        if abs(tilt) > 0.0001 {
            t = CATransform3DRotate(t, tilt, 0.0, 0.0, 1.0)
        }
        if abs(scale - 1.0) > 0.0001 {
            t = CATransform3DScale(t, scale, scale, 1.0)
        }
        return t
    }

    @objc private func handleDeckPan(_ pan: UIPanGestureRecognizer) {
        guard activeArcFanOverlay == nil, !isScrollMinimized else { return }
        let translation = pan.translation(in: deckStageView)
        let velocity = pan.velocity(in: deckStageView)
        let cardW = max(120.0, currentDeckFrameInStage.width > 1 ? currentDeckFrameInStage.width : frontCardView.bounds.width)
        let cardH = max(38.0, currentDeckFrameInStage.height > 1 ? currentDeckFrameInStage.height : frontCardView.bounds.height)

        switch pan.state {
        case .began:
            // Interruptible rapid-swipe handoff: immediately land any settling tuck so consecutive flicks stay instant.
            if isAnimatingDeck {
                finishTuckImmediatelyIfNeeded()
            }
            isDraggingDeck = true
            brandHintDismissWorkItem?.cancel()
            selectionFeedback.prepare()
            frontCardView.transform = .identity
            beginFloatingCardDrag()

        case .changed:
            guard isDraggingDeck, !UIAccessibility.isReduceMotionEnabled else { return }
            let sample = DynamicPillDeckMath.dragFollowSample(
                dx: Double(translation.x),
                dy: Double(translation.y),
                cardWidth: Double(cardW),
                cardHeight: Double(cardH)
            )
            let p = CGFloat(sample.revealProgress)

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            flyingCardView.layer.transform = Self.makeCard3DTransform(
                tx: CGFloat(sample.offsetX),
                ty: CGFloat(sample.offsetY),
                tz: CGFloat(sample.elevationZ),
                pitch: CGFloat(sample.pitchRadians),
                yaw: CGFloat(sample.yawRadians),
                tilt: CGFloat(sample.tiltRadians),
                scale: CGFloat(sample.liftScale)
            )
            applyRisingStackInterpolation(progress: p)
            CATransaction.commit()

        case .ended:
            guard isDraggingDeck else { return }
            isDraggingDeck = false
            let shouldCommit = DynamicPillDeckMath.shouldCommitOmniSwipe(
                dx: Double(translation.x),
                dy: Double(translation.y),
                velocityX: Double(velocity.x),
                velocityY: Double(velocity.y),
                cardWidth: Double(cardW),
                cardHeight: Double(cardH)
            )
            if shouldCommit {
                let sample = DynamicPillDeckMath.dragFollowSample(
                    dx: Double(translation.x),
                    dy: Double(translation.y),
                    cardWidth: Double(cardW),
                    cardHeight: Double(cardH)
                )
                performPeelAndTuck(
                    direction: translation,
                    startOffset: CGPoint(x: sample.offsetX, y: sample.offsetY),
                    releaseVelocity: velocity,
                    startTiltRadians: sample.tiltRadians,
                    startPitchRadians: sample.pitchRadians,
                    startYawRadians: sample.yawRadians,
                    startScale: sample.liftScale,
                    startElevationZ: sample.elevationZ,
                    startRevealProgress: CGFloat(sample.revealProgress)
                )
            } else {
                cancelFloatingCardDrag(releaseVelocity: velocity)
            }

        case .cancelled, .failed:
            guard isDraggingDeck else { return }
            isDraggingDeck = false
            cancelFloatingCardDrag(releaseVelocity: .zero)

        default:
            break
        }
    }

    private func applyRisingStackInterpolation(progress p: CGFloat) {
        let clamped = min(1.0, max(0.0, p))
        let r1Scale = 0.945 + 0.055 * clamped
        let r1Y = 3.6 * (1.0 - clamped)
        let r1Pitch = -0.028 * (1.0 - clamped)
        rearCard1View.alpha = 0.96 + 0.04 * clamped
        rearCard1View.layer.transform = Self.makeCard3DTransform(
            tx: 0,
            ty: r1Y,
            tz: 0.0,
            pitch: r1Pitch,
            yaw: 0,
            tilt: 0,
            scale: r1Scale
        )

        let r2Scale = 0.89 + 0.055 * clamped
        let r2Y = 7.0 - 3.4 * clamped
        rearCard2View.alpha = 0.84 + 0.12 * clamped
        rearCard2View.transform = CGAffineTransform(translationX: 0, y: r2Y).scaledBy(x: r2Scale, y: r2Scale)

        let r3Scale = 0.85 + 0.04 * clamped
        let r3Y = 10.2 - 3.2 * clamped
        rearCard3View.alpha = 0.72 + 0.12 * clamped
        rearCard3View.transform = CGAffineTransform(translationX: 0, y: r3Y).scaledBy(x: r3Scale, y: r3Scale)
    }

    private func beginFloatingCardDrag() {
        let dark = effectiveDarkAppearance
        let frontContent = cardContents[frontCard]
            ?? MarcoDynamicPillCardContent(title: frontCard.displayName, subtitle: "")
        flyingCardView.layer.removeAllAnimations()
        rearCard1View.layer.removeAllAnimations()
        rearCard2View.layer.removeAllAnimations()
        rearCard3View.layer.removeAllAnimations()

        flyingCardView.configure(kind: frontCard, content: frontContent, darkOverride: dark, shadowStrength: 1.40)
        if frontCard == .brand {
            flyingCardView.applyBrandHintVisual(alpha: 0.0)
        }
        // Prepare bottom slot with upcoming 3rd card so rising deck reveals cleanly
        let upcomingRear2 = frontCard.next.next.next
        let cUpcoming = cardContents[upcomingRear2]
            ?? MarcoDynamicPillCardContent(title: upcomingRear2.displayName, subtitle: "")
        rearCard3View.configure(kind: upcomingRear2, content: cUpcoming, darkOverride: dark, shadowStrength: 0.18)

        let targetFrame = currentDeckFrameInStage.width > 1 ? currentDeckFrameInStage : frontCardView.frame
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flyingCardView.layer.transform = CATransform3DIdentity
        flyingCardView.bounds = CGRect(origin: .zero, size: targetFrame.size)
        flyingCardView.center = CGPoint(x: targetFrame.midX, y: targetFrame.midY)
        flyingCardView.layer.zPosition = 260
        flyingCardView.alpha = 1.0
        flyingCardView.isHidden = false
        frontCardView.alpha = 0.0
        CATransaction.commit()
    }

    private func cancelFloatingCardDrag(releaseVelocity: CGPoint = .zero) {
        let settle = {
            self.flyingCardView.layer.transform = CATransform3DIdentity
            self.rearCard1View.layer.transform = CATransform3DIdentity
            self.applyRestingStackTransforms()
            self.frontCardView.alpha = 0.0
        }
        let finish = {
            guard !self.isDraggingDeck && !self.isAnimatingDeck else { return }
            self.flyingCardView.isHidden = true
            self.flyingCardView.alpha = 0.0
            self.flyingCardView.layer.transform = CATransform3DIdentity
            self.rearCard1View.layer.transform = CATransform3DIdentity
            self.syncVisibleCards()
        }
        if UIAccessibility.isReduceMotionEnabled {
            settle()
            finish()
            return
        }
        let speed = hypot(releaseVelocity.x, releaseVelocity.y)
        let springVel = min(1.4, max(0.25, speed / 900.0))
        UIView.animate(
            withDuration: 0.26,
            delay: 0,
            usingSpringWithDamping: 0.78,
            initialSpringVelocity: springVel,
            options: [.allowUserInteraction, .beginFromCurrentState],
            animations: settle,
            completion: { _ in finish() }
        )
    }

    private func performPeelAndTuck(
        direction: CGPoint,
        startOffset: CGPoint,
        releaseVelocity: CGPoint = .zero,
        startTiltRadians: Double? = nil,
        startPitchRadians: Double = 0.0,
        startYawRadians: Double = 0.0,
        startScale: Double = 1.0,
        startElevationZ: Double = 14.0,
        startRevealProgress: CGFloat = 0.0
    ) {
        if isAnimatingDeck {
            finishTuckImmediatelyIfNeeded()
        }
        let outgoing = frontCard
        let nextKind = outgoing.next

        if UIAccessibility.isReduceMotionEnabled || window == nil {
            stopTuckDisplayLink()
            flyingCardView.isHidden = true
            flyingCardView.alpha = 0
            flyingCardView.layer.transform = CATransform3DIdentity
            rearCard1View.layer.transform = CATransform3DIdentity
            frontCard = nextKind
            syncVisibleCards()
            selectionFeedback.selectionChanged()
            UIAccessibility.post(notification: .announcement, argument: deckTapControl.accessibilityLabel)
            return
        }

        let cardW = max(120.0, currentDeckFrameInStage.width > 1 ? currentDeckFrameInStage.width : frontCardView.bounds.width)
        let cardH = max(38.0, currentDeckFrameInStage.height > 1 ? currentDeckFrameInStage.height : frontCardView.bounds.height)
        let resolvedTilt = startTiltRadians ?? min(0.165, max(-0.165, Double(startOffset.x) / max(1.0, Double(cardW) * 0.56) * 0.14))

        if flyingCardView.isHidden {
            beginFloatingCardDrag()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            flyingCardView.layer.transform = Self.makeCard3DTransform(
                tx: startOffset.x,
                ty: startOffset.y,
                tz: CGFloat(startElevationZ),
                pitch: CGFloat(startPitchRadians),
                yaw: CGFloat(startYawRadians),
                tilt: CGFloat(resolvedTilt),
                scale: CGFloat(startScale)
            )
            CATransaction.commit()
        }

        // Pre-validate peel apex vector via DynamicPillDeckMath.peelApexOffset
        _ = DynamicPillDeckMath.peelApexOffset(
            dx: Double(direction.x),
            dy: Double(direction.y),
            cardWidth: Double(cardW),
            cardHeight: Double(cardH)
        )

        isAnimatingDeck = true
        selectionFeedback.selectionChanged()

        let duration = DynamicPillDeckMath.tuckDuration(
            velocityX: Double(releaseVelocity.x),
            velocityY: Double(releaseVelocity.y)
        )
        tuckState = TuckAnimationState(
            outgoingKind: outgoing,
            incomingKind: nextKind,
            startOffset: startOffset,
            direction: direction,
            releaseVelocity: releaseVelocity,
            startTiltRadians: resolvedTilt,
            startPitchRadians: startPitchRadians,
            startYawRadians: startYawRadians,
            startScale: startScale,
            startElevationZ: startElevationZ,
            startRevealProgress: startRevealProgress,
            startTime: CACurrentMediaTime(),
            duration: duration
        )
        // Immediately render frame-0 pose matching finger release with zero 1-frame dead gap
        applyTuckSample(progress: 0.0)
        startTuckDisplayLink()
    }

    private func startTuckDisplayLink() {
        stopTuckDisplayLink()
        let proxy = WeakDisplayLinkTarget { [weak self] link in
            guard let self = self else {
                link.invalidate()
                return
            }
            self.handleTuckTick(link)
        }
        let link = CADisplayLink(target: proxy, selector: #selector(WeakDisplayLinkTarget.tick(_:)))
        if #available(iOS 15.0, *) {
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        }
        link.add(to: .main, forMode: .common)
        tuckDisplayLink = link
    }

    private func stopTuckDisplayLink() {
        tuckDisplayLink?.invalidate()
        tuckDisplayLink = nil
    }

    private func finishTuckImmediatelyIfNeeded() {
        stopTuckDisplayLink()
        guard let state = tuckState else { return }
        tuckState = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        flyingCardView.isHidden = true
        flyingCardView.alpha = 0.0
        flyingCardView.layer.transform = CATransform3DIdentity
        flyingCardView.layer.zPosition = 260
        rearCard1View.layer.transform = CATransform3DIdentity
        CATransaction.commit()
        isAnimatingDeck = false
        frontCard = (pendingPlaybackReturn && hasWatchHistory) ? .resume : state.incomingKind
        pendingPlaybackReturn = false
        syncVisibleCards()
    }

    @objc private func handleTuckTick(_ link: CADisplayLink) {
        guard let state = tuckState else {
            stopTuckDisplayLink()
            return
        }
        let elapsed = max(0.0, CACurrentMediaTime() - state.startTime)
        let progress = min(1.0, elapsed / max(0.08, state.duration))
        applyTuckSample(progress: progress)
    }

    private func applyTuckSample(progress: Double) {
        guard let state = tuckState else { return }
        let cardW = max(120.0, currentDeckFrameInStage.width > 1 ? currentDeckFrameInStage.width : frontCardView.bounds.width)
        let cardH = max(38.0, currentDeckFrameInStage.height > 1 ? currentDeckFrameInStage.height : frontCardView.bounds.height)

        let sample = DynamicPillDeckMath.cardTuckSample360(
            progress: progress,
            startOffsetX: Double(state.startOffset.x),
            startOffsetY: Double(state.startOffset.y),
            dirX: Double(state.direction.x),
            dirY: Double(state.direction.y),
            cardWidth: Double(cardW),
            cardHeight: Double(cardH),
            rearBottomOffsetY: 10.2,
            velocityX: Double(state.releaseVelocity.x),
            velocityY: Double(state.releaseVelocity.y),
            startTiltRadians: state.startTiltRadians,
            startPitchRadians: state.startPitchRadians,
            startYawRadians: state.startYawRadians,
            startScale: state.startScale,
            startElevationZ: state.startElevationZ
        )

        // Rise remaining stacked cards briskly and smoothly into their promoted positions during first 66%
        let rawRise = min(1.0, progress / 0.66)
        let invRise = 1.0 - rawRise
        let riseEase = CGFloat(1.0 - invRise * invRise * invRise)
        let stackProgress = state.startRevealProgress + (1.0 - state.startRevealProgress) * riseEase

        CATransaction.begin()
        CATransaction.setDisableActions(true)

        applyRisingStackInterpolation(progress: stackProgress)
        // Wide >= 60pt sibling Z-bands prevent any CoreAnimation 3D yaw/pitch plane clipping
        // as the outgoing card orbits past the apex and tucks cleanly behind the entire deck.
        rearCard1View.layer.zPosition = 120
        rearCard2View.layer.zPosition = 60
        rearCard3View.layer.zPosition = 0
        flyingCardView.layer.zPosition = sample.behindDeck ? -120 : 260

        flyingCardView.alpha = CGFloat(sample.alpha)
        flyingCardView.layer.transform = Self.makeCard3DTransform(
            tx: CGFloat(sample.translationX),
            ty: CGFloat(sample.translationY),
            tz: CGFloat(sample.depthZ),
            pitch: CGFloat(sample.pitchRadians),
            yaw: CGFloat(sample.yawRadians),
            tilt: CGFloat(sample.tiltRadians),
            scale: CGFloat(sample.scale)
        )

        CATransaction.commit()

        if progress >= 1.0 {
            stopTuckDisplayLink()
            tuckState = nil
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            flyingCardView.isHidden = true
            flyingCardView.alpha = 0.0
            flyingCardView.layer.transform = CATransform3DIdentity
            flyingCardView.layer.zPosition = 260
            rearCard1View.layer.transform = CATransform3DIdentity
            CATransaction.commit()
            isAnimatingDeck = false
            frontCard = (pendingPlaybackReturn && hasWatchHistory) ? .resume : state.incomingKind
            pendingPlaybackReturn = false
            syncVisibleCards()
            triggerBrandHintIfNeeded()
            UIAccessibility.post(notification: .announcement, argument: deckTapControl.accessibilityLabel)
        }
    }

    // MARK: - Right Action Handlers & Native Multi-Button Long-Press Menus

    @objc private func handleSearchTapped() {
        MarcoHaptics.selection()
        onSelectSearch?()
    }

    @objc private func handleSettingsTapped() {
        MarcoHaptics.selection()
        onSelectSettings?()
    }

    private func rebuildActionMenus() {
        searchButton.showsMenuAsPrimaryAction = false
        searchButton.menu = UIMenu(
            title: "搜索快捷操作",
            children: [
                UIAction(title: "全源聚合搜索", image: UIImage(systemName: "magnifyingglass")) { [weak self] _ in
                    self?.onMenuAction?(.searchAggregate)
                },
                UIAction(title: "快速切换片源", image: UIImage(systemName: "arrow.triangle.2.circlepath")) { [weak self] _ in
                    self?.onMenuAction?(.searchSwitchSource)
                },
                UIAction(
                    title: "清空搜索历史",
                    image: UIImage(systemName: "trash"),
                    attributes: .destructive
                ) { [weak self] _ in
                    self?.onMenuAction?(.searchClearHistory)
                },
            ]
        )

        let configCenter = UIAction(
            title: "网盘配置中心",
            image: MarcoSymbols.image("cloud.fill", pointSize: 15)
        ) { [weak self] _ in
            self?.onMenuAction?(.openConfigCenter)
        }
        let sources = UIAction(
            title: "片源与订阅管理",
            image: MarcoSymbols.image("globe", pointSize: 15)
        ) { [weak self] _ in
            self?.onMenuAction?(.settingsSources)
        }
        let netdisk = UIAction(
            title: "网盘账号",
            image: MarcoSymbols.image("externaldrive.fill.badge.icloud", pointSize: 15)
        ) { [weak self] _ in
            self?.onMenuAction?(.settingsNetdisk)
        }
        let cloudSync = UIAction(
            title: "云同步与快传",
            image: MarcoSymbols.image("icloud.and.arrow.up", pointSize: 15)
        ) { [weak self] _ in
            self?.onMenuAction?(.settingsCloudSync)
        }
        let aiLab = UIAction(
            title: "AI 观影实验室",
            image: MarcoSymbols.image("sparkles", pointSize: 15)
        ) { [weak self] _ in
            self?.onMenuAction?(.settingsAiLab)
        }
        let primarySettingsGroup = UIMenu(
            title: "",
            options: .displayInline,
            children: [configCenter, sources, netdisk, cloudSync, aiLab]
        )
        let switchToClassic = UIAction(
            title: "切换至经典四栏底栏",
            image: MarcoSymbols.image("square.grid.2x2", pointSize: 15)
        ) { [weak self] _ in
            MarcoHaptics.medium()
            self?.onRequestSwitchToClassicDock?()
        }
        let dockSwitchGroup = UIMenu(
            title: "",
            options: .displayInline,
            children: [switchToClassic]
        )

        settingsButton.showsMenuAsPrimaryAction = false
        settingsButton.menu = UIMenu(
            title: "设置",
            children: [primarySettingsGroup, dockSwitchGroup]
        )
        if #available(iOS 16.0, *) {
            searchButton.preferredMenuElementOrder = .fixed
            settingsButton.preferredMenuElementOrder = .fixed
        }
    }

    // MARK: - UIGestureRecognizerDelegate

    public func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        false
    }

    public override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === deckPanGesture {
            return activeArcFanOverlay == nil && !isScrollMinimized
        }
        if gestureRecognizer === deckLongPressGesture {
            return !isDraggingDeck && !isAnimatingDeck && !isScrollMinimized
        }
        return true
    }

    // MARK: - UIPointerInteractionDelegate

    public func pointerInteraction(
        _ interaction: UIPointerInteraction,
        styleFor region: UIPointerRegion
    ) -> UIPointerStyle? {
        guard let view = interaction.view else { return nil }
        return UIPointerStyle(effect: .highlight(UITargetedPreview(view: view)))
    }
}
