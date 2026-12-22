// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only
// Marco Movie iOS — Unit Tests for iPad Adaptation, Line Selection Preservation,
// TV-Style Clock Preference Defaults & Verified IPA Download Progress

import CryptoKit
import Foundation
import XCTest
@testable import MarcoIOSCore

private final class UpdateTestLockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: T

    init(_ initial: T) {
        self.storage = initial
    }

    var value: T {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            storage = newValue
            lock.unlock()
        }
    }

    @discardableResult
    func mutate<R>(_ block: (inout T) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return block(&storage)
    }
}

private struct UpdateMockSegmentResponse: Sendable {
    let statusCode: Int
    let headers: [String: String]
    let body: Data
    let failImmediately: Error?
    let failAfterBody: Error?

    init(
        statusCode: Int = 200,
        headers: [String: String] = [:],
        body: Data = Data(),
        failImmediately: Error? = nil,
        failAfterBody: Error? = nil
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
        self.failImmediately = failImmediately
        self.failAfterBody = failAfterBody
    }
}

private final class UpdateResumeMockURLProtocol: URLProtocol, @unchecked Sendable {
    private static let handlerBox = UpdateTestLockedBox<(@Sendable (URLRequest) -> UpdateMockSegmentResponse)?>(nil)
    private let stoppedBox = UpdateTestLockedBox<Bool>(false)

    static func setHandler(_ handler: (@Sendable (URLRequest) -> UpdateMockSegmentResponse)?) {
        handlerBox.value = handler
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let spec = Self.handlerBox.value?(request) ?? UpdateMockSegmentResponse(statusCode: 404)
        if let immediate = spec.failImmediately {
            client?.urlProtocol(self, didFailWithError: immediate)
            return
        }
        let http = HTTPURLResponse(
            url: url,
            statusCode: spec.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: spec.headers
        )!
        client?.urlProtocol(self, didReceive: http, cacheStoragePolicy: .notAllowed)

        if let afterErr = spec.failAfterBody {
            // Deliver body chunk and subsequent stream drop asynchronously so URLSessionDataDelegate
            // processes `didReceive(response:)` + `completionHandler(.allow)` and flushes `didReceive(data:)`
            // to disk before CFNetwork aborts the stream with the simulated error.
            let body = spec.body
            DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.03) { [weak self] in
                guard let self = self, !self.stoppedBox.value else { return }
                if !body.isEmpty {
                    self.client?.urlProtocol(self, didLoad: body)
                }
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    guard let self = self, !self.stoppedBox.value else { return }
                    self.client?.urlProtocol(self, didFailWithError: afterErr)
                }
            }
        } else {
            if !spec.body.isEmpty {
                client?.urlProtocol(self, didLoad: spec.body)
            }
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {
        stoppedBox.value = true
    }
}

final class PadAdaptationLineSelectionAndUpdateTests: XCTestCase {
    override func tearDown() {
        UpdateResumeMockURLProtocol.setHandler(nil)
        super.tearDown()
    }
    // MARK: - 1. PlaybackLineSelectionResolver (Zero Snap-Back Across Devices)

    func testExplicitUserLineSelectionOverridesWatchHistoryPreferredLineAndUnloggedTier() {
        let lines = [
            CmsLine(id: "line_direct", name: "直链高速", episodes: [CmsEpisode(name: "第1集", url: "https://stream.marco.invalid/1.m3u8")]),
            CmsLine(id: "line_quark", name: "夸克原画", episodes: [CmsEpisode(name: "第1集", url: "mmquark://share?shareUrl=https://pan.quark.cn.invalid/s/abc123")]),
            CmsLine(id: "line_115", name: "115网盘", episodes: [CmsEpisode(name: "第1集", url: "mm115://share?shareUrl=https://115cdn.com.invalid/s/xyz999")]),
        ]

        // User explicitly tapped unlogged 115网盘 (index 2) while watch history points to 直链高速 and preferredLine is 夸克原画.
        let snapshot = SelectedLineSnapshot.capture(from: lines, index: 2)
        let resolved = PlaybackLineSelectionResolver.resolveLineIndex(
            in: lines,
            currentIndex: 2,
            userExplicitlySelected: true,
            explicitSnapshot: snapshot,
            preferredInitialSnapshot: nil,
            historyLineId: "line_direct",
            historyLineName: "直链高速",
            preferredLineKeyword: "夸克原画",
            loggedInDrives: ["quark"]
        )
        XCTAssertEqual(resolved, 2, "Explicitly tapped line must NEVER snap back to watch history, preferredLine, or logged-in line 0")
        XCTAssertFalse(
            PlaybackLineSelectionResolver.shouldAutoFailoverOnPlaybackError(userExplicitlySelectedLine: true),
            "Explicitly selected line must NOT trigger automatic silent failover back to line 0 on error"
        )
        XCTAssertTrue(
            PlaybackLineSelectionResolver.shouldAutoFailoverOnPlaybackError(userExplicitlySelectedLine: false),
            "Automatic initial launch may still fail over cleanly if default line fails"
        )
    }

    func testStage1ToStage2ExpansionAndResortingPreservesUserSelectedLine() {
        // Stage 1 placeholder lines before share expansion
        let stage1Lines = [
            CmsLine(id: "quark_raw", name: "夸克", episodes: [CmsEpisode(name: "展开中", url: "https://pan.quark.cn.invalid/s/aaa111")]),
            CmsLine(id: "115_raw", name: "115网盘", episodes: [CmsEpisode(name: "展开中", url: "https://115cdn.com.invalid/s/bbb222")]),
        ]
        let userTapSnap = SelectedLineSnapshot.capture(from: stage1Lines, index: 1)

        // Stage 2 expands IDs to `<rawId>|<canonicalUrl>`, appends numeric suffixes, and re-sorts logged-in drives to front.
        let stage2SortedLines = [
            CmsLine(id: "quark_raw|https://pan.quark.cn.invalid/s/aaa111", name: "夸克 1", episodes: [CmsEpisode(name: "第1集", url: "mmquark://file/1")]),
            CmsLine(id: "quark_raw|https://pan.quark.cn.invalid/s/ccc333", name: "夸克 2", episodes: [CmsEpisode(name: "第1集", url: "mmquark://file/2")]),
            CmsLine(id: "115_raw|https://115cdn.com.invalid/s/bbb222", name: "115网盘 1", episodes: [CmsEpisode(name: "第1集", url: "mm115://file/3")]),
        ]

        let resolved = PlaybackLineSelectionResolver.resolveLineIndex(
            in: stage2SortedLines,
            currentIndex: 1,
            userExplicitlySelected: true,
            explicitSnapshot: userTapSnap,
            preferredInitialSnapshot: userTapSnap,
            historyLineId: nil,
            historyLineName: nil,
            preferredLineKeyword: nil,
            loggedInDrives: ["quark"]
        )
        XCTAssertEqual(resolved, 2, "Stage 2 expanded/renamed line (`115_raw|...`, `115网盘 1`) must remain selected instead of snapping back to index 0")
    }

    func testNormalizedBaseLineNameStripsExpansionSuffixes() {
        XCTAssertEqual(PlaybackLineSelectionResolver.normalizedBaseLineName("夸克 1"), "夸克")
        XCTAssertEqual(PlaybackLineSelectionResolver.normalizedBaseLineName("115网盘#2"), "115网盘")
        XCTAssertEqual(PlaybackLineSelectionResolver.normalizedBaseLineName("百度网盘（3）"), "百度网盘")
        XCTAssertEqual(PlaybackLineSelectionResolver.normalizedBaseLineName("直链高清"), "直链高清")
    }

    // MARK: - 2. iPad Portrait Single-Row Top Bar Alignment Math

