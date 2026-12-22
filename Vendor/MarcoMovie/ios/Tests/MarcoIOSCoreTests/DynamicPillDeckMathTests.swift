// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Pure-Swift Regression Tests for Dynamic Pill Physics, Swipe Math & Dock Style Preferences

import Foundation
import XCTest
@testable import MarcoIOSCore

final class DynamicPillDeckMathTests: XCTestCase {
    func testOneWayCyclicProgressionAcrossAllSixCards() {
        var card = DynamicPillCardKind.brand
        let expectedOrder: [DynamicPillCardKind] = [
            .resume,
            .source,
            .live,
            .cloud,
            .favorites,
            .brand,
        ]
        for expected in expectedOrder {
            card = card.next
            XCTAssertEqual(card, expected)
        }
    }

    func testOmniDirectional360SwipeCommitThresholds() {
        // Cardinal + diagonal slow drags beyond 24% reference span must commit
        let commits: [(Double, Double)] = [
            (0, -18),
            (0, 22),
            (-36, 0),
            (36, 0),
            (-26, 26),
            (28, -22),
        ]
        for (dx, dy) in commits {
            XCTAssertTrue(
                DynamicPillDeckMath.shouldCommitOmniSwipe(
                    dx: dx,
                    dy: dy,
                    velocityX: 0,
                    velocityY: 0,
                    cardWidth: 248,
                    cardHeight: 62
                ),
                "Expected drag (\(dx), \(dy)) to commit card advance"
            )
        }

        // Tiny jitter must never commit
        XCTAssertFalse(
            DynamicPillDeckMath.shouldCommitOmniSwipe(
                dx: 0.5,
                dy: 0.4,
                velocityX: 900,
                velocityY: 0,
                cardWidth: 248,
                cardHeight: 62
            )
        )

        // Short flick commits only when velocity aligns with drag direction
        XCTAssertTrue(
            DynamicPillDeckMath.shouldCommitOmniSwipe(
                dx: 16,
                dy: 0,
                velocityX: 340,
                velocityY: 0,
                cardWidth: 248,
                cardHeight: 62
            )
        )
        XCTAssertFalse(
            DynamicPillDeckMath.shouldCommitOmniSwipe(
                dx: 16,
                dy: 0,
                velocityX: -340,
                velocityY: 0,
                cardWidth: 248,
                cardHeight: 62
            )
        )
    }

    func testDragFollowKinematicsAndTiltClamping() {
        let rest = DynamicPillDeckMath.dragFollowSample(dx: 0, dy: 0, cardWidth: 248, cardHeight: 62)
        XCTAssertEqual(rest.offsetX, 0, accuracy: 0.001)
        XCTAssertEqual(rest.offsetY, 0, accuracy: 0.001)
        XCTAssertEqual(rest.tiltRadians, 0, accuracy: 0.001)
        XCTAssertEqual(rest.revealProgress, 0, accuracy: 0.001)

        let farRight = DynamicPillDeckMath.dragFollowSample(dx: 360, dy: -40, cardWidth: 248, cardHeight: 62)
        XCTAssertGreaterThan(farRight.offsetX, 0)
        XCTAssertLessThanOrEqual(farRight.offsetX, 120)
        XCTAssertLessThanOrEqual(abs(farRight.tiltRadians), 0.166)
        XCTAssertEqual(farRight.revealProgress, 1.0, accuracy: 0.001)

        let farLeft = DynamicPillDeckMath.dragFollowSample(dx: -360, dy: 20, cardWidth: 248, cardHeight: 62)
        XCTAssertLessThan(farLeft.tiltRadians, 0)
        XCTAssertGreaterThanOrEqual(farLeft.tiltRadians, -0.166)
    }

    func testPeelApexFollowsSwipeAngle() {
        let upApex = DynamicPillDeckMath.peelApexOffset(dx: 0, dy: -30, cardWidth: 248, cardHeight: 62)
        XCTAssertEqual(upApex.x, 0, accuracy: 0.001)
        XCTAssertLessThan(upApex.y, -60)

        let rightApex = DynamicPillDeckMath.peelApexOffset(dx: 40, dy: 0, cardWidth: 248, cardHeight: 62)
        XCTAssertGreaterThan(rightApex.x, 100)
        XCTAssertEqual(rightApex.y, 0, accuracy: 0.001)
        XCTAssertGreaterThan(rightApex.tiltRadians, 0)
    }

