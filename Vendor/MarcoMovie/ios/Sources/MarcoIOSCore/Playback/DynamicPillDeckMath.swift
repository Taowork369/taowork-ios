// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Pure Swift Physics, Gesture Thresholds & State Math for Liquid Glass Dynamic Pill

import Foundation

/// Ordered card slots hosted by `MarcoDynamicPillDockView`.
public enum DynamicPillCardKind: Int, CaseIterable, Hashable, Sendable {
    case brand = 0
    case resume = 1
    case source = 2
    case live = 3
    case cloud = 4
    case favorites = 5

    /// Strictly one-way cyclic progression across all 6 cards.
    public var next: DynamicPillCardKind {
        let all = Self.allCases
        return all[(rawValue + 1) % all.count]
    }

    public var displayName: String {
        switch self {
        case .brand: return "品牌主页"
        case .resume: return "继续观看"
        case .source: return "切换片源"
        case .live: return "电视直播"
        case .cloud: return "云盘中心"
        case .favorites: return "追剧收藏"
        }
    }

    /// Compact 2-character title used inside the macOS Dock-style semi-arc fan-out showcase.
    public var shortTitle: String {
        switch self {
        case .brand: return "主页"
        case .resume: return "续播"
        case .source: return "换源"
        case .live: return "直播"
        case .cloud: return "网盘"
        case .favorites: return "收藏"
        }
    }
}

/// Geometry descriptor for one card in the macOS Dock-style curved semi-arc fan-out menu.
public struct DynamicPillArcFanItemLayout: Equatable, Sendable {
    public let index: Int
    public let centerX: Double
    public let centerY: Double
    public let rotationRadians: Double
    public let staggerDelay: Double

    public init(
        index: Int,
        centerX: Double,
        centerY: Double,
        rotationRadians: Double,
        staggerDelay: Double
    ) {
        self.index = index
        self.centerX = centerX
        self.centerY = centerY
        self.rotationRadians = rotationRadians
        self.staggerDelay = staggerDelay
    }
}

/// Real-time 360-degree 3D drag kinematics sample for the floating card & rising next card.
public struct DynamicPillDragSample: Equatable, Sendable {
    public let offsetX: Double
    public let offsetY: Double
    public let tiltRadians: Double
    public let revealProgress: Double
    public let pitchRadians: Double
    public let yawRadians: Double
    public let liftScale: Double
    public let elevationZ: Double

    public init(
        offsetX: Double,
        offsetY: Double,
        tiltRadians: Double,
        revealProgress: Double,
        pitchRadians: Double = 0.0,
        yawRadians: Double = 0.0,
        liftScale: Double = 1.0,
        elevationZ: Double = 0.0
    ) {
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.tiltRadians = tiltRadians
        self.revealProgress = revealProgress
        self.pitchRadians = pitchRadians
        self.yawRadians = yawRadians
        self.liftScale = liftScale
        self.elevationZ = elevationZ
    }
}

/// Continuous C2 velocity-preserving 360-degree 3D peel-and-tuck kinematics sample (`t ∈ [0, 1]`)
/// guaranteeing the outgoing card flows out of the user's release momentum with zero mid-air pause,
/// visibly orbits behind the deck (`behindDeck == true`), and stacks onto the bottom of the pile
/// (`alpha >= 0.72`) instead of vanishing.
public struct DynamicPillCardTuckSample: Equatable, Sendable {
    public let translationX: Double
    public let translationY: Double
    public let tiltRadians: Double
    public let scale: Double
    public let alpha: Double
    public let behindDeck: Bool
    public let pitchRadians: Double
    public let yawRadians: Double
    public let depthZ: Double

    public init(
        translationX: Double,
        translationY: Double,
        tiltRadians: Double,
        scale: Double,
        alpha: Double,
        behindDeck: Bool,
        pitchRadians: Double = 0.0,
        yawRadians: Double = 0.0,
        depthZ: Double = 0.0
    ) {
        self.translationX = translationX
        self.translationY = translationY
        self.tiltRadians = tiltRadians
        self.scale = scale
        self.alpha = alpha
        self.behindDeck = behindDeck
        self.pitchRadians = pitchRadians
        self.yawRadians = yawRadians
        self.depthZ = depthZ
    }
}