    func testPadHeaderAlignedTopOffsetCentersLogoDockAndRightPillsExactly() {
        let clearance = 24.0
        let dockTop = DuoPostureLayoutMath.padTopCapsuleMinY(statusBarClearance: clearance) // 32.0
        let dockHeight = 46.0
        let dockCenterY = dockTop + dockHeight * 0.5 // 55.0

        let compactLogoTop = DuoPostureLayoutMath.padHeaderAlignedTopOffset(
            dockTop: dockTop,
            dockHeight: dockHeight,
            itemHeight: 36.0
        )
        let standardLogoTop = DuoPostureLayoutMath.padHeaderAlignedTopOffset(
            dockTop: dockTop,
            dockHeight: dockHeight,
            itemHeight: 40.0
        )
        let pillsTop = DuoPostureLayoutMath.padHeaderAlignedTopOffset(
            dockTop: dockTop,
            dockHeight: dockHeight,
            itemHeight: 34.0
        )

        XCTAssertEqual(compactLogoTop + 18.0, dockCenterY, accuracy: 0.5)
        XCTAssertEqual(standardLogoTop + 20.0, dockCenterY, accuracy: 0.5)
        XCTAssertEqual(pillsTop + 17.0, dockCenterY, accuracy: 0.5)
    }

    // MARK: - 3. iPad Curated Sections Full-Row Adaptive Sizing

    func testPadCuratedThreeCardSectionsFillFullSingleRowInPortraitAndLandscape() {
        for usableW in [772.0, 1124.0] {
            let studio = DuoPostureLayoutMath.padEditorialOrStudioMetrics(usableWidth: usableW, itemCount: 3)
            XCTAssertEqual(studio.columns, 3, "3-card studio gallery must fill 1 single row at width \(usableW)")
            XCTAssertFalse(studio.isHorizontalScroll)
            let studioSpan = Double(studio.columns) * studio.cardWidth + Double(studio.columns - 1) * studio.interItemSpacing
            XCTAssertLessThanOrEqual(usableW - studioSpan, Double(studio.columns), "3 cards must fill ~100% of usable row width")

            let mosaic = DuoPostureLayoutMath.padMosaicMetrics(usableWidth: usableW, itemCount: 3)
            XCTAssertEqual(mosaic.columns, 3, "3-card poster mosaic must fill 1 single row at width \(usableW)")
            let mosaicSpan = Double(mosaic.columns) * mosaic.cardWidth + Double(mosaic.columns - 1) * mosaic.interItemSpacing
            XCTAssertLessThanOrEqual(usableW - mosaicSpan, Double(mosaic.columns))
        }

        // 4-card Editorial Picks: 4-col single row in Landscape, 2x2 grid in Portrait
        let edLand = DuoPostureLayoutMath.padEditorialOrStudioMetrics(usableWidth: 1124.0, itemCount: 4)
        XCTAssertEqual(edLand.columns, 4)
        let edPort = DuoPostureLayoutMath.padEditorialOrStudioMetrics(usableWidth: 772.0, itemCount: 4)
        XCTAssertEqual(edPort.columns, 2)

        // 6-card Mood Capsules: 6-col single row in Landscape, 3x2 grid in Portrait
        let moodLand = DuoPostureLayoutMath.padMoodCapsuleMetrics(usableWidth: 1124.0, itemCount: 6)
        XCTAssertEqual(moodLand.columns, 6)
        let moodPort = DuoPostureLayoutMath.padMoodCapsuleMetrics(usableWidth: 772.0, itemCount: 6)
        XCTAssertEqual(moodPort.columns, 3)

        // Hot Stream: horizontal single row (TOP 1, 2, 3...)
        let hotLand = DuoPostureLayoutMath.padHotStreamMetrics(usableWidth: 1124.0, isLandscape: true)
        XCTAssertTrue(hotLand.isHorizontalScroll)
        XCTAssertGreaterThanOrEqual(hotLand.columns, 5)
    }

    // MARK: - 4. iPad Detail Tailored Landscape & Portrait Metrics

    func testPadDetailHeroControlDeckAndEpisodeGridMetrics() {
        let landHero = DuoPostureLayoutMath.padDetailHeroHeight(containerWidth: 1180.0, containerHeight: 820.0, isLandscape: true)
        XCTAssertGreaterThanOrEqual(landHero, 370.0)
        XCTAssertLessThanOrEqual(landHero, 450.0)

        let portHero = DuoPostureLayoutMath.padDetailHeroHeight(containerWidth: 820.0, containerHeight: 1180.0, isLandscape: false)
        XCTAssertGreaterThanOrEqual(portHero, 390.0)
        XCTAssertLessThanOrEqual(portHero, 490.0)

        XCTAssertTrue(DuoPostureLayoutMath.padDetailUsesHorizontalControlDeck(containerWidth: 820.0, isPad: true))
        XCTAssertTrue(DuoPostureLayoutMath.padDetailUsesHorizontalControlDeck(containerWidth: 1180.0, isPad: true))
        XCTAssertFalse(DuoPostureLayoutMath.padDetailUsesHorizontalControlDeck(containerWidth: 430.0, isPad: false))

        // Multi-episode series: 4 cols Landscape, 3 cols Portrait, exact 16:9 still height
        let landEps = DuoPostureLayoutMath.padDetailEpisodeMetrics(usableWidth: 1124.0, isLandscape: true, episodeCount: 16)
        XCTAssertEqual(landEps.columns, 4)
        XCTAssertFalse(landEps.isSingleMovieCard)
        XCTAssertEqual(landEps.stillHeight, (landEps.cardWidth * 9.0 / 16.0).rounded(), accuracy: 0.5)

        let portEps = DuoPostureLayoutMath.padDetailEpisodeMetrics(usableWidth: 772.0, isLandscape: false, episodeCount: 16)
        XCTAssertEqual(portEps.columns, 3)
        XCTAssertFalse(portEps.isSingleMovieCard)

        // Single-episode movie: sleek horizontal cinema card
        let singleMovie = DuoPostureLayoutMath.padDetailEpisodeMetrics(usableWidth: 1124.0, isLandscape: true, episodeCount: 1)
        XCTAssertTrue(singleMovie.isSingleMovieCard)
        XCTAssertEqual(singleMovie.columns, 1)
        XCTAssertEqual(singleMovie.cardHeight, 128.0, accuracy: 0.5)
        XCTAssertLessThanOrEqual(singleMovie.cardWidth, 680.0)
    }

    // MARK: - 5. AppUpdateService Download Progress & TV-Style Clock Preference Default

    func testUpdateDownloadProgressAndTrollStoreLocalFileUrl() throws {
        let pMid = UpdateDownloadProgress(bytesWritten: 25_000_000, totalBytesExpected: 50_000_000)
        XCTAssertEqual(pMid.fractionCompleted ?? -1.0, 0.5, accuracy: 1e-6)
        let pUnknown = UpdateDownloadProgress(bytesWritten: 1024, totalBytesExpected: -1)
        XCTAssertNil(pUnknown.fractionCompleted)

        let localIpa = URL(fileURLWithPath: "/tmp/MarcoMovie-0.8.13-ios-unsigned.ipa")
        let trollLocal = try AppUpdateService.trollStoreInstallUrl(for: localIpa)
        XCTAssertTrue(trollLocal.absoluteString.hasPrefix("apple-magnifier://install?url="))
        XCTAssertTrue(AppUpdateService.officialDownloadPageUrl.hasPrefix("https://marcotv.wlj9919.top/movie"))
    }

    func testPlayerAlwaysShowClockDefaultsToTrueAndPreservesExplicitFalse() throws {
        let fresh = PlaybackPreferences()
        XCTAssertTrue(fresh.playerAlwaysShowClock, "TV-style playback time & current clock overlay should default to enabled")

        let decodedEmpty = try JSONDecoder().decode(PlaybackPreferences.self, from: Data("{}".utf8))
        XCTAssertTrue(decodedEmpty.playerAlwaysShowClock)

        var disabled = PlaybackPreferences()
        disabled.playerAlwaysShowClock = false
        let encoded = try JSONEncoder().encode(disabled)
        let decodedDisabled = try JSONDecoder().decode(PlaybackPreferences.self, from: encoded)
        XCTAssertFalse(decodedDisabled.playerAlwaysShowClock, "Explicit user opt-out must round-trip cleanly")
    }