    func testBrandHintAlphaEnvelope() {
        XCTAssertEqual(DynamicPillDeckMath.brandHintAlpha(elapsedSeconds: 0.0), 0.0, accuracy: 0.001)
        XCTAssertGreaterThan(DynamicPillDeckMath.brandHintAlpha(elapsedSeconds: 0.14), 0.2)
        XCTAssertEqual(DynamicPillDeckMath.brandHintAlpha(elapsedSeconds: 1.5), 0.84, accuracy: 0.001)
        let fading = DynamicPillDeckMath.brandHintAlpha(elapsedSeconds: 3.65)
        XCTAssertGreaterThan(fading, 0.0)
        XCTAssertLessThan(fading, 0.84)
        XCTAssertEqual(DynamicPillDeckMath.brandHintAlpha(elapsedSeconds: 4.5), 0.0, accuracy: 0.001)
    }

    func testResumeFormattingAndPlaybackReturnActivation() {
        XCTAssertEqual(DynamicPillDeckMath.resolveCardOnPlaybackReturn(current: .source, hasWatchHistory: false), .source)
        XCTAssertEqual(DynamicPillDeckMath.resolveCardOnPlaybackReturn(current: .source, hasWatchHistory: true), .resume)

        XCTAssertNil(DynamicPillDeckMath.resumeProgressFraction(positionSec: 0, durationSec: 0))
        XCTAssertEqual(DynamicPillDeckMath.resumeProgressFraction(positionSec: 120, durationSec: 0) ?? 0, 0.22, accuracy: 0.001)
        XCTAssertEqual(DynamicPillDeckMath.resumeProgressFraction(positionSec: 2, durationSec: 3600) ?? 0, 0.06, accuracy: 0.001)
        XCTAssertEqual(DynamicPillDeckMath.resumeProgressFraction(positionSec: 1800, durationSec: 3600) ?? 0, 0.50, accuracy: 0.001)

        XCTAssertEqual(
            DynamicPillDeckMath.formatResumeSubtitle(episode: "第03集", positionSec: 278, durationSec: 734),
            "第03集 · 04:38 / 12:14"
        )
        XCTAssertEqual(
            DynamicPillDeckMath.formatResumeSubtitle(episode: "", positionSec: 3665, durationSec: 7200),
            "1:01:05 / 2:00:00"
        )
    }

    func testPlaybackPreferencesBottomDockStyleCodableAndLegacyDefault() throws {
        let defaultPrefs = PlaybackPreferences()
        XCTAssertEqual(defaultPrefs.iosBottomDockStyle, .dynamicPill)

        var classicPrefs = PlaybackPreferences()
        classicPrefs.iosBottomDockStyle = .classicDock
        let encoded = try JSONEncoder().encode(classicPrefs)
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: encoded)
        XCTAssertEqual(decoded.iosBottomDockStyle, .classicDock)

