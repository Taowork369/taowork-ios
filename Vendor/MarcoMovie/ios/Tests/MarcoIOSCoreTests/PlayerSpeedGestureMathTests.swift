// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only

import MarcoIOSCore
import XCTest

final class PlayerSpeedGestureMathTests: XCTestCase {
    func testClampQuantizeAndFormatAcrossFull5xRange() {
        XCTAssertEqual(PlayerSpeedGestureMath.clampAndQuantizeSpeed(0.1), 0.5, accuracy: 0.0001)
        XCTAssertEqual(PlayerSpeedGestureMath.clampAndQuantizeSpeed(7.2), 5.0, accuracy: 0.0001)
        XCTAssertEqual(PlayerSpeedGestureMath.clampAndQuantizeSpeed(2.33), 2.35, accuracy: 0.0001)
        XCTAssertEqual(PlayerSpeedGestureMath.clampAndQuantizeSpeed(.nan), 1.0, accuracy: 0.0001)

        XCTAssertEqual(PlayerSpeedGestureMath.formatSpeed(1.0), "1.0x")
        XCTAssertEqual(PlayerSpeedGestureMath.formatSpeed(1.25), "1.25x")
        XCTAssertEqual(PlayerSpeedGestureMath.formatSpeed(2.0), "2.0x")
        XCTAssertEqual(PlayerSpeedGestureMath.formatSpeed(4.75), "4.75x")
        XCTAssertEqual(PlayerSpeedGestureMath.formatSpeed(5.0), "5.0x")

        XCTAssertEqual(PlayerSpeedGestureMath.normalizedProgress(for: 0.5), 0.0, accuracy: 0.0001)
        XCTAssertEqual(PlayerSpeedGestureMath.normalizedProgress(for: 5.0), 1.0, accuracy: 0.0001)
        XCTAssertEqual(PlayerSpeedGestureMath.normalizedProgress(for: 2.75), 0.5, accuracy: 0.0001)
    }

    func testHorizontalLongPressScrubSupportsLeftDecreaseAndRight5xIncrease() {
        // Stationary within 8pt dead-zone stays at 2.0x
        XCTAssertEqual(
            PlayerSpeedGestureMath.scrubSpeed(horizontalDeltaPt: 5.0, containerWidthPt: 844.0),
            2.0,
            accuracy: 0.0001
        )

        // Dragging right smoothly climbs above 2.0x up to 5.0x cap
        let midRight = PlayerSpeedGestureMath.scrubSpeed(horizontalDeltaPt: 120.0, containerWidthPt: 844.0)
        XCTAssertGreaterThan(midRight, 2.8)
        XCTAssertLessThan(midRight, 3.5)

        let farRight = PlayerSpeedGestureMath.scrubSpeed(horizontalDeltaPt: 480.0, containerWidthPt: 844.0)
        XCTAssertEqual(farRight, 5.0, accuracy: 0.0001)

        // Dragging left smoothly drops below 2.0x down to 0.5x floor
        let midLeft = PlayerSpeedGestureMath.scrubSpeed(horizontalDeltaPt: -100.0, containerWidthPt: 844.0)
        XCTAssertLessThan(midLeft, 1.3)
        XCTAssertGreaterThan(midLeft, 0.9)

        let farLeft = PlayerSpeedGestureMath.scrubSpeed(horizontalDeltaPt: -300.0, containerWidthPt: 844.0)
        XCTAssertEqual(farLeft, 0.5, accuracy: 0.0001)
    }

    func testUpSwipeLocksSelectedSpeedWithHysteresis() {
        // First dial speed right to ~3.0x
        let dialed = PlayerSpeedGestureMath.evaluateLongPressDrag(
            dx: 120.0,
            dy: -4.0,
            containerWidthPt: 844.0,
            previousSpeed: 2.0,
            currentlyArmedForLock: false
        )
        XCTAssertFalse(dialed.isLockArmed)
        XCTAssertGreaterThan(dialed.speed, 2.8)

        // Then swipe upward past threshold -> locks at previously dialed speed without jittering
        let locked = PlayerSpeedGestureMath.evaluateLongPressDrag(
            dx: 126.0,
            dy: -56.0,
            containerWidthPt: 844.0,
            previousSpeed: dialed.speed,
            currentlyArmedForLock: false
        )
        XCTAssertTrue(locked.isLockArmed)
        XCTAssertEqual(locked.lockPullProgress, 1.0, accuracy: 0.001)
        XCTAssertEqual(locked.speed, dialed.speed, accuracy: 0.0001)

        // Slight downward drift above cancel threshold stays locked (hysteresis)
        let heldLock = PlayerSpeedGestureMath.evaluateLongPressDrag(
            dx: 130.0,
            dy: -32.0,
            containerWidthPt: 844.0,
            previousSpeed: dialed.speed,
            currentlyArmedForLock: true
        )
        XCTAssertTrue(heldLock.isLockArmed)

        // Pulling back down below cancel threshold cancels lock and resumes live horizontal scrub
        let cancelled = PlayerSpeedGestureMath.evaluateLongPressDrag(
            dx: 0.0,
            dy: -10.0,
            containerWidthPt: 844.0,
            previousSpeed: dialed.speed,
            currentlyArmedForLock: true
        )
        XCTAssertFalse(cancelled.isLockArmed)
        XCTAssertEqual(cancelled.speed, 2.0, accuracy: 0.0001)
    }

    func testPlaybackPreferencesAllows5xSpeed() {
        let prefs = PlaybackPreferences(playSpeed: 4.5)
        XCTAssertEqual(prefs.playSpeed, 4.5, accuracy: 0.0001)
        let capped = PlaybackPreferences(playSpeed: 9.0)
        XCTAssertEqual(capped.playSpeed, 5.0, accuracy: 0.0001)
    }
}