    // MARK: - 6. Concise Release Notes Summary & Resumable IPA Timeout Recovery

    func testSummarizeReleaseNotesCondensesVerboseMarkdownAndDropsBoilerplate() {
        let verboseMarkdown = """
        # Marco Movie iOS / iPadOS 0.8.12（构建号 119）

        发布日期：2026-12-14。

        ## 主要优化与修复

        - **播放拉起 HUD 零掉帧优化**：
          - 消除底栏玻璃容器（`bottomBarSurface`）内部 12+ 个工具栏按钮的嵌套玻璃叠层。
          - libmpv 渲染管线升级三缓冲 IOSurface 环（`kMpvRingSlots = 3`）。
        - **开启中文字幕卡顿根治**：
          - 默认设置 `sub-font-provider="none"` 与 `sub-visibility="no"`。
        - **二级分类支持（#279）**：
          - 增强 `CmsParser` 对 JSON `type_pid` 与 XML `<ty>` 的解析。
        - **iOS 手机端返回手势修复（#70）**：
          - 统一 `MarcoInteractivePopCoordinator` 并在 `didShow` 持续维护。

        ## 下载

        - iOS 15.0 及以上选择 `MarcoMovie-0.8.12-ios-iphone-ipad-unsigned.ipa`。

        ## 验证范围

        构建提交为 [d8edd796](https://github.com/Pilipala9919/MarcoMovie/commit/d8edd796)。

        ## 安装包 SHA-256

        | 文件 | SHA-256 |
        |---|---|
        | `MarcoMovie-0.8.12-ios-unsigned.ipa` | `335c8e1488ae74db370dd885b7fe8f31b469fc22705f78d65c921c59625f528e` |

        > 发布目标主线提交：[`d41644fe`](https://github.com/Pilipala9919/MarcoMovie/commit/d41644fe)
        """

        let summary = AppUpdateService.summarizeReleaseNotes(verboseMarkdown, maxItems: 4, maxLineLength: 44)
        let lines = summary.components(separatedBy: .newlines)
        XCTAssertEqual(lines.count, 4, "Verbose release notes should condense to 4 crisp headline bullets: \(summary)")
        XCTAssertTrue(summary.contains("播放拉起 HUD 零掉帧优化"))
        XCTAssertTrue(summary.contains("开启中文字幕卡顿根治"))
        XCTAssertTrue(summary.contains("二级分类支持（#279）"))
        XCTAssertTrue(summary.contains("iOS 手机端返回手势修复（#70）"))
        XCTAssertFalse(summary.contains("**"))
        XCTAssertFalse(summary.contains("`"))
        XCTAssertFalse(summary.contains("##"))
        XCTAssertFalse(summary.contains("SHA-256"))
        XCTAssertFalse(summary.contains("335c8e14"))
        XCTAssertFalse(summary.contains("https://"))
        XCTAssertFalse(summary.contains("bottomBarSurface"))
        XCTAssertFalse(summary.contains("kMpvRingSlots"))

        // Short plain-text notes pass through cleanly without superfluous bullets
        XCTAssertEqual(AppUpdateService.summarizeReleaseNotes("修复已知问题，提升播放稳定性。"), "修复已知问题，提升播放稳定性")
        XCTAssertEqual(AppUpdateService.summarizeReleaseNotes("   \n  "), "")
    }