        // Legacy JSON missing iosBottomDockStyle must default cleanly to .dynamicPill
        let legacyJson = Data("{\"playSpeed\":1.25,\"appThemeMode\":\"dark\"}".utf8)
        let legacyDecoded = try JSONDecoder().decode(PlaybackPreferences.self, from: legacyJson)
        XCTAssertEqual(legacyDecoded.iosBottomDockStyle, .dynamicPill)
        XCTAssertEqual(legacyDecoded.playSpeed, 1.25, accuracy: 0.001)
    }

    func testArcFanItemLayoutsSymmetryBoundsAndHitDetection() {
        let layouts = DynamicPillDeckMath.arcFanItemLayouts(
            count: DynamicPillCardKind.allCases.count,
            preferredRadius: 152.0,
            startAngleDeg: -65.0,
            endAngleDeg: 65.0,
            anchorX: 160.0,
            anchorY: 740.0,
            containerWidth: 390.0,
            itemHalfWidth: 29.0,
            horizontalInset: 14.0
        )
        XCTAssertEqual(layouts.count, 6)

        // All 6 items must stay inside horizontal safe margins and arch above anchorY
        for item in layouts {
            XCTAssertGreaterThanOrEqual(item.centerX - 29.0, 13.5)
            XCTAssertLessThanOrEqual(item.centerX + 29.0, 390.0 - 13.5)
            XCTAssertLessThan(item.centerY, 740.0)
        }
        // Center items sit higher than outer extremes (forming a true upward semi-arc)
        XCTAssertLessThan(layouts[2].centerY, layouts[0].centerY)
        XCTAssertLessThan(layouts[3].centerY, layouts[5].centerY)
        // Leftmost tilts counter-clockwise, rightmost tilts clockwise
        XCTAssertLessThan(layouts[0].rotationRadians, 0)
        XCTAssertGreaterThan(layouts[5].rotationRadians, 0)
        // Strictly ordered left-to-right
        for i in 1..<layouts.count {
            XCTAssertGreaterThan(layouts[i].centerX, layouts[i - 1].centerX)
        }

        // Nearest hit detection matches exact card center and returns nil far away
        let hit = DynamicPillDeckMath.nearestArcFanIndex(
            pointX: layouts[3].centerX + 4,
            pointY: layouts[3].centerY - 3,
            layouts: layouts
        )
        XCTAssertEqual(hit, 3)
        let miss = DynamicPillDeckMath.nearestArcFanIndex(
            pointX: 195.0,
            pointY: 200.0,
            layouts: layouts
        )
        XCTAssertNil(miss)
    }

    func testScrollMinimizedStateMachine() {
        XCTAssertFalse(DynamicPillDeckMath.resolveScrollMinimizedState(offsetY: 8, deltaY: 12, currentlyMinimized: true))
        XCTAssertTrue(DynamicPillDeckMath.resolveScrollMinimizedState(offsetY: 48, deltaY: 5, currentlyMinimized: false))
        XCTAssertTrue(DynamicPillDeckMath.resolveScrollMinimizedState(offsetY: 90, deltaY: 0, currentlyMinimized: true))
        XCTAssertFalse(DynamicPillDeckMath.resolveScrollMinimizedState(offsetY: 90, deltaY: -10, currentlyMinimized: true))
    }

    func testCardTuckSample360LandsVisiblyAtBottomOfStack() {
        let start = DynamicPillDeckMath.cardTuckSample360(
            progress: 0.0,
            startOffsetX: 28,
            startOffsetY: -6,
            dirX: 42,
            dirY: -8,
            cardWidth: 236,
            cardHeight: 54,
            velocityX: 720,
            velocityY: -90,
            startTiltRadians: 0.08,
            startPitchRadians: 0.05,
            startYawRadians: 0.10,
            startScale: 1.02
        )
        XCTAssertFalse(start.behindDeck, "Peel phase starts in front of deck")
        XCTAssertEqual(start.alpha, 1.0, accuracy: 0.01)
        // Frame-0 exact pose continuity (zero 1-frame snap on finger release)
        XCTAssertEqual(start.translationX, 28.0, accuracy: 0.01)
        XCTAssertEqual(start.translationY, -6.0, accuracy: 0.01)
        XCTAssertEqual(start.tiltRadians, 0.08, accuracy: 0.005)
        XCTAssertEqual(start.pitchRadians, 0.05, accuracy: 0.005)
        XCTAssertEqual(start.yawRadians, 0.10, accuracy: 0.005)
        XCTAssertEqual(start.scale, 1.02, accuracy: 0.005)

        // Zero-hitch apex check: finite-difference speed across the behind-deck crossing (0.38 -> 0.46)
        // must stay brisk and strictly non-zero (no dead stop pause at apex)
        let preApex = DynamicPillDeckMath.cardTuckSample360(
            progress: 0.38,
            startOffsetX: 28,
            startOffsetY: -6,
            dirX: 42,
            dirY: -8,
            cardWidth: 236,
            cardHeight: 54,
            velocityX: 720,
            velocityY: -90
        )
        let mid = DynamicPillDeckMath.cardTuckSample360(
            progress: 0.46,
            startOffsetX: 28,
            startOffsetY: -6,
            dirX: 42,
            dirY: -8,
            cardWidth: 236,
            cardHeight: 54,
            velocityX: 720,
            velocityY: -90
        )
        let apexStepDist = hypot(mid.translationX - preApex.translationX, mid.translationY - preApex.translationY)
        XCTAssertGreaterThan(apexStepDist, 8.0, "Orbital tuck must flow continuously across apex without pausing")
        XCTAssertTrue(mid.behindDeck, "Card must cross behind deck immediately past tuck handoff")
        XCTAssertGreaterThan(abs(mid.translationX), 40.0, "Card must clear deck edge before tucking underneath")
        XCTAssertGreaterThanOrEqual(mid.alpha, 0.72, "Card must stay visible while turning around behind stack")

        let end = DynamicPillDeckMath.cardTuckSample360(
            progress: 1.0,
            startOffsetX: 28,
            startOffsetY: -6,
            dirX: 42,
            dirY: -8,
            cardWidth: 236,
            cardHeight: 54,
            velocityX: 720,
            velocityY: -90
        )
        XCTAssertTrue(end.behindDeck, "Tucked card must finish behind stack")
        XCTAssertEqual(end.translationX, 0.0, accuracy: 0.01)
        XCTAssertEqual(end.translationY, 10.2, accuracy: 0.05, "Tucked card must settle cleanly at bottom-of-stack slot")
        XCTAssertEqual(end.scale, 0.85, accuracy: 0.01)
        XCTAssertEqual(end.pitchRadians, 0.0, accuracy: 0.01)
        XCTAssertEqual(end.yawRadians, 0.0, accuracy: 0.01)
        XCTAssertLessThan(end.depthZ, 0.0, "Settled tucked card must sit behind front card in 3D Z-depth")
        XCTAssertGreaterThanOrEqual(end.alpha, 0.70, "Tucked card must remain solidly visible at bottom of stack instead of vanishing")

        // Velocity-adaptive duration tightens crisply on fast flicks
        let slowDur = DynamicPillDeckMath.tuckDuration(velocityX: 100, velocityY: 0)
        let fastDur = DynamicPillDeckMath.tuckDuration(velocityX: 1200, velocityY: -200)
        XCTAssertLessThan(fastDur, slowDur)
        XCTAssertGreaterThanOrEqual(fastDur, 0.23)
    }

    func testUpwardCardFanLayoutsAndCorridorHitTesting() {
        let layouts = DynamicPillDeckMath.upwardCardFanLayouts(
            count: DynamicPillCardKind.allCases.count,
            anchorX: 165.0,
            anchorY: 770.0,
            containerWidth: 390.0,
            containerHeight: 844.0,
            topSafeInset: 72.0,
            cardWidth: 236.0,
            cardHeight: 50.0
        )
        XCTAssertEqual(layouts.count, 6)

        // Cards fan upward monotonically with refined tighter vertical spacing & all within safe bounds
        for i in 0..<layouts.count {
            XCTAssertGreaterThanOrEqual(layouts[i].centerY - 25.0, 70.0)
            XCTAssertLessThan(layouts[i].centerY, 770.0)
            XCTAssertGreaterThanOrEqual(layouts[i].centerX - 118.0, 11.5)
            XCTAssertLessThanOrEqual(layouts[i].centerX + 118.0, 390.0 - 11.5)
            if i > 0 {
                let verticalStep = layouts[i - 1].centerY - layouts[i].centerY
                XCTAssertGreaterThanOrEqual(
                    verticalStep,
                    54.0,
                    "Upward fanned cards must remain non-overlapping and legible"
                )
                XCTAssertLessThanOrEqual(
                    verticalStep,
                    70.0,
                    "Upward fanned card spacing should stay compact and cohesive"
                )
            }
        }

        // Larger expressive curved arc sweep (>= 13 deg total spread from bottom card to top card)
        let firstRot = layouts.first?.rotationRadians ?? 0
        let lastRot = layouts.last?.rotationRadians ?? 0
        XCTAssertLessThan(firstRot, lastRot)
        let sweepDeg = abs(lastRot - firstRot) * 180.0 / .pi
        XCTAssertGreaterThanOrEqual(sweepDeg, 13.0, "Expanded fan arc angle should sweep >= 13 deg across cards")

        // Direct thumb scrub hit testing along card corridor
        let hit = DynamicPillDeckMath.nearestUpwardCardFanIndex(
            pointX: layouts[4].centerX - 60.0,
            pointY: layouts[4].centerY + 4.0,
            layouts: layouts,
            cardHalfWidth: 118.0,
            cardHalfHeight: 25.0
        )
        XCTAssertEqual(hit, 4)

        let farMiss = DynamicPillDeckMath.nearestUpwardCardFanIndex(
            pointX: 195.0,
            pointY: 20.0,
            layouts: layouts,
            cardHalfWidth: 118.0,
            cardHalfHeight: 25.0
        )
        XCTAssertNil(farMiss)
    }

    func testScrollMorphSampleTwoPhaseNonOverlappingCrossFade() {
        let expanded = DynamicPillDeckMath.scrollMorphSample(progress: 0.0)
        XCTAssertEqual(expanded.fullContentAlpha, 1.0, accuracy: 0.001)
        XCTAssertEqual(expanded.slimBrandAlpha, 0.0, accuracy: 0.001)

        // Phase 1 exit completes cleanly before Phase 2 slim brand rises (zero cross-fade collision)
        let exiting = DynamicPillDeckMath.scrollMorphSample(progress: 0.22)
        XCTAssertGreaterThan(exiting.fullContentAlpha, 0.0)
        XCTAssertEqual(exiting.slimBrandAlpha, 0.0, accuracy: 0.001)

        let handoff = DynamicPillDeckMath.scrollMorphSample(progress: 0.44)
        XCTAssertEqual(handoff.fullContentAlpha, 0.0, accuracy: 0.001)
        XCTAssertEqual(handoff.slimBrandAlpha, 0.0, accuracy: 0.001)

        let slim = DynamicPillDeckMath.scrollMorphSample(progress: 1.0)
        XCTAssertEqual(slim.fullContentAlpha, 0.0, accuracy: 0.001)
        XCTAssertEqual(slim.slimBrandAlpha, 1.0, accuracy: 0.001)
        XCTAssertEqual(slim.slimBrandScale, 1.0, accuracy: 0.001)
    }

    func testUserProfilePunkPresetsRandomNicknameAndTimeGreetings() throws {
        // 1. 8 Android-parity Punk Little Monster presets + exact names + legacy compatibility
        XCTAssertEqual(UserProfile.presetAvatarIds.count, 8)
        XCTAssertEqual(
            UserProfile.presetAvatarIds.map { UserProfile.presetAvatarDisplayName(for: $0) },
            ["莫西干", "赛博目镜", "铆钉耳麦", "闪电红毛", "星芒墨镜", "棋盘幽灵", "独眼伏特", "暗夜小蝠"]
        )
        XCTAssertEqual(UserProfile.resolvedPunkPresetAvatarId(for: "cinema_prism"), "avatar_punk_1")
        XCTAssertEqual(UserProfile.resolvedPunkPresetAvatarId(for: "neon_director"), "avatar_punk_3")
        XCTAssertEqual(UserProfile.resolvedPunkPresetAvatarId(for: "midnight_owl"), "avatar_punk_8")

        // 2. Random 第xxxx号用户 (1000...30000) generation + clamping + first-launch persistence across reload
        XCTAssertEqual(UserProfile.makeRandomUserNickname(number: 500), "第1000号用户")
        XCTAssertEqual(UserProfile.makeRandomUserNickname(number: 12846), "第12846号用户")
        XCTAssertEqual(UserProfile.makeRandomUserNickname(number: 99999), "第30000号用户")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("marco_profile_bootstrap_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storageA = IOSStorageManager(storageDirectory: tempDir, keychain: InMemoryKeychainStore())
        let firstProfile = storageA.userProfile()
        XCTAssertTrue(firstProfile.nickname.hasPrefix("第"), "First-launch nickname must start with 第")
        XCTAssertTrue(firstProfile.nickname.hasSuffix("号用户"), "First-launch nickname must end with 号用户")
        let digits = firstProfile.nickname.dropFirst().dropLast(3)
        let parsedNumber = try XCTUnwrap(Int(digits), "Nickname digits must parse as Int: \(firstProfile.nickname)")
        XCTAssertTrue(UserProfile.randomUserNumberRange.contains(parsedNumber), "Random user number must stay in 1000...30000")
        XCTAssertEqual(firstProfile.presetAvatarId, "avatar_punk_1")

        // Reloading from disk must keep the exact same persisted first-launch number
        let storageB = IOSStorageManager(storageDirectory: tempDir, keychain: InMemoryKeychainStore())
        XCTAssertEqual(storageB.userProfile().nickname, firstProfile.nickname)

        // Custom user nickname must never be overwritten on reload
        storageB.updateUserProfile { profile in
            profile.nickname = "影院老友"
            profile.presetAvatarId = "avatar_punk_5"
        }
        let storageC = IOSStorageManager(storageDirectory: tempDir, keychain: InMemoryKeychainStore())
        XCTAssertEqual(storageC.userProfile().nickname, "影院老友")
        XCTAssertEqual(storageC.userProfile().presetAvatarId, "avatar_punk_5")

        // 3. Time-of-day welcome greetings across all 24 hours (public & private space)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        var distinctTitles = Set<String>()
        for hour in 0..<24 {
            let date = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 6, day: 1, hour: hour, minute: 15)))
            let greeting = UserProfile.timeOfDayGreeting(for: date, calendar: cal, isPrivate: false)
            XCTAssertFalse(greeting.title.isEmpty)
            XCTAssertFalse(greeting.subtitle.isEmpty)
            XCTAssertFalse(greeting.symbolName.isEmpty)
            distinctTitles.insert(greeting.title)

            let privateGreeting = UserProfile.timeOfDayGreeting(for: date, calendar: cal, isPrivate: true)
            XCTAssertTrue(privateGreeting.title.hasPrefix("隐私空间 · "))
        }
        XCTAssertGreaterThanOrEqual(distinctTitles.count, 6, "Must show distinct greetings across different times of day")
    }
}