/// Non-overlapping two-phase cross-morph choreography values for the scroll-down Dynamic Pill
/// shrink animation (`progress ∈ [0, 1]`).
public struct DynamicPillScrollMorphSample: Equatable, Sendable {
    public let fullContentAlpha: Double
    public let fullContentScale: Double
    public let fullContentOffsetY: Double
    public let slimBrandAlpha: Double
    public let slimBrandScale: Double
    public let slimBrandOffsetY: Double

    public init(
        fullContentAlpha: Double,
        fullContentScale: Double,
        fullContentOffsetY: Double,
        slimBrandAlpha: Double,
        slimBrandScale: Double,
        slimBrandOffsetY: Double
    ) {
        self.fullContentAlpha = fullContentAlpha
        self.fullContentScale = fullContentScale
        self.fullContentOffsetY = fullContentOffsetY
        self.slimBrandAlpha = slimBrandAlpha
        self.slimBrandScale = slimBrandScale
        self.slimBrandOffsetY = slimBrandOffsetY
    }
}

/// Pure Foundation geometry & physics helpers for the iOS Tactile Dynamic Pill.
public enum DynamicPillDeckMath {
    /// 360-degree omni-directional swipe commit check along the user's exact drag vector.
    ///
    /// Supports slow intentional drags (`>= 24%` of directional reference span) as well as quick
    /// directional flicks (`velocityAlong >= 260 pt/s` with `>= 12%` displacement).
    public static func shouldCommitOmniSwipe(
        dx: Double,
        dy: Double,
        velocityX: Double,
        velocityY: Double,
        cardWidth: Double,
        cardHeight: Double
    ) -> Bool {
        let distance = hypot(dx, dy)
        guard distance > 1.0 else { return false }
        let ux = dx / distance
        let uy = dy / distance
        let speedAlong = ux * velocityX + uy * velocityY
        let safeW = max(1.0, cardWidth)
        let safeH = max(1.0, cardHeight)
        let refSpan = max(1.0, hypot(ux * safeW * 0.44, uy * safeH * 0.90))
        if speedAlong >= 260.0 && distance >= refSpan * 0.12 {
            return true
        }
        return distance >= refSpan * 0.24
    }

    /// Computes responsive near-1:1 hyperbolic rubber-band translation, natural 2D banking tilt
    /// (`<= 9.5 deg`), tactile 3D pitch/yaw perspective angles, subtle lift scale, and `0...1`
    /// next-card reveal progress for any 360-degree finger drag.
    public static func dragFollowSample(
        dx: Double,
        dy: Double,
        cardWidth: Double,
        cardHeight: Double
    ) -> DynamicPillDragSample {
        let distance = hypot(dx, dy)
        guard distance > 0.001 else {
            return DynamicPillDragSample(
                offsetX: 0,
                offsetY: 0,
                tiltRadians: 0,
                revealProgress: 0,
                pitchRadians: 0,
                yawRadians: 0,
                liftScale: 1.0,
                elevationZ: 0
            )
        }
        // Hyperbolic rubber-band gives crisp near-1:1 thumb tracking on initial movement while
        // smoothly capping extreme pulls within `maxFollowRadius` (<= 112pt).
        let maxFollowRadius = 112.0
        let dampedDistance = (distance * maxFollowRadius) / (distance + maxFollowRadius * 0.86)
        let ratio = dampedDistance / distance
        let followX = dx * ratio
        let followY = dy * ratio
        let maxTilt = 0.165 // ~9.45 deg
        let tilt = min(maxTilt, max(-maxTilt, dx / 720.0))

        let ux = dx / distance
        let uy = dy / distance
        let safeW = max(1.0, cardWidth)
        let safeH = max(1.0, cardHeight)
        let refSpan = max(1.0, hypot(ux * safeW * 0.44, uy * safeH * 0.90))
        let reveal = min(1.0, max(0.0, distance / (refSpan * 0.44)))

        // Tactile 3D pitch (around X) & yaw (around Y) make the card physically lean into the thumb vector
        let maxPitch = 0.22 // ~12.6 deg
        let maxYaw = 0.24   // ~13.7 deg
        let pitch = min(maxPitch, max(-maxPitch, -followY / 230.0))
        let yaw = min(maxYaw, max(-maxYaw, followX / 290.0))
        let liftScale = 1.0 + 0.028 * min(1.0, dampedDistance / 42.0)
        let elevationZ = 18.0 * min(1.0, dampedDistance / 48.0)

        return DynamicPillDragSample(
            offsetX: followX,
            offsetY: followY,
            tiltRadians: tilt,
            revealProgress: reveal,
            pitchRadians: pitch,
            yawRadians: yaw,
            liftScale: liftScale,
            elevationZ: elevationZ
        )
    }

