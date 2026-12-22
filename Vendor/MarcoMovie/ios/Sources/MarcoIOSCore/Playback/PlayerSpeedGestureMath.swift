// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS Core — Pure-Swift Continuous Playback Speed Slider & Long-Press Gesture Math

import Foundation

/// Output sample emitted while the user drags horizontally or swipes upward during a hidden-HUD
/// fullscreen long-press speed boost gesture.
public struct LongPressSpeedDragSample: Equatable, Sendable {
    public let speed: Double
    public let normalizedProgress: Double
    public let isLockArmed: Bool
    public let lockPullProgress: Double
    public let snappedNotch: Double?

    public init(
        speed: Double,
        normalizedProgress: Double,
        isLockArmed: Bool,
        lockPullProgress: Double,
        snappedNotch: Double?
    ) {
        self.speed = speed
        self.normalizedProgress = normalizedProgress
        self.isLockArmed = isLockArmed
        self.lockPullProgress = lockPullProgress
        self.snappedNotch = snappedNotch
    }
}

/// Pure, UIKit-free math for Marco Movie's continuous 0.5x–5.0x playback speed slider
/// and hidden-HUD fullscreen long-press (default 2.0x -> horizontal drag scrub -> swipe-up lock).
public enum PlayerSpeedGestureMath {
    public static let minSpeed: Double = 0.50
    public static let maxSpeed: Double = 5.00
    public static let defaultLongPressBoostSpeed: Double = 2.00
    public static let stepSize: Double = 0.05
    public static let notchSpeeds: [Double] = [0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0]
    public static let upSwipeLockThresholdPt: Double = 46.0
    public static let upSwipeCancelThresholdPt: Double = 24.0

    /// Clamps and quantizes any raw playback speed to `[0.50, 5.00]` in `0.05x` increments.
    public static func clampAndQuantizeSpeed(_ raw: Double) -> Double {
        guard raw.isFinite else { return 1.0 }
        let clamped = min(max(raw, minSpeed), maxSpeed)
        let steps = (clamped / stepSize).rounded()
        return min(max(steps * stepSize, minSpeed), maxSpeed)
    }

    /// Maps a speed in `[0.50, 5.00]` to `[0.0, 1.0]` for slider gauges and micro-bars.
    public static func normalizedProgress(for speed: Double) -> Double {
        let clamped = clampAndQuantizeSpeed(speed)
        return min(max((clamped - minSpeed) / (maxSpeed - minSpeed), 0.0), 1.0)
    }

    /// Returns a matching major notch speed if `speed` sits cleanly on one of `notchSpeeds`.
    public static func matchingNotch(for speed: Double) -> Double? {
        let q = clampAndQuantizeSpeed(speed)
        return notchSpeeds.first(where: { abs($0 - q) < 0.011 })
    }

    /// Formats playback speed cleanly (`1.0x`, `1.25x`, `2.0x`, `3.5x`, `5.0x`).
    public static func formatSpeed(_ speed: Double) -> String {
        let q = clampAndQuantizeSpeed(speed)
        let hundredths = Int((q * 100.0).rounded())
        if hundredths % 10 == 0 {
            return String(format: "%.1fx", Double(hundredths) / 100.0)
        }
        return String(format: "%.2fx", Double(hundredths) / 100.0)
    }

    /// Computes continuous horizontal drag playback speed centered around `baseSpeed` (default `2.0x`).
    /// Dragging right smoothly ramps up to `5.0x`; dragging left smoothly dials down to `0.5x`.
    public static func scrubSpeed(
        baseSpeed: Double = defaultLongPressBoostSpeed,
        horizontalDeltaPt dx: Double,
        containerWidthPt width: Double
    ) -> Double {
        let safeWidth = max(240.0, width.isFinite ? width : 390.0)
        // Roughly 85–112pt per +1.0x so right drag reaches 5.0x comfortably on both portrait and landscape phones.
        let ptsPerUnit = min(max(safeWidth * 0.16, 76.0), 112.0)
        // Slight 8pt horizontal dead-zone so stationary long-presses stay locked cleanly on 2.0x.
        let effectiveDx: Double
        if abs(dx) <= 8.0 {
            effectiveDx = 0.0
        } else {
            effectiveDx = dx > 0 ? (dx - 8.0) : (dx + 8.0)
        }
        let raw = baseSpeed + (effectiveDx / ptsPerUnit)
        return clampAndQuantizeSpeed(raw)
    }

    /// Evaluates a full drag frame during hidden-HUD long-press:
    /// - Horizontal travel continuously scrubs speed across `[0.50, 5.00]`.
    /// - Pulling upward (`dy <= -46pt`) arms speed lock (with hysteresis back down to `-24pt`),
    ///   freezing the horizontal speed while strongly pulled up so release locks the exact intended speed.
    public static func evaluateLongPressDrag(
        dx: Double,
        dy: Double,
        containerWidthPt width: Double,
        previousSpeed: Double,
        currentlyArmedForLock: Bool,
        baseBoostSpeed: Double = defaultLongPressBoostSpeed
    ) -> LongPressSpeedDragSample {
        let upwardPull = max(0.0, -dy)
        let lockPullProgress = min(max(upwardPull / upSwipeLockThresholdPt, 0.0), 1.0)

        let isVerticalDominantForLock = upwardPull >= upSwipeLockThresholdPt
            && (abs(dx) < 28.0 || upwardPull >= abs(dx) * 0.32)

        let nextLockArmed: Bool
        if currentlyArmedForLock {
            nextLockArmed = upwardPull >= upSwipeCancelThresholdPt
        } else {
            nextLockArmed = isVerticalDominantForLock
        }

        // Freeze horizontal speed once the user is actively pulling straight up to lock so releasing
        // never drifts off the speed they just dialed in.
        let nextSpeed: Double
        if nextLockArmed {
            nextSpeed = clampAndQuantizeSpeed(previousSpeed)
        } else {
            nextSpeed = scrubSpeed(
                baseSpeed: baseBoostSpeed,
                horizontalDeltaPt: dx,
                containerWidthPt: width
            )
        }

        return LongPressSpeedDragSample(
            speed: nextSpeed,
            normalizedProgress: normalizedProgress(for: nextSpeed),
            isLockArmed: nextLockArmed,
            lockPullProgress: lockPullProgress,
            snappedNotch: matchingNotch(for: nextSpeed)
        )
    }
}
