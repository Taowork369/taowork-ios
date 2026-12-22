// Copyright (C) 2026 Pilipala. SPDX-License-Identifier: GPL-3.0-only

import Foundation
import XCTest
@testable import MarcoIOSCore

private final class RemoteNoticeMockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (resp, data) = try handler(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class RemoteNoticeTests: XCTestCase {
    private let fixedNow = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01T00:00:00Z

    func testManifestEvaluationPriorityAndVersionMatching() throws {
        let json = """
        {
          "schema": 1,
          "enabled": true,
          "notices": [
            {
              "id": "ann-1",
              "blocking": false,
              "platforms": ["all"],
              "title": "常规公告",
              "message": "欢迎体验新版本"
            },
            {
              "id": "ios-force-0.8.20",
              "blocking": true,
              "kind": "force_upgrade",
              "platforms": ["ios"],
              "minSupportedVersion": "0.8.20",
              "title": "请升级到最新版本",
              "message": "老版本已停止使用",
              "primaryActionLabel": "立即更新",
              "primaryActionType": "update",
              "primaryActionUrl": "https://marcotv.wlj9919.top/movie/",
              "secondaryActionLabel": "前往官网",
              "secondaryActionUrl": "https://marco.pilipala9919.com/movie/"
            }
          ]
        }
        """
        let data = Data(json.utf8)

        let oldIos = try RemoteNoticeService.evaluateManifest(
            data: data,
            platform: "ios",
            currentVersion: "0.8.19",
            currentBuild: 126,
            dismissedIds: [],
            now: fixedNow
        )
        XCTAssertEqual(oldIos.blockingNotice?.id, "ios-force-0.8.20")
        XCTAssertEqual(oldIos.blockingNotice?.primaryActionType, RemoteNoticeService.actionUpdate)
        XCTAssertEqual(oldIos.blockingNotice?.primaryActionUrl, "https://marcotv.wlj9919.top/movie/")

        let upgradedIos = try RemoteNoticeService.evaluateManifest(
            data: data,
            platform: "ios",
            currentVersion: "0.8.20",
            currentBuild: 127,
            dismissedIds: [],
            now: fixedNow
        )
        XCTAssertNil(upgradedIos.blockingNotice)
        XCTAssertEqual(upgradedIos.dismissibleNotice?.id, "ann-1")

        let afterDismiss = try RemoteNoticeService.evaluateManifest(
            data: data,
            platform: "ios",
            currentVersion: "0.8.20",
            currentBuild: 127,
            dismissedIds: ["ann-1"],
            now: fixedNow
        )
        XCTAssertNil(afterDismiss.dismissibleNotice)

        let macClient = try RemoteNoticeService.evaluateManifest(
            data: data,
            platform: "macos",
            currentVersion: "0.7.0",
            currentBuild: 70,
            dismissedIds: [],
            now: fixedNow
        )
        XCTAssertNil(macClient.blockingNotice)
        XCTAssertEqual(macClient.dismissibleNotice?.id, "ann-1")
    }

    func testDisabledRootInvalidSchemaExcludeAndExpiry() throws {
        let disabledData = Data(#"{"schema":1,"enabled":false,"notices":[{"id":"x","blocking":true,"title":"t","message":"m"}]}"#.utf8)
        let res = try RemoteNoticeService.evaluateManifest(
            data: disabledData,
            platform: "ios",
            currentVersion: "0.8.19",
            currentBuild: 126,
            now: fixedNow
        )
        XCTAssertNil(res.blockingNotice)
        XCTAssertNil(res.dismissibleNotice)

        XCTAssertThrowsError(
            try RemoteNoticeService.evaluateManifest(
                data: Data(#"{"schema":2,"notices":[]}"#.utf8),
                platform: "ios",
                currentVersion: "0.8.19",
                currentBuild: 126,
                now: fixedNow
            )
        )

        let complexJson = """
        {
          "schema": 1,
          "enabled": true,
          "notices": [
            {"id":"expired","blocking":true,"expiresAt":"2025-12-31T23:59:59Z","title":"old","message":"old"},
            {"id":"excluded","blocking":true,"affectedVersions":["0.8.19"],"excludeVersions":["0.8.19"],"title":"ex","message":"ex"},
            {"id":"active-tz","blocking":true,"expiresAt":"2026-01-01T08:00:05+08:00","title":"ok","message":"live"}
          ]
        }
        """
        let complex = try RemoteNoticeService.evaluateManifest(
            data: Data(complexJson.utf8),
            platform: "ios",
            currentVersion: "0.8.19",
            currentBuild: 126,
            now: fixedNow
        )
        XCTAssertEqual(complex.blockingNotice?.id, "active-tz")
    }

    func testOfflineCachePersistenceAndAutoUnlockOnUpgrade() {
        let versionedNotice = RemoteNotice(
            id: "lock-v1",
            blocking: true,
            platforms: ["ios"],
            minSupportedVersion: "0.8.20",
            title: "升级",
            message: "旧版不可用",
            cacheOffline: true
        )
        let encoded = RemoteNoticeService.encodeCachedBlocking(
            versionedNotice,
            cachedVersion: "0.8.19",
            cachedBuild: 126,
            now: fixedNow
        )
        XCTAssertNotNil(encoded)
        XCTAssertEqual(
            RemoteNoticeService.resolveCachedBlocking(
                data: encoded,
                platform: "ios",
                currentVersion: "0.8.19",
                currentBuild: 126,
                now: fixedNow
            )?.id,
            "lock-v1"
        )
        XCTAssertNil(
            RemoteNoticeService.resolveCachedBlocking(
                data: encoded,
                platform: "ios",
                currentVersion: "0.8.20",
                currentBuild: 127,
                now: fixedNow
            )
        )

        let universalNotice = RemoteNotice(
            id: "shutdown-all",
            blocking: true,
            platforms: ["all"],
            title: "维护中",
            message: "请稍后再试",
            cacheOffline: true
        )
        let univData = RemoteNoticeService.encodeCachedBlocking(
            universalNotice,
            cachedVersion: "0.8.19",
            cachedBuild: 126,
            now: fixedNow
        )
        XCTAssertEqual(
            RemoteNoticeService.resolveCachedBlocking(
                data: univData,
                platform: "ios",
                currentVersion: "0.8.19",
                currentBuild: 126,
                now: fixedNow
            )?.id,
            "shutdown-all"
        )
        XCTAssertNil(
            RemoteNoticeService.resolveCachedBlocking(
                data: univData,
                platform: "ios",
                currentVersion: "0.8.20",
                currentBuild: 127,
                now: fixedNow
            )
        )
    }

    func testActionUrlSanitizationBlocksPrivateAndUnsafeUrls() {
        XCTAssertEqual(
            RemoteNoticeService.sanitizeActionUrl("https://marcotv.wlj9919.top/movie/"),
            "https://marcotv.wlj9919.top/movie/"
        )
        XCTAssertEqual(RemoteNoticeService.sanitizeActionUrl("http://marcotv.wlj9919.top/movie/"), "")
        XCTAssertEqual(RemoteNoticeService.sanitizeActionUrl("javascript:alert(1)"), "")
        let userInfoUrl = "https://" + "user:pass@marcotv.wlj9919.top/movie/"
        XCTAssertEqual(RemoteNoticeService.sanitizeActionUrl(userInfoUrl), "")
        XCTAssertEqual(RemoteNoticeService.sanitizeActionUrl("https://localhost/admin"), "")
        let loopbackHost = ["127", "0", "0", "1"].joined(separator: ".")
        let lanHost = ["192", "168", "1", "10"].joined(separator: ".")
        let octalLoopback = ["0177", "0", "0", "1"].joined(separator: ".")
        XCTAssertEqual(RemoteNoticeService.sanitizeActionUrl("https://\(loopbackHost)/x"), "")
        XCTAssertEqual(RemoteNoticeService.sanitizeActionUrl("https://\(lanHost)/x"), "")
        XCTAssertEqual(RemoteNoticeService.sanitizeActionUrl("https://\(octalLoopback)/x"), "")
        let ipv6Loopback = "https://" + "[::1]/x"
        XCTAssertEqual(RemoteNoticeService.sanitizeActionUrl(ipv6Loopback), "")
    }

    func testFetchFallsBackToSecondaryMirrorWhenPrimaryFails() async throws {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [RemoteNoticeMockURLProtocol.self]
        let session = URLSession(configuration: cfg)
        defer {
            RemoteNoticeMockURLProtocol.handler = nil
            session.invalidateAndCancel()
        }

        let primary = "https://primary.notice.example/notice.json"
        let fallback = "https://fallback.notice.example/notice.json"
        var visited: [String] = []
        let lock = NSLock()

        RemoteNoticeMockURLProtocol.handler = { req in
            let urlStr = req.url?.absoluteString ?? ""
            lock.lock()
            visited.append(urlStr)
            lock.unlock()
            if urlStr == primary {
                let resp = HTTPURLResponse(url: req.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
                return (resp, Data())
            }
            let body = Data(#"{"schema":1,"enabled":true,"notices":[{"id":"fb-lock","blocking":true,"platforms":["ios"],"minSupportedVersion":"0.9.0","title":"升级","message":"请更新"}]}"#.utf8)
            let resp = HTTPURLResponse(url: req.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, body)
        }

        let service = RemoteNoticeService(manifestUrls: [primary, fallback], session: session)
        let eval = try await service.fetchAndEvaluate(
            platform: "ios",
            currentVersion: "0.8.19",
            currentBuild: 126,
            now: fixedNow
        )
        XCTAssertEqual(visited, [primary, fallback])
        XCTAssertEqual(eval.blockingNotice?.id, "fb-lock")
    }

    func testLenientNoticesArraySkipsNonObjectEntries() throws {
        let json = """
        {
          "schema": 1,
          "enabled": true,
          "notices": [
            null,
            123,
            "stray",
            {
              "id": "valid-after-bad",
              "blocking": true,
              "platforms": ["ios"],
              "title": "维护中",
              "message": "请稍后"
            }
          ]
        }
        """
        let eval = try RemoteNoticeService.evaluateManifest(
            data: Data(json.utf8),
            platform: "ios",
            currentVersion: "0.8.19",
            currentBuild: 126,
            now: fixedNow
        )
        XCTAssertEqual(eval.blockingNotice?.id, "valid-after-bad")
    }
}