    /// Computes velocity-adaptive tuck duration (`0.24s...0.34s`) so fast flicks feel crisp and
    /// immediate while deliberate slow drags sweep gracefully around the stack.
    public static func tuckDuration(velocityX: Double, velocityY: Double) -> Double {
        let speed = hypot(velocityX, velocityY)
        let norm = min(1.0, max(0.0, (speed - 180.0) / 1100.0))
        return 0.34 - 0.10 * norm
    }

    /// Computes the Stage-1 peel apex vector along the swipe angle before the card drops behind the deck.
    public static func peelApexOffset(
        dx: Double,
        dy: Double,
        cardWidth: Double,
        cardHeight: Double
    ) -> (x: Double, y: Double, tiltRadians: Double) {
        let distance = hypot(dx, dy)
        let ux = distance > 0.001 ? (dx / distance) : 0.0
        let uy = distance > 0.001 ? (dy / distance) : -1.0
        let apexX = ux * max(64.0, cardWidth * 0.56)
        let apexY = uy * max(62.0, cardHeight * 1.24)
        let tilt = min(0.165, max(-0.165, ux * 0.155))
        return (x: apexX, y: apexY, tiltRadians: tilt)
    }

    /// Single continuous C2 cubic-Bézier 360-degree 3D peel-and-tuck orbital trajectory (`progress ∈ [0, 1]`):
    /// - Preserves exact finger release pose `(startOffsetX, startOffsetY, startTilt, startPitch, startYaw, startScale)`
    ///   and carries real release velocity `(velocityX, velocityY)` smoothly into the arc with zero mid-air hitch.
    /// - Crosses behind the deck at `progress >= 0.42` (`behindDeck == true`) while sweeping along a
    ///   curved orbital flank into the visible bottom rear slot (`rearBottomOffsetY`) with solid opacity (`>= 0.72`).
    public static func cardTuckSample360(
        progress: Double,
        startOffsetX: Double,
        startOffsetY: Double,
        dirX: Double,
        dirY: Double,
        cardWidth: Double,
        cardHeight: Double,
        rearBottomOffsetY: Double = 10.2,
        velocityX: Double = 0.0,
        velocityY: Double = 0.0,
        startTiltRadians: Double? = nil,
        startPitchRadians: Double = 0.0,
        startYawRadians: Double = 0.0,
        startScale: Double = 1.0,
        startElevationZ: Double = 14.0
    ) -> DynamicPillCardTuckSample {
        let p = min(1.0, max(0.0, progress))
        let safeW = max(1.0, cardWidth)
        let safeH = max(1.0, cardHeight)

        // Blend drag vector and finger release velocity so fast flicks follow momentum seamlessly
        let rawThrowX = dirX + velocityX * 0.045
        let rawThrowY = dirY + velocityY * 0.045
        let throwDist = hypot(rawThrowX, rawThrowY)
        let dirDist = hypot(dirX, dirY)
        let ux: Double
        let uy: Double
        if throwDist > 0.001 {
            ux = rawThrowX / throwDist
            uy = rawThrowY / throwDist
        } else if dirDist > 0.001 {
            ux = dirX / dirDist
            uy = dirY / dirDist
        } else {
            ux = 0.0
            uy = -1.0
        }

        let speedAlong = max(0.0, ux * velocityX + uy * velocityY)
        let velExtra = min(44.0, speedAlong * 0.036)
        let ellipseReach = hypot(ux * max(88.0, safeW * 0.60), uy * max(68.0, safeH * 1.32))
        let alreadyAlong = max(0.0, startOffsetX * ux + startOffsetY * uy)
        let forwardStep = max(56.0, ellipseReach - alreadyAlong * 0.45) + velExtra

        // Perpendicular orbital swirl eliminates 180-degree hairpin stall at the apex
        let swirlMag = max(22.0, min(40.0, safeH * 0.68))
        let perpX: Double
        let perpY: Double
        if abs(ux) >= abs(uy) {
            perpX = 0.0
            perpY = 1.0
        } else {
            perpX = (dirX < -1.0 || velocityX < -60.0) ? -1.0 : 1.0
            perpY = 0.0
        }

        // Cubic Bézier control points: P0 (exact release) -> P1 (momentum arc) -> P2 (return flank) -> P3 (bottom slot)
        let p0X = startOffsetX
        let p0Y = startOffsetY
        let p1X = startOffsetX + ux * forwardStep
        let p1Y = startOffsetY + uy * forwardStep
        let p2X = (startOffsetX + ux * (forwardStep * 0.62)) * 0.66 + perpX * swirlMag
        let p2Y = rearBottomOffsetY + (startOffsetY + uy * (forwardStep * 0.62)) * 0.44 + perpY * swirlMag
        let p3X = 0.0
        let p3Y = rearBottomOffsetY

        // Strictly monotone time warp `s(p) = 1 - (1 - p)^1.35`: brisk momentum-matched launch,
        // non-zero speed through the apex (zero hitch), and cushioned spring-like landing at p = 1.
        let s = 1.0 - pow(1.0 - p, 1.35)
        let inv = 1.0 - s
        let b0 = inv * inv * inv
        let b1 = 3.0 * inv * inv * s
        let b2 = 3.0 * inv * s * s
        let b3 = s * s * s

        let tx = b0 * p0X + b1 * p1X + b2 * p2X + b3 * p3X
        let ty = b0 * p0Y + b1 * p1Y + b2 * p2Y + b3 * p3Y

        let resolvedStartTilt = startTiltRadians ?? min(0.165, max(-0.165, startOffsetX / max(1.0, safeW * 0.56) * 0.14))
        let apexTilt = min(0.18, max(-0.18, ux * 0.16))
        let arcBell = sin(p * .pi)
        let tilt = lerp(resolvedStartTilt, 0.0, s) + (apexTilt - resolvedStartTilt * 0.5) * arcBell * 0.45

        // Continuous 3D pitch, yaw & Z-depth orbit: starts at exact release `startElevationZ` (zero pop),
        // smoothly crosses <= 0 before `behindDeck` flips at p = 0.42, and tucks cleanly behind the stack.
        let pitch = lerp(startPitchRadians, 0.0, s) + (-uy * 0.22 - 0.09) * arcBell
        let yaw = lerp(startYawRadians, 0.0, s) + (ux * 0.28) * arcBell
        let zDrop = pow(min(1.0, p / 0.42), 1.4)
        let depthZ = startElevationZ * (1.0 - zDrop) - 24.0 * pow(p, 1.35)

        let scale = lerp(startScale, 0.85, smoothstep(p))
        let alpha = lerp(1.0, 0.72, pow(p, 1.15))
        let behindDeck = p >= 0.42

        return DynamicPillCardTuckSample(
            translationX: tx,
            translationY: ty,
            tiltRadians: tilt,
            scale: scale,
            alpha: alpha,
            behindDeck: behindDeck,
            pitchRadians: pitch,
            yawRadians: yaw,
            depthZ: depthZ
        )
    }