    private func makeUpdateMockSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [UpdateResumeMockURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    private func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func testResumableIpaDownloadRecoversFromMidStreamTimeoutAndDrops() async throws {
        // 120 KiB deterministic payload
        let totalSize = 120 * 1024
        var bytes = [UInt8](repeating: 0, count: totalSize)
        for i in 0..<totalSize {
            bytes[i] = UInt8((i * 31 + 17) & 0xFF)
        }
        let fullPayload = Data(bytes)
        let expectedSha = sha256Hex(fullPayload)

        let rangesSeen = UpdateTestLockedBox<[String]>([])
        let attemptCount = UpdateTestLockedBox<Int>(0)

        UpdateResumeMockURLProtocol.setHandler { req in
            let idx = attemptCount.mutate { count -> Int in
                count += 1
                return count
            }
            let rangeHeader = req.value(forHTTPHeaderField: "Range") ?? "<none>"
            rangesSeen.mutate { $0.append(rangeHeader) }

            let chunk = 40 * 1024
            if idx == 1 {
                // Segment 1: deliver first 40 KiB, then simulate mid-stream timeout
                return UpdateMockSegmentResponse(
                    statusCode: 200,
                    headers: ["Content-Length": "\(totalSize)"],
                    body: fullPayload.subdata(in: 0..<chunk),
                    failAfterBody: URLError(.timedOut)
                )
            } else if idx == 2 {
                // Segment 2: simulate immediate connect timeout before headers arrive
                return UpdateMockSegmentResponse(failImmediately: URLError(.timedOut))
            } else if idx == 3 {
                // Segment 3: deliver next 40 KiB via 206 Partial Content, then drop connection
                return UpdateMockSegmentResponse(
                    statusCode: 206,
                    headers: [
                        "Content-Length": "\(chunk)",
                        "Content-Range": "bytes \(chunk)-\(chunk * 2 - 1)/\(totalSize)",
                    ],
                    body: fullPayload.subdata(in: chunk..<(chunk * 2)),
                    failAfterBody: URLError(.networkConnectionLost)
                )
            } else {
                // Segment 4: finish final 40 KiB via 206 Partial Content
                return UpdateMockSegmentResponse(
                    statusCode: 206,
                    headers: [
                        "Content-Length": "\(totalSize - chunk * 2)",
                        "Content-Range": "bytes \(chunk * 2)-\(totalSize - 1)/\(totalSize)",
                    ],
                    body: fullPayload.subdata(in: (chunk * 2)..<totalSize)
                )
            }
        }

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarcoUpdateResume_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let release = AppUpdateRelease(
            version: "0.8.13",
            buildNumber: 120,
            releaseNotes: "- **断点续传修复**",
            downloadUrl: "https://github.com/Pilipala9919/MarcoMovie/releases/download/ios-v0.8.13/MarcoMovie-0.8.13-ios-unsigned.ipa",
            sha256: expectedSha
        )

        let progressEvents = UpdateTestLockedBox<[UpdateDownloadProgress]>([])
        let service = AppUpdateService(session: makeUpdateMockSession())
        let finalUrl = try await service.downloadVerifiedIpa(
            release: release,
            destinationDirectory: tmpDir,
            preferIos14: false,
            maxRetries: 4,
            requestTimeoutSeconds: 5,
            stallTimeoutSeconds: 5,
            retryBaseDelaySeconds: 0.01,
            onProgress: { prog in
                progressEvents.mutate { $0.append(prog) }
            }
        )

        XCTAssertEqual(try Data(contentsOf: finalUrl), fullPayload)
        XCTAssertEqual(rangesSeen.value, ["<none>", "bytes=40960-", "bytes=40960-", "bytes=81920-"])
        XCTAssertEqual(AppUpdateService.partialDownloadBytes(for: release, in: tmpDir, preferIos14: false), 0)
        XCTAssertTrue(progressEvents.value.contains(where: { $0.retryAttempt >= 1 }))
        XCTAssertTrue(progressEvents.value.contains(where: { $0.isVerifyingSha256 }))
    }

    func testResumableIpaDownloadPreservesPartialProgressAndSelfHealsCorruptPart() async throws {
        let totalSize = 64 * 1024
        var bytes = [UInt8](repeating: 0, count: totalSize)
        for i in 0..<totalSize {
            bytes[i] = UInt8((i * 13 + 7) & 0xFF)
        }
        let fullPayload = Data(bytes)
        let expectedSha = sha256Hex(fullPayload)

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarcoUpdatePersist_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let release = AppUpdateRelease(
            version: "0.8.13",
            buildNumber: 120,
            releaseNotes: "修复超时",
            downloadUrl: "https://github.com/Pilipala9919/MarcoMovie/releases/download/ios-v0.8.13/MarcoMovie-0.8.13-ios-unsigned.ipa",
            sha256: expectedSha
        )
        let service = AppUpdateService(session: makeUpdateMockSession())

        // Part A: Exhaust retries after writing 32 KiB -> .part file must be preserved on disk
        let half = 32 * 1024
        let callIdx = UpdateTestLockedBox<Int>(0)
        UpdateResumeMockURLProtocol.setHandler { _ in
            let n = callIdx.mutate { c -> Int in c += 1; return c }
            if n == 1 {
                return UpdateMockSegmentResponse(
                    statusCode: 200,
                    headers: ["Content-Length": "\(totalSize)"],
                    body: fullPayload.subdata(in: 0..<half),
                    failAfterBody: URLError(.timedOut)
                )
            }
            return UpdateMockSegmentResponse(failImmediately: URLError(.timedOut))
        }

        do {
            _ = try await service.downloadVerifiedIpa(
                release: release,
                destinationDirectory: tmpDir,
                preferIos14: false,
                maxRetries: 1,
                requestTimeoutSeconds: 5,
                stallTimeoutSeconds: 5,
                retryBaseDelaySeconds: 0.01
            )
            XCTFail("Expected download to throw after exhausting retries")
        } catch {
            // Expected timeout failure; partial bytes MUST remain preserved for manual retry
        }
        XCTAssertEqual(AppUpdateService.partialDownloadBytes(for: release, in: tmpDir, preferIos14: false), Int64(half))

        // Now corrupt the preserved .part file (simulate bit-flip on disk); the next attempt will
        // resume via Range, fail SHA-256, automatically discard the corrupt .part, and re-download cleanly from 0!
        let partFile = tmpDir.appendingPathComponent(".MarcoMovie-0.8.13-ios-unsigned.ipa.\(expectedSha.prefix(12)).part")
        XCTAssertTrue(FileManager.default.fileExists(atPath: partFile.path))
        try Data(repeating: 0xEE, count: half).write(to: partFile, options: .atomic)

        let secondPassRanges = UpdateTestLockedBox<[String]>([])
        UpdateResumeMockURLProtocol.setHandler { req in
            let rangeHeader = req.value(forHTTPHeaderField: "Range") ?? "<none>"
            secondPassRanges.mutate { $0.append(rangeHeader) }
            if rangeHeader == "bytes=\(half)-" {
                return UpdateMockSegmentResponse(
                    statusCode: 206,
                    headers: [
                        "Content-Length": "\(totalSize - half)",
                        "Content-Range": "bytes \(half)-\(totalSize - 1)/\(totalSize)",
                    ],
                    body: fullPayload.subdata(in: half..<totalSize)
                )
            }
            return UpdateMockSegmentResponse(
                statusCode: 200,
                headers: ["Content-Length": "\(totalSize)"],
                body: fullPayload
            )
        }

        let healedUrl = try await service.downloadVerifiedIpa(
            release: release,
            destinationDirectory: tmpDir,
            preferIos14: false,
            maxRetries: 2,
            requestTimeoutSeconds: 5,
            stallTimeoutSeconds: 5,
            retryBaseDelaySeconds: 0.01
        )
        XCTAssertEqual(try Data(contentsOf: healedUrl), fullPayload)
        XCTAssertEqual(secondPassRanges.value, ["bytes=32768-", "<none>"])
    }

    // MARK: - Source-Bundled Config Center Auto-Detection & Per-Source Cookie Sync Audit

    func testConfigCenterAutoDetectionExcludesPlayableLinesAndGuardsDetailRoute() {
        let configCenters: [CmsSite] = [
            CmsSite(key: "Wexconfig", name: "⚙️配置┃中心", type: 3, api: "csp_Wexconfig"),
            CmsSite(key: "config", name: "配置中心", type: 3, api: "csp_Config"),
            CmsSite(key: "nodejs_baseset", name: "基础设置", type: 3, api: "catpaw://bundle/api/baseset"),
            CmsSite(key: "py_cfg", name: "网盘┃配置", type: 3, api: "http://127.0.0.1/spiders/config_center.py"),
            CmsSite(key: "js_cfg", name: "云盘配置", type: 3, api: "http://127.0.0.1/js/baseset.js"),
            CmsSite(key: "mydrive_ok", name: "我的云盘", type: 3, api: "csp_MyDrive"),
            CmsSite(key: "pan_cfg", name: "WEX配置", type: 3, api: "csp_PanConfig"),
        ]
        for site in configCenters {
            XCTAssertTrue(
                site.isConfigCenterSite,
                "Expected \(site.name) (\(site.key) / \(site.api)) to be detected as a Config Center site"
            )
            XCTAssertTrue(
                CspBridge.isGuideOrDirectorySite(site),
                "Config Center site \(site.name) must also be excluded from VOD guide/search pools"
            )
            XCTAssertTrue(
                CspBridge.isConfigCenterItem(CmsVideo(id: "any_id", title: "夸克设置"), in: site),
                "Any item inside Config Center site \(site.name) must never open VideoDetailViewController"
            )
        }

        let regularSites: [CmsSite] = [
            CmsSite(key: "wogg", name: "玩偶哥哥", type: 3, api: "csp_Wogg"),
            CmsSite(key: "feifan", name: "非凡影视", type: 1, api: "http://127.0.0.1/provide/vod/"),
            CmsSite(key: "push_agent", name: "推送", type: 3, api: "csp_Push"),
            CmsSite(key: "notice_1", name: "免费分享 谨防受骗", type: 3, api: "csp_Douban"),
            CmsSite(key: "emby_home", name: "我的 Emby 媒体库", type: 3, api: "emby://home_server"),
        ]
        for site in regularSites {
            XCTAssertFalse(
                site.isConfigCenterSite,
                "Regular/utility/media site \(site.name) must NOT be misclassified as a Config Center"
            )
        }

        // Action / QR item guard even outside a Config Center site
        XCTAssertTrue(CspBridge.isConfigCenterItem(CmsVideo(id: "netdisk_qr:quark", title: "我的夸父")))
        XCTAssertTrue(CspBridge.isConfigCenterItem(CmsVideo(id: "cfg_1", title: "设置Cookie", tag: "action")))
        XCTAssertFalse(CspBridge.isConfigCenterItem(CmsVideo(id: "12345", title: "三体")))

        // Default site selection must NEVER pick a Config Center when playable sites exist
        let mixedPool = [configCenters[0], configCenters[2], regularSites[1]]
        let selectedDefault = CspBridge.selectDefaultSite(
            from: mixedPool,
            preferredKey: configCenters[0].key,
            selectedKey: configCenters[0].key
        )
        XCTAssertEqual(selectedDefault?.key, regularSites[1].key)

        // Detection helper preserves stable order and deduplicates
        let detected = NetdiskCredentialSyncBridge.detectConfigCenterSites(in: configCenters + regularSites)
        XCTAssertEqual(detected.map(\.key), configCenters.map(\.key))
    }

    func testPerSourceConfigCenterAuditTracksRealSandboxSyncAndMasksSecrets() throws {
        let tmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("marco-cfg-audit-\(UUID().uuidString)", isDirectory: true)
        let storageDir = tmpRoot.appendingPathComponent("storage", isDirectory: true)
        let catpawDir = tmpRoot.appendingPathComponent("catpaw", isDirectory: true)
        try FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: catpawDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpRoot) }