    /// Computes symmetric upward semi-arc positions & gentle tangent fan rotations (inspired by
    /// macOS Dock's curved Downloads Fan) while clamping safely inside horizontal container margins.
    public static func arcFanItemLayouts(
        count: Int,
        preferredRadius: Double = 152.0,
        startAngleDeg: Double = -68.0,
        endAngleDeg: Double = 68.0,
        anchorX: Double,
        anchorY: Double,
        containerWidth: Double,
        itemHalfWidth: Double = 29.0,
        horizontalInset: Double = 14.0
    ) -> [DynamicPillArcFanItemLayout] {
        guard count > 0 else { return [] }
        let halfSweepRad = max(abs(startAngleDeg), abs(endAngleDeg)) * .pi / 180.0
        let sinSweep = max(0.25, sin(halfSweepRad))
        let usableHalfW = max(itemHalfWidth + 16.0, containerWidth * 0.5 - horizontalInset - itemHalfWidth)
        let effectiveRadius = min(max(86.0, preferredRadius), usableHalfW / sinSweep)
        let maxAnchorDelta = max(0.0, usableHalfW - effectiveRadius * sinSweep)
        let centerRefX = containerWidth * 0.5
        let clampedOriginX = min(centerRefX + maxAnchorDelta, max(centerRefX - maxAnchorDelta, anchorX))

        let stepDeg: Double = count > 1 ? (endAngleDeg - startAngleDeg) / Double(count - 1) : 0.0
        var results: [DynamicPillArcFanItemLayout] = []
        results.reserveCapacity(count)
        for i in 0..<count {
            let angleDeg = count > 1 ? (startAngleDeg + stepDeg * Double(i)) : 0.0
            let rad = angleDeg * .pi / 180.0
            let cx = clampedOriginX + sin(rad) * effectiveRadius
            let cy = anchorY - cos(rad) * effectiveRadius
            // Expressive tangent tilt (34% of radial angle) for authentic macOS curved fan silhouette
            let tilt = rad * 0.34
            let stagger = Double(i) * 0.020
            results.append(
                DynamicPillArcFanItemLayout(
                    index: i,
                    centerX: cx,
                    centerY: cy,
                    rotationRadians: tilt,
                    staggerDelay: stagger
                )
            )
        }
        return results
    }

    /// Computes upward-fanned full tactile card layouts radiating out of the Dynamic Pill along a
    /// compact, pronounced curved fan arc (tighter vertical rhythm + larger overall arc sweep angle
    /// matching macOS Dock's Fan stack while keeping every full card readable and inside safe bounds).
    public static func upwardCardFanLayouts(
        count: Int,
        anchorX: Double,
        anchorY: Double,
        containerWidth: Double,
        containerHeight: Double,
        topSafeInset: Double = 64.0,
        cardWidth: Double = 236.0,
        cardHeight: Double = 50.0
    ) -> [DynamicPillArcFanItemLayout] {
        guard count > 0 else { return [] }
        // Account for rotated bounding-box horizontal projection at max fan angle (~17.2 deg)
        let maxRotRad = 17.2 * .pi / 180.0
        let rotatedHalfW = (cardWidth * cos(maxRotRad) + cardHeight * sin(maxRotRad)) * 0.5
        let safeHalfW = max(cardWidth * 0.5, rotatedHalfW) + 12.0
        let minCenterX = safeHalfW
        let maxCenterX = max(minCenterX, containerWidth - safeHalfW)

        let bottomClearance = min(24.0, max(14.0, containerHeight * 0.028))
        let lowestY = anchorY - (cardHeight * 0.5 + bottomClearance)
        let highestAllowedY = max(topSafeInset + cardHeight * 0.5 + 24.0, 92.0)
        let availableRise = max(Double(max(1, count - 1)) * 36.0, lowestY - highestAllowedY)
        // Refined tighter spacing (~16pt open gap between consecutive cards) for a cohesive curved fan
        let targetStepY = cardHeight + 16.0
        let desiredStepY = min(targetStepY, max(38.0, availableRise / Double(max(1, count - 1))))

        // Fan upward and outward along an expressive sweeping arc toward the open side of the screen
        let screenMidX = containerWidth * 0.5
        let baseCenterX = min(maxCenterX, max(minCenterX, anchorX))
        let maxArcBowX = min(64.0, max(24.0, (containerWidth - cardWidth) * 0.48))
        let bowSign: Double = (anchorX <= screenMidX) ? 1.0 : -1.0

        var results: [DynamicPillArcFanItemLayout] = []
        results.reserveCapacity(count)
        for i in 0..<count {
            let t = count > 1 ? Double(i) / Double(count - 1) : 0.0
            // Expressive curved fan angle (3.6° at bottom up to 17.2° at top)
            let rotDeg = bowSign * (3.6 + pow(t, 1.15) * 13.6)
            let rotRad = rotDeg * .pi / 180.0
            // Subtle circular foreshortening along Y complements the wider horizontal bow
            let arcDropY = (1.0 - cos(rotRad)) * cardWidth * 0.16
            let cy = max(highestAllowedY, lowestY - Double(i) * desiredStepY + arcDropY)
            let curveX = bowSign * (pow(t, 1.42) * maxArcBowX)
            let cx = min(maxCenterX, max(minCenterX, baseCenterX + curveX))
            let stagger = Double(i) * 0.020
            results.append(
                DynamicPillArcFanItemLayout(
                    index: i,
                    centerX: cx,
                    centerY: cy,
                    rotationRadians: rotRad,
                    staggerDelay: stagger
                )
            )
        }
        return results
    }