        let storage = IOSStorageManager(storageDirectory: storageDir, keychain: InMemoryKeychainStore())
        let quarkCookie = "__pus=1234567890abcdef1234567890; __puus=secret_quark_token_value_9988"
        let ucCookie = "__pus=uc_cookie_secret_11223344; __puus=uc_puus_secret_55667788"
        try storage.setPublicNetdiskCredential(quarkCookie, for: "quark")
        try storage.setPublicNetdiskCredential(ucCookie, for: "uc")

        // 1. CatPaw Config Center BEFORE sandbox files are written -> must truthfully report pendingSync
        let catpawSite = CmsSite(
            key: "nodejs_baseset",
            name: "CatPaw 配置中心",
            type: 3,
            api: "catpaw://demo_bundle/api/baseset",
            ext: "",
            subscriptionId: "sub_catpaw"
        )
        let sub = SubscriptionEntry(id: "sub_catpaw", name: "猫爪精选源", url: "http://127.0.0.1/catpaw.json")

        let beforeStatus = NetdiskCredentialSyncBridge.inspectSourceConfigCenter(
            catpawSite,
            subscriptions: [sub],
            storage: storage,
            catpawRootOverride: catpawDir
        )
        XCTAssertEqual(beforeStatus.kind, .catpaw)
        XCTAssertEqual(beforeStatus.subscriptionName, "猫爪精选源")
        XCTAssertEqual(beforeStatus.loggedInDriveCount, 2)
        XCTAssertEqual(beforeStatus.syncedDriveCount, 0)
        XCTAssertEqual(beforeStatus.pendingDriveCount, 2)
        XCTAssertTrue(beforeStatus.verifiedSandboxFiles.isEmpty)
        XCTAssertEqual(
            beforeStatus.driveEntries.first(where: { $0.provider == .quark })?.channel,
            .pendingSync
        )

        // 2. Write real wexfnwconfig.json + quark_cookie.txt into CatPaw sandbox -> audit turns green
        let wexObj: [String: Any] = [
            "quark_cookie": quarkCookie,
            "uc_cookie": ucCookie,
        ]
        let wexData = try JSONSerialization.data(withJSONObject: wexObj, options: [.sortedKeys])
        try wexData.write(to: catpawDir.appendingPathComponent("wexfnwconfig.json"), options: [.atomic])
        try Data(quarkCookie.utf8).write(to: catpawDir.appendingPathComponent("quark_cookie.txt"), options: [.atomic])

        let afterStatus = NetdiskCredentialSyncBridge.inspectSourceConfigCenter(
            catpawSite,
            subscriptions: [sub],
            storage: storage,
            catpawRootOverride: catpawDir
        )
        XCTAssertEqual(afterStatus.loggedInDriveCount, 2)
        XCTAssertEqual(afterStatus.syncedDriveCount, 2)
        XCTAssertEqual(afterStatus.pendingDriveCount, 0)
        XCTAssertTrue(afterStatus.verifiedSandboxFiles.contains("wexfnwconfig.json"))
        XCTAssertTrue(afterStatus.verifiedSandboxFiles.contains("quark_cookie.txt"))
        let quarkEntry = afterStatus.driveEntries.first(where: { $0.provider == .quark })
        XCTAssertEqual(quarkEntry?.isSyncedToSource, true)
        XCTAssertEqual(quarkEntry?.channel, .sandboxFile)
        XCTAssertFalse(quarkEntry?.maskedPreview.contains("secret_quark_token_value") ?? true)

        // 3. Ext-JSON Config Center verifies ext injection & secret masking
        let extJsonSite = CmsSite(
            key: "wex_cfg",
            name: "WEX配置中心",
            type: 3,
            api: "csp_Wexconfig",
            ext: #"{"quark_cookie":"","uc_cookie":""}"#
        )
        let extStatus = NetdiskCredentialSyncBridge.inspectSourceConfigCenter(
            extJsonSite,
            storage: storage,
            catpawRootOverride: tmpRoot.appendingPathComponent("empty_catpaw", isDirectory: true),
            pythonStateDirOverride: tmpRoot.appendingPathComponent("empty_py", isDirectory: true)
        )
        XCTAssertEqual(extStatus.kind, .wex)
        XCTAssertEqual(extStatus.syncedDriveCount, 2)
        XCTAssertEqual(extStatus.driveEntries.first(where: { $0.provider == .quark })?.channel, .extInjected)
        XCTAssertFalse(extStatus.maskedExtPreview.contains("secret_quark_token_value"))
        XCTAssertTrue(extStatus.maskedExtPreview.contains("••••"))