    /// Finds the fanned card currently under the user's sliding thumb, using generous rectangular
    /// card-corridor hit testing so continuous vertical/curved thumb scrubbing feels effortless.
    public static func nearestUpwardCardFanIndex(
        pointX: Double,
        pointY: Double,
        layouts: [DynamicPillArcFanItemLayout],
        cardHalfWidth: Double = 134.0,
        cardHalfHeight: Double = 32.0
    ) -> Int? {
        guard !layouts.isEmpty else { return nil }
        var bestIndex: Int?
        var bestScore = Double.greatestFiniteMagnitude
        for item in layouts {
            let dx = abs(pointX - item.centerX)
            let dy = abs(pointY - item.centerY)
            guard dx <= cardHalfWidth + 44.0, dy <= cardHalfHeight + 24.0 else { continue }
            // Weight vertical proximity higher since cards fan upward along Y
            let score = dy * 1.45 + dx * 0.28
            if score < bestScore {
                bestScore = score
                bestIndex = item.index
            }
        }
        return bestIndex
    }

    /// Non-overlapping two-phase choreography for smoothly morphing the full Dynamic Pill into
    /// the slim official brand-lockup capsule without ghosting or abrupt layer snaps.
    public static func scrollMorphSample(progress: Double) -> DynamicPillScrollMorphSample {
        let p = min(1.0, max(0.0, progress))
        let exitPhase = min(1.0, p / 0.44)
        let exitEase = easeInOutCubic(exitPhase)
        let enterPhase = min(1.0, max(0.0, (p - 0.44) / 0.56))
        let enterEase = easeOutCubic(enterPhase)

        return DynamicPillScrollMorphSample(
            fullContentAlpha: max(0.0, 1.0 - exitEase),
            fullContentScale: 1.0 - 0.11 * exitEase,
            fullContentOffsetY: 3.5 * exitEase,
            slimBrandAlpha: enterEase,
            slimBrandScale: 0.86 + 0.14 * enterEase,
            slimBrandOffsetY: 4.5 * (1.0 - enterEase)
        )
    }

    /// Finds the nearest semi-arc card within `maxHitDistance` of the user's dragging finger.
    public static func nearestArcFanIndex(
        pointX: Double,
        pointY: Double,
        layouts: [DynamicPillArcFanItemLayout],
        maxHitDistance: Double = 54.0
    ) -> Int? {
        var bestIndex: Int?
        var bestDistance = maxHitDistance
        for item in layouts {
            let d = hypot(pointX - item.centerX, pointY - item.centerY)
            if d <= bestDistance {
                bestDistance = d
                bestIndex = item.index
            }
        }
        return bestIndex
    }

    /// Determines whether downward Home feed scrolling should morph the Dynamic Pill into its
    /// compact slim Logo+Text capsule. Returns `true` when scrolling downward past `24pt`,
    /// `false` near top (`<= 14pt`) or on intentional upward scroll (`deltaY <= -6pt`),
    /// otherwise preserves `currentlyMinimized` for hysteresis stability.
    public static func resolveScrollMinimizedState(
        offsetY: Double,
        deltaY: Double,
        currentlyMinimized: Bool
    ) -> Bool {
        if offsetY <= 14.0 {
            return false
        }
        if deltaY >= 2.0 && offsetY > 24.0 {
            return true
        }
        if deltaY <= -6.0 {
            return false
        }
        return currentlyMinimized
    }

    /// Smooth opacity envelope for the Brand card's subtle gesture micro-caption:
    /// fades in (`0...0.28s`), holds calmly (`0.28...3.10s`), and dissolves cleanly (`3.10...4.25s`).
    public static func brandHintAlpha(elapsedSeconds: Double) -> Double {
        if elapsedSeconds <= 0.0 { return 0.0 }
        let peak = 0.84
        if elapsedSeconds < 0.28 {
            return peak * easeOutCubic(elapsedSeconds / 0.28)
        }
        if elapsedSeconds < 3.10 {
            return peak
        }
        if elapsedSeconds < 4.25 {
            let u = (elapsedSeconds - 3.10) / 1.15
            return peak * (1.0 - easeInOutCubic(u))
        }
        return 0.0
    }

    /// Switches front card to `.resume` strictly when returning from playback with valid watch history.
    public static func resolveCardOnPlaybackReturn(
        current: DynamicPillCardKind,
        hasWatchHistory: Bool
    ) -> DynamicPillCardKind {
        hasWatchHistory ? .resume : current
    }

    /// Clamped progress ratio for the Resume card progress track (`0.06...1.0`), or `nil` when duration is unknown.
    public static func resumeProgressFraction(positionSec: Int, durationSec: Int) -> Double? {
        guard durationSec > 0 else {
            return positionSec > 0 ? 0.22 : nil
        }
        let ratio = Double(max(0, positionSec)) / Double(durationSec)
        return min(1.0, max(0.06, ratio))
    }

    /// Formats compact episode + progress metadata (e.g. `第03集 · 18:42 / 45:00` or `04:38 / 12:14`).
    public static func formatResumeSubtitle(
        episode: String,
        positionSec: Int,
        durationSec: Int
    ) -> String {
        let cleanEpisode = episode.trimmingCharacters(in: .whitespacesAndNewlines)
        let timePart: String
        if durationSec > 0 {
            timePart = "\(formatCompactTimecode(positionSec)) / \(formatCompactTimecode(durationSec))"
        } else if positionSec > 0 {
            timePart = "已看 \(formatCompactTimecode(positionSec))"
        } else {
            timePart = "点击继续观看"
        }
        if cleanEpisode.isEmpty {
            return timePart
        }
        return "\(cleanEpisode) · \(timePart)"
    }

    /// Tabular `MM:SS` or `H:MM:SS` formatter for Resume card timecodes.
    public static func formatCompactTimecode(_ seconds: Int) -> String {
        let clamped = max(0, seconds)
        let h = clamped / 3600
        let m = (clamped % 3600) / 60
        let s = clamped % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%02d:%02d", m, s)
    }

    private static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    private static func smoothstep(_ t: Double) -> Double {
        let x = min(1.0, max(0.0, t))
        return x * x * (3.0 - 2.0 * x)
    }

    private static func easeOutCubic(_ t: Double) -> Double {
        let inv = 1.0 - min(1.0, max(0.0, t))
        return 1.0 - inv * inv * inv
    }

    private static func easeInOutCubic(_ t: Double) -> Double {
        let x = min(1.0, max(0.0, t))
        if x < 0.5 {
            return 4.0 * x * x * x
        }
        let f = -2.0 * x + 2.0
        return 1.0 - (f * f * f) * 0.5
    }
}