        // 4. Config item -> netdisk provider detection
        XCTAssertEqual(NetdiskCredentialSyncBridge.detectDriveProvider(forConfigItemTitle: "我的夸父 · 夸克网盘"), .quark)
        XCTAssertEqual(NetdiskCredentialSyncBridge.detectDriveProvider(forConfigItemTitle: "设置优汐 Cookie"), .uc)
        XCTAssertEqual(NetdiskCredentialSyncBridge.detectDriveProvider(forConfigItemTitle: "阿狸云盘Token"), .ali)
        XCTAssertEqual(NetdiskCredentialSyncBridge.detectDriveProvider(forConfigItemTitle: "我的嘟嘟"), .baidu)
        XCTAssertEqual(NetdiskCredentialSyncBridge.detectDriveProvider(forConfigItemTitle: "天翼189配置"), .tianyi)
        XCTAssertEqual(NetdiskCredentialSyncBridge.detectDriveProvider(forConfigItemTitle: "移动139彩云"), .yidong)
        XCTAssertNil(NetdiskCredentialSyncBridge.detectDriveProvider(forConfigItemTitle: "线路优先级排序"))
    }

    func testBatchSourceConfigCenterAuditSkipsPreviewAndBoundsDeepJson() throws {
        let suiteName = "com.pilipala.marcomovie.test.cfgbatch.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let tmpRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("marco_cfg_batch_\(UUID().uuidString)", isDirectory: true)
        let storageDir = tmpRoot.appendingPathComponent("storage", isDirectory: true)
        let catpawDir = tmpRoot.appendingPathComponent("catpaw", isDirectory: true)
        try FileManager.default.createDirectory(at: storageDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: catpawDir, withIntermediateDirectories: true)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: tmpRoot)
        }

        let storage = IOSStorageManager(
            storageDirectory: storageDir,
            keychain: InMemoryKeychainStore(),
            defaults: defaults
        )
        let quarkCookie = "__pus=batch_quark_secret_123456; __puus=batch_quark_puus_654321"
        try storage.setPublicNetdiskCredential(quarkCookie, for: "quark")

        // Write valid wexfnwconfig.json plus an oversized txt file (> 128KB) that must be safely skipped
        let wexData = try JSONSerialization.data(withJSONObject: ["quark_cookie": quarkCookie], options: [.sortedKeys])
        try wexData.write(to: catpawDir.appendingPathComponent("wexfnwconfig.json"), options: [.atomic])
        let oversizedTxt = String(repeating: "a", count: 160 * 1024)
        try Data(oversizedTxt.utf8).write(to: catpawDir.appendingPathComponent("uc_cookie.txt"), options: [.atomic])

        // Build deeply nested JSON ext (10 levels deep) to verify depth <= 6 guard prevents stack/CPU blowup
        var deepObj: [String: Any] = ["quark_cookie": ""]
        for level in (0..<10).reversed() {
            deepObj = ["nested_\(level)": deepObj]
        }
        deepObj["quark_cookie"] = ""
        let deepExtData = try JSONSerialization.data(withJSONObject: deepObj, options: [])
        let deepExtStr = String(data: deepExtData, encoding: .utf8) ?? "{}"

        // JSON with leading/trailing comments must still inject credentials cleanly (B4 regression guard)
        let commentedExtStr = """
        // leading header comment
        {
          "quark_cookie": ""
        }
        /* trailing footer comment */
        """

        let sites: [CmsSite] = [
            CmsSite(key: "cat_cfg_1", name: "CatPaw 配置中心", type: 3, api: "catpaw://bundle_a/api/baseset", ext: "", subscriptionId: "sub_a"),
            CmsSite(key: "wex_cfg_deep", name: "WEX 配置中心", type: 3, api: "csp_Wexconfig", ext: deepExtStr, subscriptionId: "sub_a"),
            CmsSite(key: "wex_cfg_commented", name: "注释配置中心", type: 3, api: "csp_Wexconfig", ext: commentedExtStr, subscriptionId: "sub_a"),
        ]
        let subs = [SubscriptionEntry(id: "sub_a", name: "极速聚合源", url: "https://example.invalid/sub.json")]

        let fastBatch = NetdiskCredentialSyncBridge.inspectAllSourceConfigCenters(
            in: sites,
            subscriptions: subs,
            storage: storage,
            catpawRootOverride: catpawDir,
            pythonStateDirOverride: tmpRoot.appendingPathComponent("missing_py", isDirectory: true),
            includeMaskedExtPreview: false
        )
        XCTAssertEqual(fastBatch.count, 3)
        XCTAssertEqual(fastBatch[0].subscriptionName, "极速聚合源")
        XCTAssertEqual(fastBatch[0].syncedDriveCount, 1)
        XCTAssertEqual(fastBatch[0].maskedExtPreview, "")
        XCTAssertFalse(fastBatch[0].verifiedSandboxFiles.contains("uc_cookie.txt"))
        XCTAssertEqual(fastBatch[1].syncedDriveCount, 1)
        XCTAssertEqual(fastBatch[1].maskedExtPreview, "")
        XCTAssertEqual(fastBatch[2].syncedDriveCount, 1)
    }

    func testHeroTriRatingAndTaxonomyResolutionAndBingExtraction() throws {
        // 1. TMDB /3/search/multi fast metadata parsing -> score, area, mediaCategory, genres
        let tmdbTvJson = """
        {
          "results": [
            {
              "id": 108545,
              "media_type": "tv",
              "name": "三体",
              "original_name": "3 Body Problem",
              "first_air_date": "2024-03-21",
              "vote_average": 7.54,
              "vote_count": 1420,
              "origin_country": ["US", "GB"],
              "original_language": "en",
              "genre_ids": [10765, 9648, 18],
              "overview": "跨越时空的科幻悬疑史诗"
            }
          ]
        }
        """
        let tmdbMeta = try XCTUnwrap(
            TmdbNetworkCoordinator.parseTmdbFastMetadata(
                from: Data(tmdbTvJson.utf8),
                title: "三体",
                year: "2024"
            )
        )
        XCTAssertEqual(tmdbMeta.tmdbId, 108545)
        XCTAssertEqual(tmdbMeta.tmdbScore, 7.5)
        XCTAssertEqual(tmdbMeta.year, "2024")
        XCTAssertEqual(tmdbMeta.area, "美国 / 英国")
        XCTAssertEqual(tmdbMeta.mediaCategory, "剧集")
        XCTAssertEqual(tmdbMeta.genres, "科幻奇幻 / 悬疑 / 剧情")
        XCTAssertEqual(tmdbMeta.originalTitle, "3 Body Problem")

        // 2. TMDB anime category classification (genre_id 16 -> 动漫)
        XCTAssertEqual(TmdbNetworkCoordinator.tmdbMediaCategory(mediaType: "tv", genreIds: [16, 10759]), "动漫")
        XCTAssertEqual(TmdbNetworkCoordinator.tmdbMediaCategory(mediaType: "tv", genreIds: [10764]), "综艺")
        XCTAssertEqual(TmdbNetworkCoordinator.tmdbMediaCategory(mediaType: "movie", genreIds: [99]), "纪录片")
        XCTAssertEqual(TmdbNetworkCoordinator.tmdbMediaCategory(mediaType: "movie", genreIds: [878, 12]), "电影")

        // 3. HeroEditorialMetadataResolver merges Douban + TMDB + RT + category/country/genres cleanly
        let bareVideo = CmsVideo(
            id: "vid_hero_1",
            title: "三体",
            remarks: "豆瓣 8.7",
            year: "",
            area: "",
            tag: "美剧"
        )
        let doubanMeta = StylizedTitleLogoService.DoubanFastMetadataResult(
            subjectId: "35073914",
            canonicalTitle: "三体",
            originalTitle: "3 Body Problem",
            year: "2024",
            area: "美国 / 英国",
            mediaCategory: "剧集",
            genres: "科幻 / 悬疑 / 剧情",
            directors: "曾国祥",
            actors: "约翰·布莱德利",
            intro: "纳米科学家遭遇物理学危机",
            rating: 8.7,
            hdPosterUrl: ""
        )
        let resolved = HeroEditorialMetadataResolver.resolve(
            video: bareVideo,
            doubanMeta: doubanMeta,
            tmdbMeta: tmdbMeta,
            rtScoreOverride: 79
        )
        XCTAssertEqual(resolved.doubanScore, 8.7)
        XCTAssertEqual(resolved.tmdbScore, 7.5)
        XCTAssertEqual(resolved.rtScore, 79)
        XCTAssertEqual(resolved.year, "2024")
        XCTAssertEqual(resolved.countryArea, "美国 / 英国")
        XCTAssertEqual(resolved.mediaCategory, "剧集")
        XCTAssertEqual(resolved.genres, ["科幻", "悬疑", "剧情"])
        XCTAssertTrue(resolved.hasAnyRating)
        XCTAssertTrue(HeroEditorialMetadataResolver.isPureRatingRemarks("豆瓣 8.7"))
        XCTAssertTrue(HeroEditorialMetadataResolver.isPureRatingRemarks("TMDB 8.2 · 新鲜度 94%"))
        XCTAssertFalse(HeroEditorialMetadataResolver.isPureRatingRemarks("4K HDR · 更新至第10集"))

        // 4. MediaBadges.extractTmdbScore & CmsVideo backward-compatible Codable decoding
        XCTAssertEqual(MediaBadges.extractTmdbScore(from: "TMDB评分: 8.4 · 4K HDR"), 8.4)
        XCTAssertNil(MediaBadges.extractTmdbScore(from: "豆瓣 8.8"))

        let legacyJson = #"{"id":"old_1","title":"旧版影片","doubanScore":8.5,"rtScore":92}"#
        let decodedLegacy = try JSONDecoder().decode(CmsVideo.self, from: Data(legacyJson.utf8))
        XCTAssertEqual(decodedLegacy.doubanScore, 8.5)
        XCTAssertEqual(decodedLegacy.rtScore, 92)
        XCTAssertNil(decodedLegacy.tmdbScore)
        XCTAssertEqual(decodedLegacy.mediaCategory, "")

        // 5. Zero-VPN Bing Tri-Rating HTML extractors (title + year verified, unrelated year rejected)
        let bingRtHtml = """
        <li class="b_algo">
          <h2>Dune: Part Two (2024) - Rotten Tomatoes</h2>
          <cite>rottentomatoes.com/m/dune_part_two</cite>
          <p>沙丘2 (2024) 烂番茄新鲜度 92% Tomatometer on Rotten Tomatoes.</p>
        </li>
        """
        XCTAssertEqual(
            StylizedTitleLogoService.extractRtPercentFromBingHtml(
                bingRtHtml,
                rawTitle: "沙丘2",
                englishTitle: "Dune: Part Two",
                targetYear: 2024
            ),
            92
        )
        XCTAssertNil(
            StylizedTitleLogoService.extractRtPercentFromBingHtml(
                bingRtHtml,
                rawTitle: "沙丘2",
                englishTitle: "Dune: Part Two",
                targetYear: 1984
            ),
            "Year mismatch >= 4 years must reject wrong adaptation rating"
        )

        let bingTmdbHtml = """
        <li class="b_algo">
          <h2>沙丘2 (2024) — The Movie Database (TMDB)</h2>
          <cite>themoviedb.org/movie/693134</cite>
          <p>Dune: Part Two (2024) User Score: 83%</p>
        </li>
        """
        XCTAssertEqual(
            StylizedTitleLogoService.extractTmdbScoreFromBingHtml(
                bingTmdbHtml,
                rawTitle: "沙丘2",
                englishTitle: "Dune: Part Two",
                targetYear: 2024
            ),
            8.3
        )

        let bingDoubanHtml = """
        <li class="b_algo">
          <h2>沙丘2 (2024) - 豆瓣电影</h2>
          <p>沙丘2 豆瓣评分: 8.2分，丹尼斯·维伦纽瓦执导。</p>
        </li>
        """
        XCTAssertEqual(
            StylizedTitleLogoService.extractDoubanScoreFromBingHtml(
                bingDoubanHtml,
                rawTitle: "沙丘2",
                englishTitle: "Dune: Part Two",
                targetYear: 2024
            ),
            8.2
        )
    }

    func testHeroMetadataDisplayPreferencesAndMdblistKeychainIsolation() throws {
        // 1. Legacy preferences JSON missing all 7 `heroShow*` fields defaults every switch to `true`
        let legacyJson = #"{"playSpeed":1.25,"showHeroBanner":true}"#
        let decodedLegacy = try JSONDecoder().decode(PlaybackPreferences.self, from: Data(legacyJson.utf8))
        let legacyOpts = decodedLegacy.heroMetadataDisplayOptions
        XCTAssertTrue(legacyOpts.showDoubanRating)
        XCTAssertTrue(legacyOpts.showTmdbRating)
        XCTAssertTrue(legacyOpts.showRottenTomatoesRating)
        XCTAssertTrue(legacyOpts.showMediaCategory)
        XCTAssertTrue(legacyOpts.showCountryArea)
        XCTAssertTrue(legacyOpts.showGenres)
        XCTAssertTrue(legacyOpts.showYear)
        XCTAssertTrue(legacyOpts.anyRatingEnabled)
        XCTAssertTrue(legacyOpts.anyTaxonomyEnabled)

        // 2. Individual toggle persistence & round-trip Codable fidelity
        var custom = PlaybackPreferences()
        custom.heroShowDoubanRating = true
        custom.heroShowTmdbRating = false
        custom.heroShowRottenTomatoesRating = false
        custom.heroShowMediaCategory = false
        custom.heroShowCountryArea = true
        custom.heroShowGenres = false
        custom.heroShowYear = false
        let encoded = try JSONEncoder().encode(custom)
        let roundTripped = try JSONDecoder().decode(PlaybackPreferences.self, from: encoded)
        XCTAssertEqual(roundTripped.heroMetadataDisplayOptions, custom.heroMetadataDisplayOptions)
        XCTAssertTrue(roundTripped.heroShowDoubanRating)
        XCTAssertFalse(roundTripped.heroShowTmdbRating)
        XCTAssertFalse(roundTripped.heroShowRottenTomatoesRating)
        XCTAssertFalse(roundTripped.heroShowMediaCategory)
        XCTAssertTrue(roundTripped.heroShowCountryArea)
        XCTAssertFalse(roundTripped.heroShowGenres)
        XCTAssertFalse(roundTripped.heroShowYear)

        // 3. Keychain-backed MDBList API Key public/private space isolation + reset cleanup
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarcoMdblistKey_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let storage = IOSStorageManager(storageDirectory: tmpDir, keychain: InMemoryKeychainStore())
        XCTAssertFalse(storage.hasMdblistApiKey)
        storage.savePublicMdblistApiKey("  mdb_public_key_123  ")
        XCTAssertEqual(storage.publicMdblistApiKey(), "mdb_public_key_123")
        XCTAssertEqual(storage.mdblistApiKey(), "mdb_public_key_123")
        XCTAssertTrue(storage.hasMdblistApiKey)
        XCTAssertEqual(storage.privateMdblistApiKey(), "")

        storage.savePrivateMdblistApiKey("mdb_private_key_456")
        XCTAssertEqual(storage.privateMdblistApiKey(), "mdb_private_key_456")
        XCTAssertEqual(storage.publicMdblistApiKey(), "mdb_public_key_123")

        try storage.resetAllData()
        XCTAssertEqual(storage.publicMdblistApiKey(), "")
        XCTAssertEqual(storage.privateMdblistApiKey(), "")
        XCTAssertFalse(storage.hasMdblistApiKey)
    }

    func testTmdbKeylessDetailHtmlParserMdblistJsonAndQrConfigCardGuard() throws {
        // 1. Keyless TMDB detail HTML parsing (no API key required)
        let tmdbDetailHtml = """
        <section class="header">
          <h2><a>沙丘2</a> <span class="tag release_date">(2024)</span></h2>
          <div class="facts">
            <span class="release">03/08/2024 (US)</span>
            <span class="genres">
              <a href="/genre/878-science-fiction">科幻</a>,
              <a href="/genre/12-adventure">冒险</a>
            </span>
          </div>
          <div class="user_score_chart" data-percent="83.0"></div>
          <div class="overview"><p>保罗·厄崔迪与弗雷曼人联手踏上复仇之路。</p></div>
          <p class="wrap"><strong>Original Title</strong> Dune: Part Two</p>
        </section>
        """
        let parsed = try XCTUnwrap(
            TmdbNetworkCoordinator.parseReadOnlyTmdbDetailMetadata(
                html: tmdbDetailHtml,
                mediaType: "movie",
                tmdbId: 693134
            )
        )
        XCTAssertEqual(parsed.tmdbId, 693134)
        XCTAssertEqual(parsed.tmdbScore, 8.3)
        XCTAssertEqual(parsed.year, "2024")
        XCTAssertEqual(parsed.area, "美国")
        XCTAssertEqual(parsed.mediaCategory, "电影")
        XCTAssertEqual(parsed.genres, "科幻 / 冒险")
        XCTAssertEqual(parsed.originalTitle, "Dune: Part Two")
        XCTAssertTrue(parsed.overview.contains("保罗"))

        // 2. Official MDBList JSON parser extracts Rotten Tomatoes Tomatometer + TMDB + IMDb
        let mdblistPayload = """
        {
          "title": "Dune: Part Two",
          "year": 2024,
          "response": true,
          "ratings": [
            {"source": "imdb", "value": 8.5, "score": 85},
            {"source": "tmdb", "value": 83, "score": 83},
            {"source": "tomatoes", "value": 92, "score": 92},
            {"source": "tomatoesaudience", "value": 95, "score": 95}
          ]
        }
        """
        let mdb = try XCTUnwrap(StylizedTitleLogoService.parseMdblistJson(Data(mdblistPayload.utf8)))
        XCTAssertEqual(mdb.rtScore, 92)
        XCTAssertEqual(mdb.rtAudienceScore, 95)
        XCTAssertEqual(mdb.tmdbScore, 8.3)
        XCTAssertEqual(mdb.imdbScore, 8.5)

        let invalidMdb = #"{"response":false,"error":"Invalid API key"}"#
        XCTAssertNil(StylizedTitleLogoService.parseMdblistJson(Data(invalidMdb.utf8)))

        // 3. CspBridge.isConfigCenterItem intercepts QR login remarks card when lines are empty
        let qrCard = CmsVideo(id: "pan_qr_1", title: "夸克网盘", remarks: "点击扫码登录", lines: [])
        XCTAssertTrue(CspBridge.isConfigCenterItem(qrCard))
        let playableVideo = CmsVideo(
            id: "vod_1",
            title: "某剧集",
            remarks: "点击扫码登录",
            lines: [CmsLine(name: "主线", episodes: [CmsEpisode(name: "第1集", url: "https://cdn.example/1.m3u8")])]
        )
        XCTAssertFalse(CspBridge.isConfigCenterItem(playableVideo))
    }

    func testAppUpdateServiceStaleMirrorAutoProbesGithubReleasesForNewerVersion() async throws {
        let staleMirrorJson = """
        {
          "version": "0.8.13",
          "buildNumber": 120,
          "releaseNotes": "- 旧版镜像缓存",
          "downloadUrl": "https://github.com/Pilipala9919/MarcoMovie/releases/download/ios-v0.8.13/MarcoMovie-0.8.13-ios-unsigned.ipa",
          "sha256": "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
        }
        """
        let expectedGithubSha = String(repeating: "b", count: 64)
        let freshGithubJson = """
        [
          {
            "tag_name": "ios-v0.8.14",
            "name": "Marco Movie iOS / iPadOS 0.8.14 (Build 121)",
            "body": "- 修复配置中心对比度与无框品牌铭牌",
            "draft": false,
            "prerelease": false,
            "assets": [
              {
                "name": "MarcoMovie-0.8.14-ios-iphone-ipad-unsigned.ipa",
                "browser_download_url": "https://github.com/Pilipala9919/MarcoMovie/releases/download/ios-v0.8.14/MarcoMovie-0.8.14-ios-iphone-ipad-unsigned.ipa",
                "digest": "sha256:\(expectedGithubSha)",
                "size": 12345678
              }
            ]
          }
        ]
        """
        let urlsVisited = UpdateTestLockedBox<[String]>([])
        UpdateResumeMockURLProtocol.setHandler { req in
            let urlStr = req.url?.absoluteString ?? ""
            urlsVisited.mutate { $0.append(urlStr) }
            if urlStr.contains("api.github.com") {
                return UpdateMockSegmentResponse(
                    statusCode: 200,
                    headers: ["Content-Type": "application/json"],
                    body: Data(freshGithubJson.utf8)
                )
            }
            return UpdateMockSegmentResponse(
                statusCode: 200,
                headers: ["Content-Type": "application/json"],
                body: Data(staleMirrorJson.utf8)
            )
        }

        let service = AppUpdateService(
            manifestUrl: AppUpdateService.defaultManifestUrl,
            fallbackReleasesUrl: AppUpdateService.githubReleasesUrl,
            session: makeUpdateMockSession()
        )
        let (relation, release) = try await service.checkForUpdate(
            currentVersion: "0.8.13",
            currentBuild: 120,
            preferIos14: false
        )
        XCTAssertEqual(relation, .updateAvailable)
        XCTAssertEqual(release.version, "0.8.14")
        XCTAssertEqual(release.sha256, expectedGithubSha)
        XCTAssertTrue(urlsVisited.value.contains(where: { $0 == AppUpdateService.defaultManifestUrl }))
        XCTAssertTrue(urlsVisited.value.contains(where: { $0.contains("api.github.com") }))
    }

    func testAppUpdateServiceUsesDedicatedOtaChannelAndTrustsOtaProxyPath() async throws {
        XCTAssertEqual(
            AppUpdateService.mirrorManifestUrl,
            "https://marcotv.wlj9919.top/movie/updates/ios-ota.json"
        )
        XCTAssertEqual(
            AppUpdateService.defaultManifestUrl,
            "https://marcotv.wlj9919.top/movie/updates/ios-ota.json"
        )
        XCTAssertEqual(
            AppUpdateService.officialDownloadPageUrl,
            "https://marcotv.wlj9919.top/movie/"
        )

        let mainOtaUrl = URL(string: "https://marcotv.wlj9919.top/movie/ota/MarcoMovie-0.8.19-ios-iphone-ipad-unsigned.ipa")!
        let ios14OtaUrl = URL(string: "https://marcotv.wlj9919.top/movie/ota/MarcoMovie-0.8.19-ios14-unsigned.ipa")!
        XCTAssertTrue(AppUpdateService.isTrustedAssetUrl(mainOtaUrl))
        XCTAssertTrue(AppUpdateService.isTrustedAssetUrl(ios14OtaUrl))
        XCTAssertNoThrow(try AppUpdateService.trollStoreInstallUrl(for: mainOtaUrl))

        let mainSha = String(repeating: "a", count: 64)
        let ios14Sha = String(repeating: "b", count: 64)
        let otaFeedJson = """
        {
          "schema": 1,
          "platform": "ios",
          "versionName": "0.8.19",
          "prerelease": false,
          "staged": true,
          "notes": "- 修复播放器与网盘同步体验",
          "packages": {
            "MarcoMovie-0.8.19-ios-iphone-ipad-unsigned.ipa": {
              "size": 65580008,
              "sha256": "\(mainSha)",
              "url": "\(mainOtaUrl.absoluteString)",
              "github_asset_id": 123456789
            },
            "MarcoMovie-0.8.19-ios14-unsigned.ipa": {
              "size": 68121727,
              "sha256": "\(ios14Sha)",
              "url": "\(ios14OtaUrl.absoluteString)",
              "github_asset_id": 987654321
            }
          },
          "ios14": {
            "size": 68121727,
            "sha256": "\(ios14Sha)",
            "url": "\(ios14OtaUrl.absoluteString)",
            "github_asset_id": 987654321
          }
        }
        """
        let rel15 = try AppUpdateService.parseReleaseJson(Data(otaFeedJson.utf8), preferIos14: false)
        XCTAssertEqual(rel15.version, "0.8.19")
        XCTAssertEqual(rel15.downloadUrl, mainOtaUrl.absoluteString)
        XCTAssertEqual(rel15.sha256, mainSha)

        let rel14 = try AppUpdateService.parseReleaseJson(Data(otaFeedJson.utf8), preferIos14: true)
        XCTAssertEqual(rel14.version, "0.8.19")
        XCTAssertEqual(rel14.downloadUrl, ios14OtaUrl.absoluteString)
        XCTAssertEqual(rel14.sha256, ios14Sha)

        // Day-0 OTA feed hits updateAvailable immediately without probing GitHub Releases
        let urlsVisited = UpdateTestLockedBox<[String]>([])
        UpdateResumeMockURLProtocol.setHandler { req in
            let urlStr = req.url?.absoluteString ?? ""
            urlsVisited.mutate { $0.append(urlStr) }
            return UpdateMockSegmentResponse(
                statusCode: 200,
                headers: ["Content-Type": "application/json"],
                body: Data(otaFeedJson.utf8)
            )
        }
        let service = AppUpdateService(
            manifestUrl: AppUpdateService.defaultManifestUrl,
            fallbackReleasesUrl: AppUpdateService.githubReleasesUrl,
            session: makeUpdateMockSession()
        )
        let (relation, release) = try await service.checkForUpdate(
            currentVersion: "0.8.18",
            currentBuild: 125,
            preferIos14: false
        )
        XCTAssertEqual(relation, .updateAvailable)
        XCTAssertEqual(release.version, "0.8.19")
        XCTAssertEqual(release.downloadUrl, mainOtaUrl.absoluteString)
        XCTAssertEqual(urlsVisited.value, ["https://marcotv.wlj9919.top/movie/updates/ios-ota.json"])

        // Manual-download-only feed (packages: {}) also parses cleanly and returns without GitHub fallback
        let manualOnlyJson = """
        {
          "schema": 1,
          "platform": "ios",
          "versionName": "0.8.18",
          "prerelease": false,
          "notes": "- 本次升级切换新更新通道，需手动覆盖安装（保留全部数据）\\n- 请点下方「打开官方下载站」从夸克或百度网盘获取新版",
          "packages": {}
        }
        """
        let manualParsed = try AppUpdateService.parseReleaseJson(Data(manualOnlyJson.utf8), preferIos14: false)
        XCTAssertEqual(manualParsed.version, "0.8.18")
        XCTAssertEqual(manualParsed.downloadUrl, "")
        XCTAssertEqual(manualParsed.sha256, "")
        let manualSummary = AppUpdateService.summarizeReleaseNotes(manualParsed.releaseNotes, maxItems: 4, maxLineLength: 44)
        XCTAssertTrue(manualSummary.contains("本次升级切换新更新通道"))
        XCTAssertTrue(manualSummary.contains("打开官方下载站"))
    }
}



